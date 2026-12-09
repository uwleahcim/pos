"""Points on the bill (docs/points.md, "Points on the bill").

Where the owner turned it on, the guest's bill says how many points the guest who pays the check has, what
they are worth where points can be spent, and what the check earns. Off until somebody turns it on. Words
only, under what is due and above the closing lines: the bill's right-hand column is money and adds up. A
count and no number, like the staff's screens; and where nobody is known to pay the check, nothing."""

from __future__ import annotations

from decimal import Decimal

import pytest

from pos.orders.points import Points, bill_words
from pos.reservations import Reservations
from pos.sync.hlc import HLC
from pos.sync.oplog import Op
from pos.waitlist import Waitlist

from ..printing.fake_printer import decode
from .test_check_guests import NOVAK, check, type_number
from .test_day import DSN, EGGROLL, WINGS, Hub, at
from .test_guest_tags import book_table, seat, wait
from .test_guests import GTC, LINDA, guest, guests
from .test_points import a_year_of_points, another, close, has, rules, save
from .test_spend_points import lindas, spend, spending
from .test_walk_in_number import WALKER
from .test_who_pays import said, who_sits

WIDE = 48


def bill(h: Hub, order_id: str = "w-1", **asked) -> list[str]:
    """The bill of this check as the printer got it, line by line; the first one when several print."""
    return bills(h, order_id, **asked)[0]


def bills(h: Hub, order_id: str = "w-1", **asked) -> list[list[str]]:
    answer = h.c.post(f"/orders/{order_id}/bill", json=asked or None)
    assert answer.status_code == 202, answer.text
    jobs = [h.c.app.state.printing.store.get(job["job_id"]) for job in answer.json()["jobs"]]
    return [[line.rstrip() for line in decode(job.data).text] for job in jobs]


def said_of_points(lines: list[str]) -> list[str]:
    """The lines of a bill that speak of points, as they read (the discount's own row apart)."""
    return [line.strip() for line in lines if "point" in line.lower() or line.strip().startswith("worth")]


def on_the_bill(h: Hub, on: bool = True) -> dict:
    return save(h, on_bill=on)


def with_parties(h: Hub) -> Hub:
    """The book and the waitlist on the test's clock, so a party can be seated."""
    state = h.c.app.state
    state.reservations = Reservations(now_ms=lambda: h.now)
    state.waitlist = Waitlist(now_ms=lambda: h.now)
    return h


# --- off until somebody turns it on ------------------------------------------------------------------------------


def test_the_bill_says_nothing_of_points_until_the_owner_turns_it_on():
    h = spending()
    lindas(h)
    assert rules(h)["on_bill"] is False
    assert said_of_points(bill(h)) == []
    # a manager's to turn on, and anybody's to read
    assert h.c.put("/settings/points", json={"on_bill": True}).status_code in (401, 403)
    assert on_the_bill(h)["on_bill"] is True and rules(h)["on_bill"] is True
    lines = bill(h)
    assert said_of_points(lines) == [
        "Linda has 99 points",
        "worth $9.90 off a check",
        "This check earns 17 more points",
    ]
    # and off again
    assert on_the_bill(h, False)["on_bill"] is False
    assert said_of_points(bill(h)) == []


def test_the_switch_moves_nothing_else_and_is_kept_as_it_was_by_a_save_that_leaves_it_out():
    h = spending()
    before = rules(h)
    after = on_the_bill(h)
    assert {**after, "on_bill": False} == before  # no version, no rate, no worth moved
    assert h.c.app.state.settings.get("points")["on_bill"] is True
    assert save(h, spend_pin=False)["on_bill"] is True  # left out: as it was
    assert has(h, LINDA) == 99
    # a setting that was never touched holds nothing of it, and one read with care takes only a plain yes
    assert "on_bill" not in Points.of({}).stored()
    assert Points.of({"on_bill": "yes"}).on_bill is False and Points.of({"on_bill": True}).on_bill is True


def test_the_lines_stand_under_what_is_due_and_above_the_closing_lines_in_the_middle():
    h = spending()
    lindas(h)
    on_the_bill(h)
    answer = h.c.post("/orders/w-1/bill")
    assert answer.status_code == 202, answer.text
    lines = [line.rstrip() for line in decode(h.c.app.state.printing.store.get(answer.json()["job_id"]).data).text]
    at_ = lines.index("Linda has 99 points")
    total = next(i for i, line in enumerate(lines) if line.startswith("TOTAL"))
    assert total < at_ < lines.index("Thank you!")
    assert lines[at_ - 1] == "-" * WIDE and lines[at_ + 3] == "-" * WIDE and lines[at_ + 4] == "Thank you!"
    assert all(len(line) <= WIDE for line in lines)
    # in the middle of the paper, as words: never in the column of the money, which adds up
    paper = h.c.get("/print/log/paper", params={"job": answer.json()["job_id"]}, headers=h.manager()).json()
    steps = {step.get("text"): step for step in paper["pages"][0] if step.get("k") == "line"}
    for words in ("Linda has 99 points", "worth $9.90 off a check", "This check earns 17 more points"):
        assert steps[words] == {"k": "line", "text": words, "center": True}
    # a count and no number: nobody's phone is on a table's bill
    assert LINDA not in "".join(lines) and LINDA[-4:] not in "".join(lines)
    # the money of the bill is what it was
    money = h.check("w-1")
    assert "TOTAL" + f"${money['total']}".rjust(19) in lines


