"""One clock and one way to write a day, wherever the hub writes for people (docs/one-look.md, "One clock, one
way to write a day"): on paper, in a text to a customer, in a sentence a screen shows. Until 2026-12-27 the bill
of a check said "6:42 PM" and the kitchen's ticket of the same check "18:42", a customer was told "around 18:40",
and one Saturday was "Sat 21 Nov" in the book's refusal and "Sat Nov 21" on the look slip."""

from __future__ import annotations

import re
from datetime import date, datetime
from pathlib import Path

import pytest

from pos import localtime
from pos.messaging import text_for
from pos.printing.day import _hour
from pos.sync.oplog import replay

from .conftest import make_op

SOURCE = Path(__file__).parents[1] / "src" / "pos"


@pytest.mark.parametrize(
    ("hour", "minute", "words"),
    [(0, 0, "12:00 AM"), (0, 5, "12:05 AM"), (9, 30, "9:30 AM"), (12, 0, "12:00 PM"), (18, 5, "6:05 PM")],
)
def test_a_time_is_written_as_people_say_it_here(hour, minute, words):
    at = datetime(2026, 11, 21, hour, minute, tzinfo=localtime.zone())
    assert localtime.clock_words(at) == words
    assert localtime.time_words(int(at.timestamp() * 1000)) == words


def test_a_day_is_its_weekday_the_month_and_its_number():
    assert localtime.day_words(date(2026, 11, 21)) == "Sat, Nov 21"
    assert localtime.day_words(datetime(2026, 12, 3, 18, 5)) == "Thu, Dec 3"
    assert [_hour(17), _hour(0), _hour(None)] == ["5 PM", "12 AM", "No time kept"]


def order(**fields):
    held = {"order_type": "takeout", "phone": "+16175551234", "customer_name": "Linda", "order_no": 7, **fields}
    return replay([make_op("create", **held)], "o1")


def test_a_customer_is_told_the_new_time_as_people_say_it():
    at = datetime(2026, 11, 21, 18, 5, tzinfo=localtime.zone())
    told = text_for("delayed", order(), location="China Sky", at=at)
    assert told is not None
    assert told.body == "Hi Linda, order #7 at China Sky will be ready at 6:05 PM. Sorry for the wait."
    # in Chinese a time is written to 24 hours, as texts from a restaurant there have it
    told = text_for("delayed", order(locale="zh"), location="China Sky", at=at)
    assert told is not None and told.body == "Linda您好，China Sky的订单 #7 将于18:05准备好，请见谅。"


NOT_FOR_PEOPLE = {
    "identity/screenctl.py": "the list in the hub's own terminal, in UTC and it says so",
    "messaging.py": "a text in Chinese",
    "migrations/__init__.py": "the hub's own terminal",
    "reservations.py": 'what a screen is told and sends back ("18:30")',
    "shipday/send.py": "what Shipday is sent",
}
"""The files that write a time to 24 hours, and for whom. The stamp at the foot of a paper is not counted: it is
there to find the paper by ("2026-11-16 18:42:07")."""


def test_no_other_file_writes_a_time_to_24_hours_or_a_day_before_its_month():
    stamp = re.compile(r"%Y-%m-%d[ T]%H:%M:%S")
    clocks, days = set(), []
    for path in sorted(SOURCE.rglob("*.py")):
        words, name = stamp.sub("", path.read_text()), path.relative_to(SOURCE).as_posix()
        if "%H:%M" in words:
            clocks.add(name)
        # "{day} {day:%b}" is "21 Nov"; "{at:%a %b} {at.day}" without a comma stands on paper alone, in capitals
        if re.search(r"\.day\} \{\w+:%b\}", words) or ("%a %b" in words and not name.startswith("printing/")):
            days.append(name)
    assert (clocks, days) == (set(NOT_FOR_PEOPLE), [])
