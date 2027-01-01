"""Why the menu will not sell a dish as it was asked for, in the words whoever rings it in reads: under the total of the
dish's sheet, and where a line was refused.

Each names the dish, its size and the choice as the buttons do. They were the menu's own codes ("GTC:quart is sold_out",
"rice_929524 needs a choice"), which nobody can read to a customer. A program goes by the problem's code and by the ids
beside it (`Problem`), never by these words.

What is wrong with a *menu* (`MenuEngine.check`, `pos.menu.admin.problems`) is said in its codes: whoever edits it looks
them up."""

from __future__ import annotations

from .defs import Definitions, Option

GONE = "This dish is no longer on the menu"
PART_GONE = "A part of this dish is no longer on the menu"
CHOICE_GONE = "One of the choices is no longer offered"
FIXED = "cannot be changed on this dish"
NO_LONGER = "is no longer on the menu"

ASKS = ("choose ", "pick ", "select ")


def called(defs: Definitions, target: str) -> str:
    """What a size or an option is called on a screen: the dish, with its size where it has several."""
    loc = defs.localizer
    variant = defs.variants.get(target)
    if variant is not None:
        name = loc.text(defs.items[variant.item].names, "en")
        if len(defs.variants_of(variant.item)) > 1:
            name += f" ({loc.text(variant.names, 'en')})"
        return name
    option = defs.options.get(target)
    return option_name(defs, option) if option else target


def option_name(defs: Definitions, option: Option) -> str:
    return defs.localizer.text(defs.option_names(option), "en")


def not_asked(defs: Definitions, group_id: str, why: str) -> str:
    """A choice was sent for a group that this dish does not ask: the group's name with `why`, where the menu still has
    it."""
    group = defs.groups.get(group_id)
    return f"{defs.localizer.text(group.names, 'en')} {why}" if group else CHOICE_GONE


def choose(name: str, on: str | None = None) -> str:
    """What a choice still missing is asked for as, by the name of its group: "Choose rice", and "Choose sauce for Kappa
    Maki" one dish down. A name that asks by itself ("Pick a side") is said as it is.

    The app says the same before the hub has answered (`chooseWords` in lib/local_order.dart). With other words here the
    line under the total would change by itself a moment after each tap: `tests/contract/golden.json` holds the two
    together."""
    words = " ".join(w if sum(c.isupper() for c in w) > 1 else w.lower() for w in name.split())
    words = words.removeprefix("your ") if words.startswith("your choice of ") else words
    words = words.removeprefix("choice of ")
    if not words.startswith(ASKS):
        words = f"choose {words or 'an option'}"
    return f"{words[0].upper()}{words[1:]}" + (f" for {on}" if on else "")
