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
  root of `pos/` never had an error and are held the same way, and so are the routes (`pos.api`), the
  fourteen smaller parts that were mended next, and the printing and the orders after them.
- **A part that is in the list may have as many errors as its number and no more.** A new error anywhere
  fails the test, which prints the part's errors as mypy words them.
- **A number may only fall.** Where a part has fewer errors than is written down, the test fails until the
  number is lowered, so that what was mended cannot come back unseen. A part that reaches none is taken out
  of the list.

A part is a folder of `src/pos`, or a module at its root.

| Part | Errors when the check began | Now |
|---|---|---|
| `menu` | 81 | 81 |
| `orders` | 67 | none |
| `printing` | 57 | none |
| `api` | 15 | none |
| `shipday` | 13 | none |
| `identity` | 5 | none |
| `check_guests.py`, `phones` | 3 each | none |
| `customers_before.py`, `db.py`, `floor`, `push` | 2 each | none |
| `addresses.py`, `guest_display.py`, `keys.py`, `maps.py`, `notes.py`, `online` | 1 each | none |
| everything else, `sync` and `money.py` among it | none | none |

258 when the check began, and 81 now, all of them in the menu. The list in the test is the one that
counts; this table is 2026-12-09's.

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

The fifteen small parts were mended next, 53 errors and two of the printing's that came from the same
line as one of the routes'. One of them was a place where nothing was asked that should have been:
`GET /orders/{id}` called the print service's names of the stations without asking whether it had any, as
the kitchen's screens and the prep list do ask. Every hub `create_app` makes gives it them, so no screen
was ever answered wrongly, and it asks now. The rest were words the code owed:

- **A value asked for twice.** `raw.get("customer") if isinstance(raw.get("customer"), Mapping) else {}`
  asks twice, and a checker follows a name, not a question. It is asked once and kept (`_part` in
  `pos.shipday.read`).
- **A yes or no that stands for a thing being there.** `same = was is not None and ...`, and then
  `was.pays if same`. The thing itself is kept where it counts, and nothing where it does not.
- **One name for two things** in a function: a station's code in one loop and a station or nothing in the
  next, a tip that starts as nothing and becomes a map. The second has a name of its own, or the name says
  once what it may hold.
- **A list of what something must be able to do that said less than was asked of it.** The face engine is
  asked for faces above a `threshold` and its `Protocol` named no such word. A running tunnel's `lines`
  were declared as a field anybody may set to any sequence, where they are only ever read: they are a
  property now, and the `deque` the real one keeps them in fits.
- **Words where only two can stand.** A push is `voip` or `alert` and goes to `production` or `sandbox`; the
  relay and the devices say so now, as the sender already did.
- **A method called `list`.** Inside `PrintLog`, `list[...]` in an annotation after that method means the
  method. The type has a name outside the class (`Found`).

One error is passed over and says so where it stands: `AddLineSent` is `AddLine` with the dish's name left
to the hub, and a checker lets no type ask for less than the one it is made from.

The printing came next, 55 errors, and none of them was a fault in what a printer prints: every sample
paper comes out as it did, to the byte. Twenty-five were the layouts asking twice for the same thing, a
field's choices mostly (`_options`), and most of the rest one name for two things. Three had something of
their own:

- **A mark that is no bag.** `in_print_order` puts a bag's number over a dish, or nothing, or the word that
  it stands under the bar before it, and that word was a bare `object()`, which nothing can be told apart
  from by its type. It is the one member of a type of its own (`SAME_BAG`).
- **Pillow's numbers.** It says the corners of a drawn text may be fractions. They are whole for a text put
  down on a whole dot, which every one is, and one function says so (`_text_box` in `pos.printing.escpos`).
- **Words handed on by name.** `told(dialect, **more)` and `replace(print, **about)` hand on whatever a map
  holds. The one names the two words it takes, and the other says its map may hold anything.

The orders came after, 67 errors in the reports, the points and the checks' own rules. No amount is
worked out differently: every one of them is the same sum, said so that it can be followed.

- **A tally of a count and an amount under one map**, sixteen of them. `{"count": 0, "amount": ZERO}`
  reads as a map of things that cannot be added to. The day's report and the sales say that such a map
  holds either (`dict[str, Any]`), and the three numbers of what dishes cost start in one place
  (`_no_cost` in `pos.orders.sales`).
- **Words handed on by name**, thirteen. A step of a check's history took its words as `**said` beside a
  parameter that a word could have filled. That parameter is by position only now. A sale is made with its
  server's two names said out, and a dish sold with every field in its order (`Sold._make`).
- **One name for two things**, seventeen, most in the long functions of the points and the dishes' report.
- **A yes or no that stood for a thing being there**, and a value asked for twice, as in the small parts.

What is left, all of it in the menu, is mostly of four kinds: a value that may be nothing used as though it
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
