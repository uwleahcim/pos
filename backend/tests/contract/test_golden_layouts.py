"""The sample papers the layout editor draws by itself are held to the hub's (`golden_layouts.json`, beside
this file).

The hub lays out every paper, and the editor of the layouts asks it for a sample under the draft
(`POST /print/layouts/preview`). The app does not wait for that answer to redraw: it draws the same sample
itself first (`buildInstantPreview` in apps/pos_app/lib/print_layouts/preview.dart), which makes it a second
copy of the hub's sample papers (`pos.printing.layouts.samples`) and of its layout renderer
(`pos.printing.layouts.render`). A second copy drifts: the paper a manager is looking at changes under
their eyes when the hub's answer comes.

So every paper in `golden_layouts.json` is laid out by the hub's own code, in `build` below, and this test
fails when the file says anything else: after a change to a sample or to the renderer, write the file again
(`POS_GOLDEN_WRITE=1 pytest tests/contract`) and read the difference. The app's test
(apps/pos_app/test/golden_layouts_test.dart) reads the same file and holds the Dart code to it, as
`golden.json` holds the app's arithmetic (`test_golden.py`).

What the examples are: the layouts of `layouts()` below, each under every kind of order the editor offers
for its paper. Between them they turn every field of every paper on, change every option and every style,
and add everything a manager can add.

What they leave out, because the two sides differ there on purpose or cannot be compared:

- The dots of a 2D barcode. The app draws a stand-in until the hub's own comes; the examples keep what the
  barcode says, its kind, its size and its side.
- A logo with no picture to draw. The hub prints nothing; the app says so in a line of the sample, so that
  whoever added the logo sees where it will stand.
- A profile nobody changed. The hub prints it by the renderer that was there before the layouts, byte for
  byte as before; the app lays its elements out like any other profile's. What the two say is held to be the
  same, word for word, by the app's test; how they say it is not.
"""

from __future__ import annotations

import base64
import copy
import json
import os
from collections.abc import Iterable, Iterator
from datetime import datetime
from pathlib import Path
from typing import Any

from pos.printing import barcodes
from pos.printing.layouts import (
    FIELD_CATALOG,
    clean_print_layouts,
    default_profiles,
    is_standard_profile,
    render_paper_with_profile,
    sample_for_profile,
    standard_elements,
    standard_field_elements,
)
from pos.printing.script import pages
from pos.printing.ticket import SCRIPT
from pos.restaurant import MADE_UP

GOLDEN = Path(__file__).parent / "golden_layouts.json"

AT = datetime(2026, 12, 2, 18, 42)
"""When every sample is printed: the minute the app's own samples say."""

KINDS: dict[str, tuple[str | None, ...]] = {
    "ticket": ("dine_in", "takeout", "delivery", "bar"),
    "bill": ("unpaid", "paid", "delivery"),
    "pack": (None,),
    "labels": (None,),
}
"""The kinds of order the editor offers a sample of, for each paper (`_previewPane` in the app's
lib/screens/print_layouts/preview.dart). A pack sheet and a bag label have one sample each."""

PAPERS = {"ticket": "A ticket", "bill": "A bill", "pack": "A pack sheet", "labels": "A bag label"}

LOGO = {
    "id": "logo-mark",
    "name": "Mark",
    "width": 16,
    "height": 8,
    "bits_b64": base64.b64encode(bytes([0xFF, 0xFF, 0x81, 0x81, 0xBD, 0xBD, 0xA5, 0xA5] * 2)).decode(),
}
"""A picture of sixteen dots by eight, for the layouts that carry a logo."""

SIZES = ("small", "medium", "size7", "large-wide", "medium-tall", "xlarge", "normal", "size3-tall-wide")
SIDES = {"left": "center", "center": "right", "right": "left"}
STYLES = ("double", "solid", "stars")


