"""What a delivery costs the customer: a fee by how far it goes, or by how long the drive is (docs/delivery.md).

The location lists its own prices (the `delivery_fee` setting, `clean_delivery_fee` here): whether it
charges at all (off to start, so nothing is added to anybody's check until the owner says what it is),
whether it goes by miles or by the minutes of the drive, and its bands in order, each "up to so far, this
much". The band a delivery falls in is picked when the order is taken.

What was picked is an order field, `delivery_fee`, set like any field (`set_field`), so a hub that does not
know it simply keeps nothing. A screen says only which band: `{"up_to": "2.5"}`, or `{"up_to": null}` for
no fee on purpose (a regular, a mistake of the restaurant's), or nothing at all to take the answer back. The
hub fills in the rest before it is stored (`fee_ops`), as it prices a dish: what that band costs now, what it
goes by and whether the fee is taxed. So an order keeps the fee it was given when the prices change later,
and no screen can make up an amount. A band the location does not list is left out and reported, like a
refused discount.

With a map service on the hub (`pos.maps`) the form asks how far the address is and picks the band for it
(`band_for`); whoever takes the order can still tap another. What the map said then travels with the pick,
`{"up_to": "4.5", "measured": {"miles": "3.2", "minutes": 9}}`, and is kept beside the fee, so the history of
a check shows a fee that was picked against the map. It is what the screen was told, kept as a note: it
never changes what the band costs.

That note is also how a customer's distance is remembered ("Customers who order again" in the guide). The
hub's answer says which service measured it and from which address of the restaurant's (`service`, and
`from`, a mark of that address: `pos.maps.origin_mark`), the pick carries both, and the next time the same
number orders to the same address the hub reads the figures off that order (`saved_trip`)
and asks nobody. Nothing is kept anywhere but on the customer's own orders.

Not every service lets its figures be kept (`pos.maps.may_keep`: Google's terms do not). What such a service
said picks the band on the form and goes no further: `fee_ops` leaves it off the order, and leaves off
figures that do not say who measured them, since nobody can tell whose terms those fall under.

A delivery that goes further than the last band reaches has no price on the list. Where the location allows it
(`custom` in the setting, on to start), whoever takes the order types what that one costs (the owner's words,
2026-11-27: "Allow custom delivery fee for distance more than the max delivery fee distance in the delivery
fee settings"). A screen then says the amount in place of a band, `{"custom": "12.50"}`, and the order carries
`{"by": "custom", "up_to": null, "amount": "12.50"}`, with whether the fee is taxed filled in as for a band. It
is the one amount a screen may say: it is above nothing, it is refused where the location does not allow it,
and the history of the check says who typed it. The hub does not check how far the address is: with no map
service nobody knows but whoever took the order, and anybody who takes orders may already pick any band, or
no fee.

An order that came from the restaurant's website was charged its fee there (`pos.online.place`): it carries
what that was, `{"by": "online", "up_to": null, "amount": "5.00"}`, with no band, and is charged it like any
other. Only the hub writes one: a screen that names no band says no fee, as ever.

The check charges it only while the order is a delivery (`pos.orders.check`): one changed to pickup keeps
what was picked and is charged nothing. It is a charge of its own on the check and on the bill, "Delivery
fee", and it is in the sales with the other charges; it is never a gratuity, and nothing here says who the
money goes to.
"""

from __future__ import annotations

import re
from collections.abc import Callable, Mapping
from dataclasses import replace
from decimal import Decimal, InvalidOperation
from typing import Any

from ..customers import LOOK_AT, SHORTEST, Store
from ..maps import may_keep, miles_text, same_address
from ..money import money as read_money
from ..sync.oplog import FEE_ONLINE, ORDER_FIELDS, Op, is_delivery, phone_digits

