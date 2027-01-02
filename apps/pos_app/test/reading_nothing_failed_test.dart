// One look for reading, nothing and failed (audit of 2026-12-24, part 5), on the screens every order starts
// from: the list of checks and the floor map as somebody signs in, and the menu of a check.

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/cache.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/photos.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/expressive.dart';
import 'package:pos_app/screens/menu_panel.dart';
import 'package:pos_app/screens/middle_words.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/orders_screen.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'counter_test.dart' show takeout;
import 'hub.dart';
import 'tabs_test.dart' show tab;

/// What makes a hub slow: it keeps its answer to the calls [on] picks from [hold] until [answer]. The
/// calls [away] picks reach no hub at all, and to the ones [refuse] answers, that is what the hub says.
class Slow {
  Slow(this.on);
  bool Function(Uri url) on;
  bool Function(Uri url) away = (_) => false;

  /// What becomes of a call that reaches no hub: turned away outright (nothing listens there, an outage at once),
  /// or cut on its way, which one call alone does not make an outage of.
  String how = 'connection refused';
  http.Response? Function(Uri url) refuse = (_) => null;
  Completer<void>? _gate;

  void hold() => _gate = Completer<void>();

  void answer() {
    _gate?.complete();
    _gate = null;
  }
}

/// What a device at work has of its hub's last answers, here without the files: the tax [rates] of the last check it
/// read. A terminal made for a test has read none, so it says no total of a check that no hub gave it.
class RatesKept implements ReadCache {
  const RatesKept(this.rates);

  final Map<String, dynamic> rates;

  @override
  Map<String, dynamic>? peek(String name) => name == 'taxes' ? rates : null;

  @override
  bool get hasMenu => false;

  @override
  Future<Map<String, dynamic>?> get(String name) async => null;

  @override
  Future<void> put(String name, Map<String, dynamic> json) async {}

