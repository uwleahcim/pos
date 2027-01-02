import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/photos.dart';
import 'package:pos_app/pricing.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart' show answeredOrder;
import 'operations.dart';

/// Discounts, comps and service charges (architecture section 9): the sheet offers the hub's reasons, a
/// manager's PIN buys the approval a comp carries, and every discount or charge is a row a tap takes off.

Map<String, dynamic> fixture(String name) =>
    jsonDecode(File('test/fixtures/$name.json').readAsStringSync()) as Map<String, dynamic>;

http.Response json(Object body, [int status = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), status);

const rules = {
  'discounts': [
    {
      'code': 'comp',
      'name': 'Manager comp',
      'kinds': ['comp'],
      'approval': 'manager',
    },
    {
      'code': 'staff_meal',
      'name': 'Staff meal',
      'kinds': ['percent'],
      'fixed_percent': '50',
      'approval': 'manager',
    },
    {
      'code': 'loyalty',
      'name': 'Loyalty reward',
      'kinds': ['percent', 'amount'],
      'max_percent': '20',
      'max_amount': '20',
      'approval': 'none',
    },
  ],
  'charges': [
    {
      'code': 'auto_gratuity',
      'name': 'Gratuity 18%',
      'kind': 'percent',
      'value': '18',
      'gratuity': true,
      'automatic': true,
      'removal': 'manager',
    },
    {'code': 'catering', 'name': 'Catering service', 'kind': 'percent', 'value': '18', 'automatic': false},
  ],
};

Map<String, dynamic> line(String item, {bool fired = false}) => {
  'item': item,
  'qty': 1,
  'seat': 1,
  'course': '2',
  'status': 'active',
  'fired': fired,
};

final check = {
  'lines': [
    {'line_id': 'L1', 'name': 'Egg roll', 'qty': 1, 'total': '2.50'},
    {'line_id': 'L2', 'name': 'Peking Duck', 'qty': 1, 'total': '30.00', 'discount': '30.00'},
  ],
  'subtotal': '32.50',
  'discounts': [
    {
      'discount_id': 'D1',
      'reason': 'comp',
      'name': 'Manager comp',
      'kind': 'comp',
      'value': '0',
      'line_id': 'L2',
      'amount': '30.00',
      'applied_by': 'Amy',
      'approved_by': {'staff_id': 's3', 'name': 'Mike'},
    },
  ],
  'discount_total': '30.00',
  'charges': [
    {
      'charge_id': 'auto_gratuity',
      'name': 'Gratuity 18%',
      'kind': 'percent',
      'value': '18',
      'amount': '0.45',
      'gratuity': true,
      'automatic': true,
      'taxed': false,
    },
  ],
  'charge_total': '0.45',
  'tax_rate_pct': '7.00',
  'tax': '0.18',
  'total': '3.13',
};

