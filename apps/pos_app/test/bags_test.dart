import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/bags.dart';
import 'package:pos_app/check_order.dart';
import 'package:pos_app/kitchen_screen.dart';
import 'package:pos_app/line_ops.dart';
import 'package:pos_app/local_order.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/screens/bag_labels_dialog.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/session.dart';

import 'catering_test.dart' show platters;
import 'check_history_test.dart' as history show words;
import 'hub.dart';
import 'kitchen_screen_test.dart' as kitchen show dish, pumpScreen, ticket, words;
import 'move_lines_test.dart' show dragRow, dropBefore, inCheck, rowOf;
import 'split_test.dart' as split show dish, hubCheck, key, pumpSplit, row, tap;

/// The bags of a to-go order (docs/bags.md). The owner, 2026-11-29: "sometimes people want to place an order
/// but want multiple bags since they might go to different places"; "I wouldn't consider it two separate
/// orders"; "its more like assigning orders to coursing or people"; "allow optional labeling of bag with
/// like name".
///
/// So a to-go order's bar has **Bags**. Tapped, the order has Bag 1 and Bag 2 and a chip for each: the dish
/// rung in next goes in the bag that is picked, the way a table's dish goes on the seat that is picked. The
/// check lists the dishes under a heading for each bag, a dish dragged under another heading changes bags,
/// a heading tapped picks its bag as its chip does (the owner, 2026-11-30: "Clicking on the banner for the
/// bag or course or seat selects the respective seat"), and the pencil on a heading asks what the bag is
/// called. It is one order all through: one number, one total,
/// one payment. The hub prints the bags on the tickets (backend/tests/printing/test_bags.py); these tests
/// are about what the screen shows and sends.

const eggRoll = 'e:dinner:1:EGGROLL';
const springRoll = 'e:dinner:2:SPRINGROLL';

Finder key(String name) => find.byKey(ValueKey(name));
Finder chip(int bag) => key('bag-chip:$bag');
Finder heading(int bag) => key('bag-row:$bag');

/// The pencil on a bag's heading, which asks what the bag is called.
Finder pencil(int bag) => key('name-bag:$bag');

/// Whether a bag's heading on the check is filled in as the one the next dish goes under.
bool marked(int bag) => key('picked-bag:$bag').evaluate().isNotEmpty;

/// A line of a to-go order: in [bag], or in none.
Map<String, dynamic> toGoLine(String item, {int? bag, bool fired = false, double? rank}) =>
    line(item, fired: fired, rank: rank)..['seat'] = bag;

/// Linda's phone order for pickup, with these lines.
Map<String, dynamic> linda(Map<String, dynamic> lines, {Map<String, String>? names, String status = 'open'}) => {
  'order_id': 'o1',
  'status': status,
  'fields': {
    'order_type': 'takeout',
    'order_no': 14,
    'customer_name': 'Linda',
    'phone': '781 555 0144',
    'channel': 'phone',
    'bag_names': ?names,
  },
  'lines': lines,
  'fired': <String, dynamic>{},
};

