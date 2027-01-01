"""The bags of a to-go order: one order that leaves in several bags, each dish rung into its bag the way a
table's dish is rung on a seat, and a bag named when somebody wants ("Mom", "Office"). The takeout station's
ticket, the pack sheet and the labels say which dish goes in which bag; the cooks' tickets only mark it.
Changing bags after the order was sent tells the takeout station alone. It stays one order all through."""

from __future__ import annotations

from fastapi.testclient import TestClient

from pos.orders.bags import BAGS_MOST, NAME_MAX, bag_names, bag_title, bags_of, by_bag, in_bags, names_ops
from pos.orders.history import history
from pos.printing.service import BAGS_SETTLE_MS
from pos.sync.hlc import HLC
from pos.sync.oplog import Op, replay

from ..conftest import T0, servers_void
from ..orders.test_menu_orders import payload
from .test_held import HOUR, hub
from .test_other_stations import BEER, CHICKEN, ROLL, kitchen
from .test_paid_tickets import PHONE

WOK_DISH, SUSHI_DISH, BAR_DISH = "左宗鸡 (Qt)", "加州卷", "Tsingtao"
TAKEOUT = ["fire:takeout:bag1", "fire:takeout:bag2", "fire:takeout:bag0"]
"""The takeout station's tickets of `in_two_bags`: one for each bag, and one for the dish in none."""
TABLE = {"table": "12", "order_type": "dine_in"}


def post(c: TestClient, *ops: dict, order_id: str = "o1") -> dict:
    told = c.post(f"/orders/{order_id}/ops", json=[{**op, "order_id": order_id} for op in ops])
    assert told.status_code == 202, told.text
    return told.json()


def dish(n: int, request: dict, bag: int | None = None, **more) -> dict:
    """Dish `n` rung in, in `bag` when one is said."""
    seat = {} if bag is None else {"seat": bag}
    return payload(f"a{n}", "add_line", n, line_id=f"L{n}", item="?", request=request, **seat, **more)


def in_two_bags(c: TestClient, **names) -> dict:
    """A phone order sent in one go: a chicken in bag 1, a roll and a beer in bag 2, and a chicken in no bag."""
    named = {"bag_names": names["bag_names"]} if names else {}
    return post(
        c,
        payload("open", "create", 0, **PHONE, **named),
        dish(1, CHICKEN, 1),
        dish(2, ROLL, 2),
        dish(3, BEER, 2),
        dish(4, CHICKEN),
        payload("fire", "fire", 5, course="*"),
    )


def paper(c: TestClient, job_id: str) -> list[dict]:
    """A print as the log wrote it down: its lines, each with how it is printed."""
    found = c.app.state.printing.paper(job_id)
    assert found is not None, f"no print {job_id}"
    return [step for page in found[1] for step in page if step["k"] == "line"]


def words(c: TestClient, job_id: str) -> list[str]:
    return [step["text"] for step in paper(c, job_id)]


def dishes(c: TestClient, job_id: str) -> list[str]:
    """The bars and the dishes of a ticket, in the order they print: a bar in capitals between stars."""
    out = []
    for step in paper(c, job_id):
        text = step["text"]
        if step.get("invert") and (text.startswith("BAG ") or text == "ANY BAG"):
            out.append(f"*{text}*")
        elif " x " in text and step.get("big"):
            out.append(text.removeprefix("[ ] "))
    return out


def jobs(c: TestClient) -> list[str]:
    return [job.job_id for job in c.app.state.printing.store.all()]


def wait(c: TestClient, clock: list[int], ms: int = BAGS_SETTLE_MS) -> list[str]:
    """That long goes by, and the hub's loop comes round: the prints it makes then."""
    clock[0] += ms
    return [job.job_id for job in c.app.state.printing.release_due()]


# --- on the tickets -----------------------------------------------------------------------------------


