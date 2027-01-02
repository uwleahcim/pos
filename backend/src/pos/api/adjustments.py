"""Discounts and charges on the wire: the rules are data, a manager approves on the spot, a report says who and
why. The rules are `pos.orders.adjustments`; the hub holds every discount and charge to them as it arrives
(`pos.api.ops.adjust_ops`), with a PIN from `POST /approvals` (`pos.api.identity`) where one is needed.

- `GET /pricing/rules`: the discount reasons and service charges this location allows.
- `GET /reports/adjustments?since=` (whoever holds `reports`): every discount and charge on the orders, the
  voids of sent dishes, the dishes taken off before they were sent and the ones sold at a typed price, each
  added up by reason and by who did it. A check voided whole is no sale, so nothing was given away on it:
  its discounts, its charges and its typed prices are listed, each row saying `status: void`, and are in
  no total, as in the day's report (`pos.orders.day`).

What the report answers is written down in `pos.api.answers.adjustments`, and every test that reads it holds
it to that (docs/answers.md). It is built by `adjustments_of`, from the orders alone, and says of a check
only what an order's own answer would (`pos.api.old_logs`).

What one check says to the report (`adjusted_of`) is remembered in the hub's memory while its log stays as
it was (`AdjustedMemo`, an `OrderMemo` as the sales have theirs), so "30 days" replays thirty days of
checks the first time it is asked after a start, a few hundred at a time, and only the checks that changed
after that. It replayed all of them on every tap, in one statement (docs/sales-report.md, "A year of
history"). Nothing remembered can make an answer differ from one reckoned afresh, and none of it outlives
the hub's process.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable
from decimal import Decimal
from typing import TYPE_CHECKING, Any, NamedTuple, Protocol

from fastapi import Depends, FastAPI, Query

from ..orders.adjustments import PricingRules
from ..orders.check import check_for
from ..orders.left_open import lately
from ..orders.memo import OrderMemo
from ..orders.taken_off import by_check, taken_off_rows
from ..orders.typed import typed_rows
from ..orders.voids import void_rows
from ..sync.oplog import OpStore, OrderState
from ..tax.model import TaxProfile
from .answers import gives
from .answers.adjustments import Adjustments, PricingRulesNow
from .auth import holder
from .old_logs import approver, check_answer, field

if TYPE_CHECKING:
    from ..sync.pgstore import PgOpStore


def _tally(totals: dict[str, Decimal], key: str, amount: Decimal) -> None:
    totals[key] = totals.get(key, Decimal(0)) + amount


def _totals(totals: dict[str, Decimal]) -> list[dict[str, str]]:
    return [{"key": key, "amount": str(amount)} for key, amount in sorted(totals.items(), key=lambda kv: -kv[1])]


def _void_totals(voids: list[dict[str, Any]], key: Callable[[dict[str, Any]], str]) -> list[dict[str, Any]]:
    """The voids added up under `key` (a reason, a name): what they were worth and how many, the most first."""
    totals: dict[str, tuple[Decimal, int]] = {}
    for row in voids:
        amount, count = totals.get(key(row), (Decimal(0), 0))
        totals[key(row)] = (amount + Decimal(row["amount"]), count + 1)
    ranked = sorted(totals.items(), key=lambda kv: (-kv[1][0], kv[0]))
    return [{"key": name, "amount": str(amount), "count": count} for name, (amount, count) in ranked]


def _row(state: OrderState, row: dict[str, Any]) -> dict[str, Any]:
    """A row of the voids, of the dishes taken off or of the typed ones as the report says it: with its
    check's status, and fitted as an order is answered (`pos.api.old_logs`). It calls its check by its
    table, its number and the customer's name only where each is of the kind an order declares; the reason
    of a void is its id in words or none, and who approved it somebody by id and name or nobody."""
    fitted = {**row, "status": state.status}
    for name in ("table", "order_no", "customer_name"):
        if name in row:
            fitted[name] = field(state, name)
    if "reason" in row:
        fitted["reason"] = row["reason"] if isinstance(row["reason"], str) else None
    if "approved_by" in row:
        fitted["approved_by"] = approver(row["approved_by"])
    return fitted


class Adjusted(NamedTuple):
    """What one order says to the report, worked out from its log and good for as long as the log, the
    taxes and the location's rules stay as they were: its discounts and charges as the report lists them,
    how many discounts were taken off it again, and every void of a sent dish, every dish taken off before
    it was sent and every dish at a typed price, whenever each happened. The report picks the ones since
    the moment it is asked for (`at_ms`) when it is read."""

    order_id: str
    discounts: tuple[dict[str, Any], ...]
    charges: tuple[dict[str, Any], ...]
    removed: int
    voids: tuple[dict[str, Any], ...]
    taken_off: tuple[dict[str, Any], ...]
    typed: tuple[dict[str, Any], ...]


def adjusted_of(
    state: OrderState, taxes: TaxProfile, pricing: PricingRules | None, one: object = None
) -> Adjusted | None:
    """What this order says to the report, or None for one that says nothing: no discount ever, no charge,
    nothing voided, taken off or typed. Most checks are such, and all that is remembered of one is that."""
    # fitted, as the check is answered: who approved a discount is somebody by name or nobody,
    # whatever a log from before the door holds there (`pos.api.old_logs`)
    check = check_answer(check_for(state, taxes, pricing))
    about = {"order_id": state.order_id, "table": field(state, "table"), "status": state.status}
    said = Adjusted(
        state.order_id,
        tuple({**about, **row} for row in check["discounts"]),
        tuple({**about, **row} for row in check["charges"]),
        sum(1 for d in state.discounts.values() if not d.active),
        tuple(_row(state, row) for row in void_rows(state)),
        tuple(_row(state, row) for row in taken_off_rows(state)),
        tuple(_row(state, row) for row in typed_rows(state)),
    )
    return said if any(said[1:]) else None


def _own(row: dict[str, Any]) -> dict[str, Any]:
    """A row of a remembered order for one answer: the reader's own, and so is who approved it."""
    return {name: dict(value) if isinstance(value, dict) else value for name, value in row.items()}


