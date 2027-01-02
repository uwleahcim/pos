"""The menu as the apps see it: JSON views of the engine, and the priced snapshot an order line keeps.

The apps never price anything. They send the customer's choices (`LineRequest`); the hub resolves them and
stores the result in the line's `add_line` operation, so the order keeps the name, price, tax class and
kitchen text it was sold at, whatever the menu says later.
"""

from __future__ import annotations

import copy
import functools
import logging
import os
import threading
import time
from collections import OrderedDict
from collections.abc import Callable, Collection, Hashable, Iterable, Mapping, Sequence
from contextlib import AbstractContextManager, nullcontext
from dataclasses import asdict, replace
from datetime import date, datetime
from decimal import Decimal
from typing import TYPE_CHECKING, Any, Concatenate

from .. import localtime
from ..sync.oplog import COST, OPTION_COSTS
from . import ahead, history, kitchen_names, price_changes, put_back
from .defs import Availability, Definitions, ReadOnlyError, StaleMenu, Variant, money, portions
from .engine import PREFIXES, MenuEngine, ResolvedEntry, ResolvedSection, all_problems, flatten_modifiers
from .kitchen_names import ALONE, WAYS, alone
from .priced import KINDS, Priced
from .request import ComponentRequest, LineRequest, Selection
from .resolved import KitchenLine, ResolvedLine, ResolvedModifier
from .why_not import called

if TYPE_CHECKING:
    from .store import MenuStore

log = logging.getLogger(__name__)


def _plain(value: Any) -> Any:
    if isinstance(value, Decimal):
        return str(value)
    if isinstance(value, datetime):
        return value.isoformat()
    if isinstance(value, dict):
        return {k: _plain(v) for k, v in value.items()}
    if isinstance(value, list | tuple):
        return [_plain(v) for v in value]
    if isinstance(value, frozenset | set):
        return sorted(value)
    return value


def selection_from(data: Mapping[str, Any]) -> Selection:
    return Selection(
        group_id=str(data["group_id"]),
        option_id=str(data["option_id"]),
        qty=int(data.get("qty", 1)),
        children=tuple(selection_from(c) for c in data.get("children", ())),
        components=tuple(component_from(c) for c in data.get("components", ())),
        prefix=str(data["prefix"]) if data.get("prefix") else None,
        notes=str(data["notes"]).strip() or None if data.get("notes") else None,
    )


def component_from(data: Mapping[str, Any]) -> ComponentRequest:
    return ComponentRequest(
        component_id=str(data["component_id"]),
        selections=tuple(selection_from(s) for s in data.get("selections", ())),
        components=tuple(component_from(c) for c in data.get("components", ())),
        notes=data.get("notes"),
    )


def request_from(data: Mapping[str, Any]) -> LineRequest:
    """A line request from JSON: {variant_id, entry_id?, selections?, components?, notes?, price?, name?}.
    Quantity is the line's own field, so the request is always priced for one. `price` and `name` are what
    was typed for a dish that asks for them; the engine refuses them on any other dish."""
    return LineRequest(
        variant_id=str(data["variant_id"]),
        qty=1,
        menu_entry_id=data.get("entry_id"),
        selections=tuple(selection_from(s) for s in data.get("selections", ())),
        components=tuple(component_from(c) for c in data.get("components", ())),
        notes=data.get("notes"),
        price=None if data.get("price") is None else str(data["price"]),
        name=None if data.get("name") is None else str(data["name"]),
    )


def same_choices(one: Any, other: Any) -> bool:
    """Whether two requests ask for the same dish made the same way, in whatever order they name the choices.
    How many is the line's own field and no choice. Two that name nothing are alike."""
    return bool(_in_order(_of_one(one)) == _in_order(_of_one(other)))


def _of_one(request: Any) -> Any:
    return {k: v for k, v in request.items() if k != "qty"} if isinstance(request, Mapping) else request


def _in_order(said: Any) -> Any:
    """What a request says, put one way: its choices in one order, and without what says nothing (no choices,
    no note, one of a choice)."""
    if isinstance(said, Mapping):
        parts = [(str(k), _in_order(v)) for k, v in said.items() if not (k == "qty" and v == 1)]
        return tuple(sorted((part for part in parts if part[1] is not None), key=repr)) or None
    if isinstance(said, list | tuple):
        return tuple(sorted((_in_order(each) for each in said), key=repr)) or None
    return None if said == "" else said


def load_definitions(source: str | None = None) -> Definitions:
    """`POS_MENU`: `gloriafood` (the restaurant's own menu from its online-ordering export, the default),
    `restaurant` (the sample full-service menu), `example` (the spec's worked example), a GloriaFood JSON
    export path, or a workbook path imported over the sample's categories, stations and modifier groups."""
    source = source if source is not None else os.environ.get("POS_MENU", "gloriafood")
    from .fixtures.example import build_example
    from .fixtures.restaurant import build_restaurant
    from .gloriafood import load_gloriafood, load_restaurant_menu, settings_from

    if source in ("", "gloriafood"):
        return load_restaurant_menu()[0]
    if source == "example":
        return build_example()
    if source == "restaurant":
        return build_restaurant()
    if source.endswith(".json"):
        return load_gloriafood(source, settings_from())[0]
    from .sheet import import_workbook

    report, defs = import_workbook(build_restaurant(), source, dry_run=False)
    if not report.ok:
        raise ValueError(f"menu workbook {source}: " + "; ".join(report.errors[:10]))
    return defs


def _uses(line: ResolvedLine) -> dict[str, int]:
    """How many of each dish one of this line is: the dish itself and the dishes inside it (the soup with
    a lunch special, each roll of a maki combination), so a number left on any of them goes down with it."""
    out = {line.variant_id: 1}
    for child in line.children:
        for target, n in _uses(child).items():
            out[target] = out.get(target, 0) + n * child.qty
    return out


def _label(text: str) -> str:
    """A dish's own words out of a kitchen line's (`1 腰果蝦 SHMP CASHEW r (Qt) · White Rice`): without
    the count in front and the choices after."""
    return text.split(" ", 1)[-1].split(" · ")[0]


def _alone(k: KitchenLine) -> dict[str, dict[str, Any]]:
    """What a ticket prints of a kitchen line another way than its whole words, where that differs: by way
    (`kitchen_names.WAYS`: `en` and `zh` alone, `en_zh` both with the English first), the `label`, `labels`
    and `header` that differ. Empty for a dish with no Chinese name anywhere on it, which is most of what
    an order line keeps."""
    out: dict[str, dict[str, Any]] = {}
    for way in WAYS:
        told: dict[str, Any] = {}
        if (label := _label(alone(k.text, way))) != _label(k.text):
            told["label"] = label
        if (labels := [alone(text, way) for text in k.labels]) != [str(text) for text in k.labels]:
            told["labels"] = labels
        if k.header is not None and (header := alone(k.header, way)) != str(k.header):
            told["header"] = header
        if told:
            out[way] = told
    return out


