"""Kitchen tickets and receipts as data, rendered to ESC/POS or StarPRNT by `render`.

The backend builds a `Ticket` from an order and its routing; the apps never see ESC/POS and never decide
what a ticket says. A modify ticket is a new ticket with `kind="modify"`, never a silent change.
"""

from __future__ import annotations

from collections.abc import Mapping
from dataclasses import dataclass, field, replace
from datetime import datetime
from enum import Enum
from typing import Any, Final, NamedTuple

from .. import localtime
from ..menu.kitchen_names import CHINESE, ENGLISH
from ..orders.bags import bag_title, by_bag
from .escpos import Builder
from .script import ScriptBuilder
from .star import StarBuilder

DIALECTS: dict[str, type[Builder]] = {"escpos": Builder, "star": StarBuilder}
AUTO = "auto"
"""A printer's language setting that is no language: print in the one the printer was found to speak."""

SCRIPT = "script"
"""No printer's language either: the paper written down step by step (`pos.printing.script`), which is what
the print log keeps of it. Every renderer takes it where it takes a printer's language."""


def builder(dialect: str, *, dots: int = 576, font: str | None = None) -> Builder:
    """What a renderer writes a paper with: the builder of a printer's language, or the one that writes the
    steps down (`SCRIPT`)."""
    if dialect == SCRIPT:
        return ScriptBuilder(dots=dots)
    return DIALECTS[dialect](dots=dots, font=font)


ONE, EACH = "one", "each"
"""How a printer that prints for several stations prints one send (its `tickets` setting): every dish on `one`
ticket, headed with all its stations, or a ticket for `each` station, headed with that station alone. With
`each`, the stations a manager grouped (the printer's `groups`: wok 1 with wok 2) still share a ticket."""


class Words(NamedTuple):
    """What a ticket says of a dish another way than `TicketLine` itself has it (in one language alone, or
    with the English first): the dish, its choices and the dish it is part of."""

    label: str
    modifiers: tuple[str, ...] = ()
    header: str | None = None


