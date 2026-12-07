"""Every operation a test of the hub stores is read against what its kind declares (`pos/api/operations.py`).

The hub reads what a screen sends against its kind's declaration at its door (`pos/api/door.py`), leaves to
its rules what they judge, and writes some operations itself that come through no door (an order from the
website, a tip from the guest's display). Whether all of that stores only what is declared is held here.
`watch()` (called once, from `conftest.py`) has both order logs, the one in memory and the one in PostgreSQL,
look at each operation they store. One that is new to the log may carry:

- no key its kind does not declare (a new key: say it, so the app's side can follow);
- no value of another kind: a number where a string is declared, `null` where it is not allowed;
- nothing a screen says in its own words: a manager's `approval`, a fee that was picked, an exemption that
  was asked for are each written down in the hub's words before anything is stored (`SENT`, `DECLARED`).

The test that stored it fails, at the line that stored it. Should something between the test and the log
swallow that (a route that answers 500 for whatever went wrong), the test fails all the same, and says why
(`tell`, which `conftest.py` calls as pytest writes down how the test went).

A test that stores what no screen and no hub writes, on purpose, says so: `@pytest.mark.any_operation`. It
is for the tests of what the replay does with a log it cannot trust (a quantity that is no number, a field
nobody knows), and of nothing else.
"""

from __future__ import annotations

from collections.abc import Iterable
from typing import Any

import pytest
from pydantic import TypeAdapter, ValidationError

from pos.api.operations import DECLARED, SENT
from pos.sync import oplog
from pos.sync.oplog import Op, OpStore
from pos.sync.pgstore import PgOpStore

MARK = "any_operation"

READ: dict[str, int] = {}
"""How many operations of each kind were read against its declaration in this process."""

_adapters: dict[tuple[str, bool], TypeAdapter[Any]] = {}
_off = False  # the test that is running stores what it likes
_left: list[str] = []  # what was found wrong while the test that is running ran


def wrong(op: Op, *, sent: bool = False) -> list[str]:
    """What `op` carries that its kind does not declare, a line for each thing; none when it fits. As the
    log holds it (`DECLARED`), or with `sent` as a screen sends it (`SENT`). An operation of a kind nobody
    declares, or of an older shape, is not read: the log refuses the one, and the other is read through
    `pos.sync.oplog.UPGRADES` first."""
    declared = (SENT if sent else DECLARED).get(op.kind)
    if declared is None or op.v != oplog.OP_VERSION:
        return []
    adapter = _adapters.get((op.kind, sent))
    if adapter is None:
        adapter = _adapters[(op.kind, sent)] = TypeAdapter(declared)
    # what the kind names only as a screen sends it: the log holds the hub's word for it
    screens = set() if sent else set(SENT[op.kind].__annotations__) - set(declared.__annotations__)
    problems = [f"{key}: only a screen sends it; the hub stores what it stood for" for key in screens & op.data.keys()]
    try:
        # strict: no "1" for 1 and no 1 for "1"; forbid: no key the declaration does not name, at any depth
        adapter.validate_python(op.data, strict=True, extra="forbid")
    except ValidationError as err:
        problems += [
            f"{'.'.join(str(part) for part in e['loc']) or '(the data)'}: {e['msg']} (it is {str(e['input'])[:60]!r})"
            for e in err.errors()
            if not (e["loc"] and e["loc"][0] in screens)
        ]
    return problems


def judged(ops: Iterable[Op]) -> str | None:
    """What is wrong with the operations just stored, in words; None when nothing is."""
    found = []
    for op in ops:
        if op.kind in DECLARED and op.v == oplog.OP_VERSION:
            READ[op.kind] = READ.get(op.kind, 0) + 1
        found += [f"{op.kind} {op.op_id}: {problem}" for problem in wrong(op)]
    if not found:
        return None
    return (
        "an operation was stored that its kind does not declare (pos/api/operations.py):\n  "
        + "\n  ".join(found[:20])
        + "\nIf the operation is right, say so in pos/api/operations.py; a key a screen writes is one the app "
        f"has to follow. A test that stores what nobody writes, on purpose, is marked `{MARK}`."
    )


def watch() -> None:
    """Has both order logs read what they store against the declarations. Once for a process."""
    for log in (OpStore, PgOpStore):
        plain = log.__dict__.get("append")
        if plain is None or getattr(plain, "_reads_operations", False):
            continue

        def append(self: Any, ops: Iterable[Op], *args: Any, _plain: Any = plain, **kwargs: Any) -> list[Op]:
            new: list[Op] = _plain(self, ops, *args, **kwargs)
            if not _off:
                problem = judged(new)
                if problem is not None:
                    _left.append(problem)
                    raise AssertionError(problem)
            return new

        append._reads_operations = True  # type: ignore[attr-defined]
        log.append = append  # type: ignore[method-assign]


def tell(report: pytest.TestReport) -> None:
    """A test has run, and `report` says how it went. The log failed it at the line that stored an operation
    its kind does not declare; where something between the test and the log took that failure for its own,
    the test is failed here, or, if it failed over what came of that, is told why beside its own failure."""
    found = left()
    if not found or found[0].splitlines()[0] in report.longreprtext:
        return
    if report.passed:
        report.outcome, report.longrepr = "failed", found[0]
    else:
        report.sections.append(("operations stored", found[0]))


def begin(*, anything: bool) -> None:
    """A test begins. `anything`: it stores what it likes (`any_operation`)."""
    global _off
    _off = anything
    _left.clear()


def left() -> list[str]:
    """What the test that ran stored against the declarations, whether or not it was told at the time."""
    found = list(_left)
    _left.clear()
    return found
