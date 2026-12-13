"""A ticket's dishes in English, in Chinese or in both (docs/kitchen-names.md): the two switches of the
Dishes field of a ticket and of a pack sheet, "English names" and "Chinese names".

Both on is the line a ticket always printed, the Chinese first; one on is that language's name alone. No
dish is ever left with no name: a dish nobody gave a Chinese name prints its English on a Chinese ticket,
neither switch is kept as both, and a dish rung before there were two names prints as it was rung."""

from __future__ import annotations

import copy
from dataclasses import replace
from typing import Any

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.menu import admin
from pos.menu.service import MenuService, load_definitions
from pos.printing.escpos import Builder
from pos.printing.layouts import (
    FIELD_CATALOG,
    clean_profile,
    default_profiles,
    is_standard_profile,
    render_paper_with_profile,
    sample_for_profile,
    standard_elements,
    upgraded_layouts,
)
from pos.printing.printers import Printer
from pos.printing.reading import Takes, kitchen_changes, ticket_for, ticket_lines
from pos.printing.script import clean, pages, play
from pos.printing.service import PrintService
from pos.printing.star import StarBuilder
from pos.printing.ticket import SCRIPT, Ticket, TicketLine, Words, ascii_only, render
from pos.settings import SettingStore
from pos.sync.oplog import OpStore, replay

from ..conftest import T0, office
from ..orders.test_menu_orders import DINNER, payload
from .fake_printer import decode
from .test_layouts_drawn import paper_of, said
from .test_stations import TAKEOUT

LANGUAGES = {"both": {}, "English": {"show_chinese": False}, "Chinese": {"show_english": False}}
"""The switches of Dishes that are not as they start, for each way a paper can name its dishes."""

CHICKEN = {
    "variant_id": "GTC:quart",
    "entry_id": "dinner:87",
    "selections": [{"group_id": "spice", "option_id": "spice:extra"}, {"group_id": "rice", "option_id": "rice:brown"}],
}
ROLL = {"variant_id": "CALROLL:roll"}  # the sushi bar's: `menu` leaves its ticket no Chinese name
EGG_ROLL = {"variant_id": "EGGROLL:regular", "entry_id": "dinner:1"}  # a Chinese ticket name and no English one


def menu() -> MenuService:
    """The sample menu with a dish whose ticket has both names: General Tso's, `左宗鸡` and `GEN TSO CHK`."""
    defs = load_definitions("restaurant")
    names = {**defs.items["GTC"].names, "kitchen": "GEN TSO CHK"}
    assert names["kitchen_zh"] == "左宗鸡"
    chicken = {**admin.encode(defs.items["GTC"]), "names": names}
    roll = {**admin.encode(defs.items["CALROLL"]), "names": {"en": "California Roll", "kitchen": "CAL ROLL"}}
    changes = [TAKEOUT, *({"kind": "item", "op": "put", "data": dish} for dish in (chicken, roll))]
    defs = admin.apply(defs, changes)
    assert admin.problems(defs)[0] == []
    return MenuService(defs, now=lambda: DINNER)


def dishes(profile_or_elements: Any) -> dict[str, Any]:
    """The Dishes field of a layout."""
    elements = profile_or_elements["elements"] if isinstance(profile_or_elements, dict) else profile_or_elements
    return next(el for el in elements if el.get("kind") == "field" and el.get("field") == "dishes")


def layout(doc_type: str, language: str, **more: Any) -> dict[str, Any]:
    """The standard layout of a paper with its dishes in `language` (a name of `LANGUAGES`), as the hub
    keeps it."""
    elements = standard_elements(doc_type)
    field = dishes(elements)
    field["options"] = {**field["options"], **LANGUAGES[language], **more}
    raw = {"id": f"{doc_type}-{language}", "name": language, "doc_type": doc_type, "elements": elements}
    return clean_profile(raw, set())


