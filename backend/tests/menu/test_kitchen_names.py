"""A dish's two names for its kitchen ticket, English and Chinese (docs/kitchen-names.md): how one box's
worth from before is read as the two, how the engine says every kitchen word whole and in each language
alone, and what an order line keeps of it."""

from __future__ import annotations

import copy
import json
from dataclasses import asdict, replace

from openpyxl import load_workbook

from pos.menu import LineRequest, MenuEngine, Selection, admin, linked
from pos.menu.defs import Attachment, Group, Item, Localizer, Option, Variant
from pos.menu.fixtures.example import build_example
from pos.menu.kitchen_names import Said, alone, apart, joined, of_dish, said, split, together
from pos.menu.service import MenuService
from pos.menu.sheet import ITEM_COLUMNS, export_workbook, import_workbook

# One box read as two ------------------------------------------------------------------------------------


def test_a_word_with_a_chinese_character_in_it_is_chinese_and_the_rest_is_english():
    assert split("腰果蝦 SHMP CASHEW r") == ("SHMP CASHEW r", "腰果蝦")
    assert split("L甜酸雞 L SW&S CHK r") == ("L SW&S CHK r", "L甜酸雞")  # the L written against the Chinese stays
    assert split("SHMP 腰果 CASHEW 蝦") == ("SHMP CASHEW", "腰果 蝦")  # each in the order it was typed
    assert split("sr:KAPPA MAKI") == ("sr:KAPPA MAKI", "")
    assert split("腰果蝦") == ("", "腰果蝦")
    assert split("かっぱ巻き (6)") == ("(6)", "かっぱ巻き")  # a sushi bar's names count
    assert split("  ") == ("", "")


def test_a_dish_named_in_the_one_box_there_was_is_read_as_the_two():
    assert apart({"en": "Cashew Shrimp", "kitchen": "腰果蝦 SHMP CASHEW r"}) == {
        "en": "Cashew Shrimp",
        "kitchen": "SHMP CASHEW r",
        "kitchen_zh": "腰果蝦",
    }
    # the Chinese alone: the English box is left empty, not filled with nothing
    assert apart({"en": "Egg roll", "kitchen": "蛋卷"}) == {"en": "Egg roll", "kitchen_zh": "蛋卷"}


def test_names_already_in_two_boxes_and_names_with_no_chinese_are_left_as_they_are():
    for names in (
        {"en": "Kappa Maki", "kitchen": "sr:KAPPA MAKI"},
        {"en": "Cashew Shrimp", "kitchen": "SHMP CASHEW r", "kitchen_zh": "腰果蝦"},
        # whoever types Chinese into the English box beside a Chinese name meant it: nothing is moved
        {"en": "Cashew Shrimp", "kitchen": "蝦 SHMP", "kitchen_zh": "腰果蝦"},
        {"en": "Cashew Shrimp", "zh": "腰果蝦"},
        {},
    ):
        assert apart(names) is names


def test_both_names_on_a_line_are_the_chinese_then_the_english():
    assert together({"kitchen": "SHMP CASHEW r", "kitchen_zh": "腰果蝦"}) == "腰果蝦 SHMP CASHEW r"
    assert together({"kitchen": "SHMP CASHEW r"}) == "SHMP CASHEW r"
    assert together({"kitchen_zh": "腰果蝦"}) == "腰果蝦"
    assert together({"en": "Cashew Shrimp"}) == ""
    # reading a name apart and putting it together gives what the one box said, for a name as it was written
    for whole in ("腰果蝦 SHMP CASHEW r", "L甜酸雞 L SW&S CHK r", "蛋卷", "sr:KAPPA MAKI"):
        assert together(apart({"kitchen": whole})) == whole


# Words that know themselves in each language --------------------------------------------------------------