def test_the_takeout_station_prints_a_ticket_for_each_bag():
    c = kitchen("wok", "sushi", "bar", "takeout")
    told = in_two_bags(c, bag_names={"1": "Mom", "2": "Office"})
    assert told["refused"] == []
    # a paper of its own for each bag, the dishes in no bag last, and none that lists them all
    assert [job for job in jobs(c) if ":takeout" in job] == TAKEOUT
    assert told["print_jobs"] == ["fire:wok", "fire:sushi", "fire:bar", *TAKEOUT]
    assert dishes(c, "fire:takeout:bag1") == ["*BAG 1  MOM*", f"1 x {WOK_DISH}"]
    assert dishes(c, "fire:takeout:bag2") == ["*BAG 2  OFFICE*", f"1 x {SUSHI_DISH}", f"1 x {BAR_DISH}"]
    # the dish nobody put in a bag has a ticket too, and it says so
    assert dishes(c, "fire:takeout:bag0") == ["*ANY BAG*", f"1 x {WOK_DISH}"]
    # a bar is as big as a dish and white on black: which bag is read before what goes in it
    (bar, *_) = [step for step in paper(c, "fire:takeout:bag1") if step["text"] == "BAG 1  MOM"]
    assert bar.get("big") and bar.get("invert") and bar.get("center")
    # each says which of the tickets it is, under its bar, and whose order: nobody packs from one alone
    for nth, job in enumerate(TAKEOUT, 1):
        said = words(c, job)
        assert f"Ticket {nth} of 3, one for each bag" in said, job
        assert "#1  LINDA" in said, job


def test_the_print_log_says_which_bag_a_ticket_is_for():
    c = kitchen("wok", "takeout")
    in_two_bags(c, bag_names={"2": "Office"})

    def title(job_id: str) -> str:
        found = c.app.state.printing.paper(job_id)
        assert found is not None, f"no print {job_id}"
        return found[0].title

    assert title("fire:takeout:bag1") == "#1 Linda, bag 1"
    assert title("fire:takeout:bag2") == "#1 Linda, bag 2 (Office)"
    assert title("fire:takeout:bag0") == "#1 Linda, any bag"
    assert title("fire:wok") == "#1 Linda"


def test_dishes_of_one_bag_alone_are_one_ticket_as_before():
    c = kitchen("wok", "takeout")
    post(
        c,
        payload("open", "create", 0, **PHONE, bag_names={"2": "Office"}),
        dish(1, CHICKEN, 2),
        dish(2, BEER, 2),
        payload("fire", "fire", 5, course="*"),
    )
    assert jobs(c) == ["fire:wok", "fire:takeout"]
    assert dishes(c, "fire:takeout") == ["*BAG 2  OFFICE*", f"1 x {WOK_DISH}", f"1 x {BAR_DISH}"]
    assert not any(line.startswith("Ticket ") for line in words(c, "fire:takeout"))


def test_a_cooks_ticket_keeps_its_dishes_as_they_come_and_marks_the_bag():
    c = kitchen("wok", "sushi", "bar", "takeout")
    in_two_bags(c, bag_names={"1": "Mom"})
    assert dishes(c, "fire:wok") == [f"1 x {WOK_DISH} [BAG 1]", f"1 x {WOK_DISH}"]
    assert dishes(c, "fire:sushi") == [f"1 x {SUSHI_DISH} [BAG 2]"]
    assert dishes(c, "fire:bar") == [f"1 x {BAR_DISH} [BAG 2]"]
    # no bar on a cook's ticket, named bag or not, and never a seat
    assert not any("BAG 1  MOM" in line or "[s" in line for line in words(c, "fire:wok"))


def money(c: TestClient, job_id: str) -> list[str]:
    """What a ticket says about the money, as it prints: the words, and the smaller line under them."""
    said = ("PAID", "NOT PAID", "NOTHING TO PAY", "for the whole order", "for this bag's check")
    return [text for text in words(c, job_id) if text.startswith(said)]


def test_each_bags_ticket_says_the_orders_money_and_that_it_is_the_whole_orders():
    c = kitchen("wok", "sushi", "bar", "takeout")
    in_two_bags(c)
    owed = c.get("/orders/o1/check").json()["due"]
    assert float(owed) > 0
    # one payment for the order: three tickets that say NOT PAID must not read as three sums to collect
    for job in TAKEOUT:
        assert money(c, job) == [f"NOT PAID  ${owed}", "for the whole order"], job
    assert money(c, "fire:wok") == []  # never on a cook's ticket


