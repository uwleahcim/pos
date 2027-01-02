"""An asking of GloriaFood that was cut short (pos.online.service, `Mark`; pos.api.online).

GloriaFood hands an accepted order over once, when it is asked. A hub that is stopped, or loses its power,
after GloriaFood answered and before the answer was written down has lost what was in it, and nothing on
the POS can get it back. So the hub writes down that it is asking before it asks, and takes that away once
what GloriaFood answered is written down; a hub that starts and still finds it tells a person: the list to
look at, a manager's alert, and a slip where the to-go orders print."""

from __future__ import annotations

import logging
from collections.abc import Callable
from typing import Any

import httpx
import psycopg
import pytest

from pos.online.accounts import MAIN, Account
from pos.online.gloriafood import FetchFailed, GloriaFood
from pos.online.inbox import Inbox
from pos.settings import SettingStore
from pos.sync.pgstore import ReadOnlyError

from .hub import MINUTE, NOW, FakeFood, Hub
from .test_look import topics
from .test_service import NONE, TODAY, Full, lunch, on_the_pos

HOUR = 60 * MINUTE
ASKING = "online_asking"
NOT_ASKING = {"since_ms": None}
SAID = (
    "the hub stopped while it was asking GloriaFood at 6:01 PM: an order accepted just before may be only in "
    "GloriaFood's app"
)


class PowerCut(BaseException):
    """The hub's process ends where it stands."""


class Cut(FakeFood):
    """A GloriaFood whose answer never reaches the hub. It hands over what it has, and before the hub has
    read the answer the hub is stopped (`how` is "stopped": an update, which closes the connection the
    answer was coming on) or loses its power ("power")."""

    def __init__(self, how: str) -> None:
        super().__init__()
        self.how = how
        self.hub: Hub | None = None

    def pop(self) -> list[dict[str, Any]]:
        super().pop()  # handed over: GloriaFood will not give these again
        if self.how == "power":
            raise PowerCut
        assert self.hub is not None
        self.hub.online.close()
        # what `GloriaFood.pop` says of an answer that comes on a connection that was closed under it
        raise FetchFailed("GloriaFood could not be reached (ReadError)")


class Watching(FakeFood):
    """A GloriaFood that notes what the hub has written down of its asking while it is being asked."""

    def __init__(self, settings: SettingStore) -> None:
        super().__init__()
        self.settings = settings
        self.seen: list[dict[str, Any]] = []

    def pop(self) -> list[dict[str, Any]]:
        self.seen.append(self.settings.get(ASKING))
        return super().pop()


class Away(SettingStore):
    """The location's settings in a database that is `away` (the error it raises, or None for one that is
    there): what the hub writes down of its asking cannot be written then, and from a database that is
    gone it cannot be read either (a standby can be read)."""

    def __init__(self, away: Exception | None) -> None:
        super().__init__()
        self.away = away

    def get(self, key: str) -> dict[str, Any]:
        if key == ASKING and isinstance(self.away, psycopg.Error):
            raise self.away
        return super().get(key)

    def put(self, key: str, data: Any) -> dict[str, Any]:
        if key == ASKING and self.away is not None:
            raise self.away
        return super().put(key, data)


def cut_short(how: str, settings: SettingStore | None = None) -> Hub:
    """A hub that asked GloriaFood, which handed order 301 over, and was stopped or lost its power before it
    read the answer. Nothing of the order is on it: what it wrote down is left for the hub that starts next."""
    food = Cut(how)
    hub = Hub(source=food, settings=settings)
    food.hub = hub
    food.queue.append(lunch())
    if how == "power":
        with pytest.raises(PowerCut):
            hub.online.round()
    else:
        hub.online.round()
    assert food.queue == [] and hub.inbox.since(0) == [] and not on_the_pos(hub, 301)
    return hub


def started_after(before: Hub, **more: Any) -> Hub:
    """The hub that starts after that one, on the same database."""
    return Hub(inbox=before.inbox, settings=before.settings, **more)


@pytest.mark.parametrize("how", ["stopped", "power"])
def test_a_hub_that_was_cut_off_while_gloriafood_answered_says_so_when_it_starts_again(how, caplog):
    hub = started_after(cut_short(how))
    hub.clock = NOW + 3 * MINUTE
    told = topics(hub)
    with caplog.at_level(logging.WARNING, logger="pos.online"):
        assert hub.accept() == NONE  # its first minute: GloriaFood has nothing more to give
    status = hub.status()
    (look,) = status["look"]
    assert (look["id"], look["kind"], look["state"]) == (f"cut-{NOW}", "unreadable", "failed")
    assert (look["said"], look["new"], look["at_ms"]) == (SAID, True, hub.clock)
    assert status["news"] == 1 and told.count("online") == 1  # a manager's screen is alerted
    assert status["today"] == {**TODAY, "unread": 1}  # it is no order, and it is counted as what it is
    (slip,) = hub.slips()
    assert "ONLINE ORDERS: LOOK" in slip
    assert "The hub stopped while it was asking GloriaFood at 6:01 PM." in slip
    assert "An order accepted just before may be only in GloriaFood's app." in slip
    assert "Look at GloriaFood's own app and ring in by hand what is missing." in slip
    assert SAID in caplog.text
    # it is said once: not the minute after, and not by the hub that starts after this one
    hub.clock += MINUTE
    assert hub.accept() == NONE and hub.settings.get(ASKING) == NOT_ASKING
    again = started_after(hub)
    again.clock = hub.clock + MINUTE
    assert again.accept() == NONE
    assert [look["id"] for look in again.status()["look"]] == [f"cut-{NOW}"]
    assert (len(hub.slips()), again.slips(), told.count("online")) == (1, [], 1)