FIELD = "delivery_fee"
CHARGE_ID = "fee:delivery"
"""The fee's row among a check's charges. Not `delivery_fee`: that is a charge rule's code in the pricing
rules, and a rule's code on a row means the rule put it there."""
CHARGE_NAME = "Delivery fee"
TAX_CLASS = "delivery_fee"
"""What a taxed fee is taxed as: by the profile's own rule for it, else by its default rule."""
MEASURES = ("miles", "minutes")
ONLINE = FEE_ONLINE
"""What a fee goes by when the customer was charged it on the restaurant's website: no band, the amount alone.
The order log names the word (`pos.sync.oplog`), for whoever writes such an order."""
CUSTOM = "custom"
"""What a fee goes by when whoever took the order typed it, for a delivery further than the last band reaches:
no band, the amount alone. It is also what a screen says the amount under, and the setting's switch for it."""
MILES_MAX = Decimal(100)
MINUTES_MAX = Decimal(240)
FEE_MAX = Decimal("999.99")
BANDS_MAX = 8
"""One screenful of buttons on a phone, beside "No fee"."""
ZERO = Decimal(0)
CENT = Decimal("0.01")
HUNDREDTH = Decimal("0.01")
"""How fine a band's miles may be listed, and how fine the map's are read: "up to 0.25 miles"."""
MEASURED_MILES_MAX = Decimal(1000)
MEASURED_MINUTES_MAX = 24 * 60
"""What the map may have said and still be kept: further is no delivery."""
_SERVICE = re.compile(r"[a-z][a-z0-9_-]{0,23}")
_MARK = re.compile(r"[0-9a-f]{8}")


def measure(value: Any, by: str) -> Decimal | None:
    """How far a band reaches, read: miles to a hundredth (0.25, 1.5), whole minutes, above nothing and within
    reason. None when it is no such number."""
    if isinstance(value, bool) or not isinstance(value, int | float | str | Decimal):
        return None
    try:
        number = Decimal(str(value).strip())
    except InvalidOperation:
        return None
    if not number.is_finite() or number <= ZERO:
        return None
    step, most = (HUNDREDTH, MILES_MAX) if by == "miles" else (Decimal(1), MINUTES_MAX)
    if number > most or number != number.quantize(step):
        return None
    return number


def measure_text(number: Decimal) -> str:
    """A band's reach as it is stored and compared: "2", "2.5", "0.25", "10"."""
    return format(number.normalize(), "f")


def money(value: Any) -> Decimal | None:
    """A fee, read: dollars and cents, nothing below zero. None when it is no such amount."""
    return read_money(value, most=FEE_MAX)


def band_of(setting: Mapping[str, Any], up_to: Any) -> dict[str, str] | None:
    """The band of the location's list that reaches `up_to`, or None: no such band, or no fee is charged."""
    by = setting.get("by")
    reach = measure(up_to, by) if isinstance(by, str) and by in MEASURES else None
    if reach is None or not isinstance(by, str) or setting.get("enabled") is not True:
        return None
    for band in setting.get("bands") or ():
        if measure(band.get("up_to"), by) == reach:
            return {"up_to": measure_text(reach), "fee": str(band["fee"])}
    return None


def band_for(setting: Mapping[str, Any], miles: Decimal, minutes: int) -> dict[str, str] | None:
    """The band a delivery this far falls in: the nearest one of the location's list that reaches it. None
    when it is further than the last band reaches, or no fee is charged."""
    by = setting.get("by")
    if setting.get("enabled") is not True or by not in MEASURES:
        return None
    far = miles if by == "miles" else Decimal(minutes)
    reaches = [(measure(band.get("up_to"), by), band) for band in setting.get("bands") or ()]
    for reach, band in sorted(((r, b) for r, b in reaches if r is not None), key=lambda entry: entry[0]):
        if far <= reach:
            return {"up_to": measure_text(reach), "fee": str(band["fee"])}
    return None


