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
    if (!inFront(context)) return false;
    final answer = await askBag(context, question: question, action: action);
    if (answer == null || !mounted) return false;
    await _append(bagOp(answer, by: _staffName, byId: _staffId));
    return mounted;
  }

  /// The answer tapped on the check: the question again, with what the order carries. Once the kitchen has
  /// the order, the hub prints the takeout station a slip about the change.
  Future<void> _changeBag(Order order) => _oneTap('bag', () async {
    final had = order.bag ?? const <BagItem>[];
    final question = await _bagQuestion();
    if (!mounted || !inFront(context)) return;
    if (question == null) {
      _say('The question could not be read: what goes in the bag stays as it is.');
      return;
    }
    final answer = await askBag(context, question: question, answer: had, action: 'Save');
    if (answer == null || !mounted || listEquals(answer, had)) return;
    await _append(bagOp(answer, by: _staffName, byId: _staffId));
    if (mounted && order.isFired) _say('The takeout printer gets a slip about it.');
  });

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
    ScaffoldMessenger.of(context).say(SnackBar(key: const ValueKey('details-needed'), content: Text(missing)));
    return false;
  }

  /// The whole order goes to the kitchen, with what was [taken] for it: its time is settled first if it is a big one.
  Future<void> _sendAll(Order order, [List<Op> taken = const []]) {
    _sentHere = true;
    return _appendAll([...taken, ..._settleQuote(_order ?? order), fireOp('*')]);
  }

  /// A to-go order with nothing due goes to the kitchen.
  Future<void> _sendToGo(Order asked) => _oneTap('send', () async {
    if (!_detailsDone()) return;
    final order = _order ?? asked; // with what its details just said
    if (!await _askBag(order)) return;
    await _sendAll(order);
    if (mounted) closeBox(context);
  });

  /// What the order comes to, for a tap that takes its money while this screen has no sum to say ([Check.withSums]):
  /// a hub is asked once more. Null where none says it now either.
  Future<Check?> _sumsNow() async {
    if (widget.api.connection.value.isOnline) await _refresh();
    final order = mounted ? _order : null;
    return order == null ? null : _checkOf(order).withSums;
  }

  /// Why nobody can say what the order comes to.
  String get _noSums => switch (_sumsLost) {
    final err? => notRead(err, 'What this order comes to'),
    null => 'What this order comes to is not known yet.',
  };

  /// Asked before an order goes to the kitchen that nobody can say the price of: no food leaves unpaid without
  /// somebody having said so (docs/through-an-outage.md, "A sum that is not known"). False where it stays.
  Future<bool> _sendsUnpaid() async {
    final sends = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Send it without taking money?'),
        scrollable: true,
        content: Text('$_noSums It goes to the kitchen now, and is paid for later.'),
        actions: [
          TextButton(autofocus: true, onPressed: () => Navigator.of(context).pop(false), child: const Text('Not now')),
          FilledButton(
            key: const ValueKey('send-unpaid'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Send unpaid'),
          ),
        ],
      ),
    );
    return sends == true && mounted;
  }

  /// Counter mode (architecture section 12): the check is paid before the kitchen sees it, the change shows,
  /// and the screen goes back for the next customer. Where the location lets the channel pay at pickup (a
  /// phone order), the order can go to the kitchen unpaid and the ready text says so. With no [check] this screen
  /// does not know what the order comes to: a hub is asked once more, and where none says it, whoever tapped is asked
  /// whether it goes unpaid.
  Future<void> _payAndSend(Order asked, Check? check) => _oneTap('send', () async {
    if (!_detailsDone()) return;
    final order = _order ?? asked; // with what its details just said
    final asking = check == null ? _sumsNow() : Future.value(check); // while what goes in the bag is asked about
    if (!await _askBag(order, action: 'Next')) return;
    final sums = await asking;
    if (!mounted) return;
    if (sums == null || cents(sums.due) <= 0) {
      if (sums == null && !await _sendsUnpaid()) return;
      await _sendAll(order);
      if (mounted) closeBox(context);
      return;
    }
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
    if (!inFront(context)) return;
    // Where the order may go to the kitchen with money still to collect, a part of it can be taken now: a
    // deposit (docs/catering.md). The counter pays the whole.
    final choice = await showDialog<PayChoice>(
      context: context,
      builder: (_) => PayDialog(
        due: sums.due,
        channel: order.channel,
        payAtPickup: payAtPickup,
        partial: payAtPickup,
        delivery: order.isDelivery,
      ),
    );
    if (choice == null || !mounted) return;
    final paid = choice.takesMoney ? _payOp(choice, sums.due) : null;
    await _sendAll(order, [?paid]);
    if (!mounted) return;
    if (paid != null) await showChange(context, outbox: widget.outbox, paid: paid);
    if (mounted) closeBox(context);
  });

  /// The payment [choice] makes, of what it says was taken (the whole of [due] where it names no amount).
  Op _payOp(PayChoice choice, String due) => payOp(choice, paymentId: widget.outbox.newId(), due: due, by: _staffName);

  /// Money taken on a to-go order and nothing else (docs/catering.md): a deposit on an order for a later
  /// day before it is sent, or what is still due on one the kitchen already has. Any part of what is due
  /// can be taken; the screen stays on the order. With no [check] a hub is asked once more what it comes to. One
  /// that is paid a check a bag asks for one of them at a time, [only] first (docs/split.md, "Paying"), [from] the
  /// split screen where its Pay was tapped.
  Future<void> _pay(Order order, Check? check, {int? only, BuildContext? from}) => _oneTap('pay', () async {
    final sums = check ?? await _sumsNow(), due = sums?.due;
    if (!mounted) return;
    if (due == null || cents(due) <= 0) {
      return _say(due == null ? '$_noSums Nothing was taken.' : 'Nothing is due on it any more.');
    }
    final asks = from ?? context;
    if (!asks.mounted || !inFront(asks)) return;
    final choice = await showDialog<PayChoice>(
      context: asks,
      builder: (_) => PayDialog(
        due: due,
        channel: order.channel,
        partial: true,
        sends: false,
        checks: checksOwing(sums, order),
        check: only,
        whole: wholeName(order),
      ),
    );
    if (choice == null || !choice.takesMoney || !mounted) return;
    final paid = _payOp(choice, due);
    await _append(paid);
    if (mounted) await showChange(context, outbox: widget.outbox, paid: paid);
  });
}
