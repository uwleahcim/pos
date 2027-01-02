import 'package:material_ui/material_ui.dart';

/// What is in a box and is longer than the box, with its [foot] in view under it however far the rest is scrolled: how
/// many of a dish and what they come to, or what is missing before there is a sum. Under everything there is to pick
/// it was out of sight on every device, with a grey button beside it and nothing that said why.
///
/// Where the rest would be left with next to nothing (a small phone with its keyboard up) the foot goes with it, at its
/// end. What is typed in stays where it is in the tree either way: it keeps its words and the keyboard.
class FootInView extends StatelessWidget {
  const FootInView({super.key, required this.foot, required this.child});

  final Widget foot;
  final Widget child;

  /// How high the place of both has to be, at the usual size of type, for the foot to have one of its own.
  static const _least = 200.0;

  static const _gap = SizedBox(height: 14);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) {
      final stays = room.maxHeight >= MediaQuery.textScalerOf(context).scale(_least);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  child,
                  if (!stays) ...[_gap, foot],
                ],
              ),
            ),
          ),
          if (stays) ...[_gap, foot],
        ],
      );
    },
  );
}
