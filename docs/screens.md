# Screens: each one's own key

Which iPads and Macs the hub takes calls from. Until now the hub took a call from anything on the restaurant's
network: a sign-in said who was at the screen, and the firewall said which networks reach the hub, but a laptop
on the staff Wi-Fi that found the hub's address was as good as a terminal, and could read the open checks or
send a ticket to a printer. Now a manager **enrolls** each screen once, on the screen itself, and the screen is
handed a key of its own, which it sends with every call. A manager sees the list of screens under Location, and
takes a screen's key back from there: a lost iPad is a line on the list, and it is turned away at its next call.

This is the piece of work the security guide left for later ("a key for each *device*", `docs/security.md`,
"What is not asked for yet"). It closes the reads that had nobody signed in: the open orders, the menu, the
floor, the waitlist and the book, printing, the push relay, customer lookup.

## For a manager

**Enrolling a screen.** On the screen: Settings › Security & sign-in › **This screen** › **Enroll**, and type
your PIN. The hub hands the screen a key, the card says "Enrolled as *name* by *you* today", and from then on
every call this screen makes carries the key. A screen is enrolled under its device name (the one at the top of
Settings), so give it its name and save before enrolling. Enrolling a screen a second time (the app was put on
afresh, or the key is in doubt) is the same button: the old key is taken back as the new one is made.

**The list.** Location › Team & permissions › **Screens**: every screen that was enrolled, who enrolled it and
when, when the hub last heard from it, and which line is the screen you are standing at. Under them, **Heard
from without a key**: the device names the hub hears from that match no enrolled screen. During the change-over
that is every screen not yet enrolled; afterwards it is something to look at.

**Taking a key back.** Tap **Take back** on a screen's line. From its next call on, that screen is turned away
whatever it was doing, and its own Settings say so ("A manager took this key back: enroll again"). The screen
you are standing at has no such button: enroll it again instead, which takes the old key back the same way.

**A key keeps itself.** A screen's key is good for two weeks, and the hub makes it again as the screen is used:
nobody enrolls a screen twice because time passed, and a screen that was switched off for a month is let back
in by its own hub. The card under This screen says until when the key is good. The two weeks are for the
cloud, which has no list of this location's screens and takes a key on its signature alone: a key you took
back is turned away there within two weeks, instead of the years it once ran (below, "Where the list is not").

**The rule: Enrolled screens only.** The switch at the top of the list. Off to start: the hub still takes calls
from every screen, enrolled or not, so a location enrolls its screens one by one, during service, with nothing
interrupted. Turn it on once the list is complete and "Heard from without a key" is empty. From then on a
screen without a key gets "This screen is not enrolled" at sign-in and nothing else, until a manager enrolls
it. The switch is live only on a screen that is enrolled itself, so the hand that turns it on is not the first
turned away by it. A key a manager took back is turned away with the rule on or off: that is what taking it
back is for.

**Encrypted only.** The second switch on the list, on a hub that serves https: a screen's call in plain http is
turned away. Turn it on once every screen says Encrypted under Settings (`docs/tls.md`).

**What is never turned away**: the sign-in with a manager PIN that enrolls a screen (so a new screen gets its
key with the rule on), the hub's own health check, and what comes in through the door with keys of its own
(online orders, texts).

## From the hub's terminal

```
sudo hubctl screens                      # the list, live and revoked, and the rule
sudo hubctl screens revoke <id or name>  # a key taken back, when no manager can get to a screen
sudo hubctl screens rule on|off          # the rule, from the hub
```

