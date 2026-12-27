# What an operation carries, written down

An order is the replay of its operations (ADR 3). There are 17 kinds (`pos.sync.oplog.KINDS`), and each
carries what it says in `data`: a new dish its line, its choices and its price; a payment its amount and
how it was paid. An operation is kept for good, in the log for as long as the restaurant keeps its history
and in a terminal's outbox for as long as no hub answers, and it is written in two programs that are
installed apart: the app, and the hub for what it fills in on the way.

What each kind carries was written in comments beside `KINDS`, and read by hand wherever the log is
replayed: nothing would have said that one side had spelled a key another way. So each kind now says what
it carries, as each answer does ([What the hub answers, written down](answers.md)).

## What there is

- **A type for each kind**, in `backend/src/pos/api/operations.py`: a `TypedDict` for its `data`, and
  `DECLARED` names the type of every kind. A key is there or not; the few that are always there are
  `Required` (a dish's `line_id` and `item`, a payment's `payment_id`). One that may be `null` says
  `| None`. What every kind may carry (`by`, `by_id`, `offline`) is `Said`; what a manager approved is
  `Approved`. An order's fields are the same type the answers use (`OrderFields`), and so are a dish's
  choices (`DishRequest`) and its price (`Priced`): what a screen writes and what it is answered cannot
  drift apart.
- **Two shapes, which differ in little.** `DECLARED` is an operation as the log holds it, after the hub has
  done its part: it prices the dish from its menu, numbers a to-go order, fills in the name of a void's
  reason and the rule of a charge. `SENT` is the operation as a screen sends it. It is the same but for
  three things a screen says in its own words and the hub writes down in the hub's:

  | A screen sends | The log holds |
  | --- | --- |
  | `approval`, the token a manager's PIN gave it | `approved_by`, who that was |
  | `delivery_fee` as the band it picked or the amount it typed (`FeePicked`) | the fee as it is charged here (`DeliveryFee`) |
  | `tax_exempt` as for whom and under which certificate (`ExemptAsked`) | that, with who marked it, when, and the manager behind it (`OrderTaxExempt`) |

  No stored operation carries a screen's word for any of the three. One more thing a screen says is read
  by the hub and written down nowhere: `free` on a `create`, which is what the screen's map showed of the
  table when a tap opened the check (`pos.orders.free_table`, [one-tap-one-check.md](one-tap-one-check.md)).
  And a screen may leave one key to the hub that the log always holds: the `item` of a dish it rings in,
  which the hub writes from its menu.
- **The hub reads what a screen sends against its type**, key by key, before its rules judge it: see "At
  the door".
- **Every test holds it.** Both order logs, the one in memory and the one in PostgreSQL, read each
  operation they store in a test against the type of its kind (`backend/tests/operations.py`, on for every
  test from `tests/conftest.py`). It may carry no key the type does not name, at any depth, and each value
  is of the declared kind: no number where a string is declared, no `null` where none is allowed, none
  of a screen's own words. The test that stored it fails at the line that stored it, whatever the test is about, and
  says which key. Where a route between the test and the log answers 500 instead, the test fails all the
  same. A run of the suite reads about 56,000 operations.
- **A test that stores what nobody writes says so**: `@pytest.mark.any_operation`. It is for the tests of
  what the replay makes of a log it cannot trust (a time that is no time, a dish that is a code and nothing
  else).

`backend/tests/contract/test_operations.py` holds the arrangement itself: every kind declares; the fields
the replay keeps (`ORDER_FIELDS`, `LINE_FIELDS`) are the fields declared; with the keys it always has and
no other, every kind is one the replay reads; what a screen sends is what the log holds but for the three
things above; the reading finds a key too many, a value of another kind and a screen's own word that was
stored, in both logs; and two tables with an evening behind them store every kind through
the hub, so no declaration is one that no test happens to read.

## At the door

A screen keeps what was rung in until a hub has it. Told 500, it sends the same again every three seconds
for as long as it takes, in order, with everything rung in on it since waiting behind
(`apps/pos_app/lib/outbox.dart`). Told that an operation was refused, it lets go of it and shows the server
why. And an operation that is stored is replayed for good. So nothing a screen sends may be answered with a
500, and nothing may be stored in a shape its kind does not declare.

`POST /orders/{id}/ops` reads each operation against the type of its kind as a screen sends it (`SENT`),
key by key, before any rule judges it (`backend/src/pos/api/door.py`). The tap is kept, and what cannot be
read is left out (Mike, 2026-12-07). Each key is one of four things:

| The key | Where it cannot be read | Why |
| --- | --- | --- |
| is one the kind does not declare | it is left as it came | A newer screen may say more than this hub knows. The replay passes over it. |
| is judged by a rule of the hub (`RULED`) | it is left for the rule, which refuses in its own words | How many of a dish, the choices of a dish, a payment's amount and its id, a manager's token: [What the hub refuses to write into an order](order-log-integrity.md). |
| says what the operation is about (`POINT`, and the `line_id` of a dish) | the operation is refused, `invalid_operation`, with a problem `unreadable` that names the key | Left out, it would do something else than was asked: a `fire` with no course sends everything, a discount with no dish is on the whole check, an allergy with nothing in it takes the allergy off. |
| is anything else: a detail | the key is left out and the rest is stored | A dish whose seat cannot be read still goes to the kitchen. |

"Cannot be read" is: not of the declared kind. A string where a number is declared, a list where a string
is, `null` where none is allowed. A number is never read out of a string. The one thing read kindly is
older than the door: an amount of money sent as a number (a payment's `amount` and `tendered`, a
discount's `value`) is taken by its rule as it always was, and is now stored as the text it stands for.

- **The server is told.** A refusal reads "The hub could not read this (line_id), so it was not done. Try
  again; if it happens again, this screen needs a look.", and the app shows it as it shows any refusal. The
  rest of the batch goes through.
- **The hub's log says what was left out or refused**, with the screen, the kind, the key and what was
  there: once an hour for a screen, a kind and a key, so a build that does it with every tap does not fill
  the log. A detail that goes missing on a check is found there.
- **A manager's token is never stored.** The rule it was for swaps `approval` for who approved. One sent
  with an operation no rule asked it of (a note changed, a token beside it) is dropped before the log.
- **What a `close` says of money is the hub's to write.** A screen says `nothing_due` (what it showed), or a
  `reason` and a manager's token. The rule for a check with money owed reads them (`pos.orders.unpaid`;
  [voids.md](voids.md), "Closing a check with money owed"). The log keeps `owed`, `reason`, `reason_name`
  and `approved_by` only where money was owed, and `nothing_due` never. A screen that says any of the four
  itself is not believed.
