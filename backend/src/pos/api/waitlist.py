"""The waitlist on the wire. The rules live in `pos.waitlist`; these are the calls.

- `GET /waitlist`: tonight's list. `waiting` are the parties still waiting, in the order they came, each with
  `id`, `name`, `size`, `phone`, `quoted_minutes` (null: no time was given), `note`, `at_ms`, `by`,
  `called_ms`, the moments its wait changes colour: `amber_ms` and `due_ms` (red), and `tags`, the words a
  manager put on its phone number in the guest list (`pos.guest_tags`; none for no number). `earlier` are the
  ones that went off the list tonight, the last to go first, with `status` (`seated` or `left`), `table`,
  `table_label`, `order_id`, `left_why`, `ended_by` and `waited_minutes`. `counts` has how many parties and
  guests wait, how many were seated or left, and the `average_wait_minutes` of the seated. `quotes` are the
  waits to offer as buttons. Every stamp is the hub's clock; the answer does not say what time it is now, so
  a list nobody changed reads as unchanged (304). With `bonus=true`, each party still waiting also says the
  bonus that is due its number (docs/points.md, "The bonus in the host's book"): `back_due`, what a check of
  today would earn the guest for coming back, and `first_due`, what it would earn a number that is new
  (points; 0 for none, never both). A count, for the host to say at the door. A screen that does not ask is
  answered as before. Each party still waiting also has `text` (`pos.api.party_texts`): what became of the
  text that its table is ready, and what the guest wrote since; null where the hub sends no texts or the
  party left no number one can go to. `can` (whoever asks may text with guests, the power `texts`),
  `stopped` (the guest answered STOP), `state` (empty: not texted; `waiting`, `sent`, `delivered`, `read`,
  `failed`), `at_ms` and `said` (why it did not go) of the newest such text, `wrote` (the guest's newest
  text, as a list of conversations says one) and `unread` (how many nobody has opened). Who asks is known
  from the token of their sign-in; with none, `can` is false and nothing the guest wrote is said.
- `GET /waitlist/suggest`: the wait to tell a party that comes now (`pos.waitlist.suggestions`). `suggest` has
  a row for each band of sizes tonight's list says enough about: `from` and `to` (guests), `minutes` (the
  wait to mark, one of `quotes`), `about_minutes`, `by` (`pace` or `longest`), `ahead`, `each_minutes`,
  `longest_minutes`, `seated` and `like`. It reads the clock, names nobody and changes nothing; a screen
  asks it when a party is being added.
- `POST /waitlist` `{staff_id, name, size, phone, quoted_minutes, note, id}`: puts a party on the list.
  409 `too_many` past sixty waiting. `id` is what the screen calls the party (`pos.api.once`): sent twice,
  it is put on the list once, and the second answer is the list with the party as it stands.
- `PUT /waitlist/{id}` (the same body, without `id`): puts right what a waiting party told the host.
- `POST /waitlist/{id}/called` `{staff_id, on}`: the party was told its table is ready (or `on: false`).
- `POST /waitlist/{id}/text` `{staff_id, on, again, id}`: texts a waiting party that its table is ready
  (docs/waitlist.md, "A text when the table is ready"). `on: false` takes the text back while it has not
  gone; `id` is what the screen calls the text, so a tap sent twice is one text, and which one to take
  back. A party that was texted already is texted no second time without `again`, unless the text before
  did not go. The answer has `held` beside the list: the `id` and `words` of the text while it can be taken
  back (for a party that went off the list meanwhile too), and for how many `seconds` to offer that; null
  otherwise. 403 `not_allowed` without the power `texts`, 409 `no_service` without a Twilio account, 409
  `stopped` for a guest who answered STOP, 409 `already_sent` for one that cannot be taken back any more, 422
  `no_number`.
- `POST /waitlist/{id}/seat` `{staff_id, table, order_id}`: the party sat down at that table; `order_id` is the
  check opened for it. 404 `unknown_table` for a table the floor plan does not have.
- `POST /waitlist/{id}/left` `{staff_id, why}`: it went off the list without a table (`left` or `no_show`).
- `POST /waitlist/{id}/back` `{staff_id}`: it is put back where it stood.

Anyone signed in can keep the list; only who holds the power `texts` texts a party from it. Who that is
comes from the token of their sign-in, which the screen sends with every call, and not from `staff_id`
(`pos.api.auth.acting`): 401 `signed_out` with nobody signed in. Every change answers with the list as it
stands now and the `party` that changed, and tells the screens on the change feed (`waitlist`). What becomes
of a text and what a guest answers is told there as `texts`. Each change takes `bonus=true` too (in the
address, as the read does): the answer then says the bonus that is due each party still waiting, so the
screen that made the change goes on showing it.

A party that is not waiting any more answers 409 `not_waiting`; one that is not on tonight's list 404
`unknown_party`.
"""

