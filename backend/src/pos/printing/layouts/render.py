"""The layout renderer (part of `pos.printing.layouts`).

Once a profile is no longer the standard layout of its document type, its paper is made here: the
renderer walks the profile's `elements` in the manager's order (`render_ticket_layout`,
`render_bill_layout`, `render_pack_layout`, `render_labels_layout`), with 2D rows and boxes
(`_render_grid_row`, `_render_box`) and the elements that are no field of the paper: a logo, a 2D barcode,
a custom text, a tip guide, a rule, a spacer (`_render_custom_element`). `render_paper_with_profile` is the
way in: the standard renderer for a profile nobody changed, this one for the rest.
"""

from __future__ import annotations

import logging
import time
from collections.abc import Callable, Iterable, Mapping, Sequence
from decimal import Decimal
from typing import Any

from ...localtime import clock_words
from ...menu.kitchen_names import CHINESE, ENGLISH
from ...money import cents, round_ups, rule_of
from ...orders.bags import bag_title, by_bag
from ...restaurant import Restaurant
from .. import barcodes
from ..bill import ZERO, Bill, date_words, render_bill
from ..escpos import Builder
from ..labels import BagLabels, render_labels
from ..pack import HANDOVER_WORDS, PackSheet, how_many, render_pack
from ..script import ScriptBuilder
from ..ticket import NOTED, SAME_BAG, TEST_WORDS, Ticket, TicketLine, Words, builder, in_print_order, render
from .context import (
    bill_channel_and_server,
    bill_delivery_parts,
    bill_sums_parts,
    context_of,
    decimal_of,
    interpolate,
    place_of,
)
from .defaults import is_standard_profile

log = logging.getLogger(__name__)

_ADDRESS_TOKENS = ("{address}", "{address_url}", "{maps_url}")
_LEFT_OFF_SAID: dict[str, float] = {}
"""When the log last said that a code of a kind was left off a paper."""


def _options(el: Mapping[str, Any]) -> Mapping[str, Any]:
    """What a field of a layout is told of how to draw itself: nothing where the layout holds anything but a
    map under that name."""
    opts = el.get("options")
    return opts if isinstance(opts, Mapping) else {}


def _language(opts: Mapping[str, Any]) -> str | None:
    """The one language a Dishes field prints its dishes in (`show_english`, `show_chinese`:
    `pos.menu.kitchen_names`), or None for both, as a paper always printed them. Neither is both as well:
    no layout is kept that way (`clean`), and a dish is never left with no name on its paper."""
    english = opts.get("show_english", True) is not False
    chinese = opts.get("show_chinese", True) is not False
    if english == chinese:
        return None
    return ENGLISH if english else CHINESE


UNDER = "  "
"""What a dish's other name begins with where it stands under the first (`names_stacked`): the two spaces
a line too long for the paper goes on with (`escpos.wrapped`), so a second name is read as the name going
on, stands clear of the dish's choices further in, and goes on itself, when it is long, where it began."""


def _named(line: TicketLine, opts: Mapping[str, Any]) -> tuple[TicketLine, Words | None]:
    """A dish as a Dishes field with these options names it (`TicketLine.arranged`), and what it prints
    under each of the dish's words: one language alone, or both, which is side by side with the Chinese
    first unless the field says the English first (`english_first`) or one name above the other
    (`names_stacked`)."""
    return line.arranged(
        _language(opts),
        english_first=opts.get("english_first") is True,
        stacked=opts.get("names_stacked") is True,
    )


def _one_line(text: str) -> str:
    """What a placeholder of several lines (`{restaurant_hours}`) put into a 2D barcode or its caption, on
    one line."""
    return ", ".join(part.strip() for part in text.split("\n") if part.strip())


def _fits(symbology: str, data: str) -> bool:
    """Whether a 2D barcode of this kind holds all of the data. One that does not is left off its paper,
    its caption with it: a code of the start of a link leads somewhere else, and the paper prints all the
    same. The log says so once a minute for a kind, with the sizes alone, as the data can be an address."""
    over = barcodes.too_much(symbology, data)
    if over is None:
        return True
    now = time.monotonic()
    if now - _LEFT_OFF_SAID.get(symbology, float("-inf")) >= 60:
        _LEFT_OFF_SAID[symbology] = now
        log.warning("printing: a 2D barcode was left off a paper: its data is %s", over)
    return False