def fields_of(elements: Iterable[dict[str, Any]]) -> Iterator[dict[str, Any]]:
    """Every field among `elements`, the ones in a row or a box too."""
    for el in elements:
        if el["kind"] == "field":
            yield el
        for cell in el.get("cells", ()):
            yield from fields_of(cell["elements"])
        yield from fields_of(el.get("elements", ()))


def all_on(elements: list[dict[str, Any]]) -> list[dict[str, Any]]:
    out = copy.deepcopy(elements)
    for field in fields_of(out):
        field["enabled"] = True
    return out


def text(eid: str, words: str, **how: Any) -> dict[str, Any]:
    said = {"size": "normal", "bold": False, "align": "left", "invert": False, **how}
    return {"id": eid, "kind": "custom_text", "enabled": True, "text": words, **said}


TOO_LONG = "The hours, twice over"
"""The caption of the barcode whose data does not fit its kind. It is on no paper, as its code is on none."""


def added() -> list[dict[str, Any]]:
    """One of everything a manager can add to a paper, and every placeholder a text can name."""
    every = "{order_id} {short_id} {order_no} {ticket_no} {table} {guests} {customer} {channel} {server} {station}"
    money = "{total} {subtotal} {due} {date} {time} {location} {phone} {delivery_note} {not_a_placeholder}"
    place = "{restaurant_address}|{restaurant_phone}|{restaurant_fax}|{restaurant_email}|{restaurant_website}"
    return [
        text("t-every", every, size="small"),
        text("t-money", money, size="medium", bold=True, align="center"),
        text("t-where", "{address}\n{address_url}\n{maps_url}", align="right", invert=True),
        text("t-place", place),
        text("t-hours", "Open\n{restaurant_hours}", align="center"),
        text("t-nothing", "{table}{channel}"),  # says nothing on a paper with neither: no line is printed
        {"id": "d-double", "kind": "divider", "enabled": True, "style": "double"},
        {"id": "d-solid", "kind": "divider", "enabled": True, "style": "solid"},
        {"id": "d-stars", "kind": "divider", "enabled": True, "style": "stars"},
        {"id": "d-dashed", "kind": "divider", "enabled": True, "style": "dashed"},
        {"id": "s-three", "kind": "spacer", "enabled": True, "lines": 3},
        {
            "id": "tip-before",
            "kind": "tip_guide",
            "enabled": True,
            "percents": [15, 18, 20, 25],
            "tip_base": "pre_tax",
            "tip_line": True,
            "signature_line": True,
            "size": "normal",
            "align": "left",
        },
        {
            "id": "tip-after",
            "kind": "tip_guide",
            "enabled": True,
            "percents": [15, 25],
            "round_ups": [1, 5, 10],
            "tip_base": "after_tax",
            "tip_line": False,
            "signature_line": False,
            "size": "small",
            "align": "center",
        },
        {
            "id": "b-order",
            "kind": "barcode_2d",
            "enabled": True,
            "symbology": "qr",
            "preset": "custom",
            "data": "https://example.com/o/{order_id}",
            "caption": "Scan {short_id}",
            "size": "medium",
            "align": "center",
        },
        {
            "id": "b-map",  # on a paper with no address this one is not printed
            "kind": "barcode_2d",
            "enabled": True,
            "symbology": "datamatrix",
            "preset": "delivery_address",
            "data": "{maps_url}",
            "caption": "",
            "size": "small",
            "align": "left",
        },
        {
            "id": "b-hours",  # what it says is of several lines: they go in on one
            "kind": "barcode_2d",
            "enabled": True,
            "symbology": "pdf417",
            "preset": "custom",
            "data": "{restaurant_hours}",
            "caption": "{restaurant_hours}",
            "size": "large",
            "align": "right",
        },
        {
            "id": "b-none",  # says nothing: the order's id goes in
            "kind": "barcode_2d",
            "enabled": True,
            "symbology": "qr",
            "preset": "custom",
            "data": "{table}",
            "caption": "",
            "size": "small",
            "align": "center",
        },
        {
            "id": "b-long",  # what it says comes to more than its kind holds: no code, and no caption either
            "kind": "barcode_2d",
            "enabled": True,
            "symbology": "datamatrix",
            "preset": "custom",
            "data": "{restaurant_hours} / {restaurant_hours}",
            "caption": TOO_LONG,
            "size": "small",
            "align": "center",
        },
        {"id": "l-named", "kind": "logo", "enabled": True, "logo_id": LOGO["id"], "size": "small", "align": "right"},
        {"id": "l-first", "kind": "logo", "enabled": True, "logo_id": "", "size": "full", "align": "center"},
        {
            "id": "x-words",
            "kind": "box",
            "enabled": True,
            "style": "double",
            "margin": 8,
            "padding": 10,
            "invert": False,
            "collapse_empty": True,
            "elements": [text("x-words-1", "Boxed for {customer}", bold=True), text("x-words-2", "{time}")],
        },
        {
            "id": "x-nothing-said",  # what is in it says nothing and it is kept all the same: an empty line
            "kind": "box",
            "enabled": True,
            "style": "stars",
            "margin": 12,
            "padding": 12,
            "invert": True,
            "collapse_empty": False,
            "elements": [text("x-nothing-said-1", "{table}{channel}")],
        },
        {
            "id": "x-folded",  # the same, and it folds away
            "kind": "box",
            "enabled": True,
            "style": "solid",
            "margin": 12,
            "padding": 12,
            "invert": False,
            "collapse_empty": True,
            "elements": [text("x-folded-1", "{table}{channel}")],
        },
        {
            "id": "x-empty",  # nothing is in it: it is not printed, kept or not
            "kind": "box",
            "enabled": True,
            "style": "solid",
            "margin": 12,
            "padding": 12,
            "invert": False,
            "collapse_empty": False,
            "elements": [],
        },
        {
            "id": "g-three",
            "kind": "grid_row",
            "enabled": True,
            "border": "grid",
            "valign": "center",
            "gap": 8,
            "padding": 4,
            "collapse_empty": True,
            "cells": [
                {"id": "g-three-1", "flex": 2, "invert": True, "elements": [text("g-three-1a", "{date}")]},
                {"id": "g-three-2", "flex": 3, "invert": False, "elements": [text("g-three-2a", "{delivery_note}")]},
                {"id": "g-three-3", "flex": 1, "invert": False, "elements": [text("g-three-3a", "R", align="right")]},
            ],
        },
        {
            "id": "g-kept",  # a cell that says nothing (on a paper with no table and no channel) is kept, empty
            "kind": "grid_row",
            "enabled": True,
            "border": "top_bottom",
            "valign": "bottom",
            "gap": 16,
            "padding": 6,
            "collapse_empty": False,
            "cells": [
                {"id": "g-kept-1", "flex": 6, "invert": False, "elements": [text("g-kept-1a", "{table}{channel}")]},
                {"id": "g-kept-2", "flex": 6, "invert": False, "elements": [text("g-kept-2a", "{time}")]},
            ],
        },
        {
            "id": "g-nothing",  # on a paper with no table its one cell says nothing: the row is not printed
            "kind": "grid_row",
            "enabled": True,
            "border": "box",
            "valign": "top",
            "gap": 16,
            "padding": 6,
            "collapse_empty": False,
            "cells": [
                {"id": "g-nothing-1", "flex": 6, "invert": False, "elements": [text("g-nothing-1a", "{table}")]},
            ],
        },
        {**text("t-off", "Not printed: it is turned off"), "enabled": False},
    ]


