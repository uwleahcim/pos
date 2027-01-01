import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/seat_sheet.dart';
import 'package:pos_app/session.dart';

import 'every_look.dart' show longDish;
import 'hub.dart';
import 'look_leftovers_test.dart' show whole;
import 'lot_test.dart' as lot show check;
import 'lot_test.dart' show dataOf, dropOn, pickUp, target;
import 'move_lines_test.dart' show inCheck, inList, settleRows;
import 'tabs_test.dart' show tab;

/// A dish, or all of a seat's dishes, moved to another seat of the same table (docs/moves.md, "Moving dishes
/// to another seat"; Square's "Move to Seat" and "Move All Items to Seat"). Before this a dish rung in on the
/// wrong seat came off and was rung in again, and one the kitchen had was voided for it.

const allOfSeat = ValueKey('all-of-seat');

Finder place(Object seat) => find.byKey(ValueKey('to-seat:$seat'));
Finder on(Object seat, String words) => find.descendant(of: place(seat), matching: find.text(words));

/// Whether the sheet shows the dishes to be on [seat] now.
bool lit(WidgetTester tester, Object seat) => tester
    .widgetList<Semantics>(find.descendant(of: place(seat), matching: find.byType(Semantics)))
    .any((s) => s.properties.selected ?? false);

Map<String, dynamic> dish(String item, int? seat, {bool fired = false, double? rank}) => {
  ...line(item, fired: fired, rank: rank),
  'seat': seat,
};

