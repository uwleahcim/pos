"""Wrong PINs lock more than the device that says its name (docs/staff.md, "Wrong PINs").

A device's name is whatever the caller sends, so a lock by that name alone is no lock: a new name every four
tries walks through all ten thousand PINs. The hub counts the misses of the address the call came from and of
everybody together as well, each lock twice as long as the one before, and counts a try as it starts."""

from __future__ import annotations

import threading
from concurrent.futures import ThreadPoolExecutor, wait

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.identity.lockout import ADDRESS, DEVICE, EVERYONE, FORGET_SECONDS, Misses
from pos.identity.staff import LOCK_AFTER, LOCK_SECONDS, Directory, Locked, Staff
from pos.menu.fixtures.example import build_example
from pos.menu.service import MenuService
from pos.printing.service import PrintService
from pos.settings import SettingStore
from pos.sync.oplog import OpStore
from pos.timeclock import clean_time_clock

HERE, THERE = "10.0.0.5", "10.0.0.6"
"""Two screens of the restaurant, by the address the hub sees."""


def staff(clock) -> Directory:
    people = [Staff.with_pin("s1", "Amy", "server", "1111"), Staff.with_pin("s3", "Mike", "manager", "9999")]
    return Directory(people, clock=clock)


def miss(d: Directory, tries: int, *, address: str = HERE, name: str = "dev") -> None:
    """So many wrong PINs from one address, under a new device name every four: no name ever reaches five."""
    for i in range(tries):
        assert d.by_pin("0000", device=f"{name}-{i // 4}", address=address) is None


def locked_for(d: Directory, *, address: str = HERE, device: str = "never-seen") -> float:
    """How long a right PIN from there is still refused."""
    with pytest.raises(Locked) as locked:
        d.by_pin("1111", device=device, address=address)
    return locked.value.seconds_left


# --- the address -------------------------------------------------------------------------------------------


def test_the_numbers():
    # a device's own lock is what it was; an address holds four screens' worth, everybody twice that
    assert (DEVICE.tries, DEVICE.window, DEVICE.lock, DEVICE.longest) == (LOCK_AFTER, LOCK_SECONDS, 60.0, 60.0)
    assert (ADDRESS.tries, ADDRESS.window, ADDRESS.lock, ADDRESS.longest) == (20, 600.0, 60.0, 900.0)
    assert (EVERYONE.tries, EVERYONE.window, EVERYONE.lock, EVERYONE.longest) == (40, 600.0, 30.0, 600.0)


def test_a_new_device_name_every_four_tries_does_not_get_round_the_lock():
    now = [0.0]
    d = staff(lambda: now[0])
    miss(d, ADDRESS.tries)
    assert locked_for(d) == ADDRESS.lock  # a right PIN under a name the hub never heard
    # another screen of the restaurant signs in as before
    assert d.by_pin("1111", device="t2", address=THERE).name == "Amy"
    now[0] += ADDRESS.lock + 1
    assert d.by_pin("1111", device="never-seen", address=HERE).name == "Amy"


def test_a_right_pin_between_the_wrong_ones_starts_the_device_again_and_not_the_address():
    d = staff(lambda: 0.0)
    for tries in range(1, ADDRESS.tries + 1):
        assert d.by_pin("0000", device="t1", address=HERE) is None
        if tries % 4 == 0 and tries < ADDRESS.tries:
            # their own PIN: the device counts from nothing again, as it always did
            assert d.by_pin("1111", device="t1", address=HERE).name == "Amy"
    assert locked_for(d, device="t1") == ADDRESS.lock


def test_each_lock_on_an_address_is_twice_as_long_up_to_a_quarter_of_an_hour():
    now = [0.0]
    d = staff(lambda: now[0])
    lengths = []
    for _ in range(6):
        miss(d, ADDRESS.tries)
        lengths.append(locked_for(d))
        now[0] += lengths[-1] + 1
    assert lengths == [60.0, 120.0, 240.0, 480.0, 900.0, 900.0]


def test_a_quiet_hour_and_the_next_lock_is_the_short_one_again():
    now = [0.0]
    d = staff(lambda: now[0])
    for _ in range(2):
        miss(d, ADDRESS.tries)
        now[0] += locked_for(d) + 1
    now[0] += FORGET_SECONDS
    miss(d, ADDRESS.tries)
    assert locked_for(d) == ADDRESS.lock


