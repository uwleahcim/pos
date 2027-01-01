part of '../order_screen.dart';

/// Several dishes taken in hand on the check and let go over a button at its foot: moved to another
/// table's check or to another seat of this one, voided, comped or held, all at once.
mixin _OrderLot on _OrderCore, _OrderSending, _OrderAllergies, _OrderKitchen, _OrderLines {
  /// The dishes in hand were let go over Comp or Void at the foot of the check: one reason and, where one
  /// is needed, one manager's PIN for all of them, sent as one change (so the kitchen gets one VOID ticket).
  /// Over Move they go to another check, over Seat to another seat of this one, and over Hold they are kept
  /// back from the next fire.
  Future<void> _lot(String target, List<Line> picked) async {
    final lines = [
      for (final line in picked)
        if (line.isActive) line,
    ];
    if (lines.isEmpty || !(_order?.isOpen ?? false)) return;
    if (target == 'comp') return _compLot(lines);
    if (target == 'void') return _voidLot(lines);
    if (target == 'move') return _moveLot(lines);
    if (target == 'seat') return _seatLot(lines);
    if (target == 'hold') return _holdLot(lines);
  }

  /// The lot goes to another table's check: asked which, then each dish goes over as it is, with its
  /// choices, its price and its comp, sent or not. Nothing is voided and the kitchen cooks nothing twice.
  /// Walking away from the question keeps every dish here.
  Future<void> _moveLot(List<Line> lines) async {
    final FloorPlan plan;
    try {
      plan = await widget.api.floor();
    } on ApiException {
      _say('The tables cannot be read right now, so the dishes stay here.');
      return;
    }
    final order = _order;
    if (!mounted || order == null) return;
    if (CheckPicker.places(plan, widget.orderId).isEmpty) {
      _say('No other table has a check to move them to.');
      return;
    }
    final what = lines.length == 1 ? lines.single.item : dishes(lines.length);
    final to = await showModalBottomSheet<(TableSpot, TableCheck)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Move $what to', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 10),
                CheckPicker(
                  plan: plan,
                  except: widget.orderId,
                  onPicked: (table, check) => Navigator.of(context).pop((table, check)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (to == null || !mounted) return;
    final (table, check) = to;
    final ops = moveLinesOps(
      from: order,
      onto: check.orderId,
      lines: lines,
      newId: widget.outbox.newId,
      by: widget.session?.staff,
    );
    // points traded for a dish stay behind when it moves: said, so nobody takes the dish for free
    final traded = hasTrade(order, lines);
    // what a dish costs goes along with it: the other check has its price while no hub answers, too
    final costs = {for (final line in lines) line.lineId: _localFor(line).toJson()};
    final known = {
      for (final (_, batch) in ops)
        for (final (_, data) in batch)
          if (data case {'line_id': final String id, 'from': {'line_id': final String was}}) id: ?costs[was],
    };
    for (final (orderId, batch) in ops) {
      await widget.outbox.addAll(orderId, batch, known: known);
    }
    if (mounted) {
      _say(
        traded
            ? '$what moved to table ${table.label}. The points traded for a dish stayed behind: they are the '
                  'guest\'s again.'
            : '$what moved to table ${table.label}',
      );
    }
  }

  /// The lot goes to another seat of this table (docs/moves.md, "Moving dishes to another seat"): asked
  /// which, and each dish is that guest's from then on, sent or not. It is cooked the same, so nothing is
  /// voided or sent again. An allergy stays with the seat it was told for, and both seats' are said: the one
  /// the dishes come to, and the one that has none left.
  Future<void> _seatLot(List<Line> lines) async {
    final asked = _order;
    if (asked == null || !_bySeat) return;
    final to = await showModalBottomSheet<ToSeat>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => SeatSheet(order: asked, lines: lines, seats: _seats(asked), allergenNames: _allergenNames),
    );
    final order = _order; // as it stands now: another screen may have changed it meanwhile
    if (to == null || !mounted || order == null || !order.isOpen) return;
    final held = {for (final line in lines) line.lineId};
    final picked = [
      for (final line in order.activeLines)
        if (held.contains(line.lineId)) line,
    ];
    final going = [
      for (final line in to.all ? withTheirSeat(order, picked) : picked)
        if (line.seat != to.seat) line,
    ];
    if (going.isEmpty) return;
    final seat = to.seat;
    await _appendAll([
      if (seat != null && seat > _seats(order)) guestsOp(seat, by: _staffName, byId: _staffId),
      for (final line in going) lineSeatOp(line.lineId, seat, by: _staffName, byId: _staffId),
    ]);
    if (!mounted) return;
    final gone = {for (final line in going) line.lineId};
    final emptied = {for (final line in going) ?line.seat}
      ..removeAll([
        for (final line in order.activeLines)
          if (!gone.contains(line.lineId)) line.seat,
      ]);
    String? toldFor(int? at) => order.allergies.where((told) => told.seat == at).firstOrNull?.words(_allergenNames);
    final what = going.length == 1 ? going.single.item : dishes(going.length);
    final moved = '$what moved to ${seatWords(seat)}';
    final allergies = [
      if (seat != null)
        if (toldFor(seat) case final told?) 'Seat $seat has an allergy: $told.',
      for (final left in emptied.toList()..sort())
        if (toldFor(left) != null) 'The allergy noted for seat $left stays there.',
    ];
    _say(allergies.isEmpty ? moved : '$moved. ${allergies.join(' ')}');
  }

  /// Voids the lot. The dishes the kitchen has take the operator's word, once for all of them; the ones it
  /// has not seen come off with nothing asked, as from the bin. Walking away from the word keeps every dish.
  Future<void> _voidLot(List<Line> lines) async {
    final sent = [
      for (final line in lines)
        if (line.fired) line,
    ];
    var word = const VoidWord.none();
    if (sent.isNotEmpty) {
      final what = sent.length == 1 ? sent.single.item : dishes(sent.length);
      final unsent = lines.length - sent.length;
      final said = await _voidWord(
        what: what,
        title: 'Void $what?',
        body: [
          if (sent.length > 1) '${[for (final line in sent) '${line.qty} × ${line.item}'].join(', ')}.',
          sent.length == 1
              ? 'It has gone to the kitchen. A VOID ticket prints so they stop making it.'
              : 'They have gone to the kitchen. A VOID ticket prints so they stop making them.',
          if (unsent == 1) 'The other dish was not sent and just comes off.',
          if (unsent > 1) 'The other $unsent were not sent and just come off.',
        ].join(' '),
      );
      if (said == null) return;
      word = said;
    }
    await _appendAll([
      for (final line in lines)
        ...(line.fired
                ? qtyChange(line, 0, newId: widget.outbox.newId).voiding(word)
                : qtyChange(line, 0, newId: widget.outbox.newId))
            .ops,
    ]);
  }

  /// Comps the lot: the reasons the rules allow on an item, one picked for all of them, then the manager's
  /// PIN once when that reason needs it. Each dish gets its own discount, as if comped one by one.
  Future<void> _compLot(List<Line> lines) async {
    if (!widget.api.connection.value.isOnline) {
      _say('Comps need a hub or the cloud, and none answers now.');
      return;
    }
    final PricingRules rules;
    try {
      rules = await widget.api.pricingRules();
    } on ApiException catch (err) {
      _say(err.message);
      return;
    }
    if (!mounted) return;
    final order = _order;
    final check = order == null
        ? _readCheck
        : estimateCheck(_readCheck ?? widget.api.savedTaxesFor(order.orderType), order, _local);
    final chosen = await showDialog<LotComp>(
      context: context,
      builder: (_) => LotCompDialog(
        lot: [
          for (final line in lines)
            (
              lineId: line.lineId,
              qty: line.qty,
              name: check?.line(line.lineId)?.name ?? line.item,
              total: check?.line(line.lineId)?.total ?? '',
            ),
        ],
        choices: lotChoices(rules, check?.discounts ?? const [], [for (final line in lines) line.lineId]),
      ),
    );
    if (chosen == null || !mounted) return;
    String? approval;
    if (chosen.rule.needsManager) {
      approval = await _approve('${chosen.rule.name} on ${dishes(chosen.lineIds.length)}');
      if (approval == null) return;
    }
    await _appendAll([
      for (final discount in chosen.discounts)
        discountOp(discount, id: widget.outbox.newId(), appliedBy: _staffName, approval: approval),
    ]);
  }
}
