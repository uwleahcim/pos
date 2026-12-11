"""A small ESC/POS byte builder for Epson TM printers (and the base for other printer languages).

Plain ASCII goes as text, which every printer renders. Anything else (Chinese, accents, symbols) is drawn
with a font into a one-bit raster and sent as an image, so the ticket looks the same on every printer
model whatever code pages it ships with. Lines mix the two freely.

The ticket logic (wrapping, columns, drawing text) lives here; the bytes for each primitive are in the
`_cmd_*` methods.

Three things are here, each built on the one before, and this module knows of nothing built on them
(docs/module-map.md, "A builder knows of nothing built on it"):

- `Builder`, which a paper is written with, a call for each line, rule, row and box;
- `play_steps`, which makes those calls again from the steps a paper was written down as
  (`pos.printing.script`). It is here and not with the script because a builder plays steps itself: what
  is inside a row or a box comes to it as steps (`Builder.grid`, `Builder.box`);
- `DrawnBuilder`, which draws every line with the font and keeps the strips. A builder draws the inside of
  a row or a box with one, and a Star's whole paper is one (`pos.printing.star.StarBuilder`).
"""

from __future__ import annotations

import functools
import os
from collections.abc import Callable, Mapping, Sequence
from pathlib import Path
from typing import Any, TypedDict, Unpack

from PIL import Image, ImageDraw, ImageFont, ImageOps

from . import sizes

ESC = b"\x1b"
GS = b"\x1d"

GRID_BORDERS = ("none", "box", "grid", "top_bottom")
GRID_VALIGNS = ("top", "center", "bottom")
BOX_STYLES = ("solid", "dashed", "double", "stars", "none")
"""What a row's border, the place of what is in its cells, and a box's rim may be. A builder draws any other
word as the first of its list."""

FONT_CANDIDATES = (
    "/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc",
    "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
    "/usr/share/fonts/truetype/noto/NotoSansCJK-Regular.ttc",
    "/System/Library/Fonts/PingFang.ttc",
    "/Library/Fonts/Arial Unicode.ttf",
)


def find_font() -> str | None:
    """A font that covers Chinese: POS_CJK_FONT, else the first known path that exists."""
    env = os.environ.get("POS_CJK_FONT")
    if env and Path(env).exists():
        return env
    for path in FONT_CANDIDATES:
        if Path(path).exists():
            return path
    return None


def is_plain(text: str) -> bool:
    return all(32 <= ord(ch) < 127 for ch in text)


def _split(text: str, width: int) -> tuple[str, str]:
    """`text` cut at the last space that fits in `width` characters, else at `width`. The spaces a line starts
    with are not a place to cut: an indented word longer than the line would never get any shorter."""
    indent = len(text) - len(text.lstrip(" "))
    cut = text.rfind(" ", indent, width + 1)
    if cut <= indent:
        cut = max(width, indent + 1)
    return text[:cut].rstrip(), text[cut:].lstrip()


def wrapped(text: str, width: int) -> list[str]:
    """A plain line as the lines it prints on, none longer than `width` characters: cut at a space where it
    can be (`_split`), and what goes on below starts two spaces in. Worked out in a loop, so a note of
    thousands of words is as many lines and no deeper; and a line that starts with as many spaces as the
    paper is wide, or more, loses them: there is no room left for a word behind them, and it would
    otherwise never get any shorter. Spaces that run past the edge at the end of a line are no line of
    their own."""
    width = max(1, width)
    lines: list[str] = []
    while len(text) > width:
        if len(text) - len(text.lstrip(" ")) >= width:
            text = text.lstrip(" ")
            continue
        head, tail = _split(text, width)
        lines.append(head)
        if not tail:
            return lines  # nothing but spaces was left: no empty line below
        text = "  " + tail
    lines.append(text)
    return lines


def _fits(text: str, wide: Callable[[str], int], room: int) -> int:
    """How many characters of `text`, from its start, fit in `room` dots. Found by measuring pieces no more
    than twice as long as what fits, so a line of thousands of characters costs what one line of it does:
    measured whole and then a character shorter each time, a thousand Chinese characters took the hub the
    better part of a minute."""
    low, high = 0, min(len(text), 16)
    while wide(text[:high]) <= room:
        if high == len(text):
            return high
        low, high = high, min(len(text), high * 2)
    while high - low > 1:  # text[:low] fits and text[:high] does not
        middle = (low + high) // 2
        if wide(text[:middle]) <= room:
            low = middle
        else:
            high = middle
    return low


