# Who the hub listens to

What the hub asks of a caller before it answers, and what it does not ask yet. This is workstream 2 of the
audit of 2026-11-29 (`docs/audit-2026-11-29.md`). How wrong PINs are counted is in `docs/staff.md` ("Wrong
PINs"); what an order's log takes is in `docs/order-log-integrity.md`.

The hub is on the restaurant's own network and nowhere else: its port is not meant to be reachable from the
internet, and the two doors that are (online orders and texts, each through its own tunnel) are their own
programs with their own keys. Everything here is about somebody who is already on that network: a guest on
the wrong Wi-Fi, a tablet that walked off, a laptop left in the office.

## Who may read what

Four pages answered anybody who asked. They take a manager's back-office session now (the token of
`POST /admin/session`), as the other reports do:

| Call | What it shows | Who may |
|---|---|---|
| `GET /reports/adjustments` | every void, discount and comp, with who made and approved it | the `reports` power |
| `GET /events/photos`, `GET /events/photos/{id}` | the pictures a screen took at a void, a discount, a sign-in | the `history` power |
| `GET /messages` | the texts the hub sent, with the customer's number | a manager or an owner |
| `GET /ops` | the whole log of operations as it was written: every check, with the customers' names and numbers | a manager or an owner |

No screen reads `GET /ops`: it is for the failover drill (`infra/hub/FAILOVER.md`), which now asks for a
manager's session first.

`POST /events/photos` stays open: a screen sends its picture at the moment of the step, before anybody is
asked for anything, and a picture nobody may read gives nothing away.