@dataclass(frozen=True)
class TicketLine:
    qty: int
    label: str  # what the ticket calls the dish, the Chinese first: "腰果蝦 SHMP CASHEW r (Qt)"
    modifiers: tuple[str, ...] = ()  # e.g. ("加辣", "糙米", "加虾")
    depths: tuple[int, ...] = ()  # how far in each of `modifiers` prints: 1 is a choice on the choice above it
    note: str = ""
    seat: int | None = None  # a table's dish: its seat; a to-go order's: the bag it leaves in (`Ticket.bags`)
    void: bool = False
    changed: bool = False  # a change to a dish the kitchen has (`pos.printing.reading.changes_of`)
    header: str | None = None  # the dish this one is part of, when it is a combo's or a lunch special's choice
    allergy: str = ""  # the allergy told for this dish's seat ("Peanuts - no MSG"), printed under the dish
    # where it is cooked, of the stations this ticket is for: for a screen (the pass); the paper does not print it
    stations: tuple[str, ...] = field(default=(), compare=False)
    # The dish in one language alone (`pos.menu.kitchen_names`), for a paper whose layout prints dishes in one
    # (`in_language`): "SHMP CASHEW r (Qt)", "腰果蝦 (Qt)". None where that is what `label`, `modifiers` and
    # `header` say already: a dish with no Chinese name, and every dish rung before a ticket had two names.
    english: Words | None = None
    chinese: Words | None = None
    # The dish with both names as `label` has them but the English first ("SHMP CASHEW r 腰果蝦 (Qt)"), for a
    # paper whose layout says so (`arranged`). None where that is what it says already.
    english_first: Words | None = None

    def _saying(self, words: Words | None) -> TicketLine:
        if words is None:
            return self
        return replace(self, label=words.label, modifiers=words.modifiers, header=words.header)

    def in_language(self, language: str | None) -> TicketLine:
        """This dish as a paper prints it when its layout says one language (`ENGLISH`, `CHINESE`), and
        as it is for None, which is both. A dish that has no words in that language alone is printed as it
        is, so a Chinese ticket still names a dish nobody gave a Chinese name."""
        return self._saying(self.english if language == ENGLISH else self.chinese if language == CHINESE else None)

    def arranged(
        self, language: str | None, *, english_first: bool = False, stacked: bool = False
    ) -> tuple[TicketLine, Words | None]:
        """This dish as a paper prints it by its layout's Dishes field, and what the paper prints under each
        of its words (None: nothing under any). One `language` is that name alone (`in_language`). Both
        (None) is the two names side by side, the Chinese first unless `english_first`; or `stacked`, one
        name above the other: the first language's words as they print alone, and under each the other
        language's, left empty where the two do not differ (a choice typed once, a dish with one name).
        A dish rung before a ticket knew these ways prints as it is."""
        if language is not None:
            return self.in_language(language), None
        if not stacked:
            return (self._saying(self.english_first) if english_first else self), None
        en, zh = self.english, self.chinese
        if en is None or zh is None or not len(en.modifiers) == len(zh.modifiers) == len(self.modifiers):
            return self, None  # (one name, or none: the words are the same in both languages)

        def two(whole: str, english: str, chinese: str) -> tuple[str, str]:
            if not (english and chinese) or whole in (english, chinese):
                return whole, ""  # (only one ticket name is in it, so there is nothing to put under it)
            return (english, chinese) if english_first else (chinese, english)

        label, under = two(self.label, en.label, zh.label)
        choices = [two(*each) for each in zip(self.modifiers, en.modifiers, zh.modifiers, strict=True)]
        header, under_header = two(self.header or "", en.header or "", zh.header or "")
        below = Words(under, tuple(below for _, below in choices), under_header or None)
        if not (below.label or below.header or any(below.modifiers)):
            return self, None
        above = replace(self, label=label, modifiers=tuple(first for first, _ in choices), header=header or None)
        return above, below


@dataclass(frozen=True)
class Money:
    """Where a to-go order stands with its money when its ticket is made, for whoever hands the bag over."""

    words: str  # "PAID", "NOT PAID  $45.20", "NOTHING TO PAY"
    owing: bool = False  # something is still to be collected: printed white on black
    detail: str = ""  # the smaller line under it: "$20.00 paid of $65.20"


def kind_in_words(fields: Mapping[str, Any]) -> str:
    """How an order with these fields leaves, as the head of its ticket says it (`Ticket.order_type`): the
    word a screen wrote for it, "dine in" for an order nothing was said of, and nothing where what the log
    holds is no word (`pos.sync.oplog.in_words` says why). The log's words are codes (`dine_in`): a paper
    says them as words, "dine in", as the test print does. Which layout a ticket prints in goes by the code
    again (`pos.printing.layouts.matching`)."""
    kind = fields.get("order_type", "dine in")
    return kind.replace("_", " ") if isinstance(kind, str) else ""