def fit(text: str, wide: Callable[[str], int], room: int) -> tuple[str, str]:
    """`text` cut where it stops fitting in `room` dots as `wide` measures it, and what is left over: whole
    words when it can, and always at least one character of them, so printing the rest on the next line
    ends: a single character too wide for its room is cut off as itself (it is drawn all the same), never as
    nothing with the character left over."""
    most = _fits(text, wide, room)
    if most == len(text):
        return text, ""
    body = text.lstrip(" ")
    indent = text[: len(text) - len(body)]
    words = body.split(" ")
    # as many whole words as fit, one at the least, and never all of them: something goes on below
    keep, length = 1, len(indent) + len(words[0])
    while keep < len(words) - 1 and length + 1 + len(words[keep]) <= most:
        length += 1 + len(words[keep])
        keep += 1
    head, tail = indent + " ".join(words[:keep]), " ".join(words[keep:])
    if len(head) > most:  # one word longer than the line (or Chinese, which has no spaces): cut it
        top, least = len(head) - 1, len(indent) + 1
        cut = least if top <= least else min(top, max(most, least))
        head, tail = head[:cut], f"{head[cut:]} {tail}".strip()
    return head, tail


@functools.lru_cache(maxsize=32)
def font_at(path: str | None, size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    """The font a paper is drawn with, at one size. Read from its file once for the hub's life: every line
    of a Star's ticket and every Chinese line of anybody's is drawn, and each used to open the file again."""
    if path:
        try:
            return ImageFont.truetype(path, size)
        except OSError:
            pass
    return ImageFont.load_default(size=size)


def _text_box(
    draw: ImageDraw.ImageDraw, text: str, font: ImageFont.FreeTypeFont | ImageFont.ImageFont, stroke: int
) -> tuple[int, int, int, int]:
    """Where a text drawn at the corner would stand, in whole dots: left, top, right, bottom. Pillow says the
    four may be fractions, which they are only for a text put down at a fraction of a dot, and none is."""
    left, top, right, bottom = draw.textbbox((0, 0), text, font=font, stroke_width=stroke)
    return int(left), int(top), int(right), int(bottom)


def _row_that_fits(room: int, flexes: Sequence[int], gap: int, *, least_gap: int = 0) -> tuple[int, list[int]]:
    """The gap and the columns of a row that asks for more than its `room` in dots: `Builder.grid` gives every
    column 24 dots at the least and keeps the gap it was asked for, which inside a box on narrow paper, or
    with narrow columns beside very wide ones, comes to more than the row has. A column past the edge was
    not on the paper, and one in white on black there could not be drawn at all, so the paper did not print
    (the audit of 2026-12-10, fourth pass).

    The gap gives way first, down to `least_gap` (the rule between the columns of a row with a grid drawn
    in), then the 24 dots. What is left is shared by `flexes` as before, and where the least of a narrow
    column is more than its share, the widest columns pay for it. The columns and the gaps together come to
    `room`, wherever `room` is a dot for each column and its gaps at the least."""
    n = len(flexes)
    gaps = n - 1
    gap = max(least_gap, min(gap, (room - n * 24) // gaps)) if gaps else 0
    avail = max(n, room - gap * gaps)
    least = max(1, min(24, avail // n))
    total = sum(flexes) or 1
    widths = [max(least, (avail * fl) // total) for fl in flexes]
    widths[-1] = max(least, avail - sum(widths[:-1]))
    for _ in range(sum(widths) - avail):  # a dot at a time, so that columns of one weight stay one width
        if max(widths) > least:
            widths[widths.index(max(widths))] -= 1
    return gap, widths


class MadeWith(TypedDict, total=False):
    """What a builder is made with, for a builder that hands all of it on to `Builder` and says none of it
    again (`DrawnBuilder`, `pos.printing.star.StarBuilder`)."""

    dots: int
    font: str | None
    chars_per_line: int | None


class Builder:
    """Collects ESC/POS commands; `bytes(builder)` is the job."""

    inside: bool = False
    """Whether this builder draws what is inside a row or a box of a layout, and not a paper. A field that
    sets itself off from what is above it (a rule over it, a line fed before it) does not do so there, and
    `chars` is then how many letters the cell or the box holds (`pos.printing.layouts.render`)."""

    def __init__(self, *, dots: int = 576, font: str | None = None, chars_per_line: int | None = None) -> None:
        self.dots = dots  # 576 for 80 mm paper, 384 for 58 mm
        self.chars = chars_per_line or (48 if dots >= 576 else 32)
        self._font_path = font or find_font()
        self._parts: list[bytes] = [self._cmd_init()]

    def __bytes__(self) -> bytes:
        return b"".join(self._parts)

    def _cols_for(self, eff_size: str) -> int:
        """How many letters of a size fit a line: half as many of a wide one."""
        return sizes.of(eff_size).cols(self.chars)

    @staticmethod
    def _resolve_style(
        *, big: bool = False, center: bool = False, size: str | None = None, align: str | None = None
    ) -> tuple[str, str]:
        eff_size = sizes.of(size, big=big).word
        eff_align = align if align in ("left", "center", "right") else ("center" if center else "left")
        return eff_size, eff_align

    # Text ------------------------------------------------------------------------------------------------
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
        """One line. Plain ASCII as text; anything else, or a size the printer has no letters of its own for
        (`medium` and the other steps between), as an image strip. `invert` prints white on a black bar across
        the paper (a void)."""
        eff_size, eff_align = self._resolve_style(big=big, center=center, size=size, align=align)
        if text and (not is_plain(text) or sizes.of(eff_size).drawn):
            return self.image_line(
                text, bold=bold, big=eff_size == "large", center=eff_align == "center", invert=invert,
                size=eff_size, align=eff_align,
            )
        width = self._cols_for(eff_size)
        # long plain lines are wrapped here, so a double-width line never splits a word
        for part in wrapped(text, width):
            if invert:
                if eff_align == "center":
                    part = part.center(width)
                elif eff_align == "right":
                    part = part.rjust(width)
                else:
                    part = part.ljust(width)
            self._parts.append(
                self._cmd_text(
                    part, bold=bold, big=eff_size == "large", center=eff_align == "center", invert=invert,
                    size=eff_size, align=eff_align,
                )
            )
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
        """`left` at the left edge and `right` flush to the right edge, on one line. A `left` too long to
        stand beside `right` goes on over the next lines, each starting with `hang`; `right` stays on the
        first (a long dish on a bill keeps its price in the column)."""
        eff_size, _ = self._resolve_style(big=big, size=size)
        if not (is_plain(left) and is_plain(right)) or sizes.of(eff_size).drawn:
            return self.image_columns(
                left, right, bold=bold, big=eff_size == "large", invert=invert, hang=hang, size=eff_size
            )
        width = self._cols_for(eff_size)
        room = width - len(right) - 1
        tail = ""
        if len(left) > room > 0:
            left, tail = _split(left, room)
        self.line(
            f"{left}{' ' * max(1, width - len(right) - len(left))}{right}",
            bold=bold,
            big=eff_size == "large",
            invert=invert,
            size=size,
        )
        return self.line(hang + tail, bold=bold, big=eff_size == "large", invert=invert, size=size) if tail else self

    def rule(self, *, style: str = "dashed") -> Builder:
        if style == "double":
            return self.line("=" * self.chars)
        if style == "stars":
            return self.line(("* " * (self.chars // 2)).rstrip())
        if style == "solid":
            strip = Image.new("1", (self.dots, 8), 1)
            ImageDraw.Draw(strip).line((0, 4, self.dots, 4), fill=0, width=2)
            return self.image(strip)
        return self.line("-" * self.chars)

    def feed(self, lines: int = 1) -> Builder:
        self._parts.append(self._cmd_feed(max(0, min(lines, 255))))
        return self

    # Images & Barcodes -----------------------------------------------------------------------------------
    def barcode_2d(
        self, data: str, *, symbology: str = "qr", size: str = "medium", align: str = "center"
    ) -> Builder:
        from . import barcodes

        code = barcodes.encode_2d(symbology, data)
        if code is None:  # more than the kind holds: no code, and not one of the start of it
            return self
        img = barcodes.barcode_image(*code, symbology=symbology, size=size, dots=self.dots, align=align)
        return self.image(img)

    def bitmap(
        self, width: int, height: int, bits_b64: str, *, size: str = "medium", align: str = "center"
    ) -> Builder:
        from . import barcodes

        if width <= 0 or height <= 0 or not bits_b64:
            return self
        img = barcodes.unpack_to_pil(width, height, bits_b64)
        fractions = {"small": 0.35, "medium": 0.55, "large": 0.80, "full": 1.0}
        wanted = min(self.dots, width * 4, int(self.dots * fractions.get(size, 0.55)))
        return self.image(barcodes.place_on_paper(img, dots=self.dots, target_width=wanted, align=align))

    def image_line(
        self,
        text: str,
        *,
        bold: bool = False,
        big: bool = False,
        center: bool = False,
        invert: bool = False,
        size: str | None = None,
        align: str | None = None,
    ) -> Builder:
        """A line drawn with the font. One too wide for the paper goes on below instead of being cut off at
        the edge. A wide one is drawn on half the paper's width and stretched to all of it; a tall one is
        stretched downwards."""
        eff_size, eff_align = self._resolve_style(big=big, center=center, size=size, align=align)
        asked = sizes.of(eff_size)
        across = self._across(asked)
        font = self._load_font(asked.px)
        probe = ImageDraw.Draw(Image.new("1", (1, 1), 1))

        def wide(part: str) -> int:
            box = _text_box(probe, part, font, 1 if bold else 0)
            return box[2] - box[0]

        room = across - 4
        while True:
            body = text.lstrip(" ")
            indent = len(text) - len(body)
            if body and indent and wide(text[: indent + 1]) > room:
                # No room for one character behind the spaces the line begins with: more of them than the
                # paper is wide, or paper too narrow for the two a line goes on with. They go, as in
                # `wrapped`: the character would be drawn past the edge, behind an empty strip.
                text = body
            head, tail = fit(text, wide, room)
            box = _text_box(probe, head, font, 1 if bold else 0)
            width = min(across, box[2] - box[0] + 4)
            height = box[3] - box[1] + 6
            paper, ink = (0, 1) if invert else (1, 0)
            img = Image.new("1", (across, height), paper)
            if eff_align == "center":
                x = (across - width) // 2
            elif eff_align == "right":
                x = max(0, across - width)
            else:
                x = 0
            stroke = 1 if bold else 0
            ImageDraw.Draw(img).text((x + 2 - box[0], 3 - box[1]), head, font=font, fill=ink, stroke_width=stroke)
            self.image(self._stretched(img, asked))
            if not tail:
                return self
            text = "  " + tail

    def image_columns(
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
        """`columns` drawn with the font: what a line with Chinese in it needs to keep `right` at the edge,
        and what a printer that draws every line (a Star) prints for all of them."""
        eff_size, _ = self._resolve_style(big=big, size=size)
        asked = sizes.of(eff_size)
        across = self._across(asked)
        px = asked.px
        stroke = 1 if bold else 0
        font = self._load_font(px)
        if self.dots < 384:
            probe = ImageDraw.Draw(Image.new("1", (1, 1), 1))
            for cand in (48, 36, 26, 20):
                if cand < px:
                    rbox = _text_box(probe, right, font, stroke)
                    if rbox[2] - rbox[0] > across - px - 6:
                        px = cand
                        font = self._load_font(px)
        strip_h = px + 10 if px >= 48 else (px + 8 if px >= 36 else px + 6)
        paper, ink = (0, 1) if invert else (1, 0)
        strip = Image.new("1", (across, strip_h), paper)
        draw = ImageDraw.Draw(strip)

        def wide(text: str) -> int:
            box = _text_box(draw, text, font, stroke)
            return box[2] - box[0]

        right_w = wide(right)
        room = (
            max(across - right_w - 6, min(px, max(8, across // 3)))
            if self.dots < 384
            else max(across - right_w - 4 - px // 2, px)
        )
        left, tail = fit(left, wide, room)
        draw.text((2, 3), left, font=font, fill=ink, stroke_width=stroke)
        draw.text((max(2, across - right_w - 2), 3), right, font=font, fill=ink, stroke_width=stroke)
        self.image(self._stretched(strip, asked))
        return self.line(hang + tail, bold=bold, big=eff_size == "large", invert=invert, size=size) if tail else self

    def grid(
        self,
        cells: Sequence[Mapping[str, Any]],
        *,
        border: str = "none",
        valign: str = "top",
        gap: int = 16,
        padding: int = 6,
    ) -> Builder:
        """A 2D multi-column row composited into a crisp 1-bit strip across `self.dots`."""
        if not cells:
            return self
        eff_border = border if border in GRID_BORDERS else "none"
        eff_valign = valign if valign in GRID_VALIGNS else "top"
        eff_gap = max(0, min(32, int(gap)))
        eff_pad = max(0, min(16, int(padding)))
        bw = 2
        n = len(cells)
        flexes = [max(1, min(12, int(c.get("flex") or 1))) for c in cells]
        total_flex = sum(flexes) or 1

        framed = eff_border in ("box", "grid")
        rim = 2 * bw if framed else 0
        div_w = bw if eff_border == "grid" else eff_gap
        avail = max(n * 24, self.dots - rim - div_w * (n - 1))

        box_ws: list[int] = []
        used = 0
        for i, fl in enumerate(flexes):
            w = avail - used if i == n - 1 else max(24, (avail * fl) // total_flex)
            box_ws.append(max(24, w))
            used += box_ws[-1]
        if rim + used + div_w * (n - 1) > self.dots:
            div_w, box_ws = _row_that_fits(self.dots - rim, flexes, div_w, least_gap=bw if eff_border == "grid" else 0)

        rendered: list[tuple[Image.Image | None, int, int, int, bool]] = []
        max_cell_h = 0
        for c, box_w in zip(cells, box_ws, strict=True):
            inv = bool(c.get("invert"))
            pad_x = max(6, eff_pad) if (framed or inv) else 0
            pad_y = max(6, eff_pad) if (framed or inv) else 0
            inner_w = max(16, box_w - 2 * pad_x)
            if pad_x + inner_w > box_w:  # what the column holds would leave it: the padding gives way
                inner_w = max(1, min(16, box_w))
                pad_x = (box_w - inner_w) // 2
            cb = DrawnBuilder(dots=inner_w, font=self._font_path, chars_per_line=max(6, inner_w // 12))
            play_steps(c.get("steps") or (), cb)
            if cb._strips:
                ch = sum(s.height for s in cb._strips)
                cimg = Image.new("1", (inner_w, ch), 1)
                cy = 0
                for s in cb._strips:
                    cimg.paste(s, (0, cy))
                    cy += s.height
            else:
                ch = 0
                cimg = None
            total_cell_h = ch + 2 * pad_y if (ch > 0 or inv or framed) else 0
            max_cell_h = max(max_cell_h, total_cell_h)
            rendered.append((cimg, ch, pad_x, pad_y, inv))

        if max_cell_h <= 0:
            return self

        top_b = bw if eff_border in ("box", "grid", "top_bottom") else 0
        bot_b = top_b
        margin_y = 2 if (eff_border != "none" or any(r[4] for r in rendered)) else 0
        total_h = margin_y * 2 + top_b + max_cell_h + bot_b
        canvas = Image.new("1", (self.dots, total_h), 1)
        draw = ImageDraw.Draw(canvas)

        x = bw if framed else 0
        y0 = margin_y + top_b
        div_xs: list[int] = []
        for i, (box_w, (cimg, ch, pad_x, pad_y, inv)) in enumerate(zip(box_ws, rendered, strict=True)):
            avail_h = max(0, max_cell_h - 2 * pad_y)
            if eff_valign == "center":
                cy = y0 + pad_y + max(0, (avail_h - ch) // 2)
            elif eff_valign == "bottom":
                cy = y0 + pad_y + max(0, avail_h - ch)
            else:
                cy = y0 + pad_y
            if inv and x < self.dots:
                draw.rectangle((x, y0, min(self.dots - 1, x + box_w - 1), y0 + max_cell_h - 1), fill=0)
                if cimg is not None:
                    inv_img = ImageOps.invert(cimg.convert("L")).convert("1", dither=Image.Dither.NONE)
                    canvas.paste(inv_img, (x + pad_x, cy))
            elif cimg is not None:
                canvas.paste(cimg, (x + pad_x, cy))
            x += box_w
            if i < n - 1:
                div_xs.append(x)
                x += div_w

        if top_b:
            draw.rectangle((0, margin_y, self.dots - 1, margin_y + bw - 1), fill=0)
            draw.rectangle((0, total_h - margin_y - bw, self.dots - 1, total_h - margin_y - 1), fill=0)
        if framed:
            draw.rectangle((0, margin_y, bw - 1, total_h - margin_y - 1), fill=0)
            draw.rectangle((self.dots - bw, margin_y, self.dots - 1, total_h - margin_y - 1), fill=0)
        if eff_border == "grid":
            for dx in div_xs:
                if dx < self.dots:
                    draw.rectangle((dx, margin_y, min(self.dots - 1, dx + bw - 1), total_h - margin_y - 1), fill=0)

        return self.image(canvas)

    def box(
        self,
        steps: Sequence[Mapping[str, Any]],
        *,
        style: str = "solid",
        margin: int = 12,
        padding: int = 12,
        invert: bool = False,
    ) -> Builder:
        """A bounding box around child `steps`, with configurable outer `margin` (shrinking printable width),
        inner `padding`, `invert`, and divider-matching `style` (`solid`, `dashed`, `double`, `stars`, `none`)."""
        if not steps:
            return self
        eff_style = style if style in BOX_STYLES else "solid"
        bw = {"none": 0, "solid": 2, "dashed": 2, "double": 6, "stars": 10}[eff_style]
        inv_rim = 3 if (invert and eff_style != "none") else 0

        req_margin = max(0, min(96, int(margin)))
        req_pad = max(4 if invert else 0, min(36, int(padding)))
        min_inner = min(64, max(24, self.dots - 2 * (bw + inv_rim) - 8))
        eff_margin = min(req_margin, max(0, (self.dots - min_inner - 2 * (bw + inv_rim)) // 2))
        box_w = max(24, self.dots - 2 * eff_margin)
        eff_pad = min(req_pad, max(0, (box_w - min_inner - 2 * (bw + inv_rim)) // 2))
        inner_w = max(24, box_w - 2 * (bw + inv_rim + eff_pad))

        cb = DrawnBuilder(dots=inner_w, font=self._font_path, chars_per_line=max(6, inner_w // 12))
        play_steps(steps, cb)
        if not cb._strips:
            return self

        ch = sum(s.height for s in cb._strips)
        cimg = Image.new("1", (inner_w, ch), 1)
        cy_off = 0
        for s in cb._strips:
            cimg.paste(s, (0, cy_off))
            cy_off += s.height

        pad_y = max(4 if invert else 0, (eff_pad * 2) // 3)
        margin_y = max(2, eff_margin // 4) if (eff_margin > 0 or eff_style != "none" or invert) else 0
        box_h = 2 * (bw + inv_rim + pad_y) + ch
        total_h = 2 * margin_y + box_h

        canvas = Image.new("1", (self.dots, total_h), 1)
        draw = ImageDraw.Draw(canvas)

        x0 = eff_margin
        x1 = min(self.dots - 1, eff_margin + box_w - 1)
        y0 = margin_y
        y1 = margin_y + box_h - 1
        cx = x0 + bw + inv_rim + eff_pad
        cy = y0 + bw + inv_rim + pad_y

        if invert:
            ix0, iy0 = x0 + bw + inv_rim, y0 + bw + inv_rim
            ix1, iy1 = max(ix0, x1 - bw - inv_rim), max(iy0, y1 - bw - inv_rim)
            draw.rectangle((ix0, iy0, ix1, iy1), fill=0)
            inv_img = ImageOps.invert(cimg.convert("L")).convert("1", dither=Image.Dither.NONE)
            canvas.paste(inv_img, (cx, cy))
        else:
            canvas.paste(cimg, (cx, cy))

        def draw_solid_rect(rx0: int, ry0: int, rx1: int, ry1: int) -> None:
            if rx1 <= rx0 or ry1 <= ry0:
                return
            draw.rectangle((rx0, ry0, rx1, min(ry1, ry0 + 1)), fill=0)
            draw.rectangle((rx0, max(ry0, ry1 - 1), rx1, ry1), fill=0)
            draw.rectangle((rx0, ry0, min(rx1, rx0 + 1), ry1), fill=0)
            draw.rectangle((max(rx0, rx1 - 1), ry0, rx1, ry1), fill=0)

        if eff_style == "solid":
            draw_solid_rect(x0, y0, x1, y1)
        elif eff_style == "double":
            draw_solid_rect(x0, y0, x1, y1)
            if x1 - x0 >= 10 and y1 - y0 >= 10:
                draw_solid_rect(x0 + 4, y0 + 4, x1 - 4, y1 - 4)
        elif eff_style == "dashed":
            cap = min(5, max(2, (x1 - x0) // 6), max(2, (y1 - y0) // 6))
            for cx_a, cx_b in ((x0, x0 + cap), (x1 - cap, x1)):
                draw.rectangle((cx_a, y0, cx_b, min(y1, y0 + 1)), fill=0)
                draw.rectangle((cx_a, max(y0, y1 - 1), cx_b, y1), fill=0)
            for cy_a, cy_b in ((y0, y0 + cap), (y1 - cap, y1)):
                draw.rectangle((x0, cy_a, min(x1, x0 + 1), cy_b), fill=0)
                draw.rectangle((max(x0, x1 - 1), cy_a, x1, cy_b), fill=0)
            dx = x0 + cap + 5
            while dx < x1 - cap - 2:
                seg_end = min(x1 - cap, dx + 9)
                draw.rectangle((dx, y0, seg_end, min(y1, y0 + 1)), fill=0)
                draw.rectangle((dx, max(y0, y1 - 1), seg_end, y1), fill=0)
                dx += 16
            dy = y0 + cap + 5
            while dy < y1 - cap - 2:
                seg_end = min(y1 - cap, dy + 9)
                draw.rectangle((x0, dy, min(x1, x0 + 1), seg_end), fill=0)
                draw.rectangle((max(x0, x1 - 1), dy, x1, seg_end), fill=0)
                dy += 16
        elif eff_style == "stars":
            star_pts = (
                (0, -3), (0, -2), (0, -1), (0, 0), (0, 1), (0, 2), (0, 3),
                (-3, 0), (-2, 0), (-1, 0), (1, 0), (2, 0), (3, 0),
                (-2, -2), (-1, -1), (1, 1), (2, 2),
                (-2, 2), (-1, 1), (1, -1), (2, -2),
            )

            def stamp_star(sx: int, sy: int) -> None:
                for ox, oy in star_pts:
                    px, py = sx + ox, sy + oy
                    if 0 <= px < self.dots and 0 <= py < total_h:
                        canvas.putpixel((px, py), 0)

            sx0, sx1 = x0 + 4, max(x0 + 4, x1 - 4)
            sy0, sy1 = y0 + 4, max(y0 + 4, y1 - 4)
            nx = max(1, round((sx1 - sx0) / 14))
            for i in range(nx + 1):
                sx = sx0 + ((sx1 - sx0) * i) // nx
                stamp_star(sx, sy0)
                if sy1 > sy0:
                    stamp_star(sx, sy1)
            ny = max(1, round((sy1 - sy0) / 14))
            for j in range(1, ny):
                sy = sy0 + ((sy1 - sy0) * j) // ny
                stamp_star(sx0, sy)
                if sx1 > sx0:
                    stamp_star(sx1, sy)

        return self.image(canvas)

    def image(self, img: Image.Image) -> Builder:
        """One bit per dot, 1 = black, rows padded to whole bytes, width capped at the paper."""
        if img.mode != "1":
            img = img.convert("1")
        if img.width > self.dots:
            img = img.crop((0, 0, self.dots, img.height))
        row_bytes = (img.width + 7) // 8
        padded = Image.new("1", (row_bytes * 8, img.height), 1)
        padded.paste(img, (0, 0))
        data = bytes(255 - b for b in padded.tobytes())  # PIL: 1 = white; printer: 1 = black
        self._parts.append(self._cmd_raster(row_bytes, img.height, data))
        return self

    def _load_font(self, size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
        return font_at(self._font_path, size)

    def _across(self, asked: sizes.TextSize) -> int:
        """How many dots wide a line of this size is drawn: half the paper for a wide one, which is then
        stretched to all of it."""
        return max(1, self.dots // sizes.WIDE_DRAWN) if asked.wide else self.dots

    @staticmethod
    def _stretched(strip: Image.Image, asked: sizes.TextSize) -> Image.Image:
        """A drawn strip made tall, wide or both, dot for dot (no grey: the paper is black or white)."""
        if asked.plain:
            return strip
        width = strip.width * sizes.WIDE_DRAWN if asked.wide else strip.width
        height = max(1, round(strip.height * sizes.TALL_DRAWN)) if asked.tall else strip.height
        return strip.resize((width, height), Image.Resampling.NEAREST)

    # Hardware -------------------------------------------------------------------------------------------
    def cut(self, *, feed: int = 4) -> Builder:
        self._parts.append(self._cmd_cut(feed))
        return self

    def drawer_kick(self, pin: int = 0) -> Builder:
        """Pulse the cash drawer solenoid (pin 0 = drawer 1, pin 1 = drawer 2)."""
        self._parts.append(self._cmd_drawer(pin))
        return self

    def beep(self, times: int = 2) -> Builder:
        self._parts.append(self._cmd_beep(times))
        return self

    # The bytes of each primitive: ESC/POS here, overridden per printer language ---------------------------
    def _cmd_init(self) -> bytes:
        return ESC + b"@"

    def _cmd_text(
        self,
        text: str,
        *,
        bold: bool,
        big: bool,
        center: bool,
        invert: bool = False,
        size: str | None = None,
        align: str | None = None,
    ) -> bytes:
        eff_size, eff_align = self._resolve_style(big=big, center=center, size=size, align=align)
        align_byte = b"\x02" if eff_align == "right" else (b"\x01" if eff_align == "center" else b"\x00")
        # The printer's own letters, from one to eight times as wide and as high: tall and wide double one way.
        font_b, times = sizes.of(eff_size).epson()
        size_byte = bytes([times])
        return (
            (GS + b"B\x01" if invert else b"")  # white on black
            + (ESC + b"M\x01" if font_b else b"")
            + ESC
            + b"a"
            + align_byte
            + ESC
            + b"E"
            + (b"\x01" if bold else b"\x00")
            + GS
            + b"!"
            + size_byte
            + text.encode("ascii")
            + b"\n"
            + GS
            + b"!\x00"
            + (ESC + b"M\x00" if font_b else b"")
            + ESC
            + b"E\x00"
            + ESC
            + b"a\x00"
            + (GS + b"B\x00" if invert else b"")
        )

    def _cmd_feed(self, lines: int) -> bytes:
        return ESC + b"d" + bytes([lines])

    def _cmd_raster(self, row_bytes: int, height: int, data: bytes) -> bytes:
        """GS v 0: the whole image in one command."""
        return GS + b"v0\x00" + bytes([row_bytes & 0xFF, row_bytes >> 8, height & 0xFF, height >> 8]) + data

    def _cmd_cut(self, feed: int) -> bytes:
        return GS + b"V\x42" + bytes([feed])  # partial cut after feeding

    def _cmd_drawer(self, pin: int) -> bytes:
        return ESC + b"p" + bytes([pin, 25, 250])  # ESC p

    def _cmd_beep(self, times: int) -> bytes:
        return ESC + b"B" + bytes([times, 5])  # TM-m30 and most Epsons; ignored elsewhere


def _whole(said: Any, otherwise: int) -> int:
    """A step's whole number of dots, or `otherwise` where the step holds anything else there."""
    return int(said) if isinstance(said, int) else otherwise


def play_steps(steps: Sequence[Mapping[str, Any]], b: Builder) -> None:
    """Plays a sequence of script steps onto `b`: each step as the call that wrote it down
    (`pos.printing.script`, which says what a step is). A step of a kind nobody knows is passed over."""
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
                    gap=_whole(step.get("gap"), 16),
                    padding=_whole(step.get("padding"), 6),
                )
        elif kind == "box":
            raw_steps = step.get("steps")
            if isinstance(raw_steps, Sequence):
                b.box(
                    [s for s in raw_steps if isinstance(s, Mapping)],
                    style=str(step.get("style") or "solid"),
                    margin=_whole(step.get("margin"), 12),
                    padding=_whole(step.get("padding"), 12),
                    invert=bool(step.get("invert")),
                )
        elif kind == "cut":
            b.cut()
        elif kind == "beep":
            b.beep(int(step.get("n", 1)))
        elif kind == "drawer":
            b.drawer_kick(int(step.get("pin", 0)))


class DrawnBuilder(Builder):
    """The builder that draws: every line, plain or Chinese, is drawn with the font and kept as a strip of
    dots as wide as the paper (`_strips`, one under the other). Any builder draws what is inside a row or a
    box with one (`Builder.grid`, `Builder.box`), and a Star's whole paper is one
    (`pos.printing.star.StarBuilder`). It speaks no printer's language: `bytes` of it is not a job."""

    def __init__(self, **kwargs: Unpack[MadeWith]) -> None:
        super().__init__(**kwargs)
        self._strips: list[Image.Image] = []

    # Everything printable becomes a strip ------------------------------------------------------------------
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
        if not text:
            return self.feed(1)
        eff_size, eff_align = self._resolve_style(big=big, center=center, size=size, align=align)
        # a plain line is cut where an Epson would cut it, then every piece is drawn
        width = self._cols_for(eff_size)
        for part in wrapped(text, width) if is_plain(text) else (text,):
            self.image_line(
                part,
                bold=bold,
                big=eff_size == "large",
                center=eff_align == "center",
                invert=invert,
                size=eff_size,
                align=eff_align,
            )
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
        """Left text at the left edge, right text flush right, drawn on one strip; a left too long for the
        line goes on below it."""
        return self.image_columns(left, right, bold=bold, big=big, invert=invert, hang=hang, size=size)

    def rule(self, *, style: str = "dashed") -> Builder:
        if style == "double":
            strip = Image.new("1", (self.dots, 10), 1)
            draw = ImageDraw.Draw(strip)
            draw.line((0, 3, self.dots, 3), fill=0, width=1)
            draw.line((0, 7, self.dots, 7), fill=0, width=1)
            return self.image(strip)
        if style == "stars":
            return self.line(("* " * (self.chars // 2)).rstrip())
        strip = Image.new("1", (self.dots, 8), 1)
        ImageDraw.Draw(strip).line((0, 4, self.dots, 4), fill=0, width=3 if style == "solid" else 2)
        return self.image(strip)

    def feed(self, lines: int = 1) -> Builder:
        if lines > 0:
            self._strips.append(Image.new("1", (self.dots, 30 * lines), 1))
        return self

    def image(self, img: Image.Image) -> Builder:
        if img.mode != "1":
            img = img.convert("1")
        if img.width != self.dots:
            fitted = Image.new("1", (self.dots, img.height), 1)
            fitted.paste(img.crop((0, 0, min(img.width, self.dots), img.height)), (0, 0))
            img = fitted
        self._strips.append(img)
        return self

    # No paper of its own: a printer's language says what these are (`StarBuilder`) -------------------------
    def cut(self, *, feed: int = 4) -> Builder:
        return self

    def drawer_kick(self, pin: int = 0) -> Builder:
        return self

    def beep(self, times: int = 2) -> Builder:
        return self
