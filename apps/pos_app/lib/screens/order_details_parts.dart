import 'package:material_ui/material_ui.dart';

import '../clock.dart';
import '../customers.dart';
import '../money.dart' show dollars;
import '../reservations.dart';
import '../words.dart' show capital;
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

/// An order the customer placed before, and the way to ring its dishes in again: when it was and what it came to
/// beside the button, and the dishes under them across the whole width. On a phone the details are narrow, and
/// the dishes are what the customer is asked about.
class PastOrderRow extends StatelessWidget {
  const PastOrderRow(this.past, {super.key, required this.now, this.onAgain});

  final PastOrder past;
  final DateTime now;

  /// Rings the same dishes in; null where the screen cannot.
  final VoidCallback? onAgain;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  [
                    if (past.openedMs case final opened?)
                      capital(dayGone(DateTime.fromMillisecondsSinceEpoch(opened), now)),
                    if (past.total.isNotEmpty) dollars(past.total),
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(fontFeatures: PosTheme.tabular),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                key: ValueKey('again:${past.orderId}'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: onAgain,
                child: const Text('Same again'),
              ),
            ],
          ),
          Text(
            past.dishes,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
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

/// When an order to go is for, in a word at the end of its slim line on a phone: a tap brings its buttons [out] under
/// the line, the next one puts them away. (A catering order's day and time are with the rest of its event, under the
/// arrow: a tap opens that.)
class WhenWord extends StatelessWidget {
  const WhenWord(
    this.says, {
    super.key,
    required this.sign,
    required this.missing,
    required this.out,
    required this.onTap,
  });

  final String says;

  /// There is room for the clock before it.
  final bool sign;

  /// It has a time to be named, and none is yet.
  final bool missing;
  final bool out;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      expanded: out,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 7, 4, 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (sign) ...[
                Icon(Icons.schedule, size: 15, color: out ? scheme.primary : scheme.onSurfaceVariant),
                const SizedBox(width: 4),
              ],
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 104),
                child: Text(
                  says,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: missing
                        ? scheme.error
                        : out
                        ? scheme.primary
                        : scheme.onSurface,
                    fontFeatures: PosTheme.tabular,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
