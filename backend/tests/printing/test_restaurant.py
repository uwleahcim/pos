"""What the restaurant says of itself (its name, address, phone, fax, email, website and hours): typed once
under Location, printed by the papers, each a piece of a bill's layout by itself. A bill that was headed by
the lines typed under "The bill" prints as it did until the details are saved."""

from __future__ import annotations

import copy
from typing import Any

import pytest
from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.printing.bill import render_bill
from pos.printing.layouts import (
    FIELD_CATALOG,
    PLACEHOLDERS,
    RESTAURANT_DETAILS,
    clean_profile,
    is_standard_profile,
    render_bill_layout,
    render_paper_with_profile,
    sample_for_profile,
    standard_elements,
    upgraded_layouts,
)
from pos.printing.printers import Printer
from pos.printing.script import pages
from pos.printing.service import PrintService
from pos.printing.ticket import DEMO, SCRIPT
from pos.restaurant import (
    MADE_UP,
    PARTS,
    RESTAURANT_LINE_MAX,
    RESTAURANT_LINES_MAX,
    Restaurant,
    carried_over,
    clean_restaurant,
    restaurant_from,
)
from pos.settings import SettingStore
from pos.sync.oplog import OpStore

from ..conftest import T0
from .fake_printer import decode
from .test_other_stations import CHICKEN, kitchen, send
from .test_stations import manager, menu_with_takeout

WIDE = 48
SKY = {
    "name": "China Sky",
    "address": ["1 Main Street", "Winchester, MA 01890"],
    "phone": "(781) 555-0100",
    "fax": "(781) 555-0101",
    "email": "hello@chinasky.example",
    "website": "chinasky.example",
    "hours": ["Mon-Sat 11:30 AM - 9:30 PM", "Sun 12:00 PM - 9:00 PM"],
}


def named(location: str = "China Sky") -> TestClient:
    """A hub that was told its name, with one printer, its papers kept and not sent."""
    return TestClient(
        create_app(
            OpStore(physical=lambda: T0 + 100),
            menu=menu_with_takeout(),
            printing=PrintService([Printer("takeout", "10.0.0.1")], direct=False),
            settings=SettingStore(),
            location=location,
        )
    )


def printed(c: TestClient, answer: dict) -> list[str]:
    job = c.app.state.printing.store.get(answer["job_id"])
    return [line.rstrip() for line in decode(job.data).text]


def words(written: bytes) -> list[str]:
    """Every line of words on a paper written down step by step, the ones inside a row of columns too."""

    def of(steps: list[dict[str, Any]]) -> list[str]:
        out: list[str] = []
        for step in steps:
            if step.get("k") == "grid":
                for cell in step.get("cells") or ():
                    out += of(cell.get("steps") or [])
            elif isinstance(step.get("text"), str):
                out.append(step["text"])
        return out

    return [text for page in pages(written) for text in of(page)]


def old_bill(look: dict[str, Any] | None = None) -> dict[str, Any]:
    """The bill's profile as a hub saved it before the address and the phone number were fields of their
    own: one field held every line under the name."""
    elements = []
    for element in standard_elements("bill"):
        if element.get("field") == "restaurant_address":
            elements.append(
                {
                    "id": "field:restaurant_details",
                    "kind": "field",
                    "field": "restaurant_details",
                    "enabled": True,
                    "size": "normal",
                    "bold": False,
                    "invert": False,
                    "align": "center",
                    **(look or {}),
                }
            )
        elif element.get("field") not in RESTAURANT_DETAILS:
            elements.append(element)
    return {"id": "bill-default", "name": "Guest bill", "doc_type": "bill", "paper_width": "80mm", "elements": elements}


def field_of(profile: dict[str, Any], name: str) -> dict[str, Any]:
    return next(e for e in profile["elements"] if e.get("field") == name)


# --- the details themselves --------------------------------------------------------------------------------------


