part of '../order_screen.dart';

/// Closing the check (docs/voids.md, "Closing a check with money owed"). One that owes nothing closes at the
/// tap. One that owes money is asked about: cash, or paid elsewhere, is written down and closes it, and one
/// nobody paid takes a reason and a manager's PIN. The hub holds every close to that by what it knows of the
/// check itself: a dish this screen had not seen yet keeps the check open, and the payment stays on it.
///
/// A table that pays on several checks (docs/split.md, "Paying") pays them one after the other, and the last
/// one closes it.
mixin _OrderClosing on _OrderCore, _OrderSending, _OrderQuote, _OrderToGo, _OrderCheck, _OrderReading {
  /// How long the question about the next check waits for the hub's word on the money for this one. A box that
  /// came later than that would come under a finger that has gone on.
  static const _nextWaits = Duration(seconds: 1);

  /// Close, or Pay on one of a split table's checks ([only]).
  Future<void> _close(Order order, Check? check, {int? only}) => _oneTap('close', () async {
    final due = check?.due;
    // a to-go order that was handed over was asked for its money then (setToGoStage): it may be paid later
    final handedOver = order.isTakeout && order.fields['stage'] == 'picked_up';
    if (handedOver) return _append(closeOp());
    // A check this screen has no figures of is left to the hub, which keeps it open if money is owed. While none
    // answers it stays open: it stood here as closed until the hub was back, and nobody was asked for the money.
    if (due == null && !widget.api.connection.value.isOnline) {
      return _say('${_noSums('this check')} It stays open: close it once a hub answers.');
    }
    if (due == null || cents(due) <= 0) return _append(closeOp(nothingDue: true));
    var reasons = const <VoidReason>[]; // none while nobody can check a PIN: a payment needs no hub
    if (widget.api.connection.value.isOnline) {
      try {
        final unpaid = (await widget.api.voidRules(soon: true))?.unpaidReasons;
        if (unpaid == null) return await _append(closeOp()); // a hub from before this closes it as it is
        reasons = unpaid;
      } on ApiException {
        // it answered a moment ago and does not now
      }
    }
    var (owed, checks) = (due, checksOwing(check, order));
    int? next = only;
    while (true) {
      if (!mounted) return;
      final choice = await showDialog<PayChoice>(
        context: context,
        builder: (_) => PayDialog(
          due: owed,
          channel: order.channel,
          partial: true,
          sends: false,
          unpaid: reasons,
          checks: checks,
          check: next,
          whole: wholeName(order),
        ),
      );
      if (choice == null || !mounted) return;
      if (!choice.takesMoney) return _closeUnpaid(choice.unpaid, owed);
      final whole = cents(choice.amount ?? owed) >= cents(owed);
      final paid = _payOp(choice, owed);
      await _appendAll([paid, if (whole) closeOp(nothingDue: true)]);
      if (mounted) await showChange(context, outbox: widget.outbox, paid: paid);
      // Close at a split table goes on to the next check that owes; the one just paid in part stays the one
      if (whole || only != null || choice.check == null || !await _goesOn(paid)) return;
      final now = _view(), sums = now?.sums; // (none where nobody here can say what is left: Close asks again)
      if (now == null || sums == null || !now.order.isOpen) return;
      (owed, checks, next) = (sums.due, checksOwing(sums, now.order), choice.check);
      if (cents(owed) <= 0) return _append(closeOp(nothingDue: true)); // the others were paid at another screen
      if (checks.isEmpty) return; // a dish changed checks meanwhile: the hub is reckoning them
    }
  });

  /// Whether the next check is asked about, now that [paid] was rung in for one: once the hub has written it
  /// down and the table is read as it stands after it, or at once while none answers. Not where somebody else
  /// took that guest's money: the words that say so stand at the foot of the screen, with no box over them (the
  /// one with the change says it itself, and has been read by now). And not where the hub is slow to say, or
  /// something was opened meanwhile: a tap on Close asks about the rest.
  Future<bool> _goesOn(Op paid) async {
    if (widget.api.connection.value.isOnline) {
      await widget.outbox.flush().then((_) => _refresh()).timeout(_nextWaits, onTimeout: () {});
    }
    if (!mounted || !(ModalRoute.isCurrentOf(context) ?? true)) return false;
    final id = paid.$2['payment_id'];
    if (paymentNotAdded(widget.outbox.notAdded, id) != null) return false;
    final waits = widget.outbox.pendingOps.any((op) => (op['data'] as Map?)?['payment_id'] == id);
    return !waits || !widget.api.connection.value.isOnline;
  }

  /// Nobody paid what is [owed]: the reason that was picked, and a manager's PIN for it.
  Future<void> _closeUnpaid(VoidReason? reason, String owed) async {
    if (reason == null) return;
    final approval = await _approve('Closing with ${dollars(owed)} owed (${reason.name})', purpose: 'void');
    if (approval == null) return;
    await _append(closeOp(reason: reason.id, by: _staffName, byId: _staffId, approval: approval));
  }

  /// The Split button beside the total: how the table pays. The screen that opens works on this order
  /// through this one, so what it changes goes out and is photographed like anything else done here.
  Future<void> _openSplit() => Navigator.of(context).push(
    PosPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => SplitScreen(
        changes: Listenable.merge([widget.outbox, _changes]),
        read: _view,
        onOps: _appendAll,
        onBill: (check) => _printBill(check: check),
        onPay: _payCheck,
        bySeat: _bySeat,
      ),
    ),
  );

  /// Pay on one of the checks of the split screen: a table's as Close asks, so the last one closes it, and
  /// a to-go order's as its own Pay does. That one closes as it is handed over.
  Future<void> _payCheck(int number) async {
    final view = _view();
    if (view == null || !view.order.isOpen) return;
    final check = view.sums;
    if (check == null) return;
    return view.order.isTakeout ? _pay(view.order, check, only: number) : _close(view.order, check, only: number);
  }
}
