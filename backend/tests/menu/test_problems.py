"""Validation comes back as problems on the line, never as exceptions, and in words whoever rings the dish can read."""

from __future__ import annotations

from dataclasses import replace
from datetime import timedelta

import pytest

from pos.menu import ComponentRequest, LineRequest, MenuEngine, Selection
from pos.menu.gloriafood import load_restaurant_menu
from pos.menu.service import MenuService
from pos.menu.why_not import choose
from tests.menu.conftest import DINNER_TIME


def codes(engine, request):
    return sorted(p.code for p in engine.validate(request))


def said(engine, request):
    return [p.message for p in engine.validate(request)]


def test_unknown_things(engine):
    assert codes(engine, LineRequest("GTC:gallon")) == ["unknown_variant"]
    assert codes(engine, LineRequest("GTC:pint", 1, "dinner:999")) == ["unknown_entry"]
    assert codes(engine, LineRequest("GTC:pint", 1, "dinner:88")) == ["entry_mismatch"]
    assert codes(engine, LineRequest("GTC:lunch", 1, "dinner:87")) == ["variant_not_offered"]
    assert codes(engine, LineRequest("GTC:pint", 1, None, (Selection("spice", "spice:nuclear"),))) == ["unknown_option"]
    assert codes(engine, LineRequest("GTC:pint", 1, None, (Selection("entree_slot", "entree_slot:gtc"),))) == [
        "group_not_attached"
    ]


def test_selection_rules(engine):
    assert codes(
        engine, LineRequest("GTC:pint", 1, None, (Selection("spice", "spice:mild"), Selection("spice", "spice:extra")))
    ) == ["too_many"]
    assert codes(engine, LineRequest("GTC:pint", 1, None, (Selection("spice", "spice:mild", 2),))) == ["qty"]
    assert codes(engine, LineRequest("GTC:pint", 1, None, (Selection("addons", "addons:shrimp", 5),))) == ["max_qty"]
    assert codes(
        engine,
        LineRequest("GTC:pint", 1, None, (Selection("addons", "addons:shrimp"), Selection("addons", "addons:shrimp"))),
    ) == ["duplicate"]
    assert codes(engine, LineRequest("GTC:pint", 0)) == ["qty"]


def test_required_slot_without_a_default_must_be_answered(engine, defs):
    defs.options["entree_slot:gtc"] = type(defs.options["entree_slot:gtc"])(
        **{**defs.options["entree_slot:gtc"].__dict__, "is_default": False}
    )
    assert codes(engine, LineRequest("C5:regular")) == ["too_few"]
    assert codes(engine, LineRequest("C5:regular", 1, None, (Selection("entree_slot", "entree_slot:bb"),))) == []


def test_sold_out_options_and_variants_come_back_as_problems_until_cleared(engine):
    engine.set_availability(
        "rice:brown", "sold_out", until=DINNER_TIME + timedelta(hours=2), reason="ran out", by="chef"
    )
    engine.set_availability("GTC:quart", "sold_out")
    assert codes(engine, LineRequest("GTC:quart", 1, None, (Selection("rice", "rice:brown"),))) == [
        "sold_out",
        "sold_out",
    ]
    assert codes(
        engine,
        LineRequest(
            "GTC:quart",
            1,
            None,
            (Selection("rice", "rice:brown"),),
        ),
    ) == ["sold_out", "sold_out"]
    later = DINNER_TIME + timedelta(hours=3)
    assert (
        sorted(
            p.code
            for p in engine.validate(LineRequest("GTC:pint", 1, None, (Selection("rice", "rice:brown"),)), at=later)
        )
        == []
    )
    engine.set_availability("GTC:quart", "available")
    assert codes(engine, LineRequest("GTC:quart")) == []


def test_a_substitution_with_no_matching_role_is_a_no_op_that_still_prints(engine):
    line = engine.resolve(LineRequest("EGGROLL:regular", 1, None, (Selection("rice", "rice:brown"),)))
    assert [p.code for p in line.problems] == ["group_not_attached"], "egg rolls have no rice question"
    wings = engine.resolve(LineRequest("WINGS:6pc", 1, None, (Selection("spice", "spice:extra"),)))
    assert wings.modifiers[0].effects_applied[0].outcome == "applied"


GTC = "General Tso's Chicken"


