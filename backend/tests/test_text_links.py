"""What the links in a text lead to (`pos.text_links`, docs/text-inbox.md): which links are looked at, what
the hub will and will not call for one, how a place and a video are read from a link, and what a page says
of itself. The internet is stood in for (`Net`): names that lead to addresses, and what answers at each.
Nothing here reaches it."""

from __future__ import annotations

import gzip
import io
import json
import tracemalloc
import zlib
from typing import Any

import httpx
import pytest
from PIL import Image

from pos import text_links
from pos.text_links import (
    AGENT,
    FAILED_FOR,
    HOPS,
    MAP_AGENT,
    Came,
    Outside,
    Previews,
    draw_map,
    host_of,
    links_in,
    place_of,
    read_page,
    small_jpeg,
    tiles_for,
    video_of,
)

from .textfiles import picture

OUT = "93.184.216.34"
"""An address on the internet, for the names of these tests."""


class Net:
    """The internet as the hub meets it. `names`: where each name leads. `pages`: what answers at a name
    and a path (a number, headers and bytes, or something to call). `calls`: every call that was made, as
    (the name it was made under, the address it went to, the path)."""

    def __init__(self) -> None:
        self.names: dict[str, list[str]] = {}
        self.pages: dict[tuple[str, str], Any] = {}
        self.calls: list[tuple[str, str, str]] = []
        self.requests: list[httpx.Request] = []
        self.now = 1000.0
        self.takes = 0.0  # how long each call takes, on the tests' clock

    def at(self, url: str, code: int = 200, content: bytes | str = b"", **headers: str) -> None:
        """Something answers at an address: its name then leads to the internet."""
        parts = httpx.URL(url)
        self.names.setdefault(parts.host, [OUT])
        body = content.encode() if isinstance(content, str) else content
        self.pages[(parts.host, parts.raw_path.decode())] = (code, headers, body)

    def resolve(self, name: str) -> list[str]:
        if name not in self.names:
            raise OSError("no such name")
        return self.names[name]

    def __call__(self, request: httpx.Request) -> httpx.Response:
        name = request.headers["host"]
        self.calls.append((name, request.url.host, request.url.raw_path.decode()))
        self.requests.append(request)
        self.now += self.takes
        found = self.pages.get((name, request.url.raw_path.decode()))
        if found is None:
            return httpx.Response(404)
        if callable(found):
            return found(request)
        code, headers, body = found
        return httpx.Response(code, headers=headers, content=body)

    def outside(self) -> Outside:
        return Outside(resolve=self.resolve, transport=httpx.MockTransport(self), ticks=lambda: self.now)

    def previews(self) -> Previews:
        return Previews(self.outside(), ticks=lambda: self.now)

    def asked(self) -> list[str]:
        """The names that were called, in order, each once."""
        return list(dict.fromkeys(name for name, _, _ in self.calls))


# --- which links ---------------------------------------------------------------------------------------------


def test_the_links_of_a_text_are_its_first_two_https_ones_without_the_sentence_around_them():
    body = (
        "I'm here https://maps.apple.com/?ll=42.4525,-71.1370&q=Home. Watch this (https://youtu.be/dQw4w9WgXcQ)! "
        "and https://example.com/third"
    )
    assert links_in(body) == ["https://maps.apple.com/?ll=42.4525,-71.1370&q=Home", "https://youtu.be/dQw4w9WgXcQ"]
    assert links_in("see https://en.wikipedia.org/wiki/Dim_sum_(disambiguation)") == [
        "https://en.wikipedia.org/wiki/Dim_sum_(disambiguation)"
    ]
    assert links_in("https://example.com/a https://example.com/a") == ["https://example.com/a"]


@pytest.mark.parametrize(
    "body",
    [
        "",
        "no link at all",
        "http://example.com/plain",  # not https
        "https://10.0.0.5/admin",  # a number, not a name
        "https://localhost/x",  # a name without a dot
        "https://example.com:8443/x",  # a port
        "https://pat:secret@example.com/x",  # somebody's password
        "https://" + "a" * 700 + ".com/",
        None,
        42,
    ],
)
def test_a_link_the_hub_would_not_call_is_no_link(body):
    assert links_in(body) == []


