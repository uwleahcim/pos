"""A layout as a manager saved it, checked and brought to today's fields (part of `pos.printing.layouts`).

`clean_print_layouts` is what a saved `print_layouts` setting goes through: every profile
(`clean_profile`), every element (`clean_element`) and every logo (`clean_logo_entry`) is held to the
catalog's words and limits, and a `ValueError` says what is wrong. A profile saved before a built-in field
became several still names the old one: `_expand_legacy_elements` puts the new ones where it stood as a
profile is cleaned, and `upgraded_layouts` does the same for what is already saved (`SPLIT_SINCE`), and
gives a saved field the options it has gained since.
"""

from __future__ import annotations

import base64
import copy
import re
from collections.abc import Mapping, Sequence
from typing import Any

from ...money import ROUND_UP_STEPS
from .. import barcodes, sizes
from ..script import BOX_STYLES, GRID_BORDERS, GRID_VALIGNS
from .catalog import (
    ALIGNS,
    DISH_LANGUAGES,
    DOC_TYPES,
    ELEMENT_KINDS,
    FIELD_CATALOG,
    GRAPHIC_SIZES,
    MAX_BOX_ELEMENTS,
    MAX_CELL_ELEMENTS,
    MAX_CELLS_PER_ROW,
    MAX_ELEMENTS,
    MAX_LOGO_B64,
    MAX_LOGOS,
    MAX_PROFILES,
    MAX_TEXT_LEN,
    ORDER_TYPES,
    PAPER_WIDTHS,
    PAYMENT_STATES,
    RULE_STYLES,
    TICKET_KINDS,
)
from .defaults import default_profiles, empty_match, make_grid_group, standard_elements, standard_field_elements

# Legacy composite field migration & validation (`clean_print_layouts`) -------------------------------------

_SLUG = re.compile(r"^[a-zA-Z0-9][a-zA-Z0-9_.:-]{0,63}$")

RESTAURANT_DETAILS = (
    "restaurant_address",
    "restaurant_phone",
    "restaurant_fax",
    "restaurant_email",
    "restaurant_website",
    "restaurant_hours",
)
"""The fields that took the place of a bill's one "Restaurant address & phone" field (`restaurant_details`),
in the order they stand under the name."""

SPLIT_SINCE: dict[str, frozenset[str]] = {"bill": frozenset({"restaurant_details"})}
"""Fields a saved profile may still name although each has since become several: by document type, what
`upgraded_layouts` looks for."""

_LEGACY_HORIZONTAL_GROUPS: dict[tuple[str, str], tuple[str, tuple[tuple[str, int], ...], str, bool]] = {
    ("ticket", "ticket_meta"): (
        "grid:ticket_meta",
        (("ticket_number", 3), ("order_type", 5), ("ticket_time", 4)),
        "normal",
        False,
    ),
    ("ticket", "order_banner"): ("grid:order_banner", (("order_number", 4), ("customer_name", 8)), "large", True),
    ("ticket", "table_channel"): (
        "grid:table_channel",
        (("table_name", 4), ("guest_count", 4), ("channel", 4)),
        "normal",
        True,
    ),
    ("ticket", "footer_stamp"): ("grid:footer_stamp", (("order_id_stamp", 5), ("print_timestamp", 7)), "normal", False),
    ("bill", "order_info"): (
        "grid:order_info",
        (("table_order", 4), ("guests_customer", 5), ("check_time", 3)),
        "normal",
        True,
    ),
    ("bill", "server_date"): ("grid:server_date", (("channel", 3), ("server", 5), ("check_date", 4)), "normal", False),
    ("bill", "footer_stamp"): ("grid:footer_stamp", (("order_id_stamp", 5), ("print_timestamp", 7)), "normal", False),
    ("pack", "customer_banner"): ("grid:customer_banner", (("order_number", 4), ("customer_name", 8)), "large", True),
    ("pack", "contact_guests"): (
        "grid:contact_guests",
        (("channel", 4), ("guest_count", 4), ("customer_phone", 4)),
        "normal",
        True,
    ),
    ("pack", "footer_stamp"): ("grid:footer_stamp", (("order_id_stamp", 5), ("print_timestamp", 7)), "normal", False),
    ("labels", "order_customer"): ("grid:order_customer", (("order_number", 4), ("customer_name", 8)), "large", True),
    ("labels", "footer_stamp"): ("grid:footer_stamp", (("order_id_stamp", 5), ("print_timestamp", 7)), "normal", False),
}


