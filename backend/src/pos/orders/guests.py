"""The guest list: every customer who ordered with a phone number, and how good a guest each one is.

A guest is a phone number that has ordered (`pos.customers`): nothing is typed in for the list's sake, and
nothing new is kept. It is read from the same orders as the sales report, a year of them: for each guest
how many times they came, what they spent, when they were last here, and what they order most. Three lists
are picked out of it:

- regulars: `REGULAR_VISITS` visits or more in the last `REGULAR_DAYS` days;
- stopped coming: `REGULAR_VISITS` visits or more in the year, and none for `LAPSED_DAYS` days. A guest on
  this list is not on the regulars' list as well;
- new: their first order ever was in the last `NEW_DAYS` days.

How it is counted:

- A visit is an order with at least one dish on it that carries the number. It counts on the day the sales
  count it on (the day it was opened, or the day it is for when that is later), and only once that day has
  come. An order voided whole is no visit, and a dish voided or taken off is not in it.
- A check can have more guests than the number typed on it: every party the host seated on it from its
  reservation or the waitlist that left a number, and the number of a check that was merged into it
  (`pos.check_guests`). Each of them has the visit, a number once (`shared_out`): they came in and ordered.
- The money of a check is one guest's, the one who pays (`payer_of`): the guest somebody said pays, with a
  tap on the check (`pos.check_guests`, `pay`); with no such word, the number typed on the check; on a
  check with no number, its only guest. A check with several guests, no number and no word is nobody's
  money until one is said or typed (`waits` on its visits). A visit that somebody else paid is `paid`
  false, and counts as a visit.
- The checks that wait are counted for the list (`waiting`: how many, and what they come to), and each is
  read with everybody who is a guest of it (`paid_by`), so whoever may read the list can say who paid
  afterwards. A visit says how many `guests` its check has and at which `table` it was.
- `spent` is the net sales of the visits they paid: every dish at the price it was sold at, less comps and
  discounts, before tax, charges and gratuity. Added up over every guest it is the net sales of the checks
  that have a guest who pays, each check once.
- Favourite dishes are counted by how many were sold, a dish by its code while the menu has it (called what
  the menu calls it today), an off-menu dish by the name typed for it.
- `since_ms` and `orders_ever` are of every order the number ever placed, not only the year's: what the
  to-go form says of a caller ("12 orders since Mar 2025").

Beside each guest stand the two things the restaurant keeps about a number: the note (`pos.customers`) and
the tags a manager put on it (`pos.guest_tags`), with every tag there is to offer and how many of the
list's guests carry it.

A number that carries a tag and has no visit in the year is listed too, apart from the guests who ordered
(`tagged`): somebody tagged from their reservation or their line of the waitlist before their first order,
or a guest of long ago. Its row has the shape of a guest's with no visit and nothing spent, under the name
it was tagged by. It is counted in no total and no tag's `guests`: those are of the guests who ordered.

The restaurant had customers before its first order here, and their list can be loaded into the hub
(`pos.customers_before`, docs/customer-list.md). They are guests of this list, the same list: a number of
theirs that ordered here in the year has its row as ever, called by the list's name where no visit names
it, and counted as a guest since its first order before this POS (`with_before`); a number of theirs with
no visit in the year is listed too (`before`), with how often it ordered before and when last, and no
visit, no money and no place in any total. The three lists stay what they are, lists of the visits here:
nothing the old list says makes a regular or a guest who stopped coming. It makes nobody new who is not:
a customer of years is not new on the day of their first order here.

What a manager typed about a number in the guest list stands over all of that (`pos.guest_details`,
`typed_too`): the name typed there is the guest's name on every row, and a number that was typed in with one
and never ordered is listed with the tagged ones (`tagged`), a guest's row with no visit, for as long as
something typed about it stands.

Where the owner set a rate, the guest who pays a check earns points on it (`pos.orders.points`,
docs/points.md): each guest's row says how many they have (`points`), the list what they all have, and a
guest read closely what each visit earned, or why it earned nothing, and which of their points stop
counting first. They are read off the visits, like everything here: nothing is kept for them. Points a
guest spent on a check (`pos.orders.spend`) are off their count, and said beside it (`points_spent`, on
their row and on the visit they were spent on); the money they took off is a discount of that check, so it
is out of `spent` and of every sales figure as any discount is.

Where the owner set a bonus for a first visit, a number that is new earns it once, on its first check
(`pos.orders.points`, `first_visit_of`). Whether a number is new is read here, off what the hub has however
old (`seen_on`): the closed orders that carry the number, and the first time it sat down on a check. The
visit the bonus went with says it (`points_first`).

Where the owner set a bonus for coming back, a number that was on no check for the days they set earns it
the day it comes back (`pos.orders.points`, `back_visits_of`). Whether it was away is read here as well,
off the same two things (`seen_on` with `since`: every check the number was on in the two years a visit of
this list can be weighed against). The visit the bonus went with says it (`points_back`).

And where a number is away that long today, its row says the bonus that waits for it (`back_waits`, with
`back_away`, the days it has been on no check; `pos.orders.points`, `back_waiting`), and the list how many
guests one waits for (`back_waiting` of the `totals`): what whoever rings them up can tell them. A tagged
number with no visit in the year has one too, where it was ever on a check. It is the bonus as the rules
stand today; nothing is kept for it, and nothing is sent to anybody.

What one order comes to as a visit (`Visit`, from `visit_of`) is remembered in the hub's memory while its
log stays as it was (`VisitMemo`), as the sales are: a year of orders with a number is read from the log
once after the hub starts and from memory after that.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable, Iterator, Mapping, Sequence
from datetime import date, timedelta
from decimal import Decimal
from sys import intern
from typing import Any, NamedTuple

from .. import localtime
from ..check_guests import CheckGuest
from ..customers import NOTE_MAX, SHORTEST
from ..customers_before import Before
from ..guest_details import ADDRESS_MAX, EMAIL_MAX, NAME, NAME_MAX, Typed, says
from ..guest_tags import TAG_MAX, TAGS_MOST, offered
from ..menu.defs import Definitions
from ..sync.oplog import OrderEntry, OrderState, in_words, phone_digits, promised_ms, table_in_words
from ..tax import TaxProfile
from .adjustments import PricingRules
from .day import TAB, ZERO
from .memo import OrderMemo
from .points import ONE, Points, Seen, back_visits_of, back_waiting, first_visit_of, rate_text, spent_on, tally
from .sales import CENT, as_it_is, for_each, sale_of

LOOK_BACK_DAYS = 365
"""How many days of service the list reads, today the last of them."""
REGULAR_VISITS = 3
REGULAR_DAYS = 90
LAPSED_DAYS = 60
NEW_DAYS = 30
FAVOURITES = 3
"""How many favourite dishes each guest of the list carries; one guest read alone carries `MORE_FAVOURITES`."""
MORE_FAVOURITES = 10
LATEST = 10
"""How many of their latest visits one guest read alone lists."""


class Visit(NamedTuple):
    """One order of a customer, as the guest list counts it."""

    phone: str  # digits
    order_id: str
    order_no: int | None  # the hub's number for a to-go order, where the log holds one that can be read
    day: date  # the day of service it counts on
    opened_ms: int
    net: Decimal
    name: str  # the customer's name on the order
    kind: str
    dishes: tuple[tuple[str | None, str, int], ...]  # code (None for a name that was typed), name, how many
    paid: bool = True  # the check's money is this guest's; false for a guest of a check somebody else pays
    seated: bool = False  # a guest the host seated on the check (`pos.check_guests`), not the number typed on it
    waits: bool = False  # the check has several guests and nobody said who pays: its money is nobody's yet
    guests: int = 1  # how many guests the check has, this one among them
    table: str = ""  # the table the check is of, as its name is written; empty for an order with none
    closed: bool = False  # the check is closed: an open one is still being rung, and earns no points yet
    alcohol: Decimal = ZERO  # of `net`, what its alcoholic drinks come to (`pos.orders.points`)
    catering: bool = False  # a catering order
    spent: int = 0  # the points spent on the check as it stands (`pos.orders.spend`),
    spender: str = ""  # the digits of the number whose points they are: the one typed on the check,
    spent_day: date | None = None  # and the day of service they were put on
    minute: int | None = None  # what the clock read (minutes after midnight) at the moment it counts at:
    # when it was opened, or when it is promised for where that is on a later day of service


def visit_of(state: OrderState, taxes: TaxProfile, rules: PricingRules | None, one: Any = as_it_is) -> Visit | None:
    """This order as a visit, or None when it is none: no number on it, voided whole, or no dish on it."""
    phone = phone_digits(state.fields.get("phone"))
    if len(phone) < SHORTEST:
        return None
    return _visit(state, taxes, rules, one, phone)


def check_of(state: OrderState, taxes: TaxProfile, rules: PricingRules | None, one: Any = as_it_is) -> Visit | None:
    """This order as the visit of whoever sat on it, whether or not a number is typed on it: what `visit_of`
    makes of it, with `phone` the number on the check or empty. None for an order voided whole or with no
    dish on it."""
    phone = phone_digits(state.fields.get("phone"))
    return _visit(state, taxes, rules, one, phone if len(phone) >= SHORTEST else "")


def _visit(state: OrderState, taxes: TaxProfile, rules: PricingRules | None, one: Any, phone: str) -> Visit | None:
    if state.first is None:
        return None
    sale = sale_of(state, taxes, rules)
    if sale is None or sale.void or not sale.lines:
        return None
    dishes: dict[tuple[str | None, str], int] = {}
    # The order's number only where it is a whole number: a log from before the door may hold one that is
    # words or a list (docs/operations.md, "A log from before the door"), and a visit then has none.
    order_no = state.fields.get("order_no")
    for line in sale.lines:
        key = (None, line.typed) if line.typed else (line.item, line.name)
        dishes[key] = dishes.get(key, 0) + line.qty
    return Visit(
        phone=phone,
        order_id=state.order_id,
        order_no=order_no if type(order_no) is int else None,
        day=sale.day,
        opened_ms=state.first.wall_ms,
        net=sale.gross - sale.off,
        name=intern(" ".join(in_words(state.fields, "customer_name").split())),
        kind=sale.kind,
        dishes=one(tuple((item, name, qty) for (item, name), qty in dishes.items())),
        table=intern(" ".join(table_in_words(state.fields).split())),
        closed=state.status == "closed",
        alcohol=sale.alcohol,
        catering=state.fields.get("channel") == "catering",
        spent=sale.spent,
        spender=sale.spender,
        spent_day=localtime.service_day_of(sale.spent_ms) if sale.spent and sale.spent_ms is not None else None,
        minute=localtime.minute_of(_counts_at(state, state.first.wall_ms)),
    )


def _times_said(points: Points | None, visit: Visit, earned: int) -> str | None:
    """How many times the points a dollar a visit earned at, as it is written ("2", "1.5"), where it earned
    and fell in a slow time; None for the plain rate, and where no points are given at all."""
    times = points.times(visit) if points is not None and earned > 0 else ONE
    return rate_text(times) if times > ONE else None


def _counts_at(state: OrderState, opened: int) -> int:
    """The moment an order counts at for what its hour earns: when it was `opened`, or when it is promised
    for where that is on a later day of service (the day its sale counts on, `pos.orders.day.order_day`)."""
    promised = promised_ms(state.fields.get("promised_at"))
    if promised is not None and localtime.service_day_of(promised) > localtime.service_day_of(opened):
        return promised
    return opened


class VisitMemo(OrderMemo):
    """Each order's `Visit`, remembered (`OrderMemo`): 100,000 orders with a number, some years of them, a
    few hundred bytes each, so some 50 MB at the very most."""

    def __init__(self, keep: int = 100_000, at_once: int = 500) -> None:
        super().__init__(visit_of, keep, at_once)


class CheckMemo(OrderMemo):
    """Each check that somebody was seated on, as a `Visit` (`check_of`), remembered the same way: 40,000
    checks, more than a year of seated parties, some 20 MB at the very most."""

    def __init__(self, keep: int = 40_000, at_once: int = 500) -> None:
        super().__init__(check_of, keep, at_once)


def payer_of(typed: str, guests: Sequence[str], said: str = "") -> str:
    """Which guest of a check pays, so that its money counts for one guest and for no more: the one
    somebody `said` pays (a tap on the check, `pos.check_guests`), when that is a guest of the check; else
    the number `typed` on the check; with none typed, the only one of its `guests`; with several guests,
    no number and no word, nobody yet (empty)."""
    if said and said in guests:
        return said
    if typed:
        return typed
    return guests[0] if len(guests) == 1 else ""


def shared_out(typed: Iterable[Visit], checks: Iterable[Visit], seated: Iterable[CheckGuest]) -> Iterator[Visit]:
    """The visits as the guest list counts them, with the guests the hub knows sat on a check
    (`pos.check_guests`) counted beside the number typed on it. `typed` are the visits of the orders that
    carry a number (`visit_of`), `checks` the checks somebody sat on (`check_of`), `seated` who sat on them.

    Every guest of a check has the visit, a number once: the number on the check first, then the others in
    the order they sat down. The money is the one's who pays (`payer_of`); for everybody else the visit is
    `paid` false. A visit of an order nobody was seated on comes out as it went in, so a list with no
    seated guest is the list it always was."""
    by_check: dict[str, list[CheckGuest]] = {}
    for guest in sorted(seated, key=lambda guest: (guest.at_ms, guest.source, guest.source_id)):
        by_check.setdefault(guest.order_id, []).append(guest)
    seen: set[str] = set()
    for visit in typed:
        seen.add(visit.order_id)
        others = by_check.get(visit.order_id)
        if others:
            yield from _guests_of(visit, others)
        else:
            yield visit
    for check in checks:
        others = by_check.get(check.order_id)
        if others and check.order_id not in seen:
            seen.add(check.order_id)
            yield from _guests_of(check, others)


def _guests_of(check: Visit, seated: Sequence[CheckGuest]) -> Iterator[Visit]:
    names: dict[str, str] = {check.phone: check.name} if check.phone else {}
    for guest in seated:
        names.setdefault(guest.phone, intern(guest.name))
    said = next((guest.phone for guest in seated if guest.pays), "")
    payer = payer_of(check.phone, list(names), said)
    for phone, name in names.items():
        yield check._replace(
            phone=phone,
            name=name,
            paid=phone == payer,
            seated=phone != check.phone,
            waits=not payer,
            guests=len(names),
        )


TYPED = "typed"
"""What the number typed on a check is known by, where somebody says afterwards who paid the check. The
other guests of a check are known by where the hub noted them: "reservation:<id>", "waitlist:<id>",
"check:<id>" (`pos.check_guests`)."""


def paid_by(check: Visit, seated: Sequence[CheckGuest]) -> dict[str, Any]:
    """One check with everybody who is a guest of it, and which of them its money counts for: what
    whoever says afterwards who paid it is shown. `check` is the check as a visit (`check_of`), `seated`
    who the hub noted on it, the first to sit first.

    The guests are the ones `shared_out` gives the visit, in its order: the number typed on the check
    first (`typed`), then the others, a number once. Each has the `key` it is said by, its `name` and its
    `phone`, and `pays` for the one the money counts for (`payer_of`). `waits` when it counts for nobody
    yet; `said_by` is who said the one that pays, empty where nobody had to: the number on the check, or
    its only guest."""
    guests: list[dict[str, Any]] = []
    if check.phone:
        guests.append({"key": TYPED, "name": check.name, "phone": check.phone, "typed": True})
    said = said_by = ""
    for guest in seated:
        if guest.pays and not said:
            said, said_by = guest.phone, guest.pays_by
        if all(guest.phone != listed["phone"] for listed in guests):
            key = f"{guest.source}:{guest.source_id}"
            guests.append({"key": key, "name": guest.name, "phone": guest.phone, "typed": False})
    payer = payer_of(check.phone, [guest["phone"] for guest in guests], said)
    return {
        "order_id": check.order_id,
        "order_no": check.order_no,
        "table": check.table,
        "day": check.day.isoformat(),
        "opened_ms": check.opened_ms,
        "kind": check.kind,
        "net": str(check.net),
        "guests": [{**guest, "pays": guest["phone"] == payer} for guest in guests],
        "waits": not payer,
        "said_by": said_by if payer and payer == said else "",
    }


def checks_paid_by(checks: Iterable[Visit], seated: Iterable[CheckGuest], now_ms: int) -> list[dict[str, Any]]:
    """Each of these checks that counts in the days the list reads (`window`), with its guests and who
    pays it (`paid_by`), the newest first. `checks` are the checks somebody sat on (`check_of`), `seated`
    who sat on them; a check nobody is noted on is left out."""
    first, today = window(now_ms)
    by_check: dict[str, list[CheckGuest]] = {}
    for guest in sorted(seated, key=lambda guest: (guest.at_ms, guest.source, guest.source_id)):
        by_check.setdefault(guest.order_id, []).append(guest)
    rows = [
        (check.day, check.opened_ms, check.order_id, paid_by(check, by_check[check.order_id]))
        for check in checks
        if check.order_id in by_check and first <= check.day <= today
    ]
    return [row for *_, row in sorted(rows, key=lambda row: row[:3], reverse=True)]


def window(now_ms: int) -> tuple[date, date]:
    """The days the list reads: the `LOOK_BACK_DAYS` days of service that end with the one running."""
    today = localtime.service_day_of(now_ms)
    return today - timedelta(days=LOOK_BACK_DAYS - 1), today


def in_window(entries: Iterable[OrderEntry], first: date, *, numbered: bool = True) -> list[OrderEntry]:
    """Of the orders that carry a number, the ones that can count on a day from `first` on: opened since
    then, or wanted for a time since then. Voided ones apart. With `numbered` false the orders are checks
    somebody was seated on, which need no number of their own."""
    since = localtime.service_day(first)[0]
    return [
        entry
        for entry in entries
        if entry.status != "void"
        and (not numbered or len(entry.phone) >= SHORTEST)
        and entry.first_ms is not None
        and (entry.first_ms >= since or (entry.promised_ms is not None and entry.promised_ms >= since))
    ]


class _Guest:
    def __init__(self) -> None:
        self.visits: list[Visit] = []
        self.spent = ZERO
        self.paid = 0  # how many of the visits they paid
        self.dishes: dict[tuple[str | None, str], int] = {}
        # orders for a day still to come that spend their points: no visits yet, but the points are spent
        self.ahead: list[Visit] = []

    def add(self, visit: Visit) -> None:
        self.visits.append(visit)
        if visit.paid:
            self.spent += visit.net
            self.paid += 1
        for item, name, qty in visit.dishes:
            self.dishes[(item, name)] = self.dishes.get((item, name), 0) + qty


def _favourites(dishes: Mapping[tuple[str | None, str], int], defs: Definitions, most: int) -> list[dict[str, Any]]:
    """The dishes ordered most: by code while the menu has the dish, under today's name, else by the name
    it was sold under."""
    loc = defs.localizer
    counted: dict[tuple[str | None, str], int] = {}
    for (item, name), qty in dishes.items():
        known = defs.items.get(item) if item is not None else None
        key = (item, loc.text(known.names, "en") or name) if known is not None else (None, name)
        counted[key] = counted.get(key, 0) + qty
    ranked = sorted(counted.items(), key=lambda pair: (-pair[1], pair[0][1].lower(), pair[0][0] or ""))
    return [{"item": item, "name": name, "count": count} for (item, name), count in ranked[:most]]


def _ever(entries: Iterable[OrderEntry]) -> dict[str, tuple[int, int]]:
    """For each number, how many orders it ever placed (voided ones apart) and when the first was opened."""
    ever: dict[str, tuple[int, int]] = {}
    for entry in entries:
        if entry.status == "void" or entry.first_ms is None or len(entry.phone) < SHORTEST:
            continue
        count, first = ever.get(entry.phone, (0, entry.first_ms))
        ever[entry.phone] = (count + 1, min(first, entry.first_ms))
    return ever


def seen_on(
    entries: Iterable[OrderEntry], seated: Iterable[CheckGuest] = (), since: date | None = None
) -> dict[str, Seen]:
    """For each number, the first checks it was ever on, each as its day of service and its order: what
    says whether a check is the number's first (`pos.orders.points.first_visit_of`). `entries` are orders
    that carry a number, however old (the index: `with_phone`, or `index(phone=)` for one number); `seated`
    who sat down on a check, at least the first time each number did (`pos.check_guests`, `firsts`).

    With `since`, a day, every check the number was on from that day on stands beside its first ones: what
    says how long a number was away before a visit (`pos.orders.points.back_visits_of`; the day is
    `back_reach`). `seated` are then at least who sat down since that day as well.

    A number was on a check where it is typed on a closed order, which counts on the day the sales count
    it on (the day it was opened, or the day it is for when that is later), or where it sat down on one,
    on the day it sat down. An order still open says nothing yet, and one voided nothing at all; who sat
    down did, whatever became of the check. Two closed orders are enough, the earliest: a check is
    weighed against the others, so one of the two is another. Of who sat down the first is enough."""
    floor = localtime.service_day(since)[0] if since is not None else None
    typed: dict[str, list[tuple[int, str]]] = {}
    late: dict[str, list[tuple[int, str]]] = {}  # every check since `since`, typed or sat down on
    for entry in entries:
        if entry.status != "closed" or entry.first_ms is None or len(entry.phone) < SHORTEST:
            continue
        at = max(entry.first_ms, entry.promised_ms or 0)
        if floor is not None and at >= floor:
            late.setdefault(entry.phone, []).append((at, entry.order_id))
        kept = typed.setdefault(entry.phone, [])
        if len(kept) < 2 or (at, entry.order_id) < kept[-1]:
            kept.append((at, entry.order_id))
            kept.sort()
            del kept[2:]
    sat: dict[str, tuple[int, str]] = {}
    for guest in seated:
        if floor is not None and guest.at_ms >= floor:
            late.setdefault(guest.phone, []).append((guest.at_ms, guest.order_id))
        was = sat.get(guest.phone)
        if was is None or (guest.at_ms, guest.order_id) < was:
            sat[guest.phone] = (guest.at_ms, guest.order_id)
    seen: dict[str, Seen] = {}
    for phone in typed.keys() | sat.keys():
        found = [*typed.get(phone, ()), *([sat[phone]] if phone in sat else ()), *late.get(phone, ())]
        seen[phone] = tuple((localtime.service_day_of(at), order_id) for at, order_id in dict.fromkeys(found))
    return seen


def _called(visits: Sequence[Visit]) -> str:
    """What a guest is called: the name on their latest visit that has one. A bar tab's name is what the
    bar calls the tab ("Blue jacket"), so it names a guest only where no other visit of theirs has one."""
    return next((visit.name for visit in visits if visit.name and visit.kind != TAB), "") or next(
        (visit.name for visit in visits if visit.name), ""
    )


def _row(
    phone: str,
    guest: _Guest,
    ever: tuple[int, int] | None,
    note: str,
    tags: Sequence[str],
    *,
    defs: Definitions,
    today: date,
    favourites: int,
    rules: Points | None = None,
    changes: Sequence[Any] = (),
    seen: Seen | None = None,
) -> dict[str, Any]:
    visits = sorted(guest.visits, key=lambda visit: (visit.day, visit.opened_ms, visit.order_id), reverse=True)
    last = visits[0].day
    counted = tally([*visits, *guest.ahead], rules, today, changes, seen) if rules is not None else None
    waits = back_waiting(rules, today, seen) if rules is not None else None
    lately = sum(1 for visit in visits if (today - visit.day).days < REGULAR_DAYS)
    lapsed = len(visits) >= REGULAR_VISITS and (today - last).days >= LAPSED_DAYS
    since_ms = min(ever[1] if ever is not None else visits[-1].opened_ms, visits[-1].opened_ms)
    return {
        "phone": phone,
        "name": _called(visits),
        "note": note,
        "tags": list(tags),
        "visits": len(visits),
        "spent": str(guest.spent),
        "per_visit": for_each(guest.spent, guest.paid),
        "paid": guest.paid,
        "last": last.isoformat(),
        "first": visits[-1].day.isoformat(),
        "since_ms": since_ms,
        # every order the number ever placed, and every check they were seated on besides
        "orders_ever": max((ever[0] if ever is not None else 0) + sum(1 for v in visits if v.seated), len(visits)),
        "lately": lately,
        "regular": lately >= REGULAR_VISITS and not lapsed,
        "lapsed": lapsed,
        "new": (today - localtime.service_day_of(since_ms)).days < NEW_DAYS,
        "favourites": _favourites(guest.dishes, defs, favourites),
        "points": counted.points if counted is not None else 0,
        # of the points they earned in the year, how many they spent on checks since
        "points_spent": counted.spent if counted is not None else 0,
        **_waiting(waits),
    }


def _waiting(waits: tuple[int, int] | None) -> dict[str, Any]:
    """What a row says of the bonus for coming back that waits for its number today (`back_waiting`): how
    many points, 0 where none waits, and how many days the number has been on no check, None likewise."""
    return {"back_waits": waits[0] if waits is not None else 0, "back_away": waits[1] if waits is not None else None}


def _tagged_row(
    phone: str,
    name: str,
    ever: tuple[int, int] | None,
    note: str,
    tags: Sequence[str],
    points: int = 0,
    waits: tuple[int, int] | None = None,
) -> dict[str, Any]:
    """The row of a number that carries a tag and has no visit in the year: a guest's row with no visit.
    `since_ms` and `orders_ever` are of the orders it placed before the year, if it placed any. `points`
    are the ones a manager gave it by hand: no check of the year earned it any. `waits` is the bonus for
    coming back that waits for it, where it was on a check before the year (`back_waiting`)."""
    return {
        "phone": phone,
        "name": name,
        "note": note,
        "tags": list(tags),
        "visits": 0,
        "spent": str(ZERO),
        "per_visit": None,
        "paid": 0,
        "last": None,
        "first": None,
        "since_ms": ever[1] if ever is not None else None,
        "orders_ever": ever[0] if ever is not None else 0,
        "lately": 0,
        "regular": False,
        "lapsed": False,
        "new": False,
        "favourites": [],
        "points": points,
        "points_spent": 0,
        **_waiting(waits),
    }


def _first_before(listed: Before) -> date | None:
    """The day of the first order they placed before this POS, where the list says it: its first day, or
    the latest day it has them on where it counts one order, which is then the first too."""
    return listed.first_day or (listed.last_day if listed.orders == 1 else None)


def with_before(row: dict[str, Any], listed: Before | None, today: date) -> dict[str, Any]:
    """A guest's row with what the list of the customers from before this POS says of the number
    (`pos.customers_before`); the row as it is for a number the list does not have.

    - `name`: the list's, where the row has none (no visit of theirs carries a name, nobody tagged them by
      one).
    - `orders_ever` counts the orders from before as well, and `orders_before` says how many of them
      those are; `last_before` is the day of the latest of them, where the list says it.
    - `since_ms` goes back to their first order before this POS (noon of that day). Where the list counts
      orders and does not say when the first was, nobody knows since when they are a guest:
      `since_known` is false, no screen is to say "since", and `since_ms` is the earliest moment that is
      known of them (the latest day the list has them on, or their first order here).
    - `new`, on a row with a visit, is of the first order they ever placed, before this POS or here: a
      customer of the old list is new only where that order is in the last `NEW_DAYS` days, and never
      where nobody knows when it was."""
    if listed is None:
        return row
    orders = max(listed.orders, 0)
    first = _first_before(listed)
    known = orders == 0 or first is not None
    oldest = first or (listed.last_day if orders else None)
    moments = [ms for ms in (row["since_ms"], localtime.noon_ms(oldest) if oldest else None) if ms is not None]
    since = min(moments) if moments else None
    folded = {
        **row,
        "name": row["name"] or listed.name,
        "since_ms": since,
        "since_known": known,
        "orders_ever": row["orders_ever"] + orders,
        "orders_before": orders,
        "last_before": listed.last_day.isoformat() if listed.last_day else None,
    }
    if row["visits"]:
        folded["new"] = known and since is not None and (today - localtime.service_day_of(since)).days < NEW_DAYS
    return folded


def typed_too(row: dict[str, Any], typed: Mapping[str, Typed] | None, visits: Iterable[Visit] = ()) -> dict[str, Any]:
    """A guest's row with what a manager typed about the number in the guest list (`pos.guest_details`); the
    row as it is for a number nobody typed anything about. `visits` are the guest's visits of the list.

    - `name`: the name typed, where one stands. Where the name's box was emptied, the name on their latest
      visit opened since that moment and no other: what was known until then is not said any more
      (`pos.guest_details.stands`).
    - `typed` is true where something typed stands (`says`): a name, an e-mail address or an address. Such
      a number is a guest of the list whether it ever ordered or not. A row that does not say it has
      nothing typed."""
    if not typed:
        return row
    name = typed.get(NAME)
    if name is not None:
        since = sorted(
            (visit for visit in visits if visit.opened_ms > name.at_ms),
            key=lambda visit: (visit.day, visit.opened_ms, visit.order_id),
            reverse=True,
        )
        row = {**row, "name": name.said or _called(since)}
    return {**row, "typed": True} if says(typed) else row


_SAYS_NOTHING = {
    **{key: value for key, value in _tagged_row("", "", None, "", ()).items() if key != "phone"},
    "since_known": True,
    "orders_before": 0,
    "last_before": None,
}
"""What each word of a row is when it says nothing: a guest's row with no visit, no name, no note, no tag."""