- **An order's number of the day is never a screen's.** `order_no` on a `create` or a `set_field` is dropped
  before the log, and the hub writes its own on a to-go order's `create`: the day's count goes on from the
  numbers the orders carry ([counter-mode.md](counter-mode.md), "A screen never says the number").
- **A log that holds such an operation already still reads.** The hub that keeps its log in memory used to
  store first and fail after. The replay (`pos.sync.oplog.apply`) now passes over an operation that says no
  dish, discount, charge or payment in text (`NAMED`), and the operations after it count. A `fire` with
  no course it can read sends nothing; a discount on a dish it cannot read is on nothing; a dish with no
  name has none; a seat or a course that is no seat or course is none, or on a changed dish the one it had.

**Text no store can keep is taken out first.** A NUL, and half of a surrogate pair (what is left of an
emoji that was cut through the middle), are text PostgreSQL keeps in no column, and no answer can be
written with half a pair in it. The app cut an allergy's note that way, at the box's limit. A hub on
PostgreSQL answered that step 500 every time it was sent, and the screen sent nothing else until it was
taken. The hub that keeps its log in memory stored the step and could then answer neither the order nor
the open orders (the audit of 2026-12-09). So both are taken out of every JSON body as it is read, before
the door and before any rule reads a word of it (`backend/src/pos/api/bodies.py`, which every route of the
hub reads its body through): out of an order's operations, and out of every other call. Taken out and not
refused, for the door's own reason: the tap is kept, and the allergy reaches the kitchen without half of
an emoji that nobody could have read. An order from the website is cleaned the same way as it is parsed
(`backend/src/pos/online/gloriafood.py`), and the app cuts no text through a character any more
(`apps/pos_app/lib/words.dart`). `backend/tests/contract/test_bodies.py` holds it: the step on both logs,
the class of every route, and every call that changes something tried with such text on a hub that keeps
everything in PostgreSQL.

What Twilio answers is cleaned the same way, where it is parsed (`_json` in `backend/src/pos/twilio.py`): a
customer's text is a stranger's words too. A hub on PostgreSQL could not write such a text down, and
every asking ended at it: the texts that came after it waited until it was a quarter of an hour old (the
audit of 2026-12-10). The listener also takes each text by itself now (`Listener` in
`backend/src/pos/texts.py`). A text that the hub's rules or its database refuse for any other reason is
passed by, and the hub's lines say so once, by Twilio's name for the text and without its words:
`texts: text SM… could not be written down`. `backend/tests/test_text_inbox.py` holds both, on both stores.

What Shipday answers is cleaned there too (`_read` in `backend/src/pos/shipday/client.py`), and so is what a
map service answers (`read_answer` in `backend/src/pos/addresses.py`): a customer's name, a note, a driver's
name and an address are a stranger's words. Half of an emoji in a name had `GET /shipday` answered 500 for
as long as Shipday listed that delivery. In a driver's name, PostgreSQL refused the step that writes the
driver on the check, at every round, and no delivery listed after it was followed (the audit of
2026-12-10, fourth pass). Three things hold since. Nothing a row holds makes its reading raise
(`backend/src/pos/shipday/read.py`): a number is one the hub can keep, an amount is under a thousand
million, a moment is between 1970 and 2100, and anything else reads as none. A row that cannot be read all
the same is left out and the rows beside it are read (`ShipdayBoard._row`). And the hub takes each delivery
by itself in what it does after a round (`Alone` in `backend/src/pos/api/shipday.py`): one whose check
cannot be written on is passed by and tried again at the next round, and the hub's lines say so once in an
hour, by Shipday's id and the check's number and without the error's words:
`shipday: moving its check as Shipday says went wrong for its order 7001, check #12 (DataError)`.
`backend/tests/shipday/test_strangers.py` holds it on both logs, and `backend/tests/shipday/test_read.py`
the reading.

**A NUL in a call's address is refused.** A path names a thing by its id and a query says which ones are
asked for, and no screen writes a NUL into either. Anybody on the network can write `%00` there, and
PostgreSQL will not even look up a text with a NUL in it: 29 of the 58 calls that take an id in their path
were answered 500 from inside a store, and `GET /print/log/paper` by its query (2026-12-10). Such a call is
turned away with 422 `bad_url` before the hub looks for its route, the same whichever store the hub keeps,
with nothing of it read (`backend/src/pos/api/urls.py`). Refused and not cleaned: an address is not words
somebody typed, and one with the NUL taken out would name another thing than the one asked for. Half of a
surrogate pair does not come in an address at all: the server reads bytes that are no UTF-8 as U+FFFD before
the hub sees them. `backend/tests/contract/test_urls.py` holds it, on both logs and with a NUL in each part
of every call's address on a hub that keeps everything in PostgreSQL. A form (Twilio's calls) is read by
neither rule.

**A number JSON does not have is refused.** Python's reader takes three words for numbers that JSON has no
word for (`NaN`, `Infinity`, `-Infinity`), and reads a number too big for a float (`1e400`) as infinity.
PostgreSQL keeps none of them in a `jsonb` column. Under any key of an order's step, a hub on PostgreSQL
answered the call 500 from inside the log. The hub that keeps its log in memory took the step, and with
such a number for the ticket's number it could then answer neither that order nor the open orders (the
audit of 2026-12-10). A body that holds one is answered 422 `json_invalid`, as a body that is no JSON is,
where every call's body is read (`backend/src/pos/api/bodies.py`), and nothing of the call is taken.
Refused and not taken out: there is nothing to put in the number's place, and no screen sends one, since
Dart's `jsonEncode` throws on each. A text that spells one (`"NaN"`) is a text, and a number too small for
a float (`1e-400`) is read as 0, both as before. `backend/tests/contract/test_bodies.py` holds it on both
logs, under five keys and deep inside a list.

