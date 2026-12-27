"""A made-up evening for a kitchen's screens: some hundreds of checks over four hours at three stations (the
wok, the sushi bar and the bar), a takeout counter that packs the to-go orders, and a pass.

It is made of chance with a seed, so it is the same evening every time it is asked for: tables that send one
course and then another, to-go orders for now and for later tonight, one for tomorrow, one moved to a later
time after it was sent, bar tabs rung in at the bar's own screen (which prints nothing at the bar), allergies,
notes, dishes voided after they were sent, dishes moved to another check, stations that mark what they made
(and take it back), the pass sending dishes out, checks closed, to-go orders marked ready and picked up. Some
of each is never marked, so it stays until it leaves by itself.

`tests/printing/test_kitchen_look.py` holds what a screen is answered through such an evening to what it was
answered before the answers were kept, to the letter. The script that measured what a look costs the hub
(audit of 2026-12-24, third batch, `w2-kitchen-look-cost-script.py.txt`) plays the same evening into a hub.
"""

from __future__ import annotations

import random
from collections.abc import Callable
from datetime import date
from typing import Any

from fastapi.testclient import TestClient

from pos.api.app import create_app
from pos.printing.held import HeldTickets
from pos.printing.printers import Printer, clean_ticket_skips
from pos.printing.screen import PASS
from pos.printing.service import PrintService
from pos.settings import DEFAULTS, SettingStore
from pos.sync.hlc import HLC

from ..conftest import T0
from .test_stations import menu_with_takeout

MINUTE = 60_000
HOUR = 60 * MINUTE
PRINTERS = ("wok", "sushi", "bar", "takeout")
"""A printer at each of the three stations and at the counter where the bags are packed."""
SCREENS: tuple[tuple[str, str], ...] = (
    ("/kitchen/screen", "wok"),
    ("/kitchen/screen", "sushi"),
    ("/kitchen/screen", "bar"),
    ("/kitchen/screen", "takeout"),
    ("/kitchen/screen", "sushi,wok"),
    ("/kitchen/pass", ""),
    ("/kitchen/pass", "wok"),
)
"""The screens of such a kitchen, as each asks the hub: the call and its stations."""

CHICKEN = {"variant_id": "GTC:quart", "entry_id": "dinner:87", "selections": []}  # the wok
SPICY = {**CHICKEN, "selections": [{"group_id": "spice", "option_id": "spice:extra"}]}  # and the counter
ROLL = {"variant_id": "CALROLL:roll"}  # the sushi bar
BEER = {"variant_id": "TSINGTAO:bottle"}  # the bar
FOOD = (CHICKEN, CHICKEN, SPICY, ROLL, ROLL, BEER)
DRINKS = (BEER, BEER, BEER, ROLL)
SERVERS = ("Amy", "Ben", "Holly")
GUESTS = ("Pat Example", "Sam Sample", "Lee Madeup", "Kim Nobody", "Ana Invented")
NOTES = ("no onions", "sauce on the side", "extra crispy", "cut in half")
ALLERGENS = ("peanut", "sesame", "egg", "soy")

Step = tuple[int, str, list[dict[str, Any]]]
"""One batch a screen sends: when (ms after `T0`), the order it is of, and its operations."""


def kitchen_hub(
    clock: list[int],
    *,
    store: Any,
    held: HeldTickets | None = None,
    settings: SettingStore | None = None,
    printers: tuple[str, ...] = PRINTERS,
) -> TestClient:
    """A hub whose clock the caller holds, with a printer at each station (their tickets kept, not sent).
    A server may void a sent dish, and the bar's own screen prints nothing at the bar."""
    settings = settings if settings is not None else SettingStore()
    settings.put("voids", {**DEFAULTS["voids"], "approval": "none"})
    settings.put("ticket_skips", clean_ticket_skips({"screens": [{"device": "bar1", "stations": ["bar"]}]}))
    made = [Printer(p, f"10.0.0.{n}", id=p) for n, p in enumerate(printers, 1)]
    service = PrintService(made, direct=False, now=lambda: clock[0], held=held)
    # (the day is said, so the orders' numbers do not go by the clock on the wall)
    day = lambda: date(2027, 1, 15)  # noqa: E731
    return TestClient(create_app(store, menu=menu_with_takeout(), printing=service, settings=settings, today=day))