def turned(doc_type: str) -> list[dict[str, Any]]:
    """The standard layout with every field on and every switch of every field the other way; a rule is of
    another style."""
    out = all_on(standard_elements(doc_type))
    for nth, field in enumerate(fields_of(out)):
        for option, value in field.get("options", {}).items():
            if isinstance(value, bool):
                field["options"][option] = not value
            elif option == "style":
                field["options"][option] = STYLES[nth % len(STYLES)]
    return out


def restyled(doc_type: str) -> list[dict[str, Any]]:
    """The standard layout with every field on, in another size, on another side, bold where it was not and
    white on black where it was not; what stands under a dish is small."""
    out = all_on(standard_elements(doc_type))
    for nth, field in enumerate(fields_of(out)):
        field["size"] = SIZES[nth % len(SIZES)]
        field["align"] = SIDES[field["align"]]
        field["bold"] = not field["bold"]
        field["invert"] = not field["invert"]
        if "mod_size" in field.get("options", {}):
            field["options"]["mod_size"] = "small"
    return out


LANGUAGES = {"English": "show_chinese", "Chinese": "show_english"}
"""The two languages a paper can print its dishes in alone, and the switch of the Dishes field that is off
for each (the other language's): `pos.menu.kitchen_names`. Both off is both on once the layout is kept, which
is what "every switch the other way" below shows."""