def test_what_a_ticket_calls_a_dish_whole_and_in_each_language_alone():
    both = of_dish({"kitchen": "SHMP CASHEW r", "kitchen_zh": "腰果蝦"}, "Cashew Shrimp")
    assert (both, alone(both, "en"), alone(both, "zh")) == ("腰果蝦 SHMP CASHEW r", "SHMP CASHEW r", "腰果蝦")
    assert alone(both, "en_zh") == "SHMP CASHEW r 腰果蝦"  # both again, the English first
    # a Chinese name alone: that is the line, and its English is what the menu calls the dish
    chinese = of_dish({"kitchen_zh": "蛋卷"}, "Egg roll")
    assert (chinese, alone(chinese, "en"), alone(chinese, "zh")) == ("蛋卷", "Egg roll", "蛋卷")
    assert alone(chinese, "en_zh") == "蛋卷"  # (one ticket name has no order)
    # no Chinese name: the same words on every ticket, a Chinese one too, and they are plain text
    english = of_dish({"kitchen": "sr:KAPPA MAKI"}, "Kappa Maki")
    assert (english, alone(english, "en"), alone(english, "zh"), alone(english, "en_zh")) == ("sr:KAPPA MAKI",) * 4
    assert type(english) is str and type(of_dish({}, "Kappa Maki")) is str
    assert of_dish({}, "Kappa Maki") == "Kappa Maki"


def test_words_put_together_keep_each_language_in_step():
    dish = of_dish({"kitchen": "SHMP CASHEW r", "kitchen_zh": "腰果蝦"}, "Cashew Shrimp")
    sized = said("{} ({})", said("{} {}", 2, dish), "Qt")
    assert (sized, alone(sized, "en"), alone(sized, "zh")) == (
        "2 腰果蝦 SHMP CASHEW r (Qt)",
        "2 SHMP CASHEW r (Qt)",
        "2 腰果蝦 (Qt)",
    )
    assert alone(sized, "en_zh") == "2 SHMP CASHEW r 腰果蝦 (Qt)"
    soup = of_dish({"kitchen": "MISO SOUP", "kitchen_zh": "日本湯"}, "Miso Soup")
    listed = joined(" · ", ["White Rice", soup])
    assert (listed, alone(listed, "en"), alone(listed, "zh")) == (
        "White Rice · 日本湯 MISO SOUP",
        "White Rice · MISO SOUP",
        "White Rice · 日本湯",
    )
    assert alone(listed, "en_zh") == "White Rice · MISO SOUP 日本湯"
    # nothing in them knows a language: plain text, as it always was
    assert type(said("{} ({})", "2 KAPPA", "6")) is str and type(joined(" · ", ["a", "b"])) is str


def test_words_put_together_any_other_way_are_the_whole_ones_and_say_that_in_every_language():
    dish = of_dish({"kitchen": "SHMP CASHEW r", "kitchen_zh": "腰果蝦"}, "Cashew Shrimp")
    for plain in (f"2 {dish}", dish + " (Qt)", dish.upper(), str(dish)):
        assert type(plain) is str
        assert alone(plain, "en") == alone(plain, "zh") == alone(plain, "en_zh") == plain


def test_the_words_are_text_wherever_text_is_read_and_are_copied_with_what_they_carry():
    dish = of_dish({"kitchen": "SHMP CASHEW r", "kitchen_zh": "腰果蝦"}, "Cashew Shrimp")
    assert isinstance(dish, Said) and dish == "腰果蝦 SHMP CASHEW r"
    assert json.loads(json.dumps({"label": dish})) == {"label": "腰果蝦 SHMP CASHEW r"}
    for again in (copy.copy(dish), copy.deepcopy(dish), copy.deepcopy([dish])[0]):
        assert (again, alone(again, "en"), alone(again, "zh")) == (dish, "SHMP CASHEW r", "腰果蝦")
        assert alone(again, "en_zh") == "SHMP CASHEW r 腰果蝦"


def test_a_name_no_language_of_the_menu_falls_back_on_is_neither_ticket_name():
    loc = Localizer()
    assert loc.text({"kitchen": "SHMP CASHEW r", "kitchen_zh": "腰果蝦"}, "en") == ""
    assert loc.text({"kitchen_zh": "腰果蝦", "fr": "Crevettes"}, "en") == "Crevettes"
    assert loc.kitchen({"en": "Cashew Shrimp", "kitchen_zh": "腰果蝦"}) == "腰果蝦"
    assert alone(loc.kitchen({"en": "Cashew Shrimp", "kitchen_zh": "腰果蝦"}), "en") == "Cashew Shrimp"


# What an order line keeps ---------------------------------------------------------------------------------


def two_names(defs=None):
    """The example menu with a dish that has both ticket names and one that has an English one alone."""
    defs = defs or build_example()
    defs.items["GTC"] = replace(defs.items["GTC"], names={**defs.items["GTC"].names, "kitchen": "GEN TSO CHK"})
    defs.items["WINGS"] = replace(defs.items["WINGS"], names={"en": "Chicken wings", "kitchen": "WINGS"})
    return defs


