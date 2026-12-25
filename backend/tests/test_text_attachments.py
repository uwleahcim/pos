"""What a text carries, on the wire (`pos.api.texts`, docs/text-inbox.md): a screen asks the hub what a file
is and for the form of it that it can show, and what a link leads to. Twilio and the internet are stood in
for; the programs that read sounds, videos and PDFs are the real ones."""

from __future__ import annotations

import io
import json
from typing import Any

from fastapi.testclient import TestClient
from PIL import Image

from pos.text_links import tiles_for
from pos.text_media import Tools
from pos.texts import TextStore
from pos.texts_pg import PgTextStore

from . import both
from .test_text_inbox import AMY, TABLES, FakeTwilio, row, sid, wired
from .test_text_links import PAGE, Net, tiles, youtube
from .textfiles import CONTACT, INVITE, OLD_OFFICE, PLACE, RTF, amr, needs_tools, pdf, picture, slides, word, workbook

KITCHEN = {"staff_id": "s5"}

kept_in = both.versions(*TABLES, hubs={"default_text_store": (TextStore, PgTextStore)})
"""Every test here is run on both versions of the store: the hub keeps its texts, and the files and the
links somebody looked at, in the one the test is about (tests/both.py)."""


def hub(*files: tuple[str, bytes], body: str = "") -> tuple[TestClient, FakeTwilio, dict[str, Any]]:
    """A hub that heard one text of a customer's with `files` on it (what each says it is, and its
    bytes), and that text as a screen is told it."""
    twilio = FakeTwilio(row(1, body, pictures=len(files)))
    twilio.pictures[sid(1, "MM")] = [(sid(n + 1, "ME"), kind, data) for n, (kind, data) in enumerate(files)]
    api, twilio, listener, _ = wired(twilio)
    listener.round()
    (text,) = api.get("/texts/with/+17815550142", params=AMY).json()["texts"]
    return api, twilio, text


def fetched(twilio: FakeTwilio) -> int:
    """How many times a file was fetched from where Twilio keeps them."""
    return len(twilio.picture_keys)


def manager(api: TestClient) -> dict[str, str]:
    token = api.post("/admin/session", json={"device": "t1", "pin": "9999"}).json()["token"]
    return {"Authorization": f"Bearer {token}"}


def test_a_text_says_what_each_of_its_files_is_and_the_list_does_too():
    api, _, text = hub(
        ("image/jpeg", picture()), ("audio/amr", amr()), ("text/x-vcard", CONTACT), ("application/zip", b"PK")
    )
    assert [(one["n"], one["kind"], one["image"]) for one in text["pictures"]] == [
        (0, "picture", True),
        (1, "sound", False),
        (2, "card", False),
        (3, "file", False),
    ]
    (thread,) = api.get("/texts", params=AMY).json()["threads"]
    assert thread["last"]["kinds"] == ["picture", "sound", "card", "file"]


@needs_tools
def test_a_voice_clip_is_described_and_played_as_an_mp3_made_once():
    api, twilio, text = hub(("audio/amr", amr()))
    at = f"/texts/picture/{text['id']}/0"
    card = api.get(f"/texts/card/{text['id']}/0", params=AMY)
    assert (card.status_code, card.json()) == (200, {"is": "sound", "seconds": 1.0})
    sound = api.get(at, params={**AMY, "as": "sound"})
    assert sound.status_code == 200 and sound.headers["content-type"] == "audio/mpeg"
    assert sound.content[:3] == b"ID3" and sound.headers["x-content-type-options"] == "nosniff"
    assert fetched(twilio) == 1, "the clip came from Twilio once, for the card and the sound"
    api.app.state.text_tools = Tools(which=lambda _program: None)  # nothing could make it now
    again = api.get(at, params={**AMY, "as": "sound"})
    assert again.status_code == 200 and again.content == sound.content, "what was made is kept"
    assert api.get(f"/texts/card/{text['id']}/0", params=AMY).json() == {"is": "sound", "seconds": 1.0}
    plain = api.get(at, params=AMY)
    assert plain.headers["content-type"] == "application/octet-stream" and plain.content == amr()


