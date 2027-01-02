# The web dashboard

One page, in any browser on the restaurant's network, that shows how the night and the hub stand and changes
the location's everyday settings. Nothing is installed: a manager types the hub's address with `/dashboard`
after it, types a PIN, and is looking at the night. It is made for the office computer and for the phone in a
manager's pocket alike, and it is the same page on both.

```
http://<the hub's address>:8000/dashboard
```

It is part of the hub (the page and its files come with `hubctl update`), it asks the hub with the same calls
the screens use, and it works on a hub with no internet. It is answered **on the restaurant's network only**:
nothing here opens the hub to the outside (below, "What is not in it").

## For a manager

### Signing in

Type a **manager's or an owner's PIN**. Nobody else opens the dashboard, whatever the roles table hands out: it
is the power that opens the location's settings, which is never handed out (`docs/roles.md`). A server's PIN
gets "Only a manager or an owner opens the dashboard".

- **A PIN is good for an hour.** When the hour is over the page keeps the figures it has, says so in the top
  bar ("The hour of this PIN is over. Type a PIN to read on.") and offers **Type a PIN**: nothing is thrown
  away, and a change that waited for Save still waits. The page says it by its own clock, at its next
  reading (within 20 seconds): once the hour is over it asks the hub nothing more, so the hub cannot.
- **Closing the tab signs you out.** The sign-in lives in that one tab. **Sign out**, at the top right, does
  the same and asks first when a change is not saved.
- **Where "Enrolled screens only" is on** (`docs/screens.md`), a browser is a screen like any other: after the
  PIN the page offers **Add this browser as a screen**, under a name of letters and digits (`officepc`). From
  then on the browser keeps its key, and it is a line under Location › Screens (and under System here), where
  its key can be taken back. On such a hub the PIN waits for **OK**, since a browser without a key may not ask
  how PINs are confirmed.
- **Where "Encrypted calls only" is on** (`docs/tls.md`), the plain address still shows the page, and the page
  says where to go: `https://<the hub's address>:8443/dashboard`. The browser warns once about the hub's own
  certificate, as it does for any device that signs its own.

### The four parts