def test_a_link_s_host_is_named_as_a_person_reads_it():
    assert host_of("https://www.YouTube.com/watch?v=x") == "youtube.com"
    assert host_of("https://maps.app.goo.gl/abc") == "maps.app.goo.gl"
    assert host_of("ftp://example.com") == ""


# --- the hub's calls to the outside ---------------------------------------------------------------------------


def test_a_call_goes_to_the_address_that_was_looked_at_under_the_name_and_says_nothing_of_the_restaurant():
    net = Net()
    net.at("https://example.com/menu?x=1", content="<html>", **{"content-type": "text/html"})
    came = net.outside().get("https://example.com/menu?x=1", most=1000)
    assert came == Came(("https://example.com/menu?x=1",), 200, "text/html", b"<html>")
    assert net.calls == [("example.com", OUT, "/menu?x=1")]
    (request,) = net.requests
    assert request.extensions["sni_hostname"] == "example.com", "the name's certificate is the one checked"
    assert request.headers["user-agent"] == AGENT and "China" not in AGENT and "pos" not in AGENT.lower()
    assert request.headers["connection"] == "close"
    assert "cookie" not in request.headers and "authorization" not in request.headers
    assert "referer" not in request.headers


@pytest.mark.parametrize(
    "leads",
    [
        ["127.0.0.1"],
        ["10.0.0.20"],  # a printer
        ["192.168.1.1"],
        ["172.16.0.9"],  # the hub
        ["169.254.169.254"],  # a cloud's pages about itself
        ["100.64.0.1"],
        ["::1"],
        ["fd00::1"],
        ["::ffff:10.0.0.1"],
        [OUT, "10.0.0.1"],  # one address outside and one inside: not called at all
        [],
    ],
)
def test_a_name_that_leads_inside_a_building_is_not_called(leads):
    net = Net()
    net.at("https://sneaky.example.com/", content="secrets")
    net.names["sneaky.example.com"] = leads
    assert net.outside().get("https://sneaky.example.com/", most=1000) is None
    assert net.calls == []


@pytest.mark.parametrize(
    "url",
    [
        "http://example.com/",
        "https://93.184.216.34/",
        "https://example.com:444/",
        "https://user@example.com/",
        "https://nowhere.example.com/",  # no such name
        "file:///etc/passwd",
        "gopher://example.com/",
        "",
    ],
)
def test_what_is_no_https_name_is_not_called(url):
    net = Net()
    net.at("https://example.com/", content="x")
    assert net.outside().get(url, most=1000) is None
    assert net.calls == []


def test_a_link_is_followed_on_a_few_times_and_each_step_is_looked_at():
    net = Net()
    net.at("https://short.example.com/a", 302, location="https://www.example.org/b?x=1")
    net.at("https://www.example.org/b?x=1", 301, location="/c")
    net.at("https://www.example.org/c", content="there", **{"content-type": "text/plain"})
    came = net.outside().get("https://short.example.com/a", most=1000)
    assert came is not None
    assert came.chain == ("https://short.example.com/a", "https://www.example.org/b?x=1", "https://www.example.org/c")
    assert (came.url, came.code, came.data) == ("https://www.example.org/c", 200, b"there")


def test_a_link_that_leads_on_to_somewhere_inside_is_dropped_there():
    net = Net()
    net.at("https://short.example.com/a", 302, location="https://printer.example.com/status")
    net.at("https://printer.example.com/status", content="toner low")
    net.names["printer.example.com"] = ["10.0.0.20"]
    assert net.outside().get("https://short.example.com/a", most=1000) is None
    assert net.asked() == ["short.example.com"]
    for where in ("http://example.com/", "https://127.0.0.1/", "file:///etc/passwd", "//10.0.0.1/"):
        net.at("https://short.example.com/b", 302, location=where)
        assert net.outside().get("https://short.example.com/b", most=1000) is None, where