@needs_tools
def test_a_file_is_only_made_into_what_it_can_be():
    api, _, text = hub(("image/jpeg", picture()), ("audio/amr", amr()), ("application/pdf", pdf(2)))
    at = f"/texts/picture/{text['id']}"

    def refused(n: int, **asked: Any) -> tuple[int, str]:
        answer = api.get(f"{at}/{n}", params={**AMY, **asked})
        return answer.status_code, answer.json()["detail"]["error"]

    assert refused(0, **{"as": "sound"}) == (422, "not_read"), "a picture is no sound"
    assert refused(1, **{"as": "page"}) == (422, "not_read")
    assert refused(1, **{"as": "video"}) == (422, "not_read"), "a voice clip has no moving pictures"
    assert refused(1, **{"as": "still"}) == (422, "not_read")
    assert refused(1, **{"as": "map"}) == (422, "not_read")
    assert refused(1, **{"as": "exe"}) == (422, "not_read")
    assert refused(2, **{"as": "page", "page": 3}) == (422, "not_read"), "the PDF has two pages"
    assert api.get(f"{at}/2", params={**AMY, "as": "page", "page": 0}).status_code == 422
    assert api.get(f"{at}/2", params={**AMY, "as": "page", "page": 11}).status_code == 422
    assert refused(7, **{"as": "sound"}) == (404, "unknown_picture")
    assert api.get(f"{at}/1", params={**KITCHEN, "as": "sound"}).status_code == 403
    assert api.get(f"/texts/card/{text['id']}/1", params=KITCHEN).status_code == 403
    assert api.get(f"/texts/card/{text['id']}/9", params=AMY).status_code == 404
    assert api.get("/texts/card/nothing/0", params=AMY).status_code == 404


def test_a_hub_without_the_programs_says_so_and_keeps_nothing_of_it():
    api, _, text = hub(("audio/amr", amr()), ("application/pdf", pdf(1)))
    real = api.app.state.text_tools
    api.app.state.text_tools = Tools(which=lambda _program: None)
    for path, asked in (
        (f"/texts/card/{text['id']}/0", {}),
        (f"/texts/picture/{text['id']}/0", {"as": "sound"}),
        (f"/texts/card/{text['id']}/1", {}),
        (f"/texts/picture/{text['id']}/1", {"as": "page"}),
    ):
        answer = api.get(path, params={**AMY, **asked})
        assert (answer.status_code, answer.json()["detail"]["error"]) == (409, "no_tool"), path
        assert "Update the hub" in answer.json()["detail"]["message"]
    api.app.state.text_tools = real
    if real.about()["sound"]:
        assert api.get(f"/texts/card/{text['id']}/0", params=AMY).json()["is"] == "sound", "asked again, it is read"


@needs_tools
def test_a_file_the_hub_cannot_read_is_a_file_and_is_never_handed_on_as_a_sound():
    playlist = b"#EXTM3U\n#EXTINF:10.0,\nfile:///etc/passwd\n#EXT-X-ENDLIST\n"
    api, _, text = hub(("video/mp4", playlist), ("audio/amr", b"not a sound at all"))
    for n in (0, 1):
        assert api.get(f"/texts/card/{text['id']}/{n}", params=AMY).json() == {"is": "file"}
        for what in ("sound", "video", "still"):
            answer = api.get(f"/texts/picture/{text['id']}/{n}", params={**AMY, "as": what})
            assert (answer.status_code, answer.json()["detail"]["error"]) == (422, "not_read")
            assert b"root:" not in answer.content


@needs_tools
def test_a_video_is_shown_by_a_still_and_played_as_an_mp4(tmp_path):
    from .textfiles import clip

    video = clip(tmp_path, "v.3gp", "-c:v", "h263", "-c:a", "aac", "-ar", "8000")
    voice = clip(tmp_path, "voice.3gp", "-c:a", "aac", "-ar", "8000")
    api, _, text = hub(("video/3gpp", video), ("video/3gpp", voice))
    at = f"/texts/picture/{text['id']}"
    assert api.get(f"/texts/card/{text['id']}/0", params=AMY).json() == {"is": "video", "seconds": 1.0}
    still = api.get(f"{at}/0", params={**AMY, "as": "still"})
    assert still.headers["content-type"] == "image/jpeg" and Image.open(io.BytesIO(still.content)).size == (176, 144)
    played = api.get(f"{at}/0", params={**AMY, "as": "video"})
    assert played.headers["content-type"] == "video/mp4" and played.content[4:8] == b"ftyp"
    # a voice clip a phone called a video: the card says what it is, and it plays as a sound
    assert api.get(f"/texts/card/{text['id']}/1", params=AMY).json() == {"is": "sound", "seconds": 1.0}
    assert api.get(f"{at}/1", params={**AMY, "as": "sound"}).headers["content-type"] == "audio/mpeg"
    assert api.get(f"{at}/1", params={**AMY, "as": "video"}).status_code == 422