def lines(paper: Any, profile: dict[str, Any]) -> list[str]:
    """What the paper says under the profile, line by line, having been played on both printers."""
    script = pages(render_paper_with_profile(paper, profile, dialect=SCRIPT))
    for builder in (Builder, StarBuilder):
        assert play(clean(script), builder)
    return said(script[0])


def named(said_lines: list[str]) -> list[str]:
    """The lines of a paper that name a dish (`1 x ...`, and `[ ] 1 x ...` on a pack sheet), without the
    dish's seat or bag mark. What goes in the bag with the dishes (`2 x Chopsticks`) is no dish."""
    dishes_ = [line for line in said_lines if " x " in line and not line.endswith(GOES_IN)]
    return [line.removeprefix("[ ] ").split(" [")[0] for line in dishes_]


GOES_IN = ("Chopsticks", "Napkins", "Forks")


# The switches ---------------------------------------------------------------------------------------------


@pytest.mark.parametrize("doc_type", ["ticket", "pack"])
def test_dishes_starts_with_both_languages_on_and_only_dishes_has_the_switches(doc_type):
    with_them = [spec["field"] for spec in FIELD_CATALOG[doc_type] if "show_english" in (spec.get("options") or {})]
    assert with_them == ["dishes"]
    options = dishes(standard_elements(doc_type))["options"]
    assert (options["show_english"], options["show_chinese"]) == (True, True)
    assert all(is_standard_profile(profile) for profile in default_profiles())
    # no bill and no bag label has them: a bill names a dish as the menu does
    for other in ("bill", "labels"):
        assert not any("show_english" in (spec.get("options") or {}) for spec in FIELD_CATALOG[other])


@pytest.mark.parametrize("doc_type", ["ticket", "pack"])
def test_neither_language_is_kept_as_both(doc_type):
    kept = dishes(layout(doc_type, "both", show_english=False, show_chinese=False))["options"]
    assert (kept["show_english"], kept["show_chinese"]) == (True, True)
    one = dishes(layout(doc_type, "Chinese"))["options"]
    assert (one["show_english"], one["show_chinese"]) == (False, True)
    one = dishes(layout(doc_type, "English"))["options"]
    assert (one["show_english"], one["show_chinese"]) == (True, False)
    # a layout that reaches the renderer with neither (never kept that way) names its dishes all the same
    bare = layout(doc_type, "both")
    dishes(bare)["options"].update(show_english=False, show_chinese=False)
    paper = sample_for_profile({"doc_type": doc_type})
    assert named(lines(paper, bare)) == named(lines(paper, layout(doc_type, "both")))


def test_a_layout_saved_before_the_switches_has_them_on_and_is_still_the_standard_one():
    def before(profile: dict[str, Any]) -> dict[str, Any]:
        old = copy.deepcopy(profile)
        for el in old["elements"]:
            if el.get("field") == "dishes":
                del el["options"]["show_english"], el["options"]["show_chinese"]
        return old

    fresh = [p for p in default_profiles() if p["doc_type"] in ("ticket", "pack")]
    stored = {"profiles": [before(p) for p in fresh], "logos": []}
    assert not any(is_standard_profile(p) for p in stored["profiles"])  # compared whole, it would not be
    now = upgraded_layouts(stored)
    assert now["profiles"] == fresh and all(is_standard_profile(p) for p in now["profiles"])
    assert "show_english" not in dishes(stored["profiles"][0])["options"]  # what was read is not changed
    assert upgraded_layouts(now) is now  # nothing more to bring up to date

    # one a manager changed keeps what they chose and gains the two, on: it prints both, as it did
    changed = before(fresh[0])
    dishes(changed)["options"]["show_seats"] = False
    dishes(changed)["size"] = "large"
    kept = dishes(upgraded_layouts({"profiles": [changed], "logos": []})["profiles"][0])
    assert (kept["size"], kept["options"]["show_seats"]) == ("large", False)
    assert (kept["options"]["show_english"], kept["options"]["show_chinese"]) == (True, True)

    # Dishes moved into a row or a box is found there
    field = before(fresh[0])["elements"]
    held = next(el for el in field if el.get("field") == "dishes")
    row = {"id": "r", "kind": "grid_row", "enabled": True, "cells": [{"id": "c", "flex": 12, "elements": [held]}]}
    box = {"id": "x", "kind": "box", "enabled": True, "elements": [copy.deepcopy(held)]}
    moved = upgraded_layouts({"profiles": [{**fresh[0], "elements": [row, box]}], "logos": []})["profiles"][0]
    in_row, in_box = moved["elements"][0]["cells"][0]["elements"][0], moved["elements"][1]["elements"][0]
    assert in_row["options"]["show_chinese"] is True and in_box["options"]["show_english"] is True


