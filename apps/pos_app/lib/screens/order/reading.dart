part of '../order_screen.dart';

/// Reading the order from the hub: never two reads at a time ([_reader]), again when this device's taps
/// were accepted, and with each read what hangs on it (the customer, the calls, the texts, the table).
mixin _OrderReading on _OrderCore, _OrderQuote, _OrderCustomer, _OrderAllergies, _OrderToGo, _OrderOpening {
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
  @override
  Future<void> _refresh() => _reader.now(must: false);

  /// Asks for whatever hangs on [order] and is not here yet (`customer.dart`).
  Future<void> _readLines(Order order) => _allOf([
    _readCustomer(order),
    if (_opening == null) _readCalls(order), // (no hub has an order that nothing is written of yet)
    _readTexts(order),
    if (!_tableAsked) _readTable(of: order),
  ]);

  /// What the location says once a check, and nobody can do without: the allergens to note, and of a to-go order the
  /// quote times and what a delivery costs. Without them there was no button for an allergy, nobody could make the
  /// order a delivery, or it went out with no fee.
  ///
  /// What this device said in the hub's place is asked for again once a hub is there: an iPad that slept has no Wi-Fi
  /// for its first seconds, and an order begun in them kept yesterday's delivery fees for as long as it was open.
  Future<void> _readTerms(Order order) {
    if (_termsCopied && widget.api.connection.value.isOnline) {
      _termsCopied = _allergensAsked = _quotesAsked = _feesAsked = false;
    }
    return _allOf([_readAllergens(), _readQuotes(order), _readFees(order)]);
  }

  /// Done once all of [reads] were answered or lost. What was lost on its way is asked for with the check's next
  /// read, which then comes in two seconds.
  Future<void> _allOf(List<Future<bool>> reads) async {
    if ((await Future.wait(reads)).contains(false)) _poll.missed();
  }

  Future<void> _fetch() async {
    _poll.asked();
    if (_opening != null) {
      // nothing is written of it yet, and no hub has it to read; what its caller's number says can be asked for
      if (_order case final fresh?) {
        unawaited(_readLines(fresh).whenComplete(_linesSaid));
        unawaited(_readTerms(fresh));
      }
      return;
    }
    final mark = widget.outbox.readMark;
    try {
      // What the lines over the check say (the customer's note and tags, the calls and the texts with their
      // number, who sits at the table) is asked for the first time before the check is drawn, so that the check
      // and its lines come up in one step and none of them drops in a moment later and pushes the menu down
      // (docs/nothing-shifts.md). Where the list of checks says whose check it is, they are asked for with it:
      // everything takes one trip to the hub and back, not two.
      final listed = _listed;
      final lines = listed == null ? null : _readLines(listed);
      // asked together: one trip before the check is drawn, not two
      final checkRead = widget.api.check(widget.orderId)..ignore();
      final order = await widget.api.order(widget.orderId);
      final check = await checkRead;
      _sumsLost = null;
      // (one shown from this device's copy while no hub answered has asked for none of it either)
      final first = _read == null || _fromCopy;
      if (mounted && first) {
        // What the list did not say yet (a number typed since) is asked for now. A hub slow to answer is not waited
        // for: its line then comes when it does. (What this screen sent stays laid over the check meanwhile: the
        // outbox is told what the read shows only once the read is about to be drawn.)
        Future<void> said() async {
          await lines;
          await _readLines(order);
        }

        await said().timeout(_linesWait, onTimeout: () {});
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
        if (order.isTakeout && order.isOpen) unawaited(_bagQuestion()); // read by the time Send is tapped
      }
      // another number by now, points spent, or something that was not given the last time; else it asks for nothing
      // (the first time it was asked for above: one that was not waited for answers when it does)
      if (mounted && !first) unawaited(_readLines(order));
      if (mounted) unawaited(_readTerms(order));
    } on ApiException catch (err) {
      _poll.missed();
      _sumsLost = err;
      if (!mounted) return;
      // Nothing of a check that was started on this device is missing here: no words for that one.
      final started = _startedHere;
      if (err.status != null) {
        // A hub answers, and refuses (404 until the create op lands), or what it answers cannot be read. The
        // bar no longer says that none does, and a copy from before the outage is taken down: the hub that
        // answers has no such check. With nothing of it to show, its place says what the hub said: it stood
        // on a mark that turned for ever.
        final read = _read != null && !_fromCopy;
        final why = read || started
            ? null
            : (err.status == 404 ? const Unread('The hub has no such check.') : unread(err, 'This check'));
        if (_asRead != null || _fromCopy || _notRead != why) {
          setState(() {
            if (_fromCopy) _read = _readCheck = null;
            _asRead = null;
            _notRead = why;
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
        if (_takeCopy(whyNot(err))) return setState(() {});
        // Nothing of it here: its place says so, and once something is added to it on this device, its bar
        // says that only that shows.
        final why = started
            ? null
            : Unread('${notRead(err, 'This check', said: true)} What you add is kept.', lost: err.away);
        if (_notRead != why) setState(() => _notRead = why);
        return;
      }
      // one that stood open when the hub went: its bar says since when it has not been read
      final asRead = _heldSince(whyNot(err));
      if (_asRead != asRead) setState(() => _asRead = asRead);
    }
  }

  /// With no backend answering, takes the check as this device last read it for what this screen shows
  /// ([PosApi.orderHeld]), and when that was for its bar to say. False where this device has no copy. It
  /// sets the fields and draws nothing: [initState] calls it before the first frame, where an outage is
  /// known already and waiting out every address once more would only keep the mark turning. [why] none gives it.
  bool _takeCopy(String why) {
    final copy = widget.api.orderHeld(widget.orderId);
    if (copy == null) return false;
    _read = copy;
    _readCheck = widget.api.checkHeld(widget.orderId);
    _asRead = _heldSince(why);
    _notRead = null;
    _fromCopy = true;
    _changes.tell();
    return true;
  }

  /// What the bar says of a check that no backend gives now, [why]: when one last did ([_asRead]).
  ({DateTime at, String why})? _heldSince(String why) => switch (widget.api.orderHeldAt(widget.orderId)) {
    final at? => (at: at, why: why),
    null => null,
  };
}
