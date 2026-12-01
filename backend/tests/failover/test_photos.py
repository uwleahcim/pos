"""Audit of 2026-11-29, workstream 7, item 1: event photos are kept past a restart.

They were in the hub's memory, the newest two thousand, and gone with every `hubctl update`: a check's
history then showed its steps without who was at the screen. A hub keeps what is known of a photo in
PostgreSQL (`event_photo`) and the picture as a file in its photos folder (`/opt/pos/photos`), for as long as
the design keeps a photo and no longer."""

from __future__ import annotations

import base64
import os
import stat
import threading
from pathlib import Path

import pytest

from pos.identity import photos as module
from pos.identity.photos import (
    KEEP_DAYS,
    KEEP_ON_DISK,
    MAX_BYTES,
    PRUNE_EVERY,
    EventPhoto,
    PgPhotoStore,
    PhotoStore,
    default_photos,
    file_of,
)
from pos.sync.pgstore import ReadOnlyError

from ..conftest import office
from ..migrations.conftest import BEFORE, STANDBY, Scratch, a_hub_on, has_followed, needs_database, the_build_before

pytestmark = needs_database

JPEG = b"\xff\xd8\xff\xe0" + b"who was at the screen " * 900 + b"\xff\xd9"
DAY = 24 * 3600.0
T0 = 1_800_000_000.0  # the hub's wall clock, in seconds


def photo(n: int, *, op: str | None = None, jpeg: bytes | None = None, event: str = "fire") -> EventPhoto:
    return EventPhoto(f"ph{n}", "mac1", op, event, "s1", T0 + n, JPEG + bytes([n % 251]) if jpeg is None else jpeg)


class Hub:
    """A hub's photo store whose two clocks the test holds. `again()` is the hub started again on the same
    database and the same folder."""

    def __init__(self, scratch: Scratch, folder: Path, *, url: str | None = None, keep: int = 1000, days: float = 30):
        self.now = T0
        self.ticked = 0.0
        self._made = (url or scratch.url, folder, keep, days)
        self.again()

    def again(self) -> PgPhotoStore:
        if getattr(self, "store", None) is not None:
            self.store.close()
        url, folder, keep, days = self._made
        self.store = PgPhotoStore(url, folder, keep=keep, days=days, clock=lambda: self.now, ticks=lambda: self.ticked)
        return self.store

    def close(self) -> None:
        self.store.close()


@pytest.fixture
def folder(tmp_path: Path) -> Path:
    return tmp_path / "photos"


@pytest.fixture
def hub(scratch: Scratch, folder: Path):
    made = Hub(scratch, folder)
    try:
        yield made
    finally:
        made.close()


def files(folder: Path) -> list[str]:
    """Every file under the folder, by its path in it."""
    return sorted(str(path.relative_to(folder)) for path in folder.rglob("*") if path.is_file())


def rows(scratch: Scratch) -> list[str]:
    return [row[0] for row in scratch.run("SELECT photo_id FROM event_photo ORDER BY seq")]


def mode(path: Path) -> int:
    return stat.S_IMODE(path.stat().st_mode)


# Kept, and there after a restart ---------------------------------------------------------------------------


def test_a_photo_is_a_row_in_the_database_and_a_file_in_the_folder(scratch: Scratch, hub: Hub, folder: Path):
    kept = hub.store.put(photo(1, op="op9"))
    assert kept.jpeg == photo(1).jpeg
    assert files(folder) == [file_of("ph1")]
    assert (folder / file_of("ph1")).read_bytes() == photo(1).jpeg
    assert scratch.records("event_photo") == [
        {
            "photo_id": "ph1",
            "seq": 1,
            "device": "mac1",
            "op_id": "op9",
            "event": "fire",
            "staff_id": "s1",
            "taken_at": T0 + 1,
            "kept_at": T0,
            "size": len(photo(1).jpeg),
            "file": file_of("ph1"),
        }
    ]