/// Table A1, a party of three: the egg roll and the duck on seat 1 (the kitchen has the duck), the tea on
/// seat 2, the rice for the table and nothing on seat 3. Amy is signed in.
Future<Terminal> pumpTable(
  WidgetTester tester, {
  List<Map<String, dynamic>> allergies = const [],
  Map<String, dynamic>? order,
  bool seats = true,
  Size? size,
  double type = 1,
}) async {
  final t = await terminal(tester);
  if (size != null) tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = type;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  t.session.staff = const Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');
  final a1 = table('o1', {
    'L1': dish('Egg roll', 1, rank: 1),
    'L2': dish('Peking Duck', 1, fired: true, rank: 2),
    'L3': dish('Hot tea', 2, rank: 3),
    'L4': dish('Fried rice', null, rank: 4),
  });
  (a1['fields'] as Map)['guests'] = 3;
  if (allergies.isNotEmpty) a1['allergies'] = allergies;
  t.hub.check = {...lot.check, 'moves': true, 'on_hold': true}; // a hub of today: it moves and holds dishes
  t.hub.orders.add(order ?? a1);
  await tester.pumpWidget(
    MaterialApp(
      home: OrderScreen(
        api: t.api,
        outbox: t.outbox,
        photos: t.photos,
        orderId: 'o1',
        session: t.session,
        seats: seats,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

/// Takes [held] (and [others]) in hand and lets go over Seat.
Future<void> toSeat(WidgetTester tester, String held, [List<String> others = const []]) async {
  final (gesture, from) = await pickUp(tester, held, others);
  await dropOn(tester, gesture, from, 'seat');
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// What the hub was sent, each as its kind and what it carries.
List<Map<String, dynamic>> sent(Terminal t) => [
  for (final op in t.hub.opsFor('o1')) {'kind': op['kind'], ...dataOf(op)},
];

Map<String, dynamic> seated(String lineId, int? seat) => {
  'kind': 'set_line',
  'line_id': lineId,
  'seat': seat,
  'by': 'Amy',
  'by_id': 's1',
};

/// The one message on the screen.
String said(WidgetTester tester) =>
    tester.widget<Text>(find.descendant(of: find.byType(SnackBar), matching: find.bySubtype<Text>()).first).data!;

Map<String, dynamic> allergy(int? seat, String note) => {'seat': seat, 'allergens': <String>[], 'note': note};

void main() {
  test('"all of the seat\'s dishes" are the ones on the seat the dishes in hand share', () {
    final order = Order.fromJson({
      ...table('o1', {
        'L1': dish('Egg roll', 1),
        'L2': dish('Duck', 1),
        'L3': dish('Tea', 2),
        'L4': dish('Rice', null),
        'L5': dish('Soup', null),
        'L6': {...dish('Noodles', 1), 'status': 'voided'},
        'L7': dish('Wings', 1),
      }),
    });
    List<String> with_(List<String> ids) => [
      for (final line in withTheirSeat(order, [for (final id in ids) order.lines.firstWhere((l) => l.lineId == id)]))
        line.lineId,
    ];
    expect(with_(['L1']), ['L1', 'L2', 'L7']); // not the one that was voided
    expect(with_(['L1', 'L2', 'L7']), ['L1', 'L2', 'L7']);
    expect(with_(['L3']), ['L3']);
    expect(with_(['L4']), ['L4', 'L5']); // the table's own
    expect(with_(['L1', 'L3']), ['L1', 'L3']); // on two seats: nobody's in particular
    expect(with_(['L4', 'L1']), ['L4', 'L1']);
    expect(withTheirSeat(order, const []), isEmpty);
    expect((seatWords(null), seatWords(2)), ('the table', 'seat 2'));
  });

  testWidgets('with dishes in hand the foot of the check offers Seat, beside Move', (tester) async {
    await pumpTable(tester);
    final (gesture, _) = await pickUp(tester, 'Egg roll');
    expect(find.descendant(of: target('seat'), matching: find.text('Seat')), findsOneWidget);
    final places = [
      for (final id in const ['move', 'seat', 'hold', 'comp', 'void']) tester.getCenter(target(id)).dx,
    ];
    expect(places, [...places]..sort());
    await tester.tap(inList('Peking Duck')); // the kitchen has this one: it can change seats all the same
    await settleRows(tester);
    expect(find.descendant(of: target('move'), matching: find.text('Move 2')), findsOneWidget);
    // with no number beside it: "Seat 2" would read as the seat the two of them go to
    expect(find.descendant(of: target('seat'), matching: find.text('Seat')), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    await stop(tester);
  });

  testWidgets('a dish goes to the seat that is tapped, with nothing voided and nothing asked', (tester) async {
    final t = await pumpTable(tester);
    await toSeat(tester, 'Peking Duck');
    expect(find.text('Move Peking Duck to'), findsOneWidget);
    // every seat says what is on it, and the one the duck is on is lit
    expect(on('table', '1 dish'), findsOneWidget);
    expect(on(1, '2 dishes'), findsOneWidget);
    expect(on(2, '1 dish'), findsOneWidget);
    expect(on(3, 'No dishes yet'), findsOneWidget);
    expect(find.descendant(of: place('new'), matching: find.text('Seat 4')), findsOneWidget);
    expect(on('new', 'New seat'), findsOneWidget);
    expect(
      [
        for (final seat in const <Object>['table', 1, 2, 3, 'new']) lit(tester, seat),
      ],
      [false, true, false, false, false],
    );

    await tap(tester, place(3));
    expect(sent(t), [seated('L2', 3)]);
    expect(find.byType(AlertDialog), findsNothing);
    expect(t.hub.pins, isEmpty);
    expect(said(tester), 'Peking Duck moved to seat 3');
    expect(find.text('seat 3'), findsOneWidget); // under the dish on the check
    await stop(tester);
  });

  testWidgets('a dish goes to the table, for everyone, and one of the table\'s to a guest', (tester) async {
    final t = await pumpTable(tester);
    await toSeat(tester, 'Hot tea');
    await tap(tester, place('table'));
    expect(said(tester), 'Hot tea moved to the table');
    await toSeat(tester, 'Fried rice');
    expect((lit(tester, 'table'), lit(tester, 1)), (true, false));
    await tap(tester, place(2));
    expect(sent(t), [seated('L3', null), seated('L4', 2)]);
    await stop(tester);
  });

  testWidgets('several dishes go at once, as one change, and one that is there already stays', (tester) async {
    final t = await pumpTable(tester);
    await toSeat(tester, 'Egg roll', ['Hot tea', 'Fried rice']);
    expect(find.text('Move 3 dishes to'), findsOneWidget);
    // they are on two seats and the table: none is lit, and there is no "all of the seat's"
    expect([
      for (final seat in const <Object>['table', 1, 2, 3]) lit(tester, seat),
    ], everyElement(isFalse));
    expect(find.byKey(allOfSeat), findsNothing);
    await tap(tester, place(2));
    expect(sent(t), [seated('L1', 2), seated('L4', 2)]);
    expect(t.hub.batches, hasLength(1));
    expect(said(tester), '2 dishes moved to seat 2');
    await stop(tester);
  });

  testWidgets('a guest changes places: one tick takes every dish of the seat', (tester) async {
    final t = await pumpTable(tester);
    await toSeat(tester, 'Egg roll');
    expect(find.text("All 2 of seat 1's dishes"), findsOneWidget);
    await tap(tester, find.byKey(allOfSeat));
    expect(find.text("Move seat 1's 2 dishes to"), findsOneWidget);
    await tap(tester, find.byKey(allOfSeat)); // and off again
    expect(find.text('Move Egg roll to'), findsOneWidget);
    await tap(tester, find.byKey(allOfSeat));
    await tap(tester, place(3));
    expect(sent(t), [seated('L1', 3), seated('L2', 3)]);
    expect(said(tester), '2 dishes moved to seat 3');

    // the only dish of its seat has nobody to take along
    await toSeat(tester, 'Hot tea');
    expect(find.byKey(allOfSeat), findsNothing);
    await stop(tester);
  });

  testWidgets('a long name and a long allergy stand whole, and no seat moves as the tick is set', (tester) async {
    const all = 'no peanuts, no sesame, no shellfish, no milk, no eggs, no wheat, no soy, no nuts'; // (as long as a note may be)
    final a1 = table('o1', {
      'L1': dish('Egg roll', 1, rank: 1),
      'L9': dish(longDish, 1, fired: true, rank: 2), // (a line the hub has not priced yet goes by its own name)
      'L3': dish('Hot tea', 2, rank: 3),
    })..['allergies'] = [allergy(2, all)];
    (a1['fields'] as Map)['guests'] = 3;
    await pumpTable(tester, order: a1, size: const Size(390, 844));
    await tap(tester, theCheckTab);
    await toSeat(tester, longDish);
    expect(whole(tester.renderObject<RenderParagraph>(find.text('Move $longDish to'))), isTrue);
    expect(whole(tester.renderObject<RenderParagraph>(on(2, all))), isTrue);
    List<Rect> places() => [
      for (final seat in const <Object>['table', 1, 2, 3, 'new']) tester.getRect(place(seat)),
    ];
    final before = places();
    await tap(tester, find.byKey(allOfSeat));
    expect(find.text("Move seat 1's 2 dishes to"), findsOneWidget);
    expect(places(), before);
    await stop(tester);
  });

  testWidgets('a guest who joins the table gets a seat of their own, and the party is one more', (tester) async {
    final t = await pumpTable(tester);
    await toSeat(tester, 'Hot tea');
    await tap(tester, place('new'));
    expect(sent(t), [
      {'kind': 'set_field', 'guests': 4, 'by': 'Amy', 'by_id': 's1'},
      seated('L3', 4),
    ]);
    expect(find.byTooltip('Remove seat 4'), findsOneWidget); // on the bar over the menu too
    // the seat the next dish goes to is as it was picked: moving a dish picks none
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Table')).selected, isTrue);
    await stop(tester);
  });

  testWidgets('walking away, and the seat they are on, change nothing', (tester) async {
    final t = await pumpTable(tester);
    await toSeat(tester, 'Egg roll');
    await tester.tapAt(const Offset(10, 10)); // beside the sheet
    await tester.pumpAndSettle();
    expect(find.byType(SeatSheet), findsNothing);
    await toSeat(tester, 'Egg roll');
    await tap(tester, place(1));
    expect(find.byType(SeatSheet), findsNothing);
    expect(t.hub.opsFor('o1'), isEmpty);
    expect(find.byType(SnackBar), findsNothing);
    await stop(tester);
  });

  group('an allergy', () {
    testWidgets('is on its seat in the sheet, and said when a dish comes to it', (tester) async {
      final t = await pumpTable(tester, allergies: [allergy(2, 'no peanuts'), allergy(null, 'no msg')]);
      await toSeat(tester, 'Peking Duck');
      expect(on(2, 'no peanuts'), findsOneWidget);
      expect(on('table', 'no msg'), findsOneWidget);
      expect(find.descendant(of: place(1), matching: find.byIcon(Icons.warning_amber_rounded)), findsNothing);
      await tap(tester, place(2));
      expect(sent(t), [seated('L2', 2)]); // the allergy itself is not touched
      expect(said(tester), 'Peking Duck moved to seat 2. Seat 2 has an allergy: no peanuts.');
      await stop(tester);
    });

    testWidgets('stays on its seat when the last dish leaves it, and that is said', (tester) async {
      await pumpTable(tester, allergies: [allergy(1, 'no peanuts')]);
      await toSeat(tester, 'Egg roll');
      await tap(tester, place(3));
      expect(said(tester), 'Egg roll moved to seat 3'); // the duck is still on seat 1
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await toSeat(tester, 'Peking Duck');
      await tap(tester, place(3));
      expect(said(tester), 'Peking Duck moved to seat 3. The allergy noted for seat 1 stays there.');
      await stop(tester);
    });
  });

  testWidgets('a dish another screen took off meanwhile is left alone', (tester) async {
    final t = await pumpTable(tester);
    await toSeat(tester, 'Egg roll', ['Hot tea']);
    ((t.hub.orders.single['lines'] as Map)['L1'] as Map)['status'] = 'voided';
    await tester.pump(const Duration(seconds: 5)); // the screen reads the check again
    await tester.pumpAndSettle();
    await tap(tester, place(3));
    expect(sent(t), [seated('L3', 3)]);
    expect(said(tester), 'Hot tea moved to seat 3');
    await stop(tester);
  });

  testWidgets('no Seat where a check has none: a bar tab, a to-go order, and tables without seats', (tester) async {
    Future<void> none(Map<String, dynamic>? order, {bool seats = true}) async {
      await pumpTable(tester, order: order, seats: seats);
      final (gesture, _) = await pickUp(tester, 'Egg roll');
      expect(target('comp'), findsOneWidget);
      expect(target('seat'), findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();
      await stop(tester);
    }

    final lines = {'L1': dish('Egg roll', null)};
    await none({...tab('o1', 'Linda'), 'lines': lines});
    await none({
      ...table('o1', lines),
      'fields': {'order_type': 'takeout', 'channel': 'phone', 'customer_name': 'Linda'},
    });
    await none(null, seats: false);
  });

  testWidgets('the last seat is not taken away from under a dish: the words say what to do', (tester) async {
    final t = await pumpTable(tester);
    await tap(tester, find.byTooltip('Remove seat 3')); // nothing on it
    await tap(tester, find.byTooltip('Remove seat 2'));
    expect(said(tester), 'Seat 2 still has a dish. Move it to another seat first.');
    await toSeat(tester, 'Hot tea');
    await tap(tester, place(1));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Remove seat 2'));
    expect(sent(t).last['guests'], 1);
    await stop(tester);
  });

  for (final (size, type) in const [(Size(320, 568), 1.0), (Size(320, 568), 1.6), (Size(390, 844), 1.3)]) {
    testWidgets('on a phone of ${size.width.round()} at type $type every place and seat is in reach', (tester) async {
      await pumpTable(tester, size: size, type: type, allergies: [allergy(2, 'no peanuts, no sesame, no shellfish')]);
      await tap(tester, theCheckTab); // a phone shows the check and the menu as two tabs
      await tester.ensureVisible(inCheck('Egg roll')); // the smallest one shows a row and a half of the check
      await tester.pumpAndSettle();
      final (gesture, from) = await pickUp(tester, 'Egg roll');
      for (final id in const ['move', 'seat', 'hold', 'comp', 'void']) {
        final at = tester.getRect(target(id));
        expect(at.width, greaterThanOrEqualTo(48), reason: id);
        expect(at.height, greaterThanOrEqualTo(44), reason: id);
        expect(at.left >= 0 && at.right <= size.width, isTrue, reason: id);
      }
      await dropOn(tester, gesture, from, 'seat');
      for (final seat in const <Object>['table', 1, 2, 3, 'new']) {
        await tester.ensureVisible(place(seat));
        await tester.pumpAndSettle();
        final at = tester.getRect(place(seat));
        expect(at.height, greaterThanOrEqualTo(48));
        expect(at.left >= 0 && at.right <= size.width, isTrue, reason: '$seat at $at');
        expect(place(seat).hitTestable(), findsOneWidget);
      }
      await tester.ensureVisible(find.byKey(allOfSeat));
      await tester.pumpAndSettle();
      expect(find.byKey(allOfSeat).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });
  }
}
