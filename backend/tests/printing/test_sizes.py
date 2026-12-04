"""The sizes of a line: ten steps, and any of them tall, wide or both (docs/print-sizes.md)."""

from __future__ import annotations

import re

import pytest
from PIL import Image, ImageOps

from pos.printing import sizes
from pos.printing.escpos import Builder
from pos.printing.layouts import (
    catalog_json,
    clean_print_layouts,
    render_ticket_layout,
    standard_field_elements,
)
from pos.printing.script import ScriptBuilder, clean, pages, play
from pos.printing.star import StarBuilder
from pos.printing.ticket import DEMO, SCRIPT

from .fake_printer import decode

BEFORE = ("small", "normal", "medium", "tall", "large", "xlarge")
"""The six words a layout could say before the scale grew."""

_TEXT = re.compile(rb"(\x1bM\x01)?\x1ba.\x1bE.\x1d!(.)([ -~]*)\n", re.DOTALL)


def said(job: bytes) -> list[tuple[bool, int, str]]:
    """Each line an Epson prints with its own letters: (its smaller letters, the byte of `GS !`, the text)."""
    return [(bool(font_b), size[0], text.decode()) for font_b, size, text in _TEXT.findall(job)]


def ink(strip: Image.Image) -> tuple[int, int, int, int]:
    """The box around what is black on a strip."""
    box = ImageOps.invert(strip.convert("L")).getbbox()
    assert box is not None
    return box


def drawn(size: str, text: str = "Table 12", *, dots: int = 576, **style) -> list[Image.Image]:
    b = StarBuilder(dots=dots)
    b.line(text, size=size, **style)
    return b._strips


# The words ------------------------------------------------------------------------------------------------


def test_the_scale_is_ten_steps_and_the_five_there_were_are_among_them():
    assert sizes.SCALE == (
        "small", "normal", "size3", "medium", "size5", "large", "size7", "xlarge", "size9", "size10",
    )  # fmt: skip
    assert [step.px for step in sizes.STEPS] == sorted({step.px for step in sizes.STEPS})  # each one bigger
    fits = [step.cols(48) for step in sizes.STEPS]
    assert fits == sorted(fits, reverse=True) and len(set(fits)) == len(fits)  # and fewer letters to a line
    # What the five were, they are: how high they are drawn and how many letters fit a line.
    was = {"small": (20, 64), "normal": (26, 48), "medium": (36, 34), "large": (48, 24), "xlarge": (68, 16)}
    assert {name: (sizes.BY_NAME[name].px, sizes.BY_NAME[name].cols(48)) for name in was} == was
    assert [sizes.BY_NAME[name].cols(32) for name in was] == [42, 32, 22, 16, 10]


def test_the_six_words_there_were_mean_what_they_meant():
    for word in BEFORE:
        assert sizes.clean(word) == word
    tall = sizes.parse("tall")
    assert tall is not None and tall.step is sizes.NORMAL and tall.tall and not tall.wide


def test_a_size_is_one_word_however_it_was_said():
    assert sizes.clean("normal-tall") == "tall"
    assert sizes.clean("normal-wide") == "wide"
    assert sizes.clean("wide-tall") == "tall-wide" == sizes.clean("normal-wide-tall")
    assert sizes.clean("large-wide-tall") == "large-tall-wide"
    assert sizes.clean("size7-wide") == "size7-wide"
    either = (False, True)
    every = [sizes.TextSize(step, tall, wide).word for step in sizes.STEPS for tall in either for wide in either]
    assert len(set(every)) == 40
    for word in every:  # and each reads back as itself
        assert sizes.clean(word) == word


@pytest.mark.parametrize(
    "word", ["", "huge", "size11", "size0", "tall-tall", "large-", "-", "large-large", "Large", "wide-wide", 3, None]
)
def test_what_is_no_size_is_none(word):
    assert sizes.parse(word) is None and sizes.clean(word) is None
    assert sizes.of(word).word == "normal" and sizes.of(word, big=True).word == "large"


# An Epson -------------------------------------------------------------------------------------------------


def test_an_epson_prints_the_words_there_were_with_the_bytes_it_did():
    """Not a byte of a saved layout's paper changes: the letters and the `GS !` byte of each word."""

    def one(size: str) -> tuple[bool, int, str]:
        (line,) = said(bytes(Builder().line("Table 12", size=size)))
        return line

    assert one("small") == (True, 0x00, "Table 12")
    assert one("normal") == (False, 0x00, "Table 12")
    assert one("tall") == (False, 0x01, "Table 12")
    assert one("large") == (False, 0x11, "Table 12")
    assert one("xlarge") == (False, 0x22, "Table 12")
    medium = decode(bytes(Builder().line("Table 12", size="medium")))
    assert medium.text == [] and len(medium.images) == 1  # drawn, as it always was


