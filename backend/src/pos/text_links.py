"""What the links in a text lead to, shown beside it (docs/text-inbox.md, "Links in a text").

A customer texts "I'm here" with a map link, or a link to a video, or to a page. A screen of the POS shows
what the link leads to without anybody opening it: a video by its title and a still, a place by its name
with a small map, a page by its title and its picture.

**The hub looks, never the screen.** A terminal at a counter has no business calling whatever address a
stranger typed. The hub does (`Outside`), and with care, because a link in a text is a stranger's too:

- Only `https`, only a name (no number, no port, no password in it), and only where the name leads
  somewhere on the internet: a name can be made to lead to this very machine, to the printers or the router
  (`pos.internet.on_the_internet`). The hub then calls the address it looked at, under the name, so a
  name that is made to lead elsewhere a moment later changes nothing.
- A redirect is followed a few times, and each step is looked at the same way.
- No more is read than a page's start or a picture's size allows, and none of it for longer than a few
  seconds. Nothing is kept between two calls: no cookie, no connection. The hub asks for the bytes plain.
  An answer that comes packed all the same (gzip, deflate) is unfolded here, a piece at a time and never
  past that most: a few thousand packed bytes can unfold into a great many. One packed another way is not
  read.
- A picture is not handed on as it came: the hub opens it and writes it again, small, as a JPEG.
- The hub says nothing of the restaurant: not its name, not who is asking, not the text.

Nothing is looked at before somebody opens the conversation, and a location can turn it off
(`pos.settings`, `text_previews`).

**A place** is read from the link itself where the link says it (`place_of`): Apple's and Google's maps,
OpenStreetMap, Waze, Bing. A short link is followed to the long one. The small map is drawn here from
OpenStreetMap's tiles (`draw_map`); that asks OpenStreetMap for the few squares around the pin and tells it
nothing else. No address is ever looked up: a place that comes without its two numbers gets no map.
"""

from __future__ import annotations

import io
import json
import logging
import math
import re
import socket
import threading
import time
import zlib
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass, field
from html.parser import HTMLParser
from typing import Any
from urllib.parse import parse_qs, quote, unquote, urljoin, urlsplit

import httpx
from PIL import Image, ImageDraw, ImageFont

from .internet import HOST, OUTSIDE, on_the_internet
from .words import one_line

log = logging.getLogger(__name__)

LINKS_MOST = 2
"""The most links of one text that are looked at: the first ones."""
LINK_MAX = 600
"""The longest link that is looked at, in letters."""
HOPS = 4
"""How many times a link may lead on to another."""
PAGE_MOST = 512 * 1024
"""The most of a page that is read, in bytes: what a page says of itself is at its start."""
IMAGE_MOST = 3 * 1024 * 1024
"""The biggest picture that is fetched, in bytes."""
TILE_MOST = 256 * 1024
SMALL_MOST = 64 * 1024
DOTS_MOST = 40_000_000
"""The most dots a picture may have to be opened at all."""
SHOWN_WIDE = 640
"""How wide a preview's picture is kept, in dots."""
BUDGET = 12.0
"""How long one look may take from its first call to its last byte, in seconds."""
FAILED_FOR = 600.0
"""How long a link that led to nothing is left alone, in seconds."""
AT_ONCE = 3
"""How many links are looked at at once."""

AGENT = "Mozilla/5.0 (compatible; LinkPreview/1.0)"
"""Who the hub says it is to a page: a program that looks at links, and nothing of the restaurant."""
MAP_AGENT = "pos-hub-map/1.0"
"""Who the hub says it is to the map's tiles: OpenStreetMap asks every program to name itself."""
TILES = "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
"""Where the squares of the small map come from (`POS_MAP_TILES` names another)."""
MAP_ZOOM = 15
MAP_SIZE = (512, 256)
MAP_CREDIT = "© OpenStreetMap"

PLAIN = ("", "identity")
PACKED = ("gzip", "x-gzip", "deflate")
"""How an answer may come: as it is, or packed one of the two ways the hub unfolds itself, with a most."""

_LINK = re.compile(r"https://[^\s<>\"'`]+", re.IGNORECASE)
_VIDEO_ID = re.compile(r"[A-Za-z0-9_-]{11}")
_NUMBER = r"-?\d{1,3}(?:\.\d+)?"
_PAIR = re.compile(rf"^\s*(?:loc:)?\s*({_NUMBER})\s*,\s*({_NUMBER})\s*$")


