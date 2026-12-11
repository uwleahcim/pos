# A terminal that names itself and finds its hub

The owner, 2026-12-05: "In settings, device name should default to the name of the device. Backend address
should have a method to auto discover hubs on the same network." And 2026-12-11: "for iOS devices it should
be the name as in the settings and similarly for android and macOS", and "is there a way to find hubs on
remote networks automatically?" ("Asking Apple for an iPad's name" and "A hub on another network" below).

A new device used to open on two empty boxes: a name to make up, and an address to copy off the hub
(`http://172.19.1.179:8000`). Now the name box holds the device's own name, and the hubs on the network are
found and shown over the address box. On a new device both boxes are filled when the screen opens, and
Save is the only thing left to press. This page says what the app and the hub do for that, what they cannot
do, and where the code is.

Nothing here keeps anything by itself. Both boxes are kept with Save, as before, and both can be typed in by
hand, as before.

## The device's name

A terminal that has no name yet starts with the device's own in the box (`lib/device_name.dart`), written as
a terminal's name is: its letters and digits, forty at most.

| Device | What its system says | In the box |
|---|---|---|
| A Mac | the name under General › About: "Michael's MacBook Pro" | `MichaelsMacBookPro` |
| An Android tablet or phone | the name under Settings › About: "Front Tablet"; its model when it has none | `FrontTablet`, `SMX710` |
| An iPad, an iPhone | "iPad", "iPhone", whatever it was called | `iPad`, `iPhone` |

**An iPad and an iPhone do not tell an app their real name.** Since iOS 16 the name under General › About
goes only to apps that hold a permission Apple grants on request, app by app. So every iPad says "iPad"
until Apple has granted it to this app: there is no other way to the name that Apple supports. The
restaurant's developer account is the paid one (`developer-mac.md`), which can ask; "Asking Apple for an
iPad's name" below is how, and what changes in the app on the day Apple says yes.

**The name is written as a terminal's name is, on every system:** "Michael's iPad" would be `MichaelsiPad`,
as "Michael's MacBook Pro" is `MichaelsMacBookPro`. A terminal's name is part of the stamp on every step of
every check (`pos.sync.hlc`), where a dash stands between the parts, and both the app and the hub keep it to
letters and digits (`Settings.normalizeDevice`). Keeping the space and the apostrophe would be a change to
that rule on the hub and in the app, not to this page's default.

- **A name a terminal has is never changed.** The device's own name is offered only in the box of a terminal
  that has none. `mac1`, `ipad1` and the others stay what they are.
- **The name is a start, not a rule.** Typing over it works as before, and what was typed is what is kept.
- **A box left empty is kept under the device's own name**, where there is one, instead of the made-up
  `dev4821` of before. A device that says nothing of itself still gets a made-up one.

### Two screens never get one name

The hub tells the screens apart by their names, and every step on a check is stamped with the name of the
screen it was taken on. Two iPads both called `iPad` would be one screen to the hub. So once a hub is found
(below), the app asks it which screens it hears from (`GET /devices`, which needs no sign-in), and a name
one of them has gets the first free number: `iPad2`, then `iPad3`. The line under the box then says "The hub
already has a screen named iPad" in place of its usual words; the line is one line either way, so nothing
moves.

The number goes only into a box that still holds what the app put there, and that nobody is typing in. A
name a person typed is theirs, also when the hub has it already: the app does not argue with it.

**What this does not catch.** The hub knows the screens it has heard from since it last started (every
running app is heard within seconds). A screen that has been switched off since the hub's last restart is
not on that list, so a new device of the same kind could be given its name. When two screens are being set
up at the same moment, both can also get the same number. Either is put right by typing another name on one
of them; a list of names the hub keeps for good would close the gap, and is not built.

### Asking Apple for an iPad's name

Apple's page for the permission is
[`com.apple.developer.device-information.user-assigned-device-name`](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.device-information.user-assigned-device-name)
(read 2026-12-11). It is given to an app in which the name is shown to the person, tells apart several
devices the same people use, serves most of the app's users, is not used to track anybody, and goes to no
other company. The POS is such an app: the name stands at the top of Settings and in the list of screens
(`screens.md`), which marks the screen the manager is standing at, and it goes to the restaurant's own hub
and nowhere else.

**Only the owner of the developer account can ask**, on Apple's form. Nothing in the repository asks.

