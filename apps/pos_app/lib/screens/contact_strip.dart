import 'package:material_ui/material_ui.dart';

import '../calls.dart';
import '../texts.dart';
import 'bar_note.dart';
import 'calls_sheet.dart';
import 'compact.dart';
import 'texts_screen.dart';

/// On an order with a customer's number: the way to the conversation by text with them, and to the phone
/// calls recorded with that number, on ONE line. It is there from the moment the check is drawn, and each
/// half has its place whether it has anything to say yet: a call that ends while the order is still being
/// rung in, or a text the customer sends, fills its half and moves nothing (docs/nothing-shifts.md). They
/// were two lines, each of which dropped in under the bar when its answer came.
///
/// With only one of the two on at this location (no Twilio account, or no phone server whose recordings
/// the hub reads) the line is that one alone, as it always was.
class ContactStrip extends StatelessWidget {
  const ContactStrip({
    super.key,
    required this.name,
    required this.thread,
    required this.calls,
    required this.noCalls,
    required this.listens,
    this.ready,
    required this.onText,
    required this.onCalls,
  });

  /// The customer's name as the order has it.
  final String name;

  /// The conversation with them; null where nobody here may text them.
  final TextThread? thread;

  /// What became of the ready text of an order from the old DOS POS; null on any other order.
  final ReadyText? ready;

  final OrderCalls calls;

  /// What the line of the calls alone says while there is none to show.
  final String noCalls;

  /// Whether the line keeps a place for the calls: the hub reads a phone server's recordings, so one may
  /// come for this order at any time.
  final bool listens;

  final VoidCallback onText;
  final VoidCallback onCalls;

  /// Whether an order has this line at all.
  static bool shows({
    required TextThread? thread,
    ReadyText? ready,
    required OrderCalls calls,
    required bool listens,
  }) => thread != null || ready != null || !calls.isEmpty || listens;

  @override
  Widget build(BuildContext context) {
    final thread = this.thread;
    if (thread == null && ready == null) {
      // the calls alone: the line they always had, with nothing in it until there is one
      return calls.isEmpty ? _NoCalls(noCalls) : CallsStrip(calls: calls, onTap: onCalls);
    }
    final text = TextStrip(name: name, thread: thread, ready: ready, onTap: onText);
    if (!listens && calls.isEmpty) return text;
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: text),
            VerticalDivider(width: 1, thickness: 1, color: scheme.outlineVariant),
            _CallsHalf(calls: calls, onTap: onCalls),
          ],
        ),
      ),
    );
  }
}

/// The calls' half of the line: as wide with no call, one call or ninety, so the half beside it never
/// moves. A wide screen says "2 recorded calls"; a phone the number alone.
class _CallsHalf extends StatelessWidget {
  const _CallsHalf({required this.calls, required this.onTap});

  final OrderCalls calls;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurface, fontWeight: FontWeight.w600);
    final wide = !compact(context);
    final count = calls.calls.length;
    String said(int count) => wide ? callsCount(count) : '$count';
    // its room is that of the most it ever says, whatever it says now: the two signs, the words, the gaps
    const signs = 16.0, edge = 12.0, afterSign = 6.0, beforeListen = 10.0;
    final room =
        edge +
        signs +
        afterSign +
        wordsWide(context, said(888), style) +
        beforeListen +
        wordsWide(context, 'Listen', style) +
        signs +
        edge +
        1; // (and a hair, for a width that does not come out whole)
    return Material(
      key: const ValueKey('calls-strip'),
      color: scheme.surfaceContainerHighest,
      child: InkWell(
        onTap: count == 0 ? null : onTap,
        child: SizedBox(
          width: room,
          child: count == 0
              ? null
              : Padding(
                  key: const ValueKey('calls-listen'),
                  padding: const EdgeInsets.symmetric(horizontal: edge, vertical: 4),
                  child: Row(
                    children: [
                      Icon(Icons.graphic_eq, size: signs, color: scheme.onSurfaceVariant),
                      const SizedBox(width: afterSign),
                      Expanded(
                        child: Text(said(count), maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
                      ),
                      const SizedBox(width: beforeListen),
                      Text('Listen', maxLines: 1, style: style?.copyWith(color: scheme.primary)),
                      Icon(Icons.chevron_right, size: signs, color: scheme.primary),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// The line of an order nobody can be texted about, on a hub that reads recordings, while there is no call with
/// its number to show: its room, and why there is nothing in it.
class _NoCalls extends StatelessWidget {
  const _NoCalls(this.says);
  final String says;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600);
    return Material(
      key: const ValueKey('calls-strip'),
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          children: [
            Icon(Icons.graphic_eq, size: 16, color: scheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(says, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
            ),
          ],
        ),
      ),
    );
  }
}