def in_one(doc_type: str, off: str) -> list[dict[str, Any]]:
    """The standard layout with its dishes in one language alone: the switch `off` of the Dishes field is."""
    out = copy.deepcopy(standard_elements(doc_type))
    told = [field for field in fields_of(out) if off in field.get("options", {})]
    assert [field["field"] for field in told] == ["dishes"], doc_type
    told[0]["options"][off] = False
    return out


ARRANGED = {"side by side, the English first": "english_first", "one above the other": "names_stacked"}
"""The two choices of the Dishes field for a paper that prints both names of a dish, and the option that is
on for each. Both on is in "every switch the other way" below, which turns both languages off as well and so
prints both."""


def arranged(doc_type: str, on: str) -> list[dict[str, Any]]:
    """The standard layout with its dishes' two names arranged another way: the option `on` of Dishes is."""
    out = copy.deepcopy(standard_elements(doc_type))
    told = [field for field in fields_of(out) if on in field.get("options", {})]
    assert [field["field"] for field in told] == ["dishes"], doc_type
    told[0]["options"][on] = True
    return out


SET_APART = {"bill": ("delivery_banner",), "pack": ("packed_by", "checked_by")}
"""The fields that set themselves off from what is above them when they stand by themselves: a rule over the
delivery banner, a line fed before "Packed by" and "Checked by". Inside a row or a box they do not, and the
line to sign on is as long as the cell or the box leaves room for."""


def set_apart(doc_type: str, *, boxed: bool) -> list[dict[str, Any]]:
    """A layout of the fields of `SET_APART` and nothing else of the paper's own: side by side in a row, or
    together in a box, under a line of words."""
    fields = [f for f in all_on(standard_field_elements(doc_type)) if f["field"] in SET_APART[doc_type]]
    assert [f["field"] for f in fields] == list(SET_APART[doc_type])
    above = text("a-above", "Above")
    if boxed:  # (a box with all the rim, margin and padding there is: 294 dots are left inside it of 576)
        box = {"id": "a-box", "kind": "box", "enabled": True, "style": "double", "margin": 96, "padding": 36,
               "invert": True, "collapse_empty": True, "elements": fields}  # fmt: skip
        return [above, box]
    cells = [{"id": f"a-row-{nth}", "flex": 6, "invert": False, "elements": [f]} for nth, f in enumerate(fields)]
    if len(cells) == 1:
        cells.append({"id": "a-row-beside", "flex": 6, "invert": False, "elements": [text("a-beside", "{total}")]})
    row = {"id": "a-row", "kind": "grid_row", "enabled": True, "border": "none", "valign": "top", "gap": 16,
           "padding": 6, "collapse_empty": True, "cells": cells}  # fmt: skip
    return [above, row]