def test_a_try_while_locked_is_not_counted_and_does_not_make_the_lock_longer():
    now = [0.0]
    d = staff(lambda: now[0])
    miss(d, ADDRESS.tries)
    for _ in range(50):  # the screen asking again and again
        now[0] += 1
        with pytest.raises(Locked):
            d.by_pin("0000", device="t1", address=HERE)
    assert locked_for(d) == ADDRESS.lock - 50
    now[0] += 11
    assert d.by_pin("1111", device="t1", address=HERE).name == "Amy"


def test_a_wrong_pin_now_and_then_all_evening_locks_nothing():
    now = [0.0]
    d = staff(lambda: now[0])
    for _ in range(4 * ADDRESS.tries):  # one a minute, for more than an hour
        assert d.by_pin("0000", device="t1", address=HERE) is None
        now[0] += 60
    assert d.by_pin("1111", device="t1", address=HERE).name == "Amy"


def test_a_pad_hammered_for_days_is_locked_as_long_as_ever_and_nothing_breaks():
    """Each lock is twice the one before, in the sum too: after a thousand locks in a row the doubling is a
    number no clock can hold, and the try that came next used to blow up half counted, which left every pad
    of the location "busy" for good a little later."""
    now = [1_000.0]
    misses = Misses(lambda: now[0])
    waits: list[float] = []
    wrong = 0
    while wrong < 6_000:  # a pad locks at every fifth: well over a thousand locks in a row
        try:
            with misses.trying("t1", HERE) as attempt:
                attempt.missed()
            wrong += 1
        except Locked as locked:
            waits.append(locked.seconds_left)
            now[0] += locked.seconds_left
    assert max(waits) == ADDRESS.longest and min(waits) > 0
    # a screen elsewhere waits no longer than the longest lock, and a quiet hour later it is all forgotten
    now[0] += EVERYONE.longest
    with misses.trying("t2", THERE) as attempt:
        attempt.right()
    now[0] += 2 * FORGET_SECONDS
    with misses.trying("t3", THERE) as attempt:
        attempt.right()
    assert sorted(misses.keys()) == sorted(["device:t3", f"address:{THERE}", "everybody"])


def test_five_misses_still_lock_the_device_for_a_minute_and_no_longer():
    now = [0.0]
    d = staff(lambda: now[0])
    for _ in range(LOCK_AFTER):
        assert d.by_pin("0000", device="t1", address=HERE) is None
    assert locked_for(d, device="t1") == LOCK_SECONDS
    # the screen next to it, from the same address (a hub that sees one address for all of them)
    assert d.by_pin("1111", device="t2", address=HERE).name == "Amy"
    now[0] += LOCK_SECONDS + 1
    assert d.by_pin("1111", device="t1", address=HERE).name == "Amy"


# --- everybody ---------------------------------------------------------------------------------------------


def everywhere(d: Directory, tries: int, *, start: int = 0) -> None:
    """So many wrong PINs, each from an address and a device of its own."""
    for i in range(start, start + tries):
        assert d.by_pin("0000", device=f"d{i}", address=f"10.1.{i // 200}.{i % 200 + 1}") is None


def test_wrong_pins_from_many_addresses_lock_every_pin_pad():
    now = [0.0]
    d = staff(lambda: now[0])
    everywhere(d, EVERYONE.tries)
    assert locked_for(d, address="10.9.9.9") == EVERYONE.lock  # a screen that never missed
    now[0] += EVERYONE.lock + 1
    assert d.by_pin("1111", device="t1", address="10.9.9.9").name == "Amy"
    # and the next one is for twice as long
    everywhere(d, EVERYONE.tries, start=1000)
    assert locked_for(d, address="10.9.9.9") == 2 * EVERYONE.lock


def test_a_call_with_no_address_counts_with_everybody():
    d = staff(lambda: 0.0)
    for i in range(EVERYONE.tries):
        assert d.by_pin("0000", device=f"d{i}") is None
    with pytest.raises(Locked):
        d.by_pin("1111", device="t1")


