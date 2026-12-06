"""Two measures of the code that may only get better (review of 2026-12-06: "very large files", "broad
error handling"; deep review, "a file-size lint", "a budget for broad excepts that only goes down").

**Size.** A file of the hub or of the app is at most `MOST` lines. The ones that were longer on the day this
was written are named in `LONG`, each with a ceiling: it may get shorter and not longer, and a new file
does not join them. Taking one apart (as `pos/api/app.py` and the app's `api.dart` were) takes it off the
list.

**Catching everything.** `except Exception` keeps a restaurant selling when a printer, a phone system or a
map service misbehaves, and most of the hub's are that, on purpose, with a line in the log. It also hides a
plain mistake in the code beside it. So there are as many as there were and no more: a new one is paid for
by narrowing an old one to the errors it is there for (`OSError`, `psycopg.Error`, `httpx.HTTPError`).

Neither number is a goal in itself. Both say "this got worse" at the moment it does, to whoever did it.
"""

from __future__ import annotations

import ast
from pathlib import Path

from .hub.rig import REPO

HUB = REPO / "backend" / "src"
APP = REPO / "apps" / "pos_app" / "lib"

MOST = 1500
"""Lines a file may have."""

SLACK = 100
"""How far a ceiling in `LONG` may stand above its file before it is lowered to it."""

LONG = {
    "apps/pos_app/lib/screens/print_layouts_screen.dart": 4264,
    "backend/src/pos/printing/layouts.py": 3242,
    "apps/pos_app/lib/print_layouts.dart": 2359,
    "backend/src/pos/printing/service.py": 1999,
    "apps/pos_app/lib/screens/hub_keys_screen.dart": 1931,
    "backend/src/pos/orders/points.py": 1916,
    "apps/pos_app/lib/screens/order_details.dart": 1718,
    "backend/src/pos/menu/engine.py": 1666,
    "apps/pos_app/lib/screens/texts_screen.dart": 1626,
    "backend/src/pos/settings.py": 1591,
    "apps/pos_app/lib/screens/deliveries_screen.dart": 1562,
    "backend/src/pos/api/guests.py": 1517,
    "apps/pos_app/lib/screens/printers_screen.dart": 1515,
}
"""The files over `MOST` on 2026-12-06, each with the most lines it may have: what it had that day. A file is
never added here and a number is never raised; to make room in one of these, move something out of it."""

BROAD = 120
"""How many handlers in the hub catch everything (`except Exception`, `except BaseException`, a bare
`except`), counted on 2026-12-06. Lowered when the count falls; never raised."""


def lines(path: Path) -> int:
    return len(path.read_text(encoding="utf-8").splitlines())


def sizes() -> dict[str, int]:
    files = [*HUB.rglob("*.py"), *APP.rglob("*.dart")]
    return {path.relative_to(REPO).as_posix(): lines(path) for path in files}


def catches_everything(handler: ast.ExceptHandler) -> bool:
    kinds = handler.type.elts if isinstance(handler.type, ast.Tuple) else [handler.type]
    return any(
        kind is None or (isinstance(kind, ast.Name) and kind.id in ("Exception", "BaseException")) for kind in kinds
    )


def broad() -> dict[str, int]:
    """The handlers that catch everything, by file."""
    found: dict[str, int] = {}
    for path in sorted(HUB.rglob("*.py")):
        tree = ast.parse(path.read_text(encoding="utf-8"))
        count = sum(isinstance(node, ast.ExceptHandler) and catches_everything(node) for node in ast.walk(tree))
        if count:
            found[path.relative_to(REPO).as_posix()] = count
    return found


def test_no_file_is_longer_than_it_was():
    found = sizes()
    assert len(found) > 300, "the hub's and the app's files were not found"
    grown = {name: (count, LONG.get(name, MOST)) for name, count in found.items() if count > LONG.get(name, MOST)}
    assert not grown, (
        f"Longer than it may be (lines, the most it may have): {grown}. A file is at most {MOST} lines, and one "
        "of the long ones (LONG) is at most what it was: move a part of it into a file of its own."
    )


def test_the_list_of_long_files_only_gets_shorter():
    found = sizes()
    gone = sorted(name for name in LONG if name not in found)
    assert not gone, f"no longer there, take out of LONG: {gone}"
    short = sorted(name for name in LONG if found[name] <= MOST)
    assert not short, f"at most {MOST} lines now, take out of LONG: {short}"
    loose = {name: (found[name], most) for name, most in LONG.items() if most - found[name] > SLACK}
    assert not loose, f"shorter than its ceiling by more than {SLACK} (lines, ceiling), lower the ceiling: {loose}"


def test_the_hub_catches_everything_in_no_more_places_than_it_did():
    found = broad()
    count = sum(found.values())
    most = sorted(found.items(), key=lambda item: -item[1])[:8]
    assert count <= BROAD, (
        f"{count} handlers catch everything, {BROAD} did. Catch the errors the new one is there for, or narrow "
        f"another to make room. Where most of them are: {most}"
    )
    assert BROAD - count < 5, f"{count} handlers catch everything now: lower BROAD to {count}"


def test_the_count_knows_what_it_counts():
    code = "try:\n    x()\nexcept (OSError, Exception):\n    pass\nexcept ValueError:\n    pass\nexcept:\n    pass\n"
    handlers = [node for node in ast.walk(ast.parse(code)) if isinstance(node, ast.ExceptHandler)]
    assert [catches_everything(handler) for handler in handlers] == [True, False, True]
