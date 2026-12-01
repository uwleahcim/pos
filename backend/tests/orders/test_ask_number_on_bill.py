"""Asking for a number on the bill (docs/points.md, "Asking for a number on the bill").

Where the owner turned it on, the bill of a check with no guest on it, no number typed and nobody seated who
left one, says what the check would earn somebody who gave a number, what those points take off a later
check where points can be spent, and asks for the number. A switch of its own, off until somebody turns it
on. Words only, where a guest's points stand on the bill of a check that has a guest: nothing is earned by
them, and a check that has a guest is asked for nothing."""

from __future__ import annotations

from datetime import date
from decimal import Decimal

import pytest

from pos.orders.points import Points, ask_words

from ..printing.fake_printer import decode
from .test_check_guests import NOVAK, check, type_number
from .test_day import BEER, DSN, EGGROLL, WINGS, Hub, at
from .test_guest_tags import book_table, seat, wait
from .test_guests import GTC, LINDA, guests
from .test_points import a_year_of_points, another, close, has, put, rules, save
from .test_points_on_bill import WIDE, bill, bills, on_the_bill, sample
from .test_spend_points import lindas, spending
from .test_walk_in_number import WALKER
from .test_who_pays import said, who_sits

ASKS = [
    "This check would earn you 17 points",
    "worth $1.70 off a later check",
    "Give us your phone number to earn them",
]
"""What the bill of a check of $17.45 with no guest says, at a point a dollar and ten dollars for 100."""


def asked(lines: list[str]) -> list[str]:
    """The lines of a bill that speak of points or ask for a number, as they read."""
    return [line.strip() for line in lines if "point" in line.lower() or line.strip().startswith(("worth", "Give us"))]


def asking(h: Hub, on: bool = True) -> dict:
    return save(h, ask_number=on)


def nobodys(h: Hub, order_id: str = "w-1", table: str = "B4") -> Decimal:
    """A table's check with no guest on it: $17.45 before tax."""
    return check(h, order_id, table, GTC, EGGROLL)


# --- off until somebody turns it on ------------------------------------------------------------------------------


def test_a_bill_asks_for_nothing_until_the_owner_turns_it_on():
    h = spending()
    nobodys(h)
    assert rules(h)["ask_number"] is False
    assert asked(bill(h)) == []
    # a manager's to turn on, and anybody's to read
    assert h.c.put("/settings/points", json={"ask_number": True}).status_code in (401, 403)
    assert asking(h)["ask_number"] is True and rules(h)["ask_number"] is True
    assert asked(bill(h)) == ASKS
    # and off again
    assert asking(h, False)["ask_number"] is False
    assert asked(bill(h)) == []


def test_the_switch_is_one_of_its_own_and_moves_nothing_else():
    h = spending()
    before = rules(h)
    after = asking(h)
    assert {**after, "ask_number": False} == before  # no version, no rate, no worth moved
    assert after["on_bill"] is False  # what a guest's bill says of their points is another switch
    assert h.c.app.state.settings.get("points")["ask_number"] is True
    assert save(h, spend_pin=False)["ask_number"] is True  # left out: as it was
    assert save(h, on_bill=True)["ask_number"] is True
    assert save(h, ask_number=False)["on_bill"] is True
    # a setting that was never touched holds nothing of it, and one read with care takes only a plain yes
    assert "ask_number" not in Points.of({}).stored()
    assert Points.of({"ask_number": "yes"}).ask_number is False and Points.of({"ask_number": True}).ask_number is True
    assert Points.of(Points.of({"ask_number": True}).stored()).ask_number is True
    assert put(h, ask_number="perhaps").status_code == 422
    with pytest.raises(ValueError, match="ask_number is true or false"):
        Points().saved({"ask_number": "yes"}, today=date(2026, 11, 16))


