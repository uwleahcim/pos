# Keeping the screen on, and brightness that follows the room

Two settings of each device, under **Settings › Screen & brightness**:

- **Keep the screen on**: the screen never dims or turns off by itself.
- **Brightness follows the room**: the screen is dimmed and brightened with the room's light, by the
  device's own automatic brightness.

Both are off on every device to start, and each device keeps its own: the kitchen screen can stay on all
night while the office iPad sleeps as it always has.

## Keep the screen on

Turn the switch on and tap **Save**. From then on the device's own idle timer neither dims this screen nor
turns it off:

| Device | How long it holds |
| --- | --- |
| Android phone or tablet | While the app is open on the screen. Switch to another app and the device's own timer counts again. |
| iPhone or iPad | While the app is open on the screen, the same. |
| Mac | While the app runs, even behind other windows. The Mac does not go to sleep by itself either. |

What it does not do:

- It does not change how bright the screen is. Where **Brightness follows the room** is on, that goes on
  working: a screen kept on still dims in a dark room and brightens in a light one.
- It does not stop **Lock this screen when idle** (`idle-lock.md`). A screen kept on still locks after its
  minutes; the pad simply stays lit.
- The power button, closing a laptop's lid, and **Sleep** from a Mac's Apple menu still put the device to
  sleep.

A device whose phone is on, or that has a desk phone linked, was already held awake for calls
(`push-relay.md`); that goes on as before, whatever this switch says, and switching this off does not let go
of the phone's hold.

## Brightness follows the room

The app does this the device's own way, never by measuring the light itself: it leaves the brightness to
the system's automatic brightness, which reads the device's light sensor, and it never sets a brightness of
its own (that would switch the system's off). What the app can do about the system's setting depends on the
device:

### Android

The switch turns on Android's **Adaptive brightness** and keeps it on: each time the app comes to the front
it is switched on again if somebody switched it off.

Android asks once for this. With the switch on, the row shows **Allow**, which opens **Modify system
settings** for POS; turn it on there and come back. Until then nothing is changed.

Switched off again, the app turns adaptive brightness back off only if the app was the one that turned it
on; a device that had it on before is left with it on.

A device with no light sensor says so, and the switch stays off.

### iPhone and iPad

Apple lets no app switch automatic brightness, or even read whether it is on. The row says where it is:
**Settings › Accessibility › Display & Text Size › Auto-Brightness**. It is on unless somebody turned it off.

### Mac

Apple lets no app switch it either. The row says where it is, and **Open** goes there: **System Settings ›
Displays › Automatically adjust brightness**. Only a display with a light sensor has it: a MacBook's, an
iMac's, an Apple Studio Display. A Mac mini on another make of display usually has nothing to follow the
room with.

## Good to know

- Each device keeps its pick on itself (`keep_screen_on` and `adjust_to_room` in its preferences); nothing
  goes to the hub.
- Anybody who can open the device's Settings can change both, as with the device's name.
- Not tried on the real devices from here.

## For developers

- `Settings.keepScreenOn`, `Settings.adjustToRoom`, `saveKeepScreenOn`, `saveAdjustToRoom`.
- `lib/screen_light.dart`: `ScreenLight`, over the method channel `org.chinasky.pos/screen` (`keepOn`,
  `room`, `adjustToRoom`, `allow`, `openDisplaySettings`); `RoomLight` is what a device answers of its
  automatic brightness (`way`, `sensor`, `automatic`, `allowed`). `ScreenAwake` tells the device both
  settings at the start, each again as it changes, and both again on the app's resume (`main.dart`), since
  iOS can let go of a screen kept on while the app was away.
- The native sides:
  - Android, `ScreenChannel.kt`: the window's `FLAG_KEEP_SCREEN_ON`; `SCREEN_BRIGHTNESS_MODE` set to
    automatic once `Settings.System.canWrite` (the `WRITE_SETTINGS` permission in the manifest, granted on
    the system's page); what it turned on itself is remembered in its own preferences (`pos_screen`).
  - iOS, `AppDelegate.swift`, `ScreenLight`: `isIdleTimerDisabled`, through `IdleTimer`, which holds the
    phone's reason and this setting's apart, so either keeps the screen lit.
  - macOS, `MainFlutterWindow.swift`, `ScreenLight`: an activity with `idleDisplaySleepDisabled` (the dim
    before display sleep goes with it) and `idleSystemSleepDisabled`; Displays opened by its
    `x-apple.systempreferences:` address.
- The Settings rows: `lib/screens/settings/light.dart`.
- Tests: `apps/pos_app/test/screen_light_test.dart`.
