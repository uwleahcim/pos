# The screens' calls, encrypted

How a screen's calls to the hub are encrypted on the restaurant's own network. Until now the hub answered
plain http there, and every call carried who was signed in, the screen's key and the orders behind them:
anybody on the same Wi-Fi who listened could read the open checks, a manager's PIN as it was typed, and the
sign-in tokens, and use them. This was the last big item of the review's security list (docs/security.md,
"Plain http").

The hub now answers **https** too, on port **8443**, beside plain http on 8000. A screen with this app reaches
it that way by itself, and once every screen does, a manager turns plain http away.

## For a manager

**Nothing to do at a screen.** After `sudo hubctl update` on the hub and the app on a screen updated, the
screen asks the hub once for the location's authority (below) and from then on reaches the hub encrypted.
Settings › Security & sign-in › **Encrypted** says so, with the first part of the authority's fingerprint.

**Check it once.** On the hub, `sudo hubctl tls` shows the authority's fingerprint in full. It should begin
with the same pairs of letters Settings shows on a screen. If it does not, something on the network answered in
the hub's place when that screen first asked: tap **Forget** on that screen's Encrypted line, and look again.

**Then turn plain http away.** Location › Team & permissions › Screens › **Encrypted only**. From then on a
screen whose app is older than this is turned away ("This hub takes calls over https only"), and nothing that
carries a PIN, a sign-in or an order crosses the network in the clear. The switch is live only on a screen that
reaches the hub encrypted itself, so the hand that turns it on is not the first turned away by it. From the
hub: `sudo hubctl tls rule on` (and `off`).

What plain http still reaches with the rule on: the hub's health check, and the two questions a screen asks
before it can speak https at all (`GET /screens/tls`, `GET /screens/me`), and the web dashboard's page and
files, so that the page can say which address to open instead (`docs/web-dashboard.md`; no PIN and no figure
is in them, and its sign-in is refused in the clear like any other). The online orders' door and Twilio
come from the hub's own network and are not screens; `hubctl` sends the terminal's own key and is let through.

## How it works

**One authority for the location, made from the hub's secret.** A hub has no name on the internet, so no company
vouches for its certificate. Each location has an authority of its own instead: a key derived from the hub's
secret (`POS_SECRET`, or the hub's own file where it has none; purpose `tls`, as the keys that sign sign-ins
and screens' keys are, docs/security.md, "Keys"), and a certificate signed with it with fixed dates and a
deterministic signature. So **every hub of a location makes the very same authority**, byte for byte, with
nothing copied between them: a screen that trusts hub 1 trusts hub 2 as it takes over (`infra/hub/FAILOVER.md`
already gives both hubs the same secret). Another location's hubs make another. A hub with neither secret (a
laptop) has no authority, serves plain http alone, and says so in its log.

**Each hub has its own certificate** under that authority, with a key of its own that never leaves the hub
(`/keys/tls`, in the `pos-keys` volume, which no backup holds). It names what the screens reach the hub by:
the hub's name and `<name>.local`, its IPv4 addresses, and `localhost`. `hubctl update` writes those into the
hub's file (`POS_TLS_NAMES`), and the hub makes its certificate again at the start that sees them change, in
its last month (it runs 397 days), and when the authority changed. Once a day the running hub looks again and
loads a new certificate without a restart.