@pytest.mark.parametrize(
    ("request_", "words"),
    [
        (LineRequest("GTC:gallon"), "This dish is no longer on the menu"),
        (LineRequest("GTC:pint", 1, "dinner:999"), f"{GTC} (Pint) is no longer on the menu"),
        (LineRequest("GTC:pint", 1, "dinner:88"), f"The menu has changed: ring in {GTC} (Pint) again"),
        (LineRequest("GTC:lunch", 1, "dinner:87"), f"{GTC} (Lunch) is not on this menu"),
        (LineRequest("GTC:pint", 0), "The quantity must be at least 1"),
        (
            LineRequest("GTC:pint", 1, None, (Selection("spice", "spice:nuclear"),)),
            "A choice under Spice level is no longer offered",
        ),
        (
            LineRequest("GTC:pint", 1, None, (Selection("spice", "rice:brown"),)),
            "A choice under Spice level is no longer offered",
        ),
        (
            LineRequest("GTC:pint", 1, None, (Selection("side_slot", "side_slot:eggroll"),)),
            "Side is no longer asked with this dish",
        ),
        (
            LineRequest("GTC:pint", 1, None, (Selection("gone", "gone:one"),)),
            "One of the choices is no longer offered",
        ),
        (
            LineRequest("GTC:pint", 1, None, (Selection("spice", "spice:mild"), Selection("spice", "spice:extra"))),
            "Spice level: at most 1",
        ),
        (LineRequest("GTC:pint", 1, None, (Selection("spice", "spice:mild", 2),)), "Only one Mild can be picked"),
        (
            LineRequest("GTC:pint", 1, None, (Selection("spice", "spice:mild", 0),)),
            "Mild: the quantity must be at least 1",
        ),
        (LineRequest("GTC:pint", 1, None, (Selection("addons", "addons:shrimp", 5),)), "Add shrimp: at most 3"),
        (
            LineRequest(
                "GTC:pint", 1, None, (Selection("addons", "addons:shrimp"), Selection("addons", "addons:shrimp"))
            ),
            "Add shrimp is picked twice",
        ),
        (
            LineRequest("GTC:pint", 1, None, (Selection("addons", "addons:shrimp", prefix="double"),)),
            "Add shrimp cannot be marked 'double'",
        ),
        (
            LineRequest("PUPU:regular", 1, None, (), (ComponentRequest("pp9", (Selection("spice", "spice:mild"),)),)),
            "A part of this dish is no longer on the menu",
        ),
        (
            LineRequest("PUPU:regular", 1, None, (), (ComponentRequest("pp1", (Selection("spice", "spice:mild"),)),)),
            "Egg roll cannot be changed on this dish",
        ),
        (
            LineRequest("PUPU:regular", 1, None, (), (ComponentRequest("pp3", (Selection("spice", "spice:mild"),)),)),
            "Spring roll cannot be changed on this dish",
        ),
        (
            LineRequest(
                "C5:regular",
                1,
                None,
                (Selection("side_slot", "side_slot:eggroll", children=(Selection("spice", "spice:mild"),)),),
            ),
            "Spice level cannot be changed on this dish",
        ),
    ],
)
def test_what_is_wrong_is_said_in_the_names_on_the_buttons(engine, request_, words):
    """Under the total of a dish, and where a line was refused, whoever rings it in reads this: it said "GTC:lunch is
    not offered on dinner:87"."""
    assert said(engine, request_) == [words]


def test_what_is_out_is_named_with_its_size_and_a_dish_of_one_size_without(engine):
    engine.set_availability("GTC:quart", "sold_out")
    engine.set_availability("rice:brown", "sold_out")
    engine.set_availability("EGGROLL:regular", "sold_out")
    brown = (Selection("rice", "rice:brown"),)
    assert said(engine, LineRequest("GTC:quart", 1, None, brown)) == [
        f"{GTC} (Quart) is sold out",
        "Brown rice is sold out",
    ]
    assert said(engine, LineRequest("EGGROLL:regular")) == ["Egg roll is sold out"]
    engine.set_availability("GTC:quart", "available", remaining=0)
    assert said(engine, LineRequest("GTC:quart")) == [f"No {GTC} (Quart) left"]


def test_what_nobody_has_to_pick_and_ran_out_keeps_no_dish_from_being_sold(engine, defs):
    """A screen says nothing of a sauce that ran out. The hub took it for the sauce the dish comes with, and refused
    the dish for it: General Tso's could not be rung in at all until somebody made more of the sauce."""
    pint = LineRequest("GTC:pint")
    comes_with = {m.option_id: m.price_delta for m in engine.resolve(pint).modifiers}
    assert "spice:medium" in comes_with
    engine.set_availability("spice:medium", "sold_out")
    without = engine.resolve(pint)
    assert [p.message for p in without.problems] == []
    assert "spice:medium" not in {m.option_id for m in without.modifiers}
    # picked by hand it is refused, and so is a dish whose usual answer has to be another one now
    medium = Selection("spice", "spice:medium")
    assert said(engine, LineRequest("GTC:pint", 1, None, (medium,))) == ["Medium is sold out"]
    engine.set_availability("rice:white", "sold_out")
    assert said(engine, pint) == ["White rice is sold out"]
    engine.set_availability("rice:white", "available")

    # a dish that comes with several things comes with those that are left
    for code in ("shrimp", "sauce"):
        defs.options[f"addons:{code}"] = replace(defs.options[f"addons:{code}"], is_default=True)
    both = [m.option_id for m in MenuEngine(defs).resolve(pint).modifiers if m.group_id == "addons"]
    assert both == ["addons:shrimp", "addons:sauce"]
    shrimp_gone = MenuEngine(defs)
    shrimp_gone.set_availability("addons:shrimp", "sold_out")
    left = shrimp_gone.resolve(pint)
    assert [p.message for p in left.problems] == []
    assert [m.option_id for m in left.modifiers if m.group_id == "addons"] == ["addons:sauce"]


