# What of the architecture runs today

`docs/architecture.html` is the design: where the POS is going, written before most of it existed (draft 8,
1 November 2026). It describes what runs and what is planned in the same voice, and nothing in it tells the
two apart. This page does. It goes through the design section by section and says what of each this
repository holds, what it holds built another way, and what is design only.

It is about the **repository**, as of 9 December 2026 (`main` at `493bb93`). What is installed at a restaurant
is something no file here can say. What each built feature does is in `docs/features.md`, a paragraph each;
this page only places them against the design.

Three words are used the same way throughout:

- **Runs**: the code is here, with tests, and a hub installed from `infra/hub` does it.
- **Another way**: it is here, and not as the design describes it.
- **Design only**: the design describes it and the repository holds none of it.

The last section is a list of what is design only, held by a test (`backend/tests/test_as_built.py`): when
one of them is built, the test fails until this page says so.

## In short

Five things a reader of the design should know before anything else:

1. **One home, not two.** The design runs the backend on hubs and in two cloud regions. The repository
   installs hubs and nothing else: `infra/` holds `hub`, and there is no deployment for a cloud. The backend
   has what a cloud would need of it (`POS_PRINT_DIRECT=0` leaves print jobs for a screen to carry,
   `apps/pos_app/lib/print_relay.dart`), and nothing runs it there.
2. **One hub is installed, and a second is prepared for.** The backend knows when its database is a copy:
   it says `role` in `GET /health` and answers a write with 503 `read_only`, and a screen moves on to the
   next address (`docs/which-backend.md`). The replication and the takeover themselves (Patroni, etcd, a
   witness) are a plan, `infra/hub/FAILOVER.md`, which marks what runs.
3. **No card is charged.** A payment is written down as cash, as a card, or as settled elsewhere
   (`backend/src/pos/sync/oplog.py`, `Payment`). No payment provider is called anywhere.
4. **The hub tells the screens.** A screen holds `GET /live` open, a stream of server-sent events, and reads
   what changed (ADR 7, 13 November 2026); asking every two seconds is the fallback. The design still says
   that screens ask.
5. **The work did not follow the phases in order.** Kitchen screens, face sign-in and the time clock (phase
   2 in the design) and customers, points and the caller's order on the screen (phase 3) are built. Card
   payments, the first line of phase 1's money, are not.

## Section by section

The numbers are the design's own.

### 2. Stack

- **Runs.** One Flutter app for macOS, iOS and Android (`apps/pos_app`). One Python backend on FastAPI and
  Pydantic (`backend/src/pos`), with Hypothesis for the property tests and openpyxl for the menu's
  spreadsheet (`pos/menu/sheet.py`). PostgreSQL 16 on the hub. One container image (`backend/Dockerfile`).
- **Another way.** The stores talk to PostgreSQL through psycopg, over one pool (`pos/db.py`), and the
  tables are made by the hub's own migrations (`pos/migrations`, `docs/migrations.md`): no SQLAlchemy, no
  Alembic. Changes reach a screen over server-sent events, not a WebSocket. A screen is not known by a
  certificate of its own: a manager enrolls it and it is handed a key, which it sends with every call
  (`docs/screens.md`), and it trusts the hub's https certificate because it was handed the location's own
  authority (`docs/tls.md`). The back office is the same app behind a manager's PIN, not an e-mail sign-in.
- **Design only.** Everything of the cloud (managed PostgreSQL, containers, object storage) and the VPN for
  devices outside the building.

### 3. Where things run

- **Runs.** The app on every terminal, and as a kitchen screen, the pass, the pickup board and the guest
  display (`docs/kitchen-screens.md`, `docs/pickup-board.md`, `docs/guest-display.md`). The hub as five
  services under Docker Compose: the database, the API, the tunnel to the PBX, the push door and the
  Cloudflare Tunnel (`infra/hub/docker-compose.yml`).
- **Another way.** What the design puts in the cloud runs on the hub: the customers, the reports, the
  connections to outside services, and the menu's editing. A menu is saved into the hub's database by the
  menu editor and has a revision that the screens compare (`pos/menu/store.py`); it is not published from
  a cloud as numbered snapshots.
- **Design only.** The cloud backend and a remote worker's device.

### 4. Staying up

- **Runs.** A screen's list of backends, the move to the next one and back, and the status light
  (`docs/which-backend.md`). Orders taken with no backend at all, kept on the screen and sent when one
  answers (ADR 6, `docs/outbox.md`, `docs/offline-totals.md`). Print jobs kept in the database until a
  printer takes them (`pos/printing/jobs.py`), and the call a screen claims a job with to carry it to a
  printer itself (`POST /print/jobs/claim`).
