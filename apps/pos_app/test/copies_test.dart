import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/roster.dart';
import 'package:pos_app/screens/contests_screen.dart';
import 'package:pos_app/screens/deliveries_screen.dart';
import 'package:pos_app/screens/driver_picker.dart';
import 'package:pos_app/screens/not_read.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/orders_screen.dart';
import 'package:pos_app/screens/reports_hub_screen.dart';
import 'package:pos_app/screens/theme.dart';

import 'contests_test.dart' show maiTais;
import 'copies.dart';
import 'details.dart';
import 'drivers_test.dart' show bag;
import 'every_look.dart';
import 'hub.dart';
import 'quote_times_test.dart' show quoted, quotesNow;

/// What a screen has from this device's copies, because no hub answered, is asked for again once one does
/// (docs/through-an-outage.md, "When the hub is back").
///
/// An iPad that slept has no Wi-Fi for its first seconds. What it asks then is an outage to it, and its copies are as
/// old as its last use. What a screen asks for only once (the quote times of an order, what a delivery costs, who
/// drives) stayed as it was then for as long as the screen was open, with the hub back after two seconds.

/// [screen] as the app shows it, on [device].
Future<void> shows(WidgetTester tester, AtWork device, Widget screen) async {
  await tester.pumpWidget(
    HubLink(
      api: device.t.api,
      child: MaterialApp(key: UniqueKey(), theme: PosTheme.light(), home: screen),
    ),
  );
  await device.goBy(tester, const Duration(seconds: 2));
}

Widget home(Terminal t) => OrdersScreen(
  api: t.api,
  outbox: t.outbox,
  settings: t.settings,
  session: t.session,
  camera: NoCamera(),
  photos: t.photos,
);

Widget check(Terminal t, String id) =>
    OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: id, session: t.session);

Future<void> tapKey(WidgetTester tester, AtWork device, String key) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await device.goBy(tester, const Duration(milliseconds: 500));
  await tester.tap(find.byKey(ValueKey(key)));
  await device.goBy(tester, const Duration(milliseconds: 1500));
}

int times(List<String> asked, String path) => asked.where((it) => it == 'GET $path').length;

