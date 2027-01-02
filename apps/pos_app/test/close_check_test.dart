import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/money.dart';
import 'package:pos_app/order_ops.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/pay_dialog.dart';
import 'package:pos_app/screens/second_touch.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/voids.dart';

import 'hub.dart';

/// Closing a check with money owed (docs/voids.md, "Closing a check with money owed"). Close was one tap for
/// anybody, whatever was owed, and a table had no way to say it had paid. Now the tap asks how: cash or paid
/// elsewhere closes it, and a check nobody paid takes a reason and a manager's PIN, which the hub holds it
/// to. A check that owes nothing closes at the tap, as it always did.

const rules = {
  'approval': 'manager',
  'reasons': [
    {'id': 'rung-in-wrong', 'name': 'Rung in wrong'},
  ],
  'unpaid_reasons': [
    {'id': 'left', 'name': 'Left without paying'},
    {'id': 'pays-later', 'name': 'Pays later'},
    {'id': 'other', 'name': 'Other'},
  ],
};

/// A roll and a tea at 7%: 45.01, with [paid] of it taken.
Map<String, dynamic> check({String paid = '0.00'}) => {
  'lines': [
    {'line_id': 'L1', 'name': 'Egg roll', 'qty': 1, 'total': '42.07'},
  ],
  'subtotal': '42.07',
  'tax_rate_pct': '7.00',
  'tax': '2.94',
  'total': '45.01',
  'payments': [
    if (cents(paid) > 0) {'payment_id': 'P1', 'method': 'cash', 'amount': paid, 'by': 'Amy'},
  ],
  'paid': paid,
  'due': money(4501 - cents(paid)),
};

/// Amy at a check that owes 45.01 less [paid], on a hub with these [voids].
Future<Terminal> pumpCheck(
  WidgetTester tester, {
  Map<String, dynamic>? voids = rules,
  String paid = '0.00',
  Map<String, dynamic>? fields,
  Size size = const Size(1100, 800),
  NewBoxes? opened,
}) async {
  final t = await terminal(tester);
  t.session.staff = const Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');
  t.hub.voids = voids;
  t.hub.check = check(paid: paid);
  t.hub.orders.add({
    ...table('o1', {'L1': line('Egg roll', fired: true)}),
    'fields': ?fields,
    if (cents(paid) > 0)
      'payments': {
        'P1': {'method': 'cash', 'amount': paid, 'by': 'Amy'},
      },
  });
  tester.view.physicalSize = size;
  final app = MaterialApp(
    theme: PosTheme.light(),
    navigatorObservers: [?opened],
    home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
  );
  await tester.pumpWidget(opened == null ? app : SecondTouch(opened: opened, child: app));
  await tester.pumpAndSettle();
  return t;
}

List<String> kinds(Terminal t) => [for (final op in t.hub.opsFor('o1')) op['kind'] as String];
Map<String, dynamic> dataOf(Terminal t, String kind) =>
    (t.hub.opsFor('o1').singleWhere((op) => op['kind'] == kind)['data'] as Map).cast<String, dynamic>();

Finder key(String key) => find.byKey(ValueKey(key));

Future<void> tap(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what);
  await tester.pumpAndSettle();
  await tester.tap(what);
  await tester.pumpAndSettle();
}

/// Close in the bar: a word where there is room, the tick alone on a phone.
Finder closeButton() => find.text('Close').evaluate().isEmpty ? find.byTooltip('Close') : find.text('Close');
Future<void> tapClose(WidgetTester tester) => tap(tester, closeButton());

bool enabled(WidgetTester tester, String name) => tester.widget<ButtonStyleButton>(key(name)).onPressed != null;

