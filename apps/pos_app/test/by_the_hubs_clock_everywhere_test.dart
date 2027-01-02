import 'dart:io' show HttpDate;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/clock.dart' show clockTime;
import 'package:pos_app/outbox.dart';
import 'package:pos_app/photos.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/rush.dart';
import 'package:pos_app/screens/screens_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/screens/today_screen.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'by_the_hubs_clock_test.dart' show fiveMinutes;
import 'catering_test.dart' show dataOf, tapKey;
import 'details.dart';
import 'drivers_test.dart' show bag, openDeliveries;
import 'hub.dart';
import 'kitchen_word_test.dart' show dish, strip, stripSays, wide, word;
import 'quote_times_test.dart' show quoted, quotesNow;
import 'time_sent_test.dart' show saysCourse;
import 'today_test.dart' show said, tonight;

/// Every screen that counts from a moment the hub keeps counts by the hub's clock (audit of 2026-12-24,
/// round 7, fourth part; `PosTransport.nowMs`, docs/kitchen-screens.md "The hub's clock"). A device whose
/// own clock is five minutes ahead or behind says the same minutes, and decides the same, as one that is
/// right: how long ago a dish was sent, whether food still waits at the pass, whether an order sent ahead is
/// with the kitchen yet, whether tonight's rush still runs, when a new to-go order is promised, when a bag
/// left, and how long ago a screen was heard from.
///
/// Nothing here goes by the calendar: every moment is so long before or after the test's own "now".

const right = Duration.zero;
const two = Duration(minutes: 2, seconds: 30);

/// A terminal whose hub's clock is [ahead] of this device's own (behind it, when negative), and which has
/// heard from the hub once, as a device has long before anybody opens a screen on it.
Future<Terminal> device(WidgetTester tester, {required Duration ahead, Size size = const Size(1100, 800)}) async {
  SharedPreferences.setMockInitialValues({});
  final settings = Settings(device: 't1', endpoints: ['http://hub:8000'], prefs: await SharedPreferences.getInstance());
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
  final session = Session(api)..staff = const Staff(staffId: 's3', name: 'Mike', role: 'manager', method: 'pin');
  final outbox = Outbox(api, settings, store: MemoryStore());
  final photos = PhotoQueue(api, settings, NoCamera(), session, store: MemoryStore());
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await api.health();
  // (the answer says the hub's time to the second)
  expect((api.nowMs() - hubNow(ahead).millisecondsSinceEpoch).abs(), lessThan(2500));
  return Terminal(hub, api, outbox, photos, session, settings);
}

/// The time the hub has, on a device it is [ahead] of.
DateTime hubNow(Duration ahead) => DateTime.now().add(ahead);

/// The three devices: one whose clock is right, one five minutes behind the hub, one five minutes ahead.
const devices = {'right': right, 'five minutes behind': fiveMinutes, 'five minutes ahead': Duration(minutes: -5)};

/// An order sent ahead and quoted 20 minutes, whose ticket the hub prints at [printsAt].
Map<String, dynamic> sentAhead(DateTime printsAt) => quoted(
  'o2',
  no: 2,
  name: 'Wei Zhang',
  channel: 'phone',
  quote: 20,
  at: printsAt.add(const Duration(minutes: 20)).millisecondsSinceEpoch,
  forLater: true,
  fired: true,
);

