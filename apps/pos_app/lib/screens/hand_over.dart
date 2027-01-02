import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../local_order.dart';
import '../order_fields.dart';
import '../order_ops.dart';
import '../outbox.dart';
import '../takeout.dart';
import 'change_box.dart';
import 'pay_dialog.dart';

/// A to-go order's next step, from whichever screen it is tapped on (the list of checks, the deliveries):
/// Ready sends the customer their text (the hub does, once); picked up, or delivered, closes the check. An
/// order with money still due is asked for it as it is handed over (docs/catering.md): cash or paid
/// elsewhere, or not now, which closes the check with the rest still due, as an order nothing was paid on
/// always closed.
///
/// False when whoever was asked for the money backed out: nothing was written.
Future<bool> setToGoStage(
  BuildContext context, {
  required Outbox outbox,
  required Order order,
  required String stage,
  String? by,
}) async {
  Op? paid;
  final due = order.due;
  if (stage == 'picked_up' && due != null && cents(due) > 0) {
    final paying = await showDialog<PayChoice>(
      context: context,
      builder: (_) => PayDialog(due: due, channel: order.channel, payAtPickup: true, sends: false, handover: true),
    );
    if (paying == null || !context.mounted) return false;
    if (paying.takesMoney) paid = payOp(paying, paymentId: outbox.newId(), due: due, by: by);
  }
  await outbox.addAll(order.orderId, [
    ?paid,
    fieldsOp(Changed([Fields.stage(stage)])),
    if (stage == 'picked_up') closeOp(),
  ]);
  if (paid != null && context.mounted) await showChange(context, outbox: outbox, paid: paid);
  return true;
}
