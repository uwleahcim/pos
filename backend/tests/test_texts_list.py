"""The list of conversations and how many of them hold something unread (`pos.texts`; docs/text-inbox.md,
"The newest text of a conversation").

The list used to work out the newest text of every conversation there ever was, each time a screen read it.
A conversation now names its newest text itself (`text_thread.last_at_ms`, `last_seq`, migration 13), and
the list reads the newest hundred by an index. What is held here:

- the list, one conversation and the count say what the texts say, whatever was written, read, taken out
  or moved in time before, with many texts of the same millisecond: in memory and in PostgreSQL alike;
- in PostgreSQL they say what the question of before said, row for row and in its order;
- after every write of a text, each conversation names the text that is its newest (the two columns never
  drift from the messages), and a text is written, moved in time or taken out in one place each;
- what a build from before the step wrote (after `hubctl rollback`) is put right by the next start.

The numbers are made up (555-01xx is kept for made-up ones)."""

from __future__ import annotations

import random
import re
from collections.abc import Callable
from pathlib import Path
from typing import Any

import psycopg

from pos.texts import DELIVERED, RECEIVED, SENT, Text, TextStore
from pos.texts_pg import PgTextStore

from . import both

DSN = both.DSN

TABLES = ("text_message", "text_thread", "text_picture")
kept_in = both.versions(*TABLES, every=False)

T0_MS = 1_800_000_000_000
WORDS = ("pickup", "egg rolls", "General Tso", "is it ready", "thanks", "100% sure", "two_quarts")
NAMES = ("", "", "Pat", "Lee", "Dana", "Pat Lee")
ASKED: tuple[tuple[str, int], ...] = (
    ("", 100),
    ("", 7),
    ("", 1),
    ("pat", 100),
    ("egg rolls", 100),
    ("5550107", 100),
    ("100%", 100),
    ("two_q", 100),
    ("lee pickup", 5),
    ("nobody wrote this", 100),
)
"""What a screen asks the list: everything, a few, and the words a person looks for (a name, words of a
text, digits of a number, and the two letters a pattern would take for its own)."""


class AsMeant(TextStore):
    """The store in memory, kept beside the store a test is about, whichever that is: it works everything
    out from the texts each time it is asked, and so is what the list and the count mean."""


def phone(n: int) -> str:
    return f"+1781555{100 + n:04d}"


def service(store: TextStore, *, steps: int = 500, phones: int = 30, after: Callable[[], None] | None = None) -> None:
    """Some weeks of texts, the same every time it is asked for: texts in and out to a few dozen numbers,
    many at the same millisecond (Twilio's moments are whole seconds) and some that arrive after newer ones;
    conversations opened; a text taken out, sometimes the newest and sometimes the only one; a text moved
    in time; a text that learns where it stands. `after` is called after every step."""
    rng = random.Random(20261224)
    ids: list[str] = []
    for n in range(steps):
        who = phone(rng.randrange(phones))
        dice = rng.random()
        if dice < 0.72 or not ids:
            inbound = rng.random() < 0.5
            text = Text(
                text_id=f"t{n:05d}",
                phone=who,
                inbound=inbound,
                body=f"{rng.choice(WORDS)} {n}",
                at_ms=T0_MS + rng.randrange(25) * 1000,  # few moments: many texts share one
                state=RECEIVED if inbound else SENT,
                sid=f"SM{n:032x}" if rng.random() < 0.8 else "",
            )
            if store.add(text, name=rng.choice(NAMES)) is not None:
                ids.append(text.text_id)
        elif dice < 0.82:
            if store.thread(who) is not None:
                store.set_thread(who, read_seq=store.top_seq(who), read_by="Amy")
        elif dice < 0.90:
            store.drop(ids.pop(rng.randrange(len(ids))))
        elif dice < 0.96:
            store.change(rng.choice(ids), at_ms=T0_MS + rng.randrange(25) * 1000)
        else:
            store.change(rng.choice(ids), state=DELIVERED)
        if after is not None:
            after()
    # and a number whose only text was taken out: a conversation with nothing in it
    alone = Text("alone", phone(phones + 1), True, "wrong number", T0_MS, RECEIVED)
    store.add(alone, name="Nobody")
    store.drop("alone")
    if after is not None:
        after()


