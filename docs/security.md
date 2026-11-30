# Who the hub listens to

What the hub asks of a caller before it answers, and what it does not ask yet. This is workstream 2 of the
audit of 2026-11-29 (`docs/audit-2026-11-29.md`). How wrong PINs are counted is in `docs/staff.md` ("Wrong
PINs"); what an order's log takes is in `docs/order-log-integrity.md`.

The hub is on the restaurant's own network and nowhere else: its port is not meant to be reachable from the
internet, and the two doors that are (online orders and texts, each through its own tunnel) are their own
programs with their own keys. Everything here is about somebody who is already on that network: a guest on
the wrong Wi-Fi, a tablet that walked off, a laptop left in the office.

## Who may read what

Three pages answered anybody who asked. They take a manager's back-office session now (the token of
`POST /admin/session`), as the other reports do:

| Call | What it shows | Who may |
|---|---|---|
| `GET /reports/adjustments` | every void, discount and comp, with who made and approved it | the `reports` power |
| `GET /events/photos`, `GET /events/photos/{id}` | the pictures a screen took at a void, a discount, a sign-in | the `history` power |
| `GET /messages` | the texts the hub sent, with the customer's number | a manager or an owner |

`POST /events/photos` stays open: a screen sends its picture at the moment of the step, before anybody is
asked for anything, and a picture nobody may read gives nothing away.

A hub with no texting service set up "sends" its texts into its own log. That log line no longer has the
customer's number or the words in it: only what kind of text it was, the language, the check and the length
(`pos.messaging.LogMessenger`).

In the app, the adjustments report and the pictures in a check's history were already behind the manager's
PIN; they now send that session with the call. An app older than this hub gets "sign in with a manager PIN"
on those two pages until it is rebuilt.

(`tests/test_open_pages.py`; in the app `test/adjustments_test.dart`, `test/check_history_test.dart`.)

## Who is acting

Until now a screen said who was using it: every call carried a `staff_id` (or a name, `by`), and the hub
believed it. Anybody on the network could read the texts as a manager's id, strike somebody's waste entry,
or put a dish on the 86 board in another person's name.

Signing in now hands the screen a **token**: `POST /signin`, `POST /signin/face` and the PIN typed at the
time clock all answer with `token` and `expires`. It is the hub's own signature over who signed in
(`pos.identity.tokens`), good for 16 hours, and worth nothing once that person is off the staff or has
another role. The app sends it with every call (`Authorization: Bearer ...`) and forgets it when the screen
locks or the person signs out.

On the calls made in a person's name the hub takes the person **from the token and from nothing else**. What
the call says about itself (`staff_id`, `by`) decides nothing:

| Calls | What the hub takes from the token |
|---|---|
| `/texts*` | who reads and answers, and whether their role holds the `texts` power |
| `/shipday/*` (send, driver, status, ready) | who asked, written down beside the delivery |
| `/floor/turn` | who says who is in the turn (`assign_tables`) |
| `/waitlist*`, `/reservations*` | who added, called, seated, cancelled |
| `/waste`, `/waste/{id}/strike` | whose entry it is, and who may strike it |
| `/notes`, `/notes/seen` | who has seen which note |
| `/contests` | whose place in the standings is shown |
| `/orders/{id}/payer` | who said which guest pays |
| `PUT /customers/{phone}`, `POST /menu/86`, `POST /online/seen` | the name written down as `by` |
| `PUT /staff/{id}/preferences` | only that person changes their own (403 `not_yours`) |

Without a token these answer **401 `signed_out`**, and so does a token that is forged, expired, an
approval's, or of somebody who left. The app locks the screen on that answer, exactly as the idle lock does:
the order on the screen stays, and the PIN brings it back.

### What is not asked for yet

- **An order's operations** (`POST /orders/{id}/ops`). The app's outbox throws a batch away when the hub
  answers 4xx (workstream 3.1 of the audit). A token that ran out while a screen was offline would then cost
  the orders it rang in meanwhile, so the log takes operations as before, and `by` on an operation is still
  the screen's word. What needs a manager there is already behind an approval token (voids, discounts,
  reopening). Once the outbox keeps what was refused, operations can ask for the token too.
- **Reading orders, the menu and the floor; printing; the push relay; customer lookup.** Kitchen screens,
  pickup boards and guest displays have nobody signed in, and they read and print all evening. Closing
  these takes a key for each *device* (enrolling a screen once, at the hub), which is its own piece of work.
  Until then anybody on the restaurant's network can read the open checks and send a ticket to a printer.
- **Sign-in by tag** answers with a token like the others, but a tag's number is whatever the caller sends:
  it is as good as the reader it comes from.

### Changing over: hubs and screens

A screen with the **new app** works with an **old hub**: no token comes back, none is sent, everything is as
it was. So the order that interrupts nothing is *screens first, hub second*.

The usual order here is the other one, *hub first*. Then a screen that is not rebuilt yet goes on taking
orders, sending, paying and printing, but the calls in the table above answer "Sign in again" until its app
is rebuilt: waitlist, reservations, texts, the Shipday buttons, notes, waste, contests, who pays, the turn,
the 86 board and customer notes. Signing in again does not help an old app; rebuilding it does.

For a change-over that takes longer than an evening, a line in the hub's own file bridges it:

    echo POS_UNSIGNED_SCREENS=1 | sudo tee -a /opt/pos/.env
    sudo hubctl update

With it the hub takes a call with no token as it used to, by the id it carries, and says so in its log once
an hour for each person ("a screen acted as ... with no sign-in"). A call that *does* carry a token is still
held to it. Take the line out again when every screen is rebuilt; `hubctl update` (or `docker compose up
-d`) puts it in force.

(`pos/api/auth.py`: `signed_in`, `acting`, `acting_name`; `tests/test_signed_in.py`; in the app
`lib/api.dart` (`_SignedIn`), `lib/session.dart`, `test/signed_in_test.dart`.)

## The PINs in the guide

The demo staff's PINs (1111, 2222, 3333, 9999) are printed in this repository's guides, and a hub that named
no staff of its own signed a manager in with 9999. They now sign in only on a hub told it is a demo
(`POS_DEMO=1`), nobody is given one of them as a new PIN, and a new hub is installed with an owner's PIN typed
or made at the install. All of it, with what to do on a hub whose staff still use them, is in `docs/staff.md`
("The demo PINs").

## Other websites

A browser asks a server which websites may call it (CORS). The hub used to answer "any": a page open in a
browser on any computer on the restaurant's network could read the open checks and post to the hub through
that browser, whoever wrote the page. The apps are not web pages (macOS, iOS, Android) and never needed that
answer, so the hub now gives it to no website at all.

A tool that does run in a browser is named in the hub's own file, by the address the browser shows for it,
and only those are let through:

    echo 'POS_ALLOWED_ORIGINS=https://tools.example,http://localhost:5173' | sudo tee -a /opt/pos/.env
    sudo hubctl update

An entry is `https://host` or `http://host:port`. `*`, half an address or anything else is left out and said
in the hub's log. This keeps browsers honest; it is no lock on the hub's port, which any program on the
network can still call (what those calls may do is the rest of this page).

(`pos.api.app.allowed_origins`; `tests/test_origins.py`.)
