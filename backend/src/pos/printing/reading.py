"""An order read into what its kitchen tickets say.

A ticket is made from the order's log and from nothing else, and this is that reading. It knows of no
printer, no queue and no log of prints: every function here takes an order as it stands, or as it stood
and stands, and says something a paper needs.

- **What the kitchen has to hear of** between two readings of an order: the dishes sent and the dishes
  taken off (`kitchen_changes`), which of the sent ones are a change to a dish it has (`changes_of`), food on
  its way whose table changed or whose tab sat down (`table_changes`, `tab_changes`), and bags that changed
  for dishes already on paper (`bags_said`, `bags_moved`, `bag_changes`).
- **When** an order sent ahead of its time prints (`starts_ms`, `lead_delay`), and whether a batch was
  taken while the hub could not be reached (`taken_offline`).
- **The words a ticket carries besides its dishes**: what is paid and what is still to collect
  (`money_words`, `bag_money`), the allergies told (`allergy_lines`), the bags by name (`bags_on_paper`),
  the customer's note and the website an order came in by (`order_note`, `online_store`).
- **The ticket** itself (`ticket_for`), and which of an order's lines one ticket of a printer lists
  (`Takes`, `ticket_lines`): a station's ticket leaves off the choices the menu hides from that station.

`pos.printing.service.PrintService` asks all of this and does the rest: which printer a ticket goes to,
the queue, what waits for its time, the log of prints. The two stood in one file of 1,999 lines (the audit
of 2026-12-08, "Files that do several jobs"). The stations' screens are made from the same reading
(`pos.printing.screen`), and so are the kitchen's times (`pos.printing.took`), neither by way of the service.
"""

from __future__ import annotations

from collections.abc import Callable, Collection, Iterable, Mapping
from dataclasses import dataclass, replace
from datetime import datetime
from decimal import Decimal, InvalidOperation
from typing import Any

from .. import localtime
from ..menu.kitchen_names import ALONE, CHINESE, ENGLISH, ENGLISH_FIRST
from ..orders.bags import bag_names, bag_number, in_bags
from ..orders.coursed import is_coursed
from ..orders.seated import says_seat
from ..orders.voids import counts_as_sent
from ..sync.oplog import KITCHEN_FIELDS, Line, Op, OrderState, in_words, is_delivery, table_in_words, whole_number
from .ticket import Money, Ticket, TicketLine, Words, kind_in_words

LATE_AFTER_MS = 10 * 60 * 1000
"""An operation stamped this long before it arrives was queued through an outage, flagged or not."""
DEFAULT_LEAD_MINUTES = 15
"""How long before its promised time a future order's ticket prints when the order carries no quote."""
SOON_MS = 60_000
"""An order whose ticket is due within this is cooked now: nothing is held for under a minute."""


def is_to_go(state: OrderState) -> bool:
    """A counter, phone, online, delivery or catering order: anything that leaves in a bag."""
    return str(state.fields.get("order_type") or "dine_in") != "dine_in"


def kitchen_changes(before: OrderState | None, after: OrderState) -> tuple[list[Line], list[Line]]:
    """What the kitchen must hear about between two replays of an order: lines sent for the first time,
    and lines it already had that are now off the order (a void, or the old half of a change). A dish that
    changes checks (`pos.orders.moves`) is neither: the check it leaves voids nothing, and on the check it
    comes onto a dish the kitchen already has is not sent again."""
    sent, voided = [], []
    for line in after.ordered_lines():
        was = before.lines.get(line.line_id) if before is not None else None
        if line.active and line.fired_at is not None and (was is None or was.fired_at is None):
            if not line.arrived_sent:
                sent.append(line)
        elif not line.active and was is not None and was.active and was.fired_at is not None and not line.moved:
            voided.append(line)
    return sent, voided