def test_the_details_are_checked_and_marked_saved():
    assert clean_restaurant({}) == {
        "name": "",
        "address": [],
        "phone": "",
        "fax": "",
        "email": "",
        "website": "",
        "hours": [],
        "saved": True,
    }
    cleaned = clean_restaurant(
        {
            "name": "  China   Sky\n",
            "address": ["", " 1 Main  Street ", "", "Winchester, MA", ""],
            "phone": "781.555.0100 ",
            "hours": ["Mon-Sat\t11:30 - 9:30"],
        }
    )
    assert cleaned["name"] == "China Sky"
    # a gap between two lines is kept; the ones at either end are dropped
    assert cleaned["address"] == ["1 Main Street", "", "Winchester, MA"]
    assert cleaned["phone"] == "781.555.0100"  # printed as it is typed
    assert cleaned["hours"] == ["Mon-Sat 11:30 - 9:30"]
    for bad in (
        {"name": 3},
        {"name": ["China Sky"]},
        {"phone": "x" * (RESTAURANT_LINE_MAX + 1)},
        {"address": "1 Main Street"},
        {"address": [1]},
        {"hours": ["x"] * (RESTAURANT_LINES_MAX + 1)},
        {"hours": ["x" * (RESTAURANT_LINE_MAX + 1)]},
    ):
        with pytest.raises(ValueError):
            clean_restaurant(bad)


def test_the_setting_reads_back_as_it_was_kept():
    place = restaurant_from(clean_restaurant(SKY))
    assert place.as_setting() == SKY and set(SKY) == set(PARTS)
    assert place.head() == ("China Sky", "1 Main Street", "Winchester, MA 01890", "(781) 555-0100")
    assert place.words()["restaurant_address"] == "1 Main Street, Winchester, MA 01890"
    assert place.words()["restaurant_hours"] == "Mon-Sat 11:30 AM - 9:30 PM\nSun 12:00 PM - 9:00 PM"
    assert not Restaurant() and Restaurant(fax="1") and Restaurant().head() == ()
    # a gap in the address is a gap on the paper, and nothing in a sentence
    assert Restaurant(address=("1 Main Street", "", "Winchester")).words()["restaurant_address"] == (
        "1 Main Street, Winchester"
    )


def test_the_lines_once_typed_at_the_top_of_the_bill_stand_in():
    was = carried_over(["China Sky", "1 Main Street", "", "(781) 555-0100"])
    assert was.name == "China Sky" and was.address == ("1 Main Street", "", "(781) 555-0100") and was.phone == ""
    # so the top of the bill is line for line what it was
    assert was.head() == ("China Sky", "1 Main Street", "", "(781) 555-0100")
    assert carried_over([], "China Sky") == Restaurant(name="China Sky")
    assert not carried_over([])


# --- the calls ---------------------------------------------------------------------------------------------------


def test_a_manager_types_the_details_once_and_the_bill_prints_them():
    c = named()
    send(c, "o1", CHICKEN)
    read = c.get("/settings/restaurant").json()
    # nothing typed yet: what the hub was told it is called, as the bill was headed
    assert read == {**clean_restaurant({"name": "China Sky"}), "saved": False}
    assert printed(c, c.post("/orders/o1/bill").json())[0].strip() == "China Sky"

    assert c.put("/settings/restaurant", json=SKY).status_code in (401, 403)  # a manager's to set
    saved = c.put("/settings/restaurant", json=SKY, headers=manager(c))
    assert saved.status_code == 200 and saved.json() == {**SKY, "saved": True}
    assert c.get("/settings/restaurant").json() == {**SKY, "saved": True}

    top = printed(c, c.post("/orders/o1/bill").json())
    # the name, the address and the phone number, a line each; the rest waits to be turned on in the layout
    assert top[:5] == ["China Sky", "1 Main Street", "Winchester, MA 01890", "(781) 555-0100", "-" * WIDE]
    assert not any("555-0101" in line or "chinasky.example" in line or "Mon-Sat" in line for line in top)

    # one detail sent by itself changes that one
    again = c.put("/settings/restaurant", json={"phone": ""}, headers=manager(c))
    assert again.json() == {**SKY, "phone": "", "saved": True}
    assert printed(c, c.post("/orders/o1/bill").json())[:4] == [
        "China Sky",
        "1 Main Street",
        "Winchester, MA 01890",
        "-" * WIDE,
    ]

    refused = c.put("/settings/restaurant", json={"name": "x" * (RESTAURANT_LINE_MAX + 1)}, headers=manager(c))
    assert refused.status_code == 422
    assert c.get("/settings/restaurant").json()["name"] == "China Sky"


