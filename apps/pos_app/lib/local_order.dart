/// The order as this screen should show it right now: what the backend last returned, with this device's
/// own operations that it may not show yet laid on top. Taps show at once; the outbox sends them in the
/// background, and the next read from the backend replaces the guess with the real thing.
///
/// The rules mirror the backend's replay (pos.sync.oplog) for the operations a terminal sends. Only the
/// backend prices lines and computes tax: the totals here are an estimate, marked as such, until it answers.
library;

import 'dart:math' as math;

import 'allergies.dart';
import 'api.dart';
import 'delivery_fee.dart';
import 'floor.dart';
import 'kitchen_word.dart';
import 'menu.dart';
import 'money.dart';
import 'order_fields.dart' show guessedGuests;
import 'outbox.dart';

export 'money.dart';

/// What the screen knew about a line it added: the price the menu showed, the choices picked, and the dish,
/// so the line can be shown priced and reopened before the backend has answered. It is kept with the step that
/// adds the line ([toJson], `Outbox.known`), so the check says the same when it is left and opened again.
class LocalLine {
  const LocalLine({this.unitPrice, this.modifiers = const [], this.itemId, this.entryId, this.zhName, this.taxClass});

  /// What [toJson] wrote, read back. What is not as it writes it is not known, and a price that is no number is no
  /// price: the check then says that it does not know one ([Check.summed]).
  factory LocalLine.of(Map<String, dynamic> json) {
    String? word(String key) => switch (json[key]) {
      final String said => said,
      _ => null,
    };
    final price = word('unit_price');
    return LocalLine(
      unitPrice: Dec.tryParse(price) == null ? null : price,
      taxClass: word('tax_class'),
      modifiers: [
        if (json['modifiers'] case final List<dynamic> said)
          for (final one in said)
            if (one case {'label': String _, 'depth': int _}) CheckModifier.fromJson(one),
      ],
      itemId: word('item_id'),
      entryId: word('entry_id'),
      zhName: word('zh_name'),
    );
  }

  Map<String, dynamic> toJson() => {
    'unit_price': ?unitPrice,
    'tax_class': ?taxClass,
    if (modifiers.isNotEmpty) 'modifiers': [for (final modifier in modifiers) modifier.toJson()],
    'item_id': ?itemId,
    'entry_id': ?entryId,
    'zh_name': ?zhName,
  };

  final String? unitPrice;

  /// The class the dish is taxed as (the menu's `tax_class`: food, an alcoholic drink, a gift card), where
  /// the screen knew it; a dish it knew none for is taxed as food until the hub answers.
  final String? taxClass;

  /// Its choices with the price of each; the estimate works out what they add for the quantity.
  final List<CheckModifier> modifiers;
  final String? itemId;
  final String? entryId;

  /// The dish's Chinese name as the menu showed it, so a person who reads the names in Chinese sees it on
  /// the check at once and not only when the hub has answered.
  final String? zhName;
}

/// What a screen knows of [line], to price a copy of it before the hub does (more of a dish the kitchen
/// already has is a new line of the extra), or to say its price where the check does not. Where the hub has
/// priced the line, on the check ([priced]) or on the order itself, its word comes first: the price of one as
/// it wrote it, its choices and the class it taxes the dish as. That is not always what this screen reckoned
/// when it added the dish ([mine]: it knows nothing of a group's free picks, and an older hub's menu named no
/// class). What the hub's word does not carry (which dish of the menu it is, its Chinese name) is still this
/// screen's to say. A price nobody said is null.
LocalLine knownOf(Line line, {LocalLine? mine, CheckLine? priced}) {
  if (priced == null && Dec.tryParse(line.unitPrice) == null) {
    return mine ?? LocalLine(itemId: line.itemId, entryId: line.entryId, zhName: line.zhName);
  }
  final String? one;
  if (priced == null) {
    one = line.unitPrice;
  } else if (Dec.tryParse(priced.unitPrice) != null) {
    one = priced.unitPrice;
  } else {
    // a hub that does not say the price of one: what it charged for those it counted, shared out
    one = priced.qty == 0 ? mine?.unitPrice : money(cents(priced.total) ~/ priced.qty);
  }
  return LocalLine(
    unitPrice: one,
    modifiers: priced?.modifiers ?? line.modifiers,
    itemId: line.itemId ?? mine?.itemId,
    entryId: line.entryId ?? mine?.entryId,
    zhName: line.zhName ?? mine?.zhName,
    taxClass: (priced == null ? line.taxClass : priced.taxClass) ?? mine?.taxClass,
  );
}

/// What is known of the dishes that [ops] put on one check out of another, by the line each is there, for the
/// queue to keep beside them ([Outbox.known]): the check that takes them says what they cost at once, and not
/// only when a hub has moved them. [lines] are the dishes on the check they leave, [known] what this device knows
/// of one of those: what the order itself says, unless a screen knows more.
Map<String, Map<String, dynamic>> knownAlong(
  List<(String, Map<String, dynamic>)> ops,
  Iterable<Line> lines, [
  LocalLine Function(Line line) known = knownOf,
]) => {
  for (final (_, data) in ops)
    if (data case {'line_id': final String id, 'from': {'line_id': final String was}})
      for (final line in lines)
        if (line.lineId == was) id: known(line).toJson(),
};

