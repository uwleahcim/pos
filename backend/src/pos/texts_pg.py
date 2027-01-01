"""The conversations by text, kept in PostgreSQL (`PgTextStore`): the same calls as `pos.texts.TextStore`, so
the conversations are there after a restart and on the hub that takes over (docs/text-inbox.md). And the
choice between the two (`default_text_store`), which a hub makes once, as it starts.

It was part of `pos.texts` until that file was as long as a file may be. It is made of that module, which
knows nothing of this one (docs/module-map.md). Every statement of the hub's that writes a text or a
conversation stands here and nowhere else (tests/test_texts_list.py holds that).
"""

from __future__ import annotations

import logging
import os
import re
from collections.abc import Callable, Collection, Mapping, Sequence
from dataclasses import replace
from typing import Any

import psycopg

from . import db, migrations
from .texts import (
    FAILED,
    PAGE,
    THREADS,
    WAITING,
    Picture,
    ReadOnlyError,
    Text,
    TextStore,
    Thread,
    search_words,
)

log = logging.getLogger("pos.texts")  # one voice for the texts, whichever file speaks

_TEXT = (
    "text_id, phone, inbound, body, at_ms, state, sid, channel, pictures, pictures_n, code, said, kind, "
    "order_id, by_id, by_name, device, seq"
)
_CHANGED = frozenset({"state", "sid", "channel", "pictures", "pictures_n", "code", "said", "at_ms"})
_THREAD_CHANGED = frozenset({"name", "read_seq", "read_by", "stopped_ms"})


def _pictures_of(value: Any) -> tuple[Picture, ...]:
    if not isinstance(value, list):
        return ()
    return tuple(
        Picture(
            str(row.get("sid") or ""),
            str(row.get("type") or ""),
            str(row.get("name") or ""),
            str(row.get("link") or ""),
        )
        for row in value
        if isinstance(row, Mapping)
    )


def _text_of(row: Sequence[Any]) -> Text:
    return Text(
        text_id=row[0],
        phone=row[1],
        inbound=bool(row[2]),
        body=row[3],
        at_ms=int(row[4]),
        state=row[5],
        sid=row[6] or "",
        channel=row[7],
        pictures=_pictures_of(row[8]),
        pictures_n=int(row[9]),
        code=None if row[10] is None else int(row[10]),
        said=row[11],
        kind=row[12],
        order_id=row[13],
        by_id=row[14],
        by_name=row[15],
        device=row[16],
        seq=int(row[17]),
    )


def _like(word: str) -> str:
    """A word as a pattern that finds it anywhere, its own `%` and `_` meaning themselves."""
    return "%" + word.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%"


