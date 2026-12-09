"""Which profile a paper is printed with (part of `pos.printing.layouts`).

`match_profile` finds the first enabled profile whose conditions fit the paper (its order type, station,
kind of ticket, whether the check is paid), or the default of the paper's document type.
"""

from __future__ import annotations

from collections.abc import Iterable, Mapping, Sequence
from typing import Any

from ..bill import ZERO, Bill
from ..labels import BagLabels
from ..pack import PackSheet
from ..ticket import Ticket
from .context import decimal_of

# Matching a paper to its active profile --------------------------------------------------------------------


def _norm_ticket_order_type(ticket: Ticket) -> str:
    if ticket.tab:
        return "tab"
    raw = ticket.order_type.replace(" ", "_").lower()
    if raw == "delivery":
        return "delivery"
    if raw == "catering" or ticket.channel == "catering":
        return "catering"
    if raw in ("dine_in", "dine") or (ticket.table and not ticket.order_no and not ticket.channel):
        return "dine_in"
    return "takeout"


def match_profile(
    layouts: Mapping[str, Any] | None,
    paper: Ticket | Bill | PackSheet | BagLabels,
    *,
    stations: Iterable[str | None] = (),
) -> dict[str, Any] | None:
    """Finds the first enabled profile in `layouts` that matches `paper`, or the `doc_type`'s default."""
    if not layouts:
        return None
    kept = layouts.get("profiles")
    if not isinstance(kept, Sequence):
        return None
    profiles: Sequence[dict[str, Any]] = kept
    if isinstance(paper, Ticket):
        dtype = "ticket"
        otype = _norm_ticket_order_type(paper)
        st_codes = {s for s in stations if isinstance(s, str) and s}
        is_bag = paper.money is not None or paper.bag is not None or paper.by_bag
        for p in profiles:
            if p.get("doc_type") != dtype or not p.get("enabled", True):
                continue
            if p.get("is_default"):
                return p
            m = p.get("match") or {}
            if m.get("order_types") and otype not in m["order_types"]:
                continue
            if m.get("stations") and not (st_codes & set(m["stations"])):
                continue
            if m.get("ticket_kinds") and paper.kind not in m["ticket_kinds"]:
                continue
            if m.get("bag_copy") is not None and bool(m["bag_copy"]) != is_bag:
                continue
            return p
    elif isinstance(paper, Bill):
        dtype = "bill"
        otype = paper.order_type or ("delivery" if paper.deliver else "dine_in")
        pay_state = "paid" if paper.is_paid or (paper.due is not None and decimal_of(paper.due) <= ZERO) else "unpaid"
        for p in profiles:
            if p.get("doc_type") != dtype or not p.get("enabled", True):
                continue
            if p.get("is_default"):
                return p
            m = p.get("match") or {}
            if m.get("payment_state", "any") not in ("any", pay_state):
                continue
            if m.get("order_types") and otype not in m["order_types"]:
                continue
            return p
    elif isinstance(paper, PackSheet):
        for p in profiles:
            if p.get("doc_type") == "pack" and p.get("enabled", True):
                return p
    elif isinstance(paper, BagLabels):
        for p in profiles:
            if p.get("doc_type") == "labels" and p.get("enabled", True):
                return p
    return None