def measured_of(value: Any) -> dict[str, Any] | None:
    """What the map said of a delivery, as a pick carries it: `{"miles": "3.2", "minutes": 9}`, and, when
    the hub said them, which service measured it and the mark of the address it was measured from
    (`"service": "geocodio", "from": "3fa9c2d1"`). The two go together or not at all: figures without them
    are a note on the order and are never handed to the customer's next one. None when the pick carries
    nothing of the map, or it cannot be read."""
    told = value.get("measured") if isinstance(value, Mapping) else None
    if not isinstance(told, Mapping):
        return None
    miles, minutes = told.get("miles"), told.get("minutes")
    if isinstance(miles, bool) or not isinstance(miles, int | float | str | Decimal):
        return None
    if isinstance(minutes, bool) or not isinstance(minutes, int) or not 0 < minutes <= MEASURED_MINUTES_MAX:
        return None
    try:
        far = Decimal(str(miles).strip())
    except InvalidOperation:
        return None
    if not far.is_finite() or far < ZERO or far > MEASURED_MILES_MAX or far != far.quantize(HUNDREDTH):
        return None
    kept: dict[str, Any] = {"miles": miles_text(far), "minutes": minutes}
    service, mark = told.get("service"), told.get("from")
    if isinstance(service, str) and isinstance(mark, str) and _SERVICE.fullmatch(service) and _MARK.fullmatch(mark):
        kept.update({"service": service, "from": mark})
    return kept


def custom_allowed(setting: Mapping[str, Any]) -> bool:
    """Whether whoever takes an order may type the fee of a delivery further than the last band reaches: the
    location charges a fee, lists a price to be further than, and has not turned the custom fee off."""
    return setting.get("enabled") is True and bool(setting.get("bands")) and setting.get(CUSTOM) is not False


def fee_of(fields: Mapping[str, Any]) -> dict[str, Any] | None:
    """What an order carries of its delivery fee, or None while nobody said: `amount` (dollars, "0.00" for
    no fee on purpose), `by` and `up_to` (the band it was picked by; None with no fee), `taxed`, and, only
    when the map was asked, `measured`: what it said of the address when the fee was picked. A fee charged
    on the website goes by `online` and has no band; nor has one that was typed for a delivery further than
    the bands reach, which goes by `custom`."""
    value = fields.get(FIELD)
    if not isinstance(value, Mapping):
        return None
    amount = money(value.get("amount"))
    if amount is None:
        return None
    by = value.get("by")
    if by == ONLINE and amount > ZERO:
        return {"by": ONLINE, "up_to": None, "amount": str(amount), "taxed": value.get("taxed") is True}
    measured = measured_of(value)
    told = {} if measured is None else {"measured": measured}
    if by == CUSTOM and amount > ZERO:
        return {"by": CUSTOM, "up_to": None, "amount": str(amount), "taxed": value.get("taxed") is True, **told}
    reach = measure(value.get("up_to"), by) if by in MEASURES else None
    if reach is None:
        return {"by": None, "up_to": None, "amount": "0.00", "taxed": False, **told} if amount == ZERO else None
    return {"by": by, "up_to": measure_text(reach), "amount": str(amount), "taxed": value.get("taxed") is True, **told}


def saved_trip(store: Store, phone: object, address: str, mark: str) -> dict[str, Any] | None:
    """How far this customer's address is, as the map said it the last time a delivery of theirs went
    there: `{"miles", "minutes", "service", "from"}`, read off their newest delivery to that address that
    has the figures. None when there is none: another number, another address (the case and the spaces
    aside), figures measured from another address of the restaurant's (`mark` is today's,
    `pos.maps.origin_mark`), or an order that was voided. Like the customer's card (`pos.customers`), it
    opens only the customer's own newest orders."""
    digits = phone_digits(phone)
    if len(digits) < SHORTEST or not address.strip():
        return None
    entries = [e for e in store.index(phone=digits) if e.status != "void" and e.first_ms is not None]
    entries.sort(key=lambda e: (e.first_ms, e.order_id), reverse=True)
    for state in store.views(entries[:LOOK_AT]):
        if not is_delivery(state.fields) or not same_address(state.fields.get("address"), address):
            continue
        measured = (fee_of(state.fields) or {}).get("measured")
        if measured is not None and measured.get("from") == mark and may_keep(measured.get("service")):
            return dict(measured)
    return None