def test_a_link_that_leads_on_for_ever_or_in_a_ring_is_given_up():
    net = Net()
    for n in range(HOPS + 2):
        net.at(f"https://example.com/{n}", 302, location=f"/{n + 1}")
    assert net.outside().get("https://example.com/0", most=1000) is None
    assert len(net.calls) == HOPS + 1
    net.at("https://example.com/ring", 302, location="/ring")
    assert net.outside().get("https://example.com/ring", most=1000) is None


def test_no_more_is_read_than_was_asked_for():
    net = Net()
    sent: list[int] = []

    def endless(request: httpx.Request) -> httpx.Response:
        def pieces():
            for n in range(1000):
                sent.append(n)
                yield b"x" * 1000

        return httpx.Response(200, content=pieces())

    net.names["big.example.com"] = [OUT]
    net.pages[("big.example.com", "/")] = endless
    came = net.outside().get("https://big.example.com/", most=5000)
    assert came is not None and len(came.data) == 5001, "one byte more than asked: the caller can tell it was cut"
    assert len(sent) < 10, "the rest was never taken"


def packed_answer(data: bytes, how: str, *, at_once: int = 65536) -> Any:
    """What answers a call with `data` as it is and says it is packed `how`, a piece of the wire at a time."""

    def answer(request: httpx.Request) -> httpx.Response:
        assert request.headers["accept-encoding"] == "identity", "the hub asks for it plain"
        pieces = (data[at : at + at_once] for at in range(0, len(data), at_once))
        return httpx.Response(200, headers={"content-type": "text/html", "content-encoding": how}, content=pieces)

    return answer


def test_an_answer_that_comes_packed_is_unfolded_no_further_than_was_asked_for():
    """The hub asks for a page plain, and a server may send it packed all the same. Each piece used to be
    unfolded whole before the count was made: 65 KB of gzip was one piece of 64 MB, for a page the hub keeps
    half a megabyte of. It is unfolded here now, a piece at a time and never past the most."""
    net = Net()
    plain = b"\0" * (64 * 1024 * 1024)
    folded = gzip.compress(plain, 9)
    assert len(folded) < 70_000
    net.names["bomb.example.com"] = [OUT]
    net.pages[("bomb.example.com", "/")] = packed_answer(folded, "gzip")
    outside = net.outside()
    tracemalloc.start()
    try:
        came = outside.get("https://bomb.example.com/", most=text_links.PAGE_MOST)
        _, most_held = tracemalloc.get_traced_memory()
    finally:
        tracemalloc.stop()
    assert came is not None and len(came.data) == text_links.PAGE_MOST + 1, "cut, and the caller can tell"
    assert most_held < 8 * text_links.PAGE_MOST, f"{most_held} bytes were held for a page of {text_links.PAGE_MOST}"


@pytest.mark.parametrize("how", ["gzip", "x-gzip", "deflate", "GZip"])
def test_a_small_page_that_comes_packed_is_read_all_the_same(how):
    page = b"<html><head><title>Dumplings tonight</title></head></html>"
    folded = gzip.compress(page) if "gzip" in how.lower() else zlib.compress(page)
    net = Net()
    net.names["packed.example.com"] = [OUT]
    net.pages[("packed.example.com", "/")] = packed_answer(folded, how, at_once=7)
    came = net.outside().get("https://packed.example.com/", most=1000)
    assert came is not None and came.data == page
    assert read_page(came) is not None and read_page(came)["title"] == "Dumplings tonight"


ODD_ANSWERS = {
    "packed a way the hub did not ask for and does not unfold": (b"whatever this is", "br"),
    "packed another such way": (b"whatever this is", "zstd"),
    "packed twice": (gzip.compress(gzip.compress(b"twice", mtime=0), mtime=0), "gzip, gzip"),
    "says it is packed, and is not": (b"not packed at all", "gzip"),
    "a true beginning, and then no packing at all": (gzip.compress(b"", mtime=0)[:10] + b"\xff" * 40, "gzip"),
}


