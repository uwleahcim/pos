# Types, a part at a time

The backend's code says what its values are (`def text_for(kind: str, state: OrderState, ...) -> Message |
None`), and until December 2026 nothing read that. The audit of 8 Dec counted 266 places where what the
code says of a value and what it does with it differ, with nothing to stop the next one.

mypy reads the whole of `backend/src/pos` now. Each part of the hub was held to the errors it had on the
day it was counted, so that nobody had to mend 258 before the check was worth having, and the parts were
mended one at a time. The last one was mended on 9 Dec 2026: the hub has no type error, and a new one
anywhere fails a test.

The same day the rules became mypy's strict ones, for every part at once. Every function says its types,
and a function that says none fails the same test.

## What is held

`backend/tests/test_types.py` runs mypy with the rest of the tests, so CI runs it. **No part of the hub
has a type error, and a new one anywhere fails the test**, which prints it as mypy words it.

While the parts were being mended the test held three things, and it still reads the same list, which is
empty now:

- a part that is not in the list (`KNOWN`) has no error, and stays so;
- a part that is in it may have as many errors as its number and no more;
- and a number may only fall: where a part had fewer errors than was written down, the test failed until
  the number was lowered, so that what was mended could not come back unseen.

A part is a folder of `src/pos`, or a module at its root.

The same test holds the strict rules in place. `strict = true` stands for the whole of `src/pos`, no rule
of it is turned off beside it, and nothing is set for some modules alone but that the two libraries without
types are read as anything. One more test writes a function with no types into a file of its own and sees
that the hub's settings find it.

| Part | Errors when the check began | Now |
|---|---|---|
| `menu` | 81 | none |
| `orders` | 67 | none |
| `printing` | 57 | none |
| `api` | 15 | none |
| `shipday` | 13 | none |
| `identity` | 5 | none |
| `check_guests.py`, `phones` | 3 each | none |
| `customers_before.py`, `db.py`, `floor`, `push` | 2 each | none |
| `addresses.py`, `guest_display.py`, `keys.py`, `maps.py`, `notes.py`, `online` | 1 each | none |
| everything else, `sync` and `money.py` among it | none | none |

258 when the check began, and none now. The list in the test (`KNOWN`) is empty, and stays so: a part put
back into it would be let off what every part is held to.

## Running it

```
cd backend
.venv/bin/mypy
```

It reads `[tool.mypy]` in `backend/pyproject.toml`: Python 3.12, the whole of `src/pos`, mypy's strict
rules (`strict = true`). mypy comes with the tests' packages (`requirements-dev.lock`), so an environment
installed from the lock has it. The first run takes about twelve seconds and the next ones about one.

By itself it says `Success: no issues found`, or lists what it found, each with its file and line. The
test says the same with the rest of the tests: `.venv/bin/pytest tests/test_types.py`.

Two libraries ship no types, `openpyxl` and `onnxruntime`. What they give is read as anything
(`ignore_missing_imports` for those two alone), since that is no error of this code.

## How the parts were mended

A part was taken, what mypy said of it mended, and its number in `KNOWN` lowered in the same change, until
the part was out of the list. What follows is what each piece found, for whoever meets the same kind of
error in new code. The eight errors that `pos.sync` had were all of two kinds, and neither was a fault in
what the code did:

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

The menu came last, 81 errors, and no price, dish or choice reads differently.

- **One name for two things**, 57 of them. The menu's store writes its tables one after another in one
  function and called a station and a section `s`, a category and a part of a recipe `c`. The sheet a menu
  is brought in from reads dishes, sizes and entries in three loops that all said `current` and `updated`.
  Each has its own name.
- **A code that has to be there**, 18. A row's code is looked up by its id (`_Ids.code`), which is nothing
  for an id that is nothing, as a category with no parent has. A size cannot be without its dish, though,
  and the database holds that. Those are read with `_Ids.known`, which says so, and asks nothing `code`
  does not ask: where a damaged database pointed at nothing it reads as it always did.
- **The menu's revision** was read in three places as the first row of an answer that may have none. It is
  the highest id of a log, which always answers with one row, and one function reads it (`_revision`).
- A dish's number left is taken down only where there is a number (`MenuService.take`), which
  `count_of` already made sure of, and a field's type is asked whether it is a class before it is read as
  one (`pos.menu.admin`).

Across the whole hub, one of the 258 was a `None` nobody had thought of (the order read without names of
stations, above), and that is what the check is for. The others were words the code owed.

## The strict rules

The ordinary rules do not look into a function that says no types, and ask nobody for any. With the hub
clean by them, the strict ones were tried: 165 places in 33 files, 72 of them in one example menu. They
were mended in one change, and `strict = true` was set in the same one. Nothing the hub does changed.

- **A call to a function that says no types**, 82. Sixty-nine were the example menu calling its three
  small builders (`stock`, `prep`, `comp` in `pos.menu.fixtures.example`), which say theirs now. The menu's
  store sorted its rows and read an effect's numbers with two unnamed functions kept under a name
  (`by_sort = lambda ...`). Each is a function of its own (`_by_sort`, `_dec`).
- **Anything, given back as something**, 40. A function said it returned a map and returned what another
  function called anything. Most came from two places. `write_setting` said it gave back anything, where
  the settings give a map, and fifteen routes returned it. The menu service wraps eight of its methods so
  that an answer is worked out from one menu (`_of_one_menu`), and the wrapping said each took anything
  and gave anything. It keeps each method's own types now, so a route that calls `menu.item(...)` is
  checked against what `item` says. The askings of the map services do the same (`Asking.within`,
  `Suggester._ask`): what is asked decides what comes back. Where the anything is real, a row of a
  database or a stored setting, the value is given a name with its type before it is returned.
- **A function that says no types, or not all of them**, 22: the clock handed to the menu, the sheet a menu
  is brought in from, a database connection handed to the menu store's helpers, three functions of the
  routes with no return type. A builder for a Star printer hands whatever it is made with on to the Epson one
  (`**kwargs`). The three words it may be handed have a type (`MadeWith` in `pos.printing.escpos`), so a
  misspelt one is found.
- **A name taken from a module that only passes it on**, 11. The layouts take three lists of words from
  the script, which takes them from the Epson builder. The script says it passes them on
  (`import BOX_STYLES as BOX_STYLES`). The points take the two limits of a change made by hand from where
  they are defined.
- **A bare container**, 7 (`dict`, `tuple`, `Future`, `Task`): each says what it holds.
- **A passed-over error that is no error**, 3. Two `# type: ignore` on the operations' types and one on
  the recordings' store covered nothing, and are gone.

Giving the menu service's methods their types back showed one thing more, which the ordinary rules then
found: the 86 board's row began as a map of words and was handed two numbers, how many are left and of how
many. It says it holds either.

## What is not held

- **The tests are not read.** Only `src/pos` is.
- **Anything is still a type.** The strict rules ask that every function says its types, and `Any` is one.
  A database connection is `Any` wherever the hub hands one on (thirty places), since a row comes back as
  whatever the query asked for, and a stored setting or an order's fields are `dict[str, Any]`. Nothing
  asks for less of it (`disallow_any_explicit` is not set).
