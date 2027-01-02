"""The menu in PostgreSQL: the menu engine's definitions as the design's schema, with an audit log.

`MenuStore.load()` reads every table into a `Definitions`, which is what the engine resolves against;
`MenuStore.save(defs)` writes a whole `Definitions` back. It compares each row with what is stored, so a
save touches only the rows that changed, keeps every row's id, and writes one audit entry per insert,
update and delete. The latest audit id is the menu's revision: terminals and other hubs compare it to
know when to reload.

The tables follow "Schema sketch" in the Menu Engine Design. Three columns are added: `code` on
`menu_section`, `menu_entry` and `recipe_component` (the in-memory ids, e.g. "dinner/chefs",
"dinner:87"), plus `station_id` and `routes_to_id` on `modifier_option`, `defaults`/`locked` on `recipe_component`,
and `source_category_id` (a group whose options are a category's dishes) and `hidden_station_ids` (the stations
whose tickets leave the group's choices off; NULL while nobody has said) on `modifier_group`, which the engine
already has. One table is added, `option_word`: what each one-tap word on a choice (Extra, On the side, Light)
charges at this location, as times the option's price, with `word_factors` on `modifier_group` for a group
that charges otherwise (NULL: as the location). A hub creates the tables on start, like the order log, and
adds a column a table gained since.
"""

from __future__ import annotations

import json
import uuid
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass
from datetime import UTC, date, datetime
from decimal import Decimal
from typing import Any, cast

from psycopg import errors
from psycopg.rows import dict_row
from psycopg.types.json import Jsonb

from .. import db
from . import history_rows, kitchen_names
from .ahead import EARLY, Add, CannotStart, Change, Kept, applied, last_after
from .ahead import before as prices_before
from .ahead_rows import WAITS as _WAITS
from .ahead_rows import keep_end as _keep_end
from .ahead_rows import kept as _kept
from .ahead_rows import waiting as _waiting
from .defs import (
    Allergen,
    AllergenDecl,
    AllergenOverride,
    Attachment,
    Availability,
    Category,
    Component,
    ComponentOverride,
    Definitions,
    Effect,
    Entry,
    Group,
    Ingredient,
    Item,
    Localizer,
    Menu,
    Option,
    ReadOnlyError,
    Recipe,
    Section,
    StaleMenu,
    Station,
    Unit,
    Variant,
    Word,
)
from .price_rows import ENDS, PRICES

# audit_log.row_id is text rather than the sketch's uuid: unit and allergen rows are keyed by their code.


@dataclass(frozen=True)
class SaveResult:
    revision: int
    inserted: int
    updated: int
    deleted: int

    @property
    def changed(self) -> int:
        return self.inserted + self.updated + self.deleted


def _revision(conn: Any) -> int:
    """The id of the last change to any definition, as this connection sees it; 0 for an empty menu."""
    row = conn.execute("SELECT COALESCE(MAX(id), 0) AS rev FROM audit_log").fetchone()
    return int(row["rev"]) if row else 0


class _Ids:
    """In-memory code <-> row id, per table, filled as tables are written or read."""

    def __init__(self) -> None:
        self.by_code: dict[str, dict[str, Any]] = {}
        self.by_id: dict[str, dict[Any, str]] = {}

    def put(self, table: str, code: str, row_id: Any) -> None:
        self.by_code.setdefault(table, {})[code] = row_id
        self.by_id.setdefault(table, {})[row_id] = code

    def id(self, table: str, code: str | None) -> Any:
        if code is None:
            return None
        try:
            return self.by_code[table][code]
        except KeyError:
            raise ValueError(f"{table} {code!r} does not exist") from None

    def code(self, table: str, row_id: Any) -> str | None:
        return None if row_id is None else self.by_id.get(table, {}).get(row_id)

    def known(self, table: str, row_id: Any) -> str:
        """`code`, of a row another row cannot be without: its own id, or what a column that takes no null
        points at. The menu is read as one picture of the database, in which what is pointed at is there, so
        it is read as a code. Nothing is asked that `code` does not ask: a pointer to nothing, which only a
        damaged database holds, reads as it always did."""
        return cast(str, self.code(table, row_id))


@dataclass(frozen=True)
class _Table:
    """One table: the columns that identify a row without its id, and whether it has a uuid id."""

    name: str
    key: tuple[str, ...]
    uuid_id: bool = True
    pk: tuple[str, ...] = ("id",)


TABLES = {
    t.name: t
    for t in (
        _Table("unit", ("code",), uuid_id=False, pk=("code",)),
        _Table("allergen", ("code",), uuid_id=False, pk=("code",)),
        _Table("station", ("code",)),
        _Table("category", ("code",)),
        _Table("item", ("code",)),
        _Table("item_variant", ("item_id", "code")),
        _Table("modifier_group", ("code",)),
        _Table("option_word", ("code",), uuid_id=False, pk=("code",)),
        _Table("modifier_option", ("group_id", "code")),
        _Table("modifier_attachment", ("owner_kind", "owner_id", "group_id")),
        _Table("menu", ("code",)),
        _Table("menu_section", ("menu_id", "code")),
        _Table("menu_entry", ("menu_id", "code")),
        _Table("ingredient", ("code",)),
        _Table(
            "ingredient_allergen",
            ("ingredient_id", "allergen_code"),
            uuid_id=False,
            pk=("ingredient_id", "allergen_code"),
        ),
        _Table("item_allergen_override", ("owner_kind", "owner_id", "allergen_code")),
        _Table("recipe", ("owner_kind", "owner_id", "version")),
        _Table("recipe_component", ("recipe_id", "code")),
    )
}
ORDER = list(TABLES)  # parents before children; deletes run in reverse


