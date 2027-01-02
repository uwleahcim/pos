part of '../api.dart';

/// The orders: the lists and one order, what is printed for an order to go, the check and the tax rates
/// saved from it, the steps sent to an order, and a check's history.
mixin _OrdersApi on PosTransport {
  /// The orders for a list, newest activity first: those at [status], or all of them. With [within], only
  /// the ones that changed that recently and the ones still open, so a list of every order is a day long,
  /// not the restaurant's whole history. Each line comes without its choices and price (`brief`): a list
  /// shows neither, and they are nine tenths of the answer; [order] reads one order whole.
  ///
  /// The open ones are those of the last three days, or for one of them, and [OrderList.leftOpen] is how many
  /// are older (docs/left-open.md): a month of orders nobody closed is no part of tonight, and [leftOpen] lists
  /// them. With [everything] they are on the list, whatever their age: that is a search.
  ///
  /// With [day], the checks opened during that day's service instead (four in the morning to four the
  /// next, the location's time), open or not: what a manager looks through for an older check. [within]
  /// still goes along, though the day says it all: a hub from before days would otherwise answer with
  /// every order it ever took. Such a hub's orders carry no [Order.openedMs], which is how a screen tells.
  Future<OrderList> listOrders({String? status, Duration? within, DateTime? day, bool everything = false}) =>
      _repeated('/orders', query: _listAsked(status, within, day, everything), OrderList.fromJson);

  /// [listOrders] as last answered ([_held]): what the list of checks shows from its first frame as somebody
  /// signs in, while the hub is asked whether it still stands. The open checks are everybody's to list.
  OrderList? ordersHeld({String? status, Duration? within, DateTime? day, bool everything = false}) =>
      _held('/orders?${Uri(queryParameters: _listAsked(status, within, day, everything)).query}');

  /// When [listOrders] was last answered ([_heldAt]); null where this device keeps no answer to that list.
  DateTime? ordersHeldAt({String? status, Duration? within, DateTime? day, bool everything = false}) =>
      _heldAt('/orders?${Uri(queryParameters: _listAsked(status, within, day, everything)).query}');

  static Map<String, String> _listAsked(String? status, Duration? within, DateTime? day, bool everything) => {
    'status': ?status,
    if (day != null) 'day': isoDay(day),
    if (within != null) 'hours': (within.inMinutes / 60).toString(),
    if (!everything && day == null) 'recent': 'true',
    'brief': 'true',
  };

  /// The checks that were left open (docs/left-open.md), which the lists leave out: open, with nobody near them
  /// for three days, by the day each counts on. Null from a hub older than that.
  Future<LeftOpen?> leftOpen() async {
    try {
      return await _repeated('/orders/left-open', LeftOpen.fromJson);
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// Closes the checks that were left open, or those of one [day] as the hub names it, on the word of whoever
  /// may approve a void: [approval] is what their PIN bought ([approve], for `leftOpenId`). The hub closes some
  /// of them a call, the oldest first, and says how many are left: a screen asks again until that is none.
  /// Asked twice for the same it closes no check twice.
  Future<LeftOpenClosed> closeLeftOpen({required String approval, String? day}) => _post('/orders/left-open/close', {
    'approval': approval,
    'day': ?day,
  }, timeout: const Duration(seconds: 15)).read(LeftOpenClosed.fromJson);

  Future<Order> order(String orderId) => _repeated('/orders/$orderId', Order.fromJson);

  /// [order] as last answered ([_held]), and [orderHeldAt] when: what a check shows that is opened, or
  /// stands open, while no backend answers (docs/through-an-outage.md). Null for a check this device has
  /// not read since the app started, and from a backend that names no answers.
  Order? orderHeld(String orderId) => _held('/orders/$orderId');
  DateTime? orderHeldAt(String orderId) => _heldAt('/orders/$orderId');

  /// The orders ahead (docs/catering.md): every to-go order a customer named a time for that has not been
  /// handed over, by the day it is for, with the money on each. The late ones are those of the last three
  /// days, as in the list of checks, and [OrdersAhead.leftOpen] is how many checks are older. Null from a hub
  /// older than the list.
  Future<OrdersAhead?> ordersAhead() async {
    try {
      return await _repeated('/orders/ahead', query: const {'recent': 'true'}, OrdersAhead.fromJson);
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// Prints the pack sheet of [orderId] as the order stands at this moment (docs/catering.md), where pack
  /// sheets print: the takeout station's printer, else where the location's bills print. Returns the name
  /// of the printer it was sent to. 409 with a `message` when the order has no dish or the location has no
  /// printer.
  Future<String> printPackSheet(String orderId) => _post(
    '/orders/$orderId/pack-sheet',
    const <String, dynamic>{},
    timeout: const Duration(seconds: 6),
    once: true,
  ).read(_printedAt);

  /// Prints a label for each of the [bags] the to-go order [orderId] went into (docs/bag-labels.md), in one
  /// job, where pack sheets print: the takeout station's printer, else where the location's bills print.
  /// Returns the name of the printer it was sent to. 409 with a `message` when the order is a table's, has
  /// no dish or the location has no printer. The hub keeps nothing of it: asked again, it prints what it is
  /// asked for.
  Future<String> printBagLabels(String orderId, int bags) => _post(
    '/orders/$orderId/bag-labels',
    {'bags': bags},
    timeout: const Duration(seconds: 6),
    once: true,
  ).read(_printedAt);

  /// The order this number opened last today, as the hub finds it (the digits match, the location's day,
  /// a voided order does not count), or null when the number opened none today.
  Future<Order?> lastOrder({required String phone}) => _get('/orders/last', query: {'phone': phone}).read(
    (json) => switch (json['order']) {
      null => null,
      final order => Order.fromJson(order as Map<String, dynamic>),
    },
  );

  /// "Same again": a past order's dishes as the menu sells them today, and the ones it no longer sells
  /// that way, each with why. Nothing is added by asking.
  Future<Again> again(String orderId) => _get('/orders/$orderId/again').read(Again.fromJson);

  /// What the table owes. The tax rates on every new answer, and the charges the location puts on by itself,
  /// are kept for [savedTaxesFor].
  Future<Check> check(String orderId) async {
    final check = await _repeated('/orders/$orderId/check', Check.fromJson, fresh: _saveTaxes);
    _checksDo = check.does;
    await _keepOffer('check', check.does.toJson());
    return check;
  }

  /// What the hub does for a check beside what every hub does, as it last said with one; nothing until it has said. A
  /// check that no hub gave yet is laid out by it from its first frame, and a new one from its first dish on: its
  /// buttons do not come in with the hub's answer and push others aside (docs/nothing-shifts.md). Kept on the device,
  /// for the first check after a start of the app.
  CheckDoes get checksDo =>
      _checksDo ??
      switch (_keptOffer('check')) {
        final Map kept => CheckDoes.fromJson(kept.cast<String, dynamic>()),
        _ => const CheckDoes(),
      };
  CheckDoes? _checksDo;

  /// [check] as last answered ([_held]), beside [orderHeld].
  Check? checkHeld(String orderId) => _held('/orders/$orderId/check');

  /// Keeps the rates a check came with, for a check opened while no backend answers: as the last ones read,
  /// and under the kind of order the check is of (`order_type`), because the hub's table is the one for
  /// that kind (food to take out can be taxed otherwise than food at a table).
  Future<void> _saveTaxes(Map<String, dynamic> json) async {
    final saved = cache;
    if (saved == null) return;
    final rates = {
      'tax_lines': [
        for (final t in json['tax_lines'] as List? ?? const []) {...t as Map<String, dynamic>, 'amount': '0.00'},
      ],
      'tax_rate_pct': json['tax_rate_pct'] ?? '',
      // which rates fall on which class of dish
      'tax_table': ?json['tax_table'],
    };
    final kind = json['order_type'];
    final before = saved.peek('taxes')?['by_type'];
    final kinds = <String, dynamic>{...?(before is Map ? before.cast<String, dynamic>() : null)};
    if (kind is String && kind != '') {
      // and the charges that go on such a check by themselves: an answer that lists none, a closed check's,
      // leaves the ones this device has
      final kept = kinds[kind];
      final charges = _chargesFor(json) ?? (kept is Map ? kept['charge_table'] : null);
      kinds[kind] = {...rates, 'charge_table': ?charges};
    }
    await saved.put('taxes', {...rates, if (kinds.isNotEmpty) 'by_type': kinds});
  }

  /// The charges [json], the answer of an open check, says go on such a check by themselves, without where
  /// each stands on that one.
  static List<Map<String, dynamic>>? _chargesFor(Map<String, dynamic> json) => switch (json['charge_table']) {
    final List rows => [
      for (final row in rows)
        if (row is Map) {...row.cast<String, dynamic>()}..remove('stands'),
    ],
    _ => null,
  };

  /// The tax rates from the last check any backend priced, as an empty estimated check: what a screen with
  /// no backend works a new check's tax from. Null until a check has been read on this device.
  Check? get savedTaxes => savedTaxesFor(null);

  /// The same for an order of one kind ([Order.orderType]): the rates of the last check of that kind read on
  /// this device, and those of the last check read, whatever its kind, where none of that kind was; and the
  /// charges that go on a check of that kind by themselves, which are nothing to one of another kind. It
  /// rounds to the cent by the location's rule as this device last read it ([centRounding]): a new order is
  /// opened under the rule of the moment, not under the rule of whichever check was read last.
  Check? savedTaxesFor(String? orderType) {
    final last = cache?.peek('taxes');
    if (last == null) return null;
    final kinds = last['by_type'];
    final ofKind = kinds is Map ? kinds[orderType] : null;
    final json = ofKind is Map ? ofKind.cast<String, dynamic>() : last;
    return Check(
      does: checksDo,
      lines: const [],
      subtotal: '0.00',
      taxLines: (json['tax_lines'] as List? ?? const [])
          .map((t) => TaxLine.fromJson(t as Map<String, dynamic>))
          .toList(),
      tax: '0.00',
      taxRatePct: json['tax_rate_pct'] as String? ?? '',
      total: '0.00',
      estimated: true,
      taxTable: TaxTable.of(json['tax_table']),
      own: ofKind is Map ? OwnCharge.listOf(ofKind['charge_table']) : null,
      centRule: CentRule.of(cache?.peek('cent_rounding')?['rule']),
    );
  }

  /// How the location rounds to the cent (docs/rounding.md): the rule a new order's check is opened under,
  /// and the rules to pick from. Every answer is kept for [savedTaxesFor], so a check opened with no hub
  /// is estimated by the rule the location had (ADR 6), and it is the last answer read when nothing
  /// answers. Null from a hub older than the choice, which rounds the one way every check always was.
  Future<CentRounding?> centRounding() async {
    try {
      return await _repeated(
        '/settings/cent_rounding',
        CentRounding.fromJson,
        fresh: (json) async => cache?.put('cent_rounding', json),
      );
    } on ApiException catch (err) {
      if (err.status == 404) {
        await cache?.put('cent_rounding', const {}); // this hub has no rule but the standard one
        return null;
      }
      final saved = err.status == null ? cache?.peek('cent_rounding') : null;
      if (saved == null || saved.isEmpty) rethrow;
      return CentRounding.fromJson(saved);
    }
  }

  /// A manager (token from [adminSession]) picks the rule every order opened from now on rounds by. A check
  /// that is already open keeps the rule it was opened under.
  Future<CentRounding> saveCentRounding(String token, CentRule rule) async {
    final answer = await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/cent_rounding'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'rule': rule.id}),
      ),
    );
    final kept = answer.read(CentRounding.fromJson); // (read before it is saved, as every answer is: [_asked])
    await cache?.put('cent_rounding', answer.read((json) => json));
    return kept;
  }

  /// The discount reasons and service charges this location allows, with who may apply them. A read a
  /// screen repeats (the discount sheet, a comp, a line moved to another check): a hub with nothing newer
  /// says so, and the rules read last come back as they are. Read for a box that a tap opens, and for nothing
  /// else: a hub that takes its time leaves the box with the rules read last ([_repeated]), and refuses itself
  /// what they no longer allow.
  Future<PricingRules> pricingRules() => _repeated('/pricing/rules', PricingRules.fromJson, soon: true);

  /// Appends operations; returns the op ids the backend had not seen before and the ones it refused
  /// (a line the menu would not sell), each with the reason.
  ///
  /// Waited for longer than a read ([PosTransport.stepsTimeout]): nobody at the screen waits on it, and a
  /// hub that takes the steps after the screen stopped listening is sent them again. The wait is not held
  /// to on a backend the terminal has left meanwhile for one that answers (`follow`).
  ///
  /// An answer this app can make nothing of is a failure of the call: the outbox keeps what it sent and asks again.
  Future<AppendResult> appendOps(String orderId, List<Map<String, dynamic>> ops) =>
      _post('/orders/$orderId/ops', ops, timeout: PosTransport.stepsTimeout, follow: true).read(AppendResult.fromJson);

  // A check's history (docs/check-history.md). ---------------------------------------------------------------

  /// Everything that happened to one check, oldest first (manager token): who did what, at which screen and
  /// when. 404 with `unknown_id` for a check the hub has never heard of, and a plain 404 from a hub older
  /// than the history.
  Future<CheckHistory> checkHistory(String token, String orderId) =>
      _get('/orders/$orderId/history', headers: _bearer(token)).read(CheckHistory.fromJson);
}
