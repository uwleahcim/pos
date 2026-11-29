"""A dish for points: a guest trades points for one of a dish the owner chose (docs/points.md, "A free dish
for points").

The owner lists dishes under Location › Points, each with what one of it costs in points (`Reward`, the
`rewards` of the setting `points`; none until somebody lists one, so nobody trades until then). A guest
with that many points has one of the dish for them. It is points spent, and so it is a discount called
Points like points spent any other way (`pos.orders.spend`): a row on the check and the bill under that
dish, in the check's history with who put it on and who approved it, and in the day's report, the sales
and the adjustments report by that name. No sale is hidden by it.

What it is, on the wire: a `discount` operation with the reason `points` that says which reward (`reward`)
and which dish of the check (`line_id`), and nothing else. The hub judges it and fills in the rest
(`trade`, called from `pos.orders.spend.spend_ops` before the operation is stored), so nothing a screen
says about the money or the points is kept:

- the list has that reward, the check is open and carries a number, and that line is on the check, is
  that dish in that size, and is not had for points already;
- it is no alcoholic drink, unless the owner said points pay for those (`Spend.alcohol`, the one switch
  for points spent either way);
- a manager's PIN where the owner asks for one to spend points (`Spend.pin`, likewise);
- the guest has that many points now (`balance`, read off their checks);
- `value` is the price of one of the dish as it was rung, with its choices, `kind` is `amount`, `points`
  what the owner typed, `guest` the digits of the number. So more of the dish on the same line is paid
  for: one trade, one dish. Where something else came off the dish too (half off, say), the trade takes
  one dish's part of what is left (`pos.orders.check`).

What the trade holds of the guest's points is in `pos.orders.check` (`_points_held`): all of them while it
takes anything off the dish, on an open check and a closed one, and none once it takes nothing. It follows
its dish like any discount on a dish: through an edit, and off the check with it (the points are the
guest's again). It does not go with the dish to another check (`MOVED`): the points are another guest's
there, or nobody's.

It stands beside points spent as money on the same check: the dish first, like every discount on a dish,
and the money of the points off what is left.
"""

from __future__ import annotations

import copy
from collections.abc import Callable, Mapping, Sequence
from decimal import Decimal
from typing import Any

from ..customers import SHORTEST
from ..identity.powers import May, standard
from ..identity.tokens import Tokens
from ..menu.defs import Definitions
from ..sync.oplog import Discount, Op, OrderState, phone_digits
from ..tax import TaxProfile
from .adjustments import PricingRules
from .check import POINTS, check_for
from .points import REWARD_POINTS_MOST, REWARDS_MOST, Points, Reward
from .sales import ALCOHOL_CLASS

ZERO = Decimal(0)
_TRIAL = "\x00reward"
"""The id of the discount `_takes` tries on a check: no screen can send it."""

NONE = "no_rewards"
UNKNOWN = "no_such_reward"
NOT_IT = "not_that_dish"
DRINK = "alcohol"
HAD = "had"
FREE = "nothing"
MOVED = "stays"
CLOSED = "closed"
NO_GUEST = "no_guest"
SHORT = "not_enough"
"""Why a dish cannot be had for points, for the screen to say: the owner listed none; that reward is off
the list; the line is not that dish, or is off the check; it is an alcoholic drink and points pay for
none; that dish is had for points already; nothing is left to take off it; a trade does not move with its
dish; the check is closed; no number is on it; or the guest has too few points."""

WORDS = {
    NONE: "No dish can be had for points yet. List them under Location › Points.",
    UNKNOWN: "That dish is not one to be had for points any more.",
    NOT_IT: "That dish is not on this check any more, or it is not the dish to be had for points.",
    DRINK: "Points pay for no alcoholic drinks here.",
    HAD: "That dish is had for points already.",
    FREE: "There is nothing left to take off that dish.",
    MOVED: "Points traded for a dish stay behind when the dish moves: they are the guest's again.",
    CLOSED: "This check is closed. Reopen it to trade points for a dish.",
    NO_GUEST: "Type the guest's phone number on the check first, with Guest.",
}


def is_trade(op: Op) -> bool:
    """Whether this operation that spends points (`pos.orders.spend.is_spend`) trades them for a dish: it
    names a reward, or says it came with a dish from another check. (A dish alone names none: points spent
    as money are the whole check's, and a `line_id` a screen sends with them is dropped as it always was.)"""
    return any(op.data.get(key) for key in ("reward", "from"))


