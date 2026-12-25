"""Files the staff send in a text (`pos.text_out`, `pos.online.file_links`, docs/text-inbox.md, "Files the
staff send"): a file of a kind a text carries goes in the text and Twilio fetches it from the hub through the
door, like a picture; any other stays on the hub and the text ends in a link the customer's phone fetches it
by. Twilio, the door's street and the internet are stood in for, and the account and the numbers are made
up."""

from __future__ import annotations

import json
import logging
import os
import re

import httpx
import pytest
from fastapi.testclient import TestClient

from pos import text_out
from pos.online import file_links
from pos.online.door import KEY_FILE, TWILIO_FILE, Door
from pos.online.file_links import FILE_MOST, PATH, good, good_until, link_key, make_token, path_of
from pos.online.tunnel import digest_of
from pos.online.twilio_way import SENT_KINDS, SENT_NAME, TwilioWay, hush, make
from pos.text_out import CARRIED, CARRIED_BYTES, carried_as, clean_name, plain_name, type_of
from pos.texts import LINKED, OWN, PICTURES_KEPT_MS, SEND_BYTES, SEND_MOST, Refused, Texts

from .test_text_inbox import LEE, PAT, T0, row, sid
from .test_text_way import ADDRESS, AMY, GIF, JPEG, PNG, Api, Calling, Rig, b64
from .textfiles import CONTACT, INVITE, OLD_OFFICE, RTF, amr, pdf, slides, wav, word, workbook

DSN = os.environ.get("POS_TEST_DATABASE_URL")

OFFICE = "application/vnd.openxmlformats-officedocument."
XLSX, DOCX, PPTX = (
    OFFICE + "spreadsheetml.sheet",
    OFFICE + "wordprocessingml.document",
    OFFICE + "presentationml.presentation",
)
MONTH = PICTURES_KEPT_MS // 1000
LINK = re.compile(rf"https://{re.escape(ADDRESS)}(/f/([A-Za-z0-9_-]{{28}})/([A-Za-z0-9._-]+))")


def named(name: str, data: bytes) -> dict[str, str]:
    """A file as a screen sends it."""
    return {"name": name, "data": b64(data)}


def heavy(data: bytes, weighs: int) -> bytes:
    """The same file, as heavy as `weighs` bytes (what follows a PDF's end is nobody's)."""
    return data + b"\n" + b"%" * (weighs - len(data) - 1)


# --- which way a file goes ------------------------------------------------------------------------------------


def test_a_file_a_text_carries_is_known_by_how_it_begins_and_never_by_its_name():
    assert carried_as("menu.pdf", pdf(1)) == "application/pdf"
    assert carried_as("menu.xlsx", pdf(1)) == "application/pdf", "whatever it is called"
    assert carried_as("lee.vcf", CONTACT) == "text/vcard"
    assert carried_as("x", b"\xef\xbb\xbf\r\n" + CONTACT) == "text/vcard", "a mark and a line before it"
    assert carried_as("tasting.ics", INVITE) == "text/calendar"
    assert carried_as("quote.rtf", RTF) == "text/rtf"
    assert carried_as("voice.amr", amr()) == "audio/amr"
    assert carried_as("voice.wav", wav()) == "audio/vnd.wave"
    assert carried_as("song", b"ID3\x04\x00" + bytes(40)) == "audio/mpeg"
    assert carried_as("song", b"OggS" + bytes(40)) == "audio/ogg"
    assert carried_as("clip", b"\x00\x00\x00\x18ftypmp42" + bytes(40)) == "video/mp4"
    assert carried_as("clip", b"\x00\x00\x00\x14ftypqt  " + bytes(40)) == "video/quicktime"
    assert carried_as("clip", b"\x00\x00\x00\x18ftyp3gp5" + bytes(40)) == "video/3gpp"
    assert carried_as("memo", b"\x00\x00\x00\x18ftypM4A " + bytes(40)) == "audio/mp4"
    # a CSV is letters like any text: there the name says it, and only where the file is letters
    assert carried_as("prices.csv", b"Dish,Price\nDuck,48\n") == "text/csv"
    assert carried_as("prices.CSV", b"Dish;Price\n") == "text/csv"
    assert carried_as("prices.csv", b"PK\x03\x04" + bytes(40)) is None
    assert carried_as("prices.txt", b"Dish,Price\n") is None
    # and nothing else goes in a text: Twilio's list has no Office file and no plain text file
    for name, data in (
        ("order.xlsx", workbook()),
        ("letter.docx", word()),
        ("deck.pptx", slides()),
        ("old.xls", OLD_OFFICE),
        ("notes.txt", b"Two vegetarians"),
        ("page.pdf", b"<html>%PDF-1.7"),
        ("tool.pdf", b"MZ\x90\x00" + bytes(60)),
        ("empty.pdf", b""),
    ):
        assert carried_as(name, data) is None, name