- **Another way.** See "In short", 4: the hub tells the screens.
- **Design only.** The standby's takeover (see "In short", 2), both cloud regions, and cards taken while
  the line is down.

### 5. Orders and sync

- **Runs.** All of it, and it is the part with the heaviest tests: operations with a hybrid logical clock,
  an order as the replay of its operations, a merge as their union, and the rules for what crosses
  (`pos/sync`, `backend/README.md`). `python -m pos.sync.simulate` is the design's terminals and hub over a
  lossy line. The hub prices a line from the customer's choices; no screen's price is kept
  (`pos/menu/service.py`).
- **Another way.** Order numbers are given by the hub as each order arrives (`pos/orders/numbers.py`); a
  terminal holds no block of numbers of its own.
- **Design only.** A link that carries a hub's log to a cloud. Two hubs of a location are to share one log
  through PostgreSQL's own replication (`infra/hub/FAILOVER.md`).

### 6. Data model

- **Another way.** A hub's database is one location's: no row carries a tenant or a location. Money is
  dollars and cents as a decimal, read one way (`pos/money.py`), not a count of cents. The backend's ids are
  random (`uuid4`), not ordered by time. An order is its operations and one row of an index
  (`backend/README.md`): a line, a discount, a charge and a payment are operations in that log, not rows of
  tables of their own.

### 7. Menu engine

- **Runs.** The engine as `docs/menu-engine-design.md` specifies it (`pos/menu/engine.py`), kept in
  PostgreSQL in the design's schema with an audit of every change (`pos/menu/store.py`); names in any
  number of languages with fallback chains (`pos/menu/defs.py`); the spreadsheet round trip and the import
  of the restaurant's GloriaFood menu; allergens; recipes and what a dish costs to make
  (`docs/cost-per-dish.md`); sold out, for the night or until it is brought back, and a number left
  (`docs/eighty-six.md`); market prices and off-menu dishes (`docs/off-menu-dish.md`); the menu editor in the
  app.
- **Design only.** The media library: no photo of a dish is kept or shown.

### 8. Taxes

- **Runs.** A tax class on every line, a profile of components, groups and rules for the location, the tax
  lines of a check, and exempt checks (`pos/tax/model.py`, `docs/tax-exempt.md`).
- **Another way.** There is one profile, Massachusetts with Winchester's local option, built in; another is
  a JSON file (`POS_TAX_PROFILE`), and nothing on a hub names one (`docs/hub-settings.md`).
- **Design only.** Rates with dates they start on, delivery zones, a rate service, and a tax area in the
  back office.

### 9. Payments

- **Runs.** Discounts, comps and service charges, with reasons, who may apply them and who approved
  (`pos/orders/adjustments.py`, `docs/discounts.md`).
- **Another way.** See "In short", 3: a payment is a record of money taken, by cash, by card or elsewhere.
- **Design only.** Every provider's adapter, the cost router, card readers, a tip on a payment, refunds,
  tabs held on a card, card surcharges and dual pricing, promotions and promo codes, and the nightly
  reconciliation.

### 10. Identity and access

- **Runs.** PINs with a lockout after wrong tries (`docs/staff.md`), roles and what each may do
  (`docs/roles.md`), a tag held to a reader, face sign-in (`docs/face-signin.md`), and a photo with every
  major action, kept on the hub for 30 days (`pos/identity/photos.py`). Each screen enrolled with a key of
  its own and taken off the list when lost (`docs/screens.md`).
- **Another way.** The hub does the recognising of a face, from frames the terminal sends; the design has
  the device turn the face into numbers. A tag is read by a reader that types its id like a keyboard
  (`pos/identity/tags.py`); the design has the phones' own NFC and tags that cannot be copied.

### 11. Phones and remote operators

- **Runs.** The hub listens to the PBX's manager interface and opens the caller's order on the screen that
  picked up (`pos/phones`, `docs/desk-phones.md`); the phone in the app; recorded calls on a phone order
  (`docs/call-recordings.md`); waking a locked iPhone or iPad for a call (`docs/push-relay.md`).
- **Another way.** The connector is on the hub and reaches the PBX through an SSH tunnel, not in a cloud.
- **Design only.** Remote operators over a VPN, and one pool of calls across locations.

### 12. Table service, takeout, sushi, bar and catering

- **Runs.** Seats and courses, holding and firing (`docs/hold.md`); moving, merging and splitting
  (`docs/moves.md`, `docs/split.md`); the floor map, the waitlist and the reservation book; counter mode
  with order numbers, orders for a later time and quote times set by hand (`docs/counter-mode.md`); ready
  texts (`docs/texts.md`); the pickup board; delivery with the restaurant's own drivers
  (`docs/delivery.md`); kitchen screens with the pass and All day, and the kitchen's times
  (`docs/kitchen-times.md`); bar tabs by name (`docs/bar-tabs.md`); catering orders with a deposit and the
  prep list for the day before (`docs/catering.md`); labels for the bags; the waste log.