@needs_tools
def test_a_pdf_is_shown_page_by_page():
    api, twilio, text = hub(("application/pdf", pdf(2)))
    assert api.get(f"/texts/card/{text['id']}/0", params=AMY).json() == {"is": "pages", "pages": 2, "more": 0}
    first = api.get(f"/texts/picture/{text['id']}/0", params={**AMY, "as": "page"})
    second = api.get(f"/texts/picture/{text['id']}/0", params={**AMY, "as": "page", "page": 2})
    assert first.headers["content-type"] == second.headers["content-type"] == "image/jpeg"
    assert first.content != second.content and Image.open(io.BytesIO(second.content)).format == "JPEG"
    assert fetched(twilio) == 1


def test_a_contact_an_invitation_and_words_are_read_without_any_program():
    api, _, text = hub(("text/x-vcard", CONTACT), ("text/calendar", INVITE), ("text/plain", b"Two trays of lo mein"))
    api.app.state.text_tools = Tools(which=lambda _program: None)
    card = api.get(f"/texts/card/{text['id']}/0", params=AMY).json()
    assert (card["is"], card["name"], card["phones"][0]) == (
        "contact",
        "Dana Lee",
        {"number": "+1 (781) 555-0177", "label": "mobile"},
    )
    invite = api.get(f"/texts/card/{text['id']}/1", params=AMY).json()
    assert (invite["is"], invite["title"], invite["where"]) == (
        "invite",
        "Rehearsal dinner, 40 guests",
        "China Sky, Winchester",
    )
    assert api.get(f"/texts/card/{text['id']}/2", params=AMY).json() == {
        "is": "words",
        "words": "Two trays of lo mein",
        "more": False,
    }


def test_a_place_shared_as_a_card_gets_its_small_map_unless_the_location_draws_none():
    api, _, text = hub(("text/x-vcard", PLACE), ("text/x-vcard", CONTACT))
    net = Net()
    tiles(net)
    api.app.state.text_previews = net.previews()
    card = api.get(f"/texts/card/{text['id']}/0", params=AMY).json()
    assert (card["is"], card["name"], card["lat"], card["lng"]) == ("place", "Current Location", 42.4525, -71.137)
    assert net.calls == [], "reading the card asks nothing of anybody"
    drawn = api.get(f"/texts/picture/{text['id']}/0", params={**AMY, "as": "map"})
    assert drawn.headers["content-type"] == "image/jpeg" and Image.open(io.BytesIO(drawn.content)).size == (512, 256)
    assert net.asked() == ["tile.openstreetmap.org"] and len(net.calls) == len(tiles_for(42.4525, -71.137))
    api.get(f"/texts/picture/{text['id']}/0", params={**AMY, "as": "map"})
    assert len(net.calls) == len(tiles_for(42.4525, -71.137)), "the map is drawn once and kept"
    nobody = api.get(f"/texts/picture/{text['id']}/1", params={**AMY, "as": "map"})
    assert (nobody.status_code, nobody.json()["detail"]["error"]) == (422, "not_read"), "a person is no place"
    assert (
        api.put("/settings/text_previews", json={"links": True, "maps": False}, headers=manager(api)).status_code == 200
    )
    off = api.get(f"/texts/picture/{text['id']}/0", params={**AMY, "as": "map"})
    assert (off.status_code, off.json()["detail"]["error"]) == (409, "off")


# --- links -----------------------------------------------------------------------------------------------------


def linked(body: str) -> tuple[TestClient, Net, dict[str, Any]]:
    api, _, text = hub(body=body)
    net = Net()
    api.app.state.text_previews = net.previews()
    return api, net, text