class MenuStore:
    def __init__(self, dsn: str) -> None:
        self._pool = db.pool(dsn, row_factory=dict_row)  # which made the tables (pos.migrations)

    @property
    def role(self) -> str:
        with self._pool.connection() as conn:
            row = conn.execute("SELECT pg_is_in_recovery() AS standby").fetchone()
        return "replica" if row and row["standby"] else "primary"

    def close(self) -> None:
        self._pool.close()

    def revision(self) -> int:
        """The id of the last change to any definition; 0 for an empty menu."""
        with self._pool.connection() as conn:
            return _revision(conn)

    def marks(self) -> tuple[int, str]:
        """The revision, and a mark of the 86 board that moves when anything on it does (a dish 86'd or
        brought back, a number left that went down): what a hub looks at every couple of seconds to know
        whether to read either again. One question of the database for both."""
        with self._pool.connection() as conn:
            row = conn.execute(
                """SELECT (SELECT COALESCE(MAX(id), 0) FROM audit_log) AS rev,
                          (SELECT COALESCE(md5(string_agg(a::text, '|' ORDER BY a.target_id)), '')
                           FROM availability_state a) AS board"""
            ).fetchone()
        return (int(row["rev"]), str(row["board"])) if row else (0, "")

    def is_empty(self) -> bool:
        with self._pool.connection() as conn:
            return conn.execute("SELECT 1 FROM item LIMIT 1").fetchone() is None

    # --- reading --------------------------------------------------------------------------------

    def load(self, localizer: Localizer | None = None) -> Definitions:
        """The menu as it stands at one moment. It is some thirty tables read one after another: read as
        each stood when its turn came, a save that landed in between gave a menu that never was (the dishes
        of before it with the sizes and prices of after). One picture of the database for all of them, which
        a standby gives as well."""
        with self._pool.connection() as conn, conn.transaction():
            conn.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY")
            rows = {name: _all(conn, name) for name in ORDER}
        return _definitions(rows, localizer)

    def availability(self) -> dict[str, Availability]:
        """The 86 board: sold-out or hidden variants and options, and the dishes with a number left, by their
        in-memory ids."""
        with self._pool.connection() as conn:
            states = conn.execute("SELECT * FROM availability_state").fetchall()
            ids = _target_codes(conn)
        out = {}
        for s in states:
            target = ids.get(s["target_id"])
            if target is not None:
                out[target] = Availability(
                    target,
                    s["status"],
                    s["until"],
                    s["reason"],
                    s["set_by"],
                    s["set_at"],
                    s.get("remaining"),  # a standby reads the row before the new columns reach it
                    s.get("total"),
                )
        return out

    def set_availability(self, state: Availability | None, target: str) -> None:
        """Store one 86 change (`None` = back to available)."""
        self.set_availabilities({target: state})

    def set_availabilities(self, states: Mapping[str, Availability | None]) -> None:
        """Store 86 changes, by what they are of (`None` = back to available), in one transaction: all of
        them or none. A dish with a number left is kept as an available row that carries the number.
        `ReadOnlyError` on a standby."""
        try:
            self._set_availabilities(states)
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("the menu's database is a standby") from err

    def _set_availabilities(self, states: Mapping[str, Availability | None]) -> None:
        with self._pool.connection() as conn, conn.transaction():
            row_ids = _target_ids(conn)
            for target, state in states.items():
                row_id = row_ids.get(target)
                if row_id is None:
                    raise ValueError(f"no variant or option {target!r}")
                if state is None or (state.status == "available" and state.remaining is None):
                    conn.execute("DELETE FROM availability_state WHERE target_id = %s", (row_id,))
                    continue
                conn.execute(
                    """INSERT INTO availability_state
                         (target_id, status, until, reason, set_by, set_at, remaining, total)
                       VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
                       ON CONFLICT (target_id) DO UPDATE SET status = EXCLUDED.status, until = EXCLUDED.until,
                       reason = EXCLUDED.reason, set_by = EXCLUDED.set_by, set_at = EXCLUDED.set_at,
                       remaining = EXCLUDED.remaining, total = EXCLUDED.total""",
                    (
                        row_id,
                        state.status,
                        state.until,
                        state.reason,
                        state.set_by,
                        state.set_at or datetime.now(UTC),
                        state.remaining,
                        state.total,
                    ),
                )

    # --- writing --------------------------------------------------------------------------------

    def save(self, defs: Definitions, *, actor: str | None = None, expect: int | None = None) -> SaveResult:
        """Make the stored menu equal `defs`, in one transaction: rows are inserted, updated or deleted
        only where they differ, ids are kept, and each change is written to the audit log. With `expect`,
        the save is refused (StaleMenu) unless the menu is still at that revision. `ReadOnlyError` on a
        standby."""
        _check_ids(defs)
        try:
            return self._save(defs, actor, expect)
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("the menu's database is a standby") from err
        except (errors.DataError, errors.IntegrityError) as err:
            # a whole number or a measure wider than its column, a word its column does not list: undone with
            # its transaction, and said as the error the editor's door answers in words (`menu_problems`,
            # `store`). The editor was answered 500 (the audit of 2026-12-24, third batch).
            said = (err.diag.message_primary or "it does not fit the menu's tables")[:200]
            raise ValueError(f"the menu's database would not keep it: {said}") from err

    def _save(self, defs: Definitions, actor: str | None, expect: int | None) -> SaveResult:
        with self._pool.connection() as conn, conn.transaction():
            conn.execute("SET CONSTRAINTS ALL DEFERRED")
            conn.execute("SELECT pg_advisory_xact_lock(7032)")  # one menu writer at a time
            if expect is not None:
                current = _revision(conn)
                if current != expect:
                    raise StaleMenu(expect, current)
            existing = {name: conn.execute(f"SELECT * FROM {name}").fetchall() for name in ORDER}  # noqa: S608
            return _write(conn, existing, defs, actor)

    def audit(self, limit: int = 50) -> list[dict[str, Any]]:
        """The latest changes, newest first."""
        with self._pool.connection() as conn:
            return conn.execute("SELECT * FROM audit_log ORDER BY id DESC LIMIT %s", (limit,)).fetchall()

    def history(self, saves: int, before: int | None = None) -> tuple[list[dict[str, Any]], dict[str, Any]]:
        """The rows of the last `saves` saves (before the one of the number `before`), and what everything they
        name is called: what `pos.menu.history.told` says in words."""
        with self._pool.connection() as conn:
            return history_rows.read(conn, saves, before)

    def price_rows(self, saves: int = 20) -> list[dict[str, Any]]:
        """The rows of the last `saves` saves that changed a price (`pos.menu.price_changes`), newest save
        first: what a size sells for (`kind` "size"), what an option adds or sets ("option"), or a price a menu
        has of its own for a size ("menu", with the `menu` and the dish's place on it, `entry`). Each says
        when and by whom, the code its dish or its group has now (`owner`; None for one that is gone since),
        its own code and names as the save left them, and the price before (`was`) and after (`now`). Every
        row of one save has one `at`: a save is one transaction. A save that changed no price is not one of
        them, and neither is a row that is new or gone: it has no price before, or none after. Nor is an
        option whose number nobody is charged (one that is free, or takes its price from a dish), or one
        whose way of pricing the save changed: what it was free at and what it adds are not one price."""
        with self._pool.connection() as conn:
            return conn.execute(PRICES, (saves,)).fetchall()

    # --- new prices that start on a day (pos.menu.ahead, docs/prices-ahead.md) -----------------

    def ahead_keep(
        self,
        day: date,
        by: str | None,
        rows: Sequence[Mapping[str, Any]],
        *,
        check: Callable[[Sequence[Kept]], None],
        expect: int | None = None,
        last: date | None = None,
        name: str | None = None,
    ) -> Kept:
        """Keeps new prices for a day, and with `last` for the days up to that one: the prices from before
        come back the day after it (`ahead_start` keeps them when these start). With `name` they are
        called that from now on (`pos.menu.ahead.name_asked`). Nothing of the menu
        changes. Under the menu's lock, so that what `check` holds against the sets that wait
        (`pos.menu.ahead.free_of`) still holds when this one is written: two that come at once are weighed
        one after the other. With `expect`, refused (StaleMenu) unless the menu is still at that revision,
        as a save is. `ReadOnlyError` on a standby."""
        try:
            with self._pool.connection() as conn, conn.transaction():
                conn.execute("SELECT pg_advisory_xact_lock(7032)")
                if expect is not None:
                    current = _revision(conn)
                    if current != expect:
                        raise StaleMenu(expect, current)
                check(_waiting(conn))
                # (a set with no last day and no name is written as it always was: its row names no column
                # of a stretch and none of a name, so a table those steps have not reached takes it)
                more = {"ends_on": last, "name": name}
                columns = ["starts_on", "saved_by", "prices", *(column for column in more if more[column] is not None)]
                values = [day, by, Jsonb([dict(one) for one in rows]), *(v for v in more.values() if v is not None)]
                row = conn.execute(
                    f"INSERT INTO prices_ahead ({', '.join(columns)})"  # noqa: S608  (the names above)
                    f" VALUES ({', '.join(['%s'] * len(columns))}) RETURNING *",
                    values,
                ).fetchone()
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("the menu's database is a standby") from err
        return _kept(cast(dict[str, Any], row))

    def ahead_waiting(self) -> list[Kept]:
        """The sets that wait for their day, the soonest day first and of one day the first kept first.
        None on a database the table has not reached (a standby whose primary has not been updated yet)."""
        try:
            with self._pool.connection() as conn:
                return _waiting(conn)
        except errors.UndefinedTable:
            return []

    def ahead_ran(self, today: date, most: int) -> list[Kept]:
        """The sets kept for a stretch of days whose days are over: they started, and their last day is
        before `today`, or it is `today` and their prices were ended at a press (`ahead_now`: the prices
        from before are on the menu again). The latest first, `most` at the most. A set with no last day
        is none of them, nor the prices that come back after one (they have no last day). None on a
        database the table or the columns of a stretch have not reached."""
        try:
            with self._pool.connection() as conn:
                rows = conn.execute(
                    """
                    SELECT * FROM prices_ahead ran
                     WHERE started_at IS NOT NULL
                       AND (ends_on < %s
                            OR (ends_on = %s
                                AND EXISTS (SELECT 1 FROM prices_ahead back
                                             WHERE back.back_of = ran.id AND back.started_at IS NOT NULL)))
                     ORDER BY starts_on DESC, id DESC LIMIT %s
                    """,
                    (today, today, most),
                ).fetchall()
        except (errors.UndefinedTable, errors.UndefinedColumn):
            return []
        return [_kept(row) for row in rows]

    def ahead_due(self, day: date) -> bool:
        """Whether a set waits whose day is `day` or before: what a hub asks at every look for news."""
        try:
            with self._pool.connection() as conn:
                found = conn.execute(f"SELECT 1 FROM prices_ahead WHERE {_WAITS} AND starts_on <= %s LIMIT 1", (day,))
                return found.fetchone() is not None
        except errors.UndefinedTable:
            return False

    def ahead_start(
        self,
        day: date,
        localizer: Localizer | None,
        apply: Callable[[Definitions, Sequence[Mapping[str, Any]]], Definitions],
    ) -> Kept | None:
        """Starts the first set whose day has come (the earliest day, and of one day the first kept): its
        prices are put on the menu as a save of the menu, in the name of whoever kept them, and the set is
        written down as started, all in one transaction. So a set is on the menu and no longer waits, or
        waits and is not on the menu; two hubs that look at once start it once (the menu's lock), and one
        taken back in that moment is taken back or started, never both. `apply` makes the menu with the
        prices on it (`pos.menu.ahead.applied`) from the menu read under the lock.

        A set kept with a last day has its end kept in the same transaction: the prices the menu had under
        the lock for what the start changes (`pos.menu.ahead.before`), as a set of its own for the day after
        the last, in the name of whoever kept the stretch and as of when they kept it. It waits like every
        set (listed, changed, taken back, started on its day), and says what it ends (`back_of`,
        `back_from`). Where the start changes nothing, there is nothing to put back and no such set. So the
        prices of a stretch are on the menu with their end waiting, or neither.

        One set a call, so each start is a save of its own: every row a save writes to the log carries the
        moment its transaction began, and that moment is what tells one save from the next
        (`price_rows`). The set that was started, or None when none is due. `ReadOnlyError` on a standby:
        the hub in charge starts them."""
        try:
            with self._pool.connection() as conn, conn.transaction():
                conn.execute("SET CONSTRAINTS ALL DEFERRED")
                conn.execute("SELECT pg_advisory_xact_lock(7032)")  # the menu's writer
                row = conn.execute(
                    f"SELECT * FROM prices_ahead WHERE {_WAITS} AND starts_on <= %s"  # noqa: S608
                    " ORDER BY starts_on, id LIMIT 1 FOR UPDATE",
                    (day,),
                ).fetchone()
                if row is None:
                    return None
                one = _kept(row)
                existing = {name: conn.execute(f"SELECT * FROM {name}").fetchall() for name in ORDER}  # noqa: S608
                defs = _definitions(existing, localizer)
                back = prices_before(defs, one.prices) if one.last is not None else []
                saved = _write(conn, existing, apply(defs, one.prices), one.saved_by)
                conn.execute(
                    "UPDATE prices_ahead SET started_at = now(), started_save = %s WHERE id = %s",
                    (saved.revision if saved.changed else None, one.id),
                )
                _keep_end(conn, one, back, one.day)
                return one
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("the menu's database is a standby") from err
        except (errors.DataError, errors.IntegrityError) as err:
            # what the set holds does not fit the menu's tables: undone with its transaction, and said as
            # the one error a hub goes on selling through (`MenuService._start_ahead`)
            raise CannotStart(f"the prices kept for {day} could not be written: {err}") from err

    def ahead_now(
        self,
        set_id: int,
        by: str | None,
        today: date,
        localizer: Localizer | None,
        apply: Callable[[Definitions, Sequence[Mapping[str, Any]]], Definitions],
        check: Callable[[Kept, Definitions], None],
        expect: int,
    ) -> Kept | str:
        """Starts a set that waits now, at a press, in place of on its day: prices that come back, which
        is the end of a stretch of days before its last day (docs/prices-ahead.md, "End holiday prices
        early"), or prices that wait for their first day ("Start prices early"). Its prices are put on the
        menu as a save in the name of whoever pressed (`by`), and the set is written down as started, in
        one transaction under the menu's lock, as the day's own start is (`ahead_start`): so it is on the
        menu and waits no longer, or waits and is not on the menu, and a set that the day starts, somebody
        changes or takes back in that moment is one or the other, never both.

        Before anything is written the menu must still be at `expect` (the revision the screen that asks
        showed the prices against; StaleMenu where a save came since), and `check` holds the set against
        the menu read under the lock (`pos.menu.ahead.ended`, `started_early`: what it raises is not
        written). `apply` makes the menu with the prices on it (`pos.menu.ahead.applied`).

        The set says what was done in its changes: the day it was kept for and `today`, who pressed and
        when, and that it was early (`pos.menu.ahead.EARLY`). `today` is its day from now on. The stretch
        that prices that come back end has `today` as its last day where that is before the one it had: a
        stretch never says a last day after the day its prices ended. (One whose end had been moved past
        its last day keeps that day, as it does when its end comes by itself.) A set that waited for its
        first day and has a last day has its end kept in the same transaction, as the day's own start
        keeps it: the prices the menu had under the lock, for the day after the last, saying `today` as
        the day the stretch began.

        The set as it stands afterwards, `started` for one that is on the menu already, `unknown` for one
        that was taken back or never was. `ReadOnlyError` on a standby; `CannotStart` where the menu's
        tables would not take what the set holds, with everything undone."""
        try:
            with self._pool.connection() as conn, conn.transaction():
                conn.execute("SET CONSTRAINTS ALL DEFERRED")
                conn.execute("SELECT pg_advisory_xact_lock(7032)")  # the menu's writer
                row = conn.execute("SELECT * FROM prices_ahead WHERE id = %s FOR UPDATE", (set_id,)).fetchone()
                if row is None or row["back_at"] is not None:
                    return "unknown"
                if row["started_at"] is not None:
                    return "started"
                current = _revision(conn)
                if current != expect:
                    raise StaleMenu(expect, current)
                one = _kept(row)
                existing = {name: conn.execute(f"SELECT * FROM {name}").fetchall() for name in ORDER}  # noqa: S608
                defs = _definitions(existing, localizer)
                check(one, defs)
                # (only a set that waits for its first day has a last day: prices that come back have none)
                back = prices_before(defs, one.prices) if one.last is not None else []
                saved = _write(conn, existing, apply(defs, one.prices), by)
                entry = {"day": {"was": one.day.isoformat(), "now": today.isoformat()}, EARLY: True}
                row = conn.execute(
                    """
                    UPDATE prices_ahead
                       SET starts_on = %s, started_at = now(), started_save = %s,
                           changes = changes || jsonb_build_array(jsonb_build_object('at', now(), 'by', %s::text) || %s)
                     WHERE id = %s RETURNING *
                    """,
                    (today, saved.revision if saved.changed else None, by, Jsonb(entry), set_id),
                ).fetchone()
                conn.execute(
                    "UPDATE prices_ahead SET ends_on = %s WHERE id = %s AND ends_on > %s",
                    (today, cast(dict[str, Any], row)["back_of"], today),
                )
                _keep_end(conn, one, back, today)
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("the menu's database is a standby") from err
        except errors.UndefinedTable:
            return "unknown"
        except (errors.DataError, errors.IntegrityError) as err:
            # what the set holds does not fit the menu's tables: undone with its transaction
            raise CannotStart(f"the prices started at a press could not be written: {err}") from err
        return _kept(cast(dict[str, Any], row))

    def ahead_change(self, set_id: int, by: str | None, change: Change) -> Kept | str:
        """Changes a set that waits: `change` says what it is to be from now on (its day, its prices, and
        with them its last day: `pos.menu.ahead.last_after`) from the set read with its row held
        (`pos.menu.ahead.changed`), and what the row keeps of the change (`changes`, with when and by whom).
        The start of a set holds that row as well (`ahead_start`), and taking one back writes it: so a set
        is changed or started, never both, and of two changes that come at once the second is made to what
        the first left. Nothing of the menu changes, and the menu's own lock is not taken: a change does not
        wait for a save of the menu. The set as it stands afterwards
        (the same where nothing was another: nothing is written then), `started` for one that is on the
        menu already, `unknown` for one that was taken back or never was. What `change` refuses (`Refused`)
        is not written. `ReadOnlyError` on a standby."""
        try:
            with self._pool.connection() as conn, conn.transaction():
                row = conn.execute("SELECT * FROM prices_ahead WHERE id = %s FOR UPDATE", (set_id,)).fetchone()
                if row is None or row["back_at"] is not None:
                    return "unknown"
                if row["started_at"] is not None:
                    return "started"
                kept = _kept(row)
                day, prices, entry = change(kept)
                if entry is None:
                    return kept
                row = conn.execute(
                    """
                    UPDATE prices_ahead
                       SET starts_on = %s, prices = %s, ends_on = %s,
                           changes = changes || jsonb_build_array(jsonb_build_object('at', now(), 'by', %s::text) || %s)
                     WHERE id = %s RETURNING *
                    """,
                    (day, Jsonb([dict(one) for one in prices]), last_after(kept, entry), by, Jsonb(entry), set_id),
                ).fetchone()
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("the menu's database is a standby") from err
        except errors.UndefinedTable:
            return "unknown"
        return _kept(cast(dict[str, Any], row))

    def ahead_add(self, set_id: int, by: str | None, add: Add, expect: int) -> Kept | str:
        """Adds new prices to a set that waits (docs/prices-ahead.md, "Add to prices that wait"): `add` says
        what the set is to hold from now on and what its row keeps of the change (`pos.menu.ahead.added`),
        from the set and every set that waits, read here. Nothing of the menu changes.

        Under the menu's lock, as a set is kept (`ahead_keep`): what `add` holds against the sets that wait
        (a size or an option waits for one new price at a time) still holds when this is written, and two
        that come at once are weighed one after the other. And with the set's row held, as a change of it
        holds it (`ahead_change`): it is added to or started, never both. The lock is taken first and the
        row second, as the day's own start takes them (`ahead_start`).

        The set as it stands afterwards, `started` for one that is on the menu already, `unknown` for one
        that was taken back or never was; those are said before anything else, so that a set that started
        this morning is not answered as a menu that was saved. StaleMenu unless the menu is still at
        `expect`, the revision the new prices were typed against. What `add` refuses (`Refused`) is not
        written. `ReadOnlyError` on a standby."""
        try:
            with self._pool.connection() as conn, conn.transaction():
                conn.execute("SELECT pg_advisory_xact_lock(7032)")
                row = conn.execute("SELECT * FROM prices_ahead WHERE id = %s FOR UPDATE", (set_id,)).fetchone()
                if row is None or row["back_at"] is not None:
                    return "unknown"
                if row["started_at"] is not None:
                    return "started"
                current = _revision(conn)
                if current != expect:
                    raise StaleMenu(expect, current)
                prices, entry = add(_kept(row), _waiting(conn))
                row = conn.execute(
                    """
                    UPDATE prices_ahead
                       SET prices = %s,
                           changes = changes || jsonb_build_array(jsonb_build_object('at', now(), 'by', %s::text) || %s)
                     WHERE id = %s RETURNING *
                    """,
                    (Jsonb([dict(one) for one in prices]), by, Jsonb(entry), set_id),
                ).fetchone()
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("the menu's database is a standby") from err
        except errors.UndefinedTable:
            return "unknown"
        return _kept(cast(dict[str, Any], row))

    def ahead_name(self, set_id: int, name: str | None) -> bool:
        """Names a set (None: it has no name any more), whether it waits, runs or ended: a name is a label,
        and changes no price and no day. The prices that come back after a stretch are named with it, and
        naming those names the stretch they end, in one statement: the two always say the same. Whether
        there is such a set: one that was taken back is none, nor is any on a table the step of the names
        has not reached. Not written into `changes`, which lists what became of prices and days.
        `ReadOnlyError` on a standby."""
        try:
            with self._pool.connection() as conn, conn.transaction():
                row = conn.execute(
                    "SELECT id, back_of FROM prices_ahead WHERE id = %s AND back_at IS NULL FOR UPDATE", (set_id,)
                ).fetchone()
                if row is None:
                    return False
                conn.execute(
                    "UPDATE prices_ahead SET name = %s WHERE id = %s OR back_of = %s OR id = %s",
                    (name, set_id, set_id, row["back_of"]),
                )
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("the menu's database is a standby") from err
        except (errors.UndefinedTable, errors.UndefinedColumn):
            return False
        return True

    def ahead_names(self) -> dict[int, str]:
        """Of the saves that were the start of prices kept ahead (`ahead_starts`), the ones whose prices
        have a name, each with it: for "the prices that changed". None on a database the column has not
        reached."""
        try:
            with self._pool.connection() as conn:
                rows = conn.execute(
                    "SELECT started_save, name FROM prices_ahead WHERE started_save IS NOT NULL AND name IS NOT NULL"
                ).fetchall()
        except (errors.UndefinedTable, errors.UndefinedColumn):
            return {}
        return {int(row["started_save"]): row["name"] for row in rows}

    def ahead_back(self, set_id: int, by: str | None) -> str:
        """Takes a set back before its day: it waits no longer, and stays written down with who took it back
        and when. `back` (also where it had been taken back before), `started` for one that is on the menu
        already, `unknown` for a set there never was. `ReadOnlyError` on a standby."""
        try:
            with self._pool.connection() as conn, conn.transaction():
                conn.execute(
                    f"UPDATE prices_ahead SET back_at = now(), back_by = %s WHERE id = %s AND {_WAITS}",  # noqa: S608
                    (by, set_id),
                )
                row = conn.execute("SELECT started_at FROM prices_ahead WHERE id = %s", (set_id,)).fetchone()
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("the menu's database is a standby") from err
        except errors.UndefinedTable:
            return "unknown"
        if row is None:
            return "unknown"
        return "started" if row["started_at"] is not None else "back"

    def ahead_starts(self) -> dict[int, datetime]:
        """The saves of the menu that were the start of prices kept ahead, by the number "the prices that
        changed" names a save by, each with when its prices were kept."""
        try:
            with self._pool.connection() as conn:
                rows = conn.execute(
                    "SELECT started_save, saved_at FROM prices_ahead WHERE started_save IS NOT NULL"
                ).fetchall()
        except errors.UndefinedTable:
            return {}
        return {int(row["started_save"]): row["saved_at"] for row in rows}

    def ahead_changed(self) -> dict[int, Mapping[str, Any]]:
        """Of those saves, the ones whose prices were changed while they waited, each with the last change
        (`at`, `by`): who had a hand in what the day put on the menu, besides who kept it. None on a
        database the column has not reached."""
        try:
            with self._pool.connection() as conn:
                rows = conn.execute(
                    "SELECT started_save, changes -> -1 AS last FROM prices_ahead"
                    " WHERE started_save IS NOT NULL AND jsonb_array_length(changes) > 0"
                ).fetchall()
        except (errors.UndefinedTable, errors.UndefinedColumn):
            return {}
        return {int(row["started_save"]): row["last"] for row in rows}

    def ahead_backs(self) -> dict[int, date]:
        """Of those saves, the ones that put prices back after a stretch of days, each with the day that
        stretch began: the save was the end of prices kept with a last day. None on a database the columns
        have not reached."""
        try:
            with self._pool.connection() as conn:
                rows = conn.execute(
                    "SELECT started_save, back_from FROM prices_ahead"
                    " WHERE started_save IS NOT NULL AND back_from IS NOT NULL"
                ).fetchall()
        except (errors.UndefinedTable, errors.UndefinedColumn):
            return {}
        return {int(row["started_save"]): row["back_from"] for row in rows}

    def ahead_ends(self) -> dict[int, date]:
        """Of those saves, the starts of a stretch of days whose end still waits, each with the day its
        prices come back: such a start is ended there, not put back (`pos.menu.put_back`)."""
        try:
            with self._pool.connection() as conn:
                rows = conn.execute(ENDS).fetchall()
        except (errors.UndefinedTable, errors.UndefinedColumn):
            return {}
        return {int(row["started_save"]): row["starts_on"] for row in rows}

    def reprice(
        self,
        by: str | None,
        localizer: Localizer | None,
        prices: Callable[[Definitions], Sequence[Mapping[str, Any]]],
        expect: int,
    ) -> SaveResult:
        """Puts prices on the menu as one save in the name of `by` (docs/price-changes.md, "Put the old
        prices back"), under the menu's lock: the menu must still be at `expect` (StaleMenu), and `prices`
        says which, of the menu read there (`{kind, id, price}`; what it raises is not written).
        `ReadOnlyError` on a standby."""
        try:
            with self._pool.connection() as conn, conn.transaction():
                conn.execute("SET CONSTRAINTS ALL DEFERRED")
                conn.execute("SELECT pg_advisory_xact_lock(7032)")  # the menu's writer
                current = _revision(conn)
                if current != expect:
                    raise StaleMenu(expect, current)
                existing = {name: conn.execute(f"SELECT * FROM {name}").fetchall() for name in ORDER}  # noqa: S608
                defs = _definitions(existing, localizer)
                return _write(conn, existing, applied(defs, prices(defs)), by)
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("the menu's database is a standby") from err