def _lean(row: Mapping[str, Any]) -> dict[str, Any]:
    """A row with every word left out that says nothing (`_SAYS_NOTHING`): a list of the customers from
    before is thousands of rows that say a name, a number and three figures. A screen reads a word that
    is not there as that nothing."""
    return {key: value for key, value in row.items() if key == "phone" or _SAYS_NOTHING.get(key, _lean) != value}


def _only_before(listed: Before, noon: Callable[[date], int]) -> dict[str, Any]:
    """The lean row of a customer from before this POS of whom the hub knows nothing but what the list says:
    no order here, however old, no note, no points, on no check. It is what `_lean` makes of `with_before`
    of an empty row (a test holds the two together), without the whole row made first: nearly every row of
    the thousands is one of these. `noon` is `localtime.noon_ms`, remembered by the day."""
    orders = max(listed.orders, 0)
    first = _first_before(listed)
    oldest = first or (listed.last_day if orders else None)
    row: dict[str, Any] = {"phone": listed.phone}
    if listed.name:
        row["name"] = listed.name
    if oldest is not None:
        row["since_ms"] = noon(oldest)
    if orders:
        row["orders_ever"] = row["orders_before"] = orders
        if first is None:
            row["since_known"] = False
    if listed.last_day is not None:
        row["last_before"] = listed.last_day.isoformat()
    return row


