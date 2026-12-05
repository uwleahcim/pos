"""Makes the app's icon in every size Mac, iPhone, iPad and Android ask for, from one picture: tool/app_icon.png.

The picture has no frame: the sky runs to its top and sides, the hill to its bottom. The frame is drawn here,
in the red of the hill, as a band of one thickness all the way round, and for each platform along the shape
that platform cuts an icon to, so the frame is as thick in the corners as along the sides on each of them:

- iPhone and iPad round an icon's corners themselves. They get a square with no see-through pixel in it: red
  outside the shape iOS cuts, moved in by the frame's thickness, and the picture inside it. The sizes are the
  ones ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json lists.
- A Mac before macOS 26 shows the file as it is, and from 26 on lays its own, rounder square over a file that
  fills one. So the icon is drawn on Apple's grid: 824 wide in the middle of 1024, cut to the shape of before
  26 (which covers the newer one), a soft shadow under it and the rest see-through, as the icon Flutter starts
  a project with is. The frame inside it follows the shape of 26, which is what is left of the icon there. The
  sizes are the ones macos/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json lists.
- Android cuts a shape of the launcher's own out of the middle of an icon, and no launcher says which. But
  Android draws any icon inside an icon in the shape that device cuts icons to. So from Android 10 on the
  icon holds icons (res/mipmap-anydpi-v29/ic_launcher.xml, res/drawable-v29/ic_launcher_copies_*.xml): the
  red all over, and inside it sixteen copies
  of the device's shape, one inside the other, each as large as the icon and moved by the frame's thickness
  in another direction, the last one white with the picture on it. White shows only where all sixteen
  overlap, and that is the device's shape moved in by the frame's thickness all the way round: a round
  launcher gets a ring, a square one a square panel whose corners are round about the same middle as the
  icon's own, a Samsung its squircle.
  Android 8 and 9 draw an icon inside an icon in the wrong place, and get one fixed shape instead
  (res/mipmap-anydpi-v26/ic_launcher.xml): the picture inside Samsung's shape moved in by the frame's
  thickness, over the red (res/values/ic_launcher_background.xml). An Android before 8 has no layers and gets
  a rounded square with the frame in it (res/mipmap-*/ic_launcher.png).

To change the icon, put the new picture at tool/app_icon.png (a square of 1024 or more, nothing see-through,
its bottom edge in the colour the frame is to have) and run this again. It needs Pillow, which the backend's
virtualenv has:

    ../../backend/.venv/bin/python tool/make_icons.py
"""

from __future__ import annotations

import json
import math
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

APP = Path(__file__).resolve().parent.parent
PICTURE = APP / "tool" / "app_icon.png"
IOS = APP / "ios" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
MAC = APP / "macos" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
RES = APP / "android" / "app" / "src" / "main" / "res"

Point = tuple[float, float]

FRAME = 0.075  # how thick the frame is, of the icon's side
WHOLE = 1024  # an icon is drawn this many pixels across and brought down to each size

# A Mac's icon: Apple's grid for one, in pixels of the 1024 file.
MAC_BODY = 824
MAC_SHADOW_DOWN = 10
MAC_SHADOW_BLUR = 5.0
MAC_SHADOW_DARK = 0.3  # of black, at its darkest

# Android: a layer is 108dp, and a launcher shows the middle 72dp of it through its shape.
ANDROID_LAYER = 108
ANDROID_SHOWN = 72
ANDROID_PIXELS = {"mdpi": 1.0, "hdpi": 1.5, "xhdpi": 2.0, "xxhdpi": 3.0, "xxxhdpi": 4.0}  # per dp
ANDROID_COPIES = 16  # copies of the device's shape, moved round a circle: where all overlap is the panel
ANDROID_FIT = 1 / 6  # a layer is half as large again as its icon: this much off each of its sides is the icon
ANDROID_NUDGE = 0.003  # added to a move, of the icon's side: makes Android's cutting of it a rounding
# Android's build reads an XML file as messages inside messages, two for each element, and gives up a hundred
# deep ("failed to parse proto XML"): fifty elements. A copy is five elements deep, so the copies are spread
# over files of this many, each naming the next.
ANDROID_COPIES_A_FILE = 4
ANDROID_OLD = 48  # dp: the one flat icon of an Android before 8
ANDROID_OLD_EDGE = 2  # dp left clear around it

