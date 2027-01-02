import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/photos.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/bill_dialog.dart';
import 'package:pos_app/screens/drive_services.dart';
import 'package:pos_app/screens/expressive.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/not_read.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'location_rows.dart';
import 'location_search_test.dart' show atLocation, back, everything, found, onScreen, search;

/// How Location opens (docs/location-settings.md, "How the page opens").
///
/// Measured on 2026-12-27 with a hub that takes 10 ms to answer: the page asked for its 43 settings one after the
/// other and was drawn after the third. It stood there with 26 rows of 38 that said "The hub has not answered about
/// ... (an older hub: update it)" of a hub that was up to date, and moved 17 times in 0.4 seconds as the answers
/// came, one row by 2,475 points on a phone: a finger on its way to a row came down on another. A row whose answer
/// was lost on the Wi-Fi went on saying that the hub was older, and was dead until the page was left.

/// Location, opened by somebody who [holds] these powers (everything where nothing is said), on a hub that has
/// everything ([fill]). Nothing has been answered yet.
Future<Near> opens(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  Set<String>? holds,
  void Function(Hub hub) fill = everything,
  void Function(Near near)? but,
}) async {
  SharedPreferences.setMockInitialValues({});
  final settings = Settings(
    device: 't1',
    endpoints: const ['http://hub:8000'],
    prefs: await SharedPreferences.getInstance(),
  );
  final hub = Hub();
  fill(hub);
  final near = Near(hub);
  but?.call(near);
  final api = PosApi(settings, client: MockClient(near.answer))..offThread = atOnce;
  final session = Session(api)..staff = const Staff(staffId: 's3', name: 'Mike', role: 'manager', method: 'pin');
  // (the rest of a terminal, for the pages that Location opens)
  Outbox(api, settings, store: MemoryStore());
  PhotoQueue(api, settings, NoCamera(), session, store: MemoryStore());
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(api.dispose);
  // the terminal is on its hub, as it is by the time somebody opens Location
  final signedIn = api.health();
  await tester.pump(const Duration(milliseconds: 20));
  await signedIn;
  near
    ..asked.clear()
    ..most = 0;
  await tester.pumpWidget(
    MaterialApp(
      theme: PosTheme.light(),
      builder: (context, child) => HubLink(api: api, child: child!),
      home: LocationSettingsScreen(api: api, token: 'tok-admin', holds: holds, staffId: 's3', device: 't1'),
    ),
  );
  return near;
}