def test_the_top_of_the_bill_carries_over_until_the_details_are_saved():
    c = named()
    send(c, "o1", CHICKEN)
    lines = {"header": ["China Sky Restaurant", "1 Main Street, Winchester", "", "(781) 555-0100"], "footer": []}
    assert c.put("/settings/bill", json=lines, headers=manager(c)).status_code == 200
    before = printed(c, c.post("/orders/o1/bill").json())
    assert before[:4] == ["China Sky Restaurant", "1 Main Street, Winchester", "(781) 555-0100", "-" * WIDE]

    read = c.get("/settings/restaurant").json()
    assert read["saved"] is False and read["name"] == "China Sky Restaurant"
    assert read["address"] == ["1 Main Street, Winchester", "", "(781) 555-0100"] and read["phone"] == ""

    # the first thing a manager saves keeps the rest of what was carried over
    saved = c.put("/settings/restaurant", json={"fax": "(781) 555-0101"}, headers=manager(c)).json()
    assert saved["saved"] is True and saved["name"] == "China Sky Restaurant" and saved["fax"] == "(781) 555-0101"
    assert saved["address"] == read["address"]
    assert printed(c, c.post("/orders/o1/bill").json())[:4] == before[:4]

    # from here on the details are what prints, whatever the old lines say
    assert c.put("/settings/bill", json={"header": ["Somewhere Else"]}, headers=manager(c)).status_code == 200
    assert printed(c, c.post("/orders/o1/bill").json())[:4] == before[:4]


def test_a_restaurant_that_says_nothing_of_itself_heads_no_bill():
    plain = kitchen("takeout")
    send(plain, "o1", CHICKEN)
    assert plain.get("/settings/restaurant").json() == {**clean_restaurant({}), "saved": False}
    assert printed(plain, plain.post("/orders/o1/bill").json())[0].startswith("Table 12")
    # an address with no name: nothing is printed big in the name's place
    said = {"address": ["1 Main Street"], "phone": "(781) 555-0100"}
    assert plain.put("/settings/restaurant", json=said, headers=manager(plain)).status_code == 200
    job = plain.app.state.printing.store.get(plain.post("/orders/o1/bill").json()["job_id"])
    paper = decode(job.data)
    assert [line.rstrip() for line in paper.text][:3] == ["1 Main Street", "(781) 555-0100", "-" * WIDE]
    assert render_bill(sample_for_profile({"doc_type": "bill"}, place=Restaurant(address=("1 Main Street",))))


def test_the_guest_display_greets_with_the_name_and_never_with_a_street():
    c = named()

    def head() -> list[str]:
        return c.get("/guest-display", params={"of": "mac1"}).json()["head"]

    assert head() == ["China Sky"]
    assert c.put("/settings/restaurant", json=SKY, headers=manager(c)).status_code == 200
    assert head() == ["China Sky", "1 Main Street", "Winchester, MA 01890", "(781) 555-0100"]
    # the name taken off: the first line of the address would pass for one
    assert c.put("/settings/restaurant", json={"name": ""}, headers=manager(c)).status_code == 200
    assert head() == []


# --- the pieces of a bill's layout -------------------------------------------------------------------------------


