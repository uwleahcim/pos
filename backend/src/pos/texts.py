"""Conversations by text: what customers text the restaurant, and what it texts them (docs/text-inbox.md).

Until now the POS only sent texts (`pos.messaging`: ready, on its way, a new time) and kept nothing of them.
A customer who answered one answered Twilio, and nobody read it. This module is the other half: every text
to and from the restaurant's Twilio number is kept here, by the customer's number, so the staff can read
what a customer wrote, answer, and start a conversation, and take an order or a booking that way.

- **A text** (`Text`) is one message, in or out, with what became of it. The POS's own texts to an order are
  kept too, so an answer to "order #42 is ready" is read under the text it answers.
- **A conversation** (`Thread`) is everything with one number: the name the orders know that number by,
  how many of the customer's texts nobody has opened yet, and whether they answered STOP.

Where the texts come from: `pos.twilio` sends them and asks Twilio for the new ones (`Listener`); what
Twilio says of a text is handed to `Texts.take`, however it was heard, so a text is never here twice. Where
Twilio can reach the hub (`pos.online.twilio_way`) it also calls the moment a text comes or changes, and the
hub asks for that one text at once (`Listener.hear`) instead of finding it at its next asking.

**Pictures the staff send** are kept on the hub with the text (`compose`), and Twilio fetches them from the
hub when the text goes out. They are kept as long as the pictures somebody looked at; Twilio has them after
that, like a customer's.

**Files the staff send** (`pos.text_out`) are kept the same way. One of a kind a text carries (a PDF, a
contact card, a short sound) goes in the text like a picture. Any other (a spreadsheet, a Word file, a
file too heavy for a text) stays on the hub, and the text ends in a link to it instead, good for as long
as the hub keeps the file. What makes a link is handed to `compose`: it is the hub's name on the internet
and a secret of the hub's, and this module knows neither.

**STOP.** A customer who answers STOP (or one of the phone companies' other words for it) is sent nothing
more by Twilio until they text START. The conversation says so, and `compose` refuses to write to them: a
text Twilio would throw away is not shown as sent.

**The first text to a number** that never texted the restaurant, and was never texted by it, says who it
is from and how to make it stop (`wrap`): the phone companies ask that of a business, and filter the texts
that leave it out.

Kept in memory or in PostgreSQL, like the notes: a second hub has the conversations, the cloud does not.
"""

from __future__ import annotations

import logging
import os
import re
import threading
import time
import traceback
import uuid
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass, replace
from datetime import UTC, datetime
from email.utils import parsedate_to_datetime
from typing import Any, Protocol

import psycopg

from . import db, migrations, text_out
from .sync.oplog import phone_digits
from .text_links import links_in
from .text_media import kind_of
from .words import one_line

log = logging.getLogger(__name__)

BODY_MAX = 1600
"""The most letters of one text: Twilio takes no more, and cuts it into several for the phone company."""
PAGE = 100
"""The texts of a conversation one reading answers, the newest; the next reading asks for the ones before."""
THREADS = 100
"""The conversations a list answers, the ones with the newest texts."""
NAME_MAX = 80
MEDIA_MOST = 10
"""The most pictures of one text that are listed: a phone sends no more."""
PICTURE_MAX = 10 * 1024 * 1024
"""The biggest picture the hub fetches and hands a screen, in bytes."""
PICTURES_KEPT_MS = 30 * 24 * 3600 * 1000
"""How long a picture somebody looked at is kept on the hub. Twilio has them all: an older one is fetched
again when somebody looks."""

SEND_MOST = 5
"""The most pictures one text of the staff's carries."""
SEND_BYTES = 4_500_000
"""The most the pictures of one text may weigh together, in bytes: Twilio takes five million of a whole text."""
OWN = "out:"
LINKED = "file:"
"""What says which file a link leads to is kept under this, before the link's token, beside the pictures:
the text's id and the file's number in it (`POINTER`)."""
POINTER = "text/x-pointer"
"""What the pictures the staff sent are kept under, before the text's id: a customer's are kept under
Twilio's name for their text."""
HEARD_A_MINUTE = 120
"""The most calls of Twilio's in a minute that the hub asks Twilio about at once. More than that wait for
the next asking, a few seconds on: nobody gets the hub to ask without end."""
UNKEPT_AN_HOUR = 500
"""The most texts in an hour that the hub's lines say could not be written down (`Listener`): as many as one
asking brings. Each is said once in the hour, and past that many nothing more is said until one of them is
an hour old: a fault that meets every text does not fill the lines."""

RECEIVED, WAITING, SENT, DELIVERED, READ, FAILED = "received", "waiting", "sent", "delivered", "read", "failed"
_RANK = {WAITING: 0, SENT: 1, DELIVERED: 2, READ: 3}
ELSEWHERE = "elsewhere"
"""The kind of a text the restaurant's number sent that the POS did not: from Twilio's console, another
program, or Twilio's own answer to STOP and HELP."""
STAFF = ""
"""The kind of a text a person typed at a terminal. The POS's own texts carry theirs (`ready`, `out`,
`delayed`: `pos.messaging`)."""

RESTARTED = "the hub restarted before it went"
"""Why a text did not go that still waited in the line when the hub stopped: a reason as the others are
said (`pos.twilio`), which the app shows after "Not sent: ". The hub does not send such a text when it is
back: one that reaches a guest hours late is worse than one a person sends again."""

STOP_WORDS = frozenset({"stop", "stopall", "unsubscribe", "cancel", "end", "quit", "revoke", "optout"})
START_WORDS = frozenset({"start", "yes", "unstop"})
"""What the phone companies take as "send me no more" and "send me texts again", whatever the case. Twilio
acts on them by itself; the hub reads them to say so on the conversation."""
OPTED_OUT = 21610
"""Twilio's error number for a text to somebody who answered STOP."""

_TWILIO_STATE = {
    "accepted": SENT,
    "scheduled": SENT,
    "queued": SENT,
    "sending": SENT,
    "sent": SENT,
    "delivered": DELIVERED,
    "partially_delivered": DELIVERED,
    "read": READ,
    "undelivered": FAILED,
    "failed": FAILED,
    "canceled": FAILED,
    "receiving": RECEIVED,
    "received": RECEIVED,
}
"""Twilio's words for where a text stands, as the POS says them."""
_CHANNELS = ("rcs",)
"""The ways besides a plain text that an address of Twilio's can name (`rcs:+17815550142`) and the POS reads."""
_TEXT_ID = re.compile(r"^[A-Za-z0-9_-]{8,64}$")