def fee_charged(fields: Mapping[str, Any]) -> dict[str, Any] | None:
    """The fee to put on this order's check, or None: it is charged only while the order is a delivery, and
    only when there is something to charge."""
    fee = fee_of(fields)
    if fee is None or not is_delivery(fields) or Decimal(fee["amount"]) <= ZERO:
        return None
    return fee


def fee_ops(setting: Callable[[], Mapping[str, Any]], ops: list[Op]) -> tuple[list[Op], list[dict[str, Any]]]:
    """Fill in every newly picked fee before it is stored: the band's price as the location lists it now,
    what it goes by and whether it is taxed. A band the location does not list is left out and reported;
    whatever else its operation says of the order goes through without it. So is a typed amount (`custom`)
    where the location does not allow one, or that is no amount above nothing. `setting` reads the location's
    `delivery_fee` setting, and is asked only when an operation picks a band or types an amount."""
    if not any(_picks(op) for op in ops):
        return ops, []
    listed: Mapping[str, Any] | None = None
    kept: list[Op] = []
    refused: list[dict[str, Any]] = []
    for op in ops:
        if _picks(op):
            data = dict(op.data)
            wanted = data[FIELD]
            problem = None
            if wanted is None or wanted is False:
                data[FIELD] = None  # the answer taken back: nobody said what the delivery costs
            elif not isinstance(wanted, Mapping):
                problem = "a delivery fee names the band it was picked by"
            elif wanted.get(CUSTOM) is not None:
                listed = setting() if listed is None else listed
                typed = money(wanted[CUSTOM])
                if wanted.get("up_to") is not None:
                    problem = "a delivery fee is a band of the list or a typed amount, not both"
                elif listed.get("enabled") is not True:
                    problem = "no delivery fee is charged here"
                elif not custom_allowed(listed):
                    problem = "a delivery fee cannot be typed here: pick one of the listed prices"
                elif typed is None or typed <= ZERO:
                    problem = f"a typed delivery fee is dollars and cents, from 0.01 to {FEE_MAX}"
                else:
                    data[FIELD] = {
                        "by": CUSTOM,
                        "up_to": None,
                        "amount": str(typed),
                        "taxed": listed.get("taxed") is True,
                    }
                    if (told := _kept(wanted)) is not None:
                        data[FIELD]["measured"] = told
            elif wanted.get("up_to") is None:
                data[FIELD] = {"up_to": None, "amount": "0.00"}  # no fee, on purpose
                if (told := _kept(wanted)) is not None:
                    data[FIELD]["measured"] = told
            else:
                listed = setting() if listed is None else listed
                band = band_of(listed, wanted["up_to"])
                if band is None:
                    problem = (
                        "no delivery fee is charged here"
                        if listed.get("enabled") is not True
                        else f"no delivery fee is listed for up to {wanted['up_to']} {listed.get('by')}"
                    )
                else:
                    data[FIELD] = {
                        "by": listed["by"],
                        "up_to": band["up_to"],
                        "amount": band["fee"],
                        "taxed": listed.get("taxed") is True,
                    }
                    if (told := _kept(wanted)) is not None:
                        data[FIELD]["measured"] = told
            if problem:
                refused.append({"op_id": op.op_id, "error": "invalid_delivery_fee", "message": problem})
                del data[FIELD]
                if op.kind != "create" and not any(name in ORDER_FIELDS for name in data):
                    continue  # it said nothing else of the order
            op = replace(op, data=data)
        kept.append(op)
    return kept, refused


def _kept(wanted: Any) -> dict[str, Any] | None:
    """What the map said, as a pick may put it on the order: only figures that say who measured them, and
    only of a service whose terms let them be kept."""
    told = measured_of(wanted)
    return told if told is not None and may_keep(told.get("service")) else None


def _picks(op: Op) -> bool:
    return op.kind in ("create", "set_field") and FIELD in op.data


# --- its setting, as a manager may set it -------------------------------------------------------------------------