def test_the_address_and_the_phone_number_are_fields_of_their_own():
    bill = {f["field"]: f for f in FIELD_CATALOG["bill"]}
    assert "restaurant_details" not in bill
    assert list(RESTAURANT_DETAILS) == [name for name in bill if name.startswith("restaurant_")][1:]
    on = {name: bill[name].get("default_enabled", True) for name in ("restaurant_name", *RESTAURANT_DETAILS)}
    assert on == {
        "restaurant_name": True,
        "restaurant_address": True,
        "restaurant_phone": True,
        "restaurant_fax": False,
        "restaurant_email": False,
        "restaurant_website": False,
        "restaurant_hours": False,
    }
    # the other papers keep to the dishes: there the details are words a custom text asks for
    for other in ("ticket", "pack", "labels"):
        assert not any(f["field"].startswith("restaurant_") for f in FIELD_CATALOG[other])
    tokens = {p["token"] for p in PLACEHOLDERS}
    assert {"{location}", *(f"{{{name}}}" for name in RESTAURANT_DETAILS)} <= tokens


def test_each_detail_prints_where_the_layout_puts_it():
    place = restaurant_from(clean_restaurant(SKY))
    bill = sample_for_profile({"doc_type": "bill"}, place=place)
    profile = {"id": "b", "name": "B", "doc_type": "bill", "elements": copy.deepcopy(standard_elements("bill"))}
    for name in RESTAURANT_DETAILS:
        field_of(profile, name)["enabled"] = True
    # the phone number goes under the hours, and says what it is
    phone = field_of(profile, "restaurant_phone")
    profile["elements"].remove(phone)
    phone["options"] = {"show_label": True}
    profile["elements"].insert(profile["elements"].index(field_of(profile, "restaurant_hours")) + 1, phone)
    cleaned = clean_profile(profile, set())
    assert not is_standard_profile(cleaned)
    top = words(render_bill_layout(bill, cleaned, dialect=SCRIPT))[:9]
    assert top == [
        "China Sky",
        "1 Main Street",
        "Winchester, MA 01890",
        "Fax (781) 555-0101",
        "hello@chinasky.example",
        "chinasky.example",
        "Mon-Sat 11:30 AM - 9:30 PM",
        "Sun 12:00 PM - 9:00 PM",
        "Phone (781) 555-0100",
    ]

    # the address off and the fax number bare: the others stay where they were
    field_of(cleaned, "restaurant_address")["enabled"] = False
    field_of(cleaned, "restaurant_fax")["options"] = {"show_label": False}
    less = words(render_bill_layout(bill, clean_profile(cleaned, set()), dialect=SCRIPT))
    assert less[:3] == ["China Sky", "(781) 555-0101", "hello@chinasky.example"]
    assert "1 Main Street" not in less

    # a detail nobody typed leaves no empty line behind
    bare = sample_for_profile({"doc_type": "bill"}, place=Restaurant(name="China Sky", email="a@b.example"))
    assert words(render_bill_layout(bare, clean_profile(profile, set()), dialect=SCRIPT))[:2] == [
        "China Sky",
        "a@b.example",
    ]