def _collect_raw_field_names(items: Sequence[Any]) -> set[str]:
    found: set[str] = set()
    for item in items:
        if not isinstance(item, Mapping):
            continue
        if item.get("kind") == "field" and isinstance(item.get("field"), str):
            found.add(item["field"])
        elif item.get("kind") == "grid_row" and isinstance(item.get("cells"), Sequence):
            for c in item["cells"]:
                if isinstance(c, Mapping) and isinstance(c.get("elements"), Sequence):
                    found |= _collect_raw_field_names(c["elements"])
        elif item.get("kind") == "box" and isinstance(item.get("elements"), Sequence):
            found |= _collect_raw_field_names(item["elements"])
    return found


def _expand_legacy_elements(
    raw_elements: Sequence[Any],
    doc_type: str,
    *,
    allow_grid: bool = True,
    present_fields: set[str] | None = None,
) -> list[Any]:
    """Upgrades older composite built-in field names (`delivery_info`, `header`, `order_info`, `ticket_meta`,
    `subtotal_tax`, `payments_due`, etc.) into their split atomic fields so saved profiles migrate seamlessly."""
    by_field = {el["field"]: el for el in standard_field_elements(doc_type)}
    all_present = present_fields if present_fields is not None else _collect_raw_field_names(raw_elements)
    has_legacy_pack = doc_type == "pack" and bool(
        all_present & {"customer_banner", "promised_handover", "contact_guests", "notes", "bag_summary", "signatures"}
    )
    has_legacy_labels = doc_type == "labels" and bool(all_present & {"order_customer", "footer_stamp"})

    def child_copy(
        fname: str,
        raw: Mapping[str, Any],
        *,
        en: bool,
        leg_sz: str | None = None,
        leg_bold: bool | None = None,
        leg_al: str | None = None,
        copy_align: bool = True,
    ) -> dict[str, Any]:
        c = copy.deepcopy(by_field[fname])
        c["enabled"] = en
        if "invert" in raw and isinstance(raw.get("invert"), bool):
            c["invert"] = raw["invert"]
        raw_sz = raw.get("size")
        said = sizes.clean(raw_sz)
        if said is not None and (leg_sz is None or said != leg_sz):
            c["size"] = said
        raw_bold = raw.get("bold")
        if isinstance(raw_bold, bool) and (leg_bold is None or raw_bold != leg_bold):
            c["bold"] = raw_bold
        raw_al = raw.get("align")
        if copy_align and isinstance(raw_al, str) and raw_al in ALIGNS and (leg_al is None or raw_al != leg_al):
            c["align"] = raw_al
        return c

    out: list[Any] = []
    for item in raw_elements:
        if not isinstance(item, Mapping):
            out.append(item)
            continue
        kind = item.get("kind")
        if kind == "grid_row" and isinstance(item.get("cells"), list | tuple):
            new_cells = []
            for cell in item["cells"]:
                if isinstance(cell, Mapping) and isinstance(cell.get("elements"), list | tuple):
                    new_cells.append(
                        {
                            **cell,
                            "elements": _expand_legacy_elements(
                                cell["elements"], doc_type, allow_grid=False, present_fields=all_present
                            ),
                        }
                    )
                else:
                    new_cells.append(cell)
            out.append({**item, "cells": new_cells})
            continue
        if kind == "box" and isinstance(item.get("elements"), list | tuple):
            out.append(
                {
                    **item,
                    "elements": _expand_legacy_elements(
                        item["elements"], doc_type, allow_grid=allow_grid, present_fields=all_present
                    ),
                }
            )
            continue
        if kind != "field":
            out.append(item)
            continue

        fname = str(item.get("field") or "").strip()
        raw_en = item.get("enabled", True)
        en = raw_en if isinstance(raw_en, bool) else True

        h_group = _LEGACY_HORIZONTAL_GROUPS.get((doc_type, fname))
        if h_group is not None:
            grid_id, cols, leg_sz, leg_bold = h_group
            custom_fields = {
                cf: child_copy(cf, item, en=True, leg_sz=leg_sz, leg_bold=leg_bold, copy_align=False)
                for cf, _ in cols
                if cf not in all_present
            }
            kept_cols = [(cf, fl) for cf, fl in cols if cf in custom_fields]
            if kept_cols:
                if allow_grid:
                    out.append(make_grid_group(grid_id, kept_cols, custom_fields, enabled=en))
                else:
                    for cf, _ in kept_cols:
                        out.append({**custom_fields[cf], "enabled": en})
            if doc_type == "ticket" and fname == "table_channel":
                for opt_f in ("delivery_address", "customer_phone", "delivery_note"):
                    if opt_f not in all_present:
                        out.append(copy.deepcopy(by_field[opt_f]))
            continue

        if doc_type == "bill" and fname == "header":
            if "restaurant_name" not in all_present:
                out.append(child_copy("restaurant_name", item, en=en, leg_sz="large", leg_bold=True, leg_al="center"))
            if "restaurant_details" not in all_present:
                for rf in RESTAURANT_DETAILS:
                    if rf not in all_present:
                        on = en and bool(by_field[rf]["enabled"])
                        out.append(child_copy(rf, item, en=on, leg_sz="large", leg_bold=True, leg_al="center"))
            if "header_rule" not in all_present:
                out.append({**copy.deepcopy(by_field["header_rule"]), "enabled": en})
        elif doc_type == "bill" and fname == "restaurant_details":
            # One field once held every line under the name. Its place and its look go to the address and
            # the phone number, and to the details a bill may print besides, which stay off until asked for.
            for rf in RESTAURANT_DETAILS:
                if rf not in all_present:
                    out.append(child_copy(rf, item, en=en and bool(by_field[rf]["enabled"])))
        elif doc_type == "bill" and fname == "delivery_info":
            if "delivery_banner" not in all_present:
                out.append(child_copy("delivery_banner", item, en=en, leg_sz="normal", leg_bold=True, leg_al="left"))
            for df in ("delivery_address", "customer_phone", "delivery_note"):
                if df not in all_present:
                    out.append(child_copy(df, item, en=en, leg_sz="normal", leg_bold=True, leg_al="left"))
        elif doc_type == "bill" and fname == "subtotal_tax":
            for sf in ("subtotal", "discounts", "service_charges", "tax"):
                if sf not in all_present:
                    out.append(child_copy(sf, item, en=en, leg_sz="normal", leg_bold=False, leg_al="left"))
        elif doc_type == "bill" and fname == "payments_due":
            if "payments" not in all_present:
                out.append(child_copy("payments", item, en=en, leg_sz="large", leg_bold=True, leg_al="center"))
            if "amount_due" not in all_present:
                out.append(child_copy("amount_due", item, en=en, leg_sz="large", leg_bold=True, leg_al="center"))
        elif doc_type == "pack" and fname == "promised_handover":
            for pf in ("promised_time", "handover_mode", "delivery_address"):
                if pf not in all_present:
                    out.append(child_copy(pf, item, en=en, leg_sz="normal", leg_bold=True, leg_al="left"))
        elif doc_type == "pack" and fname == "notes":
            for nf in ("event_note", "customer_note"):
                if nf not in all_present:
                    out.append(child_copy(nf, item, en=en, leg_sz="normal", leg_bold=True, leg_al="left"))
        elif doc_type == "pack" and fname == "bag_summary":
            if "dish_count" not in all_present:
                out.append(child_copy("dish_count", item, en=en, leg_sz="large", leg_bold=False, leg_al="left"))
            if "bag_items" not in all_present:
                out.append(child_copy("bag_items", item, en=en, leg_sz="large", leg_bold=False, leg_al="left"))
            if "summary_rule" not in all_present:
                out.append({**copy.deepcopy(by_field["summary_rule"]), "enabled": en})
        elif doc_type == "pack" and fname == "signatures":
            for sgf in ("packed_by", "checked_by"):
                if sgf not in all_present:
                    out.append(child_copy(sgf, item, en=en, leg_sz="normal", leg_bold=False, leg_al="left"))
            if "bottom_rule" not in all_present:
                out.append({**copy.deepcopy(by_field["bottom_rule"]), "enabled": en})
        elif doc_type == "pack" and fname == "allergies" and has_legacy_pack and "top_rule" not in all_present:
            out.append(copy.deepcopy(by_field["top_rule"]))
            out.append(item)
        elif doc_type == "pack" and fname == "dishes" and has_legacy_pack and "dishes_rule" not in all_present:
            out.append(item)
            out.append(copy.deepcopy(by_field["dishes_rule"]))
        elif doc_type == "labels" and fname == "delivery_badge" and has_legacy_labels:
            out.append(item)
            for lf in ("delivery_address", "customer_phone"):
                if lf not in all_present:
                    out.append(copy.deepcopy(by_field[lf]))
        else:
            out.append(item)
    return out


