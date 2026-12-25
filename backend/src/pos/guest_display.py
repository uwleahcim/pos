"""The guest display: a screen turned to the customer that shows the order being rung up on the screen it is
linked to (docs/guest-display.md).

Two things make one. A screen where orders are taken says which order it has open (`Showing`), and the hub
turns that order into what a guest may read of it (`guest_view`): the bill, live. It is the same bill the
printer gets (`pos.printing.bill.bill_for`, from the check as the hub reckons it), so the screen facing the
guest says what the paper will say, to the cent, and no terminal adds anything up.

What is open on a screen is no part of an order and is written nowhere: it is kept in memory, as the screens
the hub hears from are (`pos.devices`). A hub that restarts knows of none until each screen says again, which
a screen does when it finds the hub again.

A display the room can read says less than the paper: no server, no address, no phone number, and of the name
on a to-go order or a bar tab only the first word, as the pickup board does. Whoever stands at the register
may not be whose order is open on it.

It also says two things the paper does not. It greets the guest by name (`greeting_name`, `host_view`): the
name tells them it is their order, and "welcome back" that they are known here. And, where the location
turned it on, it suggests a tip under the total (`tips_of`), worked out here like every other figure: a few
percentages of the check, or a few dollar amounts on a check so small that a percentage of it is cents. A
display may have tip rules of its own (`rules_for`).

The suggestions are amounts to read, unless the rules say the guest taps (`tip_tap`): then a tap on one puts
that tip on the check (`tip_ops`: a gratuity, like the tip of an online order, which staff can take off on
the register and the guest can change until the check is paid), and a "No tip" button (`no_tip`) puts the
suggestions away. No money moves: the tip is a line of the check, paid with the rest of it.
"""

from __future__ import annotations

import threading
import time
from collections.abc import Callable, Mapping
from decimal import Decimal, InvalidOperation
from typing import Any

from .money import ROUND_UP_STEPS, cents, read, round_ups, rule_of
from .printing.bill import Bill
from .sync.hlc import HLC
from .sync.oplog import Charge, Op, OrderState, in_words, is_tab

_TITLES = frozenset({"mr", "mrs", "ms", "miss", "mx", "dr", "prof", "sir", "madam"})
"""What stands before a name and is no name: "Mr. Wong" is greeted as Mr. Wong, not as Mr."""
_NO_NAMES = frozenset(
    {
        "walk", "walkin", "walk-in", "guest", "customer", "cash", "counter", "phone", "online", "web",
        "unknown", "none", "no", "na", "test", "to", "togo", "to-go", "pickup", "takeout", "take", "delivery",
        "order", "table", "bar", "tab", "doordash", "uber", "ubereats", "grubhub",
    }
)  # fmt: skip
"""What gets typed where a name goes when nobody gave one: nobody is greeted as "Walk" or "Guest"."""

DEVICE = "guest"
"""The device a tip tapped on a guest display is written as: the hub writes it, for whoever tapped."""
TIP_CODE = "guest_tip"
"""The code of a tip tapped on a guest display: no charge rule's, so any staff may take it off."""
TIP_NAME = "Tip"
TIP_BY = "Guest display"

QUIET_MS = 60_000
"""A screen the hub has not heard from for this long has nothing open as far as a guest display goes: its app
was closed, its battery died, it was carried out of reach. Every running app is heard from every fifteen
seconds (`pos.devices`), so a minute is four of those missed."""


class Showing:
    """Which order each screen has open, as the screens say it, and which one it had open before that (`left`):
    a display thanks the guest whose paid order was just left. Screens are told apart as `DevicesSeen` tells
    them: by name, whatever the case. `heard` answers when the hub last heard from a screen (ms), or None."""

    def __init__(
        self,
        heard: Callable[[str], int | None] | None = None,
        *,
        clock: Callable[[], float] = time.time,
        quiet_ms: int = QUIET_MS,
    ) -> None:
        self._heard = heard
        self._clock = clock
        self._quiet_ms = quiet_ms
        self._open: dict[str, tuple[str, int]] = {}  # screen -> (order, when it said so)
        self._left: dict[str, str] = {}  # screen -> the order it had open before
        self._lock = threading.Lock()

    def say(self, device: str, order_id: str | None) -> bool:
        """The screen has this order open now, or none. True when that is news."""
        name = device.strip().casefold()
        if not name:
            return False
        now_ms = int(self._clock() * 1000)
        with self._lock:
            had = self._open.get(name)
            if had is not None and had[0] != order_id:
                self._left[name] = had[0]
            if not order_id:
                self._open.pop(name, None)
                return had is not None
            self._open[name] = (order_id, now_ms)
            return had is None or had[0] != order_id

    def of(self, device: str) -> str | None:
        """The order the screen has open, or None: it has none, or it said so and then fell silent."""
        name = device.strip().casefold()
        with self._lock:
            had = self._open.get(name)
        if had is None:
            return None
        order_id, said_ms = had
        if self._heard is None:  # nobody to ask whether the screen is still there: its word stands
            return order_id
        return order_id if self._lately(max(said_ms, self._heard(device) or 0)) else None

    def left(self, device: str) -> str | None:
        """The order the screen had open before the one it has now, or before it had none: the one it left
        last. None for a screen that never left one."""
        with self._lock:
            return self._left.get(device.strip().casefold())

    def known(self, device: str) -> bool:
        """Whether the hub hears from this screen now: what a display says of the screen it is linked to."""
        heard_ms = self._heard(device) if self._heard is not None else None
        return heard_ms is not None and self._lately(heard_ms)

    def _lately(self, at_ms: int) -> bool:
        return int(self._clock() * 1000) - at_ms <= self._quiet_ms


