"""How a paper arranges a dish's two names (docs/kitchen-names.md): the two choices of the Dishes field of a
ticket and of a pack sheet that prints both, "Side by side" or "Above and below", and "Chinese first" or
"English first".

Side by side with the Chinese first is the line a ticket always printed. Above and below is each language's
line as it prints alone, one under the other. A dish with one ticket name has nothing to arrange and prints
as it does side by side; so does a choice typed once. A layout that prints one language prints by neither
choice, and keeps both for when the other language is turned on again."""

from __future__ import annotations

import copy
from dataclasses import replace
from typing import Any

import pytest

from pos.printing.layouts import (
    FIELD_CATALOG,
    default_profiles,
    is_standard_profile,
    render_paper_with_profile,
    sample_for_profile,
    standard_elements,
    upgraded_layouts,
)
from pos.printing.reading import ticket_lines
from pos.printing.ticket import Ticket, TicketLine, Words, ascii_only
from pos.sync.oplog import replay

from ..conftest import office
from .fake_printer import decode
from .test_dish_languages import CHICKEN, EGG_ROLL, ROLL, dishes, hub, layout, lines, send
from .test_layouts_drawn import paper_of, said

ARRANGED = {
    "side by side": {},
    "English first": {"english_first": True},
    "above and below": {"names_stacked": True},
    "above and below, English first": {"names_stacked": True, "english_first": True},
}
"""The choices of Dishes that are not as they start, for each way a paper can arrange two names."""

WHOLE = TicketLine(
    2,
    "左宗鸡 GEN TSO CHK (Qt)",
    ("加辣", "蛋卷 EGG ROLL"),
    depths=(0, 0),
    header="87 套餐 COMBO",
    note="no msg",
    seat=3,
    english=Words("GEN TSO CHK (Qt)", ("加辣", "EGG ROLL"), "87 COMBO"),
    chinese=Words("左宗鸡 (Qt)", ("加辣", "蛋卷"), "87 套餐"),
    english_first=Words("GEN TSO CHK 左宗鸡 (Qt)", ("加辣", "EGG ROLL 蛋卷"), "87 COMBO 套餐"),
)
"""A dish with both ticket names, a choice typed once and a choice that is a dish with both names, under a
combination that has both."""


def of_dishes(said_lines: list[str]) -> list[str]:
    """The lines of a paper from its first dish to its last: each dish, and what stands under it. Without
    the seat or bag mark, and without what goes in the bag with the dishes."""
    at = [i for i, line in enumerate(said_lines) if " x " in line and not line.endswith(GOES_IN)]
    rest = said_lines[at[0] :]
    end = next((i for i, line in enumerate(rest) if not (" x " in line or line.startswith("  "))), len(rest))
    return [line.removeprefix("[ ] ").split(" [")[0] for line in rest[:end] if not line.endswith(GOES_IN)]


GOES_IN = ("Chopsticks", "Napkins", "Forks")


# The choices ----------------------------------------------------------------------------------------------


@pytest.mark.parametrize("doc_type", ["ticket", "pack"])
def test_dishes_starts_side_by_side_with_the_chinese_first_and_only_dishes_has_the_choices(doc_type):
    for option in ("names_stacked", "english_first"):
        with_it = [spec["field"] for spec in FIELD_CATALOG[doc_type] if option in (spec.get("options") or {})]
        assert with_it == ["dishes"]
        assert dishes(standard_elements(doc_type))["options"][option] is False
        for other in ("bill", "labels"):
            assert not any(option in (spec.get("options") or {}) for spec in FIELD_CATALOG[other])
    assert all(is_standard_profile(profile) for profile in default_profiles())
    # each is kept as it is chosen, with one language on as well: it is there when the other comes back
    kept = dishes(layout(doc_type, "Chinese", names_stacked=True, english_first=True))["options"]
    assert (kept["names_stacked"], kept["english_first"], kept["show_english"]) == (True, True, False)
    # and anything that is no yes or no is the way a field starts
    odd = dishes(layout(doc_type, "both", names_stacked="yes", english_first=1))["options"]
    assert (odd["names_stacked"], odd["english_first"]) == (False, False)