def links_in(body: object) -> list[str]:
    """The links a text holds that are looked at: the first `LINKS_MOST` that begin `https://`, each once,
    without the full stop or the bracket that follows a link in a sentence."""
    found: list[str] = []
    for hit in _LINK.finditer(body if isinstance(body, str) else ""):
        link = hit.group(0)
        while link and link[-1] in ".,;:!?)]}>*_":
            if link[-1] == ")" and link.count("(") >= link.count(")"):
                break
            link = link[:-1]
        if len(link) > LINK_MAX or _split(link) is None or link in found:
            continue
        found.append(link)
        if len(found) == LINKS_MOST:
            break
    return found


def _split(url: str) -> tuple[str, str] | None:
    """A link the hub may call, as its host and what follows it: `https`, a name on the internet, no port
    but the usual one, nobody's password. None for anything else."""
    try:
        parts = urlsplit(url)
        port = parts.port
    except ValueError:
        return None
    host = (parts.hostname or "").lower().rstrip(".")
    if parts.scheme.lower() != "https" or parts.username is not None or parts.password is not None:
        return None
    if port not in (None, 443) or not HOST.fullmatch(host):
        return None
    path = parts.path or "/"
    if any(ord(ch) < 0x21 or ord(ch) > 0x7E for ch in path + parts.query):
        try:
            path, query = quote(path, safe="/%:@!$&'()*+,;=~-._"), quote(parts.query, safe="/%:@!$&'()*+,;=~-._?")
        except UnicodeError:  # half of an emoji: no address is written with one
            return None
    else:
        query = parts.query
    return host, path + (f"?{query}" if query else "")


def host_of(url: str) -> str:
    """The name a link leads to, as a person reads it: `youtu.be`, `maps.apple.com` (no `www.`)."""
    found = _split(url)
    return "" if found is None else found[0].removeprefix("www.")


# --- the hub's calls to the outside ---------------------------------------------------------------------------


def _addresses(name: str) -> list[str]:
    """Where a name leads, as this machine's own resolver says."""
    found = socket.getaddrinfo(name, 443, type=socket.SOCK_STREAM)
    return list(dict.fromkeys(str(one[4][0]) for one in found))


@dataclass(frozen=True)
class Came:
    """What a link led to: every address on the way (`chain`, the link itself first), the answer's number,
    what it says it is, and no more of it than was asked for."""

    chain: tuple[str, ...]
    code: int
    type: str
    data: bytes

    @property
    def url(self) -> str:
        return self.chain[-1]


