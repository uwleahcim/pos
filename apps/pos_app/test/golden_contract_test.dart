import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/delivery_fee.dart';
import 'package:pos_app/local_order.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/points.dart';
import 'package:pos_app/pricing.dart';
import 'package:pos_app/print_layouts.dart';
import 'package:pos_app/split.dart';

/// The worked examples the hub's own code wrote (backend/tests/contract/golden.json, held to that code by
/// backend/tests/contract/test_golden.py). The hub owns every rule; whatever this app works out by itself
/// while no hub answers is held to the same examples here, so the two cannot drift apart unseen: a change on
/// either side that the other does not follow turns one of the two suites red.
Map<String, dynamic> golden() {
  var dir = Directory.current;
  while (true) {
    final file = File('${dir.path}/backend/tests/contract/golden.json');
    if (file.existsSync()) return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    if (dir.parent.path == dir.path) throw StateError('golden.json is not above ${Directory.current.path}');
    dir = dir.parent;
  }
}

List<Map<String, dynamic>> rows(Object? list) => [for (final row in list as List) (row as Map).cast<String, dynamic>()];

Map<String, dynamic> part(Map<String, dynamic> of, String name) => (of[name] as Map).cast<String, dynamic>();

/// A check as the hub's examples describe one: the same names, so the two are compared whole.
Map<String, dynamic> seen(Check check) => {
  'subtotal': check.subtotal,
  'discount_total': check.discountTotal,
  'charge_total': check.chargeTotal,
  'tax': check.tax,
  'total': check.total,
  'paid': check.paid,
  'due': check.due,
  'lines': [
    for (final l in check.lines) {'line_id': l.lineId, 'qty': l.qty, 'total': l.total, 'discount': l.discount},
  ],
  'discounts': [
    for (final d in check.discounts) {'discount_id': d.discountId, 'line_id': d.lineId, 'amount': d.amount},
  ],
  'charges': [
    for (final c in check.charges) {'charge_id': c.chargeId, 'amount': c.amount},
  ],
  'waiting': [for (final c in check.waiting) c.chargeId],
  'tax_lines': [
    for (final t in check.taxLines) {'component': t.component, 'rate_pct': t.ratePct, 'amount': t.amount},
  ],
  'exempt_tax': check.exempt?.tax,
};