class PgTextStore(TextStore):
    """The same calls, in PostgreSQL, so the conversations are there after a restart and on the hub that
    takes over.

    **The newest text of a conversation** is kept on the conversation (`text_thread.last_at_ms` and
    `last_seq`, migration 13), so that the list reads its hundred off an index and does not look the newest
    text of every conversation up each time. So is the last of the customer's texts (`last_in_seq`), so
    that "how many conversations hold something unread" asks no text. The three columns say what the
    messages say, always:

    - a text is written (`add`), moved in time (`change`, with `at_ms`) and taken out (`drop`) here and
      nowhere else, and each of the three works its conversation's newest text out again from the messages
      in the same transaction (`_newest`): there is no second sum to keep in step with the first;
    - a build from before the step writes texts and knows nothing of the columns (after `hubctl rollback`),
      so the store looks every conversation over once when it starts on a database that takes writes
      (`_true_up`), before a list is read;
    - a database the step has not reached has no such columns: the list and the count are read by the
      questions of before (`threads_before`, `unread_before`), and a write that finds them missing brings
      the database up to date first.

    tests/test_texts_list.py holds all of it."""

    def __init__(self, dsn: str) -> None:
        super().__init__()

        self._pool = db.pool(dsn)  # which made the tables, on a database that takes writes (pos.migrations)
        # Whether the tables are there: made sure of once, the first time the database is found writable
        # (`writable`), not every time Twilio is asked or calls. Not taken on trust from "this is no
        # standby": a database set to refuse writes says that too, and so does one promoted this moment.
        self._prepared = False
        self._trued = False  # whether every conversation was looked over since this store was made
        self._true_up()

    def close(self) -> None:
        self._pool.close()

    def writable(self) -> bool:
        """Asked before every look at Twilio, every few seconds, and at each of its calls: one question of the
        database. The first time it is found to take writes it is made sure that it has every step (it has
        not where it was a standby when this hub started and was promoted since: then it is brought up to
        date here), and that is remembered once it is so. The conversations are looked over then too, where
        they could not be when the store was made (`_true_up`)."""
        try:
            with self._pool.connection() as conn:
                row = conn.execute("SELECT pg_is_in_recovery()").fetchone()
            if row is None or row[0]:
                return False  # a standby: the hub that has the database asks Twilio
            if not self._prepared and not migrations.migrate(self._pool).current:
                return False  # it takes no writes after all
            self._prepared = True  # only once it is done: tables that could not be made are tried again
            self._true_up()
            return True
        except Exception:  # noqa: BLE001 - whatever is wrong with the database, nothing can be written
            return False

    def _write(self, sql: str, args: Sequence[Any]) -> list[Any]:
        from psycopg import errors

        try:
            with self._pool.connection() as conn:
                done = conn.execute(sql, args)
                return done.fetchall() if done.description is not None else []
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("this database is a standby") from err

    def _writing[T](self, work: Callable[[psycopg.Connection[Any]], T]) -> T:
        """One write of a text and what it does to its conversation, as one transaction: all of it or none.
        Where the columns of migration 13 are not there (a standby that was promoted before its primary had
        the step), the database is brought up to date and the write is made once more."""
        from psycopg import errors

        try:
            try:
                with self._pool.connection() as conn:
                    return work(conn)
            except errors.UndefinedColumn:
                migrations.migrate(self._pool)
                with self._pool.connection() as conn:
                    return work(conn)
        except errors.ReadOnlySqlTransaction as err:
            raise ReadOnlyError("this database is a standby") from err

    def _read(self, sql: str, args: Sequence[Any] = ()) -> list[Any]:
        from psycopg import errors

        try:
            with self._pool.connection() as conn:
                return conn.execute(sql, args).fetchall()
        except errors.UndefinedTable:
            return []  # a standby whose primary has not been updated yet

    # -- the newest text of a conversation

    _NEWEST = (
        "UPDATE text_thread SET (last_at_ms, last_seq) = (SELECT m.at_ms, m.seq FROM text_message m "
        "WHERE m.phone = text_thread.phone ORDER BY m.at_ms DESC, m.seq DESC LIMIT 1), "
        "last_in_seq = (SELECT max(m.seq) FROM text_message m WHERE m.phone = text_thread.phone AND m.inbound) "
        "WHERE phone = %s"
    )
    """Works out again, from its messages, what one conversation says of them: its newest text (the one
    sent last, and of two of one millisecond the one written down later) and the last of the customer's
    texts that was written down; nothing where it holds none."""

    _BEHIND = (
        "SELECT t.phone FROM text_thread t LEFT JOIN LATERAL (SELECT m.at_ms, m.seq FROM text_message m "
        "WHERE m.phone = t.phone ORDER BY m.at_ms DESC, m.seq DESC LIMIT 1) l ON TRUE "
        "LEFT JOIN LATERAL (SELECT max(m.seq) AS seq FROM text_message m WHERE m.phone = t.phone AND m.inbound) "
        "i ON TRUE WHERE (t.last_at_ms, t.last_seq, t.last_in_seq) IS DISTINCT FROM (l.at_ms, l.seq, i.seq)"
    )
    """The conversations whose columns do not say what their messages say: none, but for what a build from
    before migration 13 wrote."""

    def _newest(self, conn: psycopg.Connection[Any], phone: str) -> None:
        """Called inside the transaction of every write that can make another text a conversation's newest.
        The conversation is held first, and only then looked at: two programs that write to one number at
        once take turns here, and the second one sees what the first one wrote."""
        conn.execute("SELECT 1 FROM text_thread WHERE phone = %s FOR UPDATE", (phone,))
        conn.execute(self._NEWEST, (phone,))

    def _true_up(self) -> None:
        """Looks every conversation over once, and puts right the ones whose columns are behind their
        messages: what a build from before migration 13 left, when it ran on this database after `hubctl
        rollback`. One question on a hub that was never taken back. Nothing on a database that takes no
        writes or has no such columns; it is asked again when that database is found to take writes
        (`writable`)."""
        if self._trued:
            return
        try:
            with self._pool.connection() as conn:
                takes_writes = "SELECT NOT pg_is_in_recovery() AND NOT current_setting('transaction_read_only')::bool"
                if conn.execute(takes_writes).fetchone() != (True,):
                    return
                behind = [row[0] for row in conn.execute(self._BEHIND).fetchall()]
            for phone in behind:
                with self._pool.connection() as conn:
                    self._newest(conn, phone)
        except psycopg.Error as err:
            # no such columns yet, a database that went away or was made a standby this moment: the store
            # starts all the same, and the conversations are looked over when it next takes writes
            log.info("texts: the conversations were not looked over (%s)", type(err).__name__)
            return
        self._trued = True
        if behind:
            log.warning("texts: the newest text of %d conversations was behind and is put right", len(behind))

    # -- texts

    def add(self, text: Text, *, name: str = "") -> Text | None:
        from psycopg.types.json import Jsonb

        pictures = Jsonb([p.kept() for p in text.pictures])

        def write(conn: psycopg.Connection[Any]) -> int | None:
            row = conn.execute(
                "INSERT INTO text_message (text_id, phone, inbound, body, at_ms, state, sid, channel, pictures, "
                "pictures_n, code, said, kind, order_id, by_id, by_name, device) "
                "VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s) "
                "ON CONFLICT DO NOTHING RETURNING seq",
                (
                    text.text_id,
                    text.phone,
                    text.inbound,
                    text.body,
                    text.at_ms,
                    text.state,
                    text.sid or None,
                    text.channel,
                    pictures,
                    text.pictures_n,
                    text.code,
                    text.said,
                    text.kind,
                    text.order_id,
                    text.by_id,
                    text.by_name,
                    text.device,
                ),
            ).fetchone()
            if row is None:
                return None
            conn.execute(
                "INSERT INTO text_thread (phone, name) VALUES (%s, %s) ON CONFLICT (phone) DO UPDATE "
                "SET name = EXCLUDED.name WHERE EXCLUDED.name <> ''",
                (text.phone, name),
            )
            self._newest(conn, text.phone)
            return int(row[0])

        seq = self._writing(write)
        return None if seq is None else replace(text, seq=seq)

    def get(self, text_id: str) -> Text | None:
        rows = self._read(f"SELECT {_TEXT} FROM text_message WHERE text_id = %s", (text_id,))
        return _text_of(rows[0]) if rows else None

    def by_sid(self, sid: str) -> Text | None:
        rows = self._read(f"SELECT {_TEXT} FROM text_message WHERE sid = %s", (sid,))
        return _text_of(rows[0]) if rows else None

    def unsent(self, phone: str, body: str, since_ms: int) -> Text | None:
        rows = self._read(
            f"SELECT {_TEXT} FROM text_message WHERE phone = %s AND NOT inbound AND sid IS NULL AND body = %s "
            "AND state <> %s AND at_ms >= %s ORDER BY seq LIMIT 1",
            (phone, body, FAILED, since_ms),
        )
        return _text_of(rows[0]) if rows else None

    def change(self, text_id: str, **fields: Any) -> Text | None:
        from psycopg.types.json import Jsonb

        unknown = set(fields) - _CHANGED
        if unknown:
            raise ValueError(f"not something of a text that changes: {sorted(unknown)}")
        if not fields:
            return self.get(text_id)
        values: list[Any] = []
        for name, value in fields.items():
            if name == "pictures":
                value = Jsonb([p.kept() for p in value])
            elif name == "sid":
                value = value or None
            values.append(value)
        sets = ", ".join(f"{name} = %s" for name in fields)  # the names are this module's own (`_CHANGED`)

        def write(conn: psycopg.Connection[Any]) -> Any:
            row = conn.execute(
                f"UPDATE text_message SET {sets} WHERE text_id = %s RETURNING {_TEXT}", (*values, text_id)
            ).fetchone()
            if row is not None and "at_ms" in fields:
                self._newest(conn, row[1])  # a text moved in time: another may be its conversation's newest
            return row

        row = self._writing(write)
        return _text_of(row) if row is not None else None

    def drop(self, text_id: str) -> None:
        def write(conn: psycopg.Connection[Any]) -> None:
            row = conn.execute("DELETE FROM text_message WHERE text_id = %s RETURNING phone", (text_id,)).fetchone()
            if row is not None:
                self._newest(conn, row[0])  # the one before it is the newest now, or none is

        self._writing(write)

    def fail_waiting(self, before_seq: int | None, said: str) -> int:
        # where a text stands is nothing a conversation's newest text is worked out from: no `_newest`
        rows = self._write(
            "UPDATE text_message SET state = %s, code = NULL, said = %s WHERE NOT inbound AND state = %s "
            "AND (%s::bigint IS NULL OR seq < %s::bigint) RETURNING seq",
            (FAILED, said, WAITING, before_seq, before_seq),
        )
        return len(rows)

    def texts(
        self, phone: str, *, before_ms: int | None = None, before_seq: int | None = None, limit: int = PAGE
    ) -> list[Text]:
        rows = self._read(
            f"SELECT {_TEXT} FROM text_message WHERE phone = %s AND (%s::bigint IS NULL OR at_ms < %s::bigint "
            "OR (%s::bigint IS NOT NULL AND at_ms = %s::bigint AND seq < %s::bigint)) "
            "ORDER BY at_ms DESC, seq DESC LIMIT %s",
            (phone, before_ms, before_ms, before_seq, before_ms, before_seq, limit),
        )
        return [_text_of(row) for row in reversed(rows)]

    def since(self, phones: Collection[str], since_ms: int) -> list[Text]:
        if not phones:
            return []
        rows = self._read(
            f"SELECT {_TEXT} FROM text_message WHERE phone = ANY(%s) AND at_ms >= %s ORDER BY seq",
            (list(phones), since_ms),
        )
        return [_text_of(row) for row in rows]

    def newest_ms(self) -> int | None:
        rows = self._read("SELECT max(at_ms) FROM text_message")
        return int(rows[0][0]) if rows and rows[0][0] is not None else None

    # -- conversations

    _LISTED = (
        "SELECT t.phone, t.name, t.read_seq, t.read_by, t.stopped_ms, "
        "(SELECT count(*) FROM text_message u WHERE u.phone = t.phone AND u.inbound AND u.seq > t.read_seq), "
        + ", ".join(f"l.{name.strip()}" for name in _TEXT.split(","))
    )
    _THREADS = _LISTED + " FROM text_thread t JOIN text_message l ON l.seq = t.last_seq"
    """Each conversation with its newest text, the one it names itself."""
    _BY_NEWEST = "t.last_at_ms DESC, t.last_seq DESC"
    _THREADS_BEFORE = (
        _LISTED + " FROM text_thread t JOIN LATERAL (SELECT * FROM text_message m WHERE m.phone = t.phone "
        "ORDER BY m.at_ms DESC, m.seq DESC LIMIT 1) l ON TRUE"
    )
    """The same as it was asked before migration 13: the newest text of every conversation looked up."""
    _BY_NEWEST_BEFORE = "l.at_ms DESC, l.seq DESC"
    _UNREAD = "SELECT count(*) FROM text_thread WHERE last_in_seq > read_seq"
    """How many conversations hold a text of the customer's past the one they were read up to."""
    _UNREAD_BEFORE = (
        "SELECT count(*) FROM text_thread t WHERE EXISTS "
        "(SELECT 1 FROM text_message u WHERE u.phone = t.phone AND u.inbound AND u.seq > t.read_seq)"
    )
    """The same as it was asked before migration 13: every text of a customer's looked at."""

    @staticmethod
    def _thread_of(row: Sequence[Any]) -> Thread:
        return Thread(
            phone=row[0],
            name=row[1],
            read_seq=int(row[2]),
            read_by=row[3],
            stopped_ms=None if row[4] is None else int(row[4]),
            unread=int(row[5]),
            last=_text_of(row[6:]),
        )

    def thread(self, phone: str) -> Thread | None:
        from psycopg import errors

        try:
            return self._one(phone, self._THREADS)
        except errors.UndefinedColumn:  # a standby whose primary has not been updated yet
            return self.thread_before(phone)

    def thread_before(self, phone: str) -> Thread | None:
        """One conversation as it was read before migration 13, and still is on a database the step has not
        reached."""
        return self._one(phone, self._THREADS_BEFORE)

    def _one(self, phone: str, sql: str) -> Thread | None:
        rows = self._read(f"{sql} WHERE t.phone = %s", (phone,))
        if rows:
            return self._thread_of(rows[0])
        return self.bare([phone]).get(phone)

    def bare(self, phones: Collection[str]) -> dict[str, Thread]:
        if not phones:
            return {}
        rows = self._read(
            "SELECT phone, name, read_seq, read_by, stopped_ms FROM text_thread WHERE phone = ANY(%s)", (list(phones),)
        )
        return {
            row[0]: Thread(row[0], row[1], int(row[2]), row[3], None if row[4] is None else int(row[4])) for row in rows
        }

    def threads(self, *, q: str = "", limit: int = THREADS) -> list[Thread]:
        from psycopg import errors

        try:
            return self._list(q, limit, before=False)
        except errors.UndefinedColumn:  # a standby whose primary has not been updated yet
            return self.threads_before(q=q, limit=limit)

    def threads_before(self, *, q: str = "", limit: int = THREADS) -> list[Thread]:
        """The list as it was read before migration 13, and still is on a database the step has not reached:
        the same conversations in the same order (tests/test_texts_list.py holds the two to each other)."""
        return self._list(q, limit, before=True)

    def _list(self, q: str, limit: int, *, before: bool) -> list[Thread]:
        where: list[str] = []
        args: list[Any] = []
        for word in search_words(q):
            number = re.sub(r"\D", "", word)
            parts = [
                "t.name ILIKE %s",
                "EXISTS (SELECT 1 FROM text_message b WHERE b.phone = t.phone AND b.body ILIKE %s)",
            ]
            args += [_like(word), _like(word)]
            if len(number) >= 3:
                parts.append("t.phone LIKE %s")
                args.append(_like(number))
            where.append("(" + " OR ".join(parts) + ")")
        if before:
            sql = self._THREADS_BEFORE + (" WHERE " + " AND ".join(where) if where else "")
            sql += f" ORDER BY {self._BY_NEWEST_BEFORE} LIMIT %s"
        else:
            # the newest hundred conversations are picked first, off the index of them, and only their
            # texts are fetched and counted: said this way round, the database has no other way to go
            picked = " AND ".join(["t.last_seq IS NOT NULL", *where])
            sql = (
                f"{self._LISTED} FROM (SELECT * FROM text_thread t WHERE {picked} "
                f"ORDER BY {self._BY_NEWEST} LIMIT %s) t JOIN text_message l ON l.seq = t.last_seq "
                f"ORDER BY {self._BY_NEWEST}"
            )
        rows = self._read(sql, (*args, limit))
        return [self._thread_of(row) for row in rows]

    def unread(self) -> int:
        from psycopg import errors

        try:
            rows = self._read(self._UNREAD)
        except errors.UndefinedColumn:  # a standby whose primary has not been updated yet
            return self.unread_before()
        return int(rows[0][0]) if rows else 0

    def unread_before(self) -> int:
        """The count as it was asked before migration 13, and still is on a database the step has not
        reached."""
        rows = self._read(self._UNREAD_BEFORE)
        return int(rows[0][0]) if rows else 0

    def set_thread(self, phone: str, **fields: Any) -> Thread | None:
        unknown = set(fields) - _THREAD_CHANGED
        if unknown:
            raise ValueError(f"not something of a conversation that changes: {sorted(unknown)}")
        if fields:
            sets = ", ".join(f"{name} = %s" for name in fields)  # this module's own names (`_THREAD_CHANGED`)
            self._write(f"UPDATE text_thread SET {sets} WHERE phone = %s", (*fields.values(), phone))
        return self.thread(phone)

    def top_seq(self, phone: str) -> int:
        rows = self._read("SELECT max(seq) FROM text_message WHERE phone = %s", (phone,))
        return int(rows[0][0]) if rows and rows[0][0] is not None else 0

    # -- pictures somebody looked at

    def picture(self, sid: str, n: int) -> tuple[str, bytes] | None:
        rows = self._read("SELECT kind, data FROM text_picture WHERE sid = %s AND n = %s", (sid, n))
        return (rows[0][0], bytes(rows[0][1])) if rows else None

    def keep_picture(self, sid: str, n: int, kind: str, data: bytes, at_ms: int) -> None:
        # what is kept under a name again takes the place of what was there, as in memory: a link's preview
        # is kept again when the one from before no longer holds (`pos.api.texts`, its map)
        self._write(
            "INSERT INTO text_picture (sid, n, kind, data, at_ms) VALUES (%s, %s, %s, %s, %s) "
            "ON CONFLICT (sid, n) DO UPDATE SET kind = EXCLUDED.kind, data = EXCLUDED.data, at_ms = EXCLUDED.at_ms",
            (sid, n, kind, data, at_ms),
        )

    def drop_pictures(self, before_ms: int) -> None:
        self._write("DELETE FROM text_picture WHERE at_ms < %s", (before_ms,))


def default_text_store() -> TextStore:
    """PostgreSQL when DATABASE_URL is set (every hub and the cloud), memory otherwise (tests, a laptop)."""
    dsn = os.environ.get("DATABASE_URL")
    return PgTextStore(dsn) if dsn else TextStore()


__all__ = ["PgTextStore", "default_text_store"]