def _render_custom_element(
    b: Builder,
    el: Mapping[str, Any],
    ctx: Mapping[str, str],
    logos_by_id: Mapping[str, Mapping[str, Any]],
) -> None:
    kind = el.get("kind")
    if kind == "divider":
        b.rule(style=str(el.get("style") or "dashed"))
    elif kind == "spacer":
        b.feed(int(el.get("lines") or 1))
    elif kind == "custom_text":
        raw = str(el.get("text") or "")
        rendered = interpolate(raw, ctx)
        if not rendered.strip():
            return
        size = str(el.get("size") or "normal")
        bold = bool(el.get("bold"))
        invert = bool(el.get("invert"))
        align = str(el.get("align") or "center")
        for line in rendered.split("\n"):
            b.line(line, bold=bold, invert=invert, size=size, align=align)
    elif kind == "barcode_2d":
        raw_data = str(el.get("data") or "")
        if any(tok in raw_data for tok in _ADDRESS_TOKENS) and not ctx.get("address"):
            return
        data = _one_line(interpolate(raw_data, ctx)) or ctx.get("order_id") or "POS"
        sym = str(el.get("symbology") or "qr")
        if not _fits(sym, data):
            return
        size = str(el.get("size") or "medium")
        align = str(el.get("align") or "center")
        b.barcode_2d(data, symbology=sym, size=size, align=align)
        caption = _one_line(interpolate(str(el.get("caption") or ""), ctx))
        if caption:
            b.line(caption, align=align, size="small")
    elif kind == "logo":
        lid = str(el.get("logo_id") or "")
        logo = logos_by_id.get(lid) or (next(iter(logos_by_id.values())) if not lid and logos_by_id else None)
        if logo is not None:
            b.bitmap(
                int(logo["width"]),
                int(logo["height"]),
                str(logo["bits_b64"]),
                size=str(el.get("size") or "medium"),
                align=str(el.get("align") or "center"),
            )
    elif kind == "tip_guide":
        base_key = "total" if el.get("tip_base") == "after_tax" else "subtotal"
        base_amt = decimal_of(ctx.get(base_key) or ctx.get("total"))
        size = str(el.get("size") or "normal")
        align = str(el.get("align") or "center")
        raw_pcts = el.get("percents")
        pcts = [int(p) for p in raw_pcts] if isinstance(raw_pcts, list | tuple) else [18, 20, 25]
        parts: list[str] = []
        if base_amt > ZERO and pcts:
            # (to the cent by the rule of the bill's check, as the guest's display says the same tip:
            # pos.guest_display)
            rule = rule_of(ctx.get("cent_rule"))
            parts = [f"{p}%: ${cents(base_amt * Decimal(p) / Decimal(100), rule):,.2f}" for p in pcts]
        # the round-ups go by the total with tax, whatever the percentages are of, as on the guest's display
        ups = [
            f"To ${to:,.0f}: ${amount:,.2f}"
            for _, to, amount in round_ups(decimal_of(ctx.get("total")), el.get("round_ups") or ())
        ]
        if parts or ups:
            b.line("Suggested tip", bold=True, align=align, size=size)
            if parts:
                b.line("   ".join(parts), align=align, size=size)
            if ups:
                b.line("   ".join(ups), align=align, size=size)
        if el.get("tip_line", True):
            b.feed(1)
            b.columns("Tip:", "________________", size=size)
            b.columns("Total:", "________________", bold=True, size=size)
        if el.get("signature_line"):
            b.feed(1)
            b.columns("Sign:", "________________________", size=size)


# Document layout renderers ---------------------------------------------------------------------------------


def _dots_for(profile: Mapping[str, Any], default_dots: int) -> int:
    return 384 if profile.get("paper_width") == "58mm" else default_dots


def _profile_has_enabled_field(elements: Iterable[Any], field_name: str) -> bool:
    for el in elements:
        if not isinstance(el, Mapping) or not el.get("enabled", True):
            continue
        if el.get("kind") == "field" and el.get("field") == field_name:
            return True
        if el.get("kind") == "grid_row" and _profile_has_enabled_field(
            (sub for c in (el.get("cells") or ()) if isinstance(c, Mapping) for sub in (c.get("elements") or ())),
            field_name,
        ):
            return True
        if el.get("kind") == "box" and _profile_has_enabled_field(el.get("elements") or (), field_name):
            return True
    return False


def _line_to_sign(b: Builder) -> int:
    """How long the line after "Packed by" and "Checked by" is: thirty, or what is left of a narrower paper,
    cell or box once the words are on it, so that the words and the line stay on one line."""
    return max(6, min(30, b.chars - 12))


