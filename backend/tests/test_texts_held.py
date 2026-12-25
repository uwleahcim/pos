"""Audit of 2026-11-29, 4.3: the texts, on a hub whose clock is set and in a conversation with many texts
of one second.

A conversation was read a page at a time by the moment of its texts alone: texts of the same moment that
fell on two pages were on neither (Twilio's times are whole seconds, so a customer's three quick texts
share one). And every wait went by the clock on the wall: with the clock set back, Twilio was not asked
for new texts, a text waiting for its next try did not go, and the hour's and the ten minutes' counts did
not run out, for as long as the clock was set back."""

from __future__ import annotations

import os

import httpx
import pytest

from pos.messaging import Message
from pos.texts import HEARD_A_MINUTE, QUICK_SECONDS, RECEIVED, Listener, Text, Texts, TextStore
from pos.texts_pg import PgTextStore
from pos.twilio import MOST_AN_HOUR, NUMBERS_FOR, TwilioConfig, TwilioMessenger

from .test_text_inbox import SERVICE
from .test_text_inbox import FakeTwilio as ListedTwilio
from .test_texts import ACCOUNT, FROM, PAT, TOKEN, WORDS, FakeTwilio

DSN = os.environ.get("POS_TEST_DATABASE_URL")
T = 1_800_000_000_000
HOUR = 3600.0