def test_a_layout_saved_before_the_choices_has_neither_and_is_still_the_standard_one():
    def before(profile: dict[str, Any]) -> dict[str, Any]:
        old = copy.deepcopy(profile)
        for el in old["elements"]:
            if el.get("field") == "dishes":
                del el["options"]["names_stacked"], el["options"]["english_first"]
        return old

    fresh = [p for p in default_profiles() if p["doc_type"] in ("ticket", "pack")]
    stored = {"profiles": [before(p) for p in fresh], "logos": []}
    assert not any(is_standard_profile(p) for p in stored["profiles"])  # compared whole, it would not be
    now = upgraded_layouts(stored)
    assert now["profiles"] == fresh and all(is_standard_profile(p) for p in now["profiles"])
    assert upgraded_layouts(now) is now
    # one a manager set to Chinese alone keeps that, and gains the two as a field starts with them
    changed = before(fresh[0])
    dishes(changed)["options"]["show_english"] = False
    kept = dishes(upgraded_layouts({"profiles": [changed], "logos": []})["profiles"][0])["options"]
    assert (kept["show_english"], kept["names_stacked"], kept["english_first"]) == (False, False, False)


# A dish, arranged -----------------------------------------------------------------------------------------


def test_side_by_side_is_the_dish_as_it_is_and_english_first_is_its_names_the_other_way_round():
    assert WHOLE.arranged(None) == (WHOLE, None)
    line, under = WHOLE.arranged(None, english_first=True)
    assert under is None
    assert (line.label, line.modifiers, line.header) == (
        "GEN TSO CHK 左宗鸡 (Qt)",
        ("加辣", "EGG ROLL 蛋卷"),
        "87 COMBO 套餐",
    )
    # nothing else of the dish changes with the order
    assert replace(line, label="", modifiers=(), header=None) == replace(WHOLE, label="", modifiers=(), header=None)


def test_above_and_below_is_each_language_as_it_prints_alone_one_under_the_other():
    above, below = WHOLE.arranged(None, stacked=True)
    assert (above.label, above.modifiers, above.header) == ("左宗鸡 (Qt)", ("加辣", "蛋卷"), "87 套餐")
    # (a choice typed once is said once: nothing stands under it)
    assert below == Words("GEN TSO CHK (Qt)", ("", "EGG ROLL"), "87 COMBO")
    above, below = WHOLE.arranged(None, stacked=True, english_first=True)
    assert (above.label, above.modifiers, above.header) == ("GEN TSO CHK (Qt)", ("加辣", "EGG ROLL"), "87 COMBO")
    assert below == Words("左宗鸡 (Qt)", ("", "蛋卷"), "87 套餐")
    assert replace(above, label="", modifiers=(), header=None) == replace(WHOLE, label="", modifiers=(), header=None)


def test_one_language_is_that_language_whatever_the_arrangement():
    for how in ARRANGED.values():
        chosen = {"stacked": how.get("names_stacked", False), "english_first": how.get("english_first", False)}
        assert WHOLE.arranged("en", **chosen) == (WHOLE.in_language("en"), None)
        assert WHOLE.arranged("zh", **chosen) == (WHOLE.in_language("zh"), None)


