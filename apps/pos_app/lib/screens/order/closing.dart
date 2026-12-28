part of '../order_screen.dart';

/// Closing the check (docs/voids.md, "Closing a check with money owed"). One that owes nothing closes at the
/// tap. One that owes money is asked about: cash, or paid elsewhere, is written down and closes it, and one
/// nobody paid takes a reason and a manager's PIN. The hub holds every close to that by what it knows of the
/// check itself: a dish this screen had not seen yet keeps the check open, and the payment stays on it.
mixin _OrderClosing on _OrderCore, _OrderSending, _OrderQuote, _OrderToGo {
  bool _closing = false; // the question stands, or is on its way: a second tap asks nothing more

  Future<void> _close(Order order, Check? check) async {
    if (_closing) return;
    _closing = true;
    try {
      await _closeAsPaid(order, check?.due);
    } finally {
      _closing = false;
    }
  }

  Future<void> _closeAsPaid(Order order, String? due) async {
    // a to-go order that was handed over was asked for its money then (setToGoStage): it may be paid later
    final handedOver = order.isTakeout && order.fields['stage'] == 'picked_up';
    if (handedOver) return _append(closeOp());
    // (a check this screen has no figures of is left to the hub, which keeps it open if money is owed)
    if (due == null || cents(due) <= 0) return _append(closeOp(nothingDue: true));
    var reasons = const <VoidReason>[]; // none while nobody can check a PIN: a payment needs no hub
    if (widget.api.connection.value.isOnline) {
      try {
        final unpaid = (await widget.api.voidRules())?.unpaidReasons;
        if (unpaid == null) return await _append(closeOp()); // a hub from before this closes it as it is
        reasons = unpaid;
      } on ApiException {
        // it answered a moment ago and does not now
      }
    }
    if (!mounted) return;
    final choice = await showDialog<PayChoice>(
      context: context,
      builder: (_) => PayDialog(due: due, channel: order.channel, partial: true, sends: false, unpaid: reasons),
    );
    if (choice == null || !mounted) return;
    if (choice.takesMoney) {
      final whole = cents(choice.amount ?? due) >= cents(due);
      final paid = _payOp(choice, due);
      await _appendAll([paid, if (whole) closeOp(nothingDue: true)]);
      if (mounted) await showChange(context, outbox: widget.outbox, paid: paid);
      return;
    }
    final reason = choice.unpaid;
    if (reason == null) return;
    final approval = await _approve('Closing with \$$due owed (${reason.name})', purpose: 'void');
    if (approval == null) return;
    await _append(closeOp(reason: reason.id, by: _staffName, byId: _staffId, approval: approval));
  }
}