/// [order] with [ops] laid over it: this device's own operations that a read may not show yet.
///
/// A line or a payment is `pending` while an operation that made or changed it waits to be sent: the check
/// marks it. The first [accepted] of [ops] are the ones a hub has already taken (`Outbox.accepted`). They
/// are laid over the read like the rest, since a read that began before the hub's answer may not show them,
/// but they mark nothing: the hub has them. (A read that began before the answer is not counted as showing
/// them, so they stay laid over until a later read, which can be half a minute away when the hub goes again.
/// Marked, a line whose count or place had changed kept its mark all that time: Mike, 2026-12-01.)
///
/// [fees] is the location's list of what a delivery costs, as this device read it last: a price that was picked
/// here has its amount from it until the hub has written it ([DeliveryFees.priced]).
Order withLocalOps(Order order, List<Map<String, dynamic>> ops, {int accepted = 0, DeliveryFees? fees}) {
  if (ops.isEmpty) return order;
  var status = order.status;
  final fields = {...order.fields};
  final lines = {for (final l in order.lines) l.lineId: l};
  final payments = [...order.payments];
  final allergies = [...order.allergies];
  final more = <String>{}; // the dishes laid here as more of one the kitchen has, until a send takes them
  var due = order.due;
  for (final (place, op) in ops.indexed) {
    final waits = place >= accepted; // still to reach a hub
    final marked = waits ? true : null; // what a hub took changes the line and leaves its mark as it is
    final data = (op['data'] as Map?)?.cast<String, dynamic>() ?? const {};
    switch (op['kind']) {
      case 'create' || 'set_field':
        if (data.containsKey('guests')) fields.remove('guests_guessed'); // somebody counted them, as the hub takes it
        fields.addAll(data);
        if (fees?.priced(data['delivery_fee']) case final fee?) fields['delivery_fee'] = fee;
      case 'add_line':
        final id = data['line_id'] as String;
        if (lines.containsKey(id)) continue; // the backend has it already
        final request = data['request'];
        final req = request is Map ? LineRequest.fromJson(request.cast<String, dynamic>()) : null;
        lines[id] = Line(
          lineId: id,
          item: data['item'] as String? ?? '',
          qty: data['qty'] as int? ?? 1,
          status: 'active',
          seat: data['seat'] as int?,
          course: data['course'] as String?,
          note: data['note'] as String? ?? '',
          rank: (data['rank'] as num?)?.toDouble() ?? _last(lines),
          entryId: req?.entryId,
          request: req,
          replaces: data['replaces'] as String?,
          moreOf: data['more_of'] as String?,
          by: data['by'] as String? ?? '',
          byId: data['by_id'] as String?,
          // an edit voids a dish and adds the changed one: it stays on the checks the dish was put on
          checks: checkNumbers(data['checks']) ?? lines[data['replaces']]?.checks,
          // a dish that came from another check already sent: the kitchen has it
          fired: data['from'] is Map && data['sent'] != null,
          // changed while it was on hold: the changed dish is still kept back
          onHold: lines[data['replaces']]?.fired == false && lines[data['replaces']]!.onHold,
          pending: waits,
        );
      case 'set_line':
        final line = lines[data['line_id']];
        if (line != null && line.isActive && line.fired && _saysHowMany(data)) {
          _asMany(lines, line, op, data, laid: more, waits: waits);
        } else if (line != null && line.isActive) {
          lines[line.lineId] = line.copyWith(
            qty: data['qty'] as int?,
            note: data['note'] as String?,
            seat: data['seat'] as int?,
            clearSeat: data.containsKey('seat') && data['seat'] == null,
            course: data['course'] as String?,
            clearCourse: data.containsKey('course') && data['course'] == null,
            rank: (data['rank'] as num?)?.toDouble(),
            checks: checkNumbers(data['checks']),
            clearChecks: data.containsKey('checks') && checkNumbers(data['checks']) == null,
            // only a dish the kitchen was not sent is kept back, and only a plain yes is a hold
            onHold: data.containsKey('on_hold') ? data['on_hold'] == true && !line.fired : null,
            pending: marked,
          );
        }
      case 'void_line':
        final line = lines[data['line_id']];
        if (line != null && line.isActive) {
          lines[line.lineId] = line.copyWith(status: line.fired ? 'void' : 'removed', pending: marked);
        }
      case 'move_line':
        // gone to another check: off this one, sent or not, and no void
        final line = lines[data['line_id']];
        if (line != null && line.isActive && data['to'] is Map) {
          lines[line.lineId] = line.copyWith(status: 'removed', pending: marked);
        }
      case 'allergy':
        // the latest word on a seat stands; one with nothing in it takes the seat's allergy off
        final told = Allergy.fromJson(data);
        allergies.removeWhere((a) => a.seat == told.seat);
        if (!told.isEmpty) allergies.add(told);
      case 'fire':
        final course = data['course'] as String? ?? '*';
        // sent when this screen stamped it, as the hub will say once it has it
        final at = int.tryParse((op['hlc'] as String? ?? '').split('-').first);
        // as the hub reads it (docs/hold.md): a dish on hold stays, and once a dish went every hold is over
        var went = false;
        for (final line in lines.values.toList()) {
          if (line.isActive && !line.fired && !line.onHold && (course == '*' || line.course == course)) {
            lines[line.lineId] = line.copyWith(fired: true, sentMs: at, pending: marked);
            went = true;
          }
        }
        if (went) {
          more.clear();
          for (final line in lines.values.toList()) {
            if (line.onHold) lines[line.lineId] = line.copyWith(onHold: false);
          }
        }
      case 'done':
        // a server said dishes went out (the pass's own word), or took that back: the check shows it at once
        if (data['station'] != passStation) continue;
        final at = data['done'] == false ? null : int.tryParse((op['hlc'] as String? ?? '').split('-').first);
        for (final id in data['line_ids'] as List? ?? const []) {
          final line = lines[id];
          final said = line?.kitchen;
          if (line != null && said != null) lines[line.lineId] = line.copyWith(kitchen: said.out(at));
        }
      case 'close':
        if (status != 'void') status = 'closed';
      case 'reopen':
        if (status == 'closed') status = 'open';
      case 'void_order':
        status = 'void';
      case 'pay':
        final id = data['payment_id'] as String? ?? '';
        if (id.isNotEmpty && !payments.any((p) => p.paymentId == id)) {
          payments.add(
            Payment(
              paymentId: id,
              method: data['method'] as String? ?? 'cash',
              amount: data['amount']?.toString() ?? '0',
              tendered: data['tendered']?.toString(),
              note: data['note'] as String? ?? '',
              by: data['by'] as String? ?? '',
              check: data['check'] is int ? data['check'] as int : null,
              pending: waits,
            ),
          );
          // money taken here that the hub has not counted yet comes off what its list says is still due
          if (due != null) due = money(math.max(0, cents(due) - cents(data['amount']?.toString() ?? '0')));
        }
    }
  }
  return Order(
    orderId: order.orderId,
    status: status,
    fields: fields,
    lines: lines.values.toList(),
    fired: order.fired,
    payments: payments,
    allergies: allergies..sort((a, b) => (a.seat ?? 0).compareTo(b.seat ?? 0)),
    discounts: order.discounts,
    traded: order.traded,
    openedMs: order.openedMs,
    due: due,
    seated: order.seated,
  );
}