@pytest.mark.parametrize("which", list(ODD_ANSWERS))
def test_an_answer_packed_another_way_or_badly_is_not_read(which):
    data, how = ODD_ANSWERS[which]
    net = Net()
    net.names["odd.example.com"] = [OUT]
    net.pages[("odd.example.com", "/")] = packed_answer(data, how)
    assert net.outside().get("https://odd.example.com/", most=1000) is None


def test_a_link_with_half_an_emoji_in_it_is_no_link():
    """Such a link raised where it was read. No text holds one any more (`pos.words.keepable`); the reader
    does not fail on it all the same."""
    assert links_in("see https://example.com/a\ud83d ok") == []
    assert host_of("https://example.com/?q=\ud83d") == ""
    assert net_is_not_called_for("https://example.com/\ud83d")


def net_is_not_called_for(url: str) -> bool:
    net = Net()
    net.at("https://example.com/", content="here")
    return net.outside().get(url, most=1000) is None and net.calls == []


def test_a_look_that_takes_too_long_is_given_up():
    net = Net()
    net.at("https://slow.example.com/a", 302, location="/b")
    net.at("https://slow.example.com/b", content="late")
    net.takes = 7.0  # each call: seven seconds on the tests' clock
    assert net.outside().get("https://slow.example.com/a", most=1000) is None
    net.takes = 1.0
    assert net.outside().get("https://slow.example.com/a", most=1000) is not None


def test_a_name_nothing_answers_at_gives_nothing():
    def down(request: httpx.Request) -> httpx.Response:
        raise httpx.ConnectError("no route")

    outside = Outside(resolve=lambda _name: [OUT], transport=httpx.MockTransport(down))
    assert outside.get("https://example.com/", most=1000) is None
    outside.close()


# --- a place ---------------------------------------------------------------------------------------------------


def place(site: str, lat: float | None = None, lng: float | None = None, name: str = "", address: str = "") -> dict:
    return {"site": site, "name": name, "address": address, "lat": lat, "lng": lng}


@pytest.mark.parametrize(
    ("url", "found"),
    [
        (
            "https://maps.apple.com/?ll=42.4525,-71.1370&q=Dropped%20Pin",
            place("Apple Maps", 42.4525, -71.137, "Dropped Pin"),
        ),
        ("https://maps.apple.com/?q=42.4525,-71.1370", place("Apple Maps", 42.4525, -71.137)),
        (
            "https://maps.apple.com/place?address=27%20Converse%20Pl%2C%20Winchester&coordinate=42.452,-71.137&name=China%20Sky",
            place("Apple Maps", 42.452, -71.137, "China Sky", "27 Converse Pl, Winchester"),
        ),
        ("https://maps.apple/p/AbCdEf", place("Apple Maps")),  # a short link: followed before it says anything
        ("https://maps.google.com/?q=42.4500,-71.1300", place("Google Maps", 42.45, -71.13)),
        ("https://www.google.com/maps?q=loc:42.45,-71.13", place("Google Maps", 42.45, -71.13)),
        (
            "https://www.google.com/maps/place/China+Sky/@42.4530,-71.1400,17z/data=!3m1!4b1!4m6!3m5!1s0x0!8m2!3d42.4521234!4d-71.1370001!16s",
            place("Google Maps", 42.452123, -71.137, "China Sky"),  # the pin, not where the map was looked at from
        ),
        ("https://www.google.com/maps/@42.45,-71.13,15z", place("Google Maps", 42.45, -71.13)),
        (
            "https://www.google.com/maps/search/?api=1&query=27+Converse+Pl+Winchester",
            place("Google Maps", name="27 Converse Pl Winchester"),
        ),
        ("https://maps.app.goo.gl/abc123?g_st=ic", place("Google Maps")),
        ("https://goo.gl/maps/abc123", place("Google Maps")),
        (
            "https://www.openstreetmap.org/?mlat=42.45&mlon=-71.13#map=16/42.40/-71.10",
            place("OpenStreetMap", 42.45, -71.13),
        ),
        ("https://www.openstreetmap.org/#map=16/42.4500/-71.1300", place("OpenStreetMap", 42.45, -71.13)),
        ("https://waze.com/ul?ll=42.45,-71.13&navigate=yes", place("Waze", 42.45, -71.13)),
        ("https://www.bing.com/maps?cp=42.45~-71.13&lvl=16", place("Bing Maps", 42.45, -71.13)),
        ("https://maps.apple.com/?ll=91,200", place("Apple Maps")),  # nowhere on the earth
        ("https://maps.apple.com/?ll=0,0", place("Apple Maps")),  # what a phone says when it does not know
    ],
)
def test_a_place_is_read_from_the_map_link_itself(url, found):
    assert place_of(url) == found