class Outside:
    """The hub's calls to whatever a link in a text names. See the module's words for what it will and will
    not do. `resolve` says where a name leads and `transport` carries the call: a test stands in for both."""

    def __init__(
        self,
        *,
        resolve: Callable[[str], Sequence[str]] = _addresses,
        transport: httpx.BaseTransport | None = None,
        ticks: Callable[[], float] = time.monotonic,
        at_once: int = AT_ONCE,
    ) -> None:
        self._resolve = resolve
        self._ticks = ticks
        self._turns = threading.BoundedSemaphore(at_once)
        self._client = httpx.Client(
            timeout=httpx.Timeout(6.0, connect=4.0),
            follow_redirects=False,
            trust_env=False,  # no proxy of the machine's: the call goes to the address that was looked at
            transport=transport,
        )

    def close(self) -> None:
        self._client.close()

    def get(
        self, url: str, *, most: int, accept: str = "*/*", agent: str = AGENT, until: float | None = None
    ) -> Came | None:
        """What a link leads to, following it on at the most `HOPS` times: the first `most` bytes of it.
        None for a link the hub does not call, one that leads inside a building, one nothing answers at in
        time, and one that is longer than `most` where the whole of it is needed (a picture). `until` is
        the tick by which the whole of it must be done."""
        until = self._ticks() + BUDGET if until is None else until
        chain: list[str] = []
        with self._turns:
            for _hop in range(HOPS + 1):
                if len(url) > 4 * LINK_MAX or url in chain:
                    return None
                chain.append(url)
                came = self._one(url, most=most, accept=accept, agent=agent, until=until)
                if came is None:
                    return None
                code, headers, data = came
                where = headers.get("location", "")
                if code in (301, 302, 303, 307, 308) and where:
                    url = urljoin(url, where.strip())
                    continue
                kind = headers.get("content-type", "")
                return Came(tuple(chain), code, kind, data)
        return None

    def _one(
        self, url: str, *, most: int, accept: str, agent: str, until: float
    ) -> tuple[int, Mapping[str, str], bytes] | None:
        found = _split(url)
        if found is None:
            return None
        host, rest = found
        try:
            leads = [str(one) for one in self._resolve(host)]
        except (OSError, UnicodeError):
            return None
        if not leads or not all(on_the_internet(one) for one in leads):
            return None  # nowhere, or inside a building: not called
        address = leads[0]
        at = f"[{address}]" if ":" in address else address
        headers = {"Host": host, "User-Agent": agent, "Accept": accept, "Accept-Language": "en", **OUTSIDE}
        left = until - self._ticks()
        if left <= 0:
            return None
        try:
            with self._client.stream(
                "GET",
                f"https://{at}{rest}",
                headers=headers,
                extensions={"sni_hostname": host},
                timeout=httpx.Timeout(min(6.0, left), connect=min(4.0, left)),
            ) as answer:
                # The bytes as they come, not as httpx would unfold them: it unfolds each piece whole, and
                # 64 KB of gzip is 64 MB. What says it is packed is unfolded here, never past the most.
                how = answer.headers.get("content-encoding", "").strip().lower()
                if how not in PLAIN and how not in PACKED:
                    return None  # packed a way the hub did not ask for and does not unfold
                unfold = None if how in PLAIN else zlib.decompressobj(zlib.MAX_WBITS | 32)
                pieces = answer.iter_raw()
                if answer.is_stream_consumed:  # a test's stand-in, whole since it was made: nothing is left to unfold
                    pieces, unfold = iter((answer.content,)), None
                data = b""
                for piece in pieces:
                    data += piece if unfold is None else unfold.decompress(piece, most + 1 - len(data))
                    if len(data) > most or self._ticks() > until:
                        break
                if self._ticks() > until:
                    return None
                return answer.status_code, {k.lower(): v for k, v in answer.headers.items()}, data[: most + 1]
        except (httpx.HTTPError, OSError, ValueError, zlib.error):
            return None


# --- a place, read from a link --------------------------------------------------------------------------------


def _point(lat: object, lng: object) -> tuple[float, float] | None:
    try:
        at = (round(float(str(lat)), 6), round(float(str(lng)), 6))
    except ValueError:
        return None
    if not (-90 <= at[0] <= 90 and -180 <= at[1] <= 180) or at == (0.0, 0.0):
        return None
    return at


def _pair(value: str) -> tuple[float, float] | None:
    """`42.45,-71.13` as a place on the earth, where it is one."""
    hit = _PAIR.match(value)
    return _point(hit.group(1), hit.group(2)) if hit else None


def _tidy(value: object, most: int) -> str:
    return one_line(str(value or ""))[:most]


_MAPS = {
    "maps.apple.com": "Apple Maps",
    "maps.apple": "Apple Maps",
    "maps.google.com": "Google Maps",
    "maps.app.goo.gl": "Google Maps",
    "openstreetmap.org": "OpenStreetMap",
    "osm.org": "OpenStreetMap",
    "waze.com": "Waze",
    "ul.waze.com": "Waze",
}


def _map_site(host: str, path: str) -> str:
    if host in _MAPS:
        return _MAPS[host]
    if host in ("google.com", "goo.gl") and (path == "/maps" or path.startswith("/maps/")):
        return "Google Maps"
    if host == "bing.com" and (path == "/maps" or path.startswith("/maps/")):
        return "Bing Maps"
    return ""


