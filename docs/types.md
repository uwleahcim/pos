# Types, a part at a time

The backend's code says what its values are (`def text_for(kind: str, state: OrderState, ...) -> Message |
None`), and until December 2026 nothing read that. The audit of 8 Dec counted 266 places where what the
code says of a value and what it does with it differ, with nothing to stop the next one.

mypy reads the whole of `backend/src/pos` now, and each part of the hub is held to what it had on the day it
was counted. Nobody has to mend 258 errors before the check is worth having.

## What is held

`backend/tests/test_types.py` runs mypy with the rest of the tests, so CI runs it, and holds three things:

- **A part that is not in its list has no error, and stays so.** The order log and its amounts (`pos.sync`,
  `pos.money`) were made clean first, since everything else is built on them. Most of the modules at the
  root of `pos/` never had an error and are held the same way.
- **A part that is in the list may have as many errors as its number and no more.** A new error anywhere
  fails the test, which prints the part's errors as mypy words them.
- **A number may only fall.** Where a part has fewer errors than is written down, the test fails until the
  number is lowered, so that what was mended cannot come back unseen. A part that reaches none is taken out
  of the list.

A part is a folder of `src/pos`, or a module at its root.

| Part | Errors on 2026-12-09 |
|---|---|
| `menu` | 81 |
| `orders` | 67 |
| `printing` | 57 |
| `api` | 15 |
| `shipday` | 13 |
| `identity` | 5 |
| `check_guests.py`, `phones` | 3 each |
| `customers_before.py`, `db.py`, `floor`, `push` | 2 each |
| `addresses.py`, `guest_display.py`, `keys.py`, `maps.py`, `notes.py`, `online` | 1 each |
| everything else, `sync` and `money.py` among it | none |

258 in all. The list in the test is the one that counts; this table is that day's.

## Running it

```
cd backend
.venv/bin/mypy
```

It reads `[tool.mypy]` in `backend/pyproject.toml`: Python 3.12, the whole of `src/pos`, mypy's ordinary
rules (not `--strict`). mypy comes with the tests' packages (`requirements-dev.lock`), so an environment
installed from the lock has it. The first run takes about twelve seconds and the next ones about one.

By itself it lists every error there is and ends as a failure, and will until the last part is mended.
Whether a change made anything worse is what the test says: `.venv/bin/pytest tests/test_types.py`.

Two libraries ship no types, `openpyxl` and `onnxruntime`. What they give is read as anything
(`ignore_missing_imports` for those two alone), since that is no error of this code.

## Mending a part

Take a part, mend what mypy says of it, lower its number in `KNOWN` in the same change. The eight errors
that `pos.sync` had were all of two kinds, and neither was a fault in what the code did:

- **One name for two things in a long function.** `apply` called the dish of each kind of operation
  `line`, which is a dish in one branch and a dish or nothing in the next. It says so once at the top now
  (`line: Line | None`). Where a branch used `sent` for a yes or a no and another for a stamp, the yes or no
  has a name of its own.
- **A list built to take its first item.** `(_checks(...) or [None])[0]` reads as a list of numbers or a
  list of nothing. It asks whether there are any, and takes the first.

What is left in the other parts is mostly of four kinds: a value that may be nothing used as though it
never were (`union-attr`, `arg-type`), one name for two kinds of thing (`assignment`), a field read off
something declared as less than it is (`attr-defined`), and arithmetic on what may be nothing
(`operator`). Some of those are only words the code owes mypy. Some are a `None` nobody thought of, and
that is what the check is for.

## What is not held

- **The tests are not read.** Only `src/pos` is.
- **The rules are the ordinary ones.** A function with no annotations is not looked into, and nothing asks
  for annotations. A part that is clean could be held to more (`disallow_untyped_defs` for it alone); none
  is yet.
- **The count says how many, not which.** A change that mends one error in a part and makes another leaves
  the number where it was, and passes.
