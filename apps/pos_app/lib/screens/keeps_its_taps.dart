import 'package:material_ui/material_ui.dart';

/// Buttons on a row or a card that is tapped itself: what is tapped here is theirs alone.
///
/// A button that is gray for the moment takes no tap, and Flutter hands it on to what the button lies on: **Put
/// back** on a reservation, pressed again while the hub was asked, opened the party's page over the list
/// (docs/a-second-tap.md, "A button that is gray").
class KeepsItsTaps extends StatelessWidget {
  const KeepsItsTaps({super.key, required this.child});

  final Widget child;

  static void _nothing() {}

  // (of two that hear a tap the one further in has it: a button that is not gray)
  @override
  Widget build(BuildContext context) =>
      GestureDetector(behavior: HitTestBehavior.opaque, excludeFromSemantics: true, onTap: _nothing, child: child);
}