def test_an_epson_doubles_its_own_letters_one_way_for_tall_and_wide():
    def one(size: str) -> tuple[bool, int]:
        (line,) = said(bytes(Builder().line("12", size=size)))
        return line[:2]

    assert one("wide") == (False, 0x10)  # twice as wide, as high as it was
    assert one("tall-wide") == (False, 0x11)
    assert one("small-tall") == (True, 0x01)
    assert one("small-wide") == (True, 0x10)
    assert one("large-tall") == (False, 0x13)  # two wide, four high
    assert one("large-wide") == (False, 0x31)
    assert one("xlarge-tall-wide") == (False, 0x55)
    assert one("size10") == (False, 0x33)  # four times each way
    assert one("size10-tall-wide") == (False, 0x77)  # eight times: as far as the printer goes


def test_half_as_many_wide_letters_fit_a_line():
    words = "General Gao's Chicken with extra broccoli"  # 41 letters: one normal line of 48
    assert [text for _, _, text in said(bytes(Builder().line(words)))] == [words]
    wide = [text for _, _, text in said(bytes(Builder().line(words, size="wide")))]
    assert len(wide) == 2 and all(len(text) <= 24 for text in wide)
    assert " ".join(text.strip() for text in wide) == words
    tall = [text for _, _, text in said(bytes(Builder().line(words, size="tall")))]
    assert tall == [words]  # tall takes no room across
    narrow = [text for _, _, text in said(bytes(Builder(dots=384).line(words, size="large-wide")))]
    assert all(len(text) <= 8 for text in narrow)  # 32 to a line, 16 large, 8 large and wide


def test_two_columns_keep_the_right_one_at_the_edge_when_wide():
    (line,) = said(bytes(Builder().columns("TOTAL", "$36.22", size="large-wide")))
    assert line == (False, 0x31, "TOTAL $36.22")  # 12 letters to the line, and it takes all of them
    (line,) = said(bytes(Builder().columns("Due", "$6.22", size="wide")))
    assert line[2] == "Due" + " " * 16 + "$6.22" and len(line[2]) == 24


def test_an_epson_draws_the_steps_it_has_no_letters_for():
    for name in ("size3", "medium", "size5", "size7", "size9"):
        out = decode(bytes(Builder().line("Table 12", size=name)))
        assert out.text == [] and len(out.images) == 1, name
        wide = decode(bytes(Builder().line("Table 12", size=f"{name}-tall-wide")))
        assert wide.text == [] and wide.images, name
    for name in ("small", "normal", "large", "xlarge", "size10"):
        job = bytes(Builder().line("Table 12", size=name))
        assert [text for _, _, text in said(job)] == ["Table 12"] and decode(job).images == [], name


def test_chinese_is_drawn_tall_and_wide_on_an_epson_too():
    plain = decode(bytes(Builder().line("左宗棠雞"))).images
    tall = decode(bytes(Builder().line("左宗棠雞", size="tall"))).images
    wide = decode(bytes(Builder().line("左宗棠雞", size="wide"))).images
    assert len(plain) == len(tall) == len(wide) == 1
    assert tall[0][1] == round(plain[0][1] * 1.65) and wide[0][1] == plain[0][1]
    assert plain[0][0] == tall[0][0] == wide[0][0] == 576


# A Star, which draws every line ------------------------------------------------------------------------------


def test_each_step_is_drawn_higher_than_the_one_before():
    heights = [drawn(name)[0].height for name in sizes.SCALE]
    assert heights == sorted(heights) and len(set(heights)) == len(heights)
    widths = [ink(drawn(name)[0])[2] - ink(drawn(name)[0])[0] for name in sizes.SCALE]
    assert widths == sorted(widths) and len(set(widths)) == len(widths)


def test_tall_is_drawn_as_high_as_it_always_was_and_no_wider():
    (plain,) = drawn("normal")
    (tall,) = drawn("tall")
    assert tall.height == round(plain.height * 1.65)
    assert ink(tall)[0::2] == ink(plain)[0::2]  # the same from left to right
    (large,) = drawn("large")
    (large_tall,) = drawn("large-tall")
    assert large_tall.height == round(large.height * 1.65)