def test_a_profile_saved_before_the_split_still_prints_as_it_did():
    # untouched: it is the standard profile still, and prints by the standard renderer, byte for byte
    stored = {"profiles": [old_bill()], "logos": []}
    now = upgraded_layouts(stored)
    assert is_standard_profile(now["profiles"][0])
    assert now["logos"] == [] and "restaurant_details" not in str(now)
    assert stored["profiles"][0]["elements"][1]["field"] == "restaurant_details"  # what was read is not changed
    assert is_standard_profile(clean_profile(old_bill(), set()))
    # nothing to bring up to date: handed back as it is
    fresh = {"profiles": [{"id": "b", "doc_type": "bill", "elements": standard_elements("bill")}], "logos": []}
    assert upgraded_layouts(fresh) is fresh

    # its look changed by a manager: the address and the phone number take its place and its look, and the
    # details a bill could not print before stay off
    custom = upgraded_layouts({"profiles": [old_bill({"size": "large", "bold": True, "align": "left"})], "logos": []})
    profile = custom["profiles"][0]
    assert not is_standard_profile(profile)
    order = [e.get("field") for e in profile["elements"][:8]]
    assert order == ["restaurant_name", *RESTAURANT_DETAILS, "header_rule"]
    for name in RESTAURANT_DETAILS:
        field = field_of(profile, name)
        assert (field["size"], field["bold"], field["align"]) == ("large", True, "left")
        assert field["enabled"] is (name in ("restaurant_address", "restaurant_phone"))

    # with the lines of the old top of the bill it says what it said, in the look it had
    head = ("China Sky", "1 Main Street", "(781) 555-0100")
    old = sample_for_profile({"doc_type": "bill"}, head=head)
    steps = [s for s in pages(render_bill_layout(old, profile, dialect=SCRIPT))[0] if s.get("text") in head]
    assert [s["text"] for s in steps] == list(head)
    assert all(s.get("big") and s.get("bold") and not s.get("center") for s in steps[1:])
    # and once the details are typed, the phone number stands under the address in that look
    typed = sample_for_profile({"doc_type": "bill"}, place=restaurant_from(clean_restaurant(SKY)))
    assert words(render_bill_layout(typed, profile, dialect=SCRIPT))[:4] == [
        "China Sky",
        "1 Main Street",
        "Winchester, MA 01890",
        "(781) 555-0100",
    ]

    # turned off by a manager: none of what took its place prints
    off = upgraded_layouts({"profiles": [old_bill({"enabled": False})], "logos": []})["profiles"][0]
    assert not any(field_of(off, name)["enabled"] for name in RESTAURANT_DETAILS)
    assert words(render_bill_layout(typed, off, dialect=SCRIPT))[:2][0] == "China Sky"
    assert "1 Main Street" not in words(render_bill_layout(typed, off, dialect=SCRIPT))


def test_a_hub_reads_its_old_profiles_as_todays_fields():
    settings = SettingStore()
    c = TestClient(
        create_app(
            OpStore(physical=lambda: T0 + 100),
            menu=menu_with_takeout(),
            printing=PrintService([Printer("takeout", "10.0.0.1")], direct=False),
            settings=settings,
            location="China Sky",
        )
    )
    # what the hub kept before the split: every profile as it was checked then, the bill's with the one field
    kept = c.get("/settings/print_layouts").json()["profiles"]
    for profile in kept:
        if profile["doc_type"] == "bill":
            profile["elements"] = old_bill({"bold": True})["elements"]
    settings.put("print_layouts", {"profiles": kept, "logos": []})
    read = c.get("/settings/print_layouts").json()
    bills = [p for p in read["profiles"] if p["doc_type"] == "bill"]
    assert len(bills) >= 2
    for bill in bills:
        fields = [e.get("field") for e in bill["elements"]]
        assert "restaurant_details" not in fields and fields[1:3] == ["restaurant_address", "restaurant_phone"]
        assert field_of(bill, "restaurant_address")["bold"] is True and not is_standard_profile(bill)
    assert all(is_standard_profile(p) for p in read["profiles"] if p["doc_type"] != "bill")
    # what the editor read saves back as it is
    saved = c.put("/settings/print_layouts", json={"profiles": read["profiles"]}, headers=manager(c))
    assert saved.status_code == 200 and saved.json()["profiles"] == read["profiles"]
    # and a bill prints by it
    send(c, "o1", CHICKEN)
    assert c.put("/settings/restaurant", json=SKY, headers=manager(c)).status_code == 200
    assert printed(c, c.post("/orders/o1/bill").json())[:4] == [
        "China Sky",
        "1 Main Street",
        "Winchester, MA 01890",
        "(781) 555-0100",
    ]


# --- samples and placeholders ------------------------------------------------------------------------------------


