import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/coursing.dart';
import 'package:pos_app/roster.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/split_screen.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'coursing_test.dart' show pumpLocation;
import 'floor_guests_test.dart' show pumpMap;
import 'floor_readable_test.dart' show open, says;
import 'hub.dart';
import 'location_rows.dart';
import 'table_moves_test.dart' show byAmy, byHolly, checkAt, floorThatMoves, seated, sentTo;
import 'table_servers_test.dart' show amy, holly, mike, pumpFloor, sentOne;
import 'tabs_test.dart' show pumpSeating;
import 'waitlist_test.dart' show pumpFloorWith, seatFromList;

/// A table's guests and seats are the location's to turn off. The owner, 2026-11-27: "In addition to Course
/// the dishes, allow an option to toggle seats for a table"; and 2026-11-28, of that switch turned off:
/// "any option relating to guest number/seats should be invisible. Basically with seats/guests off, opening
/// does not ask for number of guests. In the order there is no display of number of guest either."
///
/// **Guests and seats** stands under the courses on Location settings, on as it always was. Off:
/// - a table opens with no question about its guests: a tap on a free table is its check, and a host or
///   manager says only whose table it is. Its check counts no guests;
/// - a table's order offers no seats and says nothing of how many guests there are: every dish is the
///   table's, an allergy is the table's and a check is not split by seat;
/// - the floor map and the lists say nothing of the guests of a check that counts none.
/// A dish that is on a seat all the same, and a check that was counted before the switch, keep saying so.

const seatsSwitch = ValueKey('seats-enabled');

/// Anything on the screen that says how many guests: "4 guests", "1 guest", the "4p" of the floor map.
final saysHowMany = find.textContaining(RegExp(r'\d+ guests?\b|\d+p\b|\bguests\b'));

/// A phone and a tablet on its side.
const screens = [('a phone', Size(390, 844)), ('a tablet', Size(1100, 800))];

/// The order screen of table A1, a party of two, at a location whose tables have [seats] or not.
Future<Terminal> pumpTable(
  WidgetTester tester, {
  bool seats = false,
  Map<String, dynamic> lines = const {},
  Size? screen,
}) async {
  final t = await terminal(tester);
  if (screen != null) tester.view.physicalSize = screen;
  t.hub.orders.add(table('o1', {...lines}));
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

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// What a tap on a table sets going has been sent, and the screen it opens is up.
Future<void> settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
}

/// An egg roll from the menu's appetizers.
Future<void> addEggRoll(WidgetTester tester) async {
  await tap(tester, find.byKey(const ValueKey('s:dinner/apps')));
  await tap(tester, find.byKey(const ValueKey('e:dinner:1:EGGROLL')));
}

Map<String, dynamic> lastOp(Terminal t) => t.hub.opsFor('o1').last;
Map<String, dynamic> dataOf(Map<String, dynamic> op) => (op['data'] as Map).cast<String, dynamic>();

bool on(WidgetTester tester) => tester.widget<SwitchListTile>(find.byKey(seatsSwitch)).value;

/// A check on the floor map that counts no guests, as one opened with the switch off.
Map<String, dynamic> uncounted(String orderId, String server, String serverId) =>
    seated(orderId, server, serverId)..remove('guests');