from __future__ import annotations

from typing import TYPE_CHECKING, Any, Protocol

from fastapi import FastAPI, HTTPException
from pydantic import BaseModel, Field

from ..floor import Drawing, plan_of
from ..guest_tags import with_tags
from ..identity.powers import holds
from ..identity.staff import Staff
from ..texts import ReadOnlyError as TextsReadOnly
from ..texts import Refused as NotTexted
from ..waitlist import Party, ReadOnlyError, Refused, Waitlist
from .answers import gives
from .answers.host import PartyChanged, PartyTexted, Tonight, WaitSuggestions
from .auth import Signing, acting, signed_in
from .once import named
from .party_texts import Texting, as_called, send_ready, take_back, with_texts
from .seated import Bonuses, Noting, note_guest, with_dues

if TYPE_CHECKING:
    from ..guest_tags import GuestTags
    from ..settings import SettingStore
    from .feed import ChangeFeed


TEXTS = "texts"
"""The power to text with guests (docs/roles.md): what it takes to text a party from the list, and to read
there what it wrote."""
CONFLICTS = ("too_many", "not_waiting", "no_service", "stopped", "already_sent")
"""What is refused for how things stand and not for what was asked: a 409."""


class WhoIn(BaseModel):
    staff_id: str = Field(max_length=120)


class PartyIn(WhoIn):
    name: str = Field(max_length=200)
    size: int
    phone: str = Field("", max_length=200)
    quoted_minutes: int | None = None
    note: str = Field("", max_length=400)


class NewPartyIn(PartyIn):
    id: str | None = named("the party")


class CalledIn(WhoIn):
    on: bool = True


class TextedIn(WhoIn):
    on: bool = True
    again: bool = False
    id: str | None = named("the text")


class SeatIn(WhoIn):
    table: str = Field(max_length=80)
    order_id: str = Field("", max_length=80)


class LeftIn(WhoIn):
    why: str = Field("left", max_length=40)


