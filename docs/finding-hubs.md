# A terminal that names itself and finds its hub

The owner, 2026-12-05: "In settings, device name should default to the name of the device. Backend address
should have a method to auto discover hubs on the same network."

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
goes only to apps that hold a permission Apple grants on request, for apps that show the name to the person
and send it nowhere; a build signed with a free Apple ID cannot hold it. So every iPad says "iPad". That is
the best the app can do there today; with a paid developer account the permission can be asked for, and the
app would then read the real name with no other change (`askOwnDevice`).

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

## Finding the hub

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
  found, a button that cannot be tapped says so in the same place: "Looking for hubs…", then "No hub found
  on this network" after five seconds, or "Cannot look for hubs here" on a device that may not look.
- A button keeps its place once it is shown. A hub found later goes to the end of the line, whatever its
  name, and a hub that leaves the network keeps its button until the screen is closed (it may only be
  restarting).
- The line stands over the address box, not under it: the box grows as lines are typed, and says under
  itself when an address will not be used.
- A box that hubs are written into by themselves is three lines tall whatever is in it, and moves inside
  itself past that. So a standby found a moment after the first hub pushes nothing down.
- More hubs than fit the width are reached by moving the line sideways (a mouse's wheel does it too).

### What it takes for a hub to be found

- **The device and the hub are on the same network.** The search is a call to everything on the network the
  device is on, and a router does not pass it on. A tablet on a guest Wi-Fi, or on another network than the
  hub's (the hub on `172.19.1.x`, the tablet on `10.27.1.x`), finds nothing unless the router is told to
  carry these calls across ("mDNS" in its settings). The address can always be typed.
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

### Who can say it is a hub

Anything on the restaurant's network can announce itself as a hub, as anything on it can answer plain http.
The network is the fence (`security.md`, "Plain http"; `hub-operations.md`, "Who reaches the hub"), and this
adds no way over it. What is found is shown, never kept: a found hub is written into the box of a new
terminal, where its address can be read, and a terminal uses it only after Save. The app asks a found hub one thing before that, which screens it
hears from, and sends nothing with the question: no sign-in, no name, no order.

## Where the code is

| What | Where |
|---|---|
| The device's own name, a free number for it, asking a hub its screens | `lib/device_name.dart` |
| The search, what a found hub turns into, where its line goes in the box | `lib/hub_finder.dart` |
| The line of found hubs | `lib/screens/hubs_found.dart` |
| What the two boxes are given by themselves, and when not | `lib/screens/setup_defaults.dart` |
| The setup screen | `lib/screens/settings_screen.dart` with `lib/screens/settings/view.dart` ("Terminal & network") |
| The file avahi reads, and `hubctl status`'s line | `infra/hub/bootstrap.sh` and `infra/hub/hubctl`, `announced` |
| Tests | `test/device_name_test.dart`, `hub_finder_test.dart`, `hubs_found_test.dart`, `setup_defaults_test.dart`, `finding_hubs_test.dart`, `platform_settings_test.dart`; `backend/tests/hub/test_announced.py` |

For later work:

- **The kind of service is written in four places** that a test keeps the same: `hubServiceType` in
  `lib/hub_finder.dart`, `NSBonjourServices` in the two `Info.plist` files (Apple's systems answer a search
  only for kinds an app names there, and say nothing when one is missing), and the file both hub scripts
  write.
- **A screen is handed its finder** (`HubFinder`, from `main.dart`); it never makes one. A test hands it one
  it moves by hand, or none: without a finder there is no line and nothing is searched.
- **A found hub is asked without a sign-in**, aside from the app's client (`namesHeardAt`). Nothing that
  carries who is signed in goes to an address before the person kept it.
- **A hub is the first of the two when its name sorts first** as people count (`pos-hub2` before
  `pos-hub10`). A second hub needs nothing more than its name to stand after the first.

Not seen on a real device: the search itself runs only on an iPad, an iPhone, a Mac or an Android device,
and the proof here is the tests, with the system's search stood in for.
