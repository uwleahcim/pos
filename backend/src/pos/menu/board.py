"""The 86 board (docs/eighty-six.md): what the kitchen is out of right now, and the dishes with a number left.

`Board` is the half of the menu engine (`pos.menu.engine.MenuEngine`) that knows what can be sold at a moment;
the other half prices it. What stands on the board is live and no part of the menu's definitions:
`pos.menu.service` writes every change down and puts it here."""

from __future__ import annotations

from collections.abc import Callable, Mapping
from datetime import UTC, datetime
from typing import Any

from .defs import Availability, Definitions, Option


class Board:
    def __init__(self, defs: Definitions, now: Callable[[], datetime] | None = None) -> None:
        self.defs = defs
        self.availability: dict[str, Availability] = {}
        self._now = now or (lambda: datetime.now(UTC))

    # --- putting something on it ---------------------------------------------------------------

    def set_availability(
        self,
        target_id: str,
        status: str,
        until: datetime | None = None,
        reason: str | None = None,
        by: str | None = None,
        remaining: int | None = None,
    ) -> None:
        """86 a size or an option, bring it back, or (`available` with `remaining`) put a number left on it."""
        self.put_availability(target_id, self.availability_for(target_id, status, until, reason, by, remaining))

    def availability_for(
        self,
        target_id: str,
        status: str,
        until: datetime | None = None,
        reason: str | None = None,
        by: str | None = None,
        remaining: int | None = None,
    ) -> Availability | None:
        """What `set_availability` would put on the board, without putting it there: None for a size or an
        option brought back with no number on it. For whoever has to write it down first."""
        if status == "available" and remaining is None:
            return None
        if status != "available":
            remaining = None  # sold out by hand: nothing is left to count
        return Availability(target_id, status, until, reason, by, self._now(), remaining, remaining)

    def put_availability(self, target_id: str, state: Availability | None) -> None:
        """Puts on the board what `availability_for` made (None takes the size or the option off it)."""
        self.put_all({target_id: state})

    def put_all(self, states: Mapping[str, Availability | None]) -> None:
        """Puts several on the board at the same moment.

        The board is never changed where it stands: a new one takes its place. Whoever is going through the
        board on another thread (the 86 list, the numbers left) holds the one they began with, whole."""
        board = dict(self.availability)
        for target_id, state in states.items():
            if state is None:
                board.pop(target_id, None)
            else:
                board[target_id] = state
        self.availability = board

    # --- what it says --------------------------------------------------------------------------

    def _standing(self, target_id: str, at: datetime | None) -> Availability | None:
        """What stands on the board for a size or an option at a moment. What was marked for tonight stands
        no longer once the night is over."""
        state = self.availability.get(target_id)
        if state is None or (state.until is not None and (at or self._now()) >= state.until):
            return None
        return state

    def count_of(self, target_id: str, at: datetime | None = None) -> Availability | None:
        """The number left on a dish, or None: it has none, it was 86'd by hand, or its count has cleared."""
        state = self._standing(target_id, at)
        if state is None or state.remaining is None or state.status != "available":
            return None
        return state

    def status_of(self, target_id: str, at: datetime | None = None) -> str:
        state = self._standing(target_id, at)
        if state is None:
            return "available"
        if state.status == "available" and state.remaining is not None:
            return "available" if state.remaining > 0 else "sold_out"  # a counted dish 86s itself at zero
        return state.status

    def until_of(self, target_id: str, at: datetime | None = None) -> datetime | None:
        """When what stands on the board for a size or an option ends by itself. None: nothing stands there,
        or it stands until somebody takes it off."""
        state = self._standing(target_id, at)
        return state.until if state is not None else None

    def choice_status(self, option: Option, at: datetime | None = None) -> str:
        """Whether a choice can be picked: what was marked on the choice itself, else, for one that is a
        dish, what was marked on the dish."""
        status = self.status_of(option.id, at)
        if status == "available" and option.linked_variant:
            return self.status_of(option.linked_variant, at)
        return status

    # --- for a screen -------------------------------------------------------------------------

    def target_name(self, target: str) -> str:
        """What a size or an option is called on a screen: the dish, with its size where it has several."""
        defs, loc = self.defs, self.defs.localizer
        variant = defs.variants.get(target)
        if variant is not None:
            name = loc.text(defs.items[variant.item].names, "en")
            if len(defs.variants_of(variant.item)) > 1:
                name += f" ({loc.text(variant.names, 'en')})"
            return name
        option = defs.options.get(target)
        return loc.text(defs.option_names(option), "en") if option else target

    def board_rows(self) -> list[dict[str, Any]]:
        """What cannot be sold now, and every dish with a number left (`left` of the `total` typed), still
        `available` while any is left. `until` is when it ends by itself (None: when somebody brings it
        back). What is out comes first, then the counted dishes, the fewest left first.

        The same choice stands in several groups (brown rice with a dinner, with a lunch, in a roll). Marked
        the same way it is one row, which names the groups (`groups`) and the other options (`also`), so
        whoever brings it back does it once."""
        defs, at = self.defs, self._now()
        out: list[dict[str, Any]] = []
        rows: dict[tuple[Any, ...], dict[str, Any]] = {}
        for target, state in sorted(self.availability.items()):
            status, count = self.status_of(target, at), self.count_of(target, at)
            if status == "available" and count is None:
                continue
            row: dict[str, Any] = {
                "target_id": target,
                "name": self.target_name(target),
                "status": status,
                "by": state.set_by,
                "until": state.until.isoformat() if state.until is not None else None,
            }
            if count is not None:
                row |= {"left": count.remaining, "total": count.total}
            if (option := defs.options.get(target)) is not None:
                group = defs.localizer.text(defs.groups[option.group].names, "en")
                row |= {"groups": [group], "also": []}
                same = rows.setdefault((row["name"].casefold(), status, state.until, state.set_by), row)
                if same is not row:
                    same["groups"].append(group)
                    same["also"].append(target)
                    continue
            out.append(row)
        return sorted(out, key=lambda r: (r["status"] == "available", r.get("left", 0), r["name"], r["target_id"]))

    def word_choices(self, locale: str = "en") -> list[dict[str, Any]]:
        """Every choice a dish can be asked for that is only a word (brown rice, cucumber), group after group:
        what a screen needs to mark one where it is picked, and wherever else the same thing stands. A choice
        that is a dish (the soup with a lunch special) is left out: what runs out is the dish, on its tile."""
        defs, loc, at = self.defs, self.defs.localizer, self._now()
        asked = {a.group for a in defs.attachments} | {g for o in defs.options.values() for g in o.child_groups}
        out = []
        for group in sorted((g for g in defs.groups.values() if g.code in asked), key=lambda g: (g.sort, g.code)):
            for option in defs.options_of(group.code):
                if not option.active or option.linked_variant:
                    continue
                until = self.until_of(option.id, at)
                out.append(
                    {
                        "option_id": option.id,
                        "name": loc.text(defs.option_names(option), locale),
                        "group": loc.text(group.names, locale),
                        "status": self.status_of(option.id, at),
                        "until": until.isoformat() if until is not None else None,
                    }
                )
        return out