**A customer's card** (`GET /customers/lookup`) said everything the hub knows of a number to whoever asked:
the note kept about them, their orders with the dishes, their points, their e-mail and their address. It
says all of that to a screen somebody is signed in on (the sign-in's token, "Who is acting" below), which
is every screen an order is taken at. To a screen nobody is signed in on it says the name and the tags
alone, as the banner of a ringing call does (`GET /customers/tags`): enough to greet the caller, nothing to
read off a number. An app older than this sends no token, and sees the name and the tags until it is
rebuilt; the sign-in's token has been in the app since the day of "Who is acting".

A hub with no texting service set up "sends" its texts into its own log. That log line no longer has the
customer's number or the words in it: only what kind of text it was, the language, the check and the length
(`pos.messaging.LogMessenger`).

In the app, the adjustments report and the pictures in a check's history were already behind the manager's
PIN; they now send that session with the call. An app older than this hub gets "sign in with a manager PIN"
on those two pages until it is rebuilt.

(`tests/test_open_pages.py`; in the app `test/voids_test.dart` and `test/today_test.dart` for the adjustments
report, `test/check_history_test.dart` for the history.)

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
| `POST /customers/match` | that somebody is signed in: the list of numbers while one is typed (`customers.md`) names guests by the first digits of their numbers |
| `PUT /staff/{id}/preferences` | only that person changes their own (403 `not_yours`) |
| `POST /orders/{id}/ops` | who did each operation (`by`, `by_id`; a discount's `applied_by`; the `moved_by` of a dish that came from another check), where the screen sent a sign-in: what the check's history, the void report and the dishes taken off say. See "An order's operations" below for what comes with no sign-in |

Without a token these answer **401 `signed_out`**, and so does a token that is forged, expired, an
approval's, or of somebody who left. The app locks the screen on that answer, exactly as the idle lock does:
the order on the screen stays, and the PIN brings it back. A screen that holds no token at all locks on it
too: somebody signed in on it while the hub was still the old one, the hub was updated under them, and the
PIN typed at the lock is what gets them a token. (A call that carries an `Authorization` of its own, a
manager's session or an approval, never locks the screen: that answer is about that token.)

### What is not asked for yet

- **An order's operations** (`POST /orders/{id}/ops`). The log takes operations with no sign-in as before:
  a kitchen screen's `done` has nobody signed in behind it, and a screen that locked with orders waiting
  would otherwise hold them until somebody signs in on it (the outbox keeps everything a 401 leaves and asks
  again, `outbox.md`). What *has* changed: where the screen sends a sign-in, which every screen an order is
  taken at does, who did each operation is the sign-in's word and not the screen's (the table above). An
  operation stamped while no backend answered (`offline`, ADR 6) keeps the name the screen wrote, since the
  hub was not there to ask and whoever is signed in when the outbox drains may be somebody else. An
  operation that names a person and comes with no sign-in is taken as it came, and the hub says so in its
  log once an hour for each screen ("sent an order's operations in ... name with no sign-in"): an app not
  rebuilt yet, or something to look at. A sign-in that is forged or has run out is 401 `signed_out` here as
  everywhere. What needs a manager there is behind an approval token (voids, discounts, reopening). The
  screen's key (`docs/screens.md`) says which screens may send operations at all.
- **Reading orders, the menu and the floor; printing; the push relay; customer lookup.** Kitchen screens,
  pickup boards and guest displays have nobody signed in, and they read and print all evening. These close
  by the *screen's* key, not a person's: each screen is enrolled once by a manager and sends a key of its
  own with every call (`docs/screens.md`). The hub turns away a screen without one once the location turns
  the rule on ("Which screens" below); until then anybody on the restaurant's network can still read the
  open checks and send a ticket to a printer.
- **Sign-in by tag** answers with a token like the others, but a tag's number is whatever the caller sends:
  it is as good as the reader it comes from. Wrong numbers are counted like wrong PINs, in counts of their
  own (`docs/staff.md`, "Wrong PINs"), so nobody walks through a box of badges.
- **Reading the waitlist and the reservation book** (`GET /waitlist`, `GET /reservations*`). They show
  guests' names and numbers, as the open checks and customer lookup do, and close with them, by the
  screen's key (`docs/screens.md`). The home screen keeps both read (when the hub says one changed, and
  twice a minute while it cannot say), under the lock pad too, where the app holds no sign-in; the screen's
  key is there under the lock pad as well, so the rule takes the book from no enrolled screen.
- **"Ask now" for online orders and for Shipday, and the copy of an online order**
  (`POST /online/fetch`, `POST /shipday/ask`, `GET /online/orders/{id}`). The two buttons are passed on
  at most once in 15 and in 10 seconds whoever presses, and answer nothing the open pages beside them do
  not. The copy names no customer: the name, number, e-mail, address and whatever they wrote are taken
  out before it is answered. `hubctl online fetch` and `hubctl online show` call both from the hub's own
  terminal, where nobody is signed in, with the terminal's own key (`docs/screens.md`).

### Changing over: hubs and screens

A screen with the **new app** works with an **old hub**: no token comes back, none is sent, everything is as
it was. So the order that interrupts nothing is *screens first, hub second*.

The usual order here is the other one, *hub first*. Then a screen that is not rebuilt yet goes on taking
orders, sending, paying and printing, but the calls in the table above answer "Sign in again" until its app
is rebuilt: waitlist, reservations, texts, the Shipday buttons, notes, waste, contests, who pays, the turn,
the 86 board and customer notes. Signing in again does not help an old app; rebuilding it does.

A screen that somebody is signed in on while the hub is updated locks itself at the first of those calls
and asks for the PIN, which brings its token (a rebuilt app; an old one only says "Sign in again").

For a change-over that takes longer than an evening, a line in the hub's own file bridges it:

    echo POS_UNSIGNED_SCREENS=1 | sudo tee -a /opt/pos/.env
    sudo hubctl update

With it the hub takes a call with no token as it used to, by the id it carries, and says so in its log once
an hour for each person ("a screen acted as ... with no sign-in"). A call that *does* carry a token is still
held to it. Take the line out again when every screen is rebuilt; `hubctl update` (or `docker compose up
-d`) puts it in force.

**The line holds a week**, from the first start of the hub that saw it, and then no longer: a line left in
by mistake would be the hub as it was before, for good. After seven days the hub refuses the calls with no
token as a hub without the line does, and says so in its log once an hour ("POS_UNSIGNED_SCREENS=1 has been
in the hub's file for 8 days and no longer holds"). `hubctl status` says while the line is in. When the week
began is written beside the hub's own key (`/keys/unsigned-since`, a volume no backup holds), so a restart
does not start it again; a hub started without the line forgets it, and the next change-over has a week of
its own. A change-over that takes longer than a week: take the line out and put it back, with your eyes
open.

(`pos/api/auth.py`: `signed_in`, `acting`, `acting_name`, `unsigned_screens`; `pos/api/ops.py`:
`signed_words`; `tests/test_signed_in.py`, `tests/test_open_pages.py`; in the app `lib/api/transport.dart`
(`_SignedIn`), `lib/session.dart`, `test/signed_in_test.dart`.)

## Which screens

Who is acting is a person's token; which screen is calling is the screen's own key (`docs/screens.md`). A
manager enrolls each iPad and Mac once, on the screen itself, and the screen sends the key the hub handed it
(`x-pos-screen`) with every call, under the lock pad too. A manager takes a key back under Location, Screens,
and that screen is turned away from its next call on, whatever it carries. The location's rule
(`screens.enrolled_only`, off to start) says whether a screen without a key is turned away at all: a location
enrolls its screens one by one with the hub running as before, then turns the rule on. With it on, a screen
without a key gets 401 `not_enrolled` on everything but `/health`, `POST /admin/session`,
`POST /screens/enroll` and `GET /screens/me`, which is how it gets a key (and on the web dashboard's page and
files, which hold nothing of the restaurant: `docs/web-dashboard.md`). `hubctl` sends a short key of the
terminal's own with its calls.

A key runs two weeks, and the hub that has the screen on its list makes it again as the screen is used (the
answer carries the new key, `x-pos-screen-renewed`, and the app keeps it): a screen is still enrolled once.
Where the list is not, the cloud above all, a key is taken on its signature alone and only for its days, so a
key a manager took back is turned away there within two weeks (401 `screen_expired`), where it once held for
years. A revoked screen's key is never made again.

(`pos/identity/screens.py`, `pos/api/screens.py`; `tests/test_screens.py`; in the app `Settings.screenKey`,
`lib/api/transport.dart`, `test/screen_key_test.dart`.)

## The PINs in the guide

The demo staff's PINs (1111, 2222, 3333, 9999) are printed in this repository's guides, and a hub that named
no staff of its own signed a manager in with 9999. They now sign in only on a hub told it is a demo
(`POS_DEMO=1`), nobody is given one of them as a new PIN, and a new hub is installed with an owner's PIN typed
or made at the install. All of it, with what to do on a hub whose staff still use them, is in `docs/staff.md`
("The demo PINs").

That holds from the hub's first moment. A hub that starts while its database cannot be reached has only its
own list to go by, and used to start with the guide's PINs in force until it had read the staff list; with
nobody on that list yet it never looked again. It now starts with them barred, and reads the list as soon
as the database answers, whatever is in it.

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

## Where the hub can be sent

Two things on the hub go somewhere because a caller named the place, and each went wherever it was told.

**Looking for printers.** `POST /print/identify` connected to whatever address it was given, and
`POST /print/discover` to every address of the subnets it was given, on any port: with a manager's session
the hub could be sent to itself, to the database beside it or out to the internet, and said what answered.
Both are held to a printer's address now: a number on the restaurant's own network (10.x, 172.16 to
172.31, 192.168.x), outside the networks Docker gave the hub's own services, on a printer's port (9100 to
9109). A name is no address. Anything else is 422 `not_a_printer`, and nothing is connected to. The hub's
terminal (`python -m pos.printing identify`) still goes where it is told: whoever runs it is root on the
hub. A manager can still type any address as a printer's under Location, Printers; that is theirs to say.

**Trying the way in.** "Try it" for the online orders' door and for Twilio's way in calls the name a
manager typed, from the hub, to see whether a call from outside arrives. It used to call whatever the name
led to, and the try for Twilio's way carried the hub's secret word in its address, so a name that led to
somebody else's server handed them the word. Now:

- The name is looked up first, and the hub calls only an address on the internet. A name that leads into a
  building (10.x, 192.168.x, the hub itself, a link-local or a cloud's own address) is not called: the
  page says "leads to an address inside a building". The hub then calls the very address it looked up, so
  a name that answers differently the second time gets it nowhere.
- The try carries a word made for that one try, good for half a minute and for one call. The API tells
  the door of it (`knock.json`, beside the key's fingerprint) and the door lets it through that once; the
  hub's own word for Twilio never leaves the hub in a try.
- Every try is a connection of its own, closed after the answer. Two names can lead to one address (any
  two sites behind Cloudflare do), and a connection kept from the first try would carry the second: made
  for another name, with that name's certificate, and never checked against the name now typed.
- The hub reads the first 4 KB of what answers and no more, and asks for it unpacked. A name that
  answers without end no longer fills the hub's memory.

(`pos.printing.discover`, `pos.online.wayin`; `tests/printing/test_search_targets.py`,
`tests/online/test_wayin.py`, `tests/test_text_way.py`.)

## The door

The door (`pos.online.door`) is the one program a way in from the internet reaches. It handed every push
on to the API, with or without the key, and the API told it no: anybody who found the address could keep
the API busy.

- **A push without the key ends at the door**: 401, and the API is never called. The door counts what it
  turned away, and the hub asks it once a minute, so "refused" on the Online orders page can be up to a
  minute behind.
- **Twilio's calls are checked for Twilio's signature** where the account can check it: an account typed
  with its Auth Token. A call to the hub's secret address that Twilio did not sign is 403. An account
  typed with an API key (`SK...`) cannot check, and goes by the secret address alone, as before. This has
  not met the real Twilio yet. If it ever turned Twilio's own calls away, texts would still arrive, a
  minute or so late: the hub also asks Twilio for them.
- **A picture Twilio only asks about** (`HEAD`) is answered as that, without the picture being fetched.
- **A link to a file in a text** (2026-12-13, `text-inbox.md`, "A file as a link") is the door's one path
  a stranger's phone may fetch from: `GET /f/<token>/<name>`. The token carries its last day and a mark
  made with a key the door was handed for nothing else. The door checks both before it calls the API, so
  a made-up or run-out address never reaches the API; the API checks them again and finds a file only
  behind a token it wrote down itself. The door hands on the file, what it is and its name, and nothing
  else of the API's answer, and never more than 6 MB. A file is sent as something to save, with the
  browser told not to guess its kind and to run nothing in it. The token is taken out of the servers' own
  lines about a call, as the word for Twilio is. Whoever has a link has that one file until it runs out:
  that is what a link is, and the page says so.
- The lists the hub keeps about the door (who knocked, what was refused, which restaurants pushed) have a
  lock of their own and an end.

(`tests/online/test_door.py`, `tests/online/test_minding.py`, `tests/test_text_way.py`,
`tests/test_text_files_out.py`.)

## How much the hub takes

Anybody on the network can call the hub, and a call was read, decoded and unfolded before the hub looked
at how much of it there was. Everything is measured first now, at the cheapest point:

| What | The most | Answer past it |
|---|---|---|
| Any call | 8 MB, by what it says of itself and by what actually comes | 413 `too_large` |
| `POST /events/photos`, `POST /signin/face` (anybody may call these) | 400 KB and 700 KB a call | 413 `too_large` |
| A screen's picture, a face frame | 200 KB and 400 KB, counted as letters before it is decoded | 413 `too_large` |
| A face frame's pixels | 6 million, read from its first bytes before it is unfolded | 413 `too_large` |
| A text's pictures and files | 4.5 MB together, counted as letters before any is decoded | 422 `too_big` |
| A menu workbook | 4 MB as it comes; 16 MB and 2,000 parts unzipped, counted as each part is unzipped | 413 `too_large` |
| Operations in one call to an order's log | 2,000, counted before any of them is looked at | 413 `too_many` |
| Screens holding the change feed open | 256, a place taken in the same breath as the places are counted | 503 `busy`; the screen polls, as under any feed that is not live |
| Device names the hub remembers hearing from | the 500 heard last, none over 120 characters | the oldest is forgotten |
| Screens face sign-in remembers a face at | the 500 it wrote down last | the oldest is forgotten |
| Callers served at once | 800 (`--limit-concurrency`) | 503 at once |
| Things in a list a body carries (printers, tables, a menu's changes, a bill's lines, ...) | each list its own most, a few times what a restaurant has | 422 `too_long`, one line; and 401 first, with nobody signed in |

A picture that is no picture is 422 `not_jpeg` (it used to be an error inside the hub), and Pillow's own
limit is set to 24 million pixels for anything else that opens one.

**A workbook is a zip, and a zip says of itself how big each part is.** The hub used to believe it: a
62 KB file whose list said "10 bytes" cost 145 MB to read. Now each part is unzipped in pieces of 64 KB
and counted as it comes, whatever the list says, and the reader is handed a zip the hub packed itself from
what it counted. A file whose list and contents disagree, that names a part twice, or that is packed any
other way than the two a spreadsheet uses is 422 `bad_workbook`, and nothing of it is opened.

**The operations of one call** were counted after each had been checked: 400,000 empty ones in 1.2 MB kept
the hub busy for half a minute and answered 166 MB. The count comes first now.

**The change feed's places** were counted when a screen asked and taken when its stream began, so screens
asking together all got in. A place is now taken as it is counted, when the answer starts, and given back
when the stream ends, however it ends.

The numbers are far above what the restaurant does: its whole menu's workbook is 80 KB, a party's order
rung in offline all evening is some hundreds of operations, and a location has some twenty screens.

**Who is calling comes first.** A call whose body holds a list (the printers, a floor plan's tables, a
menu's rows) was checked thing by thing before the hub asked who was calling, and what was wrong was
answered with a line for each thing: with nobody signed in, 300 KB sent to `PUT /settings/printers` was
answered with 9.5 MB after two seconds, and the 8 MB a call may carry allowed some 26 times that. Every
route that wants a manager, a power's holder or a sign-in now *depends* on it (`pos.api.auth`: `a_manager`,
`holder`, `holder_of`, `somebody`), and what a route depends on comes before its body is checked: a call
with no session is 401 in a line, whatever it carries. No route asks for itself in its own body any more,
and a test holds that (`tests/test_asked_first.py`). The one that decides by its body, striking a waste
entry (the person who wrote it or a manager), reads the session itself.

**Every list in every body has a most.** The printers (100), a floor plan's rooms (50) and tables (500), a
menu's changes in one save (5,000), the lines of a bill's header (20), the roles in the table of powers
(20), and every other list and dict a body carries, each at a few times the most a restaurant has, and
the lists inside them too (a printer's groups, a role's powers). A signed-in call with more is 422 in one
line, `too_long`, before any of the things is looked at. A test walks every body and fails on a list
without a most. And a 422 no longer echoes what was sent: the framework put each problem's `input` in its
answer, so a list too long by thousands came back whole under the one line that said so. The answer now
says what is wrong and where (`type`, `loc`, `msg`, `ctx`), and the sender has what it sent
(`pos.api.app`, `not_as_asked`).

(`pos.api.limits`, `pos.api.auth`, `pos.api.menu_admin`, `pos.api.feed`; `tests/test_limits.py`,
`tests/test_asked_first.py`, `tests/test_feed.py`.)

## Keys

The hub has one secret: `POS_SECRET` in its file where there is one (a new hub is installed with 256
random bits; two hubs of a location share it, `infra/hub/FAILOVER.md`), and otherwise a file it made for
itself (`/keys/vault.key`, in a Docker volume of its own and in no backup of the database). A copy of the whole hub on
another computer holds it, and is locked before it leaves the hub ("A copy that leaves the hub" below).

Five keys are made from it, each for one thing, and none opens or signs for another
(`pos.keys.derived`). The secret itself is the key to nothing:

| Key | What it does |
|---|---|
| `vault` | seals the keys a manager typed in the app (`docs/hub-keys.md`) |
| `faces` | seals the staff's face templates |
| `tokens` | signs who is signed in: a screen's sign-in, a manager's session, an approval |
| `screens` | signs which screens are enrolled: each screen's own key (`docs/screens.md`) |
| `tls` | is the location's authority, which the hub's certificate for https is signed by (`docs/tls.md`) |

**Faces.** A face template was kept in the database as it was: the 512 numbers. It is sealed before it
is written now, and the ones already there are sealed where they lie the first time the updated hub
starts. The database, and any backup of it, then hold nobody's face. A hub that lost its secret (the
volume gone, with no `POS_SECRET`) cannot open them and says so in its log; the staff are enrolled again.
Going back to an older hub after this one has started needs the faces enrolled again too: the older hub
cannot read a sealed template.

**Sign-ins.** The key that signs them used to be `POS_SECRET` itself, or with none a key made at each
start, so every restart of the hub signed every screen out. It is made from the hub's secret now, so:

- a restart or an update of the hub signs nobody out (after the update that brings this: once);
- whoever learns one of the four keys has not learned the other three, nor the secret.

(`pos.keys`, `pos.identity.tokens`, `pos.identity.faces`; `tests/test_hub_secret.py`, `tests/test_keys.py`.)

## A copy that leaves the hub

`hubctl copies` sends the whole hub to a Mac every hour (`hub-copies.md`): the customers, every key of the house, and
the secret above. So:

- **It leaves the hub locked**, in age's format (scrypt, ChaCha20-Poly1305), with a recovery key of sixteen letters and
  digits that the hub made (74 bits, never one that a person picked) and that is on paper. The hub keeps that key too,
  root's alone, since it locks a copy every hour: whoever has the hub has what is in the copies anyway.
- **The hub's key on that Mac brings copies and does nothing else** (`command=` and `restrict` in `authorized_keys`).
  It reads none back, and a hub that somebody broke into cannot push out the copies of the days before: a new one must
  be newer than those and not of a day to come, and of each day one stays.
- **What takes a person:** that Mac's password to read a copy, the recovery key to open it, and a word at the terminal
  to put it into a computer. `hubctl copies back` puts nothing in while the hub that the copy is of still answers.
- **What is locked is made and opened in a container** that reaches no network, writes no file of its own and is gone
  afterwards. What is unlocked for a moment is root's alone, on the hub's own disk, and is deleted at the end.

(`infra/hub/copies/`, `pos.copies`; `tests/test_copies.py`, `tests/hub/test_copies.py`, `tests/hub/test_copies_there.py`.)

## Plain http

**The hub answers https now** (`docs/tls.md`): on port 8443, with a certificate under the location's own
authority, which a screen takes from its hub once and trusts alone. A screen with a current app reaches every
address of the restaurant's network that way, and a manager can turn plain http away for the screens
(Location, Screens, "Encrypted only"). What follows is the rule that held before, and still holds for a screen
that has no authority yet: plain http to the restaurant's own network, and nowhere else.

The hub answers plain http, and every call a screen makes carries who is signed in. On the restaurant's own
network that is the arrangement (the first paragraph of this guide). Sent in the clear to an address out on
the internet, a sign-in and the orders behind it are anybody's on the way. So:

**A screen sends plain http to the restaurant's own network and nowhere else.** An address out there is
reached with `https://` or not at all. The app keeps to this itself, in the one client every call to a hub
goes out through (`lib/local_network.dart`, `lib/api/transport.dart`):

| A hub address | Plain http |
|---|---|
| A private network's: `10.x`, `172.16` to `172.31`, `192.168.x`; `fc00::/7` | yes |
| This device itself (`127.x`, `::1`, `localhost`), a cable between two devices (`169.254.x`, `fe80::/10`), a private overlay network (`100.64.0.0/10`) | yes |
| A name of the network's own: one word that starts with a letter (`hub`, `pos-hub1`), or one ending in `.local`, `.lan`, `.home.arpa`, `.internal` (`1hub.local` too) | yes |
| Anything else: `203.0.113.9`, `orders.example.com`, a name with a `%` in it (`hub%25.example.com`, `café.example.com`) | no: `https://` only |

A `%` belongs in an IPv6 address alone, where it names the link (`fe80::1%eth0`). In a name, what stands
before it is not the name the call would go to: `hub%25.example.com` once passed for `hub`. And an address
is the same address however its `http://` is typed: a tablet's keyboard starts the line with a capital, and
`Http://172.19.1.179:8000` is kept as `http://172.19.1.179:8000`.

A call to an address that is refused never leaves the device, and the app goes on to the next address in
Settings, as it does past a hub that is down. **Settings says so under the box of addresses, as they are
typed**: "Not used: orders.example.com. Plain http is for the restaurant's own network; an address outside it
starts with https://". A screen whose only address is such a one shows the hub as unreachable after the
update that brings this, with that line in Settings to say why.

**A call goes to the address it was sent to, and no further.** The hub sends no call on to another address.
Whatever answers "go there instead" at the hub's address is not the hub: a guest network's sign-in page, a
proxy. Followed, the call would leave for an address nobody typed and the rule above never looked at, in the
clear as likely as not. The app follows no such answer (301, 302, 303, 307, 308): it takes it for a hub that
is not there and asks the next address in Settings. A call that is sent once (a print, a text) goes on to
the next address too, since the hub never had it.

Why the app and not the systems' own switches. The audit asked for Android's cleartext to be scoped to the
private networks in its network security settings. That file cannot say it: it names hosts, never a network,
so "every `10.x` address" has no line there. And neither Android's settings nor Apple's App Transport Security
apply to the app's calls at all: they are made by Dart's own network code, which Flutter starts with plain
http allowed everywhere on every platform. A rule in those files alone would have looked right and held
nothing.

The systems' switches are closed all the same, for the network code that is theirs (a web view, a system
library a package brings):

- **Android:** plain http is off but for the device itself (`res/xml/network_security_config.xml`); the
  manifest no longer says `usesCleartextTraffic`.
- **iOS and macOS:** `NSAllowsArbitraryLoads` is gone and `NSAllowsLocalNetworking` stays. Both say why they
  ask for the local network (`NSLocalNetworkUsageDescription`): "The POS finds and reaches the restaurant's
  hub, its printers and its phones on this network." The one kind of service the app looks for there is
  named (`NSBonjourServices`: a POS hub).

**A hub that is found is shown, not trusted.** A terminal's Settings look for hubs on the network, and ask
the network's name service for a hub by name (`finding-hubs.md`). Anything on that network can say it is a
hub, as anything on it can answer plain http, and the router can say where a name is, as it could for a
name typed by hand: the network is the fence, and this adds no way over it. What is found is an address
under the same rule as a typed one (a hub's own network, or it is neither asked nor offered), it is used
only once the person kept it with Save, and before that the app sends it two questions with nothing of the
terminal in them: whether it is a hub (`GET /health`, for one found by its name), and which screens it
hears from.

Not under this rule, because they are not http: a ticket sent to a printer (a connection to the printer's own
port, with nobody's sign-in in it) and the phone (a secure WebSocket to the PBX).

(`lib/local_network.dart`; `test/local_network_test.dart`, `test/platform_settings_test.dart`; CI reads the
built APK's manifest back, the rules for what leaves the device among it.)

## What a backup of the device carries

A terminal holds two secrets: its own key (`screens.md`) and, when it is a phone, the secret of its PBX
extension. It also holds what it has not sent yet (the steps taken on checks, the audit photos) and the last
menu, floor and settings it read. A backup of the device is a copy that somebody else can hold, and another
device can be set up from one. So nothing that opens anything may be in it.

- **Android** lets no backup take anything of the app, not to the owner's Google account and not to another
  device (`android:allowBackup="false"` and the rules beside it in the manifest). The two secrets are in the
  app's settings, which stay on the device.
- **An iPhone or iPad** copies an app's settings and folders to iCloud or to a computer, and an app cannot
  turn the whole of that off. So the two secrets are not in the settings there. They are in the keychain,
  each kept to this device (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`): a backup put onto another
  device does not bring them, and a device set up from this one's backup has to be enrolled like any new
  one. They can be read once the device was unlocked after it started, since a call's push wakes the app
  behind a locked screen. The folder with the steps, the photos and the saved reads is marked for the system
  to leave out of backups (`isExcludedFromBackup`, set on the folder at every launch). Apple calls that mark
  guidance and not a promise, which is why the secrets are not left to it.
- **A Mac** keeps both secrets in the app's settings, and Time Machine copies them with the rest of the Mac.
  Nothing was changed there.

What the backup of an iPhone or iPad still carries is the settings that open nothing: the screen's name, the
hub's addresses and its authority (a certificate), the screen's id and name on the hub's list, the phone's
server and extension, and how the screen is set up. A device set up from such a backup comes up under the
first one's name. Give it its own in Settings before it is used: the name is also what a screen's steps are
stamped with.

**What an installed app holds is moved.** At its first start, a build with the keychain reads each secret
from the settings, writes it to the keychain, reads it back, and only then takes it out of the settings. A
keychain that refuses, does not answer within five seconds, or does not give the same secret back changes
nothing: the secret stays in the settings, the screen works as before, and the next start tries again. The
same holds for a key enrolled or made again later, and for the phone's secret when it is saved. Settings
says which it is under **This screen**: "Its key is in this device's keychain, for this device alone", or
that the keychain did not take the key and a backup of the device carries it.

**What a deleted app leaves is not used.** iOS keeps an app's keychain items when the app is deleted, and the
app put on again could read them. It does not: a secret in the keychain counts only with its enrollment
beside it in the settings (the screen's id, the phone's extension), and the settings went with the app. The
app put on again starts not enrolled, as on any new device, and the next enrollment writes over what was
left. Nothing is taken out of the keychain as the app starts. A start cannot tell a deleted app from settings
that could not be read yet (a device not unlocked since it started), and a key taken out on a wrong guess
would cost a working screen its enrollment. What stays behind is a key that runs out by itself in two weeks
(`screens.md`) and a phone's secret that is good until it is changed on the PBX. No other app can read
either.

**An older build put back on** finds no key and no secret in the settings: the screen is not enrolled until
a manager enrolls it again, and the phone does not register until its secret is typed again in Settings.

**Compiled on demand, checked on a device.** A pull request's CI builds the app for Android only. The
device's side of this (`DeviceKeys` in `ios/Runner/AppDelegate.swift`) is compiled by the apple-build
workflow, every Monday and on demand, and nothing in CI runs it. The tests read that file for what it says
and run the app's side against a pretend keychain. After a change to it, run that workflow on the branch,
and then on an iPad that is enrolled:

1. Put the new build on over the old one (`flutter run -d <the device's id> --release`,
   `developer-mac.md`), without deleting the app first. The screen is still enrolled, and Settings, **This
   screen**, says the key is in this device's keychain.
2. Close the app and open it again. The line is the same and the hub still takes the screen's calls: the key
   was read from the keychain.
3. Where the iPad is a phone, the phone registers as before.
4. The Console app on the Mac, with the iPad chosen in its sidebar, `POS:` in the search field and the
   stream started before the app is opened on the iPad, has no line starting
   `POS: the support folder is not marked`.
5. The settings file, copied off the iPad, has no secret in it. `devicectl` comes with Xcode, and Xcode 27
   has no Devices and Simulators window to download the app's container from. With the iPad on a cable and
   unlocked:

   ```
   xcrun devicectl list devices
   xcrun devicectl device copy from --device <the iPad's identifier> --user mobile \
     --domain-type appDataContainer --domain-identifier org.chinasky.posApp \
     --source Library/Preferences/org.chinasky.posApp.plist --destination ~/Desktop/pos-settings.plist
   plutil -p ~/Desktop/pos-settings.plist | grep -E "screen_key|phone_secret"
   ```

   Nothing printed is a pass. So is `"flutter.phone_secret" => ""` alone: a phone with no secret typed keeps
   the empty value in the settings, and there is nothing in it to move. A `flutter.screen_key` line, or a
   `flutter.phone_secret` with something in it, is a secret still in the file a backup carries. Delete the
   copy afterwards.

(`lib/device_keys.dart`, `lib/settings.dart`, `ios/Runner/AppDelegate.swift`; `test/device_keys_test.dart`,
`test/platform_settings_test.dart`.)