def test_a_dish_with_one_ticket_name_has_nothing_to_arrange():
    english = TicketLine(1, "CAL ROLL", ("No sesame",))
    # (a Chinese name alone: its English is the menu's name, for a ticket in English, and is no ticket name)
    chinese = TicketLine(1, "蛋卷", english=Words("Egg roll"))
    as_sampled = TicketLine(1, "蛋卷", english=Words("Egg roll"), chinese=Words("蛋卷"))
    for dish in (english, chinese, as_sampled):
        for how in ARRANGED.values():
            arranged = dish.arranged(
                None, stacked=how.get("names_stacked", False), english_first=how.get("english_first", False)
            )
            assert arranged == (dish, None)
    # a dish with one name and a choice that is a dish with two: the choice alone is arranged
    special = TicketLine(
        1,
        "LUNCH SPECIAL",
        ("酸辣湯 H&S SOUP",),
        english=Words("LUNCH SPECIAL", ("H&S SOUP",)),
        chinese=Words("LUNCH SPECIAL", ("酸辣湯",)),
        english_first=Words("LUNCH SPECIAL", ("H&S SOUP 酸辣湯",)),
    )
    above, below = special.arranged(None, stacked=True)
    assert (above.label, above.modifiers, below) == ("LUNCH SPECIAL", ("酸辣湯",), Words("", ("H&S SOUP",)))
    assert special.arranged(None, english_first=True)[0].modifiers == ("H&S SOUP 酸辣湯",)


def test_a_dish_rung_before_a_ticket_knew_the_english_first_prints_the_chinese_first():
    older = replace(WHOLE, english_first=None)
    assert older.arranged(None, english_first=True) == (older, None)
    # above and below needs each language alone, which it has
    above, below = older.arranged(None, stacked=True, english_first=True)
    assert (above.label, above.modifiers, above.header) == ("GEN TSO CHK (Qt)", ("加辣", "EGG ROLL"), "87 COMBO")
    assert below == Words("左宗鸡 (Qt)", ("", "蛋卷"), "87 套餐")
    oldest = replace(WHOLE, english=None, chinese=None, english_first=None)
    for how in ARRANGED.values():
        chosen = {"stacked": how.get("names_stacked", False), "english_first": how.get("english_first", False)}
        assert oldest.arranged(None, **chosen) == (oldest, None)
    # a printer that cannot print Chinese gets the dish with nothing to print in its place
    cut = ascii_only(Ticket("Wok", "new", "o", 1, "12", lines=(WHOLE,))).lines[0]
    assert (cut.label, cut.english_first) == ("[CJK]", None)


# On paper -------------------------------------------------------------------------------------------------


def test_the_sample_ticket_in_each_arrangement():
    paper = sample_for_profile({"doc_type": "ticket"}, scenario="dine_in")
    seen = {name: of_dishes(lines(paper, layout("ticket", "both", **how))) for name, how in ARRANGED.items()}
    choices = ["    + 加辣", "    + 糙米", "    + 加虾"]
    kung_pao = ["    + no peanuts", "    ** allergy: peanut **"]
    # (the last dish has a Chinese ticket name alone: one line, however two names are arranged)
    mapo = ["1 x 麻婆豆腐", "    + lunch special", "    + 酸辣汤", "    + 炒饭"]
    assert seen["side by side"] == [
        "1 x 左宗鸡 General Gao's Chicken (Qt)",
        *choices,
        "2 x 宫保鸡丁 Kung Pao Chicken (Pt)",
        *kung_pao,
        *mapo,
    ]
    assert seen["English first"] == [
        "1 x General Gao's Chicken 左宗鸡 (Qt)",
        *choices,
        "2 x Kung Pao Chicken 宫保鸡丁 (Pt)",
        *kung_pao,
        *mapo,
    ]
    # the second name stands under the first, two spaces in as a long name goes on, before the dish's choices
    assert seen["above and below"] == [
        "1 x 左宗鸡 (Qt)",
        "  General Gao's Chicken (Qt)",
        *choices,
        "2 x 宫保鸡丁 (Pt)",
        "  Kung Pao Chicken (Pt)",
        *kung_pao,
        *mapo,
    ]
    assert seen["above and below, English first"] == [
        "1 x General Gao's Chicken (Qt)",
        "  左宗鸡 (Qt)",
        *choices,
        "2 x Kung Pao Chicken (Pt)",
        "  宫保鸡丁 (Pt)",
        *kung_pao,
        *mapo,
    ]