@pytest.mark.parametrize(
    "url",
    [
        "https://www.google.com/search?q=42.45,-71.13",  # Google, and no map
        "https://example.com/maps?ll=42.45,-71.13",
        "http://maps.apple.com/?ll=42.45,-71.13",
        "https://goo.gl/abc",
        "not a link",
        "",
    ],
)
def test_what_is_no_map_s_link_is_no_place(url):
    assert place_of(url) is None


# --- a video ---------------------------------------------------------------------------------------------------


@pytest.mark.parametrize(
    "url",
    [
        "https://youtu.be/dQw4w9WgXcQ?si=abc",
        "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=3",
        "https://m.youtube.com/shorts/dQw4w9WgXcQ",
        "https://music.youtube.com/watch?v=dQw4w9WgXcQ",
        "https://youtube.com/live/dQw4w9WgXcQ",
        "https://www.youtube.com/embed/dQw4w9WgXcQ",
    ],
)
def test_a_youtube_link_names_its_video(url):
    assert video_of(url) == "dQw4w9WgXcQ"


@pytest.mark.parametrize(
    "url",
    [
        "https://youtube.com/watch?v=short",
        "https://www.youtube.com/watch?v=../../etc/passwd",
        "https://www.youtube.com/@somebody",
        "https://notyoutube.com/watch?v=dQw4w9WgXcQ",
        "http://youtu.be/dQw4w9WgXcQ",
        "",
    ],
)
def test_what_is_no_video_s_link_names_none(url):
    assert video_of(url) is None


# --- a page ----------------------------------------------------------------------------------------------------

PAGE = """<!doctype html><html><head>
<title>Lunch &amp; dinner | Golden Wok</title>
<meta property="og:title" content="Golden Wok: lunch &amp; dinner">
<meta property="og:description" content="Open  every day.
Dim sum on weekends.">
<meta property="og:site_name" content="Golden Wok">
<meta property="og:image" content="/img/front.jpg">
</head><body><meta property="og:title" content="not this one"><h1>Hi</h1></body></html>"""


def html(url: str, text: str, kind: str = "text/html; charset=utf-8") -> Came:
    return Came((url,), 200, kind, text.encode("utf-8"))


def test_a_page_says_what_it_is_shown_as():
    assert read_page(html("https://goldenwok.example.com/menu/", PAGE)) == {
        "title": "Golden Wok: lunch & dinner",
        "about": "Open every day. Dim sum on weekends.",
        "site": "Golden Wok",
        "picture": "https://goldenwok.example.com/img/front.jpg",
    }


def test_a_page_without_the_tags_goes_by_its_title_and_one_that_says_nothing_is_none():
    plain = read_page(html("https://example.com/", "<html><head><title> Our  menu </title></head></html>"))
    assert plain == {"title": "Our menu", "about": "", "site": "", "picture": ""}
    assert read_page(html("https://example.com/", "<html><body>hello</body></html>")) is None
    assert read_page(html("https://example.com/", "<title>A PDF</title>", kind="application/pdf")) is None
    assert read_page(Came(("https://example.com/",), 404, "text/html", b"<title>Not found</title>")) is None
    assert read_page(html("https://example.com/", "<title>x</title><<<<!---->>>" + "<" * 5000)) is not None


def test_a_page_s_picture_that_the_hub_would_not_call_is_left_out():
    for where in ("http://example.com/a.jpg", "https://10.0.0.1/a.jpg", "data:image/png;base64,AAAA", "javascript:x"):
        page = read_page(html("https://example.com/", f'<title>x</title><meta property="og:image" content="{where}">'))
        assert page is not None and page["picture"] == "", where


