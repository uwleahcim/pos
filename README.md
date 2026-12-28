# Restaurant POS

A point-of-sale system for a group of full-service restaurants: one Flutter app on every screen (Mac, iPad,
iPhone and Android tablets and phones), one Python backend that runs on two hubs per location, and an
append-only order log that merges after any disconnect. The design also runs the backend in two cloud
regions (ADR 2); this repository installs hubs (`infra/hub`).

## Start here

- [Architecture](docs/architecture.html), draft 8 (also published at https://claude.ai/artifact/NyhuxEexcTSdNhYkJ6n4ay),
  and the [decisions](docs/adr/) behind it
- [What of the architecture runs today](docs/as-built.md): the design section by section, with what is built,
  what is built another way and what is design only
- [Menu engine specification](docs/menu-engine-design.md): the binding spec for the engine
- [What the POS does, feature by feature](docs/features.md): a paragraph on each, with where it is written up
- [Setting up a Mac for development](docs/developer-mac.md), then [the backend](backend/README.md) and
  [the app](apps/pos_app/README.md)
- [Keeping a hub](docs/hub-operations.md) and the [offline runbook](docs/offline-runbook.md), the cards to print
  for every station

## Every document, by area

- **The menu:** [Menus](docs/menus.md), [Choices that are dishes](docs/modifiers.md),
  [What Extra, On the side and Light cost](docs/word-prices.md), [Sold out, and a number left](docs/eighty-six.md),
  [Off-menu dishes and market prices](docs/off-menu-dish.md), [What goes with a dish](docs/goes-with.md),
  [A dish that goes to its own course](docs/own-course.md),
  [Dish names in Chinese](docs/dish-names.md), [Allergies told at the table](docs/allergies.md),
  [What a dish costs to make](docs/cost-per-dish.md), [A food cost to aim for](docs/food-cost-aim.md),
  [All the prices on one page](docs/prices-page.md), [The prices that changed](docs/price-changes.md),
  [New prices that start on a day](docs/prices-ahead.md),
  [How the menu editor looks](docs/menu-editor-look.md)
- **Orders and checks:** [Orders that open with nothing asked](docs/order-details.md),
  [Holding a dish back](docs/hold.md), [The same round again](docs/round-again.md),
  [When a dish was sent](docs/time-sent.md),
  [One-tap notes to the kitchen](docs/kitchen-notes.md), [Splitting a check](docs/split.md),
  [Moving tables, merging checks, moving dishes](docs/moves.md),
  [Discounts, comps and service charges](docs/discounts.md), [Voids of sent dishes](docs/voids.md),
  [Tax-exempt checks](docs/tax-exempt.md), [Rounding to the cent](docs/rounding.md),
  [The guest's bill](docs/bill.md),
  [Finding a check](docs/finding-checks.md), [Checks nobody closed](docs/left-open.md),
  [A check's history](docs/check-history.md), [Bar tabs](docs/bar-tabs.md),
  [What a screen works out by itself](docs/offline-totals.md)
- **The floor and the door:** [The floor map at a glance](docs/floor-map.md),
  [The floor editor](docs/floor-editor.md), [Whose table it is](docs/table-servers.md),
  [The waitlist](docs/waitlist.md), [Reservations](docs/reservations.md)
- **To go, delivery and online:** [Counter mode and takeout](docs/counter-mode.md),
  [The to-go question](docs/to-go-question.md), [Bags](docs/bags.md), [Labels for the bags](docs/bag-labels.md),
  [The pickup board](docs/pickup-board.md), [Delivery orders](docs/delivery.md), [Shipday](docs/shipday.md),
  [Catering orders and the orders ahead](docs/catering.md), [Online orders](docs/online-orders.md),
  [Orders from the old DOS POS](docs/old-pos-orders.md),
  [The guest display](docs/guest-display.md)
- **The kitchen and paper:** [Printers and stations](docs/printing.md), [How big a line prints](docs/print-sizes.md),
  [A dish's two names for its kitchen ticket](docs/kitchen-names.md),
  [How the print layout editor looks](docs/print-layouts-look.md),
  [The restaurant's own details](docs/restaurant-details.md), [Kitchen screens](docs/kitchen-screens.md),
  [Kitchen times](docs/kitchen-times.md), [Screens that skip a station](docs/ticket-skips.md)
- **Guests:** [Customers remembered by their phone number](docs/customers.md),
  [The customers from before this POS](docs/customer-list.md), [The guest list](docs/guest-list.md),
  [Points](docs/points.md), [Texts to customers](docs/texts.md), [Texts with customers](docs/text-inbox.md)
- **Phones:** [Desk phones linked to screens](docs/desk-phones.md),
  [Recorded calls on a phone order](docs/call-recordings.md), [Push relay](docs/push-relay.md)
- **Staff:** [Staff and PINs](docs/staff.md), [Who may do what](docs/roles.md), [Face sign-in](docs/face-signin.md),
  [Locking an idle screen](docs/idle-lock.md), [Back to sign-in after sending](docs/sign-in-after-sending.md),
  [The time clock](docs/time-clock.md), [Contests for the staff](docs/contests.md),
  [Notes for the shift, and the manager's log](docs/shift-notes.md), [The waste log](docs/waste-log.md)
- **Reports:** [Today](docs/today.md), [The day's report](docs/day-report.md),
  [Sales over any days](docs/sales-report.md), [Dishes sold, best to worst](docs/dishes-sold.md),
  [How a report looks](docs/reports-look.md)
- **Screens and their settings:** [Location settings](docs/location-settings.md),
  [Screens, each with its own key](docs/screens.md), [The screen a device opens on](docs/opening-screen.md),
  [The home screen](docs/home-screen.md), [A terminal that finds its hub](docs/finding-hubs.md),
  [Which backend a screen talks to](docs/which-backend.md),
  [What a screen has taken and not yet sent](docs/outbox.md), [Window size and the mouse wheel](docs/window-size.md),
  [Keeping the screen on, and brightness that follows the room](docs/screen-light.md),
  [One tap, one check](docs/one-tap-one-check.md), [A second tap](docs/a-second-tap.md),
  [When something breaks in the app](docs/when-something-breaks.md),
  [A check through an outage](docs/through-an-outage.md),
  [Taps do not wait](docs/taps-do-not-wait.md), [The web dashboard](docs/web-dashboard.md)
- **How the screens look and move:** [One job, one look](docs/one-look.md), [Motion](docs/motion.md),
  [Nothing shifts by itself](docs/nothing-shifts.md), [How much fits](docs/how-much-fits.md)
- **The hub:** [Keeping a hub](docs/hub-operations.md), [A hub on a Mac](docs/hub-on-a-mac.md),
  [A copy of the whole hub on another computer](docs/hub-copies.md),
  [A hub that runs for months](docs/hub-reliability.md),
  [Keys and connections](docs/hub-keys.md), [Every setting of the hub, in one list](docs/hub-settings.md),
  [Who the hub listens to](docs/security.md),
  [The screens' calls, encrypted](docs/tls.md), [The database's migrations](docs/migrations.md),
  [What the hub refuses to write into an order](docs/order-log-integrity.md),
  [Versions of an order's operations](docs/op-versions.md),
  [After a step: what the hub still owes for it](docs/after-a-step.md),
  [What the hub answers, written down](docs/answers.md),
  [What an operation carries, written down](docs/operations.md),
  [The words the hub refuses with, in one list](docs/refusals.md), [The module map](docs/module-map.md),
  [Types, a part at a time](docs/types.md),
  [One test, both stores](docs/both-stores.md),
  [Installing a hub](infra/hub/README.md), [Failover](infra/hub/FAILOVER.md)
- **Reviews and history:** [Audit of Nov 29, 2026](docs/audit-2026-11-29.md),
  [Competitive review of Nov 1, 2026](docs/competitive-review-2026-11-01.md),
  [What the original POS knew](docs/original-pos.md), [Phase 0 plan](docs/phase0/README.md) and its spikes (`spikes/`)

A new document gets a line here and, when it is a feature, a paragraph in `docs/features.md`
(`backend/tests/test_docs_index.py` fails for a document this page does not name).

## Layout

```
backend/   Python backend: the order log and its sync, the menu engine, checks and taxes, printing, online
           orders, and the calls the screens use (FastAPI)
apps/      One Flutter app for macOS, iOS and Android (apps/pos_app): ordering, kitchen and settings screens.
           The hub owns every rule; the app works a check out itself only while no hub answers
           (docs/offline-totals.md)
spikes/    Phase 0 spikes: one folder per question, each with its pass criteria and result
infra/     Hub install for the mini PCs (infra/hub): bootstrap, the compose file, hubctl, failover
docs/      Architecture, spec, decisions, and a page for each feature
```

## Backend quick start

```
cd backend
uv venv --python 3.12 .venv
uv pip install --python .venv/bin/python --require-hashes -r requirements-dev.lock
uv pip install --python .venv/bin/python --no-deps --no-build-isolation -e .
.venv/bin/pytest -n auto
.venv/bin/python -m pos.sync.simulate --replicas 4 --rounds 300 --drop 0.3
.venv/bin/uvicorn --factory pos.api.app:create_app --reload
```

The install is the one CI runs, from the lock (`backend/lock.sh` writes it). `pos.sync.simulate` is the order
log's own check: terminals and a hub syncing over a lossy line until they agree. How the backend is put
together is in `backend/README.md`.