  @override
  Future<void> touch(String name) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// A terminal whose hub can be made slow to answer the calls [on] picks; with [clock], the time it goes by, and with
/// [cache], what it kept of earlier answers.
Future<(Terminal, Slow)> slowTerminal(
  WidgetTester tester,
  bool Function(Uri url) on, {
  DateTime Function()? clock,
  ReadCache? cache,
}) async {
  SharedPreferences.setMockInitialValues({});
  final settings = Settings(
    device: 't1',
    endpoints: const ['http://hub:8000'],
    prefs: await SharedPreferences.getInstance(),
  );
  final hub = Hub();
  final slow = Slow(on);
  final client = MockClient((request) async {
    if (slow.on(request.url)) await slow._gate?.future;
    if (slow.away(request.url)) throw http.ClientException(slow.how, request.url);
    return slow.refuse(request.url) ?? hub.handle(request);
  });
  final api = PosApi(
    settings,
    client: client,
    encrypted: (_) => client, // over https (docs/tls.md), which Settings learns of, it is the same hub
    clock: clock,
    cache: cache,
  )..offThread = atOnce;
  final session = Session(api)..staff = const Staff(staffId: 's3', name: 'Mike', role: 'manager', method: 'pin');
  final outbox = Outbox(api, settings, store: MemoryStore());
  final photos = PhotoQueue(api, settings, NoCamera(), session, store: MemoryStore());
  tester.view
    ..physicalSize = const Size(1100, 800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(api.dispose);
  return (Terminal(hub, api, outbox, photos, session, settings), slow);
}

/// The home screen as the app builds it for whoever signs in: anew each time, which [who] stands for.
Widget home(Terminal t, String who) => MaterialApp(
  home: OrdersScreen(
    key: ValueKey(who),
    api: t.api,
    outbox: t.outbox,
    settings: t.settings,
    session: t.session,
    camera: NoCamera(),
    photos: t.photos,
  ),
);

/// It said "No open orders. Tap + to start one." long after the + had become the two buttons under the list.
const noOrders = 'No checks are open.';

/// The words in the middle at [at], which is that piece itself (an empty place) or the piece a place that
/// could not be read is drawn with (`NotRead`, docs/one-look.md).
Finder middleOf(Finder at) => find.descendant(of: at, matching: find.byType(MiddleWords), matchRoot: true);

void main() {
  group('the list of checks as somebody signs in', () {
    final row = find.byKey(const ValueKey('order-row:o1'));
    final reading = find.byType(ExpressiveLoadingIndicator);

    Future<(Terminal, Slow)> counter(WidgetTester tester) async {
      final (t, slow) = await slowTerminal(tester, (url) => url.path == '/orders');
      t.settings.opensOn = Settings.listOfChecks;
      return (t, slow);
    }

    testWidgets('with nothing read yet it shows that it is reading: "no open orders" is for the hub to say', (
      tester,
    ) async {
      final (t, slow) = await counter(tester);
      slow.hold();
      await tester.pumpWidget(home(t, 'amy'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(noOrders), findsNothing, reason: 'nobody has said so yet');
      expect(reading, findsOneWidget);
      slow.answer();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(reading, findsNothing);
      expect(find.widgetWithText(MiddleWords, noOrders), findsOneWidget);
      await stop(tester);
    });

    testWidgets('the next person to sign in has the checks from the first frame: what this screen read last', (
      tester,
    ) async {
      final (t, slow) = await counter(tester);
      t.hub.orders.add(table('o1', {}));
      await tester.pumpWidget(home(t, 'amy'));
      await tester.pumpAndSettle();
      expect(row, findsOneWidget);
      // Amy signs out and Ben signs in: the app builds the home screen anew, and the hub is slow to answer it.
      slow.hold();
      await tester.pumpWidget(home(t, 'ben'));
      expect(row, findsOneWidget, reason: 'the list stood empty, saying "No open orders", until the hub answered');
      expect(find.text(noOrders), findsNothing);
      expect(reading, findsNothing);
      // and the hub is asked all the same: a check closed meanwhile leaves the list when it answers
      t.hub.orders.clear();
      slow.answer();
      await tester.pumpAndSettle();
      expect(row, findsNothing);
      expect(find.text(noOrders), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a list no hub could fill says so in its middle, and Try again asks', (tester) async {
      final (t, _) = await counter(tester);
      t.hub.down = true;
      await tester.pumpWidget(home(t, 'amy'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final away = find.byKey(const ValueKey('checks-away'));
      expect(find.text(noOrders), findsNothing, reason: 'with no hub answering nobody knows that');
      expect(reading, findsNothing, reason: 'the read has failed: nothing is on its way');
      expect(
        tester.widget<MiddleWords>(middleOf(away)).words,
        'The checks could not be read. The hub is not answering.',
      );
      t.hub
        ..down = false
        ..orders.add(table('o1', {}));
      await tester.tap(find.descendant(of: away, matching: find.widgetWithText(OutlinedButton, 'Try again')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(away, findsNothing);
      expect(row, findsOneWidget);
      await stop(tester);
    });

    testWidgets('and with no checks open the last time, it says so from the first frame', (tester) async {
      final (t, slow) = await counter(tester);
      await tester.pumpWidget(home(t, 'amy'));
      await tester.pumpAndSettle();
      expect(find.text(noOrders), findsOneWidget);
      slow.hold();
      await tester.pumpWidget(home(t, 'ben'));
      expect(find.text(noOrders), findsOneWidget, reason: 'the hub said so a moment ago: no mark turns for it');
      expect(reading, findsNothing);
      slow.answer();
      await tester.pumpAndSettle();
      await stop(tester);
    });

    testWidgets('Try again shows that it is reading while a hub is asked, and says so again if none answers', (
      tester,
    ) async {
      final (t, slow) = await counter(tester);
      slow.away = (url) => url.path == '/orders';
      await tester.pumpWidget(home(t, 'amy'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final away = find.byKey(const ValueKey('checks-away'));
      expect(away, findsOneWidget);
      slow.hold();
      await tester.tap(find.descendant(of: away, matching: find.widgetWithText(OutlinedButton, 'Try again')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300)); // the one fades into the other
      expect((away.evaluate().length, reading.evaluate().length), (0, 1), reason: 'a press that showed nothing');
      slow.answer();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect((away.evaluate().length, reading.evaluate().length), (1, 0));
      await stop(tester);
    });

    testWidgets('a hub that will not give the checks is heard in its own words', (tester) async {
      final (t, slow) = await counter(tester);
      slow.refuse = (url) =>
          url.path == '/orders' ? http.Response(jsonEncode({'detail': 'This screen is not enrolled.'}), 403) : null;
      await tester.pumpWidget(home(t, 'amy'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<MiddleWords>(middleOf(find.byKey(const ValueKey('checks-away')))).words,
        'The checks could not be read. The hub said: This screen is not enrolled.',
      );
      await stop(tester);
    });

    testWidgets('and it fills by itself once a hub answers', (tester) async {
      final (t, _) = await counter(tester);
      t.hub.down = true;
      await tester.pumpWidget(home(t, 'amy'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('checks-away')), findsOneWidget);
      t.hub
        ..down = false
        ..orders.add(table('o1', {}));
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('checks-away')), findsNothing);
      expect(row, findsOneWidget);
      await stop(tester);
    });
  });

  group('a list of checks with nothing in it says so the house way', () {
    /// The words in the middle of the list, when it says some.
    String? said(WidgetTester tester) =>
        tester.widgetList<MiddleWords>(find.byType(MiddleWords)).map((words) => words.words).singleOrNull;

    Future<Terminal> counter(WidgetTester tester, List<Map<String, dynamic>> orders) async {
      final (t, _) = await slowTerminal(tester, (_) => false);
      t.settings.opensOn = Settings.listOfChecks;
      t.hub.orders.addAll(orders);
      await tester.pumpWidget(home(t, 'amy'));
      await tester.pumpAndSettle();
      return t;
    }

    testWidgets('a search that finds nothing, and a day nothing was opened on', (tester) async {
      await counter(tester, []);
      await tester.tap(find.byKey(const ValueKey('find-open')));
      await tester.pumpAndSettle();
      expect(said(tester), 'No checks were opened in the last day.');
      await tester.enterText(find.byKey(const ValueKey('find-check')), 'zebra');
      await tester.pumpAndSettle();
      expect(said(tester), 'No check matches.');
      await stop(tester);
    });

    testWidgets('a stage of the to-go orders with none in it', (tester) async {
      await counter(tester, [takeout('o1')]);
      expect(said(tester), isNull);
      await tester.tap(find.byKey(const ValueKey('chip:ready')));
      await tester.pumpAndSettle();
      expect(said(tester), 'No to-go orders are ready.');
      await stop(tester);
    });

    testWidgets('the tabs, once the last one is closed', (tester) async {
      final t = await counter(tester, [tab('o1', 'Dana')]);
      await tester.tap(find.byKey(const ValueKey('chip:tabs')));
      await tester.pumpAndSettle();
      expect(said(tester), isNull);
      t.hub.orders.clear();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(said(tester), 'No tabs are open.');
      await stop(tester);
    });
  });

  group('the floor map as somebody signs in', () {
    final table = find.byKey(const ValueKey('table-look:A8'));
    final reading = find.byType(ExpressiveLoadingIndicator);
    final away = find.byKey(const ValueKey('floor-away'));

    testWidgets('the next person to sign in has the tables from the first frame: what this screen read last', (
      tester,
    ) async {
      final (t, slow) = await slowTerminal(tester, (url) => url.path == '/floor');
      await tester.pumpWidget(home(t, 'amy'));
      await tester.pumpAndSettle();
      expect(table, findsOneWidget);
      slow.hold();
      await tester.pumpWidget(home(t, 'ben'));
      expect(table, findsOneWidget, reason: 'a mark turned where the map would be until the hub answered');
      expect(reading, findsNothing);
      slow.answer();
      await tester.pumpAndSettle();
      expect(table, findsOneWidget);
      await stop(tester);
    });

    testWidgets('with nothing read yet it shows that it is reading', (tester) async {
      final (t, slow) = await slowTerminal(tester, (url) => url.path == '/floor');
      slow.hold();
      await tester.pumpWidget(home(t, 'amy'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect((reading.evaluate().length, away.evaluate().length, table.evaluate().length), (1, 0, 0));
      slow.answer();
      await tester.pumpAndSettle();
      expect((reading.evaluate().length, away.evaluate().length, table.evaluate().length), (0, 0, 1));
      await stop(tester);
    });

    testWidgets('a map no hub could give says so in its middle, and Try again asks', (tester) async {
      final (t, _) = await slowTerminal(tester, (_) => false);
      t.hub.down = true;
      await tester.pumpWidget(home(t, 'amy'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(reading, findsNothing, reason: 'the mark kept turning though the read had failed');
      expect(
        tester.widget<MiddleWords>(middleOf(away)).words,
        'The floor could not be read. The hub is not answering.',
      );
      t.hub.down = false;
      await tester.tap(find.descendant(of: away, matching: find.widgetWithText(OutlinedButton, 'Try again')));
      await tester.pumpAndSettle();
      expect(away, findsNothing);
      expect(table, findsOneWidget);
      await stop(tester);
    });

    testWidgets('Try again shows that it is reading while a hub is asked, and says so again if none answers', (
      tester,
    ) async {
      final (t, slow) = await slowTerminal(tester, (url) => url.path == '/floor');
      slow.away = (url) => url.path == '/floor';
      await tester.pumpWidget(home(t, 'amy'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(away, findsOneWidget);
      slow.hold();
      await tester.tap(find.descendant(of: away, matching: find.widgetWithText(OutlinedButton, 'Try again')));
      await tester.pump();
      expect((away.evaluate().length, reading.evaluate().length), (0, 1), reason: 'a press that showed nothing');
      slow.answer();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect((away.evaluate().length, reading.evaluate().length), (1, 0));
      await stop(tester);
    });

    testWidgets('a hub that will not give the floor is heard in its own words', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      slow.refuse = (url) =>
          url.path == '/floor' ? http.Response(jsonEncode({'detail': 'This screen is not enrolled.'}), 403) : null;
      await tester.pumpWidget(home(t, 'amy'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<MiddleWords>(middleOf(away)).words,
        'The floor could not be read. The hub said: This screen is not enrolled.',
      );
      await stop(tester);
    });

    testWidgets('and it fills by itself once a hub answers', (tester) async {
      final (t, _) = await slowTerminal(tester, (_) => false);
      t.hub.down = true;
      await tester.pumpWidget(home(t, 'amy'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(away, findsOneWidget);
      t.hub.down = false;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(away, findsNothing);
      expect(table, findsOneWidget);
      await stop(tester);
    });
  });

  group('the menu of a check', () {
    final menuAway = find.byKey(const ValueKey('menu-away'));
    final dishAway = find.byKey(const ValueKey('dish-away'));
    final gtc = find.byKey(const ValueKey('e:dinner:87:GTC'));
    Finder tryAgain(Finder under) =>
        find.descendant(of: under, matching: find.widgetWithText(OutlinedButton, 'Try again'));

    Future<(Terminal, Slow)> check(WidgetTester tester, void Function(Slow slow) trouble) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      trouble(slow);
      t.hub.orders.add(table('o1', {}));
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      return (t, slow);
    }

    testWidgets('a menu no hub could give says so in its middle, and Try again asks', (tester) async {
      final (_, slow) = await check(tester, (slow) => slow.away = (url) => url.path == '/menu');
      expect(
        tester.widget<MiddleWords>(middleOf(menuAway)).words,
        'The menu could not be read. The hub is not answering.',
      );
      expect(find.byType(ExpressiveLoadingIndicator), findsNothing);
      slow.away = (_) => false;
      await tester.tap(tryAgain(menuAway));
      await tester.pumpAndSettle();
      expect(menuAway, findsNothing);
      expect(find.text("Chef's Specials"), findsOneWidget);
      await stop(tester);
    });

    testWidgets('Try again on the menu shows that it is reading while the hub is asked', (tester) async {
      final (t, slow) = await slowTerminal(tester, (url) => url.path == '/menu');
      slow.away = (url) => url.path == '/menu';
      t.hub.orders.add(table('o1', {}));
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(menuAway, findsOneWidget);
      final panel = find.byType(MenuPanel);
      final reading = find.descendant(of: panel, matching: find.byType(ExpressiveLoadingIndicator));
      slow.hold();
      await tester.tap(tryAgain(menuAway));
      await tester.pump();
      expect((menuAway.evaluate().length, reading.evaluate().length), (0, 1), reason: 'a press that showed nothing');
      slow.answer();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect((menuAway.evaluate().length, reading.evaluate().length), (1, 0));
      await stop(tester);
    });

    testWidgets('a hub that will not give the menu is heard in its own words', (tester) async {
      await check(
        tester,
        (slow) =>
            slow.refuse = (url) =>
                url.path == '/menu' ? http.Response(jsonEncode({'detail': 'The menu is being loaded.'}), 409) : null,
      );
      expect(
        tester.widget<MiddleWords>(middleOf(menuAway)).words,
        'The menu could not be read. The hub said: The menu is being loaded.',
      );
      expect(tryAgain(menuAway), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a dish no hub could give says so in its sheet, and Try again asks', (tester) async {
      final (_, slow) = await check(tester, (slow) => slow.away = (url) => url.path.startsWith('/menu/items/'));
      await tester.pumpAndSettle();
      await tester.tap(find.text("Chef's Specials"));
      await tester.pumpAndSettle();
      await tester.longPress(gtc); // the dish's own sheet: a tap opens the choices in the tray
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<MiddleWords>(middleOf(dishAway)).words,
        'This dish could not be read. The hub is not answering.',
      );
      expect(
        find.descendant(of: find.byType(AlertDialog), matching: find.byType(ExpressiveLoadingIndicator)),
        findsNothing,
      );
      // the sheet is as tall as its words, not as tall as the screen lets it be
      final sheet = find.descendant(of: find.byType(AlertDialog), matching: find.byType(Material)).first;
      expect(tester.getSize(sheet).height, lessThan(400));
      slow.away = (_) => false;
      await tester.tap(tryAgain(dishAway));
      await tester.pumpAndSettle();
      expect(dishAway, findsNothing);
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('Size')), findsWidgets);
      await stop(tester);
    });

    testWidgets('a price the hub would not give is said in the sheet, and the dish is not added at an old price', (
      tester,
    ) async {
      final (_, slow) = await check(tester, (_) {});
      await tester.pumpAndSettle();
      await tester.tap(find.text("Chef's Specials"));
      await tester.pumpAndSettle();
      await tester.longPress(gtc);
      await tester.pumpAndSettle();
      final add = find.widgetWithText(FilledButton, 'Add');
      expect(tester.widget<FilledButton>(add).enabled, isTrue);
      slow.refuse = (url) =>
          url.path == '/menu/price' ? http.Response(jsonEncode({'detail': 'This size left the menu.'}), 409) : null;
      await tester.tap(find.byKey(const ValueKey('size:GTC:pint')));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      final said = find.text('The price could not be read. The hub said: This size left the menu.');
      expect(said, findsOneWidget, reason: 'the sheet said nothing, and kept the price of the other size');
      expect(tester.widget<FilledButton>(add).enabled, isFalse);
      // and it is gone with the next price the hub does give
      slow.refuse = (_) => null;
      await tester.tap(find.byKey(const ValueKey('size:GTC:quart')));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      expect(said, findsNothing);
      expect(tester.widget<FilledButton>(add).enabled, isTrue);
      await stop(tester);
    });

    testWidgets('and the words go when the hub goes away and the sheet prices the dish itself', (tester) async {
      final (_, slow) = await check(tester, (_) {});
      await tester.pumpAndSettle();
      await tester.tap(find.text("Chef's Specials"));
      await tester.pumpAndSettle();
      await tester.longPress(gtc);
      await tester.pumpAndSettle();
      slow.refuse = (url) =>
          url.path == '/menu/price' ? http.Response(jsonEncode({'detail': 'This size left the menu.'}), 409) : null;
      await tester.tap(find.byKey(const ValueKey('size:GTC:pint')));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      final said = find.byKey(const ValueKey('price-not-read'));
      expect(said, findsOneWidget);
      slow
        ..refuse = ((_) => null)
        ..away = (url) => url.path == '/menu/price';
      await tester.tap(find.byKey(const ValueKey('size:GTC:quart')));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      expect(said, findsNothing, reason: 'no hub refused this price: nobody was asked');
      expect(find.byKey(const ValueKey('price-estimated')), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a price this app can make nothing of is no refusal: the sheet has its own, and says so', (
      tester,
    ) async {
      final (_, slow) = await check(tester, (_) {});
      await tester.pumpAndSettle();
      await tester.tap(find.text("Chef's Specials"));
      await tester.pumpAndSettle();
      // (a hub newer than this app, which says a price in a way of its own)
      slow.refuse = (url) => url.path == '/menu/price' ? http.Response(jsonEncode({'net': 1395}), 200) : null;
      await tester.longPress(gtc);
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      expect(find.byKey(const ValueKey('price-not-read')), findsNothing, reason: 'no hub refused this price');
      expect(find.byKey(const ValueKey('price-estimated')), findsOneWidget);
      final add = find.widgetWithText(FilledButton, 'Add');
      expect(tester.widget<FilledButton>(add).enabled, isTrue, reason: 'the dish goes on the check all the same');
      await stop(tester);
    });

    testWidgets('a dish on the check that could not be read to change it says so in the same words', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      slow.away = (url) => url.path.startsWith('/menu/items/');
      t.hub.orders.add(
        table('o1', {
          'L1': {
            'item': "General Tso's Chicken (Quart)",
            'qty': 1,
            'seat': 1,
            'status': 'active',
            'fired': false,
            'request': {'variant_id': 'GTC:quart', 'entry_id': 'dinner:87'},
            'priced': {'item': 'GTC', 'entry_id': 'dinner:87', 'variant_id': 'GTC:quart'},
          },
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text("General Tso's Chicken (Quart)"));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('This dish could not be read. The hub is not answering.'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('while a dish is asked for again its sheet shows that it is reading', (tester) async {
      final semantics = tester.ensureSemantics();
      final (t, slow) = await slowTerminal(tester, (url) => url.path.startsWith('/menu/items/'));
      slow.away = (url) => url.path.startsWith('/menu/items/');
      t.hub.orders.add(table('o1', {}));
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text("Chef's Specials"));
      await tester.pumpAndSettle();
      await tester.longPress(gtc); // the dish's own sheet: a tap opens the choices in the tray
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(dishAway, findsOneWidget);
      slow
        ..away = ((_) => false)
        ..hold();
      await tester.tap(tryAgain(dishAway));
      await tester.pump();
      expect(dishAway, findsNothing, reason: 'the old words stood there while the hub was asked again');
      const said = 'This dish could not be read. The hub is not answering.';
      final kept = find.ancestor(of: find.text(said), matching: find.byType(Visibility));
      expect(tester.widget<Visibility>(kept).visible, isFalse, reason: 'they keep the room, and are not seen');
      // nor read out, nor pressed: a screen reader and a finger find the mark alone
      expect(find.bySemanticsLabel(said), findsNothing);
      expect(find.widgetWithText(OutlinedButton, 'Try again').hitTestable(), findsNothing);
      expect(
        find.descendant(of: find.byType(AlertDialog), matching: find.byType(ExpressiveLoadingIndicator)),
        findsOneWidget,
      );
      slow.answer();
      await tester.pumpAndSettle();
      await stop(tester);
      semantics.dispose();
    });

    testWidgets('and the sheet stays the size it was meanwhile: nothing moves under the finger', (tester) async {
      final (t, slow) = await slowTerminal(tester, (url) => url.path.startsWith('/menu/items/'));
      slow.away = (url) => url.path.startsWith('/menu/items/');
      t.hub.orders.add(table('o1', {}));
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text("Chef's Specials"));
      await tester.pumpAndSettle();
      await tester.longPress(gtc);
      await tester.pumpAndSettle();
      final sheet = find.descendant(of: find.byType(AlertDialog), matching: find.byType(Material)).first;
      final was = tester.getRect(sheet);
      slow.hold();
      await tester.tap(tryAgain(dishAway));
      await tester.pump();
      expect(dishAway, findsNothing);
      expect(tester.getRect(sheet), was, reason: 'the sheet shrank to the reading mark and grew back');
      // and no hub answers again: the same words, the same sheet
      slow.answer();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(dishAway, findsOneWidget);
      expect(tester.getRect(sheet), was);
      await stop(tester);
    });
  });
}