**One process, two ports.** `python -m pos.serve` (the image's command now) builds the hub once and serves it
on 8000 and on 8443: the same print jobs, change feed and lockouts behind both. A stop signal stops both, and
the hub lets go of the database once both are done. The firewall's rule (`hubctl firewall`) holds for both
ports.

**A screen trusts the authority and nothing else.** It takes the authority from its hub once: from
`GET /screens/me` (asked by the app by itself once a call got through, and whenever Settings opens), or from
the answer to an enrollment. From then on every call to an address of the restaurant's own network (the rule
of docs/security.md, "Plain http") goes over https, to the same host on the hub's https port, through a client
that trusts **that authority alone**: not the system's list of authorities, not whatever a guest network's
sign-in page shows. A certificate it did not sign, or signed for another address, is turned away, nothing of
the call is sent, and the screen goes on to its next address, as it does past a hub that is down; Settings says
which address it did not trust. Nothing falls back to plain http. An address out on the internet (the cloud) is
reached with the system's own trust, as before. The addresses in Settings are not changed: the screen still
names the hub `http://172.19.1.179:8000`, and reaches it at `https://172.19.1.179:8443`.

**The first time is taken on trust.** The authority comes over plain http, once. Whoever answered in the hub's
place at that moment could hand a screen an authority of their own: that is what the fingerprint check above
is for, and why a held authority is never replaced by what a hub says later. A screen whose authority no longer
opens the hub's certificate (the location's secret was changed: every screen is enrolled again then anyway)
says so under Encrypted; **Forget** takes it off the screen, which then takes the hub's afresh.

**A device with a wrong date.** The hub's certificate is good from an hour before the hub made it, for 397
days. A device that believes it is another year (a tablet whose battery ran flat, a date set by hand) finds it
"not yet valid" or "expired", turns it away like any certificate it cannot trust, and is cut off from the hub:
nobody signs in, nothing is sent. The certificate is the hub's all the same, so the screen says what it found
and not that the certificate is somebody else's: every message reads **This device's date or time looks
wrong**, and so does the cloud's card, which says first to set the date and time (`offline-runbook.md`);
under Encrypted, Settings names the date and time the device has ("Jan 1, 2001 9:05 AM") and says to set
it, and says nothing of Forget, which would cure nothing here. Set the clock and the next call goes through by
itself. If the date it names is right, the hub's own date was off when it made its certificate
(`sudo hubctl tls` shows its days).

How the screen tells the two apart (`datedOut` in `lib/hub_tls.dart`): by the system's words for the failed
handshake where the system says why ("certificate is not yet valid", "certificate has expired"; and a system
that names another fault, such as no known issuer, is believed: whose certificate it is comes before its
dates). A Mac, an iPad and an iPhone ask Apple's own check, which answers yes or no and not why. There the
screen reads the dates of the certificate it was handed as turned away, and compares them with its own clock.
It never lets that certificate through for having looked at it. `test/device_date_test.dart` makes the
handshake for real, with a certificate that ran out and one that is not yet good; the reading of the dates is
tested on the certificate a real handshake hands over, but NOT on an Apple device (none runs the tests).

**The screen closes an idle connection, never the hub.** The hub keeps a connection nobody calls on for 75
seconds (`KEEP_ALIVE` in `pos.serve`) and says so with every answer (`Keep-Alive: timeout=75`). The app keeps
its connections 15 seconds less than the hub says, so a tap up to a minute after the last one goes out on a
connection that is open already, with nothing to set up first; from a hub that says nothing it lets go after 3
seconds (`keptFor` and `idleFor` in `hub_tls.dart`). An app older than that keeps one for 15 seconds, the
system's own. When the hub closed first, after uvicorn's own 5 seconds, a screen on https did not learn of
it: its next call went out on the connection the hub had let go of and was never answered, and the screen
said "no backend answers" after its two seconds. Every call that came more than five seconds after the one
before it failed that way, from the day the screens went over to https until 2026-12-10. Either side's change
is enough by itself: an updated hub cures screens that are not updated yet.

**A few connections are kept warm.** Every 45 seconds the app sends four small calls at once (`GET /health`;
`keepWarm` in `lib/api/transport.dart`), so four connections to the hub stay open however long nobody taps,
and opening a table after a long pause waits for no connection to be made. The calls are a help and no more:
a hub that does not answer one is not said to be away for it.

## A damaged certificate or key