/// The order screen on a pretend hub that records what it is sent and approves PIN 9999. It serves [serves]
/// for the check ([check] by default) of a table for [fields], and with [slow] it holds its answer to what it
/// is sent until that is done: the screen has changed the order, and the hub's check is still the one from
/// before.
Future<(List<Map<String, dynamic>>, List<String>)> pump(
  WidgetTester tester, {
  Map<String, dynamic>? serves,
  Map<String, dynamic> fields = const {'table': 'A1', 'guests': 6},
  Completer<void>? slow,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final settings = Settings(device: 't1', endpoints: ['http://hub:8000'], prefs: prefs);
  final sent = <Map<String, dynamic>>[];
  final pins = <String>[];
  final api = PosApi(
    settings,
    client: MockClient((request) async {
      switch (request.url.path) {
        case '/orders/o1':
          return json(
            answeredOrder({
              'order_id': 'o1',
              'fields': fields,
              'lines': {'L1': line('Egg roll'), 'L2': line('Peking Duck', fired: true)},
            }),
          );
        case '/orders/o1/check':
          return json(serves ?? check);
        case '/pricing/rules':
          return json(rules);
        case '/approvals':
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          pins.add(body['pin'] as String);
          // (said as an answer, not with `expect`: the PIN's last digit sends this while the test is typing)
          if (body['order_id'] != 'o1') return json({'detail': 'an approval for another order'}, 400);
          if (body['pin'] != '9999') {
            return json({
              'detail': {'error': 'not_allowed', 'role': 'server'},
            }, 403);
          }
          return json({'approval': 'tok-o1', 'staff_id': 's3', 'name': 'Mike', 'role': 'manager', 'expires': 1});
        case '/orders/o1/ops':
          final ops = (jsonDecode(request.body) as List).cast<Map<String, dynamic>>();
          readOperations(ops); // each against what its kind declares (test/operations.dart)
          sent.addAll(ops);
          await slow?.future;
          return json({'accepted': ops.map((o) => o['op_id']).toList(), 'cursor': 1}, 202);
        case '/menu':
          return json(fixture('menu'));
      }
      return json({'detail': 'Not Found'}, 404);
    }),
  );
  final outbox = Outbox(api, settings, store: MemoryStore());
  final photos = PhotoQueue(api, settings, NoCamera(), Session(api), store: MemoryStore());
  tester.view
    ..physicalSize = const Size(1100, 800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: OrderScreen(api: api, outbox: outbox, photos: photos, orderId: 'o1', staffName: 'Amy'),
    ),
  );
  await tester.pumpAndSettle();
  return (sent, pins);
}

Future<void> openSheet(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(TextButton, 'Discount'));
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('reason:loyalty')), findsOneWidget);
}

