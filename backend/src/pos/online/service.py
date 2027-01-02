"""Online orders on the hub: sent to it or asked for, written down, put on the POS (docs/online-orders.md).

An order reaches the hub in two ways, and both are on at once:

- **A push** (`OnlineOrders.push`): GloriaFood sends the order the moment it is accepted. It is written down
  and put on the POS before GloriaFood is answered.
- **A round** (`OnlineOrders.round`), every minute: GloriaFood is asked for the orders accepted since the
  last time (`pos.online.gloriafood`), but only by a hub that can write them down (`Inbox.writable`):
  GloriaFood hands an order over once when asked. This is the net under the push: an order whose push never
  arrived is here within the minute.

Either way the same three things happen, in this order:

1. **Write down.** Every order given is written to the inbox as it came (`pos.online.inbox`), with how it
   came, before anything else is done with it. One that is already there is the same order come the other
   way, or sent twice: the first stands and the second is nothing. One that cannot be written down now is
   held in memory and written at the next round.

   One thing an order that is already there can still bring: what became of it. GloriaFood can be set to
   hand an order over the moment the customer places it, before anybody at the restaurant answered it, and
   again when it is accepted; and to hand it over every time something of it changes. An order that is
   not on the POS is taken as it comes now (`Inbox.again`): the one that waited goes on when it is
   accepted, one that was cancelled meanwhile does not. What is said of an order that is on the POS, or of
   a table that is in the book, is told to the POS (`change`, which the API sets; `pos.online.after`): one
   marked ready in GloriaFood's app is ready on the POS, and one that was cancelled is voided there. That
   is written straight to the POS's own log, which is the writing down: while the hub cannot write, the
   copy is held in memory like any order that cannot be written down, and told at the next round.
2. **Put on the POS.** Every order written down and not yet dealt with is turned into a to-go order
   (`pos.online.place`) and handed to `put`, which the API sets: it stores the operations, numbers the
   order and prints its tickets, as it does for a screen's. What became of the order is written beside it.
3. **Tell.** An order that cannot be put on the POS is tried again each round, a few times, and then left
   for a person: `status` lists it and `notice`, when the API set one, prints a slip where the to-go orders
   print. So does an order that reached the hub after its time and was not sent to the kitchen.

**A table booked on the website** comes the same two ways and is written down the same. It is no order:
instead of being put on the POS it is handed to `book`, which the API sets and which writes it into the
reservation book (`pos.online.book`). One the book cannot take is told like an order that would not go on.

One order at a time is written down and put on the POS (`_lock`), whichever way it came, so the two ways
cannot both place the same order. Asking GloriaFood is done outside that lock: a push never waits for it.

**An asking that is cut short.** GloriaFood hands an order over once, so an answer the hub never wrote down
is in GloriaFood's app and nowhere on the POS, and nothing here can get it back: a hub that is stopped or
loses its power between asking and writing down. So a round writes down that it is asking, and since when,
before it asks (`mark`, which the API sets: one setting of the location), and takes that away once what
GloriaFood answered is written down. A hub that starts and still finds it (`_look_back`, in its first
round) tells a person, as it tells of an answer that could not be read: the list to look at, the alert, a
slip. And a hub that is told to stop waits for the round it is in (`stop`, `STOP_SECONDS`), so that the
answer it is waiting for is written down and nothing has to be told.

**A restaurant with several accounts** at GloriaFood (`pos.online.accounts`: two websites, one to test with)
has a source for each, and a round asks them all, one after the other. An order is written down with the
account that brought it. GloriaFood's own number for an order is still what an order is known by, whichever
account it is from: the same order come twice is one order. A push is put to its account by the key the
order carries, or by GloriaFood's number for the restaurant when an earlier order of an account had it
(`whose`); one that cannot be put to any is taken all the same, as the restaurant's, and says no account.

Nothing here names a customer in a log or in `status`: an order is told of by GloriaFood's number for it.
A push that is turned away is counted and told of by why, never by what it carried.
"""

from __future__ import annotations

import logging
import secrets
import threading
import time
import traceback
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass, replace
from datetime import datetime
from typing import Any, Protocol

from .. import localtime
from ..maps import let_go
from .accounts import MAIN, Account
from .after import After
from .book import RESERVATION_TYPES, Booked
from .gloriafood import NAME, FetchFailed, allowed
from .inbox import KEEP_DAYS, MOST_TRIES, PENDING, POLL, PUSH, Arrival, Inbox, restaurant_of, status_of
from .place import ORDER_TYPES, CannotPlace, NotAnOrder, Placed, ext_id_of

log = logging.getLogger("pos.online")

UNREADABLE = "unreadable"
"""The kind of an arrival that is no order: an answer of GloriaFood's that could not be read."""
CUT_SHORT = "cut-"
"""How the hub's own word that an asking was cut short is numbered: `cut-<when that asking began>`. It is
written down as an answer of GloriaFood's that could not be read (`UNREADABLE`), which is what it is to the
screens and to `hubctl online status`; `cut_short` tells it from one that came and made no sense."""
SEVERAL = "several"
"""The kind of the one slip that stands for many: orders from earlier days that all came in one round."""
MOST_OLD_SLIPS = 3
"""More orders from earlier days than this in one round get one slip between them: a key put on the hub
days after the integration was made brings them all at once."""
INTERVAL_SECONDS = 60.0
"""How often GloriaFood is asked: what its own pages say a POS should do."""
STOP_SECONDS = 8.0
"""How long a hub that is told to stop waits for the round it is in (`OnlineOrders.stop`): what GloriaFood
is answering in that moment is written down and put on the POS before the hub lets go of its database. It
was two seconds, and an answer that took longer was lost with nobody told. The container is given 25
seconds to stop (`stop_grace_period` in infra/hub/docker-compose.yml): three go to the server's own
connections before this; after it, up to four to the papers of the orders this round put on the POS, up to
two to a text that is on its way and up to three to the photos (docs/hub-reliability.md, "Stopping"); and
five are left to spare. tests/test_hub_stops.py holds the sum."""
ASK_GAP_MS = 15_000
"""A person who asks out of turn (`OnlineOrders.ask_now`: the button on a screen, `hubctl online fetch`) is
not passed on to GloriaFood sooner than this after it was last asked, whoever asked then: its pages want one
request a minute from a POS, and a button is easy to lean on. The minute's own round is never held back.
It is counted from when GloriaFood was last done answering, or the hub gave up waiting for it: counted from
when the asking began, a press a moment after twenty seconds of waiting asked again, for twenty more."""
DAY_MS = 24 * 60 * 60_000
FORGET_EVERY_MS = 60 * 60_000
UNREAD_SLIP_MS = 15 * 60_000
"""An answer that cannot be read prints a slip, but not one a minute while GloriaFood sends nonsense."""
LISTED = 10
"""How many orders to look at `status` names."""
STALE_MS = 5 * 60_000
"""Asking that has failed for this long is trouble to tell a person of: one answer that did not come is not."""
UNANSWERED_MS = 15 * 60_000
"""How long an order that was handed over before it was accepted may wait before a person is told of it.
While the restaurant may still be answering it, it is nothing to alert anybody to. An order for now is
answered in GloriaFood's app within minutes or missed there, so one that still waits here after this long
was most likely answered, and the hub was not told: the integration hands orders over when they are placed
and not again when they are accepted (docs/online-orders.md, "An order that comes before it is accepted").
The other case is an order for later placed while the restaurant is shut, which nobody can answer yet. The
figure is a guess."""
REFUSAL_LOG_MS = 60_000
"""A push that is turned away is counted every time and logged at most this often: the way in is open to
the internet, and whoever knocks must not fill the hub's log."""
KNOCK_MS = 30_000
"""How long the hub knows a word it made for a try of its own way in (`OnlineOrders.expect`)."""
KNOCKS_MOST = 8
"""The most tries of its own way in the hub knows at a time: the oldest is forgotten for a new one."""
RESTAURANTS_MOST = 200
"""The most of GloriaFood's numbers for restaurants the hub keeps in mind; past it they are looked up again
in what was written down."""
NO_KEY_SENT = "it carried no key"
WRONG_KEY = "it carried the wrong key"


