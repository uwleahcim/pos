import 'package:material_ui/material_ui.dart';

/// The warning that is showing or about to, by the messenger it was said on: the one message that is read
/// to its end.
final _standing = Expando<ScaffoldFeatureController<SnackBar, SnackBarClosedReason>>();

/// What was said while a warning showed, by messenger: only the newest waits, and it is said when the
/// warning has gone.
final _waiting = Expando<SnackBar>();

/// The one way a screen says a passing message at the foot of the screen (docs/one-look.md, "A message at
/// the foot takes the place of the one before").
extension Saying on ScaffoldMessengerState {
  /// Says [bar] in place of the message that is showing: the newest is read at once, and none waits its turn
  /// behind another. A message shown with `showSnackBar` waited four seconds behind each one before it, and
  /// for good behind one with a button, which Flutter keeps up until it is tapped.
  ///
  /// A [warning] (an allergy on the check) is the one message that is not cut short. What is said while it
  /// shows waits for it, the newest only; a warning itself waits for nothing.
  void say(SnackBar bar, {bool warning = false}) {
    if (_standing[this] != null && !warning) {
      _waiting[this] = bar;
      return;
    }
    clearSnackBars(); // the one that shows goes out, and nothing stays in line behind it
    final said = showSnackBar(bar);
    if (!warning) return;
    _standing[this] = said;
    said.closed.whenComplete(() {
      if (!identical(_standing[this], said)) return; // a newer warning took its place
      _standing[this] = null;
      final next = _waiting[this];
      _waiting[this] = null;
      if (next != null && mounted) say(next);
    });
  }

  /// Takes away what shows and what waits: somebody else is at the screen now.
  void hush() {
    _standing[this] = null;
    _waiting[this] = null;
    clearSnackBars();
  }
}
