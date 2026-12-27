"""Review of PR #234: the day's order numbers when a standby hub takes over where it stands.

A hub counts the day's numbers in memory after one look through the day's orders. A standby is asked for a
number too: a screen that tries it gets as far as the number before the database refuses the order. That
look was kept, so a hub promoted later the same day went on from the count it had as a standby, and gave
again the numbers the hub in charge had given since. The same for a hub that was in charge, lost the
database to the other hub and has it back."""

from __future__ import annotations

from collections.abc import Iterable, Sequence

from pos.orders.numbers import OrderNumbers
from pos.sync.hlc import HLC
from pos.sync.oplog import Op, OpStore
from pos.sync.pgstore import ReadOnlyError

from ..online.hub import Hub
from ..online.orders import order, row
from .test_counter import NOW, T0, client, payload

CHICKEN = ("Sweet & Sour Chicken", 2)


class Shared(OpStore):
    """The location's database as one hub has it: in charge of it, or a standby that reads what the hub
    in charge writes and is refused its own writes."""

    role = "primary"

    def append(self, ops: Iterable[Op], owes: Sequence[str] = (), number=None) -> list[Op]:  # type: ignore[no-untyped-def]
        if self.role != "primary":
            raise ReadOnlyError("standby database")
        return super().append(ops, owes, number)

    def the_other_hub_numbers(self, *numbers: int, at: int = T0) -> None:
        """Orders the hub in charge took meanwhile, as they reach this one."""
        OpStore.append(self, [numbered(n, at + n) for n in numbers])


def numbered(n: int, wall_ms: int) -> Op:
    """The `create` of a to-go order as the other hub stored it, with the number it gave."""
    data = {"order_type": "takeout", "channel": "counter", "order_no": n, "stage": "new"}
    return Op(f"other-{n}-a", f"other-{n}", HLC(wall_ms, 0, "hub-a"), "hub-a", "create", data)


def test_a_standby_asked_for_a_number_counts_the_day_again_once_it_is_in_charge():
    db = Shared(physical=lambda: NOW)
    db.the_other_hub_numbers(*range(1, 13))
    db.role = "replica"
    numbers = OrderNumbers(db)
    assert numbers.next() == 13  # a screen tried the standby: the order itself is refused
    db.the_other_hub_numbers(13, 14, 15)  # the hub in charge goes on through the evening
    db.role = "primary"  # promoted where it stands: the same program, the same memory
    assert numbers.next() == 16
    assert numbers.next() == 17  # and in charge it counts in memory, as before


def create(c, order_id: str, at: int):
    ops = [payload(f"{order_id}-a", "create", at, order_id, order_type="takeout", channel="counter")]
    return c.post(f"/orders/{order_id}/ops", json=ops)


def test_a_hub_that_lost_the_database_and_has_it_back_does_not_give_a_number_twice():
    db = Shared(physical=lambda: NOW)
    c = client(store=db)
    assert create(c, "o1", 0).json()["refused"] == [] and db.state("o1").fields["order_no"] == 1
    db.role = "replica"  # the other hub is in charge now
    refused = create(c, "o2", 10)
    assert (refused.status_code, refused.json()["detail"]) == (503, {"error": "read_only"})
    db.the_other_hub_numbers(2, 3, at=T0 + 20)
    db.role = "primary"  # and this one again
    assert create(c, "o4", 40).json()["refused"] == []
    assert db.state("o4").fields["order_no"] == 4


def test_an_online_order_refused_by_a_standby_does_not_keep_the_count_either():
    hub = Hub()
    assert hub.accept(order(301, [row(*CHICKEN)]))["placed"] == 1
    assert hub.order(301)["fields"]["order_no"] == 1
    real = hub.store.append

    def standby(ops: Iterable[Op], owes: Sequence[str] = (), number=None) -> list[Op]:  # type: ignore[no-untyped-def]
        raise ReadOnlyError("standby database")

    hub.store.append = standby  # type: ignore[method-assign]
    assert hub.accept(order(302, [row(*CHICKEN)]))["placed"] == 0
    hub.store.append = real  # type: ignore[method-assign]
    real([numbered(n, hub.clock + n) for n in (2, 3)])
    hub.clock += 60_000
    hub.accept()
    assert hub.order(302)["fields"]["order_no"] == 4