def test_the_sample_pack_sheet_in_each_arrangement():
    paper = sample_for_profile({"doc_type": "pack"})
    seen = {name: of_dishes(lines(paper, layout("pack", "both", **how))) for name, how in ARRANGED.items()}
    assert seen["side by side"][0] == "2 x 本楼捞面 House Lo Mein Tray"
    assert seen["English first"][0] == "2 x House Lo Mein Tray 本楼捞面"
    assert seen["above and below"][:3] == ["2 x 本楼捞面", "  House Lo Mein Tray", "        + Vegetable"]
    assert seen["above and below, English first"][:2] == ["2 x House Lo Mein Tray", "  本楼捞面"]
    # the tray with no Chinese name is one line on every sheet
    assert all(told[-1] == "2 x Cucumber Salad Tray" for told in seen.values())


@pytest.mark.parametrize("doc_type", ["ticket", "pack"])
def test_a_paper_in_one_language_prints_the_same_however_two_names_are_arranged(doc_type):
    paper = sample_for_profile({"doc_type": doc_type}, scenario="dine_in" if doc_type == "ticket" else None)
    for language in ("English", "Chinese"):
        plain = lines(paper, layout(doc_type, language))
        for how in ARRANGED.values():
            assert lines(paper, layout(doc_type, language, **how)) == plain


def test_on_an_epson_the_english_line_is_the_printer_s_own_letters_and_the_chinese_line_is_drawn():
    """A line with Chinese in it is drawn by the hub and a line of plain letters is the printer's own: side
    by side every dish with two names is drawn, and above and below only its Chinese line is."""
    paper = sample_for_profile({"doc_type": "ticket"}, scenario="dine_in")

    def printed(**how: bool) -> Any:
        return decode(render_paper_with_profile(paper, layout("ticket", "both", **how), dialect="escpos"))

    beside, first, stacked = printed(), printed(english_first=True), printed(names_stacked=True)
    assert not any("General Gao" in line for line in beside.text + first.text)  # drawn, with its Chinese
    assert any("General Gao" in line for line in stacked.text) and any("Kung Pao" in line for line in stacked.text)
    assert not any("左宗鸡" in line or "宫保鸡丁" in line for line in stacked.text) and stacked.images
    assert beside.unknown == first.unknown == stacked.unknown == []


def test_a_choice_and_the_dish_it_comes_with_stand_above_and_below_too():
    """A choice that is a dish, and the dish a side comes with (`with ...`), have two names as well: each is
    arranged as its dish is, and a choice typed once is printed once."""
    ticket = Ticket("Wok", "new", "o", 1, "12", lines=(replace(WHOLE, seat=0, note=""),))
    stacked = of_dishes(lines(ticket, layout("ticket", "both", names_stacked=True)))
    assert stacked == [
        "2 x 左宗鸡 (Qt)",
        "  GEN TSO CHK (Qt)",
        "    with 87 套餐",
        "         87 COMBO",
        "    + 加辣",
        "    + 蛋卷",
        "      EGG ROLL",
    ]
    first = of_dishes(lines(ticket, layout("ticket", "both", english_first=True)))
    assert first == ["2 x GEN TSO CHK 左宗鸡 (Qt)", "    with 87 COMBO 套餐", "    + 加辣", "    + EGG ROLL 蛋卷"]
    # with the choices off, the names still stand one over the other
    bare = of_dishes(lines(ticket, layout("ticket", "both", names_stacked=True, show_modifiers=False)))
    assert bare == ["2 x 左宗鸡 (Qt)", "  GEN TSO CHK (Qt)", "    with 87 套餐", "         87 COMBO"]
    # a dish taken off is marked on its first line, and its other name stands under it all the same
    off = replace(
        WHOLE,
        seat=0,
        note="",
        void=True,
        modifiers=(),
        english=Words("GEN TSO CHK (Qt)"),
        chinese=Words("左宗鸡 (Qt)"),
    )
    gone = Ticket("Wok", "void", "o", 1, "12", lines=(off,))
    voided = of_dishes(lines(gone, layout("ticket", "both", names_stacked=True)))
    assert voided[:2] == ["VOID 2 x 左宗鸡 (Qt)", "  GEN TSO CHK (Qt)"]
    # (words that say nothing of the dish it comes with leave that line whole: nothing is ever left off)
    assert voided[2:] == ["    with 87 套餐 COMBO"]