def test_everything_a_file_goes_in_a_text_as_is_what_the_door_hands_twilio():
    """The door hands Twilio the kinds on one list and nothing else, and what a file is handed over as is
    on it: a kind added in one place and not the other would be a text that never arrives."""
    assert text_out.TYPES == {kind for kind in SENT_KINDS if not kind.startswith("image/")}
    assert {kind for kind in SENT_KINDS if kind.startswith("image/")} == {"image/jpeg", "image/png", "image/gif"}
    # and each has an ending to go under, which a screen is told (`CARRIED`)
    for kind in text_out.TYPES:
        assert plain_name("", 20, kind).rpartition(".")[2] in CARRIED, kind


def test_what_a_file_is_kept_as():
    assert type_of("order.xlsx", workbook()) == XLSX
    assert type_of("order", workbook()) == XLSX, "by what it holds"
    assert type_of("letter.docx", word()) == DOCX and type_of("deck.pptx", slides()) == PPTX
    assert type_of("old.xls", OLD_OFFICE) == "application/vnd.ms-excel"
    assert type_of("old.doc", OLD_OFFICE) == "application/msword"
    assert type_of("old.ppt", OLD_OFFICE) == "application/vnd.ms-powerpoint"
    assert type_of("old", OLD_OFFICE) == "application/octet-stream"
    assert type_of("notes.txt", b"Two vegetarians") == "text/plain"
    assert type_of("notes.txt", b"\x00\x01\x02") == "application/octet-stream"
    assert type_of("page.html", b"<html><script>alert(1)</script>") == "application/octet-stream"
    assert type_of("drawing.svg", b"<svg xmlns='http://www.w3.org/2000/svg'/>") == "application/octet-stream"
    assert type_of("menu.pdf", pdf(1)) == "application/pdf"


def test_a_file_s_name_is_kept_as_a_name_and_goes_out_in_plain_letters():
    assert clean_name("C:\\Users\\Mike\\Desktop\\Catering menu.pdf") == "Catering menu.pdf"
    assert clean_name("/tmp/../etc/passwd") == "passwd"
    assert clean_name("  Price\tlist\n2027 .xlsx ") == "Price list 2027 .xlsx"
    assert clean_name("") == "" and clean_name(None) == "" and clean_name("...") == ""
    long = clean_name("a" * 200 + ".xlsx")
    assert len(long) == 80 and long.endswith(".xlsx")
    assert plain_name("Catering menu.pdf", 40) == "Catering-menu.pdf"
    assert plain_name("Menü für Gäste (neu).xlsx", 40) == "Menu-fur-Gaste-neu.xlsx"
    assert plain_name("菜单.pdf", 40) == "file.pdf", "a name of other letters altogether"
    assert plain_name("菜单", 40, "application/pdf") == "file.pdf", "and an ending by what the file is"
    assert plain_name("a/b?c#d&e=f g.pdf", 40) == "a-b-c-d-e-f-g.pdf"
    assert plain_name("Catering menu for the Lee wedding.pdf", 20) == "Catering-menu-fo.pdf"
    for name in ("Catering menu.pdf", "菜单", "x" * 300 + ".xlsx", "..", "-.-", "%2e%2e%2f.pdf"):
        assert re.fullmatch(r"[A-Za-z0-9._-]{1,20}", plain_name(name, 20)), name
        assert PATH.fullmatch(path_of("t" * 28, plain_name(name, 40))), name


# --- a link's token -------------------------------------------------------------------------------------------


def test_a_link_s_token_is_good_until_its_day_and_only_as_the_hub_made_it():
    key = link_key(make()["seal"])
    assert file_links.KEY.fullmatch(key)
    token = make_token(key, T0 + MONTH)
    assert re.fullmatch(file_links.TOKEN, token) and good_until(key, token) == T0 + MONTH
    assert good(key, token, T0) and good(key, token, T0 + MONTH)
    assert not good(key, token, T0 + MONTH + 1), "a month on it has run out"
    assert make_token(key, T0 + MONTH) != token, "each file's is its own"
    assert not good(link_key(make()["seal"]), token, T0), "another hub's key did not make it"
    for at in range(len(token)):
        other = token[:at] + ("A" if token[at] != "A" else "B") + token[at + 1 :]
        assert not good(key, other, T0), f"changed at {at}"
    # made to last longer: the day is under the mark
    later = make_token(key, T0 + 2 * MONTH, chance=b"123456789")
    sooner = make_token(key, T0 + MONTH, chance=b"123456789")
    assert not good(key, later[:6] + sooner[6:], T0)
    for junk in ("", "short", "A" * 27, "A" * 29, "!" * 28, "A" * 27 + "="):
        assert good_until(key, junk) is None


def test_the_links_key_is_not_the_hub_s_secret_and_does_not_lead_back_to_it():
    held = make()
    key = link_key(held["seal"])
    assert key not in (held["seal"], held["key"]) and held["seal"] not in key
    assert link_key(held["seal"]) == key and link_key(make()["seal"]) != key
    way = TwilioWay(ADDRESS, held["key"], held["seal"])
    token, url = way.file_link("Price-list.xlsx", T0 + MONTH)
    assert url == f"https://{ADDRESS}/f/{token}/Price-list.xlsx" and good(key, token, T0)
    assert held["key"] not in url and held["seal"] not in url, "the word for Twilio is in no link"


