part of '../order_screen.dart';

/// The dishes on the check: one rung in, how many of it, its choices opened again, one taken off or moved,
/// the operator's word for voiding one the kitchen has, and the seats they sit on.
mixin _OrderLines on _OrderCore, _OrderSending, _OrderBags {
  Arrival? _landing; // the tap that rang it: the count on the phone's Check tab gives a small jump ([Landed])

  /// The `add_line` for a dish, priced on this screen until the hub answers. [replaces] names the line an
  /// edit takes off, so a comp on it follows the changed dish (here and on the hub).
  Op _addOp(ChosenLine line, {required int? seat, required String? course, String? replaces}) {
    final id = widget.outbox.newId();
    _lastAdded = id;
    if (replaces == null) _landing = Arrival(); // (a dish whose choices were changed is no dish more)
    _local[id] = LocalLine(
      unitPrice: line.unitPrice,
      modifiers: line.modifiers,
      itemId: line.itemId,
      entryId: line.request.entryId,
      zhName: line.zhName,
      taxClass: line.taxClass,
    );
    return addLineOp(
      lineId: id,
      item: line.name,
      qty: line.qty,
      seat: seat,
      course: course,
      replaces: replaces,
      by: _staffName,
      byId: _staffId,
      note: line.note,
      request: line.request.toJson(),
      // it was taken from what goes with that dish: the report of suggestions taken reads it
      wentWith: line.wentWith,
    );
  }

  /// A dish rung in: on the seat picked at a table, in the bag picked on a to-go order that leaves in bags,
  /// and on no seat on a bar tab; and on a check that is coursed, to the course picked, or with none picked
  /// to the dish's own as the menu says it (`Coursing.goesTo`, docs/own-course.md). To none on any other
  /// check.
  Future<void> _add(ChosenLine line) {
    final order = _order;
    final seat = order != null && order.isTakeout
        ? _bagNow(order)
        : _bySeat
        ? _seat
        : null;
    return _append(
      _addOp(
        line,
        seat: seat,
        course: _coursing.goesTo(picked: _course, own: line.course),
      ),
    );
  }

  /// Makes a line hold `qty` of its dish: one more from a tap on the quantity, one fewer from a tap on the
  /// bin, any number typed after holding the quantity, none after holding the bin. Before the kitchen has the
  /// line it simply changes. After, more is a new line of the extra, held until fired like any new dish; fewer
  /// or none voids it (and sends the rest again), so a VOID ticket prints and the operator says why first.
  Future<void> _setQty(Line line, int qty) async {
    var change = qtyChange(line, qty, newId: widget.outbox.newId, coursed: _ofTable);
    if (change.isEmpty) return;
    if (change.voidsFired) {
      final word = await _voidWord(
        what: line.item,
        title: qty == 0 ? 'Void ${line.item}?' : 'Void ${line.item} and send $qty again?',
        body: qty == 0
            ? 'It has gone to the kitchen. A VOID ticket prints so they stop making it.'
            : 'It has gone to the kitchen. A VOID ticket prints for the ${line.qty}, and a new one for $qty.',
      );
      if (word == null) return;
      change = change.voiding(word);
    }
    await _send(change, line);
  }

  /// The operator's word for voiding a dish the kitchen already has, as what goes on the void: the reason
  /// picked from the location's list, who is voiding and, where the location asks for one, a manager's
  /// approval (the PIN is checked by the hub, so that needs a backend). Null when they keep the dish, or
  /// when the void cannot be made now (a message says why). A hub older than the rule asks for nothing:
  /// the operator confirms as before ([confirm]; an edit's own sheet has already warned). [what] names what
  /// is voided to the manager: a dish, or "3 dishes" when several go on the one word.
  Future<VoidWord?> _voidWord({
    required String what,
    required String title,
    required String body,
    bool confirm = true,
  }) => _oneTap('void', () async {
    final VoidRules? rules;
    try {
      rules = await widget.api.voidRules(soon: true);
    } on ApiException catch (err) {
      _say(
        err.away
            ? 'Voiding a sent dish needs a hub or the cloud, and none answers now.'
            : notDone(err, 'nothing was voided'),
      );
      return null;
    }
    if (!mounted) return null;
    if (rules == null) {
      if (confirm && !await _confirmVoid(title: title, body: body, action: 'Void')) return null;
      return const VoidWord.none();
    }
    if (rules.needsManager && !widget.api.connection.value.isOnline) {
      _say("A void needs a manager's PIN, and no hub or cloud answers to check it.");
      return null;
    }
    final reason = await showDialog<VoidReason>(
      context: context,
      builder: (_) => VoidDialog(title: title, body: body, reasons: rules!.reasons),
    );
    if (reason == null || !mounted) return null;
    String? approval;
    if (rules.needsManager) {
      approval = await _approve('Voiding $what (${reason.name})', purpose: 'void');
      if (approval == null) return null;
    }
    return VoidWord(reason: reason.id, by: _staffName, byId: _staffId, approval: approval);
  });

  /// Delete or Backspace on a dish of the menu: one of it comes off the check, the opposite of the Enter that
  /// adds one. A line the kitchen has not seen goes first, the one added last (one fewer of it, off the check
  /// at one). Once every one of that dish has been sent, the last is voided, after the operator's word like
  /// any void. A dish that is not on the check: nothing happens.
  Future<void> _takeOff(MenuEntry entry) async {
    final order = _order;
    if (order == null || !order.isOpen) return;
    final lines = [
      for (final line in order.activeLines)
        if (_lineMatchesEntry(line, entry)) line,
    ];
    if (lines.isEmpty) return;
    final line = lines.lastWhere((l) => !l.fired, orElse: () => lines.last);
    await _setQty(line, line.qty - 1);
  }

  /// Lines dragged on the check: to another place in a course, or under another course. A dish the kitchen
  /// already has moves like any other and keeps its place on the ticket it went out on: nothing is voided.
  Future<void> _move(Drop drop) async {
    // on a to-go order in bags the check is listed by bag, and a dish let go under a bag's heading is in it
    final ops = dropOps(drop, bagged: _bags(_order) > 0, coursed: _ofTable);
    if (ops.isEmpty) return;
    await _appendAll(ops);
  }

  /// Sends a change; the line it adds, if any, is priced like the line it copies and scrolled into view.
  Future<void> _send(LineChange change, Line line) async {
    final copy = change.newLineId;
    if (copy != null) {
      _local[copy] = _localFor(line);
      _lastAdded = copy;
    }
    await _appendAll(change.ops);
  }

  /// A VOID ticket is about to print: the operator's word first.
  Future<bool> _confirmVoid({required String title, required String body, required String action}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content: Text(body),
        actions: [
          // with a keyboard, Enter keeps the dish: voiding it takes a deliberate step over to Void
          TextButton(autofocus: true, onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep it')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  /// What this screen knows of a line, to price a copy of it before the backend does.
  LocalLine _localFor(Line line) => knownOf(line, mine: _local[line.lineId], priced: _readCheck?.line(line.lineId));

  Future<void> _typeQty(Line line) async {
    final qty = await showDialog<int>(
      context: context,
      builder: (_) => _QtyDialog(name: line.item, qty: line.qty),
    );
    if (qty != null) await _setQty(line, qty);
  }

  /// Reopens a line's choices. The changed dish replaces the old one: an unfired line just comes off, a
  /// fired one is voided and the new one fired with it, so the kitchen gets both on one ticket. The new
  /// line says which line it replaces, so a comp on the old one follows it (nobody approves it again).
  /// Fewer of a sent dish on the way is a void of the difference, with the operator's word like any void.
  Future<void> _edit(Line line) => _oneTap('line', () async {
    final itemId = line.itemId ?? _local[line.lineId]?.itemId;
    final entryId = line.entryId ?? _local[line.lineId]?.entryId;
    if (!line.isActive || line.request == null || itemId == null) {
      _say('This line has no menu choices to change. Remove it and add it again.');
      return;
    }
    final ItemDetail detail;
    try {
      detail = await widget.api.orOnceMore(() => widget.api.item(itemId, entryId: entryId));
    } on ApiException catch (err) {
      _say(notRead(err, 'This dish'));
      return;
    }
    if (!mounted) return;
    final chosen = await showDialog<ChosenLine>(
      context: context,
      builder: (_) => ItemSheet(
        api: widget.api,
        entry: MenuEntry.fromDetail(detail, entryId: entryId),
        detail: detail,
        by: _staffName,
        initial: ChosenLine(
          name: line.item,
          request: line.request!,
          qty: line.qty,
          note: line.note,
          unitPrice: line.unitPrice,
        ),
        warning: line.fired ? 'Already sent to the kitchen: updating voids it and fires the new one.' : null,
      ),
    );
    if (chosen == null || !mounted) return;
    final was = _localFor(line).unitPrice, now = chosen.unitPrice;
    if (isAsItWas(
      line,
      chosen.request,
      qty: chosen.qty,
      note: chosen.note,
      groups: detail.groups,
      was: was,
      now: now,
    )) {
      return;
    }
    var word = const VoidWord.none();
    // Fewer of a sent dish is a void of the difference, and so is the same number of a dish that comes to
    // less: the hub asks the reason and the PIN for both (docs/voids.md, "What counts as a void").
    final less = was != null && now != null && cents(now) * chosen.qty < cents(was) * line.qty;
    if (line.fired && chosen.qty < line.qty) {
      final said = await _voidWord(
        what: line.item,
        title: 'Void ${line.qty - chosen.qty} of the ${line.qty} ${line.item}?',
        body:
            'They have gone to the kitchen. A VOID ticket prints for the ${line.qty}, and a new one for ${chosen.qty}.',
        confirm: false,
      );
      if (said == null) return;
      word = said;
    } else if (line.fired && less) {
      final said = await _voidWord(
        what: line.item,
        title: 'Change ${line.item} to one that costs less?',
        body: 'It has gone to the kitchen. Money comes off the check, so it takes a reason, like a void.',
        confirm: false,
      );
      if (said == null) return;
      word = said;
    }
    // (on a check that is not coursed the changed dish carries no course, whatever the old one still does,
    // and goes with a fire of everything)
    final course = _ofTable ? line.course : null;
    await _appendAll([
      voidChangedOp(line.lineId, word),
      _addOp(chosen, seat: line.seat, course: course, replaces: line.lineId),
      if (line.fired) fireOp(course ?? '*'),
    ]);
  });

  bool _lineMatchesEntry(Line line, MenuEntry entry) {
    final local = _local[line.lineId];
    final lineEntryId = line.entryId ?? line.request?.entryId ?? local?.entryId;
    if (lineEntryId != null && lineEntryId.isNotEmpty && entry.entryId.isNotEmpty) {
      return lineEntryId == entry.entryId;
    }
    final lineItemId = line.itemId ?? local?.itemId;
    if (lineItemId != null && lineItemId.isNotEmpty && entry.item.isNotEmpty) {
      return lineItemId == entry.item;
    }
    final variantId = line.request?.variantId;
    if (variantId != null && variantId.isNotEmpty && entry.variants.isNotEmpty) {
      return entry.variants.any((v) => v.variantId == variantId);
    }
    return line.item == entry.name || line.item.startsWith('${entry.name} (');
  }

  /// Total quantity of `entry` across all active lines on the check.
  int _entryQty(Order? order, MenuEntry entry) {
    if (order == null) return 0;
    var total = 0;
    for (final line in order.activeLines) {
      if (_lineMatchesEntry(line, entry)) total += line.qty;
    }
    return total;
  }

  /// Seats are the order's party size, so every screen on the order shows the same ones. A seat comes off
  /// only from the end, and only once its dishes are off it or moved. Where the location counts no guests
  /// and has no seats ([OrderScreen.seats] off) nothing here asks for this.
  Future<void> _setSeats(Order? order, int seats) async {
    if (order == null || seats < 0 || !_bySeat) return;
    final current = _seats(order);
    if (seats < current) {
      final left = order.activeLines.where((l) => l.seat == current).length;
      if (left > 0) {
        _say(
          'Seat $current still has ${left == 1 ? 'a dish' : '$left dishes'}. '
          'Move ${left == 1 ? 'it' : 'them'} to another seat first.',
        );
        return;
      }
      if (order.allergies.any((a) => a.seat == current)) {
        _say('Seat $current has an allergy noted. Take the allergy off first.');
        return;
      }
    }
    setState(() {
      if (seats > current) {
        _seat = seats;
      } else if ((_seat ?? 0) > seats) {
        _seat = seats == 0 ? null : seats;
      }
    });
    await _append(guestsOp(seats));
  }

  /// As many guests are there as the check counts, says whoever taps the gratuity a table's check offers
  /// (docs/discounts.md): the hub then puts it on.
  Future<void> _counted(Order? order) async {
    if (order?.fields['guests'] case final int guests) await _append(guestsOp(guests));
  }
}