# --- the words ---------------------------------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("given", "words"),
    [
        ({}, ()),
        (
            {"name": "Linda", "has": 240, "worth": Decimal(5), "earns": 17},
            ("Linda has 240 points", "worth $12.00 off a check", "This check earns 17 more points"),
        ),
        ({"has": 240, "earns": 17}, ("You have 240 points", "This check earns 17 more points")),
        ({"has": 1, "earns": 1}, ("You have 1 point", "This check earns 1 more point")),
        ({"has": 1240, "worth": Decimal(100)}, ("You have 1,240 points", "worth $1,240.00 off a check")),
        # points worth less than a cent are worth nothing said
        ({"has": 1, "worth": Decimal("0.5")}, ("You have 1 point",)),
        # some of them are being spent on this very check
        ({"name": "Linda", "has": 190, "left": True}, ("Linda has 190 points left",)),
        # a closed check has earned
        (
            {"name": "Linda", "has": 202, "earns": 12, "closed": True},
            ("Linda has 202 points", "This check earned 12 points"),
        ),
        # a guest with none yet
        ({"name": "Linda", "earns": 17}, ("Linda earns 17 points on this check",)),
        ({"earns": 17}, ("You earn 17 points on this check",)),
        ({"earns": 1, "closed": True}, ("You earned 1 point on this check",)),
        # a table on several checks: every bill says what the checks earn and for whom; no count, and no "you"
        (
            {"name": "Linda", "has": 240, "worth": Decimal(5), "earns": 17, "several": "at this table"},
            ("The checks at this table earn Linda 17 points",),
        ),
        ({"has": 240, "earns": 17, "several": "on this tab"}, ("The checks on this tab earn a guest 17 points",)),
        ({"earns": 1, "several": "on this order"}, ("The checks on this order earn a guest 1 point",)),
        (
            {"name": "Linda", "has": 9, "earns": 17, "several": "at this table", "closed": True},
            ("The checks at this table earned Linda 17 points",),
        ),
        ({"name": "Linda", "has": 240, "worth": Decimal(5), "left": True, "several": "at this table"}, ()),
    ],
)
def test_what_the_bill_says(given, words):
    assert bill_words(**given) == words
    assert all(len(line) <= WIDE for line in words)


# --- what is said of a check -------------------------------------------------------------------------------------


def test_points_being_spent_on_the_check_are_said_as_what_is_left():
    h = spending()
    lindas(h)
    on_the_bill(h)
    spend(h, "w-1", 50)
    lines = bill(h)
    # 99 less the 50 the check holds; and the check earns on what is left of it after the points: 12.45
    assert said_of_points(lines)[-3:] == [
        "Linda has 49 points left",
        "worth $4.90 off a check",
        "This check earns 12 more points",
    ]
    assert any(line.startswith("Points") and line.endswith("-5.00") for line in lines)  # the discount's own row


def test_a_closed_check_says_what_it_earned_and_the_count_holds_it():
    h = spending()
    lindas(h)
    on_the_bill(h)
    close(h, "w-1")
    assert has(h, LINDA) == 116
    assert said_of_points(bill(h)) == [
        "Linda has 116 points",
        "worth $11.60 off a check",
        "This check earned 17 points",
    ]


def test_where_points_cannot_be_spent_nothing_is_said_of_money():
    h = a_year_of_points("1")
    lindas(h)
    on_the_bill(h)
    assert said_of_points(bill(h)) == ["Linda has 99 points", "This check earns 17 more points"]


def test_a_guest_with_no_points_yet_is_told_what_the_check_earns():
    h = spending()
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", WALKER, "Dana")
    on_the_bill(h)
    assert said_of_points(bill(h)) == ["Dana earns 17 points on this check"]
    # no name was typed with the number: the bill speaks to whoever holds it
    type_number(h, "w-1", WALKER)
    assert said_of_points(bill(h)) == ["You earn 17 points on this check"]


