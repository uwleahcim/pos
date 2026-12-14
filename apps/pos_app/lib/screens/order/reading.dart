part of '../order_screen.dart';

/// Reading the order from the hub: never two reads at a time ([_reader]), again when this device's taps
/// were accepted, and with each read what hangs on it (the customer, the calls, the texts, the table).
mixin _OrderReading on _OrderCore, _OrderQuote, _OrderCustomer, _OrderAllergies, _OrderToGo {
  /// How long a check that was just read waits for what its lines say before it is drawn without them.
  static const _linesWait = Duration(milliseconds: 400);

  // The hub tells this screen when its order changed (another terminal added to the table, the kitchen
  // was fired from the floor); the timer only asks while it cannot, and now and then.
  late final _poll = SafetyPoll(widget.api.live);
  late final _reader = Paced(const Duration(milliseconds: 250), _fetch);
  String _pointsSpent = ''; // the check's state and the points spent on it as last read: a change reads the count again

  /// A tap queued or the hub accepted something: redraw now, and read back once nothing is left to send.
  void _onOutbox() {
    if (!mounted) return;
    // The hub did not open this check: its table has one already, opened by another screen since this one
    // read its map (docs/one-tap-one-check.md). This screen gives way to that check, which the home
    // screen shows in its place. Not while something is open over this screen (a dish being chosen):
    // nothing is closed under a finger, and this check is opened after all, as the table's second.
    final theirs = widget.outbox.tableHas(widget.orderId);
    if (theirs != null) {
      if (ModalRoute.isCurrentOf(context) ?? true) return Navigator.of(context).pop(TableTaken(theirs));
      unawaited(widget.outbox.openAfterAll(widget.orderId));
    }
    setState(() {});
    _sayIfBig();
    final waiting = widget.outbox.pendingOps.any((op) => op['order_id'] == widget.orderId);
    if (!waiting && widget.outbox.localOps(widget.orderId).isNotEmpty) _refresh();
  }

  /// Reads the order unless a read is already under way (that one will do: what this screen sent is read
  /// back once the outbox settles, and what others changed the hub tells).
  Future<void> _refresh() => _reader.now(must: false);

  Future<void> _fetch() async {
    _poll.asked();
    if (_opening != null) return; // nothing is written of it yet: no hub has it to read
    final mark = widget.outbox.readMark;
    try {
      // asked together: one trip to the hub and back before the check is drawn, not two
      final checkRead = widget.api.check(widget.orderId)..ignore();
      final order = await widget.api.order(widget.orderId);
      final check = await checkRead;
      final first = _read == null;
      if (mounted && first) {
        // What the lines over the check say is asked for once the check is known (the customer's note and
        // tags, the calls and the texts with their number, who sits at the table). The first time, it is
        // asked before the check is drawn, so that the check and its lines come up in one step and none of
        // them drops in a moment later and pushes the menu down (docs/nothing-shifts.md). A hub slow to
        // answer is not waited for: its line then comes when it does.
        // (What this screen sent stays laid over the check meanwhile: the outbox is told what the read
        // shows only once the read is about to be drawn.)
        Future<void> quietly(Future<void> read) => read.then((_) {}, onError: (_) {});
        await Future.wait([
          quietly(_readCustomer(order)),
          quietly(_readCalls(order)),
          quietly(_readTexts(order)),
          quietly(_readTable(of: order)),
        ]).timeout(_linesWait, onTimeout: () => const []);
      }
      final settled = widget.outbox.seen(widget.orderId, mark);
      // A backend with nothing new hands back the order and the check it gave last time: nothing to redraw
      // then, unless this read is the one that shows what this screen sent.
      final same = identical(order, _read) && identical(check, _readCheck) && !settled;
      if (mounted && !same) {
        setState(() {
          _read = order;
          _readCheck = check;
        });
        _changes.tell();
        _sayAllergic(order, quiet: first);
        _sayIfBig(); // another screen may have added the dishes that make it one
        // points spent on the check, or taken off it again: the guest has another count now. So have they
        // once the check is closed, or opened again: what it earned, and the bonus that was due them
        final spent = [
          order.status,
          for (final d in check.discounts)
            if (d.spendsPoints) '${d.discountId}:${d.points}',
        ].join(',');
        if (spent != _pointsSpent) {
          _pointsSpent = spent;
          if (!first) _noteFor = null;
        }
        if (!first) {
          // (the first time they were asked for above: one that was not waited for answers when it does)
          unawaited(_readCustomer(order));
          unawaited(_readCalls(order));
          unawaited(_readTexts(order));
        }
        if (!_tableAsked) unawaited(_readTable());
        unawaited(_readQuotes(order));
        unawaited(_readFees(order));
        if (order.isTakeout && order.isOpen) unawaited(_bagQuestion()); // read by the time Send is tapped
      }
    } on ApiException {
      // 404 until the create op lands; the status bar shows outages.
    }
  }
}