def _a_name(word: str) -> bool:
    """Whether a word can be somebody's name: letters, in any script, with a hyphen, an apostrophe or a dot
    inside at most. "#12" and "T5" are not."""
    bare = word.replace("-", "").replace("'", "").replace("\u2019", "").replace(".", "")
    return bool(bare) and bare.isalpha() and bare.casefold() not in _NO_NAMES


def _as_written(word: str) -> str:
    """A name typed all in small letters or all in capitals, with its first letter large: "linda" and
    "LINDA" are Linda. One typed with care ("McKay", "DeShawn") stays as it is."""
    return word[:1].upper() + word[1:].lower() if word.islower() or (word.isupper() and len(word) > 1) else word


def greeting_name(name: Any) -> str:
    """What to call a guest on a screen the room can read: the first name ("Linda" of "Linda Chen"), or the
    title with the last name where they gave one ("Mr. Wong"). Empty where what was typed is no name
    ("Walk in", "Table 5", "#12"): better no name than a wrong one."""
    words = str(name or "").split()
    if not words:
        return ""
    if words[0].rstrip(".").casefold() in _TITLES:
        if len(words) < 2 or not _a_name(words[-1]):
            return ""
        title = words[0].rstrip(".")
        dot = "." if words[0].endswith(".") or title.casefold() in {"mr", "mrs", "ms", "mx", "dr", "prof"} else ""
        return f"{_as_written(title)}{dot} {_as_written(words[-1])}"
    return _as_written(words[0]) if _a_name(words[0]) else ""


def host_view(name: Any, *, back: bool = False) -> dict[str, Any] | None:
    """How a display greets the guest of an order: `name`, what to call them (may be empty), and `back`,
    whether they have been here before. None when there is neither: the display greets as it greets anyone."""
    called = greeting_name(name)
    return {"name": called, "back": bool(back)} if called or back else None


def rules_for(setting: Mapping[str, Any], device: str | None) -> Mapping[str, Any]:
    """The tip rules a display follows: its own where the location gave it some (`devices`, by the display's
    name whatever the case), the location's otherwise, and for a display that does not say its name."""
    own = (setting.get("devices") or {}).get(str(device or "").strip().casefold())
    return own if isinstance(own, Mapping) else setting


