import 'package:material_ui/material_ui.dart';

import 'keeps_its_taps.dart';
import 'words_room.dart';

/// A row of a page that says something and ends in a button of words: a screen that was enrolled with **Take back**,
/// what went wrong with **Start over**. Where the button would leave the words less than [leastWords] it goes under
/// them, at the row's end, and they have the whole width (docs/how-much-fits.md, "A row of a list"). Beside them it
/// is what a [ListTile] has at its end.
class RowWithButton extends StatelessWidget {
  const RowWithButton({
    super.key,
    this.leading,
    this.leadingWide = 24,
    required this.title,
    required this.says,
    this.button,
    this.buttonKey,
    this.tonal = false,
    this.onPressed,
    this.onTap,
    this.dense = false,
    this.top = false,
    this.padding,
  });

  /// The least the words keep beside the button, in type of the usual size; larger type asks for as much more. It is
  /// more than a row of a list of things to tap keeps for a name: what such a row says is a sentence.
  static const leastWords = 128.0;

  final Widget? leading;
  final double leadingWide;
  final Widget title;

  /// What stands under the title: a sentence as a rule.
  final Widget says;

  /// What the button says; null where the row has none.
  final String? button;
  final Key? buttonKey;

  /// Whether the button is the filled kind.
  final bool tonal;

  /// Null while the button cannot be pressed.
  final VoidCallback? onPressed;

  /// What a tap on the row itself does; one on the button is never one on the row, gray or not.
  final VoidCallback? onTap;

  final bool dense;

  /// Whether the sign and the button stand at the top of the row, by its title, and not in its middle: a row that
  /// says much.
  final bool top;

  /// How far it keeps from its sides; as a rule what the rows beside it keep in a group of the settings, and elsewhere
  /// what a [ListTile] keeps.
  final EdgeInsets? padding;

  ListTile _row(EdgeInsetsGeometry sides, Widget? end) => ListTile(
    dense: dense,
    contentPadding: sides,
    leading: leading,
    title: title,
    subtitle: says,
    isThreeLine: top,
    trailing: end,
    onTap: onTap,
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final sides = padding ?? ListTileTheme.of(context).contentPadding ?? const EdgeInsets.only(left: 16, right: 24);
      final button = this.button;
      if (button == null) return _row(sides, null);
      final style = Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700); // a button's
      final end = wordsWide(context, button, style) + 2 * (tonal ? 22 : 14);
      final sign = leading == null ? 0 : leadingWide + 16;
      final left = box.maxWidth - sides.horizontal - sign - 16 - end;
      final beside = left >= MediaQuery.textScalerOf(context).scale(leastWords);
      final press = tonal
          ? FilledButton.tonal(key: buttonKey, onPressed: onPressed, child: Text(button))
          : TextButton(key: buttonKey, onPressed: onPressed, child: Text(button));
      if (beside) return _row(sides, onTap == null ? press : KeepsItsTaps(child: press));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          _row(sides, null),
          // (it ends where it does beside them)
          Padding(
            padding: EdgeInsets.only(right: sides.resolve(Directionality.of(context)).right, bottom: 4),
            child: press,
          ),
        ],
      );
    },
  );
}
