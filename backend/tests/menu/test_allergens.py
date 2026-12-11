"""A dish's override, and what a guest's choice puts into the dish (the audit of 2026-12-10, fourth pass,
finding 3).

An override says of a dish that it is free of an allergen, may contain it or contains it, with a reason.
The engine applied it last, to the dish with its choices and the dishes inside it, so it took the allergen
off whatever had put it there: General Tso's with an override that says free of shellfish read free of
shellfish with Add shrimp, and the allergy note on an order is held against that reading. What a choice
puts in, and a dish inside the dish, now count after the override."""

from __future__ import annotations

from dataclasses import replace
from decimal import Decimal as D

import pytest

from pos.menu import MenuEngine, admin
from pos.menu.allergens import LEVELS
from pos.menu.defs import AllergenOverride, Attachment, Effect, Option
from pos.menu.request import LineRequest, Selection

from .conftest import DINNER_TIME

QUART = LineRequest("GTC:quart", 1, "dinner:87")
SHRIMP = Selection("addons", "addons:shrimp")
WITH_SHRIMP = replace(QUART, selections=(SHRIMP,))
COMBO = LineRequest("C5:regular", 1, "dinner:C5")


def read(defs, request: LineRequest):
    return MenuEngine(defs, now=lambda: DINNER_TIME).resolve(request).allergens


def said(defs, level: str, kind: str = "item", owner: str = "GTC", allergen: str = "crustacean") -> None:
    defs.add(AllergenOverride(kind, owner, allergen, level, "the chef says so"))


def test_without_an_override_the_dish_reads_as_its_ingredients_say(defs):
    assert read(defs, QUART).state("crustacean") == "unknown"  # its chili is not reviewed: nothing is free
    shrimp = read(defs, WITH_SHRIMP)
    assert shrimp.state("crustacean") == "contains"
    assert shrimp.sources["crustacean"] == ("shrimp_3140:contains",)  # said once


@pytest.mark.parametrize(("kind", "owner"), [("item", "GTC"), ("variant", "GTC:quart")])
def test_add_shrimp_says_shellfish_whatever_the_dish_s_own_override_says(defs, kind, owner):
    said(defs, "free", kind, owner)
    assert read(defs, QUART).state("crustacean") == "free"  # of the dish as the kitchen makes it: as before
    shrimp = read(defs, WITH_SHRIMP)
    assert shrimp.state("crustacean") == "contains"  # read free
    assert shrimp.sources["crustacean"] == (f"override:{kind}:the chef says so", "shrimp_3140:contains")
    assert {"soy", "wheat"} <= shrimp.contains  # and nothing else of the dish reads differently


def test_an_override_that_says_may_contain_does_not_make_less_of_the_shrimp(defs):
    said(defs, "may_contain")
    assert read(defs, QUART).state("crustacean") == "may_contain"
    assert read(defs, WITH_SHRIMP).state("crustacean") == "contains"  # read may contain


def test_an_override_that_says_contains_stands_with_and_without_the_choice(defs):
    said(defs, "contains", allergen="peanut")
    assert read(defs, QUART).state("peanut") == read(defs, WITH_SHRIMP).state("peanut") == "contains"


def test_what_a_choice_swaps_in_counts_after_the_override_too(defs):
    defs.add(
        Option(
            "addons:swap",
            "addons",
            "swap",
            {"en": "Shrimp instead of chicken"},
            effects=(Effect("substitute", role="protein", ingredient="shrimp_3140", qty=D(4), unit="oz"),),
        )
    )
    said(defs, "free")
    swapped = replace(QUART, selections=(Selection("addons", "addons:swap"),))
    assert read(defs, swapped).state("crustacean") == "contains"


def test_an_override_on_a_combo_says_nothing_of_the_dishes_inside_it(defs):
    """The design's own order (docs/menu-engine-design.md): the overrides, and then the children."""
    before = read(defs, COMBO)
    assert "wheat" in before.contains and "crustacean" in before.may_contain
    said(defs, "free", owner="C5", allergen="wheat")
    said(defs, "free", owner="C5", allergen="crustacean")
    after = read(defs, COMBO)
    assert after.state("wheat") == "contains"  # the egg roll's and the entree's: read free
    assert after.state("crustacean") == "may_contain"  # the fryer the egg roll goes through
    assert after.sources["wheat"][0] == "override:item:the chef says so" and len(after.sources["wheat"]) > 1
    assert (after.contains, after.may_contain) == (before.contains, before.may_contain)


