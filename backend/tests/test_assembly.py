"""`pos/api/app.py` puts the hub together and answers no call itself (audit of 2026-11-29, workstream 7, item 3).

It held every route the hub had before the features got modules of their own: 3,555 lines, 101 routes defined
inside `create_app`, which measured 256 on the scale the audit used (it had found 229 two days before). The
routes moved to a module for each part of the restaurant (`pos.api.orders`, `pos.api.floor` and the rest),
word for word, and `create_app` is left with the wiring. This holds it there:

- no call the hub answers is defined in `pos.api.app`, so the next one goes to its part's module;
- `create_app` stays simple, counted the way the audit counted it;
- what `pos.api.app` defined while it held the routes can still be had from it, and is the very thing its
  new module has;
- every module of `pos.api` loads when it is the first one asked for, so none needs another to have been
  loaded before it (two modules that need each other load in one order and fail in the other).

That no call went missing, moved or changed its shape on the way is tests/contract/test_routes.py.
"""

from __future__ import annotations

import ast
import importlib
import subprocess
import sys
from pathlib import Path

from fastapi.routing import APIRoute

import pos.api
import pos.api.app as assembly
from pos.api.app import create_app
from pos.settings import SettingStore
from pos.sync.oplog import OpStore

API = Path(pos.api.__file__).parent

MOST = 40
"""How much `create_app` may measure. It measures 35 with the routes gone: a branch for each thing the hub
starts only where it serves, and for each kind of staff list it is handed."""

DEFINED = """
    ADJUSTMENTS BUSY COUNTED_OUT DEMO_PIN NOT_A_PRINTER NO_NAME PAYMENT_METHODS PHOTO_LETTERS QTY_WORDS WARNINGS
    ApprovalIn AvailabilityIn BagChoiceIn BagIn BillIn ClaimIn CourseIn CoursingIn CustomerNoteIn DeliveryFeeIn
    DeskPhoneLinkIn DeskPhonesIn DiscoverIn DistanceIn DriveLookupsIn Dues FeeBandIn FloorPlanIn FloorRoomIn
    FloorTableIn FoodCostIn IdentifyIn KitchenNotesIn Live LiveDriveIn LookupServicesIn OpIn PhotoIn PinEntryIn
    PowersIn PreferencesIn PriceIn PrintBillIn PrinterIn PrintersIn PushDeviceIn PushTestIn QuotesIn ReportIn
    RushIn SeatsIn SignInIn StageTimesIn TableTimersIn TestPrintIn TextPreviewsIn TicketSkipIn TicketSkipsIn
    TicketsIn TimeClockIn TurnIn VoidReasonIn VoidsIn
    adjust_ops allowed_origins closing_its_stores create_app default_menu default_preferences default_store
    few_enough job_out listed log number_orders op_out pay_ops polled price_lines sellable settle_ops
""".split()
"""Every name `pos/api/app.py` defined for others on main before it was taken apart (commit baec0f7): its
models, its helpers, its words. Written down here and not read from the module, so that a name which is
dropped there is missed here."""


def measure(body: list[ast.stmt]) -> int:
    """The branches in `body`, as McCabe counts them and ruff's rule C901 does: one for each `if` and `elif`,
    each loop, each `except`, each `case` and each function defined inside, with what those hold. To see
    ruff's own number: `ruff check --select C901 --config 'lint.mccabe.max-complexity = 1' src/pos/api/app.py`."""
    total = 0
    for node in body:
        if isinstance(node, ast.If):
            total += 1 + measure(node.body)
            rest = node.orelse
            while len(rest) == 1 and isinstance(rest[0], ast.If):  # an elif
                total += 1 + measure(rest[0].body)
                rest = rest[0].orelse
            total += measure(rest)
        elif isinstance(node, ast.For | ast.AsyncFor | ast.While):
            total += 1 + measure(node.body) + measure(node.orelse)
        elif isinstance(node, ast.Try | ast.TryStar):
            total += measure(node.body) + bool(node.orelse) + measure(node.orelse) + measure(node.finalbody)
            total += sum(1 + measure(handler.body) for handler in node.handlers)
        elif isinstance(node, ast.With | ast.AsyncWith | ast.ClassDef):
            total += measure(node.body)
        elif isinstance(node, ast.Match):
            total += sum(1 + measure(case.body) for case in node.cases)
            last = node.cases[-1]
            if last.guard is None and isinstance(last.pattern, ast.MatchAs) and last.pattern.pattern is None:
                total -= 1  # `case _:` is the `else` of the others
        elif isinstance(node, ast.FunctionDef | ast.AsyncFunctionDef):
            total += 1 + measure(node.body)
    return total


