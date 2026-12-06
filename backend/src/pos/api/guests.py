"""The guest list on the wire. The figures live in `pos.orders.guests`; these are the calls.

- `GET /reports/guests` (manager token): every customer who ordered with a phone number in the last year
  (`first` to `last`, `days` of them), the one that spent most first. Each guest has `phone` (digits),
  `name`, `note`, `tags`, `visits`, `spent`, `per_visit`, `last` and `first` (the days of their latest and
  their first visit of the year), `since_ms` and `orders_ever` (of every order they ever placed), `lately`
  (their visits in the last `regular_days` days), whether they are `regular`, `lapsed` (stopped coming) or
  `new`, and their `favourites` (dishes, most ordered first). `totals` adds the list up. `regular_visits`,
  `regular_days`, `lapsed_days` and `new_days` say what the three words mean. `tags` is every tag there is
  to offer (`pos.guest_tags`), each with how many of the list's `guests` carry it, and `note_max`,
  `tag_max` and `tags_most` are what a note and the tags are held to. `tagged` is every number that carries
  a tag and has no visit in the year (tagged from a reservation or the waitlist before its first order, or
  a guest of long ago), apart from `guests` and counted in none of the figures: rows of the same shape
  with `visits` 0, `spent` "0.00", no `last`, `first` or `per_visit`, under the `name` the number was
  tagged by, by that name. An app that does not know `tagged` shows the list as before. A number a
  manager typed in by hand that never ordered, carries no tag and is on no list from before is a row of
  `tagged` too, with no tag. A row whose number has something typed about it that stands says `typed`
  true (`pos.guest_details`), and is called by the name typed. `name_max`, `email_max` and `address_max`
  are what a name, an e-mail address and an address typed by hand are held to; a hub from before them
  says none, and keeps none.
- `GET /reports/guests/{phone}` (manager token): one guest read closely: `guest` (the same row with more
  favourites), `latest` (their latest visits, each with its day, kind, net and dishes), who wrote the note
  and when (`note_by`, `note_ms`) and who last put the tags on (`tags_by`, `tags_ms`). A number of `tagged`
  is read the same way, with no visit in `latest`. 404 `no_guest` for a number with no visit in the year
  that carries no tag. It says the guest's `email` and `address` too, as whoever takes their order is told
  them (`pos.customers.customer_card`), and under `typed` which of the name, the e-mail address and the
  address a manager typed by hand (`name`, `email`, `address`: each with what was `said`, `by` whom and
  `at_ms`; one that nobody typed is not there, and one whose box was emptied says nothing).
- `GET /reports/guests/tags` (manager token), with `?phone=` or without: what the box that tags a guest
  needs and no more, for a screen that has not read the list (a reservation, a party on the waitlist:
  docs/guest-list.md, "From a reservation or the waitlist"). `tags` is every tag there is to offer, each
  with how many numbers carry it (`guests`: every number, one that never ordered too), `tag_max` and
  `tags_most` what the tags are held to, and for a `phone` the tags it `carried` now with who put them on
  and when (`tags_by`, `tags_ms`). It reads no order. 422 `bad_value` for a `phone` that is no number.
- `GET /reports/guests/payers` (manager token): the `checks` of the year that wait for who paid: several
  guests, no number typed on them and no word, so their money counts for no guest (`waiting` in the list
  above says how many and what they come to). The newest first, each with its `order_id`, `order_no`,
  `table`, `day`, `opened_ms`, `kind`, what it comes to (`net`) and its `guests`: each with the `key` it
  is said by, its `name`, its `phone`, whether it is the number `typed` on the check, and whether it
  `pays`; `waits`, and `said_by` (who said the one that pays).
- `GET /reports/guests/payers/{order_id}` (manager token): one such check, whether it waits or not: what
  a guest's visit at a table of several guests opens. 404 `no_check` for a check that is no visit of the
  year or that the hub noted no guest on.
- `POST /reports/guests/payers/{order_id}` `{guest, pays}` (manager token): who paid the check, said
  afterwards (`pays` false takes the word back). `guest` is a `key` of the call above. It is the word a
  tap on the check says (`POST /orders/{id}/payer` below), kept the same way with the name behind the
  token as who said it; but it is said of the guests the hub noted on the check (`pos.check_guests`), so
  it can be said when the book and the waitlist have long forgotten the party, and of the number of a
  check that was merged in. `typed` is the number on the check: it pays for want of a word, so saying it
  takes the word from whoever had it. The answer is the check as the call above reads it. 404
  `unknown_guest` for a key that is no guest of this check.
- `PUT /reports/guests/{phone}` `{note, tags, name}` (manager token): what the restaurant keeps about the
  guest at this number, either or both; one left out stays as it is, an empty one is taken off. The answer
  is both as they are kept now, each with who wrote it and when. The name behind the token is who wrote it.
  `name` is what the guest is called where they are tagged (their reservation, their party): it is kept
  with the tags of a number that carries one, tidied to one line of `NAME_MAX` letters, so the list can
  call a number that never ordered something; left out, the name the number had stays, and a number with
  no tag keeps none. 422 `bad_value` for a number that is none, a tag too long or too many of them.
  `details` `{name, email, address}` is what a manager types about the guest by hand
  (`pos.guest_details`): each left out stays as it is, and each sent is kept as it was typed, an empty one
  too. What was typed stands over what the orders say; an empty one takes what was known until then with
  it. A number nobody ordered from is typed in this way, and is a guest of the list from then on. The
  answer then says the guest's row as the list has it now (`guest`; null where the number is no guest of
  the list), their `email` and `address`, and `typed`, as the call that reads one guest does. 422
  `bad_value`, in a sentence, for an e-mail address that is none and for a text that looks like a payment
  card number: the hub keeps none.
- `GET /orders/{order_id}/tags` (no token): the `tags` of the guests who were seated on this check, and
  nothing else about them: what the screen with a table's check open shows the server (docs/guest-list.md,
  "At the table"). They are found through the reservation or the waitlist party the host sat down on the
  check (`POST /reservations/{id}/seat`, `POST /waitlist/{id}/seat` keep its id), and through any party
  that joined the table after; the number is read there and never written onto the check. Each tag once,
  in the order of the alphabet; none for a check nobody was seated on. It reads no order and names nobody.
- `GET /orders/{order_id}/seated` (no token): who was seated on this check, for the same screen: `parties`,
  each reservation's and each waitlist party the host sat down on it, the first to sit first, with where
  it is `from` ("reservation" or "waitlist"), its `name`, its `size`, the `note` written on the reservation
  or the party, and the `tags` its number carries; and `tags`, all of theirs together, as the call above
  answers them. No phone number, and not the line kept about a customer. It reads the book and the
  waitlist, as `GET /reservations` and `GET /waitlist` do for any terminal; it reads no order, and nothing
  goes onto the check. Each party also says its `key` (what it is known by below), whether it is `listed`
  (it left a number, so the guest list counts it) and whether it `pays`; `payer` true at the top says
  this hub takes the word below.
- `POST /orders/{order_id}/payer` `{staff_id, party, pays}` (no token, as the host stand's calls): whoever
  serves the table says which guest of the check pays it, or takes the word back (`pays` false). The
  check's money counts for that guest in the list and for no other (`pos.orders.guests.payer_of`). It is
  kept beside who sat on the check (`pos.check_guests`, `pay`), with who said it; nothing is written on
  the check and no money is taken by it. The answer is the check's guests as the call above says them.
- The floor map is told the same people, by name and tags alone, with the floor (`GET /floor`, `seated`:
  `seated_by_check` below), so a table says whose it is and whether that guest carries a tag.
- The list of checks is told their names and no more (`GET /orders?brief=true`, `seated` on a check:
  `names_by_check` below), so a table's check says whose it is and is found by that name.
- Two tables put together: the parties seated on the check that was emptied sit on the check that was
  kept from then on (`follow_merges` below, called when the hub takes the merge's operations), so all of
  the above say them on that check.
- Every guest of a check counts in the list, not only the number typed on it: a party the host seated
  that left a number, and the number of a check that was merged in. Who sat on which check is noted as it
  happens (`note_guest`, `note_seated` and `follow_merges` below; kept in `pos.check_guests`), since the
  book and the waitlist forget long before the year the list reads is over. Each of them has the visit;
  the check's money is the one's who pays (`pos.orders.guests.shared_out`): the guest a tap on the check
  said, else the number typed on it, else its only guest.
- Points (docs/points.md, `pos.orders.points`): where the owner set a rate, the guest who pays a check
  earns points on it. `GET /settings/points` (no token) is the rules in force today: `on`, `per_dollar`,
  what earns (`dine_in`, `takeout`, `delivery`, `catering`, `alcohol`), how many `days` points last, since
  when (`from`, `by`, `since`), the versions `earlier`, and what a save is held to. `PUT /settings/points`
  (manager token) `{per_dollar, dine_in, takeout, delivery, catering, alcohol, days}`, each left out
  staying as it is: what earns counts from today, so no point already earned moves. The list above then
  says each guest's `points`, `totals.points` and the rules (`points`); a guest read closely says each
  visit's `points` or `points_why`, and `points_next`. For the staff's screens, `points` on a party of
  `GET /orders/{id}/seated` and on `GET /customers/lookup`: how many the guest has, or null where no rate
  was ever set or the party left no number. A count and no more: nothing is taken off any check by it.
- Spending points (`pos.orders.spend`): `PUT /settings/points` also takes `worth` (the dollars 100 points
  take off a check; 0, as it is until somebody sets it, is off), `spend_alcohol` (whether points take money
  off alcoholic drinks; off unless turned on) and `spend_pin` (whether spending asks for a manager's PIN;
  on unless turned off); `GET /settings/points` says them under `spend`, with who set them and when.
  `GET /orders/{order_id}/points` (no token) is what a screen asks before it offers to spend points on a
  check: the rules, how many points the guest whose number is on the check has, the most that can be spent
  on it now and what that takes off, what is spent on it already, and why nothing can be where nothing
  can. A count, as the calls above; the spending itself is a `discount` operation the hub judges.
- A dish for points (`pos.orders.rewards`): `PUT /settings/points` also takes `rewards`, the whole list of
  the dishes a guest can trade points for, each `{item, variant, points}` (`variant` left out for any size
  of the dish); none until somebody lists one, and no alcoholic drink unless points pay for those. `GET
  /settings/points` says the list by name, with `gone` for a dish that left the menu and `barred` for a
  drink points do not pay for, and what a list is held to (`rewards_most`, `reward_points_most`). `GET
  /orders/{order_id}/points` says under `rewards` which dishes on the check can be traded for, what each
  costs and takes off, which were had already, and why none can be where none can. The trade itself is a
  `discount` operation that names the `reward` and the `line_id`; the hub says what it takes off.
- Points on the bill: `PUT /settings/points` also takes `on_bill` (whether the guest's bill says their
  points; off until somebody turns it on) and `GET /settings/points` says it. Where it is on, the bill of
  a check says how many points the guest who pays it has, what they are worth where points can be spent,
  and what the check earns (`bill_points` below, the words of `pos.orders.points.bill_words`): a count and
  no number; the bills of a table that pays on several checks say what the checks earn and no count. A
  hub from before it sends no `on_bill`.
- Asking for a number on the bill: `PUT /settings/points` also takes `ask_number` (off until somebody
  turns it on) and `GET /settings/points` says it. Where it is on, the bill of a check with no guest on it
  (no number typed, nobody seated who left one) says what the check would earn somebody who gave a number
  (`pos.orders.points.ask_words`). Nothing is earned by the words. A hub from before it sends no
  `ask_number`.
- Free dishes on the bill: `PUT /settings/points` also takes `rewards_on_bill` (off until somebody turns it
  on) and `GET /settings/points` says it. Where it is on, the bill of a check says which of the dishes to
  be had for points the guest who pays already has the points for, or how many more the nearest one takes
  (`pos.orders.points.reward_words`): the dishes on the menu today, and never an alcoholic drink. Nothing
  on the bills of a table that pays on several checks, nor on a bill with no guest. A switch of its own:
  it prints with or without the guest's count. A hub from before it sends no `rewards_on_bill`.
- Points for a first visit: `PUT /settings/points` also takes `first_visit`, the points a number that is
  new earns beside what its first check earns (a whole number up to `first_visit_most`; 0, as it is until
  somebody sets it, is none), and `GET /settings/points` says it. It is part of what earns, so it counts
  from the day it is saved and is kept in the versions. A number is new when it was on no check of an
  earlier day (`pos.orders.guests.seen_on`); the bonus is in the guest's `points` wherever they are said,
  the visit it went with says it (`points_first`, a guest read closely), and the bill says it under what
  the check earns (`bill_words`, `ask_words`). A hub from before it sends no `first_visit`.
- Points for coming back: `PUT /settings/points` also takes `back`, the points a number earns for coming
  back (a whole number up to `back_most`; 0, as it is until somebody sets it, is none), and `back_days`,
  how many days on no check that takes (`back_days_least` to `back_days_most`; 60 until somebody says
  another), and `GET /settings/points` says both. Part of what earns too, so they count from the day they
  are saved and are kept in the versions. A number comes back when it was on a check before and on none of
  the days just before this one (`pos.orders.guests.seen_on` with `since`, two years of checks); the bonus
  is in the guest's `points` wherever they are said, the visit it went with says it (`points_back`, a
  guest read closely), and the bill says it under what the check earns (`bill_words`). A bill that asks
  for a number says nothing of it: no number, nobody to have been away. A hub from before it sends no
  `back`.
- The bonus an order can say (docs/points.md, "The bonus on the order"): where a guest is back after the
  days away, the calls the staff's screens read them by say what a check of today would earn them for it
  (`pos.orders.points.back_due`): `GET /customers/lookup` says `back_due` (points; 0 for none) and
  `back_away` (the days on no check before today; null for none), and each party of `GET
  /orders/{order_id}/seated` says `back_due`, a count and nothing else of them. Nothing is kept for it, no
  figure moves by it, and nothing is sent to anybody. A hub from before it says neither.
- And for a number that is new (docs/points.md, "The first-visit bonus on the order"): the same two calls
  say `first_due`, what a check of today would earn it for a first visit (`pos.orders.points.first_due`;
  points, 0 for none): the number was on no check of an earlier day, and no check of today earned it. A
  number is never due both. A count as well, with nothing kept, moved or sent. A hub from before it says
  no `first_due`.
- And before a party sits (docs/points.md, "The bonus in the host's book"): the host's book and the
  waitlist say both of each party that left a number, where the screen asks for them (`GET
  /reservations?bonus=true` of today's book, `GET /waitlist?bonus=true`; `with_dues`, `dues_of`): the
  same two counts, read once a number. A screen that does not ask is answered as before, to the byte.
- Slow times (docs/points.md, "Double points on slow days"): `PUT /settings/points` also takes `slow`, the
  whole list of the days and hours that earn so many times the points a dollar, each `{days, times, from,
  until}`; none until somebody sets one, and `GET /settings/points` says them with what a list is held to
  (`slow_most`, `times_most`). Part of what earns, like the rate. A guest's visit says `points_times`.
- Dates that earn more (docs/points.md, "More points on one date"): `PUT /settings/points` also takes
  `dates`, the whole list of single days of the calendar that earn so many times the points, each `{date,
  times, from, until}`; none until somebody adds one. `GET /settings/points` says the ones of today and
  after (`dates`), with what a list is held to (`dates_most`, `dates_ahead`). They count with the slow
  times in every way, and a bill that names the slow times names the next of them too. A hub from before
  them sends no `dates`.
- Dates that come back every year (docs/points.md, "A date that comes back every year"): `PUT
  /settings/points` also takes `yearly`, the whole list of days that earn so many times the points in
  every year, each `{month, day, times, from, until}`; none until somebody ticks one, and left out the
  list stays as it is. `GET /settings/points` says them (`yearly`) with what a list is held to
  (`yearly_most`) and how many days before one falls a bill starts to name it (`yearly_bill_days`). A
  list of its own, so a screen from before it that saves `dates` whole leaves it alone. A hub from before
  them sends no `yearly`.
- A name for a date (docs/points.md, "A name for a date"): each date of `dates` and of `yearly` can carry
  a `name`, up to `date_name_most` characters (`GET /settings/points` says that, which is how a screen
  knows this hub keeps names). The bill says it beside the date's day where the bills name the dates, and
  beside "today" on the day itself (`Points.date_name`). `PUT /settings/points` also takes `names`: true
  from a screen that says the names of its dates, so that one it says without a name has none; a screen
  from before names leaves it out, and each of its dates keeps the name its day has. A name earns nothing
  and makes no version of the rules. A hub from before it says no `date_name_most`.
- A name for a slow time (docs/points.md, "A name for a slow time"): each slow time of `slow` can carry a
  `name` too, up to `slow_name_most` characters (`GET /settings/points` says that, which is how a screen
  knows this hub keeps those). A bill that names the slow times says it first ("Early bird: double points
  on Mondays to Thursdays, 4 PM to 6 PM"), and a check that earns by one says it beside "today", a date's
  name before it where both hold. `PUT /settings/points` also takes `slow_names`: true from a screen that
  says the names of its slow times; a screen from before them leaves it out (it may well say `names`), and
  each of its slow times keeps the name its days have. No version of the rules either. A hub from before
  it says no `slow_name_most`.
- Slow days on the bill: `PUT /settings/points` also takes `slow_on_bill` (off until somebody turns it on)
  and `GET /settings/points` says it. Where it is on, a bill that says what its check earns also names the
  slow times of today's rules, a line each (`pos.orders.points.Points.slow_said`): under what the check
  earns on the guest's bill, last on a bill that asks for a number. Not the ones that hold for the check
  itself, and none on the bill of a catering order or of alcoholic drinks alone. A hub from before it
  sends no `slow_on_bill`.
- Points by hand (`pos.point_changes`; docs/points.md, "By hand"): `POST /reports/guests/{phone}/points`
  `{points, reason, pin, device, id}` gives the guest at this number points (`points` more than nothing) or
  takes some away (less), with a reason. It is a manager's or an owner's: their `pin` is typed for it, at
  the terminal `device`, and no token stands in for it; the change is kept under their name, for good. `id`
  is the screen's name for the change, so one sent twice is made once. No more is taken than the guest has.
  The answer is the guest read closely, as `GET /reports/guests/{phone}` says them. 409 `points_off` where
  no rate was ever set; 404 `no_guest`; 401 for a PIN nobody has, 403 `not_allowed` for one that is no
  manager's, 423 `locked` after too many tries; 422 `bad_value` for what cannot be done, in a sentence.
  `GET /reports/guests/points` (whoever may read the guest list) is every change of the year the list
  reads, the newest first, with what they `given` and `taken`. The rules say what one change is held to
  (`by_hand`: `most`, `reason_max`); a hub from before it says none, and takes none.

Reading changes nothing and nothing is written down. What each order comes to as a visit is remembered in
memory while its log stays as it was (`pos.orders.guests.VisitMemo`): the first reading after the hub
starts takes some seconds for a year of orders, the next ones do not. The write keeps a note, tags and what
was typed of a name, an e-mail address and an address, and nothing else: no order, no sale and no figure of
the list moves by it. When the tags changed, the screens
with the reservation book or the waitlist open are told to read again (the change feed's `reservations`
and `waitlist`), since both show a guest's tags; the feed says that something changed, never what.
"""