def test_a_link_in_a_text_shows_what_it_leads_to_and_is_looked_at_once():
    api, net, text = linked("Can you make this? https://youtu.be/dQw4w9WgXcQ and https://goldenwok.example.com/menu/")
    youtube(net)
    net.at("https://goldenwok.example.com/menu/", content=PAGE, **{"content-type": "text/html"})
    net.at("https://goldenwok.example.com/img/front.jpg", content=picture("PNG", (1600, 900)))
    assert text["links"] == ["https://youtu.be/dQw4w9WgXcQ", "https://goldenwok.example.com/menu/"]
    thread = api.get("/texts/with/+17815550142", params=AMY).json()
    assert thread["previews"] == {"links": True, "maps": True}
    assert net.calls == [], "nothing is looked at before a screen asks"
    video = api.get(f"/texts/link/{text['id']}/0", params=AMY)
    assert video.status_code == 200
    assert video.json() == {
        "is": "video",
        "url": "https://youtu.be/dQw4w9WgXcQ",
        "host": "youtu.be",
        "site": "YouTube",
        "title": "How we fold 600 dumplings a day",
        "by": "Golden Wok",
        "image": True,
    }
    still = api.get(f"/texts/link/{text['id']}/0/image", params=AMY)
    assert still.headers["content-type"] == "image/jpeg" and Image.open(io.BytesIO(still.content)).size == (320, 180)
    page = api.get(f"/texts/link/{text['id']}/1", params=AMY).json()
    assert (page["is"], page["site"], page["title"], page["image"]) == (
        "page",
        "Golden Wok",
        "Golden Wok: lunch & dinner",
        True,
    )
    asked = len(net.calls)
    for _ in range(2):
        assert api.get(f"/texts/link/{text['id']}/0", params=AMY).json()["title"] == "How we fold 600 dumplings a day"
        assert api.get(f"/texts/link/{text['id']}/1/image", params=AMY).status_code == 200
    assert len(net.calls) == asked, "what was found is kept: a link is not looked at again"
    assert api.get(f"/texts/link/{text['id']}/2", params=AMY).status_code == 404
    assert api.get("/texts/link/nothing/0", params=AMY).status_code == 404
    assert api.get(f"/texts/link/{text['id']}/0", params=KITCHEN).status_code == 403
    assert api.get(f"/texts/link/{text['id']}/0/image", params=KITCHEN).status_code == 403


def test_a_link_that_leads_inside_a_building_or_nowhere_shows_nothing():
    api, net, text = linked("look https://router.example.com/admin and https://gone.example.com/x")
    net.at("https://router.example.com/admin", content="<title>Router admin</title>", **{"content-type": "text/html"})
    net.names["router.example.com"] = ["192.168.1.1"]
    net.names["gone.example.com"] = ["93.184.216.34"]
    inside = api.get(f"/texts/link/{text['id']}/0", params=AMY)
    assert (inside.status_code, inside.json()) == (200, {"is": "none", "url": "https://router.example.com/admin"})
    assert "router.example.com" not in net.asked()
    assert api.get(f"/texts/link/{text['id']}/1", params=AMY).json()["is"] == "none"
    assert api.get(f"/texts/link/{text['id']}/0/image", params=AMY).status_code == 404


def test_a_map_link_shows_a_place_with_its_small_map():
    api, net, text = linked("I'm here https://maps.apple.com/?ll=42.4525,-71.1370&q=Dropped%20Pin")
    tiles(net)
    found = api.get(f"/texts/link/{text['id']}/0", params=AMY).json()
    assert (found["is"], found["site"], found["name"], found["lat"], found["lng"], found["image"]) == (
        "place",
        "Apple Maps",
        "Dropped Pin",
        42.4525,
        -71.137,
        True,
    )
    assert "mapped" not in found
    drawn = api.get(f"/texts/link/{text['id']}/0/image", params=AMY)
    assert Image.open(io.BytesIO(drawn.content)).size == (512, 256)
    assert net.asked() == ["tile.openstreetmap.org"]