# Apple's rounded corner is not a quarter circle: it leaves the straight edge early and turns in gently.
#
# Before the systems of 2025 (iOS 26, macOS 26) its radius was 22.5% of the side. These are the three curves
# of one corner as UIBezierPath draws them, in corner radii, measured from the corner along the two edges:
# where a curve ends, after the two points that pull it.
BEFORE_26_RADIUS = 0.225
BEFORE_26_START = (1.52866483, 0.0)
BEFORE_26_CURVES = (
    ((1.08849296, 0.0), (0.86840694, 0.0), (0.63149379, 0.07491139)),
    ((0.37282383, 0.16905956), (0.16905956, 0.37282383), (0.07491139, 0.63149379)),
    ((0.0, 0.86840694), (0.0, 1.08849296), (0.0, 1.52866483)),
)
# From 26 on the corner is rounder: a home screen icon of 64 points has a radius of 16.5, and a Mac's icon of
# 824 one of 214, so 25.9% of the side. Its curve is a quarter circle with the two ends eased into the edges,
# the construction Figma calls corner smoothing, at 0.645 (measured on macOS 26, where it lies within a pixel
# of what the system draws).
FROM_26_RADIUS = 0.259
FROM_26_SMOOTHING = 0.645

# Samsung's launcher cuts a squircle with no straight side to it: four curves, from the middle of one side to
# the middle of the next, in hundredths of the side (Android's own "squircle" icon shape).
SAMSUNG = (
    ((50, 0), (10, 0), (0, 10), (0, 50)),
    ((0, 50), (0, 90), (10, 100), (50, 100)),
    ((50, 100), (90, 100), (100, 90), (100, 50)),
    ((100, 50), (100, 10), (90, 0), (50, 0)),
)

STEPS = 32  # straight pieces a curve is drawn in
FINER = 4  # a shape is drawn this many times too large and brought down, which smooths its edge


def curve(start: Point, pull_a: Point, pull_b: Point, end: Point) -> list[Point]:
    """A curve as points, without the one it starts at."""
    points = []
    for step in range(1, STEPS + 1):
        t = step / STEPS
        u = 1.0 - t
        points.append(
            (
                u**3 * start[0] + 3 * u * u * t * pull_a[0] + 3 * u * t * t * pull_b[0] + t**3 * end[0],
                u**3 * start[1] + 3 * u * u * t * pull_a[1] + 3 * u * t * t * pull_b[1] + t**3 * end[1],
            )
        )
    return points


def square(side: float, corner: list[Point]) -> list[Point]:
    """A square from one of its corners: [corner] runs from where it leaves the top edge to where it meets the
    right one, each point by how far it is from the top right corner along the top edge and down from it."""
    back = corner[::-1]
    return (
        [(side - x, y) for x, y in corner]
        + [(side - x, side - y) for x, y in back]
        + [(x, side - y) for x, y in corner]
        + [(x, y) for x, y in back]
    )


def apple_before_26(side: float) -> list[Point]:
    """The shape iOS and macOS gave an icon before 26."""
    radius = BEFORE_26_RADIUS * side
    corner = [BEFORE_26_START]
    for pull_a, pull_b, end in BEFORE_26_CURVES:
        corner += curve(corner[-1], pull_a, pull_b, end)
    return square(side, [(x * radius, y * radius) for x, y in corner])


def apple_from_26(side: float) -> list[Point]:
    """The shape iOS and macOS give an icon from 26 on."""
    radius = FROM_26_RADIUS * side
    reach = (1 + FROM_26_SMOOTHING) * radius  # how far from the corner the edge stops being straight
    eased = math.radians(45 * FROM_26_SMOOTHING)  # how much of the turn each eased end takes from the circle
    c = radius * math.tan(eased / 2) * math.cos(eased)
    d = c * math.tan(eased)
    round_part = math.sin(math.pi / 4 - eased) * radius * math.sqrt(2)
    b = (reach - round_part - c - d) / 3
    a = 2 * b
    corner = [(reach, 0.0)]
    corner += curve(corner[-1], (reach - a, 0.0), (reach - a - b, 0.0), (reach - a - b - c, d))
    for step in range(1, STEPS + 1):
        angle = eased + (math.pi / 2 - 2 * eased) * step / STEPS
        corner.append((radius - radius * math.sin(angle), radius - radius * math.cos(angle)))
    corner += curve(corner[-1], (0.0, reach - a - b), (0.0, reach - a), (0.0, reach))
    return square(side, corner)


