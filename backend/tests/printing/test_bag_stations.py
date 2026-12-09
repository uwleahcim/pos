"""A station that packs dishes together itself prints a ticket for each bag too (docs/bags.md): the takeout
station is where a to-go order's bags are packed, but a sushi bar fills its own trays, and which roll goes in
which bag is the sushi bar's to know. The location lists such stations (`bag_stations` of the printers
setting). Their tickets list their own dishes under a bar for each bag, a ticket a bag, and they hear when
the bags of their dishes change. The other cooks' tickets stay as they are."""

from __future__ import annotations

from fastapi.testclient import TestClient

from pos.printing.printers import clean_printers
from pos.printing.service import Printer
from pos.settings import SettingStore

from ..conftest import T0
from ..orders.test_menu_orders import payload
from .test_bags import BAR_DISH, SUSHI_DISH, TABLE, WOK_DISH, dish, dishes, jobs, post, wait, words
from .test_held import hub
from .test_other_stations import BEER, CHICKEN, ROLL, kitchen
from .test_paid_tickets import PHONE
from .test_stations import manager


def packing(*stations: str) -> SettingStore:
    """A location whose `stations` print a ticket for each bag, besides the takeout station."""
    settings = SettingStore()
    settings.put("printers", {"printers": [], "takeout_station": "takeout", "bag_stations": list(stations)})
    return settings


def rolls_in_two_bags(c: TestClient, **more) -> dict:
    """A phone order sent in one go: a chicken and a roll in bag 1, a roll and a beer in bag 2."""
    return post(
        c,
        payload("open", "create", 0, **PHONE, **more),
        dish(1, CHICKEN, 1),
        dish(2, ROLL, 1),
        dish(3, ROLL, 2),
        dish(4, BEER, 2),
        payload("fire", "fire", 5, course="*"),
    )


def test_a_station_that_packs_by_bag_prints_a_ticket_for_each_bag():
    c = kitchen("wok", "sushi", "bar", "takeout", settings=packing("sushi"))
    told = rolls_in_two_bags(c, bag_names={"1": "Mom", "2": "Office"})
    assert told["refused"] == []
    # the sushi bar: a paper for each bag, with its own dishes alone
    assert told["print_jobs"] == [
        "fire:wok",
        "fire:sushi:bag1",
        "fire:sushi:bag2",
        "fire:bar",
        "fire:takeout:bag1",
        "fire:takeout:bag2",
    ]
    assert dishes(c, "fire:sushi:bag1") == ["*BAG 1  MOM*", f"1 x {SUSHI_DISH}"]
    assert dishes(c, "fire:sushi:bag2") == ["*BAG 2  OFFICE*", f"1 x {SUSHI_DISH}"]
    for nth, job in enumerate(("fire:sushi:bag1", "fire:sushi:bag2"), 1):
        said = words(c, job)
        assert f"Ticket {nth} of 2, one for each bag" in said and "#1  LINDA" in said, job
        # the money and what else goes in the bag are said where the bag is handed over, and only there
        assert not any("PAID" in line or "ALSO IN THE BAG" in line for line in said), job
        # one count on a paper: its bags. It names the other stations cooking like any cook's ticket
        assert not any(line.startswith("Ticket") and "bag" not in line for line in said), job
        assert "Also at: Wok, Bar" in said, job
    assert "Ticket 1 of 3" in words(c, "fire:wok")  # the other cooks' tickets count the stations as before
    # the other cooks' tickets are as they were: one a station, the bag marked after the dish
    assert dishes(c, "fire:wok") == [f"1 x {WOK_DISH} [BAG 1]"]
    assert dishes(c, "fire:bar") == [f"1 x {BAR_DISH} [BAG 2]"]
    # and the takeout station's are a ticket a bag with everything, as before
    assert dishes(c, "fire:takeout:bag1") == ["*BAG 1  MOM*", f"1 x {WOK_DISH}", f"1 x {SUSHI_DISH}"]
    # the print log says which bag each is for
    assert c.app.state.printing.paper("fire:sushi:bag2")[0].title == "#1 Linda, bag 2 (Office)"


def test_its_dishes_of_one_bag_alone_are_one_ticket_under_the_bags_bar():
    c = kitchen("wok", "sushi", "takeout", settings=packing("sushi"))
    told = post(
        c,
        payload("open", "create", 0, **PHONE),
        dish(1, CHICKEN, 1),
        dish(2, ROLL, 2),
        dish(3, ROLL, 2),
        payload("fire", "fire", 5, course="*"),
    )
    assert [job for job in told["print_jobs"] if ":sushi" in job] == ["fire:sushi"]
    assert dishes(c, "fire:sushi") == ["*BAG 2*", f"1 x {SUSHI_DISH}", f"1 x {SUSHI_DISH}"]
    assert not any("one for each bag" in line for line in words(c, "fire:sushi"))


def test_a_dish_of_its_in_no_bag_has_a_ticket_of_its_own():
    c = kitchen("sushi", "takeout", settings=packing("sushi"))
    told = post(
        c,
        payload("open", "create", 0, **PHONE),
        dish(1, ROLL, 1),
        dish(2, ROLL),
        payload("fire", "fire", 5, course="*"),
    )
    assert [job for job in told["print_jobs"] if ":sushi" in job] == ["fire:sushi:bag1", "fire:sushi:bag0"]
    assert dishes(c, "fire:sushi:bag0") == ["*ANY BAG*", f"1 x {SUSHI_DISH}"]