def test_a_manager_turns_the_maps_and_the_previews_off_and_on_again():
    api, net, text = linked("I'm here https://maps.apple.com/?ll=42.4525,-71.1370&q=Dropped%20Pin")
    tiles(net)
    auth = manager(api)
    assert api.get("/settings/text_previews").json() == {"links": True, "maps": True}
    assert api.put("/settings/text_previews", json={"links": True, "maps": False}).status_code == 401
    assert api.put("/settings/text_previews", json={"links": "perhaps", "maps": False}, headers=auth).status_code == 422
    assert api.put("/settings/text_previews", json={"links": True}, headers=auth).status_code == 422
    saved = api.put("/settings/text_previews", json={"links": True, "maps": False}, headers=auth)
    assert (saved.status_code, saved.json()) == (200, {"links": True, "maps": False})
    # maps off: the place is shown by its name, and OpenStreetMap is asked nothing
    found = api.get(f"/texts/link/{text['id']}/0", params=AMY).json()
    assert (found["is"], found["name"], found["image"]) == ("place", "Dropped Pin", False)
    assert api.get(f"/texts/link/{text['id']}/0/image", params=AMY).status_code == 404
    assert net.calls == []
    # maps on again: the place that was kept without its map gets one
    api.put("/settings/text_previews", json={"links": True, "maps": True}, headers=auth)
    assert api.get(f"/texts/link/{text['id']}/0", params=AMY).json()["image"] is True
    assert api.get(f"/texts/link/{text['id']}/0/image", params=AMY).status_code == 200
    calls = len(net.calls)
    assert calls == len(tiles_for(42.4525, -71.137))
    # maps off once more: the map that is kept is not handed out
    api.put("/settings/text_previews", json={"links": True, "maps": False}, headers=auth)
    assert api.get(f"/texts/link/{text['id']}/0", params=AMY).json()["image"] is False
    assert api.get(f"/texts/link/{text['id']}/0/image", params=AMY).status_code == 404
    # previews off: the hub looks at no link, and the conversation says so
    api.put("/settings/text_previews", json={"links": False, "maps": True}, headers=auth)
    off = api.get(f"/texts/link/{text['id']}/0", params=AMY)
    assert (off.status_code, off.json()["detail"]["error"]) == (409, "off")
    assert api.get(f"/texts/link/{text['id']}/0/image", params=AMY).status_code == 409
    assert api.get("/texts/with/+17815550142", params=AMY).json()["previews"] == {"links": False, "maps": True}
    assert len(net.calls) == calls
    assert text["links"] == ["https://maps.apple.com/?ll=42.4525,-71.1370&q=Dropped%20Pin"], "a link is still a link"


def test_a_text_the_staff_send_shows_its_link_too():
    api, twilio, _ = hub(body="Do you have a menu?")
    net = Net()
    api.app.state.text_previews = net.previews()
    net.at("https://goldenwok.example.com/menu/", content=PAGE, **{"content-type": "text/html"})
    sent = api.post("/texts/with/+17815550142", json={**AMY, "body": "Here: https://goldenwok.example.com/menu/"})
    assert sent.status_code == 200 and sent.json()["links"] == ["https://goldenwok.example.com/menu/"]
    found = api.get(f"/texts/link/{sent.json()['id']}/0", params=AMY).json()
    assert (found["is"], found["title"], found["image"]) == ("page", "Golden Wok: lunch & dinner", False)
    assert json.dumps(found).count("China Sky") == 0


# --- Office files (docs/text-inbox.md, "Office files") ---------------------------------------------------------

OFFICE = "application/vnd.openxmlformats-officedocument."
XLSX, DOCX, PPTX = (
    OFFICE + "spreadsheetml.sheet",
    OFFICE + "wordprocessingml.document",
    OFFICE + "presentationml.presentation",
)


def card(api: TestClient, text: dict[str, Any], n: int) -> dict[str, Any]:
    answer = api.get(f"/texts/card/{text['id']}/{n}", params=AMY)
    assert answer.status_code == 200, answer.text
    return answer.json()