def place_of(url: str) -> dict[str, Any] | None:
    """The place a map link names, read from the link itself: `{site, name, address, lat, lng}`, with
    `lat` and `lng` None where the link does not say them (a short link says nothing before it is
    followed). None for a link that is no map's."""
    try:
        parts = urlsplit(url)
    except ValueError:
        return None
    host = (parts.hostname or "").lower().removeprefix("www.")
    site = _map_site(host, parts.path)
    if not site or parts.scheme.lower() != "https":
        return None
    asked = {key.lower(): values[0] for key, values in parse_qs(parts.query, keep_blank_values=False).items()}
    point: tuple[float, float] | None = None
    name = address = ""

    def said(*keys: str) -> str:
        return next((asked[key] for key in keys if asked.get(key)), "")

    if site == "Apple Maps":
        point = _pair(said("coordinate")) or _pair(said("ll")) or _pair(said("sll")) or _pair(said("q"))
        name = said("name") or ("" if _pair(said("q")) else said("q"))
        address = said("address")
    elif site == "Google Maps":
        pin = re.search(rf"!3d({_NUMBER})!4d({_NUMBER})", parts.path + "?" + parts.query)
        view = re.search(rf"/@({_NUMBER}),({_NUMBER})[,/]", parts.path + "/")
        typed = said("q", "query", "destination", "daddr")
        point = (
            (_point(pin.group(1), pin.group(2)) if pin else None)
            or _pair(typed)
            or _pair(said("ll"))
            or (_point(view.group(1), view.group(2)) if view else None)
            or _pair(said("center"))
        )
        named = re.match(r"^/maps/(?:place|search)/([^/@]+)", parts.path)
        if named and not _pair(unquote(named.group(1).replace("+", " "))):
            name = unquote(named.group(1).replace("+", " "))
        elif typed and not _pair(typed):
            name = typed
    elif site == "OpenStreetMap":
        point = _point(said("mlat"), said("mlon")) if said("mlat") else None
        spot = re.match(rf"^map=\d+/({_NUMBER})/({_NUMBER})", parts.fragment)
        point = point or (_point(spot.group(1), spot.group(2)) if spot else None)
    elif site == "Waze":
        point = _pair(said("ll")) or _pair(said("to").removeprefix("ll."))
        name = said("q")
    elif site == "Bing Maps":
        point = _pair(said("cp").replace("~", ","))
        name = said("q")
    return {
        "site": site,
        "name": _tidy(name, 120),
        "address": _tidy(address, 240),
        "lat": None if point is None else point[0],
        "lng": None if point is None else point[1],
    }


# --- a video ----------------------------------------------------------------------------------------------------


def video_of(url: str) -> str | None:
    """YouTube's name for the video a link leads to, where it is one of YouTube's."""
    try:
        parts = urlsplit(url)
    except ValueError:
        return None
    host = (parts.hostname or "").lower().removeprefix("www.").removeprefix("m.").removeprefix("music.")
    if parts.scheme.lower() != "https":
        return None
    found = ""
    if host == "youtu.be":
        found = parts.path.strip("/").split("/")[0]
    elif host in ("youtube.com", "youtube-nocookie.com"):
        step = parts.path.strip("/").split("/")
        if step[0] == "watch":
            found = (parse_qs(parts.query).get("v") or [""])[0]
        elif step[0] in ("shorts", "live", "embed", "v") and len(step) > 1:
            found = step[1]
    return found if _VIDEO_ID.fullmatch(found) else None


# --- a page -----------------------------------------------------------------------------------------------------


class _Head(HTMLParser):
    """What a page says of itself at its start: its title, and what it asks to be shown as where it is
    shared (`og:title`, `og:image`, ...)."""

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.said: dict[str, str] = {}
        self.title = ""
        self._in_title = False
        self._done = False

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        if self._done:
            return
        if tag == "title" and not self.title:
            self._in_title = True
        elif tag == "meta":
            about = {key.lower(): (value or "") for key, value in attrs}
            name = (about.get("property") or about.get("name") or "").strip().lower()
            if name and about.get("content") and name not in self.said:
                self.said[name] = about["content"]
        elif tag == "body":
            self._done = True

    def handle_endtag(self, tag: str) -> None:
        if tag == "title":
            self._in_title = False
        elif tag == "head":
            self._done = True

    def handle_data(self, data: str) -> None:
        if self._in_title and len(self.title) < 400:
            self.title += data


def _letters(data: bytes, said: str) -> str:
    """A page's letters: as the answer names their kind, else as the page does, else UTF-8."""
    kind = "utf-8"
    named = re.search(r"charset=\"?([\w.:-]+)", said, re.IGNORECASE)
    if named is not None:
        kind = named.group(1)
    else:
        inside = re.search(rb"<meta[^>]+charset=[\"']?([\w.:-]+)", data[:4096], re.IGNORECASE)
        if inside is not None:
            kind = inside.group(1).decode("ascii", "replace")
    try:
        return data.decode(kind, "replace")
    except (LookupError, ValueError):
        return data.decode("utf-8", "replace")