1. Open [Apple's request form](https://developer.apple.com/contact/request/user-assigned-device-name/)
   signed in with the Apple ID of team N46M58VZD4. The app is `org.chinasky.posApp`.
2. Attach two screenshots taken on an iPad: the POS Settings with the device name box, and Location › Team &
   permissions › Screens.
3. Say what the name is for. Words that are true of this app:

   > Our app is the point-of-sale system of our restaurant. It runs on our own iPads, iPhones and Macs and is
   > not on the App Store. Each device is one terminal, and the terminals work together through a server in
   > the restaurant: an order taken on one shows on the others and on the kitchen's screens. Every terminal
   > has a name. Staff see it in the app's Settings and in the app's list of screens, where a manager finds a
   > device to give it access or take its access back. We want that name to start as the name the device has
   > under Settings › General › About, so that a person recognises their own device in the list instead of
   > seeing several called "iPad". The name is only shown to our staff and used to tell our own devices
   > apart. It is sent only to the restaurant's own server. It is not used for tracking or fingerprinting and
   > is not shared with any third party or SDK.

Apple writes back that it will answer "within a few weeks". A yes is often for apps put on devices from
Xcode ("Development" and "Ad Hoc") and not for the App Store, which is all this app needs today.

**On the day Apple says yes**, two things, in this order:

1. At [developer.apple.com/account](https://developer.apple.com/account), Certificates, Identifiers &
   Profiles, Identifiers, `org.chinasky.posApp`, the tab **Additional Capabilities**: tick **User Assigned
   Device Name** and save.
2. One key is added to `apps/pos_app/ios/Runner/Runner.entitlements`
   (`com.apple.developer.device-information.user-assigned-device-name`, `true`), and the apps are rebuilt.
   Nothing else changes: `askOwnDevice` already reads the name the system gives, and from then on the
   system gives the real one.

**The key is not in the file before that day, on purpose.** Xcode signs the app against what Apple allows
this app, and a key Apple has not allowed stops every build for an iPad or an iPhone ("Provisioning profile
doesn't include the … entitlement"). A Mac needs no such key: it says its name to any app.

## Finding the hub

A terminal's Settings look two ways while they are open: for a hub that says it is on the device's own
network, and for one the network knows by name. The first needs nothing set up and is how most devices find
their hub. The second is for a hub on another network ("A hub on another network" below).

**The hub says it is one.** `avahi-daemon`, the program on the hub's machine that already answers for its
name (`pos-hub1.local`), also announces a service of the kind `_pos-hub._tcp` on the API's port, 8000, with
the hub's name beside it. It reads that from one file, `/etc/avahi/services/pos-hub.service`, which
`bootstrap.sh` writes on a new hub and `hubctl update` writes on every update (`announced` in both). Nothing
is installed for it and no port is opened: avahi and its port (5353/udp, from the restaurant's network) were
there. `hubctl status` says how it stands in a line that starts with `found:`.

**A terminal's Settings look for that kind** while they are open, with the system's own search: Bonjour on
an iPad, an iPhone and a Mac, NSD on Android (`lib/hub_finder.dart`, through the `bonsoir` package). What is
found stands in one line over the address box (`HubsFoundRow`, `lib/screens/hubs_found.dart`):

- **Each hub is a button with its name** (`pos-hub1`). A tap puts its address into the box; a hub whose
  address is in the box is lit, and a tap takes it out again. The buttons are the app's own for a pick of
  several things: lit, no tick.
- **The order in the box is the order a terminal tries them in:** hub, standby hub, cloud. A found hub goes
  after the addresses of the restaurant's network and before the first one out on the internet, and
  `pos-hub1` goes over `pos-hub2` whichever was tapped first.
- **The address is the hub's number, not its name** (`http://172.19.1.179:8000`): a number is reached by
  every device, a `.local` name is not (an older Android device does not know such names). A hub that gives
  no such number is written with its `.local` name, which the device turns into whichever address works:
  the hub's API answers on the older kind of address alone.
- **Typing an address by hand works as before**, and the buttons follow what is typed: an address typed the
  short way (`172.19.1.179:8000`) lights its hub all the same.

**On a terminal that has no address yet, the hubs that are found are written into the box by themselves**,
the first hub over its standby. Only into a box nobody has touched: once a letter is typed there, or the box
is being typed in, nothing more is written. A terminal that keeps an address is only shown what is found;
its box is never written into.

### Nothing moves by itself

`nothing-shifts.md` is the owner's rule, and a search answers a second after the screen is drawn, which is
exactly when a finger is on its way.

- The line is there from the first frame and is one button tall whatever stands in it. While nothing is
  found, a button that cannot be tapped says so in the same place: "Looking for hubs…", then "No hub found"
  once both ways of looking have come back with nothing (five seconds at most), or "Cannot look for hubs
  here" on a device that may not look. Held down, the button says where it looked and what name the network
  would have to know.
- A button keeps its place once it is shown. A hub found later goes to the end of the line, whatever its
  name, and a hub that leaves the network keeps its button until the screen is closed (it may only be
  restarting).
- The line stands over the address box, not under it: the box grows as lines are typed, and says under
  itself when an address will not be used.
- A box that hubs are written into by themselves is three lines tall whatever is in it, and moves inside
  itself past that. So a standby found a moment after the first hub pushes nothing down.
- More hubs than fit the width are reached by moving the line sideways (a mouse's wheel does it too).

### What it takes for a hub to be found

- **The device and the hub are on the same network, or the network knows the hub by name.** The hub's own
  word is a call to everything on the network it is on, and a router does not pass it on. A tablet on
  another network than the hub's (the hub on `172.19.1.x`, the tablet on the office Wi-Fi) hears nothing of
  it, and finds the hub by its name instead when the network can say where `pos-hub1` is ("A hub on another
  network" below). A guest Wi-Fi is kept away from the restaurant's machines by the router, and finds
  nothing either way. The address can always be typed.
- **An iPad, an iPhone and a Mac ask the person once** whether the POS may find devices on the local
  network. The app already needed that answer to reach the hub at all; the question may now come when the
  setup screen opens instead of at the first call to the hub. After "Don't Allow" the line finds no hub (or
  says the device cannot look), and the app reaches no hub either: Settings › Privacy & Security › Local
  Network puts it right.
- **Android asks nothing today.** Android 17 puts everything an app sends to the local network behind a
  permission the person is asked for (`ACCESS_LOCAL_NETWORK`), for apps built for Android 17. The app is
  built for the Android version Flutter names, which is the one before. When a newer Flutter names
  Android 17, the whole app needs the permission (every call to a hub, the printers, the phones), not only
  this search; `test/platform_settings_test.dart` reads the version out of Flutter and fails on that day.
- **The hub has been updated** (`sudo hubctl update`) since this was built, and `hubctl status` says
  `found: the screens find this hub by themselves`.

### A hub on another network

The owner, 2026-12-11: "is there a way to find hubs on remote networks automatically?"

The device asks the network's own name service, the one it asks for every name, where the hubs are
(`lib/hub_by_name.dart`): `pos-hub1`, `pos-hub2`, `pos-hub3`, `pos-hub4`, the names `bootstrap.sh` gives a
location's hubs, and `pos-hub`, for a network that gives its hub one name whichever machine it is. Where
the network says an address of the restaurant's own kind for one of them, the device asks what answers there
whether it is a hub (`GET /health` on port 8000, which a hub answers to anybody its firewall lets in, with
its own name in the answer). A hub found this way is a button in the same line, under the name the hub
says, and everything above holds for it: lit when its address is in the box, written into the box of a new
terminal, kept only with Save.

- Names that led to no hub are asked for again every 15 seconds while Settings are open, so a hub that is
  starting shows up by itself. A hub found either way has one button, not two.
- Nothing is asked of an address out on the internet. A name service that answers every name with a page of
  its provider's gets no question from the POS, and neither does anything that is not on a private network.
- The question to the hub carries nothing of the terminal: no sign-in, no screen's key, no name.

**What the network has to do.** Three things, and the first two are often true already:

1. **There is a way from the screens' network to the hub's.** Two networks of one router usually have one.
   Between two buildings it takes a private link, which is the router's or a company's to set up (a VPN
   between the two routers, or a private network like Tailscale's on the hub and the devices, whose
   addresses the app already counts as the restaurant's own: `security.md`, "Plain http"). The hub has no
   door on the internet for the screens, and this adds none.
2. **The hub's firewall lets that network in.** `sudo hubctl firewall status` on the hub says which
   networks reach the API; `sudo hubctl firewall on 172.19.1.0/24,10.27.1.0/24` names them, the screens'
   network among them (`hub-operations.md`, "Who reaches the hub").
3. **The network knows the hub's name.** Many routers learn it by themselves when the hub is given its
   address, and then nothing is left to do. To see: on a Mac that is on the screens' network, Terminal,
   `ping -c 1 pos-hub1`. An answer from the hub's address means the screens will find it. "Unknown host"
   means the router has to be told: in its settings, under a heading like DNS, Local DNS, Host names or
   Static leases, add the name `pos-hub1` for the hub's address (`172.19.1.179`).

**Or the router carries the hub's own word across.** Most routers for a business have a switch for it,
called mDNS, Multicast DNS, Bonjour forwarding or mDNS repeater, with a tick for each network it should
join. With the hub's network and the screens' ticked, the screens hear the hub as if they were on its
network, and no name has to be known. Points 1 and 2 still hold. This reaches across the networks of one
router, never between buildings.

**What this is not.** A screen at home, or in a second restaurant, finds a hub of this one only over a
private link that somebody set up; nothing here makes one, and a hub is still never reachable from the
internet. A way to find hubs through the cloud belongs to the cloud copy of the hub, which is not built.

Tried here against the real hub program and a real name service that knew `pos-hub1` under the network's own
domain (found in a few hundredths of a second), one that did not know it, and one that knew it with the hub
switched off (nothing found, nothing said). Not tried on an iPad, a Mac or an Android device, nor on the
restaurant's router.

### Who can say it is a hub

Anything on the restaurant's network can announce itself as a hub, as anything on it can answer plain http.
The network is the fence (`security.md`, "Plain http"; `hub-operations.md`, "Who reaches the hub"), and this
adds no way over it. The network's name service is one more thing that can say so, and it is the router's:
whoever can change what the router says a name is could always send a typed `pos-hub1` elsewhere too. What
is found is shown, never kept: a found hub is written into the box of a new terminal, where its address can
be read, and a terminal uses it only after Save. The app asks a found hub two things before that, whether
it is a hub (one found by its name) and which screens it hears from, and sends nothing with either
question: no sign-in, no name, no order.

## Where the code is

| What | Where |
|---|---|
| The device's own name, a free number for it, asking a hub its screens | `lib/device_name.dart` |
| The search, what a found hub turns into, where its line goes in the box, two ways of looking as one | `lib/hub_finder.dart` |
| Asking the network for a hub by name, and whether what answers is one | `lib/hub_by_name.dart` |
| The line of found hubs | `lib/screens/hubs_found.dart` |
| What the two boxes are given by themselves, and when not | `lib/screens/setup_defaults.dart` |
| The setup screen | `lib/screens/settings_screen.dart` with `lib/screens/settings/view.dart` ("Terminal & network") |
| The file avahi reads, and `hubctl status`'s line | `infra/hub/bootstrap.sh` and `infra/hub/hubctl`, `announced` |
| Tests | `test/device_name_test.dart`, `hub_finder_test.dart`, `hub_by_name_test.dart`, `hubs_found_test.dart`, `setup_defaults_test.dart`, `finding_hubs_test.dart`, `platform_settings_test.dart`; `backend/tests/hub/test_announced.py` |

For later work:

- **The kind of service is written in four places** that a test keeps the same: `hubServiceType` in
  `lib/hub_finder.dart`, `NSBonjourServices` in the two `Info.plist` files (Apple's systems answer a search
  only for kinds an app names there, and say nothing when one is missing), and the file both hub scripts
  write.
- **A screen is handed its finder** (`HubFinder`, from `main.dart`); it never makes one. A test hands it one
  it moves by hand, or none: without a finder there is no line and nothing is searched.
- **A new way of looking is a `HubFinder` of its own**, put beside the others where `main.dart` makes the
  app's (`withNames`, `FindersTogether`). The line of hubs and the two boxes know nothing of how a hub was
  found.
- **Whatever is asked of a thing that is not kept yet goes out aside from `PosApi`**, with nothing of the
  terminal in it, to an address the app sends plain http to (`plainHttpAllowed`), following nobody
  elsewhere. A test counts the calls: a failure thrown inside a stand-in for the network is swallowed by the
  same code that swallows a dead address.
- **A found hub is asked without a sign-in**, aside from the app's client (`namesHeardAt`). Nothing that
  carries who is signed in goes to an address before the person kept it.
- **A hub is the first of the two when its name sorts first** as people count (`pos-hub2` before
  `pos-hub10`). A second hub needs nothing more than its name to stand after the first.

Not seen on a real device: the search itself runs only on an iPad, an iPhone, a Mac or an Android device,
and the proof here is the tests, with the system's search stood in for.
