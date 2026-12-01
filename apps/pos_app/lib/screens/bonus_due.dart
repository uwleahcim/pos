import 'package:material_ui/material_ui.dart';

import '../points.dart' show pointsShort;

/// The bonus that is due a guest, small beside who they are: "+50 pts for coming back", or "+50 pts for a
/// first visit" where their number is new ([what] says which). It goes with the next check they pay, so
/// whoever has them in front of them can say it: on the check's strip and beside a party that sits at the
/// table (docs/points.md, "The bonus on the order"), and at the host stand on a reservation of today and on
/// a party on the waitlist ("The bonus in the host's book"). A count and nothing else of the guest.
///
/// [then] stands after the words and stays on their line. [style] is the words' own where the ones around
/// them are larger than a label's; the words are always in the colour of what is written, never a warning's.
class BonusDue extends StatelessWidget {
  const BonusDue({super.key, required this.points, required this.what, this.then, this.style});

  static const forComingBack = 'for coming back';
  static const forAFirstVisit = 'for a first visit';

  final int points;
  final String what;
  final Widget? then;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final words = (style ?? theme.textTheme.labelSmall)?.copyWith(
      color: theme.colorScheme.onSurface,
      fontWeight: FontWeight.w600,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.redeem_outlined, size: 13, color: theme.colorScheme.onSurface),
        const SizedBox(width: 2),
        Flexible(
          child: Text('+${pointsShort(points)} $what', maxLines: 1, overflow: TextOverflow.ellipsis, style: words),
        ),
        if (then != null) ...[const SizedBox(width: 6), then!],
      ],
    );
  }
}

/// The bonus that is due a party, in full, on the party opened at the host stand: "50 points for coming
/// back, on the next check they pay" ([words], from `bonusDueWords`). It wraps where the sheet is narrow.
class BonusDueLine extends StatelessWidget {
  const BonusDueLine(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(Icons.redeem_outlined, size: 18, color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(width: 6),
        Expanded(child: Text(words, style: theme.textTheme.bodyLarge)),
      ],
    );
  }
}