def test_the_folder_and_what_is_in_it_are_the_hubs_own_users_alone(hub: Hub, folder: Path):
    """Pictures of the staff: nobody else on the hub looks into the folder, whatever the umask."""
    was = os.umask(0)
    try:
        hub.store.put(photo(1))
    finally:
        os.umask(was)
    picture = folder / file_of("ph1")
    assert (mode(folder), mode(picture.parent), mode(picture)) == (0o700, 0o700, 0o600)


def test_a_folder_that_was_open_to_others_is_closed_when_the_hub_starts(scratch: Scratch, tmp_path: Path):
    folder = tmp_path / "photos"
    folder.mkdir(mode=0o755)
    folder.chmod(0o755)
    store = PgPhotoStore(scratch.url, folder)
    try:
        assert mode(folder) == 0o700
    finally:
        store.close()


def test_a_hub_that_starts_again_has_every_photo_and_its_picture(hub: Hub):
    for n in (1, 2, 3):
        hub.store.put(photo(n, op=f"op{n}"))
    store = hub.again()
    assert len(store) == 3
    got = store.get("ph2")
    assert (
        got is not None
        and got.jpeg == photo(2).jpeg
        and got == EventPhoto("ph2", "mac1", "op2", "fire", "s1", T0 + 2, photo(2).jpeg, len(photo(2).jpeg))
    )
    assert [p.photo_id for p in store.recent()] == ["ph3", "ph2", "ph1"]  # the newest first
    assert [p.photo_id for p in store.recent(2)] == ["ph3", "ph2"]
    listed = store.recent(1)[0]
    assert listed.jpeg == b"" and listed.bytes == len(photo(3).jpeg)  # a list reads no picture off the disk
    of_op = store.for_op("op1")
    assert of_op is not None and (of_op.photo_id, of_op.staff_id) == ("ph1", "s1")
    assert store.for_op("op-nobody-took-a-photo-of") is None and store.get("ph9") is None


def test_the_same_photo_sent_twice_is_one_photo_and_the_first_stays(scratch: Scratch, hub: Hub, folder: Path):
    hub.store.put(photo(1, op="op1"))
    again = hub.store.put(photo(1, op="op1", jpeg=b"\xff\xd8 another picture under the same id"))
    assert again.photo_id == "ph1" and again.bytes == len(photo(1).jpeg)
    assert rows(scratch) == ["ph1"] and files(folder) == [file_of("ph1")]
    got = hub.store.get("ph1")
    assert got is not None and got.jpeg == photo(1).jpeg


def test_an_operation_shows_the_first_photo_taken_with_it(hub: Hub):
    hub.store.put(photo(1, op="op1"))
    hub.store.put(photo(2, op="op1"))
    found = hub.store.for_op("op1")
    assert found is not None and found.photo_id == "ph1"


def test_a_photo_that_is_too_big_is_refused_and_leaves_nothing(scratch: Scratch, hub: Hub, folder: Path):
    with pytest.raises(ValueError, match="too large"):
        hub.store.put(photo(1, jpeg=b"\xff\xd8" + b"x" * MAX_BYTES))
    assert rows(scratch) == [] and files(folder) == []


def test_photos_sent_at_the_same_moment_are_each_kept_once(scratch: Scratch, hub: Hub, folder: Path):
    """Eight screens, the same six photos each (a screen sends a photo again until it hears it was kept),
    all at once: six rows, six whole pictures, nothing left beside them."""
    go = threading.Barrier(8)
    wrong: list[BaseException] = []

    def send() -> None:
        try:
            go.wait(timeout=30)
            for n in range(6):
                hub.store.put(photo(n))
        except BaseException as err:  # noqa: BLE001 - told below, on the test's own thread
            wrong.append(err)

    senders = [threading.Thread(target=send) for _ in range(8)]
    for sender in senders:
        sender.start()
    for sender in senders:
        sender.join(timeout=120)
    assert wrong == [] and not any(sender.is_alive() for sender in senders)
    assert sorted(rows(scratch)) == [f"ph{n}" for n in range(6)]
    assert files(folder) == sorted(file_of(f"ph{n}") for n in range(6))
    assert all((folder / file_of(f"ph{n}")).read_bytes() == photo(n).jpeg for n in range(6))