class Refused(Exception):
    """Something asked of the conversations that they do not do, with a word for the code and a sentence for
    the person."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


class ReadOnlyError(RuntimeError):
    """The database is a standby: nothing can be written here until it is promoted."""


def number_of(raw: object) -> str | None:
    """A customer's number the way the conversations are kept by (+17815550142), from what a screen typed, an
    order carries or Twilio names (`rcs:+17815550142`). None for what is no number a text can go to: ten
    digits are a number of this country's, eleven that begin with 1 the same, and one written with a + is
    taken as it is."""
    text = str(raw or "").strip()
    for channel in _CHANNELS:
        text = text.removeprefix(f"{channel}:")
    if ":" in text:
        return None  # another channel's address (`whatsapp:`, `messenger:`): not one the POS reads
    digits = re.sub(r"\D", "", text)
    if text.startswith("+"):
        return f"+{digits}" if 8 <= len(digits) <= 15 else None
    if len(digits) == 10 and digits[0] not in "01":
        return f"+1{digits}"
    if len(digits) == 11 and digits[0] == "1" and digits[1] not in "01":
        return f"+{digits}"
    return None


def channel_of(*addresses: object, pictures: int = 0) -> str:
    """How a text travelled: `rcs` where Twilio's addresses say so, `mms` with a picture, else `sms`."""
    for address in addresses:
        for channel in _CHANNELS:
            if str(address or "").startswith(f"{channel}:"):
                return channel
    return "mms" if pictures else "sms"


def clean_body(value: object) -> str:
    """What somebody typed as a text: its lines kept, the blank ends and what cannot be printed taken off."""
    if not isinstance(value, str):
        return ""
    lines = value.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    tidy = "\n".join("".join(ch if ch.isprintable() else " " for ch in line).rstrip() for line in lines)
    return re.sub(r"\n{3,}", "\n\n", tidy).strip()


def picture_kind(data: bytes) -> str | None:
    """What a picture is, by how it begins: one of the three kinds a text carries to any phone (JPEG, PNG,
    GIF). None for anything else, whatever it is called."""
    if data[:3] == b"\xff\xd8\xff":
        return "image/jpeg"
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return "image/png"
    if data[:6] in (b"GIF87a", b"GIF89a"):
        return "image/gif"
    return None


def clean_name(value: object) -> str:
    return " ".join(str(value or "").split())[:NAME_MAX]


@dataclass(frozen=True)
class Picture:
    """One picture (or sound, or card, or file) a text carries: Twilio's name for it and what it says it
    is."""

    sid: str
    """Twilio's name for it; empty for a picture the staff sent, which the hub keeps itself (`OWN`)."""
    type: str = ""
    name: str = ""
    """What a file the staff sent is called. Empty for a picture, and for whatever a customer sent: the
    phone companies carry no names."""
    link: str = ""
    """For a file the staff sent that no text carries: the token of the link it went as. Empty for
    whatever went in the text itself."""

    def as_json(self, n: int) -> dict[str, Any]:
        """`kind`: what it is to a screen (`pos.text_media.kind_of`: a picture, a sound, a video, a card, an
        invitation, pages, words, a spreadsheet, a document, a presentation, or a file that is named and
        not opened). `image` says the same of a picture, for a screen from before the kinds. `name`: what
        a file the staff sent is called; `link`: it went as a link in the text's words and not in the
        text."""
        return {
            "n": n,
            "type": self.type,
            "image": self.type.startswith("image/"),
            "kind": kind_of(self.type),
            "name": self.name,
            "link": bool(self.link),
        }

    def kept(self) -> dict[str, str]:
        """As it is written down with its text."""
        said = {"sid": self.sid, "type": self.type}
        if self.name:
            said["name"] = self.name
        if self.link:
            said["link"] = self.link
        return said


@dataclass(frozen=True)
class Text:
    """One text, in or out. `phone` is the customer's number whichever way it went. `at_ms` is when it was
    sent or came, on the wall clock; `seq` the order the hub wrote them down in (what "unread" counts by)."""

    text_id: str
    phone: str
    inbound: bool
    body: str
    at_ms: int
    state: str
    sid: str = ""
    channel: str = "sms"
    pictures: tuple[Picture, ...] = ()
    pictures_n: int = 0
    """How many pictures Twilio says it carries; `pictures` lists the ones the hub has learned of."""
    code: int | None = None
    said: str = ""
    kind: str = STAFF
    order_id: str = ""
    by_id: str = ""
    by_name: str = ""
    device: str = ""
    seq: int = 0

    def links(self) -> list[str]:
        """The links in its words that the hub looks at (`pos.text_links`). Not the links to its own
        files: those are the hub's, the file is shown beside the words, and the hub does not ask itself
        for it by way of the internet."""
        own = [f"/f/{picture.link}/" for picture in self.pictures if picture.link]
        return [url for url in links_in(self.body) if not any(mine in url for mine in own)]

    def as_json(self) -> dict[str, Any]:
        return {
            "id": self.text_id,
            "phone": self.phone,
            "inbound": self.inbound,
            "body": self.body,
            "at_ms": self.at_ms,
            "state": self.state,
            "channel": self.channel,
            "pictures": [picture.as_json(n) for n, picture in enumerate(self.pictures)],
            "pictures_n": self.pictures_n,
            "links": self.links(),
            "code": self.code,
            "said": self.said,
            "kind": self.kind,
            "order_id": self.order_id,
            "by": self.by_name,
        }


@dataclass(frozen=True)
class Thread:
    """Everything with one number, as a list shows it: its newest text, how many of the customer's nobody
    has opened (`unread`), and since when they want no more (`stopped_ms`)."""

    phone: str
    name: str = ""
    read_seq: int = 0
    read_by: str = ""
    stopped_ms: int | None = None
    last: Text | None = None
    unread: int = 0

    def as_json(self) -> dict[str, Any]:
        last = self.last
        return {
            "phone": self.phone,
            "digits": phone_digits(self.phone),
            "name": self.name,
            "unread": self.unread,
            "read_by": self.read_by,
            "stopped_ms": self.stopped_ms,
            "last": None
            if last is None
            else {
                "body": last.body,
                "at_ms": last.at_ms,
                "inbound": last.inbound,
                "state": last.state,
                "pictures_n": last.pictures_n,
                "kinds": [kind_of(picture.type) for picture in last.pictures],
                "kind": last.kind,
            },
        }


