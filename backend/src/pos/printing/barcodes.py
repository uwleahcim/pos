"""2D barcodes (QR Code, Data Matrix, PDF417) and 1-bit monochrome logos for thermal paper.

Every barcode and logo is turned into a compact 1-bit raster (`1` = black ink, MSB first, rows padded to whole
bytes in base64). From that one representation:

- `Builder` and `StarBuilder` print the exact dots on ESC/POS and StarPRNT printers without relying on optional
  firmware barcode modules that cheap clones leave out;
- `ScriptBuilder` keeps the packed grid in the print log (a hundred bytes for a barcode, a couple of kilobytes
  for a logo), so `PaperView` draws it on the screen and a reprint plays it back on any printer.
"""

from __future__ import annotations

import base64
import io
import itertools
from collections.abc import Callable, Sequence

from PIL import Image, ImageOps

SYMBOLOGIES = ("qr", "pdf417", "datamatrix")
LOGO_MAX_INPUT_BYTES = 2_000_000
LOGO_MAX_PIXELS = 4_000_000
LOGO_MAX_WIDTH = 384
LOGO_MAX_HEIGHT = 240


# 1-bit grid packing and paper placement --------------------------------------------------------------------


def pack_matrix(grid: Sequence[Sequence[bool]]) -> tuple[int, int, str]:
    """Packs a boolean grid (`True` = black dot) into `(width, height, base64)` padded to whole row bytes."""
    height = len(grid)
    width = len(grid[0]) if height else 0
    if width == 0 or height == 0:
        return 0, 0, ""
    row_bytes = (width + 7) // 8
    out = bytearray(row_bytes * height)
    for y, row in enumerate(grid):
        base = y * row_bytes
        for x, ink in enumerate(row):
            if ink:
                out[base + (x >> 3)] |= 0x80 >> (x & 7)
    return width, height, base64.b64encode(bytes(out)).decode("ascii")


def pack_pil(img: Image.Image) -> tuple[int, int, str]:
    """Packs a 1-bit PIL image (`0` = black ink, `1`/`255` = white paper) into `(width, height, base64)`."""
    mono = img.convert("1") if img.mode != "1" else img
    width, height = mono.size
    if width == 0 or height == 0:
        return 0, 0, ""
    # PIL "1" mode tobytes() already packs MSB-first row-padded bytes, with 1 = white and 0 = black.
    raw = mono.tobytes()
    row_bytes = (width + 7) // 8
    tail_mask = (0xFF << (8 - (width % 8))) & 0xFF if width % 8 else 0xFF
    ink = bytearray(len(raw))
    for i, byte in enumerate(raw):
        inv = 255 - byte
        if (i + 1) % row_bytes == 0:
            inv &= tail_mask
        ink[i] = inv
    return width, height, base64.b64encode(bytes(ink)).decode("ascii")


def unpack_to_pil(width: int, height: int, bits_b64: str) -> Image.Image:
    """Rebuilds a 1-bit PIL image (`0` = black, `1` = white) from `(width, height, base64)`."""
    if width <= 0 or height <= 0 or not bits_b64:
        return Image.new("1", (1, 1), 1)
    row_bytes = (width + 7) // 8
    expected = row_bytes * height
    raw = base64.b64decode(bits_b64)
    if len(raw) < expected:
        raw = raw + b"\x00" * (expected - len(raw))
    pil_bytes = bytes(255 - b for b in raw[:expected])
    padded = Image.frombytes("1", (row_bytes * 8, height), pil_bytes)
    return padded.crop((0, 0, width, height)) if width != row_bytes * 8 else padded


