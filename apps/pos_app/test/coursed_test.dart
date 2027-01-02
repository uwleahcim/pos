import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/check_order.dart';
import 'package:pos_app/coursing.dart';
import 'package:pos_app/line_ops.dart';
import 'package:pos_app/screens/menu_panel.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/photos.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'move_lines_test.dart' show header, inCheck;
import 'tabs_test.dart' show tab;
import 'voids_test.dart' show dataOf, gtc, rules;

/// Only a table's check is coursed. The owner, 2026-12-01: "no coursing for to go orders and tab orders.
/// Only for dinning in".
///
/// A to-go order and a bar tab offer no course anywhere: no chip over the menu, one heading on the check,
/// one way to fire (everything), and a dish rung in there carries no course. The hub keeps the same rule
/// for what it is sent (`pos.orders.coursed`, backend/tests/orders/test_coursed.py); these tests are about
/// the screens, and about a check that was open with courses on its dishes when the rule came.

const eggRoll = 'e:dinner:1:EGGROLL';

/// A to-go order whose dishes were rung in under courses, before the rule.
Map<String, dynamic> toGo(Map<String, dynamic> lines) => {
  'order_id': 'g1',
  'status': 'open',
  'fields': {'order_type': 'takeout', 'order_no': 14, 'customer_name': 'Lee', 'channel': 'phone', 'stage': 'new'},
  'lines': lines,
  'fired': <String, dynamic>{},
};

/// A dish of a check that has no seats.
Map<String, dynamic> dish(String item, {String? course, bool fired = false, double? rank, int qty = 1}) => {
  ...line(item, course: course, fired: fired, rank: rank),
  'qty': qty,
  'seat': null,
};

/// Linda's tab with two dishes not sent, each under a course from before the rule.
Map<String, dynamic> lindasTab() => tab(
  'b1',
  'Linda',
  lines: {
    'L1': dish('Tsingtao', course: 'drinks', rank: 1),
    'L2': dish('Chicken wings', course: '1', rank: 2),
  },
);

Order orderOf(Map<String, dynamic> json) => readOrder(json);

