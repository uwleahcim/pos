"""What a ticket marks `CHG` and a kitchen screen CHANGED: a dish that is a change to one the kitchen has
(`pos.printing.reading.changes_of`, docs/printing.md, "A change, and a dish that only came late").

Until 2027-01-01 the mark stood on every dish rung in after its course had gone too: each drink of a tab's
second round, one more of a dish on the table, a table's entrees after its starters went with "Fire
everything". The cook had never had any of them, and the ticket told them to look for what it was before.

An order sent ahead of its time came onto the kitchen screens with the marks of whatever had changed before
that, and with the dishes that were taken off by then, where its paper has neither."""

from __future__ import annotations

from fastapi.testclient import TestClient

from pos.printing.reading import SOON_MS, changes_of
from pos.sync.oplog import OpStore, replay

from ..conftest import T0, make_op, servers_void
from ..orders.test_menu_orders import payload
from .test_bags import dishes, post, wait, words
from .test_held import CATERING, DAY, START, hub, release
from .test_other_stations import BEER, CHICKEN, ROLL, kitchen
from .test_paid_tickets import PHONE
from .test_screen import MINUTE, clocked, screen

TABLE = {"table": "12", "guests": 4, "order_type": "dine_in"}
TAB = {"tab": True, "customer_name": "Linda", "order_type": "dine_in"}
WOK_DISH = "左宗鸡 (Qt)"
BY = {"by": "Amy", "by_id": "s1"}


def rung(line_id: str, at: int, request: dict = CHICKEN, **more) -> dict:
    return payload(f"add-{line_id}", "add_line", at, line_id=line_id, item="?", request=request, **more)


def fire(op_id: str, at: int, course: str = "*") -> dict:
    return payload(op_id, "fire", at, course=course)


def changed_for(old: str, new: str, at: int, **more) -> list[dict]:
    """A dish changed the way a screen does it: the old one taken off, the changed one in its place."""
    off = payload(f"off-{old}", "void_line", at, line_id=old, reason="guest-changed-mind", **BY)
    return [off, rung(new, at + 1, replaces=old, **more)]


def marked(c: TestClient, station: str = "wok") -> list[str]:
    """The dishes the station's screen says CHANGED of, by line id."""
    return [line["line_id"] for ticket in screen(c, station)["tickets"] for line in ticket["lines"] if line["changed"]]


def seen(c: TestClient, station: str) -> list[str]:
    """Every dish on the station's screen by line id, with the mark it has."""
    lines = [line for ticket in screen(c, station)["tickets"] for line in ticket["lines"]]
    return [f"{line['line_id']}{' VOID' * line['void']}{' CHANGED' * line['changed']}" for line in lines]


def late(c: TestClient, line_id: str) -> bool:
    """Whether the check says of the dish that it was added after the fire."""
    return c.get("/orders/o1").json()["lines"][line_id]["modified_after_fire"]


# --- a dish that only came late is new to the cook --------------------------------------------------------


def test_the_next_round_of_a_tab_reads_like_the_first():
    c = kitchen("bar")
    first = [rung("L1", 1, BEER, qty=2), rung("L2", 2, BEER, note="no glass"), fire("f1", 5)]
    post(c, payload("open", "create", 0, **TAB), *first)
    again = [rung("L3", 20, BEER, qty=2), rung("L4", 21, BEER, note="no glass"), fire("f2", 25)]
    assert post(c, *again)["print_jobs"] == ["f2:bar"]
    assert dishes(c, "f1:bar") == dishes(c, "f2:bar") == ["2 x Tsingtao", "1 x Tsingtao"]
    assert words(c, "f2:bar")[0] == words(c, "f1:bar")[0] == "BAR"
    assert marked(c, "bar") == []
    # the check goes on saying it to whoever stands at the bar
    assert (late(c, "L1"), late(c, "L3")) == (False, True)


def test_a_dish_rung_in_after_its_course_went_is_new_to_the_cook():
    c = kitchen("wok")
    post(c, payload("open", "create", 0, **TABLE), rung("L1", 1, course="2"), fire("f1", 5, "2"))
    post(c, rung("L2", 20, course="2", qty=2), fire("f2", 25, "2"))
    assert dishes(c, "f2:wok") == [f"2 x {WOK_DISH}"] and marked(c) == [] and late(c, "L2")