# From an order to its tickets -----------------------------------------------------------------------------


def arrange(c: Any, mgr: dict[str, str], **how: bool) -> None:
    """Saves the kitchen ticket's own layout with its two names arranged this way."""
    profiles = copy.deepcopy(c.get("/settings/print_layouts").json()["profiles"])
    field = dishes(next(p for p in profiles if p["id"] == "ticket-default"))
    field["options"] = {**field["options"], "names_stacked": False, "english_first": False, **how}
    kept = c.put("/settings/print_layouts", json={"profiles": profiles, "logos": []}, headers=mgr)
    assert kept.status_code == 200, kept.text
    saved = dishes(next(p for p in kept.json()["profiles"] if p["id"] == "ticket-default"))["options"]
    assert {key: saved[key] for key in ("names_stacked", "english_first")} == {
        "names_stacked": False,
        "english_first": False,
        **how,
    }


def test_a_kitchen_s_ticket_arranges_the_two_names_as_its_layout_says():
    c = hub("wok", "sushi", "fryer")
    mgr = office(c)
    seen = {}
    for nth, (name, how) in enumerate(ARRANGED.items()):
        arrange(c, mgr, **how)
        key = send(c, f"o{nth}", CHICKEN, ROLL, EGG_ROLL)
        seen[name] = {
            station: of_dishes(said(paper_of(c, mgr, f"{key}:{station}"))) for station in ("wok", "sushi", "fryer")
        }
    choices = ["    + 加辣", "    + 糙米"]  # (no dishes: one word each, said once)
    assert seen["side by side"]["wok"] == ["1 x 左宗鸡 GEN TSO CHK (Qt)", *choices]
    assert seen["English first"]["wok"] == ["1 x GEN TSO CHK 左宗鸡 (Qt)", *choices]
    assert seen["above and below"]["wok"] == ["1 x 左宗鸡 (Qt)", "  GEN TSO CHK (Qt)", *choices]
    assert seen["above and below, English first"]["wok"] == ["1 x GEN TSO CHK (Qt)", "  左宗鸡 (Qt)", *choices]
    for told in seen.values():
        # one ticket name is one line: the English one at the sushi bar, the Chinese one at the fryer
        assert told["sushi"] == ["1 x CAL ROLL"]
        assert told["fryer"] == ["1 x 蛋卷"]


def test_an_order_line_carries_the_english_first_to_its_ticket():
    c = hub("wok")
    send(c, "o1", CHICKEN)
    (line,) = replay(c.app.state.store.for_order("o1"), "o1").lines.values()
    (k,) = line.priced["kitchen"]
    assert k["alone"]["en_zh"] == {"label": "GEN TSO CHK 左宗鸡 (Qt)"}
    (read,) = ticket_lines([line], None, void=False)
    assert read.english_first == Words("GEN TSO CHK 左宗鸡 (Qt)", ("加辣", "糙米"))
    # a line rung when a ticket had two names and no order for them: the Chinese first, as it was rung
    kept = copy.deepcopy(dict(line.priced))
    del kept["kitchen"][0]["alone"]["en_zh"]
    (older,) = ticket_lines([replace(line, priced=kept)], None, void=False)
    assert older.english_first is None and older.arranged(None, english_first=True) == (older, None)
    assert older.arranged(None, stacked=True)[1] == Words("GEN TSO CHK (Qt)", ("", ""))
