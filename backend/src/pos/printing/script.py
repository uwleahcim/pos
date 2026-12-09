"""A paper written down step by step, in no printer's language: what the print log keeps of every print.

Every paper the hub prints (a kitchen ticket, a bill, a pack sheet, the day's report) is made by calling a
builder: a line, two columns, a rule, a feed, a cut. `ScriptBuilder` is a builder that prints nothing and
writes those calls down. What it writes is small, reads the same whichever printer the paper went to, and is
enough to do two things with later:

- show the paper on a screen, as it came out (the app draws the steps: the print log, docs/printing.md);
- print it again on any printer (`play`), headed REPRINT (`reprinted`), without the order it came from:
  a reprint says what the paper said, not what the order says now.

A script is a list of pages, since some papers are several (an order's bag labels, each cut off the next), and
a page is a list of steps:

    {"k": "line", "text": "WOK 1", "big": true, "bold": true, "center": true}
    {"k": "cols", "left": "#12  dine in", "right": "18:42"}
    {"k": "rule"}   {"k": "feed", "n": 2}   {"k": "cut"}   {"k": "beep", "n": 3}   {"k": "drawer", "pin": 0}

A step the reprint added carries `"re": true`, so printing a reprint again does not head it twice.
"""

from __future__ import annotations

import json
from collections.abc import Callable, Iterable, Mapping, Sequence
from typing import Any

from PIL import Image

from . import sizes
from .escpos import Builder

Step = dict[str, Any]
Page = list[Step]
Script = list[Page]

REPRINT = "*** REPRINT ***"
"""What heads a paper that was printed again from the print log, white on black."""

_WORDS_BEFORE = ("small", "medium", "tall", "xlarge")
"""The sizes a step said by a word before the scale grew (`normal` says nothing, `large` says `big`)."""

GRID_BORDERS = ("none", "box", "grid", "top_bottom")
GRID_VALIGNS = ("top", "center", "bottom")
BOX_STYLES = ("solid", "dashed", "double", "stars", "none")