**A day near the end of the calendar is no day.** The calendar the hub counts with stops at the year 9999
and starts at the year 1. A report adds a day to the day it is asked for (a day of service ends at four the
next morning) and holds a span beside the weeks before it, so the calendar's last day and its first weeks
could not be reckoned with. Twelve calls that read a day or a span from their address fell over there and
were answered 500: `GET /reports/day`, `/reports/sales`, `/reports/sales/sheet`, `/reports/dishes`,
`/reports/kitchen`, `/reports/suggestions`, `/reports/waste`, `/waste`, `/orders`, `/orders/ahead/prep`,
`/deliveries/runs` and `/reservations` with `9999-12-31`, and three of the reports with `0001-01-01`; so
did `POST /reports/day/print` with the day in its body (the audit of 2026-12-24; no screen's calendar
reaches either, a typed address does). A day that comes in a call
is read in one place, `a_day` in `backend/src/pos/localtime.py`, which takes the days from 1900 to 2999
(`FIRST_DAY`, `LAST_DAY`) and no others. Each call refuses the rest in the words it already had for what is
no day: 422 `bad_value` "That is not a day.", and `bad_day` for the reservations. **A new call that reads a
day from its address or its body reads it through `a_day`, never through `date.fromisoformat`.**
`backend/tests/contract/test_urls.py` holds it: every call that only reads is sent such days under each
thing its query declares, and none may fall over; the test files of the twelve calls hold their words.

**What a manager's setting holds is weighed before it is worked with.** A setting is checked by hand, key
by key, deeper than the hub's description of the call says, and two of those checks fell over (500) on what
they were handed (the audit of 2026-12-24). The small check of the guest display (`small_under`, and each
of `small_amounts`) was rounded to cents before it was held against its most, and an amount with more
digits than the hub counts with (thirty of them, or `1e400`) cannot be rounded at all: it is now held
against its bounds first (`_tip_money` in `backend/src/pos/guest_display.py`). And what a print layout is
for (`match`: `order_types`, `stations`, `ticket_kinds`) was walked as a list whatever it was: `true` or a
number cannot be walked, and a text was walked letter by letter. What is no list is refused, `… must be a
list` (`_listed` in `backend/src/pos/printing/layouts/clean.py`). **A new check does the same: the kind of
a value first, then its bounds, then the arithmetic.** `backend/tests/test_guest_display.py` and
`backend/tests/printing/test_print_layouts.py` hold the two.

**A menu no screen could read is not kept.** A change of the menu is read field by field (`decode` in
`backend/src/pos/menu/admin.py`). Two of a menu's fields are free in form, and the engine reads both each
time a screen asks for the menu: when a menu is open (`schedule`), and what a dish changes of a question it
asks (an attachment's `overrides`). Each was read there as if it were well made. A schedule whose day was no
day, or whose opening time was no time of day, was saved, and from then on `GET /menu`, `GET /menu/items`
and `GET /menu/search` were answered 500 for every screen until someone put the row back; an attachment
whose `min`, `max` or `default` was of another kind did the same, and one whose `hidden` was no list stopped
the save itself with a 500 (the audit of 2026-12-24, third batch, which sent each call that writes a body
the hub takes whole and then every part of it odd in turn). Four more came out the same way. A change whose
`data` was no object was a 500, for every kind of change. A unit that is nothing of its base stopped the
menu, because what is measured in it is divided by it; on PostgreSQL, which keeps a unit to six places, a
unit smaller than that was kept as nothing, and then the editor could not be opened to put it back. A yield
of next to nothing was saved, and the cost of each dish it is in had more digits than the hub counts with.
And on PostgreSQL the menu's own tables refused what their columns do not hold (a whole number wider than
its column, a measure of more digits, a word the column does not list), which the editor was told as a 500
with no words.

None of it is kept now, and none of it is a 500:

- `decode` reads the two free fields as the engine will (`_read_schedule`, `_read_overrides`). It refuses a
  number below zero wherever none can be: every count and every measure, but not a choice's price, which
  may take money off, nor the numbers that only put things in order. It refuses a unit smaller than the
  database keeps. Each is 422 `bad_change` with the field named:
  `change 1: Menu.schedule.weekly.from: expected a time of day like 11:00`. What a schedule or an override
  says besides is kept as it came.
- `problems` then costs every size the way a screen's menu will (`_reckoned`) and refuses a menu on which
  one cannot be costed: 422 `menu_problems`, with `bad_measure` and the size. A recipe that is no item's,
  variant's or ingredient's is `bad_owner`.
- What the database still refuses is undone with its transaction and said: 422 `menu_problems`, with
  `store` and PostgreSQL's own sentence (`MenuStore.save` in `backend/src/pos/menu/store.py`). A dry run
  does not ask the database, so it says nothing of these.

A workbook is read through the same `decode`, so it saves nothing of the kind either. **A new free-form
field of the menu that the engine reads gets its reader in `decode` in the same change.**
`backend/tests/menu/test_odd_changes.py` holds each of these, and on PostgreSQL what its tables refuse.

`backend/tests/contract/test_door.py` holds the door. Every kind is sent with each of ten odd values under each
of the 207 keys the kinds declare, and without each key that is always there: 2,080 operations, each to an
order of its own that was waiting for it, on the log in memory (on PostgreSQL two values a key: the door is
the same code in front of either log). None may raise. What is stored is read against `DECLARED` as in
every test. A key that says what the operation is about is refused in the door's words, a rule's key is
never refused in them, and an operation with a detail left out becomes all that the same operation
without the detail becomes. The replay is tried with the same values put straight into a log.

Measured when this was written, before the door and after: of 2,070 such operations sent to the hub, 1,141
were stored as they came and 12 raised; now none does either. Of 2,022 put straight into a log, 54 stopped
the replay; now none.