def _write(conn: Any, existing: Mapping[str, list[dict[str, Any]]], defs: Definitions, actor: str | None) -> SaveResult:
    """Makes the stored menu equal `defs`, on a connection that holds the menu's lock and read `existing`
    (every table's rows) under it: what a save writes (`MenuStore.save`), and what the day of prices kept
    ahead writes (`MenuStore.ahead_start`)."""
    ids = _Ids()
    _remember(existing, ids)
    wanted = _rows(defs, ids)
    counts = {"insert": 0, "update": 0, "delete": 0}
    audit: list[tuple[str, str, str, Any, Any]] = []
    for name in ORDER:
        table = TABLES[name]
        have = {_key(table, row): row for row in existing[name]}
        want = {_key(table, row): row for row in wanted[name]}
        for key, row in want.items():
            old = have.get(key)
            if old is None:
                _insert(conn, name, row)
                audit.append((name, _row_id(table, row), "insert", None, row))
                counts["insert"] += 1
            elif _plain(_as_read(name, old)) != _plain(row):
                _update(conn, table, row)
                audit.append((name, _row_id(table, row), "update", old, row))
                counts["update"] += 1
    for name in reversed(ORDER):
        table = TABLES[name]
        want_keys = {_key(table, row) for row in wanted[name]}
        for row in existing[name]:
            if _key(table, row) not in want_keys:
                _delete(conn, table, row)
                audit.append((name, _row_id(table, row), "delete", row, None))
                counts["delete"] += 1
    for name, row_id, action, before, after in audit:
        conn.execute(
            "INSERT INTO audit_log (actor, table_name, row_id, action, before, after) VALUES (%s, %s, %s, %s, %s, %s)",
            (
                actor,
                name,
                row_id,
                action,
                None if before is None else Jsonb(_plain(before)),
                None if after is None else Jsonb(_plain(after)),
            ),
        )
    return SaveResult(_revision(conn), counts["insert"], counts["update"], counts["delete"])