def tips_of(check: Mapping[str, Any], rules: Mapping[str, Any]) -> dict[str, Any] | None:
    """The tips a display suggests for a check, by the rules it follows (`rules_for`, of `guest_display` in
    `pos.settings`), or None: they suggest none, the check already carries a gratuity (a large party's, an
    online order's tip, the tip this guest tapped: nobody is asked twice), or there is nothing to tip on.

    `base` is what the percentages are of: `before_tax`, the food and drink less comps and discounts, or
    `after_tax`, the check's total. `of` is that amount, and each of `rows` a percentage with what it comes
    to, to the cent by the rule the check rounds by (its `cent_rule`, docs/rounding.md). Where `of` is under
    the rules' `small_under`, the rows are the rules' dollar amounts instead, each with `percent` null. After
    them come the rules' round-ups (`tip_round_ups`): each the tip that brings the check's total, with tax,
    up to the next whole dollar, $5 or $10 (`round_up`, the step; `to`, the total it comes to; see
    `pos.money.round_ups`), whatever `base` is, on a small check too; the other rows carry neither. `tap`
    says the guest taps one to put it on the check, and `no_tip` that a "No tip" button goes with them."""
    if not rules.get("tips"):
        return None
    if any(charge.get("gratuity") and read(charge.get("amount")) > 0 for charge in check.get("charges") or ()):
        return None
    base = str(rules.get("tip_base") or "before_tax")
    if base == "after_tax":
        of = read(check.get("total"))
    else:
        base, of = "before_tax", read(check.get("subtotal")) - read(check.get("discount_total"))
    if of <= 0:
        return None
    rule = rule_of(check.get("cent_rule"))
    dollars = [read(amount) for amount in rules.get("small_amounts") or ()]
    rows: list[dict[str, Any]]
    if of < read(rules.get("small_under")) and dollars:
        rows = [{"percent": None, "amount": f"{cents(amount, rule):,.2f}"} for amount in dollars]
    else:
        rows = [
            {"percent": int(percent), "amount": f"{cents(of * int(percent) / 100, rule):,.2f}"}
            for percent in rules.get("tip_percents") or ()
        ]
    rows += [
        {"percent": None, "round_up": step, "to": f"{to:,.2f}", "amount": f"{amount:,.2f}"}
        for step, to, amount in round_ups(read(check.get("total")), rules.get("tip_round_ups"))
    ]
    tap = bool(rules.get("tip_tap"))
    return {
        "base": base,
        "of": f"{cents(of, rule):,.2f}",
        "rows": rows,
        "tap": tap,
        "no_tip": tap and bool(rules.get("no_tip")),
    }


def _a_tip(charge: Charge) -> bool:
    """Whether a charge is a tip tapped on a guest display. By its id, not its code: where staff took one
    off and their word is replayed first, the charge is known by its id alone."""
    return charge.charge_id.startswith(f"{TIP_CODE}:")


def tip_tapped(state: OrderState) -> Charge | None:
    """The tip a guest tapped that is on the check now, or None."""
    return next((charge for charge in state.charges.values() if charge.active and _a_tip(charge)), None)


def offered(
    tips: Mapping[str, Any] | None, *, percent: int | None = None, amount: Any = None, round_up: int | None = None
) -> str | None:
    """What a tap on one of the tips suggested now puts on the check, as a plain amount ("9.06"), or None
    where that percentage, that dollar amount or that round-up (a step: 1, 5 or 10) is not one of them: a
    display only asks for what it shows."""
    if tips is None or not tips.get("tap"):
        return None
    for row in tips["rows"]:
        plain = str(row["amount"]).replace(",", "")
        step = row.get("round_up")
        if round_up is not None:
            if step == round_up:
                return plain
            continue
        if percent is not None and row["percent"] == percent:
            return plain
        if percent is None and amount is not None and row["percent"] is None and step is None:
            if read(plain) == read(amount):
                return plain
    return None


def _tip_number(state: OrderState) -> int:
    return sum(1 for charge in state.charges.values() if _a_tip(charge))


def tip_ops(state: OrderState, amount: str, stamp: Callable[[], HLC]) -> list[Op]:
    """The operation that puts a tip a guest tapped on the check: a charge of that amount, a gratuity and
    untaxed, as an online order's tip is. Each tap is a charge of its own (`guest_tip:1`, `:2`, ...), since
    one that was taken off stays off."""
    number = _tip_number(state) + 1
    data = {
        "charge_id": f"{TIP_CODE}:{number}",
        "code": TIP_CODE,
        "name": TIP_NAME,
        "kind": "amount",
        "value": amount,
        "tax_class": "gratuity",
        "gratuity": True,
        "applied_by": TIP_BY,
    }
    return [Op(f"{state.order_id}:guest-tip-{number}", state.order_id, stamp(), DEVICE, "charge", data)]


def tip_off_ops(state: OrderState, stamp: Callable[[], HLC]) -> list[Op]:
    """The operation that takes the guest's tip off the check again (they tapped Change), or none: there is
    none on it."""
    tip = tip_tapped(state)
    if tip is None:
        return []
    number = tip.charge_id.rpartition(":")[2]
    data = {"charge_id": tip.charge_id, "code": TIP_CODE, "by": TIP_BY}
    return [Op(f"{state.order_id}:guest-tip-{number}-off", state.order_id, stamp(), DEVICE, "remove_charge", data)]


def _paid_in_full(bill: Bill) -> bool:
    if bill.due is None:
        return False
    try:
        return Decimal(bill.due.replace(",", "")) <= 0
    except InvalidOperation:
        return False