@dataclass(frozen=True)
class Ticket:
    station: str  # "Wok"
    # new | modify | void | reprint | allergy (an allergy told or changed after its dishes were sent) | moved
    # (dishes already sent now go to another table than the one on their ticket: `was_at`) | bag (what goes in
    # the bag of a to-go order changed after it was sent: no dishes, the answer alone) | bags (which bag the
    # dishes of a to-go order go in changed after it was sent: the dishes on paper, by bag as they stand) |
    # notice (no order at all: something a person has to look at, in `words`)
    kind: str
    order_id: str
    ticket_no: int
    table: str
    lines: tuple[TicketLine, ...]
    server: str = ""
    order_type: str = "dine in"  # dine in | takeout | delivery | phone | catering
    guests: int | None = None
    course: str | None = None
    at: datetime = field(default_factory=localtime.now)
    reprinted_from: str | None = None  # "Wok 1" on the copy a fallback printer gets when Wok 1's is down
    late: datetime | None = None  # when the operator took it, if it reached the backend late (ADR 6)
    order_no: int | None = None  # counter mode: the number called at the shelf
    customer: str = ""  # the name on a takeout order
    channel: str = ""  # counter | phone | online | delivery | catering
    promised: datetime | None = None  # a takeout order's promised time
    part: tuple[int, int] | None = None  # (2, 3): the second of the three tickets this send has the cooks working on
    also_at: tuple[str, ...] = ()  # the other stations cooking for the same send, by name ("Wok 2", "Sushi Bar")
    allergies: tuple[str, ...] = ()  # the allergies told at the table, one a line ("Table: Peanuts", "Seat 2: Sesame")
    money: Money | None = None  # the takeout counter's copy of a to-go order: paid, or what is still owed
    was_at: str = ""  # on a `moved` slip: the table the dishes were sent for, which the cooks' tickets name
    tab: bool = False  # a bar tab: no table, called by the name on it (`customer`)
    was_tab: str | None = None  # on a `moved` slip for a tab that sat down: the name its tickets were headed with
    # The takeout counter's copy of a to-go order: what the customer wants in the bag besides the food, a line
    # each ("2 x Chopsticks", "Forks"); empty when nothing was wanted, None while nobody was asked.
    bag: tuple[str, ...] | None = None
    # What the customer wrote for the whole order (an online order's instructions): on every station's
    # ticket, since it may say an allergy or "no onions in anything".
    note: str = ""
    # A `notice`: its headline, printed white on black, and what there is to say under it, a line each.
    words: tuple[str, ...] = ()
    # An order from one of the restaurant's websites, where it has several: what the restaurant calls that
    # one ("Sushi site"), said beside the channel. And `test`: the order came from the account the restaurant
    # only tests with, so nobody is to make it (docs/online-orders.md, "Several accounts").
    store: str = ""
    test: bool = False
    # A to-go order that leaves in bags somebody put dishes in (`pos.orders.bags`): what its bags are called,
    # (number, name) for each that was given a name; empty when none was, None for any other order. A dish's
    # `seat` is then its bag, and "[BAG 2]" stands after it where a table's dish says "[s2]".
    bags: tuple[tuple[int, str], ...] | None = None
    # The copy the bags are packed from (the takeout station's): its dishes stand under a bar for each bag,
    # "BAG 2  OFFICE", the ones in no bag last under "ANY BAG".
    by_bag: bool = False
    # One bag's own ticket (`bag_tickets`): the takeout station prints a ticket for each bag of what it lists,
    # so each can go with its bag. (which of these tickets it is, how many they are): "Ticket 2 of 3, one for
    # each bag" under the bag's bar. Its `lines` are that bag's alone.
    one_bag: tuple[int, int] | None = None
    address: str = field(default="", compare=False)
    phone: str = field(default="", compare=False)
    delivery_note: str = field(default="", compare=False)
    total: str = field(default="", compare=False)
    subtotal: str = field(default="", compare=False)


TEST_WORDS = ("TEST ORDER", "DO NOT MAKE")
"""What heads every paper of an order that came from the account the restaurant tests with."""


NOTED = frozenset({"new", "modify", "reprint", "allergy"})
"""The kinds of ticket that carry the customer's note: the ones a cook works from."""