# Names ------------------------------------------------------------------------------------------------------

AWKWARD = [
    "../../etc/passwd",
    "..",
    ".",
    "",
    "/etc/cron.d/pos",
    "a/b/c",
    "..\\..\\windows",
    "ph\x00.jpg",
    "con",
    "x" * 200,
    "名前 with a space\n and a line",
    "\ud800 half a pair",
]


@pytest.mark.parametrize("photo_id", AWKWARD)
def test_no_id_a_screen_sends_names_a_file_outside_the_folder(hub: Hub, folder: Path, tmp_path: Path, photo_id: str):
    """The file's name is made from the id's digest and nothing else of it."""
    outside_before = sorted(path.name for path in tmp_path.iterdir())
    sent = EventPhoto(photo_id, "mac1", None, "fire", "s1", T0, JPEG)
    hub.store.put(sent)
    (kept,) = files(folder)
    assert module._FILE.fullmatch(kept)
    assert (folder / kept).resolve().is_relative_to(folder.resolve())
    assert sorted(path.name for path in tmp_path.iterdir()) == sorted({*outside_before, "photos"})
    got = hub.store.get(photo_id)
    assert got is not None and got.jpeg == JPEG


def test_a_file_name_in_the_database_that_is_not_one_of_the_stores_is_never_followed(
    scratch: Scratch, hub: Hub, folder: Path, tmp_path: Path
):
    """A row that was changed by hand (or a backup of somebody else's) to name a file elsewhere: the store
    reads nothing there, and takes nothing away there when the row has had its days."""
    secret = tmp_path / "secret.jpg"
    secret.write_bytes(b"\xff\xd8 not the store's to read or to remove")
    hub.store.put(photo(1))
    scratch.run("UPDATE event_photo SET file = '../secret.jpg'")
    assert hub.store.get("ph1") is None
    hub.now += 40 * DAY
    assert hub.store.prune() == 1 and rows(scratch) == []
    assert secret.exists()


# What has had its days --------------------------------------------------------------------------------------


def test_the_oldest_photos_past_the_most_kept_go_with_their_pictures(scratch: Scratch, folder: Path):
    hub = Hub(scratch, folder, keep=3)
    try:
        for n in range(1, 6):
            hub.store.put(photo(n, op=f"op{n}"))
            hub.ticked += PRUNE_EVERY  # a minute between each: every arrival looks for what is too old
        assert rows(scratch) == ["ph3", "ph4", "ph5"]
        assert files(folder) == sorted(file_of(f"ph{n}") for n in (3, 4, 5))
        assert hub.store.get("ph1") is None and hub.store.for_op("op2") is None and len(hub.store) == 3
        assert [p.photo_id for p in hub.store.recent()] == ["ph5", "ph4", "ph3"]
    finally:
        hub.close()


def test_a_photo_older_than_the_days_kept_goes_with_its_picture(scratch: Scratch, hub: Hub, folder: Path):
    hub.store.put(photo(1))
    hub.now += 20 * DAY
    hub.store.put(photo(2))
    hub.now += 10 * DAY - 60  # the first is a minute short of thirty days
    assert hub.store.prune() == 0 and rows(scratch) == ["ph1", "ph2"]
    hub.now += 120
    assert hub.store.prune() == 1
    assert rows(scratch) == ["ph2"] and files(folder) == [file_of("ph2")]
    hub.now += 30 * DAY
    assert hub.store.prune() == 1 and rows(scratch) == [] and files(folder) == []
    assert hub.store.prune() == 0  # and nothing is left to go


def test_no_hub_keeps_a_photo_longer_than_ninety_days_whatever_it_is_told(scratch: Scratch, folder: Path):
    hub = Hub(scratch, folder, days=3650)
    try:
        hub.store.put(photo(1))
        hub.now += 89 * DAY
        assert hub.store.prune() == 0
        hub.now += 2 * DAY
        assert hub.store.prune() == 1 and files(folder) == []
    finally:
        hub.close()


