# Checks nobody closed

An order from the website comes onto the POS by itself, and it stays open until somebody taps **Picked up**.
A restaurant that hands the food over and taps nothing has hundreds of open orders after two weeks, and every
list on every screen was full of them.

So the lists keep to **the last three days**. What is older and still open is counted, not listed: the list of
checks ends with "1,881 older checks are still open". A tap on that line brings up **Older checks**, where they
stand by day, and where a manager closes them in one go. Since 28 December 2026 (the shift test of 2026-12-25).
Nothing to turn on, and nothing closes by itself.

What it was like, on a practice hub with 2,013 made-up website orders of 33 days that nobody had closed, and
an ordinary evening on top:

| | before | now |
| --- | --- | --- |
| the chip over the list of checks | Cooking 2001 | Cooking 120 |
| Orders ahead begins | a month back | with the last three days |
| the pickup board shows | first names of a month | today's orders |

## Which checks are older

An open check is left out of the lists when **nobody has done anything to it since the last three days
began**, and it is promised for none of them either. The three days are the day that is running and the two
before it, each from four in the morning.

- A check somebody rang a dish on yesterday is in the list, however long ago it was opened.
- Catering for Saturday is in the list however early it was rung in, and until Monday night.
- A manager's weekend off is inside the three days: what was left open on Friday night is in the list on
  Sunday.

The check itself is as open as it was. Nothing is written on it, and a tap on it opens it.

## Where they are counted

| Where | What it says |
| --- | --- |
| The list of checks | ends with the line "1,881 older checks are still open". With nothing else open: "No checks are open from the last three days", and the line under it |
| The menu of a manager | **Older checks**, with how many, while there are any |
| **Orders ahead** | the same line under its last day |
| **Today** and **The day** | the open checks of these days by name, and the line under them (`today.md`, `day-report.md`) |
| The browser dashboard | under Needs somebody, how many (`web-dashboard.md`) |

The chips over the list (Cooking, Ready, Unpaid) count the checks of the list, so they no longer count these.
The kitchen's screens have none of them, and the **pickup board** keeps to the day that is running
(`pickup-board.md`): an order of yesterday was eaten, or never fetched.

**The search finds them all the same.** Looking for a check (`finding-checks.md`) goes through every open
check, however old.

**A table** whose check was left open is still taken on the floor map, and a tap on it opens that check: the
map says which tables have a check, whatever its age.

## Closing them

**Older checks** lists them by the day each counts on, the newest first: how many, how many of them owe money
and how much. A tap on a day brings its checks out; a tap on a check opens it. Anyone signed in can look.

- **Close all 1,881**, at the foot, closes every one of them. **Close 62**, on a day's line, closes that day's.
- Either asks for **a manager's PIN**, once. The box says what is being closed: "Closing 62 checks of Thu,
  Dec 24, of which 28 owe $1,723.10, needs a manager."
- The button counts while they close. 2,497 took under four seconds on the practice hub, and 5.3 in the middle
  of a dinner: the hub closes a hundred at a time and lets everybody else's taps through in between.
- Stopped half way (the hub is gone, somebody leaves the screen), what was closed is closed, and the rest is
  there for the next time.

**What closing one does.**

- **No sale is taken away and no payment is added.** The check counts on its own day as it did before. A check
  that was paid closes as paid.
- **A check nobody paid closes with what it owes written down**: how much, "Left open", and the manager who
  gave the PIN. It stands in the report of its day under "closed, but not paid in full", as every check closed
  with money owed does (`voids.md`, "Closing a check with money owed"). Its history says it too.
- Nothing prints, and nobody gets a text.
- **It is no news of the day it is done on.** The report of that day, **Today** and the list of what was closed in
  the last hours read as if nothing had happened.
- It says nothing of how long a table sat, so the average on **Sales by day** leaves these out, and nothing of
  what became of a delivery: **Runs** goes on saying of that evening what it said before (`delivery.md`, "Runs").
- Where the location gives points, a guest gets them for such an order now, on the order's own day: a check earns
  once it is closed (`points.md`).
- One closed by mistake is opened again like any closed check.

A check somebody touches while the screen is open is no longer an older one, and stays open.

**Orders of the old DOS POS** (`old-pos-orders.md`) are closed here too. They are otherwise changed on the old
POS alone, but that one begins a new file every day and never speaks of an old check again.

## Good to know

- **A device that is not rebuilt** gets every open check, as before, and its lists stay long until a manager
  closes the older ones on a rebuilt one. A rebuilt device with a hub that is not updated shows the long list
  too, and **Older checks** says to update the hub.