/// The place after everything on the check, where the hub puts a dish that names none.
double _last(Map<String, Line> lines) => lines.values.fold(0.0, (top, line) => math.max(top, line.rank)) + 1;

/// Whether a `set_line` says how many of the dish there are and nothing else of it.
bool _saysHowMany(Map<String, dynamic> data) =>
    data['qty'] is int && !const ['seat', 'course', 'note', 'rank', 'checks', 'on_hold'].any(data.containsKey);

/// [lines] once [op] has said how many there are to be of [sent], a dish the kitchen has, for a screen that
/// showed it as nobody's having sent it. The hub leaves the dish as it was sent, and what is more than that is
/// a dish of its own, named by the operation, which waits for a send (docs/voids.md, "More of a dish the
/// kitchen has"; `pos.orders.more`, held to the same examples: test/golden_contract_test.dart). The number is
/// the whole one, so what is on the check as more of it counts: laid over a read that shows it already, the
/// operation changes nothing. Before, the check showed three of the dish and beside it the two that waited.
/// [laid] are the dishes put on so by the operations before this one.
void _asMany(
  Map<String, Line> lines,
  Line sent,
  Map<String, dynamic> op,
  Map<String, dynamic> data, {
  required Set<String> laid,
  required bool waits,
}) {
  bool isMore(Line line) {
    final met = <String>{};
    for (var of = line.moreOf; of != null && met.add(of); of = lines[of]?.moreOf) {
      if (of == sent.lineId) return true;
    }
    return false;
  }

  final beside = [
    for (final line in lines.values)
      if (line.isActive && isMore(line)) line,
  ];
  final open = beside.where((line) => !line.fired || laid.contains(line.lineId)).firstOrNull;
  final rest = beside.fold((data['qty'] as int) - sent.qty, (n, line) => identical(line, open) ? n : n - line.qty);
  final id = op['op_id'] as String? ?? '';
  if (rest < 0) return; // fewer than the kitchen has is a void, and the hub asks for one
  if (open != null) {
    lines[open.lineId] = rest == 0
        ? open.copyWith(status: 'removed', pending: waits ? true : null)
        : open.copyWith(qty: rest, pending: waits ? true : null);
  } else if (rest > 0 && id.isNotEmpty && !lines.containsKey(id)) {
    laid.add(id);
    // said by a screen out of reach before the dish was sent: it goes with that send, as it would have
    final at = int.tryParse((op['hlc'] as String? ?? '').split('-').first);
    final went = at != null && sent.sentMs != null && at < sent.sentMs!;
    lines[id] = Line(
      lineId: id,
      item: sent.item,
      qty: rest,
      status: 'active',
      seat: sent.seat,
      course: sent.course,
      note: sent.note,
      rank: _last(lines),
      fired: went,
      sentMs: went ? sent.sentMs : null,
      request: sent.request,
      itemId: sent.itemId,
      entryId: sent.entryId,
      zhName: sent.zhName,
      moreOf: sent.lineId,
      by: data['by'] as String? ?? '',
      byId: data['by_id'] as String?,
      checks: sent.checks,
      pending: waits,
    );
  }
}