def test_an_order_paid_first_says_paid_on_every_bags_ticket():
    c = kitchen("wok", "sushi", "bar", "takeout")
    post(c, payload("open", "create", 0, **PHONE), dish(1, CHICKEN, 1), dish(2, ROLL, 2))
    owed = c.get("/orders/o1/check").json()["due"]
    post(
        c, payload("p1", "pay", 3, payment_id="p1", method="cash", amount=owed), payload("fire", "fire", 5, course="*")
    )
    assert money(c, "fire:takeout:bag1") == money(c, "fire:takeout:bag2") == ["PAID"]


def test_paid_a_check_a_bag_each_bags_ticket_says_its_own_check():
    c = kitchen("wok", "sushi", "bar", "takeout")
    post(
        c,
        payload("open", "create", 0, **PHONE),
        dish(1, CHICKEN, 1),
        dish(2, ROLL, 2),
        dish(3, BEER, 2),
        dish(4, CHICKEN),  # in no bag: shared by the two checks
        payload("split", "set_field", 5, split={"by": "seat"}),
    )
    check = c.get("/orders/o1/check").json()
    owed = {part["check"]: part["due"] for part in check["checks"]}
    assert set(owed) == {1, 2} and owed[1] != owed[2]
    # bag 2 is paid at the counter before anything is cooked
    post(
        c,
        payload("p2", "pay", 6, payment_id="p2", method="cash", amount=owed[2], check=2),
        payload("fire", "fire", 7, course="*"),
    )
    assert money(c, "fire:takeout:bag1") == [f"NOT PAID  ${owed[1]}", "for this bag's check"]
    assert money(c, "fire:takeout:bag2") == ["PAID", "for this bag's check"]
    # the dish in no bag is on both checks: its ticket says nothing of the money
    assert money(c, "fire:takeout:bag0") == []


def test_a_void_prints_at_the_takeout_station_for_the_bags_it_touches():
    c = kitchen("wok", "bar", "takeout", settings=servers_void())
    in_two_bags(c)
    told = post(
        c,
        payload("v1", "void_line", 30, line_id="L1", reason="guest-changed-mind"),
        payload("v3", "void_line", 31, line_id="L3", reason="guest-changed-mind"),
    )
    assert told["refused"] == []
    assert [job for job in told["print_jobs"] if ":takeout" in job] == ["v1:takeout:bag1", "v1:takeout:bag2"]
    assert dishes(c, "v1:takeout:bag1") == ["*BAG 1*", f"VOID 1 x {WOK_DISH}"]
    assert dishes(c, "v1:takeout:bag2") == ["*BAG 2*", f"VOID 1 x {BAR_DISH}"]


def test_an_allergy_told_after_sending_is_one_notice_listing_the_dishes_by_bag():
    c = kitchen("wok", "bar", "takeout")
    in_two_bags(c)
    told = post(c, payload("al", "allergy", 30, note="no peanuts"))
    (notice,) = [job for job in told["print_jobs"] if ":takeout" in job]
    # a notice lists the dishes again on one paper: nobody packs from it
    assert [line for line in dishes(c, notice) if line.startswith("*")] == ["*BAG 1*", "*BAG 2*", "*ANY BAG*"]
    assert not any(line.startswith("Ticket ") for line in words(c, notice))


def test_a_bag_with_no_name_is_its_number():
    c = kitchen("wok", "takeout")
    in_two_bags(c)
    assert [dishes(c, job)[0] for job in TAKEOUT] == ["*BAG 1*", "*BAG 2*", "*ANY BAG*"]


def test_an_order_nobody_put_in_bags_prints_as_it_always_did():
    c = kitchen("wok", "takeout")
    post(
        c,
        # a name with no dish in its bag does not make it an order in bags
        payload("open", "create", 0, **PHONE, bag_names={"1": "Mom"}),
        dish(1, CHICKEN),
        dish(2, BEER),
        payload("fire", "fire", 5, course="*"),
    )
    for job in ("fire:wok", "fire:takeout"):
        assert not any("BAG" in line for line in words(c, job)), job
    assert dishes(c, "fire:takeout") == [f"1 x {WOK_DISH}", f"1 x {BAR_DISH}"]


