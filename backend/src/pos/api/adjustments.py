"""Discounts and charges on the wire: the rules are data, a manager approves on the spot, a report says who and
why. The rules are `pos.orders.adjustments`; the hub holds every discount and charge to them as it arrives
(`pos.api.ops.adjust_ops`), with a PIN from `POST /approvals` (`pos.api.identity`) where one is needed.

- `GET /pricing/rules`: the discount reasons and service charges this location allows.
- `GET /reports/adjustments?since=` (whoever holds `reports`): every discount and charge on the orders, the
  voids of sent dishes, the dishes taken off before they were sent and the ones sold at a typed price, each
  added up by reason and by who did it.

What the report answers is written down in `pos.api.answers.adjustments`, and every test that reads it holds
it to that (docs/answers.md). It is built by `adjustments_of`, from the orders alone, and says of a check
only what an order's own answer would (`pos.api.old_logs`).
"""

from __future__ import annotations

from collections.abc import Callable, Iterable
from decimal import Decimal
from typing import TYPE_CHECKING, Any, Protocol

from fastapi import Depends, FastAPI, Query

from ..orders.adjustments import PricingRules
from ..orders.check import check_for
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


def adjustments_of(
    states: Iterable[OrderState], taxes: TaxProfile, pricing: PricingRules, since: int = 0
) -> dict[str, Any]:
    """What came off the register on `states` and why (`GET /reports/adjustments` without its `cursor`):
    every discount and charge on them, and the voids, the dishes taken off and the dishes sold at a typed
    price since `since`, each list with its totals."""
    discounts: list[dict[str, Any]] = []
    charges: list[dict[str, Any]] = []
    voids: list[dict[str, Any]] = []
    taken_off: list[dict[str, Any]] = []
    typed: list[dict[str, Any]] = []
    by_reason: dict[str, Decimal] = {}
    by_staff: dict[str, Decimal] = {}
    by_approver: dict[str, Decimal] = {}
    removed = 0
    for state in states:
        # fitted, as the check is answered: who approved a discount is somebody by name or nobody,
        # whatever a log from before the door holds there (`pos.api.old_logs`)
        check = check_answer(check_for(state, taxes, pricing))
        about = {"order_id": state.order_id, "table": field(state, "table"), "status": state.status}
        for row in check["discounts"]:
            discounts.append({**about, **row})
            amount = Decimal(row["amount"])
            _tally(by_reason, row["reason"], amount)
            _tally(by_staff, row["applied_by"] or "", amount)
            _tally(by_approver, (row["approved_by"] or {}).get("name", ""), amount)
        charges.extend({**about, **row} for row in check["charges"])
        removed += sum(1 for d in state.discounts.values() if not d.active)
        voids.extend(_row(state, row) for row in void_rows(state, since))
        taken_off.extend(_row(state, row) for row in taken_off_rows(state, since))
        typed.extend(_row(state, row) for row in typed_rows(state, since))
    voids.sort(key=lambda row: (row["at_ms"], row["order_id"], row["line_id"]))
    taken_off.sort(key=lambda row: (row["at_ms"], row["order_id"], row["line_id"]))
    typed.sort(key=lambda row: (row["at_ms"], row["order_id"], row["line_id"]))
    sold = [row for row in typed if not row["voided"]]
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
        "charge_total": str(sum((Decimal(c["amount"]) for c in charges), Decimal(0))),
        "by_reason": _totals(by_reason),
        "by_staff": _totals(by_staff),
        "by_approver": _totals(by_approver),
        "removed": removed,
    }


class Needs(Protocol):
    """What these routes read of the hub (`app.state`), and all they read: tests/test_route_needs.py."""

    store: OpStore | PgOpStore
    taxes: TaxProfile
    pricing: PricingRules


def add_adjustments(app: FastAPI) -> None:
    """`GET /pricing/rules` and `GET /reports/adjustments`."""
    hub: Needs = app.state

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
        Discounts taken off again are counted, not valued. `voids` lists every dish voided after the kitchen
        had it (since `since`, whatever the age of its order), oldest first, with the same three totals:
        by reason, by who voided and by who approved. `taken_off` lists every dish taken off a check before
        it was sent, and every time fewer of an unsent dish were kept (since `since`, oldest first): what it
        was worth, who took it off (`by`; empty from an app that did not say) and who rang it in
        (`rung_by`), on which screen, and how long it had been on the check (`on_check_ms`); added up by
        who took it off and by check. A dish changed before it was sent is not one. `typed` lists every dish
        sold at a typed price (an off-menu dish, a market price; rung in since `since`, oldest first): what
        it was called, for how much, who rang it in, on which check; added up by who rang it in. One voided
        since is marked and counts for nothing here."""
        store = hub.store
        # by order id; only the ones that recent
        report = adjustments_of(store.views(store.index(active_since=since)), hub.taxes, hub.pricing, since)
        return {**report, "cursor": store.cursor}