def test_a_spreadsheet_a_word_file_and_a_presentation_are_read_by_the_hub_and_shown():
    api, twilio, text = hub(
        (XLSX, workbook({"Order": [["Dish", "How many"], ["Peking duck", 2]]})),
        (DOCX, word()),
        (PPTX, slides(["Spring menu", "Three new dishes"], ["Prices"])),
        ("text/csv", b"Dish,Price\r\nPeking duck,48.00\r\n"),
        ("application/rtf", RTF),
    )
    assert [one["kind"] for one in text["pictures"]] == ["sheet", "doc", "slides", "sheet", "doc"]
    (thread,) = api.get("/texts", params=AMY).json()["threads"]
    assert thread["last"]["kinds"] == ["sheet", "doc", "slides", "sheet", "doc"]
    sheet = card(api, text, 0)
    assert (sheet["is"], sheet["of"], sheet["more"]) == ("sheet", "excel", 0)
    assert sheet["sheets"] == [
        {"name": "Order", "rows": [["Dish", "How many"], ["Peking duck", "2"]], "more": False, "all": None}
    ]
    letter = card(api, text, 1)
    assert (letter["is"], letter["of"]) == ("words", "word") and letter["words"].startswith("Catering for the Lee")
    deck = card(api, text, 2)
    assert (deck["is"], deck["of"], deck["slides"]) == ("words", "powerpoint", 2)
    assert deck["words"].index("Spring menu") < deck["words"].index("Prices")
    table = card(api, text, 3)
    assert (table["is"], table["of"]) == ("sheet", "csv")
    assert table["sheets"][0]["rows"] == [["Dish", "Price"], ["Peking duck", "48.00"]]
    typed = card(api, text, 4)
    assert (typed["is"], typed["of"]) == ("words", "rtf") and "Catering quote" in typed["words"]
    assert "Secret title" not in typed["words"], "what an RTF file says of itself is not its words"
    assert fetched(twilio) == 5
    assert card(api, text, 0) == sheet and fetched(twilio) == 5, "what was read is kept"
    # each is still handed over as it came, as plain bytes: a screen shows what the hub read, never the file
    plain = api.get(f"/texts/picture/{text['id']}/0", params=AMY)
    assert plain.headers["content-type"] == "application/octet-stream" and plain.content[:2] == b"PK"


def test_a_file_is_read_by_what_it_is_whatever_the_phone_company_called_it():
    """Half of what a phone company carries it calls "some bytes". A PDF, a contact card and an Office
    file under that name are read as what they are."""
    api, _, text = hub(
        ("application/octet-stream", workbook()),
        ("application/octet-stream", CONTACT),
        ("application/zip", word()),
        (XLSX, CONTACT),
        ("application/octet-stream", b"\x00\x01 nothing anybody reads"),
    )
    assert [one["kind"] for one in text["pictures"]] == ["file", "file", "file", "sheet", "file"], "as they were called"
    assert card(api, text, 0)["is"] == "sheet"
    assert card(api, text, 1)["is"] == "contact"
    assert card(api, text, 2)["is"] == "words"
    assert card(api, text, 3)["is"] == "contact", "called a spreadsheet, and it is a card"
    assert card(api, text, 4) == {"is": "file"}


@needs_tools
def test_a_pdf_that_came_as_some_bytes_is_shown_page_by_page():
    api, _, text = hub(("application/octet-stream", pdf(2)))
    assert text["pictures"][0]["kind"] == "file"
    assert card(api, text, 0) == {"is": "pages", "pages": 2, "more": 0}
    page = api.get(f"/texts/picture/{text['id']}/0", params={**AMY, "as": "page", "page": 2})
    assert page.status_code == 200 and page.headers["content-type"] == "image/jpeg"
    assert Image.open(io.BytesIO(page.content)).format == "JPEG"


def test_an_office_file_from_before_2007_or_with_a_password_is_named_and_not_opened():
    api, _, text = hub(("application/vnd.ms-excel", OLD_OFFICE), ("application/msword", OLD_OFFICE))
    assert [one["kind"] for one in text["pictures"]] == ["sheet", "doc"]
    assert card(api, text, 0) == {"is": "file", "of": "old"} and card(api, text, 1) == {"is": "file", "of": "old"}


def test_an_office_file_that_is_not_one_is_a_file_and_breaks_nothing():
    api, _, text = hub((XLSX, b"PK\x03\x04 the beginning of a ZIP and no more"), (DOCX, b""), (PPTX, b"<html>"))
    for n in range(3):
        assert card(api, text, n) == {"is": "file"}
