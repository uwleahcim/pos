import 'package:material_ui/material_ui.dart';

import '../left_open.dart';

/// What a list of checks ends with while open ones are older than it goes back (docs/left-open.md): how many
/// they are, and a tap lists them. Under the last row, or under the words of a list that is empty; on a card of
/// a report at its [alignment], where the card's other buttons begin.
class LeftOpenLine extends StatelessWidget {
  const LeftOpenLine({super.key, required this.count, required this.onTap, this.alignment = Alignment.center});

  final int count;
  final VoidCallback onTap;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => Align(
    alignment: alignment,
    child: TextButton.icon(
      key: const ValueKey('left-open-line'),
      onPressed: onTap,
      icon: const Icon(Icons.history, size: 20),
      label: Text(leftOpenWords(count), textAlign: TextAlign.center),
    ),
  );
}