def seen(store: TextStore, phones: int = 32) -> dict[str, Any]:
    """Everything a screen is told of the conversations, as it is told it: the count, the list under every
    asking of `ASKED`, and each conversation by itself. Nothing of the order the hub wrote the texts down
    in, which is the database's own."""
    return {
        "unread": store.unread(),
        "lists": {asked: [thread.as_json() for thread in store.threads(q=asked[0], limit=asked[1])] for asked in ASKED},
        "each": {
            phone(n): None if (thread := store.thread(phone(n))) is None else thread.as_json() for n in range(phones)
        },
    }


ADRIFT = (
    "SELECT t.phone, t.last_at_ms, t.last_seq, t.last_in_seq, l.at_ms, l.seq, i.seq FROM text_thread t "
    "LEFT JOIN LATERAL (SELECT m.at_ms, m.seq FROM text_message m WHERE m.phone = t.phone "
    "ORDER BY m.at_ms DESC, m.seq DESC LIMIT 1) l ON TRUE "
    "LEFT JOIN LATERAL (SELECT max(m.seq) AS seq FROM text_message m WHERE m.phone = t.phone AND m.inbound) i ON TRUE "
    "WHERE (t.last_at_ms, t.last_seq, t.last_in_seq) IS DISTINCT FROM (l.at_ms, l.seq, i.seq) ORDER BY t.phone"
)


def adrift(conn: psycopg.Connection[Any] | None = None) -> list[tuple[Any, ...]]:
    """The conversations whose columns do not say what their messages say (their newest text, and the last
    of the customer's own), each with what they say and what the messages say: none, always."""
    if conn is not None:
        return conn.execute(ADRIFT).fetchall()
    assert DSN is not None
    with psycopg.connect(DSN) as mine:
        return mine.execute(ADRIFT).fetchall()


def test_the_list_and_the_count_say_what_the_texts_say_in_memory_and_in_postgresql(kept_in: str):
    """The store in memory works everything out from the texts each time: it is what the list means. The
    store the test is about is given the same weeks and must tell a screen the same, word for word."""
    meant = AsMeant()
    service(meant)
    store = both.store(TextStore, PgTextStore)
    service(store)
    told = seen(store)
    assert told == seen(meant)
    # and the weeks are worth asking about: many conversations, unread ones, ties, an empty one
    everything = told["lists"][("", 100)]
    assert len(everything) >= 25 and told["unread"] >= 5
    moments = [thread["last"]["at_ms"] for thread in everything]
    assert moments == sorted(moments, reverse=True) and len(set(moments)) < len(moments)
    assert store.thread(phone(31)) is not None and phone(31) not in {thread["phone"] for thread in everything}


@both.only("postgres")
def test_the_list_answers_as_the_question_before_answered_row_for_row(kept_in: str):
    """The question the list was read with until migration 13 is still in the store (it is how a database
    the step has not reached is read): on the same rows both answer the same conversations in the same
    order, also among the ones whose newest texts share a millisecond."""
    store = PgTextStore(DSN or "")
    try:
        service(store)
        for q, limit in ASKED:
            now, before = store.threads(q=q, limit=limit), store.threads_before(q=q, limit=limit)
            assert now == before, (q, limit)
        assert len(store.threads()) >= 25
        for n in range(32):
            assert store.thread(phone(n)) == store.thread_before(phone(n)), n
        assert store.unread() == store.unread_before() >= 5
        # and at every point of the weeks, not only at their end
        again = PgTextStore(DSN or "")
        try:
            both.empty(TABLES)
            service(
                again,
                steps=150,
                after=lambda: _same(again.threads(), again.threads_before(), again.unread(), again.unread_before()),
            )
        finally:
            again.close()
    finally:
        store.close()


def _same(now: list[Any], before: list[Any], unread: int, unread_before: int) -> None:
    assert now == before and unread == unread_before


@both.only("postgres")
def test_after_every_write_each_conversation_names_its_newest_text(kept_in: str):
    """Five hundred writes of every kind, and after each one no conversation's columns say anything but
    what its messages say."""
    store = PgTextStore(DSN or "")
    looked = 0

    def look() -> None:
        nonlocal looked
        looked += 1
        assert adrift(asking) == [], f"after step {looked}"

    try:
        with psycopg.connect(DSN or "", autocommit=True) as asking:
            service(store, after=look)
    finally:
        store.close()
    assert looked == 501
    with psycopg.connect(DSN or "") as conn:
        named = conn.execute(
            "SELECT count(*), count(last_seq), count(last_at_ms), count(last_in_seq) FROM text_thread"
        ).fetchone()
    # the empty one names none, and one that only the restaurant wrote in names no text of the customer's
    assert named is not None and named[0] > named[1] == named[2] >= 25 and named[1] >= named[3] >= 20