from __future__ import annotations

import logging
import uuid
from collections.abc import Iterable, Mapping
from datetime import date
from decimal import Decimal
from typing import TYPE_CHECKING, Annotated, Any, Protocol

from fastapi import Depends, FastAPI, HTTPException, Query, Request
from pydantic import BaseModel, Field, StrictInt

from .. import localtime
from ..check_guests import CheckGuest, guest_of
from ..check_guests import ReadOnlyError as GuestsReadOnly
from ..customers import SHORTEST, clean_note, customer_card
from ..customers import ReadOnlyError as NotesReadOnly
from ..guest_details import ReadOnlyError as DetailsReadOnly
from ..guest_details import clean as clean_detail
from ..guest_tags import TAG_MAX, TAGS_MOST, clean_name, clean_tags, offered, tags_together
from ..guest_tags import ReadOnlyError as TagsReadOnly
from ..identity.staff import Locked
from ..identity.tokens import Grant
from ..orders.check import POINTS
from ..orders.guests import (
    CheckMemo,
    VisitMemo,
    check_of,
    checks_paid_by,
    guest_report,
    guests_report,
    in_window,
    payer_of,
    seen_on,
    shared_out,
    window,
)
from ..orders.points import (
    HAND_MOST,
    HAND_REASON_MAX,
    ONE,
    Points,
    Seen,
    ask_words,
    back_due,
    back_reach,
    back_visits_of,
    bill_words,
    first_due,
    first_visit_of,
    reward_words,
    tally,
)
from ..orders.rewards import alcoholic as rewards_alcoholic
from ..orders.rewards import listed as rewards_listed
from ..orders.rewards import named as rewards_named
from ..orders.rewards import offers as reward_offers
from ..orders.spend import can_spend
from ..point_changes import ID as CHANGE_ID
from ..point_changes import LISTED_MOST, PointChange, clean_points, clean_reason
from ..point_changes import ReadOnlyError as ChangesReadOnly
from ..point_changes import Refused as ChangeRefused
from ..sync.oplog import OrderState, is_tab, phone_digits
from ..sync.pgstore import ReadOnlyError as SettingsReadOnly
from .auth import MANAGERS, Signing, a_manager, acting, address_of, holder, somebody