def adjustments_of(
    states: Iterable[OrderState], taxes: TaxProfile, pricing: PricingRules, since: int = 0
) -> dict[str, Any]:
    """What came off the register on `states` and why (`GET /reports/adjustments` without its `cursor`):
    every discount and charge on them, and the voids, the dishes taken off and the dishes sold at a typed
    price since `since`, each list with its totals. Reckoned afresh from every one of them."""
    each = (adjusted_of(state, taxes, pricing) for state in states)
    return added_up((said for said in each if said is not None), since)


def added_up(orders: Iterable[Adjusted], since: int = 0) -> dict[str, Any]:
    """The report of what these orders say, in the order they come in: the lists of discounts and charges
    follow it, and so does which reason or person comes first among equals. The discounts, charges and
    typed prices of a check voided whole are in the lists and in none of their totals: the day's report
    counts such a check as no sale, and the two reports give one figure for what was taken off."""
    discounts: list[dict[str, Any]] = []
    charges: list[dict[str, Any]] = []
    voids: list[dict[str, Any]] = []
    taken_off: list[dict[str, Any]] = []
    typed: list[dict[str, Any]] = []
    by_reason: dict[str, Decimal] = {}
    by_staff: dict[str, Decimal] = {}
    by_approver: dict[str, Decimal] = {}
    removed = 0
    for said in orders:
        for row in said.discounts:
            discounts.append(_own(row))
            if row["status"] == "void":
                continue  # no sale: listed, and nothing given away
            amount = Decimal(row["amount"])
            _tally(by_reason, row["reason"], amount)
            _tally(by_staff, row["applied_by"] or "", amount)
            _tally(by_approver, (row["approved_by"] or {}).get("name", ""), amount)
        charges.extend(_own(row) for row in said.charges)
        removed += said.removed
        # each by when it happened: a void and a dish taken off by when it came off, a typed dish by when
        # it was rung in (`void_rows`, `taken_off_rows` and `typed_rows` make the same cut when asked to)
        voids.extend(_own(row) for row in said.voids if row["at_ms"] >= since)
        taken_off.extend(_own(row) for row in said.taken_off if row["at_ms"] >= since)
        typed.extend(_own(row) for row in said.typed if row["at_ms"] >= since)
    voids.sort(key=lambda row: (row["at_ms"], row["order_id"], row["line_id"]))
    taken_off.sort(key=lambda row: (row["at_ms"], row["order_id"], row["line_id"]))
    typed.sort(key=lambda row: (row["at_ms"], row["order_id"], row["line_id"]))
    sold = [row for row in typed if not row["voided"] and row["status"] != "void"]
    return {
        "typed": typed,
        "typed_total": str(sum((Decimal(t["amount"]) for t in sold), Decimal("0.00"))),
        "typed_count": len(sold),
        "typed_by_staff": _void_totals(sold, lambda t: t["by"]),
        "taken_off": taken_off,
        "taken_off_total": str(sum((Decimal(t["amount"]) for t in taken_off), Decimal("0.00"))),
        "taken_off_count": len(taken_off),
        "taken_off_by_staff": _void_totals(taken_off, lambda t: t["by"]),
        "taken_off_by_check": by_check(taken_off),
        "voids": voids,
        "void_total": str(sum((Decimal(v["amount"]) for v in voids), Decimal("0.00"))),
        "void_count": len(voids),
        "voids_by_reason": _void_totals(voids, lambda v: v["reason_name"]),
        "voids_by_staff": _void_totals(voids, lambda v: v["by"]),
        "voids_by_approver": _void_totals(voids, lambda v: (v["approved_by"] or {}).get("name", "")),
        "discounts": discounts,
        "charges": charges,
        "discount_total": str(sum(by_reason.values(), Decimal(0))),
        "charge_total": str(sum((Decimal(c["amount"]) for c in charges if c["status"] != "void"), Decimal(0))),
        "by_reason": _totals(by_reason),
        "by_staff": _totals(by_staff),
        "by_approver": _totals(by_approver),
        "removed": removed,
    }