class ScriptBuilder(Builder):
    """The builder that writes the calls down. `bytes(builder)` is one page as a line of JSON, so the pages of
    a paper made with several builders (`pos.printing.labels`) can be told apart again (`pages`)."""

    def __init__(
        self,
        *,
        dots: int = 576,
        font: str | None = None,
        chars_per_line: int | None = None,
        inside: bool = False,
    ) -> None:
        self.dots = dots
        self.chars = chars_per_line or (48 if dots >= 576 else 32)
        self.inside = inside
        # (a paper that is not 48 letters wide says so first; the inside of a row or a box is no paper)
        self.steps: Page = [{"k": "paper", "cols": self.chars}] if (not inside and self.chars != 48) else []

    def __bytes__(self) -> bytes:
        return json.dumps(self.steps, ensure_ascii=False, separators=(",", ":")).encode() + b"\n"

    @staticmethod
    def _flags(**flags: bool) -> Step:
        return {name: True for name, on in flags.items() if on}

    @staticmethod
    def _said(eff_size: str) -> tuple[bool, str | None]:
        """How a step says its size: `big` and the size's word. Normal says nothing and large says `big`
        alone, as they always did, and the four other words there were before the scale grew say the word
        alone. A word of the scale as it is now (a step between, or one made tall or wide) also says `big`
        from large upwards: a reader that does not know the word yet shows it large or normal, whichever is
        nearer."""
        if eff_size == "normal":
            return False, None
        if eff_size == "large":
            return True, None
        return (eff_size not in _WORDS_BEFORE and sizes.of(eff_size).big), eff_size

    def line(
        self,
        text: str = "",
        *,
        bold: bool = False,
        big: bool = False,
        center: bool = False,
        invert: bool = False,
        size: str | None = None,
        align: str | None = None,
    ) -> Builder:
        eff_size, eff_align = self._resolve_style(big=big, center=center, size=size, align=align)
        is_big, said = self._said(eff_size)
        is_center = eff_align == "center"
        step: Step = {
            "k": "line",
            "text": text,
            **self._flags(bold=bold, big=is_big, center=is_center, invert=invert),
        }
        if said:
            step["size"] = said
        if eff_align == "right":
            step["align"] = "right"
        self.steps.append(step)
        return self

    def columns(
        self,
        left: str,
        right: str,
        *,
        bold: bool = False,
        big: bool = False,
        invert: bool = False,
        hang: str = "  ",
        size: str | None = None,
    ) -> Builder:
        eff_size, _ = self._resolve_style(big=big, size=size)
        is_big, said = self._said(eff_size)
        step: Step = {
            "k": "cols",
            "left": left,
            "right": right,
            **self._flags(bold=bold, big=is_big, invert=invert),
        }
        if said:
            step["size"] = said
        if hang != "  ":
            step["hang"] = hang
        self.steps.append(step)
        return self

    def rule(self, *, style: str = "dashed") -> Builder:
        step: Step = {"k": "rule"}
        if style != "dashed":
            step["style"] = style
        self.steps.append(step)
        return self

    def feed(self, lines: int = 1) -> Builder:
        self.steps.append({"k": "feed", "n": max(0, min(lines, 255))})
        return self

    def barcode_2d(
        self, data: str, *, symbology: str = "qr", size: str = "medium", align: str = "center"
    ) -> Builder:
        from . import barcodes

        w, h, bits = barcodes.encode_2d(symbology, data)
        self.steps.append(
            {"k": "barcode", "sym": symbology, "data": data, "size": size, "align": align, "w": w, "h": h, "bits": bits}
        )
        return self

    def bitmap(
        self, width: int, height: int, bits_b64: str, *, size: str = "medium", align: str = "center"
    ) -> Builder:
        if width > 0 and height > 0 and bits_b64:
            self.steps.append(
                {"k": "bitmap", "w": width, "h": height, "bits": bits_b64, "size": size, "align": align}
            )
        return self

    def grid(
        self,
        cells: Sequence[Mapping[str, Any]],
        *,
        border: str = "none",
        valign: str = "top",
        gap: int = 16,
        padding: int = 6,
    ) -> Builder:
        if not cells:
            return self
        eff_border = border if border in GRID_BORDERS else "none"
        eff_valign = valign if valign in GRID_VALIGNS else "top"
        step: Step = {
            "k": "grid",
            "cells": [
                {
                    "flex": max(1, min(12, int(c.get("flex") or 1))),
                    **({"invert": True} if c.get("invert") else {}),
                    "steps": [dict(s) for s in (c.get("steps") or ()) if isinstance(s, Mapping)],
                }
                for c in cells
            ],
        }
        if eff_border != "none":
            step["border"] = eff_border
        if eff_valign != "top":
            step["valign"] = eff_valign
        if gap != 16:
            step["gap"] = max(0, min(32, int(gap)))
        if padding != 6:
            step["padding"] = max(0, min(16, int(padding)))
        self.steps.append(step)
        return self

    def box(
        self,
        steps: Sequence[Mapping[str, Any]],
        *,
        style: str = "solid",
        margin: int = 12,
        padding: int = 12,
        invert: bool = False,
    ) -> Builder:
        if not steps:
            return self
        eff_style = style if style in BOX_STYLES else "solid"
        step: Step = {
            "k": "box",
            "steps": [dict(s) for s in steps if isinstance(s, Mapping)],
        }
        if eff_style != "solid":
            step["style"] = eff_style
        if margin != 12:
            step["margin"] = max(0, min(96, int(margin)))
        if padding != 12:
            step["padding"] = max(0, min(36, int(padding)))
        if invert:
            step["invert"] = True
        self.steps.append(step)
        return self

    def image(self, img: Image.Image) -> Builder:
        return self

    def cut(self, *, feed: int = 4) -> Builder:
        self.steps.append({"k": "cut"})
        return self

    def drawer_kick(self, pin: int = 0) -> Builder:
        self.steps.append({"k": "drawer", "pin": pin})
        return self

    def beep(self, times: int = 2) -> Builder:
        self.steps.append({"k": "beep", "n": times})
        return self


def pages(written: bytes) -> Script:
    """The script a paper's renderer made with `ScriptBuilder`s: a page for each builder it used."""
    return [json.loads(line) for line in written.decode().splitlines() if line.strip()]


_CELL_STEP_KINDS = {"line", "cols", "rule", "feed", "barcode", "bitmap", "box"}
_BOX_STEP_KINDS = {"line", "cols", "rule", "feed", "barcode", "bitmap", "grid"}