def test_what_is_out_is_called_as_the_buttons_call_it(defs):
    """On the board of what is sold out, and where too few of it are left: a size, a dish of one size, a choice."""
    menu = MenuService(defs)
    named = [menu.target_name(it) for it in ("GTC:quart", "EGGROLL:regular", "rice:brown")]
    assert named == [f"{GTC} (Quart)", "Egg roll", "Brown rice"]
    assert menu.target_name("gone:long ago") == "gone:long ago"  # (still on the board, though nothing is called so)


def test_what_left_the_menu_is_named(engine, defs):
    defs.variants["GTC:quart"] = replace(defs.variants["GTC:quart"], active=False)
    defs.options["rice:brown"] = replace(defs.options["rice:brown"], active=False)
    brown = (Selection("rice", "rice:brown"),)
    assert said(engine, LineRequest("GTC:quart", 1, None, brown)) == [
        f"{GTC} (Quart) is no longer on the menu",
        "Brown rice is no longer offered with this dish",
    ]


def test_a_choice_still_missing_is_asked_for_and_on_a_dish_inside_the_dish_by_its_name(engine, defs):
    for code in ("rice:white", "entree_slot:gtc"):
        defs.options[code] = replace(defs.options[code], is_default=False)
    assert said(engine, LineRequest("GTC:pint")) == ["Choose rice"]
    assert said(engine, LineRequest("C5:regular")) == ["Choose entree"]
    gtc = (Selection("entree_slot", "entree_slot:gtc"),)
    assert said(engine, LineRequest("C5:regular", 1, None, gtc)) == [f"Choose rice for {GTC}"]


def test_a_choice_still_missing_on_a_part_of_a_dish_is_asked_for_by_the_name_of_the_part(engine, defs):
    """The wings of a pu pu platter: which of its dishes wants to know how spicy."""
    defs.groups["spice"] = replace(defs.groups["spice"], min_select=1)
    defs.options["spice:medium"] = replace(defs.options["spice:medium"], is_default=False)
    defs.attachments = [replace(a, overrides={}) if a.owner == "WINGS" else a for a in defs.attachments]
    defs.recipes = [replace(r, components=tuple(replace(c, defaults={}) for c in r.components)) for r in defs.recipes]
    assert said(engine, LineRequest("PUPU:regular")) == ["Choose spice level for Chicken wings"]


@pytest.mark.parametrize(
    ("name", "words"),
    [
        ("Rice", "Choose rice"),
        ("Lunch Rice", "Choose lunch rice"),
        ("Choice of rice", "Choose rice"),
        ("Your Choice of Sauce", "Choose sauce"),
        ("Choose your sauce", "Choose your sauce"),
        ("Pick a side", "Pick a side"),
        ("Select one", "Select one"),
        ("BBQ Sauce", "Choose BBQ sauce"),
        ("米饭", "Choose 米饭"),
        ("", "Choose an option"),
    ],
)
def test_a_group_is_asked_for_in_its_own_words(name, words):
    assert choose(name) == words
    assert choose(name, "Kappa Maki") == f"{words} for Kappa Maki"


def test_no_code_of_the_real_menu_is_said_to_anybody():
    """Every dish and every choice of the restaurant's menu, out: what is said has the names in it, and no id."""
    defs, _ = load_restaurant_menu()
    engine = MenuEngine(defs, now=lambda: DINNER_TIME)
    for target in (*defs.options, *defs.variants):
        engine.set_availability(target, "sold_out")
    asked = 0
    for item in defs.items.values():
        for variant in defs.variants_of(item.code):
            picks = tuple(
                Selection(group.code, option.id)
                for group, _ in defs.attachments_for(item.code)
                for option in defs.options_of(group.code)
            )
            for words in said(engine, LineRequest(variant.id, 1, "dinner:gone", (*picks, Selection("gone", "gone:1")))):
                asked += 1
                assert "_" not in words and ":" not in words.replace(": at most", ""), words
    assert asked > 2_000
