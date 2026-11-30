"""Review of PR #234: the numbers left, under a database that says no and under more than one hand.

A dish with a number left goes down as it sells (`MenuService.take`). The hub took the number down on its
own board first and wrote it down after: when the database would not take it, this hub said one fewer than
the database, until the board was read again and the sold dish was back. And the board itself was one
dictionary changed where it stood, under whoever was going through it."""

from __future__ import annotations

import pytest

from pos.menu.defs import Availability

from .test_menu_holds import Kept, hub

QUART, PINT, BEEF = "GTC:quart", "GTC:pint", "BB:regular"


def test_a_dish_sold_that_the_database_would_not_take_off_is_not_taken_off_this_hub_s_board_either():
    service, kept, told = hub()
    service.set_availability(QUART, "available", remaining=5)
    told.clear()
    kept.refuses = OSError("the database went away")
    with pytest.raises(OSError):
        service.take({QUART: 1})
    assert service.engine.count_of(QUART).remaining == 5 == kept.board[QUART].remaining
    assert told == []  # nothing moved: no screen reads the menu again
    kept.refuses = None
    service.take({QUART: 1})
    assert service.engine.count_of(QUART).remaining == 4 == kept.board[QUART].remaining and told == [1]


class NotThisOne(Kept):
    """A database that goes away between two of the dishes of one batch."""

    no = PINT

    def set_availability(self, state: Availability | None, target: str) -> None:
        if target == self.no:
            raise OSError("the database went away")
        super().set_availability(state, target)


def test_the_screens_hear_of_the_numbers_that_did_go_down_when_a_later_one_could_not():
    service, kept, told = hub()
    service.set_availability(QUART, "available", remaining=5)
    service.set_availability(PINT, "available", remaining=5)
    told.clear()
    kept.__class__ = NotThisOne  # from here on the database refuses the pint
    with pytest.raises(OSError):
        service.take({QUART: 1, PINT: 1})
    # the quart went down, here and in the database; the pint in neither
    assert service.engine.count_of(QUART).remaining == 4 == kept.board[QUART].remaining
    assert service.engine.count_of(PINT).remaining == 5 == kept.board[PINT].remaining
    assert told == [1]  # the screens read the menu again for the quart


def test_the_board_somebody_holds_is_not_changed_under_them():
    service, _, _ = hub()
    service.set_availability(QUART, "available", remaining=5)
    held = service.engine.availability
    was = dict(held)
    service.set_availability(BEEF, "sold_out", by="amy")  # one more on the board
    service.take({QUART: 1})  # one that is on it changes
    service.set_availability(QUART, "available")  # and one leaves it
    assert held == was and list(was) == [QUART] and was[QUART].remaining == 5
    assert list(service.engine.availability) == [BEEF]


def test_going_through_the_board_is_not_tripped_by_an_86_made_meanwhile():
    """One thread stands in for two: what another screen's 86 does while this one is in the middle of the
    board. Python stops a walk through a dictionary that grew or shrank under it (RuntimeError)."""
    service, _, _ = hub()
    service.set_availability(QUART, "sold_out")
    service.set_availability(PINT, "sold_out")
    seen = []
    for n, target in enumerate(service.engine.availability):
        if n == 0:
            service.set_availability(BEEF, "sold_out")  # the board grows
        seen.append(target)
    assert seen == [QUART, PINT]  # the board as it was when the walk began
    assert sorted(service.engine.availability) == [BEEF, PINT, QUART]
