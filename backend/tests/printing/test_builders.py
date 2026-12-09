"""The builders a paper is written with, and which of them is built on which (docs/module-map.md, "A
builder knows of nothing built on it").

`pos.printing.escpos`, `star` and `script` imported each other in a ring, the last one in the hub: `star`
and `script` are builders built on `escpos`, and `escpos` fetched both back from inside two functions to
draw what is inside a row or a box. What it fetched is its own now: `play_steps`, which makes a builder's
calls again from steps, and `DrawnBuilder`, the half of the Star's builder that draws and has nothing to do
with a Star. The contract in pyproject.toml keeps the imports one way round
(tests/test_module_map.py runs it); this holds what moved to what it was.
"""

from __future__ import annotations

import subprocess
import sys

import pytest
from PIL import Image

from pos.printing import escpos, script
from pos.printing.escpos import Builder, DrawnBuilder
from pos.printing.star import StarBuilder

INSIDE = [
    {"k": "line", "text": "Wok 1 #12", "bold": True},
    {"k": "cols", "left": "Kung pao chicken", "right": "$12.50"},
    {"k": "rule", "style": "double"},
    {"k": "feed", "n": 1},
]
"""What a row's cell or a box holds: steps, as a paper is written down (`pos.printing.script`)."""


def stacked(builder: DrawnBuilder) -> Image.Image:
    drawn = Image.new("1", (builder.dots, sum(strip.height for strip in builder._strips)), 1)
    y = 0
    for strip in builder._strips:
        drawn.paste(strip, (0, y))
        y += strip.height
    return drawn


@pytest.mark.parametrize("module", ["escpos", "star", "script"])
def test_each_of_the_three_loads_when_it_is_the_first_one_asked_for(module: str):
    """In a ring, which module could be imported first was a matter of which import stood inside a
    function. Each of the three is imported here in a process that has imported nothing else of the hub."""
    ran = subprocess.run(
        [sys.executable, "-c", f"import pos.printing.{module}"], capture_output=True, text=True, timeout=120
    )
    assert ran.returncode == 0, ran.stderr


def test_there_is_one_player_of_steps_and_the_script_hands_it_on():
    """`play_steps` was `pos.printing.script`'s, and whoever played a paper asked there. It is the builder's
    now, and the script's name for it is the very same function: not a second player that could come to
    read a step differently."""
    assert script.play_steps is escpos.play_steps
    assert (script.GRID_BORDERS, script.GRID_VALIGNS, script.BOX_STYLES) == (
        escpos.GRID_BORDERS,
        escpos.GRID_VALIGNS,
        escpos.BOX_STYLES,
    )


def test_a_stars_paper_is_drawn_by_the_builder_every_row_and_box_is_drawn_with():
    """A Star's paper is one tall picture (pos/printing/star.py), and so is the inside of a row or a box on
    any printer. Both are `DrawnBuilder`'s strips: a box with no rim, no margin and no padding is its inside
    and nothing else, on an Epson and on a Star alike."""
    assert issubclass(StarBuilder, DrawnBuilder)
    inside = DrawnBuilder(dots=576)
    escpos.play_steps(INSIDE, inside)
    wanted = stacked(inside)
    assert wanted.height > 60

    star = StarBuilder(dots=576)
    star.box(INSIDE, style="none", margin=0, padding=0)
    (box,) = star._strips
    assert box.size == wanted.size and box.tobytes() == wanted.tobytes()

    epson, plain = Builder(dots=576), Builder(dots=576)
    epson.box(INSIDE, style="none", margin=0, padding=0)
    plain.image(wanted)
    assert bytes(epson) == bytes(plain)


def test_what_draws_the_inside_of_a_row_has_no_paper_to_cut_no_drawer_and_no_buzzer():
    """A Star cuts by leaving raster mode and so feeds a little paper where it is told to cut, opens the
    drawer after its picture, and has no buzzer. Those are the Star's (`StarBuilder`). What draws the inside
    of a row or a box does none of the three: a cut written there is no empty space in the cell."""
    drawn = DrawnBuilder(dots=576)
    drawn.line("Wok 1").cut().drawer_kick(1).beep(3)
    assert len(drawn._strips) == 1

    star = StarBuilder(dots=576)
    star.line("Wok 1").cut().drawer_kick(1)
    assert len(star._strips) == 2 and star._strips[1].height == 60  # the space that lets the cut clear the line
    assert bytes(star).endswith(b"\x1b\x07\x14\x14\x1a")  # and drawer 2, after the picture

    with_them, without = Builder(dots=576), Builder(dots=576)
    hardware = [{"k": "cut"}, {"k": "drawer", "pin": 1}, {"k": "beep", "n": 3}]
    with_them.grid([{"flex": 1, "steps": [*INSIDE, *hardware]}, {"flex": 1, "steps": INSIDE}])
    without.grid([{"flex": 1, "steps": INSIDE}, {"flex": 1, "steps": INSIDE}])
    assert bytes(with_them) == bytes(without)
