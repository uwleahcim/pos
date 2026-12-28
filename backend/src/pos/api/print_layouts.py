"""Customizable paper layouts on the wire: reading and saving profiles and logos, encoding an uploaded logo
for thermal paper, previewing a draft profile on screen (`PaperView`), and printing a sample on paper.

- `GET /settings/print_layouts`: the saved `profiles` and `logos`, with the printers, stations, field catalog
  and factory defaults for the editor, and what a sample says of the restaurant (`restaurant`).
- `PUT /settings/print_layouts` (manager token): checks and saves `profiles` and `logos`.
- `POST /print/layouts/logo` (manager token): turns an uploaded PNG/JPEG/WebP image into a 1-bit monochrome
  bitmap (`bits_b64`, `width`, `height`).
- `POST /print/layouts/preview` (manager token): renders a sample paper under a draft profile as `Script`
  pages, so the editor previews the exact paper before saving.
- `POST /print/layouts/sample` (manager token, 202): sends that sample paper to a printer.
"""

from __future__ import annotations

import base64
import uuid
from typing import TYPE_CHECKING, Annotated, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException
from pydantic import BaseModel, Field

from ..menu.service import MenuService
from ..orders.bags import bags_of
from ..orders.check import check_for
from ..orders.left_open import lately, parted
from ..printing import barcodes
from ..printing.barcodes import LOGO_MAX_HEIGHT, LOGO_MAX_WIDTH
from ..printing.bill import Bill, bill_for
from ..printing.labels import BagLabels
from ..printing.layouts import (
    catalog_json,
    clean_logo_entry,
    clean_print_layouts,
    clean_profile,
    default_profiles,
    render_paper_with_profile,
    sample_for_profile,
    upgraded_layouts,
)
from ..printing.pack import PackSheet
from ..printing.printers import Printer
from ..printing.reading import ticket_for
from ..printing.script import pages
from ..printing.service import PrintService
from ..printing.ticket import SCRIPT, Ticket
from ..restaurant import MADE_UP, Restaurant
from ..sync.oplog import OrderState, in_words, is_delivery, is_tab, is_to_go, table_in_words
from .answers import gives
from .answers.layouts import LayoutLogoKept, PrintLayoutsKept
from .answers.prints import LayoutPreviewed, SamplePrinted
from .auth import a_manager
from .old_logs import field
from .printing import job_out
from .restaurant import restaurant_of
from .settings import write_setting

if TYPE_CHECKING:
    from collections.abc import Callable

    from ..orders.adjustments import PricingRules
    from ..settings import SettingStore
    from ..sync.oplog import OpStore
    from ..sync.pgstore import PgOpStore
    from ..tax.model import TaxProfile


class PrintLayoutsIn(BaseModel):
    profiles: list[Annotated[dict[str, Any], Field(max_length=500)]] | None = Field(None, max_length=100)
    logos: list[Annotated[dict[str, Any], Field(max_length=50)]] | None = Field(None, max_length=50)


class EncodeLogoIn(BaseModel):
    name: str = Field("Logo", max_length=64)
    image_b64: str = Field(max_length=3_000_000)
    max_width: int = Field(280, ge=32, le=LOGO_MAX_WIDTH)
    max_height: int = Field(160, ge=24, le=LOGO_MAX_HEIGHT)
    dither: bool = True
    threshold: int = Field(160, ge=16, le=240)


class PreviewLayoutIn(BaseModel):
    profile: dict[str, Any] = Field(max_length=500)
    logos: list[Annotated[dict[str, Any], Field(max_length=50)]] | None = Field(None, max_length=50)
    scenario: str | None = Field(None, max_length=32)
    order_id: str | None = Field(None, max_length=128)
    station: str | None = Field(None, max_length=64)