# A dish in one language -----------------------------------------------------------------------------------


def test_a_dish_is_itself_in_both_and_its_words_alone_in_one():
    whole = TicketLine(
        2,
        "左宗鸡 GEN TSO CHK (Qt)",
        ("加辣", "蛋卷 EGG ROLL"),
        header="87 套餐 COMBO",
        note="no msg",
        seat=3,
        english=Words("GEN TSO CHK (Qt)", ("加辣", "EGG ROLL"), "87 COMBO"),
        chinese=Words("左宗鸡 (Qt)", ("加辣", "蛋卷"), "87 套餐"),
    )
    assert whole.in_language(None) is whole
    english, chinese = whole.in_language("en"), whole.in_language("zh")
    assert (english.label, english.modifiers, english.header) == ("GEN TSO CHK (Qt)", ("加辣", "EGG ROLL"), "87 COMBO")
    assert (chinese.label, chinese.modifiers, chinese.header) == ("左宗鸡 (Qt)", ("加辣", "蛋卷"), "87 套餐")
    # nothing else of the dish changes with the language
    assert replace(english, label="", modifiers=(), header=None) == replace(whole, label="", modifiers=(), header=None)
    # a dish with no words of its own in a language prints as it is, in that language too
    plain = TicketLine(1, "CAL ROLL")
    assert plain.in_language("zh") is plain and plain.in_language("en") is plain
    # a printer that cannot print Chinese gets the dish with nothing to print in its place
    cut = ascii_only(Ticket("Wok", "new", "o", 1, "12", lines=(whole,))).lines[0]
    assert (cut.label, cut.english, cut.chinese) == ("[CJK]", None, None)


@pytest.mark.parametrize("doc_type", ["ticket", "pack"])
def test_the_sample_names_its_dishes_in_the_language_of_the_layout(doc_type):
    paper = sample_for_profile({"doc_type": doc_type}, scenario="dine_in" if doc_type == "ticket" else None)
    both, english, chinese = (named(lines(paper, layout(doc_type, name))) for name in LANGUAGES)
    assert len(both) == len(english) == len(chinese) >= 3  # the same dishes, each with a name, on every paper
    assert all(line.isascii() for line in english)
    assert english != both and chinese != both and english != chinese
    if doc_type == "ticket":
        assert both == ["1 x 左宗鸡 General Gao's Chicken (Qt)", "2 x 宫保鸡丁 Kung Pao Chicken (Pt)", "1 x 麻婆豆腐"]
        assert english == ["1 x General Gao's Chicken (Qt)", "2 x Kung Pao Chicken (Pt)", "1 x Mapo Tofu"]
        assert chinese == ["1 x 左宗鸡 (Qt)", "2 x 宫保鸡丁 (Pt)", "1 x 麻婆豆腐"]
    else:
        # the tray with no Chinese name is on the Chinese sheet in English
        assert chinese[-1] == english[-1] == both[-1] == "2 x Cucumber Salad Tray"