ORIGIN_MAX = 200
"""The restaurant's own address for the delivery fee: as long as an order's address may be."""
DEFAULT_DELIVERY_FEE: dict[str, Any] = {
    "enabled": False,
    "by": "miles",
    "bands": [],
    "taxed": False,
    "origin": "",
    "custom": True,
}
"""The `delivery_fee` setting to start with. Off, with no prices: a fee is the owner's to set, and nothing is added
to a check until it is."""


def clean_delivery_fee(data: Mapping[str, Any]) -> dict[str, Any]:
    """The delivery fee as the app may set it, checked: `enabled`, whether a fee is charged; `by`, miles or
    minutes; `bands`, a list of `{up_to, fee}` (miles to a hundredth or whole minutes, and dollars), kept in
    order of how far they reach; `taxed`, whether sales tax is charged on the fee; `origin`, the
    restaurant's own address, where every delivery starts when the distance is looked up (`pos.maps`; empty:
    nothing is looked up); `custom`, whether whoever takes an order may type the fee of a delivery that goes
    further than the last band reaches (on unless it is turned off). Charged, it needs at least one band. A
    band may cost nothing (free close by). Raises ValueError on a bad value."""
    out: dict[str, Any] = {}
    for name in ("enabled", "taxed", "custom"):
        value = data.get(name, DEFAULT_DELIVERY_FEE[name])
        if not isinstance(value, bool):
            raise ValueError(f"{name} must be true or false")
        out[name] = value
    by = str(data.get("by") or DEFAULT_DELIVERY_FEE["by"]).strip().lower()
    if by not in MEASURES:
        raise ValueError("by must be miles or minutes")
    told = data.get("origin")
    if told is not None and not isinstance(told, str):
        raise ValueError("origin is the restaurant's own address, as one line")
    origin = " ".join((told or "").split())
    if len(origin) > ORIGIN_MAX:
        raise ValueError(f"the restaurant's address is at most {ORIGIN_MAX} letters")
    raw = data.get("bands")
    raw = [] if raw is None else raw
    if not isinstance(raw, list | tuple) or not all(isinstance(entry, Mapping) for entry in raw):
        raise ValueError("bands must be a list of {up_to, fee}")
    if out["enabled"] and not raw:
        raise ValueError("list at least one distance and what it costs, or turn the fee off")
    if len(raw) > BANDS_MAX:
        raise ValueError(f"at most {BANDS_MAX} bands, so they fit one screen")
    bands: dict[Any, str] = {}
    for entry in raw:
        reach = measure(entry.get("up_to"), by)
        if reach is None:
            raise ValueError(
                f"a band reaches up to a number of miles, to a hundredth, from 0.01 to {MILES_MAX}"
                if by == "miles"
                else f"a band reaches up to a whole number of minutes, from 1 to {MINUTES_MAX}"
            )
        if reach in bands:
            raise ValueError(f"up to {measure_text(reach)} {by} is listed twice")
        fee = money(entry.get("fee"))
        if fee is None:
            raise ValueError(f"a fee is dollars and cents, from 0.00 to {FEE_MAX}")
        bands[reach] = str(fee)
    return {
        "enabled": out["enabled"],
        "by": by,
        "bands": [{"up_to": measure_text(reach), "fee": bands[reach]} for reach in sorted(bands)],
        "taxed": out["taxed"],
        "origin": origin,
        "custom": out["custom"],
    }


__all__ = [
    "BANDS_MAX",
    "CHARGE_ID",
    "CHARGE_NAME",
    "CUSTOM",
    "DEFAULT_DELIVERY_FEE",
    "FEE_MAX",
    "FIELD",
    "MEASURES",
    "MILES_MAX",
    "MINUTES_MAX",
    "ONLINE",
    "ORIGIN_MAX",
    "TAX_CLASS",
    "band_for",
    "band_of",
    "clean_delivery_fee",
    "custom_allowed",
    "fee_charged",
    "fee_of",
    "fee_ops",
    "measure",
    "measure_text",
    "measured_of",
    "money",
]