def _names(defs: Definitions, item: str, variant: str) -> tuple[str, str]:
    """What the menu calls this dish and this size today; empty for one that is not on it."""
    dish, size = defs.items.get(item), defs.variants.get(variant) if variant else None
    text = defs.localizer.text
    return (text(dish.names, "en") if dish is not None else "", text(size.names, "en") if size is not None else "")


def alcoholic(defs: Definitions, item: str) -> bool:
    """Whether the menu taxes this dish as an alcoholic drink."""
    dish = defs.items.get(item)
    return dish is not None and defs.inherited(dish, "tax_class") == ALCOHOL_CLASS


def gone(defs: Definitions, reward: Reward) -> bool:
    """Whether this reward's dish, or the size it names, has left the menu."""
    dish = defs.items.get(reward.item)
    if dish is None or not dish.active:
        return True
    if not reward.variant:
        return False
    size = defs.variants.get(reward.variant)
    return size is None or not size.active or size.item != reward.item


def listed(asked: Any, defs: Definitions, *, alcohol: bool, kept: Sequence[Reward] = ()) -> tuple[Reward, ...]:
    """The list a manager saves (`PUT /settings/points`, `rewards`), weighed against the menu: each entry
    an `item` (a dish's code), the `variant` meant where the dish has several sizes (left out: any size),
    and `points`. `alcohol` is whether points pay for alcoholic drinks. `kept` is the list as it stands: a
    dish of it that left the menu since may stay on it as it is (nobody can ring it in, and a manager who
    changes another row is not stopped by it). Raises ValueError, in words a manager reads, for a dish
    that is not on the menu, a size that is not that dish's, a cost that is no whole number of points from
    1, an alcoholic drink where points pay for none, a dish listed twice, or too many dishes."""
    if not isinstance(asked, Sequence) or isinstance(asked, str | bytes):
        raise ValueError("rewards is a list of dishes and what each costs in points")
    if len(asked) > REWARDS_MOST:
        raise ValueError(f"At most {REWARDS_MOST} dishes can be had for points.")
    out: list[Reward] = []
    sized: dict[str, set[str]] = {}
    for entry in asked:
        if not isinstance(entry, Mapping):
            raise ValueError("rewards is a list of dishes and what each costs in points")
        item, variant, points = entry.get("item"), entry.get("variant") or "", entry.get("points")
        if not isinstance(item, str) or not isinstance(variant, str):
            raise ValueError("rewards is a list of dishes and what each costs in points")
        was = next((one for one in kept if one.item == item and one.variant == variant), None)
        if was is not None and gone(defs, was):
            dish_code, name, size, drink = was.item, was.name or was.item, was.size, False
        else:
            dish = defs.items.get(item)
            if dish is None or not dish.active:
                raise ValueError("One of these dishes is not on the menu any more. Take it off the list.")
            sizes = [size for size in defs.variants_of(dish.code) if size.active]
            if variant and variant not in {size.id for size in sizes}:
                name = _names(defs, dish.code, "")[0]
                raise ValueError(f"{name} has no such size any more. Pick the dish again.")
            if len(sizes) <= 1:
                variant = ""  # its only size is any size
            dish_code, drink = dish.code, alcoholic(defs, dish.code)
            name, size = _names(defs, dish.code, variant)
        said = f"{name} ({size})" if size else name
        if isinstance(points, bool) or not isinstance(points, int) or not 0 < points <= REWARD_POINTS_MOST:
            raise ValueError(f"{said}: what it costs is a whole number of points, from 1 to {REWARD_POINTS_MOST:,}.")
        if drink and not alcohol:
            raise ValueError(
                f'{said} is an alcoholic drink, and points pay for none. Turn on "Points pay for alcoholic '
                'drinks" first, or leave it off the list.'
            )
        before = sized.setdefault(dish_code, set())
        if variant in before:
            raise ValueError(f"{said} is on the list twice.")
        if before and ("" in before or not variant):
            raise ValueError(f"{name} is listed for any size and for one size. Keep one of the two.")
        before.add(variant)
        out.append(Reward(item=dish_code, points=points, variant=variant, name=name[:120], size=size[:120]))
    return tuple(out)


def named(rewards: Sequence[Reward], defs: Definitions, *, alcohol: bool) -> list[dict[str, Any]]:
    """The list as the settings screen and a check read it: each reward's `id`, `item`, `variant` and
    `points`, what the menu calls the dish and the size today (`name`, `size`; the names it was saved
    under for one that left the menu), whether it left the menu (`gone`), and whether it is an alcoholic
    drink that points do not pay for as the rules stand (`barred`). One that is gone or barred is on the
    list and cannot be traded."""
    out = []
    for reward in rewards:
        name, size = _names(defs, reward.item, reward.variant)
        out.append(
            {
                "id": reward.id,
                "item": reward.item,
                "variant": reward.variant,
                "points": reward.points,
                "name": name or reward.name,
                "size": size or reward.size,
                "gone": gone(defs, reward),
                "barred": alcoholic(defs, reward.item) and not alcohol,
            }
        )
    return out


