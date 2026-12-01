import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The key of a keyboard that sends a PIN waiting for OK: what [padKeyOf] says for Enter.
const padEnter = 'OK';

const _row = [
  LogicalKeyboardKey.digit0,
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6,
  LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8,
  LogicalKeyboardKey.digit9,
];

const _keypad = [
  LogicalKeyboardKey.numpad0,
  LogicalKeyboardKey.numpad1,
  LogicalKeyboardKey.numpad2,
  LogicalKeyboardKey.numpad3,
  LogicalKeyboardKey.numpad4,
  LogicalKeyboardKey.numpad5,
  LogicalKeyboardKey.numpad6,
  LogicalKeyboardKey.numpad7,
  LogicalKeyboardKey.numpad8,
  LogicalKeyboardKey.numpad9,
];

/// What a key pressed on a keyboard is to the sign-in pad: one of the pad's own keys ('0' to '9', '⌫' for
/// one digit back, 'C' for all of them), [padEnter] for Enter, or null for a key the pad has no use for.
///
/// Anything that types like a keyboard counts: the keyboard of a Mac, one plugged into or paired with an
/// iPad or an Android tablet, a number pad on a cable.
///
/// - A digit is the digit the key types, wherever it is on the keyboard: the row over the letters, the
///   number pad, or a layout that wants Shift for its digits. The number pad's keys are digits with Num
///   Lock off too, when they type nothing: the pad has no other use for them.
/// - Backspace and Delete take one digit back; Escape and Clear, all of them. An Apple keyboard has Clear
///   on its number pad where others have Num Lock, and a Mac, an iPad and an iPhone report it as Num Lock:
///   on those ([platform], the device's own when not given) that key is Clear.
/// - A key pressed with Command, Control or Alt is a shortcut and not a digit.
String? padKeyOf(KeyEvent event, {HardwareKeyboard? keyboard, TargetPlatform? platform}) {
  final held = keyboard ?? HardwareKeyboard.instance;
  if (held.isMetaPressed || held.isControlPressed || held.isAltPressed) return null;
  final key = event.logicalKey;
  if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) return padEnter;
  if (key == LogicalKeyboardKey.backspace || key == LogicalKeyboardKey.delete) return '⌫';
  if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.clear) return 'C';
  final on = platform ?? defaultTargetPlatform;
  if (key == LogicalKeyboardKey.numLock && (on == TargetPlatform.macOS || on == TargetPlatform.iOS)) return 'C';
  final typed = event.character;
  if (typed != null && typed.length == 1 && '0123456789'.contains(typed)) return typed;
  final onKeypad = _keypad.indexOf(key);
  if (onKeypad >= 0) return '$onKeypad';
  // The row's own key with nothing typed (a platform that leaves the character out); with Shift on a
  // keyboard whose row types '!' for it, the character is there and is no digit.
  final onRow = typed == null ? _row.indexOf(key) : -1;
  return onRow >= 0 ? '$onRow' : null;
}