def _matches(thread: Thread, texts: Sequence[Text], words: Sequence[str]) -> bool:
    """Whether a conversation holds every word that is looked for: in its name, its number or its texts."""
    if not words:
        return True
    digits = phone_digits(thread.phone)
    for word in words:
        number = re.sub(r"\D", "", word)
        if word in thread.name.lower():
            continue
        if number and len(number) >= 3 and number in digits:
            continue
        if any(word in text.body.lower() for text in texts):
            continue
        return False
    return True


def _search_words(q: str) -> list[str]:
    return [word for word in q.lower().split() if word][:6]


class TextStore:
    """The texts and the conversations, in memory: tests, and a laptop with no database."""

    def __init__(self) -> None:
        self._texts: dict[str, Text] = {}
        self._by_sid: dict[str, str] = {}
        self._threads: dict[str, Thread] = {}
        self._pictures: dict[tuple[str, int], tuple[str, bytes, int]] = {}
        self._seq = 0
        self._lock = threading.RLock()

    def writable(self) -> bool:
        return True

    # -- texts

    def add(self, text: Text, *, name: str = "") -> Text | None:
        """Writes a text down, and its conversation where it is the number's first. None where a text with
        its id, or with Twilio's name for it, is here already."""
        with self._lock:
            if text.text_id in self._texts or (text.sid and text.sid in self._by_sid):
                return None
            self._seq += 1
            kept = replace(text, seq=self._seq)
            self._texts[kept.text_id] = kept
            if kept.sid:
                self._by_sid[kept.sid] = kept.text_id
            thread = self._threads.get(kept.phone)
            if thread is None:
                self._threads[kept.phone] = Thread(kept.phone, name=name)
            elif name and name != thread.name:
                self._threads[kept.phone] = replace(thread, name=name)
            return kept

    def get(self, text_id: str) -> Text | None:
        with self._lock:
            return self._texts.get(text_id)

    def by_sid(self, sid: str) -> Text | None:
        with self._lock:
            text_id = self._by_sid.get(sid)
            return self._texts.get(text_id) if text_id else None

    def unsent(self, phone: str, body: str, since_ms: int) -> Text | None:
        """The oldest text to this number with these words that Twilio has not named yet (they are sent in
        the order they were written): the one a text found at Twilio is, when the hub sent it and has not
        heard Twilio's answer."""
        with self._lock:
            found = [
                t
                for t in self._texts.values()
                if not t.inbound
                and not t.sid
                and t.state != FAILED
                and t.phone == phone
                and t.body == body
                and t.at_ms >= since_ms
            ]
        return min(found, key=lambda t: t.seq) if found else None

    def change(self, text_id: str, **fields: Any) -> Text | None:
        """Writes what changed of a text. Twilio's name for it is given once."""
        with self._lock:
            old = self._texts.get(text_id)
            if old is None:
                return None
            new = replace(old, **fields)
            self._texts[text_id] = new
            if old.sid and old.sid != new.sid and self._by_sid.get(old.sid) == text_id:
                del self._by_sid[old.sid]
            if new.sid:
                self._by_sid[new.sid] = text_id
            return new

    def drop(self, text_id: str) -> None:
        """Takes a text out: one that turned out to be another that is here already."""
        with self._lock:
            old = self._texts.pop(text_id, None)
            if old is not None and old.sid and self._by_sid.get(old.sid) == text_id:
                del self._by_sid[old.sid]

    def fail_waiting(self, before_seq: int | None, said: str) -> int:
        """Marks as not sent, with why, every text of the restaurant's that still waits to go and was
        written down before the text `before_seq` (every one that waits, where that is None). Gives how
        many. For the texts a hub that stopped left behind (`Texts.left_waiting`)."""
        with self._lock:
            left = [
                text
                for text in self._texts.values()
                if not text.inbound and text.state == WAITING and (before_seq is None or text.seq < before_seq)
            ]
            for text in left:
                self._texts[text.text_id] = replace(text, state=FAILED, code=None, said=said)
            return len(left)

    def texts(
        self, phone: str, *, before_ms: int | None = None, before_seq: int | None = None, limit: int = PAGE
    ) -> list[Text]:
        """A conversation's texts, the oldest first: the newest `limit` of them, or of those before
        `before_ms`. With `before_seq` beside it, those before the text of that moment written down as
        that one: the texts of one moment have an order too (the one they were written down in), and a
        reader that goes back by the moment alone passes over the rest of a moment it stopped inside."""

        def before(text: Text) -> bool:
            if before_ms is None or text.at_ms < before_ms:
                return True
            return before_seq is not None and text.at_ms == before_ms and text.seq < before_seq

        with self._lock:
            found = [t for t in self._texts.values() if t.phone == phone and before(t)]
        found.sort(key=lambda t: (t.at_ms, t.seq))
        return found[-limit:]

    def newest_ms(self) -> int | None:
        """When the newest text the hub knows of was sent: from where Twilio is asked after a restart."""
        with self._lock:
            return max((t.at_ms for t in self._texts.values()), default=None)

    # -- conversations

    def _thread(self, thread: Thread) -> Thread:
        texts = [t for t in self._texts.values() if t.phone == thread.phone]
        last = max(texts, key=lambda t: (t.at_ms, t.seq), default=None)
        unread = sum(1 for t in texts if t.inbound and t.seq > thread.read_seq)
        return replace(thread, last=last, unread=unread)

    def thread(self, phone: str) -> Thread | None:
        with self._lock:
            thread = self._threads.get(phone)
            return None if thread is None else self._thread(thread)

    def threads(self, *, q: str = "", limit: int = THREADS) -> list[Thread]:
        """The conversations, the one with the newest text first; with `q`, those that hold every word of it
        in the name, the number or a text."""
        words = _search_words(q)
        with self._lock:
            found = [self._thread(thread) for thread in self._threads.values()]
            if words:
                found = [
                    t for t in found if _matches(t, [x for x in self._texts.values() if x.phone == t.phone], words)
                ]
        found = [t for t in found if t.last is not None]
        found.sort(key=lambda t: (t.last.at_ms, t.last.seq) if t.last else (0, 0), reverse=True)
        return found[:limit]

    def unread(self) -> int:
        """How many conversations hold a text of the customer's that nobody has opened."""
        with self._lock:
            return sum(1 for thread in self._threads.values() if self._thread(thread).unread)

    def set_thread(self, phone: str, **fields: Any) -> Thread | None:
        """Writes what changed of a conversation: its name, how far it was read and by whom, STOP."""
        with self._lock:
            thread = self._threads.get(phone)
            if thread is None:
                return None
            self._threads[phone] = replace(thread, **fields)
            return self._thread(self._threads[phone])

    def top_seq(self, phone: str) -> int:
        with self._lock:
            return max((t.seq for t in self._texts.values() if t.phone == phone), default=0)

    # -- pictures somebody looked at

    def picture(self, sid: str, n: int) -> tuple[str, bytes] | None:
        with self._lock:
            kept = self._pictures.get((sid, n))
            return None if kept is None else (kept[0], kept[1])

    def keep_picture(self, sid: str, n: int, kind: str, data: bytes, at_ms: int) -> None:
        with self._lock:
            self._pictures[(sid, n)] = (kind, data, at_ms)

    def drop_pictures(self, before_ms: int) -> None:
        with self._lock:
            for key in [key for key, kept in self._pictures.items() if kept[2] < before_ms]:
                del self._pictures[key]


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
        bare = self._read(
            "SELECT phone, name, read_seq, read_by, stopped_ms FROM text_thread WHERE phone = %s", (phone,)
        )
        if not bare:
            return None
        row = bare[0]
        return Thread(row[0], row[1], int(row[2]), row[3], None if row[4] is None else int(row[4]))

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
        for word in _search_words(q):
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