def test_what_is_too_old_is_looked_for_as_photos_arrive_once_a_minute_at_the_most(
    scratch: Scratch, hub: Hub, folder: Path
):
    hub.store.put(photo(1))  # (the first arrival looks, and finds nothing)
    hub.now += 31 * DAY
    hub.ticked += PRUNE_EVERY - 1
    hub.store.put(photo(2))
    assert rows(scratch) == ["ph1", "ph2"]  # within the minute: nobody looked
    hub.ticked += 1
    hub.store.put(photo(3))
    assert rows(scratch) == ["ph2", "ph3"] and files(folder) == sorted(file_of(f"ph{n}") for n in (2, 3))


def test_a_picture_that_is_gone_already_does_not_stop_the_rest_from_going(scratch: Scratch, hub: Hub, folder: Path):
    for n in (1, 2):
        hub.store.put(photo(n))
    (folder / file_of("ph1")).unlink()  # on the other hub's disk, or removed by hand
    hub.now += 31 * DAY
    assert hub.store.prune() == 2 and rows(scratch) == [] and files(folder) == []


def aged(path: Path, at: float) -> None:
    os.utime(path, (at, at))


def test_a_file_no_row_names_is_taken_away_once_it_has_had_its_time(scratch: Scratch, hub: Hub, folder: Path):
    """What a hub that lost its power between the picture and its row leaves, what the other hub pruned
    while this one was the standby, what a backup put back no longer knows: a picture, kept its thirty
    days like any other. And half a file beside a name, which is no picture and goes after an hour."""
    for n in (1, 2, 3):
        hub.store.put(photo(n))
    kept, orphan, recent = folder / file_of("ph1"), folder / file_of("ph2"), folder / file_of("ph3")
    scratch.run("DELETE FROM event_photo WHERE photo_id IN ('ph2', 'ph3')")
    cut_off = kept.parent / f".{kept.name}.x1y2z3.new"
    cut_off.write_bytes(b"\xff\xd8 half a pic")
    being_written = recent.parent / f".{recent.name}.a9b8c7.new"
    being_written.write_bytes(b"\xff\xd8 this mom")
    aged(kept, T0 - 31 * DAY)  # (its row is there: its age is the row's to say, and `prune`'s to act on)
    aged(orphan, T0 - 31 * DAY)
    aged(recent, T0 - 29 * DAY)
    aged(cut_off, T0 - 2 * 3600)
    aged(being_written, T0 - 60)
    stranger = folder / "README.txt"  # not in one of the store's 256 folders: not the store's
    stranger.write_text("left by the owner")
    aged(stranger, T0 - 400 * DAY)

    assert hub.store.sweep() == 2
    assert not orphan.exists() and not cut_off.exists()
    assert files(folder) == sorted(
        ["README.txt", file_of("ph1"), file_of("ph3"), f"{recent.parent.name}/{being_written.name}"]
    )
    got = hub.store.get("ph1")
    assert got is not None and got.jpeg == photo(1).jpeg  # a picture that has its row is never touched
    assert hub.store.sweep() == 0
    hub.now += 2 * DAY  # and the picture nobody names has had its thirty days too
    assert hub.store.sweep() == 2 and files(folder) == sorted(["README.txt", file_of("ph1")])