if TYPE_CHECKING:
    from collections.abc import Callable
    from threading import Lock

    from ..check_guests import CheckGuests
    from ..customers import CustomerNotes
    from ..customers_before import CustomersBefore
    from ..guest_details import GuestDetails
    from ..guest_tags import GuestTags
    from ..menu.service import MenuService
    from ..orders.adjustments import PricingRules
    from ..point_changes import PointChanges
    from ..reservations import Reservations
    from ..settings import SettingStore
    from ..sync.oplog import OpStore
    from ..sync.pgstore import PgOpStore
    from ..tax.model import TaxProfile
    from ..waitlist import Waitlist
    from .feed import ChangeFeed

MERGES_FOLLOWED = 20
"""How many merges in a row a party is followed through: far more than a night puts tables together."""

_log = logging.getLogger(__name__)


def kept_check(store: Any, emptied: str) -> str | None:
    """The check that holds the dishes of `emptied` now, as the log says it: the one it was merged into
    (its `merged_into`), and the one that was merged into in its turn, to the end. None when `emptied` was
    merged into nothing, into a check this hub never heard of, or round in a ring."""
    seen = {emptied}
    at = emptied
    for _ in range(MERGES_FOLLOWED):
        view = store.view(at)
        if view is None:
            return None
        onto = view.fields.get("merged_into")
        if not isinstance(onto, str) or not onto:
            return at if at != emptied else None
        if onto in seen:
            return None
        seen.add(onto)
        at = onto
    return None


def follow_merges(state: Any, ops: Iterable[Any]) -> list[str]:
    """Two tables were put together: one check took the other's dishes, and the emptied one was closed
    saying where they went (`set_field {merged_into}`, docs/moves.md). A party the host seated on the
    emptied check, from its reservation or the waitlist, sits on the check that was kept from now on, so
    that check, its table on the floor map and its row in the list of checks say whose it is. Called with
    the operations the log just took; it reads where the log says the emptied check went, so a merge
    told twice, or two merges that arrive the wrong way round, end at the same check.

    It writes which check the party sits on, in the book or on the waitlist, as seating it did: nothing
    on any check. The screens with the book or the waitlist open are told to read again (the feed's
    `reservations`, `waitlist`), and the topics told are handed back. Taking the operations must not fail
    because the book could not be written: that is logged, without a guest's name, and left."""
    told: list[str] = []
    for emptied in dict.fromkeys(op.order_id for op in ops if op.kind == "set_field" and op.data.get("merged_into")):
        try:
            kept = kept_check(state.store, emptied)
            if kept is None:
                continue
            _guests_follow(state, emptied, kept)
            for topic, book in (("reservations", state.reservations), ("waitlist", state.waitlist)):
                if book.follow(emptied, kept) and topic not in told:
                    told.append(topic)
        except Exception:  # noqa: BLE001 - the operations were taken: a book that cannot be written is left
            _log.exception("the parties of a merged check were not moved to the check that was kept")
    for topic in told:
        state.feed.changed(topic)
    return told


def _guests_follow(state: Any, emptied: str, kept: str) -> None:
    """The guests noted on a merged check are guests of the check that was kept, for the guest list: the
    parties seated on it, and the customer whose number is typed on it. That number stays on the emptied
    check, which has no dish left and so is nobody's visit any more; here it is noted as a guest of the
    kept check, from when the emptied one was opened. Nothing is written on either check."""
    try:
        state.check_guests.follow(emptied, kept)
        view = state.store.view(emptied)
        phone = phone_digits(view.fields.get("phone")) if view is not None else ""
        if view is not None and len(phone) >= SHORTEST:
            at_ms = view.first.wall_ms if view.first is not None else state.store.now_ms()
            state.check_guests.put(guest_of("check", emptied, kept, phone, view.fields.get("customer_name"), at_ms))
    except GuestsReadOnly:
        pass  # a standby hub takes no operations of its own; the primary noted it
    except Exception:  # noqa: BLE001 - the operations were taken, and the parties are still to be moved
        _log.exception("the guests of a merged check were not noted on the check that was kept")


def with_dues(state: Any, rows: Iterable[Mapping[str, Any]]) -> list[dict[str, Any]]:
    """Each row with the bonus that is due its number: `back_due`, what a check of today would earn the
    guest for coming back, and `first_due`, what it would earn a number that is new for a first visit
    (points; 0 for none, and never both). What a standing reservation of today or a party on the waitlist
    is answered with where the host's screen asks for it, so the host can say it at the door (docs/points.md,
    "The bonus in the host's book"). The number is the row's `phone`, compared by its digits; a row with
    none is due nothing, and a number on two rows is read once. A count and nothing else of the guest:
    how long they were away is not said. A read that fails is logged and says none: the book and the list
    are told whether or not a bonus can be read."""
    read = getattr(state, "dues_of", None)
    found: dict[str, tuple[int, int]] = {}

    def due(phone: object) -> tuple[int, int]:
        digits = phone_digits(phone)
        if read is None or len(digits) < SHORTEST:
            return 0, 0
        if digits not in found:
            try:
                found[digits] = read(digits)
            except Exception:  # noqa: BLE001 - who is coming is told whether or not the bonus can be read
                _log.exception("the bonus that is due a party could not be read")
                found[digits] = (0, 0)
        return found[digits]

    told: list[dict[str, Any]] = []
    for row in rows:
        back, first = due(row.get("phone"))
        told.append({**row, "back_due": back, "first_due": first})
    return told


def note_guest(state: Any, source: str, row: Any) -> None:
    """A reservation (`source` "reservation") or a party of the waitlist ("waitlist") was changed: the note
    of who sat on which check (`pos.check_guests`) is brought in step with it. Seated on a check with a
    number left: a guest of that check, under the name and the number written there. Anything else (put
    back, no number, not seated): no guest of any. It is called after every change the host stand makes, so
    the note cannot fall behind the book. It must not stop that change: a failure is logged, without the
    guest's name, and left."""
    try:
        source_id = str(row.booking_id if source == "reservation" else row.party_id)
        phone = phone_digits(row.phone)
        if row.seated_ms is not None and row.order_id and len(phone) >= SHORTEST:
            state.check_guests.put(guest_of(source, source_id, row.order_id, phone, row.name, row.seated_ms))
        else:
            state.check_guests.drop(source, source_id)
    except GuestsReadOnly:
        pass  # a standby hub: the primary noted it, and this database is its copy
    except Exception:  # noqa: BLE001 - the host's change was made: the note of it is left
        _log.exception("a guest of a check was not noted")


def note_seated(state: Any) -> None:
    """Every party that sits on a check is noted as its guest: what a hub does when it starts, so the tables
    seated before it was updated count in the guest list too. Today's and yesterday's parties, as the book
    and the waitlist hand them out."""
    for source, book in (("reservation", state.reservations), ("waitlist", state.waitlist)):
        try:
            for row in book.seated():
                note_guest(state, source, row)
        except Exception:  # noqa: BLE001 - a book that cannot be read now is read at the next seating
            _log.exception("the seated parties were not noted as guests of their checks")


def seated_by_check(state: Any, order_ids: Iterable[str]) -> dict[str, list[dict[str, Any]]]:
    """Who sits at the tables, for the floor map (`GET /floor`, `seated`): under the id of each of these
    checks that the host seated somebody on, its parties, the first to sit first, each with the `name` on
    its reservation or its line of the waitlist and the `tags` its number carries. A check nobody was seated
    on (a walk-in's) is not in it. The name and the tags and no more: not the number, not the note. It reads
    the book, the waitlist and the tags, and no order."""
    seated = _seated_on(state, order_ids)
    carried = state.guest_tags.all() if any(row.phone for row in seated) else {}
    by_check: dict[str, list[dict[str, Any]]] = {}
    for row in seated:
        by_check.setdefault(row.order_id, []).append({"name": row.name, "tags": tags_together([row.phone], carried)})
    return by_check


def names_by_check(state: Any, order_ids: Iterable[str]) -> dict[str, list[str]]:
    """Whose check it is, for the list of checks (`GET /orders?brief=true`, `seated` on a check): under the
    id of each of these checks that the host seated somebody on, the names of its parties, the first to sit
    first, each name once. A check nobody was seated on (a walk-in's, a to-go order) is not in it, and
    neither is one whose parties gave no name. The names and no more: not the number, not the note, not a
    tag. Today's and yesterday's parties are looked at, as for the floor map, so a check closed earlier in
    the day still says whose it was. It reads the book and the waitlist, and no order."""
    by_check: dict[str, list[str]] = {}
    for row in _seated_on(state, order_ids):
        name = " ".join(str(row.name or "").split())
        if name and name not in by_check.get(row.order_id, ()):
            by_check.setdefault(row.order_id, []).append(name)
    return by_check