void main() {
  test('the close of a check with money owed says why, who and whose approval, and any other says nothing', () {
    expect(closeOp().$1, 'close');
    expect(closeOp().$2, isEmpty);
    expect(closeOp(nothingDue: true).$2, {'nothing_due': true});
    expect(closeOp(reason: 'left', by: 'Amy', byId: 's1', approval: 'tok').$2, {
      'reason': 'left',
      'by': 'Amy',
      'by_id': 's1',
      'approval': 'tok',
    });
  });

  test('the reasons a check nobody paid closes with are read, sent back, and missing on an older hub', () {
    final read = VoidRules.fromJson(rules);
    expect([for (final reason in read.unpaidReasons!) reason.id], ['left', 'pays-later', 'other']);
    expect(read.toJson(), rules);
    final older = VoidRules.fromJson({...rules}..remove('unpaid_reasons'));
    expect(older.unpaidReasons, isNull);
    expect(older.toJson().containsKey('unpaid_reasons'), isFalse);
  });

  testWidgets('a check that owes nothing closes at the tap, and nothing is asked', (tester) async {
    final t = await pumpCheck(tester, paid: '45.01');
    await tapClose(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(kinds(t), ['close']);
    expect(dataOf(t, 'close'), {'nothing_due': true}); // what the screen showed: the hub holds it to that
    expect(t.hub.requests.where((r) => r.contains('/settings/voids')), isEmpty);
    await stop(tester);
  });

  testWidgets('the box guesses nothing: whoever closes says how it was paid', (tester) async {
    // (a table mostly pays at the card machine: a box that started at Cash would write cash into the day's
    // money at a tap on Pay, and the drawer would be short of it at night)
    final t = await pumpCheck(tester);
    await tapClose(tester);
    expect(find.text('How was it paid?'), findsOneWidget);
    final ways = find.descendant(of: find.byType(PayDialog), matching: find.byType(ChoiceChip));
    final chips = tester.widgetList<ChoiceChip>(ways);
    expect([for (final chip in chips) chip.selected], [false, false, false]);
    expect(key('pay-amount'), findsNothing);
    expect(enabled(tester, 'pay-send'), isFalse);
    await tap(tester, key('pay:cash'));
    expect(key('pay-amount'), findsOneWidget);
    expect(enabled(tester, 'pay-send'), isTrue);
    await tap(tester, key('pay:elsewhere'));
    expect(find.text('e.g. card machine'), findsOneWidget);
    expect(kinds(t), isEmpty);
    await stop(tester);
  });

  testWidgets('a table that pays in cash: the payment and the close go together, and the change is said', (
    tester,
  ) async {
    final t = await pumpCheck(tester);
    await tapClose(tester);
    expect(find.text('Due \$45.01'), findsOneWidget);
    for (final way in ['pay:cash', 'pay:elsewhere', 'pay:unpaid']) {
      expect(key(way), findsOneWidget);
    }
    expect(kinds(t), isEmpty); // nothing before it was said how
    await tap(tester, key('pay:cash'));
    await tap(tester, key('tender:50.00'));
    await tap(tester, key('pay-send'));
    expect(kinds(t), ['pay', 'close']);
    final paid = dataOf(t, 'pay');
    expect((paid['method'], paid['amount'], paid['tendered'], paid['by']), ('cash', '45.01', '50.00', 'Amy'));
    expect(dataOf(t, 'close'), {'nothing_due': true}); // paid in full: nobody's word is needed
    expect(t.hub.purposes, isEmpty);
    expect(key('change-due'), findsOneWidget);
    expect(find.text('Change \$4.99'), findsWidgets);
    await stop(tester);
  });

  testWidgets('one that was paid at another machine says so and closes', (tester) async {
    final t = await pumpCheck(tester);
    await tapClose(tester);
    await tap(tester, key('pay:elsewhere'));
    await tester.enterText(key('pay-note'), 'card machine');
    await tap(tester, key('pay-send'));
    expect(kinds(t), ['pay', 'close']);
    expect((dataOf(t, 'pay')['method'], dataOf(t, 'pay')['note']), ('elsewhere', 'card machine'));
    expect(find.byType(AlertDialog), findsNothing);
    await stop(tester);
  });

  testWidgets('a part of it is taken and the check stays open for the rest', (tester) async {
    final t = await pumpCheck(tester);
    await tapClose(tester);
    await tap(tester, key('pay:cash'));
    expect(find.text('Paid in full: the check closes'), findsOneWidget);
    final box = tester.getRect(key('tendered'));
    await tester.enterText(key('pay-amount'), '20');
    await tester.pumpAndSettle();
    expect(find.text('\$25.01 due: the check stays open'), findsOneWidget);
    expect(tester.getRect(key('tendered')), box); // nothing moved as it was typed
    await tap(tester, key('pay-send'));
    expect(kinds(t), ['pay']);
    expect(dataOf(t, 'pay')['amount'], '20.00');
    await stop(tester);
  });

  testWidgets('one nobody paid takes a reason and a manager\'s PIN, and the close says who, why and who approved', (
    tester,
  ) async {
    final t = await pumpCheck(tester);
    await tapClose(tester);
    await tap(tester, key('pay:unpaid'));
    expect(key('pay-amount'), findsNothing);
    expect(key('unpaid-reason:left'), findsOneWidget);
    expect(key('unpaid-reason:other'), findsOneWidget);
    expect(find.descendant(of: key('pay-send'), matching: find.text('Ask a manager')), findsOneWidget);
    expect(enabled(tester, 'pay-send'), isFalse); // a reason first
    await tap(tester, key('unpaid-reason:left'));
    expect(enabled(tester, 'pay-send'), isTrue);
    await tap(tester, key('pay-send'));
    expect(find.textContaining('\$45.01 owed (Left without paying)'), findsOneWidget);
    expect(kinds(t), isEmpty); // nothing is sent before the PIN
    await tester.enterText(key('approval-pin'), '9999');
    await tester.pumpAndSettle();
    expect(kinds(t), ['close']);
    expect(dataOf(t, 'close'), {'reason': 'left', 'by': 'Amy', 'by_id': 's1', 'approval': 'tok-o1'});
    expect(t.hub.purposes, ['void']);
    await stop(tester);
  });

  testWidgets('it asks for the manager where servers may void on their own too', (tester) async {
    final t = await pumpCheck(tester, voids: {...rules, 'approval': 'none'});
    await tapClose(tester);
    await tap(tester, key('pay:unpaid'));
    await tap(tester, key('unpaid-reason:pays-later'));
    await tap(tester, key('pay-send'));
    expect(key('approval-pin'), findsOneWidget);
    expect(kinds(t), isEmpty);
    await stop(tester);
  });

  testWidgets('walking away from the question, or from the PIN, leaves the check open', (tester) async {
    final t = await pumpCheck(tester);
    await tapClose(tester);
    await tap(tester, find.text('Cancel'));
    expect(find.byType(AlertDialog), findsNothing);
    await tapClose(tester);
    await tap(tester, key('pay:unpaid'));
    await tap(tester, key('unpaid-reason:left'));
    await tap(tester, key('pay-send'));
    await tap(tester, find.text('Cancel'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(kinds(t), isEmpty);
    await stop(tester);
  });

  testWidgets('two taps on Close ask once', (tester) async {
    await pumpCheck(tester);
    await tester.tap(closeButton());
    await tester.tap(closeButton(), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(PayDialog), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(find.byType(PayDialog), findsNothing);
    await stop(tester);
  });

  // (what the double tap brings is not to be touched by it: docs/a-second-tap.md)
  for (final (where, size) in const [('a tablet', Size(1100, 800)), ('a phone', Size(390, 844))]) {
    for (final (what, fields) in const <(String, Map<String, dynamic>?)>[
      ('a table', null),
      ('a to-go order', {'order_type': 'takeout', 'channel': 'phone', 'customer_name': 'Lee', 'stage': 'picked_up'}),
    ]) {
      testWidgets('Close tapped twice in a row closes $what on $where, and opens nothing after it', (tester) async {
        final t = await pumpCheck(tester, paid: '45.01', fields: fields, size: size, opened: NewBoxes());
        final at = tester.getCenter(closeButton());
        for (var taps = 0; taps < 2; taps++) {
          await tester.tapAt(at);
          for (var gone = 0; gone < 120; gone += 10) {
            await tester.pump(const Duration(milliseconds: 10));
          }
        }
        await tester.pumpAndSettle();
        expect(kinds(t), ['close']);
        expect(tester.state<NavigatorState>(find.byType(Navigator)).canPop(), isFalse, reason: 'something came up');
        await stop(tester);
      });
    }

    testWidgets('and one with money owed asks how it was paid, once, on $where', (tester) async {
      final t = await pumpCheck(tester, size: size, opened: NewBoxes());
      final at = tester.getCenter(closeButton());
      for (var taps = 0; taps < 2; taps++) {
        await tester.tapAt(at);
        for (var gone = 0; gone < 120; gone += 10) {
          await tester.pump(const Duration(milliseconds: 10));
        }
      }
      await tester.pumpAndSettle();
      expect(find.byType(PayDialog), findsOneWidget);
      expect(t.hub.opsFor('o1'), isEmpty);
      await stop(tester);
    });
  }

  testWidgets('on a hub from before this, Close is one tap as it was', (tester) async {
    for (final voids in <Map<String, dynamic>?>[
      {...rules}..remove('unpaid_reasons'),
      null,
    ]) {
      final t = await pumpCheck(tester, voids: voids);
      await tapClose(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(kinds(t), ['close']);
      await stop(tester);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('with no hub answering a paid check still closes here, and one nobody paid has to wait', (tester) async {
    final t = await pumpCheck(tester);
    t.hub.down = true;
    await tester.tap(closeButton());
    for (var i = 0; i < 20 && find.byType(PayDialog).evaluate().isEmpty; i += 1) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(key('pay:unpaid'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('no hub or cloud answers to check it'), findsOneWidget);
    expect(key('unpaid-reason:left'), findsNothing);
    expect(enabled(tester, 'pay-send'), isFalse);
    await tester.tap(key('pay:cash'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(key('pay-send'));
    await tester.pump(const Duration(seconds: 1));
    expect([for (final op in t.outbox.pendingOps) op['kind']], ['pay', 'close']);
    // and both are there once a hub answers again
    t.hub.down = false;
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(kinds(t), ['pay', 'close']);
    await stop(tester);
  });

  testWidgets('a to-go order that was handed over closes at the tap: its money was asked about then', (tester) async {
    final t = await pumpCheck(
      tester,
      fields: {'order_type': 'takeout', 'channel': 'phone', 'customer_name': 'Lee', 'stage': 'picked_up'},
    );
    await tapClose(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(kinds(t), ['close']);
    expect(dataOf(t, 'close'), isEmpty); // it may be paid later: nothing is said of the money
    await stop(tester);
  });

  testWidgets('one still on the shelf is asked about like a table', (tester) async {
    final t = await pumpCheck(
      tester,
      fields: {'order_type': 'takeout', 'channel': 'phone', 'customer_name': 'Lee', 'stage': 'ready'},
    );
    await tapClose(tester);
    expect(find.byType(PayDialog), findsOneWidget);
    await tap(tester, key('pay:cash'));
    await tap(tester, key('pay-send'));
    expect(kinds(t), ['pay', 'close']);
    await stop(tester);
  });

  testWidgets('on a phone the three ways and the reasons fit, also in large letters', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final t = await pumpCheck(tester, size: const Size(360, 640));
    await tapClose(tester);
    await tap(tester, key('pay:unpaid'));
    final first = tester.getRect(key('unpaid-reason:left')), second = tester.getRect(key('unpaid-reason:pays-later'));
    expect(second.top, first.top); // buttons, two across
    await tap(tester, key('unpaid-reason:other'));
    await tap(tester, key('pay-send'));
    await tester.enterText(key('approval-pin'), '9999');
    await tester.pumpAndSettle();
    expect(dataOf(t, 'close')['reason'], 'other');
    await stop(tester);
  });

  testWidgets('a manager sets the reasons beside those of a void, and a hub from before this shows none', (
    tester,
  ) async {
    Future<Terminal> open(Map<String, dynamic> voids) async {
      final t = await terminal(tester);
      t.hub.voids = voids;
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: LocationSettingsScreen(api: t.api, token: 'tok-admin', device: 't1'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(key('voids'), 200, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tap(tester, key('voids'));
      return t;
    }

    final t = await open(rules);
    expect(find.text('Closing a check nobody paid'), findsOneWidget);
    await tap(tester, key('unpaid-reason-remove:1'));
    await tester.enterText(key('unpaid-reason-name:0'), 'Walked out');
    await tap(tester, key('unpaid-reason-add'));
    await tap(tester, key('voids-save'));
    expect(find.text('Every reason needs a name'), findsOneWidget);
    await tester.enterText(key('unpaid-reason-name:3'), 'House account');
    await tap(tester, key('voids-save'));
    expect(t.hub.voids!['reasons'], rules['reasons']); // the void's own are as they were
    expect(t.hub.voids!['unpaid_reasons'], [
      {'id': 'left', 'name': 'Walked out'},
      {'id': 'other', 'name': 'Other'},
      {'name': 'House account'},
    ]);
    await stop(tester);

    await open({...rules}..remove('unpaid_reasons'));
    expect(key('voids-save'), findsOneWidget);
    expect(find.text('Closing a check nobody paid'), findsNothing);
    await stop(tester);
  });
}