def _by_hand(changes: Iterable[Any], first: date, today: date) -> list[Any]:
    """Of the changes a manager made to a guest's points by hand (`pos.point_changes`), the ones of the days
    the list reads, the first first."""
    return sorted((change for change in changes if first <= change.day <= today), key=lambda change: change.at_ms)


def _gather(
    visits: Iterable[Visit], first: date, today: date, waiting: dict[str, Decimal] | None = None
) -> dict[str, _Guest]:
    """The visits of those days by guest. `waiting` is filled with the checks among them that wait for
    who paid, each once, with what it comes to."""
    guests: dict[str, _Guest] = {}
    ahead: list[Visit] = []
    for visit in visits:
        if first <= visit.day <= today:
            guests.setdefault(visit.phone, _Guest()).add(visit)
            if visit.waits and waiting is not None:
                waiting[visit.order_id] = visit.net
        elif visit.day > today and spent_on(visit):
            ahead.append(visit)
    for visit in ahead:  # points spent on an order for a day still to come are spent now
        if visit.phone in guests:
            guests[visit.phone].ahead.append(visit)
    return guests


def _about(first: date, today: date, now_ms: int, rules: Points | None = None) -> dict[str, Any]:
    return {
        # the rules of the points in force today; None from a list read without them
        "points": rules.about(today) if rules is not None else None,
        "first": first.isoformat(),
        "last": today.isoformat(),
        "days": LOOK_BACK_DAYS,
        "regular_visits": REGULAR_VISITS,
        "regular_days": REGULAR_DAYS,
        "lapsed_days": LAPSED_DAYS,
        "new_days": NEW_DAYS,
        "now_ms": now_ms,
        # what a screen that writes a guest's note and tags holds them to
        "note_max": NOTE_MAX,
        "tag_max": TAG_MAX,
        "tags_most": TAGS_MOST,
        # and a guest's name, e-mail address and address, typed by hand (`pos.guest_details`)
        "name_max": NAME_MAX,
        "email_max": EMAIL_MAX,
        "address_max": ADDRESS_MAX,
    }