def changes_of(state: OrderState, lines: Iterable[Line], *, had_ms: int = 0) -> frozenset[str]:
    """Which of these dishes are a change to one the kitchen has, by line id: what a ticket marks `CHG` and a
    kitchen screen CHANGED. A dish is one when it went in the place of a dish that had gone (a change takes the
    old dish off and puts the new one in its place, `pos.orders.voids.counts_as_sent`), and when its quantity
    or its note was changed after it went.

    A dish that only came late is none: the next round of a tab, one more of a dish on the table, an entree
    rung in after the entrees went. The cook has never had it, and it stands on a ticket of its own; a word
    that says "changed" would send them looking for what it was before. That it came late is said on the check
    (`Line.modified_after_fire`), to whoever stands at the table.

    `had_ms` is since when the kitchen has them, where that is later than they were sent: an order sent ahead
    of its time. It had nothing of the order until then, so only what changed since is a change to it. (Paper
    takes the mark off the dishes of such an order itself, as it prints them.)"""
    out = set()
    for line in lines:
        went = line.fired_at
        if went is None or not line.modified_after_fire:
            continue
        said = [line.stamps.get(name, went) for name in KITCHEN_FIELDS - {"course"}]
        if had_ms > went.wall_ms:
            changed = any(stamp.wall_ms >= had_ms for stamp in said)
        else:
            changed = any(stamp > went for stamp in said) or counts_as_sent(state, replace(line, fired_at=None))
        if changed:
            out.add(line.line_id)
    return frozenset(out)


MOVED_SLIP_MS = 45 * 60 * 1000
"""How long after a dish was sent a change of table is still worth a slip to its station: later than this the
food has reached the table it was sent for."""


def table_changes(before: OrderState, after: OrderState, now_ms: int) -> list[tuple[str, list[Line]]]:
    """The dishes the kitchen is still likely to be cooking that now go to another table than the one on their
    ticket, by the table they were sent for: the check moved to another table, or dishes came onto it from a
    check at another table. Only dishes sent in the last `MOVED_SLIP_MS`; nothing for a check that is not open
    or has no table."""
    table = table_in_words(after.fields)
    if after.status != "open" or not table:
        return []
    out: dict[str, list[Line]] = {}
    was = table_in_words(before.fields)
    for line in still_cooking(after, now_ms):
        if line.line_id in before.lines:
            sent_for = was  # on the check before: its ticket names the table the check stood at
        else:
            sent_for = table_in_words(line.moved_from or {}) if line.arrived_sent else ""
        if sent_for and sent_for != table:
            out.setdefault(sent_for, []).append(line)
    return list(out.items())


def tab_changes(before: OrderState, after: OrderState, now_ms: int) -> list[tuple[str, list[Line]]]:
    """The same for a bar tab that sat down: the drinks and dishes sent in the last `MOVED_SLIP_MS` whose
    tickets are headed with the name on a tab and that now go to a table, by that name. The tab was given a
    table, or its dishes went onto a table's check. Nothing for a check that is not open or has no table."""
    if after.status != "open" or not table_in_words(after.fields):
        return []
    out: dict[str, list[Line]] = {}
    for line in still_cooking(after, now_ms):
        if line.line_id in before.lines:
            name = before.tab_name if before.is_tab else None  # the check itself was the tab
        else:
            name = (line.moved_from or {}).get("tab") if line.arrived_sent else None
        if name is not None:
            out.setdefault(str(name), []).append(line)
    return list(out.items())


def still_cooking(state: OrderState, now_ms: int) -> list[Line]:
    """The dishes on the check sent so lately that a station is likely still making them."""
    return [
        line
        for line in state.ordered_lines()
        if line.active and line.fired_at is not None and now_ms - line.fired_at.wall_ms <= MOVED_SLIP_MS
    ]


def taken_offline(ops: Iterable[Op], now_ms: int, late_after_ms: int = LATE_AFTER_MS) -> datetime | None:
    """When the operator took a batch that reaches the backend late: a terminal with no backend flagged the
    operations `offline` (ADR 6), or their stamps are older than `late_after_ms` (an app that did not say
    so). None for a batch that arrived in good time. The kitchen ticket is headed "late" with that time."""
    late = [op for op in ops if op.data.get("offline") or now_ms - op.hlc.wall_ms > late_after_ms]
    if not late:
        return None
    return local_of(min(op.hlc.wall_ms for op in late))


def starts_ms(state: OrderState, *, default_lead_minutes: int = DEFAULT_LEAD_MINUTES) -> int | None:
    """When this order's ticket prints (wall-clock ms): its promised time less the minutes quoted for it.
    None for an order that names no time."""
    promised = state.fields.get("promised_at")
    if isinstance(promised, bool) or not isinstance(promised, int):
        return None
    quoted = state.fields.get("quoted_minutes")
    lead = quoted if isinstance(quoted, int) and not isinstance(quoted, bool) and quoted > 0 else default_lead_minutes
    return promised - lead * 60_000