@pytest.mark.parametrize(
    "path",
    [
        "/f/{t}",
        "/f/{t}/",
        "/f/short/menu.pdf",
        "/f/{t}/a/b.pdf",
        "/f/{t}/menu pdf",
        "/f/{t}/..%2f..%2forders",
        "/f/{t}/" + "n" * 65,
        "/files/{t}/menu.pdf",
        "/f/../orders/menu.pdf",
    ],
)
def test_no_other_path_is_a_link_to_a_file(path):
    assert PATH.fullmatch(path.replace("{t}", "t" * 28)) is None


def test_a_link_s_token_is_taken_out_of_a_server_s_line_about_a_call():
    token = make_token(link_key(make()["seal"]), T0)
    name = "a-test-of-the-lines-about-links"
    hush(name)
    lines = logging.getLogger(name)
    said = ("1.2.3.4:5", "GET", f"/f/{token}/Price-list.xlsx", "1.1", 200)
    record = logging.LogRecord(name, logging.INFO, __file__, 1, '%s - "%s %s HTTP/%s" %d', said, None)
    assert lines.filter(record)
    assert token not in record.getMessage() and '"GET /f/-/Price-list.xlsx HTTP/1.1" 200' in record.getMessage()


# --- the door -------------------------------------------------------------------------------------------------


def a_door(tmp_path, key: str | None, *, now: float = T0) -> tuple[TestClient, Api]:
    """A door that was told the hub's word for Twilio and, with `key`, the key of the links to files."""
    api = Api()
    told = tmp_path / TWILIO_FILE
    told.write_text(json.dumps({"sha256": digest_of(make()["key"]), "links": key}))
    door = Door(
        to="http://api:8000",
        told=tmp_path / KEY_FILE,
        twilio=told,
        client=httpx.AsyncClient(transport=api),
        now=lambda: int(now * 1000),
    )
    return TestClient(door), api


def as_file(data: bytes, kind: str, name: str, shown: str = "attachment") -> httpx.Response:
    headers = {"content-type": kind, "content-disposition": f'{shown}; filename="{name}"'}
    return httpx.Response(200, content=data, headers=headers)


def test_the_door_hands_out_a_file_under_a_token_the_hub_made_and_asks_the_api_for_no_other(tmp_path):
    key = link_key(make()["seal"])
    street, api = a_door(tmp_path, key)
    book = workbook()
    api.answer = as_file(book, XLSX, "Price-list.xlsx")
    token = make_token(key, T0 + MONTH)
    got = street.get(f"/f/{token}/Price-list.xlsx")
    assert (got.status_code, got.content, got.headers["content-type"]) == (200, book, XLSX)
    assert got.headers["content-disposition"] == 'attachment; filename="Price-list.xlsx"'
    assert got.headers["x-content-type-options"] == "nosniff" and "no-store" in got.headers["cache-control"]
    assert got.headers["content-security-policy"].startswith("sandbox") and "noindex" in got.headers["x-robots-tag"]
    head = street.head(f"/f/{token}/Price-list.xlsx")
    assert (head.status_code, head.headers["content-length"], head.content) == (200, str(len(book)), b"")
    assert [(call.method, call.url.path) for call in api.calls] == [
        ("GET", f"/f/{token}/Price-list.xlsx"),
        ("HEAD", f"/f/{token}/Price-list.xlsx"),
    ]
    assert all(
        set(call.headers) <= {"host", "accept", "accept-encoding", "connection", "user-agent"} for call in api.calls
    )
    # what the hub did not make never reaches the API: it is "not found" at the door, like any other path
    api.calls.clear()
    strangers = [
        make_token(link_key(make()["seal"]), T0 + MONTH),  # another hub's
        make_token(key, T0 - 1),  # ran out
        token[:-1] + ("A" if token[-1] != "A" else "B"),
        "A" * 28,
    ]
    for stranger in strangers:
        answer = street.get(f"/f/{stranger}/Price-list.xlsx")
        assert (answer.status_code, answer.content) == (404, b"")
    for method in ("post", "put", "delete", "patch"):
        assert getattr(street, method)(f"/f/{token}/Price-list.xlsx").status_code == 404
    assert street.get(f"/f/{token}").status_code == 404 and street.get(f"/f/{token}/a/b").status_code == 404
    assert api.calls == []


def test_the_door_hands_on_nothing_of_the_api_s_answer_but_a_file_its_kind_and_its_name(tmp_path):
    key = link_key(make()["seal"])
    street, api = a_door(tmp_path, key)
    path = f"/f/{make_token(key, T0 + MONTH)}/menu.pdf"
    api.answer = as_file(pdf(1), "application/pdf", "menu.pdf", "inline")
    api.answer.headers["set-cookie"] = "session=1"
    api.answer.headers["x-hub"] = "pos-hub1"
    got = street.get(path)
    assert got.status_code == 200 and got.headers["content-disposition"] == 'inline; filename="menu.pdf"'
    assert "set-cookie" not in got.headers and "x-hub" not in got.headers
    # an answer that is no file as the hub hands one out is not handed on
    odd = [
        httpx.Response(200, content=b"{}", headers={"content-type": "application/json"}),  # no name
        as_file(b"x", "not a kind", "menu.pdf"),
        as_file(b"x", "application/pdf", "menu.pdf\r\nSet-Cookie: a=b"),
        as_file(b"x", "application/pdf", "../menu.pdf"),
        as_file(b"x", "application/pdf", "menu.pdf", "form-data"),
        as_file(b"x" * (FILE_MOST + 1), "application/pdf", "menu.pdf"),
    ]
    for answer in odd:
        api.answer = answer
        assert (street.get(path).status_code, street.get(path).content) == (502, b"")
    api.answer = as_file(b"x" * (FILE_MOST + 1), "application/pdf", "menu.pdf")
    assert street.head(path).status_code == 502
    # and what the API refuses is "not found" to whoever asks, whatever it was
    for status in (404, 410):
        api.answer = httpx.Response(status, json={"detail": {"error": "unknown_picture"}})
        assert (street.get(path).status_code, street.get(path).content) == (404, b"")
    api.answer = httpx.Response(500, text="Traceback ...")
    assert (street.get(path).status_code, street.get(path).content) == (502, b"")