/// The guests [order] says it has: none where it says no number.
int _guests(Order order) => switch (order.fields['guests']) {
  final int guests => guests,
  _ => 0,
};

/// How many of them somebody counted, or its dishes count: as many as there are seats with a dish. The hub goes
/// by the same (`pos.orders.party`, held to the same examples: test/golden_contract_test.dart).
int _counted(Order order) {
  final guests = _guests(order), guessed = guessedGuests(order.fields);
  if (guessed == 0) return guests;
  final served = {
    for (final line in order.activeLines)
      if ((line.seat ?? 0) > 0) line.seat,
  };
  return math.min(guests, math.max(guests - guessed, served.length));
}

/// What bringing [order] to the customer costs, as the row the hub puts on its check: only while it is a
/// delivery, and only where there is something to charge (`fee_charged` of `pos.orders.delivery_fee`). It goes by
/// the order on this screen, where another price was picked or the customer comes for it after all. [had] is the
/// row the check has: it stays where it charges the same, and where nobody here knows what the new price is.
CheckCharge? _deliveryFee(Order order, CheckCharge? had, TaxTable? table) {
  if (!order.isDelivery) return null;
  final fee = order.deliveryFee;
  if (fee == null) return order.fields['delivery_fee'] == null ? null : had;
  if (cents(fee.amount) == 0) return null;
  if (had != null && cents(had.value) == cents(fee.amount)) return had;
  const taxClass = 'delivery_fee';
  final taxed = fee.taxed && (table == null || table.ratesOn(taxClass).isNotEmpty);
  return CheckCharge(
    chargeId: CheckCharge.deliveryFee,
    name: 'Delivery fee',
    kind: 'amount',
    value: fee.amount,
    amount: fee.amount,
    taxed: taxed,
    taxClass: taxed ? taxClass : null,
  );
}

