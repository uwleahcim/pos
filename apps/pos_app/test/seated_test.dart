import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/screens/split_screen.dart';

import 'coursed_test.dart' show dish, lindasTab, orderOf, pumpCheck, ring, toGo;
import 'hub.dart';
import 'tabs_test.dart' show tab;
import 'voids_test.dart' show dataOf;

/// Only a table's check has seats. The owner, 2026-12-01, of the rule that only a table's check is coursed
/// (coursed_test.dart): "This also applies to seats (i.e. no seats for to go and bar tab)".
///
/// A to-go order and a bar tab offer no seat anywhere and no dish of theirs says one: not "table" under how
/// many, not a seat it still carries, not By seat where the check is split. A to-go order keeps its bags,
/// which stand where a table has seats (bags_test.dart). The hub keeps the same rule for what a tab is sent
/// (`pos.orders.seated`, backend/tests/orders/test_seated.py); these tests are about the screens, and
/// about a tab whose dish carries a seat from before the rule.

/// What stands in the box of how many of the dish [lineId]: the number, and under it where the dish is.
List<String?> boxOf(WidgetTester tester, String lineId) => [
  for (final text in tester.widgetList<Text>(
    find.descendant(of: find.byKey(ValueKey('qty-$lineId')), matching: find.byType(Text)),
  ))
    text.data,
];

/// Linda's tab with a beer on no seat and wings that carry seat 2, from before the rule.
Map<String, dynamic> tabWithASeat() => tab(
  'b1',
  'Linda',
  lines: {
    'L1': dish('Tsingtao', rank: 1),
    'L2': {...dish('Chicken wings', rank: 2), 'seat': 2},
  },
);