- **A device that was away.** A dish it rang in on an old check while no hub answered makes that a check of
  these days again when it arrives. Where a manager has closed the check since, the dish opens it again that
  same day, and after that it stays closed (`voids.md`, "A check of an earlier day stays closed").

## Not built

- **Closing by itself.** A paid order whose time is long past could close with nobody asked, at the end of the
  day. Until then somebody taps **Picked up**, or **Older checks** gathers them.
- Another number of days than three.
- Marking many of them as paid in one go: a payment is written down one check at a time, by whoever took it.
- Closing a whole day so that nothing on it can change any more.

## What it weighs

A screen reads its list again whenever a check changes. Measured on the practice hub (a shared machine,
2026-12-28) with 2,013 orders left open, and the reports with 2,497:

| What a screen reads | before | now |
| --- | --- | --- |
| the open checks | 4,057 kB, 150 to 230 ms | 264 kB, 11 to 16 ms |
| Orders ahead | 38 to 63 ms | 11 to 15 ms |
| the floor map | 165 to 225 ms | 13 to 16 ms |
| the pass of the kitchen's screens | 25 to 60 ms | 9 to 24 ms |
| The day | 654 kB, 300 ms | 43 kB, 29 to 38 ms |
| Today, every half minute | 658 kB, 255 to 509 ms | 48 kB, 47 to 57 ms |

The first floor map after a hub starts reads the history of every open check once, to see which have a table:
about a second with 2,673 of them on that machine, and nothing to speak of once they are closed.

Closing 2,497 of them while eight screens played a dinner: 25 calls of about 0.2 seconds, 5.3 seconds in all.
Meanwhile a dish took 23 ms to ring in (7 before) and a send to the kitchen 304 ms (12 before), 837 at the
longest; nothing was refused and nothing failed.

Afterwards the reports of that same day take what they take on any other: The day 28 to 38 ms, Today 53 to 56,
Runs 11 to 13. They ask for the checks that changed since the day began, and closing one changes it: until they
passed over these, each of them read all 2,497 at every look (393 to 525, 555 to 566 and 751 to 935 ms).

## For developers

- Which ones: `backend/src/pos/orders/left_open.py` (`DAYS`, `is_left_open`, `parted`). It is read off the
  index's row of an order (`OrderEntry`: `last_ms`, `promised_ms`), so a list never reads the ones it leaves
  out. Nothing is stored for it.
- Wire (`backend/src/pos/api/left_open.py`):
  - `recent=true` on `GET /orders` (`status=open`, or `hours`), `GET /orders/ahead`, `GET /reports/day` and
    `GET /reports/today` leaves them out and adds how many they are, `left_open` (of any kind, the same number
    everywhere; in `day` for Today). Without it the answer is what it was, byte for byte. It does nothing to the
    list or the report of one day that is over.
  - `GET /orders/left-open`: `{since, count, unpaid, due, days: [{day, count, unpaid, due, orders}]}`, an order
    as the day's report names one.
  - `POST /orders/left-open/close` `{approval, day?}`: `{closed, left}`. `approval` is what
    `POST /approvals` gives for `{purpose: "void", order_id: "left-open"}`; 403 `needs_approval` for any
    other. At most `AT_ONCE` (100) a call, under the lock of every close (`closing`); the screen asks until
    `left` is 0.
- The hub's own step closes each one (`close_op`). Its id is `<order>:left-open-<version>-<ms>`: how far the
  check's history went, so the same check closed twice at the same point is one step, and when anybody last did
  something to it, which the index's row no longer says once it is closed. So `closed_late` and `quiet_since`
  know such a check by its row alone.
- **What asks for the checks that changed since a moment asks `lately`** (`pos.orders.left_open`), not the store's
  `index(active_since=...)`: it leaves out those that were closed since and touched before. The reports, Runs,
  the kitchen's screens, Shipday's matching, the look for a dish that moved and the layout editor's tickets do.
- What asks when a check was closed, to say when a party got up or a bag was at the door, asks `seen_closed`
  (`pos.orders.closed`): none for one of these.
- Its `close` carries `owed`, `reason` `left_open`, `reason_name` and `approved_by`, as one from a screen with
  money owed (`pos.orders.unpaid`). `left_open` is no reason of the location's list.
- App: `lib/left_open.dart`, `lib/screens/left_open_screen.dart` (`LeftOpenScreen`, and `fromReport` for a
  screen with a report's session), `lib/screens/left_open_line.dart` (the line). `listOrders` asks `recent`
  by itself; `everything: true` is the search. **A new screen that lists open checks asks the same way and ends
  with the line.**
- Tests: `backend/tests/orders/test_left_open.py`, `apps/pos_app/test/left_open_test.dart`.