def _as_read(table: str, row: Mapping[str, Any]) -> Mapping[str, Any]:
    """A stored row as `_definitions` reads it, to tell whether a save changes it. A dish kept from before
    its ticket name had a box for each language holds both in one (`kitchen_names.apart`), and is read as
    the two: saving the menu it was read into is no change to it, so the row is written, and the menu's
    history told, only when somebody changes that dish."""
    if table != "item":
        return row
    names = row["names"]
    read = kitchen_names.apart(names)
    return row if read is names else {**row, "names": read}


LATER_TABLES = frozenset({"option_word"})
"""Tables the menu gained after the first hubs were installed. Only a primary makes tables, so a standby
running newer code than its primary reads the menu before the table is there: it reads it as empty."""


def _all(conn: Any, name: str) -> list[dict[str, Any]]:
    """Every row of one table."""
    if name in LATER_TABLES and conn.execute("SELECT to_regclass(%s) AS found", (name,)).fetchone()["found"] is None:
        return []
    rows: list[dict[str, Any]] = conn.execute(f"SELECT * FROM {name}").fetchall()  # noqa: S608
    return rows


# --- Definitions -> rows -------------------------------------------------------------------------------


def _check_ids(defs: Definitions) -> None:
    """The in-memory ids are rebuilt from codes on load, so they must follow the conventions in defs.py."""
    wrong = [v.id for v in defs.variants.values() if v.id != f"{v.item}:{v.code}"]
    wrong += [o.id for o in defs.options.values() if o.id != f"{o.group}:{o.code}"]
    wrong += [r.id for r in defs.recipes if r.id != f"{r.owner}@{r.version}"]
    if wrong:
        raise ValueError("ids that do not match their codes: " + ", ".join(wrong[:10]))