def test_a_backup_put_back_and_undone_finds_its_pictures(scratch: Scratch, hub: Hub, folder: Path):
    """`hubctl restore` to yesterday's backup, a day of work on it, `hubctl restore undo`: the photos taken
    since that backup had no rows for a day and the folder was gone through meanwhile. Their pictures are
    still files, so the rows that come back name pictures that are there."""
    hub.store.put(photo(1))
    hub.store.put(photo(2))
    aged(folder / file_of("ph1"), T0 - 3 * 3600)
    aged(folder / file_of("ph2"), T0 - 2 * 3600)
    since = scratch.run(
        "SELECT photo_id, device, op_id, event, staff_id, taken_at, kept_at, size, file FROM event_photo ORDER BY seq"
    )
    scratch.run("DELETE FROM event_photo")  # the backup is from before both
    hub.now += DAY
    hub.ticked += module.SWEEP_EVERY
    hub.store.put(photo(3))  # the day's work: the folder is gone through as it arrives
    assert files(folder) == sorted(file_of(f"ph{n}") for n in (1, 2, 3))
    for row in since:  # the undo: the database as it was
        scratch.run(
            "INSERT INTO event_photo (photo_id, device, op_id, event, staff_id, taken_at, kept_at, size, file) "
            "VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s)",
            row,
        )
    for n in (1, 2):
        got = hub.store.get(f"ph{n}")
        assert got is not None and got.jpeg == photo(n).jpeg


def test_the_folder_is_gone_through_once_a_day_as_photos_arrive(scratch: Scratch, hub: Hub, folder: Path):
    hub.store.put(photo(1))  # (the first arrival goes through it, and finds nothing)
    orphan = folder / file_of("nobody")
    orphan.parent.mkdir(mode=0o700, exist_ok=True)
    orphan.write_bytes(b"\xff\xd8")
    aged(orphan, T0 - 31 * DAY)
    hub.ticked += module.SWEEP_EVERY - 1
    hub.store.put(photo(2))
    assert orphan.exists()
    hub.ticked += 1
    hub.store.put(photo(3))
    assert not orphan.exists() and len(files(folder)) == 3


def test_a_picture_that_cannot_be_written_leaves_no_row_and_the_next_one_is_kept(
    scratch: Scratch, hub: Hub, folder: Path, monkeypatch
):
    """The disk is full for a moment: the photo is refused whole (no row that names a picture that is not
    there), and nothing is left beside the name."""

    def full(path: Path, data: bytes) -> None:
        raise OSError(28, "No space left on device")

    with monkeypatch.context() as patch:
        patch.setattr(module, "write_whole", full)
        with pytest.raises(OSError, match="No space"):
            hub.store.put(photo(1))
    assert rows(scratch) == [] and files(folder) == []
    hub.store.put(photo(1))
    assert rows(scratch) == ["ph1"] and files(folder) == [file_of("ph1")]


def test_a_hub_whose_folder_cannot_be_made_starts_says_so_and_keeps_no_photo(scratch: Scratch, tmp_path: Path, caplog):
    """A folder Docker made as root's, a disk that is not there: the hub starts all the same (nothing else of
    it needs the folder), says once what is wrong, and a photo is refused without a row."""
    in_the_way = tmp_path / "a-file"
    in_the_way.write_text("not a folder")
    caplog.set_level("WARNING", logger="pos.identity.photos")
    store = PgPhotoStore(scratch.url, in_the_way / "photos")
    try:
        said = [record.getMessage() for record in caplog.records if record.name == "pos.identity.photos"]
        assert len(said) == 1 and "cannot be written" in said[0] and "sudo hubctl update" in said[0]
        with pytest.raises(OSError):
            store.put(photo(1))
        assert rows(scratch) == [] and store.recent() == [] and store.get("ph1") is None
    finally:
        store.close()


# A standby --------------------------------------------------------------------------------------------------

DOORS = [
    "refuses writes",
    pytest.param(
        "a real standby",
        marks=pytest.mark.skipif(not STANDBY, reason="set POS_TEST_STANDBY_URL to a streaming standby"),
    ),
]


def the_standby_of(scratch: Scratch, door: str) -> str:
    if door == "a real standby":
        assert STANDBY is not None
        following = Scratch(scratch.name, STANDBY)
        assert has_followed(following)
        return following.url
    return scratch.read_only


