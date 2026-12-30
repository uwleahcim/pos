"""How many guests a check has that somebody counted.

A table is opened with one tap and nothing is asked (docs/order-details.md, "A table"). Its check says as many
guests as the table has seats, because the seats of a check are what a screen puts dishes on: a guess of the
screen's, and nobody's word. The screen says so beside the number (`guests_guessed`: how many of the guests
nobody counted), and the hub charges nobody on it. A charge that goes by the size of the party, the 18%
gratuity for six or more, is put on by itself for guests that were counted. Before 2026-12-27 it went on every
check of a table with six seats from the first tap, with two guests sitting there as with six.

What counts as somebody's word:

- a number with no guess beside it: one guest more or fewer on the check, the number a host seats a party
  with, a party off the waitlist or the reservation book, and every number of an app from before this;
- the part of a number that is no guess: a party of six that a table for four joined is ten guests, four of
  them guessed, and at least six sit there;
- the dishes: six seats with a dish each are six guests, whatever was said.

While a charge waits for that word the check says so (`pos.orders.check`, its `charge_table`), and a screen
offers it where it would stand: one tap says that the guests are there. A screen reckons by the same rule while
no hub answers (`_counted` in the app's `lib/local_order.dart`)."""

from __future__ import annotations

from ..sync.oplog import GUESSED, OrderState, whole_number


def counted(state: OrderState) -> int | None:
    """The guests of the check that somebody counted, or that its dishes count; none where it says no number.
    Never more than it says it has."""
    guests, guessed = whole_number(state.fields, "guests"), whole_number(state.fields, GUESSED) or 0
    if guests is None or guessed <= 0:
        return guests
    served = {line.seat for line in state.lines.values() if line.active and line.seat}
    return min(guests, max(guests - guessed, len(served)))


__all__ = ["counted"]