def _seated_on(state: Any, order_ids: Iterable[str]) -> list[Any]:
    """The reservations and the waitlist parties the host sat down on these checks, the first to sit first."""
    wanted = set(order_ids)
    if not wanted:
        return []
    rows = [row for row in (*state.reservations.seated(), *state.waitlist.seated()) if row.order_id in wanted]
    return sorted(rows, key=lambda row: row.seated_ms or 0)


class PayerIn(BaseModel):
    """Who pays a check, as whoever serves the table says it: `party` is the `key` the check's guests were
    told with (`GET /orders/{id}/seated`), `pays` false takes the word back."""

    staff_id: str = Field(max_length=120)
    party: str = Field(max_length=200)
    pays: bool = True


class PaidIn(BaseModel):
    """Who paid a check, as whoever reads the guest list says it afterwards: `guest` is the `key` the
    check's guests were read with (`GET /reports/guests/payers`), `pays` false takes the word back."""

    guest: str = Field(max_length=200)
    pays: bool = True


class PointsIn(BaseModel):
    """The rules of the points as a manager sets them (`pos.orders.points`): how many a dollar earns (0 is
    off), what earns, and how many days points last; and what they are worth when spent (`worth`, 0 is
    off), whether they take money off alcoholic drinks and whether spending asks for a manager's PIN; and
    the dishes a guest can trade points for (`rewards`, the whole list: each an `item`, the `variant` meant
    where the dish has several sizes, and what one costs in `points`); and what a number that is new
    earns beside its first check's points (`first_visit`, 0 is none); and what a number earns for coming
    back (`back`, 0 is none) after how many days on no check (`back_days`). One left out stays as it is."""

    per_dollar: str | float | None = Field(None, description="points a dollar, 0 to 100; 0 is off")
    dine_in: bool | None = None
    takeout: bool | None = None
    delivery: bool | None = None
    catering: bool | None = None
    alcohol: bool | None = None
    first_visit: StrictInt | None = Field(
        None, description="the points a first visit earns beside its check's, a whole number; 0 is none"
    )
    slow: list[Annotated[dict[str, Any], Field(max_length=50)]] | None = Field(
        None,
        max_length=500,
        description="the days and hours that earn at another rate, the whole list: each its `days` "
        "(Monday 0 to Sunday 6), `times` the points, `from` and `until` as HH:MM or neither for all day, and "
        "the `name` the bill says with its days where it carries one",
    )
    slow_names: bool | None = Field(
        None,
        description="whether `slow` says the names of its slow times: where true, one that says no `name` "
        "has none; left out, as by a screen from before those names, it keeps the one its days have",
    )
    dates: list[Annotated[dict[str, Any], Field(max_length=50)]] | None = Field(
        None,
        max_length=500,
        description="the single dates that earn at another rate, the whole list: each its `date` as "
        "YYYY-MM-DD, `times` the points, `from` and `until` as HH:MM or neither for all day, and the `name` "
        "the bill says beside its day where it carries one",
    )
    yearly: list[Annotated[dict[str, Any], Field(max_length=50)]] | None = Field(
        None,
        max_length=500,
        description="the dates that come back every year, the whole list: each its `month` (1 to 12) and "
        "`day`, `times` the points, `from` and `until` as HH:MM or neither for all day, and the `name` the "
        "bill says beside its day where it carries one",
    )
    names: bool | None = Field(
        None,
        description="whether `dates` and `yearly` say the names of their dates: where true, a date that "
        "says no `name` has none; left out, as by a screen from before names, it keeps the one its day has",
    )
    days: int | None = None
    worth: str | float | None = Field(None, description="the dollars 100 points take off, 0 to 100; 0 is off")
    spend_alcohol: bool | None = None
    spend_pin: bool | None = None
    on_bill: bool | None = Field(None, description="whether the guest's bill says their points")
    ask_number: bool | None = Field(None, description="whether the bill of a check with no guest asks for a number")
    rewards_on_bill: bool | None = Field(
        None, description="whether the guest's bill names the dishes to be had for their points"
    )
    rewards: list[Annotated[dict[str, Any], Field(max_length=50)]] | None = Field(
        None, max_length=500, description="the dishes to be had for points: item, variant?, points"
    )
    slow_on_bill: bool | None = Field(
        None, description="whether a bill that says what its check earns names the slow times"
    )
    back: StrictInt | None = Field(
        None, description="the points coming back earns beside the check's, a whole number; 0 is none"
    )
    back_days: StrictInt | None = Field(
        None, description="how many days on no check make a guest one who comes back, a whole number"
    )


class HandPointsIn(BaseModel):
    """Points a manager gives a guest (`points` more than nothing) or takes away (less), by hand, with why.
    `pin` is the manager's, typed for this one change at the terminal `device`. `id` is what the screen
    calls the change: sent twice, it is made once."""

    points: int
    reason: str = Field(max_length=400)
    pin: str = Field(max_length=20)
    device: str = Field(max_length=120)
    id: str | None = Field(None, max_length=80)


class DetailsIn(BaseModel):
    """What a manager types about a guest by hand: their name, their e-mail address and their address. One
    left out stays as it is; one sent is kept as it was typed, an empty one too (`pos.guest_details`)."""

    name: str | None = Field(None, max_length=400)
    email: str | None = Field(None, max_length=400)
    address: str | None = Field(None, max_length=400)


class GuestIn(BaseModel):
    """What the restaurant keeps about a guest, written from the guest list: the note and the tags. One left
    out stays as it is; an empty one is taken off. `name` is what the guest is called where they are tagged
    (their reservation, their party): kept only with the tags of a number that carries one. `details` is
    what a manager types about the guest themselves: the name they go by, their e-mail address and their
    address."""

    note: str | None = Field(None, max_length=400)
    tags: list[str] | None = Field(None, max_length=50)
    name: str | None = Field(None, max_length=200)
    details: DetailsIn | None = None