def test_english_alone_is_the_printer_s_own_letters_and_chinese_is_drawn():
    """On an Epson a line with Chinese in it is drawn by the hub, and a line of plain letters is the
    printer's own: a ticket in English alone no longer draws the lines of its dishes."""
    paper = sample_for_profile({"doc_type": "ticket"}, scenario="dine_in")

    def printed(language: str) -> Any:
        return decode(render_paper_with_profile(paper, layout("ticket", language), dialect="escpos"))

    english, chinese, both = printed("English"), printed("Chinese"), printed("both")
    assert any("General Gao" in line for line in english.text) and any("Mapo Tofu" in line for line in english.text)
    assert not any("General Gao" in line for line in chinese.text + both.text)  # drawn, with its Chinese
    assert len(english.images) < min(len(chinese.images), len(both.images))
    assert english.unknown == chinese.unknown == both.unknown == []
    # a Star draws every line: each paper still plays whole there (`lines`)
    assert named(lines(paper, layout("ticket", "Chinese")))


# From an order to its tickets -----------------------------------------------------------------------------


def hub(*stations: str, settings: SettingStore | None = None) -> TestClient:
    printers = [Printer(code, f"10.0.0.{n}", id=code) for n, code in enumerate(stations, 1)]
    return TestClient(
        create_app(
            OpStore(physical=lambda: T0 + 100),
            menu=menu(),
            printing=PrintService(printers, direct=False),
            settings=settings or SettingStore(),
        )
    )


def send(c: TestClient, order_id: str, *rung: dict[str, Any], **how: Any) -> str:
    """Opens the order with these dishes and sends them; the id its tickets are kept under."""
    how = how or {"table": "12", "order_type": "dine_in"}
    ops = [payload(f"{order_id}-open", "create", 0, **how)]
    ops += [
        payload(f"{order_id}-{n}", "add_line", n, line_id=f"L{n}", item="?", request=dish)
        for n, dish in enumerate(rung, 1)
    ]
    ops.append(payload(f"{order_id}-fire", "fire", 50, course="*"))
    assert c.post(f"/orders/{order_id}/ops", json=[{**op, "order_id": order_id} for op in ops]).status_code == 202
    return ops[-1]["op_id"]


def in_language(c: TestClient, mgr: dict[str, str], language: str) -> None:
    """Saves the kitchen ticket's own layout with its dishes in `language`."""
    profiles = copy.deepcopy(c.get("/settings/print_layouts").json()["profiles"])
    field = dishes(next(p for p in profiles if p["id"] == "ticket-default"))
    field["options"] = {**field["options"], "show_english": True, "show_chinese": True, **LANGUAGES[language]}
    kept = c.put("/settings/print_layouts", json={"profiles": profiles, "logos": []}, headers=mgr)
    assert kept.status_code == 200, kept.text


def test_a_kitchen_s_ticket_names_its_dishes_in_the_language_its_layout_says():
    c = hub("wok", "sushi", "fryer")
    mgr = office(c)
    seen = {}
    for nth, language in enumerate(LANGUAGES):
        in_language(c, mgr, language)
        key = send(c, f"o{nth}", CHICKEN, ROLL, EGG_ROLL)
        papers = {station: said(paper_of(c, mgr, f"{key}:{station}")) for station in ("wok", "sushi", "fryer")}
        seen[language] = {station: named(told) for station, told in papers.items()}
        # the chicken's choices have one word each, whatever the language (they are no dishes)
        assert {"+ 加辣", "+ 糙米"} <= {line.strip() for line in papers["wok"]}, papers["wok"]
    assert seen["both"]["wok"] == ["1 x 左宗鸡 GEN TSO CHK (Qt)"]
    assert seen["English"]["wok"] == ["1 x GEN TSO CHK (Qt)"]
    assert seen["Chinese"]["wok"] == ["1 x 左宗鸡 (Qt)"]
    # a dish with no Chinese name is in English on the Chinese ticket: never a line with no name
    assert seen["both"]["sushi"] == seen["English"]["sushi"] == seen["Chinese"]["sushi"] == ["1 x CAL ROLL"]
    # a dish with a Chinese name alone is called what the menu calls it where the ticket is in English
    assert seen["both"]["fryer"] == seen["Chinese"]["fryer"] == ["1 x 蛋卷"]
    assert seen["English"]["fryer"] == ["1 x Egg roll"]