def test_the_entrees_of_a_table_whose_starters_went_with_everything_are_new_to_the_cook():
    c = kitchen("wok", "sushi")
    post(c, payload("open", "create", 0, **TABLE), rung("L1", 1, ROLL, course="1"), fire("f1", 5))
    post(c, rung("L2", 20, course="2"), rung("L3", 21, ROLL, course="2"), fire("f2", 25))
    assert dishes(c, "f2:wok") == [f"1 x {WOK_DISH}"] and dishes(c, "f2:sushi") == ["1 x 加州卷"]
    assert marked(c, "wok") == marked(c, "sushi") == [] and late(c, "L2")


def test_one_more_of_a_dish_the_kitchen_has_is_one_more_to_make():
    c = kitchen("wok")
    post(c, payload("open", "create", 0, **TABLE), rung("L1", 1, course="2", qty=2), fire("f1", 5, "2"))
    post(c, rung("L2", 20, course="2", more_of="L1"), fire("f2", 25, "2"))
    # "CHG  1 x" beside the two it has would read as one in place of two
    assert dishes(c, "f2:wok") == [f"1 x {WOK_DISH}"] and marked(c) == [] and late(c, "L2")
    # the same from a screen that had not heard it was sent, and says how many there are to be
    # (`pos.orders.more`): the kitchen has two, and three more go to it
    post(c, payload("five", "set_line", 30, line_id="L1", qty=5), fire("f3", 35, "2"))
    assert dishes(c, "f3:wok") == [f"2 x {WOK_DISH}"] and marked(c) == []


def test_a_dish_changed_before_it_was_sent_is_new_to_the_cook_whatever_was_changed():
    c = kitchen("wok")
    post(c, payload("open", "create", 0, **TABLE), rung("L1", 1, course="2"), fire("f1", 5, "2"))
    # rung in late, and then its choices, its note and how many, all before the kitchen had it
    post(c, rung("L2", 20, course="2"))
    post(c, *changed_for("L2", "L3", 30, course="2"))
    post(c, payload("set", "set_line", 40, line_id="L3", qty=3, note="no onions"), fire("f2", 45, "2"))
    assert dishes(c, "f2:wok") == [f"3 x {WOK_DISH}"] and "no onions" in " ".join(words(c, "f2:wok"))
    assert marked(c) == [] and late(c, "L3")


def test_what_was_changed_while_an_order_waited_for_its_time_is_new_to_the_kitchen():
    clock = [T0 + 100]
    c = hub(clock)
    post(c, payload("open", "create", 0, **CATERING), rung("L1", 1), fire("f1", 5))
    post(c, payload("set", "set_line", 40, line_id="L1", qty=20, note="no onions"))
    clock[0] = START
    assert "f1:wok" in release(c)
    assert dishes(c, "f1:wok") == [f"20 x {WOK_DISH}"] and "no onions" in " ".join(words(c, "f1:wok"))


# --- a change to one it has -------------------------------------------------------------------------------


def test_a_dish_changed_after_it_was_sent_says_so_beside_the_one_it_takes_the_place_of():
    c = kitchen("wok", settings=servers_void())
    post(c, payload("open", "create", 0, **TABLE), rung("L1", 1, course="2"), fire("f1", 5, "2"))
    told = post(c, *changed_for("L1", "L2", 20, course="2", note="no onions"), fire("f2", 25, "2"))
    assert (told["refused"], told["print_jobs"]) == ([], ["off-L1:wok"])
    assert words(c, "off-L1:wok")[0] == "*** MODIFY *** WOK"
    assert dishes(c, "off-L1:wok") == [f"VOID 1 x {WOK_DISH}", f"CHG  1 x {WOK_DISH}"]
    assert marked(c) == ["L2"]  # and not the one that was taken off: that one says VOID


def test_a_changed_dish_that_is_sent_later_is_a_change_all_the_same():
    """Changed twice meanwhile, too: what stands on the check in the end takes the place of the one sent."""
    c = kitchen("wok", settings=servers_void())
    post(c, payload("open", "create", 0, **TABLE), rung("L1", 1, course="2"), fire("f1", 5, "2"))
    assert post(c, *changed_for("L1", "L2", 20, course="2"))["print_jobs"] == ["off-L1:wok"]
    assert dishes(c, "off-L1:wok") == [f"VOID 1 x {WOK_DISH}"]
    assert post(c, *changed_for("L2", "L3", 30, course="2"))["print_jobs"] == []  # the kitchen never had L2
    post(c, rung("L4", 40, course="2"), fire("f2", 45, "2"))
    assert dishes(c, "f2:wok") == [f"CHG  1 x {WOK_DISH}", f"1 x {WOK_DISH}"] and marked(c) == ["L3"]