def guest_view(
    bill: Bill,
    fields: Mapping[str, Any],
    status: str,
    *,
    tips: Mapping[str, Any] | None = None,
    tip: Mapping[str, Any] | None = None,
) -> dict[str, Any] | None:
    """What a guest reads of an order, from its bill: the dishes with their choices and what each comes to,
    the sums under them (subtotal, each discount and charge, sales tax as one line), the total, what was
    paid and what is still due. None for an order with no dish on it yet, and for one that was voided: there
    is nothing to show a guest.

    `where` is the table, or the order's number; `detail` what to call whoever a to-go order or a tab is
    for (`greeting_name`: the first name, never "Walk" of "Walk in"). A row of
    words only (who a tax exemption is for, its certificate) is the paper's, not the room's. `tips` are the
    tips to suggest (`tips_of`), shown until the check is paid in full. `tip` is what the guest chose on a
    display where they tap, for as long as they can still change it: `{"amount": "9.06"}` for the tip they
    tapped, which is on the check, `{"amount": null}` for "No tip"; null before they chose."""
    if status == "void" or not bill.lines:
        return None
    named = is_tab(fields) or not fields.get("table")
    paid_in_full = _paid_in_full(bill)
    return {
        "order_id": bill.order_id,
        "where": bill.where,
        "detail": greeting_name(in_words(fields, "customer_name")) if named else "",
        "lines": [
            {
                "qty": line.qty,
                "name": line.name,
                "amount": line.amount,
                "notes": [{"text": words, "depth": depth} for words, depth in line.notes],
            }
            for line in bill.lines
        ],
        "sums": [{"label": label.strip(), "amount": amount} for label, amount in bill.sums if amount],
        "total": bill.total,
        "paid": [{"label": label.strip(), "amount": amount} for label, amount in bill.paid],
        "due": bill.due,
        "paid_in_full": paid_in_full,
        "tips": dict(tips) if tips is not None and not paid_in_full else None,
        "tip": dict(tip) if tip is not None and not paid_in_full else None,
    }


# --- its setting, as a manager may set it -------------------------------------------------------------------------

TIP_BASES = ("before_tax", "after_tax")
"""What a suggested tip is a percentage of: the food and drink less discounts, or the check's total."""
TIP_PERCENTS_MAX = 6
"""The most tips a guest display suggests: six are two rows of three on a phone."""
TIP_PERCENT_MOST = 100
TIP_AMOUNT_MOST = Decimal(1000)
"""The most a suggested tip in dollars, and a "small check", may be."""
TIP_DISPLAYS_MAX = 50
"""The most guest displays that keep tip rules of their own."""
TIP_RULES = ("tips", "tip_percents", "tip_round_ups", "tip_base", "tip_tap", "no_tip", "small_under", "small_amounts")
"""What the tip rules are made of, for the location and for each display with its own."""
DEFAULT_GUEST_DISPLAY: dict[str, Any] = {
    "tips": False,
    "tip_percents": [18, 20, 25],
    "tip_round_ups": [],
    "tip_base": "before_tax",
    "tip_tap": False,
    "no_tip": False,
    "small_under": "10.00",
    "small_amounts": ["1.00", "2.00", "3.00"],
    "devices": {},
}
"""The `guest_display` setting to start with. What a guest display shows besides the order: tip suggestions, off
until a manager turns them on; a display with rules of its own (`devices`, by its name) follows those instead."""


def _tip_money(value: Any, what: str, *, least: Decimal) -> str:
    """An amount of money as the rules keep it ("10.00"), from a number or its text. ValueError otherwise."""
    if isinstance(value, bool) or not isinstance(value, int | float | str | Decimal):
        raise ValueError(f"{what} is an amount of money")
    try:
        amount = Decimal(str(value).strip().replace(",", "").removeprefix("$") or "0")
    except InvalidOperation as err:
        raise ValueError(f"{what} is an amount of money") from err
    if not amount.is_finite():
        raise ValueError(f"{what} is dollars and cents")
    # weighed before it is rounded: an amount with more digits than the hub counts with (thirty of them, or
    # "1e400") cannot be rounded at all, and the call that set it was answered 500 (audit of 2026-12-24)
    if not least <= amount <= TIP_AMOUNT_MOST:
        raise ValueError(f"{what} is {least:,.2f} to {TIP_AMOUNT_MOST:,.2f}")
    if amount != amount.quantize(Decimal("0.01")):
        raise ValueError(f"{what} is dollars and cents")
    return f"{amount:.2f}"