void main() {
  final cases = golden();

  group('money as the hub reads it', () {
    final money = part(cases, 'money');

    test('an amount is its cents, a half going up, and nothing when it is no number', () {
      final wrong = [
        for (final c in rows(money['cents']))
          if (cents(c['text'] as String) != c['cents'])
            '"${c['text']}" is ${cents(c['text'] as String)} here and ${c['cents']} on the hub',
      ];
      expect(wrong, isEmpty);
    });

    test('an amount somebody typed is dollars and cents, or it is refused', () {
      final wrong = [
        for (final c in rows(money['typed']))
          if (typedCents(c['text'] as String) != c['cents'])
            '"${c['text']}" is ${typedCents(c['text'] as String)} here and ${c['cents']} on the hub',
      ];
      expect(wrong, isEmpty);
    });

    test('a percentage is of the whole rate, however many places it is written to', () {
      final wrong = [
        for (final c in rows(money['percent']))
          if (percentOf(c['cents'] as int, c['rate'] as String) != c['of'])
            '${c['rate']}% of ${c['cents']} is ${percentOf(c['cents'] as int, c['rate'] as String)} here '
                'and ${c['of']} on the hub',
      ];
      expect(wrong, isEmpty);
    });

    test('an amount between two cents goes to the cent each rule says', () {
      final seen = rows(money['rounded']);
      final wrong = [
        for (final c in seen)
          if (cents(c['text'] as String, CentRule.of(c['rule'])) != c['cents'])
            '"${c['text']}" ${c['rule']} is ${cents(c['text'] as String, CentRule.of(c['rule']))} here '
                'and ${c['cents']} on the hub',
      ];
      expect(wrong, isEmpty);
      // every rule the hub lists is one this app knows by the same name, in the same order
      expect({for (final c in seen) c['rule']}.toList(), [for (final rule in CentRule.values) rule.id]);
    });

    test('a percentage and one of so many go to the cent each rule says', () {
      final wrong = [
        for (final c in rows(money['percent_by']))
          if (percentOf(c['cents'] as int, c['rate'] as String, CentRule.of(c['rule'])) != c['of'])
            '${c['rate']}% of ${c['cents']} ${c['rule']} is '
                '${percentOf(c['cents'] as int, c['rate'] as String, CentRule.of(c['rule']))} here '
                'and ${c['of']} on the hub',
        for (final c in rows(money['shared_by']))
          if (divided(c['cents'] as int, c['over'] as int, rule: CentRule.of(c['rule'])) != c['each'])
            '${c['cents']} over ${c['over']} ${c['rule']} is '
                '${divided(c['cents'] as int, c['over'] as int, rule: CentRule.of(c['rule']))} here '
                'and ${c['each']} on the hub',
      ];
      expect(wrong, isEmpty);
    });

    test('points take off what they are worth, rounded down', () {
      final wrong = [
        for (final c in rows(money['points']))
          if (pointsCents(c['points'] as int, c['worth'] as String) != c['cents'])
            '${c['points']} points at ${c['worth']} are '
                '${pointsCents(c['points'] as int, c['worth'] as String)} here and ${c['cents']} on the hub',
      ];
      expect(wrong, isEmpty);
    });
  });

  test('a choice adds what the hub charges for it, with its word and for how many', () {
    final wrong = <String>[];
    for (final c in rows(cases['choice'])) {
      final group = GroupDetail.fromJson({
        'group_id': 'golden',
        'name': 'Golden',
        'allow_quantity': true,
        'words': c['words'],
        'options': const <Object>[],
      });
      final option = OptionDetail(
        optionId: 'golden:it',
        name: 'It',
        price: c['price'] as String,
        isDefault: false,
        status: 'available',
      );
      final got = choiceCents(group, option, c['word'] as String?, c['qty'] as int);
      if (got != c['cents']) {
        wrong.add('${c['qty']} of ${c['price']} with ${c['word']} ${c['words']}: $got here, ${c['cents']} on the hub');
      }
    }
    expect(wrong, isEmpty);
  });

  test('the picks of a group add what the hub charges for them, the first ones free where the menu says so', () {
    final wrong = <String>[];
    for (final c in rows(cases['picks'])) {
      final group = GroupDetail.fromJson({
        ...c,
        'group_id': 'golden',
        'name': 'Golden',
        'allow_quantity': true,
        'options': [
          for (final option in rows(c['options'])) {...option, 'name': option['option_id']},
        ],
      });
      final picks = rows(c['picks']);
      final choices = Choices(
        selections: {
          'golden': [for (final pick in picks) pick['option_id'] as String],
        },
        prefixes: {for (final pick in picks) pick['option_id'] as String: ?pick['word'] as String?},
        quantities: {for (final pick in picks) pick['option_id'] as String: pick['qty'] as int},
      );
      final each = picksCents(group, choices);
      final got = [for (final pick in picks) each[pick['option_id']]];
      if ('$got' != '${c['cents']}') {
        wrong.add('$picks of ${c['options']}, ${c['free_count']} free: $got here, ${c['cents']} on the hub');
      }
      final all = (c['cents'] as List).cast<int>().fold(0, (a, b) => a + b);
      expect(choicesPrice([group], choices, []), all, reason: '$picks');
      expect([
        for (final row in pickedModifiers([group], choices)) row.price,
      ], unorderedEquals([for (final cents in c['cents'] as List) money(cents as int)]));
    }
    expect(wrong, isEmpty);
  });

  group('a dish with its choices, whole', () {
    final dishes = part(cases, 'dishes');
    final dish = ItemDetail.fromJson(part(dishes, 'dish'));

    for (final c in rows(dishes['cases'])) {
      test('what a sheet says of it before the hub does: ${c['name']}', () {
        final request = LineRequest.fromJson(part(c, 'request'));
        final here = localPrice(dish.name, dish.variants, dish, request);
        // word for word and in the hub's order: the lines under the total are drawn again when it has answered
        expect((here.unitPrice, '${here.problems}'), (c['unit_price'], '${c['problems']}'));
        expect(
          '${[
            for (final row in pickedModifiers(dish.groups, request)) [row.price, row.depth],
          ]}',
          '${c['rows']}',
        );
      });
    }

    final ranOut = part(cases, 'ran_out');
    for (final c in rows(ranOut['cases'])) {
      test('and once it ran out: ${c['name']}', () {
        final read = ItemDetail.fromJson({...part(ranOut, 'dish'), 'variants': ?c['variants']});
        final request = LineRequest.fromJson(part(c, 'request'));
        final now = markedDish(read, {for (final id in c['out'] as List) id as String: false});
        final size = now.variants.singleWhere((size) => size.variantId == request.variantId);
        // as a new dish, and as the line rung in before that has the last one of what ran down to none
        for (final (rung, said) in [(false, c['problems']), (true, c['rung'])]) {
          final here = localPrice(
            '${now.name} (${size.name})',
            now.variants,
            now,
            request,
            allSold: {...?c['all_sold'] as List?},
            rung: rung,
          );
          expect((here.unitPrice, '${here.problems}'), (c['unit_price'], '$said'), reason: 'rung: $rung');
        }
      });
    }

    test('a choice still missing is asked for in the same words', () {
      for (final c in rows(cases['asked'])) {
        expect(chooseWords(c['group'] as String, on: c['on'] as String?), c['words']);
      }
    });
  });

  group('a table that pays on several checks', () {
    final split = part(cases, 'split');

    test('an amount in equal parts adds up to it, the odd cents on the first', () {
      for (final c in rows(split['parts'])) {
        expect(equalParts(c['cents'] as int, c['n'] as int), c['parts'], reason: '${c['cents']} in ${c['n']}');
      }
    });

    for (final c in rows(split['placed'])) {
      test('which check each dish is on: ${c['name']}', () {
        final order = Order(
          orderId: 'o1',
          status: 'open',
          fields: {'split': c['split']},
          fired: const {},
          lines: [
            for (final l in rows(c['lines']))
              Line(
                lineId: l['line_id'] as String,
                item: l['line_id'] as String,
                qty: 1,
                status: 'active',
                seat: l['seat'] as int?,
                checks: (l['checks'] as List?)?.cast<int>(),
              ),
          ],
        );
        final placed = placedOn(order);
        expect(placed.numbers, c['numbers']);
        expect(placed.on, c['on']);
      });
    }
  });

  group('who paid which check of a split table', () {
    for (final c in rows(part(cases, 'split')['paid'])) {
      test('what each has paid and still owes: ${c['name']}', () {
        final checks = rows(c['checks']);
        final read = paidParts(
          [for (final check in checks) CheckPart(number: check['check'] as int, total: check['total'] as String)],
          [
            for (final (i, paid) in rows(c['payments']).indexed)
              Payment(paymentId: 'p$i', method: 'cash', amount: paid['amount'] as String, check: paid['check'] as int?),
          ],
        );
        expect([
          for (final part in read) {'check': part.number, 'total': part.total, 'paid': part.paid, 'due': part.due},
        ], checks);
      });
    }
  });

  group('a number said of a dish the kitchen has', () {
    for (final c in rows(cases['more'])) {
      test('as the hub reads it: ${c['name']}', () {
        final read = Order(
          orderId: 'o1',
          status: 'open',
          fields: const {'table': '12'},
          fired: const {},
          lines: [
            for (final MapEntry(:key, :value) in part(c, 'lines').entries)
              Line.fromJson(key, (value as Map).cast<String, dynamic>()),
          ],
        );
        final says = rows(c['says']);
        List<Map<String, dynamic>> on(Order order) => [
          for (final l in order.activeLines) {'line_id': l.lineId, 'qty': l.qty, 'fired': l.fired},
        ];
        final laid = withLocalOps(read, says);
        expect(on(laid), c['after']);
        // laid over a read that shows it already, it changes nothing: the hub's answer is not counted twice
        expect(on(withLocalOps(laid, says, accepted: says.length)), c['after']);
      });
    }
  });

  group('what a discount may be', () {
    final pricing = part(cases, 'pricing');
    final rules = PricingRules.fromJson(part(pricing, 'rules'));

    test('what is typed for it is taken here exactly when the hub takes it', () {
      final wrong = <String>[];
      for (final c in rows(pricing['values'])) {
        final said = rules.discount(c['reason'] as String)!.problem(c['kind'] as String, c['value'] as String? ?? '');
        final refused = (c['problems'] as List).isNotEmpty;
        if ((said != null) != refused) {
          wrong.add(
            '${c['reason']} ${c['kind']} "${c['value']}": ${said ?? 'taken'} here, '
            '${refused ? c['problems'] : 'taken'} on the hub',
          );
        }
      }
      expect(wrong, isEmpty);
    });

    test('it goes on top of another exactly when the hub lets it', () {
      final wrong = <String>[];
      for (final c in rows(pricing['stacking'])) {
        final standing = [
          for (final (i, e) in rows(c['existing']).indexed)
            CheckDiscount(
              discountId: 'e$i',
              reason: e['reason'] as String,
              name: e['reason'] as String,
              kind: 'amount',
              value: '5',
              amount: '5.00',
              lineId: e['line_id'] as String?,
            ),
        ];
        final said = rules.stackingProblem(rules.discount(c['reason'] as String)!, c['line_id'] as String?, standing);
        if ((said != null) != c['refused']) {
          wrong.add(
            '${c['reason']} on ${c['line_id'] ?? 'the check'} over ${c['existing']}: '
            '${said ?? 'allowed'} here, ${c['refused'] == true ? 'refused' : 'allowed'} on the hub',
          );
        }
      }
      expect(wrong, isEmpty);
    });

    test("a guest's points on the check hold no discount back, as on the hub", () {
      const points = CheckDiscount(
        discountId: 'p1',
        reason: 'points',
        name: 'Points',
        kind: 'amount',
        value: '4.00',
        amount: '4.00',
      );
      expect(rules.stackingProblem(rules.discount('loyalty')!, null, const [points]), isNull);
      expect(rules.stackingProblem(rules.discount('comp')!, 'L1', const [points]), isNull);
    });
  });

  test('a cost is held against the food cost to aim for as the hub holds it', () {
    final wrong = [
      for (final c in rows(cases['aim']))
        if (foodCostTenths(c['cost'] as int, c['price'] as int) != c['tenths'] ||
            overAim(c['cost'] as int, c['price'] as int, c['aim'] as int) != c['over'] ||
            aimPrice(c['cost'] as int, c['aim'] as int) != c['meets'])
          '${c['cost']} of ${c['price']} against ${c['aim']}% is '
              '${foodCostTenths(c['cost'] as int, c['price'] as int)} tenths, '
              '${overAim(c['cost'] as int, c['price'] as int, c['aim'] as int) ? 'over' : 'not over'} and met at '
              '${aimPrice(c['cost'] as int, c['aim'] as int)} here; the hub says ${c['tenths']}, '
              '${c['over'] == true ? 'over' : 'not over'} and ${c['meets']}',
    ];
    expect(rows(cases['aim']), isNotEmpty);
    expect(wrong, isEmpty);
  });

  test('a 2D barcode holds its data here where the hub says it does', () {
    // (the paper the layout editor draws by itself leaves off a code the hub would leave off)
    final codes = rows(cases['codes']);
    final wrong = [
      for (final c in codes)
        if ((codeTooLong(c['symbology'] as String, c['data'] as String) == null) != c['fits'])
          '${c['symbology']}, ${utf8.encode(c['data'] as String).length} bytes: the hub says '
              '${c['fits'] == true ? 'it fits' : 'it does not fit'}',
    ];
    expect(codes.length, greaterThan(90));
    expect(codes.where((c) => c['fits'] == true), isNotEmpty);
    expect(codes.where((c) => c['fits'] == false), isNotEmpty);
    expect(wrong, isEmpty);
    // and what the editor says under typed words that are too long before any placeholder is filled in
    LayoutElement code(String symbology, String data) =>
        LayoutElement(id: 'b', kind: 'barcode_2d', symbology: symbology, data: data);
    expect(code('qr', '${'a' * 270}{order_no}{maps_url}').dataTooLong, isNull);
    expect(
      code('qr', '{order_no}${'a' * 271}').dataTooLong,
      'Too long before any placeholder is filled in: 271 bytes, and a QR code holds 270.',
    );
    expect(
      code('datamatrix', 'https://example.com/${'左' * 21}').dataTooLong,
      'Too long before any placeholder is filled in: 83 bytes that take 146 of its codewords, '
      'and a Data Matrix holds 144.',
    );
  });

  group('what a delivery costs, by the price somebody picked, before the hub has written it', () {
    for (final c in rows(cases['delivery_fee'])) {
      test(c['name'] as String, () {
        final fees = DeliveryFees.fromJson(part(c, 'setting'));
        for (final pick in rows(c['picks'])) {
          final kept = pick['kept'] as Map?;
          final said = OrderFee.of(fees.priced(pick['picked']));
          expect(said, OrderFee.of(kept), reason: '${pick['picked']}');
          expect(said == null, kept == null, reason: '${pick['picked']}');
        }
      });
    }
  });

  test('a dish of an order says itself what its check says of it: its price, its class and its choices', () {
    // (an order that was read while its check was not, docs/through-an-outage.md)
    final wrong = <String>[];
    for (final c in [...rows(part(cases, 'dishes')['cases']), ...rows(cases['listed'])]) {
      final said = part(c, 'on_the_check');
      final line = Line.fromJson('L1', {'item': 'A dish', 'qty': said['qty'], 'priced': c['sold']});
      final order = Order(orderId: 'o1', status: 'open', fields: const {}, lines: [line], fired: const {});
      final here = estimateCheck(null, order, const {}).line('L1');
      final shown = {
        'qty': here?.qty,
        'unit_price': here?.unitPrice,
        'total': here?.total,
        'tax_class': here?.taxClass,
        'modifiers': [
          for (final m in here?.modifiers ?? const <CheckModifier>[])
            {'label': m.label, 'price': m.price, 'amount': m.amount, 'depth': m.depth},
        ],
      };
      if (jsonEncode(shown) != jsonEncode(said)) {
        wrong.add('${c['name']}: ${jsonEncode(shown)} here and ${jsonEncode(said)} on the hub');
      }
    }
    expect(wrong, isEmpty);
  });

  group('what a check comes to while no hub answers', () {
    for (final c in rows(cases['estimate'])) {
      test(c['name'] as String, () {
        final held = part(c, 'order');
        final order = Order(
          orderId: 'o1',
          status: 'open',
          fields: part(held, 'fields'),
          fired: const {},
          lines: [for (final l in rows(held['lines'])) Line.fromJson(l['line_id'] as String, l)],
          payments: [
            for (final p in rows(held['payments']))
              Payment(paymentId: p['payment_id'] as String, method: p['method'] as String, amount: '${p['amount']}'),
          ],
        );
        final local = {
          for (final MapEntry(:key, :value) in part(c, 'local').entries)
            key: LocalLine(unitPrice: (value as Map)['unit_price'] as String, taxClass: value['tax_class'] as String?),
        };
        final got = estimateCheck(Check.fromJson(part(c, 'check')), order, local);
        expect(got.estimated, isTrue);
        expect(got.centRule.id, part(c, 'check')['cent_rule'], reason: 'the estimate is of the same check');
        expect(seen(got), c['expected']);
      });
    }
  });
}
