"""Nothing a caller sends makes the hub work or grow without end (docs/security.md, "How much the hub takes").

A call is weighed before it is read: by what it says of itself, and by what actually comes. A picture is
measured before it is decoded, by its letters and then by its pixels. A workbook is measured before it is
opened, zipped and unzipped. A batch of operations has a most. And the two lists the hub keeps of whoever
called (the screens holding the change feed open, the names of the devices it heard from) have an end."""

from __future__ import annotations

import asyncio
import base64
import io
import json
import struct
import threading
import zipfile
import zlib
from pathlib import Path
from typing import Any

import pytest
from fastapi.testclient import TestClient
from PIL import Image

import pos.api.faces as api_faces
import pos.api.menu_admin as menu_admin
import pos.api.photos as api_photos
from pos.api.app import create_app
from pos.api.feed import SCREENS_MOST, ChangeFeed
from pos.api.limits import BODY_MOST, OPS_MOST, SMALLER, BodyCap
from pos.api.menu_admin import UNPACKED_MOST, WORKBOOK_MOST
from pos.devices import NAMES_MOST, DevicesSeen
from pos.identity.faces import FRAME_PIXELS, SCREENS_KEPT, load_rgb
from pos.identity.photos import MAX_BYTES
from pos.menu.service import MenuService, load_definitions
from pos.settings import SettingStore
from pos.sync.oplog import OpStore

from .conftest import office
from .identity.test_faces import AMY, RED, enrolled, jpeg_of
from .identity.test_faces import client as face_client
from .identity.test_faces import service as face_service


def b64(data: bytes) -> str:
    return base64.b64encode(data).decode()


def hub(**more: Any) -> TestClient:
    return TestClient(create_app(OpStore(), settings=SettingStore(), **more))


class Decoded:
    """Every base64 that is decoded while this stands, by how many letters it had."""

    def __init__(self, monkeypatch, module) -> None:
        self.letters: list[int] = []
        real = base64.b64decode

        def spy(data, *args, **kwargs):
            self.letters.append(len(data))
            return real(data, *args, **kwargs)

        monkeypatch.setattr(module.base64, "b64decode", spy)


# --- a picture is measured before it is decoded ---------------------------------------------------------------------


def photo(jpeg: bytes) -> dict[str, Any]:
    return {"photo_id": "p1", "device": "t1", "event": "void", "jpeg_b64": b64(jpeg)}


def test_a_screen_s_picture_that_is_too_big_is_turned_away_before_it_is_decoded(monkeypatch):
    c = hub()
    decoded = Decoded(monkeypatch, api_photos)
    fits = b"\xff\xd8" + b"0" * (MAX_BYTES - 2)
    assert c.post("/events/photos", json=photo(fits)).status_code == 202
    assert len(decoded.letters) == 1
    for too_big in (fits + b"0" * 3, fits * 4):
        answer = c.post("/events/photos", json={**photo(too_big), "photo_id": "p2"})
        assert (answer.status_code, answer.json()["detail"]["error"]) == (413, "too_large")
    assert len(decoded.letters) == 1, "nothing that big was decoded"
    assert c.app.state.photos.get("p2") is None
    # letters that are no base64 at all are not decoded for being long either
    junk = c.post("/events/photos", json={**photo(b""), "jpeg_b64": "!" * (MAX_BYTES * 2)})
    assert junk.status_code == 413 and len(decoded.letters) == 1


def test_a_frame_for_the_face_sign_in_that_is_too_big_is_turned_away_before_it_is_decoded(monkeypatch):
    api, _, _ = face_client()
    auth = office(api, device="t1")
    decoded = Decoded(monkeypatch, api_faces)
    fits = jpeg_of((200, 30, 30))
    assert api.post("/signin/face", json={"device": "mac1", "jpeg_b64": b64(fits)}).status_code == 200
    assert len(decoded.letters) == 1
    too_big = b"\xff\xd8" + b"0" * (api_faces.MAX_FRAME + 4)
    answer = api.post("/signin/face", json={"device": "mac1", "jpeg_b64": b64(too_big)})
    assert (answer.status_code, answer.json()["detail"]["error"]) == (413, "too_large")
    assert len(decoded.letters) == 1, "it was not decoded"
    # the same goes for a view sent to enroll somebody
    sample = api.post("/admin/staff/s1/face/samples", json={"device": "mac1", "jpeg_b64": b64(too_big)}, headers=auth)
    assert (sample.status_code, sample.json()["detail"]["error"]) == (413, "too_large")
    # (the manager's token is base64 too, and is decoded to be read: nothing the size of the frame was)
    assert [n for n in decoded.letters if n > api_faces.MAX_FRAME] == []