## A log from before the door

The door reads what a screen sends from now on. A log written before it, or by another build, may hold an
operation with a value of another kind: a note that is a number, a table that is a list. The replay never
failed on one. But it copies some of them into the order as they came, and the order's answer and its check
passed them on. The answer was then not what it declares, and a screen might not read it.

The order as the hub holds it is left as it is. The hub goes by what is there, odd or not: a delivery whose
word of having been sent to Shipday nobody can read is still not sent a second time, and an order promised
for no time that can be read is still one somebody named a time for. Having the replay leave such a value
out was tried first, and the tests that hold those two failed (`tests/shipday/test_send.py`,
`tests/printing/test_restaurants_clock.py`).

So what a screen is answered is made to fit on the way out (`backend/src/pos/api/old_logs.py`), in the
order's answer (`GET /orders/{id}`, both lists of `GET /orders`, `GET /orders/last`) and in its check:

- **A field of the order** is answered only if it is of the kind its declaration says (`OrderFields`):
  words, a whole number, yes or no, a thing with keys of its own, and nothing where the field may be
  cleared that way. A field of another kind is left out, as a field nothing wrote is. A number with a
  fraction is no whole number, and `true` is no number. The kinds are read off the declaration itself when
  the hub starts, so there is no second list to keep.
- **A dish's note** that is no words is answered as no note, and what was asked of a dish (`request`) that
  is no thing as nothing.
- **A void's reason** that is no words is answered as none. **Who approved** a void, a discount or a
  charge is answered only as a staff id and a name in words. Anything else is nobody.
- **A payment says its amount to the cent on the check.** "7" in the log is "7.00" there, and what is no
  amount is "0.00". The check adds up as it always did.

Nothing is refused and nothing in the log is rewritten.

A thing with keys of its own is not read inside. A split that names no way to split, or what Shipday said
with a key missing, is passed on as it came. An older hub may have written less under the same key, and
dropping the whole of it would lose what it did say.

Measured before and after, with each of ten odd values under each key a kind declares, put straight into
a log, once stamped after the order's own operations and once before them: of 4,042 such operations, 1,268
showed in the order's answer or its check as something those do not declare. Now 76 do, and each is a
thing that is empty or holds something odd inside. `backend/tests/contract/test_old_logs.py` reads both
answers against their declarations for every one of them, and holds that answering leaves the order as the
hub holds it untouched.

### Everything else that reads an order

The same 4,042 logs were then put in front of every other reader, each once as a table's check and once
as a delivery for later: 38 reads (the floor, the kitchen's screens, the orders still to come, every
report, a check's history), and what a service does to such an order next, 18 steps from ringing a dish in
to voiding the check, with the prints. Four things were wrong, and each is put right where it read:

| What | Logs | Why | Now |
| --- | --- | --- | --- |
| Sending to the kitchen, an allergy told after, the pack sheet and the kitchen's pass fell over | 20 | A ticket joined a dish's note to the menu's own, and a note that is no words cannot be joined. The send itself was answered 500, and a screen that is told 500 asks again for as long as it takes. | A ticket says the note in words whatever it is, as the prep sheet already did: `7` prints as 7. |
| A check's history fell over | 76 | It walks the operations themselves, and read one the replay passes over: a dish, a discount, a charge or a payment with no id that can be read, a discount on a dish that cannot be. | It passes over what the replay passes over. |
| The report of adjustments fell over | 10 | It read who approved a discount as somebody with a name. | It reads the check as a screen is answered it: somebody by id and name, or nobody. |
| The floor answered what it does not declare | 88 | It passed on a guest count that is no number, and a server that is no words. | It says how many only where that is a whole number, and whose table only in words. |

The kitchen's paper and the order's answer differ on one point, on purpose. A dish's note that is a number
is no note in the answer, whose declaration allows only words, and is printed on the ticket, where losing
a note costs more than printing an odd one.

`test_old_logs.py` holds this too: every log's history; every log of each kind in one hub, as a table's
check and as a delivery, in front of the 25 reads that go through all the orders and the three that are
one order's own; and one order with several such operations taken through a service, step by step.

### The kitchen's screens, once they said what they answer

A station's screen and the pass then declared their answers (`pos.api.answers.kitchen`), and the same
4,042 logs were put in front of them again, now with something to read them against. Each went with a
kitchen's worth of order around it (a dish the wok cooks, with choices, a note, a seat and an allergy told
for it, sent, whatever the odd operation rang in sent after it, and the first dish made), once as a
table's check and once as a phone order being made, in front of a station's screen, the packer's and the
pass. Of the 8,084, 10 were answered other than declared (6 as a table, 4 as a phone order), all for one
reason: a ticket passed on a guest count or an order number of `true`, which the code took for a whole
number. A ticket now says either only where it is one, as it already did for the promised time. Nothing
else misfit: what a ticket says of a dish is read by the replay or, for its note, put in words by the
ticket, and neither passes a value on as it came.

A ticket says a table, a server and a customer in words whatever the log holds, as the paper does
(`str`): a server that an old log holds as a list is on the screen as that list is written.

### The orders ahead and the prep list

The list of orders still to come and the prep list declared their answers next (`pos.api.answers.ahead`),
and each of the 4,042 logs went in front of both as a catering order for tomorrow: a dish the wok cooks, a
deposit paid, sent. Each was read alone and beside a second order for the same minute, because both lists
then sort the two by their numbers. Two things were wrong, both about an order's number:

| What | Logs | Why | Now |
| --- | --- | --- | --- |
| The prep list fell over, once another order was for the same minute | 6 | It sorted by the number as the log holds it, and words, a list or a thing do not sort among numbers. | It sorts by the number where that is a whole number, and by none otherwise. |
| Both lists answered what they do not declare | 2 | They passed on a number of `true`, which the code took for a whole number. | They say a number only where it is one. |

The reads of the section above did not find the first. They asked for the prep list of the day that was
running, and their deliveries were for the day after, so that prep list had no order on it and nothing to
sort.

