part of '../order_screen.dart';

/// What an order's details write on it (docs/order-details.md): the name, the number and the channel, how
/// a to-go order leaves (picked up or delivered, and where to), and a past order rung in again.
mixin _OrderDetails on _OrderCore, _OrderSending, _OrderQuote, _OrderCustomer, _OrderBags {
  /// Fields written on the order from its details: the name, the number, the channel, the language, and
  /// whether the customer named its time. An order nothing is written of yet takes them into what it opens
  /// with. While the kitchen has no ticket, an order whose channel changed, or that became one for later or
  /// one for now, is quoted afresh.
  void _setDetails(Changed changed, {Set<Field<Object>> auto = const {}}) {
    final order = _known;
    if (order == null || changed.isEmpty) return;
    void customer() {
      final now = _order;
      if (!mounted || now == null) return;
      unawaited(_readCustomer(now)); // their note, tags and points, without the wait
      unawaited(_readTexts(now));
    }

    final opening = _opening;
    if (opening != null) {
      final fields = opening.and(changed);
      // the name the hub knows a caller by is nobody's word: an order that says no more is not kept for it
      _openingAsCame = _openingAsCame.and(changed.only(auto));
      setState(() => _opening = fields);
      customer();
      return;
    }
    var fields = changed;
    if (order.isTakeout && !order.isFired && (changed.says(Fields.channel) || changed.says(Fields.forLater))) {
      // quoted by the order as it is with what changed on it
      fields = fields.and(
        _quoted(
          channel: changed.of(Fields.channel) ?? order.fields['channel']?.toString() ?? 'counter',
          forLater: changed.says(Fields.forLater)
              ? changed.of(Fields.forLater) == true
              : order.fields['for_later'] == true,
          promisedAt: changed.says(Fields.promisedAt)
              ? changed.of(Fields.promisedAt)
              : switch (order.fields['promised_at']) {
                  final int at => at,
                  _ => null,
                },
          delivery: order.fields['handover'] == 'delivery',
        ),
      );
    }
    unawaited(_appendAll([fieldsOp(fields, by: _staffName, byId: _staffId)]).then((_) => customer()));
  }

  /// Whether this screen offers to change how a to-go order leaves (docs/delivery.md): the hub marks a
  /// delivery on its papers, or the order already is one. A catering order always says how it leaves,
  /// among what its event needs.
  bool _asksHowItLeaves(Order order) =>
      order.isTakeout && (order.isCatering || order.isDelivery || (_quotes?.delivers ?? false));

  /// Whether an order the hub has would be promised by the roads as they are (docs/delivery.md, "Live
  /// traffic") if it became a delivery, or if a delivery nobody said the address of were told it. Only an
  /// order whose time would move by it is asked about: every asking is paid for.
  bool _liveFor(Order order) {
    final had = order.event;
    return (_fees?.live ?? false) &&
        _asksHowItLeaves(order) &&
        (!had.delivered || had.address.isEmpty) &&
        !order.isCatering &&
        !_namedTime(order) &&
        order.promisedAt != null &&
        (!order.isFired || waitsForItsTime(order, DateTime.fromMillisecondsSinceEpoch(widget.api.nowMs()))) &&
        order.quotedMinutes > 0;
  }

  /// How a to-go order leaves, said in its details: picked up or delivered, where to and the note for the
  /// driver (docs/delivery.md), and on a catering order what its event needs. Only what was changed is
  /// written, each change with who made it. An order nothing is written of yet takes it into what it opens
  /// with, and is quoted by it.
  ///
  /// An order that becomes a delivery, or stops being one, before the kitchen has its ticket is quoted
  /// again by what the two quotes differ: one for now is promised that much later (or sooner), and one the
  /// customer named a time for keeps its time and starts cooking that much sooner (or later). The operator
  /// is told, to tell the customer.
  ///
  /// Where live traffic is on (docs/delivery.md, "Live traffic"), a pickup for now that becomes a delivery
  /// is quoted the minutes the kitchen needs and the drive as it is at this minute, when the hub could
  /// say; and so is a delivery that was said before its address, once it has one. A delivery whose address
  /// is changed keeps the time it was promised.
  void _applyLeaving(Leaving asked) {
    final order = _known;
    if (order == null) return;
    final opening = _opening;
    if (opening != null) {
      final fields = opening
          .and(asked.event.toFields())
          .and(
            Changed([
              // what the delivery costs: the band alone, and the hub fills in the amount
              if (asked.fee case final fee?) Fields.deliveryFee(FeePick.field(fee, measured: asked.measured)),
            ]),
          );
      setState(() {
        _opening = fields;
        _openingDrive = asked.drive;
      });
      return;
    }
    final had = order.event;
    final promised = order.promisedAt;
    // (by the hub's clock: the hub prints the ticket of an order sent ahead by its own)
    final waits = !order.isFired || waitsForItsTime(order, DateTime.fromMillisecondsSinceEpoch(widget.api.nowMs()));
    final live = _liveFor(order);
    var changed =
        Changed([
              // an order that became a catering order says how it leaves, though it is the pickup it started as
              if (order.isCatering && order.fields['handover'] == null) Fields.handover(asked.event.handover),
            ])
            .and(asked.event.toFields().otherThan(had.toFields()))
            .and(
              Changed([
                // what the delivery costs, when another band (or none) was picked: the hub fills in the amount
                if (asked.fee case final fee?) Fields.deliveryFee(FeePick.field(fee, measured: asked.measured)),
              ]),
            );
    if (changed.isEmpty) return;
    String? said;
    final brought = asked.event.delivered;
    final quotes = _quotes ?? const Quotes();
    final drive = live && brought ? asked.drive : null; // the roads as they are, where that was asked
    // a delivery that was said before its address: where the roads say how long the drive is now, it is
    // promised by them from here on
    final placed = brought && had.delivered && had.address.isEmpty && asked.event.address.isNotEmpty && drive != null;
    if ((brought != had.delivered || placed) && !order.isCatering && waits && order.quotedMinutes > 0) {
      final by =
          (drive?.promise ?? quotes.baseFor(order.channel, delivery: brought)) -
          quotes.baseFor(order.channel, delivery: had.delivered);
      final quoted = order.quotedMinutes + by;
      if (by != 0 && quoted > 0) {
        changed = changed.and(Changed([Fields.quotedMinutes(quoted)]));
        final how = placed ? 'With the traffic now' : (brought ? 'Now a delivery' : 'Now a pickup');
        if (_namedTime(order) || promised == null) {
          final sooner = by > 0 ? '$by minutes sooner' : '${-by} minutes later';
          said = '$how: the kitchen starts it $sooner.';
        } else {
          final at = promised + by * 60000;
          changed = changed.and(Changed([Fields.promisedAt(at)]));
          said = '$how: ${brought ? 'there' : 'ready'} about ${clockTime(at)}.';
        }
      }
    }
    unawaited(_append(fieldsOp(changed, by: _staffName, byId: _staffId)));
    if (said != null) {
      ScaffoldMessenger.of(context).say(
        SnackBar(
          key: const ValueKey('leaving-said'),
          content: UnbrokenText(said, key: const ValueKey('leaving-said-words')),
        ),
      );
    }
  }

  /// **Same again** on one of the customer's past orders, in the details: its dishes go on this order as
  /// the menu sells them today, each to the course (or the bag) a dish rung in by hand would go to. The
  /// operator is told which prices moved and which dishes were left off, while the customer is still on
  /// the call.
  Future<void> _sameAgain(String past) async {
    final messenger = ScaffoldMessenger.of(context);
    final lines = <Op>[];
    String said;
    var long = true;
    try {
      final again = await widget.api.again(past);
      final order = _order;
      final bag = order != null && order.isTakeout ? _bagNow(order) : null;
      for (final line in again.lines) {
        final id = widget.outbox.newId();
        // what it costs today, as the hub just said: the customer asks what it comes to while they are on the line
        _local[id] = LocalLine(unitPrice: line.unitPrice);
        lines.add(
          addLineOp(
            lineId: id,
            item: line.item,
            qty: line.qty,
            seat: bag,
            // on a table's check: the course picked, or the one the menu serves the dish in today
            course: _coursing.goesTo(picked: _course, own: line.course),
            by: _staffName,
            byId: _staffId,
            note: line.note,
            request: line.request,
          ),
        );
      }
      said = again.said;
      long = again.needsTelling || again.lines.isEmpty;
    } on ApiException catch (err) {
      said = '${notRead(err, 'The past order')} Nothing was added.';
    }
    if (!mounted) return;
    if (lines.isNotEmpty) await _appendAll(lines);
    messenger.say(
      SnackBar(
        key: const ValueKey('again-said'),
        duration: Duration(seconds: long ? 10 : 4),
        content: Text(said),
      ),
    );
  }
}
