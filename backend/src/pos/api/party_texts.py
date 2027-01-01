"""The text that tells a party on the waitlist its table is ready (docs/waitlist.md, "A text when the table is
ready").

The waitlist knows who waits and the number they left (`pos.waitlist`). The conversations know what went to
a number, what became of it and what the guest answered (`pos.texts`). Neither knows of the other
(docs/module-map.md, "The modules at the root"), and nothing of a text is written on the party: what the list
says of one is read from its conversation each time. This module joins the two, for the waitlist's routes
(`pos.api.waitlist`):

- a host's tap sends the text (`send_ready`) and, for a few seconds, takes it back (`take_back`);
- each party still waiting says what became of its text and what the guest wrote since (`with_texts`);
- a party that was texted counts as told for the wait the next one is told (`as_called`).

**Which text is a party's**: the newest of this kind to the number it left, written down since it came. So a
number that is put right reads as not texted, and a guest who comes a second time in one evening begins
anew. Two parties that left the same number say the same of it: it went to both.

None of these is a route, and none of them decides who may: the route asks.
"""

from __future__ import annotations

import logging
from collections.abc import Mapping, Sequence
from dataclasses import replace
from typing import TYPE_CHECKING, Any, Protocol

import psycopg

from ..messaging import TABLE, table_text
from ..texts import FAILED, WAITING, Refused, Text, Thread, number_of
from ..twilio import TwilioMessenger

if TYPE_CHECKING:
    from ..identity.staff import Staff
    from ..messaging import Messenger
    from ..texts import Texts
    from ..waitlist import Party, Waitlist

log = logging.getLogger(__name__)

HELD = 7.0
"""For how long the text waits in the line before it goes, in seconds: until then a tap by mistake is taken
back. A guest does not notice them, and a host who tapped the wrong row has no other chance."""
OFFERED = 5
"""For how long the screen that sent it offers to take it back, in seconds. Less than `HELD`, by more than a
tap takes to reach the hub: what is offered can still be done."""
UNREADABLE = (ValueError, TypeError, LookupError, ArithmeticError, RuntimeError, OSError, psycopg.Error)
"""What reading the conversations can fail with: the database away, or a row in it that makes no sense."""


class Texting(Protocol):
    """What it takes of the hub (`app.state`) to text a waiting party and to say what became of it: the
    conversations, and the messenger that sends."""

    messenger: Messenger
    texts: Texts


def _twilio(state: Texting) -> TwilioMessenger | None:
    messenger = state.messenger
    return messenger if isinstance(messenger, TwilioMessenger) else None


def _sent(texts: Sequence[Text], since_ms: int) -> list[Text]:
    """The texts of this kind among a number's, from when the party came, in the order they were written."""
    return [text for text in texts if text.kind == TABLE and not text.inbound and text.at_ms >= since_ms]


def send_ready(
    state: Texting, waitlist: Waitlist, party_id: str, *, by: Staff, again: bool = False, text_id: str | None = None
) -> tuple[Party, dict[str, Any] | None]:
    """A host tapped that the table of a waiting party is ready: the party is texted. Gives the party, and
    the text while it can still be taken back: its `id`, the `words` the guest will read, and for how many
    more `seconds` to offer it; None once they are over (or the line would not take it).

    One that was texted already is texted no second time, however many hosts tapped, unless this is asked
    for (`again`) or the text before did not go. `text_id` is what the screen calls the text: sent twice
    under it, it is one text (`pos.api.once`).

    The text is written in the conversation at once, while nobody else changes the party
    (`Waitlist.while_waiting`), and goes `HELD` seconds later. Refused for a hub without a texting service,
    a party that left no number a text can go to, and a guest who answered STOP."""
    messenger = _twilio(state)
    if messenger is None:
        raise Refused("no_service", "This hub has no Twilio account yet: Location, Keys and connections.")
    texts = state.texts

    def write(party: Party) -> tuple[Text, bool]:
        phone = number_of(party.phone)
        if phone is None:
            raise Refused("no_number", f"{party.name} left no number a text can go to.")
        before = _sent(texts.store.since([phone], party.at_ms), party.at_ms)
        if before and before[-1].state != FAILED and not again:
            return before[-1], False
        return texts.compose(
            phone,
            table_text(party.name, location=texts.location),
            by_id=by.staff_id,
            by_name=by.name,
            text_id=text_id or "",
            name=party.name,
            kind=TABLE,
        )

    party, (text, new) = waitlist.while_waiting(party_id, write)
    if new:
        messenger.deliver(text.text_id, text.phone, text.body, kind=TABLE, after=HELD)
        text = texts.store.get(text.text_id) or text  # too many in an hour: the line says so at once
    # (a second host who taps, and a tap that is sent again, get what is left of the time)
    left = OFFERED - max(0, waitlist.now_ms() - text.at_ms) // 1000
    if text.state != WAITING or left < 1:
        return party, None
    return party, {"id": text.text_id, "words": text.body, "seconds": left}


