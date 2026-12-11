"""Whatever a layout holds, its paper prints (the audit of 2026-12-10, fourth pass).

A row gave every column 24 dots at the least and kept the gap it was asked for, so a row of four inside a box
on 58 mm paper, or a row of very unequal columns anywhere, came to more than its paper. A column past the
edge was not printed, and one in white on black there could not be drawn: Pillow refused the shape, the
ticket's drawing raised inside the step that follows a send, and the kitchen got no ticket for an order the
hub had already kept. A row now fits its paper, and a saved layout that cannot be drawn for any other reason
prints with the standard fields."""

from __future__ import annotations

import copy
import itertools
import logging
from typing import Any

import pytest
from PIL import ImageOps

from pos.printing.escpos import BOX_STYLES, GRID_BORDERS, DrawnBuilder, _row_that_fits
from pos.printing.layouts import render as layout_render
from pos.printing.ticket import DEMO

from ..conftest import office
from .fake_printer import decode
from .test_other_stations import CHICKEN, kitchen, send

OVER = "x1 must be greater than or equal to x0"  # what Pillow said of the column past the edge
DISH = "1 x 左宗鸡 (Qt)"  # `CHICKEN` on a ticket


def columns(flexes: tuple[int, ...], *, black: bool, words: str = "") -> list[dict[str, Any]]:
    """A row's columns, one for each flex. The last is the marked one: it alone is white on black, when
    `black`. With `words` every column holds them, and without, only the last holds anything."""
    last = len(flexes) - 1
    return [
        {
            "flex": flex,
            "invert": black and at == last,
            "steps": [{"k": "line", "text": words or "X"}] if words or at == last else [],
        }
        for at, flex in enumerate(flexes)
    ]


def ink(b: DrawnBuilder) -> tuple[int, int] | None:
    """The first and the last column of dots with anything printed in them, of everything the builder drew."""
    spans = [box for strip in b._strips if (box := ImageOps.invert(strip.convert("L")).getbbox())]
    return (min(box[0] for box in spans), max(box[2] for box in spans) - 1) if spans else None


def black_runs(b: DrawnBuilder, y: int) -> list[tuple[int, int]]:
    """Each stretch of black along one line of dots of the builder's last strip, as its first and last dot."""
    strip = b._strips[-1]
    runs: list[tuple[int, int]] = []
    for x in range(strip.width):
        if strip.getpixel((x, y)) == 0:
            if runs and runs[-1][1] == x - 1:
                runs[-1] = (runs[-1][0], x)
            else:
                runs.append((x, x))
    return runs


# The row itself ---------------------------------------------------------------------------------------------
@pytest.mark.parametrize("black", [True, False], ids=["white on black", "plain"])
@pytest.mark.parametrize(
    ("dots", "flexes", "gap", "box"),
    [
        (384, (1, 1, 1, 1), 16, {"margin": 96, "padding": 36}),  # the fourth pass's: four in a box on 58 mm
        (384, (4, 4, 4), 32, {"margin": 96, "padding": 36}),  # three there, with the widest gap
        (384, (12, 1, 12, 1), 32, None),  # in no box at all: the columns are very unequal
        (576, (12, 1, 12, 1), 0, {"margin": 96, "padding": 36}),  # and on 80 mm paper
    ],
)
def test_the_last_column_of_a_row_too_wide_for_its_paper_is_printed(dots, flexes, gap, box, black):
    """Only the last column holds anything here, so anything printed at all is the last column's."""
    b = DrawnBuilder(dots=dots)
    cells = columns(flexes, black=black)
    if box is None:
        b.grid(cells, gap=gap, border="none")
    else:
        b.box([{"k": "grid", "cells": cells, "gap": gap, "border": "none"}], style="none", **box)
    assert [strip.width for strip in b._strips] == [dots]
    printed = ink(b)
    assert printed is not None, "the last column is past the edge of the paper"
    assert 0 <= printed[0] <= printed[1] < dots


def test_a_row_draws_on_paper_of_any_width():
    """Down to a single dot: what a column holds is drawn on a strip as narrow as the column is."""
    widths = (1, 2, 5, 13, 24, 47, 96, 199)
    asked = itertools.product(widths, ((1,), (6, 6), (12, 1, 1), (12, 1, 12, 1)), (0, 32), GRID_BORDERS, (0, 16))
    for dots, flexes, gap, border, padding in asked:
        for black in (False, True):
            b = DrawnBuilder(dots=dots)
            b.grid(columns(flexes, black=black, words="汉 W"), gap=gap, border=border, padding=padding)
            assert [s.width for s in b._strips] == [dots], (dots, flexes, gap, border, padding, black)