void main() {
  testWidgets('a to-go order begun with no hub there has what a delivery costs now, once one answers', (tester) async {
    final device = await AtWork.of(tester, fill: (hub) => hub.deliveryFees = Hub.milesFees);
    final t = device.t;
    await device.lose(tester);
    t.hub.deliveryFees = {
      ...Hub.milesFees,
      'bands': [
        {'up_to': '2', 'fee': '4.00'},
      ],
    };
    await shows(tester, device, home(t));
    await tapKey(tester, device, 'to-go');
    await openDetails(tester);
    await tapKey(tester, device, 'channel:phone');
    await tapKey(tester, device, 'handover:delivery');
    expect(find.text(r'$3.00'), findsOneWidget, reason: 'what this device read last');

    final asked = await device.find(tester);
    expect(find.text(r'$4.00'), findsOneWidget);
    expect(find.text(r'$3.00'), findsNothing);
    expect(times(asked, '/settings/delivery_fee'), 1);
    // and from then on the order asks for it no more
    t.hub.requests.clear();
    await device.goBy(tester, const Duration(seconds: 65));
    expect(times(t.hub.requests, '/settings/delivery_fee'), 0);
    await device.off(tester);
  });

  testWidgets('an open check offers the allergens the menu names now', (tester) async {
    final device = await AtWork.of(tester, fill: (hub) => hub.orders.add(table('o1', {})));
    final t = device.t;
    await t.api.order('o1');
    await t.api.check('o1');
    await device.lose(tester);
    t.hub.allergens = [
      {'code': 'mustard', 'name': 'Mustard'},
    ];
    await shows(tester, device, check(t, 'o1'));
    await tapKey(tester, device, 'allergy-chip');
    expect((find.text('Milk').evaluate().length, find.text('Mustard').evaluate().length), (1, 0));
    await tester.tap(find.text('Cancel'));

    final asked = await device.find(tester);
    await tapKey(tester, device, 'allergy-chip');
    expect((find.text('Milk').evaluate().length, find.text('Mustard').evaluate().length), (0, 1));
    expect(times(asked, '/menu/allergens'), 1);
    await device.off(tester);
  });

  // (The allergens are asked for first: two of their answers lost are two in a row, which is an outage.)
  for (final (name, path) in const [('quotes', '/settings/quotes'), ('delivery_fee', '/settings/delivery_fee')]) {
    testWidgets('what an order asks for once, and was lost twice with the hub there, is soon asked for again: $path', (
      tester,
    ) async {
      final device = await AtWork.of(
        tester,
        fill: (hub) => hub
          ..deliveryFees = Hub.milesFees
          ..quotes = quotesNow(dishes: 2, minutes: 10)
          ..orders.add(quoted('o2')),
      );
      final api = device.t.api;
      var outages = 0;
      api.connection.addListener(() => outages += api.connection.value.isOnline ? 0 : 1);
      device.live.cut.add(path);
      device.t.hub.cut.add(path);
      await tester.pumpWidget(
        HubLink(
          api: api,
          child: MaterialApp(theme: PosTheme.light(), home: check(device.t, 'o2')),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(device.t.hub.cut, isEmpty);
      expect(api.whyCopied(name)?.away, isTrue);

      await device.goBy(tester, const Duration(seconds: 3));
      expect(api.whyCopied(name), isNull);
      expect(outages, 0, reason: 'the hub answered everything else');
      await device.off(tester);
    });
  }

  group('the menu of an open check', () {
    /// The egg rolls are 86'd on another screen (which does not move the revision of the menu).
    void eggRollsOut(Hub hub) {
      final menu = fixture('menu');
      final eggRoll = (((menu['menus'] as List)[0]['sections'] as List)[0]['entries'] as List)[0] as Map;
      ((eggRoll['variants'] as List)[0] as Map)['status'] = 'sold_out';
      hub.menu = menu;
    }

    (int, int) shown() => (find.text('Egg roll').evaluate().length, find.text('86').evaluate().length);

    testWidgets('says what is sold out now', (tester) async {
      final device = await AtWork.of(tester, fill: (hub) => hub.orders.add(table('o1', {})));
      final t = device.t;
      await t.api.order('o1');
      await t.api.check('o1');
      await device.lose(tester);
      eggRollsOut(t.hub);
      await shows(tester, device, check(t, 'o1'));
      await tapKey(tester, device, 's:dinner/apps');
      expect(shown(), (1, 0), reason: 'as this device read it last');

      await device.find(tester);
      expect(shown(), (1, 1));
      await device.off(tester);
    });

    testWidgets('is read from its copy once, however long no hub answers', (tester) async {
      final device = await AtWork.of(tester, fill: (hub) => hub.orders.add(table('o1', {})));
      await device.t.api.order('o1');
      await device.lose(tester);
      await shows(tester, device, check(device.t, 'o1'));
      expect(device.copies.given, contains('menu:pos:en'));
      device.copies.given.clear();
      await device.goBy(tester, const Duration(seconds: 65));
      expect(device.copies.given, isNot(contains('menu:pos:en')));
      await device.off(tester);
    });

    testWidgets('that the hub failed to give is asked for again within seconds', (tester) async {
      final device = await AtWork.of(tester, fill: (hub) => hub.orders.add(table('o1', {})));
      final t = device.t;
      await shows(tester, device, check(t, 'o1'));
      await tapKey(tester, device, 's:dinner/apps');
      eggRollsOut(t.hub);
      t.hub.failsOn.add('/menu');
      device.live.changed(topics: ['menu']);
      await device.goBy(tester, const Duration(seconds: 1));
      expect(shown(), (1, 0), reason: 'the copy of this device');

      t.hub.failsOn.clear();
      await device.goBy(tester, const Duration(seconds: 11)); // (it may have failed twice already)
      expect(shown(), (1, 1));
      // and from then on only its revision is asked for, now and then
      t.hub.requests.clear();
      await device.goBy(tester, const Duration(seconds: 65));
      expect((times(t.hub.requests, '/menu'), times(t.hub.requests, '/menu/revision')), (0, 1));
      await device.off(tester);
    });
  });

  group('what a big order adds', () {
    final said = find.byKey(const ValueKey('big-order-said'));

    /// An order that is big as it opens, with no hub there. What it said of that is gone by the end.
    Future<AtWork> opened(WidgetTester tester) async {
      final device = await AtWork.of(
        tester,
        fill: (hub) => hub
          ..quotes = quotesNow(dishes: 2, minutes: 10)
          ..orders.add(quoted('o2')),
      );
      await device.t.api.order('o2');
      await device.t.api.check('o2');
      await device.lose(tester);
      await shows(tester, device, check(device.t, 'o2'));
      expect(find.descendant(of: said, matching: find.textContaining('10 minutes later')), findsOneWidget);
      await device.goBy(tester, const Duration(seconds: 5));
      expect(said, findsNothing);
      return device;
    }

    testWidgets('is not said a second time as the hub comes back', (tester) async {
      final device = await opened(tester);
      final asked = await device.find(tester, after: const Duration(seconds: 5));
      expect(times(asked, '/settings/quotes'), greaterThan(0));
      expect(said, findsNothing);
      await device.off(tester);
    });

    testWidgets('is said where it is another number now', (tester) async {
      final device = await opened(tester);
      device.t.hub.quotes = quotesNow(dishes: 2, minutes: 25);
      await device.find(tester, after: const Duration(seconds: 5));
      expect(find.descendant(of: said, matching: find.textContaining('25 minutes later')), findsOneWidget);
      await device.off(tester);
    });
  });

  testWidgets('a delivery can be handed to whoever drives now: after an outage, and as the staff changes', (
    tester,
  ) async {
    void joins(Hub hub, String id, String name) => hub.roster = [
      ...?hub.roster,
      {
        'staff_id': id,
        'name': name,
        'role': 'driver',
        'takes_tables': false,
        'assigns_tables': false,
        'delivers': true,
      },
    ];
    final device = await AtWork.of(
      tester,
      fill: (hub) => hub
        ..withDrivers()
        ..orders.add(bag('w1', 11)),
    );
    final t = device.t;
    await t.api.listOrders(status: 'open');
    await device.lose(tester);
    joins(t.hub, 'd3', 'Dan');
    await shows(
      tester,
      device,
      // (the staff as the home screen had them)
      DeliveriesScreen(
        api: t.api,
        outbox: t.outbox,
        session: t.session,
        roster: t.api.staffHeld ?? Roster.none,
        onOpen: (_) async {},
      ),
    );

    /// The names offered to hand the bag to.
    Future<List<String>> offered() async {
      await tapKey(tester, device, 'deliveries-send');
      final names = [for (final driver in tester.widget<DriverPicker>(find.byType(DriverPicker)).drivers) driver.name];
      await tester.tapAt(const Offset(5, 5)); // beside the box: it closes
      await device.goBy(tester, const Duration(seconds: 1));
      return names;
    }

    await tapKey(tester, device, 'waiting-w1');
    expect(await offered(), isNot(contains('Dan')));
    await device.find(tester);
    expect(await offered(), contains('Dan'));

    joins(t.hub, 'd4', 'Eve');
    device.live.changed(topics: ['settings']);
    await device.goBy(tester, const Duration(seconds: 2));
    expect(await offered(), contains('Eve'));
    await device.off(tester);
  });

  testWidgets('the list of reports says of the contests what the hub has now', (tester) async {
    final device = await AtWork.of(tester);
    await device.lose(tester);
    maiTais(device.t.hub);
    tester.view.physicalSize = const Size(1180, 2400); // the whole list
    await shows(tester, device, ReportsHubScreen(api: device.t.api, token: adminToken, by: 'Mike', device: 't1'));
    expect(find.text('None set up yet'), findsOneWidget);
    await device.find(tester);
    expect(find.text('None set up yet'), findsNothing);
    expect(find.text('Running: Mai Tai month'), findsOneWidget);
    await device.off(tester);
  });

  testWidgets('the contests, as this device read them last, say that they may be behind', (tester) async {
    final device = await AtWork.of(tester);
    await device.lose(tester);
    maiTais(device.t.hub);
    await shows(tester, device, ContestsScreen(api: device.t.api, device: 't1', token: adminToken, edits: true));
    expect(find.byKey(const ValueKey('contests-none')), findsOneWidget);
    expect(find.text('The hub is not answering: this may be behind'), findsOneWidget);
    await device.find(tester);
    expect(find.text('Mai Tai month'), findsOneWidget);
    expect(find.byKey(const ValueKey('contests-error')), findsNothing);
    await device.off(tester);
  });

  group('every screen that was opened with no hub there', () {
    // What a screen has from a copy and does not ask for again, and why that is right.
    const behindTheList = {
      'floor': 'the floor plan was in front as the screen opened, and is read anew as it is again',
    };
    const kept = {'the list of checks': behindTheList, 'the list of checks, only older checks open': behindTheList};

    for (final scene in scenes.where((scene) => !scene.chinese)) {
      testWidgets('has nothing left from a copy once one answers: ${scene.name}', (tester) async {
        final device = await AtWork.of(tester, fill: scene.fill, ready: (t) => scene.screen(t));
        await device.lose(tester);
        device.copies.given.clear();
        await shows(tester, device, scene.screen(device.t));
        try {
          await scene.then?.call(tester);
          // ignore: avoid_catching_errors
        } on Error catch (_) {
          // (what it goes on to needs a hub)
        }
        final given = {...device.copies.given};
        if (given.isNotEmpty) {
          await device.find(tester);
          expect(
            [
              for (final name in given)
                if (device.t.api.whyCopied(name) != null) name,
            ],
            [...?kept[scene.name]?.keys],
          );
        }
        await device.off(tester);
      });
    }
  });
}
