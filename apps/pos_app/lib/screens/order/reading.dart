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
    // One more read follows one under way: that one was asked for before the hub's answer, so it is not known
    // to show what the hub has just taken. This device's steps stayed laid over the check, and its total
    // "(updating)", until the next read, half a minute later.
    if (!waiting && widget.outbox.localOps(widget.orderId).isNotEmpty) unawaited(_reader.now());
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
      // (one shown from this device's copy while no hub answered has asked for none of it either)
      final first = _read == null || _fromCopy;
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
      // (one that stood here as it was last read, while no hub answered, is read anew whatever the hub has:
      // what hangs on the check was not asked for then)
      final same = identical(order, _read) && identical(check, _readCheck) && !settled && _asRead == null;
      if (mounted && !same) {
        setState(() {
          _read = order;
          _readCheck = check;
          _asRead = null;
          _notRead = null;
          _fromCopy = false;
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
    } on ApiException catch (err) {
      if (!mounted) return;
      if (err.status != null) {
        // A hub answers, and refuses (404 until the create op lands). The bar no longer says that none
        // does, and a copy from before the outage is taken down: the hub that answers has no such check.
        if (_asRead != null || _fromCopy || _notRead != null) {
          setState(() {
            if (_fromCopy) _read = _readCheck = null;
            _asRead = null;
            _notRead = null;
            _fromCopy = false;
          });
        }
        return;
      }
      // No backend answers (the status bar shows outages). A check this device read before is shown as it
      // was read then, and its bar says when: it stood on a mark that turned for as long as the outage
      // lasted, with no words. What is added here meanwhile is laid over it and kept, as on any check
      // (docs/through-an-outage.md).
      if (_read == null) {
        if (_takeCopy()) return setState(() {});
        // Nothing of it here: its place says so, and once something is added to it on this device, its bar
        // says that only that shows. Not of a check started on this device: all of it is here.
        final started = widget.outbox.localOps(widget.orderId).any((op) => op['kind'] == 'create');
        final words = started ? null : '${notRead(err, 'This check')} What you add is kept.';
        if (_notRead != words) setState(() => _notRead = words);
        return;
      }
      // one that stood open when the hub went: its bar says since when it has not been read
      final at = widget.api.orderHeldAt(widget.orderId);
      if (_asRead != at) setState(() => _asRead = at);
    }
  }

  /// With no backend answering, takes the check as this device last read it for what this screen shows
  /// ([PosApi.orderHeld]), and when that was for its bar to say. False where this device has no copy. It
  /// sets the fields and draws nothing: [initState] calls it before the first frame, where an outage is
  /// known already and waiting out every address once more would only keep the mark turning.
  bool _takeCopy() {
    final copy = widget.api.orderHeld(widget.orderId);
    if (copy == null) return false;
    _read = copy;
    _readCheck = widget.api.checkHeld(widget.orderId);
    _asRead = widget.api.orderHeldAt(widget.orderId);
    _notRead = null;
    _fromCopy = true;
    _changes.tell();
    return true;
  }
}