/// Picks what the discount is on in the sheet: a dish as its row reads, or "The whole check".
Future<void> on(WidgetTester tester, String what) async {
  await tester.ensureVisible(find.byKey(const ValueKey('discount-scope')));
  await tester.tap(find.byKey(const ValueKey('discount-scope')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(what).last);
  await tester.pumpAndSettle();
}

/// The sheet's Apply button.
FilledButton apply(WidgetTester tester) => tester.widget<FilledButton>(find.byKey(const ValueKey('discount-apply')));

Future<void> enterPin(WidgetTester tester, String pin) async {
  await tester.enterText(find.byKey(const ValueKey('approval-pin')), pin);
  await tester.pumpAndSettle();
}

void main() {
  test('a check carries its discounts and charges; the rules say what each reason allows', () {
    final parsed = Check.fromJson(check);
    expect(parsed.line('L2')!.isDiscounted, isTrue);
    expect(parsed.discounts.single.approvedBy, 'Mike');
    expect((parsed.discountTotal, parsed.charges.single.automatic, parsed.chargeTotal), ('30.00', true, '0.45'));

    final parsedRules = PricingRules.fromJson(rules);
    final loyalty = parsedRules.discounts[2];
    expect(loyalty.needsManager, isFalse);
    expect(loyalty.problem('percent', '25'), 'At most 20%');
    expect(loyalty.problem('amount', ''), 'Enter an amount');
    expect(loyalty.problem('percent', '10'), isNull);
    expect(parsedRules.discounts[1].problem('percent', '40'), 'Staff meal is always 50%');
    expect(parsedRules.discounts[0].problem('comp', ''), isNull);
    expect(parsedRules.manualCharges.map((c) => c.code), ['catering']);
    expect(parsedRules.charge('auto_gratuity')!.needsManagerToRemove, isTrue);
  });

  testWidgets('a loyalty reward goes on from the sheet with no PIN, named after who gave it', (tester) async {
    final (sent, pins) = await pump(tester);
    await openSheet(tester);
    expect(find.byKey(const ValueKey('discount-apply')), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('discount-apply'))).onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('reason:loyalty')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('preset:50')), findsNothing); // over the 20% cap
    await tester.tap(find.byKey(const ValueKey('preset:10')));
    await tester.pumpAndSettle();
    await on(tester, '1× Egg roll'); // the duck is comped: the hub takes this on the egg roll, not on the check
    await tester.ensureVisible(find.byKey(const ValueKey('discount-apply'))); // the sheet scrolls on a short screen
    await tester.tap(find.byKey(const ValueKey('discount-apply')));
    await tester.pumpAndSettle();

    expect(pins, isEmpty);
    final op = sent.single;
    expect(op['kind'], 'discount');
    final data = op['data'] as Map<String, dynamic>;
    expect(data['discount_id'], isNotEmpty);
    expect((data['reason'], data['kind'], data['value'], data['applied_by']), ('loyalty', 'percent', '10', 'Amy'));
    expect(data.containsKey('approval'), isFalse);
    expect(data['line_id'], 'L1');
  });

  testWidgets('a discount the hub would refuse on top of another cannot be applied, and the sheet says why', (
    tester,
  ) async {
    final (sent, _) = await pump(tester);
    await openSheet(tester);
    await tester.tap(find.byKey(const ValueKey('reason:loyalty')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('preset:10')));
    await tester.pumpAndSettle();
    // on the whole check it would take from the duck, which is comped: nothing goes on top of a comp
    expect(find.text('Loyalty reward cannot go on top of Manager comp'), findsOneWidget);
    expect(apply(tester).onPressed, isNull);
    // on the egg roll it takes from another dish: the hub lets it, and so does the sheet
    await on(tester, '1× Egg roll');
    expect(find.byKey(const ValueKey('discount-stacking')), findsNothing);
    expect(apply(tester).onPressed, isNotNull);
    // on the duck itself it meets the comp
    await on(tester, '1× Peking Duck');
    expect(find.text('Loyalty reward cannot go on top of Manager comp'), findsOneWidget);
    expect(apply(tester).onPressed, isNull);
    expect(sent, isEmpty);
  });

  testWidgets('the sheet is of the check as the screen shows it: a dish just taken off is not offered, and a '
      'comp that was on it holds nothing back', (tester) async {
    // the egg roll is comped; this screen takes it off, and the hub is slow to answer: its check still
    // lists the egg roll and the comp on it
    final slow = Completer<void>();
    final (sent, _) = await pump(
      tester,
      slow: slow,
      serves: {
        ...check,
        'lines': [
          {'line_id': 'L1', 'name': 'Egg roll', 'qty': 1, 'total': '2.50', 'discount': '2.50'},
          {'line_id': 'L2', 'name': 'Peking Duck', 'qty': 1, 'total': '30.00'},
        ],
        'discounts': [
          {...(check['discounts'] as List).single as Map<String, dynamic>, 'line_id': 'L1', 'amount': '2.50'},
        ],
        'discount_total': '2.50',
      },
    );
    await tester.longPress(find.byKey(const ValueKey('bin-L1')));
    await tester.pumpAndSettle();
    expect(sent.single['kind'], 'void_line');

    await openSheet(tester);
    await tester.tap(find.byKey(const ValueKey('reason:loyalty')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('preset:10')));
    await tester.pumpAndSettle();
    // on the whole check, which is the duck alone now: nothing on it to go on top of
    expect(find.byKey(const ValueKey('discount-stacking')), findsNothing);
    expect(apply(tester).onPressed, isNotNull);
    // and the dishes to pick from are the ones still on the check
    await tester.ensureVisible(find.byKey(const ValueKey('discount-scope')));
    await tester.tap(find.byKey(const ValueKey('discount-scope')));
    await tester.pumpAndSettle();
    expect(find.text('1× Peking Duck'), findsWidgets);
    expect(find.text('1× Egg roll'), findsNothing);
    await tester.tap(find.text('1× Peking Duck').last);
    await tester.pumpAndSettle();
    expect(apply(tester).onPressed, isNotNull);

    // the hub answers at last: what waited is asked again (the outbox asks every few seconds) and goes
    slow.complete();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(sent.map((op) => op['kind']).toSet(), {'void_line'});
  });

  testWidgets('what is typed for a discount is read exactly: no third decimal, and words are no number', (
    tester,
  ) async {
    await pump(tester);
    await openSheet(tester);
    await tester.tap(find.byKey(const ValueKey('reason:loyalty')));
    await tester.pumpAndSettle();
    await on(tester, '1× Egg roll');
    Future<bool> taken(String typed) async {
      await tester.enterText(find.byKey(const ValueKey('discount-value')), typed);
      await tester.pumpAndSettle();
      return apply(tester).onPressed != null;
    }

    expect(await taken('12.5'), isTrue);
    expect(await taken('12.555'), isFalse); // the hub takes a percentage to two places
    expect(await taken('NaN'), isFalse); // a `double` reads this as a number that is neither over nor under any cap
    expect(await taken('Infinity'), isFalse);
    expect(await taken('20.00'), isTrue); // the cap itself
    expect(await taken('20.01'), isFalse);
    expect(find.text('At most 20%'), findsOneWidget);
  });

  test('a limit of a rule that cannot be read breaks nothing: it limits nothing here, the hub still does', () {
    const rule = DiscountRule(code: 'odd', name: 'Odd', maxPercent: 'a lot', maxAmount: '', fixedPercent: null);
    expect(rule.problem('percent', '35'), isNull);
    expect(rule.problem('amount', '35'), isNull);
    expect(rule.problem('percent', '101'), 'At most 100%');
    const fixed = DiscountRule(code: 'half', name: 'Half', kinds: ['percent'], fixedPercent: '50.0');
    expect((fixed.problem('percent', '50'), fixed.problem('percent', '50.00')), (null, null)); // one number
    expect(fixed.problem('percent', '49.99'), 'Half is always 50.0%');
  });

  testWidgets('a comp asks for the manager PIN on the spot and carries the approval', (tester) async {
    final (sent, pins) = await pump(tester);
    await openSheet(tester);
    await tester.tap(find.byKey(const ValueKey('reason:comp')));
    await tester.pumpAndSettle();
    expect(find.text('A manager puts in their PIN next.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('discount-scope')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1× Egg roll').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Manager PIN'));
    await tester.tap(find.widgetWithText(FilledButton, 'Manager PIN'));
    await tester.pumpAndSettle();

    expect(find.text('Manager comp needs a manager.'), findsOneWidget);
    await enterPin(tester, '1111');
    expect(find.text('Only a manager can approve this'), findsOneWidget);
    expect(sent, isEmpty);
    await enterPin(tester, '9999');

    expect(pins, ['1111', '9999']);
    final data = sent.single['data'] as Map<String, dynamic>;
    expect((data['reason'], data['kind'], data['line_id'], data['approval']), ('comp', 'comp', 'L1', 'tok-o1'));
    expect(data.containsKey('value'), isFalse);
  });

  testWidgets('each discount and charge is a row; a tap takes it off, the gratuity with a manager', (tester) async {
    final (sent, pins) = await pump(tester);
    // (who approved it has no room in a test's letters, twice as wide as a device's: `check_foot_test.dart`)
    expect(find.text('Manager comp · on Peking Duck'), findsOneWidget);
    expect(find.text('(30.00)'), findsWidgets); // what came off, the accounting way (the line says it too)
    expect(find.text('−30.00'), findsNothing);
    expect(find.text('Gratuity 18%'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('discount-D1')));
    await tester.pumpAndSettle();
    expect(sent.single['kind'], 'remove_discount');
    expect((sent.single['data'] as Map)['discount_id'], 'D1');

    await tester.tap(find.byKey(const ValueKey('charge-auto_gratuity')));
    await tester.pumpAndSettle();
    expect(find.text('Taking off Gratuity 18% needs a manager.'), findsOneWidget);
    await enterPin(tester, '9999');
    expect(pins, ['9999']);
    expect(sent.last['kind'], 'remove_charge');
    expect(sent.last['data'], {'charge_id': 'auto_gratuity', 'approval': 'tok-o1'});
  });

  testWidgets('a charge staff may put on goes straight from the sheet', (tester) async {
    final (sent, _) = await pump(tester);
    await openSheet(tester);
    await tester.tap(find.byKey(const ValueKey('charge:catering')));
    await tester.pumpAndSettle();
    expect(sent.single['kind'], 'charge');
    final data = sent.single['data'] as Map<String, dynamic>;
    expect((data['code'], data['applied_by']), ('catering', 'Amy'));
    expect(data['charge_id'], isNotEmpty);
  });
}