void main() {
  group('on Location settings', () {
    testWidgets('guests and seats are on to start; a manager turns them off, and on again, with the one Save', (
      tester,
    ) async {
      final t = await pumpLocation(tester);
      await bringUp(tester, 'seats-enabled');
      expect(on(tester), isTrue);
      expect(find.text('Guests and seats'), findsOneWidget);
      expect(
        find.text('Opening a table asks how many guests; each dish is rung in for a seat, or for the whole table'),
        findsOneWidget,
      );
      // under the courses, on their card: the two halves of how a table's order is taken
      expect(
        tester.getTopLeft(find.byKey(seatsSwitch)).dy,
        greaterThan(tester.getBottomLeft(find.byKey(const ValueKey('course-add'))).dy),
      );
      expect(saveWaiting(tester), isNull);

      await tap(tester, find.byKey(seatsSwitch));
      expect(on(tester), isFalse);
      expect(
        find.text('A table opens without asking how many guests; its order shows no guest count and no seats'),
        findsOneWidget,
      );
      expect((t.hub.seats, t.hub.seatsAuth), (true, null), reason: 'nothing is sent before Save');
      expect(saveWaiting(tester), 'Not saved: guests');

      await saveLocation(tester);
      expect((t.hub.seats, t.hub.seatsAuth), (false, 'Bearer tok-admin'));
      expect(find.text('Guests saved'), findsOneWidget);
      expect(saveWaiting(tester), isNull);
      expect(on(tester), isFalse);
      expect(t.hub.coursing['enabled'], isTrue); // the courses are their own switch

      // put back as it was, it waits no longer; flipped and saved, the guests and the seats are back
      await tap(tester, find.byKey(seatsSwitch));
      expect(saveWaiting(tester), 'Not saved: guests');
      await tap(tester, find.byKey(seatsSwitch));
      expect(saveWaiting(tester), isNull);
      await tap(tester, find.byKey(seatsSwitch));
      await tester.pump(const Duration(seconds: 5)); // the first "saved" has gone
      await saveLocation(tester);
      expect(t.hub.seats, isTrue);
      await stop(tester);
    });

    testWidgets('the courses and the guests are kept by the same Save, each by itself', (tester) async {
      final t = await pumpLocation(tester);
      await tap(tester, find.byKey(const ValueKey('coursing-enabled')));
      await bringUp(tester, 'seats-enabled');
      await tap(tester, find.byKey(seatsSwitch));
      expect(saveWaiting(tester), 'Not saved: courses, guests');
      await saveLocation(tester);
      expect((t.hub.coursing['enabled'], t.hub.seats), (false, false));
      expect(find.text('Courses and guests saved'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a hub older than the setting counts the guests, has seats, and no switch to flip', (tester) async {
      await pumpLocation(tester, setUp: (hub) => hub.seats = null);
      await bringUp(tester, 'seats-enabled');
      expect(on(tester), isTrue);
      expect(tester.widget<SwitchListTile>(find.byKey(seatsSwitch)).onChanged, isNull);
      expect(
        find.text('The hub has not answered about the guests and seats (an older hub: update it)'),
        findsOneWidget,
      );
      await stop(tester);
    });
  });

  group('seating a table where the switch is off', () {
    for (final (name, screen) in screens) {
      testWidgets('a server taps a free table and is in its check: nothing asks how many, on $name', (tester) async {
        final t = await pumpFloor(
          tester,
          amy,
          hub: (hub) {
            hub.seats = false;
            tester.view.physicalSize = screen;
          },
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('A8'));
        await settle(tester);

        // no question at all: the tap is the table's check, hers, and it counts no guests
        expect(find.text('Seat A8'), findsNothing);
        expect(find.byType(OrderScreen), findsOneWidget);
        // (and the map showed the table free: docs/one-tap-one-check.md)
        expect(sentOne(t.hub, 'create').$2, {
          'table': 'A8',
          'order_type': 'dine_in',
          'server': 'Amy',
          'server_id': 's1',
          'free': true,
        });
        expect(t.hub.sent.map((s) => s.$2['kind']), ['create']);

        // and nothing on the order says how many: no seats, no count, no chip for one
        expect(saysHowMany, findsNothing);
        expect(find.byKey(const ValueKey('party-chip')), findsNothing);
        expect(find.text('Seat  '), findsNothing);
        expect(find.byKey(const ValueKey('allergy-chip')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }

    testWidgets('a host is asked whose table it is, and nothing about the guests', (tester) async {
      final t = await pumpFloor(
        tester,
        holly,
        hub: (hub) => hub
          ..seats = false
          ..floor = floorThatMoves({
            'A7': [uncounted('o1', 'Amy', 's1')],
          }),
      );
      await tap(tester, find.text('A8'));
      expect(find.text('Seat A8'), findsOneWidget);
      expect(find.text('Server'), findsOneWidget);
      // no number to step, no numbers to tap, and nobody's tables are counted in guests
      final dialog = find.byType(AlertDialog);
      expect(find.descendant(of: dialog, matching: find.byIcon(Icons.add)), findsNothing);
      expect(find.descendant(of: dialog, matching: find.byIcon(Icons.remove)), findsNothing);
      expect(find.descendant(of: dialog, matching: find.byType(ActionChip)), findsNothing);
      expect(find.descendant(of: dialog, matching: saysHowMany), findsNothing);
      expect(
        find.descendant(of: find.byKey(const ValueKey('server:s1')), matching: find.text('1 table')),
        findsOneWidget,
      );

      // she still has to say whose table it is
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('seat'))).onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('server:s2')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('seat')));
      await settle(tester);
      expect(sentOne(t.hub, 'create').$2, {
        'table': 'A8',
        'order_type': 'dine_in',
        'server': 'Ben',
        'server_id': 's2',
        ...byHolly,
        'free': true,
      });
      expect(find.byType(OrderScreen), findsNothing); // she stays on the floor for the next party
      expect(find.text("A8 is Ben's"), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a party off the waitlist sits down at the table tapped, and its check counts no guests', (
      tester,
    ) async {
      final t = await pumpFloorWith(tester, amy, hub: (hub) => hub.seats = false);
      await seatFromList(tester, 'p1');
      await tester.tap(find.text('A8'));
      await settle(tester);
      expect(find.text('Seat Garcia at A8'), findsNothing);
      final (orderId, data) = sentOne(t.hub, 'create');
      expect(data, {'table': 'A8', 'order_type': 'dine_in', 'server': 'Amy', 'server_id': 's1', 'free': true});
      expect(t.hub.waitPosts.single.$2, {'staff_id': 's1', 'table': 'A8', 'order_id': orderId});
      expect(find.byType(OrderScreen), findsOneWidget);
      expect(saysHowMany, findsNothing);
      await stop(tester);
    });

    testWidgets('a party that joins a seated table is not counted onto its check', (tester) async {
      final t = await pumpFloorWith(
        tester,
        mike,
        hub: (hub) => hub
          ..seats = false
          ..orders.add(checkAt('o1', 'A7', {'M1': line('Egg roll', rank: 1)}, guests: 4)),
      );
      await seatFromList(tester, 'p1');
      await tap(tester, find.text('A7'));
      expect(find.text('A7 is seated'), findsOneWidget);
      expect(find.text('Does Garcia join the table? For a table of their own, tap a free one.'), findsOneWidget);
      expect(find.textContaining('counts'), findsNothing);
      await tap(tester, find.byKey(const ValueKey('party-join')));
      await settle(tester);

      expect(sentTo(t.hub), isEmpty, reason: 'the check is told nothing of its guests');
      expect(t.hub.waitPosts.single.$2, {'staff_id': 's3', 'table': 'A7', 'order_id': 'o1'});
      expect(find.text('Garcia joined A7'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a bar tab sits down at the table tapped, with no question', (tester) async {
      final t = await pumpSeating(tester, amy, hub: (hub) => hub.seats = false);
      await tester.tap(find.text('A8'));
      await settle(tester);
      expect(find.text("Seat Linda's tab at A8"), findsNothing);
      expect(sentTo(t.hub), [
        [
          'b1',
          'set_field',
          {'table': 'A8', 'server': 'Amy', 'server_id': 's1', ...byAmy},
        ],
      ]);
      expect(find.text("Linda's tab sat down at A8"), findsOneWidget);
      await stop(tester);
    });

    testWidgets('with the switch on a table counts as many guests as it has seats, and asks nothing', (tester) async {
      final t = await pumpFloor(tester, amy);
      await tester.pumpAndSettle();
      await tap(tester, find.text('A8'));
      await settle(tester);
      expect(find.byKey(const ValueKey('seat')), findsNothing);
      expect(sentOne(t.hub, 'create').$2['guests'], 4); // a table of four
      expect(find.byType(OrderScreen), findsOneWidget);
      expect(find.text('Seat  '), findsOneWidget);
      await stop(tester);
    });
  });

  group('the setting reaches the order screen', () {
    testWidgets('an order opened after the switch was turned off has no seats and no count of its guests', (
      tester,
    ) async {
      final t = await pumpOrders(tester, [
        table('o1', {'L1': line('Egg roll')}),
      ]);
      t.hub.seats = false;
      await tap(tester, find.text('Table A1'));
      expect(find.byType(OrderScreen), findsOneWidget);
      expect(find.text('Seat  '), findsNothing);
      expect(find.text('Course  '), findsOneWidget); // the courses are their own switch
      expect(saysHowMany, findsNothing); // the check was counted (two guests) before the switch: not said here
      await stop(tester);
    });

    testWidgets('a hub older than the setting, and one that does not answer, leave the seats as they were', (
      tester,
    ) async {
      final t = await pumpOrders(tester, [
        table('o1', {'L1': line('Egg roll')}),
      ]);
      t.hub.seats = null;
      await tap(tester, find.text('Table A1'));
      expect(find.text('Seat  '), findsOneWidget);
      await stop(tester);
    });

    test('the terminal reads it as on from a hub that has no such setting', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final hub = Hub()..seats = null;
      final api = PosApi(
        Settings(device: 't1', endpoints: ['http://hub:8000'], prefs: prefs),
        client: MockClient(hub.handle),
      );
      expect((await api.seats(), await api.seatsSetting()), (true, null));
      hub.seats = false;
      expect((await api.seats(), await api.seatsSetting()), (false, false));
      expect(await api.saveSeats('tok', enabled: true), isTrue);
      expect((hub.seats, hub.seatsAuth), (true, 'Bearer tok'));
    });
  });

  group('the order of a table where the switch is off', () {
    testWidgets('the bar has no seats: a dish is rung in for the table, and says no seat on the check', (tester) async {
      final t = await pumpTable(tester);
      expect(find.text('Seat  '), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Table'), findsNothing);
      expect(find.byTooltip('Add a seat'), findsNothing);
      expect(find.text('Course  '), findsOneWidget);

      await addEggRoll(tester);
      final added = lastOp(t);
      expect(added['kind'], 'add_line');
      expect(dataOf(added).containsKey('seat'), isFalse);
      expect(dataOf(added)['course'], '1');
      // the quantity stands alone in its box: no "table" under it, and no seat
      final box = find.byKey(ValueKey('qty-${dataOf(added)['line_id']}'));
      expect(
        [for (final text in tester.widgetList<Text>(find.descendant(of: box, matching: find.byType(Text)))) text.data],
        ['1×'],
      );
      expect(find.text('table'), findsNothing);
      expect(find.textContaining('seat '), findsNothing);
      await stop(tester);
    });

    testWidgets('with the switch on, the same check says "table" and the seat, as it always did', (tester) async {
      await pumpTable(
        tester,
        seats: true,
        lines: {
          'L1': line('Egg roll'),
          'L2': {...line('Hot tea'), 'seat': null},
        },
      );
      expect(find.text('Seat  '), findsOneWidget);
      expect(find.text('seat 1'), findsOneWidget);
      expect(find.text('table'), findsOneWidget);
      await stop(tester);
    });

    for (final (name, screen) in screens) {
      testWidgets('nothing says how many guests or offers to set it, and nothing is sent about them, on $name', (
        tester,
      ) async {
        // a check that was counted before the switch (two guests): its order says nothing of it all the same
        final t = await pumpTable(tester, screen: screen, lines: {'L1': line('Egg roll')});
        expect(saysHowMany, findsNothing);
        expect(find.byKey(const ValueKey('party-chip')), findsNothing);
        expect(find.byIcon(Icons.group_outlined), findsNothing);
        expect(find.byIcon(Icons.add_circle_outline), findsNothing);
        expect(find.byIcon(Icons.remove_circle_outline), findsNothing);
        // the bar is what is left: the allergy, the guest's number, and the courses, on one line, the
        // courses beginning in view with nothing swiped (the test's letters are twice as wide as real ones)
        final allergy = tester.getRect(find.byKey(const ValueKey('allergy-chip')));
        final guest = tester.getRect(find.byKey(const ValueKey('guest-chip')));
        final course = tester.getRect(find.text('Course  '));
        final first = tester.getRect(find.widgetWithText(ChoiceChip, 'Appetizers'));
        expect((guest.center.dy - allergy.center.dy).abs(), lessThan(2));
        expect((course.center.dy - allergy.center.dy).abs(), lessThan(2));
        expect(allergy.right <= guest.left && guest.right <= course.left && course.right <= first.left, isTrue);
        expect(course.right, lessThanOrEqualTo(screen.width));
        await addEggRoll(tester);
        expect([for (final op in t.hub.opsFor('o1')) op['kind']], ['add_line']);
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }

    testWidgets('the narrowest phone with large type still shows the bar with nothing overflowing', (tester) async {
      final t = await terminal(tester);
      tester.view.physicalSize = const Size(320, 640);
      t.hub.orders.add(table('o1', const {}));
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: OrderScreen(
            api: t.api,
            outbox: t.outbox,
            photos: t.photos,
            orderId: 'o1',
            session: t.session,
            seats: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('allergy-chip')), findsOneWidget);
      expect(saysHowMany, findsNothing);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('a dish rung in on a seat before the switch keeps saying so', (tester) async {
      await pumpTable(
        tester,
        lines: {
          'L1': {...line('Egg roll'), 'seat': 4},
          'L2': {...line('Hot tea'), 'seat': null},
        },
      );
      expect(find.text('seat 4'), findsOneWidget);
      expect(find.text('table'), findsNothing); // the tea is the table's, like every dish here
      expect(saysHowMany, findsNothing);
      await stop(tester);
    });

    testWidgets('with coursing off as well the bar is the allergy and the guest\'s number, and nothing else', (
      tester,
    ) async {
      final t = await terminal(tester);
      t.hub.orders.add(table('o1', const {}));
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(
            api: t.api,
            outbox: t.outbox,
            photos: t.photos,
            orderId: 'o1',
            session: t.session,
            coursing: const Coursing(enabled: false),
            seats: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Course  '), findsNothing);
      final allergy = tester.getCenter(find.byKey(const ValueKey('allergy-chip')));
      final guest = tester.getCenter(find.byKey(const ValueKey('guest-chip')));
      expect((guest.dy - allergy.dy).abs(), lessThan(2));
      expect(allergy.dx, lessThan(guest.dx));
      expect(saysHowMany, findsNothing);
      await stop(tester);
    });

    testWidgets('an allergy is the table\'s: nothing asks whose it is', (tester) async {
      final t = await pumpTable(tester);
      await tap(tester, find.byKey(const ValueKey('allergy-chip')));
      expect(find.text('The whole table cannot have'), findsOneWidget);
      expect(find.byKey(const ValueKey('allergy-who:0')), findsNothing);
      expect(find.byKey(const ValueKey('allergy-who:1')), findsNothing);
      await tap(tester, find.byKey(const ValueKey('allergen:peanut')));
      await tap(tester, find.byKey(const ValueKey('allergy-save')));
      final told = lastOp(t);
      expect(told['kind'], 'allergy');
      expect(dataOf(told).containsKey('seat'), isFalse);
      expect(dataOf(told)['allergens'], ['peanut']);
      expect(find.text('ALLERGY  Table: Peanuts'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('an allergy noted for a seat before the switch can still be changed and taken off', (tester) async {
      final t = await terminal(tester);
      t.hub.orders.add({
        ...table('o1', const {}),
        'allergies': [
          {
            'seat': 2,
            'allergens': ['sesame'],
            'note': '',
          },
        ],
      });
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(
            api: t.api,
            outbox: t.outbox,
            photos: t.photos,
            orderId: 'o1',
            session: t.session,
            seats: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('ALLERGY  Seat 2: Sesame'), findsOneWidget); // never out of sight
      await tap(tester, find.byKey(const ValueKey('allergy-chip')));
      expect(find.byKey(const ValueKey('allergy-who:0')), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('allergy-who:2')));
      expect(find.text('Seat 2 cannot have'), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('allergen:sesame')));
      await tap(tester, find.byKey(const ValueKey('allergy-save')));
      expect(dataOf(lastOp(t)), containsPair('seat', 2));
      expect(dataOf(lastOp(t))['allergens'], isEmpty);
      await stop(tester);
    });
  });

  group('a check that counts no guests says nothing of them elsewhere', () {
    testWidgets('on the floor map its table says how long it has sat, and no "?p"', (tester) async {
      await pumpMap(
        tester,
        more: {
          'B5': [uncounted('o2', 'Ben', 's2')],
        },
      );
      await open(tester, 'Main dining');
      expect(says(tester, 'B5'), ['B5', 'Ben', '0m', '\$10.70']);
      expect(says(tester, 'A7'), contains('4p 0m')); // a check that is counted says so, as before
      expect(find.textContaining('?'), findsNothing);
      await stop(tester);
    });

    testWidgets('a table with two checks lists each by its server, with its guests only where it counts them', (
      tester,
    ) async {
      await pumpFloor(
        tester,
        amy,
        hub: (hub) => hub.floor = floorThatMoves({
          'A7': [seated('o1', 'Amy', 's1', guests: 4), uncounted('o3', 'Ben', 's2')],
        }),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text('A7'));
      expect(find.text('A7 · 4 guests · Amy'), findsOneWidget);
      expect(find.text('A7 · Ben'), findsOneWidget);
      expect(find.textContaining('?'), findsNothing);
      await stop(tester);
    });

    test('a server\'s tables are counted in guests only when their checks are', () {
      expect(const ServerLoad().inWords, 'No tables');
      expect(const ServerLoad(tables: 1).inWords, '1 table');
      expect(const ServerLoad(tables: 3).inWords, '3 tables');
      expect(const ServerLoad(tables: 1, guests: 1).inWords, '1 table · 1 guest');
      expect(const ServerLoad(tables: 3, guests: 11).inWords, '3 tables · 11 guests');
    });
  });

  group('splitting the check of a table with no seats', () {
    Order order({int? seat}) => Order(
      orderId: 'o1',
      status: 'open',
      fields: const {'table': '5', 'guests': 2},
      lines: [
        Line(lineId: 'L1', item: 'Tea', qty: 1, seat: seat, status: 'active'),
        const Line(lineId: 'L2', item: 'Duck', qty: 1, status: 'active'),
      ],
      fired: const {},
    );

    Future<void> pumpSplit(WidgetTester tester, Order order, {required bool bySeat}) async {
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
            bySeat: bySeat,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('By seat is not offered, and nothing says to ring dishes in on seats', (tester) async {
      await pumpSplit(tester, order(), bySeat: false);
      expect(find.byKey(const ValueKey('split-by-seat')), findsNothing);
      expect(find.byKey(const ValueKey('split-evenly')), findsOneWidget);
      expect(find.byKey(const ValueKey('split-one')), findsOneWidget);
      expect(find.textContaining('By seat needs'), findsNothing);
      expect(find.textContaining('Tap dishes to pick them'), findsOneWidget);
    });

    testWidgets('with dishes on seats all the same, By seat is still there', (tester) async {
      await pumpSplit(tester, order(seat: 1), bySeat: false);
      expect(find.byKey(const ValueKey('split-by-seat')), findsOneWidget);
    });

    testWidgets('with the seats on it is offered as before, waiting for dishes on seats', (tester) async {
      await pumpSplit(tester, order(), bySeat: true);
      expect(find.byKey(const ValueKey('split-by-seat')), findsOneWidget);
      expect(find.textContaining('By seat needs dishes rung in on seats.'), findsOneWidget);
    });
  });
}