def samsung(side: float) -> list[Point]:
    """The shape a Samsung's launcher cuts an icon to."""
    outline: list[Point] = []
    for piece in SAMSUNG:
        start, pull_a, pull_b, end = (((x * side / 100), (y * side / 100)) for x, y in piece)
        outline += curve(start, pull_a, pull_b, end)
    return outline


def moved_in(outline: list[Point], by: float) -> list[Point]:
    """The shape that lies [by] inside [outline] all the way round: the inner edge of a frame that thick."""
    following = outline[1:] + outline[:1]
    clockwise = sum(x0 * y1 - x1 * y0 for (x0, y0), (x1, y1) in zip(outline, following, strict=True)) > 0
    inner = []
    for i, (x, y) in enumerate(outline):
        (before_x, before_y), (after_x, after_y) = outline[i - 1], following[i]
        along_x, along_y = after_x - before_x, after_y - before_y
        length = math.hypot(along_x, along_y) * (1 if clockwise else -1)
        inner.append((x - along_y / length * by, y + along_x / length * by))
    return inner


def filled(canvas: int, outline: list[Point], left: float = 0.0, top: float = 0.0) -> Image.Image:
    """A shape, white on black, on a square of [canvas]: what is kept of a picture laid under it."""
    large = Image.new("L", (canvas * FINER, canvas * FINER), 0)
    ImageDraw.Draw(large).polygon([((x + left) * FINER, (y + top) * FINER) for x, y in outline], fill=255)
    return large.resize((canvas, canvas), Image.Resampling.BOX)


def sized(image: Image.Image, side: int) -> Image.Image:
    return image if image.width == side else image.resize((side, side), Image.Resampling.LANCZOS)


def save(image: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, optimize=True)


def listed(folder: Path) -> dict[str, int]:
    """The files an Xcode icon set lists, each with the pixels along its side."""
    files: dict[str, int] = {}
    for entry in json.loads((folder / "Contents.json").read_text())["images"]:
        side = round(float(entry["size"].split("x")[0]) * int(entry["scale"].rstrip("x")))
        if files.setdefault(entry["filename"], side) != side:
            raise SystemExit(f"{folder.name} asks for {entry['filename']} in two sizes")
    return files


def framed(picture: Image.Image, red: tuple[int, int, int], shape: list[Point]) -> Image.Image:
    """A square of the frame's red with the picture inside [shape] moved in by the frame's thickness."""
    side = picture.width
    square_of_red = Image.new("RGB", (side, side), red)
    square_of_red.paste(picture, mask=filled(side, moved_in(shape, FRAME * side)))
    return square_of_red


def on_the_mac(picture: Image.Image, red: tuple[int, int, int]) -> Image.Image:
    """The icon on Apple's grid: the frame for the shape of 26, cut to the shape before it, its shadow under
    it and clear around it."""
    edge = (WHOLE - MAC_BODY) // 2
    shape = filled(WHOLE, apple_before_26(MAC_BODY), edge, edge)
    tile = Image.new("RGBA", (WHOLE, WHOLE), (0, 0, 0, 0))
    tile.paste(framed(sized(picture, MAC_BODY), red, apple_from_26(MAC_BODY)), (edge, edge))
    tile.putalpha(shape)
    fallen = ImageChops.offset(shape, 0, MAC_SHADOW_DOWN).filter(ImageFilter.GaussianBlur(MAC_SHADOW_BLUR))
    shadow = Image.new("RGBA", (WHOLE, WHOLE), (0, 0, 0, 0))
    shadow.putalpha(fallen.point(lambda dark: round(dark * MAC_SHADOW_DARK)))
    return Image.alpha_composite(shadow, tile)


def android_front(picture: Image.Image) -> Image.Image:
    """The front layer of Android 8 and 9, with the 72dp a launcher shows drawn 1024 across: the picture
    inside Samsung's shape moved in by the frame's thickness, and nothing around it, where the red layer shows."""
    layer = WHOLE * ANDROID_LAYER // ANDROID_SHOWN
    edge = (layer - WHOLE) // 2
    front = Image.new("RGBA", (layer, layer), (0, 0, 0, 0))
    front.paste(picture, (edge, edge))
    front.putalpha(filled(layer, moved_in(samsung(WHOLE), FRAME * WHOLE), edge, edge))
    return front