/// The backend's check, worked out again for the lines this screen added or took off since: `estimated`
/// until the backend has priced them.
///
/// The same sums in the same order as the hub's `check_for` (pos.orders.check), on what it last said of the
/// check. Each dish at its price for the quantity on this screen. The discounts on a dish first, then those
/// on the check, a guest's points last of each, every one capped at what is left to take from (a comp is
/// all of it, a percentage is of it, an amount goes up to it). A discount on the check is spread over the
/// dishes it may come off in proportion to what each is worth, so each dish is taxed on what is left of it,
/// and points take nothing off a class they leave out (alcoholic drinks, unless the owner said otherwise).
/// Then the charges, on what is left. Then the tax, by the hub's table of rates ([Check.taxTable]): each
/// rate on the dishes and charges of the classes it taxes and on no others, rounded the way the location
/// rounds. A check a manager marked tax exempt stays exempt whatever is added to it.
///
/// Whatever falls between two cents on the way (a percentage off, a percentage charged, a tax) goes to the
/// cent by the rule the check was opened under ([Check.centRule], docs/rounding.md). Only the sharing of a
/// check's discount over its dishes does not: each dish's part is the nearest cent, as on the hub.
///
/// Both sides are held to the same worked examples (backend/tests/contract/golden.json). From a hub older
/// than the table every rate falls on every dish, as this estimate had it before there was one.
///
/// [whole] is false for a check that a hub has and gave nobody here the prices of ([check] is then no more than the
/// rates of the last one read): what came off it, was charged on it or was paid is the hub's to say. Its dishes
/// stand at their prices, and it has no sums; nor has one with a dish that nobody here has a price for. With no
/// [check] at all no hub ever told this device a tax rate: its dishes are added up, and what they come to with the
/// tax is not known ([Check.summed]). [does] is what the hub does for it where no hub gave it yet ([Check.does]).
Check estimateCheck(Check? check, Order order, Map<String, LocalLine> local, {bool whole = true, CheckDoes? does}) {
  final active = order.activeLines;
  final known = {for (final l in check?.lines ?? const <CheckLine>[]) l.lineId: l};
  // the charges the location puts on by itself go by the party as this screen has it: somebody has counted
  // the guests, or one has come or gone
  final guests = _guests(order), counted = _counted(order);
  final own = check?.own?.map((c) => c.at(guests: guests, counted: counted)).toList();
  final table = check?.taxTable;
  final hadFee = check?.charges.where((c) => c.isDeliveryFee).firstOrNull;
  final fee = _deliveryFee(order, hadFee, table); // and what a delivery costs by the order as it is here
  final changed =
      active.any((l) => known[l.lineId]?.qty != l.qty) ||
      known.keys.any((id) => !active.any((l) => l.lineId == id)) ||
      (own ?? const []).indexed.any((c) => c.$2.stands != check!.own![c.$1].stands) ||
      !identical(fee, hadFee);
  final paid = order.payments.fold(0, (sum, p) => sum + cents(p.amount));
  if (check != null && !changed && whole) {
    if (order.payments.length == check.payments.length) return check;
    // money taken here and nothing else: what the check comes to stands, and so do a split table's checks
    final due = check.summed ? money(math.max(0, cents(check.total) - paid)) : notKnown;
    return check.withPaid(paid: money(paid), due: due);
  }

  final rule = check?.centRule ?? CentRule.standard;
  final lines = <CheckLine>[];
  for (final line in active) {
    final priced = known[line.lineId];
    if (priced != null) {
      // the backend's price for one, times the quantity on this screen
      lines.add(
        priced.qty == line.qty
            ? priced
            : priced.withQty(
                line.qty,
                money(_forMany(priced, line.qty, rule)),
                modifiers: _forQty(priced.modifiers, line.qty, rule),
              ),
      );
      continue;
    }
    // what the hub says of it on the order, read a moment before or after its check, or what this screen knew. More
    // of a dish the kitchen has costs what that dish does, where no screen put it on by itself ([_asMany])
    var said = knownOf(line, mine: local[line.lineId]);
    final dish = said.unitPrice != null || line.moreOf == null
        ? null
        : order.lines.where((l) => l.lineId == line.moreOf).firstOrNull;
    if (dish != null) said = knownOf(dish, mine: local[dish.lineId], priced: known[dish.lineId]);
    final price = said.unitPrice;
    if (price == null) continue; // its price comes with the next read, and until then the check has no sums
    lines.add(
      CheckLine(
        lineId: line.lineId,
        name: line.item,
        qty: line.qty,
        // the price of one times so many, then to the cent: the hub's `cents(unit * qty, rule)`
        total: money((Dec.tryParse(price) ?? Dec.zero).times(line.qty).centsBy(rule)),
        seat: line.seat,
        modifiers: _forQty(said.modifiers, line.qty, rule),
        unitPrice: price,
        taxClass: said.taxClass,
      ),
    );
  }
  final summed = whole && lines.length == active.length, rated = check != null || lines.isEmpty;
  String sum(int amount) => summed ? money(amount) : notKnown;
  String withTax(int amount) => summed && rated ? money(amount) : notKnown;
  final subtotal = lines.fold(0, (sum, l) => sum + cents(l.total));

  final net = {for (final l in lines) l.lineId: cents(l.total)}; // what each line is worth after its discounts
  final classes = {for (final l in lines) l.lineId: l.taxClass ?? _food};
  final qty = {for (final l in lines) l.lineId: l.qty};
  final off = {for (final l in lines) l.lineId: 0}; // what came off each line itself
  final discounts = <CheckDiscount>[];
  var discountTotal = 0;
  for (final d in _inOrder(check?.discounts ?? const [])) {
    // an edit voids a line and adds the changed dish as a new one: a comp on the old line is on the new
    final lineId = d.lineId == null ? null : order.currentLine(d.lineId!);
    if (lineId != null && !net.containsKey(lineId)) continue; // its line came off
    int amount;
    if (lineId != null) {
      amount = _takes(d, net[lineId]!, rule, asSaid: table == null);
      // points traded for a dish pay for one of it, as it stands after what else came off it
      if (d.reward != null) {
        amount = math.min(amount, divided(net[lineId]!, math.max(qty[lineId]!, 1), rule: rule));
      }
      if (amount > 0) {
        net[lineId] = net[lineId]! - amount;
        off[lineId] = off[lineId]! + amount;
      }
    } else {
      // off the dishes it may come off: their part of the check is what there is to take from
      final part = {
        for (final MapEntry(:key, :value) in net.entries)
          if (!d.notOn.contains(classes[key])) key: value,
      };
      amount = _takes(d, part.values.fold(0, (a, b) => a + b), rule, asSaid: table == null);
      _spread(amount, part);
      net.addAll(part);
    }
    discountTotal += amount;
    discounts.add(d.withAmount(sum(amount), lineId: lineId));
  }
  final discounted = net.values.fold(0, (a, b) => a + b);

  final charges = <CheckCharge>[];
  var chargeTotal = 0;
  for (final c in [
    for (final c in own ?? const <OwnCharge>[])
      if (c.stands == 'on') c.charge,
    // the ones that do not go by the list: somebody put them on, or it is the one fee the location has for every
    // delivery, which gives way to the price picked for this one
    for (final c in check?.charges ?? const <CheckCharge>[])
      if (!c.isDeliveryFee &&
          (own == null || !(c.automatic && fee != null) && !own.any((o) => o.chargeId == c.chargeId)))
        c,
    ?fee,
  ]) {
    final amount = c.kind == 'percent' ? percentOf(discounted, c.value, rule) : cents(c.value, rule);
    chargeTotal += amount;
    charges.add(c.withAmount(c.kind == 'percent' ? sum(amount) : money(amount)));
  }

  var exempt = check?.exempt;
  var taxLines = check?.taxLines ?? const <TaxLine>[];
  var ratePct = check?.taxRatePct ?? '';
  int tax;
  if (table != null) {
    // each dish by its own class on what is left of it, and each charge that is taxed by its own
    taxLines = table.taxOn([
      for (final l in lines) (classes[l.lineId]!, net[l.lineId]!),
      for (final c in charges)
        if (c.taxClass != null) (c.taxClass!, cents(c.amount)),
    ], rule);
    ratePct = taxLines.fold(Dec.zero, (sum, t) => sum + (Dec.tryParse(t.ratePct) ?? Dec.zero)).toString();
    tax = taxLines.fold(0, (sum, t) => sum + cents(t.amount));
    if (exempt != null) {
      // the lines stay, at nothing, and what the tax would have been is kept beside who the check is for
      exempt = exempt.withTax(sum(tax));
      taxLines = [for (final t in taxLines) t.withAmount('0.00')];
      tax = 0;
    }
  } else {
    // a hub older than the table: every rate it named, on every dish and every charge it called taxed
    final rates = [for (final t in taxLines) t.ratePct];
    if (rates.isEmpty && ratePct.isNotEmpty) rates.add(ratePct);
    final taxed = charges.fold(discounted, (sum, c) => c.taxed ? sum + cents(c.amount) : sum);
    tax = exempt != null ? 0 : rates.fold(0, (sum, rate) => sum + percentOf(taxed, rate, rule));
  }
  final total = discounted + chargeTotal + tax;
  return Check(
    lines: [
      for (final l in lines)
        off[l.lineId] == 0 && !l.isDiscounted ? l : l.withQty(l.qty, l.total, discount: money(off[l.lineId]!)),
    ],
    subtotal: sum(subtotal),
    discounts: discounts,
    discountTotal: sum(discountTotal),
    charges: charges,
    chargeTotal: sum(chargeTotal),
    own: own,
    taxLines: taxLines,
    tax: exempt == null ? withTax(tax) : '0.00',
    taxRatePct: ratePct,
    total: withTax(total),
    payments: check?.payments ?? const [],
    paid: money(paid),
    due: withTax(total - paid < 0 ? 0 : total - paid),
    estimated: true,
    summed: summed && rated,
    // what each check of a split table comes to is the hub's to say: none here until it answers
    split: check?.split ?? SplitMode.one,
    does: does ?? check?.does ?? const CheckDoes(),
    exempt: exempt,
    taxTable: table,
    centRule: rule,
  );
}