def place_on_paper(
    img: Image.Image,
    *,
    dots: int = 576,
    target_width: int | None = None,
    align: str = "center",
    pad_y: int = 6,
) -> Image.Image:
    """Scales `img` cleanly to `target_width` (capped at `dots`) and places it on a `dots`-wide strip."""
    mono = img.convert("1") if img.mode != "1" else img
    w, h = mono.size
    if target_width is not None and w > 0 and target_width != w:
        target_w = max(1, min(dots, target_width))
        target_h = max(1, round(h * target_w / w))
        mono = mono.resize((target_w, target_h), Image.Resampling.NEAREST)
        w, h = mono.size
    if w > dots:
        target_h = max(1, round(h * dots / w))
        mono = mono.resize((dots, target_h), Image.Resampling.NEAREST)
        w, h = mono.size
    canvas = Image.new("1", (dots, h + pad_y * 2), 1)
    if align == "right":
        x = max(0, dots - w - 4)
    elif align == "left":
        x = min(4, max(0, dots - w))
    else:
        x = max(0, (dots - w) // 2)
    canvas.paste(mono, (x, pad_y))
    return canvas


def encode_logo(
    raw_bytes: bytes,
    *,
    max_width: int = LOGO_MAX_WIDTH,
    max_height: int = LOGO_MAX_HEIGHT,
    dither: bool = True,
    threshold: int = 160,
) -> tuple[int, int, str]:
    """Turns an uploaded image (PNG, JPEG, WebP, BMP) into a clean 1-bit monochrome logo."""
    if not raw_bytes:
        raise ValueError("logo image is empty")
    if len(raw_bytes) > LOGO_MAX_INPUT_BYTES:
        raise ValueError("logo image must be under 2 MB")
    try:
        with Image.open(io.BytesIO(raw_bytes)) as opened:
            if opened.width <= 0 or opened.height <= 0 or opened.width * opened.height > LOGO_MAX_PIXELS:
                raise ValueError("logo image dimensions are too large")
            rgba = ImageOps.exif_transpose(opened).convert("RGBA")
    except ValueError:
        raise
    except Exception as err:
        raise ValueError("could not read logo image") from err

    white = Image.new("RGBA", rgba.size, (255, 255, 255, 255))
    flat = Image.alpha_composite(white, rgba).convert("L")
    max_w = max(32, min(LOGO_MAX_WIDTH, max_width))
    max_h = max(24, min(LOGO_MAX_HEIGHT, max_height))
    flat.thumbnail((max_w, max_h), Image.Resampling.LANCZOS)
    if dither:
        mono = flat.convert("1", dither=Image.Dither.FLOYDSTEINBERG)
    else:
        cutoff = max(16, min(240, int(threshold)))
        mono = flat.point(lambda p: 255 if p >= cutoff else 0, mode="1")
    return pack_pil(mono)


# 2D Barcode dispatch ---------------------------------------------------------------------------------------


QR_BYTES = 270
PDF417_BYTES = 240
DATAMATRIX_BYTES = 140
"""How much each kind is given to hold, in bytes of UTF-8: the encoders below make the sizes up to there and
no larger (a QR code up to Version 10, a Data Matrix up to 44 x 44, a PDF417 of five columns)."""


def too_much(symbology: str, data: str) -> str | None:
    """None where a code of this kind holds all of `data`. Otherwise how much there is and how much the kind
    holds, in words with nothing of the data in them, for a log and for whoever edits a layout.

    The encoders cut what is past their size, and a code of the start of its data is read as something
    else: a link cut short leads somewhere else, and a Data Matrix said nothing from the 24th Chinese
    character on (the audit of 2026-12-10, fourth pass). So data that does not fit is not made into a code
    (`encode_2d`), and whoever draws the paper leaves the code off."""
    raw = (data.strip() or " ").encode("utf-8")
    if symbology == "datamatrix":
        words, room = len(_dm_ascii_codewords(raw)), _DM_SPECS[-1][3]
        if len(raw) <= DATAMATRIX_BYTES and words <= room:
            return None
        if len(raw) > DATAMATRIX_BYTES:
            return f"{len(raw)} bytes, and a datamatrix holds {DATAMATRIX_BYTES}"
        return f"{len(raw)} bytes that take {words} of its codewords, and a datamatrix holds {room}"
    most = PDF417_BYTES if symbology == "pdf417" else QR_BYTES
    kind = "pdf417" if symbology == "pdf417" else "qr"
    return None if len(raw) <= most else f"{len(raw)} bytes, and a {kind} holds {most}"


def encode_2d(symbology: str, data: str) -> tuple[int, int, str] | None:
    """Encodes `data` into `(cols, rows, base64_bits)` for `qr`, `pdf417` or `datamatrix`. None where the
    kind does not hold all of it (`too_much`): no code is made of a part of its data."""
    if too_much(symbology, data) is not None:
        return None
    text = data.strip() or " "
    if symbology == "datamatrix":
        grid = encode_datamatrix(text)
    elif symbology == "pdf417":
        grid = encode_pdf417(text)
    else:
        grid = encode_qr(text)
    return pack_matrix(grid)


def barcode_image(
    width: int,
    height: int,
    bits_b64: str,
    *,
    symbology: str = "qr",
    size: str = "medium",
    dots: int = 576,
    align: str = "center",
) -> Image.Image:
    """Turns a packed 2D barcode matrix into a crisp thermal raster strip with quiet zone."""
    base = unpack_to_pil(width, height, bits_b64)
    scale_map = (
        {"small": 0.55, "medium": 0.80, "large": 0.96}
        if dots < 320
        else {"small": 0.30, "medium": 0.45, "large": 0.65}
    )
    wanted = int(dots * scale_map.get(size, 0.80 if dots < 320 else 0.45))
    quiet = 4 if symbology == "qr" else 2
    total_cols = max(1, width + quiet * 2)
    mod_w = max(2, min(12, wanted // total_cols))
    mod_h = mod_w * 3 if symbology == "pdf417" else mod_w
    padded = Image.new("1", (width + quiet * 2, height + quiet * 2), 1)
    padded.paste(base, (quiet, quiet))
    scaled = padded.resize((padded.width * mod_w, padded.height * mod_h), Image.Resampling.NEAREST)
    return place_on_paper(scaled, dots=dots, align=align, pad_y=4)


# QR Code (ISO/IEC 18004, Versions 1-10, Byte mode) ---------------------------------------------------------

# (version, ec_codewords_per_block, g1_blocks, g1_data_cw, g2_blocks, g2_data_cw, ec_format_bits)
_QR_SPECS_M: tuple[tuple[int, int, int, int, int, int, int], ...] = (
    (1, 10, 1, 16, 0, 0, 0),
    (2, 16, 1, 28, 0, 0, 0),
    (3, 26, 1, 44, 0, 0, 0),
    (4, 18, 2, 32, 0, 0, 0),
    (5, 24, 2, 43, 0, 0, 0),
    (6, 16, 4, 27, 0, 0, 0),
    (7, 18, 4, 31, 0, 0, 0),
    (8, 22, 2, 38, 2, 39, 0),
    (9, 22, 3, 36, 2, 37, 0),
    (10, 26, 4, 43, 1, 44, 0),
    # Version 10 Level L fallback for longer payloads (up to 271 UTF-8 bytes)
    (10, 18, 2, 68, 2, 69, 1),
)

_QR_ALIGN: dict[int, tuple[int, ...]] = {
    1: (),
    2: (6, 18),
    3: (6, 22),
    4: (6, 26),
    5: (6, 30),
    6: (6, 34),
    7: (6, 22, 38),
    8: (6, 24, 42),
    9: (6, 26, 46),
    10: (6, 28, 50),
}


def _gf_tables(poly: int) -> tuple[list[int], list[int]]:
    exp = [0] * 512
    log = [0] * 256
    x = 1
    for i in range(255):
        exp[i] = x
        log[x] = i
        x <<= 1
        if x & 0x100:
            x ^= poly
    for i in range(255, 512):
        exp[i] = exp[i - 255]
    return exp, log


_QR_EXP, _QR_LOG = _gf_tables(0x11D)
_DM_EXP, _DM_LOG = _gf_tables(0x12D)


def _rs_encode(data: Sequence[int], ec_len: int, exp: list[int], log: list[int], start_exp: int) -> list[int]:
    gen = [1]
    for i in range(ec_len):
        root = exp[start_exp + i]
        nxt = [0] * (len(gen) + 1)
        for j, coeff in enumerate(gen):
            if coeff:
                nxt[j] ^= coeff
                nxt[j + 1] ^= exp[log[coeff] + log[root]]
        gen = nxt
    reg = [0] * ec_len
    for byte in data:
        factor = byte ^ reg[0]
        reg = [*reg[1:], 0]
        if factor:
            lf = log[factor]
            for j in range(ec_len):
                if gen[j + 1]:
                    reg[j] ^= exp[lf + log[gen[j + 1]]]
    return reg


def _qr_format_bits(ec_bits: int, mask: int) -> int:
    data = (ec_bits << 3) | mask
    rem = data << 10
    for i in range(14, 9, -1):
        if rem & (1 << i):
            rem ^= 0x537 << (i - 10)
    return ((data << 10) | rem) ^ 0x5412


def _qr_version_bits(version: int) -> int:
    rem = version << 12
    for i in range(17, 11, -1):
        if rem & (1 << i):
            rem ^= 0x1F25 << (i - 12)
    return (version << 12) | rem


def _qr_penalty(grid: list[list[bool]]) -> int:
    n = len(grid)
    score = 0
    for r in range(n):
        run = 1
        for c in range(1, n):
            if grid[r][c] == grid[r][c - 1]:
                run += 1
            else:
                if run >= 5:
                    score += run - 2
                run = 1
        if run >= 5:
            score += run - 2
    for c in range(n):
        run = 1
        for r in range(1, n):
            if grid[r][c] == grid[r - 1][c]:
                run += 1
            else:
                if run >= 5:
                    score += run - 2
                run = 1
        if run >= 5:
            score += run - 2
    for r in range(n - 1):
        for c in range(n - 1):
            v = grid[r][c]
            if grid[r][c + 1] == v and grid[r + 1][c] == v and grid[r + 1][c + 1] == v:
                score += 3
    dark = sum(sum(row) for row in grid)
    pct = (dark * 100) // (n * n)
    score += abs(pct - 50) // 5 * 10
    return score


def encode_qr(text: str) -> list[list[bool]]:
    """ISO/IEC 18004 QR Code boolean grid (`True` = dark module), Versions 1..10."""
    raw = text.encode("utf-8")[:QR_BYTES]
    chosen = _QR_SPECS_M[-1]
    for spec in _QR_SPECS_M:
        ver, _, b1, d1, b2, d2, _ = spec
        cap_cw = b1 * d1 + b2 * d2
        count_bits = 8 if ver <= 9 else 16
        if 4 + count_bits + len(raw) * 8 <= cap_cw * 8:
            chosen = spec
            break
    ver, ec_cw, b1, d1, b2, d2, ec_bits = chosen
    total_data = b1 * d1 + b2 * d2
    count_bits = 8 if ver <= 9 else 16

    bits: list[int] = [0, 1, 0, 0]  # Byte mode (0100)
    for shift in range(count_bits - 1, -1, -1):
        bits.append((len(raw) >> shift) & 1)
    for byte in raw:
        for shift in range(7, -1, -1):
            bits.append((byte >> shift) & 1)
    for _ in range(min(4, total_data * 8 - len(bits))):
        bits.append(0)
    while len(bits) % 8:
        bits.append(0)
    codewords = [
        sum(bits[i + k] << (7 - k) for k in range(8))
        for i in range(0, min(len(bits), total_data * 8), 8)
    ]
    pads = (0xEC, 0x11)
    while len(codewords) < total_data:
        codewords.append(pads[len(codewords) & 1])

    blocks_data: list[list[int]] = []
    blocks_ec: list[list[int]] = []
    idx = 0
    for count, length in ((b1, d1), (b2, d2)):
        for _ in range(count):
            chunk = codewords[idx : idx + length]
            idx += length
            blocks_data.append(chunk)
            blocks_ec.append(_rs_encode(chunk, ec_cw, _QR_EXP, _QR_LOG, 0))

    stream: list[int] = []
    max_d = max(d1, d2)
    for col in range(max_d):
        for blk in blocks_data:
            if col < len(blk):
                stream.append(blk[col])
    for col in range(ec_cw):
        for blk in blocks_ec:
            stream.append(blk[col])

    size = 17 + 4 * ver
    modules: list[list[bool | None]] = [[None] * size for _ in range(size)]
    is_func = [[False] * size for _ in range(size)]

    def set_func(r: int, c: int, val: bool) -> None:
        if 0 <= r < size and 0 <= c < size:
            modules[r][c] = val
            is_func[r][c] = True

    def place_finder(top: int, left: int) -> None:
        for dr in range(-1, 8):
            for dc in range(-1, 8):
                on = (
                    0 <= dr <= 6
                    and 0 <= dc <= 6
                    and (dr in (0, 6) or dc in (0, 6) or (2 <= dr <= 4 and 2 <= dc <= 4))
                )
                set_func(top + dr, left + dc, on)

    place_finder(0, 0)
    place_finder(0, size - 7)
    place_finder(size - 7, 0)

    for i in range(8, size - 8):
        set_func(6, i, i % 2 == 0)
        set_func(i, 6, i % 2 == 0)

    centers = _QR_ALIGN[ver]
    for cy in centers:
        for cx in centers:
            if (cy == 6 and cx == 6) or (cy == 6 and cx == size - 7) or (cy == size - 7 and cx == 6):
                continue
            for dr in range(-2, 3):
                for dc in range(-2, 3):
                    set_func(cy + dr, cx + dc, max(abs(dr), abs(dc)) != 1)

    # Reserve format info modules + dark module
    for i in range(9):
        if i != 6:
            set_func(8, i, False)
            set_func(i, 8, False)
    for i in range(8):
        set_func(8, size - 1 - i, False)
        if i < 7:
            set_func(size - 1 - i, 8, False)
    set_func(size - 8, 8, True)

    if ver >= 7:
        vbits = _qr_version_bits(ver)
        for i in range(18):
            bit = bool((vbits >> i) & 1)
            set_func(i // 3, size - 11 + (i % 3), bit)
            set_func(size - 11 + (i % 3), i // 3, bit)

    # Zigzag data placement
    bit_stream = [(byte >> s) & 1 for byte in stream for s in range(7, -1, -1)]
    b_idx = 0
    upward = True
    col = size - 1
    while col > 0:
        if col == 6:
            col -= 1
        rows = range(size - 1, -1, -1) if upward else range(size)
        for r in rows:
            for dc in (0, 1):
                c = col - dc
                if not is_func[r][c]:
                    modules[r][c] = bool(bit_stream[b_idx]) if b_idx < len(bit_stream) else False
                    b_idx += 1
        upward = not upward
        col -= 2

    def write_format(grid: list[list[bool]], mask: int) -> None:
        fbits = _qr_format_bits(ec_bits, mask)
        for i in range(6):
            grid[8][i] = bool((fbits >> (14 - i)) & 1)
        grid[8][7] = bool((fbits >> 8) & 1)
        grid[8][8] = bool((fbits >> 7) & 1)
        grid[7][8] = bool((fbits >> 6) & 1)
        for i in range(6):
            grid[5 - i][8] = bool((fbits >> (5 - i)) & 1)
        for i in range(7):
            grid[size - 1 - i][8] = bool((fbits >> (14 - i)) & 1)
        for i in range(8):
            grid[8][size - 8 + i] = bool((fbits >> (7 - i)) & 1)

    masks: tuple[Callable[[int, int], bool], ...] = (
        lambda r, c: (r + c) % 2 == 0,
        lambda r, c: r % 2 == 0,
        lambda r, c: c % 3 == 0,
        lambda r, c: (r + c) % 3 == 0,
        lambda r, c: (r // 2 + c // 3) % 2 == 0,
        lambda r, c: (r * c) % 2 + (r * c) % 3 == 0,
        lambda r, c: ((r * c) % 2 + (r * c) % 3) % 2 == 0,
        lambda r, c: ((r + c) % 2 + (r * c) % 3) % 2 == 0,
    )

    best_grid: list[list[bool]] | None = None
    best_score = 1 << 30
    for m_id, cond in enumerate(masks):
        trial = [[bool(modules[r][c]) for c in range(size)] for r in range(size)]
        for r in range(size):
            for c in range(size):
                if not is_func[r][c] and cond(r, c):
                    trial[r][c] = not trial[r][c]
        write_format(trial, m_id)
        pen = _qr_penalty(trial)
        if pen < best_score:
            best_score = pen
            best_grid = trial
    assert best_grid is not None
    return best_grid


# Data Matrix ECC 200 (ISO/IEC 16022, square symbols) -------------------------------------------------------

# (sym_size, region_data_size, num_regions_per_side, data_cw, ec_cw)
_DM_SPECS: tuple[tuple[int, int, int, int, int], ...] = (
    (10, 8, 1, 3, 5),
    (12, 10, 1, 5, 7),
    (14, 12, 1, 8, 10),
    (16, 14, 1, 12, 12),
    (18, 16, 1, 18, 14),
    (20, 18, 1, 22, 18),
    (22, 20, 1, 30, 20),
    (24, 22, 1, 36, 24),
    (26, 24, 1, 44, 28),
    (32, 14, 2, 62, 36),
    (36, 16, 2, 86, 42),
    (40, 18, 2, 114, 48),
    (44, 20, 2, 144, 56),
)


def _dm_ascii_codewords(raw: bytes) -> list[int]:
    cw: list[int] = []
    i = 0
    while i < len(raw):
        b = raw[i]
        if 48 <= b <= 57 and i + 1 < len(raw) and 48 <= raw[i + 1] <= 57:
            cw.append(130 + (b - 48) * 10 + (raw[i + 1] - 48))
            i += 2
        elif b < 128:
            cw.append(b + 1)
            i += 1
        else:
            cw.append(235)
            cw.append(b - 127)
            i += 1
    return cw


def encode_datamatrix(text: str) -> list[list[bool]]:
    """ISO/IEC 16022 ECC 200 Data Matrix boolean grid (`True` = dark module)."""
    data = _dm_ascii_codewords(text.encode("utf-8")[:DATAMATRIX_BYTES])
    chosen = _DM_SPECS[-1]
    for spec in _DM_SPECS:
        if len(data) <= spec[3]:
            chosen = spec
            break
    sym_size, reg_size, regs, data_cap, ec_len = chosen
    data = data[:data_cap]
    if len(data) < data_cap:
        data.append(129)
    while len(data) < data_cap:
        pos = len(data) + 1
        pad = 129 + ((149 * pos) % 253) + 1
        data.append(pad if pad <= 254 else pad - 254)

    full = [*data, *_rs_encode(data, ec_len, _DM_EXP, _DM_LOG, 1)]
    nrow = ncol = reg_size * regs
    array = [-1] * (nrow * ncol)

    def module(r: int, c: int, chr_idx: int, bit: int) -> None:
        if r < 0:
            r += nrow
            c += 4 - ((nrow + 4) % 8)
        if c < 0:
            c += ncol
            r += 4 - ((ncol + 4) % 8)
        val = (full[chr_idx] >> (8 - bit)) & 1 if chr_idx < len(full) else 0
        array[r * ncol + c] = val

    def utah(r: int, c: int, chr_idx: int) -> None:
        for bit, (dr, dc) in enumerate(
            ((-2, -2), (-2, -1), (-1, -2), (-1, -1), (-1, 0), (0, -2), (0, -1), (0, 0)), 1
        ):
            module(r + dr, c + dc, chr_idx, bit)

    def corner1(chr_idx: int) -> None:
        for bit, (r, c) in enumerate(
            (
                (nrow - 1, 0),
                (nrow - 1, 1),
                (nrow - 1, 2),
                (0, ncol - 2),
                (0, ncol - 1),
                (1, ncol - 1),
                (2, ncol - 1),
                (3, ncol - 1),
            ),
            1,
        ):
            module(r, c, chr_idx, bit)

    def corner2(chr_idx: int) -> None:
        for bit, (r, c) in enumerate(
            (
                (nrow - 3, 0),
                (nrow - 2, 0),
                (nrow - 1, 0),
                (0, ncol - 4),
                (0, ncol - 3),
                (0, ncol - 2),
                (0, ncol - 1),
                (1, ncol - 1),
            ),
            1,
        ):
            module(r, c, chr_idx, bit)

    def corner3(chr_idx: int) -> None:
        for bit, (r, c) in enumerate(
            (
                (nrow - 3, 0),
                (nrow - 2, 0),
                (nrow - 1, 0),
                (0, ncol - 2),
                (0, ncol - 1),
                (1, ncol - 1),
                (2, ncol - 1),
                (3, ncol - 1),
            ),
            1,
        ):
            module(r, c, chr_idx, bit)

    def corner4(chr_idx: int) -> None:
        for bit, (r, c) in enumerate(
            (
                (nrow - 1, 0),
                (nrow - 1, ncol - 1),
                (0, ncol - 3),
                (0, ncol - 2),
                (0, ncol - 1),
                (1, ncol - 3),
                (1, ncol - 2),
                (1, ncol - 1),
            ),
            1,
        ):
            module(r, c, chr_idx, bit)

    chr_idx = 0
    r, c = 4, 0
    while True:
        if r == nrow and c == 0:
            corner1(chr_idx)
            chr_idx += 1
        if r == nrow - 2 and c == 0 and ncol % 4:
            corner2(chr_idx)
            chr_idx += 1
        if r == nrow - 2 and c == 0 and ncol % 8 == 4:
            corner3(chr_idx)
            chr_idx += 1
        if r == nrow + 4 and c == 2 and ncol % 8 == 0:
            corner4(chr_idx)
            chr_idx += 1
        while True:
            if r < nrow and c >= 0 and array[r * ncol + c] < 0:
                utah(r, c, chr_idx)
                chr_idx += 1
            r -= 2
            c += 2
            if r < 0 or c >= ncol:
                break
        r += 1
        c += 3
        while True:
            if r >= 0 and c < ncol and array[r * ncol + c] < 0:
                utah(r, c, chr_idx)
                chr_idx += 1
            r += 2
            c -= 2
            if r >= nrow or c < 0:
                break
        r += 3
        c += 1
        if r >= nrow and c >= ncol:
            break

    if array[nrow * ncol - 1] < 0:
        array[nrow * ncol - 1] = array[(nrow - 1) * ncol - 2] = 1

    grid = [[False] * sym_size for _ in range(sym_size)]
    step = reg_size + 2
    for ry in range(regs):
        for rx in range(regs):
            oy, ox = ry * step, rx * step
            for i in range(step):
                grid[oy + step - 1][ox + i] = True  # solid bottom finder
                grid[oy + i][ox] = True  # solid left finder
                grid[oy][ox + i] = i % 2 == 0  # alternating top clock
                grid[oy + i][ox + step - 1] = i % 2 == 1  # alternating right clock
            for dr in range(reg_size):
                for dc in range(reg_size):
                    val = array[(ry * reg_size + dr) * ncol + (rx * reg_size + dc)]
                    grid[oy + 1 + dr][ox + 1 + dc] = val == 1
    return grid


# PDF417 (ISO/IEC 15438, Byte compaction, GF(929) EC Level 2) -----------------------------------------------

_PDF_START = (1, 1, 1, 1, 1, 1, 1, 1, 0, 1, 0, 1, 0, 1, 0, 0, 0)
_PDF_STOP = (1, 1, 1, 1, 1, 1, 1, 0, 1, 0, 0, 0, 1, 0, 1, 0, 0, 1)


def _pdf_clusters() -> dict[int, list[tuple[int, ...]]]:
    out: dict[int, list[tuple[int, ...]]] = {0: [], 3: [], 6: []}
    for widths in itertools.product(range(1, 7), repeat=8):
        if sum(widths) != 17:
            continue
        cluster = (widths[0] - widths[2] + widths[4] - widths[6]) % 9
        if cluster in out and len(out[cluster]) < 929:
            bits: list[int] = []
            for idx, w in enumerate(widths):
                bits.extend([1 if idx % 2 == 0 else 0] * w)
            out[cluster].append(tuple(bits))
    return out


_PDF_PATTERNS = _pdf_clusters()


def _pdf_ec(codewords: Sequence[int], ec_count: int = 8) -> list[int]:
    """GF(929) Reed-Solomon error correction codewords (`3^1 .. 3^ec_count`)."""
    gen = [1]
    root = 3
    for _ in range(ec_count):
        nxt = [0] * (len(gen) + 1)
        for j, c in enumerate(gen):
            nxt[j + 1] = (nxt[j + 1] + c) % 929
            nxt[j] = (nxt[j] - c * root) % 929
        gen = nxt
        root = (root * 3) % 929
    # gen[k] holds x^k coefficient, gen[-1] == 1
    reg = [0] * ec_count
    for cw in codewords:
        temp = (cw + reg[-1]) % 929
        for j in range(ec_count - 1, 0, -1):
            reg[j] = (reg[j - 1] - temp * gen[j]) % 929
        reg[0] = (-temp * gen[0]) % 929
    return [(929 - v) % 929 for v in reversed(reg)]


def encode_pdf417(text: str) -> list[list[bool]]:
    """Stacked 2D PDF417 barcode boolean grid (`True` = dark module)."""
    raw = text.encode("utf-8")[:PDF417_BYTES]
    data_cw: list[int] = [924 if len(raw) % 6 == 0 and raw else 901]
    idx = 0
    while idx + 6 <= len(raw):
        val = 0
        for b in raw[idx : idx + 6]:
            val = (val << 8) | b
        chunk = [0] * 5
        for k in range(4, -1, -1):
            chunk[k] = val % 900
            val //= 900
        data_cw.extend(chunk)
        idx += 6
    while idx < len(raw):
        data_cw.append(raw[idx])
        idx += 1

    ec_level = 2
    ec_len = 8
    cols = 3 if len(data_cw) <= 24 else 4 if len(data_cw) <= 60 else 5
    total_before_ec = 1 + len(data_cw)
    rows = max(3, min(90, (total_before_ec + ec_len + cols - 1) // cols))
    target_data = rows * cols - ec_len
    while 1 + len(data_cw) < target_data:
        data_cw.append(900)
    full_data = [target_data, *data_cw[: target_data - 1]]
    all_cw = [*full_data, *_pdf_ec(full_data, ec_len)]

    grid: list[list[bool]] = []
    z = ec_level * 3 + (rows - 1) % 3
    v = rows - 1
    w = cols - 1
    for r in range(rows):
        cluster_idx = r % 3
        cluster = cluster_idx * 3
        if cluster_idx == 0:
            left = 30 * (r // 3) + v // 3
            right = 30 * (r // 3) + w
        elif cluster_idx == 1:
            left = 30 * (r // 3) + z
            right = 30 * (r // 3) + v % 3
        else:
            left = 30 * (r // 3) + w
            right = 30 * (r // 3) + z
        row_bits: list[bool] = [bool(b) for b in _PDF_START]
        table = _PDF_PATTERNS[cluster]
        row_bits.extend(bool(b) for b in table[left % 929])
        for c in range(cols):
            cw = all_cw[r * cols + c]
            row_bits.extend(bool(b) for b in table[cw % 929])
        row_bits.extend(bool(b) for b in table[right % 929])
        row_bits.extend(bool(b) for b in _PDF_STOP)
        grid.append(row_bits)
    return grid
