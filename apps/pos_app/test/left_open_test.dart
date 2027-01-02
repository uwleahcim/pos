import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/left_open.dart';
import 'package:pos_app/money.dart';
import 'package:pos_app/pickup_board.dart';
import 'package:pos_app/screens/check_history_screen.dart';
import 'package:pos_app/screens/day_report_screen.dart';
import 'package:pos_app/screens/left_open_screen.dart';
import 'package:pos_app/screens/today_screen.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';

/// The checks nobody ever closed (docs/left-open.md). The website's orders come in by themselves and each stays
/// open until somebody taps Picked up: a restaurant that hands the food over and taps nothing has two thousand
/// open orders after a month. The lists hold the checks of the last three days and end with how many are older;
/// those have a screen of their own, where a manager closes them in one go. Which ones are left out, and what
/// closing them writes, is the hub's (backend/tests/orders/test_left_open.py); these tests are about what the
/// screens ask, say and send.

/// An open check as the hub lists it with the others that were left open.
Map<String, dynamic> left(
  String id, {
  int? no,
  String? table,
  String name = '',
  String server = '',
  String total = '20.00',
  String due = '0.00',
  int unsent = 0,
  DateTime? opened,
}) => {
  'order_id': id,
  'table': table,
  'order_no': no,
  'customer_name': name,
  'server': server,
  'order_type': table == null ? 'takeout' : 'dine_in',
  'status': 'open',
  'total': total,
  'paid': money(cents(total) - cents(due)),
  'due': due,
  'unsent': unsent,
  'opened_ms': (opened ?? DateTime(2026, 12, 20, 18, 5)).millisecondsSinceEpoch,
};

/// Five of them, of two days: three owe money.
Map<String, List<Map<String, dynamic>>> five() => {
  '2026-12-20': [
    left('w1', no: 7, name: 'Lee', due: '20.00'),
    left('w2', no: 8, name: 'Chen'),
    left('t9', table: '12', server: 'Amy', due: '45.10', total: '45.10', unsent: 1),
  ],
  '2026-12-19': [
    left('w3', no: 3, name: 'Garcia', opened: DateTime(2026, 12, 19, 12, 30)),
    left('w4', no: 4, name: 'Wong', due: '5.00', opened: DateTime(2026, 12, 19, 13, 40)),
  ],
};

/// [days] days of [each] to-go orders, each owing ten dollars.
Map<String, List<Map<String, dynamic>>> many(int days, int each) => {
  for (var d = 1; d <= days; d++)
    '2026-12-${d.toString().padLeft(2, '0')}': [
      for (var n = 1; n <= each; n++) left('d$d-$n', no: n, name: 'Guest $n', due: '10.00'),
    ],
};

/// A check of tonight's.
Map<String, dynamic> tonight(String id) => table(id, {'L1': line('Egg Roll')});

/// A hub and a device that reads from it, with no screen.
Future<(Hub, PosApi)> device() async {
  SharedPreferences.setMockInitialValues({});
  final settings = Settings(
    device: 't1',
    endpoints: const ['http://hub:8000'],
    prefs: await SharedPreferences.getInstance(),
  );
  final hub = Hub();
  return (hub, PosApi(settings, client: MockClient(hub.handle)));
}

Finder key(String name) => find.byKey(ValueKey(name));

String said(WidgetTester tester, String name) => tester.widget<Text>(key(name)).data!;