def _box_inner_dots(eff_dots: int, style: str, margin: int, padding: int, *, invert: bool = False) -> int:
    bw = {"none": 0, "solid": 2, "dashed": 2, "double": 6, "stars": 10}.get(style, 2)
    inv_rim = 3 if (invert and style != "none") else 0
    min_inner = min(64, max(24, eff_dots - 2 * (bw + inv_rim) - 8))
    eff_margin = min(max(0, min(96, margin)), max(0, (eff_dots - min_inner - 2 * (bw + inv_rim)) // 2))
    box_w = max(24, eff_dots - 2 * eff_margin)
    req_pad = max(4 if invert else 0, min(36, padding))
    eff_pad = min(req_pad, max(0, (box_w - min_inner - 2 * (bw + inv_rim)) // 2))
    return max(24, box_w - 2 * (bw + inv_rim + eff_pad))


def _render_grid_row(
    b: Builder,
    el: Mapping[str, Any],
    eff_dots: int,
    emit_one: Callable[[Builder, Mapping[str, Any]], None],
) -> None:
    raw_cells = el.get("cells")
    if not isinstance(raw_cells, Sequence) or not raw_cells:
        return
    collapse = el.get("collapse_empty", True) is not False
    border = str(el.get("border") or "none")
    valign = str(el.get("valign") or "top")
    raw_gap = el.get("gap")
    raw_pad = el.get("padding")
    gap = int(raw_gap) if isinstance(raw_gap, int) and not isinstance(raw_gap, bool) else 16
    padding = int(raw_pad) if isinstance(raw_pad, int) and not isinstance(raw_pad, bool) else 6

    total_flex = sum(max(1, min(12, int(c.get("flex") or 1))) for c in raw_cells if isinstance(c, Mapping)) or 1
    rendered_cells: list[dict[str, Any]] = []
    for cell in raw_cells:
        if not isinstance(cell, Mapping):
            continue
        flex = max(1, min(12, int(cell.get("flex") or 1)))
        approx_dots = max(64, (eff_dots * flex) // total_flex)
        cell_sb = ScriptBuilder(dots=approx_dots, chars_per_line=max(6, approx_dots // 12), inside=True)
        _emit_profile_elements(cell_sb, cell.get("elements") or (), approx_dots, emit_one)
        if not cell_sb.steps and collapse:
            continue
        rendered_cells.append({"flex": flex, "invert": bool(cell.get("invert")), "steps": cell_sb.steps})

    if not rendered_cells or not any(c["steps"] for c in rendered_cells):
        return
    b.grid(rendered_cells, border=border, valign=valign, gap=gap, padding=padding)


def _render_box(
    b: Builder,
    el: Mapping[str, Any],
    eff_dots: int,
    emit_one: Callable[[Builder, Mapping[str, Any]], None],
) -> None:
    raw_sub = el.get("elements")
    if not isinstance(raw_sub, Sequence) or not raw_sub:
        return
    style = str(el.get("style") or "solid")
    raw_margin = el.get("margin")
    raw_pad = el.get("padding")
    margin = int(raw_margin) if isinstance(raw_margin, int) and not isinstance(raw_margin, bool) else 12
    padding = int(raw_pad) if isinstance(raw_pad, int) and not isinstance(raw_pad, bool) else 12
    invert = bool(el.get("invert"))
    collapse = el.get("collapse_empty", True) is not False

    inner_dots = _box_inner_dots(eff_dots, style, margin, padding, invert=invert)
    box_sb = ScriptBuilder(dots=inner_dots, chars_per_line=max(6, inner_dots // 12), inside=True)
    _emit_profile_elements(box_sb, raw_sub, inner_dots, emit_one)
    if not box_sb.steps:
        if collapse:
            return
        box_sb.line("")
    b.box(box_sb.steps, style=style, margin=margin, padding=padding, invert=invert)


def _emit_profile_elements(
    b: Builder,
    elements: Iterable[Any],
    eff_dots: int,
    emit_one: Callable[[Builder, Mapping[str, Any]], None],
) -> None:
    for el in elements:
        if not isinstance(el, Mapping) or not el.get("enabled", True):
            continue
        if el.get("kind") == "grid_row":
            _render_grid_row(b, el, eff_dots, emit_one)
        elif el.get("kind") == "box":
            _render_box(b, el, eff_dots, emit_one)
        else:
            emit_one(b, el)


def render_ticket_layout(
    ticket: Ticket,
    profile: Mapping[str, Any],
    *,
    logos: Sequence[Mapping[str, Any]] = (),
    dots: int = 576,
    font: str | None = None,
    beep: bool = True,
    dialect: str = "escpos",
    location: str = "",
    place: Restaurant | None = None,
) -> bytes:
    eff_dots = _dots_for(profile, dots)
    page_b = builder(dialect, dots=eff_dots, font=font)
    if beep:
        loud = ("modify", "void", "allergy", "moved", "bag", "bags", "notice")
        page_b.beep(3 if ticket.kind in loud or ticket.late else 1)

    if ticket.kind == "notice":
        return render(ticket, dots=eff_dots, font=font, beep=beep, dialect=dialect)

    elements = profile.get("elements") or ()
    if ticket.reprinted_from and not _profile_has_enabled_field(elements, "station_header"):
        page_b.line(
            f"{ticket.reprinted_from} printer down, printed here".upper(),
            center=True,
            bold=True,
            invert=True,
        )
    if ticket.test:
        for said in TEST_WORDS:
            page_b.line(said, big=True, bold=True, center=True, invert=True)

    header_map = {
        "new": ticket.station,
        "modify": f"*** MODIFY *** {ticket.station}",
        "void": f"*** VOID *** {ticket.station}",
        "reprint": f"REPRINT {ticket.station}",
        "allergy": f"*** ALLERGY *** {ticket.station}",
        "moved": f"*** MOVED *** {ticket.station}",
        "bag": f"*** BAG *** {ticket.station}",
        "bags": f"*** BAGS CHANGED *** {ticket.station}",
    }
    ctx = context_of(ticket, location=location, place=place)
    logos_by_id = {str(lg["id"]): lg for lg in logos if "id" in lg}

    def emit_one(b: Builder, el: Mapping[str, Any]) -> None:
        if el.get("kind") != "field":
            _render_custom_element(b, el, ctx, logos_by_id)
            return

        fname = el.get("field")
        sz = str(el.get("size") or "normal")
        bold = bool(el.get("bold"))
        inv = bool(el.get("invert"))
        al = str(el.get("align") or "left")
        opts = _options(el)

        if fname == "station_header":
            if ticket.late:
                b.line("*** LATE ***", big=True, bold=True, center=True, invert=True)
            b.line(header_map.get(ticket.kind, ticket.station).upper(), bold=bold, invert=inv, size=sz, align=al)
            if ticket.late:
                b.line(
                    f"taken {clock_words(ticket.late)} offline, printed {clock_words(ticket.at)}",
                    center=True,
                    bold=True,
                )
            if ticket.reprinted_from:
                b.line(
                    f"{ticket.reprinted_from} printer down, printed here".upper(),
                    center=True,
                    bold=True,
                    invert=True,
                )
        elif fname == "ticket_number":
            b.line(f"#{ticket.ticket_no}", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "order_type":
            if ticket.order_type:
                b.line(ticket.order_type, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "ticket_time":
            b.line(clock_words(ticket.at), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "order_number":
            if not ticket.tab and ticket.order_no is not None:
                b.line(f"#{ticket.order_no}", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "customer_name":
            if ticket.tab:
                b.line(f"TAB {ticket.customer}".strip().upper(), bold=bold, invert=inv, size=sz, align=al)
            elif ticket.customer and (ticket.order_no is not None or not ticket.table):
                b.line(ticket.customer.strip().upper(), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "promised_time":
            if ticket.promised is not None:
                day = (
                    ""
                    if ticket.promised.date() == ticket.at.date()
                    else f"  {ticket.promised:%a %b} {ticket.promised.day}"
                )
                ready = f"READY BY {clock_words(ticket.promised)}{day.upper()}"
                b.line(ready, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "payment_status":
            if ticket.money is not None:
                hi = opts.get("highlight_unpaid", True) is not False
                eff_inv = inv or (ticket.money.owing and hi)
                eff_al = "center" if (ticket.money.owing and hi and al == "left") else al
                b.line(
                    ticket.money.words,
                    bold=bold,
                    invert=eff_inv,
                    size=sz,
                    align=eff_al,
                )
                if ticket.money.detail:
                    b.line(ticket.money.detail, bold=bold, invert=inv, align=al)
        elif fname == "table_name":
            if ticket.table:
                b.line(f"Table {ticket.table}", bold=bold, invert=inv, size=sz, align=al)
            elif not ticket.channel and not ticket.tab:
                b.line("No table", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "guest_count":
            if ticket.guests:
                b.line(how_many(ticket.guests, "guest"), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "channel":
            if not ticket.table and ticket.channel:
                how = "  DELIVERY" if ticket.order_type == "delivery" else ""
                store = f": {ticket.store}" if ticket.store else ""
                b.line(
                    f"{ticket.channel.replace('_', ' ').capitalize()}{store}{how}",
                    bold=bold,
                    invert=inv,
                    size=sz,
                    align=al,
                )
        elif fname == "delivery_address":
            if ticket.address.strip():
                b.line(ticket.address.strip(), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "customer_phone":
            ph = ticket.phone.strip()
            if ph:
                label = f"Phone {ph}" if opts.get("show_label", True) is not False else ph
                b.line(label, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "delivery_note":
            if ticket.delivery_note.strip():
                b.line(ticket.delivery_note.strip(), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "server":
            if ticket.server:
                b.line(f"Server {ticket.server}", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "course":
            if ticket.course:
                b.line(f"Course: {ticket.course}", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "ticket_part":
            if ticket.part is not None:
                b.line(f"Ticket {ticket.part[0]} of {ticket.part[1]}", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "also_at":
            if ticket.also_at:
                b.line(f"Also at: {', '.join(ticket.also_at)}", bold=bold, invert=inv, size=sz, align=al)
        elif fname in ("top_rule", "bottom_rule"):
            b.rule(style=str(opts.get("style") or "dashed"))
        elif fname == "allergies":
            told_al = "left" if al == "center" else al
            if ticket.allergies:
                b.line("ALLERGY", bold=bold, invert=inv, size=sz, align=al)
                for told in ticket.allergies:
                    b.line(told, bold=bold, align=told_al)
            elif ticket.kind == "allergy":
                b.line("NO ALLERGY NOW", bold=bold, invert=inv, size=sz, align=al)
                b.line("The allergy told before was taken off.", bold=bold, align=told_al)
            if ticket.kind == "allergy":
                b.line("For the dishes you already have:", align=told_al)
            if ticket.allergies or ticket.kind == "allergy":
                b.rule()
        elif fname == "customer_note":
            if ticket.note and ticket.kind in NOTED:
                b.line("CUSTOMER'S NOTE", bold=True, center=True, invert=True)
                b.line(ticket.note, bold=bold, invert=inv, size=sz, align=al)
                b.rule()
        elif fname == "dishes":
            if ticket.kind == "moved":
                was = f"TAB {ticket.was_tab}".strip() if ticket.was_tab is not None else f"TABLE {ticket.was_at}"
                b.line(f"WAS {was}".upper(), big=True, bold=True, center=True)
                b.line(f"NOW TABLE {ticket.table}".upper(), big=True, bold=True, center=True, invert=True)
                b.line("These dishes go to the new table:")
                b.rule()
            if ticket.kind == "bags":
                b.line("Pack the bags by this list:")
                b.rule()
            show_seats = opts.get("show_seats", True) is not False
            show_mods = opts.get("show_modifiers", True) is not False
            show_notes = opts.get("show_notes", True) is not False
            mod_sz = str(opts.get("mod_size") or "normal")
            bagged = ticket.bags is not None
            under_bars = bagged and ticket.by_bag
            names = dict(ticket.bags or ())
            for bag, whole in in_print_order(ticket.lines, by_bags=under_bars):
                line, under = _named(whole, opts)
                if bag is not SAME_BAG:
                    b.line(bag_title(bag, names), big=True, bold=True, center=True, invert=True)
                    if ticket.one_bag is not None and ticket.one_bag[1] > 1:
                        b.line(
                            f"Ticket {ticket.one_bag[0]} of {ticket.one_bag[1]}, one for each bag",
                            bold=True,
                            center=True,
                        )
                prefix = "VOID " if line.void else ("CHG  " if line.changed else "")
                seat = (
                    ""
                    if not show_seats or not line.seat or under_bars
                    else f" [BAG {line.seat}]"
                    if bagged
                    else f" [s{line.seat}]"
                )
                line_inv = line.void or inv
                line_bold = bold or line.void or line.changed
                b.line(
                    f"{prefix}{line.qty} x {line.label}{seat}", bold=line_bold, invert=line_inv, size=sz, align=al
                )
                if under and under.label:  # (the dish's other name, under the first)
                    b.line(f"{UNDER}{under.label}", bold=line_bold, invert=line_inv, size=sz, align=al)
                if line.header:
                    b.line(f"    with {line.header}", invert=line_inv, size=mod_sz, align=al)
                    if under and under.header:
                        b.line(f"         {under.header}", invert=line_inv, size=mod_sz, align=al)
                if show_mods:
                    for i, mod in enumerate(line.modifiers):
                        depth = line.depths[i] if i < len(line.depths) else 0
                        b.line(f"{'    ' * (depth + 1)}+ {mod}", invert=line_inv, size=mod_sz, align=al)
                        if under and under.modifiers[i]:
                            b.line(
                                f"{'    ' * (depth + 1)}  {under.modifiers[i]}",
                                invert=line_inv,
                                size=mod_sz,
                                align=al,
                            )
                if show_notes and line.note:
                    b.line(f"    ** {line.note} **", bold=True, invert=line_inv, size=mod_sz, align=al)
                if line.allergy:
                    b.line(f"    ** ALLERGY: {line.allergy} **", bold=True, invert=line_inv, size=mod_sz, align=al)
        elif fname == "bag_items":
            if ticket.bag is not None:
                if ticket.lines:
                    b.rule()
                b.line("NOW IN THE BAG" if ticket.kind == "bag" else "ALSO IN THE BAG", bold=True, align=al)
                for words in ticket.bag or ("NOTHING",):
                    b.line(words, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "order_id_stamp":
            b.line(ticket.order_id[-8:], bold=bold, invert=inv, size=sz, align=al)
        elif fname == "print_timestamp":
            b.line(ticket.at.strftime("%Y-%m-%d %H:%M:%S"), bold=bold, invert=inv, size=sz, align=al)

    _emit_profile_elements(page_b, elements, eff_dots, emit_one)
    page_b.feed(2).cut()
    return bytes(page_b)


def render_bill_layout(
    bill: Bill,
    profile: Mapping[str, Any],
    *,
    logos: Sequence[Mapping[str, Any]] = (),
    dots: int = 576,
    font: str | None = None,
    dialect: str = "escpos",
    location: str = "",
    place: Restaurant | None = None,
) -> bytes:
    eff_dots = _dots_for(profile, dots)
    page_b = builder(dialect, dots=eff_dots, font=font)
    if bill.reprinted_from:
        page_b.line(f"{bill.reprinted_from} printer down, printed here".upper(), center=True, bold=True, invert=True)
        page_b.feed(1)

    ctx = context_of(bill, location=location, place=place)
    said = place_of(bill, place)
    logos_by_id = {str(lg["id"]): lg for lg in logos if "id" in lg}
    is_dlv, dlv_addr, dlv_phone, dlv_note = bill_delivery_parts(bill)
    bill_ch, bill_srv = bill_channel_and_server(bill)
    sub_rows, disc_rows, charge_rows, tax_rows = bill_sums_parts(bill)

    def emit_sum_rows(b: Builder, rows: Sequence[tuple[str, str]], *, sz: str, bold: bool, inv: bool, al: str) -> None:
        for label, amount in rows:
            if amount:
                b.columns(label, amount, bold=bold, invert=inv, size=sz)
            else:
                b.line(label, bold=bold, invert=inv, size=sz, align=al)

    def emit_one(b: Builder, el: Mapping[str, Any]) -> None:
        if el.get("kind") != "field":
            _render_custom_element(b, el, ctx, logos_by_id)
            return

        fname = el.get("field")
        sz = str(el.get("size") or "normal")
        bold = bool(el.get("bold"))
        inv = bool(el.get("invert"))
        al = str(el.get("align") or "left")
        opts = _options(el)

        if fname == "restaurant_name":
            if said.name:
                b.line(said.name, bold=bold, invert=inv, size=sz, align=al)
        elif fname in ("restaurant_address", "restaurant_hours"):
            for text in said.address if fname == "restaurant_address" else said.hours:
                b.line(text, bold=bold, invert=inv, size=sz, align=al)
        elif fname in ("restaurant_phone", "restaurant_fax"):
            number, word = (said.phone, "Phone") if fname == "restaurant_phone" else (said.fax, "Fax")
            if number:
                label = f"{word} {number}" if opts.get("show_label") is True else number
                b.line(label, bold=bold, invert=inv, size=sz, align=al)
        elif fname in ("restaurant_email", "restaurant_website"):
            text = said.email if fname == "restaurant_email" else said.website
            if text:
                b.line(text, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "header_rule":
            if bill.head or said:
                b.rule(style=str(opts.get("style") or "dashed"))
        elif fname == "table_order":
            if bill.where:
                b.line(bill.where, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "guests_customer":
            if bill.detail:
                b.line(bill.detail, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "check_time":
            b.line(clock_words(bill.at), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "channel":
            if bill_ch:
                b.line(bill_ch, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "server":
            if bill_srv:
                b.line(bill_srv, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "check_date":
            b.line(date_words(bill.at), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "split_note":
            if bill.note:
                b.line(bill.note, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "delivery_banner":
            if is_dlv:
                if opts.get("top_divider", True) is not False and not b.inside:
                    b.rule()
                b.line("DELIVERY", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "delivery_address":
            if is_dlv and dlv_addr:
                b.line(dlv_addr, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "customer_phone":
            if dlv_phone and (is_dlv or opts.get("all_orders") is True):
                label = f"Phone {dlv_phone}" if opts.get("show_label", True) is not False else dlv_phone
                b.line(label, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "delivery_note":
            if is_dlv and dlv_note:
                b.line(dlv_note, bold=bold, invert=inv, size=sz, align=al)
        elif fname in ("items_rule", "totals_rule", "total_rule"):
            b.rule(style=str(opts.get("style") or "dashed"))
        elif fname == "items":
            show_mods = opts.get("show_modifiers", True) is not False
            show_disc = opts.get("show_discounts", True) is not False
            mod_sz = str(opts.get("mod_size") or "normal")
            for line in bill.lines:
                b.columns(
                    f"{line.qty} ".ljust(3) + line.name,
                    line.amount,
                    hang="   ",
                    bold=bold,
                    invert=inv,
                    size=sz,
                )
                for words, depth in line.notes:
                    is_comp = " -" in words and words.rsplit(" -", 1)[-1].replace(".", "").replace(",", "").isdigit()
                    if is_comp and not show_disc:
                        continue
                    if not is_comp and not show_mods:
                        continue
                    b.line(f"{'   ' + '  ' * depth}{words}", invert=inv, size=mod_sz)
        elif fname == "subtotal":
            emit_sum_rows(b, sub_rows, sz=sz, bold=bold, inv=inv, al=al)
        elif fname == "discounts":
            emit_sum_rows(b, disc_rows, sz=sz, bold=bold, inv=inv, al=al)
        elif fname == "service_charges":
            emit_sum_rows(b, charge_rows, sz=sz, bold=bold, inv=inv, al=al)
        elif fname == "tax":
            emit_sum_rows(b, tax_rows, sz=sz, bold=bold, inv=inv, al=al)
        elif fname == "total":
            if bill.share is None:
                b.columns("TOTAL", f"${bill.total}", bold=bold, invert=inv, size=sz)
            else:
                b.columns("TOTAL", f"${bill.total}", bold=True, invert=inv)
                b.columns(bill.share[0].upper(), f"${bill.share[1]}", bold=bold, invert=inv, size=sz)
        elif fname == "payments":
            emit_sum_rows(b, bill.paid, sz=sz, bold=bold, inv=inv, al=al)
        elif fname == "amount_due":
            if bill.due is not None:
                if Decimal(bill.due.replace(",", "")) > ZERO:
                    b.columns("DUE", f"${bill.due}", bold=bold, invert=inv, size=sz)
                else:
                    b.line("PAID IN FULL", bold=bold, align=al, invert=inv, size=sz)
        elif fname == "loyalty_points":
            if bill.points:
                b.rule()
            for text in bill.points:
                b.line(text, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "footer":
            if bill.foot:
                b.rule()
            for text in bill.foot:
                b.line(text, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "order_id_stamp":
            if bill.order_id:
                b.line(bill.order_id[-8:], bold=bold, invert=inv, size=sz, align=al)
        elif fname == "print_timestamp":
            b.line(f"{bill.at:%Y-%m-%d %H:%M:%S}", bold=bold, invert=inv, size=sz, align=al)

    _emit_profile_elements(page_b, profile.get("elements") or (), eff_dots, emit_one)
    page_b.feed(2).cut()
    return bytes(page_b)


def render_pack_layout(
    sheet: PackSheet,
    profile: Mapping[str, Any],
    *,
    logos: Sequence[Mapping[str, Any]] = (),
    dots: int = 576,
    font: str | None = None,
    dialect: str = "escpos",
    location: str = "",
    place: Restaurant | None = None,
) -> bytes:
    eff_dots = _dots_for(profile, dots)
    page_b = builder(dialect, dots=eff_dots, font=font)
    if sheet.reprinted_from:
        page_b.line(f"{sheet.reprinted_from} printer down, printed here".upper(), center=True, bold=True, invert=True)
    if sheet.test:
        for said in TEST_WORDS:
            page_b.line(said, big=True, bold=True, center=True, invert=True)

    ctx = context_of(sheet, location=location, place=place)
    logos_by_id = {str(lg["id"]): lg for lg in logos if "id" in lg}

    def draw_pack_dishes(
        b: Builder,
        lines: tuple[TicketLine, ...],
        *,
        sz: str,
        bold: bool,
        inv: bool,
        al: str,
        opts: Mapping[str, Any],
    ) -> None:
        show_seats = opts.get("show_seats", True) is not False
        show_mods = opts.get("show_modifiers", True) is not False
        show_notes = opts.get("show_notes", True) is not False
        mod_sz = str(opts.get("mod_size") or "normal")

        def one(whole: TicketLine, *, under_bar: bool = False) -> None:
            line, under = _named(whole, opts)
            seat = f" [s{line.seat}]" if show_seats and line.seat and not under_bar else ""
            b.line(f"[ ] {line.qty} x {line.label}{seat}", bold=bold, invert=inv, size=sz, align=al)
            if under and under.label:  # (the dish's other name, under the first)
                b.line(f"{UNDER}{under.label}", bold=bold, invert=inv, size=sz, align=al)
            if line.header:
                b.line(f"        with {line.header}", invert=inv, size=mod_sz, align=al)
                if under and under.header:
                    b.line(f"             {under.header}", invert=inv, size=mod_sz, align=al)
            if show_mods:
                for i, mod in enumerate(line.modifiers):
                    depth = line.depths[i] if i < len(line.depths) else 0
                    b.line(f"{'    ' * (depth + 2)}+ {mod}", invert=inv, size=mod_sz, align=al)
                    if under and under.modifiers[i]:
                        b.line(f"{'    ' * (depth + 2)}  {under.modifiers[i]}", invert=inv, size=mod_sz, align=al)
            if show_notes and line.note:
                b.line(f"        ** {line.note} **", bold=True, invert=inv, size=mod_sz, align=al)
            if line.allergy:
                b.line(f"        ** ALLERGY: {line.allergy} **", bold=True, invert=inv, size=mod_sz, align=al)

        if sheet.bags is None:
            for ln in lines:
                one(ln)
            return
        names = dict(sheet.bags)
        for bag, group in by_bag(lines, lambda ln: ln.seat or None):
            b.line(bag_title(bag, names), big=True, bold=True, center=True, invert=True)
            for ln in group:
                one(ln, under_bar=True)

    def emit_one(b: Builder, el: Mapping[str, Any]) -> None:
        if el.get("kind") != "field":
            _render_custom_element(b, el, ctx, logos_by_id)
            return

        fname = el.get("field")
        sz = str(el.get("size") or "normal")
        bold = bool(el.get("bold"))
        inv = bool(el.get("invert"))
        al = str(el.get("align") or "left")
        opts = _options(el)

        if fname == "pack_header":
            b.line("PACK SHEET", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "order_number":
            if sheet.order_no is not None:
                b.line(f"#{sheet.order_no}", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "customer_name":
            if sheet.customer.strip():
                b.line(sheet.customer.strip().upper(), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "promised_time":
            if sheet.promised is not None:
                b.line(
                    f"FOR {clock_words(sheet.promised)}  {sheet.promised:%a %b} {sheet.promised.day}".upper(),
                    bold=bold,
                    invert=inv,
                    size=sz,
                    align=al,
                )
        elif fname == "handover_mode":
            how = HANDOVER_WORDS.get(sheet.handover, "")
            if how:
                b.line(how, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "delivery_address":
            if sheet.address.strip():
                b.line(sheet.address.strip(), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "channel":
            if sheet.channel:
                ch_txt = sheet.channel.replace("_", " ").capitalize() + (f": {sheet.store}" if sheet.store else "")
                b.line(ch_txt, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "guest_count":
            if sheet.guests:
                b.line(how_many(sheet.guests, "guest"), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "customer_phone":
            if sheet.phone.strip():
                ph = sheet.phone.strip()
                label = f"Phone {ph}" if opts.get("show_label") is True else ph
                b.line(label, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "event_note":
            if sheet.note.strip():
                b.line(f"** {sheet.note.strip()} **", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "customer_note":
            if sheet.said.strip():
                b.line("CUSTOMER'S NOTE", bold=True, center=True, invert=True)
                b.line(sheet.said.strip(), bold=bold, invert=inv, size=sz, align=al)
        elif fname == "payment_status":
            if sheet.money is not None:
                hi = opts.get("highlight_unpaid", True) is not False
                eff_inv = inv or (sheet.money.owing and hi)
                eff_al = "center" if (sheet.money.owing and hi and al == "left") else al
                b.line(
                    sheet.money.words,
                    bold=bold,
                    invert=eff_inv,
                    size=sz,
                    align=eff_al,
                )
                if sheet.money.detail:
                    b.line(sheet.money.detail, bold=bold, invert=inv, align=al)
        elif fname in ("top_rule", "dishes_rule", "summary_rule", "bottom_rule"):
            b.rule(style=str(opts.get("style") or "dashed"))
        elif fname == "allergies":
            if sheet.allergies:
                told_al = "left" if al == "center" else al
                b.line("ALLERGY", bold=bold, invert=inv, size=sz, align=al)
                for told in sheet.allergies:
                    b.line(told, bold=bold, align=told_al)
                b.rule()
        elif fname == "dishes":
            draw_pack_dishes(b, sheet.lines, sz=sz, bold=bold, inv=inv, al=al, opts=opts)
            if sheet.unsent:
                if sheet.lines:
                    b.rule()
                b.line("NOT SENT TO THE KITCHEN", bold=True, center=True, invert=True)
                draw_pack_dishes(b, sheet.unsent, sz=sz, bold=bold, inv=inv, al=al, opts=opts)
        elif fname == "dish_count":
            bags = {ln.seat for ln in (*sheet.lines, *sheet.unsent) if ln.seat} if sheet.bags is not None else set()
            into = f" in {how_many(len(bags), 'bag')}" if bags else ""
            count_words = f"{how_many(sheet.count, 'dish', 'dishes')} to pack{into}"
            b.line(count_words, bold=bold, invert=inv, size=sz, align=al)
        elif fname == "bag_items":
            if sheet.bag is not None:
                b.line("ALSO IN THE BAG", bold=True, align=al)
                for words in sheet.bag or ("NOTHING",):
                    b.line(words, bold=bold, invert=inv, size=sz, align=al)
        elif fname in ("packed_by", "checked_by"):
            if not b.inside:
                b.feed(1)
            words = "Packed by  " if fname == "packed_by" else "Checked by "
            b.line(f"{words}{'_' * _line_to_sign(b)}", bold=bold, invert=inv, size=sz, align=al)
        elif fname == "order_id_stamp":
            b.line(sheet.order_id[-8:], bold=bold, invert=inv, size=sz, align=al)
        elif fname == "print_timestamp":
            b.line(sheet.at.strftime("%Y-%m-%d %H:%M:%S"), bold=bold, invert=inv, size=sz, align=al)

    _emit_profile_elements(page_b, profile.get("elements") or (), eff_dots, emit_one)
    page_b.feed(2).cut()
    return bytes(page_b)


def render_labels_layout(
    labels: BagLabels,
    profile: Mapping[str, Any],
    *,
    logos: Sequence[Mapping[str, Any]] = (),
    dots: int = 576,
    font: str | None = None,
    dialect: str = "escpos",
    location: str = "",
    place: Restaurant | None = None,
) -> bytes:
    eff_dots = _dots_for(profile, dots)
    names = dict(labels.names)
    ctx = context_of(labels, location=location, place=place)
    logos_by_id = {str(lg["id"]): lg for lg in logos if "id" in lg}

    def one_label(bag: int) -> bytes:
        page_b = builder(dialect, dots=eff_dots, font=font)
        if labels.reprinted_from:
            page_b.line(
                f"{labels.reprinted_from} printer down, printed here".upper(), center=True, bold=True, invert=True
            )

        def emit_one(b: Builder, el: Mapping[str, Any]) -> None:
            if el.get("kind") != "field":
                _render_custom_element(b, el, ctx, logos_by_id)
                return
            fname = el.get("field")
            sz = str(el.get("size") or "normal")
            bold = bool(el.get("bold"))
            inv = bool(el.get("invert"))
            al = str(el.get("align") or "left")
            opts = _options(el)

            if fname == "order_number":
                if labels.order_no is not None:
                    b.line(f"#{labels.order_no}", bold=bold, invert=inv, size=sz, align=al)
            elif fname == "customer_name":
                if labels.customer.strip():
                    b.line(labels.customer.strip().upper(), bold=bold, invert=inv, size=sz, align=al)
            elif fname == "bag_index":
                b.line(f"BAG {bag} OF {labels.bags}", bold=bold, invert=inv, size=sz, align=al)
            elif fname == "bag_name":
                if names.get(bag):
                    b.line(names[bag].upper(), bold=bold, invert=inv, size=sz, align=al)
            elif fname == "delivery_badge":
                if labels.delivery:
                    b.line("DELIVERY", bold=bold, invert=inv, size=sz, align=al)
            elif fname == "delivery_address":
                if labels.address.strip():
                    b.line(labels.address.strip(), bold=bold, invert=inv, size=sz, align=al)
            elif fname == "customer_phone":
                ph = labels.phone.strip()
                if ph:
                    label = f"Phone {ph}" if opts.get("show_label", True) is not False else ph
                    b.line(label, bold=bold, invert=inv, size=sz, align=al)
            elif fname == "promised_time":
                if labels.promised is not None:
                    p = labels.promised
                    day = "" if p.date() == labels.at.date() else f"  {p:%a %b} {p.day}".upper()
                    b.line(f"READY BY {clock_words(p)}{day}", bold=bold, invert=inv, size=sz, align=al)
            elif fname == "order_id_stamp":
                b.line(labels.order_id[-8:], bold=bold, invert=inv, size=sz, align=al)
            elif fname == "print_timestamp":
                b.line(labels.at.strftime("%Y-%m-%d %H:%M:%S"), bold=bold, invert=inv, size=sz, align=al)

        _emit_profile_elements(page_b, profile.get("elements") or (), eff_dots, emit_one)
        page_b.feed(1).cut()
        return bytes(page_b)

    return b"".join(one_label(bag) for bag in range(1, labels.bags + 1))


def render_paper_with_profile(
    paper: Ticket | Bill | PackSheet | BagLabels,
    profile: Mapping[str, Any] | None,
    *,
    logos: Sequence[Mapping[str, Any]] = (),
    dots: int = 576,
    font: str | None = None,
    dialect: str = "escpos",
    location: str = "",
    place: Restaurant | None = None,
) -> bytes:
    """Renders `paper` using `profile` when customized, or the standard renderer when untouched. `location`
    is the restaurant's name and `place` the rest it says of itself, for the placeholders of a customized
    paper."""
    if is_standard_profile(profile):
        if isinstance(paper, Bill):
            return render_bill(paper, dots=dots, font=font, dialect=dialect)
        if isinstance(paper, PackSheet):
            return render_pack(paper, dots=dots, font=font, dialect=dialect)
        if isinstance(paper, BagLabels):
            return render_labels(paper, dots=dots, font=font, dialect=dialect)
        return render(paper, dots=dots, font=font, dialect=dialect)

    assert profile is not None
    how: dict[str, Any] = {
        "logos": logos,
        "dots": dots,
        "font": font,
        "dialect": dialect,
        "location": location,
        "place": place,
    }
    if isinstance(paper, Bill):
        return render_bill_layout(paper, profile, **how)
    if isinstance(paper, PackSheet):
        return render_pack_layout(paper, profile, **how)
    if isinstance(paper, BagLabels):
        return render_labels_layout(paper, profile, **how)
    return render_ticket_layout(paper, profile, **how)