def lead_delay(state: OrderState, now_ms: int, *, default_lead_minutes: int = DEFAULT_LEAD_MINUTES) -> float:
    """Seconds a ticket for this order waits before printing: a future order (architecture section 12,
    "Future orders") fires on its own ahead of its promised time by the minutes quoted for it, so the kitchen
    sees it when it is time to cook, not when it was taken. 0 for an order due now or soon."""
    start = starts_ms(state, default_lead_minutes=default_lead_minutes)
    if start is None or start - now_ms <= SOON_MS:
        return 0.0
    return (start - now_ms) / 1000


def _dollars(amount: Decimal) -> str:
    return f"${amount:,.2f}"


def money_words(check: Mapping[str, Any]) -> Money | None:
    """What the takeout counter's ticket says about the money, from the order's check (`total`, `paid`, `due`
    as the hub reckons them, tax and charges in): PAID, or NOT PAID with what is still to collect, white on
    black. Part paid says both sums. Paid more than the check now comes to (a dish voided after paying) says
    by how much. None when the check cannot be trusted to the cent (a line with no price)."""
    if check.get("unpriced"):
        return None
    try:
        total, paid, due = (Decimal(str(check[key])) for key in ("total", "paid", "due"))
    except (KeyError, InvalidOperation):
        return None
    if due > 0:
        so_far = f"{_dollars(paid)} paid of {_dollars(total)}" if paid > 0 else ""
        return Money(f"NOT PAID  {_dollars(due)}", owing=True, detail=so_far)
    if paid > total:
        return Money("PAID", detail=f"{_dollars(paid - total)} more than the check, now {_dollars(total)}")
    return Money("PAID" if paid > 0 else "NOTHING TO PAY")


def bag_money(money: Money | None, own: Mapping[int, Money] | None, bag: int | None) -> Money | None:
    """What one bag's own ticket says about the money (`bag_tickets`). `money` is the whole order's and `own`
    each bag's check when the order is paid a check a bag (None while it is paid as one).

    Paid as one, every bag's ticket says the order's money, and says that it is the whole order's while
    something is owed: three tickets that each say NOT PAID $45.20 must not be read as three sums. Paid a check
    a bag, a ticket says its own bag's check; the dishes in no bag are shared by the checks, so theirs says
    nothing. Nothing either where the order's ticket says nothing of the money."""
    if money is None:
        return None
    if own is None:
        if not money.owing:
            return money
        return replace(money, detail=": ".join(part for part in ("for the whole order", money.detail) if part))
    mine = own.get(bag) if bag is not None else None
    if mine is None:
        return None
    return replace(mine, detail=": ".join(part for part in ("for this bag's check", mine.detail) if part))


def allergies_told(state: OrderState) -> list[tuple[Any, ...]]:
    """The allergies on the order as the kitchen reads them: who typed one in is not its business."""
    return [(told["seat"], tuple(told["allergens"]), told["note"]) for told in state.allergy_list()]


def local_of(ms: Any) -> datetime | None:
    """A wall-clock stamp on the restaurant's own clock (`POS_TIMEZONE`), as its papers and its reports read
    one: never the clock of the machine the hub runs on, which is the restaurant's on a hub and UTC in the
    cloud. Only a whole number is a stamp (`true` is not one millisecond past 1970)."""
    if isinstance(ms, bool) or not isinstance(ms, int):
        return None
    return datetime.fromtimestamp(ms / 1000, localtime.zone())


def allergy_words(told: Mapping[str, Any], names: Mapping[str, str]) -> str:
    """One allergy in words: its allergens by name, then whatever else was said ("Peanuts, Sesame - no MSG").
    Plain letters, so a printer writes it as text."""
    listed = ", ".join(names.get(code) or code for code in told.get("allergens") or ())
    return " - ".join(part for part in (listed, str(told.get("note") or "")) if part)


def allergy_lines(state: OrderState, names: Mapping[str, str]) -> tuple[str, ...]:
    """The allergies told on the order, one a line, the whole table's first ("Table: Peanuts", "Seat 2:
    Sesame"; "Tab:" on a bar tab, "Order:" on any other order with no table). A to-go order has bags where a
    table has seats (`pos.orders.bags`): "Bag 2: Sesame"."""
    whole = "Table" if table_in_words(state.fields) else "Tab" if state.is_tab else "Order"
    part = "Bag" if is_to_go(state) else "Seat"
    return tuple(
        f"{f'{part} {told["seat"]}' if told.get('seat') else whole}: {allergy_words(told, names)}"
        for told in state.allergy_list()
    )