def _new_id(ids: _Ids, table: str, code: str) -> Any:
    existing = ids.by_code.get(table, {}).get(code)
    if existing is not None:
        return existing
    row_id = uuid.uuid4()
    ids.put(table, code, row_id)
    return row_id


def _rows(defs: Definitions, ids: _Ids) -> dict[str, list[dict[str, Any]]]:
    """Every row `defs` needs, with ids reused from `ids` where the row already exists."""
    out: dict[str, list[dict[str, Any]]] = {name: [] for name in ORDER}

    out["unit"] = [{"code": u.code, "dimension": u.dimension, "to_base": u.to_base} for u in defs.units.values()]
    out["allergen"] = [
        {"code": a.code, "names": dict(a.names), "is_major": a.is_major, "sort": a.sort}
        for a in defs.allergens.values()
    ]
    for s in defs.stations.values():
        out["station"].append(
            {
                "id": _new_id(ids, "station", s.code),
                "code": s.code,
                "names": dict(s.names),
                "printers": list(s.printers),
                "cross_contact": sorted(s.cross_contact),
            }
        )
    for c in defs.categories.values():
        _new_id(ids, "category", c.code)
    for c in defs.categories.values():
        out["category"].append(
            {
                "id": ids.id("category", c.code),
                "parent_id": ids.id("category", c.parent),
                "code": c.code,
                "names": dict(c.names),
                "tax_class": c.tax_class,
                "station_id": ids.id("station", c.station),
                "prep_minutes": c.prep_minutes,
                "sort": c.sort,
                "active": c.active,
                "course": c.course,
            }
        )
    for i in defs.items.values():
        out["item"].append(
            {
                "id": _new_id(ids, "item", i.code),
                "code": i.code,
                "category_id": ids.id("category", i.category),
                "kind": i.kind,
                "names": dict(i.names),
                "aliases": list(i.aliases),
                "description": dict(i.description),
                "tax_class": i.tax_class,
                "station_id": ids.id("station", i.station),
                "prep_minutes": i.prep_minutes,
                "tags": list(i.tags),
                "attrs": dict(i.attrs),
                "active": i.active,
                "sort": i.sort,
                "course": i.course,
            }
        )
    for v in defs.variants.values():
        out["item_variant"].append(
            {
                "id": _new_id(ids, "item_variant", v.id),
                "item_id": ids.id("item", v.item),
                "code": v.code,
                "names": dict(v.names),
                "base_price": v.base_price,
                "recipe_scale": v.recipe_scale,
                "component_overrides": [_dict(c) for c in v.component_overrides],
                "plu": v.plu,
                "sort": v.sort,
                "active": v.active,
                "cost": v.cost,
            }
        )
    for g in defs.groups.values():
        out["modifier_group"].append(
            {
                "id": _new_id(ids, "modifier_group", g.code),
                "code": g.code,
                "names": dict(g.names),
                "min_select": g.min_select,
                "max_select": g.max_select,
                "free_count": g.free_count,
                "allow_quantity": g.allow_quantity,
                "allow_duplicates": g.allow_duplicates,
                "display": g.display,
                "sort": g.sort,
                "source_category_id": ids.id("category", g.source_category),
                "hidden_station_ids": (
                    None if g.hidden_at is None else [ids.id("station", code) for code in g.hidden_at]
                ),
                "word_factors": None if g.word_factors is None else dict(g.word_factors),
            }
        )
    out["option_word"] = [{"code": w.code, "factor": w.factor} for w in defs.words.values()]
    for o in defs.options.values():
        out["modifier_option"].append(
            {
                "id": _new_id(ids, "modifier_option", o.id),
                "group_id": ids.id("modifier_group", o.group),
                "code": o.code,
                "names": dict(o.names),
                "kitchen_label": o.kitchen_label,
                "price_mode": o.price_mode,
                "price": o.price,
                "is_default": o.is_default,
                "max_qty": o.max_qty,
                "effects": [_dict(e) for e in o.effects],
                "linked_variant_id": ids.id("item_variant", o.linked_variant),
                "child_group_ids": [ids.id("modifier_group", g) for g in o.child_groups],
                "station_id": ids.id("station", o.station),
                "routes_to_id": ids.id("station", o.routes_to),
                "sort": o.sort,
                "active": o.active,
                "cost": o.cost,
            }
        )
    for a in defs.attachments:
        owner_table = "item" if a.owner_kind == "item" else "category"
        owner_id = ids.id(owner_table, a.owner)
        group_id = ids.id("modifier_group", a.group)
        code = f"{a.owner_kind}:{a.owner}:{a.group}"
        out["modifier_attachment"].append(
            {
                "id": _new_id(ids, "modifier_attachment", code),
                "owner_kind": a.owner_kind,
                "owner_id": owner_id,
                "group_id": group_id,
                "overrides": dict(a.overrides),
                "excluded": a.excluded,
                "sort": a.sort,
            }
        )
    for m in defs.menus.values():
        out["menu"].append(
            {
                "id": _new_id(ids, "menu", m.code),
                "code": m.code,
                "names": dict(m.names),
                "channels": list(m.channels),
                "schedule": dict(m.schedule),
                "priority": m.priority,
                "active": m.active,
            }
        )
    for sec in defs.sections.values():
        _new_id(ids, "menu_section", sec.id)
    for sec in defs.sections.values():
        out["menu_section"].append(
            {
                "id": ids.id("menu_section", sec.id),
                "menu_id": ids.id("menu", sec.menu),
                "parent_id": ids.id("menu_section", sec.parent),
                "code": sec.id,
                "names": dict(sec.names),
                "display": dict(sec.display),
                "sort": sec.sort,
            }
        )
    for e in defs.entries:
        out["menu_entry"].append(
            {
                "id": _new_id(ids, "menu_entry", e.id),
                "menu_id": ids.id("menu", e.menu),
                "section_id": ids.id("menu_section", e.section),
                "item_id": ids.id("item", e.item),
                "code": e.id,
                "number": e.number,
                "variant_ids": None if e.variants is None else [ids.id("item_variant", v) for v in e.variants],
                "price_overrides": {str(ids.id("item_variant", v)): str(p) for v, p in e.price_overrides.items()},
                "availability": dict(e.availability),
                "visible": e.visible,
                "featured": e.featured,
                "display": dict(e.display),
                "sort": e.sort,
            }
        )
    for ing in defs.ingredients.values():
        row_id = _new_id(ids, "ingredient", ing.code)
        out["ingredient"].append(
            {
                "id": row_id,
                "code": ing.code,
                "names": dict(ing.names),
                "kind": ing.kind,
                "category": ing.category,
                "base_unit": ing.base_unit,
                "each_grams": ing.each_grams,
                "grams_per_ml": ing.grams_per_ml,
                "yield_pct": ing.yield_pct,
                "cost_per_base_unit": ing.cost_per_base_unit,
                "dietary_tags": list(ing.dietary_tags),
                "allergens_reviewed_at": ing.allergens_reviewed_at,
                "track_stock": ing.track_stock,
                "critical": ing.critical,
                "active": ing.active,
            }
        )
        for decl in ing.allergens:
            out["ingredient_allergen"].append(
                {
                    "ingredient_id": row_id,
                    "allergen_code": decl.allergen,
                    "level": decl.level,
                    "verified": decl.verified,
                    "source": decl.source,
                }
            )
    for ov in defs.overrides:
        owner_id = ids.id("item" if ov.owner_kind == "item" else "item_variant", ov.owner)
        code = f"{ov.owner_kind}:{ov.owner}:{ov.allergen}"
        existing_set_at = ids.by_code.get("_override_set_at", {}).get(code)
        out["item_allergen_override"].append(
            {
                "id": _new_id(ids, "item_allergen_override", code),
                "owner_kind": ov.owner_kind,
                "owner_id": owner_id,
                "allergen_code": ov.allergen,
                "level": ov.level,
                "reason": ov.reason,
                "set_by": ov.set_by,
                "set_at": existing_set_at or datetime.now(UTC),
            }
        )
    for r in defs.recipes:
        owner_table = {"item": "item", "variant": "item_variant", "ingredient": "ingredient"}[r.owner_kind]
        recipe_id = _new_id(ids, "recipe", r.id)
        code = r.id
        out["recipe"].append(
            {
                "id": recipe_id,
                "owner_kind": r.owner_kind,
                "owner_id": ids.id(owner_table, r.owner),
                "version": r.version,
                "yield_qty": r.yield_qty,
                "yield_unit": r.yield_unit,
                "notes": r.notes,
                "is_current": r.is_current,
                "created_at": ids.by_code.get("_recipe_created_at", {}).get(code) or datetime.now(UTC),
                "created_by": ids.by_code.get("_recipe_created_by", {}).get(code),
            }
        )
        for part in r.components:
            out["recipe_component"].append(
                {
                    "id": _new_id(ids, "recipe_component", f"{r.id}/{part.id}"),
                    "recipe_id": recipe_id,
                    "code": part.id,
                    "component_kind": part.kind,
                    "ingredient_id": ids.id("ingredient", part.ref) if part.kind == "ingredient" else None,
                    "variant_id": ids.id("item_variant", part.ref) if part.kind == "variant" else None,
                    "qty": part.qty,
                    "unit": part.unit,
                    "role": part.role,
                    "optional": part.optional,
                    "scales": part.scales,
                    "defaults": dict(part.defaults),
                    "locked": part.locked,
                    "sort": part.sort,
                }
            )
    return out