class PushRefused(Exception):
    """A push the hub does not take, in words for a person. `status` is what the sender is answered."""

    def __init__(self, reason: str, status: int) -> None:
        super().__init__(reason)
        self.reason = reason
        self.status = status


class Source(Protocol):
    """Where online orders come from: `pop` gives the ones accepted since it was last asked, once. One that
    is an account of several says which (`account`); one that says nothing is the first."""

    name: str

    def pop(self) -> list[dict[str, Any]]: ...


class NotKept(Exception):
    """What the hub writes down of its asking (`Mark`) could not be read or written now: the database is
    away, or a standby."""


class Mark(Protocol):
    """Where the hub writes down that it is asking GloriaFood, for the hub that starts after it
    (`OnlineOrders.mark`). `since` gives when the asking that is written down began, None when none is;
    `put` writes one down, and with None takes it away. `NotKept` from either when it cannot be done."""

    def since(self) -> int | None: ...

    def put(self, since_ms: int | None) -> None: ...


@dataclass
class _Asked:
    """How the asking of one account goes."""

    asked_ms: int | None = None
    answered_ms: int | None = None
    failure: tuple[int, str] | None = None  # the last time asking failed, and why
    failing_ms: int | None = None  # since when asking has failed every time; None while it works


_NOTHING: dict[str, Any] = {"asked": False, "came": 0, "known": 0, "placed": 0, "booked": 0, "kept": 0, "failed": 0}
"""What a round says it did before it has done anything."""
_ABOUT: dict[str, Any] = {"answered": False, "reason": None, "soon": False}
"""What `ask_now` says beside it of a round in which GloriaFood was not asked."""


def _account(source: Source) -> str:
    return str(getattr(source, "account", "") or MAIN)


def _listed(source: Source | Sequence[Source] | None) -> list[Source]:
    """The sources given, one for an account: a second one for the same account is not asked."""
    if source is None:
        return []
    given = list(source) if isinstance(source, Sequence) else [source]
    first: dict[str, Source] = {}
    for one in given:
        first.setdefault(_account(one), one)
    return list(first.values())