### The day's report

The day's report and the day so far declared their answers after that (`pos.api.answers.day`,
`pos.api.answers.today`). Each of
the 4,042 logs went in front of the day's report as every kind of check it tells apart: a table still
open, one closed with something due, one charged no tax, a bar tab, a phone order, a check voided whole,
an order rung in for tomorrow, and a table left open from the day before, read in the report of the day
after. Each stood beside a check of the same kind that holds nothing odd, since the report puts the two
in order. That is 32,336 readings. None fell over. 58 logs were answered other than declared, each of
them as all six kinds of check a list names, and all for one reason:

| What | Logs | Why | Now |
| --- | --- | --- | --- |
| The lists of checks (open, closed and not paid, left from an earlier day, charged no tax) answered what they do not declare | 58 | A list calls a check by its table, its number, the customer's name and the server, and passed each on as the log holds it: 14 logs for the table, 16 for the number, 14 for the name, 14 for the server. | A list says the table, the name and the server only in words, and the number only where it is a whole number, as the order's own answer and the floor do. Anything else is none. |

The app's model already took a name or a server that is no words for none, and a number that is no number
for none (`DayCheck.fromJson`). It put the table in words whatever the log held, and cut a number that is
not whole down to one (`2.5` to 2), so those are what a screen showed.

Nothing else in the report misfit. Every figure is added up from the check as `check_for` reckons it, and
the splits by who rang a dish in, by hour and by how a payment was taken go by what the replay read.

The day so far (`GET /reports/today`) holds this same report as its `day`, and the rest of it is sums.
It was read with every log of each kind in one hub, as "Everything else that reads an order" describes,
now against what it declares.

### The sales report

The sales of a span of days and their table for a spreadsheet declared their answers next
(`pos.api.answers.sales`), and the week-ago span the day so far holds was declared with them. Each of the
4,042 logs went in front of both as the same eight kinds of check, each beside a check of that kind that
holds nothing odd, in the sales of the two days from the one that was running: 32,336 readings. None fell
over, and none was answered other than declared. A span says nothing of a check by its table, its number
or its customer, and what it says of who rang a dish in and how a payment was taken goes by what the
replay read.

One thing was put right all the same. The sales by server took whose check it is in words whatever the
log held (`str`), so a check whose server an old log holds as `true`, a number, a list or a thing was a
row of its own called as that is written: 30 of the logs, 20 for the server's id and 10 for the name. The
sales now read a server only where the log holds words, as the day's report does, and such a check is
with the checks that name nobody.

### Dishes sold

Dishes sold and the food cost week after week declared their answers after that
(`pos.api.answers.dishes`), and the week's food cost the day so far holds was declared with them. Each of
the 4,042 logs went in front of them as the same eight kinds of check, each with a dish of the menu rung
in on it (a quart of General Tso's chicken with two choices, priced by the menu and costing 9.00 to make)
and beside a check of that kind that holds nothing odd. A food cost was aimed for by the location and
another by the dish's category. Each was read three ways: as Dishes sold for the two days from the one
that was running, as the week's food cost taken from that, and as eight weeks of the food cost asked for
the dish. That is 32,336 readings. None fell over, none was answered other than declared, and nothing was
changed. The week's food cost was said in 28,294 of them: in all but those of a check voided whole, where
nothing sold was left to hold to a number.

Dishes sold says nothing of a check by its table, its number, its customer or its server. A dish is
counted from the check as `check_for` reckons it, and the sales put its name, its size and its choices in
words before any report reads them (`pos.orders.sales.sale_of`).

`test_old_logs.py` holds a part of this: each log once, as a table's open check with the dish on it, read
as Dishes sold, as the week's food cost and as one week of the dish. All eight kinds of check with eight
weeks each took two and a half minutes, and are not in the suite.

### The adjustments, the kitchen's times and the suggestions

The other reports that read an order declared their answers last (`pos.api.answers.adjustments`,
`pos.api.answers.kitchen`, `pos.api.answers.suggestions`). Each of the 4,042 logs went in front of them
twice, as a table's check and as a phone order, each time with something for every list of the
adjustments on it: a discount a manager approved, a charge, a dish taken off before it was sent, one sold
at a typed price, one voided after the kitchen had it, and a dish taken from another's suggestions. Each
stood beside such a check that holds nothing odd. That is 8,084 readings of each report. None fell over.
The kitchen's times and the suggestions were answered as declared every time: the first says a table
and a customer in words whatever the log holds and a number only where it is one, as the kitchen's
screens do, and the second says nothing of a check at all.

93 logs were answered other than declared, all by the adjustments, for two reasons:

| What | Logs | Why | Now |
| --- | --- | --- | --- |
| Every list of the adjustments called a check by what the log holds | 84 | A row says its check's table, its number and the customer's name, and passed each on as it came: 32 logs for the number, 28 for the name, 24 for the table. | A row says each only where it is of the kind an order's own answer declares (`pos.api.old_logs.field`), and none otherwise. A table by a whole number is a table there, and stays one here. |
| A void said why and who approved it as the log holds them | 9 | The list of voids passed on a reason that is no words (7 logs) and an approver that is no somebody by id and name (2). | The reason is its id in words or none, and who approved it somebody by id and name or nobody, as the order's own answer says both. |

The app's model reads a row's number as a whole number or none and fails on anything else
(`AdjustmentsReport.fromJson`, tried with a number in words, with a fraction, yes, a list and a thing, in
each of the four lists that say one). So one such check among those read kept a manager's screen from
showing the report at all. It put the table and the name in words whatever they were.

The waste of a span of days declared its answer with these (`pos.api.answers.waste`). It reads no order,
so no log was put in front of it.

`test_old_logs.py` holds the whole of this sweep (9 seconds), and a named test reads such a check through
the hub.

### A check's history, the guests, a customer's card and the drivers' runs

The calls left that read an order and answer a screen declared their answers together: a check's history
(`pos.api.answers.history`), the guests' list with all it holds of one guest and of one check
(`pos.api.answers.guests`), a customer's card and the same order again (`pos.api.answers.customers`), the
drivers' runs (`pos.api.answers.runs`), the deliveries at Shipday (`pos.api.answers.shipday`), the guest's
display (`pos.api.answers.display`) and the staff's contests (`pos.api.answers.contests`). 35 calls.

**A check's history.** Each of the 4,042 logs was read as a table's check and as a delivery: 8,084
readings. None fell over, and every step of every one fits the shape declared for what it is (`what`). A
step that says what a field was and is now passes both on as the log holds them, and is declared so: the
history is where a manager reads what was written. The part that names the check (`order`) is not that, and
it passed its fields on the same way. 146 logs were answered other than declared there, in 292 of the
readings: 64 for the guests, 56 for the check it was merged into, 48 for the number, 40 for the server, 30
for the customer's name, 30 for the kind of order and 24 for the table. The history now names its check
only by what an order's own answer would say (`pos.api.old_logs.field`). The app reads the check merged
into as words or nothing and fails on anything else (`CheckHistory.fromJson`, read in the code and not
run), so such a check's history could not be opened.

**The drivers' runs, a customer's card and a guest read closely.** Each says an order's number, and passed
it on as the log holds it. 16 logs gave a bag of the runs a number that is no whole number. The card and
the guest show only a customer's latest few orders, so a hub of thousands hides most of them: each log was
read again alone in a hub, as a delivery to one phone number, the guest two days later. 3,682 of the 4,042
are then a visit with a dish on it, and the same 16 gave the card's order and the guest's visit such a
number. All three now say a number only where it is a whole one, as the order's own answer does
(`pos.orders.runs`, `pos.customers.customer_card`, `pos.orders.guests`). The app reads the number of a
bag and of a card's order as a number or nothing and fails on anything else (`lib/runs.dart`,
`lib/customers.dart`, read in the code and not run).