def test_the_lines_stand_under_what_is_due_and_above_the_closing_lines_in_the_middle():
    h = spending()
    nobodys(h)
    asking(h)
    answer = h.c.post("/orders/w-1/bill")
    assert answer.status_code == 202, answer.text
    lines = [line.rstrip() for line in decode(h.c.app.state.printing.store.get(answer.json()["job_id"]).data).text]
    at_ = lines.index(ASKS[0])
    total = next(i for i, line in enumerate(lines) if line.startswith("TOTAL"))
    assert total < at_ < lines.index("Thank you!")
    assert lines[at_ - 1] == "-" * WIDE and lines[at_ + 3] == "-" * WIDE and lines[at_ + 4] == "Thank you!"
    assert all(len(line) <= WIDE for line in lines)
    # in the middle of the paper, as words: never in the column of the money, which adds up
    paper = h.c.get("/print/log/paper", params={"job": answer.json()["job_id"]}, headers=h.manager()).json()
    steps = {step.get("text"): step for step in paper["pages"][0] if step.get("k") == "line"}
    for words in ASKS:
        assert steps[words] == {"k": "line", "text": words, "center": True}
    # the money of the bill is what it was
    money = h.check("w-1")
    assert "TOTAL" + f"${money['total']}".rjust(19) in lines


# --- the words ---------------------------------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("given", "words"),
    [
        ({}, ()),
        ({"earns": 0, "worth": Decimal(10), "several": "table"}, ()),  # nothing to offer: nothing asked
        ({"earns": 17, "worth": Decimal(10)}, tuple(ASKS)),
        # where points cannot be spent nothing is said of money
        ({"earns": 17}, ("This check would earn you 17 points", "Give us your phone number to earn them")),
        ({"earns": 1}, ("This check would earn you 1 point", "Give us your phone number to earn it")),
        # points worth less than a cent are worth nothing said
        (
            {"earns": 1, "worth": Decimal("0.5")},
            ("This check would earn you 1 point", "Give us your phone number to earn it"),
        ),
        (
            {"earns": 12345, "worth": Decimal(100)},
            (
                "This check would earn you 12,345 points",
                "worth $12,345.00 off a later check",
                "Give us your phone number to earn them",
            ),
        ),
        # a closed check would have earned, and the number is for next time
        (
            {"earns": 17, "worth": Decimal(10), "closed": True},
            (
                "This check would have earned you 17 points",
                "worth $1.70 off a later check",
                "Give us your phone number next time",
            ),
        ),
        # a table on several checks: every bill says what the whole would earn, and "you" to nobody
        (
            {"earns": 34, "worth": Decimal(10), "several": "table"},
            ("This table would earn 34 points", "worth $3.40 off a later check", "Give us a phone number to earn them"),
        ),
        (
            {"earns": 34, "several": "tab", "closed": True},
            ("This tab would have earned 34 points", "Give us a phone number next time"),
        ),
        ({"earns": 1, "several": "order"}, ("This order would earn 1 point", "Give us a phone number to earn it")),
    ],
)
def test_what_the_bill_asks(given, words):
    assert ask_words(**given) == words
    assert all(len(line) <= WIDE for line in words)


# --- which bills ask ---------------------------------------------------------------------------------------------


def test_where_points_cannot_be_spent_nothing_is_said_of_money():
    h = a_year_of_points("1")
    nobodys(h)
    asking(h)
    assert asked(bill(h)) == [ASKS[0], ASKS[2]]


def test_a_check_with_a_number_on_it_is_asked_for_nothing():
    h = spending()
    asking(h)
    lindas(h)
    # the hub knows her: there is nothing to ask, and what her bill says of her points is another switch
    assert asked(bill(h)) == []
    # a number too short to be one is no number
    nobodys(h, "w-2", "B5")
    h.op("w-2", "set_field", h.now + 1, phone="555", customer_name="Dana")
    assert asked(bill(h, "w-2")) == ASKS


def test_a_party_the_host_seated_is_asked_only_where_it_left_no_number():
    h = spending()
    asking(h)
    check(h, "t-1", "A7", GTC, EGGROLL)
    seat(h, book_table(h, "Linda P.", LINDA)["booking"], "t-1", table="A7")
    assert asked(bill(h, "t-1")) == []
    # two parties and no word on who pays: the money is nobody's yet, but both numbers are known
    h.now += 60_000
    seat(h, wait(h, "Novak", NOVAK)["party"], "t-1", table="A7", book="waitlist")
    assert asked(bill(h, "t-1")) == []
    said(h, "t-1", who_sits(h, "t-1")["parties"][1]["key"])
    assert asked(bill(h, "t-1")) == []
    # a party that left no number is nobody the hub knows: its bill asks
    check(h, "t-2", "B5", GTC)
    seat(h, book_table(h, "Wu")["booking"], "t-2", table="B5")
    lines = bill(h, "t-2")
    assert asked(lines) == [
        "This check would earn you 13 points",
        "worth $1.30 off a later check",
        "Give us your phone number to earn them",
    ]
    assert LINDA not in "".join(lines) and NOVAK not in "".join(lines)