def _when(told: Mapping[str, Any], now_ms: int) -> int:
    """When Twilio says a text was sent or came, as wall-clock ms; now where it does not say."""
    for name in ("date_sent", "date_created"):
        raw = told.get(name)
        if isinstance(raw, str) and raw:
            try:
                at = parsedate_to_datetime(raw)
            except (TypeError, ValueError):
                try:
                    at = datetime.fromisoformat(raw.replace("Z", "+00:00"))
                except ValueError:
                    continue
            if at.tzinfo is None:
                at = at.replace(tzinfo=UTC)
            return int(at.timestamp() * 1000)
    return now_ms


def _whole(value: Any) -> int:
    try:
        return max(0, int(value))
    except (TypeError, ValueError):
        return 0


class Texts:
    """The conversations and their rules. `name_of` says what the orders call a number (its digits), for a
    conversation that begins with a text nobody at the POS wrote; `on_change` is called whenever a screen
    that shows conversations has something to read; `location` is the restaurant's name, for the first text
    to a number (`wrap`)."""

    def __init__(
        self,
        store: TextStore | None = None,
        *,
        now: Callable[[], float] = time.time,
        name_of: Callable[[str], str] | None = None,
        on_change: Callable[[], None] | None = None,
        location: str = "",
    ) -> None:
        self.store = store if store is not None else TextStore()
        self._now = now
        self.name_of = name_of
        self.on_change = on_change
        self.location = location
        self._lock = threading.RLock()  # one text at a time is written down, however it was heard of
        self._own_seq: int | None = None  # the first text this hub itself wrote down as waiting to go
        self._looked_back = False  # whether what a hub before this one left waiting was marked (`left_waiting`)

    def _now_ms(self) -> int:
        return int(self._now() * 1000)

    def tell(self) -> None:
        """A screen that shows conversations has something to read."""
        if self.on_change is not None:
            try:
                self.on_change()
            except Exception:  # noqa: BLE001 - a screen that is not told reads at its next look
                log.warning("texts: the screens could not be told")

    def _name(self, phone: str) -> str:
        """What the orders call this number, for a conversation that is new."""
        if self.name_of is None or self.store.thread(phone) is not None:
            return ""
        try:
            return clean_name(self.name_of(phone_digits(phone)))
        except Exception:  # noqa: BLE001 - a conversation without a name is still a conversation
            return ""

    # -- what the POS sends (`pos.twilio.TwilioMessenger` calls these two)

    def wrote(self, *, to: str, body: str, kind: str, order_id: str = "", name: str = "") -> str | None:
        """One of the POS's own texts to an order is on its way to Twilio: it is written down, so the
        customer's answer is read under it. Gives the text's id, or None where it could not be kept (a hub
        whose database is a standby: the text goes all the same)."""
        phone = number_of(to)
        if phone is None:
            return None
        text = Text(uuid.uuid4().hex, phone, False, body, self._now_ms(), WAITING, kind=kind, order_id=order_id)
        try:
            with self._lock:
                kept = self.store.add(text, name=clean_name(name) or self._name(phone))
                self._mine(kept)
        except ReadOnlyError:
            return None
        except Exception:  # noqa: BLE001 - an order's text is never held back for the want of a note of it
            log.warning("texts: one of the POS's own could not be written down")
            return None
        self.tell()
        return kept.text_id if kept is not None else None

    def _mine(self, kept: Text | None) -> None:
        """A text this hub wrote down as waiting to go: the first of them is remembered, so that the look
        back at what a hub before left waiting never takes one of this hub's own (`left_waiting`)."""
        if kept is not None and self._own_seq is None:
            self._own_seq = kept.seq

    def left_waiting(self) -> int:
        """Marks as not sent the texts a hub before this one left waiting to go: it stopped with them in
        its line (its power went, it was killed), and a line is not kept. Gives how many, and is done once
        in a hub's life: nothing after it has been done.

        Called once Twilio has answered what it has (`Listener.round`): a text Twilio took a moment before
        the hub died was found there by then and stands where Twilio says. What is left never reached
        Twilio. It is not sent now: a text that reaches a guest hours late is worse than one a person sends
        again, and the conversation says "Not sent" with the reason, where somebody sees it.

        Only texts written down before this hub's own first: one in this hub's line goes. Nothing on a hub
        whose database takes no writes; the next asking tries again."""
        with self._lock:
            if self._looked_back:
                return 0
            try:
                left = self.store.fail_waiting(self._own_seq, RESTARTED)
            except ReadOnlyError:
                return 0
            self._looked_back = True
        if left:
            log.warning("texts: %d still waited to go when the hub last stopped: marked as not sent", left)
        return left

    def became(self, text_id: str, *, state: str, sid: str = "", code: int | None = None, said: str = "") -> None:
        """What became of a text the hub handed to Twilio: taken (with Twilio's name for it), delivered,
        read, or not gone and why."""
        try:
            with self._lock:
                old = self.store.get(text_id)
                if old is None:
                    return
                if sid and sid != old.sid:
                    twin = self.store.by_sid(sid)
                    if twin is not None and twin.text_id != text_id:
                        if twin.kind == ELSEWHERE:
                            # Twilio was asked for its newest texts before it had answered this one's sending
                            self.store.drop(twin.text_id)
                            state = _further(state, twin.state)
                        else:
                            # another text with the same words took this one's name by mistake: it gives it back
                            self.store.change(twin.text_id, sid="")
                new = self._settle(old, state, sid=sid, code=code, said=said)
        except ReadOnlyError:
            return
        if new is not None:
            self.tell()

    def _settle(self, old: Text, state: str, *, sid: str = "", code: int | None = None, said: str = "") -> Text | None:
        """Writes where a text stands now, never back from where it stood: a text that was delivered is not
        made "sent" by an answer that comes late. Gives the text where anything changed."""
        fields: dict[str, Any] = {}
        if sid and not old.sid:
            fields["sid"] = sid
        further = _further(old.state, state)
        if further != old.state:
            fields["state"] = further
            fields["code"] = code if further == FAILED else None
            fields["said"] = said if further == FAILED else ""
        if not fields:
            return None
        new = self.store.change(old.text_id, **fields)
        if new is not None and new.state == FAILED and new.code == OPTED_OUT:
            thread = self.store.thread(new.phone)
            if thread is not None and thread.stopped_ms is None:
                self.store.set_thread(new.phone, stopped_ms=self._now_ms())
        return new

    # -- what Twilio says of a text (asked for, or pushed)

    def take(
        self, told: Mapping[str, Any], *, pictures: Callable[[str], Sequence[Picture] | None] | None = None
    ) -> bool:
        """One text as Twilio describes it (a row of its list of messages): a customer's is written down
        once, one of the restaurant's the POS did not send too, and one the hub knows learns where it stands
        now. `pictures` asks Twilio which pictures a text carries. Whether anything changed."""
        sid = str(told.get("sid") or "")
        if not sid:
            return False
        inbound = str(told.get("direction") or "").startswith("inbound")
        phone = number_of(told.get("from") if inbound else told.get("to"))
        if phone is None:
            return False  # a short code, a chat address: not a number the POS keeps conversations by
        now_ms = self._now_ms()
        state = _TWILIO_STATE.get(str(told.get("status") or ""), RECEIVED if inbound else SENT)
        if inbound:
            state = RECEIVED
        code = told.get("error_code")
        code = code if isinstance(code, int) and not isinstance(code, bool) else None
        said = str(told.get("error_message") or "")[:200]
        n = min(_whole(told.get("num_media")), MEDIA_MOST)
        changed = False
        with self._lock:
            known = self.store.by_sid(sid)
            if known is None and not inbound:
                body = str(told.get("body") or "")
                mine = self.store.unsent(phone, body, _when(told, now_ms) - 5 * 60 * 1000)
                if mine is not None:
                    # the hub sent it and never heard Twilio's answer: this is it
                    known = self.store.change(mine.text_id, sid=sid)
                    changed = True
            if known is None:
                text = Text(
                    text_id=uuid.uuid4().hex,
                    phone=phone,
                    inbound=inbound,
                    body=str(told.get("body") or "")[: BODY_MAX * 2],
                    at_ms=_when(told, now_ms),
                    state=state,
                    sid=sid,
                    channel=channel_of(told.get("from"), told.get("to"), pictures=n),
                    pictures_n=n,
                    code=code if state == FAILED else None,
                    said=said if state == FAILED else "",
                    kind=STAFF if inbound else ELSEWHERE,
                )
                known = self.store.add(text, name=self._name(phone))
                if known is None:
                    return False
                changed = True
                if inbound:
                    self._heard_stop(known)
            elif not inbound:
                channel = channel_of(told.get("from"), told.get("to"), pictures=known.pictures_n or n)
                if channel != known.channel and channel == "rcs":
                    known = self.store.change(known.text_id, channel=channel) or known
                    changed = True
                if self._settle(known, state, code=code, said=said) is not None:
                    changed = True
        if known is not None and n > len(known.pictures) and pictures is not None:
            found = pictures(sid)  # Twilio is asked outside the lock: nobody's text waits for it
            if found:
                listed = tuple(found)[:MEDIA_MOST]
                self.store.change(known.text_id, pictures=listed, pictures_n=max(n, len(listed)))
                changed = True
        return changed

    def _heard_stop(self, text: Text) -> None:
        """A customer's text that is one of the phone companies' words: STOP ends the texts to them, START
        lets them go again. Twilio acts on the word by itself; this is the conversation saying so."""
        word = text.body.strip().lower()
        if word in STOP_WORDS:
            self.store.set_thread(text.phone, stopped_ms=text.at_ms)
        elif word in START_WORDS:
            thread = self.store.thread(text.phone)
            if thread is not None and thread.stopped_ms is not None and thread.stopped_ms <= text.at_ms:
                self.store.set_thread(text.phone, stopped_ms=None)

    # -- what the staff do

    def wrap(self, phone: str) -> tuple[str, str]:
        """What stands before and after the first text to a number that never texted the restaurant and was
        never texted by it: who it is from, and how to make it stop. Nothing for a conversation that has
        begun."""
        thread = self.store.thread(phone)
        if thread is not None and thread.last is not None:
            return "", ""
        return (f"{self.location}: " if self.location else ""), "\nReply STOP to opt out."

    def compose(
        self,
        to: object,
        body: object,
        *,
        by_id: str,
        by_name: str,
        device: str = "",
        text_id: str = "",
        name: str = "",
        pictures: Sequence[bytes] = (),
        files: Sequence[tuple[str, bytes]] = (),
        link: Callable[[str, int], tuple[str, str]] | None = None,
    ) -> tuple[Text, bool]:
        """A text a person typed, written down as waiting to go: the text, and whether it is new (False for
        one a screen sent twice under the same id: it is not sent again). `pictures` go with it and are kept
        on the hub, for Twilio to fetch and for the screens to show.

        `files` (each its name and what it holds) are kept the same way. One a text carries goes in the
        text (`pos.text_out.carried_as`), while the text's files that are no pictures stay under
        `text_out.CARRIED_BYTES` together. Any other goes as a link at the end of the words: `link` makes
        one, of the file's name as a link may hold it and of until when it is to be good (seconds), and
        gives the link's token and the link. A text's pictures come first in what it carries, then the
        files that went in it, then the ones that went as links.

        Refused for no number, neither words nor a picture nor a file, too many of them, a picture that is
        none a text carries, an empty file, a file that needs a link where none can be made (`no_way`), and
        a customer who answered STOP."""
        phone = number_of(to)
        if phone is None:
            raise Refused("no_number", "That is not a number a text can go to.")
        words = clean_body(body)
        if not words and not pictures and not files:
            raise Refused("no_text", "A text needs some words.")
        if text_id and not _TEXT_ID.fullmatch(text_id):
            raise Refused("bad_id", "That is no id for a text.")
        if len(pictures) + len(files) > SEND_MOST:
            what = "pictures and files" if files else "pictures"
            raise Refused("too_many", f"A text carries {SEND_MOST} {what} at the most.")
        kinds = [picture_kind(data) for data in pictures]
        if not all(kinds):
            raise Refused("bad_picture", "A text carries a JPEG, a PNG or a GIF. That picture is none of them.")
        if any(not data for _, data in files):
            raise Refused("bad_file", "That file is empty.")
        if sum(len(data) for data in pictures) + sum(len(data) for _, data in files) > SEND_BYTES:
            what = "pictures and files" if files else "pictures"
            raise Refused("too_big", f"Those {what} are too big together for one text.")
        went_in, went_as_links = self._sorted(files)
        with self._lock:
            if text_id:
                again = self.store.get(text_id)
                if again is not None:
                    return again, False
            thread = self.store.thread(phone)
            if thread is not None and thread.stopped_ms is not None:
                raise Refused("stopped", "They answered STOP: no text goes to them until they text START.")
            now_ms = self._now_ms()
            carried = [Picture("", kind or "") for kind in kinds]
            held = list(pictures)
            for called, type_, data in went_in:
                carried.append(Picture("", type_, called))
                held.append(data)
            links: list[str] = []
            for called, type_, data in went_as_links:
                if link is None:
                    raise Refused("no_way", "That file needs the hub's way in from the internet.")
                token, url = link(
                    text_out.plain_name(called, text_out.LINK_NAME_MOST, type_), (now_ms + PICTURES_KEPT_MS) // 1000
                )
                carried.append(Picture("", type_, called, token))
                held.append(data)
                links.append(url)
            before, after = self.wrap(phone)
            said = "\n".join([words, *links]).strip()
            # a picture alone still says who it is from the first time: the name without its colon
            head = f"{before}{said}" if said else before.rstrip().removesuffix(":")
            whole = f"{head}{after}".strip()
            if len(whole) > BODY_MAX:
                raise Refused("too_long", f"A text holds {BODY_MAX} letters at the most.")
            text = Text(
                text_id or uuid.uuid4().hex,
                phone,
                False,
                whole,
                now_ms,
                WAITING,
                channel="mms" if pictures or went_in else "sms",
                pictures=tuple(carried),
                pictures_n=len(carried),
                by_id=by_id,
                by_name=by_name,
                device=device[:80],
            )
            kept = self.store.add(text, name=clean_name(name) or self._name(phone))
            if kept is None:
                raise Refused("bad_id", "That id is another text's.")
            self._mine(kept)
            try:
                for n, data in enumerate(held):
                    self.store.keep_picture(f"{OWN}{kept.text_id}", n, carried[n].type, data, now_ms)
                    if carried[n].link:
                        where = f"{kept.text_id}/{n}".encode()
                        self.store.keep_picture(f"{LINKED}{carried[n].link}", 0, POINTER, where, now_ms)
            except Exception:
                self.store.drop(kept.text_id)  # a text whose pictures the hub does not hold cannot go
                raise
            # whoever answers has read what they answer
            self.store.set_thread(phone, read_seq=self.store.top_seq(phone), read_by=by_name)
        self.tell()
        return kept, True

    @staticmethod
    def _sorted(
        files: Sequence[tuple[str, bytes]],
    ) -> tuple[list[tuple[str, str, bytes]], list[tuple[str, str, bytes]]]:
        """The files of a text by the way each goes: in the text, and as a link. Each with its name as it
        is kept and what it is. A picture among them goes in the text whatever it weighs: Twilio makes a
        picture as small as the customer's phone company wants it. The others go in while they fit."""
        went_in: list[tuple[str, str, bytes]] = []
        as_links: list[tuple[str, str, bytes]] = []
        room = text_out.CARRIED_BYTES
        for called, data in files:
            called = text_out.clean_name(called) or "file"
            picture = picture_kind(data)
            if picture is not None:
                went_in.append((called, picture, data))
                continue
            type_ = text_out.type_of(called, data)
            if text_out.carried_as(called, data) is not None and len(data) <= room:
                room -= len(data)
                went_in.append((called, type_, data))
            else:
                as_links.append((called, type_, data))
        return went_in, as_links

    def linked_file(self, token: str) -> tuple[str, str, bytes] | None:
        """The file a link leads to, by the link's token: its name, what it is, and the file. None where
        the hub wrote no such token down, and where it keeps the file no longer."""
        pointer = self.store.picture(f"{LINKED}{token}", 0)
        if pointer is None or pointer[0] != POINTER:
            return None
        text_id, _, number = pointer[1].decode("ascii", "replace").rpartition("/")
        text = self.store.get(text_id) if number.isdigit() else None
        if text is None or int(number) >= len(text.pictures) or text.pictures[int(number)].link != token:
            return None
        kept = self.store.picture(f"{OWN}{text_id}", int(number))
        return None if kept is None else (text.pictures[int(number)].name, kept[0], kept[1])

    def sent_picture(self, text_id: str, n: int) -> tuple[str, bytes] | None:
        """A picture or a file the staff sent with a text, as the hub keeps it: what it is, and the picture.
        None where the hub holds none (it was never there, or it is older than the hub keeps them)."""
        return self.store.picture(f"{OWN}{text_id}", n)

    def read(self, phone: str, *, by: str) -> Thread | None:
        """Somebody opened the conversation: the customer's texts in it are read, for everybody."""
        with self._lock:
            thread = self.store.thread(phone)
            if thread is None:
                return None
            top = self.store.top_seq(phone)
            if top <= thread.read_seq:
                return thread
            thread = self.store.set_thread(phone, read_seq=top, read_by=by)
        self.tell()
        return thread

    def name(self, phone: str, name: str) -> None:
        """What the orders call this number now: kept on its conversation for the list."""
        name = clean_name(name)
        thread = self.store.thread(phone)
        if thread is not None and name and name != thread.name:
            try:
                self.store.set_thread(phone, name=name)
            except ReadOnlyError:
                return
            self.tell()

    def threads(self, *, q: str = "", limit: int = THREADS) -> dict[str, Any]:
        """The conversations for a list, the newest first, and how many hold something nobody has opened."""
        return {
            "unread": self.store.unread(),
            "threads": [thread.as_json() for thread in self.store.threads(q=q, limit=max(1, min(limit, THREADS)))],
        }

    def thread(self, phone: str, *, before_ms: int | None = None, limit: int = PAGE) -> dict[str, Any]:
        """One conversation: its texts, the oldest first (the newest `limit`, or those before `before_ms`),
        whether there are older ones (`more`), and what the first text to this number would be wrapped in.

        A screen asks for the page before this one by the moment of its oldest text, and Twilio's moments
        are whole seconds: a page never ends in the middle of the texts of one moment, or the rest of them
        would be on neither page. Such a page is longer than `limit` by the rest of its oldest moment."""
        limit = max(1, min(limit, PAGE))
        thread = self.store.thread(phone) or Thread(phone)
        texts = self.store.texts(phone, before_ms=before_ms, limit=limit + 1)
        more = len(texts) > limit
        page = texts[-limit:]
        while more and texts[0].at_ms == page[0].at_ms:
            texts = self.store.texts(phone, before_ms=page[0].at_ms, before_seq=page[0].seq, limit=PAGE)
            same = [text for text in texts if text.at_ms == page[0].at_ms]
            more = len(same) < len(texts) or len(texts) == PAGE
            page = same + page
            if not same:
                break
        before, after = self.wrap(phone)
        return {
            "thread": thread.as_json(),
            "texts": [text.as_json() for text in page],
            "more": more,
            "wrap": {"before": before, "after": after},
        }


