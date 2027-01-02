import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/coursing.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/photos.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/orders_screen.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';

/// A check opens without waiting for the hub where this screen already has what it needs: a tap on a table
/// is answered by the screen, not by the network (the hub is asked all the same, for the next time).
void main() {
  /// A terminal whose hub keeps its answer to some calls ([slow]) from [hold] until [answer].
  Future<(Terminal, void Function() hold, void Function() answer)> terminalAt(
    WidgetTester tester,
    bool Function(Uri url) slow,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final settings = Settings(
      device: 't1',
      endpoints: ['http://hub:8000'],
      prefs: await SharedPreferences.getInstance(),
    );
    final hub = Hub();
    final live = LiveHub(hub);
    Completer<void>? gate;
    final api = PosApi(
      settings,
      client: MockClient.streaming((request, body) async {
        if (slow(request.url)) await gate?.future;
        return live.handle(request, body);
      }),
    );
    final session = Session(api)..staff = const Staff(staffId: 's3', name: 'Mike', role: 'manager', method: 'pin');
    final outbox = Outbox(api, settings, store: MemoryStore());
    final photos = PhotoQueue(api, settings, NoCamera(), session, store: MemoryStore());
    tester.view
      ..physicalSize = const Size(1100, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() {
      live.close();
      api.dispose();
    });
    return (
      Terminal(hub, api, outbox, photos, session, settings),
      () => gate = Completer<void>(),
      () {
        gate?.complete();
        gate = null;
      },
    );
  }

  int reads(Hub hub, String path) => hub.requests.where((r) => r == 'GET $path').length;

  testWidgets('the order and its check are asked for together, not one after the other', (tester) async {
    final (t, hold, answer) = await terminalAt(tester, (url) => url.path == '/orders/o1');
    hold();
    t.hub.orders.add(table('o1', {'L1': line('Egg Roll', course: '1')}));
    await tester.pumpWidget(
      MaterialApp(
        home: OrderScreen(
          api: t.api,
          outbox: t.outbox,
          photos: t.photos,
          orderId: 'o1',
          coursing: Coursing.fromJson(t.hub.coursing),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    // the hub has not answered for the order, and has the question for its check already
    expect((reads(t.hub, '/orders/o1'), reads(t.hub, '/orders/o1/check')), (0, 1));
    expect(find.text('Egg Roll'), findsNothing);
    answer();
    await tester.pumpAndSettle();
    expect((reads(t.hub, '/orders/o1'), reads(t.hub, '/orders/o1/check')), (1, 1));
    expect(find.text('Egg Roll'), findsWidgets);
    await stop(tester);
  });

  testWidgets('a check opens at the tap with the courses and seats read last, while the hub is asked again', (
    tester,
  ) async {
    final (t, hold, answer) = await terminalAt(
      tester,
      (url) => url.path.startsWith('/settings/') || url.path == '/menu/allergens',
    );
    t.hub.orders.add(table('o1', {'L1': line('Egg Roll')}));
    await tester.pumpWidget(
      MaterialApp(
        home: OrdersScreen(
          api: t.api,
          outbox: t.outbox,
          settings: t.settings,
          session: t.session,
          camera: NoCamera(),
          photos: t.photos,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final check = find.text('A1').first;

    // The first check of the day: nothing is held, so the hub is asked first, as before.
    expect((t.api.coursingHeld, t.api.seatsHeld), (null, null));
    hold();
    await tester.tap(check);
    await tester.pump();
    await tester.pump();
    expect(find.byType(OrderScreen), findsNothing);
    answer();
    await tester.pumpAndSettle();
    expect(find.byType(OrderScreen), findsOneWidget);
    expect(t.api.coursingHeld, isNotNull);
    expect(t.api.seatsHeld, isTrue);
    Navigator.of(tester.element(find.byType(OrderScreen))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(OrderScreen), findsNothing);

    // From then on a tap opens the check with no answer from the hub at all.
    t.hub.requests.clear();
    hold();
    await tester.tap(find.text('A1').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(OrderScreen), findsOneWidget);
    expect((reads(t.hub, '/settings/coursing'), reads(t.hub, '/settings/seats')), (0, 0));
    // and the hub was asked meanwhile: a manager's change is there for the check opened after this one
    answer();
    await tester.pumpAndSettle();
    expect(reads(t.hub, '/settings/coursing'), greaterThanOrEqualTo(1));
    expect(reads(t.hub, '/settings/seats'), greaterThanOrEqualTo(1));
    await stop(tester);
  });
}