def _remember(rows: Mapping[str, list[dict[str, Any]]], ids: _Ids) -> None:
    """Fill `ids` with every stored row's in-memory code, so a save keeps ids and a load can name rows."""
    for r in rows["station"]:
        ids.put("station", r["code"], r["id"])
    for r in rows["category"]:
        ids.put("category", r["code"], r["id"])
    for r in rows["item"]:
        ids.put("item", r["code"], r["id"])
    for r in rows["item_variant"]:
        ids.put("item_variant", f"{ids.code('item', r['item_id'])}:{r['code']}", r["id"])
    for r in rows["modifier_group"]:
        ids.put("modifier_group", r["code"], r["id"])
    for r in rows["modifier_option"]:
        ids.put("modifier_option", f"{ids.code('modifier_group', r['group_id'])}:{r['code']}", r["id"])
    for r in rows["modifier_attachment"]:
        owner = ids.code("item" if r["owner_kind"] == "item" else "category", r["owner_id"])
        ids.put(
            "modifier_attachment", f"{r['owner_kind']}:{owner}:{ids.code('modifier_group', r['group_id'])}", r["id"]
        )
    for r in rows["menu"]:
        ids.put("menu", r["code"], r["id"])
    for r in rows["menu_section"]:
        ids.put("menu_section", r["code"], r["id"])
    for r in rows["menu_entry"]:
        ids.put("menu_entry", r["code"], r["id"])
    for r in rows["ingredient"]:
        ids.put("ingredient", r["code"], r["id"])
    for r in rows["item_allergen_override"]:
        table = "item" if r["owner_kind"] == "item" else "item_variant"
        code = f"{r['owner_kind']}:{ids.code(table, r['owner_id'])}:{r['allergen_code']}"
        ids.put("item_allergen_override", code, r["id"])
        ids.by_code.setdefault("_override_set_at", {})[code] = r["set_at"]
    for r in rows["recipe"]:
        table = {"item": "item", "variant": "item_variant", "ingredient": "ingredient"}[r["owner_kind"]]
        code = f"{ids.code(table, r['owner_id'])}@{r['version']}"
        ids.put("recipe", code, r["id"])
        ids.by_code.setdefault("_recipe_created_at", {})[code] = r["created_at"]
        ids.by_code.setdefault("_recipe_created_by", {})[code] = r["created_by"]
    for r in rows["recipe_component"]:
        ids.put("recipe_component", f"{ids.code('recipe', r['recipe_id'])}/{r['code']}", r["id"])