@both.only("postgres")
def test_a_text_that_arrives_late_or_is_moved_or_taken_out_leaves_the_right_one_newest(kept_in: str):
    """The cases one by one, so that a broken rule says which it is."""
    store = PgTextStore(DSN or "")
    pat = phone(1)

    def newest() -> str | None:
        assert adrift() == []
        thread = store.thread(pat)
        return None if thread is None or thread.last is None else thread.last.text_id

    def text(text_id: str, at: int) -> Text:
        return Text(text_id, pat, True, text_id, T0_MS + at, RECEIVED)

    try:
        store.add(text("first", 5_000))
        assert newest() == "first"
        store.add(text("late", 1_000))  # Twilio lists it after a newer one: it is not the newest
        assert newest() == "first"
        store.add(text("same", 5_000))  # the same millisecond: the one written down later is the newer
        assert newest() == "same"
        store.change("late", at_ms=T0_MS + 9_000)  # moved past the others
        assert newest() == "late"
        store.change("late", at_ms=T0_MS + 1_000)  # and back
        assert newest() == "same"
        store.drop("same")  # the newest is taken out: the one before it is the newest again
        assert newest() == "first"
        store.drop("late")  # one that was not the newest: nothing moves
        assert newest() == "first"
        store.drop("first")  # the last one: the conversation stays, with nothing in it, and off the list
        assert newest() is None and store.thread(pat) is not None and store.threads() == []
        store.add(text("again", 2_000))
        assert newest() == "again" and [thread.phone for thread in store.threads()] == [pat]
        assert store.add(text("again", 8_000)) is None  # a text that is here already changes nothing
        assert newest() == "again" and store.thread(pat).last.at_ms == T0_MS + 2_000  # type: ignore[union-attr]
    finally:
        store.close()


@both.only("postgres")
def test_what_a_build_from_before_the_step_wrote_is_put_right_by_the_next_start(kept_in: str):
    """After `hubctl rollback` the build before writes texts to this database and knows nothing of the two
    columns (docs/migrations.md: the version before runs on the database of the version after). The hub that
    starts next looks every conversation over once, before it reads a list from them."""
    store = PgTextStore(DSN or "")
    try:
        store.add(Text("a1", phone(1), True, "early", T0_MS, RECEIVED), name="Pat")
        store.add(Text("b1", phone(2), True, "later", T0_MS + 1_000, RECEIVED), name="Lee")
        store.add(Text("c1", phone(3), True, "to go", T0_MS + 2_000, RECEIVED))
    finally:
        store.close()
    with psycopg.connect(DSN or "") as conn:  # the build before, in its own words
        for text_id, who, at in (("a2", phone(1), 5_000), ("d1", phone(4), 6_000)):
            conn.execute(
                "INSERT INTO text_message (text_id, phone, inbound, body, at_ms, state) "
                "VALUES (%s, %s, TRUE, 'from the build before', %s, 'received')",
                (text_id, who, T0_MS + at),
            )
            conn.execute(
                "INSERT INTO text_thread (phone, name) VALUES (%s, '') ON CONFLICT (phone) DO UPDATE "
                "SET name = EXCLUDED.name WHERE EXCLUDED.name <> ''",
                (who,),
            )
        conn.execute("DELETE FROM text_message WHERE text_id = 'c1'")  # and it took one out
    assert [row[0] for row in adrift()] == [phone(1), phone(3), phone(4)]
    again = PgTextStore(DSN or "")
    try:
        assert adrift() == []
        assert again.threads() == again.threads_before()
        assert [(t.phone, t.last.text_id) for t in again.threads() if t.last] == [
            (phone(4), "d1"),
            (phone(1), "a2"),
            (phone(2), "b1"),
        ]
        assert again.unread() == 3
    finally:
        again.close()


@both.only("postgres")
def test_a_store_that_could_not_look_when_it_started_looks_when_it_first_takes_writes(kept_in: str):
    """A standby takes no writes, so the store that starts on it puts nothing right. Promoted while its hub
    runs, it is asked whether it takes writes before Twilio is next asked (`writable`), and looks then."""
    store = PgTextStore(DSN or "")
    try:
        store.add(Text("a1", phone(1), True, "early", T0_MS, RECEIVED))
        store._trued = False  # noqa: SLF001  (as on a database that took no writes when the store was made)
        with psycopg.connect(DSN or "") as conn:  # what its primary, of the version before, wrote meanwhile
            conn.execute(
                "INSERT INTO text_message (text_id, phone, inbound, body, at_ms, state) "
                "VALUES ('a2', %s, TRUE, 'later', %s, 'received')",
                (phone(1), T0_MS + 1_000),
            )
        assert [row[0] for row in adrift()] == [phone(1)]
        assert store.writable() is True
        assert adrift() == [] and store.thread(phone(1)).last.text_id == "a2"  # type: ignore[union-attr]
    finally:
        store.close()