def read_page(came: Came) -> dict[str, Any] | None:
    """What a page says of itself, for a card: `{title, about, site, picture}` (`picture`: where its
    picture is, or nothing). None for what is no page, or one that says nothing of itself."""
    if came.code != 200 or not re.match(r"^\s*(text/html|application/xhtml\+xml)\b", came.type, re.IGNORECASE):
        return None
    head = _Head()
    try:
        head.feed(_letters(came.data[:PAGE_MOST], came.type))
    except Exception:  # noqa: BLE001 - a page made to break the reader says nothing of itself
        return None
    said = head.said
    title = _tidy(said.get("og:title") or said.get("twitter:title") or head.title, 200)
    if not title:
        return None
    picture = (said.get("og:image:secure_url") or said.get("og:image") or said.get("twitter:image") or "").strip()
    picture = urljoin(came.url, picture) if picture else ""
    return {
        "title": title,
        "about": _tidy(said.get("og:description") or said.get("twitter:description") or said.get("description"), 300),
        "site": _tidy(said.get("og:site_name"), 60),
        "picture": picture if _split(picture) is not None and len(picture) <= 4 * LINK_MAX else "",
    }


def small_jpeg(data: bytes, wide: int = SHOWN_WIDE) -> bytes | None:
    """A stranger's picture, opened and written again as a JPEG no wider than `wide`. None for what is no
    picture, or one too big to open."""
    try:
        with Image.open(io.BytesIO(data), formats=["JPEG", "PNG", "GIF", "WEBP"]) as seen:
            if seen.width * seen.height > DOTS_MOST or seen.width < 8 or seen.height < 8:
                return None
            seen.draft("RGB", (wide, wide * 4))
            picture = seen.convert("RGB")
        if picture.width > wide:
            picture = picture.resize((wide, max(1, round(picture.height * wide / picture.width))))
        if picture.height > wide * 2:
            picture = picture.crop((0, 0, picture.width, wide * 2))
        out = io.BytesIO()
        picture.save(out, "JPEG", quality=80)
        return out.getvalue()
    except Exception:  # noqa: BLE001 - whatever a picture made to break the reader does, it is no picture
        return None


# --- the small map ----------------------------------------------------------------------------------------------