def _traded(state: OrderState, digits: str) -> dict[str, Discount]:
    """The dishes of this check had for points by the guest at `digits`: the trade on each, under the id
    of the line that stands for its dish now."""
    found: dict[str, Discount] = {}
    for discount in state.discounts.values():
        if discount.active and discount.reason == POINTS and discount.reward and discount.guest == digits:
            line_id = state.current_line(discount.line_id) if discount.line_id else None
            if line_id is not None:
                found[line_id] = discount
    return found


def _takes(
    state: OrderState, taxes: TaxProfile, rules: PricingRules | None, digits: str, line_id: str, reward: Reward
) -> tuple[Decimal, Decimal]:
    """The price of one of the dish on this line as it was rung, and what trading `reward` for it would
    take off the check as it stands (less where something else came off the dish already). The check is
    not changed: the trade is tried on a copy."""
    line = state.lines[line_id]
    unit = Decimal(str((line.priced or {}).get("unit_price") or "0"))
    if unit <= ZERO:
        return ZERO, ZERO
    trial = copy.copy(state)
    trial.discounts = {
        **state.discounts,
        _TRIAL: Discount(
            discount_id=_TRIAL,
            reason=POINTS,
            kind="amount",
            value=str(unit),
            line_id=line_id,
            points=reward.points,
            guest=digits,
            reward=reward.id,
        ),
    }
    for row in check_for(trial, taxes, rules)["discounts"]:
        if row["discount_id"] == _TRIAL:
            return unit, Decimal(row["amount"])
    return unit, ZERO


def offers(
    state: OrderState | None,
    taxes: TaxProfile,
    rules: PricingRules | None,
    points: Points,
    defs: Definitions,
    balance: Callable[[str], int | None],
) -> dict[str, Any]:
    """What a screen is told about dishes for points on a check (the `rewards` of `GET /orders/{id}/points`):

    - `on`: the owner listed a dish (false: nobody trades, and a screen says nothing of it);
    - `pin`: a manager's PIN is asked for;
    - `listed`: the dishes that can be had here, in the owner's order (`id`, `name`, `size`, `points`);
      one that left the menu, or an alcoholic drink where points pay for none, is not among them;
    - `points`: how many points the guest whose number is on the check has, or null with no number;
    - `lines`: the dishes on this check that are on that list and not had for points yet, in the check's
      order: `reward`, `line_id`, the `name` the dish was rung under, the `points` it costs, the `amount`
      one of it takes off now, and `short`, how many points the guest is short of it (0: they have enough);
    - `had`: the dishes had for points on it already (`discount_id`, `reward`, `line_id`, `name`, `points`,
      `amount`), whatever the list says now: a trade stands until somebody takes it off;
    - `why`: why none can be traded now where none can for the whole check (`NONE`, `CLOSED`, `NO_GUEST`;
      empty otherwise, whether or not a dish of the list is on the check).

    A count and no number, like every screen of the staff's. It changes nothing."""
    out: dict[str, Any] = {
        "on": bool(points.rewards),
        "pin": points.spend.pin,
        "listed": [],
        "points": None,
        "lines": [],
        "had": [],
        "why": NONE,
    }
    check = check_for(state, taxes, rules) if state is not None else {"lines": [], "discounts": []}
    names = {row["line_id"]: row["name"] for row in check["lines"]}
    for row in check["discounts"]:
        if row["reason"] == POINTS and row.get("reward"):
            out["had"].append(
                {
                    "discount_id": row["discount_id"],
                    "reward": row["reward"],
                    "line_id": row["line_id"],
                    "name": names.get(row["line_id"], ""),
                    "points": row["points"],
                    "amount": row["amount"],
                }
            )
    if not points.rewards:
        return out
    can = named(points.rewards, defs, alcohol=points.spend.alcohol)
    out["listed"] = [
        {key: row[key] for key in ("id", "name", "size", "points")} for row in can if not (row["gone"] or row["barred"])
    ]
    if state is None:
        return {**out, "why": CLOSED}
    digits = phone_digits(state.fields.get("phone"))
    digits = digits if len(digits) >= SHORTEST else ""
    if not digits:
        return {**out, "why": NO_GUEST}
    have = balance(digits) or 0
    out["points"] = have
    if state.status != "open":
        return {**out, "why": CLOSED}
    traded = _traded(state, digits)
    for row in check["lines"]:
        line = state.lines[row["line_id"]]
        priced = line.priced or {}
        reward = next((one for one in points.rewards if one.is_of(priced.get("item"), priced.get("variant_id"))), None)
        if reward is None or line.line_id in traded:
            continue
        if priced.get("tax_class") == ALCOHOL_CLASS and not points.spend.alcohol:
            continue  # as `trade` judges it: by the dish as it was rung
        _, amount = _takes(state, taxes, rules, digits, line.line_id, reward)
        if amount <= ZERO:
            continue  # comped already: there is nothing to trade points for
        out["lines"].append(
            {
                "reward": reward.id,
                "line_id": line.line_id,
                "name": row["name"],
                "points": reward.points,
                "amount": str(amount),
                "short": max(reward.points - have, 0),
            }
        )
    return {**out, "why": ""}