def bags_on_paper(state: OrderState, lines: Iterable[Line] = ()) -> tuple[tuple[int, str], ...] | None:
    """What a paper of this order says of its bags (`Ticket.bags`): the names of the bags that were given
    one, by number, when it is a to-go order with a dish in a bag (one of `lines`, the dishes on the paper,
    counts too: a void of the only dish that was in one). None for any other order: a seat is a seat there."""
    if not is_to_go(state):
        return None
    if not in_bags(state) and not any(bag_number(line) is not None for line in lines):
        return None
    return tuple(sorted(bag_names(state.fields).items()))


def bags_said(state: OrderState, waiting: frozenset[str] = frozenset()) -> dict[str, tuple[int | None, str]]:
    """What the takeout station's paper says of an order's bags: for each dish the kitchen has, the bag it
    goes in and what that bag is called. Not the dishes of `waiting`, sent ahead of their time, whose ticket
    has not printed. Nothing for a table's order: a seat is a seat there."""
    if not is_to_go(state):
        return {}
    names = bag_names(state.fields)
    return {
        line.line_id: (bag, names.get(bag, "") if bag is not None else "")
        for line in state.lines.values()
        if line.active and line.fired_at is not None and line.line_id not in waiting
        for bag in [bag_number(line)]
    }


def bags_moved(was: Mapping[str, tuple[int | None, str]], now: Mapping[str, tuple[int | None, str]]) -> frozenset[str]:
    """The dishes that were on paper and go in another bag now, or in one called something else, by line id.
    A dish sent since is no change (its own ticket says its bag), and neither is one taken off (its void
    does)."""
    return frozenset(line_id for line_id, said in now.items() if line_id in was and was[line_id] != said)


def bags_differ(was: Mapping[str, tuple[int | None, str]], now: Mapping[str, tuple[int | None, str]]) -> bool:
    """Whether a dish that was on paper goes in another bag now, or in one called something else."""
    return bool(bags_moved(was, now))


def bag_changes(before: OrderState, after: OrderState, waiting: frozenset[str] = frozenset()) -> bool:
    """Whether the bags of a to-go order changed for dishes whose ticket is already printed: one of them went
    to another bag, into one or out of one, or a bag that holds some of them was named, renamed or lost its
    name. A dish sent just now is no change: its own ticket says its bag. Neither is one of `waiting`, the
    dishes sent ahead of their time whose ticket has not printed."""
    if after.status == "void":
        return False
    return bags_differ(bags_said(before, waiting), bags_said(after, waiting))


def order_note(state: OrderState) -> str:
    """What the customer wrote for the whole order, on one line (an online order's instructions)."""
    note = state.fields.get("note")
    return " ".join(note.split()) if isinstance(note, str) else ""


def online_store(state: OrderState) -> tuple[str, bool]:
    """For an order the hub took from one of the restaurant's websites (`pos.online.place`): what the
    restaurant calls that one, where it gave it a name, and whether it is the account it only tests with.
    Nothing and no for any other order: only the hub writes `online`."""
    about = state.fields.get("online")
    if not isinstance(about, Mapping):
        return "", False
    store = about.get("store")
    return (" ".join(store.split()) if isinstance(store, str) else ""), about.get("test") is True


