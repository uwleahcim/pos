"""Customizable paper profiles, atomic fields, 2D grid rows, text sizes, 2D barcodes and monochrome logos."""

from __future__ import annotations

import base64
import copy
import io
from typing import Any

import pytest
from PIL import Image, ImageDraw

from pos.printing import barcodes
from pos.printing.bill import SAMPLE, render_bill
from pos.printing.escpos import Builder
from pos.printing.labels import BagLabels, render_labels
from pos.printing.layouts import (
    FIELD_CATALOG,
    clean_print_layouts,
    clean_profile,
    default_profiles,
    is_standard_profile,
    render_bill_layout,
    render_labels_layout,
    render_pack_layout,
    render_paper_with_profile,
    render_ticket_layout,
    sample_for_profile,
    standard_elements,
    standard_field_elements,
)
from pos.printing.pack import render_pack
from pos.printing.script import clean, pages, play, reprinted
from pos.printing.star import StarBuilder
from pos.printing.ticket import DEMO, SCRIPT, render

from ..conftest import office


def _make_png_b64(width: int = 120, height: int = 60) -> str:
    img = Image.new("RGBA", (width, height), (255, 255, 255, 0))
    draw = ImageDraw.Draw(img)
    draw.rectangle((8, 8, width - 8, height - 8), outline=(0, 0, 0, 255), width=4)
    draw.ellipse((30, 14, width - 30, height - 14), fill=(20, 20, 20, 255))
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return base64.b64encode(buf.getvalue()).decode("ascii")