def test_an_order_line_keeps_each_language_where_it_is_not_the_whole_words():
    priced = MenuService(two_names()).priced({"variant_id": "GTC:quart", "qty": 2, "entry_id": "dinner:87"})
    assert priced["problems"] == []
    (k,) = priced["kitchen"]
    # (the words are of one of the dish: how many were rung is the order line's own)
    assert (k["text"], k["label"]) == ("1 左宗鸡 GEN TSO CHK (Qt)", "左宗鸡 GEN TSO CHK (Qt)")
    assert k["alone"] == {
        "en": {"label": "GEN TSO CHK (Qt)"},
        "zh": {"label": "左宗鸡 (Qt)"},
        "en_zh": {"label": "GEN TSO CHK 左宗鸡 (Qt)"},  # both, for a layout that puts the English first
    }
    assert all(type(word) is str for word in (k["text"], k["label"], *k["labels"]))
    json.dumps(priced)  # nothing in it but what an operation holds


def test_a_dish_with_a_chinese_ticket_name_alone_keeps_its_menu_name_for_an_english_ticket():
    priced = MenuService(build_example()).priced({"variant_id": "GTC:quart", "qty": 1, "entry_id": "dinner:87"})
    (k,) = priced["kitchen"]
    assert k["label"] == "左宗鸡 (Qt)"  # as it printed before there were two names
    # the Chinese is the line itself, and one ticket name has no order to print in
    assert k["alone"] == {"en": {"label": "General Tso's Chicken (Qt)"}}


def test_a_dish_with_no_chinese_ticket_name_keeps_nothing_more_than_it_did():
    priced = MenuService(two_names()).priced({"variant_id": "WINGS:6pc", "qty": 1})
    (k,) = priced["kitchen"]
    assert k["label"].startswith("WINGS") and "alone" not in k


def with_side_pick(defs):
    """A dish offered as a choice of another (`test_linked`): every side, under General Tso's."""
    defs.add(
        Group("side_pick", {"en": "Pick a side"}, 1, 1, source_category="sides"),
        Option("side_pick:none", "side_pick", "none", {"en": "No side"}, "不要小食", sort=99),
        Attachment("item", "GTC", "side_pick", sort=9),
    )
    linked.sync(defs)
    return defs


def test_a_dish_that_is_a_choice_of_another_is_said_in_the_ticket_s_language_too():
    defs = with_side_pick(two_names())
    defs.items["EGGROLL"] = replace(
        defs.items["EGGROLL"], names={"en": "Egg roll", "kitchen": "EGG ROLL", "kitchen_zh": "蛋卷"}
    )
    engine = MenuEngine(defs)
    line = engine.resolve(
        LineRequest("GTC:quart", 1, "dinner:87", (Selection("side_pick", "side_pick:EGGROLL"),))
    )
    assert [p for p in line.problems if not p.code.startswith("warn_")] == []
    choice = next(m for m in line.modifiers if m.option_id == "side_pick:EGGROLL")
    assert (choice.kitchen_label, alone(choice.kitchen_label, "en"), alone(choice.kitchen_label, "zh")) == (
        "蛋卷 EGG ROLL",
        "EGG ROLL",
        "蛋卷",
    )
    service = MenuService(defs)
    priced = service.priced(
        {
            "variant_id": "GTC:quart",
            "qty": 1,
            "entry_id": "dinner:87",
            "selections": [{"group_id": "side_pick", "option_id": "side_pick:EGGROLL"}],
        }
    )
    main, side = priced["kitchen"]
    assert main["labels"] == ["蛋卷 EGG ROLL"]
    # a language's choices line up with the line's own, one for one: a ticket lists the same ones in each
    assert main["alone"] == {
        "en": {"label": "GEN TSO CHK (Qt)", "labels": ["EGG ROLL"]},
        "zh": {"label": "左宗鸡 (Qt)", "labels": ["蛋卷"]},
        "en_zh": {"label": "GEN TSO CHK 左宗鸡 (Qt)", "labels": ["EGG ROLL 蛋卷"]},
    }
    # the egg roll's own ticket, at the fryer, is headed with the dish it comes with: in its language too
    assert (side["station"], side["label"], side["header"]) == ("fryer", "蛋卷 EGG ROLL", "87 左宗鸡 GEN TSO CHK")
    assert side["alone"] == {
        "en": {"label": "EGG ROLL", "header": "87 GEN TSO CHK"},
        "zh": {"label": "蛋卷", "header": "87 左宗鸡"},
        "en_zh": {"label": "EGG ROLL 蛋卷", "header": "87 GEN TSO CHK 左宗鸡"},
    }
    # the choice's own word, for the check and the screens, is plain text and whole
    row = next(m for m in priced["modifiers"] if m["option_id"] == "side_pick:EGGROLL")
    assert row["kitchen_label"] == "蛋卷 EGG ROLL" and type(row["kitchen_label"]) is str