def test_a_door_that_was_told_no_key_for_links_or_no_word_hands_out_nothing(tmp_path):
    key = link_key(make()["seal"])
    token = make_token(key, T0 + MONTH)
    for told in (
        None,
        "{",
        json.dumps({"sha256": digest_of(make()["key"])}),  # an API from before the links
        json.dumps({"sha256": digest_of(make()["key"]), "links": None}),
        json.dumps({"sha256": digest_of(make()["key"]), "links": "short"}),
        json.dumps({"sha256": None, "links": key}),  # the way in was turned off
    ):
        api = Api()
        file = tmp_path / TWILIO_FILE
        file.unlink(missing_ok=True)
        if told is not None:
            file.write_text(told)
        door = Door(
            to="http://api:8000", told=tmp_path / KEY_FILE, twilio=file, client=httpx.AsyncClient(transport=api)
        )
        assert TestClient(door).get(f"/f/{token}/menu.pdf").status_code == 404, told
        assert api.calls == []
    assert TestClient(Door(to="http://api:8000")).get(f"/f/{token}/menu.pdf").status_code == 404


def test_the_door_hands_twilio_a_file_with_its_name_and_no_other_word_beside_it(tmp_path):
    from .test_text_way import a_door as door_for_twilio

    word = make()["key"]
    street, api = door_for_twilio(tmp_path, word)
    path = f"/twilio/{word}/media/0123abcd4567/0/{T0}/{'m' * 43}"
    api.answer = as_file(pdf(1), "application/pdf", "Catering-menu.pdf")
    got = street.get(path)
    assert (got.status_code, got.headers["content-type"]) == (200, "application/pdf")
    assert got.headers["content-disposition"] == 'attachment; filename="Catering-menu.pdf"'
    assert street.head(path).headers["content-disposition"] == 'attachment; filename="Catering-menu.pdf"'
    for name in ("a-name-longer-than-twenty-letters.pdf", "menu.pdf\r\nX: y", "men u.pdf"):
        api.answer = as_file(pdf(1), "application/pdf", name)
        got = street.get(path)
        assert got.status_code == 200 and "content-disposition" not in got.headers, name
    assert SENT_NAME.fullmatch('attachment; filename="x.pdf"') and not SENT_NAME.fullmatch('inline; filename="x.pdf"')
    # an Office file is none Twilio takes in a text, and the door hands it none
    api.answer = as_file(workbook(), XLSX, "Price-list.xlsx")
    assert street.get(path).status_code == 502


# --- a file goes in the text ----------------------------------------------------------------------------------


def test_a_pdf_goes_in_the_text_and_twilio_fetches_it_from_the_hub_under_its_name(tmp_path):
    rig = Rig(tmp_path, Calling(row(1, "Do you cater?")))
    word = rig.ready()
    rig.calls(word, MessageSid=sid(1))
    menu = pdf(2)
    sent = rig.say("Our catering menu", files=[named("Catering menu 2027.pdf", menu)])
    assert sent.status_code == 200, sent.text
    text = sent.json()
    assert (text["body"], text["channel"], text["pictures_n"], text["links"]) == ("Our catering menu", "mms", 1, [])
    assert text["pictures"] == [
        {
            "n": 0,
            "type": "application/pdf",
            "image": False,
            "kind": "pages",
            "name": "Catering menu 2027.pdf",
            "link": False,
        }
    ]
    assert rig.work() == 1
    (form,) = rig.twilio.forms
    assert form["Body"] == ["Our catering menu"], "nothing is added to the words"
    (url,) = form["MediaUrl"]
    path = url.removeprefix(f"https://{ADDRESS}")
    assert path.startswith(f"/twilio/{word}/media/{text['id']}/0/")
    head = rig.street.head(path)
    assert (head.status_code, head.headers["content-type"], head.headers["content-length"]) == (
        200,
        "application/pdf",
        str(len(menu)),
    )
    got = rig.street.get(path)
    assert (got.status_code, got.content) == (200, menu)
    # under its name, in the twenty plain letters Twilio takes of one
    assert got.headers["content-disposition"] == 'attachment; filename="Catering-menu-20.pdf"'
    assert head.headers["content-disposition"] == got.headers["content-disposition"]
    # and a screen shows what was sent, read like a customer's file
    shown = rig.api.get(f"/texts/picture/{text['id']}/0", params=AMY)
    assert (shown.status_code, shown.content) == (200, menu)
    assert rig.texts()[-1]["pictures"][0]["name"] == "Catering menu 2027.pdf"
    (thread,) = [one for one in rig.api.get("/texts", params=AMY).json()["threads"] if one["phone"] == PAT]
    assert thread["last"]["kinds"] == ["pages"]