Future<void> pumpCheck(WidgetTester tester, Terminal t, Map<String, dynamic> lines) async {
  t.hub.orders.add(table('o1', lines));
  await tester.pumpWidget(
    MaterialApp(
      // as the list of checks opens it: with no clock handed in
      home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1'),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('the check says how long ago a dish was sent by the hub\'s clock', () {
    for (final MapEntry(key: name, value: ahead) in devices.entries) {
      testWidgets('on a device that is $name, a dish sent 7 and a half minutes ago says 7 or 8', (tester) async {
        final t = await device(tester, ahead: ahead);
        final sent = hubNow(ahead).subtract(const Duration(minutes: 7, seconds: 30)).millisecondsSinceEpoch;
        await pumpCheck(tester, t, {'L1': line('Egg roll', course: '1', sentMs: sent)});
        // (whole minutes on the clock, so the half minute falls either way; never 2, 3, 12 or 13)
        expect(saysCourse(tester, '1'), anyOf(endsWith(', 7 min ago'), endsWith(', 8 min ago')));
        await stop(tester);
      });
    }
  });

  group('food waits at the pass for a quarter of an hour by the hub\'s clock', () {
    for (final MapEntry(key: name, value: ahead) in devices.entries) {
      testWidgets('on a device that is $name: made 12 minutes ago it is named, 17 minutes ago it is not', (
        tester,
      ) async {
        final t = await device(tester, ahead: ahead, size: wide);
        int ago(Duration length) => hubNow(ahead).subtract(length).millisecondsSinceEpoch;
        await pumpCheck(tester, t, {
          'L1': dish(
            'Peking duck',
            sent: ago(const Duration(minutes: 40)),
            kitchen: word(ready: ago(two * 5)),
          ),
          'L2': dish(
            'Fried rice',
            sent: ago(const Duration(minutes: 40)),
            kitchen: word(ready: ago(two * 7)),
          ),
        });
        expect(strip, findsOneWidget);
        expect(stripSays(tester), 'Ready: Peking duck');
        await stop(tester);
      });
    }
  });

  group('the list of checks goes by the hub\'s clock', () {
    for (final MapEntry(key: name, value: ahead) in devices.entries) {
      testWidgets('on a device that is $name, an order sent ahead can be marked ready once the hub printed it', (
        tester,
      ) async {
        final t = await device(tester, ahead: ahead);
        t.hub.orders.add(sentAhead(hubNow(ahead).subtract(two)));
        await pumpOrdersOn(tester, t);
        expect(find.byKey(const ValueKey('ready-o2')), findsOneWidget);
        await stop(tester);
      });

      testWidgets('on a device that is $name, one the hub prints in two minutes has no step yet', (tester) async {
        final t = await device(tester, ahead: ahead);
        t.hub.orders.add(sentAhead(hubNow(ahead).add(two)));
        await pumpOrdersOn(tester, t);
        expect(find.byKey(const ValueKey('ready-o2')), findsNothing);
        await stop(tester);
      });

      testWidgets('on a device that is $name, a rush that ends in two minutes is still on the To go button', (
        tester,
      ) async {
        final t = await device(tester, ahead: ahead);
        t.hub.quotes = quotesNow(rush: 20, until: hubNow(ahead).add(two).millisecondsSinceEpoch);
        await pumpOrdersOn(tester, t);
        expect(find.byKey(const ValueKey('rush-tag')), findsOneWidget);
        await stop(tester);
      });

      testWidgets('on a device that is $name, a rush that ended two minutes ago is not', (tester) async {
        final t = await device(tester, ahead: ahead);
        t.hub.quotes = quotesNow(rush: 20, until: hubNow(ahead).subtract(two).millisecondsSinceEpoch);
        await pumpOrdersOn(tester, t);
        expect(find.byKey(const ValueKey('rush-tag')), findsNothing);
        await stop(tester);
      });

      testWidgets('on a device that is $name, the sheet that sets the rush lights one that ends in two minutes', (
        tester,
      ) async {
        final t = await device(tester, ahead: ahead);
        t.hub.quotes = quotesNow(rush: 20, until: hubNow(ahead).add(two).millisecondsSinceEpoch);
        await pumpOrdersOn(tester, t);
        await openHome(tester, 'rush');
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, '9999');
        await tester.pumpAndSettle();
        expect(tester.widget<RushSheet>(find.byType(RushSheet)).current, 20);
        await stop(tester);
      });

      testWidgets('on a device that is $name, a rush leaves the button by itself when the hub\'s clock ends it', (
        tester,
      ) async {
        final t = await device(tester, ahead: ahead);
        // (by the hub's time as this device has it: an answer says it to the second, so it has it to half a second)
        final soon = t.api.nowMs() + 4000;
        t.hub.quotes = quotesNow(rush: 20, until: soon);
        await pumpOrdersOn(tester, t);
        expect(find.byKey(const ValueKey('rush-tag')), findsOneWidget);
        // The screen's clock rings once, when the rush is over; the wall clock has to get there too.
        await tester.runAsync(() async {
          while (t.api.nowMs() < soon) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        });
        await tester.pump(const Duration(seconds: 6));
        expect(find.byKey(const ValueKey('rush-tag')), findsNothing);
        await stop(tester);
      });

      testWidgets('on a device that is $name, a new to-go order is promised 15 minutes on by the hub\'s clock', (
        tester,
      ) async {
        final t = await device(tester, ahead: ahead);
        await pumpOrdersOn(tester, t);
        await tester.tap(find.text('To go'));
        await tester.pumpAndSettle();
        await openDetails(tester);
        await tester.enterText(find.byKey(const ValueKey('takeout-name')), 'Linda');
        await tester.pumpAndSettle();
        final before = hubNow(ahead);
        await leaveOrder(tester);
        await tester.pumpAndSettle();
        final data = t.hub.sent.single.$2['data'] as Map<String, dynamic>;
        expect(data['quoted_minutes'], 15);
        final promisedAt = DateTime.fromMillisecondsSinceEpoch(data['promised_at'] as int);
        // (to the second the hub's answers tell the time by, and however long a loaded machine takes to leave)
        expect(promisedAt.difference(before).inSeconds, inInclusiveRange(15 * 60 - 3, 15 * 60 + 60));
        await stop(tester);
      });

      testWidgets('on a device that is $name, a new to-go order takes a rush the hub\'s clock has not ended', (
        tester,
      ) async {
        final t = await device(tester, ahead: ahead);
        t.hub.quotes = quotesNow(rush: 20, until: hubNow(ahead).add(two).millisecondsSinceEpoch);
        await pumpOrdersOn(tester, t);
        await tester.tap(find.text('To go'));
        await tester.pumpAndSettle();
        await openDetails(tester);
        await tester.enterText(find.byKey(const ValueKey('takeout-name')), 'Linda');
        await tester.pumpAndSettle();
        await leaveOrder(tester);
        await tester.pumpAndSettle();
        expect((t.hub.sent.single.$2['data'] as Map)['quoted_minutes'], 35);
        await stop(tester);
      });

      testWidgets('on a device that is $name, a bag sent out from the list left when the hub\'s clock says', (
        tester,
      ) async {
        final t = await device(tester, ahead: ahead);
        t.session.staff = const Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');
        t.hub
          ..withDrivers()
          ..keepsStages = true
          ..orders.add(bag('o1', 7));
        await pumpOrdersOn(tester, t);
        await tapKey(tester, 'out-o1');
        final before = hubNow(ahead).millisecondsSinceEpoch;
        await tapKey(tester, 'driver:d1');
        final left = dataOf(t.hub, 'set_field', 'o1')['out_at'] as int;
        expect((left - before).abs(), lessThan(60000)); // five minutes off, on a device's own clock
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        await stop(tester);
      });
    }
  });

  group('whether a to-go order\'s time was named is told by the hub\'s clock', () {
    // a big order (two dishes or more) is promised ten minutes later, unless the customer named its time
    Future<void> pump(WidgetTester tester, Duration ahead, Map<String, dynamic> order) async {
      final t = await device(tester, ahead: ahead);
      t.hub
        ..quotes = quotesNow(dishes: 2, minutes: 10)
        ..orders.add(order);
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', staffName: 'Amy'),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final MapEntry(key: name, value: ahead) in devices.entries) {
      testWidgets('on a device that is $name, a big order for now, quoted 15 minutes, is promised later', (
        tester,
      ) async {
        final at = hubNow(ahead).add(const Duration(minutes: 15)).millisecondsSinceEpoch;
        await pump(tester, ahead, quoted('o1', at: at));
        expect(titleWords(tester), endsWith(' · ${clockTime(at + 10 * 60000)}'));
        await stop(tester);
      });

      testWidgets('on a device that is $name, one from before orders said so, 18 minutes off, keeps its time', (
        tester,
      ) async {
        final at = hubNow(ahead).add(const Duration(minutes: 18, seconds: 30)).millisecondsSinceEpoch;
        await pump(tester, ahead, quoted('o1', at: at));
        expect(titleWords(tester), endsWith(' · ${clockTime(at)}'));
        await stop(tester);
      });
    }
  });

  group('Deliveries goes by the hub\'s clock', () {
    Map<String, dynamic> aheadBag(DateTime printsAt) {
      final o = bag('w1', 7, stage: 'new', later: true);
      // quoted 45 minutes: the kitchen gets its ticket 45 minutes before its time
      (o['fields'] as Map<String, dynamic>)['promised_at'] = printsAt
          .add(const Duration(minutes: 45))
          .millisecondsSinceEpoch;
      return o;
    }

    Future<Terminal> pump(WidgetTester tester, Duration ahead, Map<String, dynamic> order) async {
      final t = await device(tester, ahead: ahead);
      t.session.staff = const Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');
      t.hub
        ..withDrivers()
        ..keepsStages = true
        ..orders.add(order);
      await pumpOrdersOn(tester, t);
      await openDeliveries(tester);
      return t;
    }

    for (final MapEntry(key: name, value: ahead) in devices.entries) {
      testWidgets('on a device that is $name, a delivery the hub printed two minutes ago is cooking', (tester) async {
        await pump(tester, ahead, aheadBag(hubNow(ahead).subtract(two)));
        expect(find.text('cooking'), findsOneWidget);
        await stop(tester);
      });

      testWidgets('on a device that is $name, one the hub prints in two minutes still waits for its time', (
        tester,
      ) async {
        await pump(tester, ahead, aheadBag(hubNow(ahead).add(two)));
        expect(find.text('cooking'), findsNothing);
        expect(find.textContaining('for '), findsWidgets);
        await stop(tester);
      });

      testWidgets('on a device that is $name, a bag handed over left when the hub\'s clock says', (tester) async {
        final t = await pump(tester, ahead, bag('w1', 7));
        await tapKey(tester, 'waiting-w1');
        await tapKey(tester, 'deliveries-send');
        final before = hubNow(ahead).millisecondsSinceEpoch;
        await tapKey(tester, 'driver:d1');
        final left = dataOf(t.hub, 'set_field', 'w1')['out_at'] as int;
        expect((left - before).abs(), lessThan(60000)); // five minutes off, on a device's own clock
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        await stop(tester);
      });
    }
  });

  group('Today says the rush by the hub\'s clock', () {
    Future<void> pump(WidgetTester tester, Duration ahead, DateTime until) async {
      final t = await device(tester, ahead: ahead, size: const Size(390, 3200));
      t.hub
        ..today = tonight()
        ..quotes = quotesNow(rush: 20, until: until.millisecondsSinceEpoch);
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: TodayScreen(api: t.api, token: 'tok-admin', by: 'Mike', device: 't1'),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final MapEntry(key: name, value: ahead) in devices.entries) {
      testWidgets('on a device that is $name, a rush that ends in two minutes is on', (tester) async {
        await pump(tester, ahead, hubNow(ahead).add(two));
        expect(said(tester, 'today-rush'), startsWith('The rush is on'));
        await stop(tester);
      });

      testWidgets('on a device that is $name, a rush that ended two minutes ago is off', (tester) async {
        await pump(tester, ahead, hubNow(ahead).subtract(two));
        expect(said(tester, 'today-rush'), startsWith('No rush'));
        await stop(tester);
      });

      testWidgets('on a device that is $name, the sheet that changes the rush lights one that ends in two minutes', (
        tester,
      ) async {
        await pump(tester, ahead, hubNow(ahead).add(two));
        await tapKey(tester, 'today-rush-set');
        expect(tester.widget<RushSheet>(find.byType(RushSheet)).current, 20);
        await stop(tester);
      });
    }
  });

  group('Screens says how long ago a screen was heard from by the hub\'s clock', () {
    for (final MapEntry(key: name, value: ahead) in devices.entries) {
      testWidgets('on a device that is $name, a screen heard 7 and a half minutes ago says 7', (tester) async {
        final t = await device(tester, ahead: ahead, size: const Size(700, 1600));
        final seen = hubNow(ahead).subtract(const Duration(minutes: 7, seconds: 30)).millisecondsSinceEpoch;
        t.hub.screensKept = [Hub.onScreens('s1', 'ipad1', seenMs: seen)];
        final screens = (await t.api.enrolledScreens('tok-admin'))!;
        await tester.pumpWidget(
          MaterialApp(
            // as Location settings opens it: with no clock handed in
            home: ScreensScreen(api: t.api, token: 'tok-admin', screens: screens),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('heard 7 min ago'), findsOneWidget);
        await stop(tester);
      });
    }
  });
}