def test_a_small_file_that_unfolds_into_a_huge_picture_is_not_unfolded(monkeypatch):
    """A JPEG of a few thousand bytes can say it is tens of millions of pixels: decoding it is what costs."""
    still = io.BytesIO()
    Image.new("L", (6000, 5000)).save(still, "JPEG", quality=20)
    bomb = still.getvalue()
    assert len(bomb) < api_faces.MAX_FRAME and 6000 * 5000 > FRAME_PIXELS, "small enough to get past its weight"
    with pytest.raises(ValueError, match="pixels"):
        load_rgb(bomb)
    # and a small picture whose first bytes only claim to be enormous (60,000 by 60,000) is believed, and refused
    liar = bytearray(jpeg_of((200, 30, 30)))
    at = liar.index(b"\xff\xc0") + 5  # the frame header: marker, length, precision, then height and width
    liar[at : at + 4] = (60_000).to_bytes(2, "big") * 2
    with pytest.raises(ValueError, match="pixels"):
        load_rgb(bytes(liar))
    api, svc, _ = face_client()
    seen: list[Any] = []
    monkeypatch.setattr(svc.engine, "faces", lambda rgb, **more: seen.append(rgb.shape) or [])
    answer = api.post("/signin/face", json={"device": "mac1", "jpeg_b64": b64(bomb)})
    assert (answer.status_code, answer.json()["detail"]["error"]) == (413, "too_large")
    claimed = api.post("/signin/face", json={"device": "mac1", "jpeg_b64": b64(bytes(liar))})
    assert (claimed.status_code, claimed.json()["detail"]["error"]) == (413, "too_large")
    assert seen == [], "neither reached the engine"
    broken = api.post("/signin/face", json={"device": "mac1", "jpeg_b64": b64(b"\xff\xd8 not a picture at all")})
    assert (broken.status_code, broken.json()["detail"]["error"]) == (422, "not_jpeg")
    assert Image.MAX_IMAGE_PIXELS is not None and Image.MAX_IMAGE_PIXELS <= 24_000_000, "and Pillow's own net"


# --- a call is weighed before it is read ----------------------------------------------------------------------------


def test_a_call_that_says_it_weighs_too_much_is_answered_without_being_read():
    c = hub()
    heavy = c.post(
        "/orders/o1/ops", content=b"[" + b" " * BODY_MOST + b"]", headers={"content-type": "application/json"}
    )
    assert (heavy.status_code, heavy.json()["detail"]["error"]) == (413, "too_large")
    # the calls that carry one small picture have a smaller most of their own
    assert SMALLER["/events/photos"] < BODY_MOST and SMALLER["/signin/face"] < BODY_MOST
    padded = json.dumps({**photo(b"\xff\xd8"), "more": "x" * SMALLER["/events/photos"]})
    answer = c.post("/events/photos", content=padded, headers={"content-type": "application/json"})
    assert (answer.status_code, answer.json()["detail"]["error"]) == (413, "too_large")
    assert c.post("/events/photos", json=photo(b"\xff\xd8\xff")).status_code == 202