@pytest.mark.any_operation
def test_a_name_that_is_no_words_names_nobody_on_the_bill():
    """A log from before the door may hold a yes or a list where the customer's name belongs
    (docs/operations.md, "A log from before the door"). The line of points wrote it out: "True earns 17
    points on this check". It speaks to whoever holds the number, as where no name was typed."""
    h = spending()
    check(h, "w-1", "B4", GTC, EGGROLL)
    type_number(h, "w-1", WALKER, "Dana")
    on_the_bill(h)
    log = h.c.app.state.store
    for nth, odd in enumerate((True, ["Dana"], {"name": "Dana"}, 7), start=1):
        h.now += 1_000
        log.append([Op(f"w-1-odd{nth}", "w-1", HLC(h.now, 0, "old"), "old", "set_field", {"customer_name": odd})])
        assert said_of_points(bill(h)) == ["You earn 17 points on this check"], f"a name of {odd!r}"


def test_a_check_with_nobody_to_earn_on_it_says_nothing():
    h = with_parties(spending())
    on_the_bill(h)
    check(h, "w-1", "B4", GTC, EGGROLL)
    assert said_of_points(bill(h)) == []  # no number, nobody seated
    # two parties and no word on who pays: the money is nobody's yet, and so the bill names nobody
    check(h, "t-1", "A7", GTC, EGGROLL)
    seat(h, book_table(h, "Linda P.", LINDA)["booking"], "t-1", table="A7")
    h.now += 60_000
    seat(h, wait(h, "Novak", NOVAK)["party"], "t-1", table="A7", book="waitlist")
    assert said_of_points(bill(h, "t-1")) == []
    linda, novak = who_sits(h, "t-1")["parties"]
    said(h, "t-1", novak["key"])
    assert said_of_points(bill(h, "t-1")) == ["Novak earns 17 points on this check"]
    said(h, "t-1", linda["key"])
    lines = bill(h, "t-1")
    assert said_of_points(lines) == [
        "Linda P. has 99 points",
        "worth $9.90 off a check",
        "This check earns 17 more points",
    ]
    assert LINDA not in "".join(lines) and NOVAK not in "".join(lines)


def test_a_party_seated_alone_is_the_guest_of_its_check():
    h = with_parties(spending())
    on_the_bill(h)
    check(h, "t-1", "A7", GTC, EGGROLL)
    seat(h, book_table(h, "Linda P.", LINDA)["booking"], "t-1", table="A7")
    assert said_of_points(bill(h, "t-1"))[0] == "Linda P. has 99 points"
    # a party that left no number has no points to say
    check(h, "t-2", "B5", GTC)
    seat(h, book_table(h, "Wu")["booking"], "t-2", table="B5")
    assert said_of_points(bill(h, "t-2")) == []


def test_a_bar_tabs_name_is_the_tabs_and_names_nobody():
    h = spending()
    on_the_bill(h)
    h.op("tab-1", "create", h.now - 60_000, order_type="dine_in", tab=True, customer_name="Blue jacket", phone=LINDA)
    h.ring("tab-1", "L1", GTC, h.now - 50_000)
    lines = bill(h, "tab-1")
    assert said_of_points(lines) == ["You have 99 points", "worth $9.90 off a check", "This check earns 13 more points"]
    assert any(line.startswith("Bar tab  Blue jacket") for line in lines)


def test_where_nothing_earns_only_the_count_is_said():
    h = spending()
    on_the_bill(h)
    save(h, per_dollar="0")  # earning stopped today; the points earned before still count
    lindas(h)
    assert said_of_points(bill(h)) == ["Linda has 99 points", "worth $9.90 off a check"]
    # and a kind of order that does not earn
    save(h, per_dollar="1", takeout=False)
    another(h, "g-1", h.now, GTC)
    assert said_of_points(bill(h, "g-1")) == ["Linda has 99 points", "worth $9.90 off a check"]
    # a guest with nothing, on a check that earns nothing: not a word
    another(h, "g-2", h.now, GTC, phone=WALKER, customer_name="Dana")
    assert said_of_points(bill(h, "g-2")) == []


def test_a_voided_order_and_a_hub_with_no_rate_say_nothing():
    h = spending()
    on_the_bill(h)
    lindas(h)
    h.op("w-1", "void_order", h.now + 1, reason="left")
    assert said_of_points(bill(h)) == []
    plain = Hub()  # nobody ever set a rate: the switch alone prints nothing
    on_the_bill(plain)
    check(plain, "w-1", "B4", GTC)
    type_number(plain, "w-1", LINDA, "Linda")
    assert said_of_points(bill(plain)) == []


# --- a table on several checks -----------------------------------------------------------------------------------


def by_seat(h: Hub, name: str = "Linda") -> None:
    h.table("w-1", h.now - 60_000, table="B4", guests=2)
    h.op("w-1", "add_line", h.now - 50_000, line_id="L1", item="?", qty=1, seat=1, request={**GTC, "qty": 1})
    h.op("w-1", "add_line", h.now - 49_000, line_id="L2", item="?", qty=1, seat=2, request={**WINGS, "qty": 1})
    type_number(h, "w-1", LINDA, name)
    h.op("w-1", "set_field", h.now + 1, split={"by": "seat"})


