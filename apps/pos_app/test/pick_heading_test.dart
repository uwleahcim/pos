import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/coursing.dart';
import 'package:pos_app/screens/order_screen.dart';

import 'hub.dart';
import 'move_lines_test.dart' show header, holdRow, inCheck, inList, settleRows, stack;
import 'tabs_test.dart' show tab;

/// A course picked by its heading on the check. The owner, 2026-11-30: "Clicking on the banner for the bag
/// or course or seat selects the respective seat."
///
/// The check lists a table's dishes under a heading for each course, and a to-go order's under a heading for
/// each bag. A heading tapped does what its chip on the bar over the menu does: the next dish goes under
/// it. The heading that is picked is filled in the way the picked chip is, so the check says where the next
/// dish lands, on a phone too, where the chips are on the other tab. Seats have no heading on the check (a
/// dish says its seat under its quantity); asked, the owner picked "Bags and courses only", so seats are
/// picked with their chips as before. A bag's heading is tested with the bags (bags_test.dart).

const eggRoll = 'e:dinner:1:EGGROLL';

Finder key(String name) => find.byKey(ValueKey(name));

/// A course's chip on the bar over the menu.
Finder chip(String name) => find.widgetWithText(ChoiceChip, name);

bool picked(WidgetTester tester, String name) => tester.widget<ChoiceChip>(chip(name)).selected;

/// Whether a course's heading on the check is filled in as the one the next dish goes under.
bool marked(String id) => key('picked-$id').evaluate().isNotEmpty;

/// The headings that are filled in, by course id: one at most, said as a word so that it compares in a
/// record.
String allMarked(WidgetTester tester) => [
  for (final element in find.byWidgetPredicate((w) => '${w.key}'.startsWith("[<'picked-")).evaluate())
    (element.widget.key! as ValueKey<String>).value.substring('picked-'.length),
].join(' ');