class SampleLayoutIn(BaseModel):
    profile: dict[str, Any] = Field(max_length=500)
    logos: list[Annotated[dict[str, Any], Field(max_length=50)]] | None = Field(None, max_length=50)
    scenario: str | None = Field(None, max_length=32)
    order_id: str | None = Field(None, max_length=128)
    station: str | None = Field(None, max_length=64)
    printer: str | None = Field(None, max_length=64)


def _order_kind_of(state: OrderState) -> str:
    fields = state.fields
    if is_delivery(fields):
        return "delivery"
    if is_tab(fields):
        return "tab"
    if fields.get("table"):
        return "dine_in"
    if str(fields.get("channel") or fields.get("order_type") or "") == "catering":
        return "catering"
    return "takeout"


_KIND_WORDS = {
    "dine_in": "Dine-in",
    "takeout": "To-go",
    "delivery": "Delivery",
    "catering": "Catering",
    "tab": "Bar tab",
}


def _line_name(line: Any) -> str:
    priced = line.priced if isinstance(getattr(line, "priced", None), dict) else {}
    return str(priced.get("name") or getattr(line, "item", "") or "").strip()


def _line_stations(line: Any) -> list[str]:
    priced = line.priced if isinstance(getattr(line, "priced", None), dict) else {}
    kitchen = priced.get("kitchen") or ()
    out: list[str] = []
    for k in kitchen:
        st = k.get("station") if isinstance(k, dict) else None
        if isinstance(st, str) and st and st not in out:
            out.append(st)
    return out


def _existing_ticket_summary(state: OrderState) -> dict[str, Any] | None:
    ordered = state.ordered_lines()
    active = [ln for ln in ordered if ln.active]
    lines = active or ordered
    if not lines or state.status == "void":
        return None
    # each field as the order's own answer says it: a log from before the door may hold anything there
    # (docs/operations.md, "A log from before the door")
    kind = _order_kind_of(state)
    table = str(field(state, "table") or "").strip()
    customer = " ".join(str(field(state, "customer_name") or "").split())
    order_no, guests = field(state, "order_no"), field(state, "guests")

    if state.is_tab:
        title = f"Tab {customer}".strip() if customer else "Bar tab"
    elif table:
        title = f"Table {table}" + (f" ({guests} guests)" if guests and guests > 0 else "")
    else:
        num = f"#{order_no}" if order_no is not None else ""
        title = " ".join(p for p in (num, customer) if p) or "To-go order"

    qty = sum(ln.qty for ln in lines)
    names = [n for n in (_line_name(ln) for ln in lines) if n]
    dish_preview = ", ".join(names[:2])
    if len(names) > 2:
        dish_preview = f"{dish_preview} +{len(names) - 2}"
    parts = [
        _KIND_WORDS.get(kind, "Order"),
        f"{qty} {'dish' if qty == 1 else 'dishes'}",
    ]
    if dish_preview:
        parts.append(dish_preview)
    if kind == "delivery" and field(state, "address"):
        parts.append(" ".join(field(state, "address").split()))
    elif field(state, "server"):
        parts.append(f"Server {field(state, 'server')}")

    stations = list(dict.fromkeys(st for ln in lines for st in _line_stations(ln)))
    return {
        "order_id": state.order_id,
        "title": title,
        "subtitle": " · ".join(parts),
        "order_type": kind,
        "status": state.status,
        "stations": stations,
    }


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    bill_points: Callable[..., Any]
    bill_points_sample: Callable[..., Any]
    location: str
    menu: MenuService
    pricing: PricingRules
    printing: PrintService
    settings: SettingStore
    store: OpStore | PgOpStore
    taxes: TaxProfile