def clean_logo_entry(raw: Any) -> dict[str, Any]:
    if not isinstance(raw, Mapping):
        raise ValueError("each logo must be an object")
    lid = str(raw.get("id") or "").strip()
    if not _SLUG.match(lid):
        raise ValueError("a logo needs a valid id")
    name = " ".join(str(raw.get("name") or "Logo").split())[:64] or "Logo"
    width = raw.get("width")
    height = raw.get("height")
    if isinstance(width, bool) or not isinstance(width, int) or not (1 <= width <= 576):
        raise ValueError(f"{name}: logo width must be between 1 and 576 dots")
    if isinstance(height, bool) or not isinstance(height, int) or not (1 <= height <= 400):
        raise ValueError(f"{name}: logo height must be between 1 and 400 dots")
    bits = str(raw.get("bits_b64") or "").strip()
    if not bits or len(bits) > MAX_LOGO_B64:
        raise ValueError(f"{name}: logo bitmap data is empty or too large")
    try:
        decoded = base64.b64decode(bits, validate=True)
    except Exception as err:
        raise ValueError(f"{name}: logo bitmap is not valid base64") from err
    expected = ((width + 7) // 8) * height
    if len(decoded) < expected:
        raise ValueError(f"{name}: logo bitmap is shorter than its dimensions")
    return {"id": lid, "name": name, "width": width, "height": height, "bits_b64": bits}


def _text_size(raw: Any, whose: str) -> str:
    """A text size as it is kept: a step of `sizes.SCALE`, tall or wide or both where it says so, in one
    word (`sizes.clean`). The six words there were before the scale grew are kept as they are."""
    said = sizes.clean(str(raw))
    if said is None:
        raise ValueError(f"{whose}: invalid size {str(raw)!r}")
    return said


def _clean_field_options(spec: Mapping[str, Any], raw: Any) -> dict[str, Any]:
    defaults = spec.get("options")
    if not isinstance(defaults, Mapping):
        return {}
    given = raw if isinstance(raw, Mapping) else {}
    out: dict[str, Any] = {}
    for k, dv in defaults.items():
        if isinstance(dv, bool):
            val = given.get(k, dv)
            out[k] = val if isinstance(val, bool) else dv
        elif k == "mod_size":
            out[k] = sizes.clean(str(given.get(k) or dv)) or dv
        elif k == "style":
            val = str(given.get(k) or dv)
            out[k] = val if val in RULE_STYLES else dv
        else:
            out[k] = dv
    if not any(out.get(k, True) for k in DISH_LANGUAGES):
        # a dish is never left with no name on its paper: neither language is both
        out.update(dict.fromkeys(DISH_LANGUAGES, True))
    return out


def clean_element(
    raw: Any,
    doc_type: str,
    seen_ids: set[str],
    seen_fields: set[str],
    *,
    allow_grid: bool = True,
    allow_box: bool = True,
) -> dict[str, Any]:
    if not isinstance(raw, Mapping):
        raise ValueError("each layout element must be an object")
    kind = str(raw.get("kind") or "").strip()
    if kind not in ELEMENT_KINDS:
        raise ValueError(f"unknown layout element kind: {kind!r}")
    if kind == "grid_row" and not allow_grid:
        raise ValueError("grid rows cannot be nested inside another grid row")
    if kind == "box" and not allow_box:
        raise ValueError("bounding boxes cannot be nested inside another bounding box")
    eid = str(raw.get("id") or "").strip()
    if not eid or len(eid) > 64:
        eid = f"{kind}:{len(seen_ids) + 1}"
    if eid in seen_ids:
        eid = f"{eid}-{len(seen_ids) + 1}"
    seen_ids.add(eid)

    enabled = raw.get("enabled", True)
    if not isinstance(enabled, bool):
        raise ValueError(f"element {eid}: enabled must be true or false")

    if kind == "grid_row":
        border = str(raw.get("border") or "none")
        if border not in GRID_BORDERS:
            raise ValueError(f"grid row {eid}: border must be one of {', '.join(GRID_BORDERS)}")
        valign = str(raw.get("valign") or "top")
        if valign not in GRID_VALIGNS:
            raise ValueError(f"grid row {eid}: valign must be one of {', '.join(GRID_VALIGNS)}")
        gap = raw.get("gap", 16)
        if isinstance(gap, bool) or not isinstance(gap, int) or not (0 <= gap <= 32):
            raise ValueError(f"grid row {eid}: gap must be between 0 and 32 dots")
        padding = raw.get("padding", 6)
        if isinstance(padding, bool) or not isinstance(padding, int) or not (0 <= padding <= 16):
            raise ValueError(f"grid row {eid}: padding must be between 0 and 16 dots")
        collapse_empty = raw.get("collapse_empty", True)
        if not isinstance(collapse_empty, bool):
            collapse_empty = True

        raw_cells = raw.get("cells")
        if raw_cells is None or (isinstance(raw_cells, list | tuple) and len(raw_cells) == 0):
            cells = [
                {"id": f"{eid}-c1", "flex": 6, "invert": False, "elements": []},
                {"id": f"{eid}-c2", "flex": 6, "invert": False, "elements": []},
            ]
        elif not isinstance(raw_cells, list | tuple):
            raise ValueError(f"grid row {eid}: cells must be a list")
        else:
            if len(raw_cells) > MAX_CELLS_PER_ROW:
                raise ValueError(f"grid row {eid}: at most {MAX_CELLS_PER_ROW} columns per row")
            cells = []
            for idx, rc in enumerate(raw_cells):
                if not isinstance(rc, Mapping):
                    raise ValueError(f"grid row {eid}: each cell must be an object")
                cid = str(rc.get("id") or f"{eid}-c{idx + 1}").strip()[:64] or f"{eid}-c{idx + 1}"
                if cid in seen_ids:
                    cid = f"{cid}-{len(seen_ids) + 1}"
                seen_ids.add(cid)
                flex = rc.get("flex", 6)
                if isinstance(flex, bool) or not isinstance(flex, int) or not (1 <= flex <= 12):
                    raise ValueError(f"grid row {eid}: column flex must be an integer between 1 and 12")
                c_inv = bool(rc.get("invert") is True)
                raw_sub = rc.get("elements") or ()
                if not isinstance(raw_sub, list | tuple):
                    raise ValueError(f"grid row {eid}: cell elements must be a list")
                if len(raw_sub) > MAX_CELL_ELEMENTS:
                    raise ValueError(f"grid row {eid}: at most {MAX_CELL_ELEMENTS} elements per column")
                sub_els = [
                    clean_element(sub, doc_type, seen_ids, seen_fields, allow_grid=False, allow_box=allow_box)
                    for sub in raw_sub
                ]
                cells.append({"id": cid, "flex": flex, "invert": c_inv, "elements": sub_els})

        return {
            "id": eid,
            "kind": "grid_row",
            "enabled": enabled,
            "border": border,
            "valign": valign,
            "gap": gap,
            "padding": padding,
            "collapse_empty": collapse_empty,
            "cells": cells,
        }

    if kind == "box":
        style = str(raw.get("style") or "solid")
        if style not in BOX_STYLES:
            raise ValueError(f"bounding box {eid}: style must be one of {', '.join(BOX_STYLES)}")
        margin = raw.get("margin", 12)
        if isinstance(margin, bool) or not isinstance(margin, int) or not (0 <= margin <= 96):
            raise ValueError(f"bounding box {eid}: margin must be between 0 and 96 dots")
        padding = raw.get("padding", 12)
        if isinstance(padding, bool) or not isinstance(padding, int) or not (0 <= padding <= 36):
            raise ValueError(f"bounding box {eid}: padding must be between 0 and 36 dots")
        b_inv = bool(raw.get("invert") is True)
        collapse_empty = raw.get("collapse_empty", True)
        if not isinstance(collapse_empty, bool):
            collapse_empty = True
        raw_sub = raw.get("elements") or ()
        if not isinstance(raw_sub, list | tuple):
            raise ValueError(f"bounding box {eid}: elements must be a list")
        if len(raw_sub) > MAX_BOX_ELEMENTS:
            raise ValueError(f"bounding box {eid}: at most {MAX_BOX_ELEMENTS} elements per box")
        sub_els = [
            clean_element(sub, doc_type, seen_ids, seen_fields, allow_grid=allow_grid, allow_box=False)
            for sub in raw_sub
        ]
        return {
            "id": eid,
            "kind": "box",
            "enabled": enabled,
            "style": style,
            "margin": margin,
            "padding": padding,
            "invert": b_inv,
            "collapse_empty": collapse_empty,
            "elements": sub_els,
        }

    invert = bool(raw.get("invert") is True)
    align = str(raw.get("align") or "left")
    if align not in ALIGNS:
        raise ValueError(f"element {eid}: align must be left, center or right")

    if kind == "field":
        fname = str(raw.get("field") or "").strip()
        by_name = {f["field"]: f for f in FIELD_CATALOG[doc_type]}
        if fname not in by_name:
            raise ValueError(f"unknown {doc_type} field: {fname!r}")
        if fname in seen_fields:
            raise ValueError(f"field {fname!r} appears twice in one profile")
        seen_fields.add(fname)
        spec = by_name[fname]
        size = _text_size(raw.get("size") or spec["size"], f"field {fname}")
        bold = raw.get("bold")
        eff_bold = bold if isinstance(bold, bool) else bool(spec["bold"])
        eff_enabled = enabled if "enabled" in raw else bool(spec.get("default_enabled", True))
        out: dict[str, Any] = {
            "id": f"field:{fname}",
            "kind": "field",
            "field": fname,
            "enabled": eff_enabled,
            "size": size,
            "bold": eff_bold,
            "invert": invert if "invert" in raw else bool(spec.get("invert", False)),
            "align": align if "align" in raw else str(spec["align"]),
        }
        if "options" in spec:
            out["options"] = _clean_field_options(spec, raw.get("options"))
        return out

    if kind == "logo":
        gsize = str(raw.get("size") or "medium")
        if gsize not in GRAPHIC_SIZES:
            raise ValueError(f"logo element: invalid size {gsize!r}")
        logo_id = str(raw.get("logo_id") or "").strip()[:64]
        return {
            "id": eid,
            "kind": "logo",
            "enabled": enabled,
            "logo_id": logo_id,
            "size": gsize,
            "align": align if "align" in raw else "center",
        }

    if kind == "barcode_2d":
        sym = str(raw.get("symbology") or "qr").lower()
        if sym not in barcodes.SYMBOLOGIES:
            raise ValueError(f"barcode element: symbology must be one of {', '.join(barcodes.SYMBOLOGIES)}")
        bsize = str(raw.get("size") or "medium")
        if bsize not in ("small", "medium", "large"):
            raise ValueError(f"barcode element: invalid size {bsize!r}")
        data = str(raw.get("data") or "{order_id}").strip()[:MAX_TEXT_LEN] or "{order_id}"
        # What is typed around the placeholders is on every paper. Where that alone is more than the kind
        # holds, no paper would ever have the code (`render._fits` leaves off one that does not fit).
        over = barcodes.too_much(sym, re.sub(r"\{[a-z0-9_]+\}", "", data))
        if over is not None:
            raise ValueError(f"barcode element: the data without its placeholders is {over}")
        caption = " ".join(str(raw.get("caption") or "").split())[:120]
        return {
            "id": eid,
            "kind": "barcode_2d",
            "enabled": enabled,
            "symbology": sym,
            "data": data,
            "caption": caption,
            "size": bsize,
            "align": align if "align" in raw else "center",
        }

    if kind == "custom_text":
        tsize = _text_size(raw.get("size") or "normal", "custom text")
        raw_text = str(raw.get("text") or "")[:MAX_TEXT_LEN]
        lines = [line.rstrip() for line in raw_text.split("\n")[:12]]
        return {
            "id": eid,
            "kind": "custom_text",
            "enabled": enabled,
            "text": "\n".join(lines),
            "size": tsize,
            "bold": bool(raw.get("bold") is True),
            "invert": invert,
            "align": align if "align" in raw else "center",
        }

    if kind == "tip_guide":
        tsize = _text_size(raw.get("size") or "normal", "tip guide")
        raw_pcts = raw.get("percents")
        if isinstance(raw_pcts, list | tuple):
            pcts = []
            for p in raw_pcts[:6]:
                if isinstance(p, bool) or not isinstance(p, int) or not (1 <= p <= 100):
                    raise ValueError("tip percentages must be whole numbers between 1 and 100")
                if p not in pcts:
                    pcts.append(p)
        else:
            pcts = [18, 20, 25]
        raw_steps = raw.get("round_ups")
        steps: list[int] = []
        for step in raw_steps if isinstance(raw_steps, list | tuple) else ():
            if isinstance(step, bool) or not isinstance(step, int) or step not in ROUND_UP_STEPS:
                raise ValueError("tip round-ups are to the next $1, $5 or $10")
            if step not in steps:
                steps.append(step)
        tip_base = str(raw.get("tip_base") or "before_tax")
        if tip_base not in ("before_tax", "after_tax"):
            tip_base = "before_tax"
        return {
            "id": eid,
            "kind": "tip_guide",
            "enabled": enabled,
            "percents": pcts,
            "round_ups": sorted(steps),
            "tip_base": tip_base,
            "tip_line": bool(raw.get("tip_line", True)),
            "signature_line": bool(raw.get("signature_line", False)),
            "size": tsize,
            "align": align if "align" in raw else "center",
        }

    if kind == "divider":
        style = str(raw.get("style") or "dashed")
        if style not in RULE_STYLES:
            raise ValueError(f"divider: style must be one of {', '.join(RULE_STYLES)}")
        return {"id": eid, "kind": "divider", "enabled": enabled, "style": style}

    # spacer
    n_lines = raw.get("lines", 1)
    if isinstance(n_lines, bool) or not isinstance(n_lines, int) or not (1 <= n_lines <= 6):
        raise ValueError("spacer lines must be between 1 and 6")
    return {"id": eid, "kind": "spacer", "enabled": enabled, "lines": n_lines}


def _listed(raw: Mapping[str, Any], name: str) -> list[Any] | tuple[Any, ...]:
    """What a match lists under `name`: nothing when it is left out. ValueError for what is no list. `true`
    or a number cannot be walked (the call that saved the layouts was answered 500, the audit of 2026-12-24),
    and a text would be walked letter by letter: "wok1" is not the four stations w, o, k and 1."""
    listed = raw.get(name) or ()
    if not isinstance(listed, list | tuple):
        raise ValueError(f"match: {name} must be a list")
    return listed


def _clean_match(raw: Any, *, is_default: bool) -> dict[str, Any]:
    if is_default or not isinstance(raw, Mapping):
        return empty_match()
    otypes = [str(x) for x in _listed(raw, "order_types") if str(x) in ORDER_TYPES]
    stations = []
    for st in _listed(raw, "stations"):
        code = str(st).strip()
        if code and len(code) <= 32 and code not in stations:
            stations.append(code)
    tkinds = [str(x) for x in _listed(raw, "ticket_kinds") if str(x) in TICKET_KINDS]
    bag_copy = raw.get("bag_copy")
    if not isinstance(bag_copy, bool):
        bag_copy = None
    pay = str(raw.get("payment_state") or "any")
    if pay not in PAYMENT_STATES:
        pay = "any"
    return {
        "order_types": list(dict.fromkeys(otypes)),
        "stations": stations[:16],
        "ticket_kinds": list(dict.fromkeys(tkinds)),
        "bag_copy": bag_copy,
        "payment_state": pay,
    }


def clean_profile(raw: Any, seen_profile_ids: set[str]) -> dict[str, Any]:
    if not isinstance(raw, Mapping):
        raise ValueError("each profile must be an object")
    doc_type = str(raw.get("doc_type") or "").strip()
    if doc_type not in DOC_TYPES:
        raise ValueError(f"profile doc_type must be one of {', '.join(DOC_TYPES)}")
    pid = str(raw.get("id") or "").strip()
    if not _SLUG.match(pid):
        raise ValueError("each profile needs a valid id")
    if pid in seen_profile_ids:
        raise ValueError(f"duplicate profile id: {pid}")
    seen_profile_ids.add(pid)

    name = " ".join(str(raw.get("name") or "").split())[:64]
    if not name:
        raise ValueError("every profile needs a name")
    is_default = bool(raw.get("is_default") is True)
    enabled = True if is_default else bool(raw.get("enabled", True))
    paper_width = str(raw.get("paper_width") or "80mm")
    if paper_width not in PAPER_WIDTHS:
        raise ValueError("paper_width must be 80mm or 58mm")

    raw_elements = raw.get("elements")
    if not isinstance(raw_elements, list | tuple):
        elements = standard_elements(doc_type)
    else:
        expanded = _expand_legacy_elements(raw_elements, doc_type)
        if len(expanded) > MAX_ELEMENTS:
            raise ValueError(f"{name}: at most {MAX_ELEMENTS} elements per profile")
        seen_ids: set[str] = set()
        seen_fields: set[str] = set()
        elements = [clean_element(item, doc_type, seen_ids, seen_fields) for item in expanded]
        # Keep any omitted built-in field at the end as disabled so it can always be turned back on.
        for std in standard_field_elements(doc_type):
            if std["field"] not in seen_fields:
                elements.append({**std, "enabled": False})

    return {
        "id": pid,
        "name": name,
        "doc_type": doc_type,
        "enabled": enabled,
        "is_default": is_default,
        "paper_width": paper_width,
        "match": _clean_match(raw.get("match"), is_default=is_default),
        "elements": elements,
    }


def clean_print_layouts(data: Mapping[str, Any]) -> dict[str, Any]:
    if not isinstance(data, Mapping):
        raise ValueError("print_layouts must be an object")
    raw_logos = data.get("logos")
    if raw_logos is None:
        logos: list[dict[str, Any]] = []
    elif not isinstance(raw_logos, list | tuple):
        raise ValueError("logos must be a list")
    else:
        if len(raw_logos) > MAX_LOGOS:
            raise ValueError(f"at most {MAX_LOGOS} logos may be stored")
        seen_lids: set[str] = set()
        logos = []
        for item in raw_logos:
            cleaned = clean_logo_entry(item)
            if cleaned["id"] in seen_lids:
                raise ValueError(f"duplicate logo id: {cleaned['id']}")
            seen_lids.add(cleaned["id"])
            logos.append(cleaned)

    raw_profiles = data.get("profiles")
    if raw_profiles is None:
        profiles = default_profiles()
    elif not isinstance(raw_profiles, list | tuple):
        raise ValueError("profiles must be a list")
    else:
        if len(raw_profiles) > MAX_PROFILES:
            raise ValueError(f"at most {MAX_PROFILES} profiles may be saved")
        seen_pids: set[str] = set()
        profiles = [clean_profile(p, seen_pids) for p in raw_profiles]

    # Ensure exactly one `is_default` profile exists per `doc_type`, standing after conditional ones of that
    # type so specific profiles match before the fallback.
    defaults_by_type = {p["doc_type"]: p for p in default_profiles() if p["is_default"]}
    ordered: list[dict[str, Any]] = []
    for dtype in DOC_TYPES:
        of_type = [p for p in profiles if p["doc_type"] == dtype]
        chosen_default: dict[str, Any] | None = None
        specifics: list[dict[str, Any]] = []
        for p in of_type:
            if p["is_default"] and chosen_default is None:
                chosen_default = {**p, "enabled": True, "match": empty_match()}
            else:
                specifics.append({**p, "is_default": False})
        if chosen_default is None:
            fallback = copy.deepcopy(defaults_by_type[dtype])
            if any(p["id"] == fallback["id"] for p in specifics):
                fallback["id"] = f"{dtype}-default-fallback"
            chosen_default = fallback
        ordered.extend(specifics)
        ordered.append(chosen_default)

    return {"profiles": ordered, "logos": logos}


def upgraded_layouts(layouts: Mapping[str, Any]) -> Mapping[str, Any]:
    """The saved `print_layouts` as today's fields name them. A profile is checked as it is saved
    (`clean_print_layouts`) and kept as it was then, so one saved before a field became several still names
    the old one (`SPLIT_SINCE`): here that field becomes the ones that took its place, where it stood and
    with its look, so the paper prints what it printed and the editor shows what prints. And one saved
    before a field gained an option lacks it: here the field has it as it starts with it
    (`_with_options_since`). A profile that needs neither is handed back as it is, and nothing is written:
    the next save keeps the new names."""
    profiles = layouts.get("profiles")
    if not isinstance(profiles, list | tuple):
        return layouts
    out: list[Any] = []
    changed = False
    for profile in profiles:
        kept = profile.get("elements") if isinstance(profile, Mapping) else None
        if not isinstance(kept, list | tuple):
            out.append(profile)
            continue
        elements: Sequence[Any] = kept
        doc_type = str(profile.get("doc_type") or "")
        old = SPLIT_SINCE.get(doc_type)
        if old and _collect_raw_field_names(elements) & old:
            elements = _expand_legacy_elements(elements, doc_type)
        if doc_type in FIELD_CATALOG:
            elements = _with_options_since(elements, {spec["field"]: spec for spec in FIELD_CATALOG[doc_type]})
        if elements is kept:
            out.append(profile)
        else:
            out.append({**profile, "elements": list(elements)})
            changed = True
    return {**layouts, "profiles": out} if changed else layouts


def _with_options_since(elements: Sequence[Any], specs: Mapping[str, Mapping[str, Any]]) -> Sequence[Any]:
    """`elements` with every option a field has gained since they were saved, as the field starts with it:
    a ticket's Dishes saved before it had "English names" and "Chinese names" prints both, as it did, and
    a profile nobody changed still is the standard layout (`is_standard_profile` compares it whole). The
    fields are found where a layout holds them: in the list, in the cells of a row, in a box. `elements`
    itself where no field lacks any."""
    out: list[Any] = []
    changed = False
    for el in elements:
        new = el
        if isinstance(el, Mapping):
            kind = el.get("kind")
            if kind == "field":
                starts_with = specs.get(str(el.get("field")), {}).get("options")
                held = el.get("options")
                if isinstance(starts_with, Mapping) and isinstance(held, Mapping) and starts_with.keys() - held.keys():
                    new = {**el, "options": {**starts_with, **held}}
            elif kind == "grid_row" and isinstance(el.get("cells"), list | tuple):
                cells = [
                    {**cell, "elements": inner}
                    if isinstance(cell, Mapping)
                    and isinstance(cell.get("elements"), list | tuple)
                    and (inner := _with_options_since(cell["elements"], specs)) is not cell["elements"]
                    else cell
                    for cell in el["cells"]
                ]
                if any(now is not was for now, was in zip(cells, el["cells"], strict=True)):
                    new = {**el, "cells": cells}
            elif kind == "box" and isinstance(el.get("elements"), list | tuple):
                inner = _with_options_since(el["elements"], specs)
                if inner is not el["elements"]:
                    new = {**el, "elements": inner}
        changed = changed or new is not el
        out.append(new)
    return out if changed else elements