void main() {
  group('what the lists ask for', () {
    test('the open checks are the recent ones, with how many older ones are open', () async {
      final (hub, api) = await device();
      hub.orders.add(tonight('o1'));
      hub.leftOpen = five();
      final list = await api.listOrders(status: 'open');
      expect(list.map((o) => o.orderId), ['o1']);
      expect(list.leftOpen, 5);
      expect(hub.requests, ['GET /orders?status=open&recent=true&brief=true']);
      expect(identical(api.ordersHeld(status: 'open'), list), isTrue);
    });

    test('a search asks for every check, whatever its age, and a day for that day\'s', () async {
      final (hub, api) = await device();
      hub.orders.add(tonight('o1'));
      hub.leftOpen = five();
      final all = await api.listOrders(within: const Duration(hours: 24), everything: true);
      expect(all.map((o) => o.orderId), ['o1', 'w1', 'w2', 't9', 'w3', 'w4']);
      expect(all.leftOpen, isNull); // it holds them: nothing to count
      await api.listOrders(within: const Duration(hours: 24), day: DateTime(2026, 12, 20));
      expect(hub.requests, ['GET /orders?hours=24.0&brief=true', 'GET /orders?day=2026-12-20&hours=24.0&brief=true']);
    });

    test('a hub older than that lists every open check and counts none', () async {
      final (hub, api) = await device();
      hub.orders.add(tonight('o1'));
      final list = await api.listOrders(status: 'open');
      expect(list.single.orderId, 'o1');
      expect(list.leftOpen, isNull);
      expect(await api.leftOpen(), isNull);
    });

    test('they are read by day, with what each day is owed', () async {
      final (hub, api) = await device();
      hub.leftOpen = five();
      final older = (await api.leftOpen())!;
      expect((older.sum.count, older.sum.unpaid, older.sum.due), (5, 3, '70.10'));
      expect(older.since, DateTime(2026, 12, 26));
      expect(older.days.map((day) => day.day), ['2026-12-20', '2026-12-19']);
      expect(older.days.map((day) => (day.sum.count, day.sum.unpaid, day.sum.due)), [(3, 2, '65.10'), (2, 1, '5.00')]);
      expect(older.days.first.orders.map((check) => check.where), ['#7 · Lee', '#8 · Chen', 'Table 12']);
    });

    test('they are closed on a manager\'s word, all of them or those of one day', () async {
      final (hub, api) = await device();
      hub.leftOpen = five();
      final one = await api.closeLeftOpen(approval: 'tok-left-open', day: '2026-12-19');
      expect((one.closed, one.left), (2, 0));
      final rest = await api.closeLeftOpen(approval: 'tok-left-open');
      expect((rest.closed, rest.left), (3, 0));
      expect(hub.leftClosings, [
        {'approval': 'tok-left-open', 'day': '2026-12-19'},
        {'approval': 'tok-left-open'},
      ]);
    });

    test('they are counted in words', () {
      expect(leftOpenWords(1), '1 older check is still open');
      expect(leftOpenWords(5), '5 older checks are still open');
      expect(leftOpenWords(1881), '1,881 older checks are still open');

      const none = LeftOpenSum(count: 5), one = LeftOpenSum(count: 1, unpaid: 1, due: '20.00');
      const lots = LeftOpenSum(count: 1881, unpaid: 879, due: '54974.21');
      expect(
        [none.words, one.words, lots.words],
        ['5 checks', '1 check · 1 owes \$20.00', '1,881 checks · 879 owe \$54,974.21'],
      );
      expect(none.closing(), 'Closing 5 checks');
      expect(one.closing(of: 'Sun, Dec 20'), 'Closing 1 check of Sun, Dec 20 with \$20.00 owed');
      expect(lots.closing(), 'Closing 1,881 checks, of which 879 owe \$54,974.21,');

      final since = DateTime(2026, 12, 26);
      expect(
        [
          for (final sum in [none, one, lots]) LeftOpen(since: since, sum: sum).words,
        ],
        [
          '5 checks from before Sat, Dec 26 are still open. Nothing is owed on them.',
          '1 check from before Sat, Dec 26 is still open. It owes \$20.00.',
          '1,881 checks from before Sat, Dec 26 are still open. 879 of them owe \$54,974.21.',
        ],
      );
    });
  });

  group('on the list of checks', () {
    testWidgets('it ends with how many older ones are open, and a tap lists them', (tester) async {
      final t = await terminal(tester, role: 'server');
      t.hub.orders.addAll([tonight('o1'), tonight('o2')]);
      t.hub.leftOpen = five();
      await pumpOrdersOn(tester, t);
      expect(key('order-row:o1'), findsOneWidget);
      expect(key('order-row:w1'), findsNothing);
      expect(find.text('5 older checks are still open'), findsOneWidget);
      expect(
        tester.getTopLeft(key('left-open-line')).dy,
        greaterThan(tester.getBottomLeft(key('order-row:o2')).dy),
        reason: 'it is the last thing on the list',
      );
      await tester.tap(key('left-open-line'));
      await tester.pumpAndSettle();
      expect(find.byType(LeftOpenScreen), findsOneWidget);
      expect(key('left-open:w1'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('with no check of these days open it says so, and how many are older', (tester) async {
      final t = await terminal(tester);
      t.hub.leftOpen = five();
      await pumpOrdersOn(tester, t);
      expect(find.text('No checks are open from the last three days.'), findsOneWidget);
      expect(find.text('5 older checks are still open'), findsOneWidget);
      await tester.tap(key('left-open-line'));
      await tester.pumpAndSettle();
      expect(find.byType(LeftOpenScreen), findsOneWidget);
      await stop(tester);
    });

    testWidgets('with none left open, or a hub older than that, nothing is said', (tester) async {
      for (final leftOpen in [null, <String, List<Map<String, dynamic>>>{}]) {
        for (final orders in [
          <Map<String, dynamic>>[],
          [tonight('o1')],
        ]) {
          final t = await terminal(tester);
          t.hub.orders.addAll(orders);
          t.hub.leftOpen = leftOpen;
          await pumpOrdersOn(tester, t);
          expect(key('left-open-line'), findsNothing);
          expect(find.text('No checks are open.'), orders.isEmpty ? findsOneWidget : findsNothing);
          expect(homeIds(tester), isNot(contains('left-open')));
          await stop(tester);
        }
      }
    });

    testWidgets('a search finds them, and the count is there again once it is closed', (tester) async {
      final t = await terminal(tester);
      t.hub.orders.add(tonight('o1'));
      t.hub.leftOpen = five();
      await pumpOrdersOn(tester, t);
      await tester.tap(key('find-open'));
      await tester.pumpAndSettle();
      await tester.enterText(key('find-check'), 'lee');
      await tester.pumpAndSettle();
      expect(key('order-row:w1'), findsOneWidget);
      expect(key('order-row:o1'), findsNothing);
      expect(key('left-open-line'), findsNothing);
      await tester.tap(key('find-close'));
      await tester.pumpAndSettle();
      expect(key('order-row:w1'), findsNothing);
      expect(key('order-row:o1'), findsOneWidget);
      expect(key('left-open-line'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a list narrowed by a chip says nothing of them', (tester) async {
      final t = await terminal(tester);
      t.hub.orders.add({
        ...tonight('o1'),
        'fields': {'order_type': 'takeout', 'order_no': 12, 'customer_name': 'Kim', 'stage': 'ready'},
        'due': '10.00',
      });
      t.hub.leftOpen = five();
      await pumpOrdersOn(tester, t);
      expect(key('left-open-line'), findsOneWidget);
      await tester.tap(key('chip:unpaid'));
      await tester.pumpAndSettle();
      expect(key('order-row:o1'), findsOneWidget);
      expect(key('left-open-line'), findsNothing);
      await stop(tester);
    });

    testWidgets('a manager has them in the menu too, with how many; a server does not', (tester) async {
      for (final (role, has) in [('manager', true), ('server', false)]) {
        final t = await terminal(tester, role: role);
        t.hub.orders.add(tonight('o1'));
        t.hub.leftOpen = many(4, 300);
        await pumpOrdersOn(tester, t);
        expect(homeIds(tester).contains('left-open'), has);
        if (has) {
          await openMore(tester);
          expect(find.descendant(of: homeTile('left-open'), matching: find.text('Older checks')), findsOneWidget);
          expect(find.descendant(of: homeTile('left-open'), matching: find.text('1,200 still open')), findsOneWidget);
          await tester.ensureVisible(homeTile('left-open'));
          await tester.pumpAndSettle();
          await tester.tap(homeTile('left-open'));
          await tester.pumpAndSettle();
          expect(find.byType(LeftOpenScreen), findsOneWidget);
        }
        await stop(tester);
      }
    });

    testWidgets('once they are closed the line is gone from the list', (tester) async {
      final t = await terminal(tester);
      t.hub.orders.add(tonight('o1'));
      t.hub.leftOpen = five();
      await pumpOrdersOn(tester, t);
      await tester.tap(key('left-open-line'));
      await tester.pumpAndSettle();
      await closeAll(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(key('order-row:o1'), findsOneWidget);
      expect(key('left-open-line'), findsNothing);
      await stop(tester);
    });

    testWidgets('it fits a small phone with large type', (tester) async {
      final t = await terminal(tester);
      t.hub.orders.add(tonight('o1'));
      t.hub.leftOpen = many(9, 200);
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpOrdersOn(tester, t);
      expect(find.text('1,800 older checks are still open'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });
  });

  group('the older checks', () {
    testWidgets('they are listed by day, the newest first, with what each day and each check owes', (tester) async {
      await pumpLeft(tester, five());
      expect(find.text('Older checks'), findsOneWidget);
      expect(said(tester, 'left-open-sums'), '5 checks from before Sat, Dec 26 are still open. 3 of them owe \$70.10.');
      expect(said(tester, 'left-open-day:2026-12-20'), 'Sun, Dec 20');
      expect(said(tester, 'left-open-day-sums:2026-12-20'), '3 checks · 2 owe \$65.10');
      expect(said(tester, 'left-open-day-sums:2026-12-19'), '2 checks · 1 owes \$5.00');
      expect(
        tester.getTopLeft(key('left-open-day:2026-12-20')).dy,
        lessThan(tester.getTopLeft(key('left-open-day:2026-12-19')).dy),
      );
      // a few of them stand there at once, each as the day's report names a check
      Finder inRow(String id, String words) =>
          find.descendant(of: key('left-open:$id'), matching: find.textContaining(words));
      expect(inRow('w1', '#7 · Lee'), findsOneWidget);
      expect(inRow('w1', '\$20.00 due'), findsOneWidget);
      expect(inRow('w1', 'opened 6:05 PM'), findsOneWidget);
      expect(inRow('w2', 'Paid'), findsOneWidget);
      expect(inRow('t9', 'Table 12'), findsOneWidget);
      expect(inRow('t9', 'Amy'), findsOneWidget);
      expect(inRow('t9', '1 dish not sent'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('with many of them the days stand alone, and a tap shows a day\'s checks', (tester) async {
      await pumpLeft(tester, many(3, 40));
      expect(key('left-open-day:2026-12-03'), findsOneWidget);
      expect(key('left-open-day:2026-12-01'), findsOneWidget); // three days fit, folded
      expect(key('left-open:d3-1'), findsNothing);
      await tester.tap(key('left-open-day:2026-12-03'));
      await tester.pumpAndSettle();
      expect(key('left-open:d3-1'), findsOneWidget);
      expect(key('left-open:d2-1'), findsNothing);
      await tester.tap(key('left-open-day:2026-12-03'));
      await tester.pumpAndSettle();
      expect(key('left-open:d3-1'), findsNothing);
      await stop(tester);
    });

    testWidgets('a tap on a check opens it, and the list is read again on the way back', (tester) async {
      final opened = <String>[];
      final t = await pumpLeft(tester, five(), onOpen: (id) async => opened.add(id));
      int reads() => t.hub.requests.where((r) => r == 'GET /orders/left-open').length;
      final before = reads();
      t.hub.leftOpen!['2026-12-20']!.removeAt(0); // it was closed on its own screen
      await tester.tap(key('left-open:w1'));
      await tester.pumpAndSettle();
      expect(opened, ['w1']);
      expect(reads(), greaterThan(before));
      expect(key('left-open:w1'), findsNothing);
      await stop(tester);
    });

    testWidgets('a manager closes them all in one go: one PIN, and as many calls as it takes', (tester) async {
      final t = await pumpLeft(tester, five());
      t.hub.closesAtOnce = 2;
      expect(find.descendant(of: key('left-open-close'), matching: find.text('Close all 5')), findsOneWidget);
      await tester.tap(key('left-open-close'));
      await tester.pumpAndSettle();
      // the box says how many close and what is owed on them before anybody types
      expect(find.text('Closing 5 checks, of which 3 owe \$70.10, needs a manager.'), findsOneWidget);
      await tester.enterText(key('approval-pin'), '1111');
      await tester.pumpAndSettle();
      expect(find.text('Only a manager can approve this'), findsOneWidget);
      expect(t.hub.leftClosings, isEmpty);
      await tester.enterText(key('approval-pin'), '9999');
      await tester.pumpAndSettle();
      expect(t.hub.purposes, ['void', 'void']);
      expect(t.hub.leftClosings, List.filled(3, {'approval': 'tok-left-open'}));
      expect(find.text('5 checks are closed.'), findsOneWidget);
      expect(find.text('No older checks are open.'), findsOneWidget);
      expect(key('left-open-close'), findsNothing);
      await stop(tester);
    });

    testWidgets('while it goes on it says how far it got, and is not started twice', (tester) async {
      final t = await pumpLeft(tester, five());
      t.hub.closesAtOnce = 2;
      final held = <Completer<void>>[];
      t.hub.holdLeftClosing = () {
        final here = Completer<void>();
        held.add(here);
        return here.future;
      };
      await tester.tap(key('left-open-close'));
      await tester.pumpAndSettle();
      await tester.enterText(key('approval-pin'), '9999');
      await step(tester);
      expect(said(tester, 'left-open-progress'), 'Closing 5 checks…');
      held[0].complete();
      await step(tester);
      expect(said(tester, 'left-open-progress'), '2 of 5 closed');
      await tester.tap(key('left-open-close'), warnIfMissed: false);
      await step(tester);
      expect(key('approval-pin'), findsNothing);
      held[1].complete();
      await step(tester);
      expect(said(tester, 'left-open-progress'), '4 of 5 closed');
      held[2].complete();
      await tester.pumpAndSettle();
      expect(held, hasLength(3));
      expect(find.text('5 checks are closed.'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('the checks of one day are closed by its own button', (tester) async {
      final t = await pumpLeft(tester, five());
      final button = key('left-open-close:2026-12-19');
      expect(find.descendant(of: button, matching: find.text('Close 2')), findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.textContaining('Closing 2 checks of Sat, Dec 19, of which 1 owes \$5.00, needs'), findsOneWidget);
      await tester.enterText(key('approval-pin'), '9999');
      await tester.pumpAndSettle();
      expect(t.hub.leftClosings, [
        {'approval': 'tok-left-open', 'day': '2026-12-19'},
      ]);
      expect(find.text('2 checks are closed.'), findsOneWidget);
      expect(key('left-open-day:2026-12-19'), findsNothing);
      expect(key('left-open:w1'), findsOneWidget);
      expect(find.descendant(of: key('left-open-close'), matching: find.text('Close all 3')), findsOneWidget);
      await stop(tester);
    });

    testWidgets('backed out of the PIN, nothing is closed', (tester) async {
      final t = await pumpLeft(tester, five());
      await tester.tap(key('left-open-close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.leftClosings, isEmpty);
      expect(key('left-open:w1'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('the hub gone half way, it says how many are closed, and the rest can be closed', (tester) async {
      final t = await pumpLeft(tester, five());
      t.hub.closesAtOnce = 2;
      t.hub.holdLeftClosing = () async {
        if (t.hub.leftClosings.length == 2) t.hub.down = true; // from the call after this one
      };
      await closeAll(tester);
      expect(find.textContaining('4 of 5 checks are closed.'), findsOneWidget);
      expect(find.textContaining('hub is not answering'), findsWidgets);
      t.hub
        ..down = false
        ..holdLeftClosing = null;
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.descendant(of: key('left-open-close'), matching: find.text('Close 1 check')), findsOneWidget);
      await closeAll(tester);
      expect(find.text('No older checks are open.'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('what the hub refuses it with is said in the hub\'s words', (tester) async {
      final t = await pumpLeft(tester, five());
      t.hub.wordsRunOut = true;
      await closeAll(tester);
      expect(find.textContaining("A manager's PIN is needed to close the checks that were left open."), findsOneWidget);
      expect(key('left-open:w1'), findsOneWidget);
      expect(find.descendant(of: key('left-open-close'), matching: find.text('Close all 5')), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a hub older than that says to update it; one that is away can be asked again', (tester) async {
      await pumpLeft(tester, null);
      expect(find.text('This hub does not list the older checks yet. Update the hub.'), findsOneWidget);
      await stop(tester);

      final t = await terminal(tester);
      t.hub
        ..leftOpen = five()
        ..down = true;
      await pumpLeftOn(tester, t);
      expect(find.text('The older checks could not be read. The hub is not answering.'), findsOneWidget);
      expect(key('left-open-close'), findsNothing);
      t.hub.down = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(key('left-open:w1'), findsOneWidget);
      // away again, the list stays and says that it may be behind
      t.hub.down = true;
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(key('left-open-away'), findsOneWidget);
      expect(key('left-open:w1'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('two thousand of them scroll, and fit a small phone with large type', (tester) async {
      final t = await terminal(tester);
      t.hub.leftOpen = many(31, 65);
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpLeftOn(tester, t);
      expect(find.descendant(of: key('left-open-close'), matching: find.text('Close all 2,015')), findsOneWidget);
      final newest = key('left-open-day:2026-12-31');
      await tester.scrollUntilVisible(newest, 100);
      await tester.ensureVisible(newest);
      await tester.pumpAndSettle();
      await tester.tap(newest);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(key('left-open:d31-1'), 100);
      await tester.scrollUntilVisible(key('left-open-day:2026-12-29'), 800);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });
  });

  group('in the reports', () {
    testWidgets('the day names the open checks of these days, and ends with how many are older', (tester) async {
      final t = await pumpDay(tester, [
        {...left('t3', table: '3', due: '2.68', opened: DateTime(2026, 12, 27, 19)), 'day': '2026-12-27'},
      ]);
      expect(t.hub.requests, contains('GET /reports/day?recent=true'));
      expect(find.text('Open from earlier days'), findsOneWidget);
      expect(key('day-check:t3'), findsOneWidget);
      expect(tester.getTopLeft(key('left-open-line')).dy, greaterThan(tester.getTopLeft(key('day-check:t3')).dy));
      expect(find.text('5 older checks are still open'), findsOneWidget);

      await tester.tap(key('left-open-line'));
      await tester.pumpAndSettle();
      expect(find.byType(LeftOpenScreen), findsOneWidget);
      // a check opens its history, as every check of a report does
      await tester.tap(key('left-open:w1'));
      await tester.pumpAndSettle();
      expect(tester.widget<CheckHistoryScreen>(find.byType(CheckHistoryScreen)).orderId, 'w1');
      await tester.pageBack();
      await tester.pumpAndSettle();
      // closed here, they are gone from the report too
      await closeAll(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(DayReportScreen), findsOneWidget);
      expect(key('left-open-line'), findsNothing);
      await stop(tester);
    });

    testWidgets('with only older ones open, the day is not said to be done', (tester) async {
      final t = await pumpDay(tester, []);
      expect(key('day-all-closed'), findsNothing);
      expect(find.text('Open from earlier days'), findsNothing); // a heading with nothing under it
      expect(find.text('5 older checks are still open'), findsOneWidget);
      expect(find.text('Tap a check to read its history.'), findsNothing);
      await stop(tester);

      t.hub.leftOpen = {};
      await pumpDayOn(tester, t);
      expect(key('day-all-closed'), findsOneWidget);
      expect(key('left-open-line'), findsNothing);
      await stop(tester);
    });

    testWidgets('Today adds up the checks of these days, and says how many are older', (tester) async {
      final t = await pumpToday(tester);
      expect(t.hub.requests, contains('GET /reports/today?recent=true'));
      expect(said(tester, 'today-open-due'), 'No checks are open from the last three days.');
      expect(find.text('5 older checks are still open'), findsOneWidget);
      await tester.tap(key('left-open-line'));
      await tester.pumpAndSettle();
      await tester.tap(key('left-open:w1'));
      await tester.pumpAndSettle();
      expect(find.byType(CheckHistoryScreen), findsOneWidget);
      await stop(tester);

      t.hub.leftOpen = null; // a hub older than that says nothing of them
      await pumpTodayOn(tester, t);
      expect(said(tester, 'today-open-due'), 'No check is open.');
      expect(key('left-open-line'), findsNothing);
      await stop(tester);
    });

    testWidgets('who may not read a check\'s history opens none from there', (tester) async {
      final t = await pumpToday(tester, holds: {'reports'});
      await tester.tap(key('left-open-line'));
      await tester.pumpAndSettle();
      expect(key('left-open:w1'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsNothing);
      await tester.tap(key('left-open:w1'));
      await tester.pumpAndSettle();
      expect(find.byType(LeftOpenScreen), findsOneWidget);
      expect(find.byType(CheckHistoryScreen), findsNothing);
      expect(t.hub.requests.where((asked) => asked.contains('/history')), isEmpty);
      await stop(tester);
    });

    testWidgets('on a small phone with large type the line is whole on both', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final pump in [pumpDayOn, pumpTodayOn]) {
        final t = await terminal(tester);
        t.hub
          ..leftOpen = many(31, 65)
          ..days = {'': quiet()}
          ..today = {'day': quiet()};
        tester.view.physicalSize = const Size(320, 568);
        await pump(tester, t);
        await tester.scrollUntilVisible(key('left-open-line'), 100, scrollable: find.byType(Scrollable).first);
        final line = tester.getRect(find.text('2,015 older checks are still open'));
        expect((line.left >= 0, line.right <= 320), (true, true));
        expect(tester.takeException(), isNull);
        await stop(tester);
      }
    });
  });

  group('elsewhere', () {
    testWidgets('the orders ahead are the recent ones too, and end with the same line', (tester) async {
      for (final days in [
        <Object>[],
        [
          {
            'day': '2026-12-28',
            'count': 1,
            'guests': 0,
            'unsent': 0,
            'total': '10.00',
            'paid': '0.00',
            'due': '10.00',
            'orders': [
              {'order_id': 'a1', 'order_no': 1, 'promised_ms': DateTime(2026, 12, 28, 18).millisecondsSinceEpoch},
            ],
          },
        ],
      ]) {
        final t = await terminal(tester);
        t.hub
          ..ahead = {'today': '2026-12-28', 'days': days}
          ..leftOpen = five();
        await pumpOrdersOn(tester, t);
        await openHome(tester, 'ahead');
        await tester.pumpAndSettle();
        expect(t.hub.requests, contains('GET /orders/ahead?recent=true'));
        expect(find.text('Orders ahead'), findsOneWidget);
        expect(find.text('5 older checks are still open'), findsOneWidget);
        await tester.tap(key('left-open-line'));
        await tester.pumpAndSettle();
        expect(find.byType(LeftOpenScreen), findsOneWidget);
        await stop(tester);
      }
    });

    test('the pickup board calls nobody whose order is of another day', () {
      final now = DateTime(2026, 12, 28, 18);
      Order order(String id, {DateTime? opened, DateTime? promised, String stage = 'ready'}) => readOrder({
        'order_id': id,
        'status': 'open',
        'opened_ms': ?opened?.millisecondsSinceEpoch,
        'fields': {
          'order_type': 'takeout',
          'order_no': 1,
          'customer_name': id,
          'stage': stage,
          'promised_at': ?promised?.millisecondsSinceEpoch,
        },
        'lines': {'L1': line('Egg Roll', fired: true)},
        'fired': {'': '2026-12-28T17:00:00'},
      });
      final board = boardOf([
        order('Tonight', opened: DateTime(2026, 12, 28, 17)),
        order('Lunch', opened: DateTime(2026, 12, 28, 11, 30), stage: 'new'),
        // yesterday's, and the small hours before the day began at four
        order('Yesterday', opened: DateTime(2026, 12, 27, 18)),
        order('Late', opened: DateTime(2026, 12, 28, 1, 30), stage: 'new'),
        // rung last week for tonight
        order('Catering', opened: DateTime(2026, 12, 21, 12), promised: DateTime(2026, 12, 28, 18, 10)),
        // a hub that does not say when an order was opened
        order('Unknown'),
      ], now);
      expect(board.ready.map((o) => o.name), ['Tonight', 'Catering', 'Unknown']);
      expect(board.made.map((o) => o.name), ['Lunch']);
    });
  });
}

/// The day so far with nothing rung yet, on the evening of Monday the 28th; [earlier] are still open from the days
/// before.
Map<String, dynamic> quiet([List<Map<String, dynamic>> earlier = const []]) => {
  'day': '2026-12-28',
  'today': true,
  'now_ms': DateTime(2026, 12, 28, 21).millisecondsSinceEpoch,
  'sales': const {},
  'money': const {},
  'earlier': earlier,
};

/// The day's report on a hub with [five] older checks.
Future<Terminal> pumpDay(WidgetTester tester, List<Map<String, dynamic>> earlier) async {
  final t = await terminal(tester);
  t.hub
    ..leftOpen = five()
    ..days = {'': quiet(earlier)};
  await pumpDayOn(tester, t);
  return t;
}

Future<void> pumpDayOn(WidgetTester tester, Terminal t) async {
  await tester.pumpWidget(
    MaterialApp(
      home: DayReportScreen(api: t.api, token: 'tok-admin', device: 't1', now: () => DateTime(2026, 12, 28, 21)),
    ),
  );
  await tester.pumpAndSettle();
}

/// Today on the same hub, for somebody who may do what is in [holds]; null for everything.
Future<Terminal> pumpToday(WidgetTester tester, {Set<String>? holds}) async {
  final t = await terminal(tester);
  t.hub
    ..leftOpen = five()
    ..today = {
      'now_ms': DateTime(2026, 12, 28, 21).millisecondsSinceEpoch,
      'day': quiet(),
      'open': {'count': 0, 'total': '0.00', 'due': '0.00'},
    };
  await pumpTodayOn(tester, t, holds: holds);
  return t;
}

Future<void> pumpTodayOn(WidgetTester tester, Terminal t, {Set<String>? holds}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: TodayScreen(api: t.api, token: 'tok-admin', holds: holds, device: 't1'),
    ),
  );
  await tester.pumpAndSettle();
}

/// The screen of the older checks, on a hub that has [older].
Future<Terminal> pumpLeft(
  WidgetTester tester,
  Map<String, List<Map<String, dynamic>>>? older, {
  Future<void> Function(String orderId)? onOpen,
}) async {
  final t = await terminal(tester);
  t.hub.leftOpen = older;
  await pumpLeftOn(tester, t, onOpen: onOpen);
  return t;
}

Future<void> pumpLeftOn(WidgetTester tester, Terminal t, {Future<void> Function(String orderId)? onOpen}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: LeftOpenScreen(api: t.api, device: 't1', onOpen: onOpen ?? (_) async {}),
    ),
  );
  await tester.pumpAndSettle();
}

/// The button under the list, and Mike's PIN.
Future<void> closeAll(WidgetTester tester) async {
  await tester.tap(key('left-open-close'));
  await tester.pumpAndSettle();
  await tester.enterText(key('approval-pin'), '9999'); // (the fourth digit sends it)
  await tester.pumpAndSettle();
}

/// A few frames, while something on the screen turns and never settles.
Future<void> step(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}