**Everything else.** With all 35 declared, every log went through the hub once more, the 8,084 of them in
one hub for each kind of operation: the guests' list, who paid, the points changed by hand, one guest, the
runs, Shipday, the customer's card and the contests through all of them, then each order's history, same
again, points, seated parties, tags and guest's display. 48,640 readings. None fell over and none was
answered other than declared.

`test_old_logs.py` holds the history of every log against its steps, the card and the visits of every log
alone, and the lists and three of each order's own calls through the hub
(`test_no_reader_of_orders_falls_over_what_a_log_holds`).

### The settings that read an order

Two of the location's settings say something of the orders, and declared their answers with the rest
(`pos.api.answers.floor`, `pos.api.answers.layouts`): the floor editor's plan lists the tables with an open
check (`busy`), and the layouts' page lists the checks of the last days a layout can be tried on
(`existing_tickets`).

Each of the 4,042 logs was read as a table's check and as a delivery, 8,084 readings. 7,844 of them are a
ticket to try a layout on. None fell over and none was answered other than declared. Two things were put
right all the same:

| What | Logs | Why | Now |
| --- | --- | --- | --- |
| No floor plan could be saved | 12 | A table with an open check cannot be taken off the plan, and the editor took whatever the log holds for a table, written out: `True`, `2.5`, `[]`, `{}`. No plan has such a table, so every save and the reset were answered 409 `table_busy` ("Table True has an open check") for as long as the check was open. Run with one such log. | A table is one only where the order's own answer would say it (`pos.api.old_logs.field`): words or a whole number. |
| A ticket was called by what the log holds, written out | 28 | A ticket's name and the line under it put the table, the guest count, the server and the address in words whatever they were ("Server True"): 12 logs for the server, 6 for the address, 6 for the table, 4 for the guests. | Each is read as the order's own answer says it. |

The floor map itself still files such a check under what the log holds, written out
(`pos.floor.plan.table_status`), where no table is drawn; only the editor counted on it.

`test_old_logs.py` holds both: every log's ticket, a plan saved beside two such checks, and the two
settings among the reads that go through every log of a kind.

### The text that failed, on Keys and connections

One of the hub's own pages says something of an order. Keys and connections names the last text to a
customer that failed by its order's number (`GET /hub/keys`, `texts.last_failed.order_no`), and read the
number off the log as it stands. 32 of the 4,042 logs hold something else for it: a yes or no, a number
with a fraction, words, a list, a set of keys. The page would have named the text by that. It now reads
the number as the order's own answer says it (`pos.api.old_logs.field`): a whole number, or none.

`test_old_logs.py` holds it: a text fails for an order with each such number, and the page is read after
each.

### The bonus in the host's book

The reservation book and the waitlist read no order. Where the host's screen asks, they say the bonus
that is due a party's number (`?bonus=true`, [Points](points.md)), and that is counted off every order
the number is on. So the 4,042 logs were put in front of them too: every log of a kind in one hub, each
as a table's check and as a delivery that carries a number, 8,084 in all, with a table booked and a party
waiting under that number. The book, the list and the tables the number booked were answered each time,
and as their calls declare. Nothing had to change.

`test_old_logs.py` holds it, kind by kind.

### The papers of an order

The calls that put an order on paper declared their answers last, with the print log that keeps every
paper (`pos.api.answers.prints`): an order's bill, its pack sheet and its bag labels, the day's report,
the prep list, a layout's preview and sample, and the log's own three.

Every log went through them, each as a table's check and as a delivery, 8,084 in all, every log of a kind
in one hub. A bill was asked of each, and a pack sheet and the labels of two bags. 7,644 bills printed and
3,838 pack sheets and as many sets of labels; the rest were refused with 409, as an order with nothing on
it is and a pack sheet for an order that is not to go. The day's report was printed in each hub, 17 of
them. Then the print log was read page by page, and each of the 15,337 prints with its paper as it came
out. None fell over and none was answered other than declared.

Two more passes over the same logs. Each of the four layouts the hub comes with was previewed with each
order, 32,336 previews, and in each hub a sample of each layout was printed for two orders and 40 bills
were printed again from the log (136 samples, 680 reprints): none fell over, and each answered as
declared. And each of the 4,042 logs was made a catering order for the next day, every log of a kind in
one hub, and that day's prep list printed and read back from the log: 16 printed, and the hub of the
logs that void an order answered 409 `nothing_to_prep`, no dish being on an order ahead there.

