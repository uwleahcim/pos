/// What a person is asked before something is changed in Shipday from the Deliveries screen
/// (docs/shipday.md): who takes a delivery ([ShipdayDriverPicker]) and what it is marked as
/// ([ShipdayStepPicker]). Nothing is sent from here: each answers what was tapped.
library;

import 'package:material_ui/material_ui.dart';

import '../shipday.dart';
import 'theme.dart';

/// Who takes it: the drivers who are on shift in Shipday, as buttons, each with how many deliveries they
/// have that are not finished, the one with the least first. A tap on a name gives the delivery to that
/// driver. Like the POS's own picker for its own deliveries (`DriverPicker`), with Shipday's drivers.
class ShipdayDriverPicker extends StatelessWidget {
  const ShipdayDriverPicker({super.key, required this.order, required this.board});

  final ShipdayOrder order;
  final ShipdayBoard board;

  /// Asks, and answers who was tapped: null when nobody was.
  static Future<ShipdayDriver?> ask(BuildContext context, {required ShipdayOrder order, required ShipdayBoard board}) =>
      showDialog<ShipdayDriver>(
        context: context,
        builder: (_) => ShipdayDriverPicker(order: order, board: board),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final working = board.onShift;
    final off = board.offShift;
    return AlertDialog(
      key: const ValueKey('shipday-picker'),
      title: const Text('Who takes it?'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [order.title, if (order.address.trim().isNotEmpty) order.address.trim()].join(' · '),
                key: const ValueKey('shipday-picker-order'),
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              if (working.isEmpty)
                Text(
                  "No driver is on shift in Shipday. A driver goes on shift in Shipday's own app.",
                  key: const ValueKey('shipday-picker-none'),
                  style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final driver in working)
                      _PickTile(
                        key: ValueKey('shipday-pick-${driver.id}'),
                        driver: driver,
                        onTap: () => Navigator.of(context).pop(driver),
                      ),
                  ],
                ),
              const SizedBox(height: 12),
              Text(
                [
                  if (working.isNotEmpty) 'A tap gives it to that driver, and Shipday tells them.',
                  if (off.isNotEmpty)
                    'Off shift: ${[for (final driver in off.take(8)) driver.called].join(', ')}'
                        '${off.length > 8 ? ' and ${off.length - 8} more' : ''}.',
                ].join(' '),
                key: const ValueKey('shipday-picker-hint'),
                style: quiet,
              ),
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel'))],
    );
  }
}

/// What a delivery is marked as: the steps the hub lists for it from where it stands, as buttons, in the
/// order a delivery goes, each in the word Shipday's own apps show for it. The ones that say it will not be
/// delivered stand apart. A tap answers the step; nothing is sent from here.
class ShipdayStepPicker extends StatelessWidget {
  const ShipdayStepPicker({super.key, required this.order});

  final ShipdayOrder order;

  /// Asks, and answers the step that was tapped (Shipday's own word): null when none was.
  static Future<String?> ask(BuildContext context, {required ShipdayOrder order}) => showDialog<String>(
    context: context,
    builder: (_) => ShipdayStepPicker(order: order),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    const bad = {'FAILED_DELIVERY', 'INCOMPLETE'};
    final along = [
      for (final step in order.steps)
        if (!bad.contains(step)) step,
    ];
    final not = [
      for (final step in order.steps)
        if (bad.contains(step)) step,
    ];
    final ends = [
      for (final step in order.steps)
        if (shipdayEnds.contains(step)) step,
    ];
    final who = order.driver?.called;
    Widget tile(String step) => _StepTile(
      key: ValueKey('shipday-step-$step'),
      words: shipdayStateWords(step),
      bad: bad.contains(step),
      strong: step == 'ALREADY_DELIVERED',
      onTap: () => Navigator.of(context).pop(step),
    );
    return AlertDialog(
      key: const ValueKey('shipday-steps'),
      title: const Text('Mark it as…'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  order.title,
                  who == null ? 'nobody has it' : '$who has it',
                  'now: ${shipdayStateWords(order.state).toLowerCase()}',
                ].join(' · '),
                key: const ValueKey('shipday-steps-order'),
                style: theme.textTheme.bodyMedium,
              ),
              if (along.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [for (final step in along) tile(step)]),
              ],
              if (not.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text('It will not be delivered:', style: quiet),
                const SizedBox(height: 6),
                Wrap(spacing: 8, runSpacing: 8, children: [for (final step in not) tile(step)]),
              ],
              const SizedBox(height: 12),
              Text(
                [
                  if (along.any((step) => !shipdayEnds.contains(step)))
                    "A tap marks it in Shipday at once, as the driver's app does.",
                  if (ends.isNotEmpty)
                    '${[for (final step in ends) shipdayStateWords(step)].join(', ')} '
                        '${ends.length == 1 ? 'ends the delivery and asks' : 'end the delivery and ask'} first.',
                ].join(' '),
                key: const ValueKey('shipday-steps-hint'),
                style: quiet,
              ),
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel'))],
    );
  }
}

class _StepTile extends StatelessWidget {
  const _StepTile({super.key, required this.words, required this.onTap, this.bad = false, this.strong = false});

  final String words;
  final VoidCallback onTap;

  /// It says the delivery will not be made.
  final bool bad;

  /// It says the delivery was made.
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (fill, ink, edge) = bad
        ? (scheme.surface, scheme.error, scheme.error)
        : strong
        ? (scheme.primaryContainer, scheme.onPrimaryContainer, scheme.primaryContainer)
        : (scheme.surfaceContainerLow, scheme.onSurface, scheme.outlineVariant);
    return Material(
      color: fill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: edge),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 104, minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    words,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700, color: ink),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PickTile extends StatelessWidget {
  const _PickTile({super.key, required this.driver, required this.onTap});

  final ShipdayDriver driver;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 104, minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(driver.called, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                Text(
                  driver.orders == 0 ? 'free' : '${driver.orders} out',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: PosTheme.tabular,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
