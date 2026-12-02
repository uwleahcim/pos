part of '../order_screen.dart';

/// What the order screen sends the hub: operations that belong together in one batch, the fields a new
/// order is opened with, the silent photo some of them take, and the manager's PIN some of them need.
mixin _OrderSending on _OrderCore {
  bool _flushing = false; // what was typed in the details is being written

  /// The fields a new order is opened with, as they are sent: quoted from this minute if it is a to-go
  /// order, and saying only what was filled in. An order the customer comes for says nothing of how it
  /// leaves.
  Map<String, dynamic> _opened(Map<String, dynamic> opening) {
    // it is whoever puts the first thing on it who opens it: somebody else may have signed in since
    final fields = {...opening, 'server': ?_staffName, 'server_id': ?_staffId};
    if (fields['order_type'] == 'takeout') fields.addAll(_quoted(fields, drive: _openingDrive));
    if (fields['for_later'] != true) fields.remove('for_later');
    if (fields['channel'] != 'catering' && fields['handover'] != 'delivery') {
      for (final key in const ['event_guests', 'handover', 'address', 'event_note', 'delivery_fee']) {
        fields.remove(key);
      }
    } else if (fields['handover'] != 'delivery') {
      fields.remove('delivery_fee');
    }
    fields.removeWhere((key, value) => value == null || value == '');
    return fields;
  }

  /// Whether a new order nothing is rung in on is kept when its screen is left: somebody said something of
  /// its customer (a name, a number, where it goes, when it is for). One that was only looked at is not.
  bool _worthKeeping(Map<String, dynamic> opening) {
    final was = _openingAsCame;
    Object? said(Map<String, dynamic> fields, String key) => switch (fields[key]) {
      null || '' || false => null,
      final String text => text.trim().isEmpty ? null : text.trim(),
      final value => value.toString(),
    };
    const customers = [
      'customer_name',
      'phone',
      'email',
      'address',
      'event_note',
      'event_guests',
      'for_later',
      'delivery_fee',
    ];
    return customers.any((key) => said(opening, key) != said(was, key)) ||
        (opening['handover'] == 'delivery') != (was['handover'] == 'delivery');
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

  Future<void> _append(String kind, [Map<String, dynamic> data = const {}]) => _appendAll([(kind, data)]);

  /// Operations that belong together go in one batch, so the kitchen gets one ticket for a change. A dish
  /// taken off, or fewer of one kept, says who did it: nothing is asked for an unsent dish, and the hub's
  /// report of dishes taken off before sending names the person (a void of a sent dish already does).
  ///
  /// What was typed in the order's details and not kept yet is written first, so a dish never reaches the
  /// kitchen ahead of the name typed before it. And an order that opened with nothing asked is opened now,
  /// ahead of what is put on it: its `create` leads the batch.
  Future<void> _appendAll(List<(String, Map<String, dynamic>)> asked) async {
    if (!_flushing) {
      _flushing = true;
      try {
        _details.currentState?.flush();
      } finally {
        _flushing = false;
      }
    }
    final opening = _opening;
    _opening = null;
    final ops = [
      if (opening != null) ('create', _opened(opening)),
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
    final ids = await widget.outbox.addAll(widget.orderId, ops);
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