class Needs(Signing, Noting, Bonuses, Drawing, Texting, Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    feed: ChangeFeed
    guest_tags: GuestTags
    settings: SettingStore
    waitlist: Waitlist


def add_waitlist(app: FastAPI) -> None:
    hub: Needs = app.state

    def waitlist() -> Waitlist:
        return hub.waitlist

    def known(staff_id: str) -> Staff:
        return acting(hub, staff_id)  # whoever signed in at the screen

    def may_text(person: Staff) -> bool:
        """Whether this person may text with guests, by the location's table of who may do what."""
        return holds(hub.settings.get("powers"), person.role, TEXTS)

    def asker() -> Staff | None:
        """Who asks, by the sign-in that came with the call. None where none came or it ran out: the list is
        read all the same, and then says nothing a guest wrote."""
        try:
            return signed_in(hub)
        except HTTPException:
            return None

    def refused(err: Refused | NotTexted) -> HTTPException:
        status = 404 if err.code.startswith("unknown_") else 409 if err.code in CONFLICTS else 422
        return HTTPException(status, {"error": err.code, "message": err.message})

    def tagged(told: dict[str, Any]) -> dict[str, Any]:
        """Tonight's list with, on each party, the tags its number carries in the guest list: the host
        sees who is waiting."""
        carried = hub.guest_tags.all()
        told["waiting"] = with_tags(told["waiting"], carried)
        told["earlier"] = with_tags(told["earlier"], carried)
        if "party" in told:
            told["party"] = with_tags([told["party"]], carried)[0]
        return told

    def texted(told: dict[str, Any]) -> dict[str, Any]:
        """Tonight's list with, on each party still waiting, what became of the text that its table is
        ready and what the guest wrote since (`with_texts`)."""
        person = asker()
        may = person is not None and may_text(person)
        told["waiting"] = with_texts(hub, told["waiting"], may=may)
        if told.get("party", {}).get("status") == "waiting":
            told["party"] = with_texts(hub, [told["party"]], may=may)[0]
        return told

    def due(told: dict[str, Any]) -> dict[str, Any]:
        """Tonight's list with, on each party still waiting, the bonus that is due its number
        (`with_dues`): the host can say it at the door."""
        told["waiting"] = with_dues(hub, told["waiting"])
        if told.get("party", {}).get("status") == "waiting":
            told["party"] = with_dues(hub, [told["party"]])[0]
        return told

    def done(change: Any, bonus: bool = False) -> dict[str, Any]:
        """Makes a change, tells the screens, and answers with the list as it stands and the party changed;
        with `bonus`, as the read says it (`due`)."""
        try:
            party: Party = change()
        except (Refused, NotTexted) as err:
            raise refused(err) from err
        except (ReadOnlyError, TextsReadOnly) as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        note_guest(hub, "waitlist", party)  # seated with a number: a guest of that check, for the guest list
        hub.feed.changed("waitlist")
        told = texted(tagged({**waitlist().tonight(), "party": party.as_json()}))
        return due(told) if bonus else told

    @app.get("/waitlist", responses=gives(Tonight))
    def read_waitlist(bonus: bool = False) -> dict[str, Any]:
        """Tonight's waitlist: who is waiting, in the order they came, and who went off it earlier. With
        `bonus`, each party still waiting says the bonus that is due its number."""
        told = texted(tagged(waitlist().tonight()))
        return due(told) if bonus else told

    @app.get("/waitlist/suggest", responses=gives(WaitSuggestions))
    def suggest_wait() -> dict[str, Any]:
        """The wait to tell a party that comes now, by how many they are, from how tonight's parties waited."""
        return waitlist().suggest(lambda parties: as_called(hub, parties))

    @app.post("/waitlist", responses=gives(PartyChanged))
    def add_party(body: NewPartyIn, bonus: bool = False) -> dict[str, Any]:
        """A party is put on the list, behind the ones already waiting. Sent twice under the same `id`, it
        is put there once."""
        staff = known(body.staff_id)
        return done(
            lambda: waitlist().add(
                body.name,
                body.size,
                phone=body.phone,
                quoted_minutes=body.quoted_minutes,
                note=body.note,
                by_id=staff.staff_id,
                by=staff.name,
                party_id=body.id,
            ),
            bonus,
        )

    @app.put("/waitlist/{party_id}", responses=gives(PartyChanged))
    def change_party(party_id: str, body: PartyIn, bonus: bool = False) -> dict[str, Any]:
        """What a waiting party told the host is put right. Its place on the list stays."""
        known(body.staff_id)
        return done(
            lambda: waitlist().change(
                party_id, body.name, body.size, phone=body.phone, quoted_minutes=body.quoted_minutes, note=body.note
            ),
            bonus,
        )

    @app.post("/waitlist/{party_id}/called", responses=gives(PartyChanged))
    def call_party(party_id: str, body: CalledIn, bonus: bool = False) -> dict[str, Any]:
        """The party was told its table is ready, or was not after all."""
        known(body.staff_id)
        return done(lambda: waitlist().call(party_id, body.on), bonus)

    @app.post("/waitlist/{party_id}/text", responses=gives(PartyTexted))
    def text_party(party_id: str, body: TextedIn, bonus: bool = False) -> dict[str, Any]:
        """A waiting party is texted that its table is ready, or the text is taken back before it goes."""
        person = known(body.staff_id)
        if not may_text(person):
            raise HTTPException(403, {"error": "not_allowed", "role": person.role, "power": TEXTS})
        held: dict[str, Any] | None = None

        def change() -> Party:
            nonlocal held
            if not body.on:
                return take_back(hub, waitlist(), party_id, text_id=body.id)
            party, held = send_ready(hub, waitlist(), party_id, by=person, again=body.again, text_id=body.id)
            return party

        return {**done(change, bonus), "held": held}

    @app.post("/waitlist/{party_id}/seat", responses=gives(PartyChanged))
    def seat_party(party_id: str, body: SeatIn, bonus: bool = False) -> dict[str, Any]:
        """The party sat down at a table of the floor plan."""
        staff = known(body.staff_id)
        plan = plan_of(hub)
        table = plan.table(body.table)
        if table is None:
            raise HTTPException(404, {"error": "unknown_table", "message": "The floor plan has no such table."})
        return done(
            lambda: waitlist().seat(party_id, table.id, table_label=table.label, order_id=body.order_id, by=staff.name),
            bonus,
        )

    @app.post("/waitlist/{party_id}/left", responses=gives(PartyChanged))
    def party_left(party_id: str, body: LeftIn, bonus: bool = False) -> dict[str, Any]:
        """The party went off the list without a table: it left, or it did not show when called."""
        staff = known(body.staff_id)
        return done(lambda: waitlist().leave(party_id, body.why, by=staff.name), bonus)

    @app.post("/waitlist/{party_id}/back", responses=gives(PartyChanged))
    def party_back(party_id: str, body: WhoIn, bonus: bool = False) -> dict[str, Any]:
        """A party that went off the list tonight is put back where it stood."""
        known(body.staff_id)
        return done(lambda: waitlist().back(party_id), bonus)