def android_old(picture: Image.Image, red: tuple[int, int, int]) -> Image.Image:
    """The flat icon of an Android before 8: a rounded square with the frame in it."""
    shape = apple_before_26(WHOLE)
    old = framed(picture, red, shape).convert("RGBA")
    old.putalpha(filled(WHOLE, shape))
    return old


def main() -> None:
    picture = Image.open(PICTURE).convert("RGB")
    if picture.width != picture.height or picture.width < WHOLE:
        raise SystemExit(f"{PICTURE.name} has to be a square of {WHOLE} or more, and is {picture.size}")
    picture = sized(picture, WHOLE)
    red = picture.getpixel((0, WHOLE - 1))
    if picture.getpixel((WHOLE - 1, WHOLE - 1)) != red:
        raise SystemExit(f"{PICTURE.name} has two colours along its bottom edge: which is the frame's?")

    ios = framed(picture, red, apple_from_26(WHOLE))
    for name, side in listed(IOS).items():
        save(sized(ios, side), IOS / name)

    mac = on_the_mac(picture, red)
    for name, side in listed(MAC).items():
        save(sized(mac, side), MAC / name)

    front = android_front(picture)
    old = android_old(picture, red)
    for density, pixels in ANDROID_PIXELS.items():
        folder = RES / f"mipmap-{density}"
        save(sized(front, round(ANDROID_LAYER * pixels)), folder / "ic_launcher_foreground.png")
        save(sized(picture, round(ANDROID_SHOWN * pixels)), folder / "ic_launcher_picture.png")
        whole = round(ANDROID_OLD * pixels)
        clear = round(ANDROID_OLD_EDGE * pixels)
        flat = Image.new("RGBA", (whole, whole), (0, 0, 0, 0))
        flat.paste(sized(old, whole - 2 * clear), (clear, clear))
        save(flat, folder / "ic_launcher.png")

    (RES / "values" / "ic_launcher_background.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<!-- Written by tool/make_icons.py: the red of the app icon's frame, which lies behind the picture in\n"
        "     the icon (res/mipmap-anydpi-v29/ic_launcher.xml, res/mipmap-anydpi-v26/ic_launcher.xml). -->\n"
        "<resources>\n"
        f'    <color name="ic_launcher_background">#{red[0]:02X}{red[1]:02X}{red[2]:02X}</color>\n'
        "</resources>\n"
    )
    icon_in_icon()


def percent(part: float) -> str:
    """A part of one as XML writes it: 0.078 is 7.8%. Never -0%."""
    text = f"{part * 100:.3f}".rstrip("0").rstrip(".")
    return ("0" if text in ("-0", "") else text) + "%"


def android_moves() -> list[Point]:
    """Where each copy of the device's shape goes, in icon sides: the frame's thickness away, all the way round.

    Android cuts a move down to whole pixels (toward nothing, whichever way it points), so a little is added
    to each: about half a pixel at the sizes home screens draw icons, which makes the cut a rounding."""
    moves = []
    for copy in range(ANDROID_COPIES):
        turn = 2 * math.pi * copy / ANDROID_COPIES
        move = []
        for part in (math.cos(turn), math.sin(turn)):
            move.append(0.0 if abs(part) < 1e-9 else FRAME * part + math.copysign(ANDROID_NUDGE, part))
        moves.append((move[0], move[1]))
    return moves


def moved(by: Point, inside: str = "") -> str:
    """An <inset> that moves what is in it by [by] and keeps its size: as much off one side as onto the other."""
    sides = ""
    for off, onto, part in (("Left", "Right", by[0]), ("Top", "Bottom", by[1])):
        if part:
            sides += f' android:inset{off}="{percent(part)}" android:inset{onto}="{percent(-part)}"'
    return f"<inset{inside}{sides}"