class Caller:
    """A caller that sends its body in pieces and never says how much is coming."""

    def __init__(self, pieces: int, piece: bytes = b"x" * 1_000_000) -> None:
        self._left, self._piece = pieces, piece
        self.sent = 0
        self.answer: list[dict[str, Any]] = []

    async def receive(self) -> dict[str, Any]:
        if self._left == 0:
            return {"type": "http.disconnect"}
        self._left -= 1
        self.sent += len(self._piece)
        return {"type": "http.request", "body": self._piece, "more_body": self._left > 0}

    async def send(self, message: dict[str, Any]) -> None:
        self.answer.append(message)

    @property
    def status(self) -> int:
        return next(m["status"] for m in self.answer if m["type"] == "http.response.start")


def scope(path: str = "/anything", method: str = "POST") -> dict[str, Any]:
    return {"type": "http", "method": method, "path": path, "headers": []}


def test_a_call_that_does_not_say_what_it_weighs_is_cut_off_when_it_has_sent_too_much():
    taken: list[int] = []

    async def reads_everything(scope, receive, send) -> None:
        got = 0
        while True:
            message = await receive()
            if message["type"] != "http.request":
                raise RuntimeError("the caller went away")  # as a server's own code finds it
            got += len(message.get("body", b""))
            taken.append(got)
            if not message.get("more_body"):
                break
        await send({"type": "http.response.start", "status": 200, "headers": []})
        await send({"type": "http.response.body", "body": b"ok"})

    capped = BodyCap(reads_everything, most=3_000_000)
    fits = Caller(3)
    asyncio.run(capped(scope(), fits.receive, fits.send))
    assert fits.status == 200
    endless = Caller(500)
    asyncio.run(capped(scope(), endless.receive, endless.send))
    assert endless.status == 413 and len([m for m in endless.answer if m["type"] == "http.response.start"]) == 1
    assert json.loads(endless.answer[-1]["body"]) == {"detail": {"error": "too_large", "most": 3_000_000}}
    assert max(taken) <= 3_000_000, "no more than the most was handed to the hub's own code"
    assert endless.sent <= 4_000_000, "and the rest was never asked for"
    # a call that is only read from (no body to speak of) is none of its business
    asyncio.run(capped(scope(method="GET"), Caller(1, b"").receive, (quiet := Caller(0)).send))
    assert quiet.status == 200


# --- a batch of operations has a most -------------------------------------------------------------------------------


def test_one_call_carries_no_more_operations_than_a_long_evening_offline_makes():
    c = TestClient(create_app(OpStore(physical=lambda: 1_800_000_100_000), settings=SettingStore()))

    def op(n: int) -> dict[str, Any]:
        stamp = f"{1_800_000_000_000 + n}-0-t1"
        return {"op_id": f"op{n}", "order_id": "o1", "hlc": stamp, "device": "t1", "kind": "set_field", "data": {}}

    answer = c.post("/orders/o1/ops", json=[op(n) for n in range(OPS_MOST + 1)])
    assert (answer.status_code, answer.json()["detail"]["error"]) == (413, "too_many")
    assert answer.json()["detail"]["most"] == OPS_MOST
    assert c.app.state.store.cursor == 0, "none of it was stored"
    assert c.post("/orders/o1/ops", json=[op(n) for n in range(50)]).status_code == 202
    assert OPS_MOST >= 1_000, "an order rung in offline all evening is far below it"


def test_too_many_operations_are_refused_before_any_of_them_is_looked_at():
    """Things that are no operations at all are answered with a line for every field each lacks: 400,000 of
    them (1.2 MB to send) cost the hub half a minute and two gigabytes to say so. Past the most, nothing of
    the batch is looked at."""
    c = hub()
    answer = c.post("/orders/o1/ops", json=[{}] * (OPS_MOST + 1))
    assert (answer.status_code, answer.json()["detail"]["error"]) == (413, "too_many")
    assert answer.json()["detail"]["most"] == OPS_MOST and len(answer.content) < 1_000
    # as many as one call may carry are looked at, and said to be wrong, as before
    wrong = c.post("/orders/o1/ops", json=[{}] * OPS_MOST)
    assert wrong.status_code == 422 and len(wrong.json()["detail"]) >= OPS_MOST
    # and what is no list, or no JSON, is refused as it always was
    assert c.post("/orders/o1/ops", json={"ops": []}).status_code == 422
    assert c.post("/orders/o1/ops", content=b"[{", headers={"content-type": "application/json"}).status_code == 422
    assert c.post("/orders/o1/ops", json=[]).status_code == 202