def _further(old: str, new: str) -> str:
    """Where a text stands after it was told `new` while it stood at `old`: never back. A text that failed
    stays failed unless the phone company says it arrived after all."""
    if old == new or new == RECEIVED or old == RECEIVED:
        return old
    if new == FAILED:
        return old if old in (DELIVERED, READ) else FAILED
    if old == FAILED:
        return new if new in (DELIVERED, READ) else FAILED
    return new if _RANK.get(new, -1) > _RANK.get(old, -1) else old


class Hears(Protocol):
    """What the hub asks Twilio with (`pos.twilio.TwilioMessenger`)."""

    def heard(self, since_ms: int) -> list[dict[str, Any]] | None: ...

    def one(self, sid: str) -> dict[str, Any] | None: ...

    def pictures_of(self, sid: str) -> list[Picture] | None: ...


HISTORY_MS = 3 * 24 * 3600 * 1000
"""How far back Twilio is asked the first time, and after the hub was off for long: three days."""
WINDOW_MS = 15 * 60 * 1000
"""How far before the last asking each asking reaches: what Twilio said of a text can change for a while
after it was sent (delivered, read, not delivered), and a text can show up late."""
QUICK_SECONDS = 5.0
"""How often Twilio is asked while a screen is on."""
SLOW_SECONDS = 30.0
"""How often while none is: the texts are still written down, for whoever turns a screen on next."""