The list names each screen by the id its key carries (`s` and ten letters) and by its name; a name that two
live screens share is told apart by the id. `hubctl` itself sends a key with every call it makes to the API:
a short one (ten minutes) the API's own program mints for the terminal, which names no screen. So `hubctl
status`, `hubctl push test` and the rest keep working with the rule on. A hub older than the keys mints none,
and the calls go as they always did.

## How it works

- What the calls under `/screens` answer is written down as types (`backend/src/pos/api/answers/screens.py`),
  and every test that reads one holds it to them (`answers.md`).
- A screen's key is a token like the staff's (`pos.identity.tokens`): the screen's id and name, signed with a
  key made from the hub's secret for this alone (`pos.keys.signing_key`, purpose `screens`;
  `docs/security.md`, "Keys"). Every hub of the location and the cloud take the same keys, since they share
  the secret; a staff token is no screen key and a screen key is no sign-in, since the two are signed with
  different keys from that secret. A key runs two weeks (`SCREEN_TTL`), and is made again as the screen is
  used: a screen is enrolled once, and taken back by hand.
- The hub's list (`enrolled_screen`, migration 6, `pos.identity.screens`) has a row for each enrollment: the
  id, the name, who and when, when the key was taken back and by whom, when the hub last heard from the screen
  (written at most once a minute). The key itself is signed, not stored.
- `ScreenGate` (`pos.api.screens`) meets every call before the routes do. A good key is let through and
  remembered as the call's screen; one the list says was taken back is turned away (401 `screen_revoked`);
  with the rule on, a call with no key, a key the hub did not sign, or a key that ran out where the hub has
  no line for the screen is turned away too (401 `not_enrolled`, `screen_expired`). The answer carries
  `x-pos-enroll: none|unknown|revoked|expired`, and the app reads that header: it forgets a key that was
  taken back and says so at sign-in. Open to all: `/health`, `POST /admin/session`, `POST /screens/enroll`,
  `GET /screens/me`, `/online/push`, `/twilio/...`, and `OPTIONS`; and the web dashboard's page and files
  (`/dashboard`, `docs/web-dashboard.md`), which hold nothing of the restaurant: every call that page makes
  meets this gate, and a browser gets its key the way a screen does.
- The gate makes a live screen's key again on the way through, when the key is in its last week
  (`RENEW_FROM`), has run out, or is longer than two weeks (made before keys ran out): the answer carries the
  new key as `x-pos-screen-renewed`, and the app keeps it (`Settings.renewScreenKey`) and sends it from then
  on. Only where the list has the screen live: a revoked screen's key is never made again, and a hub with no
  line for the screen makes nothing (`GET /screens/me` says `listed: false`). The old key is good until it
  runs out; a screen whose app is older than the header goes on sending it, and is answered with a new one
  each time, said in the log once an hour.
- The rule is the setting `screens` (`enrolled_only`). The gate reads it off the server's loop, on a thread,
  and goes on what it read for two seconds; a change made on this hub holds at once.
- The list is read off the loop too. The gate goes on the list as it was read last for five seconds
  (`REFRESH_SECONDS`) and writes down that a screen called once a minute (`HEARD_EVERY`). While neither is
  due the list has the screen at hand (`at_hand`) and the key is read on the loop; otherwise on a thread,
  so a slow database holds up the call that waits for it and no other.
- In the app the key is kept with the device's other settings (`Settings.screenKey`, as the phone's secret
  is) and sent as `x-pos-screen` by the transport with every call (`lib/api/transport.dart`).

**Where the list is, the list says; where it is not, the key's days say.** The cloud's database is its own,
and a hub restored from a backup made before a screen was enrolled has no line for it. There a key is taken
on its signature alone, until it runs out: the hub knows nothing against it, and nothing for it either, so it
makes no key again. So a key that was taken back is kept out of the location's hubs within seconds (the two
share one database), and out of the cloud within two weeks, the most a key has left. A screen that reaches
only the cloud for longer than that (the location's hubs down for two weeks) is turned away there until it
reaches its own hub again, which makes its key again on the first call. A hub restored from an older backup
has no line for the screens enrolled since: they run out there within two weeks, and are enrolled again. A
stolen key is a stolen screen: take it back, and if two weeks of the cloud are too many, change `POS_SECRET`
at the location and enroll every screen again.

**A hub without a secret** (a laptop running the hub for a look, with neither `POS_SECRET` nor the keys
volume) signs with a key that lasts the process: a screen enrolled there is enrolled until the restart, and
the list says so ("keys do not outlast a restart").

**Changing over.** Hub first: screens that are not rebuilt yet send no key, and with the rule off nothing
changes for them. Rebuild the screens, enroll each (a minute a screen), then turn the rule on. An app with
the key talking to an older hub sends a header the hub ignores. A screen enrolled when a key ran three years
keeps that key until its app is rebuilt with the one that reads `x-pos-screen-renewed`: on its first call
after that the hub makes the key again, and from then on it runs two weeks at a time.

(`pos/identity/screens.py`, `pos/api/screens.py`, `pos/identity/screenctl.py`, `tests/test_screens.py`,
`tests/migrations/test_m006_enrolled_screens.py`, `tests/hub/test_screens.py`; in the app
`lib/enrolled_screens.dart`, `lib/screens/screens_screen.dart`, `test/screen_key_test.dart`,
`test/screens_screen_test.dart`.)