def test_every_kind_a_text_carries_goes_in_it_as_what_it_is(tmp_path):
    rig = Rig(tmp_path)
    word = rig.ready()
    sent = rig.say(
        "",
        files=[
            named("Lee.vcf", CONTACT),
            named("Tasting.ics", INVITE),
            named("Quote.rtf", RTF),
            named("Prices.csv", b"Dish,Price\nPeking duck,48.00\n"),
            named("Hello.amr", amr()),
        ],
    )
    assert sent.status_code == 200, sent.text
    text = sent.json()
    assert [(one["type"], one["kind"], one["link"]) for one in text["pictures"]] == [
        ("text/vcard", "card", False),
        ("text/calendar", "invite", False),
        ("text/rtf", "doc", False),
        ("text/csv", "sheet", False),
        ("audio/amr", "sound", False),
    ]
    assert text["channel"] == "mms" and "https://" not in text["body"]
    rig.work()
    urls = rig.twilio.forms[0]["MediaUrl"]
    assert len(urls) == 5
    kinds = [rig.street.head(url.removeprefix(f"https://{ADDRESS}")).headers["content-type"] for url in urls]
    assert [kind.split(";")[0] for kind in kinds] == [
        "text/vcard",
        "text/calendar",
        "text/rtf",
        "text/csv",
        "audio/amr",
    ]
    assert word in urls[0]
    # the staff see each as the hub reads it, like one a customer sent
    card = rig.api.get(f"/texts/card/{text['id']}/0", params=AMY).json()
    assert card["is"] == "contact"
    table = rig.api.get(f"/texts/card/{text['id']}/3", params=AMY).json()
    assert (table["is"], table["sheets"][0]["rows"]) == ("sheet", [["Dish", "Price"], ["Peking duck", "48.00"]])


def test_a_picture_chosen_as_a_file_goes_as_a_picture_however_heavy(tmp_path):
    rig = Rig(tmp_path)
    rig.ready()
    big = JPEG + b"\0" * (CARRIED_BYTES + 1)  # Twilio makes a picture as small as the phone company wants it
    text = rig.say("", files=[named("Dragon roll.jpg", big), named("map.png", PNG)]).json()
    assert [(one["type"], one["kind"], one["image"], one["name"], one["link"]) for one in text["pictures"]] == [
        ("image/jpeg", "picture", True, "Dragon roll.jpg", False),
        ("image/png", "picture", True, "map.png", False),
    ]
    rig.work()
    assert len(rig.twilio.forms[0]["MediaUrl"]) == 2


# --- a file goes as a link ------------------------------------------------------------------------------------


def test_a_spreadsheet_goes_as_a_link_the_customer_s_phone_fetches_it_by(tmp_path):
    rig = Rig(tmp_path, Calling(row(1, "Can you send the price list?")))
    word = rig.ready()
    rig.calls(word, MessageSid=sid(1))
    book = workbook({"Prices": [["Dish", "Price"], ["Peking duck", (48, "$#,##0.00")]]})
    sent = rig.say("Here is our price list", files=[named("Price list 2027.xlsx", book)])
    assert sent.status_code == 200, sent.text
    text = sent.json()
    found = LINK.search(text["body"])
    assert found is not None, text["body"]
    path, token, name = found.groups()
    assert text["body"] == f"Here is our price list\nhttps://{ADDRESS}{path}" and name == "Price-list-2027.xlsx"
    assert (text["channel"], text["pictures_n"]) == ("sms", 1), "nothing goes in the text itself"
    assert text["pictures"] == [
        {"n": 0, "type": XLSX, "image": False, "kind": "sheet", "name": "Price list 2027.xlsx", "link": True}
    ]
    assert text["links"] == [], "the hub's own link is no link it goes and looks at"
    assert rig.work() == 1
    (form,) = rig.twilio.forms
    assert form["Body"] == [text["body"]] and "MediaUrl" not in form
    assert word not in text["body"], "the word for Twilio is in no link"
    # the customer taps the link: their phone comes from the internet, to the door
    got = rig.street.get(path)
    assert (got.status_code, got.content, got.headers["content-type"]) == (200, book, XLSX)
    assert got.headers["content-disposition"] == 'attachment; filename="Price-list-2027.xlsx"'
    assert got.headers["x-content-type-options"] == "nosniff" and "sandbox" in got.headers["content-security-policy"]
    head = rig.street.head(path)
    assert (head.status_code, head.headers["content-length"], head.content) == (200, str(len(book)), b"")
    assert rig.street.get(f"/f/{token}/whatever-name.xlsx").status_code == 200, "the token alone says which file"
    # the staff see what they sent, read by the hub like a customer's file
    card = rig.api.get(f"/texts/card/{text['id']}/0", params=AMY).json()
    assert (card["is"], card["sheets"][0]["rows"]) == ("sheet", [["Dish", "Price"], ["Peking duck", "$48.00"]])
    assert rig.api.get(f"/texts/picture/{text['id']}/0", params=AMY).content == book
    # no preview is made of the hub's own link
    assert rig.api.get(f"/texts/link/{text['id']}/0", params=AMY).status_code == 404
    # and what Twilio says of the text later changes nothing of its files
    delivered = row(901, text["body"], inbound=False, status="delivered")
    rig.twilio.add({**delivered, "sid": sid(901)})
    rig.calls(word, "status", MessageSid=sid(901))
    last = rig.texts()[-1]
    assert (last["state"], last["channel"], last["pictures"][0]["link"]) == ("delivered", "sms", True)