/// What the hub taxes a dish as when nobody said what it is (`check_for`).
const _food = 'prepared_food';

/// What [qty] of a dish the hub priced comes to: its price for one, times so many, to the cent by [rule].
int _forMany(CheckLine priced, int qty, CentRule rule) {
  final one = Dec.tryParse(priced.unitPrice);
  if (one != null) return one.times(qty).centsBy(rule);
  // a hub that does not say the price of one: what it charged for those it counted, shared out
  return priced.qty == 0 ? cents(priced.total) : cents(priced.total) ~/ priced.qty * qty;
}

/// The order the hub takes discounts off in: a dish's own first, then the check's, a guest's points last of
/// each, and otherwise as they were put on, which is the order its check lists them in.
List<CheckDiscount> _inOrder(List<CheckDiscount> discounts) {
  int place(CheckDiscount d) => (d.lineId == null ? 2 : 0) + (d.spendsPoints ? 1 : 0);
  final rows = [for (final (i, d) in discounts.indexed) (place(d), i, d)]
    ..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
  return [for (final row in rows) row.$3];
}

/// What a discount takes off [base], the cents left on its dish or on the dishes of the check it may come
/// off: all of it for a comp, its percentage of it, or its amount, and never more than there is. A part
/// of a cent goes by [rule], the check's.
///
/// [asSaid] is for a hub that does not say which dishes a guest's points leave out: what it last said they
/// take off stands, until it says again.
int _takes(CheckDiscount d, int base, CentRule rule, {required bool asSaid}) {
  if (base <= 0) return 0;
  final amount = switch (d.kind) {
    'comp' => base,
    'percent' => percentOf(base, d.value, rule),
    _ when asSaid && d.spendsPoints => cents(d.amount),
    _ => cents(d.value, rule),
  };
  return amount.clamp(0, base);
}

/// Takes [amount] off the lines of [net] in proportion to what each is worth, so each line's tax is on
/// what is left of it; the odd cent lands on the largest line (the hub's `_spread`). Each line's part is
/// the nearest cent whatever rule the check rounds by: this shares an amount out, and rounds none.
void _spread(int amount, Map<String, int> net) {
  final base = net.values.fold(0, (a, b) => a + b);
  if (amount <= 0 || base <= 0) return;
  final shares = {for (final MapEntry(:key, :value) in net.entries) key: divided(amount, base, times: value)};
  final odd = amount - shares.values.fold<int>(0, (a, b) => a + b);
  if (odd != 0) {
    final largest = net.keys.reduce((a, b) => net[b]! > net[a]! || (net[b] == net[a] && b.compareTo(a) > 0) ? b : a);
    shares[largest] = shares[largest]! + odd;
  }
  for (final MapEntry(:key, :value) in shares.entries) {
    net[key] = net[key]! - value;
  }
}