# --- rows -> Definitions -------------------------------------------------------------------------------


def _by_sort(rows: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """A table's rows in the order the menu keeps them: by `sort`, and by code where two sort alike."""
    return sorted(rows, key=lambda r: (r.get("sort", 0), str(r.get("code", ""))))


def _definitions(rows: Mapping[str, list[dict[str, Any]]], localizer: Localizer | None) -> Definitions:
    ids = _Ids()
    _remember(rows, ids)
    defs = Definitions(localizer)
    for r in rows["unit"]:
        defs.add(Unit(r["code"], r["dimension"], r["to_base"]))
    for r in rows["allergen"]:
        defs.add(Allergen(r["code"], r["names"], r["is_major"], r["sort"]))
    for r in rows["station"]:
        defs.add(Station(r["code"], r["names"], tuple(r["printers"]), frozenset(r["cross_contact"])))
    for r in _by_sort(rows["category"]):
        defs.add(
            Category(
                r["code"],
                r["names"],
                ids.code("category", r["parent_id"]),
                r["tax_class"],
                ids.code("station", r["station_id"]),
                r["prep_minutes"],
                r["sort"],
                r["active"],
                r.get("course"),  # a standby reads the row before the column reaches it (migration 14)
            )
        )
    for r in _by_sort(rows["item"]):
        defs.add(
            Item(
                r["code"],
                ids.known("category", r["category_id"]),
                # a dish kept from before its ticket name had a box for each language is read as the two
                kitchen_names.apart(r["names"]),
                r["kind"],
                tuple(r["aliases"]),
                r["description"],
                r["tax_class"],
                ids.code("station", r["station_id"]),
                r["prep_minutes"],
                tuple(r["tags"]),
                r["attrs"],
                r["active"],
                r["sort"],
                r.get("course"),
            )
        )
    for r in _by_sort(rows["item_variant"]):
        defs.add(
            Variant(
                ids.known("item_variant", r["id"]),
                ids.known("item", r["item_id"]),
                r["code"],
                r["names"],
                r["base_price"],
                r["recipe_scale"],
                tuple(
                    ComponentOverride(c["role"], c["ingredient"], Decimal(c["qty"]), c["unit"])
                    for c in r["component_overrides"]
                ),
                r["plu"],
                r["sort"],
                r["active"],
                r.get("cost"),
            )
        )
    for r in _by_sort(rows["modifier_group"]):
        defs.add(
            Group(
                r["code"],
                r["names"],
                r["min_select"],
                r["max_select"],
                r["free_count"],
                r["allow_quantity"],
                r["allow_duplicates"],
                r["display"],
                r["sort"],
                ids.code("category", r.get("source_category_id")),
                _stations(ids, r.get("hidden_station_ids")),
                _factors(r.get("word_factors")),
            )
        )
    for r in rows.get("option_word", ()):
        defs.add(Word(r["code"], r["factor"]))
    for r in _by_sort(rows["modifier_option"]):
        defs.add(
            Option(
                ids.known("modifier_option", r["id"]),
                ids.known("modifier_group", r["group_id"]),
                r["code"],
                r["names"],
                r["kitchen_label"],
                r["price_mode"],
                r["price"],
                r["is_default"],
                r["max_qty"],
                tuple(_effect(e) for e in r["effects"]),
                ids.code("item_variant", r["linked_variant_id"]),
                tuple(ids.known("modifier_group", g) for g in r["child_group_ids"]),
                ids.code("station", r["station_id"]),
                ids.code("station", r.get("routes_to_id")),
                r["sort"],
                r["active"],
                r.get("cost"),
            )
        )
    for r in _by_sort(rows["modifier_attachment"]):
        owner_table = "item" if r["owner_kind"] == "item" else "category"
        defs.add(
            Attachment(
                r["owner_kind"],
                ids.known(owner_table, r["owner_id"]),
                ids.known("modifier_group", r["group_id"]),
                _overrides(r["overrides"]),
                r["excluded"],
                r["sort"],
            )
        )
    for r in rows["menu"]:
        defs.add(Menu(r["code"], r["names"], tuple(r["channels"]), r["schedule"], r["priority"], r["active"]))
    for r in _by_sort(rows["menu_section"]):
        defs.add(
            Section(
                r["code"],
                ids.known("menu", r["menu_id"]),
                r["names"],
                ids.code("menu_section", r["parent_id"]),
                r["display"],
                r["sort"],
            )
        )
    for r in _by_sort(rows["menu_entry"]):
        defs.add(
            Entry(
                r["code"],
                ids.known("menu", r["menu_id"]),
                ids.known("menu_section", r["section_id"]),
                ids.known("item", r["item_id"]),
                r["number"],
                None if r["variant_ids"] is None else tuple(ids.known("item_variant", v) for v in r["variant_ids"]),
                {ids.known("item_variant", uuid.UUID(v)): Decimal(p) for v, p in r["price_overrides"].items()},
                r["availability"],
                r["visible"],
                r["featured"],
                r["display"],
                r["sort"],
            )
        )
    allergens: dict[Any, list[AllergenDecl]] = {}
    for r in rows["ingredient_allergen"]:
        allergens.setdefault(r["ingredient_id"], []).append(
            AllergenDecl(r["allergen_code"], r["level"], r["verified"], r["source"])
        )
    for r in rows["ingredient"]:
        defs.add(
            Ingredient(
                r["code"],
                r["names"],
                r["kind"],
                r["base_unit"],
                r["category"],
                r["each_grams"],
                r["grams_per_ml"],
                r["yield_pct"],
                r["cost_per_base_unit"],
                tuple(r["dietary_tags"]),
                tuple(sorted(allergens.get(r["id"], ()), key=lambda d: d.allergen)),
                r["allergens_reviewed_at"],
                r["track_stock"],
                r["critical"],
                r["active"],
            )
        )
    for r in rows["item_allergen_override"]:
        table = "item" if r["owner_kind"] == "item" else "item_variant"
        defs.add(
            AllergenOverride(
                r["owner_kind"],
                ids.known(table, r["owner_id"]),
                r["allergen_code"],
                r["level"],
                r["reason"],
                r["set_by"],
            )
        )
    components: dict[Any, list[Component]] = {}
    for r in sorted(rows["recipe_component"], key=lambda r: (r["sort"], r["code"])):
        kind = r["component_kind"]
        ref = (
            ids.known("ingredient", r["ingredient_id"])
            if kind == "ingredient"
            else ids.known("item_variant", r["variant_id"])
        )
        components.setdefault(r["recipe_id"], []).append(
            Component(
                r["code"],
                kind,
                ref,
                r["qty"],
                r["unit"],
                r["role"],
                r["optional"],
                r["scales"],
                r["sort"],
                r["defaults"],
                r["locked"],
            )
        )
    for r in rows["recipe"]:
        defs.add(
            Recipe(
                ids.known("recipe", r["id"]),
                r["owner_kind"],
                ids.known(
                    {"item": "item", "variant": "item_variant", "ingredient": "ingredient"}[r["owner_kind"]],
                    r["owner_id"],
                ),
                r["version"],
                tuple(components.get(r["id"], ())),
                r["yield_qty"],
                r["yield_unit"],
                r["notes"],
                r["is_current"],
            )
        )
    return defs


def _dec(stored: Any) -> Decimal | None:
    """A number as an effect stores it, or None where it stores none."""
    return None if stored is None else Decimal(stored)


def _effect(e: Mapping[str, Any]) -> Effect:
    return Effect(e["op"], e.get("ingredient"), e.get("role"), _dec(e.get("qty")), e.get("unit"), _dec(e.get("factor")))


def _overrides(o: Mapping[str, Any]) -> dict[str, Any]:
    out = dict(o)
    if "prices" in out:
        out["prices"] = {k: Decimal(v) for k, v in out["prices"].items()}
    return out


def _target_ids(conn: Any) -> dict[str, Any]:
    """Every variant and option by its in-memory id: what an 86 can point at."""
    rows = conn.execute(
        """SELECT i.code || ':' || v.code AS code, v.id FROM item_variant v JOIN item i ON i.id = v.item_id
           UNION ALL
           SELECT g.code || ':' || o.code, o.id FROM modifier_option o JOIN modifier_group g ON g.id = o.group_id"""
    ).fetchall()
    return {r["code"]: r["id"] for r in rows}


def _target_codes(conn: Any) -> dict[Any, str]:
    return {row_id: code for code, row_id in _target_ids(conn).items()}


def _stations(ids: _Ids, row_ids: Any) -> tuple[str, ...] | None:
    """Station codes for a column of station ids; a station that has since gone is left out."""
    if row_ids is None:
        return None
    return tuple(code for row_id in row_ids if (code := ids.code("station", row_id)) is not None)


# --- SQL helpers -------------------------------------------------------------------------------------


def _factors(stored: Any) -> dict[str, Decimal] | None:
    """A group's own word prices as stored (`{"extra": "1"}`), or None for a group that follows the location."""
    return None if stored is None else {str(word): Decimal(str(factor)) for word, factor in stored.items()}


def _key(table: _Table, row: Mapping[str, Any]) -> tuple[Any, ...]:
    return tuple(_plain_value(row[c]) for c in table.key)


def _row_id(table: _Table, row: Mapping[str, Any]) -> str:
    return "/".join(str(row[c]) for c in table.pk)


JSON_COLUMNS = {
    "names", "description", "attrs", "component_overrides", "effects", "overrides", "schedule", "display",
    "price_overrides", "availability", "defaults", "word_factors",
}  # fmt: skip
TEXT_COLUMNS = {("modifier_group", "display")}  # a JSON column name elsewhere, plain text here


def _params(table: str, row: Mapping[str, Any]) -> dict[str, Any]:
    return {k: Jsonb(_plain(v)) if k in JSON_COLUMNS and (table, k) not in TEXT_COLUMNS else v for k, v in row.items()}


def _insert(conn: Any, name: str, row: Mapping[str, Any]) -> None:
    cols = list(row)
    conn.execute(
        f"INSERT INTO {name} ({', '.join(cols)}) VALUES ({', '.join(f'%({c})s' for c in cols)})",  # noqa: S608
        _params(name, row),
    )


def _update(conn: Any, table: _Table, row: Mapping[str, Any]) -> None:
    cols = [c for c in row if c not in table.pk]
    where = " AND ".join(f"{c} = %({c})s" for c in table.pk)
    conn.execute(
        f"UPDATE {table.name} SET {', '.join(f'{c} = %({c})s' for c in cols)} WHERE {where}",  # noqa: S608
        _params(table.name, row),
    )


def _delete(conn: Any, table: _Table, row: Mapping[str, Any]) -> None:
    where = " AND ".join(f"{c} = %({c})s" for c in table.pk)
    conn.execute(f"DELETE FROM {table.name} WHERE {where}", {c: row[c] for c in table.pk})  # noqa: S608


def _plain(value: Any) -> Any:
    """A JSON-ready form for comparing a stored row with a wanted one and for the audit log."""
    if isinstance(value, Mapping):
        return {str(k): _plain(v) for k, v in sorted(value.items(), key=lambda kv: str(kv[0]))}
    if isinstance(value, (list, tuple, set, frozenset)):
        return [_plain(v) for v in value]
    return _plain_value(value)


def _plain_value(value: Any) -> Any:
    if isinstance(value, Decimal):
        return format(value.normalize(), "f")
    if isinstance(value, uuid.UUID):
        return str(value)
    if isinstance(value, datetime):
        return value.astimezone(UTC).isoformat()
    if isinstance(value, (list, tuple)):
        return json.dumps([_plain_value(v) for v in value])
    return value


def _dict(obj: Any) -> dict[str, Any]:
    """A dataclass as a dict without empty values, Decimals as text (for JSONB)."""
    out = {}
    for k, v in vars(obj).items():
        if v is None:
            continue
        out[k] = str(v) if isinstance(v, Decimal) else v
    return out
