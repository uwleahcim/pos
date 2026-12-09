# The module map

Which part of the hub may know of which. The rules are written as import-linter contracts in
`backend/pyproject.toml` (`[tool.importlinter]`), and `backend/tests/test_module_map.py` runs them with the
rest of the tests, so an import that breaks one fails there and names the chain of modules it goes through.

| Part | May not import | Counted |
|---|---|---|
| `pos.sync`, `pos.money`, `pos.words` (the order log, its amounts, and words put on one line) | anything built on them: `api`, `orders`, `menu`, `printing`, `online`, `identity`, `phones`, `push`, `shipday`, `floor`, `tax`, `settings` | through other modules too |
| `pos.menu`, `pos.tax` | `api`, `orders`, `printing`, `online`, `identity`, `phones`, `push`, `shipday`, `floor`, `settings` | through other modules too |
| `pos.orders` | `api`, `printing`, `online`, `phones`, `push`, `settings` | its own imports |
| `pos.printing` | `api`, `online`, `identity`, `phones`, `push`, `shipday`, `settings` | its own imports |
| `pos.maps` (a map service, and the hub's lookups) | `roads`, `addresses`, `orders`, `customers`: what is built on it | through other modules too |
| `pos.addresses`, `pos.roads` | the reports: `orders.sales`, `orders.day`, `orders.check`, `orders.delivery_fee` | through other modules too |
| every part with a setting: `floor`, `guest_display`, `identity`, `maps`, `orders`, `phones`, `printing`, `restaurant`, `shipday`, `text_links`, `timeclock`, `waste`, and `cleaning` and `devices`, which they share | `pos.settings` (the list of settings, and the stores) | through other modules too |
| every part but `pos.serve` | `pos.api` (the routes): only the server starts the API | through other modules too |

Every rule was true of the code on the day it was written (2026-12-06); none needed an exception.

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

One more rule is no contract, because it is about names and not about parts: **a name two modules use is
not private.** Thirty-three names with a leading underscore were imported by another module (the audit of
2026-12-08), which made the underscore say nothing. Each has a name without it now (`pos.waitlist.typed_line`,
`pos.orders.day.Tally`, `pos.printing.service.ticket_lines`), and
`test_a_name_two_modules_use_is_not_private` holds it for the modules under `pos`; a test may still reach
into the module it tests.

"Its own imports" for orders and printing: orders check a manager's token (`pos.identity.tokens`), which
reads the hub's keys (`pos.keys`), and `pos.keys` knows every outside service. Counted through that chain,
orders and printing would "know" Twilio and push. Taking `pos.keys` apart, so that a part asks only for the
key it uses, would let these two rules count the whole chain as well.

Not held yet, and worth a decision each:

- **Online orders reach orders only through the log.** `pos.online.place` imports four names from
  `pos.orders` (pricing rules and three constants) to price an order as it arrives.
- **Orders know of delivery.** `pos.orders.history` imports two field names from `pos.shipday`.
- **Two rings of modules are left.** `pos.customers`, `pos.guest_details` and `pos.customers_before` import
  each other, closed by an import inside a function (`guest_details.py`, `looks_like_a_card`); and
  `pos.printing.escpos`, `star` and `script` do, closed by four in `escpos.py`. No contract names them.
- **The parts at the root have no rules of their own.** Thirty modules stand beside the packages
  (`texts`, `twilio`, `timeclock`, `customers` and the rest); beyond the two rules above and the one that
  keeps everything out of the routes, nothing says which of them may know of which.

When a test fails: move what both parts need to a part both may know of, or hand it in where the hub is put
together (`pos/api/app.py`). A contract changes only when the map is meant to change, in the same pull
request as this page.