def guests_report(
    visits: Iterable[Visit],
    entries: Sequence[OrderEntry],
    notes: Mapping[str, str],
    *,
    defs: Definitions,
    now_ms: int,
    tags: Mapping[str, Sequence[str]] | None = None,
    names: Mapping[str, str] | None = None,
    points: Points | None = None,
    changes: Iterable[Any] = (),
    seen: Mapping[str, Seen] | None = None,
    before: Mapping[str, Before] | None = None,
    typed: Mapping[str, Mapping[str, Typed]] | None = None,
) -> dict[str, Any]:
    """The guest list as it stands at `now_ms`: every number with a visit in the days of `window`, the one
    that spent most first. `visits` are at least the visits of those days, `entries` every order that
    carries a number (for since when and how many orders ever), `notes` the note kept about each number and
    `tags` the tags on each. `tags` in the answer is every tag there is to offer, with how many of the
    guests listed carry it. `tagged` is every number that carries a tag and has no visit in those days,
    under the name it was tagged by (`names`), by that name and the nameless by their number after them.
    `waiting` is how many checks of those days have several guests and nobody who pays yet, and what they
    come to: money that counts for no guest until somebody says who paid. With `points` (the rules, read
    off the setting), each guest's row says the points they have, `totals` what all of them have, and the
    list the rules in force today. `changes` are the points a manager gave or took by hand
    (`pos.point_changes`): they count in each guest's points, a tagged guest's with no visit too, and
    `points_by_hand` says how many changes the days of the list saw and what they gave and took. `seen`
    are the first checks each number was ever on (`seen_on`): told them, a guest's points hold the bonus
    of their first visit where the owner set one; not told, nobody is taken for new. Where they hold every
    check of two years besides (`seen_on` with `since`), each row says the bonus for coming back that waits
    for its number today (`back_waits`, and `back_away`, the days away), a tagged guest's with no visit
    too, and `totals` how many guests one waits for (`back_waiting`).

    `before` is the list of the customers from before this POS (`pos.customers_before`), by number: each
    row of a number it has says what it knows (`with_before`), and `before` in the answer is every number
    of it with no visit in those days and no tag, the one that ordered last before this POS first: a
    guest's row with no visit, lean (`_lean`), in no total but the points and the bonuses that wait.

    `typed` is what a manager typed about each number in the guest list (`pos.guest_details`): each row of
    a number it has says it (`typed_too`), and a number of it that something typed stands for, with no
    visit in those days, no tag and no place on the list from before, is among the `tagged`: typed in by
    hand, and a guest's row with no visit like theirs."""
    first, today = window(now_ms)
    ever = _ever(entries)
    old = before or {}
    hand = typed or {}
    carried = tags or {}
    called = names or {}
    waiting: dict[str, Decimal] = {}
    by_hand: dict[str, list[Any]] = {}
    for change in _by_hand(changes, first, today):
        by_hand.setdefault(change.phone, []).append(change)
    rows = [
        typed_too(
            with_before(
                _row(
                    phone,
                    guest,
                    ever.get(phone),
                    notes.get(phone, ""),
                    carried.get(phone, ()),
                    defs=defs,
                    today=today,
                    favourites=FAVOURITES,
                    rules=points,
                    changes=by_hand.get(phone, ()),
                    # a number that is on no check anybody saw is new: nothing of an earlier day stands against it
                    seen=seen.get(phone, ()) if seen is not None else None,
                ),
                old.get(phone),
                today,
            ),
            hand.get(phone),
            guest.visits,
        )
        for phone, guest in _gather(visits, first, today, waiting).items()
    ]
    rows.sort(key=lambda row: (-Decimal(row["spent"]), -row["visits"], row["name"].lower(), row["phone"]))
    spent = sum((Decimal(row["spent"]) for row in rows), ZERO)
    count = sum(row["visits"] for row in rows)
    paid = sum(row["paid"] for row in rows)
    listed = {row["phone"] for row in rows}
    # the numbers with no visit in those days that carry a tag, and the ones somebody typed in by hand that
    # carry none and are not on the list from before
    apart = {phone: words for phone, words in carried.items() if words and phone not in listed}
    for phone, kept in hand.items():
        if says(kept) and phone not in listed and phone not in apart and phone not in old:
            apart[phone] = ()
    others = [
        typed_too(
            with_before(
                _tagged_row(
                    phone,
                    called.get(phone, ""),
                    ever.get(phone),
                    notes.get(phone, ""),
                    words,
                    tally((), points, today, by_hand.get(phone, ())).points if points is not None else 0,
                    # they were here before the year, if ever: away long enough, the bonus waits for them too
                    back_waiting(points, today, seen.get(phone, ()))
                    if points is not None and seen is not None
                    else None,
                ),
                old.get(phone),
                today,
            ),
            hand.get(phone),
        )
        for phone, words in apart.items()
    ]
    others.sort(key=lambda row: (not row["name"], row["name"].casefold(), row["phone"]))
    # The customers from before this POS who have no visit in those days and carry no tag. Thousands, and of
    # nearly all of them the hub knows what the list says and nothing else (`_only_before`): the others have
    # an order here from before the year, a note, points given by hand, or were on a check.
    noons: dict[date, int] = {}

    def noon(day: date) -> int:
        if day not in noons:
            noons[day] = localtime.noon_ms(day)
        return noons[day]

    def more_than_the_list(phone: str) -> bool:
        return (
            phone in ever or phone in notes or phone in by_hand or phone in hand or (seen is not None and phone in seen)
        )

    known = [
        _lean(
            typed_too(
                with_before(
                    _tagged_row(
                        phone,
                        "",
                        ever.get(phone),
                        notes.get(phone, ""),
                        (),
                        tally((), points, today, by_hand[phone]).points
                        if points is not None and phone in by_hand
                        else 0,
                        back_waiting(points, today, seen[phone])
                        if points is not None and seen is not None and phone in seen
                        else None,
                    ),
                    one,
                    today,
                ),
                hand.get(phone),
            )
        )
        if more_than_the_list(phone)
        else _only_before(one, noon)
        for phone, one in old.items()
        if phone not in listed and not carried.get(phone)
    ]
    known.sort(key=lambda row: (row.get("name", "").casefold(), row["phone"]))
    known.sort(key=lambda row: row.get("last_before") or "", reverse=True)  # (the sort keeps equals as they were)
    return {
        **_about(first, today, now_ms, points),
        "guests": rows,
        "tagged": others,
        "before": known,
        "tags": offered(carried, listed),
        "totals": {
            "guests": len(rows),
            "visits": count,
            "spent": str(spent.quantize(CENT)),
            "per_visit": for_each(spent, paid),
            "paid": paid,
            "regulars": sum(1 for row in rows if row["regular"]),
            "lapsed": sum(1 for row in rows if row["lapsed"]),
            "new": sum(1 for row in rows if row["new"]),
            # a guest with no visit (tagged, or from before this POS) has no points but the ones given by hand
            "points": sum(row.get("points", 0) for row in (*rows, *others, *known)),
            "points_spent": sum(row["points_spent"] for row in rows),
            # how many of them a bonus for coming back waits for today, the ones with no visit among them
            "back_waiting": sum(1 for row in (*rows, *others, *known) if row.get("back_waits")),
        },
        "waiting": {"checks": len(waiting), "net": str(sum(waiting.values(), ZERO).quantize(CENT))},
        # what managers gave and took by hand in those days, of every number (`GET /reports/guests/points`)
        "points_by_hand": {
            "changes": sum(len(made) for made in by_hand.values()),
            "given": sum(change.points for made in by_hand.values() for change in made if change.points > 0),
            "taken": -sum(change.points for made in by_hand.values() for change in made if change.points < 0),
        },
    }