def icon_in_icon() -> None:
    """Writes the icon of Android 10 and later, whose frame follows the shape the device cuts icons to.

    An app is never told that shape. But Android draws an icon inside an icon in it, wherever the inner one
    stands. So the red icon holds a copy of the shape moved right by the frame's thickness, red too; that one
    holds a copy moved a little further round, and so on all the way round; the last copy is white and holds
    the picture. A copy is only drawn inside the one that holds it, so white is seen only where all of them
    overlap, and that place is the shape moved in by the frame's thickness on every side: the same shape as
    the icon's on a round device, and on a square one a panel whose corners turn about the same middle as the
    icon's corners, which a smaller copy of the shape would not do.

    How a copy is put in its place, with whole pixels only, so that no edge is blurred and no error adds up:

    - Android gives a layer of an icon half as much again as the icon shows. ANDROID_FIT off each side of a
      layer is the icon again.
    - An <inset> with x% off one side and -x% off the other moves a thing and keeps its size, for Android
      cuts both to whole pixels the same way. So a move out and the same move back end exactly where they
      began, and every copy is placed from the icon's own place, not from the copy before it.

    The copies are in files of ANDROID_COPIES_A_FILE (res/drawable-v29/ic_launcher_copies_1.xml and on), each
    naming the next, because Android's build refuses one file that deep.
    """
    moves = android_moves()
    files = math.ceil(len(moves) / ANDROID_COPIES_A_FILE)
    top = '<?xml version="1.0" encoding="utf-8"?>\n<!-- Written by tool/make_icons.py, which says how this works. '
    space = ' xmlns:android="http://schemas.android.com/apk/res/android"'
    fit = f'<inset android:inset="{percent(ANDROID_FIT)}">'
    red = '<background android:drawable="@color/ic_launcher_background"/>'

    def named(file: int) -> str:
        return f"ic_launcher_copies_{file}"

    save_text(
        RES / "mipmap-anydpi-v29" / "ic_launcher.xml",
        top + "The app's icon on Android 10 and later.\n"
        f"     The red, and inside it {len(moves)} copies of the shape this device cuts icons to, one inside the\n"
        "     other, each the size of the icon and moved by the frame's thickness in another direction. The last\n"
        "     is white and holds the picture. White shows only where all the copies overlap: the device's shape\n"
        "     moved in by the frame's thickness all the way round. So the frame follows that shape on every make\n"
        "     of device, as thick in the corners as along the sides.\n"
        f"     The copies are in drawable-v29/{named(1)}.xml and the {files - 1} after it. Here the first inset\n"
        "     fits the layer to the icon and the second moves the first copy to its place. -->\n"
        f"<adaptive-icon{space}>\n"
        f"    {red}\n"
        "    <foreground>\n"
        f"        {fit}\n"
        f"            {moved(moves[0], f' android:drawable="@drawable/{named(1)}"')}/>\n"
        "        </inset>\n"
        "    </foreground>\n"
        "</adaptive-icon>\n",
    )

    def copy(at: int, deep: int) -> list[str]:
        """Copy number at + 1, and the copies inside it that are in the same file."""
        pad = "  " * deep
        last = at == len(moves) - 1
        back = (-moves[at][0], -moves[at][1])
        lines = [
            f"{pad}<!-- Copy {at + 1} of {len(moves)}. -->",
            f"{pad}<adaptive-icon{'' if deep else space}>",
            f"{pad}  " + ('<background android:drawable="@android:color/white"/>' if last else red),
            f"{pad}  <foreground>",
            f"{pad}    {fit}",
        ]
        if last:
            lines.append(f"{pad}      <!-- The picture, back at the icon's own place and as large as the icon. -->")
            lines.append(f"{pad}      {moved(back, ' android:drawable="@mipmap/ic_launcher_picture"')}/>")
        else:
            lines.append(f"{pad}      {moved(back)}>")
            if (at + 1) % ANDROID_COPIES_A_FILE:
                lines.append(f"{pad}        {moved(moves[at + 1])}>")
                lines += copy(at + 1, deep + 5)
                lines.append(f"{pad}        </inset>")
            else:
                following = named((at + 1) // ANDROID_COPIES_A_FILE + 1)
                lines.append(f"{pad}        {moved(moves[at + 1], f' android:drawable="@drawable/{following}"')}/>")
            lines.append(f"{pad}      </inset>")
        return [*lines, f"{pad}    </inset>", f"{pad}  </foreground>", f"{pad}</adaptive-icon>"]

    for file in range(1, files + 1):
        first = (file - 1) * ANDROID_COPIES_A_FILE
        upto = min(first + ANDROID_COPIES_A_FILE, len(moves))
        save_text(
            RES / "drawable-v29" / f"{named(file)}.xml",
            top + f"Copies {first + 1} to {upto} of the {len(moves)} that\n"
            "     make the app's icon on Android 10 and later (mipmap-anydpi-v29/ic_launcher.xml). In each copy:\n"
            "     the first inset fits a layer to its icon, the second moves back to the icon's own place, the\n"
            "     third moves out to the next copy's. -->\n" + "\n".join(copy(first, 0)) + "\n",
        )


def save_text(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


if __name__ == "__main__":
    main()
