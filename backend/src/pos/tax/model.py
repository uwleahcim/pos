"""Tax profile for one location and the arithmetic that turns taxable lines into tax lines."""

from __future__ import annotations

import json
import os
from collections.abc import Iterable, Mapping
from dataclasses import dataclass, field
from datetime import date
from decimal import Decimal
from pathlib import Path
from typing import Any

from ..money import STANDARD, cents

ZERO = Decimal(0)


@dataclass(frozen=True)
class Component:
    """One rate from one jurisdiction, e.g. Massachusetts meals tax 6.25%."""

    code: str
    name: str
    jurisdiction: str
    rate_pct: Decimal
    starts: date | None = None
    ends: date | None = None  # exclusive

    def live(self, on: date) -> bool:
        return (self.starts is None or on >= self.starts) and (self.ends is None or on < self.ends)


@dataclass(frozen=True)
class Group:
    code: str
    components: tuple[str, ...]


@dataclass(frozen=True)
class Rule:
    """For a tax class (and optionally an order type), which group applies; group None means exempt."""

    tax_class: str
    group: str | None
    order_type: str | None = None
    reason: str | None = None  # why it is exempt, for the report

    @property
    def specificity(self) -> int:
        return 1 if self.order_type else 0


@dataclass(frozen=True)
class TaxableLine:
    key: str  # line id, or "service_charge"
    tax_class: str
    amount: Decimal  # after the discounts that reduce the base


@dataclass(frozen=True)
class TaxLine:
    component: str
    name: str
    jurisdiction: str
    rate_pct: Decimal
    base: Decimal
    amount: Decimal

    def as_json(self) -> dict[str, Any]:
        return {
            "component": self.component,
            "name": self.name,
            "jurisdiction": self.jurisdiction,
            "rate_pct": str(self.rate_pct),
            "base": str(self.base),
            "amount": str(self.amount),
        }