def test_wide_is_drawn_twice_as_wide_and_no_higher():
    (plain,) = drawn("normal")
    (wide,) = drawn("wide")
    assert wide.height == plain.height and wide.width == plain.width == 576
    left, _, right, _ = ink(plain)
    assert ink(wide)[0::2] == (left * 2, right * 2)
    (both,) = drawn("tall-wide")
    assert both.height == round(plain.height * 1.65) and ink(both)[0::2] == (left * 2, right * 2)


def test_a_wide_line_stays_where_it_was_put():
    for size in ("wide", "size5-wide", "xlarge-tall-wide"):
        (centred,) = drawn(size, "12", align="center")
        left, _, right, _ = ink(centred)
        assert abs(left - (576 - right)) <= 4, size  # as far from one edge as from the other
        (at_right,) = drawn(size, "12", align="right")
        assert 576 - ink(at_right)[2] <= 16, size  # the letter's own white edge, twice as wide too
        (at_left,) = drawn(size, "12")
        assert ink(at_left)[0] <= 16, size


def test_a_wide_line_goes_on_below_sooner_and_never_past_the_edge():
    words = "General Gao's Chicken with extra broccoli"
    assert len(drawn("normal", words)) == 1
    wide = drawn("wide", words)
    assert len(wide) >= 2
    for size in ("wide", "size7-wide", "size10-tall-wide"):
        for strip in drawn(size, words):
            assert strip.width == 576 and ink(strip)[2] <= 576
        for strip in drawn(size, words, dots=384):
            assert strip.width == 384


def test_a_wide_bar_is_black_from_edge_to_edge():
    (bar,) = drawn("wide", "VOID", invert=True, align="center")
    assert ink(bar)[0::2] == (0, 576)
    (bar,) = drawn("size9-tall-wide", "VOID", invert=True)
    assert ink(bar)[0::2] == (0, 576)


def test_two_drawn_columns_reach_both_edges_when_wide():
    b = StarBuilder(dots=576)
    b.columns("Due", "$6.22", size="large-wide")
    (strip,) = b._strips
    left, _, right, _ = ink(strip)
    assert left <= 16 and 576 - right <= 16
    plain = StarBuilder(dots=576)
    plain.columns("Due", "$6.22", size="large")
    assert strip.height == plain._strips[0].height
    tall = StarBuilder(dots=576)
    tall.columns("Due", "$6.22", size="large-tall")
    assert tall._strips[0].height == round(strip.height * 1.65)
    # Drawn letters are wider than an Epson's own: what does not fit beside the price goes on below it.
    long = StarBuilder(dots=576)
    long.columns("TOTAL", "$36.22", size="large-wide")
    assert len(long._strips) == 2 and 576 - ink(long._strips[0])[2] <= 16


def test_a_paper_of_odd_width_is_still_as_wide_as_itself():
    for dots in (575, 383, 201):
        for strip in drawn("large-wide", "Table 12", dots=dots):
            assert strip.width == dots


# A paper's script: what the print log keeps ------------------------------------------------------------------


def test_a_script_says_the_words_there_were_as_it_did():
    b = ScriptBuilder()
    for word in BEFORE:
        b.line("Table 12", size=word)
        b.columns("Due", "6.22", size=word)
    assert [step.get("size") for step in b.steps] == [
        "small", "small", None, None, "medium", "medium", "tall", "tall", None, None, "xlarge", "xlarge",
    ]  # fmt: skip
    assert [bool(step.get("big")) for step in b.steps] == [False] * 8 + [True, True, False, False]


def test_a_script_says_a_new_word_and_big_from_large_upwards():
    b = ScriptBuilder()
    for word in ("wide", "size3", "size5-tall", "large-tall", "size7", "xlarge-wide", "size10"):
        b.line("12", size=word)
    assert [step["size"] for step in b.steps] == [
        "wide", "size3", "size5-tall", "large-tall", "size7", "xlarge-wide", "size10",
    ]  # fmt: skip
    # A reader that does not know the word shows large where `big` is said, and normal otherwise.
    assert [bool(step.get("big")) for step in b.steps] == [False, False, False, True, True, True, True]
    b.columns("Due", "6.22", size="large-wide")
    assert b.steps[-1] == {"k": "cols", "left": "Due", "right": "6.22", "big": True, "size": "large-wide"}


def test_a_paper_printed_again_from_its_script_is_the_same_paper():
    def paper(b: Builder) -> Builder:
        b.line("Table 12", size="size7-wide", bold=True, center=True)
        b.line("2 x Kung Pao Chicken", size="large-tall")
        b.line("左宗棠雞", size="wide")
        b.columns("TOTAL", "$36.22", size="xlarge-tall")
        return b.line("Thank you", size="size3")

    script = clean(pages(bytes(paper(ScriptBuilder()))))
    assert play(script, Builder) == bytes(paper(Builder()))
    assert play(script, StarBuilder) == bytes(paper(StarBuilder()))


