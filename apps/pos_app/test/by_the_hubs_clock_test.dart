import 'dart:io' show HttpDate;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/kitchen_screen.dart';
import 'package:pos_app/screens/pickup_board_screen.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'kitchen_screen_test.dart' show dish, names;
import 'pickup_board_test.dart' show away, tiles;
import 'quote_times_test.dart' show quoted;

/// The screens that stand in the kitchen and at the counter go by the hub's clock (docs/kitchen-screens.md,
/// docs/pickup-board.md). A ticket's minutes count from the moment the hub has for the send, and an order
/// sent ahead comes on when the hub prints its ticket: a device whose own clock is off said both older or
/// younger than they are, by as much as it was off (audit of 2026-12-24, part 3).
///
/// Nothing here goes by the calendar: every moment is so long before or after the test's own "now".

const fiveMinutes = Duration(minutes: 5);

/// A screen's api and its hub, whose clock is [ahead] of this device's own (behind it, when negative). Every
/// answer says when the hub sent it, as a hub's does.
Future<(Hub, PosApi, Outbox)> deviceWithHub(WidgetTester tester, {required Duration ahead}) async {
  SharedPreferences.setMockInitialValues({});
  final settings = Settings(device: 'k1', endpoints: ['http://hub:8000'], prefs: await SharedPreferences.getInstance());
  final hub = Hub();
  final api = PosApi(
    settings,
    client: MockClient((request) async {
      final answer = await hub.handle(request);
      return http.Response.bytes(
        answer.bodyBytes,
        answer.statusCode,
        headers: {...answer.headers, 'date': HttpDate.format(DateTime.now().add(ahead))},
      );
    }),
  )..offThread = atOnce;
  tester.view
    ..physicalSize = const Size(1100, 800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return (hub, api, Outbox(api, settings, store: MemoryStore()));
}

/// A table's dish, sent to the wok at [since].
Map<String, dynamic> sent(String orderId, DateTime since) => {
  'order_id': orderId,
  'since_ms': since.millisecondsSinceEpoch,
  'table': '12',
  'tab': '',
  'order_no': null,
  'customer': '',
  'to_go': false,
  'channel': '',
  'promised_ms': null,
  'server': 'Amy',
  'guests': 2,
  'course': '',
  'allergies': <String>[],
  'also_at': <String>[],
  'lines': [dish('a', 'Beef Lo Mein')],
};

Future<void> pumpKitchen(WidgetTester tester, PosApi api, Outbox outbox) async {
  await tester.pumpWidget(
    MaterialApp(
      // as the gate builds it: with no clock handed in
      home: KitchenScreen(api: api, outbox: outbox, stations: const ['wok'], onStaff: () {}),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> pumpBoard(WidgetTester tester, PosApi api) async {
  await tester.pumpWidget(
    MaterialApp(
      home: PickupBoardScreen(api: api, onStaff: () {}),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  group('a kitchen screen counts a ticket\'s minutes by the hub\'s clock', () {
    testWidgets('on a device five minutes behind, a ticket sent 7 minutes ago says 7, not 2', (tester) async {
      final (hub, api, outbox) = await deviceWithHub(tester, ahead: fiveMinutes);
      final hubNow = DateTime.now().add(fiveMinutes);
      hub
        ..stations = {...names}
        ..kitchen = [sent('o1', hubNow.subtract(const Duration(minutes: 7, seconds: 30)))];
      await pumpKitchen(tester, api, outbox);
      expect(find.text('7 min'), findsOneWidget);
      expect(find.text('2 min'), findsNothing);
      await away(tester);
      outbox.dispose();
    });

    testWidgets('on a device five minutes ahead, a ticket sent 2 minutes ago says 2, not 7', (tester) async {
      final (hub, api, outbox) = await deviceWithHub(tester, ahead: -fiveMinutes);
      final hubNow = DateTime.now().subtract(fiveMinutes);
      hub
        ..stations = {...names}
        ..kitchen = [sent('o1', hubNow.subtract(const Duration(minutes: 2, seconds: 30)))];
      await pumpKitchen(tester, api, outbox);
      expect(find.text('2 min'), findsOneWidget);
      expect(find.text('7 min'), findsNothing);
      await away(tester);
      outbox.dispose();
    });
  });

  group('the pickup board puts an order sent ahead on when the hub prints its ticket', () {
    // quoted 20 minutes: its ticket prints 20 minutes before the time it is for
    Map<String, dynamic> ahead(DateTime printsAt) => quoted(
      'o2',
      no: 2,
      name: 'Wei Zhang',
      channel: 'phone',
      quote: 20,
      at: printsAt.add(const Duration(minutes: 20)).millisecondsSinceEpoch,
      forLater: true,
      fired: true,
    );

    testWidgets('on a device five minutes behind, a ticket the hub printed 2 minutes ago is on the board', (
      tester,
    ) async {
      final (hub, api, outbox) = await deviceWithHub(tester, ahead: fiveMinutes);
      final hubNow = DateTime.now().add(fiveMinutes);
      hub.orders.add(ahead(hubNow.subtract(const Duration(minutes: 2, seconds: 30))));
      await pumpBoard(tester, api);
      expect(tiles(tester, 'board-made'), ['2 Wei']);
      await away(tester);
      outbox.dispose();
    });

    testWidgets('on a device five minutes ahead, a ticket the hub prints in 2 minutes is not on it yet', (
      tester,
    ) async {
      final (hub, api, outbox) = await deviceWithHub(tester, ahead: -fiveMinutes);
      final hubNow = DateTime.now().subtract(fiveMinutes);
      hub.orders.add(ahead(hubNow.add(const Duration(minutes: 2, seconds: 30))));
      await pumpBoard(tester, api);
      expect(tiles(tester, 'board-made'), isEmpty);
      await away(tester);
      outbox.dispose();
    });
  });
}