def test_an_order_in_no_bags_and_a_tables_order_print_there_as_before():
    c = kitchen("wok", "sushi", "takeout", settings=packing("sushi"))
    told = post(
        c, payload("open", "create", 0, **PHONE), dish(1, ROLL), dish(2, ROLL), payload("fire", "fire", 5, course="*")
    )
    assert [job for job in told["print_jobs"] if ":sushi" in job] == ["fire:sushi"]
    assert dishes(c, "fire:sushi") == [f"1 x {SUSHI_DISH}", f"1 x {SUSHI_DISH}"]
    # a table's dish is on a seat, at this station too
    table = post(
        c,
        payload("t-open", "create", 0, **TABLE),
        dish(11, ROLL, 1),
        dish(12, ROLL, 2),
        payload("t-fire", "fire", 15, course="*"),
        order_id="o2",
    )
    assert table["print_jobs"] == ["t-fire:sushi"]
    assert dishes(c, "t-fire:sushi") == [f"1 x {SUSHI_DISH} [s1]", f"1 x {SUSHI_DISH} [s2]"]


def test_a_location_that_lists_no_station_prints_the_cooks_tickets_as_before():
    c = kitchen("wok", "sushi", "bar", "takeout")
    told = rolls_in_two_bags(c)
    assert [job for job in told["print_jobs"] if ":sushi" in job] == ["fire:sushi"]
    assert dishes(c, "fire:sushi") == [f"1 x {SUSHI_DISH} [BAG 1]", f"1 x {SUSHI_DISH} [BAG 2]"]


def test_a_ticket_shared_with_such_a_station_is_cut_by_bag_once_it_has_one_of_its_dishes():
    # one printer, one ticket for the wok and the sushi bar together
    line = Printer("wok", "10.0.0.1", id="line", stations=("wok", "sushi"))
    c = kitchen(line, "bar", "takeout", settings=packing("sushi"))
    told = rolls_in_two_bags(c)
    assert [job for job in told["print_jobs"] if job.startswith("fire:line")] == ["fire:line:bag1", "fire:line:bag2"]
    assert dishes(c, "fire:line:bag1") == ["*BAG 1*", f"1 x {WOK_DISH}", f"1 x {SUSHI_DISH}"]
    # with nothing of the sushi bar's on it, it is the wok's ticket as it always was
    later = post(c, dish(8, CHICKEN, 1), dish(9, CHICKEN, 2), payload("fire2", "fire", 20, course="*"))
    assert [job for job in later["print_jobs"] if job.startswith("fire2:line")] == ["fire2:line"]


def test_its_dish_changing_bags_tells_it_as_well_as_the_takeout_station():
    clock = [T0 + 100]
    c = hub(clock, settings=packing("sushi"))
    rolls_in_two_bags(c, bag_names={"1": "Mom", "2": "Office"})
    before = jobs(c)
    post(c, payload("m1", "set_line", 10, line_id="L2", seat=2))  # the roll of bag 1 goes in bag 2
    assert wait(c, clock) == ["m1:bags:sushi", "m1:bags:takeout"]
    assert jobs(c) == [*before, "m1:bags:sushi", "m1:bags:takeout"]  # the wok and the bar hear nothing
    slip = words(c, "m1:bags:sushi")
    assert slip[0] == "*** BAGS CHANGED *** SUSHI BAR" and "#1  LINDA" in slip
    # its own dishes, by bag as they stand now
    assert dishes(c, "m1:bags:sushi") == ["*BAG 2  OFFICE*", f"1 x {SUSHI_DISH}", f"1 x {SUSHI_DISH}"]
    assert wait(c, clock) == []


def test_another_stations_dish_changing_bags_tells_the_takeout_station_alone():
    clock = [T0 + 100]
    c = hub(clock, settings=packing("sushi"))
    rolls_in_two_bags(c)
    post(c, payload("m1", "set_line", 10, line_id="L1", seat=2))  # the wok's chicken
    assert wait(c, clock) == ["m1:bags:takeout"]


def test_a_manager_lists_the_stations_and_an_older_screen_keeps_them():
    c = kitchen("wok", "sushi", "takeout")
    assert c.get("/settings/printers").json()["bag_stations"] == []  # always said, so a screen can offer it
    asked = {"printers": [], "takeout_station": "takeout", "bag_stations": ["sushi", "takeout", "sushi"]}
    saved = c.put("/settings/printers", headers=manager(c), json=asked).json()
    # each once, and never the takeout station: it prints a ticket for each bag anyway
    assert saved["bag_stations"] == ["sushi"]
    assert c.get("/settings/printers").json()["bag_stations"] == ["sushi"]
    # the next ticket prints by it
    told = post(
        c,
        payload("open", "create", 0, **PHONE),
        dish(1, ROLL, 1),
        dish(2, ROLL, 2),
        payload("fire", "fire", 5, course="*"),
    )
    assert [job for job in told["print_jobs"] if ":sushi" in job] == ["fire:sushi:bag1", "fire:sushi:bag2"]
    # an app not rebuilt yet saves the printers without the list: what was set stays
    older = c.put("/settings/printers", headers=manager(c), json={"printers": [], "takeout_station": "takeout"})
    assert older.json()["bag_stations"] == ["sushi"]
    # an empty list takes them all off
    none = c.put("/settings/printers", headers=manager(c), json={**asked, "bag_stations": []}).json()
    assert none["bag_stations"] == []
    bad = c.put("/settings/printers", headers=manager(c), json={**asked, "bag_stations": ["no such station!"]})
    assert bad.status_code == 422 and "ticket for each bag" in bad.json()["detail"]["message"]
    assert c.put("/settings/printers", json=asked).status_code in (401, 403)  # a manager's to say


def test_the_setting_is_cleaned():
    cleaned = clean_printers({"printers": [], "takeout_station": "expo", "bag_stations": ["sushi", "expo"]})
    assert cleaned["bag_stations"] == ["sushi"]
    assert clean_printers({"printers": []})["bag_stations"] == []