Nothing in the hub had to change for the answers. One thing was found: 12 of the 7,644 bills were called
"Table True", "Table ['x']" or "Table {'a': 1}" in the print log. They are the bills of logs whose table
is no words. The name is words, as declared, so no answer was wrong; it is the same thing the layouts'
page showed for a ticket before it was put right (above).

`test_old_logs.py` holds the papers
(`test_the_papers_of_an_order_print_and_read_back_as_declared_whatever_its_log_holds`): every case of a
kind in one hub, once as a table's check and once as a delivery, the table's bill, the delivery's pack
sheet and labels, a refusal only in the hub's three words for it, and every print read back with its
paper.

### What a paper calls an order by

A bill, a ticket, a pack sheet, a label and a ticket of the kitchen's screens each said the order's table,
server, customer and the rest as the log holds them, written out: `str(fields.get("table") or "")`. The
order's own answer reads each field by its kind (`pos.api.old_logs.field`), and the printing may not
import `pos.api` ([module map](module-map.md)). So the reading a paper needs stands beside the log, with
the other readers of an order's fields (`pos.sync.oplog`): `in_words` gives a field where it is words and
"" otherwise, `whole_number` a whole number or none (and `true` is no number), `table_in_words` the
table as a screen's word or an older screen's number. Wherever `pos.printing` puts one of those fields
into words, on paper or on a kitchen's screen, it reads it through one of the three. What it reads
another way (the time an order is promised for, its note, the guests of an event) already said nothing
where it could not be read.

Measured before and after, with each field of an order holding each kind of value that is not its own,
and null, in an order of its own: 812 orders, as a table's check, a delivery, a bar tab and a catering
order, each sent to the kitchen and printed as a bill, a pack sheet and labels, 3,062 prints. 132 of the
orders showed the value on at least one paper or on the kitchen's screen, for ten fields: the table, the
server, the customer's name and number, the channel, the kind of order, the order's number, the guests,
the address and the delivery's note. "Order #True", "Server ['zqv']", "Table 2.71717". Now none does.

One of those is not only an old log's. A screen may clear a customer's name with null, and the door
takes it (`customer_name: str | None`). A ticket and a pack sheet of a to-go order then called the
customer "NONE", and the print log named them "#7 None". The app in this repository clears a name that
way only on a table's check (`lib/screens/order/customer.dart`, read in the code), where no paper says
the name, so no way was found to print it from today's app. A paper now says no name.

A dish's note is still printed whatever it is, as said above: that is a line's and not the order's.

`test_old_logs.py` holds it (`test_no_paper_and_no_kitchens_screen_calls_an_order_by_what_is_no_words`):
the same 812 orders, every paper of each read back from the print log, and both kitchen calls.

### What an order is called by outside the kitchen

The papers were not the only ones to write a field out as the log holds it. Everything else that puts an
order's fields into words for somebody did the same, and reads them through the same three readers now:

- **The text to a customer** (`pos.messaging.text_for`): the number it goes to, the customer's name and
  the order's number. A name that is a yes was "Hi True", an order whose number was cleared was "#None",
  and a number that is a yes was handed to Twilio as "True". A name that is no words is "Hi there", as
  where none was typed; a number that is no whole number is "#?"; and what is no number in words is no
  number to send a text to.
- **What Shipday is sent** (`pos.shipday.send`): the customer's name, address and number, and the note
  for the driver. A check whose address is a list counted as one that has an address. It is one with no
  address now (`no_address`), as one whose number cannot be read is one with no number (`no_phone`), and
  neither is sent until somebody types one.
- **Shipday's board** (`pos.shipday.match.on_pos`, `unsent_of` in `pos.api.shipday`): the name, the
  address and the stage of the POS's own delivery, and the number beside one that is not sent yet.
- **A customer's card and the name a number is called by** (`pos.customers`): the name, the e-mail
  address, where the last delivery went and its note, and the channel of each recent order.
- **The guest list's visit** (`pos.orders.guests`): the name and the table.
- **The list of addresses** (`pos.addresses`): where a delivery went.
- **The list of orders ahead** (`pos.orders.ahead`): the name, the number, the channel, the address, the
  note and the stage.
- **The drivers' runs** (`pos.orders.runs`): the name and the address on a bag, and who took it out. A
  driver whose name cannot be read is nobody named, as on a check where none was.
- **A pack sheet or labels a layout is tried on**, for a check that leaves in no bag
  (`pos.api.print_layouts`): who it is for.
- **The guest's display and the line of points on a bill** (`pos.guest_display`, `pos.api.guest_display`,
  `pos.api.guests`): the name a guest is greeted by, and the one the points are said to.

Measured the same way: each field of an order holding each kind of value that is not its own, and null,
in an order of its own under a customer's number of its own, as a table's check, as a delivery that waits
for its driver and as one that left with him, 609 orders. 145 of them said the value to at least one of
those readers, for eleven fields: the address, the channel, the customer's name, e-mail address and
number, the delivery's note, the driver and the driver's id, the order's number, the stage and the table.
Now none does.

What the hub decides by is as it was: whether an order is a delivery, what stage it is at for the
sending, and the digits the list of numbers keeps (`phone_digits`) still go by what the log holds.

`test_old_logs.py` holds it
(`test_no_text_no_delivery_service_and_no_list_of_guests_calls_an_order_by_what_is_no_words`), with a
test each of the text and of what Shipday is sent; the line of points is in
`tests/orders/test_points_on_bill.py`.

## Changing what a kind carries

A new key that an older reader can pass over: write it in the kind's type, and in the app where a screen
writes it. Until the type names it, the first test that stores it fails. No new version is needed.