def test_a_row_inside_any_box_draws():
    """The boxes of the fourth pass, fewer of each: every style, the margins and paddings from none to the
    most, rows of three and four with equal and unequal columns, every border, on both papers."""
    boxes = itertools.product((384, 576), BOX_STYLES, (False, True), (0, 72, 96), (0, 36))
    rows = list(itertools.product(((4, 4, 4), (3, 1, 12, 5), (12, 1, 12, 1)), (0, 16, 32), GRID_BORDERS))
    for dots, style, inverted, margin, padding in boxes:
        for flexes, gap, border in rows:
            step = {"k": "grid", "cells": columns(flexes, black=True, words="C"), "gap": gap, "border": border}
            b = DrawnBuilder(dots=dots)
            b.box([step], style=style, margin=margin, padding=padding, invert=inverted)
            assert [s.width for s in b._strips] == [dots], (dots, style, inverted, margin, padding, flexes, gap, border)


def test_a_row_that_fits_is_drawn_where_it_was():
    """Two columns in white on black, half the paper each with 16 dots between: 280 dots, 16 and 280."""
    b = DrawnBuilder(dots=576)
    b.grid([{"flex": 6, "invert": True, "steps": [{"k": "line", "text": "X"}]}] * 2, gap=16)
    assert black_runs(b, 3) == [(0, 279), (296, 575)]  # a line of dots above what the columns say
    # and with a grid drawn in, the rule between the columns is the 2 dots it was
    ruled = DrawnBuilder(dots=576)
    ruled.grid(columns((6, 6), black=False), border="grid", gap=16)
    assert black_runs(ruled, ruled._strips[-1].height // 2)[:2] == [(0, 1), (287, 288)]


def test_what_a_narrow_column_holds_stays_inside_it():
    """A column of 29 dots in white on black with 16 dots of padding asked for: what it says began 16 dots in
    and ran 3 dots into the column beside it, over what that one says. The padding gives way instead."""
    b = DrawnBuilder(dots=384)
    narrow = {"flex": 1, "invert": True, "steps": [{"k": "line", "text": "X"}]}
    b.grid([narrow, {"flex": 12, "steps": []}], gap=0, border="none", padding=16)
    assert ink(b) == (0, 28)  # 384 dots shared 1 to 12: the first 29 are the narrow column's, and the rest is bare


def test_what_a_row_gives_up_to_fit():
    """The gap first, down to the rule of a grid, then the 24 dots of a column. Nothing is given up while
    there is room, a column never comes to nothing, and the row comes to its room wherever a dot for each
    column does."""
    assert _row_that_fits(600, (1, 1, 1, 1), 16) == (16, [138, 138, 138, 138])  # room for all of it
    assert _row_that_fits(120, (1, 1, 1, 1), 16) == (8, [24, 24, 24, 24])  # the gap gives way first
    assert _row_that_fits(96, (1, 1, 1, 1), 16) == (0, [24, 24, 24, 24])
    assert _row_that_fits(60, (1, 1, 1, 1), 16) == (0, [15, 15, 15, 15])  # and then the columns
    assert _row_that_fits(60, (1, 1, 1, 1), 2, least_gap=2) == (2, [13, 13, 13, 15])  # a grid keeps its rules
    assert _row_that_fits(288, (12, 1, 12, 1), 0) == (0, [120, 24, 120, 24])  # the wide columns pay
    assert _row_that_fits(7, (5,), 16) == (0, [7])  # one column has no gap

    sets = ((1,), (6, 6), (1, 12), (12, 1, 1), (3, 5, 4), (1, 1, 1, 1), (12, 1, 12, 1), (1, 12, 12, 12))
    for room, flexes, gap, rule in itertools.product(range(1, 600), sets, (2, 16, 32), (0, 2)):
        kept, widths = _row_that_fits(room, flexes, gap, least_gap=rule)
        between = len(flexes) - 1
        assert len(widths) == len(flexes) and min(widths) >= 1, (room, flexes, gap, rule)
        assert (rule <= kept <= gap) if between else kept == 0, (room, flexes, gap, rule)
        if room >= len(flexes) + rule * between:
            assert sum(widths) + kept * between == room, (room, flexes, gap, rule)
        if room >= 24 * len(flexes) + gap * between:
            assert kept == (gap if between else 0) and min(widths) >= 24, (room, flexes, gap, rule)


# Through the hub --------------------------------------------------------------------------------------------
def boxed_row(marked: str = "") -> dict[str, Any]:
    """The element the fourth pass found: a box with the widest margin and padding, holding a row of four
    with the last column in white on black."""

    def cell(n: int) -> dict[str, Any]:
        said = {"id": f"said-{n}", "kind": "custom_text", "enabled": True, "text": marked or f"C{n}", "size": "normal"}
        return {"id": f"cell-{n}", "flex": 1, "invert": n == 4, "elements": [said]}

    row = {"id": "row", "kind": "grid_row", "enabled": True, "border": "none", "gap": 16, "padding": 6}
    row["cells"] = [cell(n) for n in (1, 2, 3, 4)]
    return {
        "id": "box",
        "kind": "box",
        "enabled": True,
        "style": "solid",
        "margin": 96,
        "padding": 36,
        "elements": [row],
    }


def paper_of(c, headers: dict[str, str], job: str) -> list[dict[str, Any]]:
    """The steps of the paper the print log kept for the job."""
    return c.get(f"/print/log/paper?job={job}", headers=headers).json()["pages"][0]


def said(steps: list[dict[str, Any]]) -> list[str]:
    """Every line the steps say, those inside a row or a box too."""
    out: list[str] = []
    for step in steps:
        out += [step["text"]] if step.get("k") == "line" else []
        out += said(step.get("steps") or [])
        for cell in step.get("cells") or ():
            out += said(cell.get("steps") or [])
    return out


def with_ticket_layout(c, headers: dict[str, str], element: dict[str, Any], width: str) -> dict[str, Any]:
    """Saves the kitchen ticket's own profile on paper of that `width` with `element` at its head, and
    gives the profile as the hub kept it."""
    profiles = copy.deepcopy(c.get("/settings/print_layouts").json()["profiles"])
    ticket = next(p for p in profiles if p["id"] == "ticket-default")
    ticket["paper_width"] = width
    ticket["elements"].insert(0, element)
    kept = c.put("/settings/print_layouts", json={"profiles": profiles, "logos": []}, headers=headers)
    assert kept.status_code == 200, kept.text
    return next(p for p in kept.json()["profiles"] if p["id"] == "ticket-default")


def test_the_layout_that_stopped_the_kitchens_tickets_prints():
    c = kitchen("wok1", "bar", "takeout")
    mgr = office(c)
    profile = with_ticket_layout(c, mgr, boxed_row(), "58mm")

    shown = c.post("/print/layouts/preview", json={"profile": profile}, headers=mgr)
    assert shown.status_code == 200, shown.text
    tried = c.post("/print/layouts/sample", json={"profile": profile, "printer": "wok1"}, headers=mgr)
    assert tried.status_code == 202, tried.text  # was a 500: the sample was the first paper to be drawn

    key = send(c, "o1", CHICKEN)  # was a 500 too, with the order kept and no ticket made
    job = f"{key}:wok1"
    assert c.app.state.printing.store.get(job) is not None, "the kitchen got no ticket"
    printed = c.get("/print/log", headers=mgr).json()["prints"]
    assert [e["job_id"] for e in printed if e["order_id"] == "o1" and e["sort"] == "ticket"] == [job]
    paper = paper_of(c, mgr, job)
    assert DISH in said(paper) and "box" in [step["k"] for step in paper]  # the dish, and the box with it


@pytest.mark.parametrize("width", ["80mm", "58mm"])
def test_a_saved_layout_that_cannot_be_drawn_prints_the_standard_ticket(width, monkeypatch, caplog):
    """No layout that cannot be drawn is known any more, so the drawing is made to fail for the marked one,
    as Pillow failed for the row."""
    drawing = layout_render.render_ticket_layout

    def cannot(paper, profile, **how):
        if "CANNOT BE DRAWN" in str(profile.get("elements")):
            raise ValueError(OVER)
        return drawing(paper, profile, **how)

    monkeypatch.setattr(layout_render, "render_ticket_layout", cannot)
    c = kitchen("wok1", "bar", "takeout")
    mgr = office(c)
    profile = with_ticket_layout(c, mgr, boxed_row("CANNOT BE DRAWN"), width)

    with caplog.at_level(logging.WARNING, logger="pos.printing"):
        key = send(c, "o1", CHICKEN)
        send(c, "o2", CHICKEN)
    job = f"{key}:wok1"
    assert c.app.state.printing.store.get(job) is not None, "the kitchen got no ticket"
    paper = paper_of(c, mgr, job)
    assert DISH in said(paper) and "box" not in [step["k"] for step in paper]  # the dish, and nothing added
    assert (paper[0]["k"] == "paper") == (width == "58mm")  # on the profile's own paper: 58 mm says so first
    if width == "80mm":
        assert "Table 12" in decode(c.app.state.printing.store.get(job).data).text  # the ticket it always was
    written = [r.getMessage() for r in caplog.records if "drawing the layout" in r.getMessage()]
    what = f"drawing the layout {profile['name']!r} (printed with the standard fields)"
    assert written == [f"printing: {what} failed (ValueError: {OVER})"]  # once for the two: once a minute

    # a draft somebody is trying out is not printed as something else: it fails as it did
    printing = c.app.state.printing
    with pytest.raises(ValueError, match=OVER):
        printing.queue(DEMO, printing.printer("wok1"), title="Sample", profile=profile)