# --- the lists of whoever called have an end ------------------------------------------------------------------------


def test_no_more_screens_hold_the_change_feed_open_than_a_location_has():
    async def scenario() -> None:
        feed = ChangeFeed(heartbeat=30, most=2)
        one, two = feed.stream({}), feed.stream({})
        await one.__anext__(), await two.__anext__()
        assert feed.full is True and feed.screens == 2
        await one.aclose()
        assert feed.full is False
        await two.aclose()

    asyncio.run(scenario())
    assert SCREENS_MOST >= 100
    c = hub(feed=ChangeFeed(most=0))
    answer = c.get("/live")
    assert (answer.status_code, answer.json()["detail"]["error"]) == (503, "busy")
    assert c.get("/health").json()["screens"] == 0


def test_the_hub_remembers_the_devices_it_heard_from_last_and_not_every_name_ever_sent():
    now = [1_000.0]
    seen = DevicesSeen(clock=lambda: now[0], most=3)
    for name in ("mac1", "mac2", "ipad1"):
        now[0] += 1
        seen.heard(name)
    now[0] += 1
    seen.heard("MAC1")  # the same screen, heard again
    now[0] += 1
    seen.heard("iphone1")
    assert [row["device"] for row in seen.listed()] == ["ipad1", "iphone1", "MAC1"], "mac2 was heard longest ago"
    seen.heard("x" * 121)
    seen.heard("   ")
    assert len(seen.listed()) == 3 and seen.last_heard("x" * 121) is None
    assert NAMES_MOST >= 200
    # a stranger making up names costs the hub nothing that lasts
    c = hub()
    for n in range(NAMES_MOST + 50):
        c.app.state.devices.heard(f"made-up-{n}")
    assert len(c.app.state.devices.listed()) == NAMES_MOST


def test_what_face_sign_in_keeps_for_each_screen_has_an_end():
    svc = face_service()
    enrolled(svc, "s1", AMY)
    frame = jpeg_of(RED, size=(64, 48))
    svc.engine.turn = 1.6  # a likeness that takes a second frame from the same screen to sign in
    more = SCREENS_KEPT + 100
    for n in range(more):  # a face seen once, under a new name each time
        assert svc.identify(frame, device=f"made-up-{n}").reason == "again"
    assert len(svc._sightings) == SCREENS_KEPT
    # the names that were quiet longest are the ones forgotten: the last name's second frame agrees with its
    # first, the first name's is a first frame again
    assert svc.identify(frame, device=f"made-up-{more - 1}").signed_in is not None
    assert svc.identify(frame, device="made-up-0").reason == "again"
    svc.engine.turn = 0.0  # her own enrolled view: a sign-in on one frame, and her face followed from then on
    for n in range(more):
        assert svc.identify(frame, device=f"another-{n}").signed_in is not None
    assert len(svc._tracks) == SCREENS_KEPT
    # a screen whose face was forgotten is asked nothing new: its next frame recognises her again
    assert svc.identify(frame, device="another-0", current="s1").reason == "same"


def test_frames_from_many_screens_at_once_are_kept_in_step():
    svc = face_service()
    enrolled(svc, "s1", AMY)
    frame = jpeg_of(RED, size=(64, 48))
    svc.engine.turn = 1.6
    failed: list[BaseException] = []

    def screens(crowd: int) -> None:
        try:
            for n in range(300):
                svc.identify(frame, device=f"crowd-{crowd}-{n}")
                svc.identify(frame, device="one-shared-name")
        except BaseException as err:  # noqa: BLE001 - whatever it was, the test says so
            failed.append(err)

    crowds = [threading.Thread(target=screens, args=(crowd,)) for crowd in range(8)]
    for crowd in crowds:
        crowd.start()
    for crowd in crowds:
        crowd.join(60)
    assert failed == []
    assert len(svc._sightings) <= SCREENS_KEPT and len(svc._tracks) <= SCREENS_KEPT


