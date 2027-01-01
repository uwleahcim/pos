# The module map

Which part of the hub may know of which. The rules are written as import-linter contracts in
`backend/pyproject.toml` (`[tool.importlinter]`), and `backend/tests/test_module_map.py` runs them with the
rest of the tests, so an import that breaks one fails there and names the chain of modules it goes through.

| Part | May not import | Counted |
|---|---|---|
| `pos.sync`, `pos.money`, `pos.words` (the order log, its amounts, and words put on one line) | anything built on them: `api`, `orders`, `menu`, `printing`, `online`, `identity`, `phones`, `push`, `shipday`, `floor`, `tax`, `settings` | through other modules too |
| `pos.menu`, `pos.tax` | `api`, `orders`, `printing`, `online`, `identity`, `phones`, `push`, `shipday`, `floor`, `settings` | through other modules too |
| `pos.orders` | `api`, `printing`, `online`, `phones`, `push`, `shipday`, `settings` | its own imports |
| `pos.online` | `orders`: an online order reaches orders only through the log. And every other part but the order log, the menu (`menu`, `tax`), a map service (`maps`) and the two books a table is booked in (`reservations`, `waitlist`) | through other modules too |
| `pos.printing` | `api`, `online`, `identity`, `phones`, `push`, `shipday`, `settings` | its own imports |
| `pos.floor` | every part but the order log and the time clock (`timeclock`) | through other modules too |
| `pos.identity` | every part but the order log and the hub's keys (`keys`) | its own imports |
| `pos.phones` | every part but the order log | through other modules too |
| `pos.push` | every part but the order log and the phones | through other modules too |
| `pos.shipday` | every part but the order log and a map service (`maps`) | through other modules too |
| `pos.maps` (a map service, and the hub's lookups) | `roads`, `addresses`, `orders`, `customers`: what is built on it | through other modules too |
| `pos.addresses`, `pos.roads` | the reports: `orders.sales`, `orders.day`, `orders.check`, `orders.delivery_fee` | through other modules too |
| `pos.printing.reading` (an order read into what its tickets say) | what prints it: `printing.service`, `printing.jobs`, `printing.log`, `printing.held`, `printing.printers` | through other modules too |
| `pos.printing.escpos` (the builder a paper is written with) | what is built on it: `printing.star` (a Star's language) and `printing.script` (a paper written down step by step), which do not import each other either; and `printing.sizes` and `printing.barcodes`, which it draws with, import none of the three | through other modules too |
| every part with a setting: `floor`, `guest_display`, `identity`, `maps`, `money`, `orders`, `phones`, `printing`, `restaurant`, `shipday`, `text_links`, `timeclock`, `waste`, and `cleaning` and `devices`, which they share | `pos.settings` (the list of settings, and the stores) | through other modules too |
| every part but `pos.serve` | `pos.api` (the routes): only the server starts the API | through other modules too |

Every rule was true of the code on the day it was written (2026-12-06); none needed an exception. Where a
row says "every part but", what everything stands on (the first group of the modules at the root, below)
is not counted: every part may know of it.

The two rules for the map services came on 2026-12-09, and those two were not true before. Seven modules
imported each other in a ring: `addresses` took `OrderMemo` from `orders.sales`, the sales reckon a check
(`orders.check`), a check reads the delivery fee (`orders.delivery_fee`), the fee asks `maps`, `maps`
fetched `roads` from inside a function, and `roads` is built on `addresses`. Two changes ended it.
`OrderMemo` stands by itself (`pos.orders.memo`): what only remembers orders need not know the sales
report. And `maps.lookups_from_env` is handed Mapbox and Azure Maps (`others=`) by whoever puts the hub
together (`pos/api/app.py`, `pos.api.keys.use_keys`), where it used to fetch them from `pos.roads` itself.

**Settings sit above what they describe.** This was on the list below as "not held yet, and worth a
decision", and the decision came with the audit of 2026-12-08 (item 9). `pos.settings` held 29 checks
(`clean_*`) for settings of parts that have nothing to do with each other, 1,586 lines of them, and took
what it needed from `floor`, `identity`, `orders` and `printing` to do it. Each check is with its part now,
beside what that setting is to start with: `clean_bag` and `DEFAULT_BAG` in `pos.orders.bag`,
`clean_printers` in `pos.printing.printers`, `clean_time_clock` in `pos.timeclock`. `pos.settings` is what
is left: the list of every setting with what it starts as (`DEFAULTS`, made of the parts' own), and the two
stores. So it imports every part that has a setting, and the rule in the table says the other half: none
of them imports it. A part is handed a `SettingStore` where the hub is put together.

The other way round was weighed and not taken: stores that know no part, with each part telling them of its
setting as it is imported. What a store answered would then depend on which modules happened to have been
imported first: a test that made a store and read `printers` without importing the printing would be told
`{}`, and nothing would say why. One exception stands in the contract: `pos.identity.screenctl`, a command
for the hub's terminal, makes its own stores, as the server does.

**The reading of an order knows of no printer.** `pos/printing/service.py` held the reading of an order
into a ticket's words and the service that routes, queues and logs it, in 1,976 lines (the audit of
2026-12-08, item 11). The reading is `pos.printing.reading` now, and the rule in the table keeps it from
growing back into the service: the stations' screens and the kitchen's times are made from it without
importing a printer or a queue. `pos.orders.points` was taken apart in the same change, into a package
whose parts import one way round (tests/orders/test_points_parts.py holds that, as
tests/printing/test_layouts_parts.py does for the layouts).

**A builder knows of nothing built on it.** This was the last ring of modules in the hub, and stood on the
list below. `pos.printing.star` and `pos.printing.script` are each a builder of their own, built on
`pos.printing.escpos`, and `escpos.py` imported both back from inside two functions: a builder draws what
is inside a row or a box by playing its steps (`script.play_steps`) on a builder that draws every line with
the font and keeps the strips (`star.StarBuilder`). Neither needed to be where it was. Playing steps makes
a builder's own calls and nothing else, and the drawing was the half of `StarBuilder` that has nothing to
do with a Star. Both are in `escpos.py` now (`play_steps`, `DrawnBuilder`), and `star.py` is what a Star
does with the strips: its bytes, its cut and its drawer. `script.py` hands `play_steps` on under its old
name. No paper prints differently: the 45 sample papers of the shared examples and six made by hand, each
printed eighteen ways (in both languages and as a script, on both rolls, as made, read back and
reprinted), came out byte for byte the same before and after.

**Orders know of no delivery service.** This stood on the list below, and was settled on 2026-12-09. A
check's history (`pos.orders.history`) tells three steps that are Shipday's: what Shipday last said of the
delivery, that it was told the bag is ready, and that the check was sent to it. Each is an order field only
the hub writes, and the history took the three names from `pos.shipday.follow`. But they are fields of an
order like any other, and the order log listed them already, as three words of its own (`ORDER_FIELDS`).
The log names them now (`pos.sync.oplog.SHIPDAY`, `SHIPDAY_READY`, `SHIPDAY_SENT`), the history and Shipday's
package both take them from there, and `shipday` is among what orders may not import. Shipday's package is
built on the order log and reads an order's state; nothing of an order is built on it. No check reads
differently: the names are the same three words.

**Online orders reach orders only through the log.** This stood on the list below as well, and was settled
on 2026-12-09. An order from the restaurant's website is written onto the log as a screen writes one
(`pos.online.place`): it is handed the menu, the reckoning of a check and the location's pricing rules where
the hub is put together (`pos/api/online.py`), and what it makes is operations. It imported five names of
`pos.orders` all the same: four words it writes (the field of the cent rule, the tax class of a row that is
never taxed, the note of the money the website took, and what a fee charged on the website goes by), and the
class of the pricing rules it is handed. The four words are named with the log now (`pos.sync.oplog`:
`CENT_RULE`, `UNTAXED`, `PAID_ONLINE`, `FEE_ONLINE`), where whoever writes them and the orders that read
them back both find them. And the placer says what it asks of the rules it is handed, where it used to
import their class (`pos.online.place.Rules`: the charges, each with its code and whether it goes on a check
by itself). Orders knew of no online order already, so neither imports the other, and the log is between
them. The rule is counted through other modules too: nothing an online order imports reaches `pos.orders`.
No online order is written differently: the words are the same four.

**A rule for each package.** Six packages were named in other parts' rules and had none of their own:
`floor`, `identity`, `online`, `phones`, `push` and `shipday`. This was the last thing on the list below, and
each has its rule since 2026-12-09. All six say it the same way: the package names the few parts it is built
on, and may import no other, beside what everything stands on.

- **The floor** is built on the order log and the time clock: what is on the floor is read off the orders,
  and whose turn the next table is off who clocked in (`floor.turn`).
- **The people** (`identity`) are built on the order log's store and the hub's keys: a token and a screen's
  word are signed with them, and the faces are sealed with them.
- **Online orders** are built on the menu, a map service, and the two books a table booked on the website is
  made to fit (`reservations`, `waitlist`: their limits).
- **The phones** are built on the order log alone.
- **Push** is built on the phones: the relay turns what the PBX says into pushes (`push.relay`).
- **Shipday's work** is built on the order log and a map service.

Two imports stood in the way, and both are gone:

- **The phones know of no push.** `phones.deskphones` named the relay's class, for the type of what its
  watcher is handed, and `push.relay` is built on `phones.deskphones`: each package named the other. The
  watcher says what it asks of whoever else is told what the PBX says (`pos.phones.deskphones.Relay`), and
  the relay is handed in where the hub is put together, as it was.
- **A small file is written whole by `pos.files`.** The photos of the staff (`identity.photos`) took
  `write_whole` from `pos.online.tunnel`, where it was first needed: the people knew of the way in from the
  internet for the sake of one function about files. It is a module of its own now, with what everything
  stands on, and the tunnel, the way in and the photos all take it from there.

Two more were let through by name in Shipday's rule when it was written, and went the same day, each by one
of the two ways this page gives for an import that breaks a rule:

- **How a phone number is written for a service is with the order log.** `shipday.send` took `e164` from
  Twilio's module, which wants a number the same way. It is `pos.sync.oplog.e164` now, beside the log's other
  reading of a number (`phone_digits`), and Twilio's module takes it from there and hands it on as before.
- **Whether an order's ticket still waits is handed in.** `shipday.ready.marks` asked the printing how long
  an order made for a time waits (`printing.reading.lead_delay`), so as not to mark a check Ready whose
  kitchen has seen nothing of it. When a ticket prints is the printing's to say, so the route that asks
  `marks` hands it in (`ticket_waits`, `pos/api/shipday.py`).

So Shipday's rule has no exception, and is counted through other modules too like the rest: nothing its work
imports reaches a printer or a text.

`test_module_map.py` holds the six to more than their contracts: each names every part of the hub but the
ones it is built on, so a new part is placed for each of them, and every package has a rule of what it may
not know, so a new package gets one. The routes (`pos.api`) are the one package with none: they are where
the hub is put together.

One more rule is no contract, because it is about names and not about parts: **a name two modules use is
not private.** Thirty-three names with a leading underscore were imported by another module (the audit of
2026-12-08), which made the underscore say nothing. Each has a name without it now (`pos.waitlist.typed_line`,
`pos.orders.day.Tally`, `pos.printing.reading.ticket_lines`), and
`test_a_name_two_modules_use_is_not_private` holds it for the modules under `pos`; a test may still reach
into the module it tests.

"Its own imports" for orders and printing: orders check a manager's token (`pos.identity.tokens`), which
reads the hub's keys (`pos.keys`), and `pos.keys` knows every outside service. Counted through that chain,
orders and printing would "know" Twilio and push. So would the people, who read the keys themselves, and
their rule is counted the same way. Taking `pos.keys` apart, so that a part asks only for the key it uses,
would let these three rules count the whole chain as well.

## The modules at the root

Thirty-eight modules stand at the root of `pos`, beside the packages. Until the audit of 2026-12-08 (item 10)
nothing said which of them may know of which, beyond the rules for the map services above. Each is of a
group now, and each group has its rules. A group is a list of modules in a contract, not a folder: the
modules stand where they stood.

| Group | Its modules | Among themselves | May not import |
|---|---|---|---|
| What everything stands on | `cleaning`, `copies`, `db`, `devices`, `files`, `internet`, `localtime`, `migrations`, `money`, `restaurant`, `words` | | every other part |
| Places | `maps`, `addresses`, `roads` | `roads` over `addresses` over `maps` | the guests, texting, the books, the guest display; `floor`, `identity`, `keys`, `menu`, `online`, `phones`, `printing`, `push`, `settings`, `shipday`, `tls` |
| Guests | `guest_details`, `guest_tags`, `customers`, `check_guests`, `customers_before`, `phone_list`, `point_changes` | `customers_before`, `phone_list` and `point_changes` over `customers` and `check_guests` over `guest_details` and `guest_tags` | `orders`, `addresses`, `roads`, texting, the books, the guest display; `floor`, `identity`, `keys`, `menu`, `online`, `phones`, `printing`, `push`, `settings`, `shipday`, `tax`, `tls` |
| Texting | `text_docs`, `text_links`, `text_media`, `text_out`, `texts`, `texts_pg`, `messaging`, `twilio` | `twilio` over `texts_pg` (the texts kept in PostgreSQL, and which store a hub takes) over `texts` and `messaging` over `text_out` over `text_links` and `text_media` over `text_docs` | `orders`, the guests, places, the books, the guest display; `floor`, `identity`, `keys`, `menu`, `online`, `phones`, `printing`, `push`, `settings`, `shipday`, `tax`, `tls` |
| The books of the house | `notes`, `reservations`, `timeclock`, `waitlist`, `waste` | none knows another, but for `reservations`, which takes down a party as `waitlist` does | `orders`, the guests, places, texting, the guest display; `floor`, `identity`, `keys`, `menu`, `online`, `phones`, `printing`, `push`, `settings`, `shipday`, `tax`, `tls` |
| The guest display | `guest_display` | | the guests, places, texting, the books; `floor`, `identity`, `keys`, `online`, `phones`, `push`, `settings`, `shipday`, `tls` |

Every one of these is counted through other modules too. Where a group's modules are in levels, a module
may know of the levels under its own, and of no module on its own level or above it.

So a place may know of orders (the list of addresses remembers them, `pos.orders.memo`) and of nothing that
is said to a guest. A guest module may know of a map service and of no order: what it tells of a guest it
reads from the order log (`pos.sync`), and orders are built on the guests, not the guests on orders. Texting
and the books know of neither orders nor a map service: a text is worded from the order log alone
(`pos.messaging`), and the time clock, the waste log, the notes, the waitlist and the reservations each read
their own tables.

Four modules are of no group, because they put the hub together: `keys` knows every service a key is for,
`settings` every part that has a setting (and has its own rule, above), `tls` reads the keys and `serve`
starts the routes.

Two things moved to make these rules true of the code:

- **The guests' ring is cut.** `customers` read `guest_details`, which fetched `looks_like_a_card` from
  `customers_before` inside a function, which reads `customers`. The question is asked in `guest_details`
  now, the lowest of the three, and the list from before asks it there.
- **Texting does not know of online orders.** `text_links` took three names from `pos.online.wayin`: what a
  name on the internet looks like, whether an address is on the internet, and what a call to one carries.
  They are in `pos.internet`, which both may know of. The same holds for a link to a file a text cannot
  carry (2026-12-13): the token is made in `pos.online.file_links`, which the push door shares, and
  `pos.texts.Texts.compose` is handed the function that makes one (`link`) by the route. It imports
  nothing of `pos.online`.

**No guest module knows of an order.** This stood on the list below ("guests and orders know of each other")
and was settled on 2026-12-09: orders are built on the guests. The guest list with what each guest spent and
earned (`pos.orders.guests`), the rewards and the spending of points all read the guests' modules. Two
imports went the other way, and each is turned round:

- **A customer's saved trip is with the delivery fee.** `pos.customers.saved_trip` read how far a customer's
  address is off the fee of their last delivery there (`pos.orders.delivery_fee.fee_of`). It is
  `pos.orders.delivery_fee.saved_trip` now, beside the fee it reads, and takes from `pos.customers` what a
  customer's card goes by: how short a number is no customer, and how many of the newest orders are opened.
- **The limits of a change by hand are the list's own.** `pos.point_changes` took the most points one change
  may give or take, and how long its reason may be, from `pos.orders.points`. It is what refuses a change
  past them, so it holds them now, and the points take them from there (`pos.orders.points.HAND_MOST` can
  still be had).

Neither changes an answer: the function and the two limits are the same, in another place.

`test_module_map.py` holds the grouping: every module at the root is named in one group's contract or is one
of the four, a module of a group is placed within it, and the contract for what everything stands on names
every other part. A new module at the root fails there until it is put in a group.

The groups were not made folders (`pos/places/maps.py`). A module's path is its name: in 191 imports in 77
files, in some 80 places of these documents, and in commands the hub's instructions give
(`python -m pos.customers_before`). Moving fifteen files would change all of those and hold no rule that is
not held now.

Nothing is on the list of rules not held yet. The four that stood here were settled on 2026-12-09, each
with its paragraph above: orders and delivery, online orders and orders, guests and orders, and a rule for
each package.

Two imports are let through by name, and each is said where its rule is: `identity.screenctl` makes its own
stores of settings, and `reservations` takes down a party as `waitlist` does.

When a test fails: move what both parts need to a part both may know of, or hand it in where the hub is put
together (`pos/api/app.py`). A contract changes only when the map is meant to change, in the same pull
request as this page.