/// This screen's own price for a configured line, from the menu it has: the size's price plus every chosen
/// extra that costs something (a choice marked "no" is free and one marked Extra is charged again where the
/// menu says so, as the backend has it), the choices on a
/// chosen dish included, with a problem for each required choice still missing and for whatever on it is sold out.
/// Shown until the backend's own price is there, which a moment later reads the same, and while none answers (ADR 6);
/// the backend prices the line for real once it is back.
///
/// [allSold] are the sizes of which the last one is sold ([Menus.allSold]), which reads otherwise than one that
/// somebody marked. For a line that was [rung] in before it is no problem at all: changed, it gives its own back first
/// (`count_ops` in pos/orders/counts.py).
Priced localPrice(
  String name,
  List<VariantOffer> variants,
  ItemDetail? detail,
  LineRequest request, {
  Set<String> allSold = const {},
  bool rung = false,
}) {
  final picked = variants.where((v) => v.variantId == request.variantId).firstOrNull;
  final variant = picked ?? variants.firstOrNull;
  final problems = <String>[
    if (picked != null && !picked.available)
      ..._out(name, counted: picked.left == 0 || allSold.contains(picked.variantId), rung: rung),
  ];
  // a dish that asks its price costs what was typed for it, as the hub will have it
  final base = request.price != null ? cents(request.price!) : (variant == null ? 0 : cents(variant.price));
  final unit = base + choicesPrice(detail?.groups ?? const [], request, problems, allSold: allSold, rung: rung);
  return Priced(name: name, unitPrice: money(unit), problems: problems, estimated: true, taxClass: detail?.taxClass);
}

/// What a choice still missing is asked for as, by the name of its [group]: "Choose rice", and "Choose sauce for Kappa
/// Maki" one dish down ([on]). A name that asks by itself ("Pick a side") is said as it is.
///
/// Word for word what the hub says once it has answered (`choose` in pos/menu/why_not.py), or the line under the total
/// would change by itself a moment after each tap: the shared examples hold the two together.
String chooseWords(String group, {String? on}) {
  final capitals = RegExp(r'\p{Lu}', unicode: true);
  var words = [
    for (final word in group.split(RegExp(r'\s+')))
      if (word.isNotEmpty) capitals.allMatches(word).length > 1 ? word : word.toLowerCase(),
  ].join(' ').replaceFirst(RegExp('^(your )?choice of '), '');
  if (!words.startsWith(RegExp('choose |pick |select '))) words = 'choose ${words.isEmpty ? 'an option' : words}';
  return '${words[0].toUpperCase()}${words.substring(1)}${on == null ? '' : ' for $on'}';
}

/// What is still missing among [choices] on [groups], down through the dishes chosen in them, as the hub asks for it
/// ("Choose rice"). Empty where no question waits for an answer.
List<String> choicesMissing(List<GroupDetail> groups, Choices choices) {
  final missing = <String>[];
  choicesPrice(groups, choices, missing, asksOnly: true);
  return missing;
}

/// The same with what is sold out among them. Empty where the dish can go on the check as it is.
List<String> choicesWrong(List<GroupDetail> groups, Choices choices) {
  final wrong = <String>[];
  choicesPrice(groups, choices, wrong);
  return wrong;
}

/// What the choices add to one of a dish, in cents, down through the choices on any chosen dish; a problem
/// goes on [problems] for each choice that is sold out and for each required group still short ("Choose sauce for Kappa
/// Maki" one level down), in the hub's words and in its order, or the lines under the total would change places once it
/// has answered: group by group, and in a group what was picked first; then the chosen dishes, each with what is wrong
/// on it. What ran out is not priced, and takes none of the picks its group gives free. A chosen dish of which nothing
/// is said comes with its defaults, there too. With [asksOnly] the questions alone are put on [problems]; [allSold] and
/// [rung] as in [localPrice].
int choicesPrice(
  List<GroupDetail> groups,
  Choices choices,
  List<String> problems, {
  String? on,
  bool asksOnly = false,
  Set<String> allSold = const {},
  bool rung = false,
}) {
  var total = 0;
  final dishes = <OptionDetail>[];
  for (final g in groups) {
    final options = {for (final option in g.options) option.optionId: option};
    final out = <String>{};
    for (final id in choices.selections[g.groupId] ?? const <String>[]) {
      final option = options[id];
      if (option == null || choices.prefixes[id] == 'no') continue;
      if (option.isDish) {
        dishes.add(option);
      } else if (!option.available) {
        out.add(id);
        if (!asksOnly) problems.addAll(_out(option.name));
      }
    }
    total += picksCents(g, choices, without: out).values.fold(0, (sum, cents) => sum + cents);
    if (g.required && choices.units(g.groupId) < g.minSelect) problems.add(chooseWords(g.name, on: on));
  }
  for (final dish in dishes) {
    if (!dish.available && !asksOnly) {
      problems.addAll(_out(dish.name, counted: allSold.contains(dish.linkedVariant), rung: rung));
    }
    final inside = choices.nested[dish.optionId] ?? defaultChoices(dish.groups);
    total += choicesPrice(
      dish.groups,
      inside,
      problems,
      on: dish.name,
      asksOnly: asksOnly,
      allSold: allSold,
      rung: rung,
    );
  }
  return total;
}