def _clean_step(raw: Any, *, allow_grid: bool = True, allow_box: bool = True) -> Step | None:
    if not isinstance(raw, Mapping):
        return None
    kind = raw.get("k")
    if kind == "grid":
        if not allow_grid:
            return None
        raw_cells = raw.get("cells")
        if not isinstance(raw_cells, list):
            return None
        cells: list[dict[str, Any]] = []
        for c in raw_cells[:4]:
            if not isinstance(c, Mapping):
                continue
            sub_steps = [
                cs
                for s in (c.get("steps") or ())
                if (cs := _clean_step(s, allow_grid=False, allow_box=allow_box)) is not None
                and cs.get("k") in _CELL_STEP_KINDS
            ]
            cells.append(
                {
                    "flex": max(1, min(12, int(c.get("flex") or 1))) if isinstance(c.get("flex"), int) else 1,
                    **({"invert": True} if c.get("invert") is True else {}),
                    "steps": sub_steps,
                }
            )
        if not cells:
            return None
        step: Step = {"k": "grid", "cells": cells}
        if raw.get("border") in GRID_BORDERS and raw.get("border") != "none":
            step["border"] = raw["border"]
        if raw.get("valign") in GRID_VALIGNS and raw.get("valign") != "top":
            step["valign"] = raw["valign"]
        if isinstance(raw.get("gap"), int):
            step["gap"] = max(0, min(32, raw["gap"]))
        if isinstance(raw.get("padding"), int):
            step["padding"] = max(0, min(16, raw["padding"]))
        return step
    if kind == "box":
        if not allow_box:
            return None
        raw_steps = raw.get("steps")
        if not isinstance(raw_steps, list):
            return None
        sub_steps = [
            cs
            for s in raw_steps
            if (cs := _clean_step(s, allow_grid=allow_grid, allow_box=False)) is not None
            and cs.get("k") in _BOX_STEP_KINDS
        ]
        if not sub_steps:
            return None
        bstep: Step = {"k": "box", "steps": sub_steps}
        if raw.get("style") in BOX_STYLES and raw.get("style") != "solid":
            bstep["style"] = raw["style"]
        if isinstance(raw.get("margin"), int) and not isinstance(raw.get("margin"), bool):
            bstep["margin"] = max(0, min(96, raw["margin"]))
        if isinstance(raw.get("padding"), int) and not isinstance(raw.get("padding"), bool):
            bstep["padding"] = max(0, min(36, raw["padding"]))
        if raw.get("invert") is True:
            bstep["invert"] = True
        return bstep
    kinds = {"paper", "line", "cols", "rule", "feed", "cut", "beep", "drawer", "barcode", "bitmap"}
    return dict(raw) if kind in kinds else None


def clean(raw: Any) -> Script:
    """A script as it was kept, read back with nothing in it that `play` cannot take: pages that are lists
    of steps that are objects with a known `k`."""
    out: Script = []
    for page in raw if isinstance(raw, list) else ():
        steps = [cs for s in page if (cs := _clean_step(s)) is not None] if isinstance(page, list) else []
        if steps:
            out.append(steps)
    return out