def test_a_page_s_letters_are_read_as_the_page_writes_them():
    words = '<html><head><meta charset="gb2312"><title>点心菜单</title></head></html>'.encode("gb2312")
    assert read_page(Came(("https://example.com/",), 200, "text/html", words))["title"] == "点心菜单"
    named = "<title>Café</title>".encode("latin-1")
    assert read_page(Came(("https://example.com/",), 200, "text/html; charset=ISO-8859-1", named))["title"] == "Café"
    unknown = Came(("https://example.com/",), 200, "text/html; charset=klingon", b"<title>Menu</title>")
    assert read_page(unknown)["title"] == "Menu"


def test_a_stranger_s_picture_is_written_again_small_and_what_is_none_is_dropped(monkeypatch):
    out = small_jpeg(picture("PNG", (2000, 1000)))
    assert out is not None
    shown = Image.open(io.BytesIO(out))
    assert (shown.format, shown.size) == ("JPEG", (640, 320))
    assert small_jpeg(picture("JPEG", (300, 200))) is not None
    for data in (b"", b"<svg xmlns='http://www.w3.org/2000/svg'/>", b"\xff\xd8\xff broken", picture("PNG", (4, 4))):
        assert small_jpeg(data) is None
    assert small_jpeg(picture("TIFF", (300, 200))) is None, "only the kinds a page shows are opened"
    monkeypatch.setattr(text_links, "DOTS_MOST", 1000)
    assert small_jpeg(picture("PNG", (200, 200))) is None, "a picture too big to open is not opened"


# --- the small map ---------------------------------------------------------------------------------------------


def test_the_small_map_is_made_of_the_few_squares_around_the_pin():
    squares = tiles_for(42.4525, -71.137)
    assert 2 <= len(squares) <= 6
    assert all(9905 <= x <= 9912 and 12105 <= y <= 12110 for x, y in squares), squares
    asked: list[tuple[int, int, int]] = []

    def tile(zoom: int, x: int, y: int) -> bytes:
        asked.append((zoom, x, y))
        return picture("PNG", (256, 256), (170, 211, 223))

    out = draw_map(42.4525, -71.137, tile)
    assert out is not None and sorted(asked) == sorted((15, x, y) for x, y in squares)
    drawn = Image.open(io.BytesIO(out))
    assert (drawn.format, drawn.size) == ("JPEG", (512, 256))
    red, green, blue = drawn.convert("RGB").getpixel((256, 128 - 8))
    assert red > 180 and green < 90 and blue < 90, "the pin stands on the middle"
    corner = drawn.convert("RGB").getpixel((5, 5))
    assert abs(corner[0] - 170) < 12 and abs(corner[2] - 223) < 12, "the squares are the map"


def test_a_map_no_square_came_for_is_none_and_a_square_that_is_no_square_is_left_out():
    assert draw_map(42.4525, -71.137, lambda z, x, y: None) is None
    assert draw_map(42.4525, -71.137, lambda z, x, y: b"not a picture") is None
    assert draw_map(42.4525, -71.137, lambda z, x, y: picture("PNG", (64, 64))) is None
    first = tiles_for(42.4525, -71.137)[0]
    some = draw_map(42.4525, -71.137, lambda z, x, y: picture("PNG", (256, 256)) if (x, y) == first else None)
    assert some is not None, "the squares that came are shown, the rest stays grey"
    assert tiles_for(0.0, 179.9999)  # the far side of the world has squares too
    assert draw_map(89.9, 179.9999, lambda z, x, y: picture("PNG", (256, 256))) is not None


# --- what a link leads to --------------------------------------------------------------------------------------

WATCH = "https://www.youtube.com/oembed?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3DdQw4w9WgXcQ&format=json"
STILL = "https://i.ytimg.com/vi/dQw4w9WgXcQ/mqdefault.jpg"


def youtube(net: Net) -> None:
    told = {
        "title": "How we fold 600 dumplings a day",
        "author_name": "Golden Wok",
        "thumbnail_url": "https://evil.example.com/x.jpg",
    }
    net.at(WATCH, content=json.dumps(told), **{"content-type": "application/json"})
    net.at(STILL, content=picture("JPEG", (320, 180)), **{"content-type": "image/jpeg"})


