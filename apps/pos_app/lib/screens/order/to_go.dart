part of '../order_screen.dart';

/// A to-go order goes to the kitchen: the to-go question asked first, its details done, sent with nothing
/// due or paid at the counter before it is sent, and money taken on it.
mixin _OrderToGo on _OrderCore, _OrderSending, _OrderQuote {
  Future<BagQuestion?>? _bagRead; // the to-go question as the location set it, being read or read

  /// The to-go question as the location set it (docs/to-go-question.md), read once for this screen. Null
  /// from a hub older than the question, and while nothing answers and nothing was saved: nothing is asked
  /// then, and the read is tried again the next time.
  Future<BagQuestion?> _bagQuestion() => _bagRead ??= () async {
    try {
      return await widget.api.bagQuestion();
    } on ApiException {
      _bagRead = null;
      return null;
    }
  }();

  /// Asks what goes in the bag before a to-go order is sent, once: an order that carries an answer is not
  /// asked about again. The answer goes on the order at once, so it is kept if the payment that follows is
  /// called off. False when the sheet was closed without an answer: the order is not sent.
  Future<bool> _askBag(Order order, {String action = 'Send'}) async {
    if (!order.isTakeout || order.bag != null) return true;
    final question = await _bagQuestion();
    if (!mounted) return false;
    if (question == null || !question.asks) return true;
    final answer = await askBag(context, question: question, action: action);
    if (answer == null || !mounted) return false;
    await _append(bagOp(answer, by: _staffName, byId: _staffId));
    return mounted;
  }

  /// The answer tapped on the check: the question again, with what the order carries. Once the kitchen has
  /// the order, the hub prints the takeout station a slip about the change.
  Future<void> _changeBag(Order order) async {
    final had = order.bag ?? const <BagItem>[];
    final question = await _bagQuestion();
    if (!mounted) return;
    if (question == null) {
      _say('The hub is not answering: what goes in the bag stays as it is.');
      return;
    }
    final answer = await askBag(context, question: question, answer: had, action: 'Save');
    if (answer == null || !mounted || listEquals(answer, had)) return;
    await _append(bagOp(answer, by: _staffName, byId: _staffId));
    if (mounted && order.isFired) _say('The takeout printer gets a slip about it.');
  }

  /// Whether a to-go order can go to the kitchen as its details stand (docs/order-details.md): nothing is
  /// asked before an order opens, so what the kitchen and the driver cannot do without is asked for here,
  /// as it is sent. What was typed is kept first; then a delivery with no address or no fee picked, or an
  /// order for later with no time, is not sent: its details show where that is said, and the screen says
  /// what they miss.
  bool _detailsDone() {
    final details = _details.currentState;
    if (details == null) return true;
    details.flush();
    final missing = details.unfinished;
    if (missing == null) return true;
    details.showMissing();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(key: const ValueKey('details-needed'), content: Text(missing)));
    return false;
  }

  /// A to-go order with nothing due goes to the kitchen: its time is settled first if it is a big one.
  Future<void> _sendToGo(Order asked) async {
    if (!_detailsDone()) return;
    final order = _order ?? asked; // with what its details just said
    if (!await _askBag(order)) return;
    _sentHere = true;
    await _appendAll([..._settleQuote(_order ?? order), fireOp('*')]);
    if (mounted) Navigator.of(context).pop();
  }

  /// Counter mode (architecture section 12): the check is paid before the kitchen sees it, the change shows,
  /// and the screen goes back for the next customer. Where the location lets the channel pay at pickup (a
  /// phone order), the order can go to the kitchen unpaid and the ready text says so.
  Future<void> _payAndSend(Order asked, Check check) async {
    if (!_detailsDone()) return;
    final order = _order ?? asked; // with what its details just said
    if (!await _askBag(order, action: 'Next')) return;
    if (!mounted) return;
    var payAtPickup = false;
    // The quote times this device read last (a to-go check reads them as it opens) say whether the channel
    // may pay at pickup, so the dialog comes at the tap. The hub used to be asked again first, every time:
    // with none answering that was two seconds an address before anybody could take cash. It is asked
    // meanwhile, for the next one.
    final held = widget.api.quotesHeld ?? _quotes;
    if (held != null) {
      payAtPickup = held.mayPayAtPickup(order.channel);
      unawaited(widget.api.quotes().then((_) {}, onError: (Object _) {}));
    } else {
      try {
        payAtPickup = (await widget.api.quotes()).mayPayAtPickup(order.channel);
      } on ApiException {
        // nothing answers: cash and paid elsewhere need nothing from a backend
      }
      if (!mounted) return;
    }
    // Where the order may go to the kitchen with money still to collect, a part of it can be taken now: a
    // deposit (docs/catering.md). The counter pays the whole.
    final choice = await showDialog<PayChoice>(
      context: context,
      builder: (_) => PayDialog(
        due: check.due,
        channel: order.channel,
        payAtPickup: payAtPickup,
        partial: payAtPickup,
        delivery: order.isDelivery,
      ),
    );
    if (choice == null || !mounted) return;
    _sentHere = true;
    await _appendAll([if (choice.takesMoney) _payOp(choice, check.due), ..._settleQuote(_order ?? order), fireOp('*')]);
    if (!mounted) return;
    await _showChange(choice, check.due);
    if (mounted) Navigator.of(context).pop();
  }

  /// The payment [choice] makes, of what it says was taken (the whole of [due] where it names no amount).
  Op _payOp(PayChoice choice, String due) => payOp(choice, paymentId: widget.outbox.newId(), due: due, by: _staffName);

  /// The change to hand back, when more cash was handed over than was taken.
  Future<void> _showChange(PayChoice choice, String due) async {
    final change = choice.tendered == null ? 0 : cents(choice.tendered!) - cents(choice.amount ?? due);
    if (change <= 0) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Change \$${money(change)}', key: const ValueKey('change-due')),
        actions: [FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done'))],
      ),
    );
  }

  /// Money taken on a to-go order and nothing else (docs/catering.md): a deposit on an order for a later
  /// day before it is sent, or what is still due on one the kitchen already has. Any part of what is due
  /// can be taken; the screen stays on the order.
  Future<void> _pay(Order order, Check check) async {
    final choice = await showDialog<PayChoice>(
      context: context,
      builder: (_) => PayDialog(due: check.due, channel: order.channel, partial: true, sends: false),
    );
    if (choice == null || !choice.takesMoney || !mounted) return;
    await _appendAll([_payOp(choice, check.due)]);
    if (mounted) await _showChange(choice, check.due);
  }
}
