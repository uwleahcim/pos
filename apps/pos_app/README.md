# POS app (Flutter)

The terminal app: one app for Mac, iPad, iPhone and Android phones and tablets (ADR 4, ADR 5). It signs in
with a device name, lists orders from the backend, and appends operations to the order log. The backend owns
every rule, and its answer always replaces the app's. While no hub answers, the app works a check out
itself, the hub's way, so a tap shows at once and a terminal keeps taking orders (ADR 6,
`docs/offline-totals.md`): `lib/local_order.dart`, `lib/money.dart`, `lib/split.dart`.
`backend/tests/contract/golden.json` holds both sides to the same sums (`test/golden_contract_test.dart`).
The sample paper the layout editor draws before the hub's own comes is held to the hub's the same way:
`backend/tests/contract/golden_layouts.json` and `test/golden_layouts_test.dart`.

```
flutter pub get
flutter run -d macos          # or an iPad, iPhone or Android id from `flutter devices`; add --release to keep it installed
flutter test
```

Flutter and Xcode rewrite some files for the machine they run on: `build/`, `.dart_tool/`, every `ephemeral/`
folder and `android/local.properties`. They are ignored and must stay out of git, because a tracked copy makes
`git pull` refuse on every other machine. `ios/Runner.xcodeproj/project.pbxproj` is tracked and carries the
iOS signing team on purpose, so Xcode has no reason to rewrite it. If a pull is still refused over a generated
file, run `git checkout -- <the paths it lists>` from the repository root and pull again.

On first start the app asks for a device name and the hub addresses. The name box starts with the
device's own name, and the hubs found on the network are shown over the address box and written into it
(`docs/finding-hubs.md`); both can be typed by hand. The addresses go hub first and cloud after, one per
line, for example `http://10.27.1.81:8000`. The app talks to the first address that answers and moves down
the list when one stops answering, then back up when it returns.

Sign-in is a PIN pad with the front camera beside it; the backend checks the PIN (demo staff: Amy 1111,
Ben 2222, Mike 9999, the host Holly 3333, until a manager gives the staff PINs of their own under Location ›
Staff and PINs, `docs/staff.md`). A host or manager says whose table
it is when seating a party, every busy table names its server, and **Mine** on the floor map fades the tables
that are not yours (`docs/table-servers.md`). The camera
thumbnail in the orders screen is the sign that a small photo is taken when an order is created, fired,
closed, reopened or a line is voided; the photos queue on disk like the operations and go to the backend
when it answers.

The list of checks has one row above it: a magnifier that opens a search box (name, phone, table, order
number or server, among the open checks and the closed ones of the last day; a manager can pick another day:
[`docs/finding-checks.md`](../../docs/finding-checks.md)), and the to-go orders by stage (Later, Cooking,
Ready, Unpaid: `docs/counter-mode.md`, "The list").