def trade(
    op: Op,
    state: OrderState,
    points: Points,
    have: int,
    taxes: TaxProfile,
    rules: PricingRules | None,
    tokens: Tokens,
    may: May = standard,
) -> tuple[dict[str, Any] | None, tuple[str, str] | None]:
    """Judge one operation that trades points for a dish (see the head of this file): the data it is
    stored with, all of it the hub's, or why it is refused (a code and the sentence a screen says). `state`
    is the check as it stands with the operations before this one; `have` how many points the guest whose
    number is on it has now."""
    data = op.data
    if data.get("from"):
        return None, (MOVED, WORDS[MOVED])
    ident = data.get("discount_id")
    if not isinstance(ident, str) or not ident:
        return None, ("bad_request", "a discount needs its id")
    if ident in state.discounts:  # put on or taken off before: the operation would change nothing
        return None, ("bad_request", "That discount is on this check already.")
    if not points.rewards:
        return None, (NONE, WORDS[NONE])
    if state.status != "open":
        return None, (CLOSED, WORDS[CLOSED])
    digits = phone_digits(state.fields.get("phone"))
    if len(digits) < SHORTEST:
        return None, (NO_GUEST, WORDS[NO_GUEST])
    reward = points.reward(data.get("reward"))
    if reward is None:
        return None, (UNKNOWN, WORDS[UNKNOWN])
    line_id = data.get("line_id")
    line = state.lines.get(line_id) if isinstance(line_id, str) else None
    priced = (line.priced or {}) if line is not None else {}
    if line is None or line.status != "active" or not reward.is_of(priced.get("item"), priced.get("variant_id")):
        return None, (NOT_IT, WORDS[NOT_IT])
    if priced.get("tax_class") == ALCOHOL_CLASS and not points.spend.alcohol:
        return None, (DRINK, WORDS[DRINK])
    if line.line_id in _traded(state, digits):
        return None, (HAD, WORDS[HAD])
    grant = tokens.verify(data["approval"]) if isinstance(data.get("approval"), str) else None
    approved = grant is not None and grant.scope == f"adjust:{op.order_id}" and may(grant.role, "adjust")
    if points.spend.pin and not approved:
        return None, ("needs_approval", "Trading points for a dish needs a manager's PIN.")
    name = str(priced.get("name") or reward.name)
    if reward.points > have:
        has = f"{have:,} {'point' if have == 1 else 'points'}"
        return None, (SHORT, f"This guest has {has}. {name} takes {reward.points:,}.")
    unit, amount = _takes(state, taxes, rules, digits, line.line_id, reward)
    if amount <= ZERO:
        return None, (FREE, WORDS[FREE])
    judged: dict[str, Any] = {
        "discount_id": ident,
        "reason": POINTS,
        "kind": "amount",
        "value": str(unit),
        "line_id": line.line_id,
        "points": reward.points,
        "guest": digits,
        "reward": reward.id,
        # who put it on, and whether a hub answered then, are the screen's to say; the rest is the hub's
        **{key: data[key] for key in ("applied_by", "by", "by_id") if isinstance(data.get(key), str)},
    }
    if grant is not None and approved:
        judged["approved_by"] = {"staff_id": grant.staff_id, "name": grant.name}
    return judged, None


__all__ = [
    "CLOSED",
    "DRINK",
    "FREE",
    "HAD",
    "MOVED",
    "NONE",
    "NOT_IT",
    "NO_GUEST",
    "SHORT",
    "UNKNOWN",
    "WORDS",
    "alcoholic",
    "gone",
    "is_trade",
    "listed",
    "named",
    "offers",
    "trade",
]