def test_a_youtube_link_shows_the_video_s_title_and_its_still():
    net = Net()
    youtube(net)
    found, image = net.previews().of("https://youtu.be/dQw4w9WgXcQ?si=abc")
    assert found == {
        "is": "video",
        "url": "https://youtu.be/dQw4w9WgXcQ?si=abc",
        "host": "youtu.be",
        "site": "YouTube",
        "title": "How we fold 600 dumplings a day",
        "by": "Golden Wok",
        "image": True,
    }
    assert image is not None and Image.open(io.BytesIO(image)).size == (320, 180)
    assert net.asked() == ["www.youtube.com", "i.ytimg.com"], "YouTube's own two names, and no other the answer names"


def test_a_video_youtube_says_nothing_of_still_shows_its_still_and_one_with_nothing_shows_nothing():
    net = Net()
    net.at(STILL, content=picture("JPEG", (320, 180)))
    net.names["www.youtube.com"] = [OUT]
    found, image = net.previews().of("https://www.youtube.com/watch?v=dQw4w9WgXcQ")
    assert (found["title"], found["by"], found["image"]) == ("A video on YouTube", "", True) and image is not None
    gone = Net()
    gone.names.update({"www.youtube.com": [OUT], "i.ytimg.com": [OUT]})
    assert gone.previews().of("https://www.youtube.com/watch?v=dQw4w9WgXcQ") is None


def tiles(net: Net) -> None:
    net.names["tile.openstreetmap.org"] = [OUT]
    for x, y in tiles_for(42.4525, -71.137):
        net.at(f"https://tile.openstreetmap.org/15/{x}/{y}.png", content=picture("PNG", (256, 256), (170, 211, 223)))


def test_a_map_link_that_says_where_shows_a_small_map_and_asks_nothing_of_the_map_s_own_site():
    net = Net()
    tiles(net)
    net.at("https://maps.apple.com/?ll=42.4525,-71.1370&q=Dropped%20Pin", content="<title>Apple Maps</title>")
    found, image = net.previews().of("https://maps.apple.com/?ll=42.4525,-71.1370&q=Dropped%20Pin")
    assert found == {
        "is": "place",
        "url": "https://maps.apple.com/?ll=42.4525,-71.1370&q=Dropped%20Pin",
        "host": "maps.apple.com",
        "site": "Apple Maps",
        "name": "Dropped Pin",
        "address": "",
        "lat": 42.4525,
        "lng": -71.137,
        "image": True,
    }
    assert image is not None and Image.open(io.BytesIO(image)).size == (512, 256)
    assert net.asked() == ["tile.openstreetmap.org"]
    assert {request.headers["user-agent"] for request in net.requests} == {MAP_AGENT}
    assert all("42.45" not in path and "71.13" not in path for _, _, path in net.calls), "the squares, not the spot"


def test_with_maps_off_a_place_is_shown_by_its_name_and_nothing_is_called():
    net = Net()
    tiles(net)
    found, image = net.previews().of("https://maps.google.com/?q=42.4525,-71.1370", maps=False)
    assert (found["is"], found["lat"], found["image"], image) == ("place", 42.4525, False, None)
    assert net.calls == []


def test_a_short_map_link_is_followed_to_the_long_one():
    net = Net()
    tiles(net)
    long = "https://www.google.com/maps/place/China+Sky/@42.45,-71.14,17z/data=!3m1!4b1!4m6!3m5!1s0x0!8m2!3d42.4525!4d-71.137!16s"
    net.at("https://maps.app.goo.gl/abc123", 302, location=long)
    net.at(long, content="<title>Google Maps</title>", **{"content-type": "text/html"})
    found, image = net.previews().of("https://maps.app.goo.gl/abc123")
    assert (found["is"], found["site"], found["name"]) == ("place", "Google Maps", "China Sky")
    assert (found["lat"], found["lng"], found["host"]) == (42.4525, -71.137, "maps.app.goo.gl")
    assert image is not None