@pytest.mark.parametrize("door", DOORS)
def test_a_standby_lists_the_photos_keeps_none_and_takes_none_away(
    scratch: Scratch, hub: Hub, folder: Path, tmp_path: Path, door: str
):
    for n in (1, 2):
        hub.store.put(photo(n, op=f"op{n}"))
    its_disk = tmp_path / "the-standbys-own-photos"
    standby = Hub(scratch, its_disk, url=the_standby_of(scratch, door))
    try:
        for _ in range(2):  # and the same the next time
            with pytest.raises(ReadOnlyError, match="standby"):
                standby.store.put(photo(3))
        assert files(its_disk) == []  # refused before anything was written
        assert [p.photo_id for p in standby.store.recent()] == ["ph2", "ph1"] and len(standby.store) == 2
        of_op = standby.store.for_op("op1")
        assert of_op is not None and of_op.photo_id == "ph1"
        assert standby.store.get("ph1") is None  # the picture is on the other hub's disk
        standby.now += 400 * DAY
        assert standby.store.prune() == 0  # its primary says what goes
    finally:
        standby.close()
    assert rows(scratch) == ["ph1", "ph2"] and len(files(folder)) == 2
    got = hub.store.get("ph1")
    assert got is not None and got.jpeg == photo(1).jpeg


def test_the_hub_that_takes_over_lists_every_photo_and_goes_on_keeping_them(
    scratch: Scratch, hub: Hub, folder: Path, tmp_path: Path
):
    """The other hub, on the same database after the first is gone: the rows are all there, the pictures
    the first hub took are on that hub's disk, and what this one takes from now on is on its own."""
    hub.store.put(photo(1, op="op1"))
    its_disk = tmp_path / "the-other-hubs-photos"
    other = Hub(scratch, its_disk)
    try:
        other.store.put(photo(2, op="op2"))
        assert [p.photo_id for p in other.store.recent()] == ["ph2", "ph1"]
        assert other.store.get("ph1") is None
        got = other.store.get("ph2")
        assert got is not None and got.jpeg == photo(2).jpeg
        # and the pictures of rows the other hub prunes are taken off this one's disk when it is in charge again
        other.now += 31 * DAY
        assert other.store.prune() == 2 and files(its_disk) == []
    finally:
        other.close()
    assert files(folder) == [file_of("ph1")]
    aged(folder / file_of("ph1"), T0 - DAY)
    assert hub.store.sweep() == 0  # (a picture is kept its days, with a row or without)
    hub.now += 31 * DAY
    assert hub.store.sweep() == 1 and files(folder) == []


def test_a_standby_of_a_hub_from_before_this_table_lists_nothing_and_says_it_is_the_standby(
    scratch: Scratch, tmp_path: Path
):
    scratch.run(BEFORE)
    shape = scratch.shape()
    store = PgPhotoStore(scratch.read_only, tmp_path / "photos")
    try:
        assert store.recent() == [] and store.get("ph1") is None and store.for_op("op1") is None
        assert len(store) == 0 and store.prune() == 0 and store.sweep() == 0
        for _ in range(2):
            with pytest.raises(ReadOnlyError, match="standby"):
                store.put(photo(1))
    finally:
        store.close()
    assert scratch.written() == [] and scratch.shape() == shape and files(tmp_path / "photos") == []


def test_the_same_hub_once_it_took_over_brings_the_table_and_keeps_the_photo(
    scratch: Scratch, tmp_path: Path, monkeypatch
):
    scratch.run(BEFORE)
    with the_build_before(monkeypatch):  # it started as a standby: nothing was applied then
        store = PgPhotoStore(scratch.url, tmp_path / "photos")
    try:
        assert scratch.written() == []
        store.put(photo(1))
        got = store.get("ph1")
        assert got is not None and got.jpeg == photo(1).jpeg
    finally:
        store.close()
    assert rows(scratch) == ["ph1"]


# The hub itself ---------------------------------------------------------------------------------------------


def sent(n: int, op: str | None = None) -> dict[str, object]:
    return {
        "photo_id": f"ph{n}",
        "device": "mac1",
        "event": "fire",
        "op_id": op,
        "staff_id": "s1",
        "jpeg_b64": base64.b64encode(photo(n).jpeg).decode(),
    }