def test_an_asking_that_was_answered_leaves_nothing_to_say():
    settings = SettingStore()
    food = Watching(settings)
    hub = Hub(source=food, settings=settings)
    assert hub.accept(lunch())["placed"] == 1
    # written down for as long as GloriaFood is asked, and taken away once its answer is written down
    assert (food.seen, settings.get(ASKING)) == ([{"since_ms": NOW}], NOT_ASKING)
    hub.clock += MINUTE
    assert hub.accept() == NONE and settings.get(ASKING) == NOT_ASKING  # no order is an answer too
    hub.clock += MINUTE
    food.fail = FetchFailed("GloriaFood did not answer in time")
    food.queue.append(lunch(302))
    assert hub.accept() == NONE and settings.get(ASKING) == NOT_ASKING  # GloriaFood keeps what it did not give
    assert food.seen[1:] == [{"since_ms": NOW + MINUTE}, {"since_ms": NOW + 2 * MINUTE}]
    after = started_after(hub)
    after.clock = hub.clock + MINUTE
    after.accept()
    assert (after.status()["look"], after.status()["news"], after.slips()) == ([], 0, [])


def test_what_gloriafood_gave_and_the_hub_could_not_write_down_is_not_taken_as_written():
    hub = Hub(inbox=Full())
    assert hub.accept(lunch()) == {**NONE, "came": 1}  # held in memory: the database would not take it
    assert hub.settings.get(ASKING) == {"since_ms": NOW}  # so the hub is not done with that asking
    hub.clock += MINUTE
    assert hub.accept() == {**NONE, "placed": 1}  # written down the next minute, and now it is
    assert hub.settings.get(ASKING) == NOT_ASKING
    # a hub that loses its power with the order still only in its memory: the next one says so
    lost = Hub(inbox=Full())
    assert lost.accept(lunch(302)) == {**NONE, "came": 1}
    after = started_after(lost)
    after.clock = NOW + MINUTE
    after.accept()
    assert [(look["id"], look["said"]) for look in after.status()["look"]] == [(f"cut-{NOW}", SAID)]
    assert len(after.slips()) == 1


@pytest.mark.parametrize(
    "away", [ReadOnlyError("this database is a standby"), psycopg.OperationalError("the database went away")]
)
def test_a_hub_that_cannot_write_down_that_it_is_asking_does_not_ask(away):
    settings = Away(away)
    hub = Hub(settings=settings)
    assert hub.accept(lunch()) == {**NONE, "asked": False}
    assert hub.food.asked == 0 and len(hub.food.queue) == 1  # GloriaFood still has it, for when the hub can
    settings.away = None
    hub.clock += MINUTE
    assert hub.accept() == {**NONE, "came": 1, "placed": 1}


def test_a_hub_that_cannot_read_what_the_hub_before_it_left_asks_nobody_until_it_can():
    settings = Away(None)
    hub = started_after(cut_short("power", settings))
    settings.away = psycopg.OperationalError("the database went away")
    hub.clock = NOW + MINUTE
    # asking now would write this hub's own word over the one that was left
    assert hub.accept(lunch(302)) == {**NONE, "asked": False} and hub.food.asked == 0
    assert (hub.status()["look"], hub.slips()) == ([], [])
    settings.away = None
    hub.clock += MINUTE
    assert hub.accept() == {**NONE, "came": 1, "placed": 1}
    assert [look["id"] for look in hub.status()["look"]] == [f"cut-{NOW}"] and len(hub.slips()) == 1


def test_a_hub_that_no_longer_asks_still_says_that_the_one_before_it_was_cut_off():
    # the key for asking was taken off the hub in between: only what GloriaFood sends by itself is taken
    hub = started_after(cut_short("power"), key=False, push=True)
    hub.clock = NOW + MINUTE
    hub.online.round()
    assert [look["id"] for look in hub.status()["look"]] == [f"cut-{NOW}"] and len(hub.slips()) == 1
    assert hub.settings.get(ASKING) == NOT_ASKING
    # and a hub that never asks writes nothing down
    alone = Hub(key=False, push=True)
    alone.online.round()
    assert alone.settings.get(ASKING) == NOT_ASKING and alone.status()["look"] == []


class Promoted(Inbox):
    """The inbox of the location's other hub: a standby that cannot write, until it takes over."""

    took_over = False

    def writable(self) -> bool:
        return self.took_over