def stores() -> list:
    return [
        pytest.param(False, id="memory"),
        pytest.param(True, id="postgresql", marks=pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL")),
    ]


@pytest.fixture
def store(request):
    if not request.param:
        yield TextStore()
        return
    import psycopg

    with psycopg.connect(DSN) as conn:
        conn.execute("DROP TABLE IF EXISTS text_message, text_thread, text_picture, schema_migrations CASCADE")
    made = PgTextStore(DSN)
    try:
        yield made
    finally:
        made.close()


def conversation(store: TextStore, *seconds: int) -> Texts:
    """A conversation whose texts came at these seconds, in this order."""
    for n, second in enumerate(seconds):
        assert store.add(Text(f"t{n}", PAT, True, f"text {n}", T + second * 1000, RECEIVED, sid=f"SM{n:032d}"))
    return Texts(store, now=lambda: T / 1000 + 60)


def ids(page: dict) -> list[str]:
    return [text["id"] for text in page["texts"]]


# --- a conversation, a page at a time ---------------------------------------------------------------------------


@pytest.mark.parametrize("store", stores(), indirect=True)
def test_texts_of_one_second_are_not_lost_between_two_pages(store):
    texts = conversation(store, 0, 1, 1, 1, 2)
    newest = texts.thread(PAT, limit=2)
    older = texts.thread(PAT, before_ms=newest["texts"][0]["at_ms"], limit=2)  # as a screen asks for the next page
    assert ids(older) + ids(newest) == ["t0", "t1", "t2", "t3", "t4"]
    assert (newest["more"], older["more"]) == (True, False)


@pytest.mark.parametrize("store", stores(), indirect=True)
def test_a_page_is_as_long_as_asked_for_where_no_second_is_cut_in_two(store):
    texts = conversation(store, 0, 1, 2, 3, 4)
    newest = texts.thread(PAT, limit=2)
    assert ids(newest) == ["t3", "t4"] and newest["more"] is True
    assert ids(texts.thread(PAT, before_ms=newest["texts"][0]["at_ms"], limit=2)) == ["t1", "t2"]


@pytest.mark.parametrize("store", stores(), indirect=True)
def test_the_store_gives_the_texts_before_one_text_by_its_moment_and_the_order_they_were_written_in(store):
    conversation(store, 0, 1, 1, 1, 2)
    third = store.get("t3")
    before = store.texts(PAT, before_ms=third.at_ms, before_seq=third.seq, limit=2)
    assert [text.text_id for text in before] == ["t1", "t2"]
    assert [text.text_id for text in store.texts(PAT, before_ms=third.at_ms, limit=2)] == ["t0"]


# --- a clock that is set ----------------------------------------------------------------------------------------


class Clocks:
    """The clock on the wall and the one that only counts, each moved by hand."""

    def __init__(self) -> None:
        self.wall, self.ticks = T / 1000, 500.0

    def pass_(self, seconds: float, *, wall: float | None = None) -> None:
        self.ticks += seconds
        self.wall += seconds if wall is None else wall


class Source:
    """A Twilio that knows no text, and counts what it was asked."""

    def __init__(self) -> None:
        self.rounds = 0
        self.ones = 0

    def heard(self, since_ms: int) -> list[dict]:
        self.rounds += 1
        return []

    def one(self, sid: str) -> None:
        self.ones += 1

    def pictures_of(self, sid: str) -> None:
        return None


def listening() -> tuple[Listener, Source, Clocks]:
    clocks, source = Clocks(), Source()
    texts = Texts(TextStore(), now=lambda: clocks.wall)
    return Listener(texts, lambda: source, now=lambda: clocks.wall, ticks=lambda: clocks.ticks), source, clocks


def test_with_the_clock_set_back_twilio_is_still_asked_for_the_texts_that_came():
    listener, source, clocks = listening()
    assert listener.turn() is True and source.rounds == 1
    clocks.pass_(QUICK_SECONDS - 1)
    assert listener.turn() is False, "not due yet"
    clocks.pass_(1, wall=-HOUR)  # the hub is told the right time, an hour earlier
    assert listener.turn() is True and source.rounds == 2, "five seconds are five seconds"


def test_with_the_clock_set_back_the_minute_twilio_s_calls_are_counted_in_still_ends():
    listener, source, clocks = listening()
    for _ in range(HEARD_A_MINUTE + 5):
        listener.hear("SM" + "0" * 32)
    assert source.ones == HEARD_A_MINUTE, "past that many in a minute, the next asking has them"
    clocks.pass_(61, wall=-HOUR)
    listener.hear("SM" + "0" * 32)
    assert source.ones == HEARD_A_MINUTE + 1


class Line:
    """A Twilio messenger and its two clocks: nothing runs until `turn` is called."""

    def __init__(self, twilio: FakeTwilio | None = None) -> None:
        self.twilio = twilio if twilio is not None else FakeTwilio()
        self.clocks = Clocks()
        self.messenger = TwilioMessenger(
            TwilioConfig(ACCOUNT, TOKEN, FROM),
            transport=self.twilio.transport,
            now=lambda: self.clocks.wall,
            ticks=lambda: self.clocks.ticks,
            background=False,
            sleep=lambda seconds: None,
        )

    def send(self, body: str = WORDS) -> None:
        self.messenger.send(Message("+1 781 555 0142", body, "en", "o12", "ready"))

    def turn(self, seconds: float = 0.0, *, wall: float | None = None) -> int:
        self.clocks.pass_(seconds, wall=wall)
        return self.messenger.run_due()


def test_with_the_clock_set_back_a_text_that_waits_for_its_next_try_goes_when_its_wait_is_over():
    line = Line(FakeTwilio((503, None), "ok"))
    line.send()
    line.turn()
    assert len(line.twilio.posts) == 1  # Twilio had a fault of its own: tried again in a few seconds
    line.turn(30, wall=-HOUR)
    assert len(line.twilio.posts) == 2, "not an hour and a few seconds later"


def test_with_the_clock_set_back_the_same_words_may_go_again_after_their_ten_minutes():
    line = Line()
    line.send()
    line.turn()
    line.turn(601, wall=-HOUR)
    line.send()
    line.turn()
    assert len(line.twilio.posts) == 2


def test_with_the_clock_set_ahead_the_hour_s_most_is_still_an_hour_s():
    line = Line()
    for n in range(MOST_AN_HOUR):
        line.send(f"Hi Pat, order #{n} is ready for pickup at China Sky.")
    line.turn()
    line.clocks.pass_(60, wall=2 * HOUR)  # a minute later, and the clock on the wall two hours on
    line.send("Hi Pat, one more order is ready for pickup at China Sky.")
    line.turn()
    assert len(line.twilio.posts) == MOST_AN_HOUR, "the hour is not over: this one is held back"


def test_with_the_clock_set_back_the_service_s_numbers_are_asked_for_again_when_their_time_is_over():
    twilio, clocks, asked = ListedTwilio(), Clocks(), []
    twilio.service_numbers = ["+17815550123"]

    def counted(request):
        asked.append(request.url.host)
        return twilio(request)

    messenger = TwilioMessenger(
        TwilioConfig(ACCOUNT, TOKEN, SERVICE),
        transport=httpx.MockTransport(counted),
        now=lambda: clocks.wall,
        ticks=lambda: clocks.ticks,
        background=False,
    )
    messenger.heard(T)
    messenger.heard(T)
    assert asked.count("messaging.twilio.com") == 1  # known for a while
    clocks.pass_(NUMBERS_FOR + 1, wall=-HOUR)
    messenger.heard(T)
    assert asked.count("messaging.twilio.com") == 2, "ten minutes are ten minutes"