def test_the_ticket_nobody_changed_prints_both_names_by_the_standard_renderer():
    c = hub("wok")
    key = send(c, "o1", CHICKEN)
    ops = c.app.state.store.for_order("o1")
    before, after = replay(ops[:-1], "o1"), replay(ops, "o1")
    sent, voided = kitchen_changes(before, after)
    ticket = ticket_for(after, sent, voided, station="Wok", ticket_no=1, routes=None)
    (line,) = ticket.lines
    assert line.label == "左宗鸡 GEN TSO CHK (Qt)" and line.modifiers == ("加辣", "糙米")
    # each language alone is carried with the dish, for a layout that asks for one
    assert line.english == Words("GEN TSO CHK (Qt)", ("加辣", "糙米"))
    assert line.chinese == Words("左宗鸡 (Qt)", ("加辣", "糙米"))
    # the standard ticket knows nothing of the languages: its line is the whole one, as it always was
    assert "1 x 左宗鸡 GEN TSO CHK (Qt)" in said(paper_of(c, office(c), f"{key}:wok"))
    whole = pages(render(ticket, dialect=SCRIPT))
    assert said(whole[0]) == said(pages(render(replace(ticket, lines=(replace(line, english=None, chinese=None),)),
                                                dialect=SCRIPT))[0])  # fmt: skip


def test_a_dish_rung_before_there_were_two_names_prints_as_it_was_rung_in_every_language():
    """Its order line keeps the one label there was (`priced.kitchen[].label`) and nothing for a language."""
    c = hub("wok")
    send(c, "old", CHICKEN)
    (line,) = replay(c.app.state.store.for_order("old"), "old").lines.values()
    assert "alone" in line.priced["kitchen"][0]  # (rung today it keeps both)
    kept = copy.deepcopy(dict(line.priced))
    for k in kept["kitchen"]:
        del k["alone"]
    (read,) = ticket_lines([replace(line, priced=kept)], None, void=False)
    assert (read.english, read.chinese) == (None, None)
    for language in ("en", "zh", None):
        assert read.in_language(language) is read and read.label == "左宗鸡 GEN TSO CHK (Qt)"


def test_a_ticket_that_leaves_a_choice_off_leaves_it_off_in_each_language():
    """A station's ticket does not list the choices the menu hides from it (`hidden_at`): the words of one
    language are of the choices that ticket lists, one for one."""
    c = hub("wok")
    send(c, "o1", CHICKEN)
    (line,) = replay(c.app.state.store.for_order("o1"), "o1").lines.values()
    kept = copy.deepcopy(dict(line.priced))
    (k,) = kept["kitchen"]
    assert k["labels"] == ["加辣", "糙米"]
    # as the menu engine writes it where the second choice is a dish, hidden from the wok
    k["labels"] = ["加辣", "蛋卷 EGG ROLL"]
    k["alone"] = {
        "en": {"label": "GEN TSO CHK (Qt)", "labels": ["加辣", "EGG ROLL"]},
        "zh": {"label": "左宗鸡 (Qt)", "labels": ["加辣", "蛋卷"]},
    }
    line = replace(line, priced=kept)
    (whole,) = ticket_lines([line], None, void=False)
    assert whole.english == Words("GEN TSO CHK (Qt)", ("加辣", "EGG ROLL"))
    assert whole.chinese == Words("左宗鸡 (Qt)", ("加辣", "蛋卷"))
    k["hidden"] = [[], ["wok"]]
    (short,) = ticket_lines([replace(line, priced=copy.deepcopy(kept))], Takes(own=frozenset({"wok"})), void=False)
    assert short.modifiers == ("加辣",)
    assert (short.english, short.chinese) == (Words("GEN TSO CHK (Qt)", ("加辣",)), Words("左宗鸡 (Qt)", ("加辣",)))