def test_the_bills_of_a_table_on_several_checks_say_what_they_earn_and_nobodys_count():
    h = spending()
    on_the_bill(h)
    by_seat(h)
    earns = int(Decimal(h.check("w-1")["subtotal"]))  # the whole table's, at a point a dollar
    both = bills(h)
    assert len(both) == 2
    for lines in both:
        # each of two people gets one, and only one of them is Linda: what she has is hers to read
        assert said_of_points(lines) == [f"The checks at this table earn Linda {earns} points"]
        assert "99" not in "".join(said_of_points(lines)) and not any("worth" in line for line in lines)
    assert said_of_points(bill(h, check=2)) == [f"The checks at this table earn Linda {earns} points"]
    # nobody typed a name: the bills say "a guest", and never "you"
    h2 = spending()
    on_the_bill(h2)
    by_seat(h2, "")
    for lines in bills(h2):
        assert said_of_points(lines) == [f"The checks at this table earn a guest {earns} points"]
        assert not any(line.strip().startswith("You") for line in lines)


def test_a_table_split_evenly_is_several_checks_too():
    h = spending()
    on_the_bill(h)
    lindas(h)
    h.op("w-1", "set_field", h.now + 1, split={"by": "even", "ways": 2})
    both = bills(h)
    assert len(both) == 2
    for lines in both:  # the whole bill for each part, in two people's hands
        assert said_of_points(lines) == ["The checks at this table earn Linda 17 points"]
    # put back on one check, the bill is the guest's again
    h.op("w-1", "set_field", h.now + 1, split=None)
    assert said_of_points(bill(h)) == [
        "Linda has 99 points",
        "worth $9.90 off a check",
        "This check earns 17 more points",
    ]


# --- the sample, and a bill that prints whatever happens ---------------------------------------------------------


def sample(h: Hub) -> list[str]:
    answer = h.c.post("/print/bill-sample", json={}, headers=h.manager())
    assert answer.status_code == 202, answer.text
    job = h.c.app.state.printing.store.get(answer.json()["job_id"])
    return [line.rstrip() for line in decode(job.data).text]


def test_the_sample_bill_says_points_where_the_bills_do():
    h = spending()
    assert said_of_points(sample(h)) == []
    on_the_bill(h)
    # the sample's $33.85 of food at a point a dollar, and 240 points at ten dollars for 100
    assert said_of_points(sample(h)) == [
        "You have 240 points",
        "worth $24.00 off a check",
        "This check earns 33 more points",
    ]
    plain = Hub()
    on_the_bill(plain)
    assert said_of_points(sample(plain)) == []  # no rate was ever set


def test_a_bill_prints_whether_or_not_the_points_can_be_read():
    h = spending()
    on_the_bill(h)
    lindas(h)

    def broken(*_):
        raise RuntimeError("the guest list is not answering")

    h.c.app.state.bill_points = broken
    lines = bill(h)
    assert said_of_points(lines) == [] and any(line.startswith("TOTAL") for line in lines)


def test_the_guest_list_and_every_figure_are_what_they_were():
    h = spending()
    lindas(h)
    before = (h.check("w-1"), guest(guests(h), LINDA), h.report())
    on_the_bill(h)
    bill(h)
    assert (h.check("w-1"), guest(guests(h), LINDA), h.report()) == before


# --- in PostgreSQL -----------------------------------------------------------------------------------------------


@pytest.mark.skipif(not DSN, reason="set POS_TEST_DATABASE_URL to run against PostgreSQL")
def test_the_bill_says_points_read_from_postgres_too():
    import psycopg

    with psycopg.connect(DSN, autocommit=True) as conn:
        conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")
    h = Hub(now=at(18, day=10), postgres=DSN)
    try:
        save(h, per_dollar="1", worth="10", on_bill=True)
        another(h, "l1", at(18, day=10), GTC, (EGGROLL, 2))  # 20.95: 20 points
        close(h, "l1")
        h.now = at(21)
        lindas(h)
        assert said_of_points(bill(h)) == [
            "Linda has 20 points",
            "worth $2.00 off a check",
            "This check earns 17 more points",
        ]
        spend(h, "w-1", 15)
        assert said_of_points(bill(h))[-3:] == [
            "Linda has 5 points left",
            "worth $0.50 off a check",
            "This check earns 15 more points",
        ]
    finally:
        h.store.close()
        with psycopg.connect(DSN, autocommit=True) as conn:
            conn.execute("DROP TABLE IF EXISTS ops, orders, schema_migrations")
