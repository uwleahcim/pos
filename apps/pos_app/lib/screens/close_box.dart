import 'package:material_ui/material_ui.dart';

/// Closes the box (or the page) that [context] stands in, with [said], once the hub has what was typed in it:
/// that one, whatever happened while the hub was being told.
///
/// A picker opened over it meanwhile goes with it. `Navigator.pop` would close the picker in its place, with a
/// word the picker does not know, and leave the box standing there, saved, with its buttons off. And where
/// somebody left it meanwhile, nothing is closed: `Navigator.pop` would close the page under it.
void closeBox(BuildContext context, [Object? said]) {
  final box = ModalRoute.of(context);
  if (box != null && !box.isActive) return;
  final navigator = Navigator.of(context);
  if (box != null) navigator.popUntil((route) => route == box);
  navigator.pop(said);
}

/// Whether the screen (or the box) that [context] stands in is the one in front, with nothing opened over it.
/// Asked once the hub has answered, before the box opens that waited for the answer.
///
/// On a hub that lags whoever saw nothing happen taps something else, and the first box came up over the second.
/// What opened first stands, and nothing comes over it any more (docs/a-second-tap.md; that the same tap opens
/// one box, however often it is made, is `OneTap`'s to see to).
bool inFront(BuildContext context) => ModalRoute.of(context)?.isCurrent ?? true;