def test_a_sample_shows_the_restaurants_own_details_once_it_has_any():
    plain = kitchen("takeout")
    made_up = plain.get("/settings/print_layouts").json()["restaurant"]
    assert made_up == {**MADE_UP.as_setting(), "made_up": True}
    bill = next(p for p in plain.get("/settings/print_layouts").json()["profiles"] if p["id"] == "bill-default")
    shown = plain.post("/print/layouts/preview", json={"profile": bill}, headers=manager(plain)).json()
    top = [s["text"] for s in shown["pages"][0] if isinstance(s.get("text"), str)][:4]
    assert top == [MADE_UP.name, *MADE_UP.address, MADE_UP.phone]

    c = named()
    assert c.get("/settings/print_layouts").json()["restaurant"] == {
        **Restaurant(name="China Sky").as_setting(),
        "made_up": False,
    }
    assert c.put("/settings/restaurant", json=SKY, headers=manager(c)).status_code == 200
    assert c.get("/settings/print_layouts").json()["restaurant"] == {**SKY, "made_up": False}
    for name in ("restaurant_fax", "restaurant_hours"):
        field_of(bill, name)["enabled"] = True
    shown = c.post("/print/layouts/preview", json={"profile": bill}, headers=manager(c)).json()
    said = [s["text"] for s in shown["pages"][0] if isinstance(s.get("text"), str)]
    assert said[:7] == [
        "China Sky",
        "1 Main Street",
        "Winchester, MA 01890",
        "(781) 555-0100",
        "Fax (781) 555-0101",
        "Mon-Sat 11:30 AM - 9:30 PM",
        "Sun 12:00 PM - 9:00 PM",
    ]
    # the sample on paper says what the one on screen does
    sample = c.post("/print/layouts/sample", json={"profile": bill}, headers=manager(c))
    assert sample.status_code == 202
    assert printed(c, sample.json())[:5] == said[:5]


def test_any_paper_can_say_a_detail_in_a_custom_text():
    place = restaurant_from(clean_restaurant(SKY))
    ticket = {"id": "t", "name": "T", "doc_type": "ticket", "elements": copy.deepcopy(standard_elements("ticket"))}
    ticket["elements"].append(
        {"id": "call", "kind": "custom_text", "text": "{location}: call {restaurant_phone}, {restaurant_address}"}
    )
    ticket["elements"].append({"id": "open", "kind": "custom_text", "text": "{restaurant_hours}"})
    ticket["elements"].append(
        {"id": "site", "kind": "barcode_2d", "symbology": "qr", "data": "https://{restaurant_website}/menu"}
    )
    cleaned = clean_profile(ticket, set())
    written = render_paper_with_profile(DEMO, cleaned, dialect=SCRIPT, location="China Sky", place=place)
    said = words(written)
    assert "China Sky: call (781) 555-0100, 1 Main Street, Winchester, MA 01890" in said
    assert "Mon-Sat 11:30 AM - 9:30 PM" in said and "Sun 12:00 PM - 9:00 PM" in said  # a line each
    assert "https://chinasky.example/menu" in str(pages(written))
    # nothing typed: the words are left out, and the paper prints
    bare = words(render_paper_with_profile(DEMO, cleaned, dialect=SCRIPT, location="China Sky"))
    assert "China Sky: call ," in [text.strip() for text in bare]


def test_a_kitchen_ticket_reads_the_details_the_location_saved():
    c = named()
    assert c.put("/settings/restaurant", json=SKY, headers=manager(c)).status_code == 200
    layouts = c.get("/settings/print_layouts").json()
    ticket = next(p for p in layouts["profiles"] if p["id"] == "ticket-default")
    ticket["elements"].append({"id": "call", "kind": "custom_text", "text": "{location} {restaurant_phone}"})
    saved = c.put("/settings/print_layouts", json={"profiles": layouts["profiles"]}, headers=manager(c))
    assert saved.status_code == 200
    send(c, "o1", CHICKEN)
    [job] = [j for j in c.app.state.printing.store.all() if b"555-0100" in j.data] or [None]
    assert job is not None, "the ticket did not say the restaurant's phone number"
    assert "China Sky (781) 555-0100" in [line.strip() for line in decode(job.data).text]
