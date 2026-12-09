"""Sample papers for the editor's preview and for test prints (part of `pos.printing.layouts`).

`sample_for_profile` builds a realistic paper that fits a profile, or the scenario a manager picked in
the preview pane.
"""

from __future__ import annotations

from collections.abc import Mapping
from dataclasses import replace
from datetime import datetime, timedelta
from typing import Any

from ... import localtime
from ...restaurant import MADE_UP, Restaurant, carried_over
from ..bill import SAMPLE, Bill
from ..labels import BagLabels
from ..pack import PackSheet
from ..ticket import DEMO, Money, Ticket, TicketLine

# Sample papers for editor preview and test prints ----------------------------------------------------------


def sample_for_profile(
    profile: Mapping[str, Any],
    *,
    scenario: str | None = None,
    head: tuple[str, ...] = (),
    foot: tuple[str, ...] = ("Thank you!",),
    points: tuple[str, ...] = (),
    at: datetime | None = None,
    place: Restaurant | None = None,
) -> Ticket | Bill | PackSheet | BagLabels:
    """Builds a realistic sample paper matching `profile` (or `scenario` when the manager switches scenarios
    in the preview pane). A sample bill is headed with what the restaurant says of itself (`place`), or
    with the lines given (`head`); with neither, a made-up restaurant stands in (`MADE_UP`)."""
    now = at or localtime.now()
    dtype = str(profile.get("doc_type") or "ticket")
    said = profile.get("match")
    match: Mapping[str, Any] = said if isinstance(said, Mapping) else {}
    otypes = list(match.get("order_types") or ())

    if dtype == "ticket":
        kind_choice = scenario or (
            "delivery"
            if "delivery" in otypes
            else "bar"
            if "tab" in otypes
            else "takeout"
            if ("takeout" in otypes or match.get("bag_copy") is True)
            else "dine_in"
        )
        if kind_choice == "takeout":
            return Ticket(
                station="Takeout",
                kind="new",
                order_id="0193f2a7-sample-togo",
                ticket_no=148,
                table="",
                server="Amy",
                order_type="takeout",
                order_no=42,
                customer="Linda P.",
                channel="online",
                phone="(781) 555-0122",
                promised=now + timedelta(minutes=20),
                part=(1, 2),
                money=Money("NOT PAID  $38.45", owing=True),
                also_at=("Wok 1", "Sushi Bar"),
                allergies=("Order: Peanuts",),
                note="Please pack extra soy sauce on the side",
                bag=("2 x Chopsticks", "Napkins"),
                bags=(),
                total="38.45",
                subtotal="35.93",
                at=now,
                lines=(
                    TicketLine(1, "General Gao's Chicken (Qt)", ("Brown rice", "Extra spicy"), seat=1),
                    TicketLine(2, "Spicy Tuna Roll", ("No sesame",), note="cut in 8", seat=2),
                ),
            )
        if kind_choice == "delivery":
            return Ticket(
                station="Wok 1",
                kind="new",
                order_id="0193f2a7-sample-dlv",
                ticket_no=149,
                table="",
                server="Amy",
                order_type="delivery",
                order_no=88,
                customer="Marcus Chen",
                channel="phone",
                promised=now + timedelta(minutes=35),
                part=(1, 2),
                also_at=("Fryer",),
                allergies=("Order: Sesame",),
                note="Ring side buzzer, leave on porch",
                money=Money("PAID"),
                bag=("3 x Chopsticks", "Forks"),
                bags=(),
                address="74 Elm Street, Apt 3B, Winchester, MA 01890",
                phone="(781) 555-0148",
                delivery_note="Ring side buzzer",
                total="44.80",
                subtotal="41.87",
                at=now,
                lines=(
                    TicketLine(1, "Beef Lo Mein (Qt)", ("Less oil",), seat=1),
                    TicketLine(2, "Scallion Pancakes", ("Extra ginger soy",), note="extra crispy", seat=1),
                ),
            )
        if kind_choice == "bar":
            return Ticket(
                station="Bar",
                kind="new",
                order_id="0193f2a7-sample-bar",
                ticket_no=150,
                table="",
                tab=True,
                customer="Sam Rivera",
                server="Jordan",
                order_type="dine in",
                part=(1, 2),
                also_at=("Kitchen",),
                allergies=("Tab: Citrus",),
                note="Coaster on the side",
                total="34.00",
                subtotal="31.78",
                at=now,
                lines=(
                    TicketLine(2, "Lychee Martini", ("Up",), seat=1),
                    TicketLine(1, "Sapporo Draft (20oz)", note="chilled glass", seat=2),
                ),
            )
        return replace(
            DEMO,
            station="Wok 1",
            course="Entrees",
            part=(1, 2),
            also_at=("Sushi Bar",),
            allergies=("Seat 1: Peanuts",),
            note="Celebrating anniversary",
            phone="(781) 555-0148",
            total="62.50",
            subtotal="58.41",
            at=now,
        )

    if dtype == "bill":
        bill_choice = scenario or (
            "delivery"
            if "delivery" in otypes
            else "paid"
            if match.get("payment_state") == "paid"
            else "unpaid"
        )
        eff_place = place or (carried_over(head) if head else MADE_UP)
        eff_head = eff_place.head()
        eff_foot = foot or ("Thank you!",)
        eff_points = points or ("You earned 36 points today · Balance: 240 pts",)
        if bill_choice == "paid":
            return replace(
                SAMPLE,
                head=eff_head,
                place=eff_place,
                foot=eff_foot,
                note="Check 1 of 2",
                points=eff_points,
                paid=(("Paid card", "-36.22"),),
                due="0.00",
                is_paid=True,
                phone="(781) 555-0148",
                guests=4,
                at=now,
            )
        if bill_choice == "delivery":
            return Bill(
                order_id="0193f2a7-sample-dlv",
                where="Order #88",
                detail="Marcus Chen",
                who="Phone  Server Amy",
                note="Check 1 of 1",
                deliver=("74 Elm Street, Apt 3B, Winchester, MA 01890", "Phone (781) 555-0148", "Ring side buzzer"),
                lines=SAMPLE.lines,
                sums=(
                    ("Subtotal", "81.85"),
                    ("Manager comp, Peking Duck", "-48.00"),
                    ("Delivery fee", "4.00"),
                    ("Sales tax 7%", "2.37"),
                ),
                total="40.22",
                paid=(("Paid online", "-40.22"),),
                due="0.00",
                head=eff_head,
                place=eff_place,
                foot=eff_foot,
                points=eff_points,
                at=now,
                order_type="delivery",
                is_paid=True,
                subtotal="81.85",
                order_no=88,
                customer="Marcus Chen",
                server="Amy",
                address="74 Elm Street, Apt 3B, Winchester, MA 01890",
                phone="(781) 555-0148",
                delivery_note="Ring side buzzer",
                channel="Phone",
                discounts=(("Manager comp, Peking Duck", "-48.00"),),
                charges=(("Delivery fee", "4.00"),),
                taxes=(("Sales tax 7%", "2.37"),),
            )
        return replace(
            SAMPLE,
            head=eff_head,
            place=eff_place,
            foot=eff_foot,
            note="Check 1 of 2",
            points=eff_points,
            phone="(781) 555-0148",
            guests=4,
            at=now,
        )

    if dtype == "pack":
        return PackSheet(
            order_id="0193f2a7-sample-pack",
            order_no=54,
            customer="Harbor Tech Office",
            phone="(781) 555-0177",
            channel="catering",
            promised=now + timedelta(hours=2),
            guests=18,
            handover="delivery",
            address="500 Atlantic Ave, Floor 4, Boston, MA 02210",
            note="Set up by reception before 11:45",
            said="Call upon arrival at reception",
            allergies=("Bag 2: Tree nuts",),
            money=Money("PAID"),
            bag=("20 x Chopsticks", "20 x Plates & Napkins", "Serving tongs"),
            count=3,
            total="245.00",
            subtotal="228.97",
            at=now,
            lines=(
                TicketLine(2, "House Lo Mein Tray", ("Vegetable",), seat=1),
                TicketLine(1, "General Gao's Chicken Tray", ("Sauce on side",), note="extra serving spoon", seat=1),
                TicketLine(2, "Cucumber Salad Tray", seat=2),
            ),
        )

    return BagLabels(
        order_id="0193f2a7-sample-lbl",
        bags=2,
        order_no=42,
        customer="Linda P.",
        delivery=True,
        promised=now + timedelta(minutes=25),
        names=((1, "Hot food"), (2, "Sushi & cold")),
        address="74 Elm Street, Apt 3B, Winchester, MA 01890",
        phone="(781) 555-0148",
        total="38.45",
        subtotal="35.93",
        at=now,
    )