def test_with_both_switches_on_each_bill_says_its_own():
    h = spending()
    save(h, on_bill=True, ask_number=True)
    lindas(h)
    assert asked(bill(h)) == ["Linda has 99 points", "worth $9.90 off a check", "This check earns 17 more points"]
    nobodys(h, "w-2", "B5")
    assert asked(bill(h, "w-2")) == ASKS
    # the guest's points alone: a bill with no guest says nothing, as it always did
    asking(h, False)
    assert asked(bill(h, "w-2")) == []


def test_a_bar_tab_with_a_name_and_no_number_is_asked():
    h = spending()
    asking(h)
    h.op("tab-1", "create", h.now - 60_000, order_type="dine_in", tab=True, customer_name="Blue jacket")
    h.ring("tab-1", "L1", GTC, h.now - 50_000)
    assert asked(bill(h, "tab-1")) == [
        "This check would earn you 13 points",
        "worth $1.30 off a later check",
        "Give us your phone number to earn them",
    ]


def test_a_number_given_earns_what_the_bill_said():
    h = spending()
    asking(h)
    nobodys(h)
    before = guests(h)
    assert asked(bill(h)) == ASKS
    after = guests(h)
    assert (after["guests"], after["totals"]) == (before["guests"], before["totals"])  # the words earn nobody a point
    type_number(h, "w-1", WALKER, "Dana")
    assert asked(bill(h)) == []  # the check has a guest now
    close(h, "w-1")
    assert has(h, WALKER) == 17


def test_a_closed_check_says_what_it_would_have_earned_and_asks_for_next_time():
    h = spending()
    asking(h)
    nobodys(h)
    close(h, "w-1")
    assert asked(bill(h)) == [
        "This check would have earned you 17 points",
        "worth $1.70 off a later check",
        "Give us your phone number next time",
    ]


def test_a_check_that_would_earn_nothing_is_asked_for_nothing():
    h = spending()
    asking(h)
    check(h, "w-1", "B4", BEER)  # drinks alone, and alcoholic drinks earn nothing unless the owner said so
    assert asked(bill(h)) == []
    save(h, takeout=False)  # a kind of order that does not earn
    another(h, "g-1", h.now, GTC, phone="", customer_name="Lee")
    assert asked(bill(h, "g-1")) == []
    another(h, "c-1", h.now, GTC, phone="", customer_name="Lee", order_type="dine_in", channel="catering")
    assert asked(bill(h, "c-1"))[0] == "This check would earn you 13 points"
    save(h, catering=False)
    assert asked(bill(h, "c-1")) == []
    save(h, per_dollar="0")  # earning stopped today: there is nothing to offer
    nobodys(h, "w-2", "B5")
    assert asked(bill(h, "w-2")) == []


def test_a_voided_order_and_a_hub_with_no_rate_ask_for_nothing():
    h = spending()
    asking(h)
    nobodys(h)
    h.op("w-1", "void_order", h.now + 1, reason="left")
    assert asked(bill(h)) == []
    plain = Hub()  # nobody ever set a rate: the switch alone prints nothing
    asking(plain)
    nobodys(plain)
    assert asked(bill(plain)) == []


# --- a table on several checks -----------------------------------------------------------------------------------