void main() {
  group('which checks have seats', () {
    test('a table\'s, and no other: the hub\'s rule, known to a screen before the hub answers', () {
      expect(orderOf(table('o1', {})).hasSeats, isTrue);
      expect(orderOf(lindasTab()).hasSeats, isFalse);
      expect(orderOf(toGo({})).hasSeats, isFalse);
      // a tab that sat down is its table's check
      final sat = lindasTab();
      (sat['fields'] as Map)['table'] = 'A5';
      expect(orderOf(sat).hasSeats, isTrue);
      // they are the checks that are coursed: one question, asked once
      for (final order in [orderOf(table('o1', {})), orderOf(lindasTab()), orderOf(toGo({})), orderOf(sat)]) {
        expect(order.hasSeats, order.isCoursed);
      }
    });
  });

  group('a bar tab', () {
    testWidgets('offers no seat, and no dish of it says one, not one it still carries', (tester) async {
      final t = await pumpCheck(tester, tabWithASeat());
      expect(find.text('Seat  '), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.byTooltip('Add a seat'), findsNothing);
      expect(find.byKey(const ValueKey('seat-tab')), findsOneWidget); // the way to a table stays
      // how many stands alone in its box: no "table" under it, and no seat
      expect(boxOf(tester, 'L1'), ['1×']);
      expect(boxOf(tester, 'L2'), ['1×']);
      expect(find.text('table'), findsNothing);
      expect(find.textContaining('seat '), findsNothing);
      // an allergy is the tab's: nothing says it could be a seat's
      expect(find.byTooltip('Note an allergy'), findsOneWidget);
      expect(find.byTooltip('Note an allergy for the table or a seat'), findsNothing);

      await ring(tester);
      final added = t.hub.opsFor('b1').single;
      expect(added['kind'], 'add_line');
      expect(dataOf(added).containsKey('seat'), isFalse);
      expect(boxOf(tester, dataOf(added)['line_id'] as String), ['1×']);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('on a phone too: the Check tab says no seat', (tester) async {
      await pumpCheck(tester, tabWithASeat(), size: const Size(390, 844));
      expect(find.text('Seat  '), findsNothing);
      await tester.tap(find.textContaining('Check'));
      await tester.pumpAndSettle();
      expect(boxOf(tester, 'L1'), ['1×']);
      expect(boxOf(tester, 'L2'), ['1×']);
      expect(find.text('table'), findsNothing);
      expect(find.textContaining('seat '), findsNothing);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('that sat down has its table\'s seats: they are offered, and a dish is rung in on one', (tester) async {
      final sat = tabWithASeat();
      (sat['fields'] as Map)
        ..['table'] = 'A5'
        ..['guests'] = 2;
      final t = await pumpCheck(tester, sat);
      expect(find.text('Seat  '), findsOneWidget);
      expect(find.byKey(const ValueKey('seat-tab')), findsNothing);
      // what was rung in at the bar is the table's, and the dish that carries a seat is on it
      expect(boxOf(tester, 'L1'), ['1×', 'table']);
      expect(boxOf(tester, 'L2'), ['1×', 'seat 2']);
      await tester.tap(find.widgetWithText(ChoiceChip, '1'));
      await tester.pumpAndSettle();
      await ring(tester);
      expect(dataOf(t.hub.opsFor('b1').single)['seat'], 1);
      await stop(tester);
    });
  });

  group('a to-go order', () {
    testWidgets('offers no seat, and no dish of it says "table"', (tester) async {
      final t = await pumpCheck(tester, toGo({'L1': dish('Pot stickers', rank: 1)}));
      expect(find.text('Seat  '), findsNothing);
      expect(find.byTooltip('Add a seat'), findsNothing);
      expect(boxOf(tester, 'L1'), ['1×']);
      expect(find.text('table'), findsNothing);
      expect(find.textContaining('seat '), findsNothing);
      expect(find.byTooltip('Note an allergy for the table or a seat'), findsNothing);

      await ring(tester);
      final added = t.hub.opsFor('g1').single;
      expect(dataOf(added).containsKey('seat'), isFalse); // in no bag: nobody put this order in bags
      expect(boxOf(tester, dataOf(added)['line_id'] as String), ['1×']);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('a dish that was in a bag still says its bag: a bag is no seat', (tester) async {
      // voided out of bag 2, on an order that is in no bags any more
      await pumpCheck(
        tester,
        toGo({
          'L1': dish('Pot stickers', rank: 1),
          'L2': {...dish('Egg roll', rank: 2), 'seat': 2, 'status': 'void', 'fired': true},
        }),
      );
      expect(boxOf(tester, 'L1'), ['1×']);
      expect(find.text('bag 2'), findsOneWidget);
      expect(find.textContaining('seat '), findsNothing);
      await stop(tester);
    });
  });

  group('splitting the check', () {
    Order tabOf({int? seat}) => Order(
      orderId: 'b1',
      status: 'open',
      fields: const {'order_type': 'dine_in', 'tab': true, 'customer_name': 'Linda'},
      lines: [
        Line(lineId: 'L1', item: 'Tsingtao', qty: 1, seat: seat, status: 'active'),
        const Line(lineId: 'L2', item: 'Chicken wings', qty: 1, status: 'active'),
      ],
      fired: const {},
    );

    Future<void> pumpSplit(WidgetTester tester, Order order) async {
      tester.view
        ..physicalSize = const Size(390, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: SplitScreen(
            changes: ChangeNotifier(),
            read: () => SplitView(order: order, check: null, billing: false),
            onOps: (ops) async {},
            onBill: (check) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a tab is not split by seat, and nothing says to ring dishes in on seats', (tester) async {
      await pumpSplit(tester, tabOf());
      expect(find.byKey(const ValueKey('split-by-seat')), findsNothing);
      expect(find.byKey(const ValueKey('split-evenly')), findsOneWidget);
      expect(find.byKey(const ValueKey('split-one')), findsOneWidget);
      expect(find.textContaining('By seat needs'), findsNothing);
      expect(find.textContaining('Tap dishes to pick them'), findsOneWidget);
      expect(find.text('The tab'), findsOneWidget);
      expect(find.textContaining('The table'), findsNothing);
    });

    testWidgets('not for a dish that carries a seat either, and the dish says none', (tester) async {
      await pumpSplit(tester, tabOf(seat: 2));
      expect(find.byKey(const ValueKey('split-by-seat')), findsNothing);
      expect(find.textContaining('seat 2'), findsNothing);
    });

    testWidgets('a tab that sat down is split by seat like any table', (tester) async {
      final sat = tabOf(seat: 2);
      await pumpSplit(
        tester,
        Order(
          orderId: sat.orderId,
          status: sat.status,
          fields: {...sat.fields, 'table': 'A5'},
          lines: sat.lines,
          fired: sat.fired,
        ),
      );
      expect(find.byKey(const ValueKey('split-by-seat')), findsOneWidget);
      expect(find.textContaining('seat 2'), findsOneWidget);
      expect(find.text('The table'), findsOneWidget);
    });
  });
}