def test_a_map_link_that_never_says_where_shows_the_name_alone_or_nothing():
    net = Net()
    named = "https://www.google.com/maps/search/?api=1&query=27+Converse+Pl+Winchester"
    net.at(named, content="<title>Google Maps</title>", **{"content-type": "text/html"})
    found, image = net.previews().of(named)
    assert (found["is"], found["name"], found["lat"], found["image"], image) == (
        "place",
        "27 Converse Pl Winchester",
        None,
        False,
        None,
    ), "no address is ever looked up: a place without its two numbers gets no map"
    net.at("https://maps.app.goo.gl/dead", content="<title>Google Maps</title>", **{"content-type": "text/html"})
    assert net.previews().of("https://maps.app.goo.gl/dead") is None


def test_a_page_is_shown_by_what_it_says_of_itself_with_its_picture_written_again():
    net = Net()
    net.at("https://goldenwok.example.com/menu/", content=PAGE, **{"content-type": "text/html; charset=utf-8"})
    net.at("https://goldenwok.example.com/img/front.jpg", content=picture("PNG", (1600, 900)))
    found, image = net.previews().of("https://goldenwok.example.com/menu/")
    assert found == {
        "is": "page",
        "url": "https://goldenwok.example.com/menu/",
        "host": "goldenwok.example.com",
        "site": "Golden Wok",
        "title": "Golden Wok: lunch & dinner",
        "about": "Open every day. Dim sum on weekends.",
        "image": True,
    }
    assert image is not None and Image.open(io.BytesIO(image)).format == "JPEG"


def test_a_page_whose_picture_is_too_big_or_inside_a_building_is_shown_without_it(monkeypatch):
    monkeypatch.setattr(text_links, "IMAGE_MOST", 2000)
    net = Net()
    net.at("https://goldenwok.example.com/menu/", content=PAGE, **{"content-type": "text/html"})
    net.at("https://goldenwok.example.com/img/front.jpg", content=b"\xff\xd8\xff" + b"x" * 5000)
    found, image = net.previews().of("https://goldenwok.example.com/menu/")
    assert (found["title"], found["image"], image) == ("Golden Wok: lunch & dinner", False, None)
    inside = PAGE.replace("/img/front.jpg", "https://router.example.com/logo.png")
    net.at("https://goldenwok.example.com/menu/", content=inside, **{"content-type": "text/html"})
    net.at("https://router.example.com/logo.png", content=picture("PNG", (100, 100)))
    net.names["router.example.com"] = ["192.168.1.1"]
    found, image = net.previews().of("https://goldenwok.example.com/menu/")
    assert (found["image"], image) == (False, None)
    assert "router.example.com" not in net.asked()


def test_a_short_link_that_leads_to_a_video_shows_the_video():
    net = Net()
    youtube(net)
    net.at("https://sho.rt.example.com/x", 301, location="https://www.youtube.com/watch?v=dQw4w9WgXcQ")
    net.at(
        "https://www.youtube.com/watch?v=dQw4w9WgXcQ", content="<title>YouTube</title>", **{"content-type": "text/html"}
    )
    found, _ = net.previews().of("https://sho.rt.example.com/x")
    assert (found["is"], found["title"], found["host"]) == (
        "video",
        "How we fold 600 dumplings a day",
        "sho.rt.example.com",
    )


def test_a_link_that_led_to_nothing_is_left_alone_for_a_while():
    net = Net()
    net.names["example.com"] = [OUT]
    looker = net.previews()
    assert looker.of("https://example.com/gone") is None
    assert len(net.calls) == 1
    assert looker.of("https://example.com/gone") is None
    assert len(net.calls) == 1, "not asked again the next time the conversation is opened"
    net.at("https://example.com/gone", content="<title>Back again</title>", **{"content-type": "text/html"})
    net.now += FAILED_FOR + 1
    found, _ = looker.of("https://example.com/gone")
    assert found["title"] == "Back again"
    assert looker.of("http://example.com/") is None and looker.of("https://10.0.0.1/") is None