class OnlineOrders:
    def __init__(
        self,
        source: Source | Sequence[Source] | None,
        inbox: Inbox | None = None,
        *,
        push_key: str | None = None,
        accounts: Sequence[Account] = (),
        now: Callable[[], int] = lambda: int(time.time() * 1000),
    ) -> None:
        # one for each account the hub has a key for asking: every one of them is asked each round
        self.sources: list[Source] = _listed(source)
        # what the restaurant calls its accounts, and which one it tests with (`pos.online.accounts`)
        self.accounts: dict[str, Account] = {account.id: account for account in accounts}
        self.inbox = inbox if inbox is not None else Inbox()
        self._push_key = push_key or None  # what a push must carry; None: every push is turned away
        # Set by the API: `put` stores an order's operations and prints its tickets; `book` writes a table
        # that was booked into the reservation book; `change` tells the POS what a later copy says of an
        # order that is on it, or of a table that is in the book (the arrival as it is written down, and
        # the order as it came now), and gives what was done; `notice` prints a slip for an order somebody
        # has to look at (the arrival, and the words for it); `news` tells the screens that there is
        # something new to look at, slip or none.
        self.put: Callable[[Mapping[str, Any]], Placed] | None = None
        self.book: Callable[[Mapping[str, Any]], Booked] | None = None
        self.change: Callable[[Arrival, Mapping[str, Any]], After | None] | None = None
        self.notice: Callable[[Arrival, str], None] | None = None
        self.news: Callable[[], None] | None = None
        # Set by the API too: where a round writes down that it is asking, and since when, until what
        # GloriaFood answered is written down. None: nothing is written (a test, a laptop).
        self.mark: Mark | None = None
        self._looked_back = False  # whether this hub has looked at what the one before it left (`_look_back`)
        self._now = now
        # One round at a time: the minute's own and one a person asked for. The minute's own waits its
        # turn; a person's takes the turn only when it is free (`ask_now`), and the round then takes it
        # again inside, which is why this lock can be taken twice by the thread that holds it.
        self._asking = threading.RLock()
        self._lock = threading.Lock()  # one order at a time is written down and placed, however it came
        # What a push on the server's thread and the minute's round share beside the orders: the hub's own
        # tries (`_knocks`), what was turned away (`_refused`, `_refusals`) and which restaurant is which
        # account (`_restaurants`). A lock of their own, held for a look and never across the database or
        # the placing of an order: `_lock` is held for as long as an order takes, and whether a push
        # carries the key is said before that. Taken inside `_lock` and `_asking`, never around them.
        self._minding = threading.Lock()
        self._unwritten: list[Arrival] = []  # given by GloriaFood and not written down yet
        self._asked: dict[str, _Asked] = {}  # how the asking of each account goes
        # when any of them was last asked, from when it was done answering: what `ASK_GAP_MS` is held against
        self._asked_ms: int | None = None
        self._restaurants: dict[str, str] = {}  # GloriaFood's number for a restaurant, and the account it is
        self._forgot_ms = 0
        self._unread_slip_ms: int | None = None
        self._pushed_ms: int | None = None  # the last push the hub took
        self._refused: tuple[int, str] | None = None  # the last push it turned away, and why
        self._refusals = 0
        self._refusal_logged_ms: int | None = None
        self._door_heard: tuple[int, int] | None = None  # the door's count as last heard: since when, how many
        self._born_ms = now()
        self._knocks: dict[str, list[int | bool]] = {}  # the hub's own tries: until when, and whether it came
        self._thread: threading.Thread | None = None
        self._stopping = threading.Event()  # set to end the loop `start` began; each start has its own

    def use(self, source: Source | Sequence[Source] | None, accounts: Sequence[Account] | None = None) -> None:
        """These keys for asking from now on, one for each account, or none: a key was typed, replaced or
        removed while the hub runs (`pos.keys`), or an account was added, named or taken away (`accounts`,
        when they are given). Never in the middle of a round. What the last key of an account was answered
        says nothing about its new one, so that account's status starts over, and whoever asks now is served
        at once. An account whose key is the one it had keeps what is known of it. A source that is asked
        no longer gives its connection back (`close`): no round is asking with it, and nothing else does."""
        with self._asking:
            had = list(self.sources)
            before = {_account(old): old for old in self.sources}
            self.sources = _listed(source)
            kept: dict[str, _Asked] = {}
            for new in self.sources:
                old = before.get(_account(new))
                same = old is new or (old is not None and getattr(new, "same_as", lambda other: False)(old))
                if same and _account(new) in self._asked:
                    kept[_account(new)] = self._asked[_account(new)]
            if len(kept) < len(self.sources) or not self.sources:
                self._asked_ms = None
            self._asked = kept
            if accounts is not None:
                self.accounts = {account.id: account for account in accounts}
                with self._minding:
                    self._restaurants = {}
            for old in had:
                if not any(old is new for new in self.sources):
                    let_go(old)

    def use_push_key(self, key: str | None) -> None:
        """This key for pushes from now on, or none: one was typed, replaced or removed while the hub runs
        (`pos.keys`). What was turned away under the last key says nothing about this one, so the last
        refusal is forgotten; how many there were since the hub started is kept."""
        key = key or None
        if key != self._push_key:
            self._push_key = key
            with self._minding:
                self._refused = None

    def expect(self) -> str:
        """A word the hub makes for one try of its own way in (`pos.online.wayin`): a push that carries it
        where the key would be is the hub's own knock. It is turned away like any push without the key,
        but known, not counted, and not said in the log. Good for half a minute."""
        now = self._now()
        word = f"try-{secrets.token_urlsafe(32)}"
        with self._minding:
            live = [(known, told) for known, told in self._knocks.items() if int(told[0]) > now]
            self._knocks = dict([*live, (word, [now + KNOCK_MS, False])][-KNOCKS_MOST:])
        return word

    def arrived(self, word: str) -> bool:
        """Whether the hub's own knock with this word reached it. The word is used up by asking."""
        with self._minding:
            told = self._knocks.pop(word, None)
        return told is not None and told[1] is True

    def heard(self, refused: int, at_ms: int | None, keyless: bool, since_ms: int) -> None:
        """What the push door says it turned away since it started (`pos.online.wayin.WayIn.door_said`):
        how many pushes without the key, when the last, and whether that one carried nothing at all. The
        door answers those by itself and the API is not called for them, so this is how the hub's status
        comes to say that pushes are being turned away. What is new since the door was last heard is
        counted; a door that started again counts from nothing, and what it turned away before this hub
        started is not this hub's to count."""
        with self._minding:
            last = self._door_heard
            self._door_heard = (since_ms, refused)
            if last is not None and last[0] == since_ms and refused >= last[1]:
                new = refused - last[1]
            else:
                new = refused
            if new <= 0 or at_ms is None or at_ms < self._born_ms:
                return
            reason = NO_KEY_SENT if keyless else WRONG_KEY
            self._refused = (at_ms, reason)
            self._refusals += new
            self._log_refusal(reason)

    @property
    def source(self) -> Source | None:
        """The first of the sources the hub asks, or none."""
        return self.sources[0] if self.sources else None

    @property
    def configured(self) -> bool:
        """Whether this hub asks GloriaFood: it has a key for that."""
        return bool(self.sources)

    @property
    def pushable(self) -> bool:
        """Whether this hub takes pushes: it has the key they must carry."""
        return self._push_key is not None

    @property
    def name(self) -> str:
        return self.sources[0].name if self.sources else NAME

    def account(self, account: str) -> Account | None:
        """The account of that id as the restaurant named it; None for no account, or one that is gone."""
        return self.accounts.get(account) if account else None

    def store_of(self, account: str) -> str:
        """What the restaurant calls the account an order came from; nothing where it gave no name."""
        known = self.account(account)
        return known.name if known is not None else ""

    def whose(self, order: Mapping[str, Any]) -> str:
        """The account an order GloriaFood sent by itself is from, by what the order carries: the key of the
        restaurant it was placed with, which is the key that account is asked with; failing that,
        GloriaFood's number for the restaurant, when an earlier order of an account carried it. A hub with
        one account takes every order as that account's. Nothing when it cannot tell."""
        for source in self.sources:
            if getattr(source, "owns", lambda order: False)(order):
                return _account(source)
        restaurant = restaurant_of(order)
        if restaurant is not None:
            with self._minding:
                known = self._restaurants.get(restaurant)
            if known is None:
                try:
                    known = self.inbox.account_of(restaurant)
                except Exception:  # noqa: BLE001 - the database: the order is taken without an account
                    known = None
                if known is not None:
                    self._remember(restaurant, known)
            if known is not None and (known in self.accounts or known == MAIN):
                return known
        ids = {MAIN, *self.accounts, *(_account(source) for source in self.sources)}
        return MAIN if ids == {MAIN} else ""

    def now_ms(self) -> int:
        """The time by the clock every order here is stamped with: what "somebody looked" is set against."""
        return self._now()

    # --- a round ---------------------------------------------------------------------------------

    def round(self) -> dict[str, Any]:
        """Asks, writes down and puts on the POS, once. Gives what happened: how many orders `came`, how
        many of them were here already (`known`: a push brought them first), how many were `placed`, how
        many booked tables went into the reservation book (`booked`), how many were `kept` (nothing the POS
        takes) and `failed`, and `asked`: whether GloriaFood was asked at all (not without a key, and not by
        a hub that cannot write)."""
        return self._round()[0]

    def ask_now(self) -> dict[str, Any]:
        """A round out of turn, because a person asked for one. Gives what `round` gives and, beside it,
        whether GloriaFood `answered` this asking, the `reason` it did not (a few words; None otherwise) and
        `soon`: GloriaFood was asked less than `ASK_GAP_MS` ago, so it was left alone and nothing was done
        (every figure is nothing then, and `asked` is False). Whoever asks again a moment later is served.

        It never waits for a round that is under way, the minute's own or another person's: GloriaFood is
        being asked this very moment, which is `soon` too, and said at once. (It waited, for as long as
        GloriaFood let that round wait, and then asked again: forty seconds when GloriaFood did not answer,
        and the screen that asked gives a call thirty.)"""
        if not self._asking.acquire(blocking=False):
            return {**_NOTHING, **_ABOUT, "soon": True}
        try:
            done, about = self._round(gap_ms=ASK_GAP_MS)
        finally:
            self._asking.release()
        return {**done, **about}

    def _round(self, gap_ms: int = 0) -> tuple[dict[str, Any], dict[str, Any]]:
        """One round, and what `ask_now` says beside it. With `gap_ms`, a round that would ask GloriaFood
        less than that after it was last asked does nothing at all."""
        with self._asking:
            done = dict(_NOTHING)
            about = dict(_ABOUT)
            if not self.inbox.writable():
                return done, about
            said: list[dict[str, Any]] = []
            now = self._now()
            if not self._look_back(now):
                return done, about  # what the hub before this one left is read first: the next round looks again
            if self.sources:
                if gap_ms and self._asked_ms is not None and 0 <= now - self._asked_ms < gap_ms:
                    return done, {**about, "soon": True}
                if not self._marked(now):
                    return done, about  # it cannot write down that it is asking, so it does not ask
                done["asked"] = True
                self._asked_ms = now
                missed = False  # whether an asking went out and no answer to it was read (`FetchFailed.missed`)
                for source in self.sources:
                    if said and self._stopping.is_set():
                        break  # told to stop: what a further account has to give stays there for the next start
                    account = _account(source)
                    self._asked.setdefault(account, _Asked()).asked_ms = now
                    answer: list[dict[str, Any]] | FetchFailed
                    try:
                        # outside `_lock`: a push is not kept waiting for GloriaFood
                        answer = source.pop()
                    except FetchFailed as err:
                        answer = err
                        missed = missed or err.missed
                    self._asked_ms = self._now()  # done answering, or given up on: the gap runs from here
                    # GloriaFood hands an order over once: what this account gave is written down before the
                    # next account is asked, so that a hub that stops in between has lost none of it
                    with self._lock:
                        said.append(self._answered(account, answer, now, done))
                # Every answer is written down: the hub is done with this asking. Not while something
                # GloriaFood gave is still only in memory, and not for an asking whose answer was missed as
                # the hub was being stopped: it may have come on the connection that was closed under it.
                # An account that was never reached, or that answered that it gives nothing, handed
                # nothing over: the hub is done with that too, stopping or not.
                cut = self._stopping.is_set() and missed
                if not cut and not self._unwritten:
                    self._marked(None)
            with self._lock:
                # what an earlier round could not write down is tried again by every round, once: an account
                # that answered has tried it already (`_take`), and a round in which none did (or that has
                # no account to ask) tries it here
                if self._unwritten and not any(told["answered"] for told in said):
                    self._write_down()
                self._settle(done)
                self._forget()
            failed = [told for told in said if not told["answered"]]
            about["answered"] = bool(said) and not failed
            if failed:
                # with several accounts, which of them it was is said before why
                named = len(said) > 1
                about["reason"] = "; ".join(
                    f"{told['name'] or 'the first account'}: {told['reason']}" if named else str(told["reason"])
                    for told in failed
                )
            if len(said) > 1:
                about["accounts"] = said
            return done, about

    def _marked(self, since_ms: int | None) -> bool:
        """Writes down that the hub is asking GloriaFood since `since_ms`, or with None that it is done:
        every answer is written down. False when it could not be written."""
        if self.mark is None:
            return True
        try:
            self.mark.put(since_ms)
        except NotKept:
            return False
        return True

    def _look_back(self, now: int) -> bool:
        """Once in a hub's life, in the first round in which it can write: whether the hub that ran before
        it on this database was cut off in the middle of asking (`mark`: stopped, or without power, before
        what GloriaFood answered was written down). GloriaFood hands an order over once, so an order in
        that answer is in GloriaFood's app and nowhere on the POS. A person is told, as of an answer that
        could not be read: it is listed to look at, a manager's screen is alerted and a slip prints. It is
        written down first and what was left is taken away after, so a hub that is cut off in the middle
        of this says it the next time, and once. False when what was left cannot be read, or this cannot be
        written down now: the round then asks nobody, since asking writes this hub's own word over the one
        that was left, and the next round looks again."""
        if self._looked_back or self.mark is None:
            return True
        try:
            since = self.mark.since()
        except NotKept:
            return False
        if since is not None:
            said = (
                f"the hub stopped while it was asking GloriaFood {_when(since, now)}: an order accepted just "
                "before may be only in GloriaFood's app"
            )
            left = Arrival(
                source=self.name,
                ext_id=f"{CUT_SHORT}{since}",
                fetched_ms=now,
                raw={"cut_short_ms": since},
                kind=UNREADABLE,
                state="failed",
                said=said,
                tries=MOST_TRIES,
                settled_ms=now,
            )
            with self._lock:
                self._unwritten.append(left)
                known = self._write_down()
                if any(held is left for held in self._unwritten):
                    self._unwritten = [held for held in self._unwritten if held is not left]
                    return False
                if not any(here is left for here in known):  # not said yet by a hub that got this far
                    log.warning("online orders: %s", said)
                    self._heard()
                    self._tell(left, said)
            if not self._marked(None):
                return False
        self._looked_back = True
        return True

    def _answered(
        self, account: str, answer: list[dict[str, Any]] | FetchFailed, now: int, done: dict[str, Any]
    ) -> dict[str, Any]:
        """What one account answered is written down, and counted into `done`. Gives what `ask_now` says
        of that account."""
        asked = self._asked.setdefault(account, _Asked())
        told: dict[str, Any] = {"id": account, "name": self.store_of(account), "answered": False}
        if isinstance(answer, FetchFailed):
            self._failed(now, answer, account)
            told["reason"] = answer.reason
        else:
            asked.answered_ms, asked.failure, asked.failing_ms = now, None, None
            told["answered"], told["reason"], told["came"] = True, None, len(answer)
            done["came"] += len(answer)
            done["known"] += self._take([(account, order) for order in answer], now, POLL)[0]
        return told

    def admit(self, authorization: str | None) -> None:
        """Whether a push is let in, by the `Authorization` header it came with, before anything of it is
        read. `PushRefused` for one that is not: on a hub with no key for pushes (404), and for one that
        does not carry the key (401)."""
        if self._push_key is None:
            raise PushRefused("this hub takes no pushes", 404)
        with self._minding:
            knock = self._knocks.get((authorization or "").strip())
            own = knock is not None and int(knock[0]) > self._now()
            if knock is not None and own:
                knock[1] = True
        if own:
            raise PushRefused("a try of this hub's own", 401)
        if not allowed(authorization, self._push_key):
            raise self._turned_away(WRONG_KEY if (authorization or "").strip() else NO_KEY_SENT)

    def push(self, read: Callable[[], Sequence[Mapping[str, Any] | tuple[str, Mapping[str, Any]]]]) -> dict[str, Any]:
        """Orders GloriaFood sent by itself, in a push that was let in (`admit`). `read` gives them, each
        by itself or with the account it is from (`pos.online.gloriafood.pushed_by` with `whose`), and
        raises `FetchFailed` for a push that cannot be read. They are written down and put on the POS now,
        before GloriaFood is answered. Gives how many were `received`, how many of them were here already
        (`known`), how many orders were `placed`, `booked` (a table, into the reservation book), `kept` and
        `failed` just now, and how many could not be written down (`unwritten`: held in memory until the
        next round).

        `PushRefused` for one this hub cannot take: a hub that cannot write orders down (503: the other hub
        takes them, and the asking brings whatever is missed), and a push that cannot be read (422: it is
        kept as it came, for a person)."""
        if not self.inbox.writable():
            raise PushRefused("this hub cannot write orders down now", 503)
        now = self._now()
        try:
            orders = read()
        except FetchFailed as err:
            with self._lock:
                self._pushed_ms = now
                self._unread(now, err, PUSH)
            raise PushRefused(err.reason, 422) from None
        with self._lock:
            self._pushed_ms = now
            done = dict.fromkeys(("known", "placed", "booked", "kept", "failed", "unwritten"), 0)
            done["received"] = len(orders)
            done["known"], done["unwritten"] = self._take(orders, now, PUSH)
            self._settle(done, new_only=True)
            return done

    def _turned_away(self, reason: str) -> PushRefused:
        """Counts a push that did not carry the key, and says so in the log now and then. What it carried
        is not looked at, not kept and not logged."""
        with self._minding:
            self._refused = (self._now(), reason)
            self._refusals += 1
            self._log_refusal(reason)
        return PushRefused(reason, 401)

    def _log_refusal(self, reason: str) -> None:
        """Says in the log that a push was turned away, at most once in `REFUSAL_LOG_MS`. Under `_minding`."""
        now = self._now()
        if self._refusal_logged_ms is None or now - self._refusal_logged_ms >= REFUSAL_LOG_MS:
            self._refusal_logged_ms = now
            log.warning("online orders: a push was turned away: %s (%d so far)", reason, self._refusals)

    def _remember(self, restaurant: str, account: str) -> None:
        """GloriaFood's number for a restaurant is this account's. No more than `RESTAURANTS_MOST` are kept
        in mind: past it the hub starts over, and finds each again in what was written down."""
        with self._minding:
            if restaurant not in self._restaurants and len(self._restaurants) >= RESTAURANTS_MOST:
                self._restaurants = {}
            self._restaurants[restaurant] = account

    def _take(
        self, orders: Sequence[Mapping[str, Any] | tuple[str, Mapping[str, Any]]], now: int, via: str
    ) -> tuple[int, int]:
        """Writes down the orders that just came, this way, each with the account it came from when that is
        said. Gives how many of them were here already, and how many could not be written down now."""
        mine = []
        for n, given in enumerate(orders):
            account, order = given if isinstance(given, tuple) else ("", given)
            ext_id = ext_id_of(order) or f"unnumbered-{now}-{n}"
            restaurant = restaurant_of(order)
            if account and restaurant is not None:
                self._remember(restaurant, account)  # GloriaFood's number for this account's restaurant
            mine.append(
                Arrival(
                    source=self.name,
                    ext_id=ext_id,
                    fetched_ms=now,
                    raw=dict(order),
                    kind=_kind(order),
                    via=via,
                    account=account,
                )
            )
        self._unwritten.extend(mine)
        known = {id(arrival) for arrival in self._write_down()}
        left = {id(arrival) for arrival in self._unwritten}
        return sum(id(arrival) in known for arrival in mine), sum(id(arrival) in left for arrival in mine)

    def _settle(self, done: dict[str, Any], *, new_only: bool = False) -> None:
        """Puts every order that is written down and waiting on the POS, and prints the slips for the ones
        somebody has to look at. `new_only` leaves the ones that would not go on before to the minute's
        round: a busy minute of pushes must not use up an order's tries in a few seconds."""
        slips: list[tuple[Arrival, str]] = []
        look = False
        for arrival in self._waiting():
            if new_only and arrival.state != "new":
                continue
            settled, tell = self._place(arrival)
            done[settled.state] += 1
            look = look or (_to_look_at(settled) and not settled.waiting)
            if tell:
                slips.append((settled, tell))
        self._slips(slips)
        if look:
            self._heard()

    def _slips(self, slips: list[tuple[Arrival, str]]) -> None:
        """A slip for each order somebody has to look at; the ones from earlier days share one when there
        are many of them."""
        old = [arrival for arrival, _ in slips if arrival.state == "kept"]
        if len(old) > MOST_OLD_SLIPS:
            slips = [(arrival, said) for arrival, said in slips if arrival.state != "kept"]
            now = self._now()
            said = (
                f"{len(old)} online orders from earlier days reached the hub only now: they are in GloriaFood's "
                "own records and were not put on today's sales"
            )
            several = Arrival(old[0].source, f"old-{now}", now, None, kind=SEVERAL, state="kept", said=said)
            slips.append((several, said))
        for arrival, said in slips:
            self._tell(arrival, said)

    def _failed(self, now: int, err: FetchFailed, account: str = MAIN) -> None:
        """GloriaFood was asked for an account's orders and gave none: why is kept for `status`, and what
        it did send, when it sent something, for a person."""
        asked = self._asked.setdefault(account, _Asked())
        asked.failure = (now, err.reason)
        if asked.failing_ms is None:
            asked.failing_ms = now
        name = self.store_of(account)
        log.warning("online orders: %s%s", f"{name}: " if name else "", err.reason)
        if err.body is not None:
            self._unread(now, err, POLL, account)

    def _unread(self, now: int, err: FetchFailed, via: str, account: str = "") -> None:
        """Something of GloriaFood's that cannot be read is kept as it came, for a person: there may be
        orders in it.

        An answer to the hub's asking is not sent again, so a slip says to look at GloriaFood's app (at most
        one a quarter of an hour). A push that cannot be read prints one only on a hub that does not also
        ask: where it asks, the same orders come that way within the minute, and a slip would have somebody
        ring them in a second time."""
        if via == PUSH:
            log.warning("online orders: %s", err.reason)
            where = "the hub's asking brings its orders" if self.configured else "its orders are in GloriaFood's app"
            said = f"{err.reason}: {where}"
        else:
            said = f"{err.reason}: it may hold orders, which are in its own app"
        unread = Arrival(
            source=self.name,
            ext_id=f"unread-{now}" if account in ("", MAIN) else f"unread-{now}-{account}",
            fetched_ms=now,
            raw={"unreadable": err.body or ""},
            kind=UNREADABLE,
            state="failed",
            said=said,
            tries=MOST_TRIES,
            settled_ms=now,
            via=via,
            account=account,
        )
        self._unwritten.append(unread)
        self._write_down()
        if via == PUSH and self.configured:
            return
        self._heard()
        if self._unread_slip_ms is None or now - self._unread_slip_ms >= UNREAD_SLIP_MS:
            self._unread_slip_ms = now
            self._tell(unread, unread.said)

    def _write_down(self) -> list[Arrival]:
        """Writes down what is held in memory. Gives the ones that were here already: the same order sent
        twice, or come the other way first, or come again to say what became of it since (that is told to
        the POS here, `_after`). One that cannot be written now stays in memory."""
        left: list[Arrival] = []
        known: list[Arrival] = []
        for arrival in self._unwritten:
            try:
                # one that is here and comes again saying it was accepted since is no second order, and
                # not nothing either: it is taken as it comes now, and waits to be put on the POS
                if self.inbox.add(arrival) or self.inbox.again(arrival):
                    continue
            except Exception:  # noqa: BLE001 - whatever the database says, the order is kept for the next round
                log.error("online order %s could not be written down; it is kept in memory", arrival.ext_id)
                left.append(arrival)
                continue
            known.append(arrival)
            if not self._after(arrival):
                left.append(arrival)
        self._unwritten = left
        return known

    def _after(self, arrival: Arrival) -> bool:
        """An order that is on the POS, or a table that is in the book, came again: what it says now is
        told to the POS (`change`), and what a person should know of that is written beside it, printed on
        a slip and told to the screens. False when it could not be done because the hub cannot write right
        now: the copy is then held and told at the next round. Whatever else goes wrong is logged, without
        the words (an error's words can quote a customer), and the copy is dropped: the order stays as it
        is, and one copy that cannot be read must not be tried every minute for ever."""
        if self.change is None or arrival.raw is None:
            return True
        try:
            here = self.inbox.get(arrival.source, arrival.ext_id)
            if here is None or here.state not in ("placed", "booked"):
                return True
            done = self.change(here, arrival.raw)
            self.inbox.heard(arrival)  # whatever it changed: the order as it came last is the one kept
            if not done or not done.said:
                return True
            told = replace(here, raw=arrival.raw, said=done.said, settled_ms=self._now())
            self.inbox.settle(told)
        except Exception as err:  # noqa: BLE001 - one copy that goes wrong must not stop the orders after it
            if not self._writable():
                log.error("what GloriaFood says of online order %s now is held until the hub can write", arrival.ext_id)
                return False
            trace = "".join(traceback.format_tb(err.__traceback__)[-3:])
            log.error(
                "what GloriaFood says of online order %s now could not be told to the POS (%s)\n%s",
                arrival.ext_id,
                type(err).__name__,
                trace,
            )
            return True
        if done.slip:
            self._tell(told, done.said)
        self._heard()
        return True

    def _writable(self) -> bool:
        try:
            return self.inbox.writable()
        except Exception:  # noqa: BLE001 - a database that cannot say is one that cannot be written
            return False

    def _waiting(self) -> list[Arrival]:
        try:
            return self.inbox.waiting()
        except Exception:  # noqa: BLE001 - the database again: the next round reads them
            return []

    def _place(self, arrival: Arrival) -> tuple[Arrival, str]:
        """Puts one order on the POS, or one booked table into the reservation book, and writes what became
        of it. Gives it as it is now (`placed`, `booked`, `kept` or `failed`) and what a slip should say of
        it, when somebody has to look at it."""
        now = self._now()
        settled = replace(arrival, settled_ms=now)
        tell = ""
        # a booked table goes to the book where the hub was given one; without, it is kept as no order
        book = self.book if arrival.kind in RESERVATION_TYPES and arrival.raw is not None else None
        where = "on the POS" if book is None else "in the book"
        placed: Placed | None = None
        booked: Booked | None = None
        try:
            if book is not None and arrival.raw is not None:
                booked = book(arrival.raw)
            elif self.put is None or arrival.raw is None:
                raise CannotPlace("this hub is not set up to put it on the POS")
            else:
                placed = self.put(arrival.raw)
        except NotAnOrder as err:
            settled = replace(settled, state="kept", said=err.reason)
            tell = err.reason if err.old else ""
        except CannotPlace as err:
            settled = replace(settled, state="failed", said=err.reason, tries=MOST_TRIES)
            tell = err.reason
        except Exception as err:  # noqa: BLE001 - one order that will not go on must not stop the others
            # the place in the code, without the words: an error's words can quote what a customer wrote
            trace = "".join(traceback.format_tb(err.__traceback__)[-3:])
            log.error("online order %s could not be put %s (%s)\n%s", arrival.ext_id, where, type(err).__name__, trace)
            said = f"it could not be put {where} ({type(err).__name__})"
            settled = replace(settled, state="failed", said=said, tries=arrival.tries + 1)
            tell = said if settled.tries >= MOST_TRIES else ""
        else:
            if booked is not None:
                settled = replace(settled, state="booked", said=booked.said)
                tell = booked.said if booked.late else ""
            elif placed is not None:
                settled = replace(settled, state="placed", order_id=placed.order_id, said=placed.said)
                tell = placed.said if placed.late else ""
        try:
            self.inbox.settle(settled)
        except Exception:  # noqa: BLE001 - it stays as it was and is looked at again: an order placed twice is one order
            log.error("what became of online order %s could not be written down", arrival.ext_id)
        return settled, tell

    def _tell(self, arrival: Arrival, said: str) -> None:
        if self.notice is None:
            return
        try:
            self.notice(arrival, said)
        except Exception:  # noqa: BLE001 - a slip that does not print changes nothing of the order
            log.error("the slip for online order %s could not be printed", arrival.ext_id)

    def _heard(self) -> None:
        """There is something new to look at: the screens are told. One that is not told reads it within
        half a minute all the same."""
        if self.news is None:
            return
        try:
            self.news()
        except Exception:  # noqa: BLE001 - telling the screens changes nothing of the order
            log.error("the screens could not be told of an online order to look at")

    def _forget(self) -> None:
        """Once an hour: the customer's details are dropped from the orders older than `KEEP_DAYS`."""
        now = self._now()
        if now - self._forgot_ms < FORGET_EVERY_MS:
            return
        self._forgot_ms = now
        try:
            self.inbox.forget_before(now - KEEP_DAYS * DAY_MS)
        except Exception:  # noqa: BLE001 - it is tried again in an hour
            pass

    # --- what a person is told -------------------------------------------------------------------

    def status(self, seen_ms: int = 0) -> dict[str, Any]:
        """How the online orders are doing, for `hubctl online status` and the screens: whether the hub
        asks GloriaFood (`configured`) and when it last answered and why it did not; whether it takes pushes
        (`push`), when the last one came, and the last one it turned away and why; today's orders by what
        became of them and by how they came; the ones to look at, each by GloriaFood's number, with since
        when (`at_ms`) and whether that is after somebody last looked (`new`, against `seen_ms`; `news`
        counts them); and what is wrong right now (`trouble`). Nothing of a customer, and no key."""
        now = self._now()
        start, _ = localtime.service_day(localtime.service_day_of(now))
        try:
            today = self.inbox.since(start)
            waiting = self.inbox.waiting()
            troubled = self.inbox.troubled(LISTED)
        except Exception:  # noqa: BLE001 - the database cannot be read: say what is known without it
            today, waiting, troubled = [], [], []
        look = {(row.source, row.ext_id): row for row in troubled}
        for row in today:
            if _to_look_at(row):
                look.setdefault((row.source, row.ext_id), row)
        listed = sorted(look.values(), key=lambda row: row.fetched_ms, reverse=True)[:LISTED]
        looked = [
            {**row.about(), **self._store(row.account), "at_ms": _since(row), "new": self._news(row, seen_ms, now)}
            for row in listed
        ]
        orders = [row for row in today if row.kind != UNREADABLE]
        by_push = sum(row.via == PUSH for row in orders)
        by_poll = sum(row.via == POLL for row in orders)
        pushed = [row.fetched_ms for row in today if row.via == PUSH]
        pushed_ms = max([*pushed, *([] if self._pushed_ms is None else [self._pushed_ms])], default=None)
        with self._minding:
            last, refusals = self._refused, self._refusals
        refused = None
        if last is not None:
            refused = {"at_ms": last[0], "reason": last[1], "count": refusals}
        asking = [self._asked.get(_account(source), _Asked()) for source in self.sources]
        failures = sorted(asked.failure for asked in asking if asked.failure is not None)
        return {
            "configured": self.configured,
            "source": self.source.name if self.source is not None else None,
            "running": self._thread is not None and self._thread.is_alive(),
            "writable": self.inbox.writable(),
            # of all the accounts together: when any was last asked and last answered, and the newest failure
            # of one that is failing now. `accounts` says each by itself.
            "asked_ms": max((asked.asked_ms for asked in asking if asked.asked_ms is not None), default=None),
            "answered_ms": max((a.answered_ms for a in asking if a.answered_ms is not None), default=None),
            "last_failure": {"at_ms": failures[-1][0], "reason": failures[-1][1]} if failures else None,
            "accounts": self._accounts(orders),
            "push": {"configured": self.pushable, "pushed_ms": pushed_ms, "refused": refused},
            "today": {
                "came": len(orders),
                "by_push": by_push,
                "by_poll": by_poll,
                "placed": sum(row.state == "placed" for row in orders),
                "booked": sum(row.state == "booked" for row in orders),
                "kept": sum(row.state == "kept" for row in orders),
                "failed": sum(row.state == "failed" for row in orders),
                "unread": len(today) - len(orders),
            },
            "waiting": len(waiting) + len(self._unwritten),
            "look": looked,
            "seen_ms": seen_ms,
            "news": sum(row["new"] for row in looked),
            "trouble": self._trouble(now, start, pushed_ms, refused, by_push=by_push, by_poll=by_poll),
        }

    def _store(self, account: str) -> dict[str, Any]:
        """What is said of the account an order came from beside the order: its name, where the restaurant
        gave one, and that it is the one for testing."""
        known = self.account(account)
        if known is None:
            return {}
        return {**({"store": known.name} if known.name else {}), **({"test": True} if known.test else {})}

    def _accounts(self, orders: Sequence[Arrival]) -> list[dict[str, Any]]:
        """Every account by itself, the first account first: its name and whether it is for testing,
        whether the hub asks it (`configured`: it has the key), when it was last asked and last answered and
        why it did not, and how many of today's orders it brought."""
        asking = {_account(source) for source in self.sources}
        ids = list(dict.fromkeys([*self.accounts, *(_account(source) for source in self.sources)]))
        out = []
        for account in ids:
            known = self.accounts.get(account) or Account(account)
            asked = self._asked.get(account, _Asked())
            out.append(
                {
                    **known.about(),
                    "configured": account in asking,
                    "asked_ms": asked.asked_ms,
                    "answered_ms": asked.answered_ms,
                    "last_failure": None
                    if asked.failure is None
                    else {"at_ms": asked.failure[0], "reason": asked.failure[1]},
                    "came": sum(row.account == account for row in orders),
                }
            )
        return out

    def _news(self, row: Arrival, seen_ms: int, now: int) -> bool:
        """Whether one to look at is news to a person: it is as it is since after somebody last looked. Not
        one the hub is still trying to put on (it may go on yet), and not a push that could not be read on a
        hub that also asks: its orders come by the asking, and nobody is to ring them in a second time.

        An order that waits to be accepted is no news while the restaurant may still be answering it. One
        that still waits after `UNANSWERED_MS` is, from then on: most likely it was answered, and nothing
        told the hub."""
        if row.waiting or (row.kind == UNREADABLE and row.via == PUSH and self.configured):
            return False
        if _unanswered(row):
            overdue = row.fetched_ms + UNANSWERED_MS
            return now >= overdue > seen_ms
        return _since(row) > seen_ms

    def _trouble(
        self,
        now: int,
        start: int,
        pushed_ms: int | None,
        refused: Mapping[str, Any] | None,
        *,
        by_push: int,
        by_poll: int,
    ) -> list[dict[str, Any]]:
        """What is wrong with the online orders right now, each with a `code`, since when (`since_ms`), the
        `reason` in a few words and whether it is `urgent`. Nothing while all is well. These hold until they
        are mended: looking at them does not take them away. `refused` is the last push that was turned
        away, as the status says it (`at_ms`, `reason`, `count`), or None.

        - `not_answering`: the hub has asked GloriaFood for `STALE_MS` and got no orders once. It is urgent
          unless pushes are known to get in (one came since the hub started or today, and none was turned
          away after it): then the orders still arrive, and only the net under them is gone. One for each
          account that does not answer, with which (`account`, and `store`, its name); never urgent for
          the account the restaurant only tests with.
        - `pushes_refused`: today's orders came only by the asking, and a push was turned away after the
          last one that got in. The orders arrive, a minute later than they could: never urgent."""
        said: list[dict[str, Any]] = []
        # a push was turned away today, and none got in after it
        turned_away = refused is not None and refused["at_ms"] >= start and refused["at_ms"] > (pushed_ms or 0)
        several = len(self.sources) > 1
        for source in self.sources:
            account = _account(source)
            asked = self._asked.get(account, _Asked())
            if asked.failure is None or asked.failing_ms is None or now - asked.failing_ms < STALE_MS:
                continue
            pushes_get_in = self.pushable and pushed_ms is not None and not turned_away
            known = self.account(account)
            said.append(
                {
                    "code": "not_answering",
                    "since_ms": asked.failing_ms,
                    "reason": asked.failure[1],
                    "urgent": not pushes_get_in and not (known is not None and known.test),
                    # which account, where there are several: with one, it is the online orders altogether
                    **({"account": account, **self._store(account)} if several else {}),
                }
            )
        if refused is not None and turned_away and by_push == 0 and by_poll > 0:
            said.append(
                {
                    "code": "pushes_refused",
                    "since_ms": refused["at_ms"],
                    "reason": refused["reason"],
                    "urgent": False,
                    "count": refused["count"],
                }
            )
        return said

    # --- every minute ----------------------------------------------------------------------------

    def start(self, interval: float = INTERVAL_SECONDS) -> None:
        """A daemon that does a round now and then one every `interval` seconds. Nothing without a key:
        with the one for asking it asks; with only the one for pushes it still tries again the orders that
        would not go on, and drops the old ones."""
        if not (self.configured or self.pushable) or self._thread is not None:
            return
        stopping = self._stopping = threading.Event()

        def loop() -> None:
            while not stopping.is_set():
                try:
                    self.round()
                except Exception:  # noqa: BLE001 - a round that goes wrong must never be the last one
                    if stopping.is_set():
                        return  # the hub is stopping: what the last round met on its way out is no news
                    log.error("online orders: a round went wrong\n%s", traceback.format_exc(limit=3, chain=False))
                stopping.wait(interval)

        self._thread = threading.Thread(target=loop, name="online-orders", daemon=True)
        self._thread.start()

    def stop(self, timeout: float = STOP_SECONDS) -> None:
        """Ends the rounds `start` began, in the middle of the minute, and waits `timeout` seconds at the
        most for the round that is under way, the minute's own or one a person asked for (`ask_now`): an
        order GloriaFood handed over in that round is put on the POS before the hub lets go of its
        database. A round that is not over by then is cut off, and the hub that starts next says so
        (`_look_back`). Nothing where none runs; `start` begins them again."""
        thread, self._thread = self._thread, None
        told, until = self._stopping.is_set(), time.monotonic() + timeout
        self._stopping.set()
        if thread is not None and thread is not threading.current_thread():
            thread.join(timeout)
        if told:
            return  # told before, and waited for then (`close` after `stop`): the seconds are given once
        # A round a person asked for (`ask_now`) is on the thread of that call, not on the one `start`
        # began, and what GloriaFood answers it is handed over once all the same: it is waited for in the
        # same seconds. Whoever has the turn is in a round; the stop takes it and gives it straight back.
        if self._asking.acquire(timeout=max(0.0, until - time.monotonic())):
            self._asking.release()
        else:
            log.warning("online orders: the hub stops in the middle of a round, after waiting %g s for it", timeout)

    def close(self) -> None:
        """The hub is stopping: the rounds end, and the connections GloriaFood was asked through are
        closed (the ones the sources opened for themselves)."""
        self.stop()
        for source in list(self.sources):
            let_go(source)