def layouts() -> list[tuple[str, dict[str, Any], tuple[str | None, ...]]]:
    """Each layout the papers are laid out by: what it shows, the profile, and the kinds of order it is
    shown under (None: the kind the profile itself is for, which is what the editor opens with)."""
    ready = default_profiles()
    usual = {profile["doc_type"]: profile for profile in ready if profile["is_default"]}
    out: list[tuple[str, dict[str, Any], tuple[str | None, ...]]] = []
    for doc_type, base in usual.items():
        paper = PAPERS[doc_type]
        everything = [*all_on(standard_field_elements(doc_type)), *added()]
        out += [
            (f"{paper} with every field on, one to a line, and one of everything that can be added to it",
             {**base, "elements": everything}, KINDS[doc_type]),
            (f"{paper} with every switch of every field the other way",
             {**base, "elements": turned(doc_type)}, KINDS[doc_type]),
            (f"{paper} with every field in another size and on another side",
             {**base, "elements": restyled(doc_type)}, KINDS[doc_type]),
        ]  # fmt: skip
        if doc_type in ("ticket", "pack"):
            out += [
                (f"{paper} with its dishes in {language} alone",
                 {**base, "elements": in_one(doc_type, off)}, KINDS[doc_type])
                for language, off in LANGUAGES.items()
            ]  # fmt: skip
            out += [
                (f"{paper} with its dishes' two names {how}",
                 {**base, "elements": arranged(doc_type, on)}, KINDS[doc_type])
                for how, on in ARRANGED.items()
            ]  # fmt: skip
        if doc_type in SET_APART:
            kinds = ("delivery",) if doc_type == "bill" else KINDS[doc_type]
            what = "its delivery banner" if doc_type == "bill" else "its lines to sign on"
            out += [
                (f"{paper} with {what} in a row", {**base, "elements": set_apart(doc_type, boxed=False)}, kinds),
                (f"{paper} with {what} in a box", {**base, "elements": set_apart(doc_type, boxed=True)}, kinds),
            ]
    out += [
        (f"{profile['name']}, as it comes, on the narrow roll", {**profile, "paper_width": "58mm"}, (None,))
        for profile in ready
    ]
    return out


def unchanged() -> list[tuple[str, dict[str, Any], tuple[str | None, ...]]]:
    """The profiles a location starts with, as they come: the hub prints these by the renderer from before
    the layouts."""
    usual = [profile for profile in default_profiles() if profile["is_default"]]
    return [(f"{profile['name']}, as it comes", profile, KINDS[profile["doc_type"]]) for profile in usual]


def kept(profile: dict[str, Any]) -> dict[str, Any]:
    """The profile as the hub keeps it once it is saved, which is how the editor has it."""
    saved = clean_print_layouts({"profiles": [profile], "logos": [LOGO]})
    return next(p for p in saved["profiles"] if p["id"] == profile["id"])


def without_dots(step: dict[str, Any]) -> dict[str, Any]:
    """A step of a paper, a 2D barcode without its dots (the app draws a stand-in for them)."""
    if step["k"] == "barcode":
        return {name: value for name, value in step.items() if name not in ("w", "h", "bits")}
    if step["k"] == "grid":
        return {**step, "cells": [{**c, "steps": [without_dots(s) for s in c["steps"]]} for c in step["cells"]]}
    if step["k"] == "box":
        return {**step, "steps": [without_dots(s) for s in step["steps"]]}
    return step


def laid_out(profile: dict[str, Any], kind: str | None) -> list[list[dict[str, Any]]]:
    """The hub's sample of `kind` under `profile`, as `POST /print/layouts/preview` answers where the
    restaurant has said nothing of itself."""
    paper = sample_for_profile(profile, scenario=kind, place=MADE_UP, at=AT)
    written = render_paper_with_profile(
        paper, profile, logos=[LOGO], dialect=SCRIPT, location=MADE_UP.name, place=MADE_UP
    )
    return [[without_dots(step) for step in page] for page in pages(written)]