- **Design only.** Paying at the table from a QR code, the kitchen pacing that quotes times by itself,
  least-busy routing between two stations, kegs and taps, the age check, and pooled tips.

### 13. Integrations

- **Runs.** GloriaFood, the restaurant's website: its orders and booked tables come onto the POS
  (`docs/online-orders.md`). Shipday for dispatching deliveries (`docs/shipday.md`). Twilio for texts both
  ways (`docs/texts.md`, `docs/text-inbox.md`). Apple's push service. Four map services for how far a
  delivery goes and for addresses while typing (`docs/delivery.md`). FreePBX.
- **Another way.** What an outside service sends arrives at the hub itself, through a door that only takes
  a push with the right key and a tunnel the hub opens outward (`docs/online-orders.md`, "The door"), not
  at a cloud that passes it on. The design names GloriaFood only as what its own storefront replaces, and
  names neither Shipday nor the map services.
- **Design only.** The payment providers, ezCater, Resy, ADP, the accounting and scheduling systems, the
  delivery marketplaces, the restaurant's own storefront and kiosk, and a tax rate service.

### 14. Back office

- **Runs.** Today, the day's report, sales over any days and dishes sold (`docs/today.md`,
  `docs/day-report.md`, `docs/sales-report.md`, `docs/dishes-sold.md`); the time clock; notes for the shift
  and the manager's log; contests; customers by their phone number, the guest list and points
  (`docs/customers.md`, `docs/points.md`); the guest display.
- **Another way.** A report is read from the hub's own database, not from a copy in a cloud.
- **Design only.** The owner app, guest feedback, gift cards, marketing, inventory and purchasing, and the
  opening and closing checklists.

### 15. Operations and quality

- **Runs.** `hubctl update`, which backs the database up first and goes back to the version before when
  the API does not come up; nightly backups and a restore; a copy of the whole hub on another computer every hour, and
  a new hub from it (`docs/hub-copies.md`); the firewall; services that can do no more than
  they were started with (`docs/hub-operations.md`, `docs/hub-reliability.md`). The offline runbook, in
  the app and to print (`docs/offline-runbook.md`). Worked examples, property tests, the sync simulation
  and the contracts between the app and the hub (`backend/tests/contract`).
- **Design only.** Releases in waves, which `infra/hub/README.md` leaves for when there is a cloud, and a
  training mode.

### 16. Hardware and network

The repository holds what talks to the hardware: receipt printers over the network in Epson's and Star's
languages, and finding them (`pos/printing/escpos.py`, `pos/printing/star.py`, `pos/printing/discover.py`),
and the install of a hub on a mini PC (`infra/hub/README.md`). Card readers have no code.

## Design only, by name

Each line is something the design describes that no file of the backend, the app or the hub's services
names. The words in the last column are what the test looks for; a line whose word turns up has been
started, and belongs further up this page.

| The design describes | Section | No file names |
| --- | --- | --- |
| The object-relational mapper and its migrations | 2 | `sqlalchemy`, `alembic` |
| A VPN for devices outside the building | 2, 11 | `tailscale`, `wireguard`, `headscale` |
| The standby's takeover and the third vote | 4 | `patroni`, `etcd`, `witness` |
| Cards taken while the line is down | 4 | `store-and-forward`, `store_and_forward` |
| Rows that say whose they are | 6 | `tenant_id`, `location_id` |
| Card payments through a provider | 9 | `stripe`, `godaddy` |
| A tab held on a card | 9, 12 | `preauth`, `pre_auth`, `pre-auth` |
| Card fees passed to the guest | 9 | `surcharge`, `dual pricing`, `dual_pricing` |
| Catering orders from a marketplace | 13 | `ezcater` |
| Reservations from a booking service | 13 | `resy`, `opentable` |
| Payroll, accounting and scheduling exports | 13 | `adp`, `quickbooks`, `xero`, `7shifts`, `hotschedules` |
| Ordering at a kiosk | 13 | `kiosk` |
| Kegs and taps | 12 | `keg`, `kegs` |
| Pooled tips and tip-outs | 12 | `tip_pool`, `tip pool`, `tip-out`, `tipout` |
| Invoices and house accounts | 12 | `invoice`, `house account`, `house_account` |
| Purchase orders | 14 | `purchase order`, `purchase_order` |
| A training mode | 15 | `training mode`, `training_mode` |