/// The order screen on [order] with Amy, a server, signed in, where servers void with a reason alone.
Future<Terminal> pumpCheck(WidgetTester tester, Map<String, dynamic> order, {Size size = const Size(1100, 800)}) async {
  final t = await terminal(tester);
  tester.view.physicalSize = size;
  t.session.staff = const Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');
  t.hub.voids = {...rules, 'approval': 'none'};
  t.hub.orders.add(order);
  await tester.pumpWidget(
    MaterialApp(
      home: OrderScreen(
        api: t.api,
        outbox: t.outbox,
        photos: t.photos,
        orderId: order['order_id'] as String,
        session: t.session,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

Future<void> ring(WidgetTester tester) async {
  if (find.byKey(const ValueKey(eggRoll)).evaluate().isEmpty) {
    await tester.tap(find.byKey(const ValueKey('s:dinner/apps')));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.byKey(const ValueKey(eggRoll)));
  await tester.pumpAndSettle();
}

/// The headings of the check, top to bottom, by what each says.
List<String> headings(Order order, {Coursing coursing = Coursing.defaults, bool? coursed}) => [
  for (final row in checkRows(order, coursing, coursed: coursed))
    if (row is CourseRow) row.name,
];

void main() {
  group('which checks are coursed', () {
    test('a table\'s, and no other: the hub\'s rule, known to a screen before the hub answers', () {
      expect(orderOf(table('o1', {})).isCoursed, isTrue);
      expect(orderOf(toGo({})).isCoursed, isFalse);
      expect(orderOf(tab('b1', 'Linda')).isCoursed, isFalse);
      final delivery = toGo({});
      (delivery['fields'] as Map)['order_type'] = 'delivery';
      expect(orderOf(delivery).isCoursed, isFalse);
      // a tab that sat down is its table's check
      final sat = tab('b1', 'Linda');
      (sat['fields'] as Map)['table'] = 'A5';
      expect(orderOf(sat).isCoursed, isTrue);
      // a to-go order never is, whatever else it carries
      final odd = toGo({});
      (odd['fields'] as Map)['table'] = 'A5';
      expect(orderOf(odd).isCoursed, isFalse);
      // a check nothing is known of yet says nothing: the order screen asks whoever opened it
      expect(const Order.empty('new').isCoursed, isFalse);
    });

    test('no courses at all is what such a check is rung in by', () {
      expect((Coursing.none.enabled, Coursing.none.defaultCourse), (false, null));
      expect(Coursing.none.active, isEmpty);
    });
  });

  group('the rows of a check that is not coursed', () {
    test('one heading, "Items", over every dish in its place, whatever course a dish still carries', () {
      for (final check in [toGo, (Map<String, dynamic> lines) => tab('b1', 'Linda', lines: lines)]) {
        final order = orderOf(
          check({
            'L1': dish('Walnut shrimp', course: '2', rank: 3),
            'L2': dish('Hot tea', course: 'drinks', rank: 1, fired: true),
            'L3': dish('Egg roll', rank: 2),
          }),
        );
        final rows = checkRows(order, Coursing.defaults);
        expect([for (final row in rows) row.rowId], ['course:', 'line:L2', 'line:L3', 'line:L1']);
        expect(headings(order), ['Items']);
        // every dish says the one group it is listed under, so a drag anywhere on the check is within it
        expect({for (final row in rows.whereType<LineRow>()) row.course}, {''});
      }
    });

    test('with nothing on it there is no heading either, as with coursing off', () {
      expect(checkRows(orderOf(toGo({})), Coursing.defaults), isEmpty);
      expect(checkRows(orderOf(tab('b1', 'Linda')), Coursing.defaults), isEmpty);
    });

    test('a table\'s check lists its courses as before, and a tab that sat down lists them too', () {
      final lines = {'L1': dish('Tsingtao', rank: 1, fired: true), 'L2': line('Walnut shrimp', course: '2', rank: 2)};
      expect(headings(orderOf(table('o1', lines))), ['Drinks', 'Appetizers', 'Entrees', 'Dessert', 'No course']);
      final sat = tab('b1', 'Linda', lines: lines);
      (sat['fields'] as Map)['table'] = 'A5';
      // what was rung in at the bar carries no course: it stands under "No course" until it is dragged
      expect(headings(orderOf(sat)), ['Drinks', 'Appetizers', 'Entrees', 'Dessert', 'No course']);
    });

    test('the screen can say what kind of check it is before the check says so itself', () {
      final unread = Order(
        orderId: 'b1',
        status: 'open',
        fields: const {},
        lines: [Line.fromJson('L1', dish('Tsingtao', course: 'drinks', rank: 1))],
        fired: const {},
      );
      expect(headings(unread, coursed: true), ['Drinks', 'Appetizers', 'Entrees', 'Dessert']);
      expect(headings(unread, coursed: false), ['Items']);
    });
  });

  group('the operations a check that is not coursed sends', () {
    const sent = Line(lineId: 'L1', item: 'Wings', qty: 3, status: 'active', fired: true, course: '1');

    test('one more of a sent dish is a new line with no course', () {
      final more = qtyChange(sent, 4, newId: () => 'L9', coursed: false);
      expect(more.ops.single.$1, 'add_line');
      expect(more.ops.single.$2, {'line_id': 'L9', 'item': 'Wings', 'qty': 1, 'more_of': 'L1'});
    });

    test('fewer of a sent dish: the rest goes with a fire of everything, and carries no course', () {
      final fewer = qtyChange(sent, 2, newId: () => 'L9', coursed: false);
      expect(fewer.ops.map((op) => op.$1), ['void_line', 'add_line', 'fire']);
      expect(fewer.ops[1].$2, {'line_id': 'L9', 'item': 'Wings', 'qty': 2, 'replaces': 'L1'});
      expect(fewer.ops[2].$2, {'course': '*'});
      // (a table's check still sends the rest with its course)
      final table = qtyChange(sent, 2, newId: () => 'L9');
      expect(table.ops[1].$2['course'], '1');
      expect(table.ops[2].$2, {'course': '1'});
    });

    test('a dish dragged on the check takes its place and nothing else, whatever course it still carries', () {
      final order = orderOf(
        tab(
          'b1',
          'Linda',
          lines: {
            'L1': dish('Tsingtao', course: 'drinks', rank: 1),
            'L2': dish('Chicken wings', course: '1', rank: 2),
            'L3': dish('Fried rice', rank: 3),
          },
        ),
      );
      // 0 [Items] 1 Tsingtao 2 Chicken wings 3 Fried rice
      final drop = dropOf(checkRows(order, Coursing.defaults), held: 'L3', at: 1);
      final ops = dropOps(drop, bagged: false, coursed: false);
      expect(ops, isNotEmpty);
      for (final (kind, data) in ops) {
        expect(kind, 'set_line');
        expect(data.keys.toSet(), {'line_id', 'rank'});
      }
      expect(ops.first.$2['line_id'], 'L3');
    });
  });

  group('a bar tab', () {
    testWidgets('offers no course over the menu, lists one heading, and rings a dish in with none', (tester) async {
      final t = await pumpCheck(tester, lindasTab());
      expect(find.text('Course  '), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing); // no course chip, and a tab has no seats
      expect(find.byKey(const ValueKey('seat-tab')), findsOneWidget); // the way to a table stays
      expect(find.descendant(of: header(''), matching: find.text('Items')), findsOneWidget);
      for (final id in const ['drinks', '1', '2', '3']) {
        expect(header(id), findsNothing, reason: 'the heading of "$id"');
      }
      expect(find.text('No course'), findsNothing);
      // the dishes stand in their place, the beer first
      expect(tester.getTopLeft(inCheck('Tsingtao')).dy, lessThan(tester.getTopLeft(inCheck('Chicken wings')).dy));

      await ring(tester);
      final added = t.hub.opsFor('b1').single;
      expect(added['kind'], 'add_line');
      expect(dataOf(added).containsKey('course'), isFalse);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('fires everything: the Fire button counts the dishes and offers no course', (tester) async {
      final t = await pumpCheck(tester, lindasTab());
      expect(find.text('Fire (2 to send)'), findsOneWidget); // not "2 held": no course holds a dish back here
      await tester.tap(find.byTooltip('Fire'));
      await tester.pumpAndSettle();
      expect(find.text('Fire Drinks'), findsNothing);
      expect(find.text('Fire Appetizers'), findsNothing);
      expect(find.text('Fire everything'), findsOneWidget);
      expect(find.text('Fire everything and leave'), findsOneWidget);
      // each row begins with its sign, so their words begin at one edge
      expect(
        tester.getTopLeft(find.text('Fire everything')).dx,
        tester.getTopLeft(find.text('Fire everything and leave')).dx,
      );
      await tester.tap(find.text('Fire everything'));
      await tester.pumpAndSettle();
      expect(dataOf(t.hub.opsFor('b1').single)['course'], '*');
      await stop(tester);
    });

    testWidgets('fewer of a sent dish goes back to the kitchen with a fire of everything', (tester) async {
      final t = await pumpCheck(
        tester,
        tab('b1', 'Linda', lines: {'L1': dish('Chicken wings', course: '1', fired: true, rank: 1, qty: 3)}),
      );
      await tester.tap(find.byKey(const ValueKey('bin-L1')));
      await tester.pumpAndSettle();
      expect(find.text('Void Chicken wings and send 2 again?'), findsOneWidget);
      await tester.tap(find.text('Rung in wrong'));
      await tester.pumpAndSettle();
      final ops = t.hub.opsFor('b1');
      expect(ops.map((op) => op['kind']), ['void_line', 'add_line', 'fire']);
      expect((dataOf(ops[1])['qty'], dataOf(ops[1])['replaces']), (2, 'L1'));
      expect(dataOf(ops[1]).containsKey('course'), isFalse);
      expect(dataOf(ops[2])['course'], '*');
      await stop(tester);
    });

    testWidgets('on a phone too: no course chip on the Menu tab, one heading on the Check tab', (tester) async {
      await pumpCheck(tester, lindasTab(), size: const Size(390, 844));
      expect(find.text('Course  '), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Appetizers'), findsNothing);
      await tester.tap(theCheckTab);
      await tester.pumpAndSettle();
      expect(find.descendant(of: header(''), matching: find.text('Items')), findsOneWidget);
      expect(header('1'), findsNothing);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('that sat down is its table\'s check: the courses are offered, and a dish goes to one', (tester) async {
      final sat = tab('b1', 'Linda', lines: {'L1': dish('Tsingtao', fired: true, rank: 1)});
      (sat['fields'] as Map)
        ..['table'] = 'A5'
        ..['guests'] = 2;
      final t = await pumpCheck(tester, sat);
      expect(find.text('Course  '), findsOneWidget);
      expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Appetizers')).selected, isTrue);
      // the beer from the bar carries no course
      expect(find.descendant(of: header(''), matching: find.text('No course')), findsOneWidget);
      expect(tester.getTopLeft(header('')).dy, lessThan(tester.getTopLeft(inCheck('Tsingtao')).dy));
      await ring(tester);
      expect(dataOf(t.hub.opsFor('b1').single)['course'], '1');
      await stop(tester);
    });
  });

  group('a to-go order', () {
    testWidgets('offers no course, lists one heading, and rings a dish in with none', (tester) async {
      final t = await pumpCheck(
        tester,
        toGo({'L1': dish('Pot stickers', course: '1', rank: 1), 'L2': dish('Walnut shrimp', course: '2', rank: 2)}),
      );
      expect(find.text('Course  '), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Appetizers'), findsNothing);
      expect(find.descendant(of: header(''), matching: find.text('Items')), findsOneWidget);
      expect(header('1'), findsNothing);
      expect(header('2'), findsNothing);
      await ring(tester);
      final added = t.hub.opsFor('g1').single;
      expect(dataOf(added).containsKey('course'), isFalse);
      await stop(tester);
    });

    testWidgets('a sent dish that is changed goes back with a fire of everything, and with no course', (tester) async {
      final t = await pumpCheck(tester, toGo({'L1': gtc()..remove('seat')}));
      await tester.tap(find.text("General Tso's Chicken (Quart)").last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('choice:rice:white@0')));
      await tester.pump(const Duration(milliseconds: 200)); // the sheet prices the dish as it changes
      await tester.pumpAndSettle();
      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      final ops = t.hub.opsFor('g1');
      expect(ops.map((op) => op['kind']), ['void_line', 'add_line', 'fire']);
      expect(dataOf(ops[1]).containsKey('course'), isFalse); // the dish it replaces was rung in under Entrees
      expect(dataOf(ops[2])['course'], '*');
      await stop(tester);
    });
  });

  group('what the list knows of a check, as the check opens', () {
    /// The list of checks on a hub that takes [wait] to read a check, with [order] on it.
    Future<Terminal> pumpList(WidgetTester tester, Map<String, dynamic> order, Duration wait) async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(
        device: 't1',
        endpoints: ['http://hub:8000'],
        prefs: await SharedPreferences.getInstance(),
      );
      final hub = Hub()..orders.add(order);
      final slow = MockClient((request) async {
        if (request.method == 'GET' && request.url.path == '/orders/${order['order_id']}') {
          await Future<void>.delayed(wait);
        }
        return hub.handle(request);
      });
      final api = PosApi(settings, client: slow);
      final session = Session(api)..staff = const Staff(staffId: 's3', name: 'Mike', role: 'manager', method: 'pin');
      final outbox = Outbox(api, settings, store: MemoryStore());
      final photos = PhotoQueue(api, settings, NoCamera(), session, store: MemoryStore());
      tester.view
        ..physicalSize = const Size(1100, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final t = Terminal(hub, api, outbox, photos, session, settings);
      await pumpOrdersOn(tester, t);
      return t;
    }

    /// How tall the bar over the menu is: the seats, the courses, or what a tab and a to-go order have there.
    double barHeight(WidgetTester tester) {
      final panel = find.byType(MenuPanel);
      final column = find.ancestor(of: panel, matching: find.byType(Column)).first;
      return tester.getSize(column).height - tester.getSize(panel).height;
    }

    /// Opens the check listed as [title] and watches the bar over the menu frame by frame, until the check
    /// is read and for a while after: whether each frame offered the courses, every height the bar had, and
    /// whether each frame offered the seats (only a table's check has them: seated_test.dart).
    Future<(Set<bool>, Set<double>, Set<bool>)> watch(WidgetTester tester, String title) async {
      await tester.tap(find.text(title));
      final offered = <bool>{};
      final heights = <double>{};
      final seats = <bool>{};
      void look() {
        offered.add(find.text('Course  ').evaluate().isNotEmpty);
        heights.add(barHeight(tester));
        seats.add(find.text('Seat  ').evaluate().isNotEmpty || find.byTooltip('Add a seat').evaluate().isNotEmpty);
      }

      for (var frame = 0; frame < 60; frame++) {
        await tester.pump(const Duration(milliseconds: 20));
        if (find.byType(MenuPanel).evaluate().isNotEmpty) look();
      }
      await tester.pumpAndSettle();
      look();
      return (offered, heights, seats);
    }

    testWidgets('a tab opened from the list never offers the courses or a seat, not while its read is on its way', (
      tester,
    ) async {
      // (a tablet gives the courses a line of their own under the seats: a tab that offered them until its
      // read came would drop that line a moment after it opened)
      await pumpList(tester, lindasTab(), const Duration(milliseconds: 400));
      final (offered, heights, seats) = await watch(tester, 'Linda · tab');
      expect(find.byKey(const ValueKey('seat-tab')), findsOneWidget); // it was read
      expect(offered, {false});
      expect(seats, {false}); // nor the seats, which a tab has none of: the bar keeps their room, empty
      expect(heights, hasLength(1), reason: '$heights');
      await stop(tester);
    });

    testWidgets('a to-go order opened from the list never offers them either', (tester) async {
      await pumpList(
        tester,
        toGo({'L1': dish('Pot stickers', course: '1', rank: 1)}),
        const Duration(milliseconds: 400),
      );
      final (offered, _, seats) = await watch(tester, 'Lee · phone');
      expect(offered, {false});
      expect(seats, {false});
      await stop(tester);
    });

    testWidgets('a table opened from the list has its courses from the first frame, and its bar keeps its height', (
      tester,
    ) async {
      await pumpList(tester, table('o1', {'L1': line('Egg roll', course: '1')}), const Duration(milliseconds: 400));
      final (offered, heights, seats) = await watch(tester, 'Table A1');
      expect(offered, {true});
      expect(seats, {true});
      expect(heights, hasLength(1), reason: '$heights');
      await stop(tester);
    });
  });
}