Future<Terminal> pumpCheck(
  WidgetTester tester,
  Map<String, dynamic> order, {
  Coursing coursing = Coursing.defaults,
  bool seats = true,
  Size size = const Size(1100, 800),
}) async {
  final t = await terminal(tester);
  tester.view.physicalSize = size;
  t.hub.orders.add(order);
  await tester.pumpWidget(
    MaterialApp(
      home: OrderScreen(
        api: t.api,
        outbox: t.outbox,
        photos: t.photos,
        orderId: order['order_id'] as String,
        coursing: coursing,
        seats: seats,
      ),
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
Future<void> ring(WidgetTester tester) async {
  if (key(eggRoll).evaluate().isEmpty) await tap(tester, key('s:dinner/apps'));
  await tap(tester, key(eggRoll));
}

Map<String, dynamic> lastSent(Terminal t, String orderId) => (t.hub.opsFor(orderId).last['data'] as Map).cast();

void main() {
  testWidgets('a heading tapped picks its course: the next dish goes to it, and nothing else changes', (tester) async {
    final t = await pumpCheck(tester, table('o1', {'L1': line('Pot stickers', course: '1', rank: 1)}));
    // a new dish goes to the appetizers until another course is picked, and their heading says so
    expect((picked(tester, 'Appetizers'), allMarked(tester)), (true, '1'));
    await tap(tester, header('2'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(t.hub.opsFor('o1'), isEmpty); // picking a course changes nothing on the check
    expect((picked(tester, 'Appetizers'), picked(tester, 'Entrees')), (false, true));
    expect(allMarked(tester), '2');
    await ring(tester);
    expect(t.hub.opsFor('o1').single['kind'], 'add_line');
    expect(lastSent(t, 'o1')['course'], '2');
    expect(lastSent(t, 'o1')['seat'], isNull); // the seat picked is not touched: the dish is the table's
    // the dish shows under the heading that was tapped
    expect(tester.getTopLeft(header('2')).dy, lessThan(tester.getTopLeft(inCheck('Egg roll')).dy));
    expect(tester.getTopLeft(inCheck('Egg roll')).dy, lessThan(tester.getTopLeft(header('3')).dy));

    // tapped again it is still the course picked
    await tap(tester, header('2'));
    expect((picked(tester, 'Entrees'), allMarked(tester)), (true, '2'));
    // a course with nothing under it is picked the same way
    await tap(tester, header('drinks'));
    expect((picked(tester, 'Drinks'), allMarked(tester)), (true, 'drinks'));
    await ring(tester);
    expect(lastSent(t, 'o1')['course'], 'drinks');
    expect(tester.takeException(), isNull);
    await stop(tester);
  });

  testWidgets('the chip and the heading say the same course, whichever was tapped', (tester) async {
    await pumpCheck(tester, table('o1', {'L1': line('Pot stickers', course: '1', rank: 1)}));
    await tap(tester, chip('Dessert'));
    expect(allMarked(tester), '3');
    await tap(tester, header('1'));
    expect((picked(tester, 'Appetizers'), picked(tester, 'Dessert')), (true, false));
    // the seat picked stays as it was
    await tap(tester, chip('2'));
    await tap(tester, header('2'));
    expect(tester.widget<ChoiceChip>(chip('2')).selected, isTrue);
    await stop(tester);
  });

  testWidgets('a heading says what a tap does, and whether it is the course picked', (tester) async {
    await pumpCheck(tester, table('o1', {'L1': line('Pot stickers', course: '1', rank: 1)}));
    expect(find.byTooltip('Dishes go to this course'), findsOneWidget);
    expect(find.byTooltip('Ring the next dishes into Entrees'), findsOneWidget);
    final semantics = tester.ensureSemantics();
    Finder button(String id) => find.descendant(of: header(id), matching: find.byType(InkWell)).first;
    expect(
      tester.getSemantics(button('1')),
      isSemantics(isButton: true, isSelected: true, label: 'Appetizers\nheld', tooltip: 'Dishes go to this course'),
    );
    expect(
      tester.getSemantics(button('2')),
      isSemantics(isButton: true, isSelected: false, label: 'Entrees', tooltip: 'Ring the next dishes into Entrees'),
    );
    semantics.dispose();
    await stop(tester);
  });

  testWidgets('a course the location no longer serves, and the dishes with none, are no course to pick', (
    tester,
  ) async {
    final t = await pumpCheck(
      tester,
      table('o1', {
        'L1': line('Pot stickers', course: '1', rank: 1),
        'L2': line('Hot tea', course: 'old', rank: 2, fired: true),
        'L3': line('Mint', rank: 3),
      }),
    );
    for (final id in const ['old', '']) {
      await tap(tester, header(id));
      expect((picked(tester, 'Appetizers'), allMarked(tester)), (true, '1'), reason: 'the heading "$id"');
    }
    expect(find.descendant(of: header(''), matching: find.text('No course')), findsOneWidget);
    await ring(tester);
    expect(lastSent(t, 'o1')['course'], '1');
    await stop(tester);
  });

  testWidgets('the courses a manager named are picked by their headings', (tester) async {
    final t = await pumpCheck(
      tester,
      table('o1', {'L1': line('Egg drop soup', course: 'soup', rank: 1)}),
      coursing: const Coursing(defaultCourse: 'mains', courses: [Course('soup', 'Soup'), Course('mains', 'Mains')]),
    );
    expect(allMarked(tester), 'mains');
    await tap(tester, header('soup'));
    expect((picked(tester, 'Soup'), allMarked(tester)), (true, 'soup'));
    await ring(tester);
    expect(lastSent(t, 'o1')['course'], 'soup');
    await stop(tester);
  });

  testWidgets('with coursing off the check is one group, and its heading picks nothing', (tester) async {
    final t = await pumpCheck(
      tester,
      table('o1', {'L1': line('Pot stickers', rank: 1)}),
      coursing: const Coursing(enabled: false),
    );
    expect(find.descendant(of: header(''), matching: find.text('Items')), findsOneWidget);
    expect(allMarked(tester), isEmpty);
    await tap(tester, header(''));
    expect(allMarked(tester), isEmpty);
    await ring(tester);
    expect(lastSent(t, 'o1').containsKey('course'), isFalse);
    await stop(tester);
  });

  testWidgets('where the location has no seats the courses are picked the same way', (tester) async {
    final t = await pumpCheck(tester, table('o1', {'L1': line('Pot stickers', course: '1', rank: 1)}), seats: false);
    expect(find.text('Seat  '), findsNothing);
    await tap(tester, header('3'));
    expect((picked(tester, 'Dessert'), allMarked(tester)), (true, '3'));
    await ring(tester);
    expect(lastSent(t, 'o1')['course'], '3');
    expect(lastSent(t, 'o1').containsKey('seat'), isFalse);
    await stop(tester);
  });

  // The owner, 2026-12-01: "no coursing for to go orders and tab orders. Only for dinning in" (the rest of
  // that rule is in coursed_test.dart).
  testWidgets('a bar tab has no courses, so there is no heading of one to pick', (tester) async {
    final t = await pumpCheck(
      tester,
      tab('b1', 'Linda', lines: {'L1': line('Hot tea', course: 'drinks', fired: true, rank: 1)..remove('seat')}),
    );
    expect(find.text('Course  '), findsNothing);
    expect(header('drinks'), findsNothing);
    expect(allMarked(tester), isEmpty);
    await tap(tester, header('')); // the one heading it has, "Items"
    expect(allMarked(tester), isEmpty);
    await ring(tester);
    expect(lastSent(t, 'b1').containsKey('course'), isFalse);
    await stop(tester);
  });

  testWidgets('a to-go order has no courses either: one heading, which picks nothing', (tester) async {
    final t = await pumpCheck(tester, {
      'order_id': 'o1',
      'status': 'open',
      'fields': {'order_type': 'takeout', 'order_no': 14, 'customer_name': 'Linda', 'channel': 'phone'},
      'lines': {'L1': line('Pot stickers', course: '1', rank: 1)..remove('seat')},
      'fired': <String, dynamic>{},
    });
    expect(find.text('Course  '), findsNothing);
    expect(header('2'), findsNothing);
    expect(allMarked(tester), isEmpty);
    await tap(tester, header(''));
    expect(allMarked(tester), isEmpty);
    await ring(tester);
    expect(lastSent(t, 'o1').containsKey('course'), isFalse);
    await stop(tester);
  });

  testWidgets('a closed check picks no course: no heading is filled in, and a tap does nothing', (tester) async {
    final t = await pumpCheck(
      tester,
      table('o1', {'L1': line('Pot stickers', course: '1', rank: 1, fired: true)})..['status'] = 'closed',
    );
    expect(allMarked(tester), isEmpty);
    await tap(tester, header('2'));
    expect(allMarked(tester), isEmpty);
    expect(t.hub.opsFor('o1'), isEmpty);
    await stop(tester);
  });

  testWidgets('while a dish is in hand a heading picks nothing: it is where the dish is carried', (tester) async {
    final t = await pumpCheck(
      tester,
      table('o1', {
        'L1': line('Pot stickers', course: '1', rank: 1),
        'L2': line('Walnut shrimp', course: '2', rank: 2),
      }),
    );
    final hold = await holdRow(tester, inCheck('Pot stickers'));
    expect(stack(), findsOneWidget);
    await tester.tap(header('3')); // a second finger
    await settleRows(tester);
    expect((picked(tester, 'Appetizers'), allMarked(tester)), (true, '1'));
    // another dish tapped still joins the one in hand
    await tester.tap(inList('Walnut shrimp'));
    await settleRows(tester);
    expect(find.descendant(of: stack(), matching: find.text('Walnut shrimp')), findsOneWidget);
    await hold.cancel();
    await tester.pumpAndSettle();
    expect(t.hub.opsFor('o1'), isEmpty);
    // put down, the headings pick again
    await tap(tester, header('3'));
    expect(allMarked(tester), '3');
    await stop(tester);
  });

  testWidgets('on a phone the heading is tapped on the Check tab, and the dish rung on the Menu tab goes there', (
    tester,
  ) async {
    final t = await pumpCheck(
      tester,
      table('o1', {'L1': line('Pot stickers', course: '1', rank: 1, sentMs: 1764550000000)}),
      size: const Size(390, 844),
    );
    await tester.tap(find.textContaining('Check'));
    await tester.pumpAndSettle();
    expect(allMarked(tester), '1');
    final before = tester.getSize(header('2'));
    await tap(tester, header('2'));
    expect(allMarked(tester), '2');
    expect(tester.getSize(header('2')), before); // filled in, the heading is no taller: the check does not jump
    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();
    expect(picked(tester, 'Entrees'), isTrue);
    await ring(tester);
    expect(lastSent(t, 'o1')['course'], '2');
    expect(tester.takeException(), isNull);
    await stop(tester);
  });

  testWidgets('a heading keeps its height whether it can be picked or not', (tester) async {
    await pumpCheck(
      tester,
      table('o1', {'L1': line('Pot stickers', course: '1', rank: 1), 'L2': line('Hot tea', course: 'old', rank: 2)}),
    );
    final heights = {
      for (final id in const ['drinks', '1', '2', 'old']) tester.getSize(header(id)).height,
    };
    expect(heights, hasLength(1));
    await stop(tester);
  });

  testWidgets('with the keyboard: Enter on a heading picks it', (tester) async {
    await pumpCheck(tester, table('o1', {'L1': line('Pot stickers', course: '1', rank: 1)}));
    final node = Focus.of(tester.element(find.descendant(of: header('2'), matching: find.byType(Wrap))));
    node.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect((picked(tester, 'Entrees'), allMarked(tester)), (true, '2'));
    await stop(tester);
  });
}