def test_the_bills_of_a_table_on_several_checks_ask_for_one_number():
    h = spending()
    asking(h)
    h.table("w-1", h.now - 60_000, table="B4", guests=2)
    h.op("w-1", "add_line", h.now - 50_000, line_id="L1", item="?", qty=1, seat=1, request={**GTC, "qty": 1})
    h.op("w-1", "add_line", h.now - 49_000, line_id="L2", item="?", qty=1, seat=2, request={**WINGS, "qty": 1})
    h.op("w-1", "set_field", h.now + 1, split={"by": "seat"})
    earns = int(Decimal(h.check("w-1")["subtotal"]))  # the whole table's, at a point a dollar
    both = bills(h)
    assert len(both) == 2
    for lines in both:
        # each of two people gets one, and one number earns the lot: "you" is said to nobody
        assert asked(lines) == [
            f"This table would earn {earns} points",
            f"worth ${Decimal(earns) / 10:.2f} off a later check",
            "Give us a phone number to earn them",
        ]
        assert " you" not in " ".join(asked(lines)).lower()
    assert asked(bill(h, check=2))[0] == f"This table would earn {earns} points"
    # closed, they would have earned
    close(h, "w-1")
    assert asked(bills(h)[1]) == [
        f"This table would have earned {earns} points",
        f"worth ${Decimal(earns) / 10:.2f} off a later check",
        "Give us a phone number next time",
    ]


def test_a_tab_and_an_order_to_go_split_evenly_are_named_as_what_they_are():
    h = spending()
    asking(h)
    h.op("tab-1", "create", h.now - 60_000, order_type="dine_in", tab=True, customer_name="Blue jacket")
    h.ring("tab-1", "L1", GTC, h.now - 50_000)
    h.op("tab-1", "set_field", h.now + 1, split={"by": "even", "ways": 2})
    assert [asked(lines)[0] for lines in bills(h, "tab-1")] == ["This tab would earn 13 points"] * 2
    another(h, "g-1", h.now, GTC, phone="", customer_name="Lee")
    h.op("g-1", "set_field", h.now + 1, split={"by": "even", "ways": 2})
    assert [asked(lines)[0] for lines in bills(h, "g-1")] == ["This order would earn 13 points"] * 2
    # put back on one check, the bill speaks to whoever holds it
    h.op("g-1", "set_field", h.now + 1, split=None)
    assert asked(bill(h, "g-1"))[0] == "This check would earn you 13 points"


# --- the sample, and a bill that prints whatever happens ---------------------------------------------------------


def test_the_sample_bill_asks_where_the_bills_ask_and_say_no_guests_points():
    h = spending()
    assert asked(sample(h)) == []
    asking(h)
    # the sample's $33.85 of food at a point a dollar, and ten dollars for 100 points
    assert asked(sample(h)) == [
        "This check would earn you 33 points",
        "worth $3.30 off a later check",
        "Give us your phone number to earn them",
    ]
    on_the_bill(h)  # where the bills say a guest's points too, the sample is a guest's bill
    assert asked(sample(h)) == ["You have 240 points", "worth $24.00 off a check", "This check earns 33 more points"]
    plain = Hub()
    asking(plain)
    assert asked(sample(plain)) == []  # no rate was ever set


def test_a_bill_prints_whether_or_not_the_points_can_be_worked_out():
    h = spending()
    asking(h)
    nobodys(h)

    def broken(*_):
        raise RuntimeError("the rules are not answering")

    h.c.app.state.bill_points = broken
    lines = bill(h)
    assert asked(lines) == [] and any(line.startswith("TOTAL") for line in lines)


def test_no_figure_of_the_check_the_guest_list_or_the_day_moves():
    h = spending()
    nobodys(h)
    listed = guests(h)
    before = (h.check("w-1"), listed["guests"], listed["totals"], h.report())
    asking(h)
    assert asked(bill(h)) == ASKS
    listed = guests(h)
    assert (h.check("w-1"), listed["guests"], listed["totals"], h.report()) == before
    close(h, "w-1")
    assert guests(h)["totals"] == before[2]  # closed with no number, it earned nobody anything


# --- in PostgreSQL -----------------------------------------------------------------------------------------------


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_bill_asks_from_postgres_too():
    import psycopg

    with psycopg.connect(DSN, autocommit=True) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")
    h = Hub(now=at(18, day=10), postgres=DSN)
    try:
        save(h, per_dollar="1", worth="10", ask_number=True)
        h.now = at(21)
        nobodys(h)
        assert h.c.app.state.settings.get("points")["ask_number"] is True
        assert asked(bill(h)) == ASKS
        type_number(h, "w-1", LINDA, "Linda")
        assert asked(bill(h)) == []
    finally:
        h.store.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")