def test_a_tables_dish_is_on_a_seat_as_before():
    c = kitchen("wok", "takeout")
    post(c, payload("open", "create", 0, **TABLE), dish(1, CHICKEN, 2), payload("fire", "fire", 5, course="*"))
    assert dishes(c, "fire:wok") == [f"1 x {WOK_DISH} [s2]"]
    # and a seat changed after the dish was sent is nothing to its cook, as a bag is not (test_seat_moves.py)
    post(c, payload("m1", "set_line", 10, line_id="L1", seat=3))
    line = c.get("/orders/o1").json()["lines"]["L1"]
    assert (line["seat"], line["modified_after_fire"]) == (3, False)
    assert jobs(c) == ["fire:wok"]  # no slip about bags for a table


def test_a_void_says_the_bag_the_dish_was_in():
    c = kitchen("wok", "takeout", settings=servers_void())
    post(c, payload("open", "create", 0, **PHONE), dish(1, CHICKEN, 2), payload("fire", "fire", 5, course="*"))
    told = post(c, payload("v1", "void_line", 10, line_id="L1", reason="guest-changed-mind"))
    assert told["refused"] == []
    # the only dish that was in a bag: its void still names the bag, never a seat
    assert dishes(c, "v1:wok") == [f"VOID 1 x {WOK_DISH} [BAG 2]"]
    assert dishes(c, "v1:takeout") == ["*BAG 2*", f"VOID 1 x {WOK_DISH}"]


def test_dishes_sent_later_say_their_bag_on_their_own_ticket():
    c = kitchen("wok", "bar", "takeout")
    in_two_bags(c)
    post(c, dish(8, BEER, 1), payload("fire2", "fire", 20, course="*"))
    # (and no CHG: it came late, and the kitchen never had it: test_what_is_a_change.py)
    assert dishes(c, "fire2:takeout") == ["*BAG 1*", f"1 x {BAR_DISH}"]
    assert dishes(c, "fire2:bar") == [f"1 x {BAR_DISH} [BAG 1]"]
    assert c.app.state.printing._bags_due == {}  # nothing about the earlier dishes changed


# --- changed after the order was sent -----------------------------------------------------------------


def test_a_sent_dish_that_changes_bags_tells_the_takeout_station_alone():
    clock = [T0 + 100]
    c = hub(clock)
    in_two_bags(c, bag_names={"1": "Mom", "2": "Office"})
    before = jobs(c)
    told = post(
        c, payload("m1", "set_line", 10, line_id="L1", seat=2), payload("m2", "set_line", 11, line_id="L4", seat=1)
    )
    # nothing yet: the slip waits until the bags have stood still for a moment
    assert told["print_jobs"] == [] and jobs(c) == before
    assert wait(c, clock) == ["m1:bags:takeout"]  # two dishes moved: one slip
    assert jobs(c) == [*before, "m1:bags:takeout"]  # the wok, the sushi bar and the bar hear nothing
    slip = words(c, "m1:bags:takeout")
    assert slip[0] == "*** BAGS CHANGED *** TAKEOUT" and "#1  LINDA" in slip
    assert "Pack the bags by this list:" in slip
    # every dish the kitchen has, by bag as it stands now
    assert dishes(c, "m1:bags:takeout") == [
        "*BAG 1  MOM*",
        f"1 x {WOK_DISH}",
        "*BAG 2  OFFICE*",
        f"1 x {WOK_DISH}",
        f"1 x {SUSHI_DISH}",
        f"1 x {BAR_DISH}",
    ]
    # nothing about the dishes changed: none is marked changed, on the slip or on the check
    assert not any(line.startswith("CHG") for line in slip)
    lines = c.get("/orders/o1").json()["lines"]
    assert [(lines[i]["seat"], lines[i]["modified_after_fire"]) for i in ("L1", "L4")] == [(2, False), (1, False)]
    # it is the money's and the bag question's ticket no more: only which bag
    assert not any("PAID" in line for line in slip)
    assert wait(c, clock) == []  # and it prints once


