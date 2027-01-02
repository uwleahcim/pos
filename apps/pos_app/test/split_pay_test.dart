import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/local_order.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/pay_dialog.dart';
import 'package:pos_app/screens/split_screen.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/split.dart';

import 'close_check_test.dart' show enabled, kinds, rules, tapClose;
import 'hub.dart';
import 'split_test.dart' show bySeat, hubCheck, seatChecks, threeSeats;
import 'under_the_keyboard_test.dart' show keyboardUp;

/// The checks of a split table paid one by one (docs/split.md, "Paying"). Three guests pay each their own:
/// one in cash, one at the card machine, one in cash again. Until December 2026 Close asked about the table
/// as a whole, and whoever closed it typed each guest's amount by hand. Now the box lists the checks that
/// still owe with what each owes, a payment names its check, and the last one closes the table.

/// Table A1 by seat: a tea, a duck and two teas on three checks, a lobster shared by all. 80.25 in all, on
/// checks of 19.63, 30.31 and 30.31, with [paid] taken on them already (the check, and how much).
Future<Terminal> pumpTable(
  WidgetTester tester, {
  Object? split = bySeat,
  Map<int, String> paid = const {},
  Map<String, dynamic>? fields,
  String status = 'open',
  Size size = const Size(1100, 800),
}) async {
  final t = await terminal(tester);
  t.session.staff = const Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');
  t.hub.voids = rules;
  final taken = {
    for (final MapEntry(:key, :value) in paid.entries)
      'P$key': {'method': 'cash', 'amount': value, 'by': 'Ben', 'check': key},
  };
  final sum = paid.values.fold(0, (sum, amount) => sum + cents(amount));
  final seated = hubJson(split: split);
  t.hub.check = {
    ...seated,
    'payments': [
      for (final MapEntry(:key, :value) in taken.entries) {'payment_id': key, ...value},
    ],
    'paid': money(sum),
    'due': money(8025 - sum),
  };
  t.hub.orders.add({
    ...table('o1', {
      'L1': {...line('Tea', fired: true, rank: 1), 'seat': 1},
      'L2': {...line('Duck', fired: true, rank: 2), 'seat': 2},
      'L3': {...line('Tea', fired: true, rank: 3), 'seat': 3, 'qty': 2},
      'L4': {...line('Lobster', fired: true, rank: 4), 'seat': null},
    }),
    'payments': taken,
    'status': status,
  });
  final order = t.hub.orders.single;
  order['fields'] = {...order['fields'] as Map<String, dynamic>, 'split': ?split, ...?fields};
  tester.view.physicalSize = size;
  await tester.pumpWidget(
    MaterialApp(
      home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

/// The hub's check of that table, as it says it.
Map<String, dynamic> hubJson({Object? split = bySeat}) => {
  'lines': [
    for (final (id, name, qty, total) in [
      ('L1', 'Tea', 1, '10.00'),
      ('L2', 'Duck', 1, '20.00'),
      ('L3', 'Tea', 2, '20.00'),
      ('L4', 'Lobster', 1, '25.00'),
    ])
      {'line_id': id, 'name': name, 'qty': qty, 'total': total},
  ],
  'subtotal': '75.00',
  'tax_rate_pct': '7.00',
  'tax': '5.25',
  'total': '80.25',
  'split': split,
  'checks': split == bySeat ? seatChecks : const <Map<String, dynamic>>[],
};

Finder key(String key) => find.byKey(ValueKey(key));

Future<void> tap(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what);
  await tester.pumpAndSettle();
  await tester.tap(what);
  await tester.pumpAndSettle();
}

/// Every payment this terminal sent, as (check, method, amount).
List<(Object?, Object?, Object?)> payments(Terminal t) => [
  for (final op in t.hub.opsFor('o1'))
    if (op['kind'] == 'pay')
      ((op['data'] as Map)['check'], (op['data'] as Map)['method'], (op['data'] as Map)['amount']),
];

/// The checks the box offers, and the one that is picked.
List<String> offered(WidgetTester tester) => [
  for (final element in find.byWidgetPredicate((w) => _payOf(w) != null).evaluate()) _payOf(element.widget)!,
];
String? _payOf(Widget w) => switch (w.key) {
  ValueKey<String>(:final value) when value.startsWith('pay-check:') => value.substring('pay-check:'.length),
  _ => null,
};
bool picked(WidgetTester tester, String check) => tester.widget<ChoiceChip>(key('pay-check:$check')).selected;

void main() {
  group('what each check still owes on this screen', () {
    test('money taken here counts at the tap, and the checks stay what the hub made them', () {
      final order = threeSeats(split: bySeat);
      final check = hubCheck(split: bySeat, checks: seatChecks);
      final paid = withLocalOps(order, [
        {
          'kind': 'pay',
          'data': {'payment_id': 'p1', 'method': 'cash', 'amount': '30.31', 'check': 2},
        },
      ]);
      expect(paid.payments.single.check, 2);
      final now = estimateCheck(check, paid, const {});
      expect((now.total, now.paid, now.due), ('80.25', '30.31', '49.94'));
      expect(now.estimated, isFalse); // what the table comes to is not in question: nothing reads "updating"
      final parts = partsNow(now, paid);
      expect(
        [for (final part in parts) (part.number, part.paid, part.due)],
        [(1, '0.00', '19.63'), (2, '30.31', '0.00'), (3, '0.00', '30.31')],
      );
    });

    test('a dish that changed checks here leaves what they come to to the hub', () {
      final order = threeSeats(
        split: bySeat,
        checks: {
          'L1': const [2],
        },
      );
      expect(partsNow(hubCheck(split: bySeat, checks: seatChecks), order), isEmpty);
    });

    test('the parts of an even split are the same sum on both sides, so they need no hub', () {
      final order = threeSeats(split: const {'by': 'even', 'ways': 4});
      final parts = partsNow(hubCheck(), order);
      expect(
        [for (final part in parts) (part.number, part.due)],
        [(1, '20.07'), (2, '20.06'), (3, '20.06'), (4, '20.06')],
      );
    });

    test('a table on one check has none', () {
      expect(partsNow(hubCheck(), threeSeats()), isEmpty);
      expect(partsNow(null, threeSeats(split: bySeat)), isEmpty);
    });

    test('a check with other money on it keeps all else the hub said of it, what it will say one day too', () {
      final source = File('lib/menu.dart').readAsStringSync();
      final from = source.indexOf('\nclass Check {');
      final check = source.substring(from, source.indexOf('\n}\n', from));
      final says = [for (final m in RegExp(r'^  final [^=;]+ (\w+);', multiLine: true).allMatches(check)) m[1]!];
      expect(says, containsAll(['lines', 'parts', 'centRule']), reason: 'the fields of a check were read');
      final copy = check.substring(check.indexOf('Check withPaid('));
      final kept = copy.substring(0, copy.indexOf(');'));
      expect([
        for (final field in says)
          if (!kept.contains(' $field: $field,')) field,
      ], isEmpty);
    });

    test('a check is called by its number, a part of an even split and a bag by theirs', () {
      expect(partName(threeSeats(split: bySeat), 2), 'Check 2');
      expect(partName(threeSeats(split: const {'by': 'even', 'ways': 4}), 2), 'Part 2');
    });
  });

  group('Close at a table that pays on several checks', () {
    testWidgets('lists the checks that owe, and each guest pays their own until the table is closed', (tester) async {
      final t = await pumpTable(tester);
      await tapClose(tester);
      expect(offered(tester), ['1', '2', '3', 'all']);
      expect(picked(tester, '1'), isTrue); // the first that owes
      expect(find.text('Due \$19.63'), findsOneWidget);
      // how it was paid is still nobody's guess
      expect(enabled(tester, 'pay-send'), isFalse);
      await tap(tester, key('pay:cash'));
      expect(find.text('\$60.62 due on the others: the table stays open'), findsOneWidget);
      await tap(tester, key('tender:20.00'));
      await tap(tester, key('pay-send'));
      expect(kinds(t), ['pay']);
      expect(payments(t), [(1, 'cash', '19.63')]);
      expect(find.text('Change \$0.37'), findsWidgets);
      await tap(tester, find.text('Done'));

      // the box is back for the next one
      expect(offered(tester), ['2', '3', 'all']);
      expect(picked(tester, '2'), isTrue);
      expect(find.text('Due \$30.31'), findsOneWidget);
      await tap(tester, key('pay-check:3')); // the guest at seat 3 is ready first
      await tap(tester, key('pay:elsewhere'));
      await tap(tester, key('pay-send'));
      expect(payments(t).last, (3, 'elsewhere', '30.31'));

      // the last one closes the table
      expect(offered(tester), ['2']);
      await tap(tester, key('pay:elsewhere'));
      expect(find.text('Paid in full: the table closes'), findsOneWidget);
      await tap(tester, key('pay-send'));
      expect(payments(t).last, (2, 'elsewhere', '30.31'));
      expect(kinds(t), ['pay', 'pay', 'pay', 'close']);
      expect(find.byType(PayDialog), findsNothing);
      await stop(tester);
    });

    testWidgets('one guest may pay for the whole table', (tester) async {
      final t = await pumpTable(tester);
      await tapClose(tester);
      await tap(tester, key('pay-check:all'));
      expect(find.text('Due \$80.25'), findsOneWidget);
      await tap(tester, key('pay:elsewhere'));
      expect(find.text('Paid in full: the table closes'), findsOneWidget);
      await tap(tester, key('pay-send'));
      expect(payments(t), [(null, 'elsewhere', '80.25')]);
      expect(kinds(t), ['pay', 'close']);
      await stop(tester);
    });

    testWidgets('Cancel leaves the others for later', (tester) async {
      final t = await pumpTable(tester);
      await tapClose(tester);
      await tap(tester, key('pay:elsewhere'));
      await tap(tester, key('pay-send'));
      expect(offered(tester), ['2', '3', 'all']);
      await tap(tester, find.text('Cancel'));
      expect(find.byType(PayDialog), findsNothing);
      expect(kinds(t), ['pay']);
      await stop(tester);
    });

    testWidgets('a part of one check is taken, and it is asked for the rest', (tester) async {
      final t = await pumpTable(tester);
      await tapClose(tester);
      await tap(tester, key('pay-check:2'));
      await tap(tester, key('pay:cash'));
      await tester.enterText(key('pay-amount'), '20');
      await tester.pumpAndSettle();
      expect(find.text('\$10.31 of it stays due: the table stays open'), findsOneWidget);
      await tap(tester, key('pay-send'));
      expect(payments(t), [(2, 'cash', '20.00')]);
      // the same guest pays the rest another way
      expect(picked(tester, '2'), isTrue);
      expect(find.text('Due \$10.31'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a check paid before is not asked about again', (tester) async {
      await pumpTable(tester, paid: {1: '19.63', 2: '10.00'});
      await tapClose(tester);
      expect(offered(tester), ['2', '3', 'all']);
      expect(find.text('Due \$20.31'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('"Not paid" is about all that is owed, and never about one check', (tester) async {
      final t = await pumpTable(tester, paid: {1: '19.63'});
      await tapClose(tester);
      expect(picked(tester, '2'), isTrue);
      await tap(tester, key('pay:unpaid'));
      expect((picked(tester, 'all'), picked(tester, '2')), (true, false));
      expect(find.text('Due \$60.62'), findsOneWidget);
      // a check picked again is one that pays: how, is asked again
      await tap(tester, key('pay-check:3'));
      expect(enabled(tester, 'pay-send'), isFalse);
      expect(find.text('Why?'), findsNothing);
      await tap(tester, key('pay:unpaid'));
      await tap(tester, key('unpaid-reason:left'));
      await tap(tester, key('pay-send'));
      expect(find.textContaining('\$60.62 owed (Left without paying)'), findsOneWidget);
      await tester.enterText(key('approval-pin'), '9999');
      await tester.pumpAndSettle();
      expect(kinds(t), ['close']);
      expect(find.byType(PayDialog), findsNothing);
      await stop(tester);
    });

    testWidgets('an even split is paid part by part', (tester) async {
      final t = await pumpTable(tester, split: const {'by': 'even', 'ways': 4});
      await tapClose(tester);
      expect(offered(tester), ['1', '2', '3', '4', 'all']);
      expect(find.textContaining('Part 1'), findsOneWidget);
      expect(find.text('Due \$20.07'), findsOneWidget);
      await tap(tester, key('pay:elsewhere'));
      await tap(tester, key('pay-send'));
      expect(payments(t), [(1, 'elsewhere', '20.07')]);
      expect(find.text('Due \$20.06'), findsOneWidget);
      await stop(tester);
    });

    group('while somebody else takes money for the same table', () {
      const paidToBen = 'Check 3 is paid already: \$30.31 in cash, taken by Ben.';

      /// Check 2 has paid. Amy has the third guest's money in hand, and that guest has just paid Ben: this
      /// screen has read as much, and the hub's word on Amy's own payment waits for [answers].
      Future<Terminal> bothTakeIt(WidgetTester tester, Completer<void> answers, {String? tender}) async {
        final t = await pumpTable(tester, paid: {2: '30.31'});
        await tapClose(tester);
        await tap(tester, key('pay-check:3'));
        await tap(tester, key('pay:cash'));
        if (tender != null) await tap(tester, key('tender:$tender'));
        final (order, bill) = (t.hub.orders.single, t.hub.check!);
        final bens = {'method': 'cash', 'amount': '30.31', 'by': 'Ben', 'check': 3};
        order['payments'] = {...order['payments'] as Map<String, dynamic>, 'P3': bens};
        t.hub.check = {
          ...bill,
          'payments': [
            ...bill['payments'] as List,
            {'payment_id': 'P3', ...bens},
          ],
          'paid': '60.62',
          'due': '19.63',
        };
        await tester.pump(const Duration(seconds: 3)); // read again by its own timer
        t.hub
          ..paidAlready = paidToBen
          ..stepsHeld = answers;
        await tap(tester, key('pay-send'));
        return t;
      }

      testWidgets('the table is not taken for paid, and the words stand with nothing over them', (tester) async {
        final answers = Completer<void>();
        final t = await bothTakeIt(tester, answers);
        // three times 30.31 is more than the table comes to: that is no word of the hub's
        expect([for (final op in t.outbox.pendingOps) op['kind']], ['pay']);
        expect(find.byType(PayDialog), findsNothing);
        answers.complete();
        await tester.pumpAndSettle();
        expect(find.textContaining(paidToBen), findsOneWidget);
        expect(find.byType(PayDialog), findsNothing);
        expect(kinds(t), ['pay']);
        await stop(tester);
      });

      testWidgets('once the box has said to give it back, the next check is asked about', (tester) async {
        final answers = Completer<void>();
        await bothTakeIt(tester, answers, tender: '50.00');
        answers.complete();
        await tester.pumpAndSettle();
        expect(find.text('Give back \$50.00'), findsOneWidget);
        await tap(tester, find.text('Done'));
        expect(offered(tester), ['1']);
        expect(find.text('Due \$19.63'), findsOneWidget);
        await stop(tester);
      });
    });

    testWidgets('a hub that is slow to answer brings no box a while after the tap', (tester) async {
      final t = await pumpTable(tester);
      await tapClose(tester);
      final answers = Completer<void>();
      t.hub.stepsHeld = answers;
      await tap(tester, key('pay:elsewhere'));
      await tap(tester, key('pay-send'));
      expect(find.byType(PayDialog), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      answers.complete();
      t.hub.stepsHeld = null;
      await tester.pumpAndSettle();
      expect(find.byType(PayDialog), findsNothing);
      await tapClose(tester);
      expect(offered(tester), ['2', '3', 'all']);
      await stop(tester);
    });

    testWidgets('with no hub the next check is asked about at once', (tester) async {
      final t = await pumpTable(tester);
      await tapClose(tester);
      t.hub.down = true;
      await tap(tester, key('pay:elsewhere'));
      await tap(tester, key('pay-send'));
      expect(offered(tester), ['2', '3', 'all']);
      await tap(tester, key('pay-check:all'));
      await tap(tester, key('pay:elsewhere'));
      await tap(tester, key('pay-send'));
      expect([for (final op in t.outbox.pendingOps) op['kind']], ['pay', 'pay', 'close']);
      t.hub.down = false;
      await t.outbox.flush();
      expect(kinds(t), ['pay', 'pay', 'close']);
      await stop(tester);
    });

    testWidgets('while the hub has not reckoned a dish that was moved, the table is asked for as a whole', (
      tester,
    ) async {
      final t = await pumpTable(tester, fields: {'split': null});
      expect((t.hub.check!['checks'] as List).length, 3);
      await tapClose(tester);
      expect(offered(tester), isEmpty);
      expect(find.text('Due \$80.25'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('it fits a phone, also in large letters and held sideways', (tester) async {
      for (final (size, scale) in [
        (const Size(360, 640), 1.0),
        (const Size(360, 640), 2.0),
        (const Size(740, 360), 1.3),
      ]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        final t = await pumpTable(tester, size: size);
        await tapClose(tester);
        await tap(tester, key('pay-check:3'));
        await tap(tester, key('pay:cash'));
        await tap(tester, key('pay-send'));
        expect(payments(t), [(3, 'cash', '30.31')], reason: '$size at $scale');
        expect(tester.takeException(), isNull);
        await stop(tester);
      }
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
  });

  group('Pay on the split screen', () {
    Future<void> openSplit(WidgetTester tester) => tap(tester, key('split'));
    Finder payOf(int check) => key('split-pay:$check');
    String? says(WidgetTester tester, int check) => [
      for (final element in find.descendant(of: payOf(check), matching: find.byType(Text)).hitTestable().evaluate())
        (element.widget as Text).data,
    ].firstOrNull;

    testWidgets('takes the money for one check, and that check says it is paid', (tester) async {
      final t = await pumpTable(tester);
      await openSplit(tester);
      final left = tester.getTopLeft(payOf(2)).dx;
      expect(
        [
          for (final n in [1, 2, 3]) says(tester, n),
        ],
        ['Pay', 'Pay', 'Pay'],
      );
      await tap(tester, payOf(2));
      expect(picked(tester, '2'), isTrue);
      expect(find.text('Due \$30.31'), findsOneWidget);
      await tap(tester, key('pay:elsewhere'));
      await tap(tester, key('pay-send'));
      // back at the checks: the others pay whenever they are ready
      expect(find.byType(PayDialog), findsNothing);
      expect(find.byType(SplitScreen), findsOneWidget);
      expect(payments(t), [(2, 'elsewhere', '30.31')]);
      expect(kinds(t), ['pay']);
      expect(
        [
          for (final n in [1, 2, 3]) says(tester, n),
        ],
        ['Pay', 'Paid', 'Pay'],
      );
      expect(enabled(tester, 'split-pay:2'), isFalse);
      expect(tester.getTopLeft(payOf(2)).dx, left); // "Paid" stands where "Pay" did
      // said once, on the button; and the foot says what is left of the table
      expect(find.descendant(of: key('split-check:2'), matching: find.text('paid')), findsNothing);
      expect(find.text('due 49.94'), findsOneWidget);
      await stop(tester);
    });

    // An iPhone held sideways has 181 of its 390 left over its keyboard: the ways to split at the top and the total
    // at the foot did not fit in that, and on every other device the foot came up behind the box.
    testWidgets('stands as it was behind the box while an amount is typed', (tester) async {
      for (final size in const [Size(844, 390), Size(390, 844), Size(1180, 820)]) {
        await pumpTable(tester, size: size);
        if (key('split').evaluate().isEmpty) await tap(tester, find.byType(Tab).first); // a phone: the check
        await openSplit(tester);
        List<Rect> places() => [tester.getRect(key('split-evenly')), tester.getRect(key('split-bill-all'))];
        final before = places();
        await tap(tester, payOf(1));
        await tap(tester, key('pay:cash'));
        await tap(tester, key('pay-amount'));
        await keyboardUp(tester);
        expect(tester.takeException(), isNull, reason: '$size');
        expect(places(), before, reason: '$size');
        tester.view.viewInsets = FakeViewPadding.zero;
        await stop(tester);
      }
    });

    testWidgets('the last one closes the table, and there is nothing left to split', (tester) async {
      final t = await pumpTable(tester, paid: {1: '19.63', 2: '30.31'});
      t.hub.keepsStages = true; // a check that was closed is closed when it is read again
      await openSplit(tester);
      expect(
        [
          for (final n in [1, 2, 3]) says(tester, n),
        ],
        ['Paid', 'Paid', 'Pay'],
      );
      await tap(tester, payOf(3));
      await tap(tester, key('pay:cash'));
      expect(find.text('Paid in full: the table closes'), findsOneWidget);
      await tap(tester, key('tender:50.00'));
      await tap(tester, key('pay-send'));
      expect(find.text('Change \$19.69'), findsWidgets);
      await tap(tester, find.text('Done'));
      expect(payments(t), [(3, 'cash', '30.31')]);
      expect(kinds(t), ['pay', 'close']);
      expect(find.byType(SplitScreen), findsNothing);
      await stop(tester);
    });

    testWidgets('a table that was closed says which of its checks were paid, and takes no money', (tester) async {
      await pumpTable(tester, paid: {1: '19.63', 2: '10.00'}, status: 'closed');
      await openSplit(tester);
      expect(payOf(1), findsNothing);
      expect(find.descendant(of: key('split-check:1'), matching: find.text('paid')), findsOneWidget);
      expect(find.descendant(of: key('split-check:2'), matching: find.text('due 20.31')), findsOneWidget);
      await stop(tester);
    });

    testWidgets('Cancel takes nothing and leaves the checks as they are', (tester) async {
      final t = await pumpTable(tester);
      await openSplit(tester);
      await tap(tester, payOf(1));
      await tap(tester, find.text('Cancel'));
      expect(find.byType(SplitScreen), findsOneWidget);
      expect(kinds(t), isEmpty);
      expect(says(tester, 1), 'Pay');
      await stop(tester);
    });

    testWidgets('a check paid in part says what is left, and is asked for that', (tester) async {
      await pumpTable(tester, paid: {2: '10.00'});
      await openSplit(tester);
      expect(find.descendant(of: key('split-check:2'), matching: find.text('due 20.31')), findsOneWidget);
      await tap(tester, payOf(2));
      expect(find.text('Due \$20.31'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a part of an even split is paid the same way', (tester) async {
      final t = await pumpTable(tester, split: const {'by': 'even', 'ways': 4});
      await openSplit(tester);
      await tap(tester, payOf(3));
      expect(picked(tester, '3'), isTrue);
      await tap(tester, key('pay:elsewhere'));
      await tap(tester, key('pay-send'));
      expect(payments(t), [(3, 'elsewhere', '20.06')]);
      expect(
        [
          for (final n in [1, 2, 3, 4]) says(tester, n),
        ],
        ['Pay', 'Pay', 'Paid', 'Pay'],
      );
      await stop(tester);
    });

    testWidgets('a dish that changes checks holds the money back until the hub has said what each comes to', (
      tester,
    ) async {
      await pumpTable(tester);
      await openSplit(tester);
      await tap(tester, key('split-line:1:L1'));
      await tap(tester, key('split-to:2'));
      expect(payOf(1), findsNothing); // nothing is left on that one, so the lobster is shared by two
      expect([enabled(tester, 'split-pay:2'), enabled(tester, 'split-pay:3')], [false, false]);
      expect([says(tester, 2), says(tester, 3)], ['Pay', 'Pay']);
      await stop(tester);
    });

    testWidgets('one check has no Pay here: Close takes its money', (tester) async {
      await pumpTable(tester, split: null);
      await openSplit(tester);
      expect(payOf(1), findsNothing);
      await stop(tester);
    });

    testWidgets('a guest who has paid somebody else is said here, not only on the check behind it', (tester) async {
      final t = await pumpTable(tester);
      await openSplit(tester);
      t.hub.paidAlready = 'Check 2 is paid already: \$30.31 in cash, taken by Ben.';
      await tap(tester, payOf(2));
      await tap(tester, key('pay:elsewhere'));
      await tap(tester, key('pay-send'));
      expect(find.byType(SplitScreen), findsOneWidget);
      expect(find.textContaining('Check 2 is paid already').hitTestable(), findsOneWidget);
      await stop(tester);
    });

    testWidgets('while no hub answers the money is taken all the same, and goes out when one does', (tester) async {
      final t = await pumpTable(tester);
      await openSplit(tester);
      t.hub.down = true;
      await tap(tester, payOf(1));
      await tap(tester, key('pay:cash'));
      await tap(tester, key('pay-send'));
      expect(says(tester, 1), 'Paid');
      expect(t.outbox.pending, greaterThan(0));
      t.hub.down = false;
      await t.outbox.flush();
      await tester.pumpAndSettle();
      expect(payments(t), [(1, 'cash', '19.63')]);
      expect(says(tester, 1), 'Paid');
      await stop(tester);
    });

    testWidgets('it fits a phone, also in large letters and held sideways', (tester) async {
      for (final (size, scale) in [
        (const Size(360, 640), 1.0),
        (const Size(360, 640), 1.3),
        (const Size(360, 640), 2.0),
        (const Size(740, 360), 1.3),
      ]) {
        for (final split in [
          bySeat,
          const {'by': 'even', 'ways': 4},
        ]) {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await pumpTable(tester, size: size, split: split);
          if (size.width < 720) await tap(tester, theCheckTab);
          await openSplit(tester);
          for (final n in [1, 2, 3]) {
            await tester.ensureVisible(payOf(n));
            await tester.pumpAndSettle();
            final button = tester.getRect(payOf(n));
            expect(button.right, lessThanOrEqualTo(size.width), reason: '$n at $size, $scale');
            expect(says(tester, n), 'Pay', reason: '$n at $size, $scale');
          }
          expect(tester.takeException(), isNull, reason: '$size, $scale, $split');
          await stop(tester);
        }
      }
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
  });

  group('a to-go order in bags, a check for each', () {
    Future<Terminal> pumpBags(WidgetTester tester, {Map<int, String> paid = const {}}) => pumpTable(
      tester,
      paid: paid,
      fields: const {
        'table': '',
        'order_type': 'takeout',
        'order_no': 14,
        'channel': 'phone',
        'stage': 'new',
        'bag_names': {'2': 'Office'},
      },
    );

    testWidgets('Pay on the check asks which bag pays, and says it by name', (tester) async {
      final t = await pumpBags(tester);
      await tap(tester, key('pay'));
      expect(offered(tester), ['1', '2', '3', 'all']);
      expect(find.descendant(of: key('pay-check:2'), matching: find.text('Bag 2 · Office  \$30.31')), findsOneWidget);
      expect(find.textContaining('The whole order'), findsOneWidget);
      await tap(tester, key('pay-check:2'));
      await tap(tester, key('pay:elsewhere'));
      expect(find.text('\$49.94 due on the others'), findsOneWidget); // it closes at the hand-over, not here
      await tap(tester, key('pay-send'));
      expect(payments(t), [(2, 'elsewhere', '30.31')]);
      expect(find.textContaining('Paid elsewhere · bag 2'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('the last bag paid closes nothing: the order closes as it is handed over', (tester) async {
      final t = await pumpBags(tester, paid: {1: '19.63', 2: '30.31'});
      await tap(tester, key('split'));
      await tap(tester, key('split-pay:3'));
      await tap(tester, key('pay:elsewhere'));
      expect(find.text('Paid in full'), findsOneWidget);
      await tap(tester, key('pay-send'));
      expect(kinds(t), ['pay']);
      expect(payments(t), [(3, 'elsewhere', '30.31')]);
      expect(find.byType(SplitScreen), findsOneWidget);
      expect(
        [
          for (final n in [1, 2, 3]) enabled(tester, 'split-pay:$n'),
        ],
        [false, false, false],
      );
      await stop(tester);
    });
  });

  testWidgets('the check says which of the table\'s checks a payment was for', (tester) async {
    await pumpTable(tester, paid: {2: '30.31'});
    expect(find.text('Paid cash · check 2'), findsOneWidget);
    await stop(tester);
  });
}