The rail on the left (the bar at the bottom of a phone) holds four parts. The top bar names the part, says
who is signed in, and is where trouble is said: it turns red and names the worst thing ("5 papers have not
come out at Sushi, and 2 more"). While the hub does not answer it says so, and of when the figures on the
page are ("The hub is not answering: figures of 7:41 PM"); over a part that was opened since and has no
figures yet it says only "The hub is not answering". Nothing drops into the page while you read it.

**Now** is the night as it stands, read again every 20 seconds while the tab is in front:

- **Net sales so far**, and the pace against the same weekday last week ("5.0% behind last Thursday at this
  time"). The pace is the app's (`docs/today.md`): the dishes rung in by this time of day on both days, before
  comps and tax, and the line under the bar names both figures, because net sales is after comps and is not
  the same figure. The bar runs to the whole of that day last week; the mark is where it stood by this time.
- Four figures: checks, guests, what each check came to, and the open checks with what is not paid yet.
- **Needs somebody**: what the hub says is wrong or waiting, worst first, each with where to go about it
  (papers that did not come out of a printer, online orders not coming in or waiting to be put on the POS,
  dishes never sent to the kitchen, checks still open from an earlier day, the desk phones not connected, a
  screen that went quiet, what is sold out, and how many open checks nobody has touched for three days, which
  are on none of the page's lists: `left-open.md`). None of it is the page's own opinion of the restaurant.
  The papers are counted from the newest fifty the hub hands over. Where the hub's log holds more than
  those, the line says "50 or more papers have not come out" and names one of them, since the oldest may
  not be among them; System's Printers card says how many wait at each printer ("200 or more papers wait"
  from two hundred on). Why a printer does not print is said as the app says it ("The printer refused the
  connection"), here and under System.
- **Today hour by hour**, beside last week's same day, as a chart or as a table.
- **Open checks** of the last three days, oldest first.
- **Kitchen is busy**: the minutes added to every quote. One tap, and it acts at once (it is the rush button
  of the app).
- **Sold out**: the 86 board, with **Bring back** on each line.
- **Came off the checks** (voids, comps, discounts), **On the clock**, **Online orders**.

**Sales** is one day in full, any day: the six figures of the day's report, the day hour by hour, where the
orders came from, sales by category, what each person rang in, how it was paid, and what came off. The
arrows step a day; Today, Yesterday and A week ago are one tap each. The figures are the hub's
own (`docs/day-report.md`): the dashboard adds nothing up by itself. A day is the restaurant's day, from 4 AM
to 4 AM, and which day is running is the hub's to say: at one in the morning Today is still the evening that
is ending, Yesterday is the evening before it and A week ago the same weekday a week earlier, whatever date
the phone shows and whatever time zone it is in. The day box shows the date of the day on the page.

**System** is whether everything the restaurant runs on is working: the hub (that it answers, whether it is
the main hub or the standby, how many screens follow it, its encryption and the two rules for screens),
every **printer** with **Test print**, the **papers that did not come out** with **Print
again**, the **screens** and when each was last heard from, **what the hub reaches** (online orders, the way
in from outside, the desk phones, texts, deliveries, maps, push), and the **keys**. Of a key the page says
*set* or *not set* and nothing else. It never shows one, and none is typed here: keys are set in the app
(`docs/hub-keys.md`).

**Settings** holds the location's everyday settings, under the headings the app's Location screen uses:

| Heading | Pages |
|---|---|
| Team & permissions | Auto-confirm PINs |
| Dining & floor | Guests and seats, Courses, Table timers |
| Takeout & delivery | Quote times, To-go question |
| Kitchen, voids & food cost | Kitchen screens, Kitchen notes, Voids, Rounding to the cent, Waste reasons |
| Printers, tickets & bills | Restaurant details, Kitchen tickets |
| Loyalty, clock & phones | Time clock |
| Keys & connections | Links and maps in texts |

They save the way the app's settings do (`docs/location-settings.md`): **everything waits for Save.** The bar
comes up at the bottom with the first change, says "Changes not saved" on the left (or what is wrong, in
red) and has **Save** on the right. Leaving a page with a change asks "Leave without saving?", with **Keep
editing** and **Discard changes**. A setting that somebody changed on another screen while the page was open
is shown again with a line saying so, never under a change that is waiting. What is switched off goes pale
and stays where it is.

**Picking a page moves nothing but the page.** Where the list and the page are beside each other (from a
tablet's width up), they are two panels that each scroll by themselves, and the window does not scroll at
all: the list stays exactly where it was scrolled to, and the page's panel keeps what it shows until the hub
has answered about the page that was picked, so it changes once and is never seen empty. A page that was
picked starts at its top; a page that was saved stays where it was scrolled to. On a phone the list is a
screen of its own, and going back to it brings it back where it stood.

### What is not in it

- **It is not reachable from outside the restaurant.** The owner chose the restaurant's network only. The
  hub's one way in from the internet is the push door (`docs/online-orders.md`, "The door"), which answers
  "not found" for the dashboard's address, and a test and CI hold that. Opening it through the tunnel is a
  separate piece of work with its own decision.
- **The big editors stay in the app**: the menu, the floor plan, the staff and their PINs, who may do what,
  the printers and the print layouts, the screens' list (it is read here, and changed there), the keys.
- **Reports over many days** stay in the app (`docs/sales-report.md`). Sales here is one day at a time.
- **It reads every 20 seconds**; it does not follow the hub's change feed as the screens do.

## The charts

Two days side by side are columns that share one axis and start at zero; a list of sizes is ranked bars; the
parts of a whole are one segmented bar with its legend. Every chart has a **table** of the same figures one
tap away, a legend where there is more than one series, and a tooltip that only repeats what the table says.
Text is never in a series color. The four series colors (indigo, orange, green, amber; a second set for the
dark look) were checked with a validator for color-blind readers on both backgrounds, and status colors
(amber and red for trouble) are never used for a series.

## For developers

- **Where it is.** `backend/src/pos/api/web/`: `index.html`, `dashboard.css`, `icon.svg` and ES modules
  (`app.js` the frame; `now.js`, `sales.js`, `system.js`, `settings.js` the parts; `pages.js` the settings
  pages and `fields.js` their controls; `hub.js` the calls; `signin.js`, `charts.js`, `cards.js`, `dom.js`,
  `words.js`). No build step, no dependency, no framework: the browser runs the files as they are.
- **How it is served.** `pos/api/dashboard.py` (`add_dashboard`): `GET /dashboard` and
  `GET /dashboard/{name}`. The files are read once when the hub starts, so a changed file needs the hub
  restarted. They are open under both rules of the gate (`pos/api/screens.py`: `OPEN`, `OPEN_UNDER`,
  `PLAIN_OPEN`), because they hold nothing of the restaurant; every call the page makes meets the gate.
- **It adds no call that answers JSON.** The page uses the screens' calls under `POST /admin/session` with
  `power: settings`. A new card reads an existing call; if it needs a new one, that call goes into its own
  part's module like any other.
- **One language with the app.** What the hub keeps of a printer's trouble is what the network said
  ("[Errno 111] Connection refused"). The page says it through `printerTrouble` (`words.js`), which has the
  app's words for each trouble the app has words for (`printerTrouble`, `apps/pos_app/lib/print_log.dart`);
  a test holds the two lists together. A trouble neither knows is shown as the hub kept it, as in the app.
  A count is said as a count only when the hub handed over all there is: `GET /print/log` says with `next`
  that its log holds more, and `GET /print/jobs` lists two hundred jobs at most (`LISTED`, `system.js`); the
  line then says "or more" (`needsOf` in `now.js`, `printerStates` in `system.js`). System asks for the jobs
  that wait (`status=queued`, `status=leased`) and not for the jobs of any kind: of those the hub lists the
  newest, which on a busy night are papers that printed, and a printer whose papers have waited since
  before them would read "Ready".
- **The policy sent with every file** allows scripts, styles and pictures from the hub alone and calls to the
  hub alone. So: no script or style written into the page, no `style` attribute, no `innerHTML`, no address
  of another server. Elements are made with `h()` (`dom.js`), which only ever sets text.
- **What the tests hold** (`backend/tests/test_dashboard.py`): the headers; that an unknown name is not
  found; that the page comes under "Enrolled screens only" and in plain http under "Encrypted calls only"
  while the data stays refused; that the files name no other server and run nothing inline; that the page
  says by itself when the hour of a PIN is over; that Sales takes the day that is running from the hub and
  makes none out of the browser's clock; that every file named is served and no script is left over; that
  **every call a script makes is a call of the hub**, and every settings page a setting the hub reads and
  saves; that no script reads any part of a key; that the push door passes nothing of it on. CI's
  image job asks the built image for the page.
- **Which day it is.** `sales.js` asks `GET /reports/day` without a day for the running day and keeps what
  the hub answers as today (`day`, with `until_ms`, the moment that day ends). Yesterday and A week ago are
  counted back from that day's name. Once the hub's clock (`hubClock`, `words.js`) is past `until_ms` the
  page no longer knows the day, and asks the hub before it counts back again.
- **Trying it.** `POS_DEMO=1` on a development hub, then `http://localhost:8000/dashboard` and PIN 9999. The
  browser checks (signing in, the Save bar, the two rules) were run by hand with Playwright against such a
  hub; they are not part of CI.
- **How Settings is laid out.** While it is open the body has the class `panes` (`settings.js`), and from
  720 px the style sheet makes the frame as tall as the window, with the list and the page as two scrolling
  panels in it. Nothing of it is stuck to the window (`position: sticky`), because a panel stuck to a window
  that a pick scrolls is a panel that jumps. The script's `BESIDE` is the style sheet's width, and a test
  holds the two together.
- **Adding a settings page**: an entry in `pages.js` (`key`, `title`, `about`, `draw`, `check`, `out`) under
  its heading in `GROUPS`, with the app's own wording for the same setting. `out` sends the setting whole.