def test_an_override_still_beats_the_cross_contact_of_the_dish_s_own_station(defs):
    """ "A `free` override is a deliberate act that beats station cross-contact" (the design): unchanged."""
    said(defs, "free", allergen="peanut")
    assert read(defs, QUART).state("peanut") == "free"
    assert read(defs, WITH_SHRIMP).state("peanut") == "free"  # shrimp declares no peanut


@pytest.mark.parametrize("word", ["Free", "none", "", "FREE "])
def test_a_level_that_is_none_of_the_three_words_is_refused_and_prices_as_if_it_were_not_there(defs, word):
    plain = read(defs, WITH_SHRIMP)
    said(defs, word)
    errors, _ = admin.problems(defs)
    assert [(p.code, p.message) for p in errors] == [
        (
            "bad_level",
            f"allergen override on GTC for crustacean: it must say contains, may_contain or free, not {word!r}",
        )
    ]
    assert read(defs, WITH_SHRIMP) == plain  # raised KeyError: no dish it was on could be priced or listed
    MenuEngine(defs, now=lambda: DINNER_TIME).menu_for("dinner")
    assert LEVELS == ("contains", "may_contain", "free")


def test_every_level_there_is_passes_the_check(defs):
    for level in LEVELS:
        said(defs, level, allergen={"contains": "peanut", "may_contain": "sesame", "free": "milk"}[level])
    assert {p.code for p in admin.problems(defs)[0]} <= {"free_claim_unreviewed"}  # the chili again


def asks(defs, option: str, *groups: str, **more) -> None:
    defs.options[option] = replace(defs.options[option], child_groups=groups, **more)


def test_a_choice_that_asks_its_own_question_is_refused(defs):
    """The default was asked its question, whose default was asked its question: no dish with it could be
    read, priced or listed, and the check, which resolves dishes, did not come back either."""
    asks(defs, "spice:medium", "spice")
    errors, _ = admin.problems(defs)
    assert [(p.code, p.message) for p in errors] == [("cycle", "a choice asks its own question again: spice -> spice")]


def test_a_way_back_through_another_question_is_refused_default_or_not(defs):
    asks(defs, "spice:mild", "addons")
    assert admin.problems(defs)[0] == []  # one question under another is what a choice's questions are for
    asks(defs, "addons:shrimp", "spice")
    errors, _ = admin.problems(defs)
    assert [p.message for p in errors] == ["a choice asks its own question again: addons -> spice -> addons"]
    asks(defs, "addons:shrimp", "spice", active=False)  # a choice that is switched off asks nothing
    assert admin.problems(defs)[0] == []


def test_a_question_that_does_not_exist_is_said_before_anything_is_resolved(defs):
    asks(defs, "spice:medium", "sauce_on_the_side")
    errors, _ = admin.problems(defs)
    assert [p.message for p in errors] == ["option spice:medium: group 'sauce_on_the_side' does not exist"]


def test_a_long_line_of_questions_is_walked_without_falling_over(defs):
    from pos.menu.defs import Group

    many = 3000
    for n in range(many):
        defs.add(Group(f"q{n}", {"en": f"Question {n}"}, 0, 1))
        after = (f"q{n + 1}",) if n + 1 < many else ()
        defs.add(Option(f"q{n}:yes", f"q{n}", "yes", {"en": "Yes"}, child_groups=after))
    assert admin.problems(defs)[0] == []
    asks(defs, f"q{many - 1}:yes", "q0")
    (error,) = admin.problems(defs)[0]
    assert error.code == "cycle" and error.message.count(" -> ") == many


def test_the_dish_still_offers_what_it_offered(defs):
    """The choice put on the dish for the swap above is the only thing these tests add to what is attached."""
    assert Attachment("item", "GTC", "addons", {"prices": {"shrimp": D("4.00")}}, sort=3) in defs.attachments