def test_an_option_that_is_no_dish_has_the_one_word_it_always_had():
    priced = MenuService(build_example()).priced(
        {
            "variant_id": "GTC:quart",
            "qty": 1,
            "entry_id": "dinner:87",
            "selections": [{"group_id": "spice", "option_id": "spice:extra"}],
        }
    )
    (k,) = priced["kitchen"]
    assert k["labels"] == ["加辣"]
    assert "labels" not in k["alone"]["en"] and "zh" not in k["alone"]


# The editor's save and the spreadsheet ----------------------------------------------------------------


def test_a_dish_saved_by_a_screen_that_still_has_the_one_box_is_kept_as_the_two():
    one_box = {"en": "Cashew", "kitchen": "腰果蝦 CASHEW"}
    item = admin.decode(Item, {"code": "CS", "category": "sides", "names": one_box})
    assert dict(item.names) == {"en": "Cashew", "kitchen": "CASHEW", "kitchen_zh": "腰果蝦"}
    # what the two boxes say is kept as typed, an empty Chinese one too
    typed = {"en": "Cashew", "kitchen": "CASHEW", "kitchen_zh": "腰果"}
    assert dict(admin.decode(Item, {"code": "CS", "category": "sides", "names": typed}).names) == typed
    # a size's short word is no dish's name: never read apart
    names = {"en": "Quart", "kitchen": "大 Qt"}
    size = admin.decode(Variant, {"id": "CS:q", "item": "CS", "code": "q", "names": names, "base_price": "9.95"})
    assert dict(size.names) == names


def test_the_sheet_has_a_column_for_each_ticket_name_and_comes_back_as_it_went(tmp_path):
    defs = two_names()
    path = export_workbook(defs, tmp_path / "menu.xlsx")
    sheet = load_workbook(path)["Items"]
    heads = [cell.value for cell in sheet[1]]
    assert heads == [*ITEM_COLUMNS, "kitchen_zh"]
    row = next(r for r in sheet.iter_rows(min_row=2, values_only=True) if r[0] == "GTC")
    assert (row[heads.index("kitchen")], row[heads.index("kitchen_zh")]) == ("GEN TSO CHK", "左宗鸡")
    report, same = import_workbook(defs, path)
    assert report.ok and report.changes == [] and same is defs


def test_a_sheet_from_before_the_column_is_read_with_both_names_in_the_one(tmp_path):
    defs = two_names()
    path = export_workbook(defs, tmp_path / "menu.xlsx")
    wb = load_workbook(path)
    sheet = wb["Items"]
    heads = [cell.value for cell in sheet[1]]
    kitchen, chinese = heads.index("kitchen"), heads.index("kitchen_zh")
    for row in sheet.iter_rows(min_row=2):
        both = " ".join(str(cell.value) for cell in (row[chinese], row[kitchen]) if cell.value)
        row[kitchen].value = both or None
    sheet.delete_cols(chinese + 1)
    wb.save(path)
    report, same = import_workbook(defs, path)
    assert report.ok and report.changes == [], report.changes  # every dish reads as the two it has
    assert same is defs


def test_a_chinese_ticket_name_typed_into_the_sheet_is_a_change_to_that_dish(tmp_path):
    defs = two_names()
    path = export_workbook(defs, tmp_path / "menu.xlsx")
    wb = load_workbook(path)
    sheet = wb["Items"]
    heads = [cell.value for cell in sheet[1]]
    for row in sheet.iter_rows(min_row=2):
        if row[0].value == "WINGS":
            row[heads.index("kitchen_zh")].value = "鸡翅"
    wb.save(path)
    report, new = import_workbook(defs, path, dry_run=False)
    assert report.ok and len(report.changes) == 1 and "WINGS" in report.changes[0], report.changes
    assert dict(new.items["WINGS"].names) == {"en": "Chicken wings", "kitchen": "WINGS", "kitchen_zh": "鸡翅"}
    assert asdict(new.items["GTC"]) == asdict(defs.items["GTC"])