SRC = Path(__file__).parent.parent / "src" / "pos"
WRITES = re.compile(r"\b(INSERT\s+INTO|DELETE\s+FROM|UPDATE)\s+(text_message|text_thread)\b", re.IGNORECASE)


def test_a_text_is_written_moved_and_taken_out_in_one_place_each():
    """The two columns are kept by the store that writes the texts, so they hold only while every write of a
    text goes through it. Every statement of the hub's that writes to the two tables, by where it stands:
    whoever adds one here says in `PgTextStore` how the conversation's newest text is kept through it."""
    found: dict[str, list[str]] = {}
    for path in sorted(SRC.rglob("*.py")):
        if "migrations" in path.parts:
            continue
        for wrote in WRITES.finditer(path.read_text()):
            found.setdefault(str(path.relative_to(SRC)), []).append(" ".join(wrote.group(0).upper().split()))
    assert found == {
        "texts_pg.py": [
            "UPDATE TEXT_THREAD",  # `_NEWEST`: the newest text of one conversation, worked out again
            "INSERT INTO TEXT_MESSAGE",  # add
            "INSERT INTO TEXT_THREAD",  # add: the conversation of a number's first text
            "UPDATE TEXT_MESSAGE",  # change
            "DELETE FROM TEXT_MESSAGE",  # drop
            "UPDATE TEXT_MESSAGE",  # fail_waiting: where a text stands, which no newest text is worked out from
            "UPDATE TEXT_THREAD",  # set_thread: the name, how far it was read, STOP
        ]
    }


@both.only("postgres")
def test_the_list_is_read_by_the_index_and_not_by_every_conversation(kept_in: str):
    """What the step is for: with thousands of conversations the list reads the newest ones off an index of
    the conversations, and counts the unread texts of those alone. Asked of the database itself."""
    store = PgTextStore(DSN or "")
    try:
        with psycopg.connect(DSN or "") as conn:
            conn.execute(
                "INSERT INTO text_message (text_id, phone, inbound, body, at_ms, state) "
                "SELECT 'bulk' || n, '+1617' || lpad(mod(n, 3000)::text, 7, '0'), mod(n, 2) = 0, 'text ' || n, %s + n, "
                "'received' FROM generate_series(1, 12000) n",
                (T0_MS,),
            )
            conn.execute("INSERT INTO text_thread (phone) SELECT DISTINCT phone FROM text_message")
        store.close()
        store = PgTextStore(DSN or "")  # a start: it names every conversation's newest text
        assert adrift() == []
        asked: list[tuple[str, Any]] = []
        read = store._read  # noqa: SLF001
        store._read = lambda sql, args=(): asked.append((sql, args)) or read(sql, args)  # type: ignore[method-assign]  # noqa: SLF001
        listed, unread = store.threads(), store.unread()
        store._read = read  # type: ignore[method-assign]  # noqa: SLF001
        assert len(asked) == 2
        with psycopg.connect(DSN or "") as conn:
            conn.execute("ANALYZE text_message")
            conn.execute("ANALYZE text_thread")
            plans = [
                "\n".join(row[0] for row in conn.execute(f"EXPLAIN {sql}", args).fetchall()) for sql, args in asked
            ]
        # the list: the newest hundred off the index of the conversations, their texts by their own names,
        # the customer's texts of each counted off the index of those; no table read through
        assert "text_thread_last" in plans[0] and "text_message_pkey" in plans[0], plans[0]
        assert "text_message_inbound" in plans[0] and "Seq Scan" not in plans[0], plans[0]
        # the count: off the conversations, no text asked
        assert "text_message" not in plans[1], plans[1]
        assert listed == store.threads_before() and len(listed) == 100
        assert unread == store.unread_before() == 1500
    finally:
        store.close()


@both.only("memory")
def test_the_weeks_of_texts_are_the_same_every_time(kept_in: str):
    """`service` is the same for every store it is given: what the comparisons above rest on."""
    one, two = AsMeant(), AsMeant()
    service(one)
    service(two)
    assert seen(one) == seen(two)