def take_back(state: Texting, waitlist: Waitlist, party_id: str, *, text_id: str | None = None) -> Party:
    """The host tapped by mistake: the text is taken out of the line and of its conversation, as if nobody had
    sent it. `text_id` says which one; left out, it is the party's newest. One that is not there was taken
    back already (this is asked again when an answer is lost), and one that did not go needs no taking
    back. A party that sat down or left meanwhile is spared it too: to be seated stops no text by itself,
    since a host may mark the table and text the guest in to it. Refused (`already_sent`) for one that is on
    its way to the guest."""
    texts = state.texts

    def unwrite(party: Party) -> None:
        if text_id is not None:
            text = texts.store.get(text_id)
        else:
            phone = number_of(party.phone)
            before = _sent(texts.store.since([phone], party.at_ms), party.at_ms) if phone is not None else []
            text = before[-1] if before else None
        if text is None or text.kind != TABLE or text.state == FAILED:
            return
        messenger = _twilio(state)
        if messenger is None or not messenger.take_back(text.text_id, text.phone, text.body):
            raise Refused("already_sent", "The text has gone already.")
        texts.unsay(text.text_id)

    party, _ = waitlist.while_waiting(party_id, unwrite, or_gone=True)
    return party


def with_texts(state: Texting, rows: Sequence[Mapping[str, Any]], *, may: bool) -> list[dict[str, Any]]:
    """Each of these parties, all still waiting, with `text`: what the conversation under its number says of
    it since it came, or None where the hub sends no texts or the party left no number a text can go to.
    `may` is whether whoever asks holds the power to text with guests: to anybody else it is said that the
    party was texted and what became of it, and nothing the guest wrote.

    It reads the conversations once for all of them. A read that fails is logged and says None: the host is
    told who waits whether or not the texts can be read."""
    numbers = {row["id"]: number_of(row["phone"]) for row in rows} if _twilio(state) is not None else {}
    phones = {phone for phone in numbers.values() if phone is not None}
    written: dict[str, list[Text]] = {phone: [] for phone in phones}
    threads: dict[str, Thread] = {}
    if phones:
        try:
            for text in state.texts.store.since(phones, min(row["at_ms"] for row in rows)):
                written[text.phone].append(text)
            threads = state.texts.store.bare(phones)
        except UNREADABLE:
            log.exception("what became of the waiting parties' texts could not be read")
            numbers = {}
    told: list[dict[str, Any]] = []
    for row in rows:
        phone = numbers.get(row["id"])
        says = None if phone is None else _says(written[phone], threads.get(phone), row["at_ms"], may=may)
        told.append({**row, "text": says})
    return told


def _says(texts: Sequence[Text], thread: Thread | None, since_ms: int, *, may: bool) -> dict[str, Any]:
    """What a number's texts, in the order they were written down, say of a party that came at `since_ms`.

    `wrote` is the guest's newest text since then. One that somebody has read, and that the party was texted
    after, is an old matter and left out."""
    sent = _sent(texts, since_ms)
    last = sent[-1] if sent else None
    came = [text for text in texts if text.inbound and text.at_ms >= since_ms]
    unread = sum(1 for text in came if thread is None or text.seq > thread.read_seq)
    wrote = came[-1] if came and (unread or last is None or came[-1].seq > last.seq) else None
    return {
        "can": may,
        "stopped": may and thread is not None and thread.stopped_ms is not None,
        "state": last.state if last is not None else "",
        "at_ms": last.at_ms if last is not None else None,
        "said": last.said if last is not None else "",
        "wrote": wrote.in_short() if may and wrote is not None else None,
        "unread": unread if may else 0,
    }


def as_called(state: Texting, parties: Sequence[Party]) -> list[Party]:
    """Tonight's parties, with each that was texted that its table is ready counted as called then, for the
    wait to tell the next one (`pos.waitlist.suggestions`): it stands in line for a table no more. A call by
    voice that came first stays; a text that did not go told nobody. Where the texts cannot be read, the calls
    by voice alone count."""
    numbers = {party.party_id: number_of(party.phone) for party in parties}
    phones = {phone for phone in numbers.values() if phone is not None}
    if not phones:
        return list(parties)
    try:
        texts = state.texts.store.since(phones, min(party.at_ms for party in parties))
    except UNREADABLE:
        log.exception("which parties were texted that their table is ready could not be read")
        return list(parties)
    counted: list[Party] = []
    for party in parties:
        mine = [text for text in texts if text.phone == numbers[party.party_id] and text.state != FAILED]
        told = next((text.at_ms for text in _sent(mine, party.at_ms)), None)
        if told is not None and (party.called_ms is None or told < party.called_ms):
            party = replace(party, called_ms=told)
        counted.append(party)
    return counted
