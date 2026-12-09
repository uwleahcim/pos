"""The printing's settings as the hub says them (`pos.api.printing`, `pos.api.bills`): the printers, what a
ticket says, which screens print nothing at which stations, and the guest's bill.

Each answers the same to whoever reads it and to the manager who just saved it, and is declared once. The
layouts of the papers are `pos.api.answers.layouts`."""

from __future__ import annotations

from typing import TypedDict


class PrinterNamed(TypedDict):
    """A printer as a screen offers it: its id, and the name that heads its tickets."""

    id: str
    name: str


class PrinterKept(TypedDict):
    """A printer as the setting keeps it (`pos.printing.printers.Printer.as_setting`)."""

    id: str
    station: str  # the name that heads its tickets
    stations: list[str]
    address: str
    dialect: str  # escpos | star | auto
    detected: str | None  # the language one set to `auto` was found to speak; null until it was asked
    fallbacks: list[str]  # ids of the printers that print for it when it does not answer
    tickets: str  # one | each: a send prints one ticket, or one for each station
    groups: list[list[str]]  # the stations that share a ticket all the same


class PrintersKept(TypedDict):
    """`GET` and `PUT /settings/printers`. `source` says where the printers come from: `settings`, or `env`
    (POS_PRINTERS on a hub whose setting is still empty), or `none`."""

    printers: list[PrinterKept]
    takeout_station: str | None
    bag_stations: list[str]
    source: str


class TicketsKept(TypedDict):
    """`GET` and `PUT /settings/tickets`: what a kitchen ticket says and which slips print."""

    numbered: bool
    also_at: bool
    paid: bool
    moved: bool
    pack: bool


class TicketSkip(TypedDict):
    device: str
    stations: list[str]


class TicketSkipsKept(TypedDict):
    """`GET` and `PUT /settings/ticket_skips`: the screens whose dishes print nothing at some stations."""

    screens: list[TicketSkip]


class BillKept(TypedDict):
    """`GET` and `PUT /settings/bill`: where the guest's bill prints and what stands at its top and foot,
    with what a screen needs to offer a printer."""

    printer: str | None  # null: the takeout station's, else the first
    header: list[str]
    footer: list[str]
    printers: list[PrinterNamed]
    prints_at: str | None  # null with no printer at all
    usual: str | None


__all__ = ["BillKept", "PrinterNamed", "PrintersKept", "TicketSkipsKept", "TicketsKept"]