def add_print_layouts(app: FastAPI) -> None:
    """Wires `print_layouts` into `PrintService` and adds `/settings/print_layouts` and `/print/layouts/*`."""
    hub: Needs = app.state

    def saved_layouts() -> Any:
        # as today's fields name them: a profile saved before a field became several still names the old one
        return upgraded_layouts(hub.settings.get("print_layouts"))

    def named() -> str:
        """The restaurant's name for `{location}`: the one a manager saved with its details, else the hub's
        own, as before the details had a page."""
        kept = hub.settings.get("restaurant")
        return str((kept.get("saved") and kept.get("name")) or hub.location or "")

    def sampled() -> tuple[Restaurant, bool]:
        """What a sample says of the restaurant, and whether it is made up: the location's own details once
        it has said anything of itself, else a made-up restaurant, so every field has something to show."""
        place = restaurant_of(app)
        return (place, False) if place else (MADE_UP, True)

    hub.printing.layouts = saved_layouts
    hub.printing.location_name = named
    hub.printing.place = lambda: restaurant_of(app)

    def printer_out(printer: Printer) -> dict[str, str]:
        return {"id": printer.id, "name": hub.printing.head(printer)}

    def stations_out() -> list[dict[str, str]]:
        menu: MenuService = hub.menu
        defs = menu.defs
        return [{"code": code, "name": defs.localizer.text(st.names, "en")} for code, st in defs.stations.items()]

    def existing_tickets_out() -> list[dict[str, Any]]:
        store = hub.store
        try:
            now_ms = store.now_ms()
            # (none of the ones nobody touched for days, open still or closed by a manager since)
            entries = {e.order_id: e for e in parted(store.index(status="open"), now_ms)[0]}
            for e in lately(store, now_ms - 72 * 3_600_000):
                entries.setdefault(e.order_id, e)
            states = sorted(
                store.views(list(entries.values())),
                key=lambda s: (s.status == "open", s.last or ""),
                reverse=True,
            )
        except Exception:  # noqa: BLE001
            return []
        out: list[dict[str, Any]] = []
        for state in states:
            summary = _existing_ticket_summary(state)
            if summary is not None:
                out.append(summary)
                if len(out) >= 40:
                    break
        return out

    def layouts_payload() -> dict[str, Any]:
        printing: PrintService = hub.printing
        saved = saved_layouts()
        place, made_up = sampled()
        return {
            "profiles": saved["profiles"],
            "logos": saved["logos"],
            "restaurant": {**place.as_setting(), "made_up": made_up},
            "printers": [printer_out(p) for p in printing.printers],
            "stations": stations_out(),
            "existing_tickets": existing_tickets_out(),
            "catalog": catalog_json(),
            "defaults": default_profiles(),
        }

    def checked_draft(
        raw_profile: dict[str, Any], raw_logos: list[dict[str, Any]] | None
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        try:
            profile = clean_profile(raw_profile, set())
            source_logos = raw_logos if raw_logos is not None else hub.settings.get("print_layouts")["logos"]
            logos = [clean_logo_entry(item) for item in source_logos[:16]]
            return profile, logos
        except ValueError as err:
            raise HTTPException(422, {"error": "bad_value", "message": str(err)}) from err

    def existing_paper_for(
        profile: dict[str, Any], order_id: str, station: str | None
    ) -> Ticket | Bill | PackSheet | BagLabels:
        store = hub.store
        state = store.view(order_id)
        if state is None or not state.lines:
            raise HTTPException(404, {"error": "no_such_order", "message": "That ticket or order is no longer here."})
        printing: PrintService = hub.printing
        dtype = profile["doc_type"]
        check = check_for(state, hub.taxes, hub.pricing)
        if dtype == "bill":
            foot = tuple(hub.settings.get("bill")["footer"])
            try:
                points = hub.bill_points(state, check)
            except Exception:  # noqa: BLE001
                points = ()
            return bill_for(check, state.fields, place=restaurant_of(app), foot=foot, points=points)

        from dataclasses import replace
        from decimal import Decimal

        def _fmt_amt(key: str) -> str:
            if check.get("unpriced") or key not in check:
                return ""
            try:
                return f"{Decimal(str(check[key])):,.2f}"
            except Exception:  # noqa: BLE001
                return ""

        total_str, subtotal_str = _fmt_amt("total"), _fmt_amt("subtotal")
        if dtype == "pack":
            sheet = printing.pack_sheet(state)
            if sheet is not None:
                return replace(sheet, total=total_str, subtotal=subtotal_str)
            ordered = [ln for ln in state.ordered_lines() if ln.active] or state.ordered_lines()
            t = ticket_for(state, ordered, station="Pack", ticket_no=1, allergens=printing.allergen_names())
            table = table_in_words(state.fields).strip()
            who = in_words(state.fields, "customer_name") or (f"Table {table}" if table else "Order")
            return PackSheet(
                order_id=state.order_id,
                lines=t.lines if t is not None else (),
                count=sum(ln.qty for ln in ordered),
                customer=who,
                allergies=t.allergies if t is not None else (),
                money=printing.money(state),
                total=total_str,
                subtotal=subtotal_str,
            )
        if dtype == "labels":
            held = bags_of(state)
            lbl = printing.bag_labels(state, max(held[-1] if held else 1, 1))
            if lbl is not None:
                return replace(lbl, total=total_str, subtotal=subtotal_str)
            table = table_in_words(state.fields).strip()
            who = in_words(state.fields, "customer_name") or (f"Table {table}" if table else "Order")
            ph = " ".join(in_words(state.fields, "phone").split())
            return BagLabels(
                order_id=state.order_id, bags=1, customer=who, phone=ph, total=total_str, subtotal=subtotal_str
            )

        ordered = state.ordered_lines()
        active = [ln for ln in ordered if ln.active]
        voided = [ln for ln in ordered if not ln.active] if not active else []
        station_names = {s["code"]: s["name"] for s in stations_out()}
        wanted_stations: list[str] = []
        if station:
            wanted_stations = [station]
        elif (profile.get("match") or {}).get("stations"):
            wanted_stations = list(profile["match"]["stations"])

        routes = None
        all_stations = {st for ln in (active or voided) for st in _line_stations(ln)}
        if wanted_stations and (set(wanted_stations) & all_stations):
            wanted_set = set(wanted_stations)
            routes = lambda st: st in wanted_set  # noqa: E731
            station_head = " + ".join(station_names.get(code, code) for code in wanted_stations)
        elif is_to_go(state.fields) and (profile.get("match") or {}).get("bag_copy") is True:
            takeout_code = printing.takeout_station() or "takeout"
            station_head = station_names.get(takeout_code, "Takeout")
        else:
            first_code = next((st for ln in (active or voided) for st in _line_stations(ln)), "")
            station_head = station_names.get(first_code, first_code or "Kitchen")

        built = ticket_for(
            state,
            active,
            voided,
            station=station_head,
            ticket_no=1,
            routes=routes,
            allergens=printing.allergen_names(),
        )
        if built is None:
            raise HTTPException(404, {"error": "no_such_order", "message": "That ticket has no dishes to preview."})
        built = replace(built, total=total_str, subtotal=subtotal_str)
        if is_to_go(state.fields):
            built = replace(built, money=printing.money(state), bag=printing.bag(state))
        return built

    def paper_for_request(
        profile: dict[str, Any],
        *,
        scenario: str | None,
        order_id: str | None,
        station: str | None,
    ) -> Ticket | Bill | PackSheet | BagLabels:
        if order_id and order_id.strip():
            return existing_paper_for(profile, order_id.strip(), station.strip() if station else None)
        foot = tuple(hub.settings.get("bill")["footer"])
        try:
            points = hub.bill_points_sample()
        except Exception:  # noqa: BLE001
            points = ()
        return sample_for_profile(profile, scenario=scenario, place=sampled()[0], foot=foot, points=points)

    @app.get("/settings/print_layouts", responses=gives(PrintLayoutsKept))
    def read_print_layouts() -> dict[str, Any]:
        """The location's ticket, bill, receipt, pack sheet and bag label profiles, with the logos, printers,
        stations, recent existing tickets/orders, field catalog and factory defaults. `restaurant` is what a
        sample says of the restaurant, each detail as `GET /settings/restaurant` gives it: the location's own,
        or, while it has said nothing of itself, a made-up one (`made_up`)."""
        return layouts_payload()

    @app.put("/settings/print_layouts", dependencies=[Depends(a_manager)], responses=gives(PrintLayoutsKept))
    def write_print_layouts(body: PrintLayoutsIn) -> dict[str, Any]:
        """A manager saves the paper profiles and logos; the next ticket or bill prints by them."""
        current = saved_layouts()
        asked = {
            "profiles": body.profiles if body.profiles is not None else current["profiles"],
            "logos": body.logos if body.logos is not None else current["logos"],
        }
        write_setting(app, "print_layouts", asked, clean_print_layouts)
        return layouts_payload()

    @app.post("/print/layouts/logo", dependencies=[Depends(a_manager)], responses=gives(LayoutLogoKept))
    def encode_layout_logo(body: EncodeLogoIn) -> dict[str, Any]:
        """Turns an uploaded image into a compact 1-bit monochrome thermal bitmap."""
        try:
            raw = base64.b64decode(body.image_b64.strip(), validate=False)
        except Exception as err:
            raise HTTPException(422, {"error": "bad_value", "message": "Image data is not valid base64."}) from err
        try:
            width, height, bits = barcodes.encode_logo(
                raw,
                max_width=body.max_width,
                max_height=body.max_height,
                dither=body.dither,
                threshold=body.threshold,
            )
        except ValueError as err:
            raise HTTPException(422, {"error": "bad_value", "message": str(err)}) from err
        clean_name = " ".join(body.name.split())[:64] or "Logo"
        return {
            "id": f"logo-{uuid.uuid4().hex[:8]}",
            "name": clean_name,
            "width": width,
            "height": height,
            "bits_b64": bits,
        }

    @app.post("/print/layouts/preview", dependencies=[Depends(a_manager)], responses=gives(LayoutPreviewed))
    def preview_print_layout(body: PreviewLayoutIn) -> dict[str, Any]:
        """Renders a sample paper or an existing ticket/order under the draft profile as `Script` pages."""
        profile, logos = checked_draft(body.profile, body.logos)
        paper = paper_for_request(
            profile,
            scenario=body.scenario,
            order_id=body.order_id,
            station=body.station,
        )
        written = render_paper_with_profile(
            paper, profile, logos=logos, dialect=SCRIPT, location=named(), place=sampled()[0]
        )
        cols = 32 if profile.get("paper_width") == "58mm" else 48
        return {"pages": pages(written), "columns": cols}

    @app.post(
        "/print/layouts/sample", status_code=202, dependencies=[Depends(a_manager)], responses=gives(SamplePrinted, 202)
    )
    def sample_print_layout(body: SampleLayoutIn) -> dict[str, Any]:
        """Prints a sample (or existing ticket/order) under the draft profile before anything is saved."""
        printing: PrintService = hub.printing
        profile, logos = checked_draft(body.profile, body.logos)
        dtype = profile["doc_type"]
        if body.printer:
            printer = printing.printer(body.printer)
        elif dtype == "bill":
            printer = printing.bill_printer()
        elif dtype in ("pack", "labels"):
            printer = printing.pack_printer()
        else:
            stations = (profile.get("match") or {}).get("stations") or ()
            printer = next((printing.printer(s) for s in stations if printing.printer(s) is not None), None)
            if printer is None:
                printer = printing.printers[0] if printing.printers else None
        if printer is None:
            raise HTTPException(409, {"error": "no_printer", "message": "No printer is set up for this location."})
        paper = paper_for_request(
            profile,
            scenario=body.scenario,
            order_id=body.order_id,
            station=body.station,
        )
        job = printing.queue(
            paper,
            printer,
            title=f"Sample · {profile['name']}",
            profile=profile,
            logos=logos,
            place=sampled()[0],
        )
        return {**job_out(job), "printed_at": printer_out(printer)}