def test_a_note_typed_on_a_dish_the_kitchen_has_is_a_change():
    c = kitchen("wok")
    note = {"note": "extra crispy"}
    both = [rung("L1", 1, course="2", seat=1, **note), rung("L2", 2, course="2", seat=1, **note)]
    post(c, payload("open", "create", 0, **TABLE), *both, fire("f1", 5, "2"))
    assert marked(c) == []
    post(c, payload("note", "set_line", 20, line_id="L1", note="no onions"))
    # another seat, another course and another place on the check are none: it is cooked the same
    post(c, payload("moved", "set_line", 30, line_id="L2", seat=2, course="3", rank=9.0))
    assert marked(c) == ["L1"]
    # the notice of an allergy told after they went lists them again, and says which was changed meanwhile
    assert post(c, payload("al", "allergy", 40, allergens=["peanut"]))["print_jobs"] == ["al:wok"]
    assert dishes(c, "al:wok") == [f"CHG  1 x {WOK_DISH} [s1]", f"1 x {WOK_DISH} [s2]"]


def test_a_quantity_changed_on_a_dish_the_kitchen_has_is_a_change():
    """Only a log from before the hub made more of a sent dish a dish of its own still says one."""
    ops = [
        make_op("add_line", at=1, line_id="L1", item="Tsingtao"),
        make_op("add_line", at=2, line_id="L2", item="Tsingtao"),
        make_op("set_line", at=3, line_id="L2", qty=2),
        make_op("fire", at=4),
        make_op("set_line", at=5, line_id="L1", qty=3),
    ]
    state = replay(ops)
    assert changes_of(state, state.ordered_lines()) == {"L1"}


def test_a_late_dish_is_a_change_once_it_is_changed_after_it_went_itself():
    c = kitchen("wok")
    post(c, payload("open", "create", 0, **TABLE), rung("L1", 1, course="2"), fire("f1", 5, "2"))
    post(c, rung("L2", 20, course="2"), fire("f2", 25, "2"))
    # put under another course and on a seat it is the dish it was
    post(c, payload("moved", "set_line", 30, line_id="L2", seat=2, course="3"))
    assert marked(c) == [] and late(c, "L2")
    post(c, payload("note", "set_line", 40, line_id="L2", note="no onions"))
    assert marked(c) == ["L2"]


def test_a_dish_that_came_from_another_check_is_changed_only_when_somebody_changes_it():
    c = kitchen("wok")
    post(c, payload("open", "create", 0, **TABLE), rung("L1", 1), fire("f1", 5))
    came = {"order_id": "o1", "line_id": "L1"}
    post(
        c,
        payload("open2", "create", 20, table="14", order_type="dine_in"),
        payload("add-M1", "add_line", 21, line_id="M1", item="?", **{"from": came}),
        order_id="o2",
    )
    post(c, payload("gone", "move_line", 22, line_id="L1", to={"order_id": "o2", "line_id": "M1"}))
    assert [line["line_id"] for ticket in screen(c, "wok")["tickets"] for line in ticket["lines"]] == ["M1"]
    assert marked(c) == []
    post(c, payload("note", "set_line", 30, line_id="M1", note="no onions"), order_id="o2")
    assert marked(c) == ["M1"]


def test_the_slip_that_says_which_bag_says_nothing_of_a_change_before_it():
    clock = [T0 + 100]
    c = hub(clock)
    post(c, payload("open", "create", 0, **PHONE), rung("L1", 1, seat=1), fire("f1", 5))
    post(c, payload("note", "set_line", 20, line_id="L1", note="no onions"))
    assert marked(c) == ["L1"]
    post(c, payload("bag", "set_line", 30, line_id="L1", seat=2))
    assert wait(c, clock) == ["bag:bags:takeout"]
    assert dishes(c, "bag:bags:takeout") == ["*BAG 2*", f"1 x {WOK_DISH}"]


