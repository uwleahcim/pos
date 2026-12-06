"""The standard layout of each document type, and the profiles a location starts with (part of
`pos.printing.layouts`).

`standard_elements` is a document type's built-in fields in their standard order, the ones that share a
line placed in 2D rows; `default_profiles` are the ready-made profiles (`default_print_layouts`, the
whole setting); and `is_standard_profile` says whether a profile still is the standard layout, which is
when its paper is printed by the standard renderer, byte for byte as before there were layouts.
"""

from __future__ import annotations

import copy
from collections.abc import Mapping, Sequence
from typing import Any

from .catalog import DEFAULT_GRID_GROUPS, FIELD_CATALOG


def standard_field_elements(doc_type: str) -> list[dict[str, Any]]:
    """Flat list of all atomic built-in `field` elements of `doc_type`, with their default settings."""
    out: list[dict[str, Any]] = []
    for spec in FIELD_CATALOG[doc_type]:
        el: dict[str, Any] = {
            "id": f"field:{spec['field']}",
            "kind": "field",
            "field": spec["field"],
            "enabled": bool(spec.get("default_enabled", True)),
            "size": spec["size"],
            "bold": spec["bold"],
            "invert": bool(spec.get("invert", False)),
            "align": spec["align"],
        }
        if "options" in spec:
            el["options"] = copy.deepcopy(spec["options"])
        out.append(el)
    return out


def _make_grid_group(
    grid_id: str,
    cols: Sequence[tuple[str, int]],
    by_field: Mapping[str, dict[str, Any]],
    *,
    enabled: bool = True,
) -> dict[str, Any]:
    return {
        "id": grid_id,
        "kind": "grid_row",
        "enabled": enabled,
        "border": "none",
        "valign": "top",
        "gap": 16,
        "padding": 6,
        "collapse_empty": True,
        "cells": [
            {
                "id": f"{grid_id}-c{idx + 1}",
                "flex": flex,
                "invert": False,
                "elements": [copy.deepcopy(by_field[col_field])],
            }
            for idx, (col_field, flex) in enumerate(cols)
        ],
    }


def standard_elements(doc_type: str) -> list[dict[str, Any]]:
    """The built-in elements of `doc_type` in standard layout order, placing horizontal metadata and stamp
    lines into default 2D `grid_row`s so every atomic field can be styled, toggled or dragged independently."""
    flat = standard_field_elements(doc_type)
    by_field = {el["field"]: el for el in flat}
    groups = DEFAULT_GRID_GROUPS.get(doc_type, {})
    grouped_members = {fname for _, cols in groups.values() for fname, _ in cols}
    out: list[dict[str, Any]] = []
    for el in flat:
        fname = el["field"]
        if fname in groups:
            grid_id, cols = groups[fname]
            out.append(_make_grid_group(grid_id, cols, by_field))
        elif fname not in grouped_members:
            out.append(el)
    return out


def _empty_match() -> dict[str, Any]:
    return {
        "order_types": [],
        "stations": [],
        "ticket_kinds": [],
        "bag_copy": None,
        "payment_state": "any",
    }


def default_profiles() -> list[dict[str, Any]]:
    """Ready-made profiles covering kitchen tickets, takeout/delivery/bar tickets, unpaid bills, paid
    receipts, delivery bills, pack sheets and bag labels. Every one starts with its document type's standard
    elements, so nothing prints differently until a manager customizes it."""
    return [
        {
            "id": "ticket-takeout",
            "name": "To-go & bag ticket",
            "doc_type": "ticket",
            "enabled": True,
            "is_default": False,
            "paper_width": "80mm",
            "match": {**_empty_match(), "order_types": ["takeout", "catering"], "bag_copy": True},
            "elements": standard_elements("ticket"),
        },
        {
            "id": "ticket-delivery",
            "name": "Delivery ticket",
            "doc_type": "ticket",
            "enabled": True,
            "is_default": False,
            "paper_width": "80mm",
            "match": {**_empty_match(), "order_types": ["delivery"]},
            "elements": standard_elements("ticket"),
        },
        {
            "id": "ticket-bar",
            "name": "Bar tab ticket",
            "doc_type": "ticket",
            "enabled": True,
            "is_default": False,
            "paper_width": "80mm",
            "match": {**_empty_match(), "order_types": ["tab"]},
            "elements": standard_elements("ticket"),
        },
        {
            "id": "ticket-default",
            "name": "Kitchen ticket",
            "doc_type": "ticket",
            "enabled": True,
            "is_default": True,
            "paper_width": "80mm",
            "match": _empty_match(),
            "elements": standard_elements("ticket"),
        },
        {
            "id": "bill-receipt",
            "name": "Paid receipt",
            "doc_type": "bill",
            "enabled": True,
            "is_default": False,
            "paper_width": "80mm",
            "match": {**_empty_match(), "payment_state": "paid"},
            "elements": standard_elements("bill"),
        },
        {
            "id": "bill-delivery",
            "name": "Delivery bill",
            "doc_type": "bill",
            "enabled": True,
            "is_default": False,
            "paper_width": "80mm",
            "match": {**_empty_match(), "order_types": ["delivery"]},
            "elements": standard_elements("bill"),
        },
        {
            "id": "bill-default",
            "name": "Guest bill",
            "doc_type": "bill",
            "enabled": True,
            "is_default": True,
            "paper_width": "80mm",
            "match": _empty_match(),
            "elements": standard_elements("bill"),
        },
        {
            "id": "pack-default",
            "name": "Pack sheet",
            "doc_type": "pack",
            "enabled": True,
            "is_default": True,
            "paper_width": "80mm",
            "match": _empty_match(),
            "elements": standard_elements("pack"),
        },
        {
            "id": "labels-default",
            "name": "Bag labels",
            "doc_type": "labels",
            "enabled": True,
            "is_default": True,
            "paper_width": "80mm",
            "match": _empty_match(),
            "elements": standard_elements("labels"),
        },
    ]


def default_print_layouts() -> dict[str, Any]:
    return {"profiles": default_profiles(), "logos": []}


def is_standard_profile(profile: Mapping[str, Any] | None) -> bool:
    """True when `profile` has not diverged from the built-in rendering of its `doc_type`."""
    if profile is None:
        return True
    doc_type = str(profile.get("doc_type") or "")
    if doc_type not in FIELD_CATALOG:
        return True
    if profile.get("paper_width", "80mm") != "80mm":
        return False
    return list(profile.get("elements") or ()) == standard_elements(doc_type)
