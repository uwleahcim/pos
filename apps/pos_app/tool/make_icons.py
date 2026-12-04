"""Makes the app's icon in every size Mac, iPhone, iPad and Android ask for, from one picture: tool/app_icon.png.

The picture is a square, red to its edges, with a white panel inside it. Each platform cuts the corners of an
icon its own way, so each gets the picture its own way:

- iPhone and iPad round the corners themselves. They get the whole square with no see-through pixel in it, in
  the sizes ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json lists.
- A Mac before macOS 26 shows the file as it is, and from 26 on lays its own rounded square over a file that
  fills one. So the square is drawn on Apple's grid: 824 wide in the middle of 1024, its corners rounded the
  way Apple rounds them, a soft shadow under it and the rest see-through (the same grid the icon Flutter
  starts a project with is on), in the sizes macos/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json
  lists.
- Android cuts a circle, a rounded square or something between out of the middle of an icon, a different shape
  on each make of tablet. Its icon is two layers (res/mipmap-anydpi-v26/ic_launcher.xml): the picture, made
  smaller until everything that is not its red lies inside the circle no shape cuts into, over that same red
  (res/values/ic_launcher_background.xml), so the red runs on to whatever edge is cut. An Android before 8 has
  no layers and gets the square with its corners rounded (res/mipmap-*/ic_launcher.png).

To change the icon, put the new picture at tool/app_icon.png (a square of 1024 or more, nothing see-through,
one colour all along its edge) and run this again. It needs Pillow, which the backend's virtualenv has:

    ../../backend/.venv/bin/python tool/make_icons.py
"""

from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

APP = Path(__file__).resolve().parent.parent
PICTURE = APP / "tool" / "app_icon.png"
IOS = APP / "ios" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
MAC = APP / "macos" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
RES = APP / "android" / "app" / "src" / "main" / "res"

# A Mac's icon: Apple's grid for one, in pixels of the 1024 file.
MAC_CANVAS = 1024
MAC_BODY = 824
MAC_RADIUS = 185.4
MAC_SHADOW_DOWN = 10
MAC_SHADOW_BLUR = 5.0
MAC_SHADOW_DARK = 0.3  # of black, at its darkest

# Android: a layer is 108dp, a launcher shows the middle 72dp of it through its shape, and no shape cuts into
# the circle 66dp across in the middle.
ANDROID_LAYER = 108
ANDROID_SHOWN = 72
ANDROID_SAFE = 66
ANDROID_PICTURE = 0.84  # how much of the 72dp the picture is given, the rest being its red
ANDROID_PIXELS = {"mdpi": 1.0, "hdpi": 1.5, "xhdpi": 2.0, "xxhdpi": 3.0, "xxxhdpi": 4.0}  # per dp
ANDROID_OLD = 48  # dp: the one flat icon of an Android before 8
ANDROID_OLD_EDGE = 2  # dp left clear around it
ANDROID_OLD_RADIUS = 0.2  # of its side

# Apple's rounded corner is not a quarter circle: it leaves the straight edge early and turns in gently. These
# are the three curves of one corner as UIBezierPath draws them, in corner radii, measured from the corner
# along the two edges: where a curve ends, after the two points that pull it.
CORNER_START = (1.52866483, 0.0)
CORNER_CURVES = (
    ((1.08849296, 0.0), (0.86840694, 0.0), (0.63149379, 0.07491139)),
    ((0.37282383, 0.16905956), (0.16905956, 0.37282383), (0.07491139, 0.63149379)),
    ((0.0, 0.86840694), (0.0, 1.08849296), (0.0, 1.52866483)),
)
STEPS = 24  # straight pieces a curve is drawn in
FINER = 4  # a shape is drawn this many times too large and brought down, which smooths its edge


def corner() -> list[tuple[float, float]]:
    """One corner as points, from the end of one straight edge to the start of the next."""
    points = [CORNER_START]
    for pull_a, pull_b, end in CORNER_CURVES:
        start = points[-1]
        for step in range(1, STEPS + 1):
            t = step / STEPS
            u = 1.0 - t
            points.append(
                tuple(
                    u**3 * start[i] + 3 * u * u * t * pull_a[i] + 3 * u * t * t * pull_b[i] + t**3 * end[i]
                    for i in (0, 1)
                )
            )
    return points