/// Amy at Linda's order, on a hub that knows of bags unless it is an [older] one. A phone shows the menu and
/// keeps the check behind its button.
Future<Terminal> pumpToGo(
  WidgetTester tester,
  Map<String, dynamic> order, {
  bool older = false,
  Size size = const Size(1100, 800),
}) async {
  final t = await terminal(tester);
  tester.view.physicalSize = size;
  t.session.staff = const Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');
  // the hub's check names the order's own dishes
  t.hub.check = {
    ...platters(),
    'lines': [
      for (final MapEntry(:key, :value) in (order['lines'] as Map).entries)
        {'line_id': key, 'name': (value as Map)['item'], 'qty': 1, 'total': '5.00'},
    ],
    if (!older) 'bags': true,
  };
  t.hub.orders.add(order);
  await tester.pumpWidget(
    MaterialApp(
      home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// A dish from the menu's appetizers.
Future<void> ring(WidgetTester tester, String entry) async {
  if (key(entry).evaluate().isEmpty) await tap(tester, key('s:dinner/apps'));
  await tap(tester, key(entry));
}

/// What was sent for the order, each as its kind and what it says.
List<(String, Map<String, dynamic>)> sent(Terminal t) => [
  for (final op in t.hub.opsFor('o1')) (op['kind'] as String, (op['data'] as Map).cast<String, dynamic>()),
];

List<String> kinds(Terminal t) => [for (final (kind, _) in sent(t)) kind];
Map<String, dynamic> last(Terminal t) => sent(t).last.$2;

bool picked(WidgetTester tester, int bag) => tester.widget<ChoiceChip>(chip(bag)).selected;

Line l(String id, String item, {int? bag, double rank = 0, bool fired = false, String status = 'active'}) =>
    Line(lineId: id, item: item, qty: 1, status: status, seat: bag, rank: rank, fired: fired);

Order toGo(List<Line> lines, {Object? names, Map<String, dynamic> more = const {}}) => Order(
  orderId: 'o1',
  status: 'open',
  fields: {'order_type': 'takeout', 'order_no': 14, 'bag_names': ?names, ...more},
  lines: lines,
  fired: const {},
);

void main() {
  group('the bags of an order', () {
    test('a to-go dish with a number is in that bag; a table dish is on a seat', () {
      final order = toGo([
        l('L1', 'Egg roll', bag: 1),
        l('L2', 'Duck', bag: 3),
        l('L3', 'Soup'),
        l('L4', 'Tea', bag: 5, status: 'removed'),
      ]);
      expect(takesBags(order), isTrue);
      expect(bagsOn(order), 3); // a dish taken off holds no bag
      expect(bagsPacked(order), 3);
      expect([for (var bag = 1; bag <= 3; bag++) dishesIn(order, bag)], [1, 0, 1]);
      final table = Order(
        orderId: 'o2',
        status: 'open',
        fields: const {'table': '5', 'order_type': 'dine_in'},
        lines: [l('L1', 'Duck', bag: 2)],
        fired: const {},
      );
      expect((takesBags(table), bagsOn(table), bagsPacked(table)), (false, 0, 0));
      // a bar tab's dish is on no seat yet, and never in a bag
      final tab = Order(
        orderId: 'o3',
        status: 'open',
        fields: const {'tab': true, 'order_type': 'dine_in'},
        lines: [l('L1', 'Beer', bag: 2)],
        fired: const {},
      );
      expect((takesBags(tab), bagsOn(tab)), (false, 0));
    });

    test('a name keeps its bag open with nothing in it, and the labels count the bags with dishes', () {
      final order = toGo([l('L1', 'Egg roll', bag: 1)], names: {'3': 'Office'});
      expect((bagsOn(order), bagsPacked(order)), (3, 1));
    });

    test('names are read the way the hub reads them: one thing unreadable is no names', () {
      expect(
        bagNamesOf({
          'bag_names': {'2': ' Office  desk ', '1': 'Mom', '3': '', '4': null},
        }),
        {2: 'Office desk', 1: 'Mom'},
      );
      for (final bad in <Object?>[
        'Mom',
        ['Mom'],
        {'0': 'x'},
        {'x': 'Mom'},
        {'${bagsMost + 1}': 'x'},
        {'1': 5},
        {'1': 'x' * (bagNameMax + 1)},
      ]) {
        expect(bagNamesOf({'bag_names': bad}), isEmpty, reason: '$bad');
      }
      expect(bagNamesOf(const {}), isEmpty);
      expect(
        bagNamesOf({
          'bag_names': {'1': 'x' * bagNameMax},
        }),
        hasLength(1),
      );
    });

    test('names are kept by number in words, lowest first, and none takes the field off', () {
      expect(bagNamesToField({2: 'Office', 1: 'Mom'}), {'1': 'Mom', '2': 'Office'});
      expect(bagNamesToField({2: 'Office', 1: 'Mom'})!.keys, ['1', '2']);
      expect(bagNamesToField(const {}), isNull);
    });

    test('a bag says its number, and its name when it has one', () {
      expect(bagLabel(2, const {}), 'Bag 2');
      expect(bagLabel(2, const {2: 'Office'}), 'Bag 2 · Office');
    });
  });

  group('the check listed by bag', () {
    final order = toGo([
      l('L1', 'Duck', bag: 2, rank: 2),
      l('L2', 'Egg roll', bag: 1, rank: 1, fired: true),
      l('L3', 'Soup', bag: 2, rank: 1),
    ]);

    test('a heading for every bag, empty or not, and the dishes under each by rank', () {
      expect(bagRows(order, bags: 3, names: const {2: 'Office'}).map(rowOf), [
        '[Bag 1 fired]',
        'Egg roll',
        '[Bag 2 · Office held]',
        'Soup',
        'Duck',
        '[Bag 3]',
      ]);
    });

    test('the dishes in no bag come last under Any bag, and only when there are some', () {
      final loose = toGo([l('L1', 'Duck', bag: 1), l('L2', 'Soda')]);
      expect(bagRows(loose, bags: 2).map(rowOf), ['[Bag 1 held]', 'Duck', '[Bag 2]', '[Any bag held]', 'Soda']);
      expect(bagRows(order, bags: 2).map(rowOf), isNot(contains(startsWith('[Any bag'))));
    });

    test('a heading is known by its bag, and says which bag a dish let go under it is in', () {
      final rows = bagRows(toGo([l('L1', 'Duck', bag: 1, rank: 1), l('L2', 'Soda', rank: 2)]), bags: 2);
      expect(rows.map((r) => r.rowId), ['bag:1', 'line:L1', 'bag:2', 'bag:0', 'line:L2']);
      // the duck let go under Bag 2 (among the rows that stay: [Bag 1] [Bag 2] | [Any bag] Soda)
      final drop = dropOf(rows, held: 'L1', at: 2);
      expect((drop.course, int.tryParse(drop.course ?? '')), ('2', 2));
      // and under Any bag: in no bag
      expect(dropOf(rows, held: 'L1', at: 4).course, isNull);
    });

    test('a dish that changes bags says its bag and its place; within its bag only its place', () {
      final duck = l('L1', 'Duck', bag: 1, rank: 1, fired: true);
      final other = bagChange(duck, bag: 2, rank: 3);
      expect(other.ops.single.$1, 'set_line');
      expect(other.ops.single.$2, {'line_id': 'L1', 'seat': 2, 'rank': 3.0});
      expect(other.voidsFired, isFalse); // sent or not: the kitchen keeps it as it went
      expect(bagChange(duck, bag: null, rank: 3).ops.single.$2, {'line_id': 'L1', 'seat': null, 'rank': 3.0});
      expect(bagChange(duck, bag: 1, rank: 4).ops.single.$2, {'line_id': 'L1', 'rank': 4.0});
      expect(bagChange(duck, bag: 1, rank: 1).isEmpty, isTrue);
      expect(bagChange(l('L9', 'Gone', bag: 1, status: 'void'), bag: 2, rank: 1).isEmpty, isTrue);
    });

    test('a dish taken out of its bag shows in none before the hub answers', () {
      final before = toGo([l('L1', 'Duck', bag: 1)]);
      final after = withLocalOps(before, [
        {
          'kind': 'set_line',
          'data': {'line_id': 'L1', 'seat': null},
        },
      ]);
      expect(after.lines.single.seat, isNull);
      final moved = withLocalOps(before, [
        {
          'kind': 'set_line',
          'data': {'line_id': 'L1', 'seat': 2, 'rank': 5.0},
        },
      ]);
      expect((moved.lines.single.seat, moved.lines.single.rank), (2, 5.0));
      // a change that says nothing of the bag leaves it
      final kept = withLocalOps(before, [
        {
          'kind': 'set_line',
          'data': {'line_id': 'L1', 'rank': 5.0},
        },
      ]);
      expect(kept.lines.single.seat, 1);
    });

    test('the hub says whether it knows of bags', () {
      expect(Check.fromJson({...platters(), 'bags': true}).bags, isTrue);
      expect(Check.fromJson(platters()).bags, isFalse);
    });
  });

  group('on the order', () {
    testWidgets('a to-go order has Bags on its bar; an older hub, a table and a closed order have none', (
      tester,
    ) async {
      await pumpToGo(tester, linda({'L1': toGoLine('Egg roll')}));
      expect(key('bags-chip'), findsOneWidget);
      expect(find.text('Bags'), findsOneWidget);
      // one order in no bags: the check as it always was
      expect(key('course-row:'), findsOneWidget);
      expect(heading(1), findsNothing);
      await stop(tester);

      await pumpToGo(tester, linda({'L1': toGoLine('Egg roll')}), older: true);
      expect(key('bags-chip'), findsNothing);
      await stop(tester);

      await pumpToGo(tester, table('o1', {'L1': line('Egg roll')}));
      expect(key('bags-chip'), findsNothing);
      expect(chip(1), findsNothing); // a seat is a seat there
      await stop(tester);

      await pumpToGo(tester, linda({'L1': toGoLine('Egg roll', bag: 1)}, status: 'closed'));
      expect(key('bags-chip'), findsNothing);
      expect(chip(1), findsNothing);
      expect(heading(1), findsOneWidget); // what it left in still shows
      await stop(tester);
    });

    testWidgets('Bags puts what was rung in so far in bag 1, and the next dish goes in bag 2', (tester) async {
      final t = await pumpToGo(
        tester,
        linda({'L1': toGoLine('Egg roll', rank: 1), 'L2': toGoLine('Duck', rank: 2, fired: true)}),
      );
      await tap(tester, key('bags-chip'));
      expect(kinds(t), ['set_line', 'set_line']);
      expect(
        [for (final (_, data) in sent(t)) data],
        [
          {'line_id': 'L1', 'seat': 1},
          {'line_id': 'L2', 'seat': 1},
        ],
      );
      // two bags, and the second is where the next dish goes
      expect(key('bags-chip'), findsNothing);
      expect((picked(tester, 1), picked(tester, 2)), (false, true));
      expect(chip(3), findsNothing);
      expect(tester.getTopLeft(heading(1)).dy, lessThan(tester.getTopLeft(inCheck('Egg roll')).dy));
      expect(tester.getTopLeft(inCheck('Duck')).dy, lessThan(tester.getTopLeft(heading(2)).dy));
      expect(find.descendant(of: heading(1), matching: find.text('Bag 1')), findsOneWidget);
      expect(find.descendant(of: heading(2), matching: find.text('Bag 2')), findsOneWidget);

      await ring(tester, springRoll);
      expect(kinds(t).last, 'add_line');
      expect(last(t)['seat'], 2);
      expect(tester.getTopLeft(heading(2)).dy, lessThan(tester.getTopLeft(inCheck('Spring roll')).dy));
      // one order still: nothing was opened, closed or split
      expect(t.hub.orders, hasLength(1));
      expect(kinds(t).toSet(), {'set_line', 'add_line'});
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('on an order with nothing rung in, Bags sends nothing and dishes go in the bag picked', (tester) async {
      final t = await pumpToGo(tester, linda({}));
      await tap(tester, key('bags-chip'));
      expect(sent(t), isEmpty);
      expect((picked(tester, 1), picked(tester, 2)), (true, false));
      await ring(tester, eggRoll);
      expect(last(t)['seat'], 1);
      await tap(tester, chip(2));
      expect((picked(tester, 1), picked(tester, 2)), (false, true));
      await ring(tester, springRoll);
      expect(last(t)['seat'], 2);
      // + is one more bag, and the next dish goes in it
      await tap(tester, key('bag-add'));
      expect(picked(tester, 3), isTrue);
      await ring(tester, eggRoll);
      expect(last(t)['seat'], 3);
      expect(kinds(t), ['add_line', 'add_line', 'add_line']);
      await stop(tester);
    });

    testWidgets('an order that is in bags opens with them, the first picked', (tester) async {
      final t = await pumpToGo(
        tester,
        linda({'L1': toGoLine('Egg roll', bag: 1), 'L2': toGoLine('Duck', bag: 3)}, names: {'3': 'Office'}),
        older: true, // whatever the hub last said: the bags are on the order
      );
      expect([chip(1), chip(2), chip(3)].map((f) => f.evaluate().length), [1, 1, 1]);
      expect(picked(tester, 1), isTrue);
      expect(find.descendant(of: chip(3), matching: find.text('3 · Office')), findsOneWidget);
      expect(find.descendant(of: heading(3), matching: find.text('Bag 3 · Office')), findsOneWidget);
      expect(heading(2), findsOneWidget); // empty, and there to drag a dish into
      await ring(tester, springRoll);
      expect(last(t)['seat'], 1);
      // under a bag's heading a dish says no seat and no "table"
      expect(find.text('seat 1'), findsNothing);
      expect(find.text('table'), findsNothing);
      await stop(tester);
    });

    testWidgets('a dish voided out of a bag says "bag", never "seat", on an order in no bags any more', (tester) async {
      await pumpToGo(
        tester,
        linda({
          'L1': toGoLine('Egg roll', fired: true),
          'L2': toGoLine('Duck', bag: 2, fired: true)..['status'] = 'void',
        }),
      );
      expect(chip(1), findsNothing); // no dish on the order is in a bag
      expect(find.text('bag 2'), findsOneWidget);
      expect(find.textContaining('seat'), findsNothing);
      await stop(tester);
    });

    testWidgets('a dish dragged under another bag is in that bag, and the kitchen keeps it as it went', (tester) async {
      final t = await pumpToGo(
        tester,
        linda({
          'L1': toGoLine('Egg roll', bag: 1, rank: 1, fired: true),
          'L2': toGoLine('Duck', bag: 2, rank: 2, fired: true),
        }),
      );
      await dragRow(tester, inCheck('Egg roll'), dropBefore(tester, inCheck('Egg roll'), inCheck('Duck')));
      expect(sent(t).single.$1, 'set_line');
      expect(sent(t).single.$2, {'line_id': 'L1', 'seat': 2, 'rank': 1.0});
      expect(find.byType(AlertDialog), findsNothing); // nothing is voided, nothing asked
      expect(tester.getTopLeft(heading(2)).dy, lessThan(tester.getTopLeft(inCheck('Egg roll')).dy));
      await stop(tester);
    });

    testWidgets('the 20th bag is the last', (tester) async {
      final t = await pumpToGo(tester, linda({'L1': toGoLine('Egg roll', bag: bagsMost)}));
      expect(chip(bagsMost), findsOneWidget);
      await tap(tester, key('bag-add'));
      expect(find.text('An order leaves in $bagsMost bags at most.'), findsOneWidget);
      expect(chip(bagsMost + 1), findsNothing);
      expect(sent(t), isEmpty);
      await stop(tester);
    });
  });

  group('the name of a bag', () {
    testWidgets('the pencil on its heading asks for it; the chip and the heading then say it', (tester) async {
      final t = await pumpToGo(tester, linda({'L1': toGoLine('Egg roll', bag: 1), 'L2': toGoLine('Duck', bag: 2)}));
      expect(find.byTooltip('Give this bag a name'), findsNWidgets(2));
      await tap(tester, pencil(2));
      expect(find.text('Name bag 2'), findsOneWidget);
      expect((picked(tester, 1), picked(tester, 2)), (true, false)); // naming a bag picks nothing
      expect(key('bag-name-clear'), findsNothing); // it has none to take off
      await tester.enterText(key('bag-name-field'), '  Office   desk ');
      await tap(tester, key('bag-name-save'));
      expect(sent(t).single.$1, 'set_field');
      expect(sent(t).single.$2, {
        'bag_names': {'2': 'Office desk'},
      });
      expect(find.descendant(of: heading(2), matching: find.text('Bag 2 · Office desk')), findsOneWidget);
      expect(find.descendant(of: chip(2), matching: find.text('2 · Office desk')), findsOneWidget);
      expect(find.byTooltip('Change what this bag is called'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('the picked chip tapped again asks too; another bag keeps its name', (tester) async {
      final t = await pumpToGo(
        tester,
        linda({'L1': toGoLine('Egg roll', bag: 1), 'L2': toGoLine('Duck', bag: 2)}, names: {'2': 'Office'}),
      );
      await tap(tester, chip(1)); // bag 1 is picked: this is the second tap
      expect(find.text('Name bag 1'), findsOneWidget);
      await tester.enterText(key('bag-name-field'), 'Mom');
      await tester.testTextInput.receiveAction(TextInputAction.done); // Enter saves
      await tester.pumpAndSettle();
      expect(last(t), {
        'bag_names': {'1': 'Mom', '2': 'Office'},
      });
      // a tap on a bag that is not picked only picks it
      await tap(tester, chip(2));
      expect(find.byType(AlertDialog), findsNothing);
      expect(picked(tester, 2), isTrue);
      expect(sent(t), hasLength(1));
      await stop(tester);
    });

    testWidgets('No name takes it off, and the last name off clears the field; Cancel changes nothing', (tester) async {
      final t = await pumpToGo(tester, linda({'L1': toGoLine('Egg roll', bag: 1)}, names: {'1': 'Mom'}));
      await tap(tester, pencil(1));
      expect(tester.widget<TextField>(key('bag-name-field')).controller!.text, 'Mom');
      await tap(tester, find.text('Cancel'));
      expect(sent(t), isEmpty);
      // saved as it was: nothing to send
      await tap(tester, pencil(1));
      await tap(tester, key('bag-name-save'));
      expect(sent(t), isEmpty);

      await tap(tester, pencil(1));
      await tap(tester, key('bag-name-clear'));
      expect(sent(t).single.$2, {'bag_names': null});
      expect(find.descendant(of: heading(1), matching: find.text('Bag 1')), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a name is a line of at most twenty letters', (tester) async {
      await pumpToGo(tester, linda({'L1': toGoLine('Egg roll', bag: 1)}));
      await tap(tester, pencil(1));
      expect(tester.widget<TextField>(key('bag-name-field')).maxLength, bagNameMax);
      await tester.enterText(key('bag-name-field'), 'x' * 30);
      await tester.pump();
      expect(tester.widget<TextField>(key('bag-name-field')).controller!.text, hasLength(bagNameMax));
      await stop(tester);
    });

    testWidgets('the dishes in no bag have a heading that takes no name and is no bag to pick', (tester) async {
      final t = await pumpToGo(tester, linda({'L1': toGoLine('Egg roll', bag: 1), 'L2': toGoLine('Soda')}));
      expect(find.descendant(of: heading(0), matching: find.text('Any bag')), findsOneWidget);
      expect(pencil(0), findsNothing);
      await tap(tester, heading(0));
      expect(find.byType(AlertDialog), findsNothing);
      expect((marked(0), marked(1)), (false, true));
      await ring(tester, springRoll);
      expect(last(t)['seat'], 1); // still the bag that was picked
      await stop(tester);
    });
  });

  group('a bag picked by its heading on the check', () {
    testWidgets('a heading tapped picks its bag: the next dish goes in it, and nothing is asked', (tester) async {
      final t = await pumpToGo(
        tester,
        linda({'L1': toGoLine('Egg roll', bag: 1), 'L2': toGoLine('Duck', bag: 2)}, names: {'3': 'Office'}),
      );
      // the first bag is picked to start, and its heading says so as its chip does
      expect((picked(tester, 1), marked(1), marked(2), marked(3)), (true, true, false, false));
      await tap(tester, heading(2));
      expect(find.byType(AlertDialog), findsNothing);
      expect(sent(t), isEmpty); // picking a bag changes nothing on the order
      expect((picked(tester, 1), picked(tester, 2)), (false, true));
      expect((marked(1), marked(2)), (false, true));
      await ring(tester, springRoll);
      expect(kinds(t), ['add_line']);
      expect(last(t)['seat'], 2);

      // tapped again it is still the bag picked, and still nothing is asked
      await tap(tester, heading(2));
      expect(find.byType(AlertDialog), findsNothing);
      expect((picked(tester, 2), marked(2)), (true, true));

      // a bag with nothing in it is picked the same way
      await tap(tester, heading(3));
      expect((picked(tester, 3), marked(2), marked(3)), (true, false, true));
      await ring(tester, eggRoll);
      expect(last(t)['seat'], 3);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('the chip and the heading say the same bag, whichever was tapped', (tester) async {
      await pumpToGo(tester, linda({'L1': toGoLine('Egg roll', bag: 1), 'L2': toGoLine('Duck', bag: 2)}));
      await tap(tester, chip(2));
      expect((marked(1), marked(2)), (false, true));
      await tap(tester, heading(1));
      expect((picked(tester, 1), picked(tester, 2)), (true, false));
      // a bag added with + is the one picked, and its new heading says so
      await tap(tester, key('bag-add'));
      expect((picked(tester, 3), marked(1), marked(3)), (true, false, true));
      await stop(tester);
    });

    testWidgets('a heading says what a tap does, and whether it is the bag picked', (tester) async {
      await pumpToGo(tester, linda({'L1': toGoLine('Egg roll', bag: 1), 'L2': toGoLine('Duck', bag: 2)}));
      expect(find.byTooltip('Dishes go in this bag'), findsOneWidget);
      expect(find.byTooltip('Ring the next dishes into bag 2'), findsNWidgets(2)); // its heading, and its chip
      // a screen reader hears a button, and which one is picked; the pencil is a button of its own
      final semantics = tester.ensureSemantics();
      Finder button(int bag) => find.descendant(of: heading(bag), matching: find.byType(InkWell)).first;
      expect(
        tester.getSemantics(button(1)),
        isSemantics(isButton: true, isSelected: true, label: 'Bag 1\nheld', tooltip: 'Dishes go in this bag'),
      );
      expect(
        tester.getSemantics(button(2)),
        isSemantics(
          isButton: true,
          isSelected: false,
          label: 'Bag 2\nheld',
          tooltip: 'Ring the next dishes into bag 2',
        ),
      );
      expect(
        tester.getSemantics(pencil(2)),
        isSemantics(isButton: true, label: 'name the bag', tooltip: 'Give this bag a name'),
      );
      semantics.dispose();
      await stop(tester);
    });

    testWidgets('a closed order picks no bag: no heading is filled in, and a tap does nothing', (tester) async {
      final t = await pumpToGo(
        tester,
        linda({'L1': toGoLine('Egg roll', bag: 1), 'L2': toGoLine('Duck', bag: 2)}, status: 'closed'),
      );
      expect((marked(1), marked(2)), (false, false));
      expect(pencil(1), findsNothing);
      await tap(tester, heading(2));
      expect((marked(1), marked(2)), (false, false));
      expect(find.byType(AlertDialog), findsNothing);
      expect(sent(t), isEmpty);
      await stop(tester);
    });

    testWidgets('on a phone the heading is tapped on the Check tab, and the dish rung on the Menu tab goes there', (
      tester,
    ) async {
      final t = await pumpToGo(
        tester,
        linda({'L1': toGoLine('Egg roll', bag: 1), 'L2': toGoLine('Duck', bag: 2)}, names: {'2': 'Office'}),
        size: const Size(390, 844),
      );
      await tester.tap(find.textContaining('Check'));
      await tester.pumpAndSettle();
      expect((marked(1), marked(2)), (true, false));
      await tap(tester, heading(2));
      expect((marked(1), marked(2)), (false, true));
      // the pencil is a button of its own, whole on the screen and clear of the bag's name
      final name = find.descendant(of: heading(2), matching: find.text('Bag 2 · Office'));
      expect(tester.getTopLeft(pencil(2)).dx, greaterThan(tester.getTopRight(name).dx));
      expect(tester.getSize(pencil(2)), const Size(44, 32)); // 44 across (small_phone_test.dart)
      expect(tester.getTopRight(pencil(2)).dx, lessThan(390));
      await tester.tap(find.text('Menu'));
      await tester.pumpAndSettle();
      expect(picked(tester, 2), isTrue);
      await ring(tester, springRoll);
      expect(last(t)['seat'], 2);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('a heading is as tall with its pencil as without, so the check does not jump', (tester) async {
      await pumpToGo(tester, linda({'L1': toGoLine('Egg roll', bag: 1), 'L2': toGoLine('Soda')}));
      // Bag 1 has a pencil, Any bag has none
      expect(tester.getSize(heading(1)).height, tester.getSize(heading(0)).height);
      await stop(tester);
    });
  });

  group('taking a bag away', () {
    testWidgets('the last bag goes once nothing is in it, and its name with it', (tester) async {
      final t = await pumpToGo(
        tester,
        linda(
          {'L1': toGoLine('Egg roll', bag: 1), 'L2': toGoLine('Duck', bag: 2)},
          names: {'2': 'Office', '3': 'Later'},
        ),
      );
      expect(chip(3), findsOneWidget);
      expect(find.byTooltip('Remove bag 3'), findsOneWidget);
      await tap(tester, key('bag-remove'));
      expect(sent(t).single.$1, 'set_field');
      expect(sent(t).single.$2, {
        'bag_names': {'2': 'Office'},
      });
      expect(chip(3), findsNothing);
      expect(heading(3), findsNothing);
      await stop(tester);
    });

    testWidgets('a bag with a dish in it stays, and says why', (tester) async {
      final t = await pumpToGo(
        tester,
        linda({'L1': toGoLine('Egg roll', bag: 1), 'L2': toGoLine('Duck', bag: 3), 'L3': toGoLine('Soup', bag: 3)}),
      );
      await tap(tester, key('bag-remove'));
      expect(find.text('Bag 3 still has 2 dishes. Move them to another bag first.'), findsOneWidget);
      expect(sent(t), isEmpty);
      expect(chip(3), findsOneWidget);
      await stop(tester);
    });

    testWidgets('with two bags it is one order in no bags again: the dishes stay, the names go', (tester) async {
      final t = await pumpToGo(
        tester,
        linda({'L1': toGoLine('Egg roll', bag: 1, fired: true), 'L2': toGoLine('Duck', bag: 1)}, names: {'1': 'Mom'}),
      );
      await tap(tester, key('bag-add')); // a second bag, with nothing in it
      expect(find.byTooltip('No bags: one order as it comes'), findsOneWidget);
      await tap(tester, key('bag-remove'));
      expect(kinds(t), ['set_line', 'set_line', 'set_field']);
      expect(
        [for (final (_, data) in sent(t)) data],
        [
          {'line_id': 'L1', 'seat': null},
          {'line_id': 'L2', 'seat': null},
          {'bag_names': null},
        ],
      );
      expect(key('bags-chip'), findsOneWidget);
      expect(chip(1), findsNothing);
      expect(heading(1), findsNothing);
      expect(inCheck('Egg roll'), findsOneWidget);
      expect(inCheck('Duck'), findsOneWidget);
      await stop(tester);
    });
  });

  group('on a phone', () {
    testWidgets('the bags are on the one line of the bar, and the check lists them', (tester) async {
      final t = await pumpToGo(
        tester,
        linda({'L1': toGoLine('Egg roll', bag: 1), 'L2': toGoLine('Duck', bag: 2)}, names: {'1': 'Mom', '2': 'Office'}),
        size: const Size(390, 844),
      );
      expect(tester.takeException(), isNull);
      expect(chip(1), findsOneWidget);
      // one line: the two bags stand at one height
      expect(tester.getCenter(chip(1)).dy, tester.getCenter(chip(2)).dy);
      await tap(tester, chip(2));
      await ring(tester, springRoll);
      expect(last(t)['seat'], 2);
      await tester.tap(find.textContaining('Check'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: heading(1), matching: find.text('Bag 1 · Mom')), findsOneWidget);
      expect(find.descendant(of: heading(2), matching: find.text('Bag 2 · Office')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('the bags stand before Pickup, so a phone shows them without scrolling the bar', (tester) async {
      final order = linda({'L1': toGoLine('Egg roll', bag: 1), 'L2': toGoLine('Duck', bag: 2)});
      // the bar ends 12 px in from the edge of the screen
      await pumpToGo(tester, order, size: const Size(375, 667));
      expect(key('leaving-chip'), findsOneWidget);
      expect(tester.getTopLeft(chip(1)).dx, lessThan(tester.getTopLeft(key('leaving-chip')).dx));
      expect(tester.getTopRight(chip(2)).dx, lessThan(375 - 12));
      expect(tester.getCenter(key('bag-add')).dx, lessThan(375 - 12 - 12)); // both bags whole, and the + to tap
      await stop(tester);
      // the smallest phone: the first bag whole and the second begun, so the bar says there is more
      await pumpToGo(tester, order, size: const Size(320, 640));
      expect(tester.getTopRight(chip(1)).dx, lessThan(320 - 12));
      expect(tester.getTopLeft(chip(2)).dx, lessThan(320 - 12));
      await stop(tester);
    });

    testWidgets('an order in no bags has Bags before Pickup too', (tester) async {
      await pumpToGo(tester, linda({'L1': toGoLine('Egg roll')}), size: const Size(320, 640));
      expect(tester.getTopLeft(key('bags-chip')).dx, lessThan(tester.getTopLeft(key('leaving-chip')).dx));
      expect(tester.getTopRight(key('bags-chip')).dx, lessThan(320));
      await stop(tester);
    });

    testWidgets('large type and a small phone still fit', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpToGo(
        tester,
        linda(
          {'L1': toGoLine('Egg roll', bag: 1), 'L2': toGoLine('Duck', bag: 2)},
          names: {'1': 'Grandmother Chen', '2': 'x' * bagNameMax},
        ),
        size: const Size(320, 640),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.textContaining('Check'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tap(tester, heading(1));
      expect(find.text('Name bag 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });
  });

  group('the labels', () {
    testWidgets('the box points at the number of bags the order was rung into', (tester) async {
      Future<void> pump(int inBags) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(const SizedBox()); // the box is asked anew each time
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: BagLabelsDialog(whose: '#14 Linda', inBags: inBags),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pump(3);
      expect(
        find.text(
          'A label prints for each bag. This order was rung into 3: with 3 labels, each says which bag it is for.',
        ),
        findsOneWidget,
      );
      // its number is filled, the others are not
      Color? fill(int n) =>
          tester.widget<Material>(find.descendant(of: key('bags:$n'), matching: find.byType(Material)).first).color;
      expect(fill(3), isNot(fill(2)));
      expect(fill(1), fill(2));
      expect(tester.takeException(), isNull);

      // an order rung into more bags than the box starts with shows as far as its own number
      await pump(15);
      expect(key('bags:15'), findsOneWidget);
      expect(key('bags:16'), findsNothing);

      await pump(0);
      expect(find.text('A label prints for each bag.'), findsOneWidget);
      expect(key('bags:${BagLabelsDialog.first + 1}'), findsNothing);
    });

    testWidgets('Labels on an order in bags asks with that number', (tester) async {
      final t = await pumpToGo(
        tester,
        linda({'L1': toGoLine('Egg roll', bag: 1, fired: true), 'L2': toGoLine('Duck', bag: 2, fired: true)}),
      );
      await tap(tester, key('bag-labels'));
      expect(tester.widget<Text>(key('bag-labels-hint')).data, contains('rung into 2'));
      await tap(tester, key('bags:2'));
      expect(t.hub.bagLabels, [('o1', 2)]);
      await stop(tester);
    });
  });

  group('paying by bag', () {
    Order inBags({Object? splitBy}) => Order(
      orderId: 'o1',
      status: 'open',
      fields: {'order_type': 'takeout', 'order_no': 14, 'split': ?splitBy},
      lines: [
        split.dish('L1', 'Tea', seat: 1),
        split.dish('L2', 'Duck', seat: 2),
        split.dish('L3', 'Tea', seat: 2, qty: 2),
        split.dish('L4', 'Lobster'),
      ],
      fired: const {},
    );

    testWidgets('an order in bags splits By bag in one tap: a check for each bag', (tester) async {
      final table = await split.pumpSplit(tester, inBags(), check: split.hubCheck());
      expect(split.key('split-by-seat'), findsNothing);
      expect(find.text('By bag'), findsOneWidget);
      await tester.tap(split.key('split-by-bag'));
      await tester.pumpAndSettle();
      expect(table.sent.single.$1, 'set_field');
      expect(table.sent.single.$2, {
        'split': {'by': 'seat'}, // a to-go dish's bag is its seat: the hub places the dishes the same way
      });
      expect(find.textContaining('seat'), findsNothing);
    });

    testWidgets('each check is called by its bag, with what the bag is called', (tester) async {
      final order = inBags(splitBy: {'by': 'seat'});
      order.fields['bag_names'] = {'2': 'Office'};
      final table = await split.pumpSplit(tester, order, check: split.hubCheck(), size: const Size(390, 1200));
      // a card for each bag, headed with the bag and never "Check 2"
      expect(tester.widget<Text>(split.key('split-name:1')).data, 'Bag 1');
      expect(tester.widget<Text>(split.key('split-name:2')).data, 'Bag 2 · Office');
      expect(find.textContaining('Check 2'), findsNothing);
      // its dishes stand under it, so none says its bag again; the dish in no bag is shared by the bags
      expect(find.text('bag 2'), findsNothing);
      expect(
        find.descendant(of: split.row(1, 'L4'), matching: find.textContaining('shared with bag 2')),
        findsOneWidget,
      );
      expect(find.text('The order, on 2 checks'), findsOneWidget);
      expect(find.byTooltip('Print the bill of bag 2'), findsOneWidget);
      await split.tap(tester, split.key('split-bill:2'));
      expect(table.billed, [2]);
      // a dish in hand goes on a bag's check by the bag's name
      await split.tap(tester, split.row(1, 'L1'));
      expect(find.descendant(of: split.key('split-to:2'), matching: find.text('Bag 2 · Office')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('checks made by hand are numbers, on a to-go order too', (tester) async {
      // dishes put on checks one by one: a check is no bag's then
      final order = inBags(splitBy: {'by': 'dish'});
      await split.pumpSplit(tester, order, check: split.hubCheck());
      expect(find.textContaining('Bag 1'), findsNothing);
      expect(find.text('bag 2'), findsWidgets); // and a dish says the bag it leaves in
    });

    testWidgets('an order in no bags has no By bag, as before', (tester) async {
      final order = Order(
        orderId: 'o1',
        status: 'open',
        fields: const {'order_type': 'takeout', 'order_no': 14},
        lines: [split.dish('L1', 'Tea'), split.dish('L2', 'Duck')],
        fired: const {},
      );
      await split.pumpSplit(tester, order, check: split.hubCheck());
      expect(split.key('split-by-bag'), findsNothing);
      expect(split.key('split-by-seat'), findsNothing);
      expect(split.key('split-evenly'), findsOneWidget);
    });
  });

  group('in the kitchen', () {
    test('a to-go dish says its bag and what the bag is called', () {
      final ticket = KitchenTicket.fromJson({
        ...kitchen.ticket(
          'o1',
          3,
          [
            {...kitchen.dish('a', 'Egg roll'), 'bag': 2},
            {...kitchen.dish('b', 'Duck'), 'bag': 1},
            kitchen.dish('c', 'Soda'),
          ],
          orderNo: 14,
          customer: 'Linda',
        ),
        'bag_names': {'2': 'Office'},
      });
      expect([for (final line in ticket.lines) line.bagWords], ['Bag 2 · Office', 'Bag 1', null]);
      expect([for (final line in ticket.lines) line.seat], [null, null, null]);
      // an older hub says nothing of bags
      final old = KitchenTicket.fromJson(kitchen.ticket('o1', 3, [kitchen.dish('a', 'Egg roll', seat: 2)], table: '5'));
      expect((old.lines.single.bagWords, old.lines.single.seat), (null, 2));
    });

    testWidgets("a station's screen says the bag where a table's dish says its seat", (tester) async {
      await kitchen.pumpScreen(
        tester,
        kitchen: [
          {
            ...kitchen.ticket(
              'o1',
              3,
              [
                {...kitchen.dish('a', 'Egg roll'), 'bag': 2},
                kitchen.dish('b', 'Duck'),
              ],
              orderNo: 14,
              customer: 'Linda',
            ),
            'bag_names': {'2': 'Office'},
          },
        ],
      );
      expect(kitchen.words(tester, 'o1'), containsAllInOrder(['1 × Egg roll', 'Bag 2 · Office', '1 × Duck']));
      expect(find.textContaining('Seat'), findsNothing);
      await stop(tester);
    });
  });

  group("in the check's history", () {
    test('a dish rung into a bag, moved to another and taken out say so', () {
      expect(
        history.words('added', {'item': 'Egg roll', 'qty': 1, 'seat': null, 'bag': 2}).join(' / '),
        contains('bag 2'),
      );
      List<String> changed(Object? was, Object? now) => history.words('changed', {
        'item': 'Egg roll',
        'changes': [
          {'field': 'bag', 'was': was, 'now': now},
        ],
      });
      expect(changed(1, 2), contains('Bag 1 to bag 2'));
      expect(changed(null, 2), contains('Put in bag 2'));
      expect(changed(2, null), contains('Taken out of bag 2'));
    });

    test('a bag named, renamed, and its name taken off', () {
      expect(
        history.words('bag_names', {
          'was': <String, dynamic>{},
          'now': {'2': 'Office'},
        }),
        ['Bag 2 named Office'],
      );
      expect(
        history.words('bag_names', {
          'was': {'2': 'Office'},
          'now': {'2': 'Work'},
        }),
        ['Bag 2 renamed from Office to Work'],
      );
      expect(
        history.words('bag_names', {
          'was': {'2': 'Office'},
          'now': <String, dynamic>{},
        }),
        ['Name taken off bag 2 (it was Office)'],
      );
      expect(
        history.words('bag_names', {
          'was': {'1': 'Mom'},
          'now': {'1': 'Mom', '2': 'Office', '3': 'Later'},
        }),
        ['Bags named', 'Bag 2 named Office', 'Bag 3 named Later'],
      );
    });

    test('an allergy told for a bag says the bag', () {
      expect(
        history.words('allergy', {'seat': null, 'bag': 2, 'allergens': <String>[], 'note': 'no peanuts'}).first,
        'Allergy for bag 2',
      );
      expect(history.words('allergy_cleared', {'seat': null, 'bag': 2}), ['Allergy for bag 2 cleared']);
    });
  });
}
