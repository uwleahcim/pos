# Staff and PINs

Who signs in at a location, what each one's role is, and their PIN. Until 2026-11-24 the staff were one
line in the hub's own file (`POS_STAFF` in `/opt/pos/.env`), changed in the hub's terminal and in force
after `sudo hubctl update`. Now a manager or an owner keeps them in the app, under **Location › Staff and
PINs**, and a change is in force at once, with no restart.

Nothing has to be typed again. The people who sign in today show on the page as they are, each with the
PIN they have.

## The page

Orders screen › **More** › **Location**, a manager's PIN, then **Staff and PINs**. The row itself
says how many people there are and what needs doing ("4 people · all with PINs from the guide, which
anybody can read"). Only a manager or an owner sees the row and opens the page. It is not a power that can
be handed to another role (`roles.md`).

The page lists everybody, each with their role and one line on their PIN: "PIN set by Mike today", "PIN
set in the hub's terminal on Nov 20", "PIN from the hub's terminal" (it came with the hub's own line), or
"PIN from the guide: change it". Your own row says "(you)".

- **Add a person**: a name, a role and a PIN. They sign in with that PIN at once, and take tables at once.
  Tell them the PIN: it is not shown again.
- **Tap a person** to change their name, their role or their PIN. The PIN box left empty keeps the PIN
  they have. A new PIN works at once, and the old one stops.
- **Take off the staff**, at the bottom of a person's box, asks first. They sign in no more, by PIN, tag
  or face, and the hub forgets their tag and their face. What they did (checks, hours, voids, history)
  stays under their name.

A PIN is never shown again once it is saved, to anybody. Somebody who forgot theirs gets a new one from a
manager.

## The rules the hub keeps

- **A PIN is four digits**, since the sign-in pad sends what was typed on the fourth. (So does every box
  that asks for a PIN, while the location keeps **Auto-confirm PINs** on, the switch under the Staff and
  PINs row of Location: `location-settings.md`, "Auto-confirm PINs". Off, a PIN waits for OK.)
- **Nobody else's PIN.** A PIN two people had would sign the wrong one in. The hub refuses it without
  saying whose it is.
- **A name of 1 to 40 characters, and nobody else's**, capitals aside: two people called Amy could not be
  told apart on a table or a ticket. Call the second one "Amy L".
- **The roles are the eight**: server, bartender, host, cashier, kitchen, driver, manager, owner. What
  each may do is under Location › Who may do what (`roles.md`).
- **There is always a manager or an owner.** The last one cannot be taken off the staff or given another
  role: nobody could open Location or approve a void after that.
- **Nobody takes themselves off the staff or changes their own role.** That is for another manager. Your
  own name and PIN are yours to change.
- **Only an owner changes an owner**, takes one off the staff, or makes somebody an owner. Anything else a
  manager and an owner do the same.
- **The first owner**: where nobody is an owner yet, a manager makes the first one, and that can be
  themselves. It is the one change of your own role the hub takes. Open your own row and tap **Owner**.
- **At most 200 people.**

## The first change takes the list over

Until somebody changes the staff in the app, the staff are whoever the hub's own file names: the line
`POS_STAFF`, or the demo staff (Amy, Ben, Mike, Holly) where there is no line. The page says which. (The
demo staff sign in with the guide's PINs on a demo hub only: "The demo PINs" below.)

The first change made in the app (or with `hubctl staff pin`, below) moves the whole list into the app as
it stands, everybody with the PIN they have. From then on:

- The app's list is the staff. `POS_STAFF` in `/opt/pos/.env` is not read any more, and editing it changes
  nothing. The line can be deleted. The hub's log and `sudo hubctl staff` both say so while it is there.
- Everybody keeps their id (`s1`, `s2`, ...), so tables, hours and history stay theirs. Somebody new gets
  the next number. An id is never used twice.

## The demo PINs

The demo staff's PINs (Amy 1111, Ben 2222, Mike 9999, Holly 3333) are printed in this repository's guides.
On a hub that named no staff of its own, anybody who had read them was a manager. So since 2026-11-30 **a
hub takes those four PINs only when it was told it is a demo**:

    echo POS_DEMO=1 | sudo tee -a /opt/pos/.env      # a bench, a show, a developer's hub; never a restaurant
    sudo hubctl update

On every other hub:

- **The people stay, their guide PINs stop.** Amy, Ben, Mike and Holly are still on the staff, with their
  tables, hours and history; a person whose only PIN is the guide's simply has no PIN until they are given
  one. That goes for a list kept in the app too: whoever was never given a PIN of their own is in it as
  "No PIN of their own yet: cannot sign in", and the page and Location's row say how many.
- **The pad says why.** A guide PIN typed while somebody is still in that state answers "That PIN is from
  the guide, and this hub does not take those", with what to do, where "Wrong PIN" would send a whole staff
  looking for a typing mistake.
- **Nobody is given one of the four as a new PIN** either, in the app or at the hub's terminal: "That PIN
  is printed in the guide, where anybody can read it. Pick another."
- **The way in** is the one for a manager who forgot their PIN (next section): at the hub,
  `sudo hubctl staff pin Mike`, a new PIN typed twice, and it works within a minute. That manager then
  gives the others theirs under Location › Staff and PINs. `sudo hubctl staff` lists who has no PIN yet.
- **Before updating a hub whose staff still use the guide's PINs**, give everybody a PIN of their own in
  the app first (the managers first). Then the update changes nothing for anybody.
- **From the hub's first moment.** A hub that starts while its database cannot be reached starts with the
  guide's PINs barred all the same, and reads the staff list as soon as the database answers, whoever is
  or is not on it. (It used to take the guide's PINs until it had read the list, and with an empty list it
  never read it again.)

A hub installed from now on never has the demo staff at all: `bootstrap.sh` asks for the owner's name and
PIN (or makes a PIN and shows it once) and writes that one person into the hub's own file. The owner adds
everybody else in the app.

(`pos.identity.staff.demo_allowed`, `pos.identity.staff_list.StaffList.in_force`;
`tests/identity/test_demo_pins.py`.)

## If no manager can sign in

Somebody who forgot their PIN gets a new one from any manager or owner. When no manager or owner can sign
in any more, the hub's terminal is the way back in:

1. `sudo hubctl staff` lists everybody: id, name, role and where their PIN is from. It never shows a PIN.
2. `sudo hubctl staff pin Mike` (a name, or an id such as `s3`) asks for the new PIN twice, without
   showing it. It works within a minute, with no restart, and the old one stops.

The same rules hold there: four digits, and nobody else's. Whoever can run this is root on the hub, so
this adds no way in that was not there. It is said in the list who set a PIN this way ("PIN set in the
hub's terminal").

## What stops when somebody leaves

- Their PIN, tag and face sign nobody in, from the moment of the change on this hub.
- A back-office session they had open (Location, the menu editor, reports) ends at once, and so does an
  approval they gave that was not used yet. The same holds for somebody whose role was changed: what they
  opened as a manager closes. (A manager made an owner, or an owner made a manager, goes on: the two may
  do the same.)
- A floor screen they are signed in on right now stays as it is until they sign out or the screen locks.
  What they do there is recorded under their name as before.

## Where it is kept

- **In the hub's database** (table `staff_member`), so a location's second hub has the same staff. A
  change made on one hub is in force there at once, and the other hub finds it within a minute. (The cloud
  copy comes with the cloud slice, as for the location's settings.)
- **A PIN is kept as a salted hash**, never as typed, and no call of the hub gives a PIN, a hash or a
  salt back. The hub's log says who was added, changed or taken off and by whom, never a PIN.
- **What that protects, honestly**: nobody reads a PIN off a screen, a log or a backup's text. But a PIN
  is four digits, so somebody who has a copy of the database can try all ten thousand against a hash in a
  moment. Treat a backup of the hub as you would the list of PINs itself. (The line in `/opt/pos/.env`
  held them in the clear.)
- **Not on the screens.** A terminal sends what the manager typed to the hub once and forgets it. The
  list of names and roles each device keeps for seating (`table-servers.md`) has no PINs in it.

## Good to know

- **The hub has to answer.** The staff are changed on the hub, so while no hub answers the page says so
  and nothing is changed. Signing in with a PIN needs the hub too, as before.
- **A location's standby hub** takes no change: the staff are changed on the hub in charge, and the
  standby has them within a minute.
- **An app newer than its hub** says on the row "This hub is older than the staff kept in the app: update
  it (sudo hubctl update)", and the staff stay as the hub's file has them until then.
- **A hub newer than an app** changes nothing for that app: it signs in as before, with whatever PINs are
  in force.
- Wrong PINs lock the pad: see "Wrong PINs" below.

## A keyboard at the sign-in pad

The owner, 2026-12-01: "allow using keyboard and/or other input device to enter pin on the login screen".
Before, the pad took taps and clicks only.

A PIN is typed as it is tapped, on anything that types like a keyboard: a Mac's own, one plugged into or
paired with an iPad or the Galaxy tablet, a number pad on a cable. Keys and taps make one PIN between them.

| Key | What it does |
|---|---|
| **0** to **9**, on the row over the letters or on the number pad | the digit, as the pad's own key |
| **Backspace**, **Delete** | one digit back |
| **Escape**, and **Clear** on an Apple number pad | all of them back |
| **Enter**, on either side | **OK**, where the pad has one and four digits wait for it |

- **Nothing is clicked first.** The pad hears the keys wherever the keyboard's focus is, the moment it is
  on the screen: the sign-in screen, the pad over a locked screen (`idle-lock.md`), and the pad taking a PIN
  for the time clock.
- **The fourth digit signs in**, or waits for OK where the location has **Auto-confirm PINs** off
  (`location-settings.md`). There, Enter is OK. With auto-confirm on Enter is nothing of the pad's: it is
  left to whatever has the keyboard's focus, as before, and so is Enter while fewer than four digits stand.
- **Enter that sends the PIN presses nothing else.** A button clicked last keeps the keyboard's focus
  (`TapTakesFocus`), and would be pressed again by Enter; the key the pad used is kept from it.
- **A key held down counts once.** A digit with Command, Control or Alt is a shortcut and no digit. Shift is
  left alone: some keyboards want it for their digits, and then what the key types is what counts.
- **Not the pad's:** keys typed while another screen or a dialog lies over the pad (the device's Settings,
  "That PIN is from the guide"), while the time clock's card is in the pad's place, while a text box has
  the keyboard, and once somebody is signed in.
- **A badge reader types too**, far faster than fingers (`face-signin.md`, Tags). Four keys in a row at
  its pace are a tag: the digits it has typed into the pad by then are taken out again, the rest never get
  in, and the tag signs its owner in as ever. A badge is never a wrong PIN. (Somebody who has typed part of
  a PIN and then holds a badge to the reader may have the two sent as one wrong PIN before the reader is
  told apart: the badge signs them in all the same.)
- **A device that types digits slowly** (a reader set to more than 60 ms between its keys) cannot be told
  from a person, here or anywhere: its first four digits are sent as a PIN. Such a reader does not sign
  anybody in by tag either; set it to type at its full speed.

The boxes that ask for a PIN elsewhere (a manager's approval, the back office, the time clock from inside
the POS) are text boxes that have the keyboard from the moment they open, so they took a keyboard already.
One thing changed in them: with auto-confirm on, Enter on fewer than four digits sends nothing. It used to
send them, and half a PIN counted as a wrong one.

In the app: `padKeyOf` (`lib/screens/pad_keys.dart`) says what a key is to the pad; `SignInScreen` hears
every key through a `HardwareKeyboard` handler and tells a reader by its own `BurstDetector`.
`apps/pos_app/test/pin_keyboard_test.dart`.

## Wrong PINs

A PIN is four digits, so what keeps it is how few guesses anybody gets. The hub counts a wrong PIN three
ways, at every place a PIN is typed (sign-in, the time clock, a manager's approval, the back office, points
by hand):

| Counted for | Locks after | For | A right PIN starts it again |
|---|---|---|---|
| the **device** (the name the screen gives itself) | 5 within a minute | 1 minute | yes |
| the **address** the call came from on the network | 20 within 10 minutes | 1 minute, then 2, 4, 8 and 15 | no |
| **everybody** together | 40 within 10 minutes | half a minute, then 1, 2, 4, 8 and 10 | no |

- **Why three.** A screen picks its own name, so a lock by the name alone is no lock: a program that gave
  a new name every four tries could walk through all ten thousand PINs in minutes. It cannot pick the
  address the hub sees it at, and whoever has many addresses is counted with everybody.
- **What the staff see** is what they saw before: "locked, try again in a minute" on the pad. One person
  mistyping at one screen only ever locks that screen. The address lock takes four screens' worth of
  mistakes within ten minutes, and the lock on everybody twice that.
- **A lock that doubles** goes back to its shortest after an hour without another. A try while locked is
  not counted and does not make the lock longer. It stays at its longest however long somebody keeps at
  it: the doubling itself stops after thirty times. (Some thousand locks in a row, most of a day of
  leaning on one pad's name, used to end in an error inside the hub that left every pad saying "busy" until the hub
  was started again.)
- **A tag** is counted the same three ways with the same numbers, apart from the PINs. A badge's number
  is no secret (a phone held to a badge reads it, and the badges of one box are numbered one after the
  other), and the hub takes whatever number a caller sends. Wrong tags lock tags and wrong PINs lock
  PINs: whoever locks the one for everybody has not locked the staff out of the other. The reader then
  says "Too many tries. Wait a minute."
- **A face** is not weighed against these: nobody guesses one.
- **What it does not do.** It slows guessing down to a few dozen tries an hour; it does not make four
  digits a secret from somebody who can sit on the restaurant's network for days, or who watches a PIN
  being typed. Whoever can reach the hub can also lock everybody's pad for a while by sending wrong PINs.
- **A hub that sees one address for every screen** (Docker Desktop on a Mac, a proxy in front of the hub)
  counts the whole restaurant as one address: twenty wrong PINs in ten minutes lock every pad for a
  minute. The hub as `bootstrap.sh` installs it sees each screen at its own address.

(`pos/identity/lockout.py`; `tests/identity/test_pin_lockout.py`.)

## Not built

- A person changing their own PIN at the sign-in pad. A manager does it.
- Bringing back somebody who was taken off. Add them again: they get a new id, and what they did before
  stays under the old one, with the same name.
- PINs longer than four digits.
- Signing somebody out of a floor screen the moment they are taken off the staff.
- A list of who changed what on the staff, in the app. The hub's log has it (`hubctl logs api`, lines that
  start `staff:`), and each person's line says who last set their PIN.
- Pay rates, phone numbers, schedules: a person here is a name, a role and a PIN.

## For developers

- Hub: `pos/identity/staff_list.py` is the list and its rules (`StaffList.add`, `change`, `remove`,
  `may`, `in_force`; `Refused` carries a code and words that never repeat a PIN). `StaffStore` keeps it in
  memory, `PgStaffStore` in `staff_member`; a take-over writes the hub's own people and the change in one
  transaction. `by=None` is the hub's terminal.
- `pos/api/staff.py`: `GET` and `POST /hub/staff`, `PUT` and `DELETE /hub/staff/{id}`, a manager's or an
  owner's token only. `use_staff(app)` puts the list in force by changing the one `Directory` every other
  module reads (`Directory.use`), and forgets the tag and face of whoever is gone. `watch_staff` looks
  every 60 seconds whether the stored list changed under this hub (`StaffList.mark`).
- What the four calls answer is written down as types (`pos/api/answers/staff.py`: `StaffListNow`, and
  `StaffAdded` for the one that says who was added), with what a sign-in, an approval and a back-office
  session answer, and every test that reads one holds it to them (`answers.md`).
- Refusals: 422 `bad_value`; 409 `pin_taken`, `name_taken`, `last_manager`, `yourself`, `full`; 403
  `owner_only`, `not_allowed`; 404 `unknown_staff`; 503 `read_only` on a standby.
- Tokens: `Tokens.still` asks the directory whether a grant's holder is still on the staff in the role
  the grant names (a manager's and an owner's count as one), so sessions and approvals end with the person
  (`pos/identity/tokens.py`, `create_app`).
- Terminal: `infra/hub/hubctl staff` runs `python -m pos.identity.staffctl` in the API's container, the
  new PIN on standard input and never on the command line. CI's "hub's services together" step sets a PIN
  this way on the real services and waits for the API to take it.
- App: `lib/staff_list.dart` (`StaffList`, `StaffPerson`, the words of a PIN's line),
  `lib/screens/staff_screen.dart` (`StaffScreen`, `StaffPersonDialog`), the row in
  `lib/screens/location_settings/view.dart` (what it opens: `staff.dart` beside it), the four calls in
  `lib/api/staff.dart`.
- Tests: `backend/tests/identity/test_staff_list.py`, `backend/tests/test_staff_api.py`,
  `backend/tests/identity/test_staffctl.py`, `apps/pos_app/test/staff_screen_test.dart`.
