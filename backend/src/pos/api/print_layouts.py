"""Customizable paper layouts on the wire: reading and saving profiles and logos, encoding an uploaded logo
for thermal paper, previewing a draft profile on screen (`PaperView`), and printing a sample on paper.

- `GET /settings/print_layouts`: the saved `profiles` and `logos`, with the printers, stations, field catalog
  and factory defaults for the editor.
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
from typing import Any

from fastapi import FastAPI, Header, HTTPException
from pydantic import BaseModel, Field

from ..menu.service import MenuService
from ..printing import barcodes
from ..printing.barcodes import LOGO_MAX_HEIGHT, LOGO_MAX_WIDTH
from ..printing.layouts import (
    catalog_json,
    clean_logo_entry,
    clean_print_layouts,
    clean_profile,
    default_profiles,
    render_paper_with_profile,
    sample_for_profile,
)
from ..printing.script import pages
from ..printing.service import Printer, PrintService
from ..printing.ticket import SCRIPT
from ..settings import SettingStore
from .auth import manager_from
from .bills import bill_head
from .printing import job_out
from .settings import write_setting


class PrintLayoutsIn(BaseModel):
    profiles: list[dict[str, Any]] | None = None
    logos: list[dict[str, Any]] | None = None


class EncodeLogoIn(BaseModel):
    name: str = Field("Logo", max_length=64)
    image_b64: str = Field(max_length=3_000_000)
    max_width: int = Field(280, ge=32, le=LOGO_MAX_WIDTH)
    max_height: int = Field(160, ge=24, le=LOGO_MAX_HEIGHT)
    dither: bool = True
    threshold: int = Field(160, ge=16, le=240)


class PreviewLayoutIn(BaseModel):
    profile: dict[str, Any]
    logos: list[dict[str, Any]] | None = None
    scenario: str | None = Field(None, max_length=32)


class SampleLayoutIn(BaseModel):
    profile: dict[str, Any]
    logos: list[dict[str, Any]] | None = None
    scenario: str | None = Field(None, max_length=32)
    printer: str | None = Field(None, max_length=64)


def add_print_layouts(app: FastAPI) -> None:
    """Wires `print_layouts` into `PrintService` and adds `/settings/print_layouts` and `/print/layouts/*`."""
    app.state.printing.layouts = lambda: app.state.settings.get("print_layouts")
    app.state.printing.location_name = lambda: str(getattr(app.state, "location", "") or "")

    def printer_out(printer: Printer) -> dict[str, str]:
        return {"id": printer.id, "name": app.state.printing.head(printer)}

    def stations_out() -> list[dict[str, str]]:
        menu: MenuService = app.state.menu
        defs = menu.defs
        return [
            {"code": code, "name": defs.localizer.text(st.names, "en")}
            for code, st in defs.stations.items()
        ]

    def layouts_payload() -> dict[str, Any]:
        printing: PrintService = app.state.printing
        saved = app.state.settings.get("print_layouts")
        return {
            "profiles": saved["profiles"],
            "logos": saved["logos"],
            "printers": [printer_out(p) for p in printing.printers],
            "stations": stations_out(),
            "catalog": catalog_json(),
            "defaults": default_profiles(),
        }

    def checked_draft(
        raw_profile: dict[str, Any], raw_logos: list[dict[str, Any]] | None
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        try:
            profile = clean_profile(raw_profile, set())
            source_logos = raw_logos if raw_logos is not None else app.state.settings.get("print_layouts")["logos"]
            logos = [clean_logo_entry(item) for item in source_logos[:16]]
            return profile, logos
        except ValueError as err:
            raise HTTPException(422, {"error": "bad_value", "message": str(err)}) from err

    def sample_paper_for(profile: dict[str, Any], scenario: str | None):
        bill_setting = app.state.settings.get("bill")
        head = bill_head(app, bill_setting)
        foot = tuple(bill_setting["footer"])
        try:
            points = app.state.bill_points_sample()
        except Exception:  # noqa: BLE001
            points = ()
        return sample_for_profile(profile, scenario=scenario, head=head, foot=foot, points=points)

    @app.get("/settings/print_layouts")
    def read_print_layouts() -> dict[str, Any]:
        """The location's ticket, bill, receipt, pack sheet and bag label profiles, with the logos, printers,
        stations, field catalog and factory defaults."""
        return layouts_payload()

    @app.put("/settings/print_layouts")
    def write_print_layouts(body: PrintLayoutsIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """A manager saves the paper profiles and logos; the next ticket or bill prints by them."""
        manager_from(app.state.tokens, authorization)
        settings: SettingStore = app.state.settings
        current = settings.get("print_layouts")
        asked = {
            "profiles": body.profiles if body.profiles is not None else current["profiles"],
            "logos": body.logos if body.logos is not None else current["logos"],
        }
        write_setting(app, "print_layouts", asked, clean_print_layouts)
        return layouts_payload()

    @app.post("/print/layouts/logo")
    def encode_layout_logo(body: EncodeLogoIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """Turns an uploaded image into a compact 1-bit monochrome thermal bitmap."""
        manager_from(app.state.tokens, authorization)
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

    @app.post("/print/layouts/preview")
    def preview_print_layout(body: PreviewLayoutIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """Renders a sample paper under the draft profile as `Script` pages for `PaperView`."""
        manager_from(app.state.tokens, authorization)
        profile, logos = checked_draft(body.profile, body.logos)
        sample = sample_paper_for(profile, body.scenario)
        loc = str(getattr(app.state, "location", "") or "")
        written = render_paper_with_profile(sample, profile, logos=logos, dialect=SCRIPT, location=loc)
        cols = 32 if profile.get("paper_width") == "58mm" else 48
        return {"pages": pages(written), "columns": cols}

    @app.post("/print/layouts/sample", status_code=202)
    def sample_print_layout(body: SampleLayoutIn, authorization: str | None = Header(None)) -> dict[str, Any]:
        """Prints a sample of the draft profile on a printer before anything is saved."""
        manager_from(app.state.tokens, authorization)
        printing: PrintService = app.state.printing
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
        sample = sample_paper_for(profile, body.scenario)
        job = printing.queue(
            sample,
            printer,
            title=f"Sample · {profile['name']}",
            profile=profile,
            logos=logos,
        )
        return {**job_out(job), "printed_at": printer_out(printer)}
