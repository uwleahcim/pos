"""The sizes a line of a paper can be printed in.

A size is one of ten steps, from small to four times a normal letter, and any step can be made TALL, WIDE
or both. (The owner, 2026-12-04: "Allow more sizes on a slider along with tall and wide modifier".)

A size is one word wherever it is kept (a layout's element, a paper's script): the step's name, then
`-tall` and `-wide` where they are on. The six words a layout could say before this still mean what they
meant: `small`, `normal`, `medium`, `large` and `xlarge` are five of the steps, and `tall` is a normal
letter made tall. A normal letter leaves its step out of the word: `tall`, `wide`, `tall-wide`.

What a printer can do with one:

- An Epson (ESC/POS) has letters of its own in two sizes (font A and font B) and prints either from one to
  eight times as wide and as high, each way by itself (`GS !`). Five of the steps are those letters as
  they are or doubled, tripled, quadrupled; TALL and WIDE double them one way. The steps between have no
  letters of the printer's own and are drawn, as `medium` always was.
- A Star draws every line, so every step is drawn at its height in dots, then stretched: twice as wide
  for WIDE, and by `TALL_DRAWN` for TALL, which is what a tall line was always stretched by.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any

TALL = "tall"
WIDE = "wide"
STRETCHES = (TALL, WIDE)

TALL_DRAWN = 1.65  # how much higher a drawn line is made for TALL
WIDE_DRAWN = 2  # and how much wider for WIDE: half as many letters fit, as with the printer's own


@dataclass(frozen=True)
class Step:
    """One step of the scale."""

    name: str
    px: int  # how high its letters are drawn, in dots
    share: tuple[int, int]  # the letters that fit a line, as a share of a normal line's
    font_b: bool  # an Epson's smaller letters (font B)
    times: int  # how many times as wide and as high an Epson prints them
    drawn: bool = False  # no letters of the printer's own come close: an Epson draws it too

    def cols(self, chars: int) -> int:
        """How many letters of this step fit a line that takes `chars` normal ones."""
        over, under = self.share
        return max(1, (chars * over) // under)


# From the smallest to the biggest: the order the editor's slider goes in.
STEPS: tuple[Step, ...] = (
    Step("small", 20, (4, 3), True, 1),
    Step("normal", 26, (1, 1), False, 1),
    Step("size3", 31, (5, 6), False, 1, drawn=True),
    Step("medium", 36, (5, 7), True, 2, drawn=True),
    Step("size5", 42, (3, 5), True, 2, drawn=True),
    Step("large", 48, (1, 2), False, 2),
    Step("size7", 57, (5, 12), False, 2, drawn=True),
    Step("xlarge", 68, (1, 3), False, 3),
    Step("size9", 80, (2, 7), False, 3, drawn=True),
    Step("size10", 92, (1, 4), False, 4),
)
BY_NAME = {step.name: step for step in STEPS}
NORMAL = BY_NAME["normal"]
SCALE = tuple(step.name for step in STEPS)
_BIG_FROM = SCALE.index("large")


@dataclass(frozen=True)
class TextSize:
    step: Step = NORMAL
    tall: bool = False
    wide: bool = False

    @property
    def word(self) -> str:
        """The one word this size is kept as."""
        parts = [TALL] * self.tall + [WIDE] * self.wide
        if self.step is not NORMAL or not parts:
            parts.insert(0, self.step.name)
        return "-".join(parts)

    @property
    def plain(self) -> bool:
        """A step by itself, neither tall nor wide."""
        return not (self.tall or self.wide)

    @property
    def px(self) -> int:
        return self.step.px

    @property
    def drawn(self) -> bool:
        return self.step.drawn

    @property
    def big(self) -> bool:
        """Large or bigger: what a reader that does not know the word falls back on (`big` on a step)."""
        return SCALE.index(self.step.name) >= _BIG_FROM

    def cols(self, chars: int) -> int:
        """How many of its letters fit a line that takes `chars` normal ones."""
        fit = self.step.cols(chars)
        return max(1, fit // WIDE_DRAWN) if self.wide else fit

    def epson(self) -> tuple[bool, int]:
        """For an Epson: whether its smaller letters, and the byte of `GS !` (width in the high half)."""
        wide = min(8, self.step.times * (2 if self.wide else 1))
        high = min(8, self.step.times * (2 if self.tall else 1))
        return self.step.font_b, ((wide - 1) << 4) | (high - 1)


def parse(raw: Any) -> TextSize | None:
    """The size a word says, or None where it says none: a step's name and `tall` and `wide` in either
    order, each once, joined by `-`."""
    if not isinstance(raw, str) or not raw:
        return None
    first, *rest = raw.split("-")
    step = BY_NAME.get(first)
    if step is None:
        step, rest = NORMAL, [first, *rest]
    if len(set(rest)) != len(rest) or any(part not in STRETCHES for part in rest):
        return None
    return TextSize(step, TALL in rest, WIDE in rest)


def clean(raw: Any) -> str | None:
    """`raw` as the one word its size is kept as, or None where it is no size."""
    size = parse(raw)
    return size.word if size is not None else None


def of(size: Any, *, big: bool = False) -> TextSize:
    """What a line asks for: its `size` where that is one, else large for `big` and normal otherwise."""
    return parse(size) or TextSize(BY_NAME["large"] if big else NORMAL)