A key renamed, a key whose meaning changes, a kind split in two: that is a new version of the operation
([Versions of an order's operations](op-versions.md)). The types describe the version the hub writes now.
A test that stores an older one is not read against them.

A new kind gets a type and its line in `DECLARED`, or `test_every_kind_declares_what_it_carries` fails.

A new key is a detail at the door unless it is written into `RULED` (a rule of the hub judges it, and must
then refuse it in every shape it can come in) or `POINT` (left out, the operation would mean something
else). `test_every_key_of_every_kind_with_something_odd_under_it` tries it either way.

## The app's side

The app puts each operation together in a function named for what it is for, and its tests hold what is
sent to the declarations.

- **No screen spells an operation.** A screen asks for one by what it is for:
  `apps/pos_app/lib/order_ops.dart` for what is said one at a time (a dish rung in, a course fired, a
  payment, a discount, a field of the order), and `line_ops.dart`, `moves.dart`, `split.dart` and
  `kitchen_screen.dart` for a line changed, a check moved, a check parted and a dish made.
  `test/order_ops_test.dart` holds each one `order_ops.dart` makes to the declarations, key for key, and
  `test/screens_build_no_operation_test.dart` reads `lib/screens/` for the name of a kind spelled beside a
  map.
- **What a screen knows of an operation, it says in a type.** The word a void carries (the reason picked,
  who, the approval) is a `VoidWord` (`lib/voids.dart`), and what a chosen discount says of itself (its
  reason, its kind, how much, the dish, a note) is a `DiscountSaid` (`lib/pricing.dart`). What the
  discount sheet and the comp menu hand back is one of five things, each a type of its own (`Adjustment`:
  a discount chosen, a charge chosen, a discount taken off, tax exempt, points), and the order screen says
  what it does with each: a sixth it says nothing of is an error to the analyzer. Each type says in one
  place which keys it puts on the operation (`toOp`). The same test reads `lib/screens/` for a map that opens with a
  reason, and names the one thing a builder is still handed as a map: what the menu was asked for a dish.
  The pretend hub below reads that as it reads everything.
- **A field of an order is named from one list.** `lib/order_fields.dart` names each field a screen sets,
  twenty-three of them, with what it holds in its type (`Fields.stage` holds words, `Fields.outAt` a whole
  number) and whether it can be taken off the order again (`Fields.driver.off`). A form says what it
  changed as a `Changed` of them, and `fieldsOp` and `createOp` take nothing else, so the analyzer refuses
  a field that is not in the list and a value of another kind. Every form says its fields so: what a new
  order opens with, what its details change (the name, the number, how it came, when it is for, how it
  leaves), a delivery handed to its driver or taken back, and a to-go order's stage. What a new order would
  open with is kept that way until something is put on it, and read by field (`opening.of(Fields.channel)`).
  `test/order_fields_test.dart` holds every field of the list to the hub's declaration: its key, its kind,
  and whether it may be cleared. Writing the list found one field the declaration had wrong: a head count
  taken out of its box is sent as nothing, and `event_guests` was declared a whole number and no more. The
  hub always took it. The declaration says so now.
- **`apps/pos_app/test/operations.json`** is the declarations as the hub's tests write them out: for each
  kind the name of its type, and every type it is made of. The hub's tests write it
  (`POS_ROUTES_WRITE=1 pytest tests/contract`) and fail when it is out of date. So a declared kind that
  changes changes a file in the app, and the app's tests run.
- **The app's pretend hub reads every operation it is sent** against that file
  (`apps/pos_app/test/operations.dart`, called from `test/hub.dart`, which nearly every screen test talks
  to, and from the stand-in of the discount tests). No key the kind does not declare, every key it always has, no value of another kind. The test that
  sent it fails when it ends, whatever it is about, and says which key. The pretend hub answers as a hub
  does meanwhile, so the test runs as it would have.
- **A test that sends what no screen writes says so**: `anyOperation()`.
- `apps/pos_app/test/operations_test.dart` holds the reading itself.

What this catches before a tablet does: a key spelled another way on the app's side, a count sent as a
string, a new key a screen starts to write that the hub has never heard of.

The file is the operations as a screen sends them (`SENT`). The keys that are the hub's own to fill in
(`priced`, `approved_by`, `reason_name`) are declared there too, since the log holds them; the app sends
none of them that matter, and the hub drops a price a screen names.

Run over all of the app's tests when this was written, the reading found the app's operations fit, with
two exceptions that were the declaration's fault and not the app's: the delivery fee and the tax exemption
above, which had been declared only as the log holds them.

Sixteen of the seventeen kinds are sent by the app's tests and read this way. The seventeenth,
`void_order`, no screen of the app writes: the app only reads it. A few tests of the outbox itself talk to
a stand-in of their own and write their operations by hand (`capture_only_test.dart`,
`failback_test.dart`): those are not read.

## What this does not do yet

- **A thing in a log from before the door is not read inside** ("A log from before the door"). One that
  is empty, or holds a value of another kind under one of its own keys, is passed on as it came, and the
  order's answer is then not what it declares: 76 of the 4,042 odd operations put straight into a log. The
  app in this repository writes none of them (its tests hold it to the declarations), so a log has one
  only if another build wrote it.
- **The hub decides by what the log holds.** Every call that answers a screen from an order is declared
  and fitted, as above, and a paper calls an order only by what can be read ("What a paper calls an order
  by"), as do a text, the delivery service and the guest list ("What an order is called by outside the
  kitchen"). Whether an order leaves in a bag, is a delivery or is a tab is still read off the log as it
  stands (`is_to_go`, `is_delivery`, `is_tab` in `pos.sync.oplog`): a check whose kind of order is `true`
  leaves in a bag as far as the hub goes, and its ticket says no kind.
- **Nothing odd is put inside a thing.** The tests put each odd value under a key a kind declares, not
  inside a thing under that key, so a reader that goes into one (a dish's `priced`, what Shipday said) is
  not held by them.
- **What the hub writes itself comes through no door**: an order from the website, a tip from the guest's
  display, a driver's word from the delivery service. Those are built by the hub from what it has already
  read, and the tests hold what they store.
- **The door reads the version the hub writes now.** An operation of an older version would be passed on
  to its upgrade unread ([Versions of an order's operations](op-versions.md)); there is one version so far.