def test_a_changed_dish_that_is_taken_off_says_void_and_no_more():
    c = kitchen("wok", settings=servers_void())
    post(c, payload("open", "create", 0, **TABLE), rung("L1", 1), fire("f1", 5))
    post(c, payload("note", "set_line", 20, line_id="L1", note="no onions"))
    assert marked(c) == ["L1"]
    post(c, payload("off", "void_line", 30, line_id="L1", reason="guest-changed-mind", **BY))
    assert dishes(c, "off:wok") == [f"VOID 1 x {WOK_DISH}"] and marked(c) == []


# --- an order sent ahead of its time ----------------------------------------------------------------------


def test_an_order_sent_ahead_comes_onto_the_screens_as_it_stands_at_its_time():
    clock = [T0 + 100]
    c = hub(clock, log=OpStore(physical=lambda: clock[0]), settings=servers_void())
    both = [rung("L3", 3, BEER), rung("L4", 4, BEER, qty=6)]
    # sent on Tuesday for Saturday, and on Wednesday the customer thinks again
    post(c, payload("open", "create", 0, **CATERING), rung("L1", 1), rung("L2", 2, ROLL), *both, fire("f1", 5))
    clock[0] = T0 + DAY
    post(c, payload("off", "void_line", DAY, line_id="L1", reason="guest-changed-mind", **BY))
    post(c, *changed_for("L3", "L5", DAY + 10, request=BEER, qty=2), fire("f2", DAY + 20))
    post(c, payload("note", "set_line", DAY + 30, line_id="L2", note="no wasabi"))
    clock[0] = START
    assert "f1:bar" in release(c)
    assert dishes(c, "f1:bar") == ["6 x Tsingtao", "2 x Tsingtao"]
    # the screens say what the paper says: no cook ever had the chicken, or the one beer
    assert (seen(c, "wok"), seen(c, "sushi"), seen(c, "bar")) == ([], ["L2"], ["L4", "L5"])
    assert seen(c, "takeout") == ["L2", "L4", "L5"]
    # they have it now, and whatever changes from here on is a change
    clock[0] = START + 5 * MINUTE
    now = clock[0] - T0
    post(c, payload("note2", "set_line", now, line_id="L2", note="no wasabi, no rice"))
    post(c, *changed_for("L5", "L6", now + 10, request=BEER, qty=3), fire("f3", now + 20))
    assert (seen(c, "sushi"), seen(c, "bar")) == (["L2 CHANGED"], ["L4", "L5 VOID", "L6 CHANGED"])


def test_the_time_an_order_was_sent_ahead_for_says_what_the_kitchen_had_of_it():
    due = START - SOON_MS
    clock = [T0 + 100]
    c = clocked(clock, settings=servers_void())  # (nothing prints here: its time alone brings it to the kitchen)
    four = [rung(f"L{n}", n) for n in (1, 2, 3, 4)]
    post(c, payload("open", "create", 0, **CATERING), *four, fire("f1", 5))
    for line_id, at in (("L1", due - 1), ("L2", due)):
        clock[0] = at
        off = payload(f"off-{line_id}", "void_line", at - T0, line_id=line_id, reason="guest-changed-mind", **BY)
        note = payload(f"note-{line_id}", "set_line", at - T0, line_id=f"L{int(line_id[1]) + 2}", note="mild")
        post(c, off, note)
    assert seen(c, "wok") == ["L2 VOID", "L3", "L4 CHANGED"]


def test_an_order_moved_to_a_later_time_comes_back_without_what_was_taken_off_meanwhile():
    clock = [T0 + 100]
    c = clocked(clock, settings=servers_void())
    soon = {**PHONE, "promised_at": T0 + 30 * MINUTE, "quoted_minutes": 30}
    post(c, payload("open", "create", 0, **soon), rung("L1", 1), rung("L2", 2), fire("f1", 5))
    post(c, payload("off", "void_line", 20, line_id="L1", reason="guest-changed-mind", **BY))
    assert seen(c, "wok") == ["L1 VOID", "L2"]  # the cook has both on the board, and is to leave one
    post(c, payload("later", "set_field", 30, promised_at=T0 + 180 * MINUTE))
    assert seen(c, "wok") == []
    clock[0] = T0 + 180 * MINUTE
    assert seen(c, "wok") == ["L2"]