def render(
    ticket: Ticket, *, dots: int = 576, font: str | None = None, beep: bool = True, dialect: str = "escpos"
) -> bytes:
    """The print job for one ticket (`dialect` escpos or star). Deterministic for the same inputs."""
    b = builder(dialect, dots=dots, font=font)
    if beep:
        loud = ("modify", "void", "allergy", "moved", "bag", "bags", "notice")
        b.beep(3 if ticket.kind in loud or ticket.late else 1)
    header = {
        "new": ticket.station,
        "modify": f"*** MODIFY *** {ticket.station}",
        "void": f"*** VOID *** {ticket.station}",
        "reprint": f"REPRINT {ticket.station}",
        "allergy": f"*** ALLERGY *** {ticket.station}",
        "moved": f"*** MOVED *** {ticket.station}",
        "bag": f"*** BAG *** {ticket.station}",
        "bags": f"*** BAGS CHANGED *** {ticket.station}",
        "notice": f"*** LOOK *** {ticket.station}",
    }
    if ticket.late:
        # Taken while no backend answered (a terminal capturing only) and printed when one returned: the
        # kitchen may have cooked it from a handwritten note already, so the ticket says so first.
        b.line("*** LATE ***", big=True, bold=True, center=True, invert=True)
    b.line(header.get(ticket.kind, ticket.station).upper(), big=True, bold=True, center=True)
    if ticket.late:
        b.line(
            f"taken {localtime.clock_words(ticket.late)} offline, printed {localtime.clock_words(ticket.at)}",
            center=True,
            bold=True,
        )
    if ticket.reprinted_from:
        # A fallback printer's copy: whoever stands here carries it to the station it is for.
        b.line(f"{ticket.reprinted_from} printer down, printed here".upper(), center=True, bold=True, invert=True)
    if ticket.kind == "notice":
        # No order at all: something whoever stands here has to look at, said as plainly as a dish.
        # It has no number of its own on it: a "#1" here would be read as an order's.
        b.line(localtime.clock_words(ticket.at), center=True)
        b.rule()
        for i, said in enumerate(ticket.words):
            b.line(said, big=i == 0, bold=True, center=i == 0, invert=i == 0)
        b.rule()
        b.line(f"{ticket.order_id.rsplit(':', 1)[-1][-20:]}  {ticket.at.strftime('%Y-%m-%d %H:%M:%S')}")
        b.feed(2).cut()
        return bytes(b)
    b.columns(f"#{ticket.ticket_no}  {ticket.order_type}", localtime.clock_words(ticket.at))
    if ticket.test:
        # Before anything a cook reads of it: this is nobody's food.
        for said in TEST_WORDS:
            b.line(said, big=True, bold=True, center=True, invert=True)
    if ticket.tab:
        # A bar tab has no table: the name on it is where its drinks go, so it is the biggest thing on it.
        b.line(f"TAB {ticket.customer}".strip().upper(), big=True, bold=True)
    elif ticket.order_no is not None or (ticket.customer and not ticket.table):
        # A takeout order is called by number and name at the shelf, so they are the biggest thing on it.
        # (A table's check that began as a tab keeps its name, and is called by its table.)
        number = f"#{ticket.order_no}  " if ticket.order_no is not None else ""
        b.line(f"{number}{ticket.customer}".strip().upper(), big=True, bold=True)
    if ticket.promised is not None:
        # The day too when it is not the day the ticket prints: a ticket that comes out early, or late, must
        # not be cooked for the wrong day.
        day = "" if ticket.promised.date() == ticket.at.date() else f"  {ticket.promised:%a %b} {ticket.promised.day}"
        b.line(f"READY BY {localtime.clock_words(ticket.promised)}{day.upper()}", bold=True)
    if ticket.money is not None:
        # Under the number and the name: the third thing asked at the shelf. Money still to collect is a
        # black bar across the paper, so a bag is not handed over on the strength of a quiet line.
        b.line(ticket.money.words, big=True, bold=True, center=ticket.money.owing, invert=ticket.money.owing)
        if ticket.money.detail:
            b.line(ticket.money.detail, bold=True)
    if ticket.table:
        guests = f"  {ticket.guests} guests" if ticket.guests else ""
        b.line(f"Table {ticket.table}{guests}", bold=True)
    elif ticket.channel:
        how = "  DELIVERY" if ticket.order_type == "delivery" else ""
        store = f": {ticket.store}" if ticket.store else ""
        b.line(f"{ticket.channel.replace('_', ' ').capitalize()}{store}{how}", bold=True)
    elif not ticket.tab:
        b.line("No table", bold=True)
    if ticket.server:
        b.line(f"Server {ticket.server}")
    if ticket.course:
        b.line(f"Course: {ticket.course}")
    # What else this send has cooking, last before the dishes: a cook times a dish against the other stations.
    if ticket.part is not None:
        b.line(f"Ticket {ticket.part[0]} of {ticket.part[1]}")
    if ticket.also_at:
        b.line(f"Also at: {', '.join(ticket.also_at)}", bold=True)
    b.rule()
    # The allergies told at the table stand in a block of their own, white on black, on every station's ticket
    # (the menu engine design: "in bold on every station's copy"): a wok or a fryer is shared by every dish.
    if ticket.allergies:
        b.line("ALLERGY", big=True, bold=True, center=True, invert=True)
        for told in ticket.allergies:
            b.line(told, bold=True)
    elif ticket.kind == "allergy":
        b.line("NO ALLERGY NOW", big=True, bold=True, center=True, invert=True)
        b.line("The allergy told before was taken off.", bold=True)
    if ticket.kind == "allergy":
        b.line("For the dishes you already have:")
    if ticket.allergies or ticket.kind == "allergy":
        b.rule()
    if ticket.note and ticket.kind in NOTED:
        # What the customer wrote for the whole order, on every station's ticket under a bar of its own: it
        # is read before the dishes, and it is not the kitchen's own allergy block, which a person filled in.
        b.line("CUSTOMER'S NOTE", bold=True, center=True, invert=True)
        b.line(ticket.note, bold=True)
        b.rule()
    if ticket.kind == "moved":
        # The cooks' tickets name the table the food was sent for: this one says where it goes now, as big as
        # a dish, so whoever runs the plate reads it from the pass.
        was = f"TAB {ticket.was_tab}".strip() if ticket.was_tab is not None else f"TABLE {ticket.was_at}"
        b.line(f"WAS {was}".upper(), big=True, bold=True, center=True)
        b.line(f"NOW TABLE {ticket.table}".upper(), big=True, bold=True, center=True, invert=True)
        b.line("These dishes go to the new table:")
        b.rule()
    if ticket.kind == "bags":
        # The ticket the bags are being packed from says otherwise: this is the order by bag as it stands.
        b.line("Pack the bags by this list:")
        b.rule()
    bagged = ticket.bags is not None  # a to-go order in bags: a dish's `seat` is its bag
    under_bars = bagged and ticket.by_bag
    names = dict(ticket.bags or ())
    for bag, line in in_print_order(ticket.lines, by_bags=under_bars):
        if bag is not SAME_BAG:
            # A bar for each bag, as big as a dish: whoever packs reads which bag before what goes in it.
            b.line(bag_title(bag, names), big=True, bold=True, center=True, invert=True)
            if ticket.one_bag is not None and ticket.one_bag[1] > 1:
                # This bag's own ticket: the other bags' come out with it, and nobody packs from one alone.
                b.line(f"Ticket {ticket.one_bag[0]} of {ticket.one_bag[1]}, one for each bag", bold=True, center=True)
        # A void is printed white on black, the dish and its choices, so nobody cooks it by mistake.
        prefix = "VOID " if line.void else ("CHG  " if line.changed else "")
        seat = "" if not line.seat or under_bars else f" [BAG {line.seat}]" if bagged else f" [s{line.seat}]"
        inv = line.void
        b.line(f"{prefix}{line.qty} x {line.label}{seat}", big=True, bold=line.void or line.changed, invert=inv)
        if line.header:
            b.line(f"    with {line.header}", invert=inv)
        for i, mod in enumerate(line.modifiers):
            # a choice on a choice (the sauce on a roll of a combination) stands under it, one step further in
            depth = line.depths[i] if i < len(line.depths) else 0
            b.line(f"{'    ' * (depth + 1)}+ {mod}", invert=inv)
        if line.note:
            b.line(f"    ** {line.note} **", bold=True, invert=inv)
        if line.allergy:
            b.line(f"    ** ALLERGY: {line.allergy} **", bold=True, invert=inv)
    if ticket.bag is not None:
        # Under the dishes, as big as a dish: whoever packs the bag reads it last, with the bag open. "Nothing"
        # is said too, so nobody drops chopsticks in out of habit.
        if ticket.lines:
            b.rule()
        b.line("NOW IN THE BAG" if ticket.kind == "bag" else "ALSO IN THE BAG", bold=True)
        for words in ticket.bag or ("NOTHING",):
            b.line(words, big=True)
    b.rule()
    b.line(f"{ticket.order_id[-8:]}  {ticket.at.strftime('%Y-%m-%d %H:%M:%S')}")
    b.feed(2).cut()
    return bytes(b)