def measured(source: str, name: str) -> int:
    for node in ast.parse(source).body:
        if isinstance(node, ast.FunctionDef | ast.AsyncFunctionDef) and node.name == name:
            return 1 + measure(node.body)
    raise AssertionError(f"no {name} here")


def test_the_measure_counts_as_the_audit_did():
    """The count here against functions whose number ruff gives (`ruff check --select C901`)."""
    plain = "def f(a):\n    return a\n"
    assert measured(plain, "f") == 1
    branched = """
def f(a):
    if a:
        pass
    elif a is None:
        pass
    else:
        pass
    for b in a:
        while b:
            pass
    try:
        pass
    except KeyError:
        pass
    except ValueError:
        pass
    else:
        pass
    with a:
        def g():
            if a:
                pass
    match a:
        case 1:
            pass
        case _:
            pass
    return a or 1 if a and 2 else [c for c in a if c]
"""
    assert measured(branched, "f") == 11  # ruff: "`f` is too complex (11 > 1)"


def test_create_app_only_puts_the_hub_together():
    now = measured((API / "app.py").read_text(encoding="utf-8"), "create_app")
    assert now <= MOST, (
        f"create_app measures {now} (it may measure {MOST}; it was 256 while it held the routes). A call the hub "
        "answers goes into the module of its part (pos/api/orders.py, floor.py and the rest), and wiring that "
        "branches a lot into a function of its own beside create_app."
    )


def test_no_call_is_defined_where_the_hub_is_put_together():
    app = create_app(OpStore(), settings=SettingStore())
    here = [
        f"{sorted(route.methods)[0]} {route.path} ({route.name})"
        for route in app.routes
        if isinstance(route, APIRoute) and route.endpoint.__module__ == assembly.__name__
    ]
    assert here == [], (
        "pos/api/app.py defines calls again. Each goes into the module of its part of the restaurant, inside "
        f"that module's add_...(app): {', '.join(here)}"
    )
    homes = {route.endpoint.__module__ for route in app.routes if isinstance(route, APIRoute)}
    assert all(home.startswith("pos.api.") for home in homes), sorted(homes)


def test_what_app_py_defined_can_still_be_had_from_it():
    missing = [name for name in DEFINED if not hasattr(assembly, name)]
    assert missing == [], f"pos.api.app no longer gives: {', '.join(missing)}"
    for module, names in assembly.MOVED.items():
        home = importlib.import_module(f"pos.api.{module}")
        for name in names.split():
            assert getattr(assembly, name) is getattr(home, name), f"{name} of pos.api.{module}"
    moved = {name for names in assembly.MOVED.values() for name in names.split()}
    assert moved <= set(DEFINED), sorted(moved - set(DEFINED))
    from pos.api.app import DEMO_PIN, PhotoIn, job_out, sellable  # as the tests and a program ask for them

    assert sellable is importlib.import_module("pos.api.ops").sellable
    assert (job_out, PhotoIn, DEMO_PIN) != (None, None, None)


LOADS_FIRST = """
import importlib, sys
for name in sys.argv[1:]:
    for loaded in [module for module in sys.modules if module == "pos" or module.startswith("pos.")]:
        del sys.modules[loaded]
    try:
        importlib.import_module(name)
    except Exception as err:
        print(f"{name}: {type(err).__name__}: {err}")
"""


def test_every_module_of_the_api_loads_when_it_is_asked_for_first():
    """The tests load `pos.api.app` before anything else of the package, and it loads the others in its own
    order: a module that only loads after another one would never show there. Each is loaded here with
    nothing of `pos` loaded before it, as a program that wants only that one would load it."""
    names = sorted(f"pos.api.{path.stem}" for path in API.glob("*.py") if path.stem != "__init__")
    assert len(names) > 40 and "pos.api.orders" in names
    ran = subprocess.run([sys.executable, "-c", LOADS_FIRST, *names], capture_output=True, text=True, timeout=300)
    assert ran.returncode == 0, ran.stderr[-2000:]
    assert ran.stdout == "", "these do not load by themselves:\n" + ran.stdout
