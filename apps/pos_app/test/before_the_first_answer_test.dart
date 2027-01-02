import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/roster.dart';
import 'package:pos_app/screens/deliveries_screen.dart';
import 'package:pos_app/screens/expressive.dart';
import 'package:pos_app/screens/not_read.dart';
import 'package:pos_app/screens/pickup_board_screen.dart';

import 'delivery_test.dart' show key;
import 'drivers_test.dart' show bag, cards, tom;
import 'hub.dart';
import 'pickup_board_test.dart' show evening, six, tiles;
import 'reading_nothing_failed_test.dart' show slowTerminal;

/// Two lists that said there was nothing before anybody knew (docs/one-look.md, "A place the hub could not
/// fill"): opened while no hub answers, Deliveries said "Nothing is waiting to leave." and the pickup board
/// "Nothing is ready yet.". They show the orders as the list of checks last read them, and where this device has
/// read none they say so.
void main() {
  Future<void> openDeliveries(WidgetTester tester, Terminal t) => tester.pumpWidget(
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

  Future<void> openBoard(WidgetTester tester, Terminal t) => tester.pumpWidget(
    MaterialApp(
      home: PickupBoardScreen(api: t.api, now: () => six),
    ),
  );

  final reading = find.byType(ExpressiveLoadingIndicator);

  Future<void> answered(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  group('Deliveries', () {
    testWidgets('stand from the first frame as the list of checks last read them, with no reading mark', (
      tester,
    ) async {
      final (t, slow) = await slowTerminal(tester, (_) => true);
      t.hub.orders.addAll([bag('w2', 12), bag('t1', 14, driver: tom)]);
      await t.api.listOrders(status: 'open');
      slow.hold();
      await openDeliveries(tester, t);
      expect(reading, findsNothing);
      expect(cards(tester, 'waiting'), ['w2']);
      expect(cards(tester, 'out'), ['t1']);
      slow.answer();
      await answered(tester);
      expect(cards(tester, 'waiting'), ['w2']);
      expect(cards(tester, 'out'), ['t1']);
      await stop(tester);
    });

    testWidgets('opened while no hub answers, they show what was read last and the bar says it may be behind', (
      tester,
    ) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      t.hub.orders.addAll([bag('w2', 12), bag('t1', 14, driver: tom)]);
      await t.api.listOrders(status: 'open');
      slow.away = (_) => true;
      await openDeliveries(tester, t);
      await answered(tester);
      expect(cards(tester, 'waiting'), ['w2']);
      expect(cards(tester, 'out'), ['t1']);
      expect(key('deliveries-away'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('never read here, they say that and not that nothing waits, and Try again asks', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => true);
      t.hub.orders.addAll([bag('w2', 12)]);
      slow.away = (_) => true;
      await openDeliveries(tester, t);
      await answered(tester);
      expect(tester.widget<NotRead>(key('deliveries-not-read')).words, 'The deliveries could not be read.');
      expect(find.text('Nothing is waiting to leave.'), findsNothing);
      expect(
        tester.widget<Text>(key('deliveries-away')).data,
        'The hub is not answering',
        reason: 'and nothing of "may be behind": nothing is shown',
      );

      // a press shows that it is asking, and the words are back when there is still no answer
      slow.hold();
      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect((key('deliveries-not-read').evaluate().length, reading.evaluate().length), (0, 1));
      slow.answer();
      await answered(tester);
      expect((key('deliveries-not-read').evaluate().length, reading.evaluate().length), (1, 0));

      slow.away = (_) => false;
      await tester.tap(find.text('Try again'));
      await answered(tester);
      expect(key('deliveries-not-read'), findsNothing);
      expect(cards(tester, 'waiting'), ['w2']);
      await stop(tester);
    });

    testWidgets('what a hub says that would not give them is said in its own words, never that no hub answers', (
      tester,
    ) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      t.hub.orders.addAll([bag('w2', 12)]);
      http.Response? refused(Uri url) =>
          url.path == '/orders' ? http.Response('{"detail": "This screen is not enrolled."}', 403) : null;
      slow.refuse = refused;
      await openDeliveries(tester, t);
      await answered(tester);
      expect(
        tester.widget<NotRead>(key('deliveries-not-read')).words,
        'The deliveries could not be read. The hub said: This screen is not enrolled.',
      );
      expect(key('deliveries-away'), findsNothing);

      // and once they are read, what it says later stands in the bar and the lists stay
      slow.refuse = (_) => null;
      await tester.pump(const Duration(seconds: 4));
      await answered(tester);
      expect(cards(tester, 'waiting'), ['w2']);
      slow.refuse = refused;
      await tester.pump(const Duration(seconds: 40));
      await answered(tester);
      expect(cards(tester, 'waiting'), ['w2']);
      expect(tester.widget<Text>(key('deliveries-away')).data, 'This screen is not enrolled.');
      await stop(tester);
    });

    testWidgets('they come by themselves once a hub answers', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      t.hub.orders.addAll([bag('w2', 12)]);
      slow.away = (_) => true;
      await openDeliveries(tester, t);
      await answered(tester);
      expect(key('deliveries-not-read'), findsOneWidget);
      slow.away = (_) => false;
      await tester.pump(const Duration(seconds: 4));
      await answered(tester);
      expect(cards(tester, 'waiting'), ['w2']);
      await stop(tester);
    });
  });

  group('The pickup board', () {
    testWidgets('never read here, it does not say that nothing is ready', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      t.hub.orders.addAll(evening());
      slow.away = (_) => true;
      await openBoard(tester, t);
      await answered(tester);
      expect(find.text('Nothing is ready yet.'), findsNothing);
      expect(find.text('Nothing is being made right now.'), findsNothing);
      expect(tester.widget<Text>(key('board-away')).data, 'The orders could not be read. The hub is not answering.');

      slow.away = (_) => false;
      await tester.pump(const Duration(seconds: 4));
      await answered(tester);
      expect(tiles(tester, 'board-ready'), ['3 ana', '5 Sam']);
      expect(key('board-away'), findsNothing);
      await stop(tester);
    });

    testWidgets('while the hub is asked for the first time it claims nothing either', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => true);
      slow.hold();
      await openBoard(tester, t);
      await answered(tester);
      expect(find.text('Nothing is ready yet.'), findsNothing);
      slow.answer();
      await answered(tester);
      expect(find.text('Nothing is ready yet.'), findsOneWidget, reason: 'now it is known');
      await stop(tester);
    });

    testWidgets('stands from the first frame as the orders were last read here', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      t.hub.orders.addAll(evening());
      await t.api.listOrders(status: 'open');
      slow.away = (_) => true;
      await openBoard(tester, t);
      expect(tiles(tester, 'board-ready'), ['3 ana', '5 Sam']);
      await answered(tester);
      expect(tester.widget<Text>(key('board-away')).data, 'This board may be behind. The hub is not answering.');
      await stop(tester);
    });
  });
}