class Needs(Signing, Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    back_due_of: Callable[..., Any]
    bill_points: Callable[..., Any]
    bill_points_sample: Callable[..., Any]
    check_guests: CheckGuests
    check_memo: CheckMemo
    customers: CustomerNotes
    customers_before: CustomersBefore
    dues_of: Callable[..., Any]
    feed: ChangeFeed
    first_due_of: Callable[..., Any]
    guest_details: GuestDetails
    guest_tags: GuestTags
    menu: MenuService
    point_changes: PointChanges
    points_of: Callable[..., Any]
    pricing: PricingRules
    reservations: Reservations
    settings: SettingStore
    spending: Lock
    store: OpStore | PgOpStore
    taxes: TaxProfile
    visit_memo: VisitMemo
    waitlist: Waitlist


def add_guest_list(app: FastAPI, memo: VisitMemo | None = None) -> None:
    hub: Needs = app.state
    memo = memo if memo is not None else VisitMemo()
    hub.visit_memo = memo
    checks = CheckMemo()
    hub.check_memo = checks
    note_seated(hub)

    def visits_of(entries: list[Any], now_ms: int) -> Any:
        """The visits among these orders that can count in the year the list reads."""
        store = hub.store
        picked = in_window(entries, window(now_ms)[0])
        return memo.each(picked, store.views, taxes=hub.taxes, rules=hub.pricing)

    def sat_on(seated: list[CheckGuest], now_ms: int) -> Any:
        """The checks these guests sat on, each as a visit, among the ones that can count in that year."""
        store = hub.store
        picked = in_window(store.entries({guest.order_id for guest in seated}), window(now_ms)[0], numbered=False)
        return checks.each(picked, store.views, taxes=hub.taxes, rules=hub.pricing)

    def everybody(entries: list[Any], seated: list[CheckGuest], now_ms: int) -> Any:
        """The visits of the orders that carry a number and of the guests who sat on a check, each guest of
        a check with the visit and the one who pays with its money."""
        if not seated:
            return visits_of(entries, now_ms)
        return shared_out(visits_of(entries, now_ms), sat_on(seated, now_ms), seated)

    def rules() -> Points:
        """The rules of the points as the setting holds them now."""
        return Points.of(hub.settings.get("points"))

    def points_of(phone: object, now_ms: int | None = None) -> int | None:
        """How many points the guest at this number has now, for a screen of the staff's: read off their
        visits of the year as the guest list reads them. None where no rate was ever set, or for a number
        that is none: there is nothing to show then."""
        digits = phone_digits(phone)
        held = rules()
        if not held.ever or len(digits) < SHORTEST:
            return None
        visits, by_hand, seen, today = counted(digits, hub.store.now_ms() if now_ms is None else now_ms, held)
        return tally(visits, held, today, by_hand, seen).points

    def back_due_of(phone: object, now_ms: int | None = None) -> tuple[int, int] | None:
        """The bonus for coming back that a check of today would earn the guest at this number, and how
        many days they were away before today (`pos.orders.points.back_due`), for a screen of the staff's:
        what whoever takes their order can tell them. None where none is due: no bonus is set in the rules
        of today, the number is none, was never here, was not away that long, or a check of today earned
        it already. Nothing is read where the rules of today give no bonus."""
        digits = phone_digits(phone)
        held = rules()
        if not held.returns or len(digits) < SHORTEST:
            return None
        now = hub.store.now_ms() if now_ms is None else now_ms
        rule = held.on(window(now)[1])
        if rule is None or not rule.returns:
            return None
        visits, _, seen, today = counted(digits, now, held)
        return back_due(visits, held, today, seen)

    def first_due_of(phone: object, now_ms: int | None = None) -> int | None:
        """The bonus for a first visit that a check of today would earn this number
        (`pos.orders.points.first_due`), for a screen of the staff's: what whoever takes a new guest's
        order can tell them. None where none is due: no bonus is set in the rules of today, the number is
        none, was on a check of an earlier day, or a check of today earned it already. Nothing is read
        where the rules of today give no bonus."""
        digits = phone_digits(phone)
        held = rules()
        if not held.welcomes or len(digits) < SHORTEST:
            return None
        now = hub.store.now_ms() if now_ms is None else now_ms
        rule = held.on(window(now)[1])
        if rule is None or not rule.welcomes:
            return None
        visits, _, seen, today = counted(digits, now, held)
        return first_due(visits, held, today, seen)

    def dues_of(phone: object, now_ms: int | None = None) -> tuple[int, int]:
        """Both bonuses a check of today would earn the guest at this number, read in one go: the one for
        coming back (`back_due_of`, without the days away) and the one for a first visit (`first_due_of`),
        0 for none. Never both: a guest who is back is not new. For a list of parties, each number read
        once (`with_dues`): the host's book and the waitlist. Nothing is read where the rules of today
        give neither bonus, or for a number that is none."""
        digits = phone_digits(phone)
        held = rules()
        if not (held.returns or held.welcomes) or len(digits) < SHORTEST:
            return 0, 0
        now = hub.store.now_ms() if now_ms is None else now_ms
        rule = held.on(window(now)[1])
        if rule is None or not (rule.returns or rule.welcomes):
            return 0, 0
        visits, _, seen, today = counted(digits, now, held)
        back = back_due(visits, held, today, seen)
        if back is not None:
            return back[0], 0
        return 0, first_due(visits, held, today, seen) or 0

    def counted(digits: str, now_ms: int, held: Points) -> tuple[list[Any], list[PointChange], Seen | None, date]:
        """What a count of this number's points is read off: its visits of the year the guest list reads,
        the changes a manager made by hand in those days, the first checks the number was ever on (`seen_on`;
        None where no bonus for a first visit or for coming back was ever set, so nobody looks; with every
        check of two years where one for coming back was), and today."""
        store = hub.store
        mine = hub.check_guests.of_phone(digits)
        seated = hub.check_guests.on({guest.order_id for guest in mine}) if mine else []
        first, today = window(now_ms)
        entries = store.index(phone=digits)
        # an order for a day still to come earns nothing yet, but points spent on it are spent (`tally`)
        visits = [v for v in everybody(entries, seated, now_ms) if v.phone == digits and first <= v.day]
        # what a manager gave or took by hand counts beside the checks, from the same days
        by_hand = [change for change in hub.point_changes.of_phone(digits) if first <= change.day]
        seen = seen_of(digits, entries, mine, held, today)
        return visits, by_hand, seen, today

    def seen_of(digits: str, entries: list[Any], mine: list[CheckGuest], held: Points, today: date) -> Seen | None:
        """The checks this number was on, as a count of its points needs them (`seen_on`): its first ones
        where a bonus for a first visit was ever set, and every one of two years where one for coming back
        was; None where neither was, so nobody looks. `entries` are the orders that carry the number,
        however old, and `mine` every time it sat down on a check that the hub still has."""
        if not (held.welcomes or held.returns):
            return None
        return seen_on(entries, mine, back_reach(today) if held.returns else None).get(digits, ())

    def back_on(payer: str, check: Any, held: Points) -> int:
        """What this check earns the guest who pays it for coming back, once it is closed
        (`pos.orders.points.back_visits_of`): the bonus of its day, where their number was on a check
        before and on none of the days away the owner set, and they pay no earlier check of this day. 0
        where they were not away, or no bonus was set. `check` is the check as a visit (`check_of`)."""
        if not held.returns:
            return 0
        visits, _, seen, today = counted(payer, hub.store.now_ms(), held)
        mine = check._replace(phone=payer, paid=True, closed=True)
        others = [visit for visit in visits if visit.order_id != mine.order_id]
        found = back_visits_of([*others, mine], held, max(today, mine.day), seen)
        return next((bonus for visit, bonus in found if visit.order_id == mine.order_id), 0)

    def first_visit_on(payer: str, check: Any, held: Points) -> int:
        """What this check earns the guest who pays it for being their first visit, once it is closed
        (`pos.orders.points.first_visit_of`): the bonus of its day, where their number was on no check of
        an earlier day and they pay no earlier check of this one. 0 where it is not their first, or no
        bonus was set. `check` is the check as a visit (`check_of`)."""
        if not held.welcomes:
            return 0
        visits, _, seen, today = counted(payer, hub.store.now_ms(), held)
        mine = check._replace(phone=payer, paid=True, closed=True)
        others = [visit for visit in visits if visit.order_id != mine.order_id]
        # an order for a day still to come says what it will earn, as it says its own points
        found = first_visit_of([*others, mine], held, max(today, mine.day), seen)
        return found[1] if found is not None and found[0].order_id == mine.order_id else 0

    hub.points_of = points_of
    hub.back_due_of = back_due_of
    hub.first_due_of = first_due_of
    hub.dues_of = dues_of

    def bill_points(state: OrderState, check: Mapping[str, Any]) -> tuple[str, ...]:
        """What the bill of this order says about points (`pos.orders.points.bill_words`), where the
        location's bills say them: how many the guest who pays the check has, what they are worth where
        points can be spent, and what the check earns. Nothing where the switch is off, no rate was ever
        set, the order was voided, or nobody is known to pay it.

        The guest is the one the check's money counts for, as the guest list has it (`payer_of`): the one
        somebody said pays, else the number typed on the check, else the only party seated on it. They are
        named as the check names them (a bar tab's name is the tab's, so it names nobody). A table that
        pays on several checks, by dish or evenly, hands a bill to each of several people, and only one of
        them is the guest: those bills say what the checks earn and for whom, and no count.

        A check with no guest at all, no number typed and nobody seated who left one, earns nobody
        anything. Where the location's bills ask for a number (`ask_number`, a switch of its own), its bill
        says what it would earn somebody who gave one (`pos.orders.points.ask_words`). Where guests sit on
        it and nobody said who pays, their numbers are known, and the bill asks for none.

        Where the location's bills name the dishes to be had for points (`rewards_on_bill`, a switch of its
        own too), the bill of the guest who pays says which of them their points get, or how many more the
        nearest takes (`pos.orders.points.reward_words`), under their count where the bill says that. By
        the count the bill says, so the two agree. Not on the bills of a table on several checks, which say
        no count; and not on a bill with no guest, which has no points to weigh.

        Where the owner set a bonus for a first visit, the bill of a guest whose first check this is says
        it under what the check earns (`first_visit_on`); and a bill that asks for a number says what a
        number that is new would earn, since it cannot know who holds it. Where the owner set a bonus for
        coming back, the bill of a guest who was away as long as that says it there too (`back_on`); a
        bill that asks for a number does not, since nobody it knows was away.

        Where the location's bills name the slow times (`slow_on_bill`, a switch of its own as well), a
        bill that says what its check earns names them too (`pos.orders.points.Points.slow_said`): the
        ones of today's rules, whatever day the check is of."""
        held = rules()
        dishes = bill_dishes(held) if held.rewards_on_bill else []
        if not (held.on_bill or held.ask_number or dishes) or not held.ever or state.status == "void":
            return ()
        typed = phone_digits(state.fields.get("phone"))
        typed = typed if len(typed) >= SHORTEST else ""
        seated = hub.check_guests.on({state.order_id})
        guests = list(dict.fromkeys([*([typed] if typed else []), *(guest.phone for guest in seated)]))
        payer = payer_of(typed, guests, next((guest.phone for guest in seated if guest.pays), ""))
        if not (held.on_bill or dishes if payer else held.ask_number and not guests):
            return ()
        visit = check_of(state, hub.taxes, hub.pricing)
        # what the check comes to in points once it is closed: for the guest who pays it, or for whoever
        # gives a number where it has no guest
        earns = held.made(visit._replace(phone=payer, paid=True, closed=True))[0] if visit is not None else 0
        apart = len(check.get("checks") or ()) > 1
        whole = "table" if state.fields.get("table") else "tab" if is_tab(state.fields) else "order"
        worth = held.spend.worth if held.spend.on else Decimal(0)
        # how many times the points a dollar the check earns, where it falls in a slow time of its day
        times = held.times(visit) if visit is not None and earns > 0 else ONE
        # and what the owner calls the date it earns that by, where it is a date with a name
        named = held.date_name(visit) if times > ONE else ""
        # and whether that is today: an order for a later day earns by the day it is for
        now = localtime.service_day_of(hub.store.now_ms())
        today = visit is None or visit.day == now
        # the slow times a bill names under what its check earns, where the bills name them
        slow = held.slow_said(visit, now) if visit is not None and earns > 0 else ()
        if not payer:
            # what a number that is new would earn beside it: the bill cannot know whether this one is
            first = held.welcome(visit._replace(paid=True, closed=True)) if visit is not None else 0
            return ask_words(
                earns=earns,
                worth=worth,
                closed=state.status == "closed",
                several=whole if apart else "",
                first=first,
                times=times,
                today=today,
                slow=slow,
                named=named,
            )
        if payer == typed:
            name = "" if is_tab(state.fields) else state.fields.get("customer_name")
        else:
            name = next((guest.name for guest in seated if guest.phone == payer), "")
        name = " ".join(str(name or "").split())[:40]
        has = points_of(payer) or 0
        words: tuple[str, ...] = ()
        if held.on_bill:
            words = bill_words(
                name=name,
                has=has,
                worth=worth,
                left=any(row.get("reason") == POINTS for row in check.get("discounts") or ()),
                earns=earns,
                closed=state.status == "closed",
                several=f"{'at' if whole == 'table' else 'on'} this {whole}" if apart else "",
                first=first_visit_on(payer, visit, held) if visit is not None else 0,
                times=times,
                today=today,
                slow=slow,
                back=back_on(payer, visit, held) if visit is not None else 0,
                named=named,
            )
        if dishes and not apart:
            words += reward_words(name=name, has=has, dishes=dishes)
        return words

    def bill_dishes(held: Points) -> list[tuple[str, int]]:
        """The dishes to be had for points that a bill can name, each with what one costs: the ones on the
        menu today, by the menu's names, a size said where the dish is listed for one. No alcoholic drink,
        whatever points pay for at the table: paper in a guest's hand offers nobody a free drink."""
        defs = hub.menu.defs
        found = []
        for row in rewards_named(held.rewards, defs, alcohol=held.spend.alcohol):
            if row["gone"] or rewards_alcoholic(defs, row["item"]):
                continue
            found.append((f"{row['name']} ({row['size']})" if row["size"] else row["name"], row["points"]))
        return found

    def bill_points_sample() -> tuple[str, ...]:
        """What the sample bill says about points (`pos.printing.bill.SAMPLE`: $33.85 of food after its
        comp), by the rules as they stand: a guest's points where the bills say them, and the dishes 240
        points get where the bills name those; else what a bill with no guest asks where the bills ask for
        a number; else nothing. It is of no day, so it earns the plain rate, and names every slow time
        where the bills name them."""
        held = rules()
        dishes = bill_dishes(held) if held.rewards_on_bill else []
        if not (held.on_bill or held.ask_number or dishes) or not held.ever:
            return ()
        now = localtime.service_day_of(hub.store.now_ms())
        rule = held.on(now)
        earns = int(Decimal("33.85") * rule.per_dollar) if rule is not None and rule.on else 0
        worth = held.spend.worth if held.spend.on else Decimal(0)
        slow = held.slow_said(None, now) if earns else ()
        if not (held.on_bill or dishes):
            # the sample asks as a bill with no guest does: with the bonus a number that is new would earn
            first = rule.first_visit if earns and rule.welcomes else 0
            return ask_words(earns=earns, worth=worth, first=first, slow=slow)
        counted = bill_words(has=240, worth=worth, earns=earns, slow=slow) if held.on_bill else ()
        return counted + reward_words(has=240, dishes=dishes)

    hub.bill_points = bill_points
    hub.bill_points_sample = bill_points_sample

    @app.get("/settings/points")
    def read_points() -> dict[str, Any]:
        """The rules of the points in force today: whether anybody earns (`on`), how many points a dollar
        earns, what earns, how many days points last, since when and who set them, and the versions before.
        Until somebody sets a rate nobody earns. `rewards` are the dishes that can be had for points, as
        the menu calls them today (`pos.orders.rewards.named`): none until somebody lists one."""
        return setting_now(localtime.service_day_of(hub.store.now_ms()))

    def setting_now(today: date) -> dict[str, Any]:
        """The setting as Location › Points reads it, its dishes for points named by the menu of today."""
        held = rules()
        named = rewards_named(held.rewards, hub.menu.defs, alcohol=held.spend.alcohol)
        return {**held.setting(today), "rewards": named}

    @app.put("/settings/points")
    def write_points(body: PointsIn, grant: Annotated[Grant, Depends(a_manager)]) -> dict[str, Any]:
        """A manager sets the rules of the points. What earns counts from today (the day of service that is
        running): the checks of earlier days keep what they earned under the rules of their day. How long
        points last is one figure for all of them. What points are worth when spent counts for the points
        spent from now: a discount that already spends points keeps what it took off. The dishes to be had
        for points (`rewards`) are saved as one list, weighed against the menu as it is now, and count for
        the trades made from now: a dish already had for points stays had. It writes the setting and
        nothing else: no check, bill, sale or report moves by it."""
        today = localtime.service_day_of(hub.store.now_ms())
        data = body.model_dump(exclude_none=True)
        held = rules()
        try:
            if "rewards" in data:
                hub.menu.refresh()
                # an alcoholic drink goes on the list only where points pay for those, as this save leaves it
                drinks = data.get("spend_alcohol", held.spend.alcohol) is True
                menu = hub.menu.defs
                data["rewards"] = rewards_listed(data["rewards"], menu, alcohol=drinks, kept=held.rewards)
            saved = held.saved(data, today=today, by=grant.name)
        except ValueError as err:
            raise HTTPException(422, {"error": "bad_value", "message": str(err)}) from err
        try:
            hub.settings.put("points", saved.stored())
        except SettingsReadOnly as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        _log.info("the rules of the points were set by %s", grant.staff_id)
        hub.feed.changed("settings")
        return setting_now(today)

    @app.get("/orders/{order_id}/points")
    def read_spendable(order_id: str) -> dict[str, Any]:
        """What a screen asks before it offers to spend points on this check (`pos.orders.spend`): whether
        spending is `on`, what 100 points are `worth`, whether drinks count (`alcohol`) and a manager's PIN
        is asked for (`pin`); whether the check carries a number (`guest`) and how many `points` that guest
        has; the `most` that can be spent on it now, in `points` and the `amount` they take off (after
        every other discount, and nothing of the alcoholic drinks unless they count); what is `spent` on it
        already; and `why` nothing can be spent where nothing can. For whoever has the check open, as its
        guests are: a count and no number. It changes nothing: spending is a `discount` operation.

        `rewards` is the same for dishes had for points (`pos.orders.rewards.offers`): whether the owner
        listed any (`on`), the dishes of this check that can be traded now and what each costs, and the
        ones had for points already."""
        store = hub.store
        state, held = store.view(order_id), rules()
        taxes, pricing = hub.taxes, hub.pricing
        return {
            "order_id": order_id,
            **can_spend(state, taxes, pricing, held.spend, points_of),
            "rewards": reward_offers(state, taxes, pricing, held, hub.menu.defs, points_of),
        }

    @app.get("/reports/guests", dependencies=[Depends(holder("guests"))])
    def read_guests() -> dict[str, Any]:
        """Every customer who ordered with a phone number in the last year: how often, what they spent,
        when they were last here, what they order most, and who is a regular, new, or stopped coming."""
        store = hub.store
        now_ms = store.now_ms()
        entries = store.with_phone()
        held = rules()
        seen = None
        if held.returns:
            # how long each number was away: every check of two years, typed on or sat down on
            reach = back_reach(window(now_ms)[1])
            sat = hub.check_guests
            seen = seen_on(entries, [*sat.firsts(), *sat.since(localtime.service_day(reach)[0])], reach)
        elif held.welcomes:
            # which numbers are new, where a bonus for a first visit was ever set: nobody looks otherwise
            seen = seen_on(entries, hub.check_guests.firsts())
        return guests_report(
            everybody(entries, hub.check_guests.since(began(now_ms)), now_ms),
            entries,
            hub.customers.all(),
            defs=hub.menu.defs,
            now_ms=now_ms,
            tags=hub.guest_tags.all(),
            names=hub.guest_tags.names(),
            points=held,
            changes=by_hand_since(now_ms),
            seen=seen,
            # the customers the restaurant had before this POS are guests of the same list
            before=hub.customers_before.everybody(),
            # and so is a number a manager typed in by hand; what they typed of a guest's name stands
            typed=hub.guest_details.everybody(),
        )

    def by_hand_since(now_ms: int) -> list[PointChange]:
        """The changes by hand that can count in the year the list reads."""
        return hub.point_changes.since(localtime.service_day(window(now_ms)[0])[0])

    def began(now_ms: int) -> int:
        """Since when a guest can have sat down on a check of the year the list reads (a check opened the
        day before can count in it)."""
        return localtime.service_day(window(now_ms)[0])[0] - 2 * 24 * 60 * 60 * 1000

    def one_check(order_id: str, now_ms: int) -> tuple[dict[str, Any], list[CheckGuest]] | None:
        """This check with its guests and who pays it, and the guests as the hub noted them; None for a
        check that is no visit of the year or that nobody is noted on."""
        noted = hub.check_guests.on([order_id])
        read = checks_paid_by(sat_on(noted, now_ms), noted, now_ms) if noted else []
        return (read[0], noted) if read else None

    def no_check() -> HTTPException:
        words = "This check is no visit of the last year, or the hub noted no guest on it."
        return HTTPException(404, {"error": "no_check", "message": words})

    # Before `/reports/guests/{phone}`, which would take "payers" for a number.
    @app.get("/reports/guests/payers", dependencies=[Depends(holder("guests"))])
    def read_waiting() -> dict[str, Any]:
        """The checks of the year that wait for who paid: several guests sat on them, no number is typed
        on them and nobody said who pays, so their money counts for no guest. The newest first, each with
        its guests, for whoever reads the guest list to say who paid."""
        now_ms = hub.store.now_ms()
        noted = hub.check_guests.since(began(now_ms))
        first, today = window(now_ms)
        return {
            "first": first.isoformat(),
            "last": today.isoformat(),
            "now_ms": now_ms,
            "checks": [row for row in checks_paid_by(sat_on(noted, now_ms), noted, now_ms) if row["waits"]],
        }

    @app.get("/reports/guests/payers/{order_id}", dependencies=[Depends(holder("guests"))])
    def read_paid(order_id: str) -> dict[str, Any]:
        """One check with every guest of it and which of them its money counts for, whether it waits or
        somebody was said: what a guest's visit at a table of several guests opens."""
        found = one_check(order_id, hub.store.now_ms())
        if found is None:
            raise no_check()
        return found[0]

    @app.post("/reports/guests/payers/{order_id}")
    def say_paid(order_id: str, body: PaidIn, grant: Annotated[Grant, Depends(holder("guests"))]) -> dict[str, Any]:
        """Whoever may read the guest list says who paid this check, afterwards (`pays` false takes the
        word back): the word a tap on the check says, kept the same way, with the name behind the token.
        It is said of the guests the hub noted on the check, so it can be said when the book and the
        waitlist have forgotten the party, and of the number of a check that was merged in. The number
        typed on the check (`typed`) pays for want of a word: saying it takes the word from whoever had it.

        It is a word about the guest list alone: no money is taken, nothing is written on the check, and
        no bill, kitchen ticket, sale or report other than the guest list changes. 404 `no_check`; 404
        `unknown_guest` for a key that is no guest of this check. The answer is the check as it is read."""
        found = one_check(order_id, hub.store.now_ms())
        if found is None:
            raise no_check()
        row, noted = found
        guest = next((guest for guest in row["guests"] if guest["key"] == body.guest), None)
        if guest is None:
            raise HTTPException(
                404, {"error": "unknown_guest", "message": "This guest is not a guest of this check any more."}
            )
        if guest["typed"] and not body.pays:
            words = "The number on the check pays unless another guest is said to: say who paid instead."
            raise HTTPException(422, {"error": "bad_value", "message": words})
        kept_guests = hub.check_guests
        try:
            if body.pays and not guest["typed"]:
                source, _, source_id = body.guest.partition(":")
                said = kept_guests.pay(source, source_id, True, by=grant.name)
                if said is None or said.order_id != order_id:
                    raise HTTPException(
                        503, {"error": "not_kept", "message": "The hub could not keep who paid. Try again in a moment."}
                    )
            else:
                # the word is taken back: from this guest (every note of their number on the check), or,
                # for the number typed on the check, from whoever had it
                for other in noted:
                    if other.pays and (guest["typed"] or other.phone == guest["phone"]):
                        kept_guests.pay(other.source, other.source_id, False)
        except GuestsReadOnly as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        _log.info(
            "who paid check %s was said from the guest list by %s (%s)",
            order_id,
            grant.staff_id,
            "paid" if body.pays else "taken back",
        )
        # a screen with this check open shows who pays: it reads again
        for topic, source in (("reservations", "reservation"), ("waitlist", "waitlist")):
            if any(other.source == source for other in noted):
                hub.feed.changed(topic)
        now = one_check(order_id, hub.store.now_ms())
        if now is None:
            raise no_check()
        return now[0]

    # Before `/reports/guests/{phone}`, which would take "tags" for a number.
    @app.get("/reports/guests/tags", dependencies=[Depends(holder("guests"))])
    def read_tags_offered(phone: str | None = Query(None, max_length=40)) -> dict[str, Any]:
        """What the box that tags a guest needs where the list was not read: the tags on offer, what they
        are held to, and the tags this number carries now. The number need not have ordered."""
        digits = phone_digits(phone) if phone is not None else ""
        if phone is not None and len(digits) < SHORTEST:
            raise HTTPException(422, {"error": "bad_value", "message": "That is not a phone number."})
        kept_tags = hub.guest_tags
        carried = (kept_tags.get(digits) if digits else None) or {}
        return {
            "tags": offered(kept_tags.all()),
            "tag_max": TAG_MAX,
            "tags_most": TAGS_MOST,
            "phone": digits,
            "carried": list(carried.get("tags") or ()),
            "tags_by": str(carried.get("by") or ""),
            "tags_ms": carried.get("at_ms") if carried.get("tags") else None,
        }

    def closely(digits: str, now_ms: int) -> dict[str, Any]:
        """The guest at this number read closely, as the list has them now. 404 `no_guest` for a number with
        no visit in the year that carries no tag and is not on the list of the customers from before."""
        store = hub.store
        entries = store.index(phone=digits) if digits else []
        kept_tags = hub.guest_tags
        # the checks this number sat on, with everybody else who sat on them: who pays depends on them
        mine = hub.check_guests.of_phone(digits) if digits else []
        seated = hub.check_guests.on({guest.order_id for guest in mine}) if mine else []
        held = rules()
        typed = hub.guest_details.of(digits) if digits else {}
        report = guest_report(
            digits,
            everybody(entries, seated, now_ms),
            entries,
            hub.customers.get(digits) if digits else None,
            defs=hub.menu.defs,
            now_ms=now_ms,
            tags=kept_tags.get(digits) if digits else None,
            name=kept_tags.names().get(digits, "") if digits else "",
            points=held,
            changes=hub.point_changes.of_phone(digits) if digits else (),
            seen=seen_of(digits, entries, mine, held, window(now_ms)[1]),
            before=hub.customers_before.of(digits) if digits else None,
            typed=typed,
        )
        if report is None:
            raise HTTPException(404, {"error": "no_guest", "message": "No visit from this number in the last year."})
        return {**report, **reached(digits, typed)}

    def reached(digits: str, typed: Mapping[str, Any]) -> dict[str, Any]:
        """How the guest at this number is reached, as whoever takes their order is told it
        (`pos.customers.customer_card`): their `email` and their `address`; and under `typed` which of
        their name, their e-mail address and their address a manager typed by hand, with who and when."""
        card = customer_card(
            hub.store,
            hub.customers,
            digits,
            total=lambda state: "",  # nobody reads the orders' sums here
            before=hub.customers_before,
            details=hub.guest_details,
        )
        return {
            "email": card["email"],
            "address": card["address"],
            "typed": {what: one.as_json() for what, one in typed.items()},
        }

    # Before `/reports/guests/{phone}`, which would take "points" for a number.
    @app.get("/reports/guests/points", dependencies=[Depends(holder("guests"))])
    def read_by_hand() -> dict[str, Any]:
        """Every change a manager made to a guest's points by hand in the year the list reads, the newest
        first: whose (`phone`), how many (`points`, less than nothing taken), why, who made it and when;
        and what they `given` and `taken` together. For whoever may read the guest list. `more` says the
        list was cut at its `LISTED_MOST` newest. It reads no order."""
        now_ms = hub.store.now_ms()
        first, today = window(now_ms)
        made = [change for change in by_hand_since(now_ms) if first <= change.day <= today]
        made.sort(key=lambda change: change.at_ms, reverse=True)
        return {
            "first": first.isoformat(),
            "last": today.isoformat(),
            "now_ms": now_ms,
            "changes": [change.as_json() for change in made[:LISTED_MOST]],
            "more": len(made) > LISTED_MOST,
            "given": sum(change.points for change in made if change.points > 0),
            "taken": -sum(change.points for change in made if change.points < 0),
            "most": HAND_MOST,
            "reason_max": HAND_REASON_MAX,
        }

    @app.get("/reports/guests/{phone}", dependencies=[Depends(holder("guests"))])
    def read_guest(phone: str) -> dict[str, Any]:
        """One guest of the list read closely: more of their favourite dishes and their latest visits."""
        return closely(phone_digits(phone), hub.store.now_ms())

    @app.post("/reports/guests/{phone}/points")
    def change_by_hand(phone: str, body: HandPointsIn, request: Request) -> dict[str, Any]:
        """A manager gives the guest at this number points, or takes some away, by hand: for a complaint,
        for a visit rung on the wrong number, for a mistake. Their PIN is typed for this one change, and it
        is kept under their name with the reason, for good: nothing changes or takes out a change, and one
        made by mistake is put right by the opposite one.

        Points given count like a check's of today: for as long, and spent the same way. Points taken come
        off the oldest first, and no more than the guest has. It moves a count of points and nothing else:
        no check, bill, sale or report. 409 `points_off` where no rate was ever set; 404 `no_guest` for a
        number the list does not have; 422 `bad_value`, in a sentence, for what cannot be done. The answer
        is the guest read closely, as the list has them now."""

        def refused(words: str) -> HTTPException:
            return HTTPException(422, {"error": "bad_value", "message": words})

        digits = phone_digits(phone)
        if len(digits) < SHORTEST:
            raise refused("That is not a phone number.")
        try:
            points, reason = clean_points(body.points), clean_reason(body.reason)
        except ChangeRefused as err:
            raise refused(str(err)) from err
        if body.id is not None and not CHANGE_ID.match(body.id):
            raise refused("id is 8 to 80 letters, digits, - or _")
        if not rules().ever:
            words = "Nobody earns points here yet: set how many a dollar earns under Location, Points, first."
            raise HTTPException(409, {"error": "points_off", "message": words})
        # whose change it is: the PIN typed for it, and a manager's or an owner's only
        try:
            found = hub.staff.by_pin(body.pin, device=body.device, address=address_of(request))
        except Locked as err:
            raise HTTPException(423, {"error": "locked", "seconds": round(err.seconds_left)}) from err
        if found is None:
            raise HTTPException(401, {"error": "unknown_credential"})
        if found.role not in MANAGERS:
            raise HTTPException(403, {"error": "not_allowed", "role": found.role, "power": "points"})
        kept = hub.point_changes
        # The guest's points are read and the change written as one step, under the lock a check spends
        # points under: a change by hand and a spend at a table cannot both count on the same points.
        with hub.spending:
            now_ms = hub.store.now_ms()
            guest = closely(digits, now_ms)
            if body.id is not None and kept.get(body.id) is not None:
                return guest  # sent twice (the screen heard no answer the first time): made once
            has = guest["guest"]["points"]
            if points < 0 and -points > has:
                who = guest["guest"]["name"] or "This guest"
                raise refused(
                    f"{who} has no points to take."
                    if has <= 0
                    else f"{who} has {has:,} point{'' if has == 1 else 's'}: no more than that can be taken."
                )
            change = PointChange(
                body.id or uuid.uuid4().hex, digits, points, reason, found.name, found.staff_id, now_ms
            )
            try:
                kept.put(change)
            except ChangesReadOnly as err:
                # A standby hub: the terminal moves to the next address, as for an order.
                raise HTTPException(503, {"error": "read_only"}) from err
        _log.info("%s points were %s by hand by %s", abs(points), "given" if points > 0 else "taken", found.staff_id)
        # the screens that show a seated guest's points read again; only that something changed is told
        for topic in ("reservations", "waitlist"):
            hub.feed.changed(topic)
        return closely(digits, hub.store.now_ms())

    @app.put("/reports/guests/{phone}")
    def write_guest(phone: str, body: GuestIn, grant: Annotated[Grant, Depends(holder("guests"))]) -> dict[str, Any]:
        """Whoever may read the guest list keeps the note and the tags of the guest at this number: either
        or both, and only what is not as it was is written, so each keeps who wrote it last. Under
        `details`, what they typed about the guest themselves: the `name`, the `email` and the `address`,
        each that is sent (an empty one empties its box; `pos.guest_details`). The answer then says how the
        guest is reached now and what the list says of them, beside the note and the tags."""
        digits = phone_digits(phone)
        if len(digits) < SHORTEST:
            raise HTTPException(422, {"error": "bad_value", "message": "That is not a phone number."})
        notes, kept_tags = hub.customers, hub.guest_tags
        try:
            # a tag is spelt as the guests who carry it spell it, the spelling most of them carry first
            known = [row["tag"] for row in offered(kept_tags.all())]
            tags = None if body.tags is None else clean_tags(body.tags, known)
        except ValueError as err:
            raise HTTPException(422, {"error": "bad_value", "message": str(err)}) from err
        note = None if body.note is None else clean_note(body.note)
        name = clean_name(body.name)
        details = hub.guest_details
        try:
            # what was typed about the guest themselves, each thing that was sent
            said = {
                what: clean_detail(what, text)
                for what, text in (body.details.model_dump() if body.details is not None else {}).items()
                if text is not None
            }
        except ValueError as err:
            raise HTTPException(422, {"error": "bad_value", "message": str(err)}) from err
        now_ms = hub.store.now_ms()
        try:
            was = details.of(digits) if said else {}
            # only what is not as it was typed before: each thing keeps who typed it last
            said = {what: text for what, text in said.items() if what not in was or was[what].said != text}
            if said:
                details.put(digits, said, by=grant.name, at_ms=now_ms)
            if tags is not None and tags != (kept_tags.get(digits) or {}).get("tags", []):
                kept_tags.put(digits, tags, by=grant.name, at_ms=now_ms, name=name)
                # The book and the waitlist show a number's tags on its reservation and its party: the
                # screens that have one open read it again. Only that something changed is told, never what.
                for topic in ("reservations", "waitlist"):
                    hub.feed.changed(topic)
            elif name and name != kept_tags.names().get(digits, ""):
                # the same tags under another name: the name alone, so who put the tags on stays
                kept_tags.rename(digits, name)
            if note is not None and note != (notes.get(digits) or {}).get("note", ""):
                notes.put(digits, note, by=grant.name, at_ms=now_ms)
        except (NotesReadOnly, TagsReadOnly, DetailsReadOnly) as err:
            # A standby hub: the terminal moves to the next address, as for an order.
            raise HTTPException(503, {"error": "read_only"}) from err
        about, carried = notes.get(digits) or {}, kept_tags.get(digits) or {}
        kept = {
            "phone": digits,
            "note": str(about.get("note") or ""),
            "note_by": str(about.get("by") or ""),
            "note_ms": about.get("at_ms") if about.get("note") else None,
            "tags": list(carried.get("tags") or ()),
            "tags_by": str(carried.get("by") or ""),
            "tags_ms": carried.get("at_ms") if carried.get("tags") else None,
        }
        if body.details is None:
            return kept  # the note and the tags alone, as a screen from before the details asks
        # What the list says of the guest now: what was typed may have named them, and may have made a
        # guest of a number that was none. It is read after the write, which stands whatever the reading
        # comes to: `guest` is nothing where the list has nobody at this number (nothing typed stands, and
        # the number is in the list for nothing else), and is left out where the reading failed, so the
        # screen keeps the guest it has and reads the list again for the rest.
        answer = {**kept, **reached(digits, details.of(digits))}
        try:
            answer["guest"] = closely(digits, hub.store.now_ms())["guest"]
        except HTTPException:
            answer["guest"] = None
        except Exception:  # noqa: BLE001 - it is kept
            _log.exception("a guest was kept and could not be read again")
        return answer

    @app.get("/orders/{order_id}/tags")
    def read_table_tags(order_id: str) -> dict[str, Any]:
        """The `tags` of the guests who were seated on this check, and nothing else about them: what the
        screen with a table's check open shows the server. The guests are the reservation's or the waitlist
        party's the host sat down on it, and any that joined the table after; their number stays in the
        book and on the list and is not put on the check. It opens no order and names nobody, as the call
        for a number that rings does (`GET /customers/tags`)."""
        seated = [
            *hub.reservations.seated_on(order_id),
            *hub.waitlist.seated_on(order_id),
        ]
        phones = [row.phone for row in seated if row.phone]
        tags = tags_together(phones, hub.guest_tags.all()) if phones else []
        return {"order_id": order_id, "tags": tags}

    def sits_on(order_id: str) -> list[tuple[str, Any]]:
        """The reservations and the waitlist parties the host sat down on this check, the first to sit
        first, each with where it is from."""
        return sorted(
            [
                *(("reservation", booking) for booking in hub.reservations.seated_on(order_id)),
                *(("waitlist", party) for party in hub.waitlist.seated_on(order_id)),
            ],
            key=lambda sat: sat[1].seated_ms or 0,
        )

    def id_of(where: str, row: Any) -> str:
        """A party's id where it is from: its reservation's, or its line's of the waitlist."""
        return str(row.booking_id if where == "reservation" else row.party_id)

    def key_of(where: str, row: Any) -> str:
        """What a party is known by when somebody says it pays: where it is from and its id there. It says
        nothing of the guest."""
        return f"{where}:{id_of(where, row)}"

    @app.get("/orders/{order_id}/seated")
    def read_seated(order_id: str) -> dict[str, Any]:
        """Who was seated on this check: each reservation's and each waitlist party the host sat down on
        it, the first to sit first, with its name, how many they are, the note written on the reservation
        or the party and the tags its number carries; and all their `tags` together. For whoever serves the
        table. The number is not told, and nothing is put on the check: it opens no order.

        Each party also says what it is known by (`key`), whether it left a number and so is a guest of the
        guest list (`listed`), and whether somebody said it `pays` the check (`POST /orders/{id}/payer`).
        `payer` says this hub takes that word. `points` is how many points the party's guest has
        (docs/points.md): null where no rate was ever set, or the party left no number. `back_due` is the
        bonus for coming back a check of today would earn that guest (`back_due_of`), 0 where none would:
        a count as well, and nothing of how long they were away. `first_due` is the bonus for a first
        visit a check of today would earn a number that is new (`first_due_of`), 0 where none would."""
        seated = sits_on(order_id)
        carried = hub.guest_tags.all() if any(row.phone for _, row in seated) else {}
        try:
            paying = {(guest.source, guest.source_id) for guest in hub.check_guests.on([order_id]) if guest.pays}
        except Exception:  # noqa: BLE001 - who sits here is told whether or not who pays can be read
            _log.exception("who pays a check could not be read")
            paying = set()

        def points(row: Any) -> int | None:
            try:
                return points_of(row.phone)
            except Exception:  # noqa: BLE001 - who sits here is told whether or not their points can be read
                _log.exception("a guest's points could not be read")
                return None

        def due(row: Any) -> int:
            try:
                found = back_due_of(row.phone)
            except Exception:  # noqa: BLE001 - who sits here is told whether or not the bonus can be read
                _log.exception("a guest's bonus for coming back could not be read")
                return 0
            return found[0] if found is not None else 0

        def first(row: Any, back: int) -> int:
            if back > 0:  # a guest who is back is not new: nothing more is read
                return 0
            try:
                return first_due_of(row.phone) or 0
            except Exception:  # noqa: BLE001 - who sits here is told whether or not the bonus can be read
                _log.exception("a guest's bonus for a first visit could not be read")
                return 0

        def party(where: str, row: Any) -> dict[str, Any]:
            back = due(row)
            return {
                "from": where,
                "name": row.name,
                "size": row.size,
                "note": row.note,
                "tags": tags_together([row.phone], carried),
                "key": key_of(where, row),
                "listed": len(phone_digits(row.phone)) >= SHORTEST,
                "pays": (where, id_of(where, row)) in paying,
                "points": points(row),
                "back_due": back,
                "first_due": first(row, back),
            }

        return {
            "order_id": order_id,
            "parties": [party(where, row) for where, row in seated],
            "tags": tags_together([row.phone for _, row in seated], carried),
            "payer": True,
        }

    @app.post("/orders/{order_id}/payer", dependencies=[Depends(somebody)])
    def say_payer(order_id: str, body: PayerIn) -> dict[str, Any]:
        """Whoever serves the table says which guest of this check pays it (`pays` false takes the word
        back): the check's money counts for that guest in the guest list, and for no other
        (docs/guest-list.md, "Who pays"). One guest pays a check, so the word moves from whoever had it. Any
        of the staff may say it, as any of them may open the check; who said it is kept with the word.

        It is a word about the guest list alone. No money is taken, nothing is written on the check, and no
        bill, kitchen ticket, sale or report other than the guest list changes. 401 `signed_out`; 404
        `unknown_party` for a party that does not sit on this check; 409 `no_number` for one that left no
        phone number, which the guest list cannot count. The answer is who sits on the check now, as
        `GET /orders/{id}/seated` says it; no number is in it."""
        staff = acting(hub, body.staff_id)  # whoever signed in at the screen
        found = next(((where, row) for where, row in sits_on(order_id) if key_of(where, row) == body.party), None)
        if found is None:
            raise HTTPException(
                404, {"error": "unknown_party", "message": "This party does not sit on this check any more."}
            )
        where, row = found
        if len(phone_digits(row.phone)) < SHORTEST:
            who = " ".join(str(row.name or "").split()) or "This party"
            raise HTTPException(
                409,
                {"error": "no_number", "message": f"{who} left no phone number, so the guest list cannot count them."},
            )
        note_guest(hub, where, row)  # the party is a guest of this check, noted or not when it sat down
        try:
            said = hub.check_guests.pay(where, id_of(where, row), body.pays, by=staff.name)
        except GuestsReadOnly as err:
            raise HTTPException(503, {"error": "read_only"}) from err
        if said is None or said.order_id != order_id:
            raise HTTPException(
                503, {"error": "not_kept", "message": "The hub could not keep who pays. Try again in a moment."}
            )
        _log.info(
            "who pays check %s was said by %s (%s)", order_id, staff.staff_id, "pays" if body.pays else "taken back"
        )
        hub.feed.changed("reservations" if where == "reservation" else "waitlist")
        return read_seated(order_id)