def play_steps(steps: Sequence[Mapping[str, Any]], b: Builder) -> None:
    """Plays a sequence of script steps onto `b`."""
    from . import barcodes

    for step in steps:
        kind = step.get("k")
        if kind == "paper":
            cols = int(step.get("cols") or 48)
            if cols <= 32:
                b.dots = 384
                b.chars = 32
        elif kind == "line":
            b.line(
                str(step.get("text", "")),
                bold=bool(step.get("bold")),
                big=bool(step.get("big")),
                center=bool(step.get("center")),
                invert=bool(step.get("invert")),
                size=step.get("size") if isinstance(step.get("size"), str) else None,
                align=step.get("align") if isinstance(step.get("align"), str) else None,
            )
        elif kind == "cols":
            b.columns(
                str(step.get("left", "")),
                str(step.get("right", "")),
                bold=bool(step.get("bold")),
                big=bool(step.get("big")),
                invert=bool(step.get("invert")),
                hang=str(step.get("hang", "  ")),
                size=step.get("size") if isinstance(step.get("size"), str) else None,
            )
        elif kind == "rule":
            b.rule(style=str(step.get("style") or "dashed"))
        elif kind == "feed":
            b.feed(int(step.get("n", 1)))
        elif kind == "barcode":
            w = int(step.get("w") or 0)
            h = int(step.get("h") or 0)
            bits = str(step.get("bits") or "")
            sym = str(step.get("sym") or "qr")
            sz = str(step.get("size") or "medium")
            al = str(step.get("align") or "center")
            if w > 0 and h > 0 and bits:
                b.image(barcodes.barcode_image(w, h, bits, symbology=sym, size=sz, dots=b.dots, align=al))
            elif step.get("data"):
                b.barcode_2d(str(step.get("data")), symbology=sym, size=sz, align=al)
        elif kind == "bitmap":
            b.bitmap(
                int(step.get("w") or 0),
                int(step.get("h") or 0),
                str(step.get("bits") or ""),
                size=str(step.get("size") or "medium"),
                align=str(step.get("align") or "center"),
            )
        elif kind == "grid":
            raw_cells = step.get("cells")
            if isinstance(raw_cells, Sequence):
                b.grid(
                    [c for c in raw_cells if isinstance(c, Mapping)],
                    border=str(step.get("border") or "none"),
                    valign=str(step.get("valign") or "top"),
                    gap=int(step.get("gap") if isinstance(step.get("gap"), int) else 16),
                    padding=int(step.get("padding") if isinstance(step.get("padding"), int) else 6),
                )
        elif kind == "box":
            raw_steps = step.get("steps")
            if isinstance(raw_steps, Sequence):
                b.box(
                    [s for s in raw_steps if isinstance(s, Mapping)],
                    style=str(step.get("style") or "solid"),
                    margin=int(step.get("margin") if isinstance(step.get("margin"), int) else 12),
                    padding=int(step.get("padding") if isinstance(step.get("padding"), int) else 12),
                    invert=bool(step.get("invert")),
                )
        elif kind == "cut":
            b.cut()
        elif kind == "beep":
            b.beep(int(step.get("n", 1)))
        elif kind == "drawer":
            b.drawer_kick(int(step.get("pin", 0)))


def play(script: Sequence[Page], make: Callable[[], Builder]) -> bytes:
    """The print job for a script: each page played on a builder of its own (`make` gives one for the
    printer's language), one after the other, as the paper's own renderer made them."""
    out = []
    for page in script:
        b = make()
        play_steps(page, b)
        out.append(bytes(b))
    return b"".join(out)


def _headed(page: Page, added: Iterable[Step]) -> Page:
    """The page with `added` at its top: under the beeps or paper width it starts with, which make no mark on
    the paper, and under what a reprint already put there."""
    start = 0
    while start < len(page) and (page[start].get("k") in ("beep", "paper") or page[start].get("re")):
        start += 1
    return [*page[:start], *({**step, "re": True} for step in added), *page[start:]]


def original(script: Sequence[Page]) -> Script:
    """The script without what a reprint added to it: the paper as it was first made."""
    return [[step for step in page if not step.get("re")] for page in script]


def _down(whose: str) -> Step:
    return {
        "k": "line",
        "text": f"{whose} printer down, printed here".upper(),
        "bold": True,
        "center": True,
        "invert": True,
    }


def reprinted(script: Sequence[Page], first: str, *, whose: str = "") -> Script:
    """The same paper headed REPRINT, white on black, on every page of it, with `first` under it: when the
    paper it repeats came out ("first printed Thu Nov 26 18:42"). Whoever holds it must be able to tell it
    from the first one: a cook who makes a reprinted ticket makes the dish twice. With `whose`, it is the
    copy a fallback printer gets, which says under that whose printer is down."""
    heading: list[Step] = [{"k": "line", "text": REPRINT, "big": True, "bold": True, "center": True, "invert": True}]
    if first:
        heading.append({"k": "line", "text": first, "bold": True, "center": True})
    if whose:
        heading.append(_down(whose))
    return [_headed(page, heading) for page in original(script)]


def carried(script: Sequence[Page], whose: str) -> Script:
    """The paper as the fallback printer it went to printed it, saying on every page whose it is: for the
    screen, since the log keeps a paper as it was made for its own printer."""
    return [_headed(page, [_down(whose)]) for page in script]