def bag_tickets(ticket: Ticket) -> list[Ticket]:
    """A ticket for each bag of what this one lists: the bag's dishes under its bar, lowest bag first and the
    dishes in no bag last, each a paper of its own that goes with its bag. Everything else of the ticket (the
    order's number and name, the allergies, what else goes in the bag) is on every one of them. The ticket as
    it is when it lists nothing by bag (`by_bag`), or dishes of no more than one bag."""
    if ticket.bags is None or not ticket.by_bag:
        return [ticket]
    groups = by_bag(ticket.lines, lambda line: line.seat or None)
    if len(groups) < 2:
        return [ticket]
    return [replace(ticket, lines=tuple(lines), one_bag=(nth, len(groups))) for nth, (_, lines) in enumerate(groups, 1)]


class _Under(Enum):
    """What stands over a dish in `in_print_order` where no bag's bar does: one word, of a type of its own,
    so that what is left when it is told apart is a bag's number or none."""

    SAME_BAG = "the bar of the dish before it"


SAME_BAG: Final = _Under.SAME_BAG
"""In `in_print_order`: this dish stands under the same bar as the one before it."""


def in_print_order(lines: tuple[TicketLine, ...], *, by_bags: bool) -> list[tuple[int | _Under | None, TicketLine]]:
    """The dishes in the order a ticket prints them, each with the bag whose bar goes over it: a bag's number
    (None: in no bag) over the first dish of each bag, `SAME_BAG` over the rest. Without `by_bags` they print as
    they come and no bar goes over any."""
    if not by_bags:
        return [(SAME_BAG, line) for line in lines]
    return [
        (bag if i == 0 else SAME_BAG, line)
        for bag, group in by_bag(lines, lambda line: line.seat or None)
        for i, line in enumerate(group)
    ]