def test_a_hub_with_a_database_and_a_folder_keeps_its_photos_past_a_restart(
    scratch: Scratch, folder: Path, monkeypatch
):
    monkeypatch.setenv("POS_PHOTOS_DIR", str(folder))
    monkeypatch.setenv("POS_DEMO", "1")  # the manager of the guide reads the photos below
    with a_hub_on(scratch, monkeypatch) as client:
        assert isinstance(client.app.state.photos, PgPhotoStore)
        assert client.post("/events/photos", json=sent(1, "op9")).json() == {
            "photo_id": "ph1",
            "bytes": len(photo(1).jpeg),
        }
        assert client.post("/events/photos", json=sent(1, "op9")).status_code == 202  # sent again: harmless
    with a_hub_on(scratch, monkeypatch) as client:  # the hub after `hubctl update`
        got = client.get("/events/photos/ph1", headers=office(client))
        assert got.headers["content-type"] == "image/jpeg" and got.content == photo(1).jpeg
        listed = client.get("/events/photos", headers=office(client)).json()["photos"]
        assert [(p["photo_id"], p["op_id"], p["bytes"]) for p in listed] == [("ph1", "op9", len(photo(1).jpeg))]
        assert client.get("/events/photos/nope", headers=office(client)).status_code == 404


def test_a_standby_hub_answers_a_photo_as_it_answers_an_order(scratch: Scratch, folder: Path, monkeypatch):
    """503 `read_only`: the screen moves to the hub in charge and sends the photo there."""
    with a_hub_on(scratch, monkeypatch) as client:
        standby = PgPhotoStore(scratch.read_only, folder)
        try:
            client.app.state.photos = standby
            refused = client.post("/events/photos", json=sent(1))
            assert (refused.status_code, refused.json()["detail"]) == (503, {"error": "read_only"})
        finally:
            standby.close()


def test_a_hub_whose_folder_cannot_be_written_says_so_to_the_screen_and_is_no_fault(
    scratch: Scratch, tmp_path: Path, monkeypatch
):
    in_the_way = tmp_path / "a-file"
    in_the_way.write_text("not a folder")
    monkeypatch.setenv("POS_PHOTOS_DIR", str(in_the_way / "photos"))
    with a_hub_on(scratch, monkeypatch) as client:
        refused = client.post("/events/photos", json=sent(1))
        assert (refused.status_code, refused.json()["detail"]) == (503, {"error": "photos_unavailable"})
        assert client.get("/health").status_code == 200  # and the hub is up


def test_where_the_photos_are_kept_is_said_by_the_hubs_settings(scratch: Scratch, folder: Path, monkeypatch):
    monkeypatch.delenv("DATABASE_URL", raising=False)
    monkeypatch.delenv("POS_PHOTOS_DIR", raising=False)
    assert type(default_photos()) is PhotoStore  # a test, a laptop
    monkeypatch.setenv("DATABASE_URL", scratch.url)
    assert type(default_photos()) is PhotoStore  # a database and nowhere to put pictures: in memory, as before
    monkeypatch.setenv("POS_PHOTOS_DIR", str(folder))
    store = default_photos()
    try:
        assert isinstance(store, PgPhotoStore) and store.folder == folder
        assert (store._keep, store._days) == (KEEP_ON_DISK, float(KEEP_DAYS))
    finally:
        store.close()
    for said, kept in (("7", 7.0), ("365", 90.0), ("0", 30.0), ("-3", 30.0), ("soon", 30.0), ("nan", 30.0)):
        monkeypatch.setenv("POS_PHOTOS_DAYS", said)
        monkeypatch.setenv("POS_PHOTOS_KEEP", "500" if said == "7" else said)
        store = default_photos()
        try:
            assert isinstance(store, PgPhotoStore)
            assert (store._days, store._keep) == (kept, 500 if said == "7" else 365 if said == "365" else KEEP_ON_DISK)
        finally:
            store.close()