def ticket_for(
    state: OrderState,
    sent: list[Line],
    voided: list[Line] | None = None,
    *,
    station: str,
    ticket_no: int,
    routes: Callable[[str | None], bool] | None = None,
    course: str | None = None,
    late: datetime | None = None,
    allergens: Mapping[str, str] | None = None,
    kind: str | None = None,
    was_at: str = "",
    was_tab: str | None = None,
) -> Ticket | None:
    """One station's ticket: voided lines first, printed in reverse, then the lines being sent.
    `routes(station)` says whether a kitchen line cooked at that station belongs on this ticket; without it,
    every line does. `late` is when the operator took it, for a batch that reached the backend late.
    `allergens` names the menu's allergens by code, for the allergies told on the order: they head every
    station's ticket, and a seat's own stands under each of its dishes. `kind` says what the ticket is when it
    is not for dishes sent or voided (`allergy`: an allergy told after `sent` had gone to the kitchen;
    `moved`: `sent` went to the kitchen for table `was_at`, or for the bar tab called `was_tab`, and now goes
    to this order's table; `bag`: what goes in the bag changed after the order was sent, a slip with no
    dishes on it; `bags`: the bags of `sent`, dishes the kitchen has, changed, a slip that lists them by
    bag)."""
    names = allergens or {}
    by_seat = {told["seat"]: allergy_words(told, names) for told in state.allergy_list() if told.get("seat")}
    # (a bar tab has no seats, pos.orders.seated: no dish of its ticket says one, whatever it still carries)
    seats = says_seat(state.fields)
    lines = [
        *ticket_lines(voided or [], routes, void=True, allergies=by_seat, seats=seats),
        *ticket_lines(sent, routes, void=False, allergies=by_seat, seats=seats, changed=changes_of(state, sent)),
    ]
    if not lines and kind != "bag":
        return None
    voids = sum(line.void for line in lines)
    kind = kind or ("new" if not voids else "void" if voids == len(lines) else "modify")
    fields = state.fields
    if not is_coursed(fields):
        # a to-go order and a bar tab are not coursed (pos.orders.coursed): no ticket of theirs says a course,
        # whatever a dish rung in before that still carries
        course = None
    elif course is None:
        courses = {line.course for line in sent}
        course = courses.pop() if len(courses) == 1 else None
    return Ticket(
        station=station,
        kind=kind,
        order_id=state.order_id,
        ticket_no=ticket_no,
        table=table_in_words(fields),
        lines=tuple(lines),
        server=in_words(fields, "server"),
        # an order that is brought to the customer says so on every station's ticket: it is packed to travel
        order_type="delivery" if is_delivery(fields) else kind_in_words(fields),
        guests=whole_number(fields, "guests"),
        course=course,
        late=late,
        order_no=whole_number(fields, "order_no"),
        customer=in_words(fields, "customer_name"),
        channel=in_words(fields, "channel"),
        promised=local_of(fields.get("promised_at")),
        allergies=allergy_lines(state, names),
        was_at=was_at,
        tab=state.is_tab,
        was_tab=was_tab,
        note=order_note(state),
        store=online_store(state)[0],
        test=online_store(state)[1],
        bags=bags_on_paper(state, [*(voided or ()), *sent]),
        address=" ".join(in_words(fields, "address").split()) if is_delivery(fields) else "",
        phone=" ".join(in_words(fields, "phone").split()),
        delivery_note=" ".join(in_words(fields, "event_note").split()) if is_delivery(fields) else "",
    )


@dataclass(frozen=True)
class Takes:
    """What one ticket of a printer prints: called with the station a kitchen line is cooked at, it says
    whether the line belongs on it. `own` is the stations it is for (all the printer serves, or the ones of
    this ticket when the printer prints a ticket a station), `first` whether it also stands in for every
    station with no printer (`served` is the stations that have one), and `whole` the takeout station when it
    takes this order whole for the bag. `skip` is the stations the screen that sent this prints no ticket at:
    a line cooked there is on no printer's ticket of its own (the bag's still lists it). `named` is the
    stations the ticket is headed with, when the printer prints more than one for a send; empty for a printer
    that prints one, headed with every station it serves."""

    own: frozenset[str] = frozenset()
    first: bool = False
    served: frozenset[str] = frozenset()
    whole: str | None = None
    skip: frozenset[str] = frozenset()
    named: tuple[str, ...] = ()

    def cooks(self, station: str | None) -> bool:
        if station in self.skip:
            return False
        return station in self.own or (self.first and station not in self.served)

    def __call__(self, station: str | None) -> bool:
        return self.whole is not None or self.cooks(station)

    def readers(self, station: str | None) -> frozenset[str | None]:
        """The stations a line cooked at `station` is printed for here: its own, when this printer prints
        that station's tickets, and the takeout station when the order prints whole for the bag. A choice
        hidden from all of them is left off; one any of them reads prints."""
        cook = {station} if self.cooks(station) else set()
        return frozenset(cook | ({self.whole} if self.whole is not None else set()))


