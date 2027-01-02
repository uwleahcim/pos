import 'package:material_ui/material_ui.dart';

import 'compact.dart';
import 'unbroken_text.dart';

/// An answer of a small question that is answered by picking one of a few (`SimpleDialog`: "Ask for which options?"):
/// a row as tall as a finger needs. Flutter's own is 36 high, one right under the other, and a finger between two of
/// them took either (docs/how-much-fits.md, "What a finger needs").
class PickRow extends StatelessWidget {
  const PickRow(this.words, {super.key, required this.onPressed});

  final String words;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SimpleDialogOption(
    onPressed: onPressed,
    padding: EdgeInsets.symmetric(horizontal: boxSide(context), vertical: 12),
    child: UnbrokenText(words), // ("3 prices · last day Fri, Jan 1, 2027")
  );
}