def test_dishes_moved_one_after_another_print_one_slip_when_they_stand_still():
    clock = [T0 + 100]
    c = hub(clock)
    in_two_bags(c)
    before = jobs(c)
    post(c, payload("m1", "set_line", 10, line_id="L1", seat=2))
    assert wait(c, clock, BAGS_SETTLE_MS - 5_000) == []
    post(c, payload("m2", "set_line", 11, line_id="L4", seat=1))  # another dish: the wait starts over
    assert wait(c, clock, BAGS_SETTLE_MS - 5_000) == []
    post(c, payload("n1", "set_field", 12, bag_names={"2": "Office"}))  # and a name
    assert wait(c, clock, BAGS_SETTLE_MS - 1) == []
    assert wait(c, clock, 1) == ["n1:bags:takeout"]
    assert jobs(c) == [*before, "n1:bags:takeout"]
    assert dishes(c, "n1:bags:takeout") == [
        "*BAG 1*",
        f"1 x {WOK_DISH}",
        "*BAG 2  OFFICE*",
        f"1 x {WOK_DISH}",
        f"1 x {SUSHI_DISH}",
        f"1 x {BAR_DISH}",
    ]


def test_a_dish_put_back_in_its_bag_prints_nothing():
    clock = [T0 + 100]
    c = hub(clock)
    in_two_bags(c, bag_names={"1": "Mom"})
    before = jobs(c)
    post(c, payload("m1", "set_line", 10, line_id="L1", seat=2))
    post(c, payload("n1", "set_field", 11, bag_names={"1": "Dad"}))
    post(c, payload("m2", "set_line", 12, line_id="L1", seat=1))
    post(c, payload("n2", "set_field", 13, bag_names={"1": "Mom"}))
    assert wait(c, clock) == [] and jobs(c) == before  # the ticket in the kitchen is right again


def test_an_order_that_left_or_was_voided_gets_no_slip():
    for n, gone in enumerate(
        (
            payload("g1", "set_field", 20, stage="picked_up"),
            payload("g1", "set_field", 20, stage="out"),
            payload("g1", "void_order", 20, reason="guest-changed-mind"),
        )
    ):
        clock = [T0 + 100]
        c = hub(clock, settings=servers_void())
        in_two_bags(c)
        post(c, payload("m1", "set_line", 10, line_id="L1", seat=2))
        assert post(c, gone)["refused"] == [], n
        assert not any(":bags:" in job for job in wait(c, clock)), n
        assert not any(":bags:" in job for job in jobs(c)), n


def test_a_dish_taken_out_of_every_bag_is_a_change_too():
    clock = [T0 + 100]
    c = hub(clock)
    post(c, payload("open", "create", 0, **PHONE), dish(1, CHICKEN, 2), payload("fire", "fire", 5, course="*"))
    post(c, payload("m1", "set_line", 10, line_id="L1", seat=None))
    assert wait(c, clock) == ["m1:bags:takeout"]
    assert dishes(c, "m1:bags:takeout") == ["*ANY BAG*", f"1 x {WOK_DISH}"]


def test_naming_a_bag_after_the_order_was_sent_prints_the_slip_once_it_holds_a_sent_dish():
    clock = [T0 + 100]
    c = hub(clock)
    in_two_bags(c)
    post(c, payload("n1", "set_field", 10, bag_names={"1": "Mom"}))
    assert wait(c, clock) == ["n1:bags:takeout"]
    assert "*BAG 1  MOM*" in dishes(c, "n1:bags:takeout")
    # the same name again changes nothing, and neither does a name for a bag with nothing sent in it
    post(c, payload("n2", "set_field", 11, bag_names={"1": "Mom"}))
    post(c, payload("n3", "set_field", 12, bag_names={"1": "Mom", "3": "Later"}))
    assert wait(c, clock) == []
    # the name taken off again is a change
    post(c, payload("n4", "set_field", 13, bag_names=None))
    assert wait(c, clock) == ["n4:bags:takeout"]
    assert c.get("/orders/o1").json()["fields"]["bag_names"] is None


def test_a_hub_with_nothing_to_read_the_order_from_later_prints_the_slip_at_once():
    c = kitchen("wok", "takeout")
    c.app.state.printing.state_of = None
    in_two_bags(c)
    told = post(c, payload("m1", "set_line", 10, line_id="L1", seat=2))
    assert told["print_jobs"] == ["m1:bags:takeout"]