def _read_here(k: Mapping[str, Any], routes: Callable[[str | None], bool] | None) -> set[int]:
    """Which of a kitchen line's choices this ticket lists, by their place in `labels`: all of them, less the
    ones every station the ticket is printed for leaves off (`Group.hidden_at`, kept on the line as `hidden`)."""
    count = len(k.get("labels") or ())
    hidden = k.get("hidden") or ()
    if not hidden:
        return set(range(count))
    station = k.get("station")
    readers = routes.readers(station) if isinstance(routes, Takes) else frozenset({station})
    return {i for i in range(count) if i >= len(hidden) or not readers <= set(hidden[i])}


def _alone(k: Mapping[str, Any], way: str, labels: tuple[Any, ...], read: set[int]) -> Words | None:
    """What a kitchen line says another way than whole, in one language alone or with the English first
    (`pos.menu.kitchen_names.WAYS`: kept on the line under `alone`, the words that differ from its own),
    with the choices this ticket lists (`read`). None where the line keeps nothing for that way: a dish
    with no Chinese name, a line rung before a ticket had two names, an online dish read as the website
    wrote it."""
    kept = k.get(ALONE)
    told = kept.get(way) if isinstance(kept, Mapping) else None
    if not isinstance(told, Mapping):
        return None
    theirs = told.get("labels")
    if not isinstance(theirs, list | tuple) or len(theirs) != len(labels):
        theirs = labels  # (its choices are the same words in either language)
    return Words(
        label=str(told.get("label") or k.get("label") or ""),
        modifiers=tuple(str(text) for i, text in enumerate(theirs) if i in read),
        header=str(told.get("header") or k.get("header") or "") or None,
    )


def ticket_lines(
    lines: list[Line],
    routes: Callable[[str | None], bool] | None,
    *,
    void: bool,
    allergies: Mapping[int, str] | None = None,
    seats: bool = True,
    changed: Collection[str] = (),
) -> list[TicketLine]:
    """`allergies` is what was told for each seat, in words: it prints under that seat's dishes. `seats` off
    (a bar tab, `says_seat`), no line says the seat its dish carries; an allergy told for it stands all the
    same. `changed` is the dishes that are a change to one the kitchen has (`changes_of`), which say so."""
    out = []
    for line in lines:
        kitchen = (line.priced or {}).get("kitchen")
        if not kitchen:  # a line typed on the phase 0 demo screen
            kitchen = [{"qty": 1, "label": line.item, "labels": []}]
        # A dish sent to a second station (a "take out" choice, a to-go order) is the same words again
        # there; a printer that takes both stations says it once, with every choice either of them reads.
        # The cooks do not read every choice (the rice, the soup): a station's ticket leaves off what the
        # menu hides from it.
        said: dict[tuple[Any, ...], tuple[Mapping[str, Any], set[int], list[str]]] = {}
        for k in kitchen:
            station = k.get("station")
            if routes is not None and not routes(station):
                continue
            labels, depths = tuple(k.get("labels", ())), tuple(int(d) for d in k.get("depths") or ())
            words = (k.get("qty", 1), k.get("label"), labels, depths, k.get("header"), k.get("note"))
            read = _read_here(k, routes)
            if words in said:
                said[words][1].update(read)
            else:
                said[words] = (k, read, [])
            if isinstance(station, str) and station not in said[words][2]:
                said[words][2].append(station)
        for (_, _, labels, depths, _, _), (k, read, cooked) in said.items():
            out.append(
                TicketLine(
                    qty=line.qty * int(k.get("qty", 1)),
                    label=str(k.get("label") or line.item),
                    modifiers=tuple(text for i, text in enumerate(labels) if i in read),
                    english=_alone(k, ENGLISH, labels, read),
                    chinese=_alone(k, CHINESE, labels, read),
                    english_first=_alone(k, ENGLISH_FIRST, labels, read),
                    depths=tuple(depth for i, depth in enumerate(depths) if i in read),
                    # the dish's own note (from its choice) and the order line's, in words whatever an old log holds
                    note=" · ".join(str(n) for n in (k.get("note"), line.note) if n),
                    seat=line.seat if seats else None,
                    void=void,
                    changed=not void and line.line_id in changed,
                    header=k.get("header") or None,
                    allergy=(allergies or {}).get(line.seat, "") if line.seat else "",
                    stations=tuple(cooked),
                )
            )
    return out