def _all_steps(step_list: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Flattens top-level steps and steps nested inside 2D `grid` cells for assertions."""
    out: list[dict[str, Any]] = []
    for st in step_list:
        out.append(st)
        if st.get("k") == "grid":
            for cell in st.get("cells") or ():
                out.extend(_all_steps(cell.get("steps") or []))
    return out


def _find_field_mut(elements: list[dict[str, Any]], fname: str) -> dict[str, Any]:
    for el in elements:
        if el.get("kind") == "field" and el.get("field") == fname:
            return el
        if el.get("kind") == "grid_row":
            for cell in el.get("cells") or ():
                for sub in cell.get("elements") or ():
                    if sub.get("kind") == "field" and sub.get("field") == fname:
                        return sub
    raise KeyError(fname)


def test_standard_profiles_keep_fast_path_and_legacy_composite_fields_migrate_cleanly():
    """Untouched default profiles satisfy `is_standard_profile` (preserving byte-for-byte standard rendering),
    and legacy composite field names (`delivery_info`, `header`, `order_info`, `ticket_meta`, etc.) expand
    automatically into split atomic fields."""
    for p in default_profiles():
        assert is_standard_profile(p)
        assert is_standard_profile(clean_profile(p, set()))

    ticket_def = next(p for p in default_profiles() if p["id"] == "ticket-default")
    assert render_paper_with_profile(DEMO, ticket_def, dialect=SCRIPT) == render(DEMO, dialect=SCRIPT)

    bill = sample_for_profile({"doc_type": "bill"}, scenario="unpaid")
    assert isinstance(bill, type(SAMPLE))
    bill_def = next(p for p in default_profiles() if p["id"] == "bill-default")
    assert render_paper_with_profile(bill, bill_def, dialect=SCRIPT) == render_bill(bill, dialect=SCRIPT)

    pack = sample_for_profile({"doc_type": "pack"})
    pack_def = next(p for p in default_profiles() if p["id"] == "pack-default")
    assert render_paper_with_profile(pack, pack_def, dialect=SCRIPT) == render_pack(pack, dialect=SCRIPT)

    lbl = BagLabels(order_id="0193f2a7-abcd1234", bags=2, order_no=12, customer="Linda", delivery=True)
    lbl_def = next(p for p in default_profiles() if p["id"] == "labels-default")
    assert render_paper_with_profile(lbl, lbl_def, dialect=SCRIPT) == render_labels(lbl, dialect=SCRIPT)

    # Walking layout renderers directly produces crisp 2D grid steps for side-by-side metadata & stamps
    for raw_bytes in (
        render_ticket_layout(DEMO, ticket_def, dialect=SCRIPT),
        render_bill_layout(bill, bill_def, dialect=SCRIPT),
        render_pack_layout(pack, pack_def, dialect=SCRIPT),
        render_labels_layout(lbl, lbl_def, dialect=SCRIPT),
    ):
        parsed = pages(raw_bytes)
        assert any(s.get("k") == "grid" for s in parsed[0])
        assert play(clean(parsed), Builder)
        assert play(clean(parsed), StarBuilder)

    # Legacy untouched profiles with all 17 older composite field names upgrade to standard atomic profiles!
    legacy_untouched = {
        "ticket": [
            "station_header",
            "ticket_meta",
            "order_banner",
            "promised_time",
            "payment_status",
            "table_channel",
            "server",
            "course",
            "ticket_part",
            "also_at",
            "top_rule",
            "allergies",
            "customer_note",
            "dishes",
            "bag_items",
            "bottom_rule",
            "footer_stamp",
        ],
        "bill": [
            "header",
            "order_info",
            "server_date",
            "split_note",
            "delivery_info",
            "items_rule",
            "items",
            "totals_rule",
            "subtotal_tax",
            "total_rule",
            "total",
            "payments_due",
            "loyalty_points",
            "footer",
            "footer_stamp",
        ],
        "pack": [
            "pack_header",
            "customer_banner",
            "promised_handover",
            "contact_guests",
            "notes",
            "payment_status",
            "allergies",
            "dishes",
            "bag_summary",
            "signatures",
            "footer_stamp",
        ],
        "labels": [
            "order_customer",
            "bag_index",
            "bag_name",
            "delivery_badge",
            "promised_time",
            "footer_stamp",
        ],
    }
    for dtype, legacy_names in legacy_untouched.items():
        migrated = clean_profile(
            {
                "id": f"leg-{dtype}",
                "name": f"Legacy {dtype}",
                "doc_type": dtype,
                "elements": [{"id": f"field:{fn}", "kind": "field", "field": fn} for fn in legacy_names],
            },
            set(),
        )
        assert is_standard_profile(migrated), f"Legacy untouched {dtype} did not migrate to standard_elements"

    # Customized legacy `delivery_info` and nested `subtotal_tax` preserve custom styling across split fields
    custom_legacy_bill = clean_profile(
        {
            "id": "leg-custom-bill",
            "name": "Legacy Custom Bill",
            "doc_type": "bill",
            "elements": [
                {
                    "id": "field:delivery_info",
                    "kind": "field",
                    "field": "delivery_info",
                    "enabled": False,
                    "size": "xlarge",
                    "invert": True,
                },
                {
                    "id": "g-sums",
                    "kind": "grid_row",
                    "cells": [
                        {
                            "id": "c1",
                            "flex": 6,
                            "elements": [
                                {
                                    "id": "field:subtotal_tax",
                                    "kind": "field",
                                    "field": "subtotal_tax",
                                    "size": "small",
                                    "bold": True,
                                }
                            ],
                        },
                        {
                            "id": "c2",
                            "flex": 6,
                            "elements": [{"id": "field:order_info", "kind": "field", "field": "order_info"}],
                        },
                    ],
                },
            ],
        },
        set(),
    )
    for df in ("delivery_address", "customer_phone", "delivery_note"):
        el = _find_field_mut(custom_legacy_bill["elements"], df)
        assert el["enabled"] is False and el["size"] == "xlarge" and el["invert"] is True
    for sf in ("subtotal", "discounts", "service_charges", "tax"):
        el = _find_field_mut(custom_legacy_bill["elements"], sf)
        assert el["size"] == "small" and el["bold"] is True


@pytest.mark.parametrize("sym", ["qr", "datamatrix", "pdf417"])
def test_2d_barcodes_encode_and_play_on_escpos_and_star(sym: str):
    payload = "https://pay.example/order/42?amt=36.22"
    w, h, bits = barcodes.encode_2d(sym, payload)
    assert w >= 10 and h >= 3 and bits
    pil = barcodes.unpack_to_pil(w, h, bits)
    assert pil.size == (w, h)

    b_script = Builder(dots=576)
    b_star = StarBuilder(dots=576)
    b_script.barcode_2d(payload, symbology=sym, size="large", align="center")
    b_star.barcode_2d(payload, symbology=sym, size="small", align="left")
    assert len(bytes(b_script)) > 100
    assert len(bytes(b_star)) > 100


def test_logo_encoding_dither_and_threshold_and_safety():
    raw = base64.b64decode(_make_png_b64(200, 100))
    w, h, bits_dither = barcodes.encode_logo(raw, max_width=160, max_height=80, dither=True)
    assert w == 160 and h == 80 and bits_dither
    w2, h2, bits_thresh = barcodes.encode_logo(raw, max_width=160, max_height=80, dither=False, threshold=128)
    assert (w2, h2) == (160, 80) and bits_thresh

    rebuilt = barcodes.unpack_to_pil(w, h, bits_dither)
    assert rebuilt.size == (160, 80)

    with pytest.raises(ValueError, match="empty"):
        barcodes.encode_logo(b"")
    with pytest.raises(ValueError, match="could not read"):
        barcodes.encode_logo(b"not-an-image")


def test_disabling_rearranging_resizing_and_splitting_atomic_delivery_fields():
    raw_logo = base64.b64decode(_make_png_b64(80, 40))
    lw, lh, lbits = barcodes.encode_logo(raw_logo, max_width=80, max_height=40)
    logos = [{"id": "logo-1", "name": " Crest ", "width": lw, "height": lh, "bits_b64": lbits}]

    # Customize a kitchen ticket: 58mm narrow roll, put `table_name` before `station_header` in xlarge,
    # disable `server` and `course`, hide modifiers on `dishes`, add a Data Matrix barcode at the foot.
    flat = standard_field_elements("ticket")
    by_field = {el["field"]: el for el in flat}
    by_field["server"]["enabled"] = False
    by_field["course"]["enabled"] = False
    by_field["table_name"]["size"] = "xlarge"
    by_field["dishes"]["size"] = "tall"
    by_field["dishes"]["options"]["show_modifiers"] = False

    reordered = [
        by_field["table_name"],
        by_field["station_header"],
        *[el for el in flat if el["field"] not in ("table_name", "station_header")],
        {
            "id": "bc-1",
            "kind": "barcode_2d",
            "enabled": True,
            "symbology": "datamatrix",
            "data": "ORD:{ticket_no}:{table}",
            "caption": "Table {table}",
            "size": "medium",
            "align": "center",
        },
    ]
    raw_profile = {
        "id": "ticket-custom",
        "name": "Compact Wok",
        "doc_type": "ticket",
        "paper_width": "58mm",
        "elements": reordered,
    }
    cleaned = clean_print_layouts({"profiles": [raw_profile], "logos": logos})
    prof = next(p for p in cleaned["profiles"] if p["id"] == "ticket-custom")

    script = pages(render_ticket_layout(DEMO, prof, logos=cleaned["logos"], dialect=SCRIPT))[0]
    assert script[0] == {"k": "paper", "cols": 32}
    line_texts = [s["text"] for s in script if s["k"] == "line"]
    assert line_texts.index("Table 12") < line_texts.index("WOK")
    table_step = next(s for s in script if s.get("text") == "Table 12")
    assert table_step.get("size") == "xlarge"
    assert not any("Server Amy" in t for t in line_texts)
    assert not any("Course:" in t for t in line_texts)
    assert not any("+ no peanuts" in t for t in line_texts)
    bc_step = next(s for s in script if s["k"] == "barcode")
    assert bc_step["sym"] == "datamatrix" and bc_step["data"] == "ORD:3412:12"

    rep = reprinted([script], "FIRST PRINTED WED DEC 2 7:00 PM")
    cleaned_rep = clean(rep)
    assert play(cleaned_rep, Builder)
    assert play(cleaned_rep, StarBuilder)

    # Split delivery fields (`delivery_address` vs `customer_phone` vs `delivery_note`) placed in a 2D row
    # on a Delivery bill, with `customer_phone` without label (`show_label: False`) and `delivery_note` disabled!
    bill_flat = {el["field"]: el for el in standard_field_elements("bill")}
    bill_flat["delivery_note"]["enabled"] = False
    bill_flat["customer_phone"]["options"] = {"show_label": False, "all_orders": False}
    bill_flat["customer_phone"]["align"] = "right"
    dlv_2d_els = [
        {"id": "lg-1", "kind": "logo", "enabled": True, "logo_id": "logo-1", "size": "medium", "align": "center"},
        {
            "id": "dlv-split",
            "kind": "grid_row",
            "border": "box",
            "cells": [
                {"id": "c-addr", "flex": 7, "elements": [bill_flat["delivery_address"]]},
                {"id": "c-phone", "flex": 5, "elements": [bill_flat["customer_phone"]]},
            ],
        },
        *[
            el
            for fname, el in bill_flat.items()
            if fname not in ("delivery_address", "customer_phone")
        ],
        {
            "id": "tips-1",
            "kind": "tip_guide",
            "enabled": True,
            "percents": [18, 20, 25],
            "tip_base": "before_tax",
            "tip_line": True,
            "signature_line": True,
            "size": "small",
            "align": "center",
        },
        {
            "id": "txt-1",
            "kind": "custom_text",
            "enabled": True,
            "text": "Call {phone} · Note: {delivery_note}",
            "size": "small",
            "bold": True,
            "align": "center",
        },
    ]
    dlv_prof = clean_profile(
        {"id": "bill-dlv-2d", "name": "Delivery 2D", "doc_type": "bill", "elements": dlv_2d_els},
        set(),
    )
    dlv_sample = sample_for_profile(dlv_prof, scenario="delivery")
    dlv_steps = pages(render_bill_layout(dlv_sample, dlv_prof, logos=logos, dialect=SCRIPT))[0]
    first_grid = next(s for s in dlv_steps if s.get("k") == "grid")
    assert first_grid["cells"][0]["steps"][0]["text"] == "74 Elm Street, Apt 3B, Winchester, MA 01890"
    assert first_grid["cells"][1]["steps"][0]["text"] == "(781) 555-0148"
    flat_dlv = _all_steps(dlv_steps)
    assert not any(s.get("text") == "Ring side buzzer" for s in flat_dlv)
    assert any(s.get("text") == "Call (781) 555-0148 · Note: Ring side buzzer" for s in flat_dlv)
    assert any(s.get("left") == "Delivery fee" and s.get("right") == "4.00" for s in flat_dlv)


def test_profiles_route_different_bills_receipts_and_station_tickets_via_api():
    from ..orders.test_menu_orders import payload
    from .test_other_stations import BEER, CHICKEN, kitchen, send

    c = kitchen("wok1", "bar", "takeout")
    mgr = office(c)

    initial = c.get("/settings/print_layouts").json()
    assert len(initial["profiles"]) == len(default_profiles())
    assert "ticket" in initial["catalog"]["fields"] and "bill" in initial["catalog"]["fields"]

    logo_res = c.post(
        "/print/layouts/logo",
        json={"name": "Dragon Emblem", "image_b64": _make_png_b64(100, 50), "dither": False},
        headers=mgr,
    )
    assert logo_res.status_code == 200
    logo = logo_res.json()
    assert logo["width"] > 0 and logo["bits_b64"]

    profiles = copy.deepcopy(initial["profiles"])
    guest_bill = next(p for p in profiles if p["id"] == "bill-default")
    guest_bill["elements"].append(
        {
            "id": "unpaid-msg",
            "kind": "custom_text",
            "enabled": True,
            "text": "PLEASE PAY AT REGISTER",
            "size": "normal",
            "bold": True,
            "align": "center",
        }
    )
    paid_receipt = next(p for p in profiles if p["id"] == "bill-receipt")
    paid_receipt["elements"].append(
        {
            "id": "paid-qr",
            "kind": "barcode_2d",
            "enabled": True,
            "symbology": "qr",
            "data": "https://review.example/{short_id}",
            "caption": "Review order {short_id}",
            "size": "medium",
            "align": "center",
        }
    )
    bar_station_prof = {
        "id": "ticket-bar-station",
        "name": "Bar station slip",
        "doc_type": "ticket",
        "enabled": True,
        "is_default": False,
        "paper_width": "58mm",
        "match": {
            "stations": ["bar"],
            "order_types": [],
            "ticket_kinds": [],
            "bag_copy": None,
            "payment_state": "any",
        },
        "elements": [
            {
                "id": "bar-top",
                "kind": "custom_text",
                "enabled": True,
                "text": "BAR EXPRESS",
                "size": "large",
                "bold": True,
                "invert": True,
                "align": "center",
            },
            *[
                {**el, "enabled": el.get("field") not in ("server", "course")}
                for el in standard_elements("ticket")
            ],
        ],
    }
    profiles.insert(0, bar_station_prof)

    assert c.put("/settings/print_layouts", json={"profiles": profiles, "logos": [logo]}).status_code == 401
    saved = c.put("/settings/print_layouts", json={"profiles": profiles, "logos": [logo]}, headers=mgr)
    assert saved.status_code == 200

    prev = c.post(
        "/print/layouts/preview",
        json={"profile": bar_station_prof, "logos": [logo], "scenario": "bar"},
        headers=mgr,
    )
    assert prev.status_code == 200
    assert prev.json()["columns"] == 32
    assert any(s.get("text") == "BAR EXPRESS" for s in prev.json()["pages"][0])

    samp = c.post(
        "/print/layouts/sample",
        json={"profile": paid_receipt, "logos": [logo], "scenario": "paid", "printer": "takeout"},
        headers=mgr,
    )
    assert samp.status_code == 202
    assert samp.json()["printed_at"]["id"] == "takeout"

    send(c, "order-layout-1", CHICKEN, BEER, table="9", server="Amy", guests=2, order_type="dine_in")

    log_entries = c.get("/print/log", headers=mgr).json()["prints"]
    bar_entry = next(e for e in log_entries if e["printer"] == "bar" and e["order_id"] == "order-layout-1")
    wok_entry = next(e for e in log_entries if e["printer"] == "wok1" and e["order_id"] == "order-layout-1")
    bar_paper = c.get(f"/print/log/paper?job={bar_entry['job_id']}", headers=mgr).json()["pages"][0]
    wok_paper = c.get(f"/print/log/paper?job={wok_entry['job_id']}", headers=mgr).json()["pages"][0]

    assert any(s.get("text") == "BAR EXPRESS" for s in _all_steps(bar_paper))
    assert not any("Server Amy" in str(s.get("text", "")) for s in _all_steps(bar_paper))
    assert not any(s.get("text") == "BAR EXPRESS" for s in _all_steps(wok_paper))
    assert any("Server Amy" in str(s.get("text", "")) for s in _all_steps(wok_paper))

    b1 = c.post("/orders/order-layout-1/bill", json={"printer": "takeout"}).json()
    b1_paper = c.get(f"/print/log/paper?job={b1['job_id']}", headers=mgr).json()["pages"][0]
    assert any(s.get("text") == "PLEASE PAY AT REGISTER" for s in b1_paper)
    assert not any(s.get("k") == "barcode" for s in b1_paper)

    check_total = c.get("/orders/order-layout-1/check").json()["total"]
    pay_op = [
        {
            **payload("o1-pay", "pay", 80, payment_id="pay1", method="card", amount=check_total),
            "order_id": "order-layout-1",
        }
    ]
    assert c.post("/orders/order-layout-1/ops", json=pay_op).status_code == 202
    b2 = c.post("/orders/order-layout-1/bill", json={"printer": "takeout"}).json()
    b2_paper = c.get(f"/print/log/paper?job={b2['job_id']}", headers=mgr).json()["pages"][0]
    assert any(s.get("k") == "barcode" and "review.example/layout-1" in s.get("data", "") for s in b2_paper)

    searched = c.get("/print/log?q=review.example", headers=mgr).json()["prints"]
    assert any(e["job_id"] == b2["job_id"] for e in searched)


@pytest.mark.parametrize("name", ["order_types", "stations", "ticket_kinds"])
@pytest.mark.parametrize("no_list", [True, 7, 2.5, {"dine_in": 1}, "dine_in"])
def test_what_a_profile_is_for_is_said_in_lists_and_anything_else_is_refused(name: str, no_list: Any):
    """`match` names the order types, stations and kinds of ticket a profile is for, each as a list. `true` or
    a number in place of one could not be walked, and the call that saved the layouts was answered 500 (the
    audit of 2026-12-24). A text was walked letter by letter and matched nothing. Both are refused in words."""
    from .test_other_stations import kitchen

    profile = copy.deepcopy(next(p for p in default_profiles() if not p["is_default"]))
    profile["match"] = {**profile["match"], name: no_list}
    with pytest.raises(ValueError, match=f"{name} must be a list"):
        clean_profile(profile, set())
    c = kitchen("wok1")
    profiles = c.get("/settings/print_layouts").json()["profiles"]
    mine = next(p for p in profiles if not p["is_default"])
    mine["match"] = {**mine["match"], name: no_list}
    refused = c.put("/settings/print_layouts", json={"profiles": profiles}, headers=office(c))
    assert refused.status_code == 422 and f"{name} must be a list" in refused.json()["detail"]["message"]
    assert c.get("/settings/print_layouts").json()["profiles"] != profiles  # nothing of it was kept


def test_delivery_address_qr_code_renders_maps_url_and_skips_non_delivery():
    """A QR code configured with `{maps_url}` and `{address}` encodes a Maps URL on delivery tickets,
    bills, pack sheets and bag labels, and is cleanly omitted when an order has no delivery address."""
    from .test_other_stations import CHICKEN, kitchen, send

    c = kitchen("wok1", "bar", "takeout")
    mgr = office(c)
    initial = c.get("/settings/print_layouts").json()
    profiles = copy.deepcopy(initial["profiles"])

    address_qr = {
        "id": "dlv-qr",
        "kind": "barcode_2d",
        "enabled": True,
        "symbology": "qr",
        "data": "{maps_url}",
        "caption": "Directions: {address}",
        "size": "medium",
        "align": "center",
    }
    for pid in ("ticket-delivery", "bill-default", "labels-default"):
        prof = next(p for p in profiles if p["id"] == pid)
        prof["elements"].append(copy.deepcopy(address_qr))
    next(p for p in profiles if p["id"] == "bill-delivery")["enabled"] = False

    assert c.put("/settings/print_layouts", json={"profiles": profiles, "logos": []}, headers=mgr).status_code == 200

    send(c, "order-dine", CHICKEN, table="4", server="Amy", guests=2, order_type="dine_in")
    dine_bill = c.post("/orders/order-dine/bill", json={"printer": "takeout"}).json()
    dine_steps = c.get(f"/print/log/paper?job={dine_bill['job_id']}", headers=mgr).json()["pages"][0]
    assert not any(s.get("k") == "barcode" for s in dine_steps)
    assert not any("Directions:" in str(s.get("text", "")) for s in dine_steps)

    send(
        c,
        "order-dlv",
        CHICKEN,
        order_type="takeout",
        channel="phone",
        handover="delivery",
        customer_name="Marcus Chen",
        address="74 Elm Street, Apt 3B, Winchester, MA 01890",
        order_no=88,
    )
    expected_url = "https://maps.google.com/?q=74+Elm+Street%2C+Apt+3B%2C+Winchester%2C+MA+01890"

    prints = c.get("/print/log", headers=mgr).json()["prints"]
    dlv_ticket = next(e for e in prints if e["order_id"] == "order-dlv" and e["sort"] == "ticket")
    ticket_steps = c.get(f"/print/log/paper?job={dlv_ticket['job_id']}", headers=mgr).json()["pages"][0]
    assert any(s.get("k") == "barcode" and s.get("data") == expected_url for s in ticket_steps)
    assert any(s.get("text") == "Directions: 74 Elm Street, Apt 3B, Winchester, MA 01890" for s in ticket_steps)

    dlv_bill = c.post("/orders/order-dlv/bill", json={"printer": "takeout"}).json()
    bill_steps = c.get(f"/print/log/paper?job={dlv_bill['job_id']}", headers=mgr).json()["pages"][0]
    assert any(s.get("k") == "barcode" and s.get("data") == expected_url for s in bill_steps)

    lbl_res = c.post("/orders/order-dlv/bag-labels", json={"bags": 2, "printer": "takeout"})
    assert lbl_res.status_code == 202
    lbl_pages = c.get(f"/print/log/paper?job={lbl_res.json()['job_id']}", headers=mgr).json()["pages"]
    assert len(lbl_pages) == 2
    assert any(s.get("k") == "barcode" and s.get("data") == expected_url for s in lbl_pages[0])


def test_preview_and_sample_with_existing_ticket():
    """`GET /settings/print_layouts` lists recent tickets/orders, and `/print/layouts/preview` and
    `/print/layouts/sample` render an existing order's real dishes, table/customer, phone and address."""
    from .test_other_stations import BEER, CHICKEN, kitchen, send

    c = kitchen("wok1", "bar", "takeout")
    mgr = office(c)

    send(c, "real-table-15", CHICKEN, BEER, table="15", server="Noah", guests=3, order_type="dine_in")
    send(
        c,
        "real-dlv-99",
        CHICKEN,
        order_type="takeout",
        channel="phone",
        handover="delivery",
        customer_name="Elena Rostova",
        phone="617-555-0192",
        address="25 Beacon St, Boston, MA 02108",
        order_no=99,
    )

    payload_json = c.get("/settings/print_layouts").json()
    existing = payload_json["existing_tickets"]
    ids = {e["order_id"]: e for e in existing}
    assert "real-table-15" in ids and "real-dlv-99" in ids
    assert ids["real-table-15"]["title"] == "Table 15 (3 guests)"
    assert ids["real-dlv-99"]["order_type"] == "delivery"

    profiles = {p["id"]: copy.deepcopy(p) for p in payload_json["profiles"]}
    profiles["ticket-default"]["elements"].insert(
        0,
        {
            "id": "hdr-note",
            "kind": "custom_text",
            "enabled": True,
            "text": "CUSTOM PREVIEW FOR {table}",
            "size": "large",
            "bold": True,
            "align": "center",
        },
    )

    prev_ticket = c.post(
        "/print/layouts/preview",
        json={"profile": profiles["ticket-default"], "order_id": "real-table-15"},
        headers=mgr,
    )
    assert prev_ticket.status_code == 200
    t_steps = _all_steps(prev_ticket.json()["pages"][0])
    assert any(s.get("text") == "CUSTOM PREVIEW FOR 15" for s in t_steps)
    assert any("Server Noah" in str(s.get("text", "")) for s in t_steps)

    prev_bar = c.post(
        "/print/layouts/preview",
        json={"profile": profiles["ticket-default"], "order_id": "real-table-15", "station": "bar"},
        headers=mgr,
    )
    assert prev_bar.status_code == 200

    dlv_bill_prof = profiles["bill-delivery"]
    dlv_bill_prof["elements"].append(
        {
            "id": "qr-addr",
            "kind": "barcode_2d",
            "enabled": True,
            "symbology": "qr",
            "data": "{maps_url}",
            "caption": "Deliver to {address}",
            "size": "medium",
            "align": "center",
        }
    )
    prev_bill = c.post(
        "/print/layouts/preview",
        json={"profile": dlv_bill_prof, "order_id": "real-dlv-99"},
        headers=mgr,
    )
    assert prev_bill.status_code == 200
    b_steps = _all_steps(prev_bill.json()["pages"][0])
    assert any("Elena Rostova" in str(s.get("text", "")) for s in b_steps)
    assert any("Phone 617-555-0192" == str(s.get("text", "")) for s in b_steps)
    assert any(s.get("k") == "barcode" and "25+Beacon+St" in str(s.get("data", "")) for s in b_steps)
    assert any(s.get("text") == "Deliver to 25 Beacon St, Boston, MA 02108" for s in b_steps)

    missing = c.post(
        "/print/layouts/preview",
        json={"profile": profiles["ticket-default"], "order_id": "no-such-order"},
        headers=mgr,
    )
    assert missing.status_code == 404


def test_every_field_style_and_option_across_all_document_types_works():
    """Exhaustive audit of all 85 atomic built-in fields across `ticket`, `bill`, `pack`, and `labels`,
    verifying enabled/disabled, all 5 text sizes, bold, invert, alignment, rule styles, and every field option."""
    from dataclasses import replace as dc_replace

    from pos.printing.layouts import ALIGNS, RULE_STYLES, TEXT_SIZES
    from pos.printing.ticket import Money

    assert all(is_standard_profile(p) for p in default_profiles())

    two_col_fields = {"items", "subtotal", "discounts", "service_charges", "tax", "total", "payments"}

    def scenario_for(doc_type: str, fname: str) -> str | None:
        if doc_type == "ticket":
            if fname in ("table_name", "guest_count", "course"):
                return "dine_in"
            if fname in ("delivery_address", "customer_phone", "delivery_note"):
                return "delivery"
            return "takeout"
        if doc_type == "bill":
            if fname in (
                "channel",
                "delivery_banner",
                "delivery_address",
                "customer_phone",
                "delivery_note",
                "service_charges",
            ):
                return "delivery"
            return "unpaid"
        return None

    def render_variant(doc_type: str, fname: str, target_paper, mutator) -> list[list[dict]]:
        els = standard_elements(doc_type)
        target = _find_field_mut(els, fname)
        target["enabled"] = True
        mutator(target)
        prof = clean_profile(
            {
                "id": f"{doc_type}-test",
                "name": "Test",
                "doc_type": doc_type,
                "paper_width": "80mm",
                "elements": [*els, {"id": "sp-sentinel", "kind": "spacer", "lines": 1}],
            },
            set(),
        )
        raw = render_paper_with_profile(target_paper, prof, dialect=SCRIPT)
        script = pages(raw)
        assert play(clean(script), Builder)
        assert play(clean(script), StarBuilder)
        return script

    def set_inv(el: dict, val: bool) -> None:
        el["invert"] = val
        if "options" in el and "highlight_unpaid" in el["options"]:
            el["options"] = {**el["options"], "highlight_unpaid": False}

    def set_align(el: dict, val: str) -> None:
        el["align"] = val
        if "options" in el and "highlight_unpaid" in el["options"]:
            el["options"] = {**el["options"], "highlight_unpaid": False}

    total_audited = 0
    for doc_type, specs in FIELD_CATALOG.items():
        for spec in specs:
            total_audited += 1
            fname = spec["field"]
            scen = scenario_for(doc_type, fname)
            base_prof = {"id": f"{doc_type}-audit", "name": "Audit", "doc_type": doc_type}
            paper = sample_for_profile(base_prof, scenario=scen)

            # 1. Enabled vs disabled
            on_script = render_variant(doc_type, fname, paper, lambda e: e.update(enabled=True))
            off_script = render_variant(doc_type, fname, paper, lambda e: e.update(enabled=False))
            assert on_script != off_script, f"{doc_type}.{fname}: disabling field had no effect"

            # 2. Built-in rule fields: all 4 rule styles produce distinct scripts
            if fname.endswith("_rule"):
                by_style = [
                    render_variant(
                        doc_type,
                        fname,
                        paper,
                        lambda e, st=st: e.update(options={**(e.get("options") or {}), "style": st}),
                    )
                    for st in RULE_STYLES
                ]
                for i in range(len(by_style)):
                    for j in range(i + 1, len(by_style)):
                        assert by_style[i] != by_style[j], f"{doc_type}.{fname}: rule styles {i} and {j} identical"
                continue

            # 3. All 5 text sizes produce 5 distinct scripts
            by_size = [
                render_variant(doc_type, fname, paper, lambda e, sz=sz: e.update(size=sz))
                for sz in TEXT_SIZES
            ]
            for i, sz_a in enumerate(TEXT_SIZES):
                for j in range(i + 1, len(TEXT_SIZES)):
                    sz_b = TEXT_SIZES[j]
                    assert by_size[i] != by_size[j], f"{doc_type}.{fname}: sizes {sz_a} and {sz_b} produced same output"

            # 4. Bold True vs False
            bold_on = render_variant(doc_type, fname, paper, lambda e: e.update(bold=True))
            bold_off = render_variant(doc_type, fname, paper, lambda e: e.update(bold=False))
            assert bold_on != bold_off, f"{doc_type}.{fname}: toggling bold had no effect"

            # 5. Invert True vs False
            inv_on = render_variant(doc_type, fname, paper, lambda e: set_inv(e, True))
            inv_off = render_variant(doc_type, fname, paper, lambda e: set_inv(e, False))
            assert inv_on != inv_off, f"{doc_type}.{fname}: toggling invert had no effect"

            # 6. Align left / center / right for non-two-column fields
            if fname not in two_col_fields:
                align_paper = (
                    sample_for_profile(base_prof, scenario="paid")
                    if (doc_type == "bill" and fname == "amount_due")
                    else paper
                )
                by_align = [
                    render_variant(doc_type, fname, align_paper, lambda e, al=al: set_align(e, al))
                    for al in ALIGNS
                ]
                for i, al_a in enumerate(ALIGNS):
                    for j in range(i + 1, len(ALIGNS)):
                        al_b = ALIGNS[j]
                        assert by_align[i] != by_align[j], f"{doc_type}.{fname}: aligns {al_a} and {al_b} identical"

            # 7. Every field sub-option (`show_seats`, `show_modifiers`, `show_label`, `all_orders`, etc.)
            opts_spec = spec.get("options") or {}
            for opt_key, opt_default in opts_spec.items():
                if isinstance(opt_default, bool):
                    if doc_type == "pack" and opt_key == "highlight_unpaid":
                        opt_paper = dc_replace(
                            sample_for_profile(base_prof), money=Money("NOT PAID  $245.00", owing=True)
                        )
                    elif doc_type == "bill" and fname == "customer_phone" and opt_key == "all_orders":
                        opt_paper = sample_for_profile(base_prof, scenario="unpaid")
                    else:
                        opt_paper = paper
                    opt_true = render_variant(
                        doc_type,
                        fname,
                        opt_paper,
                        lambda e, k=opt_key: e.update(options={**e["options"], k: True}),
                    )
                    opt_false = render_variant(
                        doc_type,
                        fname,
                        opt_paper,
                        lambda e, k=opt_key: e.update(options={**e["options"], k: False}),
                    )
                    assert opt_true != opt_false, (
                        f"{doc_type}.{fname}: option {opt_key} True vs False had no effect"
                    )
                elif opt_key == "mod_size":
                    by_mod_sz = [
                        render_variant(
                            doc_type,
                            fname,
                            paper,
                            lambda e, msz=msz: e.update(options={**e["options"], "mod_size": msz}),
                        )
                        for msz in TEXT_SIZES
                    ]
                    for i in range(len(TEXT_SIZES)):
                        for j in range(i + 1, len(TEXT_SIZES)):
                            assert by_mod_sz[i] != by_mod_sz[j], (
                                f"{doc_type}.{fname}: mod_size {TEXT_SIZES[i]} vs {TEXT_SIZES[j]} identical"
                            )

    assert total_audited == 94

    # 8. `tip_guide` preserves 0 percentages (`[]`) and 6 percentages, and works on tickets/pack/labels too
    for dtype in ("ticket", "bill", "pack", "labels"):
        prof_zero = clean_profile(
            {
                "id": f"{dtype}-tip0",
                "name": "Tip 0",
                "doc_type": dtype,
                "elements": [
                    *standard_elements(dtype),
                    {"id": "tg0", "kind": "tip_guide", "percents": [], "tip_line": True, "signature_line": True},
                    {"id": "ct1", "kind": "custom_text", "text": "Total=${total} Sub=${subtotal}"},
                ],
            },
            set(),
        )
        assert prof_zero["elements"][-2]["percents"] == []
        p_sample = sample_for_profile(prof_zero)
        steps_zero = pages(render_paper_with_profile(p_sample, prof_zero, dialect=SCRIPT))[0]
        assert not any("Suggested tip" in str(s.get("text", "")) for s in steps_zero)
        assert any(s.get("left") == "Tip:" for s in steps_zero)
        assert any(s.get("left") == "Sign:" for s in steps_zero)
        assert any("Total=$" in str(s.get("text", "")) and "Total=$ " not in str(s.get("text", "")) for s in steps_zero)

        prof_six = clean_profile(
            {
                "id": f"{dtype}-tip6",
                "name": "Tip 6",
                "doc_type": dtype,
                "elements": [
                    *standard_elements(dtype),
                    {"id": "tg6", "kind": "tip_guide", "percents": [15, 18, 20, 22, 25, 30]},
                ],
            },
            set(),
        )
        assert prof_six["elements"][-1]["percents"] == [15, 18, 20, 22, 25, 30]
        steps_six = pages(render_paper_with_profile(p_sample, prof_six, dialect=SCRIPT))[0]
        assert any("Suggested tip" in str(s.get("text", "")) for s in steps_six)
        assert any("30%:" in str(s.get("text", "")) for s in steps_six)


def test_2d_grid_rows_validation_compositor_collapse_and_print_log_search():
    """2D `grid_row` elements validate 1..4 columns, share built-in field uniqueness, composite crisp 1-bit
    ESC/POS and StarPRNT rasters across all borders/alignments/cell inversions, collapse empty conditional
    columns, and remain searchable and reprintable in the print log."""
    from pos.printing.escpos import GS
    from pos.printing.layouts import GRID_BORDERS, GRID_VALIGNS
    from pos.printing.log import Print, PrintLog, words_of

    from .test_other_stations import CHICKEN, kitchen, send
    from .test_printing import decode

    # 1. Validation: nested grids, >4 columns, duplicate built-in field across cell & top-level are rejected
    with pytest.raises(ValueError, match="nested"):
        clean_profile(
            {
                "id": "bad-nested",
                "name": "Bad",
                "doc_type": "bill",
                "elements": [
                    {
                        "id": "g1",
                        "kind": "grid_row",
                        "cells": [{"id": "c1", "flex": 6, "elements": [{"id": "g2", "kind": "grid_row"}]}],
                    }
                ],
            },
            set(),
        )

    with pytest.raises(ValueError, match="at most 4 columns"):
        clean_profile(
            {
                "id": "bad-5col",
                "name": "Bad 5",
                "doc_type": "bill",
                "elements": [
                    {
                        "id": "g5",
                        "kind": "grid_row",
                        "cells": [{"id": f"c{i}", "flex": 2, "elements": []} for i in range(5)],
                    }
                ],
            },
            set(),
        )

    with pytest.raises(ValueError, match="appears twice"):
        clean_profile(
            {
                "id": "bad-dup",
                "name": "Dup",
                "doc_type": "bill",
                "elements": [
                    {
                        "id": "g1",
                        "kind": "grid_row",
                        "cells": [
                            {
                                "id": "c1",
                                "flex": 6,
                                "elements": [{"id": "field:total", "kind": "field", "field": "total"}],
                            }
                        ],
                    },
                    {"id": "field:total", "kind": "field", "field": "total"},
                ],
            },
            set(),
        )

    # 2. Built-in fields inside a grid_row are NOT duplicated at the end as disabled fields
    bill_flat = {el["field"]: el for el in standard_field_elements("bill")}
    in_grid_names = {
        "restaurant_name",
        "restaurant_address",
        "restaurant_phone",
        "table_order",
        "guests_customer",
        "server",
        "subtotal",
        "discounts",
        "tax",
        "total",
        "payments",
        "amount_due",
    }
    remaining_top = [e for fname, e in bill_flat.items() if fname not in in_grid_names]
    grid_bill = clean_profile(
        {
            "id": "bill-2d",
            "name": "2D Bill",
            "doc_type": "bill",
            "paper_width": "80mm",
            "elements": [
                {
                    "id": "top-grid",
                    "kind": "grid_row",
                    "border": "grid",
                    "valign": "center",
                    "cells": [
                        {
                            "id": "hdr-left",
                            "flex": 4,
                            "invert": True,
                            "elements": [
                                {"id": "badge-txt", "kind": "custom_text", "text": "VIP Table {table}", "bold": True},
                            ],
                        },
                        {
                            "id": "hdr-right",
                            "flex": 8,
                            "elements": [
                                bill_flat["restaurant_name"],
                                bill_flat["restaurant_address"],
                                bill_flat["restaurant_phone"],
                                bill_flat["table_order"],
                                bill_flat["guests_customer"],
                                bill_flat["server"],
                            ],
                        },
                    ],
                },
                *remaining_top,
                {
                    "id": "bot-grid",
                    "kind": "grid_row",
                    "border": "box",
                    "valign": "top",
                    "cells": [
                        {
                            "id": "qr-col",
                            "flex": 5,
                            "elements": [
                                {
                                    "id": "pay-qr",
                                    "kind": "barcode_2d",
                                    "symbology": "qr",
                                    "data": "https://pay.pos.local/{order_id}?due={due}",
                                    "caption": "Scan to pay",
                                    "size": "medium",
                                }
                            ],
                        },
                        {
                            "id": "tot-col",
                            "flex": 7,
                            "elements": [
                                bill_flat["subtotal"],
                                bill_flat["discounts"],
                                bill_flat["tax"],
                                bill_flat["total"],
                                bill_flat["payments"],
                                bill_flat["amount_due"],
                            ],
                        },
                    ],
                },
            ],
        },
        set(),
    )
    assert not is_standard_profile(grid_bill)
    top_fields = [e["field"] for e in grid_bill["elements"] if e["kind"] == "field"]
    assert not (set(top_fields) & in_grid_names)

    sample_bill = sample_for_profile(grid_bill, scenario="unpaid")
    script = pages(render_paper_with_profile(sample_bill, grid_bill, dialect=SCRIPT))
    grid_steps = [s for s in script[0] if s.get("k") == "grid"]
    assert len(grid_steps) == 2
    assert grid_steps[0]["border"] == "grid"
    assert grid_steps[0]["valign"] == "center"
    assert grid_steps[0]["cells"][0]["invert"] is True

    # 3. ESC/POS and StarPRNT rasters across all border modes, valigns, 3- & 4-column rows, and 58mm paper
    esc_bytes = render_paper_with_profile(sample_bill, grid_bill, dialect="escpos")
    star_bytes = render_paper_with_profile(sample_bill, grid_bill, dialect="star")
    assert GS + b"v0\x00" in esc_bytes
    decoded_esc = decode(esc_bytes)
    assert len(decoded_esc.images) >= 2
    assert all(img[0] == 576 and img[1] > 16 for img in decoded_esc.images)
    assert b"\x1b*rA" in star_bytes
    assert play(clean(script), Builder) == esc_bytes or len(play(clean(script), Builder)) > 200
    assert len(play(reprinted(script, "first printed 6:42 PM"), StarBuilder)) > 200

    rasters_by_border = {}
    for b_mode in GRID_BORDERS:
        p_var = copy.deepcopy(grid_bill)
        p_var["elements"][0]["border"] = b_mode
        rasters_by_border[b_mode] = render_paper_with_profile(sample_bill, p_var, dialect="escpos")
    assert len(set(rasters_by_border.values())) == len(GRID_BORDERS)

    rasters_by_valign = {}
    for v_mode in GRID_VALIGNS:
        p_var = copy.deepcopy(grid_bill)
        p_var["elements"][-1]["valign"] = v_mode
        rasters_by_valign[v_mode] = render_paper_with_profile(sample_bill, p_var, dialect="escpos")
    assert len(set(rasters_by_valign.values())) == len(GRID_VALIGNS)

    # 4-column row on 58mm narrow paper renders cleanly without clipping errors
    four_col_58 = clean_profile(
        {
            "id": "lbl-4col",
            "name": "4-col label",
            "doc_type": "labels",
            "paper_width": "58mm",
            "elements": [
                {
                    "id": "g4",
                    "kind": "grid_row",
                    "border": "top_bottom",
                    "cells": [
                        {"id": "c1", "flex": 3, "elements": [{"id": "t1", "kind": "custom_text", "text": "A"}]},
                        {"id": "c2", "flex": 3, "elements": [{"id": "t2", "kind": "custom_text", "text": "B"}]},
                        {"id": "c3", "flex": 3, "elements": [{"id": "t3", "kind": "custom_text", "text": "C"}]},
                        {"id": "c4", "flex": 3, "elements": [{"id": "t4", "kind": "custom_text", "text": "D"}]},
                    ],
                }
            ],
        },
        set(),
    )
    lbl_sample = sample_for_profile(four_col_58)
    lbl_esc = render_paper_with_profile(lbl_sample, four_col_58, dialect="escpos")
    assert all(img[0] == 384 for img in decode(lbl_esc).images)

    # 4. `collapse_empty`: Delivery QR + `delivery_address` column collapses on dine-in and stays on delivery
    t_flat = {el["field"]: el for el in standard_field_elements("ticket")}
    t_flat["delivery_address"]["enabled"] = True
    dlv_grid_ticket = clean_profile(
        {
            "id": "ticket-dlv-grid",
            "name": "Delivery Grid",
            "doc_type": "ticket",
            "elements": [
                {
                    "id": "dlv-row",
                    "kind": "grid_row",
                    "collapse_empty": True,
                    "cells": [
                        {
                            "id": "qr-c",
                            "flex": 4,
                            "elements": [
                                {"id": "dqr", "kind": "barcode_2d", "data": "{maps_url}", "caption": "Map"},
                                t_flat["delivery_address"],
                            ],
                        },
                        {
                            "id": "info-c",
                            "flex": 8,
                            "elements": [
                                t_flat["station_header"],
                                t_flat["server"],
                            ],
                        },
                    ],
                },
                *[
                    e
                    for fname, e in t_flat.items()
                    if fname not in ("delivery_address", "station_header", "server")
                ],
            ],
        },
        set(),
    )
    dlv_paper = sample_for_profile(dlv_grid_ticket, scenario="delivery")
    dine_paper = sample_for_profile(dlv_grid_ticket, scenario="dine_in")
    dlv_grid = next(
        s for s in pages(render_paper_with_profile(dlv_paper, dlv_grid_ticket, dialect=SCRIPT))[0] if s["k"] == "grid"
    )
    dine_grid = next(
        s for s in pages(render_paper_with_profile(dine_paper, dlv_grid_ticket, dialect=SCRIPT))[0] if s["k"] == "grid"
    )
    assert len(dlv_grid["cells"]) == 2
    assert len(dine_grid["cells"]) == 1  # QR + delivery_address column collapsed automatically on dine-in

    no_collapse = copy.deepcopy(dlv_grid_ticket)
    no_collapse["elements"][0]["collapse_empty"] = False
    dine_fixed = next(
        s for s in pages(render_paper_with_profile(dine_paper, no_collapse, dialect=SCRIPT))[0] if s["k"] == "grid"
    )
    assert len(dine_fixed["cells"]) == 2
    assert dine_fixed["cells"][0]["steps"] == []

    # 5. Print log `words_of` indexes text, two-column amounts, and barcode URLs inside 2D grid cells
    entry = Print(job_id="j-2d", at_ms=1000, printer="p1", name="Front", address="10.0.0.1", sort="bill")
    indexed = words_of(entry, script)
    assert "Golden Dragon Kitchen" in indexed
    assert "TOTAL $36.22" in indexed
    assert "https://pay.pos.local/" in indexed

    log = PrintLog()
    log.add(entry, script)
    assert [e.job_id for e in log.list(q="36.22")] == ["j-2d"]
    assert [e.job_id for e in log.list(q="pay.pos.local")] == ["j-2d"]
    assert [e.job_id for e in log.list(q="VIP Table 12")] == ["j-2d"]

    # Save 2D grid layout via HTTP API and print an order through the hub
    c = kitchen("wok1")
    mgr = office(c)
    payload = c.get("/settings/print_layouts").json()
    profs = payload["profiles"]
    for p in profs:
        if p["id"] == "ticket-default":
            p["elements"] = dlv_grid_ticket["elements"]
    saved_resp = c.put("/settings/print_layouts", json={"profiles": profs, "logos": []}, headers=mgr)
    assert saved_resp.status_code == 200
    send(c, "grid-order-1", CHICKEN, table="21", server="Clara", order_type="dine_in")
    found_log = c.get("/print/log?q=Server+Clara", headers=mgr).json()
    assert len(found_log["prints"]) == 1


def test_medium_text_size_scales_between_normal_and_large():
    """`medium` (~1.4x, 36px) sits proportionally between `normal` (26px) and `large` (48px) on ESC/POS,
    StarPRNT, two-column rows, and Script steps."""
    from pos.printing.layouts import TEXT_SIZES

    from .test_printing import decode

    assert TEXT_SIZES == ("small", "normal", "medium", "tall", "large", "xlarge")

    heights = {}
    col_heights = {}
    for sz in ("small", "normal", "medium", "large", "xlarge"):
        sb = StarBuilder(dots=576)
        sb.line("Order #42  Marcus Chen", size=sz, bold=True)
        heights[sz] = sb._strips[0].height

        cb = StarBuilder(dots=576)
        cb.columns("Subtotal", "81.85", size=sz)
        col_heights[sz] = cb._strips[0].height

    assert heights["small"] < heights["normal"] < heights["medium"] < heights["large"] < heights["xlarge"]
    assert col_heights["small"] < col_heights["normal"] < col_heights["medium"] < col_heights["large"]

    eb = Builder(dots=576)
    eb.line("Order #42  Marcus Chen", size="medium", bold=True)
    eb.columns("Subtotal", "81.85", size="medium")
    imgs = decode(bytes(eb)).images
    assert len(imgs) == 2
    assert imgs[0][0] == 576 and heights["normal"] < imgs[0][1] < heights["large"]
    assert imgs[1][0] == 576 and col_heights["normal"] < imgs[1][1] < col_heights["large"]


def test_bounding_box_outlines_margins_nesting_collapse_and_log_search():
    """`box` elements validate divider-matching outline styles (`solid`, `dashed`, `double`, `stars`, `none`)
    and outer margins (`0..96` dots), shrink printable width inside the box, compose with `grid_row`s, auto-hide
    when empty, and index nested text/barcodes in the print log."""
    from pos.printing.layouts import BOX_STYLES
    from pos.printing.log import Print, PrintLog, words_of

    from .test_printing import decode

    assert BOX_STYLES == ("solid", "dashed", "double", "stars", "none")

    # 1. Validation: nested box inside box, out-of-range margin, unknown style, and duplicate fields are rejected
    with pytest.raises(ValueError, match="nested"):
        clean_profile(
            {
                "id": "bad-box-nest",
                "name": "Bad Box",
                "doc_type": "bill",
                "elements": [
                    {
                        "id": "b1",
                        "kind": "box",
                        "elements": [{"id": "b2", "kind": "box", "elements": []}],
                    }
                ],
            },
            set(),
        )

    with pytest.raises(ValueError, match="margin must be between 0 and 96"):
        clean_profile(
            {
                "id": "bad-box-margin",
                "name": "Bad Margin",
                "doc_type": "bill",
                "elements": [{"id": "b1", "kind": "box", "margin": 120, "elements": []}],
            },
            set(),
        )

    with pytest.raises(ValueError, match="style must be one of"):
        clean_profile(
            {
                "id": "bad-box-style",
                "name": "Bad Style",
                "doc_type": "bill",
                "elements": [{"id": "b1", "kind": "box", "style": "zigzag", "elements": []}],
            },
            set(),
        )

    with pytest.raises(ValueError, match="appears twice"):
        clean_profile(
            {
                "id": "bad-box-dup",
                "name": "Bad Dup",
                "doc_type": "bill",
                "elements": [
                    {
                        "id": "b1",
                        "kind": "box",
                        "elements": [{"id": "field:total", "kind": "field", "field": "total"}],
                    },
                    {"id": "field:total", "kind": "field", "field": "total"},
                ],
            },
            set(),
        )

    # 2. All 5 outline styles + invert produce crisp, distinct ESC/POS and StarPRNT rasters
    rasters_by_style: dict[str, bytes] = {}
    sample_steps = [
        {"k": "line", "text": "DELIVERY GROUP", "bold": True, "center": True},
        {"k": "cols", "left": "Subtotal", "right": "81.85"},
    ]
    for st in BOX_STYLES:
        eb = Builder(dots=576)
        eb.box(sample_steps, style=st, margin=16, padding=12)
        esc_bytes = bytes(eb)
        imgs = decode(esc_bytes).images
        assert len(imgs) == 1 and imgs[0][0] == 576 and imgs[0][1] > 40
        rasters_by_style[st] = esc_bytes

        sb = StarBuilder(dots=576)
        sb.box(sample_steps, style=st, margin=16, padding=12)
        assert len(sb._strips) == 1 and sb._strips[0].size == imgs[0]

    assert len(set(rasters_by_style.values())) == len(BOX_STYLES)

    eb_inv = Builder(dots=576)
    eb_inv.box(sample_steps, style="double", margin=20, padding=12, invert=True)
    assert bytes(eb_inv) != rasters_by_style["double"]

    # 3. Increasing outer `margin` moves the box outline inward AND shrinks inner printable width (wrapping text!)
    long_line = [{"k": "line", "text": "Leave order inside side sunroom by the blue planter and text on arrival"}]
    heights_by_margin: dict[int, int] = {}
    leftmost_ink: dict[int, int] = {}
    for m in (0, 36, 84):
        sb = StarBuilder(dots=576)
        sb.box(long_line, style="solid", margin=m, padding=12)
        strip = sb._strips[0]
        heights_by_margin[m] = strip.height
        # Find leftmost black pixel (`0` in mode "1") across all rows of the composited strip
        min_x = min(x for y in range(strip.height) for x in range(strip.width) if strip.getpixel((x, y)) == 0)
        leftmost_ink[m] = min_x

    assert leftmost_ink[0] == 0
    assert leftmost_ink[36] == 36
    assert leftmost_ink[84] == 84
    # Narrower printable space inside margin=84 wraps the long instruction onto more lines -> taller box!
    assert heights_by_margin[84] > heights_by_margin[0]

    # 4. Profile with a `box` containing a 2D `grid_row`, fields, and QR code + conditional auto-collapse + log search
    bill_flat = {el["field"]: el for el in standard_field_elements("bill")}
    boxed_names = {"delivery_banner", "delivery_address", "customer_phone", "delivery_note"}
    totals_boxed = {"subtotal", "discounts", "service_charges", "tax", "total", "amount_due"}
    rest_bill = [e for fname, e in bill_flat.items() if fname not in (boxed_names | totals_boxed)]

    boxed_bill = clean_profile(
        {
            "id": "bill-boxed",
            "name": "Boxed Bill",
            "doc_type": "bill",
            "elements": [
                {
                    "id": "dlv-box",
                    "kind": "box",
                    "style": "stars",
                    "margin": 24,
                    "padding": 12,
                    "collapse_empty": True,
                    "elements": [
                        bill_flat["delivery_banner"],
                        {
                            "id": "dlv-inner-grid",
                            "kind": "grid_row",
                            "cells": [
                                {"id": "dc1", "flex": 7, "elements": [bill_flat["delivery_address"]]},
                                {"id": "dc2", "flex": 5, "elements": [bill_flat["customer_phone"]]},
                            ],
                        },
                        bill_flat["delivery_note"],
                    ],
                },
                *rest_bill,
                {
                    "id": "totals-box",
                    "kind": "box",
                    "style": "double",
                    "margin": 16,
                    "padding": 12,
                    "elements": [
                        bill_flat["subtotal"],
                        bill_flat["discounts"],
                        bill_flat["service_charges"],
                        bill_flat["tax"],
                        bill_flat["total"],
                        bill_flat["amount_due"],
                        {
                            "id": "box-qr",
                            "kind": "barcode_2d",
                            "symbology": "qr",
                            "data": "https://pay.pos.local/{order_id}",
                        },
                    ],
                },
            ],
        },
        set(),
    )
    # Built-in fields inside `dlv-box` and `totals-box` are NOT duplicated as disabled top-level fields
    top_field_names = {e["field"] for e in boxed_bill["elements"] if e["kind"] == "field"}
    assert not (top_field_names & (boxed_names | totals_boxed))

    dlv_bill = sample_for_profile(boxed_bill, scenario="delivery")
    dine_bill = sample_for_profile(boxed_bill, scenario="unpaid")

    dlv_script = pages(render_paper_with_profile(dlv_bill, boxed_bill, dialect=SCRIPT))
    dine_script = pages(render_paper_with_profile(dine_bill, boxed_bill, dialect=SCRIPT))

    dlv_boxes = [s for s in dlv_script[0] if s["k"] == "box"]
    dine_boxes = [s for s in dine_script[0] if s["k"] == "box"]
    assert len(dlv_boxes) == 2  # both delivery box (stars) and totals box (double) render on delivery check
    assert dlv_boxes[0]["style"] == "stars" and dlv_boxes[0]["margin"] == 24
    assert any(sub["k"] == "grid" for sub in dlv_boxes[0]["steps"])
    assert len(dine_boxes) == 1  # delivery box auto-collapsed on dine-in check!
    assert dine_boxes[0]["style"] == "double"

    # Replay script to ESC/POS and StarPRNT and verify PrintLog search indexes words inside `box`
    assert len(play(dlv_script, lambda: Builder(dots=576))) > 400
    assert len(play(dlv_script, lambda: StarBuilder(dots=576))) > 400

    entry = Print(job_id="j-box", at_ms=2000, printer="p1", name="Front", address="10.0.0.1", sort="bill")
    indexed = words_of(entry, dlv_script)
    assert "74 Elm Street" in indexed
    assert "TOTAL $40.22" in indexed
    assert "https://pay.pos.local/" in indexed

    log = PrintLog()
    log.add(entry, dlv_script)
    assert [e.job_id for e in log.list(q="74 Elm Street")] == ["j-box"]
    assert [e.job_id for e in log.list(q="40.22")] == ["j-box"]




def test_a_field_that_sets_itself_off_does_not_do_so_inside_a_row_or_a_box():
    """By itself the delivery banner has a rule over it, and "Packed by" and "Checked by" a line fed before
    them. In a cell of a row or in a box they have neither: the row or the box sets them off. The line to
    sign on is thirty long, or what the paper, the cell or the box leaves of a line once the words are on it:
    twenty on the narrow roll, twelve in half a row. The renderer asked its builder both things under names
    no builder had, so it drew these three as anywhere else and ran 41 letters over a paper 32 wide."""
    from .fake_printer import decode

    def field(doc_type: str, name: str) -> dict[str, Any]:
        return next(copy.deepcopy(f) for f in standard_field_elements(doc_type) if f.get("field") == name)

    def row(*cells: dict[str, Any]) -> dict[str, Any]:
        return {
            "id": "row",
            "kind": "grid_row",
            "cells": [{"id": f"cell-{nth}", "flex": 6, "elements": [el]} for nth, el in enumerate(cells)],
        }

    def box(*elements: dict[str, Any]) -> dict[str, Any]:
        return {"id": "box", "kind": "box", "style": "solid", "elements": list(elements)}

    def within(step: dict[str, Any]) -> list[dict[str, Any]]:
        """The steps inside a row (cell after cell) or a box."""
        return [s for cell in step.get("cells", ()) for s in cell["steps"]] + list(step.get("steps", ()))

    def drawn(doc_type: str, elements: list[dict[str, Any]], **how: Any) -> list[dict[str, Any]]:
        base = next(p for p in default_profiles() if p["id"] == f"{doc_type}-default")
        profile = clean_profile({**base, **how, "elements": elements}, set())
        paper = sample_for_profile(profile, scenario="delivery" if doc_type == "bill" else None)
        (page,) = pages(render_paper_with_profile(paper, profile, dialect=SCRIPT))
        return [step for step in page if step["k"] != "paper"]

    banner = field("bill", "delivery_banner")
    packed, checked = field("pack", "packed_by"), field("pack", "checked_by")

    # by itself: the rule, the line fed, and thirty to sign on
    assert [s["k"] for s in drawn("bill", [banner])] == ["rule", "line", "feed", "cut"]
    alone = drawn("pack", [packed, checked])
    assert [s["k"] for s in alone] == ["feed", "line", "feed", "line", "feed", "cut"]
    assert [s["text"] for s in alone if s["k"] == "line"] == ["Packed by  " + "_" * 30, "Checked by " + "_" * 30]

    # in a row and in a box: only the words
    side = {"id": "beside", "kind": "custom_text", "text": "beside"}
    in_row, in_box = drawn("bill", [row(banner, side)])[0], drawn("bill", [box(banner)])[0]
    assert (in_row["k"], in_box["k"]) == ("grid", "box")
    assert [(s["k"], s["text"]) for s in within(in_row)] == [("line", "DELIVERY"), ("line", "beside")]
    assert [(s["k"], s["text"]) for s in within(in_box)] == [("line", "DELIVERY")]
    in_row, in_box = drawn("pack", [row(packed, checked)])[0], drawn("pack", [box(packed, checked)])[0]
    assert (in_row["k"], in_box["k"]) == ("grid", "box")
    # (half the paper holds 24 letters, and this box has room for all thirty)
    assert [(s["k"], s["text"]) for s in within(in_row)] == [
        ("line", "Packed by  " + "_" * 12),
        ("line", "Checked by " + "_" * 12),
    ]
    assert [(s["k"], s["text"]) for s in within(in_box)] == [
        ("line", "Packed by  " + "_" * 30),
        ("line", "Checked by " + "_" * 30),
    ]

    # on the narrow roll the words and the line are one line of the paper, in the sample and on the printer
    narrow = drawn("pack", [packed, checked], paper_width="58mm")
    assert [s["text"] for s in narrow if s["k"] == "line"] == ["Packed by  " + "_" * 20, "Checked by " + "_" * 20]
    base = next(p for p in default_profiles() if p["id"] == "pack-default")
    profile = clean_profile({**base, "paper_width": "58mm", "elements": [packed, checked]}, set())
    printed = decode(render_paper_with_profile(sample_for_profile(profile), profile))
    assert [words for words in printed.text if words] == ["Packed by  " + "_" * 20, "Checked by " + "_" * 20]


def test_a_bill_suggests_the_tip_the_guests_display_suggests():
    """Both say what a percentage of the check comes to, to the cent, a half going up as every amount on a
    check does (`pos.money.cents`). The paper's tip guide left the rounding to Python's formatting, which
    takes a half to the even cent: a quarter of 62.50 was 15.62 on the bill and 15.63 on the screen turned to
    the guest, on the same check."""
    from dataclasses import replace

    from pos.guest_display import tips_of

    for base, amounts in (("before_tax", {"subtotal": "62.50", "total": "66.41"}), ("after_tax", {"total": "31.78"})):
        check = {"subtotal": "0", "discount_total": "0", **amounts}
        rules = {"tips": True, "tip_percents": [15, 18, 20, 25], "tip_base": base}
        shown = tips_of(check, rules)
        assert shown is not None and shown["base"] == base
        on_the_screen = "   ".join(f"{row['percent']}%: ${row['amount']}" for row in shown["rows"])

        guide = {"id": "tips", "kind": "tip_guide", "percents": rules["tip_percents"], "tip_base": base}
        profile = clean_profile({"id": "bill-tips", "name": "Tips", "doc_type": "bill", "elements": [guide]}, set())
        bill = replace(SAMPLE, subtotal=check["subtotal"], total=check["total"])
        (page,) = pages(render_paper_with_profile(bill, profile, dialect=SCRIPT))
        on_the_paper = [s["text"] for s in page if s["k"] == "line"]
        assert on_the_paper == ["Suggested tip", on_the_screen]
        assert on_the_screen.endswith("25%: $15.63" if base == "before_tax" else "25%: $7.95")  # the half goes up


    # a round-up says the same on both: the total it comes to and the tip, of the total with tax
    check = {"subtotal": "62.50", "discount_total": "0", "total": "66.41"}
    shown = tips_of(check, {"tips": True, "tip_percents": [18], "tip_round_ups": [1, 5, 10], "tip_base": "before_tax"})
    assert shown is not None
    ups = [row for row in shown["rows"] if row.get("round_up")]
    on_the_screen = "   ".join(f"To ${row['to'][:-3]}: ${row['amount']}" for row in ups)
    assert on_the_screen == "To $67: $0.59   To $70: $3.59"  # the next $5 and the next $10 are both 70
    guide = {"id": "tips", "kind": "tip_guide", "percents": [18], "round_ups": [1, 5, 10], "tip_base": "before_tax"}
    profile = clean_profile({"id": "bill-tips", "name": "Tips", "doc_type": "bill", "elements": [guide]}, set())
    bill = replace(SAMPLE, subtotal="62.50", total="66.41")
    (page,) = pages(render_paper_with_profile(bill, profile, dialect=SCRIPT))
    assert [s["text"] for s in page if s["k"] == "line"] == ["Suggested tip", "18%: $11.25", on_the_screen]
    # round-ups alone, with no percentage: the heading and the round-ups
    guide = {**guide, "percents": [], "round_ups": [10]}
    profile = clean_profile({"id": "bill-tips", "name": "Tips", "doc_type": "bill", "elements": [guide]}, set())
    bill = replace(SAMPLE, subtotal="62.50", total="66.41")
    (page,) = pages(render_paper_with_profile(bill, profile, dialect=SCRIPT))
    assert [s["text"] for s in page if s["k"] == "line"][:2] == ["Suggested tip", "To $70: $3.59"]
    try:
        clean_profile({"id": "x", "name": "X", "doc_type": "bill", "elements": [{**guide, "round_ups": [3]}]}, set())
    except ValueError:
        pass
    else:
        raise AssertionError("a round-up to the next $3 was let through")