def test_bags_changed_before_the_order_is_sent_print_nothing():
    c = kitchen("wok", "takeout")
    post(c, payload("open", "create", 0, **PHONE), dish(1, CHICKEN, 1), dish(2, BEER, 1))
    told = post(
        c,
        payload("m1", "set_line", 10, line_id="L2", seat=2),
        payload("n1", "set_field", 11, bag_names={"2": "Office"}),
    )
    assert told["print_jobs"] == [] and jobs(c) == []
    assert c.app.state.printing._bags_due == {}  # and nothing waits to
    # and the ticket then says it as it stands
    post(c, payload("fire", "fire", 20, course="*"))
    assert dishes(c, "fire:takeout:bag1") == ["*BAG 1*", f"1 x {WOK_DISH}"]
    assert dishes(c, "fire:takeout:bag2") == ["*BAG 2  OFFICE*", f"1 x {BAR_DISH}"]


def test_a_dish_not_sent_yet_changes_bags_quietly_on_an_order_the_kitchen_has():
    c = kitchen("wok", "bar", "takeout")
    in_two_bags(c)
    post(c, dish(8, BEER, 1))  # rung in, not sent
    assert post(c, payload("m1", "set_line", 30, line_id="L8", seat=2))["print_jobs"] == []
    assert c.app.state.printing._bags_due == {}


def test_an_order_sent_ahead_of_its_time_says_its_bags_when_its_ticket_prints():
    clock = [T0 + 100]
    c = hub(clock)
    later = {**PHONE, "promised_at": T0 + 3 * HOUR, "for_later": True}
    post(c, payload("open", "create", 0, **later), dish(1, CHICKEN, 1), dish(2, BEER, 1))
    post(c, payload("fire", "fire", 5, course="*"))
    assert jobs(c) == []  # it waits for its time
    # bags changed while it waits: no slip, there is no ticket to be wrong
    assert post(c, payload("m1", "set_line", 10, line_id="L2", seat=2))["print_jobs"] == []
    assert wait(c, clock) == []
    clock[0] = T0 + 3 * HOUR
    c.app.state.printing.release_due()
    # a ticket for each bag, as the bags stand when its time comes
    first, second = [job for job in jobs(c) if ":takeout" in job]
    assert first.endswith(":takeout:bag1") and second.endswith(":takeout:bag2")
    assert dishes(c, first) == ["*BAG 1*", f"1 x {WOK_DISH}"]
    assert dishes(c, second) == ["*BAG 2*", f"1 x {BAR_DISH}"]


# --- the pack sheet and the labels --------------------------------------------------------------------


def test_the_pack_sheet_lists_the_dishes_by_bag_and_counts_the_bags():
    c = kitchen("wok", "sushi", "bar", "takeout")
    in_two_bags(c, bag_names={"2": "Office"})
    post(c, dish(8, BEER, 3))  # rung in after, and nobody sent it
    answer = c.post("/orders/o1/pack-sheet", json={})
    assert answer.status_code == 202, answer.text
    job = answer.json()["job_id"]
    assert dishes(c, job) == [
        "*BAG 1*",
        f"1 x {WOK_DISH}",
        "*BAG 2  OFFICE*",
        f"1 x {SUSHI_DISH}",
        f"1 x {BAR_DISH}",
        "*ANY BAG*",
        f"1 x {WOK_DISH}",
        # under NOT SENT TO THE KITCHEN, by bag as well
        "*BAG 3*",
        f"1 x {BAR_DISH}",
    ]
    said = words(c, job)
    assert said.index("NOT SENT TO THE KITCHEN") < said.index("BAG 3")
    assert "5 dishes to pack in 3 bags" in said
    assert not any("[s" in line for line in said)


def test_a_pack_sheet_of_an_order_in_no_bags_is_as_before():
    c = kitchen("wok", "bar", "takeout")
    post(
        c,
        payload("open", "create", 0, **PHONE),
        dish(1, CHICKEN),
        dish(2, BEER),
        payload("fire", "fire", 5, course="*"),
    )
    job = c.post("/orders/o1/pack-sheet", json={}).json()["job_id"]
    assert "2 dishes to pack" in words(c, job) and not any("BAG" in line for line in words(c, job))