/// Time passes, a frame at a time.
Future<void> pass(WidgetTester tester, Duration time) async {
  for (var spent = Duration.zero; spent < time; spent += const Duration(milliseconds: 10)) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// Until the page stands there.
Future<void> open(WidgetTester tester) => pass(tester, const Duration(milliseconds: 500));

/// Every row that stands on the page, and where.
Map<String, Offset> places(WidgetTester tester) => {
  for (final row in find.byWidgetPredicate(_isRow, skipOffstage: false).evaluate())
    (row.widget.key! as ValueKey<String>).value: (row.renderObject! as RenderBox).localToGlobal(Offset.zero),
};

bool _isRow(Widget widget) =>
    widget.key is ValueKey<String> &&
    (widget is ListTile || widget is SwitchListTile || (widget.key! as ValueKey<String>).value.contains('-row'));

Finder row(String key) => find.byKey(ValueKey(key), skipOffstage: false);
Finder again(String key) => find.byKey(ValueKey('again:$key'), skipOffstage: false);

/// What the row with [key] says under its name.
String? says(WidgetTester tester, String key) => switch (tester.widget(row(key))) {
  ListTile(:final Text subtitle) => subtitle.data,
  SwitchListTile(:final Text subtitle) => subtitle.data,
  _ => null,
};

/// Whether the row with [key] opens something, and whether it shows the arrow of one that does.
(bool, bool) wayIn(WidgetTester tester, String key) {
  final tile = tester.widget<ListTile>(row(key));
  return (tile.onTap != null, tile.trailing is Icon && (tile.trailing! as Icon).icon == Icons.chevron_right);
}

Iterable<String> saying(String words) => [
  for (final text in find.textContaining(words, skipOffstage: false).evaluate()) '${(text.widget as Text).data}',
];

/// Every setting that has a row of its own: the row, the call it goes by, and what a sentence about it begins with.
const rows = <(String, String, String)>[
  ('board', '/menu/86', 'What is sold out'),
  ('online-orders', '/online/status', 'The online orders'),
  ('contests', '/settings/contests', 'The contests'),
  ('staff-list', '/hub/staff', 'The staff'),
  ('pin-auto', '/settings/pin_entry', 'Auto-confirm'),
  ('screens', '/screens', 'The screens'),
  ('powers', '/settings/powers', 'The table of who may do what'),
  ('seats-enabled', '/settings/seats', 'The switch for guests and seats'),
  ('table-timers', '/settings/table_timers', 'The table timers'),
  ('to-go-question', '/settings/bag', 'The to-go question'),
  ('delivery-fee', '/settings/delivery_fee', 'The delivery fee'),
  ('live-traffic', '/settings/live_drive', 'Live traffic'),
  ('address-list', '/settings/address_list', 'The address list'),
  ('shipday', '/settings/shipday', "Shipday's settings"),
  ('kitchen-screens', '/settings/kitchen_screens', 'The kitchen screens'),
  ('kitchen-notes', '/settings/kitchen_notes', 'The kitchen notes'),
  ('voids', '/settings/voids', 'The void rules'),
  ('cent-rounding', '/settings/cent_rounding', 'The rounding'),
  ('waste-reasons', '/settings/waste', 'The waste reasons'),
  ('food-cost-aim', '/settings/food_cost', 'The food cost to aim for'),
  ('food-cost-categories', '/settings/food_cost', 'The food cost to aim for'),
  ('printers', '/settings/printers', 'The printers'),
  ('printers', '/print/stations', 'The printers'),
  ('restaurant-details', '/settings/restaurant', "The restaurant's details"),
  ('print-layouts', '/settings/print_layouts', 'The layouts'),
  ('bill', '/settings/bill', 'The bill'),
  ('ticket-skips', '/settings/ticket_skips', 'The list of what each screen skips'),
  ('tickets', '/settings/tickets', 'What the tickets say'),
  ('points', '/settings/points', 'The points'),
  ('guest-display', '/settings/guest_display', 'The guest displays'),
  ('time-clock', '/settings/time_clock', 'The time clock'),
  ('desk-phones', '/phones/status', "The hub's link to the PBX"),
  ('faces-enabled', '/faces/status', 'Face sign-in'),
  ('faces-enabled', '/settings/faces', 'Face sign-in'),
  ('faces-enabled', '/admin/staff', 'Face sign-in'),
  ('hands-free-switch', '/settings/presence', 'Hands-free switching'),
  ('hub-keys', '/hub/keys', 'The keys'),
  ('texts', '/settings/text_previews', 'Links and maps in texts'),
];

void main() {
  group('Location opens in one go', () {
    for (final (size, name) in const [(Size(390, 844), 'a phone'), (Size(1100, 800), 'a tablet')]) {
      testWidgets('on $name: once a row is there, none comes, goes or moves', (tester) async {
        final near = await opens(tester, size: size);
        var stood = <String, Offset>{};
        int? shown;
        for (var ms = 10; ms <= 3000; ms += 10) {
          await tester.pump(const Duration(milliseconds: 10));
          final now = places(tester);
          if (now.isEmpty) {
            expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget, reason: 'the reading mark at $ms ms');
            continue;
          }
          if (shown == null) {
            shown = ms;
            stood = now;
            expect(now.length, greaterThan(40));
            expect(saying('Asking the hub'), isEmpty);
            expect(saying('could not be read'), isEmpty);
            expect(saying('older'), isEmpty);
            continue;
          }
          expect(now, stood, reason: 'at $ms ms');
        }
        expect(shown, lessThanOrEqualTo(150), reason: 'a hub that takes 10 ms a call');
        expect(near.asked.toSet(), hasLength(43));
        expect(near.asked, hasLength(43), reason: 'each once');
        expect(near.most, 6, reason: 'as many calls at once as there are ways open, and no more');
      });
    }

    testWidgets('somebody who may only read the reports waits for the rows that they see, and no others are asked', (
      tester,
    ) async {
      final near = await opens(tester, holds: const {'reports'});
      await open(tester);
      expect(row('contests'), findsOneWidget);
      expect(row('delivery-fee'), findsNothing);
      expect(near.asked, hasLength(6));
      expect(near.asked, containsAll(['/settings/coursing', '/menu/86', '/online/status', '/settings/contests']));
    });

    testWidgets('left while it reads, it asks for nothing more', (tester) async {
      final near = await opens(tester)
        ..took = (_) => const Duration(milliseconds: 100);
      await pass(tester, const Duration(milliseconds: 50));
      expect(near.asked, hasLength(9), reason: 'the three that say whether a hub is there, and the first six');
      await stop(tester);
      await pass(tester, const Duration(seconds: 1));
      expect(near.asked, hasLength(9));
    });
  });

  group('an answer that is late', () {
    testWidgets('holds the page for a second at the most; its row says that the hub is being asked', (tester) async {
      await opens(
        tester,
        but: (near) => near.took = (path) => Duration(milliseconds: path == '/settings/bag' ? 1800 : 10),
      );
      await pass(tester, const Duration(milliseconds: 900));
      expect(places(tester), isEmpty, reason: 'it may be there in a moment, and then nothing moves');
      expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
      await pass(tester, const Duration(milliseconds: 200));
      expect(places(tester).length, greaterThan(40));
      expect(says(tester, 'to-go-question'), 'Asking the hub…');
      expect(wayIn(tester, 'to-go-question'), (false, false), reason: 'there is nothing to open yet');
      expect(again('to-go-question'), findsNothing);
      expect(saying('Asking the hub'), hasLength(1));
      expect(wayIn(tester, 'delivery-fee'), (true, true));

      await pass(tester, const Duration(seconds: 1));
      expect(says(tester, 'to-go-question'), startsWith('Asked before a to-go order is sent'));
      expect(wayIn(tester, 'to-go-question'), (true, true));
    });

    testWidgets('has a row that says so, whatever it is', (tester) async {
      final all = {for (final (_, path, _) in rows) path};
      final near = await opens(
        tester,
        but: (near) => near.took = (path) => Duration(milliseconds: all.contains(path) ? 1500 : 10),
      );
      await pass(tester, const Duration(milliseconds: 1100));
      for (final (key, path, _) in rows) {
        expect(row(key), findsOneWidget, reason: path);
        expect(says(tester, key), 'Asking the hub…', reason: path);
      }
      await stop(tester);
      await pass(tester, const Duration(seconds: 2));
      expect(near.out, 0);
    });
  });

  group('an answer that was lost on the way', () {
    testWidgets('is said in its row with the reason, asked for again by itself, alone, and the row opens', (
      tester,
    ) async {
      final near = await opens(tester, size: wholeLocation, but: (near) => near.lost.add('/settings/delivery_fee'));
      await pass(tester, const Duration(milliseconds: 2200));
      expect(says(tester, 'delivery-fee'), 'The delivery fee could not be read. The hub is not answering.');
      expect(wayIn(tester, 'delivery-fee'), (false, false));
      expect(saying('could not be read'), hasLength(1));
      expect(find.byType(NotRead), findsNothing, reason: 'the page is there');

      near
        ..asked.clear()
        ..lost.clear();
      await pass(tester, const Duration(milliseconds: 1700));
      expect(near.asked, isEmpty);
      await pass(tester, const Duration(milliseconds: 500));
      expect(near.asked, ['/settings/delivery_fee'], reason: 'what was given is not asked for again');
      expect(says(tester, 'delivery-fee'), isNot(contains('could not be read')));
      await tester.tap(row('delivery-fee'));
      await tester.pump();
      await pass(tester, const Duration(milliseconds: 400));
      expect(find.text('Charge for delivery'), findsOneWidget);
      near.asked.clear();
      await pass(tester, const Duration(seconds: 10));
      expect(near.asked, isEmpty);
    });

    testWidgets('is asked for again as well where the others came after it was lost', (tester) async {
      final near = await opens(
        tester,
        but: (near) => near
          ..lost.add('/settings/delivery_fee')
          ..lostAfter = const Duration(milliseconds: 10),
      );
      await open(tester);
      expect(says(tester, 'delivery-fee'), 'The delivery fee could not be read. The hub is not answering.');
      expect(near.asked.last, isNot('/settings/delivery_fee'));
      near
        ..asked.clear()
        ..lost.clear();
      await pass(tester, const Duration(milliseconds: 2200));
      expect(near.asked, ['/settings/delivery_fee']);
      expect(says(tester, 'delivery-fee'), isNot(contains('could not be read')));
    });

    testWidgets('and lost once more is asked for once more, and says the same meanwhile', (tester) async {
      final near = await opens(tester, but: (near) => near.lost.add('/settings/delivery_fee'));
      await pass(tester, const Duration(milliseconds: 2200));
      final stood = places(tester);
      near.asked.clear();
      for (var ms = 0; ms < 9000; ms += 10) {
        await tester.pump(const Duration(milliseconds: 10));
        expect(places(tester), stood, reason: 'at $ms ms: nothing moves for asking');
        expect(says(tester, 'delivery-fee'), 'The delivery fee could not be read. The hub is not answering.');
      }
      expect(near.asked.where((path) => path == '/settings/delivery_fee').length, inInclusiveRange(2, 3));
    });
  });

  group('one thing the hub fails on', () {
    testWidgets('is said in its row, asked for again by hand alone, and by a press that shows it is asked', (
      tester,
    ) async {
      final near = await opens(
        tester,
        size: wholeLocation,
        but: (near) => near.hub.failsOn.add('/settings/delivery_fee'),
      );
      await open(tester);
      const words = 'The delivery fee could not be read. Something went wrong on the hub.';
      expect(says(tester, 'delivery-fee'), words);
      near.asked.clear();
      await pass(tester, const Duration(seconds: 30));
      expect(near.asked, isEmpty, reason: 'it would say the same');

      near
        ..hub.failsOn.clear()
        ..took = (_) => const Duration(milliseconds: 300);
      final stood = places(tester);
      expect(tester.widget<IconButton>(again('delivery-fee')).tooltip, 'Try again');
      await tester.tap(again('delivery-fee'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.descendant(of: row('delivery-fee'), matching: find.byType(CircularProgressIndicator)),
        findsOneWidget,
      );
      await tester.tap(again('delivery-fee'), warnIfMissed: false);
      expect(places(tester), stood, reason: 'nothing moves under the finger that pressed');
      expect(says(tester, 'delivery-fee'), words);
      await pass(tester, const Duration(milliseconds: 400));
      expect(near.asked, ['/settings/delivery_fee']);
      expect(says(tester, 'delivery-fee'), isNot(contains('could not be read')));
      expect(again('delivery-fee'), findsNothing);
      expect(wayIn(tester, 'delivery-fee'), (true, true));
    });

    testWidgets('is not called missing by the row of another one that needs it', (tester) async {
      // live traffic needs a delivery fee with prices, and a map service that knows the roads
      await opens(tester, size: wholeLocation, but: (near) => near.hub.failsOn.add('/settings/delivery_fee'));
      await open(tester);
      expect(says(tester, 'delivery-fee'), startsWith('The delivery fee could not be read.'));
      const on = 'On: a delivery for now is promised 25 min and the drive as the roads are';
      expect(says(tester, 'live-traffic'), on, reason: 'nobody knows whether the fee is off');
      await tester.tap(row('live-traffic'));
      await pass(tester, const Duration(milliseconds: 500));
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('live-says'))).data,
        startsWith('Each delivery for now asks'),
      );
      await stop(tester);

      final near = await opens(
        tester,
        size: wholeLocation,
        fill: (hub) {
          everything(hub);
          hub.liveDrive = {...Hub.liveOn, 'traffic': false, 'live': false};
        },
        but: (near) => near.hub.failsOn.add('/settings/drive_lookups'),
      );
      await open(tester);
      expect(near.asked, contains('/settings/drive_lookups'));
      expect(
        says(tester, 'live-traffic'),
        'On, but not used yet. This hub has no map service yet that it can ask about the roads right now '
        '(Keys and connections, on this screen).',
        reason: 'one may have a key and be turned off: nobody here knows',
      );
      // The two boxes that hold the services' order left it out without a word.
      const not =
          'The order of the map services could not be read. Something went wrong on the hub. '
          'Open this box again to see it.';
      for (final (name, services) in [('live-traffic', 'live-services'), ('delivery-fee', 'fee-services')]) {
        await tester.tap(row(name));
        await pass(tester, const Duration(milliseconds: 500));
        expect(tester.widget<Text>(find.byKey(ValueKey('$services-not'))).data, not, reason: name);
        near.hub.failsOn.clear(); // closed and opened again, it is there
        await tester.tap(find.text('Cancel'));
        await pass(tester, const Duration(milliseconds: 500));
        await tester.tap(row(name));
        await pass(tester, const Duration(milliseconds: 500));
        expect(find.byKey(ValueKey('$services-not')), findsNothing, reason: name);
        expect(find.byType(DriveServicesList), findsOneWidget, reason: name);
        near.hub.failsOn.add('/settings/drive_lookups');
        await tester.tap(find.text('Cancel'));
        await pass(tester, const Duration(milliseconds: 500));
      }
      await stop(tester);
    });

    testWidgets('is not taken for a hub from before it by the row beside it', (tester) async {
      await opens(tester, size: wholeLocation);
      await open(tester);
      final line = says(tester, 'bill');
      await stop(tester);
      // (it said "no heading yet", and its box asked for a heading that this hub would not print)
      await opens(tester, size: wholeLocation, but: (near) => near.hub.failsOn.add('/settings/restaurant'));
      await open(tester);
      expect(says(tester, 'restaurant-details'), startsWith("The restaurant's details could not be read."));
      expect(says(tester, 'bill'), line);
      await tester.tap(row('bill'));
      await pass(tester, const Duration(milliseconds: 500));
      expect(find.byType(BillDialog), findsOneWidget);
      expect(find.byKey(const ValueKey('bill-header')), findsNothing);
      await stop(tester);

      // a hub that is from before the restaurant's details heads its bill with lines of the bill's own
      await opens(
        tester,
        size: wholeLocation,
        fill: (hub) {
          everything(hub);
          hub.restaurant = null;
        },
      );
      await open(tester);
      expect(row('restaurant-details'), findsNothing);
      expect(says(tester, 'bill'), contains('head'));
      await tester.tap(row('bill'));
      await pass(tester, const Duration(milliseconds: 500));
      expect(find.byKey(const ValueKey('bill-header')), findsOneWidget);
      await stop(tester);
    });

    testWidgets('that it fails on again keeps its words and its button', (tester) async {
      final near = await opens(
        tester,
        size: wholeLocation,
        but: (near) => near.hub.failsOn.add('/settings/delivery_fee'),
      );
      await open(tester);
      final stood = places(tester);
      for (final times in [2, 3]) {
        await tester.tap(again('delivery-fee'));
        await pass(tester, const Duration(milliseconds: 100));
        expect(near.asked.where((path) => path == '/settings/delivery_fee'), hasLength(times));
        expect(find.descendant(of: row('delivery-fee'), matching: find.byIcon(Icons.refresh)), findsOneWidget);
        expect(places(tester), stood);
      }
    });

    testWidgets("that it refuses because the manager's hour is over says what to do about it", (tester) async {
      await opens(
        tester,
        but: (near) => near.says['/settings/food_cost'] = turnedAway(401, 'Sign in with a manager PIN'),
      );
      await open(tester);
      expect(says(tester, 'food-cost-aim'), "The manager's hour here is over: go back and open Location again.");
    });

    // Some rows stood on the page only once the hub had given them: a bill whose answer was lost had no row at all.
    testWidgets('has a row that says so, whatever it is', (tester) async {
      for (final (key, path, words) in rows) {
        final near = await opens(tester, but: (near) => near.hub.failsOn.add(path));
        await open(tester);
        expect(says(tester, key), '$words could not be read. Something went wrong on the hub.', reason: path);
        expect(saying('Asking the hub'), isEmpty, reason: path);
        final others = path == '/settings/food_cost' ? 2 : 1;
        expect(saying('could not be read'), hasLength(others), reason: '$path: the others are as they are');
        expect(tester.widget(row(key)), isA<ListTile>(), reason: '$path: no switch is shown that nobody knows of');
        // what opens a page that reads for itself opens it all the same
        final opensAll = const {'board', 'printers'}.contains(key);
        final (opens_, arrow) = wayIn(tester, key);
        expect((opens_, arrow), (opensAll, opensAll), reason: path);
        expect(again(key), opensAll ? findsNothing : findsOneWidget, reason: path);
        near.hub.failsOn.clear();
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      }
    });
  });

  group('a hub from before a setting', () {
    testWidgets('is said to be older in the row, with nothing to press', (tester) async {
      await opens(tester, fill: (hub) => hub.deliveryFees = null);
      await open(tester);
      expect(says(tester, 'delivery-fee'), 'This hub is older than the delivery fee: update it (sudo hubctl update)');
      expect(wayIn(tester, 'delivery-fee'), (false, false));
      expect(again('delivery-fee'), findsNothing);
    });

    // Some calls give nothing where the hub does not know them, and some are refused: both are an older hub.
    testWidgets('is said to be older, whatever it is, and never to be of another version', (tester) async {
      for (final (key, path, _) in rows) {
        await opens(tester, but: (near) => near.says[path] = turnedAway(404, 'Not Found'));
        await open(tester);
        expect(saying('could not be read'), isEmpty, reason: path);
        expect(saying('Asking the hub'), isEmpty, reason: path);
        if (row(key).evaluate().isNotEmpty && tester.widget(row(key)) is ListTile && !wayIn(tester, key).$1) {
          expect(says(tester, key), startsWith('This hub is older than '), reason: path);
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      }
    });

    testWidgets('shows no row for what only says something of its papers, or of what it does with others', (
      tester,
    ) async {
      await opens(
        tester,
        fill: (hub) {
          everything(hub);
          hub
            ..bill = null
            ..restaurant = null
            ..printLayouts = null
            ..ticketSkips = null
            ..ticketWords = null
            ..shipdayMoves = null
            ..textPreviews = null;
        },
      );
      await open(tester);
      for (final key in const [
        'bill',
        'restaurant-details',
        'print-layouts',
        'ticket-skips',
        'tickets',
        'shipday',
        'texts',
      ]) {
        expect(row(key), findsNothing, reason: key);
      }
      expect(saying('older'), isEmpty);
    });
  });

  testWidgets('with no hub the page says so once, and asks for nothing more until one is there', (tester) async {
    final near = await opens(tester, but: (near) => near.lost.add('/settings/desk_phones'));
    await pass(tester, const Duration(milliseconds: 2100));
    expect(
      tester.widget<NotRead>(find.byType(NotRead)).words,
      "The location's settings could not be read. The hub is not answering.",
    );
    expect(near.asked, hasLength(3));
    near.lost.clear();
    await pass(tester, const Duration(milliseconds: 2500));
    expect(places(tester).length, greaterThan(40));
  });

  testWidgets('what a row said before stands while it cannot be read again after a page was left', (tester) async {
    final near = await opens(tester, size: wholeLocation);
    await open(tester);
    final had = says(tester, 'online-orders');
    near.hub.failsOn.add('/online/status');
    await bringUp(tester, 'hub-keys');
    await tester.tap(row('hub-keys'));
    await tester.pumpAndSettle();
    expect(atLocation(tester), isFalse);
    await back(tester);
    await pass(tester, const Duration(milliseconds: 200));
    expect(says(tester, 'online-orders'), had);
    expect(wayIn(tester, 'online-orders'), (true, true));
  });

  testWidgets('the search shows such a row where it stands, where it says why', (tester) async {
    await opens(tester, but: (near) => near.hub.failsOn.add('/settings/delivery_fee'));
    await open(tester);
    await search(tester, 'delivery fee');
    await tester.tap(found('delivery-fee'));
    await tester.pumpAndSettle();
    expect(atLocation(tester), isTrue);
    expect(onScreen(row('delivery-fee')), isTrue);
  });

  testWidgets('what the search found gives way to the switches it stood in for, once they are there', (tester) async {
    final near = await opens(tester, but: (near) => near.lost.add('/settings/tickets'));
    await pass(tester, const Duration(milliseconds: 2200));
    await tester.tap(row('location-search'));
    await tester.pump();
    await tester.enterText(row('location-search-box'), 'not paid');
    await pass(tester, const Duration(milliseconds: 200));
    expect(found('tickets'), findsOneWidget);
    expect(found('tickets-paid'), findsNothing);
    near.lost.clear();
    await pass(tester, const Duration(seconds: 2));
    expect(found('tickets'), findsNothing);
    expect(found('tickets-paid'), findsOneWidget);
  });
}