class _Order:
    """One order of the evening being written: its operations get their ids and their stamps here."""

    def __init__(self, order_id: str, out: list[Step]) -> None:
        self.order_id, self._out, self._n = order_id, out, 0

    def at(self, when: int, device: str, *said: tuple[str, dict[str, Any]]) -> None:
        """These operations, sent in one batch from `device` at `when`."""
        ops = []
        for kind, data in said:
            self._n += 1
            ops.append(
                {
                    "op_id": f"{self.order_id}-{self._n}",
                    "order_id": self.order_id,
                    "hlc": str(HLC(T0 + when + len(ops), 0, device)),
                    "device": device,
                    "kind": kind,
                    "data": data,
                }
            )
        self._out.append((when, self.order_id, ops))


def _stations(dish: dict[str, Any], to_go: bool) -> list[str]:
    """Where a dish of the evening is made, and packed when it is to go."""
    cooked = {"GTC:quart": "wok", "CALROLL:roll": "sushi", "TSINGTAO:bottle": "bar"}[dish["variant_id"]]
    return [cooked, *(["takeout"] if to_go or dish.get("selections") else [])]


def evening(checks: int = 300, seed: int = 7, span_ms: int = 4 * HOUR) -> list[Step]:
    """The evening's batches in the order the hub gets them, the first of each check spread over `span_ms`."""
    rng = random.Random(seed)
    out: list[Step] = []

    def send(order: _Order, when: int, device: str, sent: int, dishes: list[dict[str, Any]], **each: Any) -> list[str]:
        """Rings these dishes in and sends them; their line ids."""
        said, lines = [], []
        for n, dish in enumerate(dishes, 1):
            line = f"L{sent}-{n}"
            more = dict(each)
            if rng.random() < 0.12:
                more["note"] = rng.choice(NOTES)
            if rng.random() < 0.2:
                more["qty"] = 2
            said.append(("add_line", {"line_id": line, "item": "?", "request": dish, **more}))
            lines.append(line)
        order.at(when, device, *said, ("fire", {"course": "*"}))
        return lines

    def cooked(order: _Order, when: int, dishes: list[dict[str, Any]], lines: list[str], to_go: bool) -> None:
        """What the kitchen says of one send from `when` on: most stations mark theirs, some take it back,
        the pass sends some out, and now and then a dish is voided while it cooks."""
        by_station: dict[str, list[str]] = {}
        for dish, line in zip(dishes, lines, strict=True):
            for station in _stations(dish, to_go):
                by_station.setdefault(station, []).append(line)
        if rng.random() < 0.07:
            reason = {"reason": "kitchen-error", "by": "Amy", "by_id": "s1"}
            order.at(when + rng.randrange(1, 6) * MINUTE, "t1", ("void_line", {"line_id": rng.choice(lines), **reason}))
        for station, theirs in sorted(by_station.items()):
            if rng.random() > 0.8:
                continue  # nobody at this station marks this one
            made = when + rng.randrange(4 * MINUTE, 20 * MINUTE)
            order.at(made, f"k-{station}", ("done", {"station": station, "line_ids": theirs}))
            if rng.random() < 0.04:
                back = {"station": station, "line_ids": theirs[:1], "done": False}
                order.at(made + MINUTE, f"k-{station}", ("done", back))
            if not to_go and rng.random() < 0.4:
                order.at(made + rng.randrange(1, 4) * MINUTE, "k-pass", ("done", {"station": PASS, "line_ids": theirs}))

    for i in range(checks):
        order = _Order(f"e{i + 1}", out)
        opened = span_ms * i // checks + rng.randrange(40_000)
        kind = rng.choices(("table", "to_go", "tab"), (58, 27, 15))[0]
        if kind == "table":
            device, guests = f"t{rng.randrange(1, 5)}", rng.randrange(1, 9)
            order.at(
                opened,
                device,
                (
                    "create",
                    {
                        "table": str(rng.randrange(1, 41)),
                        "order_type": "dine_in",
                        "server": rng.choice(SERVERS),
                        "guests": guests,
                    },
                ),
            )
            first = opened + rng.randrange(1, 4) * MINUTE
            if rng.random() < 0.12:
                told = {"seat": rng.randrange(1, guests + 1), "allergens": [rng.choice(ALLERGENS)], "note": ""}
                order.at(first - 1000, device, ("allergy", told))
            dishes = [rng.choice(FOOD) for _ in range(rng.randrange(2, 6))]
            seat = {"seat": rng.randrange(1, guests + 1)} if rng.random() < 0.7 else {}
            lines = send(order, first, device, 1, dishes, course=rng.choice(("1", "2")), **seat)
            cooked(order, first, dishes, lines, False)
            if rng.random() < 0.45:
                second = first + rng.randrange(10, 31) * MINUTE
                more = [rng.choice(FOOD) for _ in range(rng.randrange(1, 4))]
                cooked(order, second, more, send(order, second, device, 2, more, course="3"), False)
            elif rng.random() < 0.1:
                # one dish goes to a check of its own (a guest who pays apart), with what was made of it
                other = _Order(f"e{i + 1}b", out)
                moved = first + rng.randrange(2, 9) * MINUTE
                came = {"order_id": order.order_id, "line_id": lines[0]}
                other.at(
                    moved,
                    device,
                    ("create", {"table": str(rng.randrange(41, 60)), "order_type": "dine_in"}),
                    ("add_line", {"line_id": "M1", "item": "?", "from": came}),
                )
                to = {"order_id": other.order_id, "line_id": "M1"}
                order.at(moved + 500, device, ("move_line", {"line_id": lines[0], "to": to}))
            if rng.random() < 0.85:
                order.at(opened + rng.randrange(40, 81) * MINUTE, device, ("close", {}))
        elif kind == "to_go":
            device, quoted = f"t{rng.randrange(1, 5)}", rng.choice((15, 20, 30))
            wanted = opened + quoted * MINUTE
            chance = rng.random()
            if chance < 0.22:
                wanted = opened + rng.randrange(50, 151) * MINUTE  # for later tonight: its tickets wait
            elif chance < 0.25:
                wanted = opened + 26 * HOUR  # for tomorrow
            order.at(
                opened,
                device,
                (
                    "create",
                    {
                        "order_type": "takeout",
                        "channel": rng.choice(("phone", "counter")),
                        "customer_name": rng.choice(GUESTS),
                        "promised_at": T0 + wanted,
                        "quoted_minutes": quoted,
                    },
                ),
            )
            first = opened + rng.randrange(1, 4) * MINUTE
            dishes = [rng.choice(FOOD) for _ in range(rng.randrange(2, 7))]
            bag = {"seat": rng.randrange(1, 3)} if rng.random() < 0.3 else {}
            lines = send(order, first, device, 1, dishes, **bag)
            due = max(first, wanted - quoted * MINUTE)
            if rng.random() < 0.06:
                # she will come later: said after it was sent
                due = first + rng.randrange(60, 120) * MINUTE
                order.at(first + 2 * MINUTE, device, ("set_field", {"promised_at": T0 + due + quoted * MINUTE}))
            if rng.random() < 0.6:
                order.at(first + rng.randrange(1, 10) * MINUTE, device, ("close", {}))  # paid when it was taken
            cooked(order, due, dishes, lines, True)
            if rng.random() < 0.7:
                ready = due + rng.randrange(15, 31) * MINUTE
                order.at(ready, device, ("set_field", {"stage": "ready"}))
                if rng.random() < 0.6:
                    order.at(ready + rng.randrange(5, 21) * MINUTE, device, ("set_field", {"stage": "picked_up"}))
        else:
            device = rng.choice(("bar1", "bar1", "t3"))  # mostly rung in at the bar's own screen
            order.at(
                opened,
                device,
                ("create", {"tab": True, "order_type": "dine_in", "customer_name": rng.choice(GUESTS)}),
            )
            when = opened
            for round_ in range(1, rng.randrange(2, 5)):
                when += rng.randrange(1, 25) * MINUTE
                dishes = [rng.choice(DRINKS) for _ in range(rng.randrange(1, 4))]
                cooked(order, when, dishes, send(order, when, device, round_, dishes), False)
            if rng.random() < 0.7:
                order.at(when + rng.randrange(20, 61) * MINUTE, device, ("close", {}))
    out.sort(key=lambda step: step[0])  # (a stable sort: the batches of one moment stay as they were written)
    return out


def play(
    c: TestClient,
    clock: list[int],
    steps: list[Step],
    *,
    after: Callable[[int], None] | None = None,
) -> None:
    """Sends the evening to the hub behind `c`, the hub's clock at each batch's moment, and has the hub look
    for the tickets that are due, as its loop does every few seconds. `after` is called with the number of
    each batch once the hub has it."""
    for n, (when, order_id, ops) in enumerate(steps):
        clock[0] = max(clock[0], T0 + when + len(ops))
        sent = c.post(f"/orders/{order_id}/ops", json=ops)
        assert sent.status_code == 202 and sent.json()["refused"] == [], (order_id, ops, sent.text)
        c.app.state.printing.release_due()  # type: ignore[attr-defined]
        if after is not None:
            after(n)