def guest_report(
    phone: str,
    visits: Iterable[Visit],
    entries: Sequence[OrderEntry],
    note: Mapping[str, Any] | None,
    *,
    defs: Definitions,
    now_ms: int,
    tags: Mapping[str, Any] | None = None,
    name: str = "",
    points: Points | None = None,
    changes: Iterable[Any] = (),
    seen: Seen | None = None,
    before: Before | None = None,
    typed: Mapping[str, Typed] | None = None,
) -> dict[str, Any] | None:
    """One guest read closely: the row of the list with more favourite dishes, their latest visits (each
    with its dishes), who wrote the note about them and when, and who last put their tags on (`tags` is
    what is kept for the number: its `tags`, `by` and `at_ms`). A number with no visit in the days of
    `window` that carries a tag is read too: the row it has among the `tagged`, under the `name` it was
    tagged by, with no visit to show. None for a number with neither. `visits` and `entries` are this
    number's. With `points` (the rules), each visit says what it earned (`points`) or why nothing
    (`points_why`, a word of `pos.orders.points`) and how many points they spent on it (`points_spent`), and
    `points_next` which of their points stop counting first: how many, and the last day they count.
    `changes` are the points a manager gave this number or took from it by hand (`pos.point_changes`): they
    count in the guest's points, and `points_changes` lists the ones of those days, the newest first, each
    with how many (`points`, less than nothing taken), why, who made it and when, and for points given the
    last day they count (`until`) and whether that day is past (`gone`). `seen` are the first checks this
    number was ever on (`seen_on`): told them, the guest's points hold the bonus of their first visit, and
    the visit it went with says how many (`points_first`) while they still count. Where they hold every
    check of two years besides (`seen_on` with `since`), the points hold the bonus of each time the guest
    came back, and each of those visits says how many (`points_back`), while they count likewise; and
    the guest's row says the bonus that waits for them today, where they are away now (`back_waits`).
    `before` is what the list of the customers from before this POS has of the number
    (`pos.customers_before`): the row says it (`with_before`), and a number of that list is read with no
    visit and no tag too. `typed` is what a manager typed about the number in the guest list
    (`pos.guest_details`): the row says it (`typed_too`), and a number that something typed stands for is
    read with no visit, no tag and no place on that list as well."""
    first, today = window(now_ms)
    guest = _gather((visit for visit in visits if visit.phone == phone), first, today).get(phone)
    words = list((tags or {}).get("tags") or ())
    about = str((note or {}).get("note") or "")
    if guest is None and not words and before is None and not says(typed):
        return None
    made = _by_hand((change for change in changes if change.phone == phone), first, today)
    if guest is None:
        given = tally((), points, today, made).points if points is not None else 0
        waits = back_waiting(points, today, seen) if points is not None else None
        row = _tagged_row(phone, name, _ever(entries).get(phone), about, words, given, waits)
        latest: list[Visit] = []
    else:
        row = _row(
            phone,
            guest,
            _ever(entries).get(phone),
            about,
            words,
            defs=defs,
            today=today,
            favourites=MORE_FAVOURITES,
            rules=points,
            changes=made,
            seen=seen,
        )
        latest = sorted(guest.visits, key=lambda visit: (visit.day, visit.opened_ms, visit.order_id), reverse=True)
    row = typed_too(with_before(row, before, today), typed, guest.visits if guest is not None else ())
    earned = {visit.order_id: points.earned(visit, today) for visit in latest[:LATEST]} if points is not None else {}
    ahead = guest.ahead if guest is not None else []
    # the visit their bonus for a first visit went with, while its points still count
    welcome = first_visit_of(latest, points, today, seen) if points is not None else None
    if points is not None and welcome is not None and not points.counts(welcome[0].day, today):
        welcome = None
    # and the visits a bonus for coming back went with, each while its points still count
    backs = (
        {}
        if points is None
        else {
            visit.order_id: bonus
            for visit, bonus in back_visits_of(latest, points, today, seen)
            if points.counts(visit.day, today)
        }
    )
    return {
        **_about(first, today, now_ms, points),
        "guest": row,
        # of their points, the ones that stop counting first: how many, and the last day they count
        "points_next": tally([*latest, *ahead], points, today, made, seen).next() if points is not None else None,
        # what a manager gave or took by hand in those days, the newest first
        "points_changes": [
            {
                **change.as_json(),
                # points given count like a check's of that day; points taken have no day to run out on
                "until": points.good_until(change.day).isoformat()
                if points is not None and change.points > 0
                else None,
                "gone": points is not None and change.points > 0 and points.good_until(change.day) < today,
            }
            for change in reversed(made)
        ],
        "note_by": str((note or {}).get("by") or ""),
        "note_ms": (note or {}).get("at_ms") if (note or {}).get("note") else None,
        "tags_by": str((tags or {}).get("by") or ""),
        "tags_ms": (tags or {}).get("at_ms") if (tags or {}).get("tags") else None,
        "latest": [
            {
                "order_id": visit.order_id,
                "order_no": visit.order_no,
                "day": visit.day.isoformat(),
                "opened_ms": visit.opened_ms,
                "kind": visit.kind,
                # what the visit counts for in their `spent`: nothing when another guest of the check pays
                "net": str(visit.net if visit.paid else ZERO),
                "paid": visit.paid,
                # nobody paid it yet as far as the list knows: several guests, and no word who pays
                "waits": visit.waits,
                # how many guests the check has, and its table: more than one, and who paid can be said
                "guests": visit.guests,
                "table": visit.table,
                # what the visit earned them, and why nothing where it earned nothing (`pos.orders.points`)
                "points": earned.get(visit.order_id, (0, ""))[0],
                "points_why": earned.get(visit.order_id, (0, ""))[1],
                # what it earned them beside that for being their first visit (`first_visit_of`)
                "points_first": welcome[1] if welcome is not None and welcome[0].order_id == visit.order_id else 0,
                # and for coming back after the days away the owner set (`back_visits_of`)
                "points_back": backs.get(visit.order_id, 0),
                # how many times the points a dollar it earned at, where it fell in a slow time ("2"); else none
                "points_times": _times_said(points, visit, earned.get(visit.order_id, (0, ""))[0]),
                # the points they spent on it, as its check stands (`pos.orders.spend`)
                "points_spent": spent_on(visit),
                "dishes": _favourites({(item, name): qty for item, name, qty in visit.dishes}, defs, len(visit.dishes)),
            }
            for visit in latest[:LATEST]
        ],
    }