/// What is said of [name], which is out, in the hub's words: marked by somebody, or [counted] down to none, which is
/// nothing to a line that was [rung] in before.
List<String> _out(String name, {bool counted = false, bool rung = false}) => [
  if (!counted) '$name is sold out' else if (!rung) 'No $name left',
];

/// Orders this device opened that no backend has heard of yet (their `create` is still queued): the list
/// and the floor map show them while the screen is capturing only, so a check can be reopened to add to it.
List<Order> queuedOrders(Outbox outbox) {
  final byOrder = <String, List<Map<String, dynamic>>>{};
  for (final op in outbox.pendingOps) {
    byOrder.putIfAbsent(op['order_id'] as String, () => []).add(op);
  }
  return [
    for (final MapEntry(key: id, value: ops) in byOrder.entries)
      if (ops.any((op) => op['kind'] == 'create')) withLocalOps(Order.empty(id), ops),
  ];
}

/// The same orders as checks on their tables, for the floor map. Each carries a timer worked out here the
/// way the hub does once it hears of the check, near enough for a countdown ring while it has not: sat since
/// the check was opened, dishes unsent since the first was added, a course held or everything sent since
/// the last fire.
Map<String, List<TableCheck>> queuedChecks(Outbox outbox) {
  final out = <String, List<TableCheck>>{};
  final opened = <String, int>{}; // order id -> when its create was stamped
  final firstLine = <String, int>{}; // -> when its first dish was added
  final lastFire = <String, int>{}; // -> when it was last fired
  final firedCourses = <String, Set<String>>{};
  for (final op in outbox.pendingOps) {
    final id = op['order_id'] as String;
    final wall = int.tryParse((op['hlc'] as String? ?? '').split('-').first);
    if (op['kind'] == 'create' && wall != null) opened[id] = wall;
    if (op['kind'] == 'add_line' && wall != null) firstLine.putIfAbsent(id, () => wall);
    if (op['kind'] == 'fire') {
      firedCourses.putIfAbsent(id, () => {}).add((op['data'] as Map?)?['course'] as String? ?? '*');
      if (wall != null) lastFire[id] = wall;
    }
  }
  for (final order in queuedOrders(outbox)) {
    if (order.table.isEmpty || !order.isOpen) continue;
    final id = order.orderId;
    final held = order.heldCourses.toList();
    final (stage, since) = order.activeLines.isEmpty
        ? ('sat', opened[id])
        : !firedCourses.containsKey(id)
        ? ('unsent', firstLine[id])
        : (held.isEmpty ? 'fired' : 'held', lastFire[id]);
    out
        .putIfAbsent(order.table, () => [])
        .add(
          TableCheck(
            orderId: id,
            guests: order.fields['guests'] as int?,
            guessed: guessedGuests(order.fields),
            server: order.fields['server'] as String?,
            serverId: order.fields['server_id'] as String?,
            openedMs: opened[id],
            items: order.activeLines.fold(0, (n, l) => n + l.qty),
            fired: [...?firedCourses[id]],
            held: held,
            timer: since == null ? null : TableTimer(stage: stage, sinceMs: since),
          ),
        );
  }
  return out;
}

/// The checks handed to another server on this device that no backend has heard of yet: order id -> the
/// server's name and id, the last hand-over winning.
Map<String, (String?, String?)> queuedServers(Outbox outbox) => {
  for (final op in outbox.pendingOps)
    if (op['kind'] == 'set_field')
      if (op['data'] case {'server': final String? name, 'server_id': final String? id})
        op['order_id'] as String: (name, id),
};

/// The checks this device moved to another table that no backend has heard of yet (order id -> table id,
/// the last move winning), and the ones it emptied into another check and closed.
(Map<String, String>, Set<String>) queuedTables(Outbox outbox) {
  final moved = <String, String>{};
  final gone = <String>{};
  final created = <String>{};
  for (final op in outbox.pendingOps) {
    final id = op['order_id'] as String;
    final data = (op['data'] as Map?) ?? const {};
    if (op['kind'] == 'create') created.add(id); // a check opened here: `queuedChecks` puts it on the map
    if (op['kind'] != 'set_field') continue;
    if (data['table'] != null && !created.contains(id)) moved[id] = data['table'].toString();
    if (data['merged_into'] != null) gone.add(id);
  }
  return (moved, gone);
}

/// What a choice changes on a line, with its sign: "+0.50"; a choice that takes something off reads the
/// accounting way, "(2.00)"; one that changes nothing reads as nothing.
String priceChange(String amount) {
  final value = cents(amount);
  if (value == 0) return '';
  return value > 0 ? '+${money(value)}' : inParens(amount);
}

/// What a discount took off, the accounting way: "(30.00)".
String inParens(String amount) => amount == notKnown ? amount : '(${grouped(money(cents(amount).abs()))})';

/// A line's choices with what each adds for [qty] of the dish, to the cent by [rule].
List<CheckModifier> _forQty(List<CheckModifier> modifiers, int qty, CentRule rule) => [
  for (final m in modifiers)
    CheckModifier(
      m.label,
      price: m.price,
      amount: money((Dec.tryParse(m.price) ?? Dec.zero).times(qty).centsBy(rule)),
      depth: m.depth,
    ),
];