def labels(c: TestClient, bags: int) -> list[list[str]]:
    """The labels asked for, each as its lines without the last (the order's id and the time)."""
    answer = c.post("/orders/o1/bag-labels", json={"bags": bags})
    assert answer.status_code == 202, answer.text
    found = c.app.state.printing.paper(answer.json()["job_id"])
    return [[step["text"] for step in page if step["k"] == "line"][:-1] for page in found[1]]


def test_a_label_for_each_bag_says_what_the_bag_is_called():
    c = kitchen("wok", "sushi", "bar", "takeout")
    in_two_bags(c, bag_names={"1": "Mom", "2": "Office"})
    assert labels(c, 2) == [["#1  LINDA", "BAG 1 OF 2", "MOM"], ["#1  LINDA", "BAG 2 OF 2", "OFFICE"]]
    # asked for another number, the labels are numbered and no more: a bag that took two has no one label
    assert labels(c, 3) == [["#1  LINDA", f"BAG {n} OF 3"] for n in (1, 2, 3)]
    assert labels(c, 1) == [["#1  LINDA", "BAG 1 OF 1"]]


def test_labels_of_an_order_in_no_bags_and_of_unnamed_bags_are_as_before():
    c = kitchen("wok", "takeout")
    in_two_bags(c)
    assert labels(c, 2) == [["#1  LINDA", "BAG 1 OF 2"], ["#1  LINDA", "BAG 2 OF 2"]]


# --- the names ----------------------------------------------------------------------------------------


def named(value: object, kind: str = "set_field", **more) -> tuple[list[Op], list[dict]]:
    op = Op("n1", "o1", HLC(T0, 0, "t1"), "t1", kind, {"bag_names": value, **more})
    return names_ops([op])


def test_names_are_tidied_before_they_are_stored():
    (op,), refused = named({"2": "  Office   desk ", 1: "Mom", "3": "", "4": None})
    assert refused == [] and op.data["bag_names"] == {"1": "Mom", "2": "Office desk"}
    # none left: the field is cleared
    (op,), refused = named({"1": " "})
    assert refused == [] and op.data["bag_names"] is None
    (op,), _ = named(None)
    assert op.data["bag_names"] is None


def test_names_the_hub_cannot_read_are_refused_and_the_rest_of_the_operation_goes_through():
    for bad in (
        "Mom",
        ["Mom"],
        {"0": "x"},
        {"x": "Mom"},
        {str(BAGS_MOST + 1): "x"},
        {"1": 5},
        {"1": "x" * (NAME_MAX + 1)},
    ):
        kept, refused = named(bad)
        assert kept == [] and refused[0]["error"] == "invalid_bag_names", bad
    (op,), refused = named("Mom", customer_name="Linda")
    assert refused[0]["op_id"] == "n1" and op.data == {"customer_name": "Linda"}
    # an order is opened all the same
    (op,), refused = named("Mom", kind="create")
    assert refused and op.data == {}
    # the longest name is taken whole
    (op,), refused = named({"1": "x" * NAME_MAX})
    assert refused == []


def test_the_hub_refuses_bad_names_at_the_door_and_keeps_the_good_ones():
    c = kitchen("wok", "takeout")
    post(c, payload("open", "create", 0, **PHONE))
    told = post(c, payload("n1", "set_field", 1, bag_names={"1": "x" * 40}))
    assert told["refused"][0]["error"] == "invalid_bag_names"
    assert "bag_names" not in c.get("/orders/o1").json()["fields"]
    assert post(c, payload("n2", "set_field", 2, bag_names={"2": " Office "}))["refused"] == []
    assert c.get("/orders/o1").json()["fields"]["bag_names"] == {"2": "Office"}