def drawer_kick(*, pin: int = 0, dialect: str = "escpos") -> bytes:
    """A job that only opens the drawer (a cash sale, a no-sale with manager approval)."""
    return bytes(DIALECTS[dialect]().drawer_kick(pin))


def ascii_only(ticket: Ticket) -> Ticket:
    """The same ticket with every non-ASCII label replaced, to test a printer without graphics."""

    def plain(text: str) -> str:
        return text if all(32 <= ord(ch) < 127 for ch in text) else "[CJK]"

    lines = tuple(
        replace(
            line,
            label=plain(line.label),
            modifiers=tuple(plain(m) for m in line.modifiers),
            note=plain(line.note),
            english=None,
            chinese=None,
            english_first=None,
        )
        for line in ticket.lines
    )
    return replace(ticket, lines=lines)


DEMO = Ticket(
    station="Wok",
    kind="new",
    order_id="0193f2a7-demo-ticket",
    ticket_no=3412,
    table="12",
    server="Amy",
    guests=4,
    course="entrees",
    lines=(
        TicketLine(1, "左宗鸡 (Qt)", ("加辣", "糙米", "加虾"), seat=2),
        TicketLine(2, "Kung Pao Chicken (Pt)", ("no peanuts",), note="allergy: peanut", seat=1),
        TicketLine(1, "麻婆豆腐", ("lunch special", "酸辣汤", "炒饭")),
    ),
)