def test_a_word_file_a_presentation_an_old_office_file_and_any_other_file_go_as_links(tmp_path):
    rig = Rig(tmp_path, Calling(row(1, "What do you need from us?")))
    rig.calls(rig.ready(), MessageSid=sid(1))
    files = [
        ("Contract.docx", word(), DOCX, "doc"),
        ("Banquet.pptx", slides(), PPTX, "slides"),
        ("Old prices.xls", OLD_OFFICE, "application/vnd.ms-excel", "sheet"),
        ("Allergens.txt", b"Peanuts: Kung Pao\n", "text/plain", "words"),
        ("Logo.zip", b"PK\x05\x06" + bytes(18), "application/octet-stream", "file"),
    ]
    sent = rig.say("For Saturday", files=[named(name, data) for name, data, _, _ in files])
    assert sent.status_code == 200, sent.text
    text = sent.json()
    assert [(one["type"], one["kind"], one["link"]) for one in text["pictures"]] == [
        (kind, shown, True) for _, _, kind, shown in files
    ]
    links = LINK.findall(text["body"])
    assert [name for _, _, name in links] == [
        "Contract.docx",
        "Banquet.pptx",
        "Old-prices.xls",
        "Allergens.txt",
        "Logo.zip",
    ]
    assert text["body"].split("\n")[0] == "For Saturday" and len(text["body"].split("\n")) == 6, "a link a line"
    assert len({token for _, token, _ in links}) == 5, "each file its own token"
    for (path, _, _), (_, data, kind, _) in zip(links, files, strict=True):
        got = rig.street.get(path)
        assert (got.status_code, got.content, got.headers["content-type"].split(";")[0]) == (200, data, kind)
        assert got.headers["content-disposition"].startswith("attachment; ")
    rig.work()
    assert "MediaUrl" not in rig.twilio.forms[0]


def test_a_file_too_heavy_for_a_text_goes_as_a_link_and_a_pdf_s_link_shows_it(tmp_path):
    rig = Rig(tmp_path)
    rig.ready()
    light, big = pdf(1), heavy(pdf(1), CARRIED_BYTES + 1)
    text = rig.say("", files=[named("Menu.pdf", light), named("Brochure.pdf", big)]).json()
    assert [(one["name"], one["link"]) for one in text["pictures"]] == [("Menu.pdf", False), ("Brochure.pdf", True)]
    (path, _, name) = LINK.search(text["body"]).groups()
    assert name == "Brochure.pdf" and text["channel"] == "mms"
    got = rig.street.get(path)
    assert got.content == big and got.headers["content-disposition"] == 'inline; filename="Brochure.pdf"'
    rig.work()
    assert len(rig.twilio.forms[0]["MediaUrl"]) == 1


