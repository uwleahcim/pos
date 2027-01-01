import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/local_order.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> op(String kind, Map<String, dynamic> data) => {'order_id': 'o1', 'kind': kind, 'data': data};

Line hubLine(String id, {bool fired = false, String course = '2', double rank = 0}) =>
    Line(lineId: id, item: 'Spring Roll', qty: 1, status: 'active', course: course, fired: fired, rank: rank);

const taxes = [
  TaxLine(name: 'Massachusetts meals tax', ratePct: '6.25', amount: '0.00'),
  TaxLine(name: 'Winchester meals tax', ratePct: '0.75', amount: '0.00'),
];

Map<String, dynamic> fixture(String name) =>
    jsonDecode(File('test/fixtures/$name.json').readAsStringSync()) as Map<String, dynamic>;

void main() {
  test("this screen's price for a dish includes the choices on the dishes chosen on it", () {
    final c5 = ItemDetail.fromJson(fixture('item_c5'));
    final request = LineRequest(variantId: 'C5:regular', entryId: 'dinner:C5');
    fillDefaults(c5.groups, request);
    expect(localPrice('Combination Plate', c5.variants, c5, request).unitPrice, '14.50');
    final gtc = request.inside('entree_slot:gtc');
    gtc.selections['addons'] = ['addons:shrimp', 'addons:sauce'];
    gtc.prefixes['addons:sauce'] = 'no'; // left off: free, as on the hub
    request.selections['rice_slot'] = ['rice_slot:brown'];
    final priced = localPrice('Combination Plate', c5.variants, c5, request);
    expect((priced.unitPrice, priced.ok), ('19.50', true)); // 14.50 + 4.00 shrimp + 1.00 brown rice, as the hub
    // a required choice still open on the chosen dish is a problem named for that dish
    gtc.selections.remove('rice');
    expect(localPrice('Combination Plate', c5.variants, c5, request).problems, [
      "Choose rice for General Tso's Chicken",
    ]);
  });

  test("the estimate keeps a choice's depth when it scales the line", () {
    const read = Check(
      lines: [
        CheckLine(
          lineId: 'L1',
          name: 'Combination Plate',
          qty: 1,
          total: '19.50',
          modifiers: [
            CheckModifier("General Tso's Chicken"),
            CheckModifier('Add shrimp', price: '4.00', amount: '4.00', depth: 1),
          ],
        ),
      ],
      subtotal: '19.50',
      taxLines: taxes,
      tax: '1.37',
      taxRatePct: '7.00',
      total: '20.87',
    );
    final order = Order(
      orderId: 'o1',
      status: 'open',
      fields: const {},
      lines: [const Line(lineId: 'L1', item: 'Combination Plate', qty: 2, status: 'active')],
      fired: const {},
    );
    final line = estimateCheck(read, order, const {}).line('L1')!;
    expect(line.modifiers.map((m) => (m.label, m.amount, m.depth)), [
      ("General Tso's Chicken", '0.00', 0),
      ('Add shrimp', '8.00', 1),
    ]);
  });

  test('more of a dish the kitchen has costs what the dish does, before the hub has priced it', () {
    // another screen sent the beer a moment ago; this one had said three (golden.json, `more`)
    final read = Order(
      orderId: 'o1',
      status: 'open',
      fields: const {},
      lines: [
        const Line(
          lineId: 'L1',
          item: 'Tsingtao',
          qty: 1,
          status: 'active',
          seat: 2,
          course: '1',
          note: 'cold',
          fired: true,
        ),
      ],
      fired: const {},
    );
    final check = Check.fromJson(const {
      'lines': [
        {
          'line_id': 'L1',
          'name': 'Tsingtao',
          'qty': 1,
          'unit_price': '8.50', // with its choices
          'total': '8.50',
          'tax_class': 'alcohol',
          'modifiers': [
            {'label': 'In a glass', 'price': '1.00', 'amount': '1.00'},
          ],
        },
      ],
      'subtotal': '8.50',
      'tax_rate_pct': '7.00',
      'tax': '0.60',
      'total': '9.10',
    });
    final order = withLocalOps(read, [
      {
        ...op('set_line', {'line_id': 'L1', 'qty': 3, 'by': 'Amy', 'by_id': 's1'}),
        'op_id': 'n1',
      },
    ]);
    final extra = order.lines.last;
    expect((extra.lineId, extra.item, extra.qty, extra.fired, extra.moreOf), ('n1', 'Tsingtao', 2, false, 'L1'));
    expect((extra.seat, extra.course, extra.note, extra.by, extra.byId), (2, '1', 'cold', 'Amy', 's1'));
    final sums = estimateCheck(check, order, const {});
    expect(
      [for (final l in sums.lines) (l.lineId, l.qty, l.total, l.taxClass)],
      [('L1', 1, '8.50', 'alcohol'), ('n1', 2, '17.00', 'alcohol')],
    );
    expect(sums.line('n1')!.modifiers.single.amount, '2.00');
  });

  test('a new check shows its table and dishes before the hub has heard of it', () {
    final order = withLocalOps(const Order.empty('o1'), [
      op('create', {'table': 'A7', 'guests': 4}),
      op('add_line', {'line_id': 'L1', 'item': 'Spring Roll', 'qty': 2, 'seat': 1, 'course': '1'}),
    ]);
    expect(order.table, 'A7');
    expect(order.fields['guests'], 4);
    final line = order.lines.single;
    expect((line.qty, line.seat, line.course, line.pending, line.isActive), (2, 1, '1', true, true));
  });

  test('taking a line off and firing follow the hub rules', () {
    final hub = Order(
      orderId: 'o1',
      status: 'open',
      fields: const {},
      lines: [
        hubLine('L1'),
        hubLine('L2', fired: true),
        hubLine('L3', course: '1'),
      ],
      fired: const {},
    );
    final order = withLocalOps(hub, [
      op('void_line', {'line_id': 'L1'}), // never fired: it just comes off
      op('void_line', {'line_id': 'L2'}), // fired: a void
      op('add_line', {'line_id': 'L1', 'item': 'again'}), // the hub already has L1: ignored
      op('fire', {'course': '1'}),
    ]);
    final byId = {for (final l in order.lines) l.lineId: l};
    expect(byId['L1']!.status, 'removed');
    expect(byId['L2']!.status, 'void');
    expect(byId['L3']!.fired, isTrue);
    expect(order.shownLines.map((l) => l.lineId), ['L2', 'L3']);
    expect(order.heldCourses, isEmpty);
    expect(withLocalOps(hub, const []), same(hub));
  });

  test('a dragged line takes its new course and place at once; a new line goes after everything', () {
    final hub = Order(
      orderId: 'o1',
      status: 'open',
      fields: const {},
      lines: [
        hubLine('L1', course: '1', rank: 1),
        hubLine('L2', course: '1', rank: 2),
        hubLine('L3', rank: 3),
      ],
      fired: const {},
    );
    final order = withLocalOps(hub, [
      op('set_line', {'line_id': 'L1', 'course': '2', 'rank': 2.5}),
      op('set_line', {'line_id': 'L2', 'rank': 0.5}),
      op('set_line', {'line_id': 'L3', 'course': null}),
      op('add_line', {'line_id': 'L4', 'item': 'Tea'}),
    ]);
    final byId = {for (final l in order.lines) l.lineId: l};
    expect((byId['L1']!.course, byId['L1']!.rank), ('2', 2.5));
    expect((byId['L2']!.course, byId['L2']!.rank), ('1', 0.5));
    expect(byId['L3']!.course, isNull);
    expect(byId['L4']!.rank, 4.0); // after the highest rank the hub gave, as the hub itself would place it
    expect(Line.fromJson('L9', {'item': 'x', 'rank': 7}).rank, 7.0);
    expect(Line.fromJson('L9', {'item': 'x'}).rank, 0.0);
  });

  test('the estimate adds local lines at the menu price and taxes like the hub', () {
    const read = Check(
      lines: [CheckLine(lineId: 'L1', name: "General Tso's Chicken (Quart)", qty: 1, total: '25.95')],
      subtotal: '25.95',
      taxLines: taxes,
      tax: '1.82',
      taxRatePct: '7.00',
      total: '27.77',
    );
    final order = Order(
      orderId: 'o1',
      status: 'open',
      fields: const {},
      lines: [
        hubLine('L1'),
        const Line(lineId: 'L2', item: 'California Roll', qty: 1, status: 'active', pending: true),
      ],
      fired: const {},
    );
    final check = estimateCheck(read, order, {
      'L2': const LocalLine(unitPrice: '8.50', modifiers: [CheckModifier('no cucumber')]),
    });
    expect((check.estimated, check.summed), (true, true));
    expect(check.lines.map((l) => (l.lineId, l.total)), [('L1', '25.95'), ('L2', '8.50')]);
    expect(check.line('L2')!.modifiers.map((m) => m.label), ['no cucumber']);
    // 34.45: 6.25% = 2.153 -> 2.15, 0.75% = 0.258 -> 0.26, the hub's own answer for this table
    expect((check.subtotal, check.tax, check.total), ('34.45', '2.41', '36.86'));

    final unchanged = Order(orderId: 'o1', status: 'open', fields: const {}, lines: [hubLine('L1')], fired: const {});
    expect(estimateCheck(read, unchanged, const {}), same(read));
    final removed = withLocalOps(unchanged, [
      op('void_line', {'line_id': 'L1'}),
    ]);
    expect(estimateCheck(read, removed, const {}).total, '0.00');
  });

  test("a copy of a dish the hub has priced is priced by the hub's word, not by what this screen reckoned", () {
    const line = Line(lineId: 'L1', item: 'Combination Plate', qty: 2, status: 'active', fired: true);
    // this screen reckoned 12.00 for one and knew no class; the hub sold it for 10.00 (a pick was free)
    const mine = LocalLine(unitPrice: '12.00', itemId: 'C5', entryId: 'dinner:C5', zhName: '\u5957\u9910');
    const priced = CheckLine(
      lineId: 'L1',
      name: 'Combination Plate',
      qty: 2,
      total: '20.00',
      unitPrice: '10.00',
      taxClass: 'alcohol',
      modifiers: [CheckModifier('Brown rice', price: '1.00', amount: '2.00')],
    );
    final known = knownOf(line, mine: mine, priced: priced);
    expect((known.unitPrice, known.taxClass), ('10.00', 'alcohol'));
    expect(known.modifiers.single.label, 'Brown rice');
    // what the line does not say of itself, this screen still knows from when it added it
    expect((known.itemId, known.entryId, known.zhName), ('C5', 'dinner:C5', '\u5957\u9910'));

    // the price of one as the hub wrote it, not its total shared out: three at 3.335 are 10.01 (10.00 shared
    // out is 3.33 each, and two of a copy came to 6.66 where the hub says 6.67)
    const fine = CheckLine(lineId: 'L1', name: 'Half roll', qty: 3, total: '10.01', unitPrice: '3.335');
    expect(knownOf(line, priced: fine).unitPrice, '3.335');
    const order = Order(
      orderId: 'o1',
      status: 'open',
      fields: {},
      lines: [Line(lineId: 'N1', item: 'Half roll', qty: 2, status: 'active')],
      fired: {},
    );
    final check = estimateCheck(null, order, {'N1': knownOf(line, priced: fine)});
    expect(check.line('N1')!.total, '6.67');

    // a hub that does not say the price of one: its total shared out, as before
    const old = CheckLine(lineId: 'L1', name: 'Combination Plate', qty: 2, total: '20.00');
    expect(knownOf(line, mine: mine, priced: old).unitPrice, '10.00');
    // and a dish no hub has priced yet is what this screen reckoned
    expect(knownOf(line, mine: mine).unitPrice, '12.00');
    expect(knownOf(line).unitPrice, isNull);
    expect(knownOf(line).modifiers, isEmpty);
  });

  test('what a screen knew of a dish it rang in reads back whole from the words it is kept in', () {
    // kept beside the step while that waits (Outbox.known), on the disk too: the choices with what each costs,
    // the class it is taxed as, its Chinese name
    const chicken = LocalLine(
      unitPrice: '26.45',
      taxClass: 'prepared_food',
      itemId: 'GTC',
      entryId: 'dinner:87',
      zhName: '\u5de6\u5b97\u9e21',
      modifiers: [
        CheckModifier('Brown rice', price: '1.00', amount: '2.00'),
        CheckModifier('no shrimp'),
        CheckModifier('Spicy mayo', price: '0.50', amount: '0.50', depth: 1),
      ],
    );
    final back = LocalLine.of(jsonDecode(jsonEncode(chicken.toJson())) as Map<String, dynamic>);
    expect((back.unitPrice, back.taxClass, back.zhName), ('26.45', 'prepared_food', '\u5de6\u5b97\u9e21'));
    expect((back.itemId, back.entryId), ('GTC', 'dinner:87'));
    expect(back.modifiers.map((m) => (m.label, m.price, m.amount, m.depth)), [
      ('Brown rice', '1.00', '2.00', 0),
      ('no shrimp', '0.00', '0.00', 0),
      ('Spicy mayo', '0.50', '0.50', 1),
    ]);
    // a dish whose price nobody knew says none, and what is of no use is passed over
    expect(const LocalLine(itemId: 'C5').toJson(), {'item_id': 'C5'});
    final odd = LocalLine.of(const {'unit_price': 3.5, 'modifiers': 'none', 'zh_name': 7});
    expect((odd.unitPrice, odd.modifiers.length, odd.zhName), (null, 0, null));
  });

  group('what a check comes to is said only where it is known', () {
    const rolls = Line(lineId: 'L1', item: 'California Roll', qty: 2, status: 'active', unitPrice: '8.50');
    const tea = Line(lineId: 'L2', item: 'Hot tea', qty: 1, status: 'active', pending: true);
    const rates = Check(lines: [], subtotal: '0.00', taxLines: taxes, tax: '0.00', taxRatePct: '7.00', total: '0.00');
    Order order(List<Line> lines) =>
        Order(orderId: 'o1', status: 'open', fields: const {}, lines: lines, fired: const {});
    Object sums(Check check) => (check.summed, check.subtotal, check.tax, check.total, check.paid, check.due);
    const none = (false, notKnown, notKnown, notKnown, '0.00', notKnown); // what was paid stands on the order

    test('one that a hub has and did not give: its dishes stand at their prices, and it has no sum', () {
      // (it said 0.00, and nothing was asked for: what this device has are the rates of the check it read before)
      final check = estimateCheck(rates, order([rolls]), const {}, whole: false);
      expect(check.line('L1')!.total, '17.00');
      expect(sums(check), none);
      expect(check.withSums, isNull);
      expect(sums(estimateCheck(rates, order(const []), const {}, whole: false)), none);
      expect(sums(estimateCheck(null, order(const []), const {}, whole: false)), none);
    });

    test('one with a dish nobody here has a price for has none, until somebody has', () {
      final check = estimateCheck(rates, order([rolls, tea]), const {});
      expect(check.lines.map((l) => (l.lineId, l.total)), [('L1', '17.00')]);
      expect(sums(check), none);
      final priced = estimateCheck(rates, order([rolls, tea]), {'L2': const LocalLine(unitPrice: '2.50')});
      expect(sums(priced), (true, '19.50', '1.37', '20.87', '0.00', '20.87'));
      expect(priced.withSums, same(priced));
    });

    test('nor is it said what a percentage takes off or adds then', () {
      const read = Check(
        lines: [],
        subtotal: '0.00',
        taxLines: taxes,
        tax: '0.00',
        taxRatePct: '7.00',
        total: '0.00',
        discounts: [
          CheckDiscount(discountId: 'D1', reason: 'r', name: 'Friends', kind: 'percent', value: '10', amount: '0.00'),
        ],
        charges: [
          CheckCharge(chargeId: 'C1', name: 'Gratuity', kind: 'percent', value: '18', amount: '0.00'),
          CheckCharge(chargeId: 'C2', name: 'Delivery', kind: 'amount', value: '4.00', amount: '4.00'),
        ],
      );
      List<String> says(Check check) => [
        for (final discount in check.discounts) discount.amount,
        for (final charge in check.charges) charge.amount,
      ];
      expect(says(estimateCheck(read, order([rolls, tea]), const {})), [notKnown, notKnown, '4.00']);
      expect(says(estimateCheck(read, order([rolls]), const {})), ['1.70', '2.75', '4.00']);
    });

    test('a check that is tax exempt has no tax, whatever its dishes come to', () {
      const pta = TaxExempt(organisation: 'PTA', certificate: '1', approvedBy: 'Mike', by: 'Mike');
      const read = Check(
        lines: [],
        subtotal: '0.00',
        taxLines: taxes,
        tax: '0.00',
        taxRatePct: '7.00',
        total: '0.00',
        exempt: pta,
        does: CheckDoes(exempts: true),
      );
      final check = estimateCheck(read, order([rolls, tea]), const {});
      expect((check.summed, check.tax, check.total), (false, '0.00', notKnown));
    });

    test('on a device no hub ever told a tax rate the dishes are added up, and no more is said', () {
      // (34.40 stood there as the total, with no tax in it)
      final check = estimateCheck(null, order([rolls]), const {});
      expect(sums(check), (false, '17.00', notKnown, notKnown, '0.00', notKnown));
      expect(check.withSums, isNull);
    });

    test('an empty check comes to nothing, and that is known', () {
      expect(sums(estimateCheck(null, order(const []), const {})), (true, '0.00', '0.00', '0.00', '0.00', '0.00'));
    });
  });

  test('what was damaged in the queue\'s file is left out, whatever stands in its place, and a price that is none', () {
    final damaged = LocalLine.of(const {
      'unit_price': '18.5o',
      'item_id': 5,
      'entry_id': 'dinner:C5',
      'modifiers': [
        'Brown rice',
        {'label': 7, 'depth': 0},
        {'label': 'Add shrimp', 'price': 4, 'depth': 'x'},
        {'label': 'No scallions', 'price': '0.00', 'amount': '0.00', 'depth': 1},
      ],
    });
    expect((damaged.unitPrice, damaged.itemId, damaged.entryId), (null, null, 'dinner:C5'));
    expect(damaged.modifiers.map((m) => (m.label, m.price, m.depth)), [('No scallions', '0.00', 1)]);
  });

  test('a price change reads with its sign, and what a discount took off in parentheses', () {
    expect(priceChange('0.50'), '+0.50');
    expect(priceChange('-2.00'), '(2.00)');
    expect(priceChange('0.00'), '');
    expect(priceChange('0'), '');
    expect(inParens('30.00'), '(30.00)');
    expect(inParens('-30.00'), '(30.00)');
    expect(inParens(notKnown), notKnown); // (it said that nothing came off)
  });

  test('a check line reads its choices from a hub that sends labels alone or with what each adds', () {
    final line = CheckLine.fromJson({
      'line_id': 'L1',
      'name': 'x',
      'qty': 1,
      'total': '1.00',
      'modifiers': [
        'Brown rice',
        {'label': 'Add shrimp', 'price': '3.00', 'amount': '3.00'},
      ],
    });
    expect(line.modifiers.map((m) => (m.label, m.amount, m.charged)), [
      ('Brown rice', '0.00', false),
      ('Add shrimp', '3.00', true),
    ]);
    expect(Line.fromJson('L4', {'item': 'x', 'replaces': 'L3'}).replaces, 'L3');
    expect(Line.fromJson('L4', {'item': 'x'}).replaces, isNull);
  });

  test("the estimate scales a dish's choices with its quantity, on the hub's lines and this screen's own", () {
    const read = Check(
      lines: [
        CheckLine(
          lineId: 'L1',
          name: 'GTC',
          qty: 1,
          total: '28.95',
          modifiers: [
            CheckModifier('Add shrimp', price: '3.00', amount: '3.00'),
            CheckModifier('Brown rice'),
          ],
        ),
      ],
      subtotal: '28.95',
      taxLines: taxes,
      tax: '2.03',
      taxRatePct: '7.00',
      total: '30.98',
    );
    final order = Order(
      orderId: 'o1',
      status: 'open',
      fields: const {},
      lines: [
        const Line(lineId: 'L1', item: 'GTC', qty: 2, status: 'active'),
        const Line(lineId: 'L2', item: 'California Roll', qty: 2, status: 'active', pending: true),
      ],
      fired: const {},
    );
    final check = estimateCheck(read, order, {
      'L2': const LocalLine(
        unitPrice: '8.50',
        modifiers: [CheckModifier('Add avocado', price: '1.50')],
      ),
    });
    final gtc = check.line('L1')!;
    expect(gtc.total, '57.90');
    expect(gtc.modifiers.map((m) => (m.label, m.amount, m.charged)), [
      ('Add shrimp', '6.00', true),
      ('Brown rice', '0.00', false),
    ]);
    expect(check.line('L2')!.modifiers.map((m) => (m.label, m.amount)), [('Add avocado', '3.00')]);
    expect(check.line('L2')!.total, '17.00');
  });

  test('the estimate keeps a comp on the line that replaced its line', () {
    // an edit voids the dish and adds the changed one in its place; the comp goes with it
    const read = Check(
      lines: [CheckLine(lineId: 'L2', name: 'Peking Duck', qty: 1, total: '30.00', discount: '30.00')],
      subtotal: '30.00',
      discounts: [
        CheckDiscount(
          discountId: 'D1',
          reason: 'comp',
          name: 'Manager comp',
          kind: 'comp',
          value: '0',
          amount: '30.00',
          lineId: 'L2',
        ),
      ],
      discountTotal: '30.00',
      taxLines: taxes,
      tax: '0.00',
      taxRatePct: '7.00',
      total: '0.00',
    );
    final order = Order(
      orderId: 'o1',
      status: 'open',
      fields: const {},
      lines: [
        const Line(lineId: 'L2', item: 'Peking Duck', qty: 1, status: 'removed'),
        const Line(lineId: 'L3', item: 'Peking Duck', qty: 1, status: 'active', replaces: 'L2', pending: true),
      ],
      fired: const {},
    );
    final check = estimateCheck(read, order, {'L3': const LocalLine(unitPrice: '32.00')});
    expect(check.lines.map((l) => (l.lineId, l.total, l.discount)), [('L3', '32.00', '32.00')]);
    expect((check.discounts.single.lineId, check.discounts.single.amount), ('L3', '32.00'));
    expect((check.discountTotal, check.total), ('32.00', '0.00'));
    // the local replay carries what a new line replaces
    final replayed = withLocalOps(order, [
      op('void_line', {'line_id': 'L3'}),
      op('add_line', {'line_id': 'L4', 'item': 'Peking Duck', 'replaces': 'L3'}),
    ]);
    expect(replayed.lines.firstWhere((l) => l.lineId == 'L4').replaces, 'L3');
  });

  test('the estimate drops a comp whose dish came off the check; a discount on the whole check stays', () {
    const read = Check(
      lines: [
        CheckLine(lineId: 'L1', name: 'Tea', qty: 1, total: '10.00', discount: '10.00'),
        CheckLine(lineId: 'L2', name: 'Duck', qty: 1, total: '20.00'),
      ],
      subtotal: '30.00',
      discounts: [
        CheckDiscount(
          discountId: 'D1',
          reason: 'comp',
          name: 'Manager comp',
          kind: 'comp',
          value: '0',
          amount: '10.00',
          lineId: 'L1',
        ),
        CheckDiscount(
          discountId: 'D2',
          reason: 'birthday',
          name: 'Birthday',
          kind: 'percent',
          value: '10',
          amount: '2.00',
        ),
      ],
      discountTotal: '12.00',
      taxLines: taxes,
      tax: '1.26',
      taxRatePct: '7.00',
      total: '19.26',
    );
    final order = Order(
      orderId: 'o1',
      status: 'open',
      fields: const {},
      lines: [hubLine('L1'), hubLine('L2', fired: true)],
      fired: const {},
    );
    for (final gone in ['L1']) {
      final check = estimateCheck(
        read,
        withLocalOps(order, [
          op('void_line', {'line_id': gone}),
        ]),
        const {},
      );
      expect(check.line('L1'), isNull);
      expect(check.discounts.map((d) => d.discountId), ['D2']);
      // 10% of the 20.00 of duck; tax on the 18.00: 1.13 + 0.14
      expect((check.subtotal, check.discountTotal, check.total), ('20.00', '2.00', '19.27'));
    }
  });

  test('the estimate keeps the discounts and charges on the new lines, in the hub order', () {
    const read = Check(
      lines: [
        CheckLine(lineId: 'L1', name: 'Tea', qty: 1, total: '10.00', discount: '10.00'),
        CheckLine(lineId: 'L2', name: 'Duck', qty: 1, total: '20.00'),
      ],
      subtotal: '30.00',
      discounts: [
        CheckDiscount(
          discountId: 'D1',
          reason: 'comp',
          name: 'Manager comp',
          kind: 'comp',
          value: '0',
          amount: '10.00',
          lineId: 'L1',
        ),
        CheckDiscount(
          discountId: 'D2',
          reason: 'loyalty',
          name: 'Loyalty reward',
          kind: 'percent',
          value: '10',
          amount: '2.00',
        ),
      ],
      discountTotal: '12.00',
      charges: [
        CheckCharge(
          chargeId: 'auto_gratuity',
          name: 'Gratuity 18%',
          kind: 'percent',
          value: '18',
          amount: '3.24',
          gratuity: true,
          automatic: true,
        ),
      ],
      chargeTotal: '3.24',
      taxLines: taxes,
      tax: '1.26',
      taxRatePct: '7.00',
      total: '22.50',
    );
    final order = Order(
      orderId: 'o1',
      status: 'open',
      fields: const {},
      lines: [hubLine('L1'), hubLine('L2')],
      fired: const {},
    );
    final more = withLocalOps(order, [
      op('set_line', {'line_id': 'L2', 'qty': 2}),
    ]);
    final check = estimateCheck(read, more, const {});
    // The comp still takes the whole tea; 10% of the 40.00 of duck; the party's gratuity on the 36.00 left,
    // untaxed; tax on the 36.00: 2.25 + 0.27.
    expect(check.lines.map((l) => (l.lineId, l.total, l.discount)), [
      ('L1', '10.00', '10.00'),
      ('L2', '40.00', '0.00'),
    ]);
    expect(check.discounts.map((d) => d.amount), ['10.00', '4.00']);
    expect(check.charges.single.amount, '6.48');
    expect((check.discountTotal, check.chargeTotal, check.tax, check.total), ('14.00', '6.48', '2.52', '45.00'));
    // A taxed service charge goes into the tax base; a discount whose line is gone is dropped.
    const taxed = Check(
      lines: [CheckLine(lineId: 'L1', name: 'Tea', qty: 1, total: '10.00')],
      subtotal: '10.00',
      discounts: [
        CheckDiscount(
          discountId: 'D3',
          reason: 'promotion',
          name: 'Promotion',
          kind: 'amount',
          value: '50',
          amount: '10.00',
          lineId: 'L1',
        ),
      ],
      charges: [
        CheckCharge(chargeId: 'C1', name: 'Catering', kind: 'percent', value: '18', amount: '0.00', taxed: true),
      ],
      taxLines: taxes,
      tax: '0.00',
      taxRatePct: '7.00',
      total: '0.00',
    );
    final added = withLocalOps(
      Order(orderId: 'o1', status: 'open', fields: const {}, lines: [hubLine('L1')], fired: const {}),
      [
        op('void_line', {'line_id': 'L1'}),
        op('add_line', {'line_id': 'L2', 'item': 'Duck', 'qty': 1}),
      ],
    );
    final again = estimateCheck(taxed, added, {'L2': const LocalLine(unitPrice: '20.00')});
    expect(again.discounts, isEmpty);
    expect(again.charges.single.amount, '3.60');
    expect((again.tax, again.total), ('1.66', '25.26')); // 7% of 23.60: 1.475 -> 1.48, 0.177 -> 0.18
  });

  test('a hub from before the tax table: its rate is still read whole, to the third place', () {
    // No `tax_table` on the check: every rate it listed falls on everything, as before, but 6.875% of
    // 100.00 is 6.88. Read into hundredths it was 6.87%.
    const read = Check(
      lines: [],
      subtotal: '0.00',
      taxLines: [TaxLine(name: 'Sales tax', ratePct: '6.875', amount: '0.00')],
      tax: '0.00',
      taxRatePct: '6.875',
      total: '0.00',
    );
    final order = withLocalOps(
      Order(orderId: 'o1', status: 'open', fields: const {}, lines: const [], fired: const {}),
      [
        op('add_line', {'line_id': 'L1', 'item': 'Duck', 'qty': 1}),
      ],
    );
    final check = estimateCheck(read, order, {'L1': const LocalLine(unitPrice: '100.00', taxClass: 'alcohol')});
    expect((check.tax, check.total, check.taxRatePct), ('6.88', '106.88', '6.875'));
  });

  test('money in cents', () {
    expect(cents('17.95'), 1795);
    expect(cents('8.5'), 850);
    expect(cents('-1.05'), -105);
    expect(money(3686), '36.86');
    expect(money(5), '0.05');
  });

  test('accepted operations stay local until a read that began after them comes back', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = Settings(device: 't1', endpoints: ['http://hub:8000'], prefs: prefs);
    var up = false;
    final api = PosApi(
      settings,
      timeout: const Duration(milliseconds: 100),
      client: MockClient((request) async {
        if (!up) throw http.ClientException('down', request.url);
        final ops = (jsonDecode(request.body) as List).cast<Map<String, dynamic>>();
        return http.Response(jsonEncode({'accepted': ops.map((o) => o['op_id']).toList(), 'cursor': 1}), 202);
      }),
    );
    final outbox = Outbox(api, settings, store: MemoryStore());
    await outbox.add('o1', 'add_line', {'line_id': 'L1', 'item': 'x'});
    await outbox.flush();
    expect(outbox.localOps('o1').length, 1); // still queued: the hub is down
    final staleRead = outbox.readMark; // a read that began before the hub accepted it
    up = true;
    await outbox.flush();
    expect(outbox.pending, 0);
    outbox.seen('o1', staleRead);
    expect(outbox.localOps('o1').length, 1); // that read may not show it
    outbox.seen('o1', outbox.readMark);
    expect(outbox.localOps('o1'), isEmpty);
    expect(outbox.localOps('o2'), isEmpty);
    outbox.dispose();
  });

  test('what a hub has taken is laid over a read without the mark; what still waits is marked', () {
    // the hub's lines as a read that began before its answer may have them: the old count, the old place
    final read = Order(
      orderId: 'o1',
      status: 'open',
      fields: const {},
      lines: [hubLine('L1', rank: 1), hubLine('L2', rank: 2), hubLine('L3', rank: 3)],
      fired: const {},
    );
    final ops = [
      op('set_line', {'line_id': 'L1', 'qty': 11}), // one fewer of twelve: the hub has it
      op('set_line', {'line_id': 'L2', 'rank': 4.0}), // dragged to the bottom: the hub has it
      op('add_line', {'line_id': 'L4', 'item': 'Duck', 'qty': 1}), // rung in: the hub has it
      op('set_line', {'line_id': 'L3', 'qty': 3}), // one more: still on its way
    ];
    Map<String, (int, double, bool)> shown(Order order) => {
      for (final l in order.lines) l.lineId: (l.qty, l.rank, l.pending),
    };
    // all of them change the check at once, taken or not
    final laid = withLocalOps(read, ops, accepted: 3);
    expect(shown(laid), {
      'L1': (11, 1.0, false),
      'L2': (1, 4.0, false),
      'L3': (3, 3.0, true), // the only one a hub does not have
      'L4': (1, 5.0, false),
    });
    // the hub's answer to the last one: nothing is on its way, and nothing is marked
    expect(shown(withLocalOps(read, ops, accepted: 4)).values.map((line) => line.$3), everyElement(isFalse));
    // a line a hub has, changed again before that reached it, is marked again
    final again = withLocalOps(read, [
      ...ops.take(3),
      op('set_line', {'line_id': 'L1', 'qty': 10}),
    ], accepted: 3);
    expect(shown(again)['L1'], (10, 1.0, true));
    // unless told, every operation is taken to be waiting: an order no hub has heard of at all
    expect(shown(withLocalOps(read, ops)).values.map((line) => line.$3), everyElement(isTrue));
  });

  test('a payment says it is being sent only until a hub has it', () {
    final read = Order(orderId: 'o1', status: 'open', fields: const {}, lines: const [], fired: const {});
    final pay = op('pay', {'payment_id': 'P1', 'method': 'cash', 'amount': '10.00'});
    expect(withLocalOps(read, [pay]).payments.single.pending, isTrue);
    expect(withLocalOps(read, [pay], accepted: 1).payments.single.pending, isFalse);
  });

  test('the outbox says how many of what it lays over an order a hub has taken', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = Settings(device: 't1', endpoints: ['http://hub:8000'], prefs: prefs);
    var up = true;
    final api = PosApi(
      settings,
      timeout: const Duration(milliseconds: 100),
      client: MockClient((request) async {
        if (!up) throw http.ClientException('down', request.url);
        final ops = (jsonDecode(request.body) as List).cast<Map<String, dynamic>>();
        return http.Response(jsonEncode({'accepted': ops.map((o) => o['op_id']).toList(), 'cursor': 1}), 202);
      }),
    );
    final outbox = Outbox(api, settings, store: MemoryStore());
    final stale = outbox.readMark; // a read that began before anything was sent
    await outbox.add('o1', 'set_line', {'line_id': 'L1', 'qty': 11});
    await outbox.add('o2', 'set_line', {'line_id': 'L9', 'qty': 2});
    await outbox.flush();
    up = false;
    await outbox.add('o1', 'set_line', {'line_id': 'L1', 'qty': 10});
    await outbox.flush();
    // taken first, then what waits: the order the screen lays them over in
    expect([for (final op in outbox.localOps('o1')) (op['data'] as Map)['qty']], [11, 10]);
    expect((outbox.accepted('o1'), outbox.accepted('o2'), outbox.accepted('o3')), (1, 1, 0));
    outbox.seen('o1', stale);
    expect(outbox.accepted('o1'), 1, reason: 'a read that began before the answer may not show it');
    outbox.seen('o1', outbox.readMark);
    expect((outbox.accepted('o1'), outbox.localOps('o1').length), (0, 1)); // a later read shows it
    outbox.dispose();
  });
}