def test_reading_the_bags_of_an_order():
    def state(*ops: tuple[str, dict]):
        made = [Op(f"op{n}", "o1", HLC(T0 + n, 0, "t1"), "t1", kind, data) for n, (kind, data) in enumerate(ops)]
        return replay(made, "o1")

    to_go = state(
        ("create", {**PHONE, "bag_names": {"2": "Office", "9": 4, "x": "y"}}),
        ("add_line", {"line_id": "L1", "item": "a", "seat": 2}),
        ("add_line", {"line_id": "L2", "item": "b", "seat": 5}),
        ("add_line", {"line_id": "L3", "item": "c"}),
        ("add_line", {"line_id": "L4", "item": "d", "seat": 7}),
        ("void_line", {"line_id": "L4"}),
    )
    assert in_bags(to_go) and bags_of(to_go) == [2, 5]  # a dish taken off holds no bag
    assert bag_names(to_go.fields) == {}  # one thing unreadable: no names, rather than half of them
    assert bag_names({"bag_names": {"2": "Office", "1": " Mom "}}) == {2: "Office", 1: "Mom"}
    table = state(("create", TABLE), ("add_line", {"line_id": "L1", "item": "a", "seat": 2}))
    assert not in_bags(table) and bags_of(table) == []  # a seat is a seat there
    assert not in_bags(state(("create", PHONE), ("add_line", {"line_id": "L1", "item": "a"})))
    assert bag_title(2, {2: "Office"}) == "BAG 2  OFFICE" and bag_title(3, {}) == "BAG 3"
    assert bag_title(None, {}) == "ANY BAG"
    assert by_bag([("a", 2), ("b", None), ("c", 1), ("d", 2)], lambda row: row[1]) == [
        (1, [("c", 1)]),
        (2, [("a", 2), ("d", 2)]),
        (None, [("b", None)]),
    ]


# --- what else says it --------------------------------------------------------------------------------


def test_the_check_says_the_hub_knows_of_bags_and_the_order_stays_one():
    c = kitchen("wok", "sushi", "bar", "takeout")
    in_two_bags(c, bag_names={"1": "Mom"})
    check = c.get("/orders/o1/check").json()
    assert check["bags"] is True
    # one order, one number, one total: nothing of the money goes by bag
    assert [line["seat"] for line in check["lines"]] == [1, 2, 2, None]
    assert check.get("checks") in (None, [])
    order = c.get("/orders/o1").json()
    assert order["fields"]["order_no"] == 1 and order["fields"]["bag_names"] == {"1": "Mom"}


def test_an_allergy_told_for_a_bag_says_bag():
    c = kitchen("wok", "takeout")
    post(
        c,
        payload("open", "create", 0, **PHONE),
        dish(1, CHICKEN, 2),
        payload("al", "allergy", 2, seat=2, note="no peanuts"),
        payload("fire", "fire", 5, course="*"),
    )
    assert "Bag 2: no peanuts" in words(c, "fire:wok")
    assert not any(line.startswith("Seat ") for line in words(c, "fire:wok"))


def test_the_history_says_bag_where_a_table_says_seat():
    c = kitchen("wok", "takeout")
    in_two_bags(c)
    post(
        c,
        payload("m1", "set_line", 10, line_id="L1", seat=2),
        payload("n1", "set_field", 11, bag_names={"2": "Office"}),
        payload("al", "allergy", 12, seat=2, note="no peanuts"),
    )
    steps = history(c.app.state.store.for_order("o1"), "o1")
    added = [step for step in steps if step["what"] == "added"]
    assert [(step.get("bag"), step["seat"]) for step in added] == [(1, None), (2, None), (2, None), (None, None)]
    (changed,) = [step for step in steps if step["what"] == "changed"]
    assert changed["changes"] == [{"field": "bag", "was": 1, "now": 2}]
    (names,) = [step for step in steps if step["what"] == "bag_names"]
    assert (names["was"], names["now"]) == ({}, {"2": "Office"})
    (allergy,) = [step for step in steps if step["what"] == "allergy"]
    assert allergy["bag"] == 2 and allergy["seat"] is None
    # a table's history is as it was
    post(
        c,
        payload("open2", "create", 0, **TABLE),
        payload("b1", "add_line", 1, line_id="L1", item="?", request=CHICKEN, seat=2),
        order_id="o2",
    )
    (at_table,) = [step for step in history(c.app.state.store.for_order("o2"), "o2") if step["what"] == "added"]
    assert at_table["seat"] == 2 and "bag" not in at_table