def test_the_location_s_other_hub_says_it_when_it_takes_over():
    before = cut_short("power")
    inbox = Promoted()
    hub = Hub(inbox=inbox, settings=before.settings)  # the standby: it has run all along, and asks nobody
    hub.clock = NOW + MINUTE
    assert hub.accept() == {**NONE, "asked": False}
    assert (hub.status()["look"], hub.slips(), hub.settings.get(ASKING)) == ([], [], {"since_ms": NOW})
    inbox.took_over = True
    hub.clock += MINUTE
    assert hub.accept() == NONE  # the first round in which it can write
    assert [look["id"] for look in hub.status()["look"]] == [f"cut-{NOW}"] and len(hub.slips()) == 1


def test_a_hub_that_starts_a_day_later_says_which_day_it_was():
    hub = started_after(cut_short("power"))
    hub.clock = NOW + 16 * HOUR  # ten the next morning
    hub.accept()
    (look,) = hub.status()["look"]
    assert look["said"].startswith("the hub stopped while it was asking GloriaFood on Fri, Jan 15 at 6:01 PM: ")
    assert "at 6:01 PM on Fri, Jan 15" not in hub.slips()[0] and "on Fri, Jan 15 at 6:01 PM." in hub.slips()[0]


# --- an asking that failed while the hub was being stopped ---------------------------------------------------------


def stopped_while(answer: Callable[[httpx.Request], httpx.Response]) -> Hub:
    """A hub that is told to stop while its asking is on its way to GloriaFood, which then `answer`s: asked
    as the hub asks it (`GloriaFood.pop`), over a connection that is a function."""
    told: list[Hub] = []

    def asked(request: httpx.Request) -> httpx.Response:
        told[0].online.stop()  # an update, a restart: the round under way is waited for
        return answer(request)

    hub = Hub(source=GloriaFood("made-up-key", client=httpx.Client(transport=httpx.MockTransport(asked))))
    told.append(hub)
    hub.online.round()
    return hub


def no_line(request: httpx.Request) -> httpx.Response:
    raise httpx.ConnectError("no route to host", request=request)


def no_line_in_time(request: httpx.Request) -> httpx.Response:
    raise httpx.ConnectTimeout("no connection in time", request=request)


def refused(request: httpx.Request) -> httpx.Response:
    return httpx.Response(401, text="unauthorized")


def its_own_trouble(request: httpx.Request) -> httpx.Response:
    return httpx.Response(503, text="<html>maintenance</html>")


def broke_off(request: httpx.Request) -> httpx.Response:
    raise httpx.ReadError("the connection was closed", request=request)


def too_slow(request: httpx.Request) -> httpx.Response:
    raise httpx.ReadTimeout("no answer in time", request=request)


@pytest.mark.parametrize("answer", [no_line, no_line_in_time, refused, its_own_trouble])
def test_a_hub_stopped_while_gloriafood_was_not_reached_or_said_no_has_nothing_to_say_when_it_starts(answer):
    # The internet was out, or GloriaFood answered that it gives nothing (the key, its own trouble): no
    # order left GloriaFood in that asking, so none can be in its app only. Saying "an order may be only
    # in GloriaFood's app" after every restart in an outage teaches people not to read the slip.
    before = stopped_while(answer)
    assert before.settings.get(ASKING) == NOT_ASKING  # the hub is done with that asking, and knows it
    hub = started_after(before)
    hub.clock = NOW + MINUTE
    assert hub.accept() == NONE
    assert (hub.status()["look"], hub.status()["news"], hub.slips()) == ([], 0, [])


@pytest.mark.parametrize("answer", [broke_off, too_slow])
def test_a_hub_stopped_while_an_answer_may_have_been_on_its_way_says_so_when_it_starts(answer):
    # the asking went out and no answer was read: what GloriaFood handed over in it, if anything, is gone
    before = stopped_while(answer)
    assert before.settings.get(ASKING) == {"since_ms": NOW}
    hub = started_after(before)
    hub.clock = NOW + MINUTE
    assert hub.accept() == NONE
    assert [look["id"] for look in hub.status()["look"]] == [f"cut-{NOW}"] and len(hub.slips()) == 1


def test_a_hub_told_to_stop_asks_no_further_account():
    """A restaurant with two accounts at GloriaFood. The hub is told to stop while the first is asked: the
    second is not asked any more, since the stop would not wait for a whole second asking. What it has to
    give stays at GloriaFood for the hub that starts next."""
    first, second = FakeFood(), FakeFood(account="sushi", key="another-key")
    first.queue.append(lunch(301))
    second.queue.append(lunch(302))
    hub = Hub(source=first, more=(second,), accounts=(Account(MAIN, "Winchester"), Account("sushi", "Sushi")))
    answer = first.pop

    def stopped_meanwhile() -> list[dict[str, Any]]:
        hub.online.stop()
        return answer()

    first.pop = stopped_meanwhile
    assert hub.online.round()["came"] == 1
    assert len(second.queue) == 1  # nobody took it
    assert hub.settings.get(ASKING) == NOT_ASKING