def test_a_text_s_files_go_in_it_while_they_fit_together_and_the_rest_go_as_links(tmp_path):
    rig = Rig(tmp_path)
    rig.ready()
    part = heavy(pdf(1), CARRIED_BYTES // 2 + 10_000)  # two of them are more than a text's files may weigh
    book = workbook()  # made once: a workbook holds the second it was made in, so another one may weigh a byte more
    sent = rig.say(
        "",
        pictures=[b64(JPEG)],
        files=[
            named("One.pdf", part),
            named("Prices.xlsx", book),
            named("Two.pdf", part),
            named("Lee.vcf", CONTACT),
        ],
    )
    assert sent.status_code == 200, sent.text
    text = sent.json()
    # the picture first, then the files that went in the text, then the ones that went as links
    assert [(one["n"], one["name"], one["link"]) for one in text["pictures"]] == [
        (0, "", False),
        (1, "One.pdf", False),
        (2, "Lee.vcf", False),
        (3, "Prices.xlsx", True),
        (4, "Two.pdf", True),
    ]
    assert [name for _, _, name in LINK.findall(text["body"])] == ["Prices.xlsx", "Two.pdf"]
    rig.work()
    urls = rig.twilio.forms[0]["MediaUrl"]
    assert [url.removeprefix(f"https://{ADDRESS}").split("/")[5] for url in urls] == ["0", "1", "2"]
    for n, data in enumerate((JPEG, part, CONTACT, book, part)):
        shown = rig.api.get(f"/texts/picture/{text['id']}/{n}", params=AMY)
        assert shown.status_code == 200 and len(shown.content) == len(data), n


def test_a_link_is_good_for_a_month_and_then_leads_nowhere(tmp_path):
    rig = Rig(tmp_path)
    rig.ready()
    text = rig.say("Prices", files=[named("Prices.xlsx", workbook())]).json()
    path, token, _ = LINK.search(text["body"]).groups()
    key = link_key(rig.app.state.way_secret["seal"])
    assert good_until(key, token) == T0 + MONTH
    assert rig.street.get(path).status_code == 200
    # behind the door the API says the same to whoever is in the building, and nothing to a made-up token
    assert rig.api.get(path).status_code == 200
    stranger = make_token(key, T0 + MONTH)  # marked with the hub's own key, and written down beside no file
    assert rig.api.get(f"/f/{stranger}/Prices.xlsx").status_code == 404
    assert rig.api.get(f"/f/{make_token(link_key(make()['seal']), T0 + MONTH)}/Prices.xlsx").status_code == 404
    assert rig.api.get(f"/f/{'A' * 28}/Prices.xlsx").status_code == 404
    rig.now += MONTH + 1
    rig.the_door._now = lambda: int(rig.now * 1000)  # noqa: SLF001 - the door on the test's clock
    assert rig.street.get(path).status_code == 404 and rig.api.get(path).status_code == 404


def test_a_link_leads_nowhere_once_the_hub_keeps_the_file_no_longer_or_the_way_in_is_turned_off(tmp_path):
    rig = Rig(tmp_path)
    rig.ready()
    text = rig.say("Prices", files=[named("Prices.xlsx", workbook())]).json()
    path, token, _ = LINK.search(text["body"]).groups()
    store = rig.app.state.texts.store
    assert store.picture(f"{LINKED}{token}", 0) == ("text/x-pointer", f"{text['id']}/0".encode())
    assert rig.street.get(path).status_code == 200
    store.drop_pictures(int(rig.now * 1000) + 1)  # a month on: the hub tidied it away
    assert rig.street.get(path).status_code == 404
    # and a screen says so of the file: it never went to Twilio, so nobody has it now
    gone = rig.api.get(f"/texts/picture/{text['id']}/0", params=AMY)
    assert (gone.status_code, gone.json()["detail"]["error"]) == (404, "unknown_picture")
    assert rig.twilio.asked == [], "Twilio is not asked for a file it was never given"
    again = rig.say("Prices again", files=[named("Prices.xlsx", workbook())]).json()
    path = LINK.search(again["body"])[1]
    assert rig.street.get(path).status_code == 200
    rig.api.delete("/hub/texts/way", headers=rig.auth)
    assert rig.street.get(path).status_code == 404 and rig.api.get(path).status_code == 404


def test_the_first_text_to_a_number_says_who_it_is_from_around_the_words_and_the_link(tmp_path):
    rig = Rig(tmp_path, Calling(row(1, "Menu?", who=LEE)))
    rig.ready()
    first = rig.say("Our price list", files=[named("Prices.xlsx", workbook())]).json()
    link = LINK.search(first["body"])[0]
    assert first["body"] == f"China Sky: Our price list\n{link}\nReply STOP to opt out."
    alone = rig.say("", to="+17815550177", files=[named("Prices.xlsx", workbook())]).json()
    link = LINK.search(alone["body"])[0]
    assert alone["body"] == f"China Sky: {link}\nReply STOP to opt out."


def test_a_tap_sent_twice_is_one_text_and_one_link(tmp_path):
    rig = Rig(tmp_path)
    rig.ready()
    one = rig.say("Prices", id="screen-abc-0002", files=[named("Prices.xlsx", workbook())]).json()
    two = rig.say("Prices", id="screen-abc-0002", files=[named("Prices.xlsx", workbook())]).json()
    assert one["id"] == two["id"] and one["body"] == two["body"]
    rig.work()
    assert len(rig.twilio.forms) == 1 and len(rig.texts()) == 1


# --- what is refused ------------------------------------------------------------------------------------------


def test_a_screen_is_told_what_a_text_can_carry(tmp_path):
    rig = Rig(tmp_path)
    send = rig.api.get("/texts", params=AMY).json()["send"]
    assert send == {
        "pictures": False,
        "most": SEND_MOST,
        "bytes": SEND_BYTES,
        "files": False,
        "carried": list(CARRIED),
        "file_bytes": CARRIED_BYTES,
        "link_days": 30,
    }
    rig.ready()
    assert rig.api.get("/texts", params=AMY).json()["send"]["files"] is True
    assert rig.api.get(f"/texts/with/{PAT}", params=AMY).json()["send"]["files"] is True
    assert "pdf" in CARRIED and "vcf" in CARRIED and "xlsx" not in CARRIED and "docx" not in CARRIED


def test_without_the_way_in_no_file_goes_at_all(tmp_path):
    rig = Rig(tmp_path)
    for files in ([named("Menu.pdf", pdf(1))], [named("Prices.xlsx", workbook())]):
        refused = rig.say("Here", files=files)
        assert (refused.status_code, refused.json()["detail"]["error"]) == (409, "no_way")
        assert "Keys and connections" in refused.json()["detail"]["message"]
    assert rig.texts() == [] and rig.twilio.posts == []
    # the rule is the conversations' own: a file that needs a link is refused where none can be made
    texts = Texts(location="China Sky")
    with pytest.raises(Refused) as no_way:
        texts.compose(PAT, "x", by_id="s1", by_name="Amy", files=[("Prices.xlsx", workbook())])
    assert no_way.value.code == "no_way" and texts.store.thread(PAT) is None
    text, new = texts.compose(PAT, "x", by_id="s1", by_name="Amy", files=[("Menu.pdf", pdf(1))])
    assert new and text.pictures[0].name == "Menu.pdf" and not text.pictures[0].link


def test_what_a_text_cannot_carry_of_files_is_refused_before_anything_is_written_down(tmp_path):
    rig = Rig(tmp_path)
    rig.ready()
    small = named("Menu.pdf", pdf(1))
    refused = {
        "bad_file": rig.say("x", files=[named("Empty.pdf", b"")]),
        "too_big": rig.say("x", files=[named("Big.pdf", heavy(pdf(1), SEND_BYTES // 2 + 1000))] * 2),
        "too_many": rig.say("x", pictures=[b64(JPEG)] * 3, files=[small] * 3),
    }
    for code, answer in refused.items():
        assert (answer.status_code, answer.json()["detail"]["error"]) == (422, code), answer.text
    assert (
        rig.say("x", files=[{"name": "Menu.pdf", "data": "not base64 at all!"}]).json()["detail"]["error"] == "bad_file"
    )
    assert rig.say("x", files=[small] * (SEND_MOST + 1)).status_code == 422
    assert rig.say("x", files=[{"name": "n" * 301, "data": b64(pdf(1))}]).status_code == 422
    assert rig.say("x", files=[{"data": b64(pdf(1))}]).status_code == 200, "a file without a name is called file"
    assert rig.texts()[-1]["pictures"][0]["name"] == "file"
    assert len(rig.texts()) == 1
    assert rig.api.post(f"/texts/with/{PAT}", json={"staff_id": "s5", "body": "x", "files": [small]}).status_code == 403


def test_a_name_made_to_break_a_link_or_a_header_breaks_neither(tmp_path):
    rig = Rig(tmp_path, Calling(row(1, "Send it over")))
    rig.calls(rig.ready(), MessageSid=sid(1))
    names = ['a".pdf\r\nSet-Cookie: x=y', "../../orders.xlsx", "<script>.xlsx", "%0d%0a.docx", "名前.xlsx"]
    text = rig.say("", files=[named(name, workbook()) for name in names]).json()
    links = LINK.findall(text["body"])
    assert len(links) == 5 and len(text["body"].split("\n")) == 5, "each link whole, on its own line"
    for path, _, name in links:
        assert re.fullmatch(r"[A-Za-z0-9._-]{1,40}", name)
        got = rig.street.get(path)
        assert got.status_code == 200 and re.fullmatch(
            r'attachment; filename="[A-Za-z0-9._-]{1,40}"', got.headers["content-disposition"]
        )
        assert "set-cookie" not in got.headers
    assert all("\n" not in one["name"] and "/" not in one["name"] for one in text["pictures"])


# --- kept ------------------------------------------------------------------------------------------------------


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_a_sent_file_its_name_and_its_link_are_kept_in_postgresql_with_its_text():
    import psycopg

    from pos.texts_pg import PgTextStore

    tables = ("text_message", "text_thread", "text_picture")
    with psycopg.connect(DSN, autocommit=True) as conn:
        for table in tables:
            conn.execute(f"DROP TABLE IF EXISTS {table}, schema_migrations")
    way = TwilioWay(ADDRESS, make()["key"], make()["seal"])
    store = PgTextStore(DSN)
    try:
        texts = Texts(store, now=lambda: float(T0), location="China Sky")
        book = workbook()
        text, new = texts.compose(
            PAT,
            "Prices",
            by_id="s1",
            by_name="Amy",
            pictures=[GIF],
            files=[("Menu.pdf", pdf(1)), ("Prices.xlsx", book)],
            link=way.file_link,
        )
        assert new and (text.channel, text.pictures_n) == ("mms", 3)
        again = PgTextStore(DSN)  # the hub after a restart
        try:
            after = Texts(again)
            kept = again.get(text.text_id)
            assert kept is not None and kept == text
            assert [(p.type, p.name, bool(p.link)) for p in kept.pictures] == [
                ("image/gif", "", False),
                ("application/pdf", "Menu.pdf", False),
                (XLSX, "Prices.xlsx", True),
            ]
            token = kept.pictures[2].link
            assert kept.body == f"China Sky: Prices\nhttps://{ADDRESS}/f/{token}/Prices.xlsx\nReply STOP to opt out."
            assert kept.links() == [] and kept.as_json()["pictures"][2]["link"] is True
            assert after.linked_file(token) == ("Prices.xlsx", XLSX, book)
            assert after.linked_file(kept.pictures[1].link) is None and after.linked_file("A" * 28) is None
            assert after.sent_picture(text.text_id, 1) == ("application/pdf", pdf(1))
        finally:
            again.close()
        store.drop_pictures(T0 * 1000 + 1)
        assert texts.linked_file(token) is None and store.picture(f"{OWN}{text.text_id}", 2) is None
    finally:
        store.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            for table in tables:
                conn.execute(f"DROP TABLE IF EXISTS {table}, schema_migrations")
