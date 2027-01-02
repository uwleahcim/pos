import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/clock.dart' show clockTime;
import 'package:pos_app/roster.dart';
import 'package:pos_app/screens/deliveries_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/session.dart';

import 'catering_test.dart' show dataOf, kinds, said, tapKey;
import 'delivery_board_test.dart' show ms, reyes, takenOut, zhang;
import 'delivery_test.dart' show key, soon, stand;
import 'drivers_test.dart' show bag, cards, heading, openDeliveries, tom, words;
import 'hub.dart';
import 'shipday_test.dart' show richOf;

/// One Deliveries screen (docs/delivery.md, "One screen with Shipday"): the POS's own deliveries and
/// Shipday's together, every delivery once. A check that is a delivery in Shipday is one card that says
/// both and has the buttons of both, and Delivered on it closes the check and ends the delivery in Shipday.
/// How the two lists are put together is in delivery_board_test.dart; what each half did by itself before
/// is in drivers_test.dart and shipday_test.dart. Every Shipday here is the test hub's own picture.

const manager = Staff(staffId: 's3', name: 'Mike', role: 'manager', method: 'pin');
const tall = Size(390, 2600);

/// The Deliveries screen, opened from the list of checks, on a hub whose staff has drivers, with [orders]
/// open and [picture] as what the hub says of Shipday. [alone] puts the screen up by itself: the way to it
/// is not what a test of how it fits is about.
Future<Terminal> pumpBoth(
  WidgetTester tester, {
  required List<Map<String, dynamic>> orders,
  required Map<String, dynamic> picture,
  Staff who = manager,
  Size? size = tall,
  double? type,
  bool alone = false,
}) async {
  final t = await stand(tester, size: size);
  t.session.staff = who;
  t.hub
    ..withDrivers()
    ..keepsStages = true
    ..orders.addAll(orders)
    ..shipday = picture;
  if (type != null) {
    tester.platformDispatcher.textScaleFactorTestValue = type;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  if (alone) {
    await tester.pumpWidget(
      MaterialApp(
        home: DeliveriesScreen(
          api: t.api,
          outbox: t.outbox,
          session: t.session,
          roster: Roster.none,
          onOpen: (_) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    return t;
  }
  await pumpOrdersOn(tester, t);
  await openDeliveries(tester);
  return t;
}

Map<String, dynamic> stands(
  List<Map<String, dynamic>> orders, {
  List<String>? can = const ['driver', 'status', 'ready'],
}) => Hub.shipdayStands(drivers: [reyes, zhang], orders: orders, can: can);

/// Whether [inner] is on the card [card].
Finder on(String card, String inner) => find.descendant(of: key(card), matching: key(inner));

/// The time the screen reads again by itself, and what it then draws.
Future<void> later(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

void main() {
  group('one card for a check that is a delivery in Shipday', () {
    testWidgets('it says what the POS says and what Shipday says, with the buttons of both', (tester) async {
      await pumpBoth(
        tester,
        orders: [bag('w1', 11), bag('w2', 12)],
        picture: stands([Hub.shipdayOrder(7001, '1270166229', placedMs: ms(18), check: Hub.shipdayCheck('w1', 11))]),
      );
      expect(cards(tester, 'waiting'), ['w1', 'w2']);
      expect(key('shipday-order-7001'), findsNothing); // not a second time, as Shipday's own
      expect(heading(tester, 'shipday-drivers'), 'Shipday drivers on shift · 2');
      expect(heading(tester, 'deliveries-waiting'), 'Waiting · 2');
      expect(heading(tester, 'deliveries-given'), 'With a Shipday driver · 0');
      expect(heading(tester, 'deliveries-out'), 'Out · 0');
      expect(richOf(tester, 'shipday-progress-7001'), 'Shipday: No driver · placed ${clockTime(ms(18))}');
      for (final button in ['shipday-give-7001', 'shipday-ready-7001', 'shipday-mark-7001', 'open-w1']) {
        expect(on('waiting-w1', button), findsOneWidget, reason: button);
      }
      expect(find.descendant(of: key('waiting-w1'), matching: find.text('Shipday no. 1270166229')), findsOneWidget);
      expect(key('shipday-not-w1'), findsNothing);
      // the other is the POS's alone, and says so
      expect(said(tester, 'shipday-not-w2'), 'Not in Shipday');
      expect(on('waiting-w2', 'shipday-give-7001'), findsNothing);
      // a bag that has not left has no Delivered: that is for one somebody took
      expect(key('delivered-w1'), findsNothing);
      await stop(tester);
    });

    testWidgets('what Shipday says of a bag starts under the bag\'s name: no room is kept before it for a mark', (
      tester,
    ) async {
      // a ring to tick stood before a bag's name, and what is under the name was moved in by its width
      await pumpBoth(
        tester,
        orders: [bag('w1', 11)],
        picture: stands([Hub.shipdayOrder(7001, '1270166229', check: Hub.shipdayCheck('w1', 11))]),
      );
      final name = tester.getTopLeft(find.descendant(of: key('waiting-w1'), matching: find.bySubtype<Text>()).first).dx;
      expect(name - tester.getRect(key('waiting-w1')).left, 12);
      expect(tester.getTopLeft(key('shipday-progress-7001')).dx, name);
      expect(tester.getTopLeft(key('shipday-give-7001')).dx, name);
      await stop(tester);
    });

    testWidgets('Give to a driver on the card gives it in Shipday, and the card stands under that driver\'s heading', (
      tester,
    ) async {
      final t = await pumpBoth(
        tester,
        orders: [bag('w1', 11), bag('w2', 12)],
        picture: stands([Hub.shipdayOrder(7001, '1270166229', check: Hub.shipdayCheck('w1', 11))]),
      );
      await tapKey(tester, 'shipday-give-7001');
      await tapKey(tester, 'shipday-pick-502');
      expect(t.hub.shipdayChanges, ['give 7001 502 s3']);
      expect(said(tester, 'shipday-said-words'), 'Given to Wei Zhang.');
      expect(t.hub.opsFor('w1'), isEmpty); // the check is as it was: the POS did not send it out
      expect(heading(tester, 'deliveries-waiting'), 'Waiting · 1');
      expect(heading(tester, 'deliveries-given'), 'With a Shipday driver · 1');
      expect(cards(tester, 'waiting'), ['w2', 'w1']); // w2 still waits; w1 under With a Shipday driver
      expect(richOf(tester, 'shipday-progress-7001'), startsWith('Shipday: Wei Zhang'));
      expect(on('waiting-w1', 'shipday-take-7001'), findsOneWidget);
      // one a Shipday driver has is not picked to leave with the POS's own staff by a tap on it
      await tapKey(tester, 'waiting-w1');
      expect(key('deliveries-send'), findsNothing);

      await tapKey(tester, 'shipday-take-7001');
      await tapKey(tester, 'shipday-back-yes');
      expect(t.hub.shipdayChanges.last, 'back 7001 502 s3');
      expect(heading(tester, 'deliveries-waiting'), 'Waiting · 2');
      expect(heading(tester, 'deliveries-given'), 'With a Shipday driver · 0');
      await stop(tester);
    });

    testWidgets('what somebody does in Shipday\'s own app moves the card here', (tester) async {
      final t = await pumpBoth(
        tester,
        orders: [bag('w1', 11)],
        picture: stands([Hub.shipdayOrder(7001, '1270166229', check: Hub.shipdayCheck('w1', 11))]),
      );
      expect(heading(tester, 'deliveries-waiting'), 'Waiting · 1');
      // a driver takes it in Shipday's app
      t.hub.shipday = stands([
        Hub.shipdayOrder(
          7001,
          '1270166229',
          state: 'STARTED',
          driver: reyes,
          startedMs: ms(18, 5),
          check: Hub.shipdayCheck('w1', 11),
        ),
      ]);
      await later(tester);
      expect(heading(tester, 'deliveries-waiting'), 'Waiting · 0');
      expect(heading(tester, 'deliveries-given'), 'With a Shipday driver · 1');
      expect(richOf(tester, 'shipday-progress-7001'), 'Shipday: Tom Reyes · started ${clockTime(ms(18, 5))}');
      // and picks it up, before the hub has moved the check: it is out all the same, with Shipday's driver
      t.hub.shipday = stands([
        Hub.shipdayOrder(
          7001,
          '1270166229',
          state: 'PICKED_UP',
          driver: reyes,
          pickedUpMs: ms(18, 20),
          etaMs: ms(18, 38),
          check: Hub.shipdayCheck('w1', 11),
        ),
      ]);
      await later(tester);
      expect(heading(tester, 'deliveries-given'), 'With a Shipday driver · 0');
      expect(heading(tester, 'deliveries-out'), 'Out · 1');
      expect(words(tester, 'driver-load:shipday:501'), 'Tom Reyes (Shipday) · 1 out · since ${clockTime(ms(18, 20))}');
      expect(cards(tester, 'out'), ['w1']);
      expect(
        richOf(tester, 'shipday-progress-7001'),
        'Shipday: Tom Reyes · picked up ${clockTime(ms(18, 20))} · there about ${clockTime(ms(18, 38))}',
      );
      // the POS never sent it out, so it has nowhere to come back to here
      expect(key('delivered-w1'), findsOneWidget);
      expect(key('back-w1'), findsNothing);
      // delivered in Shipday's app: the hub closes the check, and it is off the screen
      t.hub
        ..orders.clear()
        ..shipday = stands(const []);
      await later(tester);
      expect(heading(tester, 'deliveries-out'), 'Out · 0');
      expect(cards(tester, 'out'), isEmpty);
      await stop(tester);
    });

    testWidgets('the POS\'s own staff take one that is in Shipday: Out with…, and the bag is theirs', (tester) async {
      final t = await pumpBoth(
        tester,
        orders: [bag('w1', 11)],
        picture: stands([Hub.shipdayOrder(7001, '1270166229', check: Hub.shipdayCheck('w1', 11))]),
      );
      // (a tap on the card's words: on a phone the middle of this card is one of its Shipday buttons)
      await tester.tap(find.descendant(of: key('waiting-w1'), matching: find.bySubtype<Text>()).first);
      await tester.pumpAndSettle();
      await tapKey(tester, 'deliveries-send');
      await tapKey(tester, 'driver:d1');
      final left = dataOf(t.hub, 'set_field', 'w1');
      expect((left['stage'], left['driver'], left['driver_id'], left['by_id']), ('out', 'Tom', 'd1', 's3'));
      expect(t.hub.shipdayChanges, isEmpty); // Shipday is told nothing by that
      await later(tester);
      expect(cards(tester, 'out'), ['w1']);
      expect(words(tester, 'driver-load:d1'), startsWith('Tom · 1 out'));
      // the bag is gone: nothing more to hand to a Shipday driver or to say ready; it can still be ended
      expect(on('out-w1', 'shipday-progress-7001'), findsOneWidget);
      expect(key('shipday-give-7001'), findsNothing);
      expect(key('shipday-ready-7001'), findsNothing);
      for (final button in ['delivered-w1', 'back-w1', 'shipday-mark-7001']) {
        expect(on('out-w1', button), findsOneWidget, reason: button);
      }
      await stop(tester);
    });
  });

  group('who has what out', () {
    testWidgets('the POS\'s drivers and Shipday\'s, each with their bags, and Shipday\'s own deliveries among them', (
      tester,
    ) async {
      await pumpBoth(
        tester,
        orders: [
          bag('t1', 14, driver: tom, left: 40),
          takenOut('s1', 15, left: 25),
        ],
        picture: stands([
          Hub.shipdayOrder(7002, 'A-2', state: 'PICKED_UP', driver: reyes, check: Hub.shipdayCheck('s1', 15)),
          Hub.shipdayOrder(
            7003,
            'A-3',
            name: 'Mei Lin',
            state: 'PICKED_UP',
            driver: reyes,
            pickedUpMs: soon.subtract(const Duration(minutes: 10)).millisecondsSinceEpoch,
          ),
          Hub.shipdayOrder(7004, 'A-4', name: 'Raj Patel', state: 'NOT_ACCEPTED', driver: zhang, assignedMs: ms(18)),
        ]),
      );
      expect(heading(tester, 'deliveries-out'), 'Out · 3');
      expect(words(tester, 'driver-load:d1'), startsWith('Tom · 1 out · since '));
      expect(words(tester, 'driver-load:shipday:501'), startsWith('Tom Reyes (Shipday) · 2 out · since '));
      expect(cards(tester, 'out'), ['t1', 's1']);
      // the one Shipday has that is on no check here is under its driver, as Shipday's own card
      expect(key('shipday-order-7003'), findsOneWidget);
      expect(
        tester.getTopLeft(key('shipday-order-7003')).dy,
        greaterThan(tester.getTopLeft(key('out-s1')).dy),
        reason: 'the bag that left first is on top',
      );
      // one given and not picked up is not out yet
      expect(heading(tester, 'deliveries-given'), 'With a Shipday driver · 1');
      expect(tester.getTopLeft(key('shipday-order-7004')).dy, lessThan(tester.getTopLeft(key('deliveries-out')).dy));
      expect(on('shipday-order-7004', 'shipday-nocheck-7004'), findsOneWidget);
      // and its driver has not taken it yet: the state is in amber
      final fills = [
        for (final box in tester.widgetList<Container>(
          find.descendant(of: key('shipday-order-7004'), matching: find.byType(Container)),
        ))
          if (box.decoration case BoxDecoration(:final color?)) color,
      ];
      expect(fills, contains(PosColors.light.waiting));
      await stop(tester);
    });

    testWidgets('a Shipday driver nobody named, and a state this app has no heading for', (tester) async {
      await pumpBoth(
        tester,
        orders: const [],
        picture: stands([
          Hub.shipdayOrder(7008, 'A-8', state: 'PICKED_UP'),
          Hub.shipdayOrder(7007, 'A-7', state: 'SOMETHING_NEW', driver: reyes),
        ]),
      );
      expect(words(tester, 'driver-load:shipday'), startsWith('A Shipday driver · 1 out'));
      expect(heading(tester, 'shipday-others'), 'Other, in Shipday · 1');
      expect(key('shipday-order-7007'), findsOneWidget);
      await stop(tester);
    });
  });

  group('Delivered on a check that is a delivery in Shipday', () {
    final nobodyHas = stands([Hub.shipdayOrder(7001, '1270166229', check: Hub.shipdayCheck('t1', 14))]);

    testWidgets('it asks once, closes the check and ends the delivery in Shipday as delivered', (tester) async {
      final t = await pumpBoth(
        tester,
        orders: [
          bag('t1', 14, driver: tom),
          bag('t2', 15, driver: tom),
        ],
        picture: nobodyHas,
      );
      await tapKey(tester, 'delivered-t1');
      expect(key('deliveries-delivered'), findsOneWidget);
      expect(
        said(tester, 'deliveries-delivered-words'),
        "#14 Linda is closed as delivered, and its delivery leaves Shipday's active deliveries as Delivered. "
        'That cannot be taken back from the POS.',
      );
      expect(t.hub.opsFor('t1'), isEmpty);
      expect(t.hub.shipdayChanges, isEmpty);
      await tapKey(tester, 'deliveries-delivered-yes');
      expect(kinds(t.hub, 't1'), ['set_field', 'close']);
      expect(dataOf(t.hub, 'set_field', 't1'), containsPair('stage', 'picked_up'));
      expect(t.hub.shipdayChanges, ['mark 7001 ALREADY_DELIVERED s3 was NOT_ASSIGNED']);
      expect(said(tester, 'shipday-said-words'), 'Delivered. Shipday has it as delivered too.');
      await later(tester);
      expect(cards(tester, 'out'), ['t2']);
      expect(key('shipday-order-7001'), findsNothing); // it is among the finished ones
      expect(find.text('Finished in Shipday today · 1'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('Cancel does neither', (tester) async {
      final t = await pumpBoth(
        tester,
        orders: [bag('t1', 14, driver: tom)],
        picture: nobodyHas,
      );
      await tapKey(tester, 'delivered-t1');
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.opsFor('t1'), isEmpty);
      expect(t.hub.shipdayChanges, isEmpty);
      expect(cards(tester, 'out'), ['t1']);
      await stop(tester);
    });

    testWidgets('money still due is asked for next; backed out of, nothing is written and Shipday is told nothing', (
      tester,
    ) async {
      final t = await pumpBoth(
        tester,
        orders: [bag('t1', 14, driver: tom, due: '21.40')],
        picture: nobodyHas,
      );
      await tapKey(tester, 'delivered-t1');
      await tapKey(tester, 'deliveries-delivered-yes');
      expect(find.byType(AlertDialog), findsOneWidget); // the money
      expect(key('deliveries-delivered'), findsNothing);
      expect(t.hub.opsFor('t1'), isEmpty);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.opsFor('t1'), isEmpty);
      expect(t.hub.shipdayChanges, isEmpty);
      expect(cards(tester, 'out'), ['t1']);
      await stop(tester);
    });

    testWidgets('one of Shipday\'s drivers has it: Delivered here ends it for them too', (tester) async {
      final t = await pumpBoth(
        tester,
        orders: [takenOut('s1', 15)],
        picture: stands([
          Hub.shipdayOrder(
            7003,
            '1270166231',
            state: 'PICKED_UP',
            driver: reyes,
            pickedUpMs: ms(18, 10),
            check: Hub.shipdayCheck('s1', 15),
          ),
        ]),
      );
      expect(words(tester, 'driver-load:shipday:501'), startsWith('Tom Reyes (Shipday) · 1 out'));
      await tapKey(tester, 'delivered-s1');
      await tapKey(tester, 'deliveries-delivered-yes');
      expect(kinds(t.hub, 's1'), ['set_field', 'close']);
      expect(t.hub.shipdayChanges, ['mark 7003 ALREADY_DELIVERED s3 was PICKED_UP']);
      await stop(tester);
    });

    testWidgets(
      'Shipday would not: the check is closed all the same, the screen says so, and the delivery stays listed',
      (tester) async {
        final t = await pumpBoth(
          tester,
          orders: [bag('t1', 14, driver: tom)],
          picture: nobodyHas,
        );
        t.hub.shipdayChangeSays = {
          'sent': true,
          'reason': 'rejected',
          'said': 'Shipday would not do it (400)',
          'told': 'Order has no carrier.',
        };
        await tapKey(tester, 'delivered-t1');
        await tapKey(tester, 'deliveries-delivered-yes');
        expect(kinds(t.hub, 't1'), ['set_field', 'close']);
        expect(t.hub.shipdayChanges, ['mark 7001 ALREADY_DELIVERED s3 was NOT_ASSIGNED']);
        expect(
          said(tester, 'shipday-said-words'),
          'The check is closed as delivered. The delivery in Shipday is not: Shipday would not do it: '
          '"Order has no carrier."',
        );
        await later(tester);
        // off the POS's own, and still there as Shipday's, to be ended with Mark…
        expect(cards(tester, 'out'), isEmpty);
        expect(key('shipday-order-7001'), findsOneWidget);
        expect(on('shipday-order-7001', 'shipday-mark-7001'), findsOneWidget);
        await stop(tester);
      },
    );

    testWidgets('a hub that does not answer about Shipday: the check is closed, and the screen says to look', (
      tester,
    ) async {
      final t = await pumpBoth(
        tester,
        orders: [bag('t1', 14, driver: tom)],
        picture: nobodyHas,
      );
      t.hub.shipdayChangeStatus = 500;
      await tapKey(tester, 'delivered-t1');
      await tapKey(tester, 'deliveries-delivered-yes');
      expect(kinds(t.hub, 't1'), ['set_field', 'close']);
      expect(
        said(tester, 'shipday-said-words'),
        'The check is closed as delivered. The delivery in Shipday may not be: Something went wrong on '
        'the hub. It may have been done: look before trying again.',
      );
      expect(tester.takeException(), isNull);
      await stop(tester);
    });
  });

  group('Delivered where Shipday has nothing to be told', () {
    testWidgets('a check that is not in Shipday closes as before, with no question', (tester) async {
      final t = await pumpBoth(
        tester,
        orders: [bag('t1', 14, driver: tom)],
        picture: stands([Hub.shipdayOrder(7001, 'A-1')]), // Shipday has another, on no check here
      );
      await tapKey(tester, 'delivered-t1');
      expect(find.byType(AlertDialog), findsNothing);
      expect(kinds(t.hub, 't1'), ['set_field', 'close']);
      expect(t.hub.shipdayChanges, isEmpty);
      await stop(tester);
    });

    testWidgets('a hub that only reads Shipday, or one that does not mark, tells it nothing', (tester) async {
      for (final can in <List<String>?>[
        null,
        const ['driver'],
      ]) {
        final t = await pumpBoth(
          tester,
          orders: [bag('t1', 14, driver: tom)],
          picture: stands([Hub.shipdayOrder(7001, 'A-1', check: Hub.shipdayCheck('t1', 14))], can: can),
        );
        expect(on('out-t1', 'shipday-progress-7001'), findsOneWidget);
        await tapKey(tester, 'delivered-t1');
        expect(find.byType(AlertDialog), findsNothing, reason: '$can');
        expect(kinds(t.hub, 't1'), ['set_field', 'close']);
        expect(t.hub.shipdayChanges, isEmpty);
        await stop(tester);
      }
    });

    testWidgets('a delivery that cannot be marked delivered from where it stands is left to Shipday', (tester) async {
      // the hub lists no step for it: one it is unsure of
      final t = await pumpBoth(
        tester,
        orders: [bag('t1', 14, driver: tom)],
        picture: stands([
          Hub.shipdayOrder(
            7001,
            'A-1',
            state: 'NOT_ACCEPTED',
            driver: reyes,
            steps: const [],
            check: Hub.shipdayCheck('t1', 14),
          ),
        ]),
      );
      await tapKey(tester, 'delivered-t1');
      expect(find.byType(AlertDialog), findsNothing);
      expect(kinds(t.hub, 't1'), ['set_field', 'close']);
      expect(t.hub.shipdayChanges, isEmpty);
      await stop(tester);
    });
  });

  group('it fits', () {
    final busy = stands([
      Hub.shipdayOrder(7001, '1270166229', placedMs: ms(18), check: Hub.shipdayCheck('w1', 11)),
      Hub.shipdayOrder(
        7002,
        '1270166230',
        state: 'NOT_ACCEPTED',
        driver: reyes,
        assignedMs: ms(18, 6),
        check: Hub.shipdayCheck('w2', 12, by: 'phone'),
      ),
      Hub.shipdayOrder(
        7003,
        '1270166231',
        state: 'PICKED_UP',
        driver: reyes,
        pickedUpMs: ms(18, 10),
        etaMs: ms(18, 24),
        check: Hub.shipdayCheck('s1', 15),
      ),
      Hub.shipdayOrder(7004, 'A-55', name: 'Mei Lin', state: 'STARTED', driver: zhang, startedMs: ms(18, 12)),
    ], can: Hub.shipdayCanSend)..['unsent'] = [Hub.shipdayUnsent('w3', 13)];
    List<Map<String, dynamic>> orders() => [
      bag('w1', 11, name: 'Bartholomew Featherstonehaugh', address: '1204 North Washington Street, Apartment 12B'),
      bag('w2', 12),
      bag('w3', 13),
      bag('t1', 14, driver: tom),
      takenOut('s1', 15),
    ];

    testWidgets('the narrowest phone with large type: every card whole, nothing cut off', (tester) async {
      await pumpBoth(tester, orders: orders(), picture: busy, size: const Size(320, 640), type: 1.6, alone: true);
      final list = find.byType(Scrollable).first;
      for (final card in ['waiting-w1', 'waiting-w3', 'waiting-w2', 'shipday-order-7004', 'out-t1', 'out-s1']) {
        await tester.scrollUntilVisible(key(card), 200, scrollable: list, maxScrolls: 200);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: card);
        expect(tester.getSize(key(card)).width, lessThanOrEqualTo(320));
        // Send to Shipday is on the card of the one that is not there
        if (card == 'waiting-w3') {
          await tester.scrollUntilVisible(key('shipday-send-w3'), 100, scrollable: list, maxScrolls: 200);
          expect(on('waiting-w3', 'shipday-send-w3'), findsOneWidget);
        }
      }
      await stop(tester);
    });

    testWidgets('a tablet: what waits on the left, who has what on the right', (tester) async {
      await pumpBoth(tester, orders: orders(), picture: busy, size: const Size(1100, 800));
      expect(tester.takeException(), isNull);
      for (final left in ['shipday-drivers', 'deliveries-waiting', 'waiting-w1', 'waiting-w3']) {
        expect(on('deliveries-left', left), findsOneWidget, reason: left);
      }
      for (final right in ['deliveries-given', 'waiting-w2', 'shipday-order-7004', 'deliveries-out', 'out-t1']) {
        expect(on('deliveries-right', right), findsOneWidget, reason: right);
      }
      await stop(tester);
    });
  });
}
