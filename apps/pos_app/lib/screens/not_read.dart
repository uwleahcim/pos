import 'package:material_ui/material_ui.dart';

import '../api.dart';
import 'middle_words.dart';

/// What a place says in its middle when it could not be filled (`MiddleWords`, docs/one-look.md). [what]
/// names what would be there: "The menu". Either no hub answered, which the top bar says too, or one did
/// and would not give it: then the hub's own words go along, since they are all anybody has to go on.
String notRead(ApiException err, String what) {
  if (err.status == null) return '$what could not be read.';
  return '$what could not be read. The hub said: ${(err.detail?['message'] as String?) ?? err.message}';
}

/// A place the hub could not fill, drawn the one way (docs/one-look.md, "A place the hub could not fill"):
/// the sign of a hub that is away, the [words] in the middle, and Try again outlined under them, which asks
/// again ([onAgain]). Every screen, pane and dialog that could not be read is drawn with this.
///
/// A hub that answers but is too old to have the thing ([older]) gets the sign of an update. Asking it again
/// is of no use, so such a place usually has no [onAgain], and then no button.
class NotRead extends StatelessWidget {
  const NotRead({super.key, required this.words, this.wordsKey, this.onAgain, this.older = false, this.snug = false});

  /// What could not be read, and why where a hub said why ([notRead]).
  final String words;

  /// The key of the words themselves, where something reads them by it.
  final Key? wordsKey;

  /// Asks again. Null where asking again cannot help.
  final VoidCallback? onAgain;

  /// The hub answered, and is older than what was asked for.
  final bool older;

  /// As tall as what it says, and no taller: in a dialog, which takes its height from what is in it.
  final bool snug;

  @override
  Widget build(BuildContext context) => MiddleWords(
    icon: older ? Icons.system_update_alt : Icons.cloud_off_outlined,
    words: words,
    wordsKey: wordsKey,
    snug: snug,
    under: onAgain == null ? null : OutlinedButton(onPressed: onAgain, child: const Text('Try again')),
  );
}