With face sign-in on for the location (Location settings, a manager's switch, off to start), the sign-in
screen also looks for an enrolled face: frames off the camera go to the hub, which recognises them, and two
frames in a row that agree sign the person in while the pad keeps working. A manager enrolls each person
from the same card (they look at the camera and turn their head a little; five views are kept as templates
on the hub, never pictures). [`docs/face-signin.md`](../../docs/face-signin.md) has the whole of it.

The menu on the order screen has a tab per menu the hub has open: Food and Drinks all day, Lunch at lunch
(`docs/menus.md`). A tab shows its categories; a category opens its dishes below the tiles; a menu with a
single category skips the tile and shows its dishes straight away; the search finds a dish on every menu
open, the best match first (`beef broccoli` is Beef with Broccoli, then the other beef dishes; words in any
order, plurals, slips of the keyboard, the Chinese name, the kitchen's label: `docs/menus.md`, "The search").
With one menu open there are no tabs.

With a keyboard (a Mac, or a tablet with one) an order is taken without the mouse; the highlighted tile is
the one the keys act on.

| Key | Highlight on | What it does |
| --- | --- | --- |
| Enter | the search field | Goes to the first tile under it: the best match of what was typed, or the first category. |
| Arrows | a text box, the search field too | Move the cursor while they can, and leave the box once they cannot: Right and Down from the end of the text, Left and Up from its start. Down from the search field goes to the first tile under it. |
| Arrows | a tile | Move to the next tile that way. Up from the top row is the search field again. |
| Enter | a category | Opens it and goes to its first dish. |
| Enter | a dish | Adds one. A dish that asks its size or a choice opens them and the highlight goes to the first; each answer moves it on to the next question, and once the dish is on the check the highlight is back on the dish. |
| Escape | a dish's choices | Closes them, back on the dish. |
| Escape | a category's dishes | Closes the category, and any choices open with it, back on the category. |
| Escape | sub-categories | Back on the category they are in. |
| Escape | the top categories, or what the search found | Closes what is open, back in the search field. There it clears what was typed. |
| Delete or Backspace | a dish | Takes one of it off the check: the one added last that the kitchen has not seen, else it asks to void one the kitchen has. Nothing when the dish is not on the check. |
| Delete or Backspace | a line of the check | Takes the whole line off (asking first when the kitchen has it) and goes to the next line. |
| Delete or Backspace | the search field | Edits what was typed, as ever. |

The question before a void opens on "Keep it", so Enter keeps the dish; Tab, then Enter, voids it. A key held
down counts once.

The rule for arrows in a text box holds on every screen and dialog, not only on the order screen. An arrow
held down runs the cursor to the end of the text and stops there; a fresh press leaves. Arrows with Shift,
Option, Control or Command select or jump inside the text and never leave. On a Mac a text box entered with an
arrow has its text selected, as on any Mac: the first arrow drops the selection, the next one leaves.

A touch or a click puts the highlight on what was touched, on every screen and dialog, so the keyboard goes on
from there: touch a category and the arrows start from that category; touch a line of the check and Delete
takes that line off. The touch still does what it always did. Only Enter moves the highlight into what a tile
opens; a tile touched or clicked keeps it. Two things follow:

- Enter or Space presses the button touched last once more, as on any computer.
- A text box gives the highlight up when something else is touched, so the on-screen keyboard of a tablet
  closes then. The search field's Clear button puts the cursor back in the field.

A badge reader types a tag's id and Enter like a keyboard. Its Enter (and a space inside an id) is kept from
the buttons, so a badge tapped at the reader signs its owner in and does not repeat the last thing touched.
With the touch screen used last, the highlight does not show and nothing scrolls to follow it.

A manager sees a menu editor button on the orders screen. It asks for the manager PIN again, then shows
every dish by category: names in English and Chinese, the kitchen ticket name, the station it cooks at,
its sizes and prices, where it sits on the menus and its option groups. Option groups and categories edit
the same way; a category's page puts it on or off each menu with every dish in it. Save sends only what
changed; the backend checks the whole menu and either saves it or says what is wrong. Screens showing the
menu are told by the hub when it was saved (or a dish 86'd) and reload then; against a hub without the
change feed they ask every five seconds whether it changed.

## The Flutter the app is built with

Flutter 3.50 from the stable channel, with Dart 3.14. `pubspec.yaml` asks for it (`flutter: ">=3.50.0"`), so
an older Flutter is told so by `flutter pub get` and does not quietly write another `pubspec.lock`, which
would then stand in the way of the next `git pull`. `flutter --version` says which one a Mac has, and
`flutter upgrade` moves it to the newest stable.

Material Design's widgets (buttons, dialogs, the theme) come from the package `material_ui`:

```dart
import 'package:material_ui/material_ui.dart';
```

Until Flutter 3.50 they were part of Flutter itself (`package:flutter/material.dart`). 3.50 moved them into
that package and marks the old import as deprecated, and `flutter analyze` (which CI runs) fails on a file
that still has it. `dart fix --apply --code=migrate_design_widgets` rewrites the import in a file that
came from somewhere else.

The old library is still inside Flutter, and some packages still draw with it (in December 2026: `camera`,
`camera_macos`, `video_player`, `flutter_webrtc`). The two libraries do not see each other's theme: a widget
of the old one, shown in this app, is drawn in that library's own purple and not in the app's colours. The
app shows two such widgets and neither depends on it:

- the Mac camera's spinner while the camera comes up: the app hands the package its own (`lib/camera.dart`,
  `onCameraLoading`);
- the bar under a text's video: every colour it has is given to it (`lib/screens/text_video.dart`).

A widget of a package that turns up purple one day is another of these. Give it its colours, hand the
package a widget of the app's where it takes one, or wrap it in `MaterialUiCompatibilityBridge` (in
`material_ui`, and meant to go again once the packages have moved).

The same Flutter is named in three places, and `test/flutter_version_test.dart` fails when they part:

| Where | What it says |
| --- | --- |
| `pubspec.yaml` | `flutter: ">=3.50.0"` (and `pubspec.lock`, written by `flutter pub get`) |
| `.github/workflows/ci.yml` (twice) and `apple-build.yml` | `flutter-version: 3.50.x`, the newest 3.50 |
| `.agents/setup.sh` | `FLUTTER_VERSION="3.50.1"`, what a cloud session installs |

CI names a line of Flutter and not "whatever is newest" on purpose: the day 3.50 came out, a CI that took the
newest turned red in every file with nobody having changed a thing. To move to the next Flutter, change the
three, then `flutter pub get`, `dart format -l 120 lib test`, `flutter analyze` and `flutter test`, and run
the Apple build once by hand (Actions, apple-build, **Run workflow**): it is the only place the macOS and
iOS builds are tried without a Mac.

The Android build has three numbers of its own that go with the Flutter: Gradle
(`android/gradle/wrapper/gradle-wrapper.properties`), and the Android Gradle plugin and the Kotlin plugin
(both in `android/settings.gradle.kts`). Each Flutter refuses to build an Android app with older ones than it
supports, and says so only in the Android build, which neither a cloud session nor a Mac without the Android
SDK runs. Flutter 3.50 wants Gradle 9.3.1, the plugin 9.1.1 and Kotlin 2.4.10 or later, and refused the
plugin 9.1.0 and the Kotlin 2.4.0 the project had under 3.47. The project has the three a new project of
Flutter 3.50 starts with (Gradle 9.5.0, plugin 9.3.1, Kotlin 2.4.20). The same test reads the least of each
out of the Flutter it runs with and fails when the project is older, so the next move says so on every
machine and not first in CI's Android job. What a new project of a Flutter starts with is in that Flutter's
`packages/flutter_tools/lib/src/android/gradle_utils.dart` (`templateDefaultGradleVersion` and the two below
it).

Two things about the Android build that no file of Flutter's says:

- **It runs on Java 21 or later** (CI: Temurin 21; a Mac: the Java inside a current Android Studio). Flutter
  3.50 itself asks for 17, but the Android Gradle plugin 9.3 checks each package's release code with a lint
  that calls a method Java has from 21 on, and with 17 the release build stopped in
  `:camera_android_camerax:lintVitalAnalyzeRelease` (`NoSuchMethodError`, `java.util.List.removeLast()`). The
  app itself is still compiled for Java 17 (`android/app/build.gradle.kts`); the same test holds CI to 21.
- **`flutter_webrtc` will stand in the way of a later Flutter.** The build warns that the package applies the
  Kotlin Gradle plugin itself, and that "future versions of Flutter will fail to build" with such a package.
  3.50 builds with it. It comes in with the phone (`sip_ua`); before the Flutter that makes the warning an
  error, it needs a version that has moved to Kotlin as the Android Gradle plugin brings it.

## The app's version

One line in `pubspec.yaml`, and nowhere else:

```yaml
version: 1.0.0+1
```

Every build reads it: the APK that CI builds, the weekly macOS and iOS builds, and a build on a Mac. No
workflow passes `--build-name` or `--build-number`, so a build can only be what the line says
(`test/flutter_version_test.dart` holds that too).

| Part | Android | iOS and macOS | Goes up when |
| --- | --- | --- | --- |
| `1` (major) | `versionName` | `CFBundleShortVersionString` | An app of the number before can no longer work with the hub, or the hub with it: every device is rebuilt together with the hub's update |
| `0` (minor) | the same | the same | The staff can see or do something new |
| `0` (patch) | the same | the same | A fix, or work that shows nowhere |
| `+1` (build) | `versionCode` | `CFBundleVersion` | Every time the line changes, by one. It never goes down and is never used twice |

The build number is the one the devices themselves look at. Android puts an APK over an installed app with
the same or a lower build number and refuses one over a higher number, and Apple takes an upload only with
a higher one than the last. So it only ever counts up, also when the three numbers start over (`1.4.2+17` is
followed by `2.0.0+18`).

The line is not changed with every pull request: several are open at a time, and each would change the same
line. It is changed in a pull request of its own when a build is handed out that has to be told from the one
before it: an APK signed with the release key that goes to devices outside the restaurant, an upload to
Apple, a new major. Until then every build of main is `1.0.0 (1)`, which Android and a Mac install over each
other as they always did.

## The app's icon

One picture, `tool/app_icon.png`: the tree on its hill under a white sky, with no frame. Every icon file on
every platform is made from it by `tool/make_icons.py`, and none is drawn by hand. To change the icon, replace
the picture and run the script again (it needs Pillow, which the backend's virtualenv has):

```
../../backend/.venv/bin/python tool/make_icons.py
```

The script draws the frame: a red band, 7.5% of the icon's side thick, along the shape each platform cuts an
icon to, so that it is as thick in the corners as along the sides on each of them. Android 10 and later is the
exception: there the device draws the frame, because only the device knows its shape.

| Platform | The shape the frame follows | What it gets | Where |
| --- | --- | --- | --- |
| iPhone, iPad | The one iOS cuts from iOS 26 on (corners of 25.9% of the side; they were 22.5% before) | A whole square with nothing see-through; iOS rounds the corners | `ios/Runner/Assets.xcassets/AppIcon.appiconset` |
| Mac | The same, which macOS 26 and later lay over an icon | The icon on Apple's grid (824 in the middle of 1024), cut to the shape of before 26, which covers the newer one, with a soft shadow under it. A Mac before 26 shows the file as it is, its frame a little thicker in the corners | `macos/Runner/Assets.xcassets/AppIcon.appiconset` |
| Android 10 and later | Whatever the device cuts: Samsung's squircle, a circle, a square. No launcher tells an app that shape, but Android draws every adaptive icon with it, one inside another icon too | Icons in an icon: the frame's red, and inside it sixteen copies of the device's shape, one inside the other, each the size of the icon and moved by the frame's thickness in another direction, the last one white with the picture on it. White shows only where all of them overlap, which is the device's shape moved in evenly: the panel's corners turn about the same middle as the icon's. Every copy lands on whole pixels, so on a home screen the band is even to within a pixel | `res/mipmap-anydpi-v29/ic_launcher.xml`, `res/drawable-v29/ic_launcher_copies_*.xml` (the copies, four to a file: Android's build refuses one file that deep), `res/mipmap-*/ic_launcher_picture.png`, `res/values/ic_launcher_background.xml` |
| Android 8 and 9 | Samsung's squircle, fixed. These two draw an icon inside an icon in the wrong place, so one shape had to be picked, and the restaurant's tablets are Samsungs | Two layers: the picture inside that shape, over the frame's red. A launcher that cuts a circle cuts into the white at the top corners | `res/mipmap-anydpi-v26/ic_launcher.xml`, `res/mipmap-*/ic_launcher_foreground.png` |
| Android before 8 | A rounded square of its own | That square, frame and all | `res/mipmap-*/ic_launcher.png` |

The file names and sizes are the ones each `Contents.json` lists, which the script reads, so neither Xcode
project changes when the icon does.

## Staying smooth

The app has to hold sixty frames a second on an old tablet as well as on a Mac. What keeps it there, and
what a change to a screen must not undo:

- Nothing big or frequent goes through the preference store (`SharedPreferences`), which rewrites itself
  whole on every write. Saved reads are files (`ReadCache`), the taps not sent yet are a journal that is only
  added to (`JournalStore`), audit photos are a file each (`FolderStore`).
- A read a screen repeats goes through the repeated reads of `PosApi`: the hub answers `304` while nothing
  changed and the call returns the very same object, so the screen compares with `identical` and does not
  redraw. A list that is under another screen does not poll.
- The screens do not ask whether something changed: the hub tells them (`lib/live.dart`, ADR 7). `LiveFeed`
  holds the hub's change feed open and says which orders changed, or that the menu or a setting did; a
  screen listens to `api.live.changes` and reads through a `Paced` reader, which never has two reads out at
  a time and turns a burst of changes into one read now and one after. The old two-second timer stays, as
  the fallback: `SafetyPoll.due()` is true on every tick while the feed is not live (an older hub, a feed
  that dropped, a test that never started it) and on every fifteenth while it is. A read that came to nothing
  is asked again at the next tick, for which the screen says so (`SafetyPoll.missed()`, first thing in its
  `catch`). A new screen that shows something another terminal can change does the same four things
  (`test/screens_shape_test.dart` looks for the last); the status sheet says which way the screen is being
  updated.
- A widget that moves by `setState` on every frame (the menu's trays) hands its children the same widget
  objects from frame to frame (`_tilesOf` in `screens/menu/tiles.dart`), so only what moves is built again.
  `test/menu_frames_test.dart` counts the rebuilds.
- What follows the clock is not a reason to rebuild a screen. The floor map's countdown rings
  (`screens/floor/rings.dart`) are one painted layer of their own, repainted by a number that moves only when
  a ring would look different (`_Rings.look`), and the few words that show the time (a table's minutes, a
  badge, the count of tables to look at) are each a `_Ticking` that hears every second and is rebuilt only
  when what it shows changed. `test/table_timers_test.dart` checks that a second redraws no table.
- What runs on every key pressed does its preparing once. The menu's search (`lib/menu_search.dart`) splits
  every dish's names into words when the menu is read; a key pressed compares what was typed with each
  different word of the menu once and then only looks numbers up, dish by dish. `test/menu_search_test.dart`
  times it.
- Work on megabytes (every dish's choices at once, the guests of a year) runs in a worker isolate
  (`PosTransport._readBig`).
- A tap shows in the next frame: the queue tells the screens before the disk has the tap, a read hands its
  answer over before it is saved, a dialog opens from what the screen holds while the hub is asked, the look
  is built once, and a screen under another is not built again (`docs/taps-do-not-wait.md`,
  `test/taps_do_not_wait_test.dart`).

Settings shows, under Smoothness, how many frames this device drew late since the app started and the
latest of them, split into building the screen and painting it. Start over, do the thing that feels slow,
and look again: that is how to find what one device struggles with.

Under it, What went wrong lists what the app could not do on this device and went on from
(`lib/mishaps.dart`, `docs/when-something-breaks.md`).

A place the hub could not fill says so in its middle with Try again under the words (`MiddleWords`, the
words from `notRead` in `lib/screens/not_read.dart`; `docs/one-look.md`, "A place the hub could not fill").
A new screen that reads from the hub starts from the `...Held` getter where there is one, shows
`ExpressiveLoadingIndicator` while nothing is read, and says a failed read this way. A page that is read by hand has
its bar from `readBar` (`lib/screens/read_bar.dart`): with something read before, the page stays up and the bar says
why it could not be read again.

## Android tablets and phones

Two ways to put the app on a Galaxy tablet or phone. Neither needs a signing key: until the repository has
one ("The release key" below) the APK is signed with a debug key, which the restaurant's own devices take.

1. **No cable: the APK that CI builds.** Every push to main builds `app-release.apk` (64-bit ARM, which every
   Galaxy tablet and phone is) and keeps it for a week as the `pos-app-apk` artifact of the `ci` workflow; a pull
   request builds it only when it touches the Android project (kept a day), and Actions, ci, **Run workflow**
   builds one from any branch on demand. A run that says **APK built but not kept** found the account's artifact
   storage full: free some under the account's Billing settings and run the workflow again. On the tablet, signed in to GitHub, open the latest green run under
   Actions, download the artifact (a zip), open it from My Files and tap the APK inside. Android asks once to let
   that app install unknown apps. A Samsung with Auto Blocker on (Settings, Security and privacy) refuses the
   install until it is off.
2. **From a Mac with a USB cable.** On the tablet turn on Developer options (Settings, About tablet, Software
   information, tap Build number seven times) and USB debugging, plug it in, accept the prompt on the tablet, then
   from `apps/pos_app` run `flutter devices` and `flutter run --release -d <its id>`. A release build stays installed
   when the cable comes out. `flutter build apk --release` writes the same APK to `build/app/outputs/flutter-apk/`.

Then set it up like any terminal: a device name (letters and digits), the hub address, Save, sign in with a PIN.
The tablet must be on the Wi-Fi that reaches the hub; the hub answers plain HTTP, which the app sends to the
restaurant's own network and nowhere else (`docs/security.md`, "Plain http"). The sign-in screen asks for the camera the first time ("While using the app"); without it the audit photos
are skipped and the dot by the preview stays orange. A tablet gets the same layout as an iPad (anything 600 px wide
or more); a Galaxy phone gets the phone layout. Android takes the audit photo as an ordinary silent still, so a
device that plays a shutter sound should be reported: iOS already takes the frame off the preview instead. The
face sign-in's frames come off the preview stream on Android too (planar YUV, turned into a JPEG in the app),
since a still every half second would be a shutter sound every half second on a device that forces one.

### The release key

Android installs a new APK over the app only when both are signed with the same key. A debug key is made anew
on whatever machine builds, and each CI run is a new machine: an APK from CI does not install over last
week's, the tablet says "App not installed" until the app is deleted, and its settings go with it. A release
key of the restaurant's own ends that. It is made once and kept for as long as the app is.

1. **Make it**, on a Mac with Android Studio (its Java brings `keytool`, which asks for a password and a name):

   ```
   keytool -genkeypair -v -keystore ~/pos-release.jks -storetype PKCS12 -keyalg RSA -keysize 4096 -validity 10000 -alias pos
   ```

   Keep the file and its password where Apple's push key is kept, and nowhere in the repository. Whoever has
   both can sign an app that Android takes for this one. Whoever loses them cannot update the installed app
   any more: it is deleted and installed anew on every device.
2. **Give it to CI.** In the repository on GitHub: Settings, Secrets and variables, Actions, New repository
   secret, three times:

   | Secret | What goes in |
   | --- | --- |
   | `POS_ANDROID_KEYSTORE_BASE64` | The file as text: `base64 -i ~/pos-release.jks \| pbcopy` puts it on the clipboard |
   | `POS_ANDROID_KEYSTORE_PASSWORD` | The password typed for `keytool` |
   | `POS_ANDROID_KEY_ALIAS` | `pos` |

   (`POS_ANDROID_KEY_PASSWORD` only for a key with a password of its own, which this keystore's has not.)
3. **The next build on main** (or a run on demand: Actions, ci, Run workflow) says "The APK will be signed
   with the release key" in its log, and fails if the APK then is not. With none of the secrets the build is
   signed with the debug key as before; with some and not all it stops and says which it takes.

**A pull request's APK is always signed with the debug key**, also once the secrets are there. What a pull
request brings is run by the build (its Gradle scripts, its packages), so the key and its passwords are not
handed to it. The APK to put on the restaurant's devices is the one from main. (A run on demand is handed
the key whatever branch it is run from: start one only from a branch you would merge.) The keystore is on
the build machine only while the app is built, and is deleted before the steps that follow. The secret may
be pasted in one line or in many, with or without a line end.

The first APK signed with the release key does not install over a debug-signed one either: write down the
device's name and the hub's address from Settings, delete the app, install, and type them in again. From
then on each new APK installs over the last and keeps them.

A build on a Mac takes the same key from `~/.gradle/gradle.properties` (`pos.android.keystore=/Users/<you>/pos-release.jks`,
`pos.android.keystorePassword=...`, `pos.android.keyAlias=pos`) or from the environment (`POS_ANDROID_KEYSTORE`,
`POS_ANDROID_KEYSTORE_PASSWORD`, `POS_ANDROID_KEY_ALIAS`). A keystore that is named there and is not at that
place (a drive that is not plugged in) stops a release build and no other: `flutter run` goes on working.

The release build is shrunk by R8, which Flutter's Gradle plugin turns on. `android/app/proguard-rules.pro` keeps
the app's own classes by name (the method channels look them up); the packages bring their own rules. CI
checks that R8 ran and reads the built APK back: who signed it, that Android may not back the app's data up
(`android:allowBackup="false"`), and that the system's own network code sends no plain http.

Layout:

- `lib/api.dart` the backend client as every screen imports it (`PosApi`, `Order`, `Line` and the rest). The
  file itself is the list of its files and `PosApi`; its code is in `lib/api/`:
  - `transport.dart` how a call goes out (`PosTransport`): the failover between addresses and the way back,
    which address the terminal is on (`Connection`), the read with nothing new (304), what is sent once, who
    is signed in, no plain http off the restaurant's own network and no redirect followed.
  - `order.dart` what the calls hand back most: `Order`, `Line`, `Payment`.
  - a file of calls for each part of the restaurant, each a mixin on `PosTransport` that `PosApi` mixes in:
    `orders.dart`, `menu.dart`, `floor.dart`, `kitchen.dart`, `printing.dart`, `staff.dart`, `guests.dart`,
    `delivery.dart`, `calls.dart`, `texts.dart`, `online.dart`, `settings.dart`, `reports.dart`.

  A new call goes into the file of its part, never into `api.dart`: `test/api_shape_test.dart` holds that,
  and that nothing but `transport.dart` reaches the network. `test/api_surface.txt` lists every public name
  and call of the library, and a call that is new, renamed or shaped differently changes a line of it.
  `POS_API_WRITE=1 flutter test test/api_surface_test.dart` writes the list again; read the difference
  before it is committed.
- `lib/outbox.dart` the in-flight queue: operations are stamped with a hybrid logical clock, kept on disk
  until the backend accepts them, and resent on reconnect. Duplicates are harmless; the backend ignores them.
- `lib/settings.dart` device name and backend addresses, saved on the device.
- `lib/session.dart` who is signed in; `lib/camera.dart` the front camera on macOS, iOS and Android; `lib/photos.dart`
  the event photo queue; `lib/face_signin.dart` the face sign-in's frames to the hub while the sign-in screen is
  up, and `lib/screens/face_enroll_dialog.dart` a manager's enrollment of one person.
- `lib/call_screen.dart` the device's part in calls (the system's call screen on iOS, the service that keeps
  the app alive on Android, the sleep hold on a Mac) over one method channel; `lib/push.dart` keeps the hub's
  list of this screen's push tokens in step with the settings; `lib/phone.dart` the phone itself, with the
  call a push announced before the PBX's invitation arrives.
- `lib/print_relay.dart` the print relay: with the switch on in settings, this terminal claims queued print
  jobs from the backend and writes them to the printers on the LAN when the hub cannot.
- `lib/menu_admin.dart` the menu as the editor holds it, and the changes it sends back.
- `lib/coursing.dart` the location's coursing as the hub serves it: on or off, the courses, the default.
- `lib/check_order.dart` the check as the order screen lays it out: a header per course, the lines under each
  by rank, and where a stack of lines dragged to another row lands (the course, and a rank for each, in the
  order stacked).
- `lib/print_layouts.dart` the layouts of the papers (`GET` and `PUT /settings/print_layouts`), in two parts
  it hands on: `print_layouts/model.dart` (what a layout is, and everything the editor does to one) and
  `print_layouts/preview.dart` (the sample paper the editor draws by itself before the hub's own comes).
  The model knows nothing of the preview (`test/print_layouts_parts_test.dart`).
- `lib/screens/` orders list, one order, settings, the menu editor, the location settings.
- The seven biggest screens are each a small file with a folder beside it: `orders_screen.dart` with
  `orders/` (the home screen), `order_screen.dart` with `order/` (one order), `menu_panel.dart` with `menu/`
  (the menu as buttons), `location_settings_screen.dart` with `location_settings/` (Location),
  `floor_view.dart` with `floor/` (the floor map), `menu_editor.dart` with `menu_editor/` (the menu
  editor) and `print_layouts_screen.dart` with `print_layouts/` (the print layout editor). The file is what
  it imports, the list of its files, its widget, and the start and the end of its State. In the folder:
  - `state.dart` has the class the State extends (`_OrdersCore`, `_OrderCore`, `_MenuPanelCore`,
    `_LocationSettingsCore`, `_FloorCore`, `_MenuEditorCore`, `_PrintLayoutsCore`): what more than one part
    of the screen reads.
  - a file for each thing the screen does, each a mixin on that class which the State mixes in: for the
    home screen `reads.dart`, `seating.dart`, `tables.dart`, `ways_out.dart` and the rest; for an order
    `sending.dart`, `lines.dart`, `adjustments.dart`, `kitchen.dart`, `to_go.dart` and the rest; for the menu
    `menus.dart`, `motion.dart`, `focus.dart`, `trays.dart`, `search.dart`, `ringing.dart` and the rest; for
    Location a file for each card (`courses.dart`, `desk_phones.dart`, `printers.dart`, `faces.dart`,
    `to_go.dart`, `rules.dart`, `reports.dart`, `clock.dart`, `staff.dart`) beside `search.dart`,
    `loading.dart` (the first read), `waiting.dart` (what waits for Save) and `saving.dart` (the one Save);
    for the floor map `clock.dart`, `reading.dart`, `rooms.dart`, `attention.dart` and `map.dart`; for the
    menu editor `loading.dart`, `saving.dart`, `history.dart`, `adding.dart`, `list.dart` and `detail.dart`;
    for the print layout editor `preview.dart` (the paper), `loading.dart`, `saving.dart`, `changes.dart`
    (every change to a layout), `profiles.dart` and `organizer.dart` (which profile, and its card),
    `adding.dart`, `inspector.dart` (what opens under a row), a file for each kind of row
    (`element_card.dart`, `grid.dart`, `box.dart`) and `canvas.dart` (the rows in order).
    `view.dart` is `build`. A mixin calls only what the class and the mixins after its `on` hold, so the
    files stand in layers and the first line of each says what it leans on.
  - the widgets and the dialogs the screen is drawn with, in files of their own: `order/ticket_panel.dart`,
    `order/customer_strip.dart`, `menu/item_sheet.dart`, `menu/choices_editor.dart`, `menu/tiles.dart`,
    `floor/table_tile.dart`, `floor/table_words.dart`, `floor/rings.dart`, `floor/badges.dart`,
    `floor/marks.dart`, `floor/mine.dart`, `menu_editor/item_editor.dart`, `menu_editor/category_editor.dart`,
    `menu_editor/group_editor.dart`, `menu_editor/words_editor.dart`, `menu_editor/dialogs.dart`,
    `print_layouts/drop_target.dart`, `print_layouts/column_splitter.dart`,
    `print_layouts/synced_text_field.dart`; and, for
    the menu editor, what its editors are built from and what a change to the menu takes with it
    (`blocks.dart`, `money_box.dart`, `leaves.dart`, `dish_attrs.dart`, `stations.dart`, `changes.dart`).

  They are `part` files of the screen's library: everything else imports the screen's file as before, and
  what was private to the screen still is. A new method goes into the file of its part (or a new file
  there), never into the State: `test/screens_shape_test.dart` holds that, that the screen names every
  file in its folder, that its own file stays under 400 lines and that no part grows past 1,000. A new row
  of Location gets its line in `build` (`location_settings/view.dart`) and in `locationSettings`
  (`lib/setting_search.dart`), and what it opens goes into the file of its card. A `static` is not handed
  from one mixin to another: a constant or a function that several files of a screen use is top-level
  (`menu/state.dart`, `location_settings/waiting.dart`, `print_layouts/state.dart`).
- Three settings screens are put together the same way and held by the same test: `settings_screen.dart`
  with `settings/` (this terminal's Settings: `search.dart`, `waiting.dart` for what waits for Save,
  `role.dart`, `security.dart`, `faces.dart`, `calls.dart`, `printing.dart`), `printers_screen.dart` with
  `printers/` (the kitchen printers: `rows.dart`, `finding.dart` for the look at the network,
  `fallbacks.dart`, `keeping.dart` for the read and the Save, `card.dart` for one printer's card) and
  `hub_keys_screen.dart` with `hub_keys/` (Keys and connections: `changing.dart`, `accounts.dart`,
  `texts_way.dart`, `trying.dart`, `tunnel.dart`, `card.dart`, and a file for each dialog the page opens,
  `key_dialog.dart`, `account_dialog.dart`, `way_in_dialog.dart` and the rest). Their classes are
  `_SettingsCore`, `_PrintersCore` and `_HubKeysCore`.
- `lib/stale_read.dart` when a screen reads again one thing the hub keeps for it (`Stale`, `StaleRead`): at
  once after the change feed said it changed, and now and then while nobody can say, never oftener; nothing
  answers and the screen keeps what it showed. The seven things the home screen keeps beside its checks go
  by it (`screens/orders/reads.dart`); `test/stale_read_test.dart` moves its clock.
- `lib/screens/between_the_sides.dart` keeps every screen clear of what a phone's camera and round corners
  take at its sides when it is held sideways (`BetweenTheSides`, `docs/window-size.md`).
- `lib/screens/check_list.dart` the check's rows as a list arranged by hand: a held dish lifts into a stack,
  dishes tapped fold out of the list and stack behind it like a fanned deck of cards (each still readable),
  the rows open room where it would land, and once let go it comes down onto that room and spreads into
  full rows. The stack is carried no higher than the foot of the check's top heading, which never moves.
- `lib/screens/comp_menu.dart` the comp menu a held price opens: the reasons the rules allow on one dish,
  what each gives, how much when the reason has a range, and taking a comp off again. On the check each
  choice on a dish is a line of its own with what it changes ("+0.50"), a discount follows the choices with
  what it took off, "(30.00)", and the dish's old price is struck through over the new one. A comp follows
  the dish through an edit: the new line says which line it replaces (`Line.replaces`), on the hub and in
  the estimate here.

## Phone

The app can be a phone on the restaurant's FreePBX: Settings, Phone, then the PBX address, this terminal's
extension and its secret. It registers over a secure WebSocket (port 8089) and carries the audio as WebRTC
media; a call rings as a banner over any screen, with a ring of its own on Mac, iPad, iPhone and Android alike
(`assets/sounds/ring.wav`, made by `python3 tool/make_ring.py`; it follows the ring volume on Android and plays
over the silent switch on iOS, since a terminal that is a phone has to ring). On a call the strip at the top
has Hold, Hang up, To go (a to-go order with the caller's number filled in) and More: a keypad whose digits go
to the other side as tones or name the extension to transfer the call to, and Mute. Picking up a call brings
up the last order the caller's number opened today (the hub finds it, `GET /orders/last?phone=`, by the
digits and the restaurant's day), so a customer calling back lands on their order; with none, the to-go
form opens with the number, the phone channel and the caller-ID name filled in. The PBX side, the device
steps and what is not there yet are in [`spikes/softphone`](../../spikes/softphone/README.md).

A desk phone can do the same for a screen: a manager links the phone's extension to the device's name under
Location settings, Desk phones, and a call taken on that phone opens the caller's order on that screen as if
the screen had taken the call (the hub watches the PBX for it; [`docs/desk-phones.md`](../../docs/desk-phones.md)).

Both reach a locked or sleeping screen too ([`docs/push-relay.md`](../../docs/push-relay.md)): a locked iPhone or
iPad rings on the system's call screen from a VoIP push the hub sends (Apple's push key goes on the hub with
`hubctl push apple`; a desk-phone pick-up arrives as a notification), a Galaxy keeps the app running with the
screen off while the phone is on or a desk phone is linked and lights up for a call, and a Mac keeps itself
awake. The Phone card under Settings says what the device still has to allow, with an Allow button.
