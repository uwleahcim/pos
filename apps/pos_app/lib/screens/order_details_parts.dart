import 'package:material_ui/material_ui.dart';

import '../reservations.dart';
import 'theme.dart';

/// Parts of a to-go order's details (order_details.dart) that stand by themselves: they ask nothing of the
/// details' own state but what they are handed. They are here because that file is as long as a file may be
/// (`backend/tests/test_code_health.py`), and whatever is added to it has to make room for itself.

/// How wide the details are where they lie over the check and the menu: a whole phone held upright, a column
/// at the left of anything wider. A phone's own line over them is as wide, held sideways too, so its arrow
/// stands at the end of what it opens.
double detailsWide(double room) => room < 560 ? room : 520;

/// How high a phone's slim line of the details is, as the details lay it out: 7 over and under its words,
/// and never less than its arrow of 20 with 5 around it.
double slimLineTall(BuildContext context, ThemeData theme) {
  // (measured with a letter in it: a line of no letters comes out a point lower with large type)
  final line = TextPainter(
    text: TextSpan(text: 'A', style: theme.textTheme.bodySmall),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final words = 14 + line.height;
  line.dispose();
  return words > 30 ? words : 30;
}

/// The tables the number has booked, each a way to it in the book: the call may be about one. When it is
/// for, over what it is; whose it is too, when that is not the name in the box above ([name], followed as it
/// is typed).
class CallerTablesCard extends StatelessWidget {
  const CallerTablesCard({super.key, required this.tables, required this.name, this.onBooking});

  final CallerTables tables;
  final TextEditingController name;

  /// Opens one of them in the reservation book; null where the screen has no way there.
  final void Function(Booking booking)? onBooking;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ink = scheme.onSecondaryContainer;
    final onBooking = this.onBooking;
    return Column(
      key: const ValueKey('caller-tables'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final booking in tables.booked)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Material(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(10),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('caller-table-open:${booking.id}'),
                onTap: onBooking == null ? null : () => onBooking(booking),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                  child: Row(
                    children: [
                      Icon(Icons.event_rounded, size: 20, color: ink),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              callerTableWhen(booking, tables.today),
                              key: ValueKey('caller-table:${booking.id}'),
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: ink,
                                fontWeight: FontWeight.w700,
                                fontFeatures: PosTheme.tabular,
                              ),
                            ),
                            // whose it is follows the name as it is typed
                            ListenableBuilder(
                              listenable: name,
                              builder: (context, _) => Text(
                                callerTableWhat(booking, asName: name.text),
                                key: ValueKey('caller-table-what:${booking.id}'),
                                style: theme.textTheme.bodySmall?.copyWith(color: ink),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Tooltip(
                        message: 'Open in the reservation book',
                        child: Icon(Icons.chevron_right, color: ink),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
