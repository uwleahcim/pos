import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../money.dart';
import '../not_added.dart';
import '../order_ops.dart';
import '../outbox.dart';
import 'compact.dart';
import 'theme.dart';

/// Says what goes back to the guest once the payment [paid] was rung in through [outbox]: the change, when
/// more cash was handed over than was taken. Nothing is said, and nothing waited for, where there is none.
Future<void> showChange(BuildContext context, {required Outbox outbox, required Op paid}) async {
  final tendered = paid.$2['tendered'];
  if (tendered == null || cents('$tendered') <= cents('${paid.$2['amount']}')) return;
  await showDialog<void>(
    context: context,
    builder: (_) => _ChangeBox(outbox: outbox, paid: paid.$2),
  );
}

/// The change, at the tap and not an answer later: whoever has the cash in hand waits for no hub. The hub
/// may still say that the check was paid already, to somebody else (docs/voids.md, "A check that is paid
/// already"). Then no money was taken for it, and the box says that all of it goes back, and why, in the room
/// it has: the button under it stays where it is. Done is the word of somebody who read it, so the line that
/// says the same at the foot of the screen goes with the box.
class _ChangeBox extends StatefulWidget {
  const _ChangeBox({required this.outbox, required this.paid});
  final Outbox outbox;
  final Map<String, dynamic> paid; // the payment as it was rung in

  @override
  State<_ChangeBox> createState() => _ChangeBoxState();
}

class _ChangeBoxState extends State<_ChangeBox> {
  ({Object? step, String why})? _refused; // why the hub did not write it down, once it said so

  @override
  void initState() {
    super.initState();
    _refused = _said();
    widget.outbox.addListener(_heard);
  }

  @override
  void dispose() {
    widget.outbox.removeListener(_heard);
    super.dispose();
  }

  ({Object? step, String why})? _said() => paymentNotAdded(widget.outbox.notAdded, widget.paid['payment_id']);

  void _heard() {
    final said = _said();
    if (said != null && said != _refused) setState(() => _refused = said);
  }

  void _done() {
    Navigator.of(context).pop();
    if (_refused case final refused?) unawaited(widget.outbox.dismiss([refused.step]));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (tendered, amount) = ('${widget.paid['tendered']}', '${widget.paid['amount']}');
    final refused = _refused;
    final style = theme.textTheme.bodyMedium;
    final line = MediaQuery.textScalerOf(context).scale(style?.fontSize ?? 14) * (style?.height ?? 1.43);
    return AlertDialog(
      scrollable: true,
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context),
      // both are laid out and one is drawn: the box has the room of either from the start
      title: IndexedStack(
        key: const ValueKey('change-due'),
        index: refused == null ? 0 : 1,
        children: [
          for (final words in [
            'Change ${dollars(money(cents(tendered) - cents(amount)))}',
            'Give back ${dollars(tendered)}',
          ])
            Text(words, style: theme.dialogTheme.titleTextStyle?.copyWith(fontFeatures: PosTheme.tabular)),
        ],
      ),
      content: SizedBox(
        width: 320,
        height: 2 * line, // what the hub says of it may take two lines
        child: Text(
          refused?.why ?? '${dollars(tendered)} handed over for ${dollars(amount)}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: style?.copyWith(color: refused == null ? null : theme.colorScheme.error),
        ),
      ),
      actions: [FilledButton(onPressed: _done, child: const Text('Done'))],
    );
  }
}