@dataclass
class TaxProfile:
    location: str
    components: dict[str, Component] = field(default_factory=dict)
    groups: dict[str, Group] = field(default_factory=dict)
    rules: list[Rule] = field(default_factory=list)
    rounding: str = "check"  # check | line

    def rule_for(self, tax_class: str, order_type: str | None) -> Rule | None:
        matches = [
            r for r in self.rules if r.tax_class == tax_class and (r.order_type is None or r.order_type == order_type)
        ]
        return max(matches, key=lambda r: r.specificity, default=None)

    def compute(
        self,
        lines: Iterable[TaxableLine],
        order_type: str | None = None,
        on: date | None = None,
        cent_rule: str = STANDARD,
    ) -> list[TaxLine]:
        """Tax lines per component. A class with no rule is taxed by the rule for `default`, if any. Each
        tax is to the cent by `cent_rule` (`pos.money.ROUNDINGS`: the rule of the check it is worked out
        for), once for the check or line by line, as `rounding` says."""
        on = on or date.today()
        bases: dict[str, Decimal] = {}
        exact: dict[str, Decimal] = {}
        for line in lines:
            rule = self.rule_for(line.tax_class, order_type) or self.rule_for("default", order_type)
            if rule is None or rule.group is None:
                continue
            for code in self.groups[rule.group].components:
                component = self.components[code]
                if not component.live(on):
                    continue
                bases[code] = bases.get(code, ZERO) + line.amount
                share = line.amount * component.rate_pct / 100
                exact[code] = exact.get(code, ZERO) + (cents(share, cent_rule) if self.rounding == "line" else share)
        out = []
        for code in sorted(bases, key=lambda c: list(self.components).index(c)):
            component = self.components[code]
            out.append(
                TaxLine(
                    code,
                    component.name,
                    component.jurisdiction,
                    component.rate_pct,
                    cents(bases[code], cent_rule),
                    cents(exact[code], cent_rule),
                )
            )
        return out

    def table(self, order_type: str | None = None, on: date | None = None) -> dict[str, Any]:
        """What a screen needs to work a check's tax out the way `compute` does, for its own estimate while
        no hub answers: the rates in force on the day, in the order the tax lines come in, which of them tax
        each class of thing sold on this kind of order, and how the cents are rounded. A class that is not
        named is taxed as `default`, where there is one, and not at all where there is none; a class that
        names no rate is exempt."""
        on = on or date.today()
        live = [c for c in self.components.values() if c.live(on)]
        classes: dict[str, list[str]] = {}
        for tax_class in dict.fromkeys(rule.tax_class for rule in self.rules):
            rule = self.rule_for(tax_class, order_type)
            if rule is None:
                continue  # its rules are for other kinds of order: on this one it is taxed as `default`
            codes = self.groups[rule.group].components if rule.group is not None else ()
            classes[tax_class] = [code for code in codes if self.components[code].live(on)]
        return {
            "rounding": self.rounding,
            "rates": [
                {"component": c.code, "name": c.name, "jurisdiction": c.jurisdiction, "rate_pct": str(c.rate_pct)}
                for c in live
            ],
            "classes": classes,
        }

    # --- loading -------------------------------------------------------------------------------

    @classmethod
    def from_json(cls, data: Mapping[str, Any]) -> TaxProfile:
        profile = cls(location=data.get("location", ""), rounding=data.get("rounding", "check"))
        for c in data.get("components", ()):
            profile.components[c["code"]] = Component(
                c["code"],
                c["name"],
                c["jurisdiction"],
                Decimal(str(c["rate_pct"])),
                date.fromisoformat(c["starts"]) if c.get("starts") else None,
                date.fromisoformat(c["ends"]) if c.get("ends") else None,
            )
        for g in data.get("groups", ()):
            profile.groups[g["code"]] = Group(g["code"], tuple(g["components"]))
        for r in data.get("rules", ()):
            profile.rules.append(Rule(r["tax_class"], r.get("group"), r.get("order_type"), r.get("reason")))
        problems = profile.check()
        if problems:
            raise ValueError("; ".join(problems))
        return profile

    def check(self) -> list[str]:
        problems = []
        for g in self.groups.values():
            problems += [f"group {g.code}: unknown component {c}" for c in g.components if c not in self.components]
        problems += [
            f"rule {r.tax_class}: unknown group {r.group}" for r in self.rules if r.group and r.group not in self.groups
        ]
        if self.rounding not in ("check", "line"):
            problems.append(f"rounding {self.rounding!r}: want check or line")
        return problems


def massachusetts(local_option: bool = True, location: str = "Winchester") -> TaxProfile:
    """Massachusetts meals tax: 6.25% state on prepared food and drink, plus the 0.75% local option in towns
    that adopted it (Winchester has, for 7% in all). Alcohol at the table is a meal. Not legal advice."""
    components = [{"code": "ma_meals", "name": "MA meals tax", "jurisdiction": "Massachusetts", "rate_pct": "6.25"}]
    if local_option:
        components.append(
            {"code": "ma_local_meals", "name": f"{location} meals tax", "jurisdiction": location, "rate_pct": "0.75"}
        )
    return TaxProfile.from_json(
        {
            "location": location,
            "rounding": "check",
            "components": components,
            "groups": [{"code": "meals", "components": [c["code"] for c in components]}],
            "rules": [
                {"tax_class": "default", "group": "meals"},
                {"tax_class": "prepared_food", "group": "meals"},
                {"tax_class": "alcohol", "group": "meals"},
                {"tax_class": "beverage", "group": "meals"},
                {"tax_class": "service_charge", "group": "meals"},
                {"tax_class": "gratuity", "group": None, "reason": "a gratuity paid over to staff"},
                {"tax_class": "gift_card", "group": None, "reason": "not a sale of a meal"},
                {"tax_class": "deposit", "group": None, "reason": "a deposit is not a sale"},
            ],
        }
    )


def load_profile(path: str | None = None) -> TaxProfile:
    """`POS_TAX_PROFILE` names a JSON profile; without one, Massachusetts with Winchester's local option."""
    path = path if path is not None else os.environ.get("POS_TAX_PROFILE")
    if path:
        return TaxProfile.from_json(json.loads(Path(path).read_text()))
    return massachusetts()