def _kind(order: Mapping[str, Any]) -> str:
    return str(order.get("type") or "")[:40]


def cut_short(arrival: Arrival) -> bool:
    """Whether an arrival is the hub's own word that an asking was cut short (`OnlineOrders._look_back`),
    and no answer of GloriaFood's that came and could not be read."""
    return arrival.kind == UNREADABLE and arrival.ext_id.startswith(CUT_SHORT)


def _when(at_ms: int, now_ms: int) -> str:
    """A moment on the restaurant's own clock, for a sentence: "at 6:42 PM", and with its day when that is
    not the day it is said on ("on Thu, Dec 24 at 6:42 PM")."""
    at = datetime.fromtimestamp(at_ms / 1000, localtime.zone())
    clock = f"at {localtime.clock_words(at)}"
    return clock if at.date() == localtime.day_of(now_ms) else f"on {localtime.day_words(at)} {clock}"


def _since(row: Arrival) -> int:
    """Since when an order is as it is: when it was put on the POS, kept or given up on, and before any of
    that when it came."""
    return row.settled_ms if row.settled_ms is not None else row.fetched_ms


def _unanswered(row: Arrival) -> bool:
    """Whether an order is here only as the customer placed it: GloriaFood has not said since that the
    restaurant accepted it, turned it down or missed it."""
    return row.state == "kept" and row.raw is not None and status_of(row.raw) == PENDING


def _to_look_at(row: Arrival) -> bool:
    """Whether a person should look at an order: one that failed, one that went on the POS or into the
    reservation book with something to say of it, and one the hub would take, as an order or as a booked
    table, that was kept all the same (it came a day late, or its day is over)."""
    if row.state == "failed":
        return True
    if row.state in ("placed", "booked"):
        return bool(row.said)
    return row.state == "kept" and row.kind in (*ORDER_TYPES, *RESERVATION_TYPES)


__all__ = [
    "ASK_GAP_MS",
    "INTERVAL_SECONDS",
    "NAME",
    "SEVERAL",
    "STOP_SECONDS",
    "UNANSWERED_MS",
    "UNREADABLE",
    "Mark",
    "NotKept",
    "OnlineOrders",
    "PushRefused",
    "Source",
    "cut_short",
]