def _clean_tip_rules(data: Mapping[str, Any]) -> dict[str, Any]:
    """One set of tip rules, checked (see `clean_guest_display`); what is left out is as the hub starts."""
    start = DEFAULT_GUEST_DISPLAY
    switches = {}
    for name in ("tips", "tip_tap", "no_tip"):
        switches[name] = data.get(name, start[name])
        if not isinstance(switches[name], bool):
            raise ValueError(f"{name} must be true or false")
    percents = data.get("tip_percents", start["tip_percents"])
    if not isinstance(percents, list | tuple) or not 1 <= len(percents) <= TIP_PERCENTS_MAX:
        raise ValueError(f"one to {TIP_PERCENTS_MAX} percentages to suggest")
    for percent in percents:
        if isinstance(percent, bool) or not isinstance(percent, int | float) or percent != int(percent):
            raise ValueError("a percentage to suggest is a whole number")
        if not 1 <= percent <= TIP_PERCENT_MOST:
            raise ValueError(f"a percentage to suggest is 1 to {TIP_PERCENT_MOST}")
    if len({int(percent) for percent in percents}) != len(percents):
        raise ValueError("the percentages to suggest must differ")
    steps = data.get("tip_round_ups", start["tip_round_ups"])
    if not isinstance(steps, list | tuple) or any(
        isinstance(step, bool) or not isinstance(step, int | float) or step not in ROUND_UP_STEPS for step in steps
    ):
        raise ValueError(f"a round-up to suggest is to the next {', '.join(f'${step}' for step in ROUND_UP_STEPS)}")
    if len({int(step) for step in steps}) != len(steps):
        raise ValueError("the round-ups to suggest must differ")
    if len(percents) + len(steps) > TIP_PERCENTS_MAX:
        raise ValueError(f"up to {TIP_PERCENTS_MAX} tips to suggest, percentages and round-ups together")
    base = data.get("tip_base", start["tip_base"])
    if base not in TIP_BASES:
        raise ValueError(f"tip_base is one of {', '.join(TIP_BASES)}")
    under = _tip_money(data.get("small_under", start["small_under"]), "a small check", least=Decimal(0))
    amounts = data.get("small_amounts", start["small_amounts"])
    if not isinstance(amounts, list | tuple) or not 1 <= len(amounts) <= TIP_PERCENTS_MAX:
        raise ValueError(f"one to {TIP_PERCENTS_MAX} amounts to suggest on a small check")
    dollars = sorted({Decimal(_tip_money(amount, "an amount to suggest", least=Decimal("0.01"))) for amount in amounts})
    if len(dollars) != len(amounts):
        raise ValueError("the amounts to suggest must differ")
    if len(amounts) + len(steps) > TIP_PERCENTS_MAX:
        raise ValueError(f"up to {TIP_PERCENTS_MAX} tips to suggest on a small check, amounts and round-ups together")
    return {
        "tips": switches["tips"],
        "tip_percents": sorted(int(percent) for percent in percents),
        "tip_round_ups": sorted(int(step) for step in steps),
        "tip_base": base,
        "tip_tap": switches["tip_tap"],
        "no_tip": switches["no_tip"],
        "small_under": under,
        "small_amounts": [f"{amount:.2f}" for amount in dollars],
    }


def clean_guest_display(data: Mapping[str, Any]) -> dict[str, Any]:
    """What the guest displays show besides the order, checked. The tip rules: `tips` (suggest a tip),
    `tip_percents` (one to six whole percentages from 1 to 100, no two alike; kept lowest first),
    `tip_round_ups` (none to three of 1, 5 and 10: a tip that rounds the total up to the next whole dollar,
    $5 or $10, after the percentages; kept smallest first; with the percentages, or with the small amounts,
    six suggestions at most), `tip_base`
    (one of `TIP_BASES`), `tip_tap` (the guest taps a suggestion and the tip goes on the check), `no_tip` (a
    "No tip" button beside them), `small_under` (a check whose tip base is under this is a small one; "0.00"
    for never) and `small_amounts` (one to six dollar amounts a small check suggests instead of percentages).
    `devices` gives a display rules of its own, by its name whatever the case: the same eight, whole; a
    display not named there follows the location's. One left out keeps the default. Raises ValueError on a
    bad value."""
    cleaned = _clean_tip_rules(data)
    devices = data.get("devices", {})
    if not isinstance(devices, Mapping) or len(devices) > TIP_DISPLAYS_MAX:
        raise ValueError(f"devices are up to {TIP_DISPLAYS_MAX} displays by name")
    own: dict[str, Any] = {}
    for name, rules in devices.items():
        device = str(name).strip().casefold()
        if not device or len(device) > 120 or not isinstance(rules, Mapping):
            raise ValueError("a display's own rules go by its name")
        try:
            own[device] = _clean_tip_rules(rules)
        except ValueError as err:
            raise ValueError(f"{name}: {err}") from err
    cleaned["devices"] = dict(sorted(own.items()))
    return cleaned