def _world(lat: float, lng: float, zoom: int) -> tuple[float, float]:
    """A place as dots on the map of the whole world at one zoom (256 dots a square)."""
    lat = max(-85.0, min(85.0, lat))
    across = 256 * 2**zoom
    x = (lng + 180.0) / 360.0 * across
    y = (1.0 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2.0 * across
    return x, y


def tiles_for(lat: float, lng: float, zoom: int = MAP_ZOOM, size: tuple[int, int] = MAP_SIZE) -> list[tuple[int, int]]:
    """The squares of the map a picture of `size` around a place is made of (`x`, `y` at `zoom`)."""
    x, y = _world(lat, lng, zoom)
    left, top = x - size[0] / 2, y - size[1] / 2
    most = 2**zoom
    return [
        (tx % most, ty)
        for ty in range(int(top // 256), int((top + size[1] - 1) // 256) + 1)
        for tx in range(int(left // 256), int((left + size[0] - 1) // 256) + 1)
        if 0 <= ty < most
    ]


def draw_map(
    lat: float,
    lng: float,
    tile: Callable[[int, int, int], bytes | None],
    *,
    zoom: int = MAP_ZOOM,
    size: tuple[int, int] = MAP_SIZE,
) -> bytes | None:
    """A small map around a place with a pin on it, as a JPEG. `tile` hands over one square of the map
    (`zoom`, `x`, `y`) or None. None when no square came."""
    x, y = _world(lat, lng, zoom)
    left, top = x - size[0] / 2, y - size[1] / 2
    most = 2**zoom
    canvas = Image.new("RGB", size, (229, 227, 223))
    got = 0
    for tx, ty in tiles_for(lat, lng, zoom, size):
        data = tile(zoom, tx, ty)
        if not data:
            continue
        try:
            with Image.open(io.BytesIO(data), formats=["PNG", "JPEG"]) as seen:
                if seen.size != (256, 256):
                    continue
                square = seen.convert("RGB")
        except Exception:  # noqa: BLE001 - a square that is no picture is left grey
            continue
        # the square's own place on the canvas; the world goes round, so its column may be one turn on
        column = min((tx + turn * most for turn in (-1, 0, 1)), key=lambda c: abs(c * 256 - left))
        canvas.paste(square, (round(column * 256 - left), round(ty * 256 - top)))
        got += 1
    if not got:
        return None
    draw = ImageDraw.Draw(canvas, "RGBA")
    cx, cy = size[0] // 2, size[1] // 2
    # the pin stands on the place: its point is the middle of the picture
    draw.ellipse((cx - 8, cy - 3, cx + 8, cy + 3), fill=(0, 0, 0, 60))
    draw.polygon([(cx - 10, cy - 20), (cx + 10, cy - 20), (cx, cy)], fill=(211, 47, 47, 255))
    draw.ellipse((cx - 13, cy - 40, cx + 13, cy - 14), fill=(211, 47, 47, 255), outline=(255, 255, 255, 255), width=2)
    draw.ellipse((cx - 4, cy - 31, cx + 4, cy - 23), fill=(255, 255, 255, 255))
    font = ImageFont.load_default()
    box = draw.textbbox((0, 0), MAP_CREDIT, font=font)
    wide, high = box[2] - box[0] + 8, box[3] - box[1] + 6
    draw.rectangle((size[0] - wide, size[1] - high, size[0], size[1]), fill=(255, 255, 255, 200))
    draw.text((size[0] - wide + 4, size[1] - high + 2 - box[1]), MAP_CREDIT, fill=(60, 60, 60, 255), font=font)
    out = io.BytesIO()
    canvas.save(out, "JPEG", quality=82)
    return out.getvalue()


# --- what a link leads to ---------------------------------------------------------------------------------------


@dataclass
class Previews:
    """What the links in the texts lead to. `of` looks at one link; a link that led to nothing is left
    alone for a while (`FAILED_FOR`)."""

    outside: Outside
    tiles: str = TILES
    ticks: Callable[[], float] = time.monotonic
    _failed: dict[str, float] = field(default_factory=dict)
    _lock: threading.Lock = field(default_factory=threading.Lock)

    def close(self) -> None:
        self.outside.close()

    def of(self, url: str, *, maps: bool = True) -> tuple[dict[str, Any], bytes | None] | None:
        """What a link leads to, and the picture that goes with it (a JPEG) where there is one: a video
        (`{"is": "video", site, title, by}`), a place (`{"is": "place", site, name, address, lat, lng}`)
        or a page (`{"is": "page", site, title, about}`), each with `host` and `image` (whether there is a
        picture). `maps`: whether a place gets its small map drawn. None for a link that leads to nothing
        the hub can show."""
        now = self.ticks()
        with self._lock:
            tried = self._failed.get(url)
            if tried is not None and now - tried < FAILED_FOR:
                return None
        found = self._look(url, maps=maps, until=now + BUDGET)
        with self._lock:
            if found is None:
                if len(self._failed) > 500:
                    self._failed.clear()
                self._failed[url] = now
            else:
                self._failed.pop(url, None)
        return found

    def _look(self, url: str, *, maps: bool, until: float) -> tuple[dict[str, Any], bytes | None] | None:
        if _split(url) is None:
            return None
        video = video_of(url)
        if video is not None:
            return self._video(url, video, until)
        place = place_of(url)
        if place is not None and place["lat"] is not None:
            return self._place(url, place, maps, until)  # the link says where: nothing is asked of its site
        came = self.outside.get(url, most=PAGE_MOST, accept="text/html,application/xhtml+xml", until=until)
        if came is None:
            # a map's link that could not be followed is still a map's link
            return None if place is None or not place["name"] else self._place(url, place, maps, until)
        for step in came.chain[1:]:
            video = video_of(step)
            if video is not None:
                return self._video(url, video, until)
            further = place_of(step)
            if further is not None:
                place = _fuller(place, further)
        if place is not None:
            if place["lat"] is None and not place["name"] and not place["address"]:
                return None
            return self._place(url, place, maps, until)
        page = read_page(came)
        if page is None:
            return None
        image = None
        if page["picture"]:
            got = self.outside.get(page["picture"], most=IMAGE_MOST, accept="image/*", until=until)
            if got is not None and got.code == 200 and len(got.data) <= IMAGE_MOST:
                image = small_jpeg(got.data)
        host = host_of(came.url)
        return (
            {
                "is": "page",
                "url": url,
                "host": host,
                "site": page["site"] or host,
                "title": page["title"],
                "about": page["about"],
                "image": image is not None,
            },
            image,
        )

    def _video(self, url: str, video: str, until: float) -> tuple[dict[str, Any], bytes | None] | None:
        watch = f"https://www.youtube.com/watch?v={video}"
        asked = f"https://www.youtube.com/oembed?url={quote(watch, safe='')}&format=json"
        title = by = ""
        came = self.outside.get(asked, most=SMALL_MOST, accept="application/json", until=until)
        if came is not None and came.code == 200 and len(came.data) <= SMALL_MOST:
            try:
                told = json.loads(came.data)
            except ValueError:
                told = None
            if isinstance(told, dict):
                title, by = _tidy(told.get("title"), 200), _tidy(told.get("author_name"), 80)
        image = None
        got = self.outside.get(f"https://i.ytimg.com/vi/{video}/mqdefault.jpg", most=IMAGE_MOST, until=until)
        if got is not None and got.code == 200 and len(got.data) <= IMAGE_MOST:
            image = small_jpeg(got.data)
        if not title and image is None:
            return None
        found = {
            "is": "video",
            "url": url,
            "host": host_of(url),
            "site": "YouTube",
            "title": title or "A video on YouTube",
            "by": by,
            "image": image is not None,
        }
        return found, image

    def _place(
        self, url: str, place: Mapping[str, Any], maps: bool, until: float
    ) -> tuple[dict[str, Any], bytes | None]:
        image = None
        if maps and place["lat"] is not None:
            image = draw_map(float(place["lat"]), float(place["lng"]), lambda z, x, y: self._tile(z, x, y, until))
        return {"is": "place", "url": url, "host": host_of(url), **place, "image": image is not None}, image

    def map_of(self, lat: float, lng: float) -> bytes | None:
        """The small map around a place, as a JPEG: for a place that came as a card and not as a link."""
        until = self.ticks() + BUDGET
        return draw_map(lat, lng, lambda z, x, y: self._tile(z, x, y, until))

    def _tile(self, zoom: int, x: int, y: int, until: float) -> bytes | None:
        try:
            at = self.tiles.format(z=zoom, x=x, y=y)
        except (KeyError, IndexError, ValueError):
            return None
        came = self.outside.get(at, most=TILE_MOST, accept="image/png", agent=MAP_AGENT, until=until)
        if came is None or came.code != 200 or len(came.data) > TILE_MOST:
            return None
        return came.data


def _fuller(first: Mapping[str, Any] | None, then: Mapping[str, Any]) -> dict[str, Any]:
    """Two readings of one place, the later filling what the earlier left out; the two numbers go together."""
    if first is None:
        return dict(then)
    out = dict(first)
    for key in ("name", "address"):
        out[key] = then[key] or first[key]
    if then["lat"] is not None:
        out["lat"], out["lng"] = then["lat"], then["lng"]
    return out


# --- its setting, as a manager may set it -------------------------------------------------------------------------

DEFAULT_TEXT_PREVIEWS: dict[str, Any] = {"links": True, "maps": True}
"""The `text_previews` setting to start with. Both on: a link in a text shows what it leads to, and a place gets its
small map. The hub looks, on the public internet only, and only when somebody opens the conversation."""


def clean_text_previews(data: Mapping[str, Any]) -> dict[str, Any]:
    """Whether the hub looks at the links in a text (`links`) and draws a place's small map (`maps`), as
    the app may set them, checked. Raises ValueError on a bad value."""
    out: dict[str, Any] = {}
    for key in ("links", "maps"):
        value = data.get(key, DEFAULT_TEXT_PREVIEWS[key])
        if not isinstance(value, bool):
            raise ValueError(f"{key} must be true or false")
        out[key] = value
    return out


__all__ = [
    "AGENT",
    "DEFAULT_TEXT_PREVIEWS",
    "LINKS_MOST",
    "MAP_AGENT",
    "TILES",
    "Came",
    "Outside",
    "Previews",
    "clean_text_previews",
    "draw_map",
    "host_of",
    "links_in",
    "place_of",
    "read_page",
    "small_jpeg",
    "tiles_for",
    "video_of",
]