# --- a workbook is measured before it is opened ---------------------------------------------------------------------


def test_a_workbook_is_measured_zipped_and_unzipped_before_it_is_opened(monkeypatch):
    c = TestClient(create_app(OpStore(), menu=MenuService(load_definitions("example")), settings=SettingStore()))
    auth = office(c, device="mac1")
    opened: list[int] = []
    real = menu_admin.import_workbook
    monkeypatch.setattr(menu_admin, "import_workbook", lambda *a, **k: opened.append(1) or real(*a, **k))
    sheet = c.get("/admin/menu/workbook", headers=auth).content
    assert len(sheet) * 10 < WORKBOOK_MOST, "the real menu's workbook is nowhere near the most"
    assert c.post("/admin/menu/workbook", content=sheet, headers=auth).status_code == 200 and opened == [1]
    # too heavy as it comes
    heavy = c.post("/admin/menu/workbook", content=b"PK" + b"0" * WORKBOOK_MOST, headers=auth)
    assert (heavy.status_code, heavy.json()["detail"]["error"]) == (413, "too_large")
    # light as it comes, and enormous once unzipped
    folded = io.BytesIO()
    with zipfile.ZipFile(folded, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", "<Types/>")
        z.writestr("xl/worksheets/sheet1.xml", b"0" * (UNPACKED_MOST + 1))
    assert len(folded.getvalue()) < WORKBOOK_MOST
    bomb = c.post("/admin/menu/workbook", content=folded.getvalue(), headers=auth)
    assert (bomb.status_code, bomb.json()["detail"]["error"]) == (413, "too_large")
    # a thousand little sheets
    many = io.BytesIO()
    with zipfile.ZipFile(many, "w", zipfile.ZIP_DEFLATED) as z:
        for n in range(2_001):
            z.writestr(f"xl/worksheets/sheet{n}.xml", "<x/>")
    crowd = c.post("/admin/menu/workbook", content=many.getvalue(), headers=auth)
    assert (crowd.status_code, crowd.json()["detail"]["error"]) == (413, "too_large")
    assert opened == [1], "none of the three was opened"
    # and what is no workbook at all is said as before
    junk = c.post("/admin/menu/workbook", content=b"not a workbook", headers=auth)
    assert (junk.status_code, junk.json()["detail"]["error"]) == (422, "bad_workbook")


def understated(sheet: bytes, name: str, padding: int, *, checksum_too: bool) -> bytes:
    """`sheet` with `padding` blanks packed behind what its part `name` holds, and a list of contents that
    still gives that part's old size (with `checksum_too`, its old checksum as well): a file that says of
    itself that it unzips to what the honest one did."""
    held = io.BytesIO()
    with zipfile.ZipFile(io.BytesIO(sheet)) as old, zipfile.ZipFile(held, "w", zipfile.ZIP_DEFLATED) as new:
        for part in old.infolist():
            content = old.read(part)
            if part.filename == name:
                was, content = content, content + b" " * padding
            new.writestr(part.filename, content)
    raw = bytearray(held.getvalue())
    with zipfile.ZipFile(io.BytesIO(bytes(raw))) as z:
        local, listed = z.getinfo(name).header_offset, z.start_dir

    def two(at: int) -> int:
        return int.from_bytes(raw[at : at + 2], "little")

    while raw[listed + 46 : listed + 46 + two(listed + 28)] != name.encode():  # the part's line in the list
        listed += 46 + two(listed + 28) + two(listed + 30) + two(listed + 32)
    for header, checksum, size in ((local, 14, 22), (listed, 16, 24)):
        struct.pack_into("<I", raw, header + size, len(was))
        if checksum_too:
            struct.pack_into("<I", raw, header + checksum, zlib.crc32(was))
    return bytes(raw)


def unfolds_to(path: Path | str) -> int:
    """How many bytes the parts of a zip file really unfold into, whatever its own list says of them: what
    is packed for each part is unpacked here by itself, to the end."""
    total = 0
    with open(path, "rb") as f, zipfile.ZipFile(path) as z:
        for part in z.infolist():
            f.seek(part.header_offset)
            head = f.read(30)
            f.seek(
                part.header_offset + 30 + int.from_bytes(head[26:28], "little") + int.from_bytes(head[28:30], "little")
            )
            packed = f.read(part.compress_size)
            assert part.compress_type in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED)
            total += len(packed) if part.compress_type == zipfile.ZIP_STORED else len(zlib.decompress(packed, -15))
    return total