def cases(of: list[tuple[str, dict[str, Any], tuple[str | None, ...]]], *, changed: bool) -> list[dict[str, Any]]:
    out = []
    for name, raw, kinds in of:
        profile = kept(raw)
        assert is_standard_profile(profile) is not changed, name
        papers = [{"kind": kind, "pages": laid_out(profile, kind)} for kind in kinds]
        out.append({"name": name, "profile": profile, "papers": papers})
    return out


def build() -> dict[str, Any]:
    return {
        "about": "Laid out by the hub's own code (backend/tests/contract/test_golden_layouts.py). "
        "Never edited by hand.",
        "at": AT.isoformat(),
        "logos": [LOGO],
        "layouts": cases(layouts(), changed=True),
        "unchanged": cases(unchanged(), changed=False),
    }


def written(examples: dict[str, Any]) -> str:
    """The file: a step of a paper and an element of a profile on a line each, so that a difference reads as
    the lines that changed."""
    lines: list[str] = []

    def whole(value: Any) -> str:
        lines.append(json.dumps(value, ensure_ascii=False, separators=(", ", ": ")))
        return f"\x00{len(lines) - 1}\x00"

    def folded(value: Any, *, under: str = "") -> Any:
        if isinstance(value, dict):
            if under in ("elements", "pages", "logos"):
                return whole(value)
            return {name: folded(inner, under=name) for name, inner in value.items()}
        if isinstance(value, list):
            return [folded(inner, under="pages" if under == "pages" else under) for inner in value]
        return value

    text = json.dumps(folded(examples), indent=1, ensure_ascii=False)
    for nth, line in enumerate(lines):
        text = text.replace(json.dumps(f"\x00{nth}\x00"), line)
    return text + "\n"


def test_the_papers_are_what_the_hub_lays_out():
    examples = build()
    if os.environ.get("POS_GOLDEN_WRITE"):
        GOLDEN.write_text(written(examples), encoding="utf-8")
    assert GOLDEN.exists(), "no golden_layouts.json: POS_GOLDEN_WRITE=1 pytest tests/contract writes it"
    held = json.loads(GOLDEN.read_text(encoding="utf-8"))
    assert held == json.loads(written(examples)), (
        "golden_layouts.json is not what the hub lays out now. If a sample paper or the layout renderer was "
        "changed on purpose: POS_GOLDEN_WRITE=1 pytest tests/contract, read the difference, and bring the "
        "app's own sample after it (apps/pos_app/lib/print_layouts/preview.dart, held by "
        "apps/pos_app/test/golden_layouts_test.dart)."
    )


def test_the_file_reads_back_as_what_was_written():
    """A step and an element are written on a line each (`written`); that is still the same JSON."""
    examples = build()
    assert json.loads(written(examples)) == json.loads(json.dumps(examples))


def steps_of(page: Iterable[dict[str, Any]]) -> Iterator[dict[str, Any]]:
    for step in page:
        yield step
        for cell in step.get("cells", ()):
            yield from steps_of(cell["steps"])
        yield from steps_of(step.get("steps", ()))