KEEP = 30_000
"""How many orders `AdjustedMemo` remembers at the most: thirty days, the longest the app asks for, at a
thousand checks a day."""


class AdjustedMemo(OrderMemo):
    """What each order says to the report of voids and discounts (`Adjusted`), remembered (`OrderMemo`):
    30,000 orders at the most, and past that the ones read longest ago are let go. A check with nothing off
    it is remembered as that, which is its name and where its log stood, some 320 bytes; each discount,
    charge, void, dish taken off or typed price on a check adds about 600. Full, that is some 18 MB at a
    restaurant's usual share of them (one check in four, as the made-up year of the shift test has it) and
    under 80 MB if every check carried three (tests/orders/test_a_year_of_history.py measures both)."""

    def __init__(self, keep: int = KEEP, at_once: int = 500) -> None:
        super().__init__(adjusted_of, keep, at_once)


def adjustments_remembered(
    memo: OrderMemo, store: OpStore | PgOpStore, taxes: TaxProfile, pricing: PricingRules, since: int = 0
) -> dict[str, Any]:
    """`adjustments_of` for the orders changed since `since`, with what each says taken from `memo` where
    its log stands as it did and worked out a few hundred orders at a time where not. The memo hands back
    the remembered ones first, so they are put back in the order the store lists them: the answer is the
    one `adjustments_of` gives for the same orders, to the letter."""
    entries = lately(store, since)  # by order id; only the ones that recent
    said = {one.order_id: one for one in memo.each(entries, store.views, taxes=taxes, rules=pricing)}
    return added_up((said[entry.order_id] for entry in entries if entry.order_id in said), since)


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    adjusted_memo: OrderMemo
    store: OpStore | PgOpStore
    taxes: TaxProfile
    pricing: PricingRules


def add_adjustments(app: FastAPI) -> None:
    """`GET /pricing/rules` and `GET /reports/adjustments`."""
    hub: Needs = app.state
    hub.adjusted_memo = AdjustedMemo()

    # Discounts and charges: the rules are data, a manager approves on the spot, reports say who and why ----
    @app.get("/pricing/rules", responses=gives(PricingRulesNow))
    def read_pricing_rules() -> dict[str, Any]:
        """The discount reasons and service charges this location allows, with their limits and who may apply them."""
        return hub.pricing.as_json()

    @app.get("/reports/adjustments", dependencies=[Depends(holder("reports"))], responses=gives(Adjustments))
    def report_adjustments(
        since: int = Query(0, ge=0, description="orders active since this wall-clock ms"),
    ) -> dict[str, Any]:
        """Every discount and charge on the orders, with totals by reason, by who applied it and by who
        approved it: the manager's look at what came off the register and why (architecture section 9).
        Read with the session of whoever holds `reports` (401 `sign_in`, 403 `not_allowed`).
        Discounts taken off again are counted, not valued. The discounts, charges and typed prices of a
        check voided whole are listed (`status` says `void`) and are in no total: such a check is no sale,
        here as in the day's report. `voids` lists every dish voided after the kitchen had it (since
        `since`, whatever the age of its order), oldest first, with the same three totals: by reason, by
        who voided and by who approved. `taken_off` lists every dish taken off a check before
        it was sent, and every time fewer of an unsent dish were kept (since `since`, oldest first): what it
        was worth, who took it off (`by`; empty from an app that did not say) and who rang it in
        (`rung_by`), on which screen, and how long it had been on the check (`on_check_ms`); added up by
        who took it off and by check. A dish changed before it was sent is not one. `typed` lists every dish
        sold at a typed price (an off-menu dish, a market price; rung in since `since`, oldest first): what
        it was called, for how much, who rang it in, on which check; added up by who rang it in. One voided
        since is marked and counts for nothing here."""
        store = hub.store
        report = adjustments_remembered(hub.adjusted_memo, store, hub.taxes, hub.pricing, since)
        return {**report, "cursor": store.cursor}
