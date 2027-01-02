part of '../order_screen.dart';

/// When a to-go order will be ready: the quote times and the delivery fees, read once, what being a big
/// order adds, and the word to the operator when that changes.
mixin _OrderQuote on _OrderCore {
  bool _quotesAsked = false;
  bool _feesAsked = false;
  int? _extraSaid; // the big-order minutes this screen last told the operator of; null until it knows them

  /// What a delivery costs here, for a to-go order: the buttons of "Pickup or delivery". Nothing answers and
  /// nothing was saved: no fee is asked. False where the answer was lost.
  Future<bool> _readFees(Order order) async {
    if (_feesAsked || !order.isTakeout) return true;
    _feesAsked = true;
    try {
      final fees = await widget.api.deliveryFees();
      if (mounted && fees != null && !identical(fees, _fees)) setState(() => _fees = fees);
      return _fromHub('delivery_fee');
    } on ApiException catch (err) {
      _feesAsked = false; // asked again when the order is next read
      return !err.away;
    }
  }

  /// The quote times, for a to-go order the kitchen does not have yet: what a big order adds shows in the title
  /// while the dishes go on, so the customer hears the right time. Nothing answers and nothing was saved: the order
  /// keeps the time it was given. False where the answer was lost.
  Future<bool> _readQuotes(Order order) async {
    if (_quotesAsked || !order.isTakeout) return true;
    _quotesAsked = true;
    try {
      final quotes = await widget.api.quotes();
      if (!mounted) return true;
      if (!identical(quotes, _quotes)) setState(() => _quotes = quotes);
      _extraSaid ??= 0; // one that is big as it opens (the same again as last time) is said like any other
      _sayIfBig();
      return _fromHub('quotes');
    } on ApiException catch (err) {
      _quotesAsked = false;
      return !err.away;
    }
  }

  /// The minutes this order takes on top of its quote for being big, while that is still open: until it is
  /// first sent to the kitchen. After that its time is settled and changes only by hand.
  int _extra(Order order) {
    final quotes = _quotes;
    if (quotes == null || !order.isTakeout || !order.isOpen || order.isFired || order.promisedAt == null) return 0;
    return quotes.extraFor(order.dishes);
  }

  /// Whether the customer named this order's time. An order from before orders said so is told by its
  /// time: further off than its own quote, it was asked for then.
  bool _namedTime(Order order) {
    if (order.forLater) return true;
    final promised = order.promisedAt;
    if (promised == null || order.fields.containsKey('for_later')) return false;
    final ahead = promised - widget.api.nowMs(); // by the hub's clock, as a new order's time is worked out
    return ahead > (order.quotedMinutes + 1) * 60000;
  }

  /// When the order will be ready as it stands on this screen: its promised time, and what being big adds
  /// while that is still to settle. A time the customer named does not move.
  int? _readyAt(Order order) {
    final promised = order.promisedAt;
    if (promised == null) return null;
    return _namedTime(order) ? promised : promised + _extra(order) * 60000;
  }

  /// What settles a big order's time, to go in the batch that first sends it: the quote grows by the extra
  /// minutes, and so does the promised time unless the customer named it (then the kitchen starts sooner).
  List<Op> _settleQuote(Order order) {
    final extra = _extra(order);
    final promised = order.promisedAt;
    if (extra == 0 || promised == null) return const [];
    return [
      quoteOp(
        quotedMinutes: order.quotedMinutes + extra,
        promisedAt: _namedTime(order) ? null : promised + extra * 60000,
      ),
    ];
  }

  /// Says it once when the order becomes big, or stops being big, so the operator can tell the customer.
  void _sayIfBig() {
    final order = _order;
    if (order == null || _quotes == null || _extraSaid == null) return;
    final extra = _extra(order);
    if (extra == _extraSaid) return;
    _extraSaid = extra;
    if (order.isFired) return; // sent: the time is settled, nothing more to tell
    final ready = _readyAt(order);
    if (ready == null) return;
    final named = _namedTime(order);
    final String words;
    if (extra > 0) {
      words = named
          ? 'Big order: the kitchen starts it $extra minutes sooner. Still for ${clockTime(ready)}.'
          : 'Big order: ready at ${clockTime(ready)}, $extra minutes later.';
    } else {
      words = named ? 'No longer a big order.' : 'No longer a big order: ready at ${clockTime(ready)}.';
    }
    // It waits for an allergy warning that is showing, which is never cut short, and takes the place of
    // anything else (say.dart).
    ScaffoldMessenger.of(context).say(SnackBar(key: const ValueKey('big-order-said'), content: UnbrokenText(words)));
  }
}
