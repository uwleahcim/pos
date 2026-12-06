# The module map

Which part of the hub may know of which. The rules are written as import-linter contracts in
`backend/pyproject.toml` (`[tool.importlinter]`), and `backend/tests/test_module_map.py` runs them with the
rest of the tests, so an import that breaks one fails there and names the chain of modules it goes through.

| Part | May not import | Counted |
|---|---|---|
| `pos.sync`, `pos.money` (the order log and its amounts) | anything built on them: `api`, `orders`, `menu`, `printing`, `online`, `identity`, `phones`, `push`, `shipday`, `floor`, `tax`, `settings` | through other modules too |
| `pos.menu`, `pos.tax` | `api`, `orders`, `printing`, `online`, `identity`, `phones`, `push`, `shipday`, `floor`, `settings` | through other modules too |
| `pos.orders` | `api`, `printing`, `online`, `phones`, `push`, `settings` | its own imports |
| `pos.printing` | `api`, `online`, `identity`, `phones`, `push`, `shipday`, `settings` | its own imports |
| every part but `pos.serve` | `pos.api` (the routes): only the server starts the API | through other modules too |

Every rule was true of the code on the day it was written (2026-12-06); none needed an exception.

"Its own imports" for orders and printing: orders check a manager's token (`pos.identity.tokens`), which
reads the hub's keys (`pos.keys`), and `pos.keys` knows every outside service. Counted through that chain,
orders and printing would "know" Twilio and push. Taking `pos.keys` apart, so that a part asks only for the
key it uses, would let these two rules count the whole chain as well.

Not held yet, and worth a decision each:

- **Online orders reach orders only through the log.** `pos.online.place` imports four names from
  `pos.orders` (pricing rules and three constants) to price an order as it arrives.
- **Settings sit above what they describe.** `pos.settings` imports its defaults from `floor`, `identity`,
  `orders` and `printing`, so none of those may import `pos.settings`; they are handed a `SettingStore`.
- **Orders know of delivery.** `pos.orders.history` imports two field names from `pos.shipday`.

When a test fails: move what both parts need to a part both may know of, or hand it in where the hub is put
together (`pos/api/app.py`). A contract changes only when the map is meant to change, in the same pull
request as this page.