def workbook_hub(monkeypatch) -> tuple[TestClient, dict[str, str], list[int]]:
    """A hub with a menu, a manager's session, and what each file handed to the reader really unfolds into."""
    c = TestClient(create_app(OpStore(), menu=MenuService(load_definitions("example")), settings=SettingStore()))
    handed: list[int] = []
    real = menu_admin.import_workbook

    def reader(defs, path, **how):
        handed.append(unfolds_to(path))
        return real(defs, path, **how)

    monkeypatch.setattr(menu_admin, "import_workbook", reader)
    return c, office(c, device="mac1"), handed


def test_a_workbook_that_understates_what_it_unzips_to_is_never_unfolded(monkeypatch):
    c, auth, handed = workbook_hub(monkeypatch)
    sheet = c.get("/admin/menu/workbook", headers=auth).content
    with zipfile.ZipFile(io.BytesIO(sheet)) as z:
        honest = sum(part.file_size for part in z.infolist())
    assert c.post("/admin/menu/workbook", content=sheet, headers=auth).status_code == 200 and handed == [honest]
    # three times the most, packed behind the styles, in a file whose list still says the old size
    lying = understated(sheet, "xl/styles.xml", 3 * UNPACKED_MOST, checksum_too=False)
    with zipfile.ZipFile(io.BytesIO(lying)) as z:
        assert sum(part.file_size for part in z.infolist()) == honest and len(lying) < WORKBOOK_MOST
    damaged = c.post("/admin/menu/workbook", content=lying, headers=auth)
    assert (damaged.status_code, damaged.json()["detail"]["error"]) == (422, "bad_workbook")
    assert handed == [honest], "the reader, which reads a part whole, never got it"
    # and with the checksum of the old size too, so that nothing in the file contradicts its list: what the
    # reader gets is the workbook the list describes, and the rest was never unfolded
    lying = understated(sheet, "xl/styles.xml", 3 * UNPACKED_MOST, checksum_too=True)
    answer = c.post("/admin/menu/workbook", content=lying, headers=auth)
    assert answer.status_code == 200, answer.text
    assert handed == [honest, honest]


def test_a_workbook_packed_in_a_way_no_spreadsheet_packs_one_is_not_opened(monkeypatch):
    c, auth, handed = workbook_hub(monkeypatch)
    sheet = c.get("/admin/menu/workbook", headers=auth).content
    for method in (zipfile.ZIP_BZIP2, zipfile.ZIP_LZMA):  # these unfold without a most, however they are read
        other = io.BytesIO()
        with zipfile.ZipFile(io.BytesIO(sheet)) as old, zipfile.ZipFile(other, "w", method) as new:
            for part in old.infolist():
                new.writestr(part.filename, old.read(part))
        answer = c.post("/admin/menu/workbook", content=other.getvalue(), headers=auth)
        assert (answer.status_code, answer.json()["detail"]["error"]) == (422, "bad_workbook")
    # nor one that holds a part twice
    twice = io.BytesIO()
    with zipfile.ZipFile(io.BytesIO(sheet)) as old, zipfile.ZipFile(twice, "w", zipfile.ZIP_DEFLATED) as new:
        for part in old.infolist():
            new.writestr(part.filename, old.read(part))
        with pytest.warns(UserWarning, match="Duplicate name"):
            new.writestr("xl/styles.xml", b"<styleSheet/>")
    answer = c.post("/admin/menu/workbook", content=twice.getvalue(), headers=auth)
    assert (answer.status_code, answer.json()["detail"]["error"]) == (422, "bad_workbook")
    assert handed == []
