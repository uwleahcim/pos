import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/calls.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/coursing.dart';
import 'package:pos_app/order_fields.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/photos.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/roster.dart';
import 'package:pos_app/screens/calls_sheet.dart';
import 'package:pos_app/screens/deliveries_screen.dart';
import 'package:pos_app/screens/kitchen_screen.dart';
import 'package:pos_app/screens/menu_panel.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/orders_screen.dart';
import 'package:pos_app/screens/pickup_board_screen.dart';
import 'package:pos_app/screens/status_bar.dart';
import 'package:pos_app/screens/waitlist_screen.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'details.dart';
import 'hub.dart';
import 'reading_nothing_failed_test.dart' show home;

/// The screens under the hub's change feed: they stop asking every two seconds, read the moment they are
/// told, and go back to asking the moment the feed is not there.
void main() {
  Future<(LiveHub, Terminal)> liveTerminal(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = Settings(
      device: 't1',
      endpoints: ['http://hub:8000'],
      prefs: await SharedPreferences.getInstance(),
    );
    final hub = Hub();
    final live = LiveHub(hub);
    final api = PosApi(settings, client: live.client);
    final session = Session(api)..staff = const Staff(staffId: 's3', name: 'Mike', role: 'manager', method: 'pin');
    final outbox = Outbox(api, settings, store: MemoryStore());
    final photos = PhotoQueue(api, settings, NoCamera(), session, store: MemoryStore());
    tester.view
      ..physicalSize = const Size(1100, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    api.live.start(); // as the app does when it starts
    return (live, Terminal(hub, api, outbox, photos, session, settings));
  }

  /// The feed comes up: the hub greets the screen and writes its heartbeat from then on.
  Future<void> goLive(WidgetTester tester, LiveHub live, Terminal t) async {
    expect(live.opened, 1); // opened as soon as a backend answered the screen's first read
    live.hello();
    live.beats();
    await tester.pumpAndSettle();
    expect(t.api.live.isLive, isTrue);
    // Connected, every screen reads once (whatever changed before nobody told it), paced like any told read.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
  }

  /// Ends a test: the screens' timers, the pretend hub's heartbeat, the feed's own.
  Future<void> finish(WidgetTester tester, LiveHub live, Terminal t) async {
    await stop(tester);
    live.close();
    t.api.dispose();
    await tester.pump();
  }

  int reads(Hub hub, String path) => hub.requests.where((r) => r == 'GET $path' || r.startsWith('GET $path?')).length;

  testWidgets('an open check waits to be told, reads when its order changes, and polls when the feed is gone', (
    tester,
  ) async {
    final (live, t) = await liveTerminal(tester);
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
    await tester.pumpAndSettle();
    expect(find.text('Egg Roll'), findsWidgets);
    await goLive(tester, live, t);

    // Twenty seconds in which nothing changes: ten polls before, not one request now.
    t.hub.requests.clear();
    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(t.hub.requests, isEmpty);

    // Another terminal adds a dish to this table: the hub says so and the dish is on this screen at once,
    // not at the next two-second tick.
    (t.hub.orders.single['lines'] as Map)['L2'] = line('Tsingtao', course: '1');
    live.changed(orders: ['o1']);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('Tsingtao'), findsWidgets);
    expect((reads(t.hub, '/orders/o1'), reads(t.hub, '/orders/o1/check')), (1, 1));

    // Somebody else's table changes: nothing for this screen to read.
    t.hub.requests.clear();
    live.changed(orders: ['o9']);
    live.changed(topics: ['settings']);
    await tester.pump(const Duration(seconds: 2));
    expect(t.hub.requests, isEmpty);

    // By itself it still asks once in thirty seconds, in case the hub never said.
    await tester.pump(const Duration(seconds: 30));
    await tester.pump();
    expect(reads(t.hub, '/orders/o1'), 1);

    // The feed ends (the hub restarts): the screen asks every two seconds again, as it always did.
    t.hub.requests.clear();
    live.drop();
    await tester.pump();
    expect(t.api.live.isLive, isFalse);
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(reads(t.hub, '/orders/o1'), greaterThanOrEqualTo(2));
    await finish(tester, live, t);
  });

  testWidgets('the list of checks and the floor read when the hub says an order changed, a burst as two reads', (
    tester,
  ) async {
    final (live, t) = await liveTerminal(tester);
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
    await goLive(tester, live, t);

    t.hub.requests.clear();
    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(t.hub.requests, isEmpty); // the floor and the list, both quiet

    // A table is seated on another terminal.
    t.hub.orders.add({
      ...table('o2', {'L1': line('Tsingtao')}),
      'fields': {'table': 'B7', 'guests': 4, 'order_type': 'dine_in'},
    });
    live.changed(orders: ['o2']);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect((reads(t.hub, '/orders'), reads(t.hub, '/floor')), (1, 1));
    await tester.tap(find.byTooltip('List of checks'));
    await tester.pumpAndSettle();
    expect(find.text('Table B7'), findsOneWidget);

    // A rush: ten changes inside a second are one read now and one a second later, not ten.
    await tester.pump(const Duration(seconds: 2));
    t.hub.requests.clear();
    for (var i = 0; i < 10; i++) {
      live.changed(orders: ['o$i']);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(seconds: 3));
    expect(reads(t.hub, '/orders'), 2);

    // An older hub's terminal, or a feed that is down: every two seconds, as before.
    t.hub.requests.clear();
    live.drop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(reads(t.hub, '/orders'), greaterThanOrEqualTo(2));
    await finish(tester, live, t);
  });

  // The hub tells of a change once, and its feed says nothing of an answer that is lost on the way: the change was
  // on these screens half a minute later, when they asked by themselves.
  group('a change whose read is lost on its way is on the screen two seconds later', () {
    Widget home(Terminal t, String opensOn) {
      t.settings.opensOn = opensOn;
      return OrdersScreen(
        api: t.api,
        outbox: t.outbox,
        settings: t.settings,
        session: t.session,
        camera: NoCamera(),
        photos: t.photos,
      );
    }

    Widget deliveries(Terminal t) => DeliveriesScreen(
      api: t.api,
      outbox: t.outbox,
      session: t.session,
      roster: const Roster([]),
      onOpen: (_) async {},
    );

    for (final (name, path, screen) in <(String, String, Widget Function(Terminal))>[
      ('the list of checks', '/orders', (t) => home(t, Settings.listOfChecks)),
      ('the floor map', '/orders', (t) => home(t, Settings.floorMap)),
      ('a check', '/orders/o1', (t) => OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1')),
      ('the kitchen', '/kitchen/screen', (t) => KitchenScreen(api: t.api, outbox: t.outbox, stations: const ['hot'])),
      ('the pickup board', '/orders', (t) => PickupBoardScreen(api: t.api)),
      ("the deliveries as Shipday has them", '/shipday', deliveries),
      ('the waitlist', '/waitlist', (t) => WaitlistScreen(api: t.api, staffId: 's4')),
      ('the book beside the waitlist', '/reservations', (t) => WaitlistScreen(api: t.api, staffId: 's4')),
    ]) {
      testWidgets(name, (tester) async {
        final (live, t) = await liveTerminal(tester);
        t.hub
          ..orders.add(table('o1', {'L1': line('Egg Roll')}))
          ..shipday = Hub.shipdayStands();
        await tester.pumpWidget(MaterialApp(home: screen(t)));
        await tester.pumpAndSettle();
        await goLive(tester, live, t);
        await tester.pump(const Duration(seconds: 3));
        t.hub.requests.clear();
        live.cut.add(path);
        live.changed(orders: ['o1'], topics: ['shipday', 'waitlist', 'reservations']);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 10));
        expect(live.cut, isEmpty, reason: 'it was asked for, and the answer was lost');
        expect(reads(t.hub, path), 0);
        await tester.pump(const Duration(seconds: 2));
        await tester.pump();
        expect(reads(t.hub, path), 1);
        expect(t.api.connection.value.isOnline, isTrue, reason: 'one lost call is no outage');
        // and answered, it is quiet again
        await tester.pump(const Duration(seconds: 20));
        expect(reads(t.hub, path), 1);
        await finish(tester, live, t);
      });
    }
  });

  // The sheet of an order's calls asks for nothing by itself: a recording it was told of and did not get stood on it no
  // sooner than the next one of the evening.
  testWidgets('a call whose recording is new is on the sheet of the calls though the answer was lost on its way', (
    tester,
  ) async {
    final (live, t) = await liveTerminal(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CallsSheet(api: t.api, orderId: 'o1', calls: const OrderCalls(linked: true), access: CallsAccess()),
        ),
      ),
    );
    await t.api.health();
    await tester.pump();
    await goLive(tester, live, t);
    final call = find.textContaining('They called');
    expect(call, findsNothing);
    t.hub
      ..orders.add(table('o1', {'L1': line('Egg Roll')}))
      ..calls = {
        'o1': [Hub.recorded('a', t.hub.clockNow)],
      };
    live.cut.add('/orders/o1/calls');
    live.changed(topics: ['calls']);
    await tester.pumpAndSettle();
    expect(live.cut, isEmpty, reason: 'it was asked for, and the answer was lost');
    expect(call, findsOneWidget);
    await finish(tester, live, t);
  });

  // What the home screen keeps beside its checks it reads when the hub says it changed and every half minute, the notes
  // every two: a table booked a moment ago, a customer's text or the kitchen's rush was as late as that after one lost
  // answer.
  group('what the home screen keeps beside its checks and was lost on its way', () {
    const beside = [
      ('the quote times', '/settings/quotes'),
      ('the time clock', '/settings/time_clock'),
      ('the contests', '/settings/contests'),
      ('who may do what', '/settings/powers'),
      ('who works here', '/staff'),
      ('the notes for the shift', '/notes'),
      ('the waitlist', '/waitlist'),
      ('the book', '/reservations'),
      ('the online orders', '/online/status'),
      ('the texts', '/texts/unread'),
      ("Shipday's deliveries", '/shipday'),
      ("the hub's machine", '/hub/machine'),
    ];

    /// A manager's screen with something of each of them to ask for.
    Future<(LiveHub, Terminal)> managers(WidgetTester tester) async {
      final (live, t) = await liveTerminal(tester);
      t.hub
        ..textThreads = []
        ..shipday = Hub.shipdayStands()
        ..online = Hub.onlineStatus();
      t.api.signedInToken = 'signed-Mike';
      await t.api.health();
      await tester.pump();
      return (live, t);
    }

    // (a dozen calls at every tick, each waited for and six at a time: whatever somebody taps stands behind them)
    testWidgets('is not asked for over and over while no hub answers', (tester) async {
      final (live, t) = await managers(tester);
      live
        ..down = true
        ..drop();
      await tester.pumpWidget(home(t, 'mike'));
      await tester.pump(const Duration(seconds: 1));
      final asked = {for (final (name, path) in beside) name: live.unheard.where((it) => it == path).length};
      expect(asked.values, everyElement(1));
      await tester.pump(const Duration(seconds: 20));
      for (final (name, path) in beside) {
        expect(live.unheard.where((it) => it == path), hasLength(1), reason: name);
      }
      expect(
        live.unheard.where((it) => it == '/orders').length,
        greaterThan(5),
        reason: 'the checks are what it asks for',
      );
      await finish(tester, live, t);
    });

    for (final (name, path) in beside) {
      testWidgets('is asked for again two seconds later: $name', (tester) async {
        final (live, t) = await managers(tester);
        await goLive(tester, live, t);
        live.cut.add(path);
        await tester.pumpWidget(home(t, 'mike'));
        await tester.pump(const Duration(milliseconds: 500));
        expect(live.cut, isEmpty, reason: 'it was asked for, and the answer was lost');
        expect(reads(t.hub, path), 0);
        await tester.pump(const Duration(seconds: 2));
        await tester.pump();
        expect(reads(t.hub, path), 1);
        // and answered, it is quiet again
        await tester.pump(const Duration(seconds: 20));
        expect(reads(t.hub, path), 1);
        await finish(tester, live, t);
      });
    }

    testWidgets('and is on the screen as soon as it is there: who takes deliveries out', (tester) async {
      final (live, t) = await liveTerminal(tester);
      final nobody = t.hub.roster;
      t.hub.withDrivers();
      await t.api.health();
      await tester.pump();
      await goLive(tester, live, t);
      live.cut.add('/staff');
      await tester.pumpWidget(home(t, 'mike'));
      await tester.pumpAndSettle();
      final deliveries = find.byKey(const ValueKey('home-quick:deliveries'));
      expect(live.cut, isEmpty, reason: 'it was asked for, and the answer was lost');
      expect(deliveries, findsNothing);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(deliveries, findsOneWidget);

      // and so is what a manager changed about the staff on another screen
      t.hub.roster = nobody;
      live.changed(topics: ['settings']);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(deliveries, findsNothing);
      await finish(tester, live, t);
    });

    testWidgets('and what stood there before stays: the texts nobody has read', (tester) async {
      final (live, t) = await liveTerminal(tester);
      t.hub.conversation('+17815550142', name: 'Pat', unread: 1, [
        Hub.aText('t1', '+17815550142', 'Running late', atMs: t.hub.clockNow),
      ]);
      await t.api.health();
      await tester.pump();
      await goLive(tester, live, t);
      await tester.pumpWidget(home(t, 'mike'));
      await tester.pumpAndSettle();
      final dot = find.descendant(of: find.byKey(const ValueKey('home-more')), matching: find.byType(Badge));
      expect(tester.widget<Badge>(dot).isLabelVisible, isTrue);
      final before = reads(t.hub, '/texts/unread');

      live.cut.add('/texts/unread');
      live.changed(topics: ['texts']);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(live.cut, isEmpty, reason: 'it was asked for, and the answer was lost');
      expect(tester.widget<Badge>(dot).isLabelVisible, isTrue, reason: 'nobody said that they were read');
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(reads(t.hub, '/texts/unread'), before + 1);
      expect(tester.widget<Badge>(dot).isLabelVisible, isTrue);

      // a hub that fails on them says no more about them than one whose answer was lost
      t.hub.failsOn.add('/texts/unread');
      live.changed(topics: ['texts']);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(tester.widget<Badge>(dot).isLabelVisible, isTrue);
      expect(t.hub.failed, ['/texts/unread']);
      await tester.pump(const Duration(seconds: 10));
      expect(t.hub.failed, hasLength(1), reason: 'it would fail on them again');

      // one that says that this person may not read them, or that has none, takes the button away
      t.hub.failsOn.clear();
      Future<bool> after(void Function() change) async {
        change();
        live.changed(topics: ['texts']);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 10));
        return tester.widget<Badge>(dot).isLabelVisible;
      }

      expect(await after(() => t.hub.textsNotFor.add('s3')), isFalse);
      expect(homeIds(tester), isNot(contains('texts')));
      expect(await after(t.hub.textsNotFor.clear), isTrue);
      expect(homeIds(tester), contains('texts'));
      expect(await after(() => t.hub.textThreads = null), isFalse);
      expect(homeIds(tester), isNot(contains('texts')));
      await finish(tester, live, t);
    });
  });

  // The check is read, and one thing that hangs on it is lost on the way. It was not asked for again for as long as
  // the check was open, and nothing said that it was missing: a note ("no MSG") that nobody saw.
  group('what hangs on a check and was lost on its way', () {
    const linda = '7815550142', tom = '7815550177';
    final note = find.textContaining('no MSG');

    Map<String, dynamic> card(String digits, String note) => {
      'phone': digits,
      'known': true,
      'name': 'Linda Chen',
      'note': note,
      'tags': <String>[],
      'orders': 3,
      'recent': <dynamic>[],
    };

    /// A terminal under the feed whose hub has a check with everything that can hang on one: a to-go order with a
    /// number, or a table's ([seated]).
    Future<(LiveHub, Terminal)> counter(WidgetTester tester, {bool seated = false}) async {
      final (live, t) = await liveTerminal(tester);
      t.hub
        ..orders.add({
          ...table('o1', {'L1': line('Egg Roll')}),
          if (!seated) 'fields': {'order_type': 'takeout', 'channel': 'phone', 'phone': '781 555 0142'},
        })
        ..customers[linda] = card(linda, 'no MSG')
        ..customers[tom] = card(tom, 'side door')
        ..textThreads = []
        ..calls!['o1'] = [Hub.recorded('c1', 1000)]
        ..parties = [
          Hub.waitParty('p1', 'Chen', 4, atMs: 1000, note: 'Window table')
            ..addAll({'status': 'seated', 'order_id': 'o1', 'seated_ms': 2000}),
        ]
        ..bookings = [Hub.booking('b1', 'Chen', 4, day: '2026-11-17', time: '18:30', table: 'A8', phone: linda)];
      await t.api.health();
      await tester.pump();
      await goLive(tester, live, t);
      t.hub.requests.clear();
      return (live, t);
    }

    Future<void> open(WidgetTester tester, Terminal t, {Changed? opening}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(
            api: t.api,
            outbox: t.outbox,
            photos: t.photos,
            orderId: opening == null ? 'o1' : 'new',
            session: t.session,
            opening: opening,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
    }

    for (final (name, path, shown) in <(String, String, Finder)>[
      ('the note about its customer', '/customers/lookup', note),
      ('the calls with their number', '/orders/o1/calls', find.byKey(const ValueKey('calls-listen'))),
      ('the way to text them', '/texts/with/%2B17815550142', find.byKey(const ValueKey('text-strip'))),
      ('the party the host seated', '/orders/o1/seated', find.textContaining('Window table')),
    ]) {
      testWidgets('is there two seconds later: $name', (tester) async {
        final (live, t) = await counter(tester, seated: path.endsWith('/seated'));
        live.cut.add(path);
        await open(tester, t);
        expect(live.cut, isEmpty, reason: 'it was asked for, and the answer was lost');
        expect(find.text('Egg Roll'), findsWidgets, reason: 'the check itself is there');
        expect(shown, findsNothing);
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump();
        expect(shown, findsOneWidget);
        // and answered, it is quiet again
        await tester.pump(const Duration(seconds: 20));
        expect(reads(t.hub, path), 1);
        await finish(tester, live, t);
      });
    }

    // The allergens are asked for beside the check: lost at once they come with it, and lost a while later as the rest.
    for (final (known, after) in const [('at once', Duration.zero), ('a second later', Duration(seconds: 1))]) {
      testWidgets('is there all the same: the button for an allergy, known to be lost $known', (tester) async {
        final (live, t) = await counter(tester);
        live
          ..cut.add('/menu/allergens')
          ..cutAfter = after;
        await open(tester, t);
        expect(live.cut, isEmpty, reason: 'it was asked for, and the answer was lost');
        expect(find.text('Allergy'), after == Duration.zero ? findsOneWidget : findsNothing);
        await tester.pump(after);
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump();
        expect(find.text('Allergy'), findsOneWidget);
        await tester.pump(const Duration(seconds: 20));
        expect(reads(t.hub, '/menu/allergens'), 1, reason: 'and answered, it is quiet again');
        await finish(tester, live, t);
      });
    }

    // An order that a call brought up, and nothing is written of it yet: the line over it says the note, and its
    // details who calls and the tables they have booked.
    for (final (name, path, shown) in <(String, String, Finder)>[
      ('the note about who calls', '/customers/lookup', note),
      ('their name', '/customers/lookup', find.widgetWithText(TextField, 'Linda Chen')),
      ('the tables they have booked', '/reservations/caller', find.byKey(const ValueKey('caller-tables'))),
    ]) {
      testWidgets('is there two seconds later on a new order for a caller: $name', (tester) async {
        final (live, t) = await counter(tester);
        live.cut.add(path);
        await open(
          tester,
          t,
          opening: Changed([Fields.orderType('takeout'), Fields.channel('phone'), Fields.phone('(781) 555-0142')]),
        );
        expect(live.cut, isEmpty);
        expect((reads(t.hub, path), shown.evaluate().length), (0, 0));
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump();
        final asked = reads(t.hub, path);
        expect(asked, inInclusiveRange(1, 2), reason: 'for the line and for the details');
        if (path == '/reservations/caller') await openDetails(tester); // (which is where they are said)
        expect(shown, findsWidgets);
        await tester.pump(const Duration(seconds: 20));
        expect(reads(t.hub, path), asked, reason: 'and answered, it is quiet again');
        expect(t.outbox.localOps('new'), isEmpty, reason: 'and it is still no order');
        await finish(tester, live, t);
      });
    }

    // How a to-go order may leave and what that costs is asked for once a check too, and stands in its details.
    // Without the first nobody could make it a delivery there; without the second it went out with no fee.
    for (final (name, path, fields, shown) in const <(String, String, Map<String, dynamic>, String)>[
      ('how it may leave', '/settings/quotes', {}, 'handover:delivery'),
      ('what a delivery costs', '/settings/delivery_fee', {'handover': 'delivery', 'address': '12 Elm St'}, 'fee:2'),
    ]) {
      for (final written in [true, false]) {
        testWidgets('is there two seconds later: $name${written ? '' : ', on a new order'}', (tester) async {
          final (live, t) = await counter(tester);
          t.hub.deliveryFees = Hub.milesFees;
          final order = t.hub.orders.single;
          // (with its customer's name: else the details write in the one the number is known by, and it is read again)
          order['fields'] = <String, dynamic>{
            ...order['fields'] as Map<String, dynamic>,
            'customer_name': 'Linda',
            ...fields,
          };
          live.cut.add(path);
          await open(
            tester,
            t,
            opening: written
                ? null
                : Changed([
                    Fields.orderType('takeout'),
                    Fields.channel('phone'),
                    if (fields.isNotEmpty) Fields.handover('delivery'),
                  ]),
          );
          expect(live.cut, isEmpty, reason: 'it was asked for, and the answer was lost');
          await openDetails(tester);
          expect(find.byKey(ValueKey(shown)), findsNothing);
          await tester.pump(const Duration(seconds: 2));
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pumpAndSettle();
          expect(find.byKey(ValueKey(shown)), findsOneWidget);
          await tester.pump(const Duration(seconds: 20));
          expect(reads(t.hub, path), 1, reason: 'and answered, it is quiet again');
          await finish(tester, live, t);
        });
      }
    }

    testWidgets('does not take down what stood there of the same customer', (tester) async {
      final (live, t) = await counter(tester);
      await open(tester, t);
      expect(note, findsOneWidget);
      live.cut.add('/customers/lookup');
      t.hub.orders.single['status'] = 'closed'; // another screen closed it: the hub is asked again what they earned
      live.changed(orders: ['o1']);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(live.cut, isEmpty);
      expect(note, findsOneWidget);
      await finish(tester, live, t);
    });

    testWidgets('takes down what was said of another customer', (tester) async {
      final (live, t) = await counter(tester);
      await open(tester, t);
      expect(note, findsOneWidget);
      live.cut.add('/customers/lookup');
      (t.hub.orders.single['fields'] as Map)['phone'] = '781 555 0177';
      live.changed(orders: ['o1']);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(live.cut, isEmpty);
      expect(note, findsNothing, reason: 'it is Tom\'s order now, and the note is Linda\'s');
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(find.textContaining('side door'), findsOneWidget);
      await finish(tester, live, t);
    });

    // (each of them came after the first hubs: one from before it says so, and is not asked every two seconds)
    for (final (name, path, older) in <(String, String, void Function(Hub hub))>[
      ('the customer', '/customers/lookup', (hub) => hub.customers.clear()),
      ('the calls', '/orders/o1/calls', (hub) => hub.calls = null),
      ('the texts', '/texts/with/%2B17815550142', (hub) => hub.textThreads = null),
      ('what a delivery costs', '/settings/delivery_fee', (hub) => hub.deliveryFees = null),
      ('the allergens', '/menu/allergens', (hub) => hub.allergens = null),
    ]) {
      testWidgets('is asked for once of a hub from before it: $name', (tester) async {
        final (live, t) = await counter(tester);
        older(t.hub);
        await open(tester, t);
        await tester.pump(const Duration(seconds: 20));
        expect((reads(t.hub, path), reads(t.hub, '/orders/o1')), (1, 1), reason: 'nor is the check read again for it');
        await finish(tester, live, t);
      });
    }

    // (nor what a hub newer than this app says in a way it cannot read: it says the same two seconds later)
    for (final (name, path, newer) in <(String, String, void Function(Hub hub))>[
      (
        'the customer',
        '/customers/lookup',
        (hub) => hub.customers[linda] = {...card(linda, ''), 'note': const <int>[]},
      ),
      (
        'the calls',
        '/orders/o1/calls',
        (hub) => hub.calls!['o1'] = [
          const {'id': 7},
        ],
      ),
      ('what a delivery costs', '/settings/delivery_fee', (hub) => hub.deliveryFees = const {'fees': 7}),
      (
        'the allergens',
        '/menu/allergens',
        (hub) => hub.allergens = const [
          {'allergen': 7},
        ],
      ),
    ]) {
      testWidgets('is not asked for every two seconds where this app cannot read the answer: $name', (tester) async {
        final (live, t) = await counter(tester);
        newer(t.hub);
        await open(tester, t);
        await tester.pump(const Duration(seconds: 20));
        expect((reads(t.hub, path), reads(t.hub, '/orders/o1')), (1, 1), reason: 'nor is the check read again for it');
        await finish(tester, live, t);
      });
    }

    testWidgets('is asked for once on a new order too', (tester) async {
      final (live, t) = await counter(tester);
      t.hub
        ..customers.clear()
        ..callersOld = true;
      await open(
        tester,
        t,
        opening: Changed([Fields.orderType('takeout'), Fields.channel('phone'), Fields.phone('(781) 555-0142')]),
      );
      final asked = reads(t.hub, '/customers/lookup');
      expect(asked, inInclusiveRange(1, 2), reason: 'for the line and for the details');
      await tester.pump(const Duration(seconds: 20));
      expect((reads(t.hub, '/customers/lookup'), reads(t.hub, '/reservations/caller')), (asked, 1));
      await finish(tester, live, t);
    });
  });

  testWidgets('an 86 on another terminal reaches an open menu at once, and the revision is no longer polled', (
    tester,
  ) async {
    final (live, t) = await liveTerminal(tester);
    t.hub.revision = 3;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MenuPanel(api: t.api, onChosen: (_) {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Appetizers'));
    await tester.pumpAndSettle();
    expect(find.text('Egg roll'), findsOneWidget);
    expect(find.text('86'), findsNothing);

    t.hub.requests.clear();
    await goLive(tester, live, t);
    expect(reads(t.hub, '/menu'), 1); // connected: read once, for the save or the 86 it may have missed
    expect(reads(t.hub, '/menu/revision'), 0);

    // Fifty seconds of service: ten revision checks before, none now.
    t.hub.requests.clear();
    await tester.pump(const Duration(seconds: 50));
    await tester.pump();
    expect(t.hub.requests, isEmpty);

    // The kitchen runs out of egg rolls and someone 86s them on another terminal. The revision does not move
    // for an 86, so polling never showed this before the five-minute reload.
    final menu = fixture('menu');
    final eggRoll = (((menu['menus'] as List)[0]['sections'] as List)[0]['entries'] as List)[0] as Map;
    ((eggRoll['variants'] as List)[0] as Map)['status'] = 'sold_out';
    t.hub.menu = menu;
    live.changed(topics: ['menu']);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(reads(t.hub, '/menu'), 1);
    expect(find.text('86'), findsOneWidget);
    expect(find.text('Egg roll'), findsOneWidget); // still in the category it had open

    // An order changing is nothing to the menu.
    t.hub.requests.clear();
    live.changed(orders: ['o1']);
    await tester.pump(const Duration(seconds: 1));
    expect(t.hub.requests, isEmpty);

    // The feed breaks off, and the egg rolls are back on sale before it stands again: nobody told this screen.
    ((eggRoll['variants'] as List)[0] as Map)['status'] = 'available';
    live.drop();
    await tester.pump(const Duration(seconds: 2));
    expect(live.opened, 2);
    expect(find.text('86'), findsOneWidget);
    live.hello();
    await tester.pumpAndSettle();
    expect(find.text('86'), findsNothing);
    await finish(tester, live, t);
  });

  testWidgets('a dish 86\'d elsewhere shows within seconds, where the hub first refused to give the menu', (
    tester,
  ) async {
    final (live, t) = await liveTerminal(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MenuPanel(api: t.api, onChosen: (_) {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Appetizers'));
    await tester.pumpAndSettle();
    await goLive(tester, live, t);

    final menu = fixture('menu');
    final eggRoll = (((menu['menus'] as List)[0]['sections'] as List)[0]['entries'] as List)[0] as Map;
    ((eggRoll['variants'] as List)[0] as Map)['status'] = 'sold_out';
    t.hub
      ..menu = menu
      ..failsOn.add('/menu');
    live.changed(topics: ['menu']);
    await goBy(tester, 1);
    expect(find.text('86'), findsNothing);
    t.hub.failsOn.clear();
    await goBy(tester, 6);
    expect(find.text('86'), findsOneWidget);
    await finish(tester, live, t);
  });

  testWidgets('a dish read once is not asked for again on the next check, until the hub says the menu changed', (
    tester,
  ) async {
    final (live, t) = await liveTerminal(tester);
    await t.api.health(); // a screen's own asking finds the hub, and the feed opens on it
    await tester.pump();
    int asked() => reads(t.hub, '/menu/items/GTC');

    // The feed is not up yet, so nothing says when the menu changes: asked every time, as it always was.
    await t.api.item('GTC');
    await t.api.item('GTC');
    expect(asked(), 2);

    await goLive(tester, live, t);
    t.hub.requests.clear();
    final first = await t.api.item('GTC');
    expect(asked(), 1);
    // the same dish on the next check, and the one after: nothing is asked of the hub, nothing waited for
    expect(await t.api.item('GTC'), same(first));
    expect(await t.api.item('GTC'), same(first));
    expect(asked(), 1);
    await t.api.item('GTC', entryId: 'e9'); // the dish where another menu lists it is another read
    expect(asked(), 2);

    // A choice is 86'd on another terminal, or a manager saves the menu: what was kept goes at that word.
    live.changed(topics: ['menu']);
    await tester.pump();
    await t.api.item('GTC');
    expect(asked(), 3);
    await t.api.item('GTC');
    expect(asked(), 3);

    // An order changing is nothing to the dishes.
    live.changed(orders: ['o1']);
    await tester.pump();
    await t.api.item('GTC');
    expect(asked(), 3);

    // The feed drops: nothing would say that the menu changed, so every tap asks again.
    live.drop();
    await tester.pump();
    expect(t.api.live.isLive, isFalse);
    await t.api.item('GTC');
    await t.api.item('GTC');
    expect(asked(), 5);
    await finish(tester, live, t);
  });

  testWidgets('the menu of the next check is there from its first frame, from what was read for the one before', (
    tester,
  ) async {
    final (live, t) = await liveTerminal(tester);
    Widget panel() => MaterialApp(
      home: Scaffold(
        body: MenuPanel(key: UniqueKey(), api: t.api, onChosen: (_) {}),
      ),
    );
    // The first check of the day: nothing is held, and the menu comes with the hub's answer.
    expect(t.api.menusHeld(), isNull);
    await tester.pumpWidget(panel());
    expect(find.text('Appetizers'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Appetizers'), findsOneWidget);
    expect(t.api.menusHeld(), isNotNull);

    // The check is left and another opened: its first frame has the menu, before any answer.
    await tester.pumpWidget(const SizedBox());
    t.hub.requests.clear();
    await tester.pumpWidget(panel());
    expect(find.text('Appetizers'), findsOneWidget);
    // and the hub is asked all the same whether that menu still stands
    await tester.pumpAndSettle();
    expect(reads(t.hub, '/menu'), 1);
    expect(find.text('Appetizers'), findsOneWidget);

    // A menu saved meanwhile: the panel that opens next shows the one it had, then the new one.
    final menu = fixture('menu');
    ((menu['menus'] as List)[0]['sections'] as List)[0]['name'] = 'Small plates';
    t.hub.menu = menu;
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(panel());
    expect(find.text('Appetizers'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Small plates'), findsOneWidget);
    expect(find.text('Appetizers'), findsNothing);
    await finish(tester, live, t);
  });

  testWidgets('the status sheet says whether changes are pushed or asked for', (tester) async {
    final (live, t) = await liveTerminal(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showStatusDetails(context, api: t.api, outbox: t.outbox),
              child: const Text('status'),
            ),
          ),
        ),
      ),
    );
    await t.api.health();
    await tester.pump();
    await tester.tap(find.text('status'));
    await tester.pumpAndSettle();
    expect(find.text('Asking for changes every 2 seconds'), findsOneWidget);
    expect(find.text('Connecting to live updates'), findsOneWidget);

    live.hello();
    live.beats();
    await tester.pumpAndSettle();
    expect(find.text('Changes arrive as they happen'), findsOneWidget);
    expect(find.text('Asking for changes every 2 seconds'), findsNothing);
    await finish(tester, live, t);
  });

  testWidgets('against a hub from before the feed the status sheet says to update it', (tester) async {
    final (live, t) = await liveTerminal(tester);
    live.refuse = 404;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showStatusDetails(context, api: t.api, outbox: t.outbox),
              child: const Text('status'),
            ),
          ),
        ),
      ),
    );
    await t.api.health();
    await tester.pump();
    await tester.tap(find.text('status'));
    await tester.pumpAndSettle();
    expect(find.text('Asking for changes every 2 seconds'), findsOneWidget);
    expect(find.text('This hub has no live updates yet: update it'), findsOneWidget);
    await finish(tester, live, t);
  });
}