The hub keeps two small files for https: its certificate (`hub.pem`) and the key that goes with it
(`hub.key`). A hub that loses its power in the seconds it writes them (the first start with https, an address
that changed, the yearly renewal) could come back with one of them empty or cut short, or with the new key
beside the old certificate. Until 2026-12-25 it then stopped at every start, plain http with it: the whole
restaurant down until somebody took the files away by hand.

**What the hub does now.** At every start, and once a day as it runs, it opens the two files the very way
its server will. When they do not open together it makes both again and goes on, and its log says so
("made the hub's certificate (it does not open with the key on file)"). Each file is written whole: on the
disk first, then in its place, so a power cut leaves the old file or the new one and never a part.

**What a screen sees: nothing.** A screen trusts the location's authority, not the hub's own certificate
(above), and the authority is made from the hub's secret, which this does not touch. The new certificate is
signed by the same authority, so every screen goes on as it was: nothing to tap, nothing to trust again, the
fingerprint in Settings and in `sudo hubctl tls` stays the same. It is what already happens each year when
the certificate is renewed.

**If even that fails** (the certificate cannot be made or opened for a reason nobody thought of), the hub
starts all the same and answers plain http only, and its log has a line that begins "tls: the hub's
certificate could not be" and ends "plain http only", with the reason. `hubctl` and the health check reach
it then. A screen that already holds the authority does not fall back to plain http (above: nothing does),
so it says no hub answers until https is back: read the hub's log. The look the running hub takes once a
day is held the same way: a day it goes wrong leaves the certificate in force, and the next day looks again.

Three rules for whoever changes this later:

- **Nothing about https may keep the plain port from opening.** Whatever `pos.serve` does for https before
  the plain server starts stands inside `_certificate`, which gives back nothing instead of raising. The
  one place that catches everything is `_looked`, for the start and for the daily look alike.
- **What `hub_tls` gives back, a server can open.** A pair on file is kept only when `HubTls.context()`
  builds with it; looking whether a file is there is not enough.
- **Whatever is written into `/keys/tls` goes through `pos.files.write_whole`,** the key before its
  certificate: a cut between the two leaves a pair that does not open, which the next start makes again.

## From the hub's terminal

```
sudo hubctl tls                 # https, the authority's fingerprint, the certificate's days and names
sudo hubctl tls names           # the names and addresses written again (the hub took another address)
sudo hubctl tls rule on|off     # plain http turned away from the screens, or let through again
```

A name the screens type that the hub cannot know by itself (a name in the router's DNS, an address it hands
out later) goes into `POS_TLS_ALSO` in `/opt/pos/.env`, comma-separated, followed by `sudo hubctl tls names`.

## Changing over

Hub first, as always. A hub with this update answers both, and a screen with an older app goes on in plain http
as before; a screen with this app talking to an older hub is told no authority and stays in plain http too.
Update the screens, look at Settings › Encrypted on each, and turn **Encrypted only** on once they all say
Encrypted.

## What this does not do

- **The printers and the phones.** A ticket goes to a printer's own port as it always did (no sign-in is in
  it), and the phone is a secure WebSocket to the PBX already (docs/security.md, "Plain http").
- **Pinning in the system.** The authority is the app's own, not installed on the iPad: nothing else on the
  device trusts it, and nothing needs a profile.
- **A second authority side by side.** A location whose secret changes has a new authority; its screens are
  enrolled again (docs/screens.md) and forget the old authority by hand.

(`pos/tls.py`, `pos/serve.py`, `pos/api/screens.py` (`GET /screens/tls`, the rule `encrypted_only`);
`tests/test_tls.py`, `tests/test_serve.py`, `tests/test_plain_http.py`, `tests/hub/test_tls.py`; in the app
`lib/hub_tls.dart`, `lib/api/transport.dart` (`_SignedIn`), `test/hub_tls_test.dart`, which also makes a real
connection with a certificate made by the hub's own code.)