# A layout ------------------------------------------------------------------------------------------------------


def _ticket(**sizes_of: str) -> dict:
    """The kitchen ticket's layout with the size of some of its fields said."""
    elements = standard_field_elements("ticket")
    for el in elements:
        if el["field"] in sizes_of:
            el["size"] = sizes_of[el["field"]]
    profile = {"id": "ticket-sized", "name": "Sized", "doc_type": "ticket", "paper_width": "80mm", "elements": elements}
    cleaned = clean_print_layouts({"profiles": [profile], "logos": []})
    return next(p for p in cleaned["profiles"] if p["id"] == "ticket-sized")


def _field(profile: dict, name: str) -> dict:
    return next(el for el in profile["elements"] if el.get("field") == name)


def test_a_layout_keeps_a_size_of_the_scale_and_its_stretches():
    profile = _ticket(table_name="size7-wide", dishes="normal-tall", station_header="xlarge-wide-tall")
    assert _field(profile, "table_name")["size"] == "size7-wide"
    assert _field(profile, "dishes")["size"] == "tall"  # the word a tall line always had
    assert _field(profile, "station_header")["size"] == "xlarge-tall-wide"


def test_the_size_of_the_choices_under_a_dish_can_be_any_of_them_too():
    elements = standard_field_elements("ticket")
    dishes = next(el for el in elements if el["field"] == "dishes")
    dishes["options"]["mod_size"] = "size3-wide"
    profile = {"id": "t", "name": "T", "doc_type": "ticket", "paper_width": "80mm", "elements": elements}
    cleaned = clean_print_layouts({"profiles": [profile], "logos": []})
    kept = next(p for p in cleaned["profiles"] if p["id"] == "t")
    assert _field(kept, "dishes")["options"]["mod_size"] == "size3-wide"
    dishes["options"]["mod_size"] = "enormous"  # no size: the field's own is kept, as before
    cleaned = clean_print_layouts({"profiles": [profile], "logos": []})
    kept = next(p for p in cleaned["profiles"] if p["id"] == "t")
    assert _field(kept, "dishes")["options"]["mod_size"] == "normal"


@pytest.mark.parametrize("word", ["enormous", "size11", "tall-tall", "large-"])
def test_a_layout_with_no_size_for_a_size_is_refused(word):
    with pytest.raises(ValueError, match="invalid size"):
        _ticket(table_name=word)
    custom = {"id": "c1", "kind": "custom_text", "enabled": True, "text": "Hello", "size": word}
    profile = {
        "id": "t", "name": "T", "doc_type": "ticket", "paper_width": "80mm",
        "elements": [*standard_field_elements("ticket"), custom],
    }  # fmt: skip
    with pytest.raises(ValueError, match="invalid size"):
        clean_print_layouts({"profiles": [profile], "logos": []})


def test_a_ticket_prints_its_table_wide_and_its_dishes_tall():
    profile = _ticket(table_name="size7-wide", dishes="large-tall")
    script = pages(render_ticket_layout(DEMO, profile, logos=[], dialect=SCRIPT))[0]
    table = next(step for step in script if step.get("text") == "Table 12")
    assert table["size"] == "size7-wide" and table["big"] is True
    dish = next(step for step in script if "Kung Pao" in str(step.get("text")))
    assert dish["size"] == "large-tall"
    # And both printers take it: the Epson draws the table (it has no letters of that step) and prints the
    # dishes with its own, two wide and four high; the Star draws it all.
    epson = render_ticket_layout(DEMO, profile, logos=[], dialect="escpos")
    assert any(byte == 0x13 and "Kung Pao" in text for _, byte, text in said(epson))
    assert not any("Table 12" in text for _, _, text in said(epson))
    assert render_ticket_layout(DEMO, profile, logos=[], dialect="star")


def test_a_layout_that_says_tall_the_long_way_prints_the_same_bytes():
    short, long = _ticket(dishes="tall"), _ticket(dishes="normal-tall")
    for dialect in ("escpos", "star"):
        assert render_ticket_layout(DEMO, short, logos=[], dialect=dialect) == render_ticket_layout(
            DEMO, long, logos=[], dialect=dialect
        )


def test_the_editor_is_told_the_scale_and_the_stretches():
    catalog = catalog_json()
    assert catalog["text_scale"] == list(sizes.SCALE)
    assert catalog["text_stretches"] == ["tall", "wide"]
    assert catalog["text_sizes"] == list(BEFORE)  # what an app from before this reads