# --- what the hub keeps ------------------------------------------------------------------------------------


def test_names_and_addresses_that_went_quiet_are_forgotten():
    now = [0.0]
    kept = Misses(lambda: now[0])
    for i in range(5000):  # a new name from a new address every twenty seconds, for more than a day
        with kept.trying(f"name-{i}", f"10.{i // 250}.{i % 250}.7") as attempt:
            attempt.missed()
        now[0] += 20
    assert len(kept) < 100


def test_a_name_of_any_length_is_kept_as_a_short_one():
    now = [0.0]
    kept = Misses(lambda: now[0])
    long = "x" * 1_000_000
    for _ in range(DEVICE.tries):
        with kept.trying(long, HERE) as attempt:
            attempt.missed()
    assert all(len(key) < 100 for key in kept.keys())
    with pytest.raises(Locked):  # and it is still that device
        kept.trying(long, THERE).__enter__()
    with kept.trying(long[:-1], THERE) as attempt:  # and not its neighbour
        attempt.missed()


def test_tries_sent_at_the_same_moment_are_counted_as_they_start(monkeypatch):
    d = staff(lambda: 0.0)
    go = threading.Event()
    inside: set[int] = set()
    real = Staff.pin_matches

    def slow(self: Staff, pin: str) -> bool:
        inside.add(threading.get_ident())
        go.wait(10)
        return real(self, pin)

    monkeypatch.setattr(Staff, "pin_matches", slow)

    def one(_: int) -> str:
        try:
            return "wrong" if d.by_pin("0000", device="t1", address=HERE) is None else "right"
        except Locked:
            return "locked"

    sent = 30
    with ThreadPoolExecutor(sent) as pool:
        tries = [pool.submit(one, i) for i in range(sent)]
        wait(tries, timeout=2)  # those the hub refuses answer at once; the others are still being checked
        go.set()
    answers = [t.result() for t in tries]
    assert (answers.count("wrong"), answers.count("locked")) == (LOCK_AFTER, sent - LOCK_AFTER)
    assert len(inside) == LOCK_AFTER  # no PIN was weighed for the others


def test_a_try_that_blows_up_is_not_left_standing(monkeypatch):
    d = staff(lambda: 0.0)

    def broken(self: Staff, pin: str) -> bool:
        raise RuntimeError("the hash failed")

    with monkeypatch.context() as patched:
        patched.setattr(Staff, "pin_matches", broken)
        for _ in range(3 * LOCK_AFTER):
            with pytest.raises(RuntimeError):
                d.by_pin("1111", device="t1", address=HERE)
    assert d.by_pin("1111", device="t1", address=HERE).name == "Amy"


# --- through the API: every door that takes a PIN ----------------------------------------------------------


def hub() -> TestClient:
    settings = SettingStore()
    settings.put("time_clock", clean_time_clock({"enabled": True, "breaks_paid": False}))
    return create_app(
        OpStore(),
        staff=staff(lambda: 0.0),
        menu=MenuService(build_example()),
        printing=PrintService([]),
        settings=settings,
    )


def at(app, address: str) -> TestClient:
    """A caller as the hub sees one from that address."""
    return TestClient(app, client=(address, 50_000))


DOORS = {
    "signin": ("/signin", {}),
    "approvals": ("/approvals", {"purpose": "void", "order_id": "o1"}),
    "back office": ("/admin/session", {}),
    "time clock": ("/timeclock/punch", {"action": "in"}),
}
"""Every call that weighs a PIN, with what else it wants. Points by hand: tests/orders/test_points_by_hand.py."""


def knock(c: TestClient, door: str, pin: str, device: str):
    path, more = DOORS[door]
    return c.post(path, json={"device": device, "pin": pin, **more})


@pytest.mark.parametrize("door", DOORS)
def test_wrong_pins_at_any_door_lock_the_address_they_came_from(door):
    app = hub()
    here = at(app, HERE)
    for i in range(ADDRESS.tries):
        wrong = knock(here, door, "0000", f"dev-{i // 4}")
        assert (wrong.status_code, wrong.json()["detail"]["error"]) == (401, "unknown_credential"), wrong.text
    # a manager's own PIN, under a name the hub never heard
    locked = knock(here, door, "9999", "never-seen")
    assert (locked.status_code, locked.json()["detail"]) == (423, {"error": "locked", "seconds": 60}), locked.text
    # at every other door too
    for other in DOORS:
        assert knock(here, other, "9999", "never-seen").status_code == 423, other
    # and from another address all of them open
    for other in DOORS:
        assert knock(at(app, THERE), other, "9999", "never-seen").status_code == 200, other