def test_the_layouts_cover_what_they_are_for():
    """A layout that quietly stopped showing its point shows nothing: each of these is why one is there."""
    examples = build()
    by_paper: dict[str, list[dict[str, Any]]] = {}
    for layout in examples["layouts"]:
        by_paper.setdefault(layout["profile"]["doc_type"], []).append(layout)
    assert set(by_paper) == set(FIELD_CATALOG)

    for doc_type, shown in by_paper.items():
        # every field of the paper is on in one of them, and every kind of thing that can be added is there
        on = {f["field"] for layout in shown for f in fields_of(layout["profile"]["elements"]) if f["enabled"]}
        assert on == {spec["field"] for spec in FIELD_CATALOG[doc_type]}, doc_type
        kinds = {el["kind"] for layout in shown for el in layout["profile"]["elements"]}
        assert kinds >= {"logo", "barcode_2d", "custom_text", "tip_guide", "divider", "spacer", "grid_row", "box"}
        # every kind of order the editor offers is laid out, and the kind a profile is for by itself
        assert {paper["kind"] for layout in shown for paper in layout["papers"]} == {*KINDS[doc_type], None}
        # and a paper of each kind of step there is
        drawn = {s["k"] for layout in shown for paper in layout["papers"] for p in paper["pages"] for s in steps_of(p)}
        assert drawn >= {"line", "cols", "rule", "feed", "cut", "barcode", "bitmap", "grid", "box", "paper"}, doc_type

    narrow = [layout for layout in examples["layouts"] if layout["profile"]["paper_width"] == "58mm"]
    assert len(narrow) == len(default_profiles())
    assert all(paper["pages"][0][0] == {"k": "paper", "cols": 32} for layout in narrow for paper in layout["papers"])
    assert [len(paper["pages"]) for layout in by_paper["labels"] for paper in layout["papers"]] == [2, 2, 2, 2]

    # no dots of a barcode are kept, and every barcode still says what it holds
    codes = [s for layout in examples["layouts"] for paper in layout["papers"] for p in paper["pages"]
             for s in steps_of(p) if s["k"] == "barcode"]  # fmt: skip
    assert codes and all(set(code) == {"k", "sym", "data", "size", "align"} for code in codes)
    assert {code["sym"] for code in codes} == {"qr", "datamatrix", "pdf417"}
    # a code whose data is more than its kind holds is on no paper, and neither is its caption: the app's own
    # drawing leaves both off as well (the audit of 2026-12-10, fourth pass)
    assert sum(el["id"] == "b-long" for layout in examples["layouts"] for el in layout["profile"]["elements"]) == 4
    assert all(barcodes.too_much(code["sym"], code["data"]) is None for code in codes)
    assert TOO_LONG not in written(examples).replace(f'"caption": "{TOO_LONG}"', "")

    # a field that sets itself off stands by itself, in a row and in a box, and is drawn there as it means to
    apart = {doc_type: [layout for layout in by_paper[doc_type] if layout["name"].endswith(("in a row", "in a box"))]
             for doc_type in SET_APART}  # fmt: skip
    assert {doc_type: len(shown) for doc_type, shown in apart.items()} == {"bill": 2, "pack": 2}
    for layout in (*apart["bill"], *apart["pack"]):
        (page,) = layout["papers"][0]["pages"]
        assert [s["k"] for s in page] == ["line", "grid" if layout["name"].endswith("row") else "box", "feed", "cut"]
        within = [s for s in steps_of([page[1]]) if s["k"] not in ("grid", "box")]
        assert within and {s["k"] for s in within} == {"line"}, layout["name"]  # no rule over it, no line fed
    for layout in apart["pack"]:
        signed = [s["text"] for s in steps_of(layout["papers"][0]["pages"][0]) if "____" in s.get("text", "")]
        assert [words.rstrip("_") for words in signed] == ["Packed by  ", "Checked by "]
        # half the paper is 24 letters, and so is the inside of this box: the words and a line of twelve
        assert [len(words) for words in signed] == [23, 23], "the line is as long as there is room for"
    # by itself on the narrow roll the line to sign on fits the paper, and on the wide one it is thirty long
    for layout in by_paper["pack"]:
        if layout["name"].endswith(("in a row", "in a box")):
            continue
        cols = 32 if layout["profile"]["paper_width"] == "58mm" else 48
        for paper in layout["papers"]:
            signed = [s["text"] for s in steps_of(paper["pages"][0]) if s.get("text", "").startswith("Packed by")]
            assert signed and all(len(words) == min(41, cols - 1) for words in signed), layout["name"]

    # the profiles nobody changed are printed by the renderer from before the layouts: no row in them
    plain = [s["k"] for layout in examples["unchanged"] for paper in layout["papers"] for p in paper["pages"]
             for s in steps_of(p)]  # fmt: skip
    assert plain and "grid" not in plain