def local_now() -> datetime:
    """The restaurant's wall clock: lunch hours and menu schedules are local times (`POS_TIMEZONE`)."""
    return localtime.now()


KEPT_MOST = 8
"""How many answers to "the menus open now" are kept, one for each channel and language asked for: the
screens ask for two or three between them, and a caller that makes up more gets no memory for it. As many
of what `MenuService.once` makes."""


def _of_one_menu[**P, R](
    view: Callable[Concatenate[MenuService, P], R],
) -> Callable[Concatenate[MenuService, P], R]:
    """An answer is worked out from one menu. The service is read as it stands when the answer is asked for
    (a copy that holds on to that menu), so a save that lands while the answer is half made, and exchanges
    the menu, does not have a dish of the old one looked up in the new one."""

    def answered(self: MenuService, /, *args: P.args, **kwargs: P.kwargs) -> R:
        return view(self._picture(), *args, **kwargs)

    functools.update_wrapper(answered, view)  # the view's name and words; `answered` keeps its own types
    return answered


class MenuService:
    """The menu the hub sells from. With a `store` (every hub and the cloud) the menu lives in PostgreSQL:
    an empty database is seeded once from `POS_MENU` (the GloriaFood export by default), and from then on
    the database is the menu. `refresh` picks up a change saved by the editor or another hub."""

    REFRESH_SECONDS = 2.0

    AHEAD_AGAIN_SECONDS = 60.0
    """How long a hub that could not start prices kept ahead leaves them be before it tries again: a standby,
    whose hub in charge starts them, and a hub whose database said no."""

    def __init__(
        self, defs: Definitions | None = None, now: Callable[[], datetime] | None = None, store: MenuStore | None = None
    ) -> None:
        self.store = store
        self._now = now or local_now
        self.revision = 0
        self._checked = 0.0
        # Called when what the menu sells changed here: a save, a save picked up from elsewhere, the 86
        # board, a night that ended what was marked for it. The API tells the screens through it
        # (`pos.api.feed`).
        self.on_change: Callable[[], object] | None = None
        self._changes = 0  # counts them: an answer kept from before a change is not given again
        self._kept: OrderedDict[tuple[str, str], tuple[MenuEngine, int, datetime, list[dict[str, Any]]]]
        self._kept = OrderedDict()  # the last asked for last; no more than KEPT_MOST
        self._keeping = threading.Lock()
        # What `once` made of the menu, by what was asked for: the menu it is of, the second its making
        # began in, and the answer. A lock of its own, since what is made may ask for the menus.
        self._made: OrderedDict[Hashable, tuple[MenuEngine, int, datetime, Any]] = OrderedDict()
        self._making = threading.Lock()
        # The numbers left: read, checked and taken down by one at a time. Held too while the board is read
        # from the database and put in force, so no dish is rung in between and counted on a board that is
        # about to be thrown away.
        self._counting = threading.RLock()
        self._refreshing = threading.Lock()  # one look at the database for news at a time
        self._still = False  # True on the copy an answer is worked out from (`_of_one_menu`)
        self._board = ""  # the 86 board's mark as this hub last read it (`MenuStore.marks`)
        self._looked = self._now()  # when the board was last looked over for what has ended since (`_ended`)
        self._ahead = ahead.InMemory()  # the prices kept for a day, on a hub with no database to keep them
        self._ahead_after = 0.0  # no look for prices to start before this (`time.monotonic`): the last one failed
        if store is not None:
            if store.role == "primary" and store.is_empty():
                store.save(defs if defs is not None else load_definitions(), actor="import")
            # the marks before what they mark: a save that lands in between is read again at the next look
            self.revision, self._board = store.marks()
            defs = store.load()
        self.engine = MenuEngine(defs if defs is not None else load_definitions(), now=self._now)
        if store is not None:
            self.engine.availability = store.availability()

    def _picture(self) -> MenuService:
        """This service holding on to the menu as it stands now: a copy, which `refresh` and `save` do not
        reach when they exchange the menu. What one answer is worked out from (`_of_one_menu`)."""
        if self._still:
            return self
        still = copy.copy(self)
        still._still = True
        return still

    def refresh(self, *, force: bool = False) -> bool:
        """Reads the menu again when its revision moved, and the 86 board when anything on it did: an 86 or
        a number left set through the location's other hub, which this one would otherwise sell from until
        it is restarted. Looked for at most every REFRESH_SECONDS, by one caller at a time. True when
        either was news to this hub.

        Each look begins with the prices kept for a day (`pos.menu.ahead`): where that day has come, they are
        put on the menu first, and the look then finds the menu moved like after any save. And where the night
        ended since the last look, with something marked for it, the screens are told (`_ended`)."""
        if self._ended():
            self._changed()
        if self.store is None:
            return self._start_ahead()
        now = time.monotonic()
        if not force and now - self._checked < self.REFRESH_SECONDS:
            return False
        if not self._refreshing.acquire(blocking=force):
            return False  # somebody is looking already; a forced look (after a save) waits its turn
        try:
            self._checked = now
            self._start_ahead()
            revision, board = self.store.marks()
            if revision != self.revision:
                engine = MenuEngine(self.store.load(self.defs.localizer), now=self._now)
                with self._counting:
                    engine.availability = self.store.availability()
                    self.engine, self.revision, self._board = engine, revision, board
            elif board != self._board:
                with self._counting:
                    fresh = self.store.availability()
                    self._board = board
                    if fresh == self.engine.availability:
                        return False  # this hub's own doing: no news, and no screen reads the menu again
                    self.engine.availability = fresh
            else:
                return False
        finally:
            self._refreshing.release()
        self._changed()
        return True

    def _ended(self) -> bool:
        """Whether something on the 86 board ended by itself since the last look: the night is over, and what
        was out for tonight is on sale again. Nobody wrote anything, so nothing in the database says so; but a
        screen that is never switched off keeps what it read of a dish until it hears that the menu changed,
        and would have last night's brown rice sold out all day."""
        before, self._looked = self._looked, self._now()
        return any(s.until and before < s.until <= self._looked for s in self.engine.availability.values())

    def _changed(self) -> None:
        self._changes += 1
        if self.on_change is not None:
            self.on_change()

    def set_availability(
        self,
        target_id: str,
        status: str,
        *,
        reason: str | None = None,
        by: str | None = None,
        remaining: int | None = None,
        tonight: bool = False,
        also: Iterable[str] = (),
    ) -> None:
        """86 a size or an option, or bring it back; stored, so a restart keeps the board. What is sold out
        stays so until somebody brings it back; with `tonight`, until the night is over
        (`localtime.night_end`), and then it is on sale again by itself. `available` with `remaining` puts a
        number left on a dish instead: it goes down as the dish sells (`take`), the dish is sold out at zero,
        and the count is gone when the night is over too, so yesterday's number is never on today's menu.

        `also` are marked the same at the same moment (the other sizes of the dish, the same rice in another
        group): all of them or, where the database would not take one, none. The screens are told once."""
        counted = status == "available" and remaining is not None
        until = localtime.night_end(self._now()) if counted or (tonight and status != "available") else None
        with self._counting:
            engine = self.engine
            states = {t: engine.availability_for(t, status, until, reason, by, remaining) for t in (target_id, *also)}
            if self.store is not None:
                # Written down first. An 86 the database would not take (a standby, a database that went
                # away) is told to the screen as failed, and must not be on this hub's board either.
                self.store.set_availabilities(states)
            engine.put_all(states)
        self._changed()

    # --- the numbers left ----------------------------------------------------------------------

    def counts(self) -> dict[str, Availability]:
        """The dishes with a number left right now, by variant id."""
        engine = self.engine
        return {t: state for t in list(engine.availability) if (state := engine.count_of(t)) is not None}

    def counting(self) -> AbstractContextManager[Any]:
        """Held from checking a batch of operations against the numbers left until what it took is taken
        off (`pos.orders.counts`), so two screens cannot both sell the last one. Nothing is held while no
        dish has a number: orders are stored side by side as before."""
        return self._counting if self.counts() else nullcontext()

    def take(self, taken: Mapping[str, int]) -> None:
        """Take what a stored batch took of each counted dish off its number left. A negative number gives
        back (a dish removed or voided), never above the number that was typed. Screens are told once."""
        moved = False
        try:
            with self._counting:
                engine = self.engine
                for target, n in taken.items():
                    state = engine.count_of(target)
                    if state is None or state.remaining is None or not n:  # (`count_of` gives one that has a number)
                        continue
                    most = state.total if state.total is not None else state.remaining
                    left = min(most, max(0, state.remaining - n))
                    if left == state.remaining:
                        continue
                    state = replace(state, remaining=left)
                    if self.store is not None:
                        # Written down first, like an 86 (`set_availability`): a number the database would
                        # not take down stays as it is on this hub's board too, so the two say the same.
                        self.store.set_availability(state, target)
                    engine.put_availability(target, state)
                    moved = True
        finally:
            if moved:
                self._changed()  # also when a later dish of the batch failed: the ones before it did move

    @_of_one_menu
    def target_name(self, target: str) -> str:
        """What an 86'd size or option is called on a screen: the dish, with its size where it has several."""
        return called(self.defs, target)

    def history(self, saves: int = 30, before: int | None = None) -> dict[str, Any]:
        """The last `saves` saves of the menu in words, newest first, or the ones before the save numbered
        `before` (`pos.menu.history.told`), and whether there are older ones. None on a hub that keeps its menu in
        no database: nothing logs its saves."""
        if self.store is None:
            return {"saves": [], "older": False}
        rows, called = self.store.history(saves + 1, before)  # (one more, to know of an older one)
        return history.told(rows, called, saves, localizer=self.defs.localizer, **self._starts())

    def _starts(self) -> dict[str, Any]:
        """What the saves that were prices kept for a day say of themselves (`pos.menu.price_changes.headed`)."""
        assert self.store is not None
        kept, changed = self.store.ahead_starts(), self.store.ahead_changed()
        return {"ahead": kept, "changed": changed, "back": self.store.ahead_backs(), "named": self.store.ahead_names()}

    def price_changes(self, saves: int = 20) -> list[dict[str, Any]]:
        """The last `saves` saves that changed a price, newest first, each with every price it changed,
        before and after (`pos.menu.price_changes`). Named as the menu names things now, so the menu is
        read again first. A save that was the start of prices kept ahead says when they were kept, one
        that put prices back after a stretch of days says the day that stretch began, and one whose prices
        were given a name says it. None on a hub that keeps its menu in no database: nothing logs its
        saves."""
        if self.store is None:
            return []
        self.refresh(force=True)
        return self._price_saves(saves, self.defs)

    def _price_saves(self, saves: int, defs: Definitions) -> list[dict[str, Any]]:
        assert self.store is not None
        menu = Priced(defs)
        return price_changes.saves(
            self.store.price_rows(saves),
            defs,
            ends=self.store.ahead_ends(),
            stands=lambda row: put_back.line(row, menu),
            **self._starts(),
        )

    def price_changes_read(self, saves: int = 20) -> dict[str, Any]:
        """What the page of the prices that changed reads in one go: the saves (`price_changes`) and the
        revision of the menu their lines were reckoned against (`revision`). Whoever puts a save's old
        prices back sends that revision with what the page showed, so that prices shown against a menu
        that moved since are refused as stale and not put on it."""
        if self.store is None:
            return {"saves": [], "revision": self.revision}
        self.refresh(force=True)
        with self._counting:
            defs, revision = self.engine.defs, self.revision
        return {"saves": self._price_saves(saves, defs), "revision": revision}

    def put_back(self, save: int, *, shown: object, expect: int, actor: str, among: int = 100) -> dict[str, Any] | None:
        """Puts the old prices of one save back (docs/price-changes.md, "Put the old prices back";
        the rules are `pos.menu.put_back`): each price that save changed goes back to what it was before
        it, where the menu still has what the save left, as one save in the name of whoever asked
        (`actor`). It changes the menu's prices at a press, so nothing is put on the menu that the one who
        pressed did not see: `shown` is what their page showed would go back (a list of `{kind, id,
        price}`) and `expect` the revision of the menu it showed them against.

        What the page reads afterwards (`price_changes_read`), with the save (`put_back`) and how many
        prices went back (`prices`). None for a save that is not among the last `among` that changed a
        price, and on a hub that keeps its menu in no database (nothing logs its saves). `StaleMenu`
        where the menu was saved since `expect`, `ahead.NotAsShown` where what would go back is another
        than was shown; refused (`ahead.Refused`) as `put_back.held` refuses. Nothing is changed in any of
        these. `ReadOnlyError` on a standby."""
        if self.store is None:
            return None
        self.refresh(force=True)
        rows = put_back.of_save(self.store.price_rows(among), save)
        if not rows:
            return None
        ends = self.store.ahead_ends().get(save)
        today = ahead.service_day(self._now())
        went: list[dict[str, Any]] = []

        def prices(defs: Definitions) -> list[dict[str, Any]]:
            went.extend(put_back.held(rows, defs, shown, ends, today))
            return went

        self.store.reprice(actor, self.defs.localizer, prices, expect)
        return {"put_back": save, "prices": len(went), **self.price_changes_read()}

    # --- new prices that start on a day (pos.menu.ahead, docs/prices-ahead.md) -------------------

    def keep_ahead(
        self,
        day: object,
        prices: object,
        *,
        last: object = None,
        name: object = None,
        actor: str,
        expect: int | None = None,
    ) -> dict[str, Any]:
        """Keeps new prices for a day: `day` as "2027-01-01", `prices` a list of `{kind, id, price}`. With
        `last` ("2027-01-02") they are kept for the days up to that one, and the prices the menu has when
        they start come back by themselves the day after it (`ahead.last_asked`; None keeps them for good,
        as a save does). With `name` ("New Year's Eve") they are called that wherever they are listed
        (`ahead.name_asked`; None or only room: no name). The menu is not changed and nothing is told to a
        screen: until the day, everything rings as it did. What was kept comes back as the list says it
        (`prices_ahead`). Refused (`ahead.Refused`) for a day that is not after today or more than a year
        off, a last day before the first, a name that is too long, a price that is none, a set with no new
        price in it, and a size or an option that waits for a new price already; `StaleMenu` where `expect`
        is given and the menu moved since that revision; `ReadOnlyError` on a standby."""
        self.refresh(force=True)
        defs = self.defs
        today = ahead.service_day(self._now())
        starts = ahead.day_asked(day, today)
        ends = ahead.last_asked(last, starts, today) if last is not None else None
        called = ahead.name_asked(name)
        rows = ahead.asked(defs, prices)

        def check(waiting: Sequence[ahead.Kept]) -> None:
            ahead.free_of(rows, waiting, defs, today)

        if self.store is None:
            if expect is not None and expect != self.revision:
                raise StaleMenu(expect, self.revision)
            kept = self._ahead.ahead_keep(starts, actor, rows, self._now(), check, last=ends, name=called)
        else:
            kept = self.store.ahead_keep(starts, actor, rows, check=check, expect=expect, last=ends, name=called)
        return ahead.listed([kept], defs)[0]

    def prices_ahead(self) -> list[dict[str, Any]]:
        """The sets of prices that wait for their day, the soonest day first, each with every price as the
        menu has it now and as it will be (`ahead.listed`). The menu is read again first, and a set whose
        day has come is started first: what is listed still waits."""
        self.refresh(force=True)
        waiting = self._ahead.ahead_waiting() if self.store is None else self.store.ahead_waiting()
        return ahead.listed(waiting, self.defs)

    def prices_ahead_read(self) -> dict[str, Any]:
        """What the screen of the prices that wait reads in one go: the sets that wait (`waiting`, as
        `prices_ahead` lists them), the sets kept for a stretch of days whose days are over (`ran`, the
        latest first, each as what keeping it again would do to the menu now: `ahead.ran`), and the
        revision of the menu both were reckoned against (`revision`). Whoever keeps a set of `ran` again
        sends that revision with it, so that prices shown against a menu that moved since are refused as
        stale and not kept. `kinds` is what this hub can keep a price of (`priced.KINDS`): a screen asks a
        hub from before it kept the prices menus have of their own for none of those."""
        self.refresh(force=True)
        with self._counting:
            defs, revision = self.engine.defs, self.revision
        today = ahead.service_day(self._now())
        if self.store is None:
            waiting = self._ahead.ahead_waiting()
            over = self._ahead.ahead_ran(today, ahead.RAN_MOST)
        else:
            waiting = self.store.ahead_waiting()
            over = self.store.ahead_ran(today, ahead.RAN_MOST)
        return {
            "waiting": ahead.listed(waiting, defs),
            "ran": ahead.ran(over, defs),
            "revision": revision,
            "kinds": list(KINDS),
        }

    def change_ahead(
        self, set_id: int, *, day: object = None, last: object = None, prices: object = None, actor: str
    ) -> dict[str, Any] | str:
        """Changes a set that waits: its day (`day` as "2027-01-02"; None leaves it), its last day (`last`
        as a day, or `ahead.NO_LAST` to drop the one it has, so that its prices stay; None leaves it), and
        of its prices the ones in `prices`, a list of `{kind, id, price}` with no price (None) for one that
        is taken out of the set (`ahead.changed`). The menu is not changed and nothing is told to a screen.
        The set as the list says it afterwards (as it was, where nothing asked for is another);
        `ahead.STARTED` for one whose prices are on the menu already, `ahead.UNKNOWN` for one that was taken
        back or never was. A set whose day has come is started first, as before the list is read. Refused
        (`ahead.Refused`) as `ahead.changed` refuses; `ReadOnlyError` on a standby."""
        self.refresh(force=True)
        defs = self.defs
        today = ahead.service_day(self._now())

        def change(kept: ahead.Kept) -> tuple[date, list[dict[str, Any]], dict[str, Any] | None]:
            return ahead.changed(kept, defs, today, day=day, last=last, prices=prices)

        if self.store is None:
            after = self._ahead.ahead_change(set_id, actor, self._now(), change)
        else:
            after = self.store.ahead_change(set_id, actor, change)
        return after if isinstance(after, str) else ahead.listed([after], defs)[0]

    def add_ahead(
        self, set_id: int, prices: object, *, day: object, last: object = None, expect: int, actor: str
    ) -> dict[str, Any] | str:
        """Adds new prices to a set that waits for its first day (docs/prices-ahead.md, "Add to prices that
        wait"), in place of keeping them as a second set for the same day: `prices` is a list of `{kind,
        id, price}`, held to what new prices are held to when they are kept (`ahead.asked`). `day` and
        `last` are the set's days as the screen that asks showed them, and `expect` the revision of the
        menu the prices were typed against. The menu is not changed: the new prices wait, as the others of
        the set do, and start and end with them.

        The set as the list says it afterwards; `ahead.STARTED` for one whose prices are on the menu
        already, `ahead.UNKNOWN` for one that was taken back or never was. A set whose day has come is
        started first, as before the list is read. Refused (`ahead.Refused`) as `ahead.asked` and
        `ahead.added` refuse; `StaleMenu` where the menu moved since `expect`; `ReadOnlyError` on a
        standby."""
        self.refresh(force=True)
        defs = self.defs
        today = ahead.service_day(self._now())
        rows = ahead.asked(defs, prices)

        def add(kept: ahead.Kept, waiting: Sequence[ahead.Kept]) -> tuple[list[dict[str, Any]], dict[str, Any]]:
            # (a hub with no database: the menu is this one, and nobody saves it meanwhile)
            if self.store is None and expect != self.revision:
                raise StaleMenu(expect, self.revision)
            return ahead.added(kept, rows, waiting, defs, today, day=day, last=last)

        if self.store is None:
            after = self._ahead.ahead_add(set_id, actor, self._now(), add)
        else:
            after = self.store.ahead_add(set_id, actor, add, expect)
        return after if isinstance(after, str) else ahead.listed([after], defs)[0]

    def name_ahead(self, set_id: int, name: object) -> dict[str, Any] | None:
        """Names a set of prices kept for a day (`name` as "New Year's Eve"; None or only room: it has no
        name any more), whether it waits, runs or ended. A name is a label: no price and no day is
        another for it, the menu is not changed, and it is no change of the set ("changed while it
        waited" speaks of prices and days). The prices that come back after a stretch of days are called
        what the stretch is called: naming either names both. What the screen of the prices that wait
        reads (`prices_ahead_read`), with the set that was named (`named`) and the name as it is kept
        (`name`); None for a set that was taken back or never was. Refused (`ahead.Refused`) for a name
        that is too long; `ReadOnlyError` on a standby."""
        called = ahead.name_asked(name)
        if self.store is None:
            done = self._ahead.ahead_name(set_id, called)
        else:
            done = self.store.ahead_name(set_id, called)
        if not done:
            return None
        return {"named": set_id, "name": called, **self.prices_ahead_read()}

    def take_ahead_back(self, set_id: int, *, actor: str) -> str:
        """Takes a set back before its day, so that it never starts: `ahead.BACK`, or `ahead.STARTED` for
        one whose prices are on the menu already, or `ahead.UNKNOWN`. The menu is not changed either way.
        A set whose day has come is started first, as before the list is read: on its day there is nothing
        to take back (one that could not be started still waits, and can be). `ReadOnlyError` on a standby."""
        self.refresh(force=True)
        if self.store is None:
            return self._ahead.ahead_back(set_id, actor, self._now())
        return self.store.ahead_back(set_id, actor)

    def end_ahead(self, set_id: int, *, shown: object, expect: int, actor: str) -> dict[str, Any] | str:
        """Ends the prices of a stretch of days now, before their last day (docs/prices-ahead.md, "End
        holiday prices early"): the set of the prices that come back after it (`set_id`) is put on the
        menu then and there, as a save in the name of whoever asked (`actor`), in place of by itself on
        its day. It changes the menu's prices at a press, so nothing is put on the menu that the one who
        pressed did not see: `shown` is what their screen showed of the set (a list of `{kind, id,
        price}`) and `expect` the revision of the menu it showed them against.

        What the screen of the prices that wait reads afterwards (`prices_ahead_read`: the set waits no
        longer, and the stretch it ended is among what ran, with the day of the press as its last day),
        with the set (`ended`). `ahead.STARTED` for a set that is on the menu already (one whose day has
        come is started first, as before the list is read), `ahead.UNKNOWN` for one that was taken back
        or never was. `StaleMenu` where the menu was saved since `expect`, and `ahead.NotAsShown` where
        the set is another than was shown; refused (`ahead.Refused`) as `ahead.ended` refuses. Nothing is
        changed in any of these. `ReadOnlyError` on a standby, `ahead.CannotStart` where the menu's
        tables would not take the prices."""
        return self._ahead_now(set_id, "ended", ahead.ended, shown, expect, actor)

    def start_ahead(self, set_id: int, *, shown: object, expect: int, actor: str) -> dict[str, Any] | str:
        """Starts prices that wait for their first day now, before that day (docs/prices-ahead.md, "Start
        prices early"): the set (`set_id`) is put on the menu then and there, as a save in the name of
        whoever asked (`actor`), in place of by itself on its day. Like an early end (`end_ahead`) it
        changes the menu's prices at a press, and is held to the same: `shown` is what the screen showed
        of the set and `expect` the revision of the menu it showed them against.

        A set kept with a last day leaves its end behind as it does on its day: the prices the menu had,
        for the day after the last. That last day stays.

        What the screen reads afterwards, with the set (`started`); and everything `end_ahead` answers
        and raises where nothing is started, refused as `ahead.started_early` refuses."""
        return self._ahead_now(set_id, "started", ahead.started_early, shown, expect, actor)

    def _ahead_now(
        self,
        set_id: int,
        done: str,
        rule: Callable[[ahead.Kept, Definitions, object], None],
        shown: object,
        expect: int,
        actor: str,
    ) -> dict[str, Any] | str:
        """Starts a set that waits now, at a press (`end_ahead`, `start_ahead`): held to `rule` against the
        menu as it stands, put on the menu as a save by `actor`, and answered as the read is with the set
        under `done`."""
        self.refresh(force=True)
        today = ahead.service_day(self._now())

        def check(kept: ahead.Kept, defs: Definitions) -> None:
            rule(kept, defs, shown)

        def put(kept: ahead.Kept) -> int:
            # (a hub with no database: the menu is this one, and nobody saves it meanwhile)
            if expect != self.revision:
                raise StaleMenu(expect, self.revision)
            check(kept, self.defs)
            self.save(ahead.applied(self.defs, kept.prices), actor=actor)
            return self.revision

        def before(kept: ahead.Kept) -> list[dict[str, Any]]:
            # (asked ahead of `put`: what the menu has now for the prices of a stretch that starts)
            return ahead.before(self.defs, kept.prices)

        after: ahead.Kept | str
        if self.store is None:
            after = self._ahead.ahead_now(set_id, actor, self._now(), today, put, before)
        else:
            after = self.store.ahead_now(set_id, actor, today, self.defs.localizer, ahead.applied, check, expect)
        if isinstance(after, str):
            return after
        return {done: set_id, **self.prices_ahead_read()}

    def _start_ahead(self) -> bool:
        """Puts on the menu the prices kept for a day that has come: the day whose service is running, or
        one before it (a hub that was off that morning starts them when it is back). Each set is a save of
        its own, in the name of whoever kept it, the earliest day first. True when any was started.

        A set kept with a last day leaves its end behind as it starts: the prices the menu had, as a set
        for the day after the last (`ahead.before`, `MenuStore.ahead_start`). Where that day has come as
        well (a hub that was off for the whole stretch), it is started in the same look, after it.

        A set that cannot be put on the menu (what it holds does not read as prices, or the menu's tables
        would not take it) is written to the hub's log and tried again in a minute: the menu is still read
        and sold from as it stands, and the set can be taken back. On a standby nothing is written: the hub
        in charge starts them. A database that does not answer fails this look as it fails every look."""
        if time.monotonic() < self._ahead_after:
            return False
        try:
            day = ahead.service_day(self._now())
            if self.store is None:
                started = False
                while due := self._ahead.ahead_due(day):
                    one = due[0]
                    back = ahead.before(self.defs, one.prices) if one.last is not None else []
                    self.save(ahead.applied(self.defs, one.prices), actor=one.saved_by or "")
                    self._ahead.ahead_started(one.id, self._now(), self.revision, back)
                    started = True
                return started
            if not self.store.ahead_due(day):
                return False
            started = False
            while self.store.ahead_start(day, self.defs.localizer, ahead.applied) is not None:
                started = True
            return started
        except ReadOnlyError:
            self._ahead_after = time.monotonic() + self.AHEAD_AGAIN_SECONDS
            return False
        except (LookupError, ValueError, TypeError, ArithmeticError):
            # a set that does not read as prices, or that the menu's tables would not take
            # (`ahead.CannotStart`): the menu is sold from as it stands
            log.exception("the prices kept for a day could not be started; tried again in a minute")
            self._ahead_after = time.monotonic() + self.AHEAD_AGAIN_SECONDS
            return False

    def save(self, defs: Definitions, *, actor: str, expect: int | None = None) -> dict[str, int]:
        """Sell from `defs` from now on: stored (with the audit log) when there is a store, so every hub
        picks it up. `expect` refuses the save (StaleMenu) if someone else saved since that revision."""
        if self.store is None:
            if expect is not None and expect != self.revision:
                raise StaleMenu(expect, self.revision)
            engine = MenuEngine(defs, now=self._now)
            with self._counting:
                engine.availability = {
                    k: v for k, v in self.engine.availability.items() if k in defs.variants or k in defs.options
                }
                self.engine, self.revision = engine, self.revision + 1
            self._changed()
            return {"revision": self.revision}
        result = self.store.save(defs, actor=actor, expect=expect)
        self.refresh(force=True)
        return {
            "revision": result.revision,
            "inserted": result.inserted,
            "updated": result.updated,
            "deleted": result.deleted,
        }

    @property
    def defs(self) -> Definitions:
        return self.engine.defs

    # --- views ---------------------------------------------------------------------------------

    def menus(self, channel: str = "pos", locale: str = "en", at: datetime | None = None) -> list[dict[str, Any]]:
        """The menus open on a channel, as the apps show them. Asked for the present (no `at`), the answer is
        kept for the rest of the clock's second: told that the menu changed, every screen reads it in the
        same instant, and working it out takes a tenth of a second for this restaurant's menu, so twenty
        screens get the one answer worked out once (and the callers that come while it is being worked out
        wait for it rather than each starting their own). Shared: read it, never change it."""
        if at is not None:
            return self._menus(channel, locale, at)
        with self._keeping:
            still = self._picture()  # the menu as it stands now: the answer is of this one, and kept as its
            now = self._now().replace(microsecond=0)
            engine, changes = still.engine, still._changes
            kept = self._kept.get((channel, locale))
            if kept is not None and kept[0] is engine and kept[1] == changes and kept[2] == now:
                self._kept.move_to_end((channel, locale))
                return kept[3]
            answer = still._menus(channel, locale, None)
            self._kept[(channel, locale)] = (engine, changes, now, answer)
            self._kept.move_to_end((channel, locale))
            while len(self._kept) > KEPT_MOST:
                self._kept.popitem(last=False)  # the one nobody asked for the longest
            return answer

    def once[T](self, asked_for: Hashable, make: Callable[[MenuService], T]) -> T:
        """What `make` makes of the menu as it stands now, made once for everybody who asks for it while it
        stands so. `make` is handed this service holding on to that menu (`_picture`), and its answer is kept
        like the one of `menus`: until the menu changes (a save, an 86, a number left going down), and for
        the rest of the clock's second. For an answer that costs much: every dish at once (`details`) is
        half a second's work for this restaurant's menu, and every screen asks for it in the instant it
        hears of a save.

        The callers that come while it is being made wait for it, and take it though the clock's second
        moved on meanwhile: they asked in the second its making began in. Half a second's work mostly ends
        in another second than it began in, and each of twenty screens would make its own after all.
        Shared: read it, never change it."""
        asked = self._now().replace(microsecond=0)  # before the wait
        with self._making:
            still = self._picture()  # the menu as it stands now: the answer is of this one, and kept as its
            engine, changes = still.engine, still._changes
            kept = self._made.get(asked_for)
            if kept is not None and kept[0] is engine and kept[1] == changes and kept[2] >= asked:
                self._made.move_to_end(asked_for)
                return kept[3]  # type: ignore[no-any-return]
            begun = self._now().replace(microsecond=0)
            answer = make(still)
            self._made[asked_for] = (engine, changes, begun, answer)
            self._made.move_to_end(asked_for)
            while len(self._made) > KEPT_MOST:
                self._made.popitem(last=False)  # the one nobody asked for the longest
            return answer

    @_of_one_menu
    def _menus(self, channel: str, locale: str, at: datetime | None) -> list[dict[str, Any]]:
        return [
            {
                "menu": m.menu,
                "name": m.name,
                "priority": m.priority,
                "sections": [self._section(s, locale) for s in m.sections],
            }
            for m in self.engine.menu_for(channel, at, locale)
        ]

    def _section(self, section: ResolvedSection, locale: str) -> dict[str, Any]:
        return {
            "section_id": section.section_id,
            "name": section.name,
            "second_name": self._section_second_name(section.section_id, locale),
            "color": self._section_color(section.section_id),
            "entries": [
                {
                    "entry_id": e.entry_id,
                    "number": e.number,
                    "item": e.item,
                    "name": e.name,
                    "second_name": self._second_name(e.item, locale),
                    "kitchen_name": self._kitchen_name(e.item),
                    "variants": [_plain(asdict(v)) for v in e.variants],
                    "contains": list(e.contains),
                    "tags": list(e.tags),
                    "has_options": bool(self.defs.attachments_for(e.item)),
                    "needs_choice": self._needs_choice(e),
                    # what it is taxed as (its own class, its category's, or food): a dish with nothing to
                    # ask is rung with one tap and its detail never read, so the tile is where a screen
                    # learns it for its own total before the hub has priced the line
                    "tax_class": self.defs.inherited(self.defs.items[e.item], "tax_class"),
                    # a dish whose price, or name and price, are typed when it is rung; said only for those
                    **self._asks(e.item),
                    # the dishes a screen suggests once this one is rung; said only for a dish that has any
                    **self._goes_with(e.item),
                    # the course it is served in, its own or its category's; said only for a dish that has one
                    **self._course(e.item),
                }
                for e in section.entries
            ],
            "sections": [self._section(s, locale) for s in section.sections],
        }

    def _section_color(self, section_id: str) -> str | None:
        """The POS tile colour set on the section (`display.color`, #RRGGBB), or None for the app's palette."""
        section = self.defs.sections.get(section_id)
        color = section.display.get("color") if section is not None else None
        return str(color) if color else None

    def _asks(self, item_code: str) -> dict[str, bool]:
        """What a screen has to ask for when this dish is rung, beyond its choices: `asks_price`, and
        `asks_name` for an off-menu dish. Empty for every other dish."""
        item = self.defs.items[item_code]
        return {
            **({"asks_price": True} if item.asks_price else {}),
            **({"asks_name": True} if item.asks_name else {}),
        }

    def _goes_with(self, item_code: str) -> dict[str, list[str]]:
        """The dishes a screen suggests once this one is rung (`Item.goes_with`), by item code in the order
        the manager put them: only dishes still on sale. Which of them is on a menu open right now, and not
        sold out, is the screen's to see: it shows a suggestion as that dish's own tile. Empty for a dish
        that suggests nothing, so the menu reads as it always did."""
        items = self.defs.items
        codes = [c for c in items[item_code].goes_with if c in items and items[c].active]
        return {"goes_with": codes} if codes else {}

    def _course(self, item_code: str) -> dict[str, str]:
        """The course a dish is served in (docs/own-course.md), as a screen is told it: the dish's own, else
        its category's, else that of the nearest category above (`Definitions.inherited`). It is the id of
        one of the location's courses as the menu editor set it; whether the location still serves that
        course is the screen's to see, which holds the courses. Empty for a dish nobody said one for, so the
        menu reads as it always did."""
        course = self.course_of(item_code)
        return {"course": course} if course else {}

    def course_of(self, item_code: str | None) -> str | None:
        """The course the menu serves this dish in, or None: nobody said, or there is no such dish."""
        defs = self.defs  # one menu for both looks, whatever a save exchanges meanwhile
        item = defs.items.get(item_code or "")
        named = defs.inherited(item, "course") if item is not None else None
        return named if isinstance(named, str) and named else None

    @_of_one_menu
    def courses_dishes(self, courses: Collection[str]) -> bool:
        """Whether the menu sends a dish that is on sale to one of these courses (`courses`: the ids of the
        courses the location serves). The location's coursing says it to the screens (`by_dish`), which
        then let each dish go to its own course."""
        held = set(courses)
        return bool(held) and any(self.course_of(item.code) in held for item in self.defs.items.values() if item.active)

    def _needs_choice(self, entry: ResolvedEntry) -> bool:
        """Whether a tap on this dish has to ask something before it can go on the check: a size, a
        required group with no default (or whose default is sold out: the white rice the dish comes with),
        or its price. The tile shows its customize mark only then."""
        if self.defs.items[entry.item].asks_price:
            return True
        if len([v for v in entry.variants if v.status == "available"]) > 1:
            return True
        for group, overrides in self.defs.attachments_for(entry.item):
            min_select = overrides.get("min", group.min_select)
            if min_select <= 0:
                continue
            hidden = set(overrides.get("hidden", ()))
            options = [
                o
                for o in self.defs.options_of(group.code)
                if o.active and o.code not in hidden and self.engine.choice_status(o) == "available"
            ]
            default = overrides.get("default")
            # the engine fills in one default per group (`_apply_group`), so one default answers a group of one
            has_default = any(o.code == default for o in options) if default else any(o.is_default for o in options)
            if min_select > (1 if has_default else 0):
                return True
        return False

    def _second_name(self, item_code: str, locale: str) -> str | None:
        """The other language on the button: Chinese under an English name, English under a Chinese one."""
        names = self.defs.items[item_code].names
        other = "en" if locale.startswith("zh") else "zh"
        return names.get(other)

    def _section_second_name(self, section_id: str, locale: str) -> str | None:
        """A category's name in the other language, as a dish has one ([_second_name]): a screen whose person
        reads Chinese puts it on the category's button. None where the menu holds no such name."""
        section = self.defs.sections.get(section_id)
        if section is None:
            return None
        other = "en" if locale.startswith("zh") else "zh"
        return section.names.get(other) or None

    def _kitchen_name(self, item_code: str) -> str | None:
        """What the dish's ticket calls it when that is not its name, both languages of it (`腰果蝦 SHMP
        CASHEW r`): the screens' search finds a dish by it too."""
        return kitchen_names.together(self.defs.items[item_code].names) or None

    @_of_one_menu
    def item(self, item_id: str, entry_id: str | None = None, locale: str = "en") -> dict[str, Any]:
        detail = self.engine.item_detail(item_id, entry_id, locale=locale)
        out: dict[str, Any] = _plain(asdict(detail))
        out["second_name"] = self._second_name(item_id, locale)
        out.update(self._asks(item_id))
        out.update(self._course(item_id))
        return out

    @_of_one_menu
    def details(self, channel: str = "pos", locale: str = "en", at: datetime | None = None) -> list[dict[str, Any]]:
        """`item` for every entry on the menus open now, each with its `entry_id`: what a terminal keeps on
        disk so a dish with choices can still be configured when no backend answers (ADR 6)."""
        out: list[dict[str, Any]] = []
        seen: set[tuple[str, str]] = set()

        def walk(sections: list[dict[str, Any]]) -> None:
            for section in sections:
                for entry in section["entries"]:
                    key = (entry["item"], entry["entry_id"])
                    if key in seen:
                        continue
                    seen.add(key)
                    out.append({**self.item(entry["item"], entry["entry_id"], locale), "entry_id": entry["entry_id"]})
                walk(section["sections"])

        for menu in self.menus(channel, locale, at):
            walk(menu["sections"])
        return out

    @_of_one_menu
    def search(self, query: str, channel: str = "pos", locale: str = "en") -> list[dict[str, Any]]:
        return [asdict(h) for h in self.engine.search(query, channel, locale=locale)]

    @_of_one_menu
    def eighty_sixed(self) -> list[dict[str, Any]]:
        """The 86 board (`Board.board_rows`): what is out first, then the fewest left."""
        return self.engine.board_rows()

    @_of_one_menu
    def word_choices(self, locale: str = "en") -> list[dict[str, Any]]:
        """Every choice that is only a word, as the 86 board has it (`Board.word_choices`)."""
        return self.engine.word_choices(locale)

    # --- pricing -------------------------------------------------------------------------------

    @_of_one_menu
    def resolve(self, request: Mapping[str, Any], at: datetime | None = None) -> ResolvedLine:
        return self.engine.resolve(request_from(request), at)

    def _modifier_label(self, m: ResolvedModifier) -> str:
        """What the check shows for a choice: the option's name, with its instruction in front (NO Add shrimp)."""
        option = self.defs.options.get(m.option_id)
        if option is None:
            return str(m.kitchen_label)
        name = self.defs.localizer.text(self.defs.option_names(option), "en")
        name = f"{PREFIXES[m.prefix]} {name}" if m.prefix else name
        return f"{m.qty}x {name}" if m.qty > 1 else name  # two of the same choice: "2x Chicken fingers"

    def _check_rows(
        self, line: ResolvedLine, depth: int = 0, costs: list[str | None] | None = None
    ) -> list[dict[str, Any]]:
        """The choices on a line as the check lists them, each with what it adds for one of the dish. A choice
        that is a dish (a slot: the soup with a lunch special, each roll of a maki combination) is a row at
        this depth with the slot's price, and that dish's own choices follow one level deeper, so the check
        reads dish, choice, the choice's choices, each on its own line.

        `costs`, where a list is given, is filled in step with the rows: what each choice adds to what the
        dish costs to make (`_option_cost`), None for a choice whose option has no cost typed and for a
        note. It is kept beside the rows, never in them: the rows go to the screens."""
        rows: list[dict[str, Any]] = []
        slots = {c.option_id: c for c in line.children if c.origin == "slot" and c.option_id}
        for m in flatten_modifiers(line.modifiers):
            child = slots.get(m.option_id)
            rows.append(
                {
                    "group_id": m.group_id,
                    "option_id": m.option_id,
                    "qty": m.qty,
                    "label": self._modifier_label(m),
                    "kitchen_label": str(m.kitchen_label),
                    "prefix": m.prefix,
                    # a slot's price is on its dish (the child line); a plain choice carries its own delta
                    "price": str(money(child.unit_price * child.qty if child is not None else m.price_delta)),
                    "defaulted": m.defaulted,
                    "depth": depth,
                }
            )
            if costs is not None:
                costs.append(self._option_cost(m.option_id, m.qty, m.prefix))
            if child is not None:
                rows.extend(self._check_rows(child, depth + 1, costs))
                if child.notes:
                    if costs is not None:
                        costs.append(None)
                    # the kitchen note on that dish, read under it like one of its choices
                    rows.append(
                        {
                            "group_id": m.group_id,
                            "option_id": m.option_id,
                            "qty": 1,
                            "label": child.notes,
                            "kitchen_label": child.notes,
                            "prefix": None,
                            "price": "0.00",
                            "defaulted": False,
                            "depth": depth + 1,
                            "note": True,
                        }
                    )
        return rows

    def _typed(self, line: ResolvedLine) -> dict[str, Any]:
        """What the line keeps of a typed price and name, once the engine took them: empty for a dish with
        a price of its own, and while what was typed is refused."""
        if line.price_source != "typed":
            return {}
        variant = self.defs.variants.get(line.variant_id)
        item = self.defs.items.get(variant.item) if variant is not None else None
        if item is None:
            return {}
        out: dict[str, Any] = {
            "price": str(line.unit_price),
            "menu_name": self.defs.localizer.text(item.names, "en"),
        }
        if item.asks_name and dict(line.names) != dict(item.names):
            out["name"] = line.names.get("en", "")
        return out

    def _cost(self, line: ResolvedLine, variant: Variant | None) -> tuple[Decimal | None, bool]:
        """What one of this dish costs to make, or None where the menu cannot say; and whether that is its
        recipe's figure. The figure typed for its size (`Variant.cost`) where there is one: the owner's own
        word, which stands in for a recipe and counts over one. It is the dish as it comes: what a choice
        adds to the cost is kept beside it (`_option_cost`), and a dish chosen inside it adds none of its
        own. With nothing typed, what its recipe comes to where it has one that comes to anything, its
        choices in it (the menu engine's figure, from the ingredients). A dish with no recipe and nothing
        typed has no cost, whatever a choice on it is made of: the shrimp added is not what the dish costs."""
        typed = variant.cost if variant is not None else None
        if typed is not None:
            return money(typed), False
        if line.snapshot.recipe_version is None:
            return None, False
        return (money(line.cost), True) if line.cost > 0 else (None, False)

    def _option_cost(self, option_id: str | None, qty: int, word: str | None) -> str | None:
        """What a choice adds to what one of its dish costs to make: the cost typed for its option
        (`Option.cost`, one portion) for as many portions as the choice puts on the dish (`portions`: none
        where it is left off, twice where Extra). None where nothing is typed for the option: the dish then
        costs what it costs as it comes. A choice that is a dish goes by what is typed on the option, not
        by what the dish costs when it is rung by itself."""
        option = self.defs.options.get(option_id) if option_id else None
        if option is None or option.cost is None or option.cost < 0:
            return None
        return str(money(option.cost * portions(qty, word)))

    @_of_one_menu
    def priced(self, request: Mapping[str, Any], at: datetime | None = None) -> dict[str, Any]:
        """The snapshot an order line keeps: names, the price of one, tax class, kitchen lines, problems, and
        what one costs to make where the menu says it (`cost`, never sent to a screen)."""
        line = self.resolve(request, at)
        loc = self.defs.localizer
        problems = [asdict(p) for p in all_problems(line)]
        name = loc.text(line.names, "en")
        variant = self.defs.variants.get(line.variant_id)
        if variant is not None and len(self.defs.variants_of(variant.item)) > 1:
            name = f"{name} ({loc.text(line.variant_names, 'en')})"
        option_costs: list[str | None] = []
        rows = self._check_rows(line, costs=option_costs)
        cost, of_recipe = self._cost(line, variant)
        if of_recipe:
            # a recipe's figure has what the choices are made of in it: none of them adds any more
            option_costs = [None if row.get("note") else "0.00" for row in rows]
        return {
            "item": variant.item if variant is not None else None,
            "variant_id": line.variant_id,
            "entry_id": line.menu_entry_id,
            "names": dict(line.names),
            "variant_names": dict(line.variant_names),
            "name": name,
            "unit_price": str(line.line_total),
            "tax_class": line.tax_class,
            "modifiers": rows,
            "kitchen": [
                {
                    "station": k.station,
                    "qty": k.qty,
                    "text": str(k.text),
                    "label": _label(k.text),
                    "labels": [str(text) for text in k.labels],
                    "depths": list(k.depths),
                    "header": None if k.header is None else str(k.header),
                    "note": k.note,
                    # where each of `labels` is left off the ticket; not there when nothing is hidden anywhere
                    **({"hidden": [list(off) for off in k.hidden]} if k.hidden else {}),
                    # what a ticket prints another way instead; not there for a dish with no Chinese name
                    **({ALONE: told} if (told := _alone(k)) else {}),
                }
                for k in line.kitchen_lines
            ],
            "contains": sorted(line.allergens.contains),
            # What was typed when the dish was rung: its price, and its name for an off-menu dish. `menu_name`
            # is what the menu calls the dish itself ("Open Food"), for the reports.
            **({"typed": typed} if (typed := self._typed(line)) else {}),
            # What one of this line takes off the numbers left, when it is more than one of its own dish.
            **({"uses": uses} if len(uses := _uses(line)) > 1 else {}),
            # What one of it costs to make (docs/cost-per-dish.md), kept with the dish as it was sold: a cost
            # typed or changed later moves no sale that is made. Only on a dish that has one. For the reports
            # alone: the hub leaves it out of every order and every price it answers a screen with
            # (`pos.sync.oplog.without_cost`).
            **({COST: str(cost)} if cost is not None else {}),
            # What each choice on it adds to that cost, in step with `modifiers` (docs/cost-per-dish.md, "What
            # an option costs"): kept like the dish's own, and like it never sent to a screen. Only where a
            # choice has one.
            **({OPTION_COSTS: option_costs} if any(one is not None for one in option_costs) else {}),
            "problems": problems,
            "snapshot": {
                "recipe_version": line.snapshot.recipe_version,
                "resolved_at": line.snapshot.resolved_at.isoformat(),
                "engine_version": line.snapshot.engine_version,
            },
        }