def test_wrong_pins_from_all_over_lock_sign_in_everywhere():
    app = hub()
    for i in range(EVERYONE.tries):
        wrong = at(app, f"10.1.0.{i + 1}").post("/signin", json={"device": f"d{i}", "pin": "0000"})
        assert wrong.status_code == 401, wrong.text
    locked = at(app, "10.9.9.9").post("/signin", json={"device": "t1", "pin": "1111"})
    assert (locked.status_code, locked.json()["detail"]) == (423, {"error": "locked", "seconds": 30}), locked.text
    # a tag is no PIN: wrong tags have counts of their own, and the PIN pads' lock is not theirs
    assert at(app, "10.9.9.9").post("/signin", json={"device": "t1", "tag_uid": "nope"}).status_code == 401


# --- a tag's number is counted like a PIN, by itself -------------------------------------------------------

TAG = "04A2B3C4D5E6F7"
"""Amy's badge. A tag's number is no secret (any phone held to the badge reads it, and the next badge of the
box has the next number), and the call that takes one is open to whoever can reach the hub."""


def test_wrong_tags_lock_tags_where_they_came_from_and_leave_the_pin_pads_alone():
    app = hub()
    app.state.tags.assign("s1", TAG)
    here = at(app, HERE)
    for i in range(ADDRESS.tries):  # the numbers next to hers, under a new device name every four
        wrong = here.post("/signin", json={"device": f"dev-{i // 4}", "tag_uid": f"04A2B3C4D5E6{i:02X}"})
        assert (wrong.status_code, wrong.json()["detail"]["error"]) == (401, "unknown_credential"), wrong.text
    locked = here.post("/signin", json={"device": "never-seen", "tag_uid": TAG})
    assert (locked.status_code, locked.json()["detail"]) == (423, {"error": "locked", "seconds": 60}), locked.text
    # at the time clock too
    punch = {"device": "never-seen", "tag_uid": TAG, "action": "in"}
    assert here.post("/timeclock/punch", json=punch).status_code == 423
    # her PIN still signs her in there: wrong tags are not wrong PINs
    assert here.post("/signin", json={"device": "never-seen", "pin": "1111"}).json()["name"] == "Amy"
    # and from another address her tag does
    assert at(app, THERE).post("/signin", json={"device": "t9", "tag_uid": TAG}).json()["name"] == "Amy"
    assert at(app, THERE).post("/timeclock/punch", json={**punch, "device": "t9"}).status_code == 200


def test_wrong_pins_do_not_lock_the_tags_and_five_wrong_tags_lock_one_reader_for_a_minute():
    app = hub()
    app.state.tags.assign("s1", TAG)
    here = at(app, HERE)
    for i in range(ADDRESS.tries):
        assert here.post("/signin", json={"device": f"dev-{i // 4}", "pin": "0000"}).status_code == 401
    assert here.post("/signin", json={"device": "t1", "pin": "1111"}).status_code == 423
    assert here.post("/signin", json={"device": "t1", "tag_uid": TAG}).json()["method"] == "tag"
    # a badge nobody enrolled, held to one reader again and again
    there = at(app, THERE)
    for _ in range(DEVICE.tries):
        assert there.post("/signin", json={"device": "t2", "tag_uid": "0499999999AAAA"}).status_code == 401
    assert there.post("/signin", json={"device": "t2", "tag_uid": TAG}).status_code == 423
    assert there.post("/signin", json={"device": "t3", "tag_uid": TAG}).status_code == 200, "the reader beside it"
    # what is no tag's number at all is a wrong one
    for _ in range(DEVICE.tries):
        assert there.post("/signin", json={"device": "t4", "tag_uid": "!!"}).status_code == 401
    assert there.post("/signin", json={"device": "t4", "tag_uid": TAG}).status_code == 423
