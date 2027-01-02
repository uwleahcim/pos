part of '../order_screen.dart';

/// What the guests cannot have, in a red strip under the app bar for as long as the order carries an
/// allergy: "Table: Peanuts · Seat 2: Sesame - no oyster sauce". A tap opens them to change.
class _AllergyStrip extends StatelessWidget {
  const _AllergyStrip({required this.words, required this.onTap});

  final String words;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      key: const ValueKey('allergy-strip'),
      color: scheme.errorContainer,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              Icon(Icons.warning_amber_rounded, size: 18, color: scheme.onErrorContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'ALLERGY  $words',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onErrorContainer,
                    fontWeight: FontWeight.w700,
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

/// The day and time an order for later is for, and on a catering order what its event needs, in one line
/// under the bar: "For Sat, Nov 21, 12:00 PM · 30 guests · Delivery · 12 Main St". An order that is brought to
/// the customer says so here too, for now or for later, with where it goes and the note for the driver:
/// "Delivery · 12 Elm St, Winchester · Ring twice, side door" (docs/delivery.md). A tap changes them.
class _WhenStrip extends StatelessWidget {
  const _WhenStrip({required this.order, this.onTap, this.onPack});

  final Order order;
  final VoidCallback? onTap;

  /// Prints the order's pack sheet; null while there is nothing to pack, or one is on its way.
  final VoidCallback? onPack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final delivery = order.isDelivery;
    final later = order.forLater && order.promisedAt != null;
    final words = [
      // what Shipday said of it that the check does not say itself (delivered while money is due, failed):
      // first, where the two lines of the strip never cut it off
      ?order.shipdaySays,
      if (later) 'For ${whenFor(order.promisedAt!, DateTime.now())}',
      if (order.isCatering || delivery) order.event.words,
      if (delivery && order.event.address.isEmpty) 'no address yet',
      // it left: who has it, and since when
      if (order.isOut)
        [
          'out',
          if (order.driver.isNotEmpty) 'with ${driverCalled(order.driver, order.driverId)}',
          if (order.outAt != null) 'since ${clockTime(order.outAt!)}',
        ].join(' '),
    ].join(' · ');
    final style = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurface, fontWeight: FontWeight.w600);
    return Material(
      key: const ValueKey('when-strip'),
      color: scheme.surfaceContainerHighest, // plain, like the customer's note: red is the allergy strip's
      child: Row(
        children: [
          Expanded(
            // the tap opens the details' sheet, or leaves it open: it is not a tap elsewhere, which puts the
            // sheet away
            child: TapRegion(
              groupId: OrderDetails.taps,
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  child: Row(
                    children: [
                      Icon(
                        later ? Icons.event_outlined : Icons.delivery_dining_outlined,
                        size: 16,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        // A delivery's line has the room of its two lines whatever it says: a driver who
                        // takes it and what Shipday says of it come by themselves, and may not make the line
                        // taller under a finger (docs/nothing-shifts.md).
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: delivery ? linesTall(context, 2, style) : 0),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: UnbrokenText(words, maxLines: 2, overflow: TextOverflow.ellipsis, style: style),
                          ),
                        ),
                      ),
                      if (onTap != null) Icon(Icons.edit_outlined, size: 14, color: scheme.onSurfaceVariant),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // the paper to pack the order by: beside what the order is for, not one more button in the bar.
          // A wide screen has the room to say what it is; a phone shows the sign alone.
          if (MediaQuery.sizeOf(context).width >= 720)
            Tooltip(
              message: 'Print the pack sheet',
              child: TextButton.icon(
                key: const ValueKey('pack-sheet'),
                onPressed: onPack,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  minimumSize: const Size(44, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                icon: const Icon(Icons.fact_check_outlined, size: 18),
                label: const Text('Pack sheet'),
              ),
            )
          else
            IconButton(
              key: const ValueKey('pack-sheet'),
              tooltip: 'Print the pack sheet',
              onPressed: onPack,
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 44, minHeight: 30),
              iconSize: 18,
              icon: const Icon(Icons.fact_check_outlined),
            ),
        ],
      ),
    );
  }
}