def rounded(canvas: int, left: float, top: float, side: float, radius: float) -> Image.Image:
    """A square with Apple's corners, white on black: what is kept of a picture laid under it."""
    right, bottom = left + side, top + side
    arc = [(x * radius, y * radius) for x, y in corner()]
    back = arc[::-1]
    outline = (
        [(right - x, top + y) for x, y in arc]
        + [(right - x, bottom - y) for x, y in back]
        + [(left + x, bottom - y) for x, y in arc]
        + [(left + x, top + y) for x, y in back]
    )
    large = Image.new("L", (canvas * FINER, canvas * FINER), 0)
    ImageDraw.Draw(large).polygon([(x * FINER, y * FINER) for x, y in outline], fill=255)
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


def on_the_mac(picture: Image.Image) -> Image.Image:
    """The picture on Apple's grid: rounded, its shadow under it, clear around it."""
    edge = (MAC_CANVAS - MAC_BODY) // 2
    shape = rounded(MAC_CANVAS, edge, edge, MAC_BODY, MAC_RADIUS)
    tile = Image.new("RGBA", (MAC_CANVAS, MAC_CANVAS), (0, 0, 0, 0))
    tile.paste(sized(picture, MAC_BODY), (edge, edge))
    tile.putalpha(shape)
    fallen = ImageChops.offset(shape, 0, MAC_SHADOW_DOWN).filter(ImageFilter.GaussianBlur(MAC_SHADOW_BLUR))
    shadow = Image.new("RGBA", (MAC_CANVAS, MAC_CANVAS), (0, 0, 0, 0))
    shadow.putalpha(fallen.point(lambda dark: round(dark * MAC_SHADOW_DARK)))
    return Image.alpha_composite(shadow, tile)


def nothing_cut(picture: Image.Image, red: tuple[int, int, int]) -> None:
    """Stops if anything of the picture but its red would lie outside the circle no Android shape cuts into."""
    side = picture.width
    reach = side * ANDROID_SAFE / (ANDROID_SHOWN * ANDROID_PICTURE) / 2
    other = ImageChops.difference(picture, Image.new("RGB", picture.size, red)).convert("L")
    inside = Image.new("L", picture.size, 0)
    ImageDraw.Draw(inside).ellipse((side / 2 - reach, side / 2 - reach, side / 2 + reach, side / 2 + reach), fill=255)
    other.paste(0, mask=inside)
    if other.getextrema()[1] > 16:
        raise SystemExit(
            f"At {ANDROID_PICTURE} of the 72dp a launcher shows, part of the picture that is not its red lies "
            "outside the circle no launcher cuts into: make ANDROID_PICTURE smaller."
        )


def main() -> None:
    picture = Image.open(PICTURE).convert("RGB")
    if picture.width != picture.height or picture.width < MAC_CANVAS:
        raise SystemExit(f"{PICTURE.name} has to be a square of {MAC_CANVAS} or more, and is {picture.size}")
    red = picture.getpixel((0, 0))

    for name, side in listed(IOS).items():
        save(sized(picture, side), IOS / name)

    mac = on_the_mac(picture)
    for name, side in listed(MAC).items():
        save(sized(mac, side), MAC / name)

    nothing_cut(picture, red)
    for density, pixels in ANDROID_PIXELS.items():
        folder = RES / f"mipmap-{density}"
        layer = round(ANDROID_LAYER * pixels)
        side = round(ANDROID_SHOWN * pixels * ANDROID_PICTURE / 2) * 2
        front = Image.new("RGBA", (layer, layer), (0, 0, 0, 0))
        front.paste(sized(picture, side), ((layer - side) // 2, (layer - side) // 2))
        save(front, folder / "ic_launcher_foreground.png")

        whole = round(ANDROID_OLD * pixels)
        clear = round(ANDROID_OLD_EDGE * pixels)
        body = whole - 2 * clear
        old = Image.new("RGBA", (whole, whole), (0, 0, 0, 0))
        old.paste(sized(picture, body), (clear, clear))
        old.putalpha(rounded(whole, clear, clear, body, body * ANDROID_OLD_RADIUS))
        save(old, folder / "ic_launcher.png")

    (RES / "values" / "ic_launcher_background.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<!-- Written by tool/make_icons.py: the red along the edge of the app icon's picture, which lies behind\n"
        "     the picture in the icon (res/mipmap-anydpi-v26/ic_launcher.xml). -->\n"
        "<resources>\n"
        f'    <color name="ic_launcher_background">#{red[0]:02X}{red[1]:02X}{red[2]:02X}</color>\n'
        "</resources>\n"
    )


if __name__ == "__main__":
    main()
