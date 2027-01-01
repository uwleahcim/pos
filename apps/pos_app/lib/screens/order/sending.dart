part of '../order_screen.dart';

/// What the order screen sends the hub: operations that belong together in one batch, the fields a new
/// order is opened with, the silent photo some of them take, and the manager's PIN some of them need.
mixin _OrderSending on _OrderCore {
  bool _flushing = false; // what was typed in the details is being written
  String? _openedFor; // the digits of the number an order was opened with here, once it is one

  /// The fields a new order is opened with, as they are sent: quoted from this minute if it is a to-go
  /// order, and saying only what was filled in. An order the customer comes for says nothing of how it
  /// leaves.
  Changed _opened(Changed opening) {
    // it is whoever puts the first thing on it who opens it: somebody else may have signed in since
    var fields = opening.and(
      Changed([if (_staffName case final name?) Fields.server(name), if (_staffId case final id?) Fields.serverId(id)]),
    );
    if (fields.of(Fields.orderType) == 'takeout') fields = fields.and(_quotedAfresh(fields, drive: _openingDrive));
    final brought = fields.of(Fields.handover) == 'delivery';
    return fields.without([
      if (fields.of(Fields.forLater) != true) Fields.forLater,
      if (fields.of(Fields.channel) != 'catering' && !brought) ...[
        Fields.eventGuests,
        Fields.handover,
        Fields.address,
        Fields.eventNote,
      ],
      if (!brought) Fields.deliveryFee,
    ]).filled;
  }

  /// Whether a new order nothing is rung in on is kept when its screen is left: somebody said something of
  /// its customer (a name, a number, where it goes, when it is for). One that was only looked at is not.
  bool _worthKeeping(Changed opening) {
    final was = _openingAsCame;
    Object? said(Changed fields, Field<Object> field) => switch (fields.of(field)) {
      null || '' || false => null,
      final String text => text.trim().isEmpty ? null : text.trim(),
      final value => value.toString(),
    };
    const customers = <Field<Object>>[
      Fields.customerName,
      Fields.phone,
      Fields.email,
      Fields.address,
      Fields.eventNote,
      Fields.eventGuests,
      Fields.forLater,
      Fields.deliveryFee,
    ];
    return customers.any((field) => said(opening, field) != said(was, field)) ||
        (opening.of(Fields.handover) == 'delivery') != (was.of(Fields.handover) == 'delivery');
  }

  static const _photographed = {
    'fire',
    'close',
    'reopen',
    'void_line',
    'void_order',
    'discount',
    'remove_discount',
    'charge',
    'remove_charge',
    'pay',
  };

  Future<void> _append(Op op) => _appendAll([op]);

  /// Operations that belong together go in one batch, so the kitchen gets one ticket for a change. A dish
  /// taken off, or fewer of one kept, says who did it: nothing is asked for an unsent dish, and the hub's
  /// report of dishes taken off before sending names the person (a void of a sent dish already does).
  ///
  /// What was typed in the order's details and not kept yet is written first, so a dish never reaches the
  /// kitchen ahead of the name typed before it. And an order that opened with nothing asked is opened now,
  /// ahead of what is put on it: its `create` leads the batch.
  Future<void> _appendAll(List<Op> asked) async {
    if (!_flushing) {
      _flushing = true;
      try {
        _details.currentState?.flush();
      } finally {
        _flushing = false;
      }
    }
    final opening = _opening;
    if (opening != null) _openedFor = phoneDigits(opening.of(Fields.phone));
    _opening = null;
    final ops = [
      if (opening != null) createOp(_opened(opening)),
      for (final (kind, data) in asked)
        if (kind == 'void_line' || (kind == 'set_line' && data.containsKey('qty')))
          (
            kind,
            {
              ...data,
              if (!data.containsKey('by')) 'by': ?_staffName,
              if (!data.containsKey('by_id')) 'by_id': ?_staffId,
            },
          )
        else
          (kind, data),
    ];
    if (ops.isEmpty) return;
    final known = {
      for (final (kind, data) in ops)
        if (kind == 'add_line') data['line_id'] as String: ?_local[data['line_id']]?.toJson(),
    };
    final ids = await widget.outbox.addAll(widget.orderId, ops, known: known);
    if (opening != null) {
      unawaited(widget.photos.capture('create', opId: ids.first));
      widget.onStarted?.call();
    }
    final i = ops.indexWhere((op) => _photoOf(op) != null);
    if (i >= 0) unawaited(widget.photos.capture(_photoOf(ops[i])!, opId: ids[i]));
  }

  /// What the silent photo of an operation is filed under, or null for one that takes none. A check marked
  /// tax exempt is a field like its table, so it is told apart by what it sets.
  static String? _photoOf((String, Map<String, dynamic>) op) {
    if (_photographed.contains(op.$1)) return op.$1;
    if (op.$1 == 'set_field' && op.$2['tax_exempt'] != null) return 'tax_exempt';
    return null;
  }

  /// A manager's PIN for one adjustment on this order (or, with [purpose] `void`, one void of a sent dish);
  /// null when they walk away.
  Future<String?> _approve(String what, {String purpose = 'adjust'}) => showDialog<String>(
    context: context,
    builder: (_) => ApprovalDialog(
      api: widget.api,
      device: widget.api.settings.device,
      orderId: widget.orderId,
      what: what,
      purpose: purpose,
    ),
  );
}