class Listener:
    """Asks Twilio for the texts that came, now and then, and hands each to `Texts.take`.

    Twilio would rather tell: it calls an address on the internet the moment a text comes. A hub has none
    (docs/text-inbox.md, "How a text reaches the hub"), so it asks instead: the list of the account's
    messages since a little before it last asked. A text therefore shows a few seconds after it came, and
    nothing outside the building has to be set up.

    Where Twilio can reach the hub after all (`pos.online.twilio_way`) it calls the moment a text comes or
    changes, and `hear` asks for that one text at once. The asking goes on beside it: it is the net under
    a call that did not arrive.

    Each text is written down by itself. One that the hub's rules or its database will not take is said once
    in the hub's lines and passed by: Twilio lists it again at every asking for a quarter of an hour
    (`WINDOW_MS`), and the texts that came after it must not wait behind it.

    `source` gives what Twilio is asked with now, None while the hub has no Twilio account. `screens` says
    how many screens are on: with none the asking slows down."""

    def __init__(
        self,
        texts: Texts,
        source: Callable[[], Hears | None],
        *,
        now: Callable[[], float] = time.time,
        ticks: Callable[[], float] = time.monotonic,
        screens: Callable[[], int] | None = None,
    ) -> None:
        self.texts = texts
        self._source = source
        self._now = now  # the clock on the wall: the moments written down, and since when Twilio is asked
        self._ticks = ticks  # the one that only counts: every wait (the wall's is set, and set back)
        self._screens = screens
        self._asked_ms: int | None = None
        self._last_round: float | None = None  # by `ticks`; None before the first
        self._tidied_ms = 0
        self._thread: threading.Thread | None = None
        self._stopping = threading.Event()  # set to end the loop `start` began; each start has its own
        self.ok: bool | None = None
        """Whether the last asking was answered; None before the first."""
        self.at_ms: int | None = None
        """When Twilio last answered."""
        self.called_ms: int | None = None
        """When Twilio last called the hub about a text; None where it never has."""
        self._called: list[float] = []  # when the calls of the last minute came
        self._unkept: dict[str, float] = {}  # the texts said to be unwritten in the last hour, and when
        self._lock = threading.Lock()

    def about(self) -> dict[str, Any]:
        """How the asking stands, for a screen: whether Twilio answered the last time, and when it last did."""
        return {"ok": self.ok, "at_ms": self.at_ms}

    def round(self) -> int:
        """Asks Twilio once. Gives how many texts were new or changed, the ones counted in that a hub
        before this one left waiting and that are marked as not sent now (`Texts.left_waiting`); nothing on
        a hub without an account, and on one whose database is a standby (the hub that has the database
        asks)."""
        source = self._source()
        if source is None:
            self.ok = None
            return 0
        if not self.texts.store.writable():
            return 0
        now_ms = int(self._now() * 1000)
        last = self._asked_ms if self._asked_ms is not None else self.texts.store.newest_ms()
        since = max(now_ms - HISTORY_MS, (last or 0) - WINDOW_MS)
        heard = source.heard(since)
        if heard is None:
            self.ok = False
            return 0
        self.ok, self.at_ms, self._asked_ms = True, now_ms, now_ms
        changed = 0
        for told in reversed(heard):  # Twilio lists the newest first: they are written down as they came
            took = self._take(told, source)
            if took is None:
                break  # the hub cannot write now: the next asking has the rest
            if took:
                changed += 1
        else:
            # Twilio said what it has, and all of it is written down: what a hub before this one left
            # waiting to go and Twilio does not know never went (once in a hub's life)
            changed += self.texts.left_waiting()
        if changed:
            self.texts.tell()  # the screens read what came
        if now_ms - self._tidied_ms > 3600 * 1000:
            self._tidied_ms = now_ms
            try:
                self.texts.store.drop_pictures(now_ms - PICTURES_KEPT_MS)
            except ReadOnlyError:
                pass
        return changed

    def hear(self, sid: str) -> bool:
        """Twilio called the hub about this text (its own name for it): it came, or something became of it.
        Nothing of the call is believed but the name: Twilio itself is asked for that text, and what it
        answers is written down like a row of its list. Whether anything changed. Nothing on a hub without
        an account, on a standby, and past `HEARD_A_MINUTE` calls in a minute: the next asking has it."""
        source = self._source()
        if source is None:
            return False
        now = self._ticks()
        with self._lock:
            self._called = [at for at in self._called if at > now - 60]
            if len(self._called) >= HEARD_A_MINUTE:
                return False
            self._called.append(now)
            self.called_ms = int(self._now() * 1000)
        if not self.texts.store.writable():
            return False
        told = source.one(sid)
        if told is None:
            return False
        if not self._take(told, source):
            return False
        self.texts.tell()
        return True

    def _take(self, told: Mapping[str, Any], source: Hears) -> bool | None:
        """Hands one text to `Texts.take`, by itself: whether anything changed, and None where the hub cannot
        write now (a standby, a database that is away), which is where an asking stops.

        What a text makes go wrong by what is in it is that text's alone: a value no rule or store takes, a
        row the database refuses. It is said once, with the place in the code and without the error's words,
        which can quote what the customer wrote, and it counts as unchanged: the asking goes on to the next
        text, and this one is tried again while Twilio lists it."""
        try:
            return self.texts.take(told, pictures=source.pictures_of)
        except ReadOnlyError:
            return None
        except (ValueError, TypeError, LookupError, ArithmeticError, psycopg.Error) as err:
            if not self.texts.store.writable():
                return None
            sid = one_line(str(told.get("sid") or ""))[:40]
            now = self._ticks()
            with self._lock:
                self._unkept = {name: at for name, at in self._unkept.items() if at > now - 3600}
                say = sid not in self._unkept and len(self._unkept) < UNKEPT_AN_HOUR
                if say:
                    self._unkept[sid] = now
            if say:
                trace = "".join(traceback.format_tb(err.__traceback__)[-3:])
                log.error("texts: text %s could not be written down (%s)\n%s", sid, type(err).__name__, trace)
            return False

    def due(self) -> bool:
        """Whether it is time to ask: every few seconds with a screen on, less often with none."""
        if self._last_round is None:
            return True
        quiet = self._ticks() - self._last_round
        watched = self._screens is None or self._screens() > 0
        return quiet >= (QUICK_SECONDS if watched else SLOW_SECONDS)

    def turn(self) -> bool:
        """Asks Twilio if it is time to (`due`). Whether it asked."""
        if not self.due():
            return False
        self._last_round = self._ticks()
        self.round()
        return True

    def start(self, tick: float = 1.0) -> None:
        """A daemon that asks whenever it is due, until the hub stops (`stop`). Nothing where it runs."""
        with self._lock:
            if self._thread is not None:
                return
            stopping = self._stopping = threading.Event()

            def loop() -> None:
                while not stopping.is_set():
                    try:
                        self.turn()
                    except Exception:  # noqa: BLE001 - an asking that goes wrong must never be the last one
                        if stopping.is_set():
                            return  # the hub is stopping: what the last asking met on its way out is no news
                        self.ok = False
                        log.error("texts: asking Twilio went wrong\n%s", traceback.format_exc(limit=3, chain=False))
                    stopping.wait(tick)

            self._thread = threading.Thread(target=loop, name="texts-in", daemon=True)
            self._thread.start()

    def stop(self, timeout: float = 2.0) -> None:
        """Ends the asking `start` began, in the middle of its wait, and waits `timeout` seconds at the most
        for the asking it is in. Nothing where none runs; `start` begins it again."""
        with self._lock:
            thread, self._thread = self._thread, None
            self._stopping.set()
        if thread is not None and thread is not threading.current_thread():
            thread.join(timeout)


__all__ = [
    "BODY_MAX",
    "OWN",
    "SEND_BYTES",
    "SEND_MOST",
    "DELIVERED",
    "ELSEWHERE",
    "FAILED",
    "READ",
    "RECEIVED",
    "RESTARTED",
    "SENT",
    "WAITING",
    "Hears",
    "Listener",
    "PgTextStore",
    "Picture",
    "ReadOnlyError",
    "Refused",
    "Text",
    "TextStore",
    "Texts",
    "Thread",
    "channel_of",
    "default_text_store",
    "number_of",
    "picture_kind",
]
