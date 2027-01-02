// Working through an outage (audit of 2026-12-24, part 3, findings 5 and 6): a tap does not wait out a hub
// that is already known to be away, and a check that was read before the hub went away opens as it was read.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/cache.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/screens/bar_note.dart';
import 'package:pos_app/screens/expressive.dart';
import 'package:pos_app/screens/middle_words.dart';
import 'package:pos_app/screens/order_screen.dart';

import 'capture_only_test.dart' show FakeBackends, harness, removed;
import 'hub.dart';
import 'reading_nothing_failed_test.dart' show Slow, middleOf, slowTerminal;
import 'walk_in_number_test.dart' show lindaCard, lindasCheck;

const hub = 'http://hub:8000';

/// Lets real work finish (a saved copy is a file): a pause at a time until [done], two seconds at most.
Future<void> until(bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(done(), isTrue);
}

/// Whatever still waits for the hub ends with the test, and what it is then told is saved before the
/// folder of its saved copies is removed.
Future<void> ended(FakeBackends backends, ReadCache cache) async {
  backends.letGo();
  await pumpEventQueue();
  await cache.settled();
}

void main() {
  group('a read with a saved copy, while no hub answers', () {
    /// A device that read the menu and whose hub then went away: a call found nothing listening, and the
    /// bar says so. Its calls wait an hour for an answer, so a test that waits for a silent hub fails.
    Future<(FakeBackends, PosApi, ReadCache)> afterTheHubWent() async {
      final (backends, api, _, cache) = await harness(timeout: const Duration(hours: 1));
      addTearDown(() => ended(backends, cache));
      await api.menus();
      backends.down.add(hub);
      expect((await api.menus()).$1, 3); // asked, refused at the door, and answered from the saved copy
      expect(api.connection.value.isOnline, isFalse);
      backends.down.clear();
      return (backends, api, cache);
    }

    test('it is answered at once from the saved copy: no tap waits for a hub that says nothing', () async {
      final (backends, api, _) = await afterTheHubWent();
      backends.hold();
      (int, List<Menu>)? got;
      unawaited(api.menus().then((answer) => got = answer));
      await until(() => got != null);
      expect(got!.$1, 3);
      // and the hub is asked all the same, behind the answer
      await until(() => backends.waiting == 1);
    });

    test('the hub asked behind it says when it is back, and what it said is kept for the next read', () async {
      final (backends, api, _) = await afterTheHubWent();
      backends.hold();
      expect((await api.menus()).$1, 3);
      await until(() => backends.waiting == 1);
      backends.revision = 4; // the menu was saved on another screen meanwhile
      backends.letGo();
      await until(() => api.connection.value.isOnline);
      expect((await api.menus()).$1, 4);
      // kept as any answer is: it is what the next outage falls back on
      backends.down.add(hub);
      expect((await api.menus()).$1, 4);
    });

    test('one call is behind the saved answers of a read at a time: three taps are not three calls', () async {
      final (backends, api, _) = await afterTheHubWent();
      backends.hold();
      for (var tap = 0; tap < 3; tap++) {
        expect((await api.menus()).$1, 3);
      }
      await pumpEventQueue();
      expect(backends.waiting, 1);
    });

    test('a call behind that found no hub is not the last: the next read asks again', () async {
      final (backends, api, _) = await afterTheHubWent();
      backends.down.add(hub);
      expect((await api.menus()).$1, 3);
      await pumpEventQueue(); // the call behind it was refused at the door
      expect(api.connection.value.isOnline, isFalse);
      backends
        ..down.clear()
        ..revision = 4;
      expect((await api.menus()).$1, 3); // at once, and the hub is asked behind it once more
      await until(() => api.connection.value.isOnline);
      expect((await api.menus()).$1, 4);
    });

    test('a hub nobody has asked yet is asked first: a device just started does not answer with last night', () async {
      final folder = await Directory.systemTemp.createTemp('pos_read_cache');
      addTearDown(() => removed(folder));
      final (_, before, _, saved) = await harness(folder: folder);
      await before.menus();
      await saved.settled();

      // the same device, started again: no call has said anything of the hub yet
      final backends = FakeBackends()..revision = 4;
      final (_, api, _, cache) = await harness(folder: folder, backends: backends, timeout: const Duration(hours: 1));
      addTearDown(() => ended(backends, cache));
      backends.hold();
      final asked = api.menus();
      await until(() => backends.waiting == 1);
      backends.letGo();
      expect((await asked).$1, 4);
    });

    test('a saved copy this app can make nothing of is no answer: the hub is asked and waited for', () async {
      final (backends, api, cache) = await afterTheHubWent();
      await cache.settled(); // the menu as it was read is written: what is put there next stays
      await cache.putText('menu:pos:en', '{"revision":1}');
      backends.hold();
      (int, List<Menu>)? got;
      Object? failed;
      unawaited(api.menus().then((answer) => got = answer, onError: (Object err) => failed = err));
      await until(() => backends.waiting == 1);
      expect((got, failed), (null, null));
      backends.letGo();
      await until(() => got != null || failed != null);
      expect(failed, isNull);
      expect(got!.$1, 3);
    });

    test('a read with no saved copy waits for the hub, as before', () async {
      final (backends, api, _) = await afterTheHubWent();
      backends.hold();
      final asked = api.item('WINGS'); // never read: nothing to answer with
      await until(() => backends.waiting == 1);
      backends.letGo();
      await expectLater(asked, throwsA(isA<ApiException>().having((e) => e.status, 'status', 404)));
    });
  });

  group('a check opened while no hub answers', () {
    final checkAway = find.byKey(const ValueKey('check-away'));
    final asRead = find.byKey(const ValueKey('as-read-note'));
    final rows = find.byKey(const ValueKey('check-rows'));
    final reading = find.byType(ExpressiveLoadingIndicator);
    Finder inCheck(Finder what) => find.descendant(of: rows, matching: what);
    bool ofTheCheck(Uri url) => url.path.startsWith('/orders/o1');

    /// The check of table A1 as a tap on it opens it, and a moment for the hub to answer or not.
    Future<void> open(WidgetTester tester, Terminal t) async {
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    /// A terminal that had the check of A1 open at two past five, with an egg roll on it, and left it.
    Future<(Terminal, Slow, void Function(DateTime) at)> readAtFive(WidgetTester tester) async {
      var now = DateTime(2026, 12, 24, 17, 2);
      final (t, slow) = await slowTerminal(tester, (_) => false, clock: () => now);
      t.hub
        ..orders.add(table('o1', {'L1': line('Egg roll')}))
        ..check = {
          'lines': [
            {'line_id': 'L1', 'name': 'Egg roll', 'qty': 1, 'total': '3.00'},
          ],
          'subtotal': '3.00',
          'tax_rate_pct': '7.00',
          'tax': '0.21',
          'total': '3.21',
          'paid': '0.00',
          'due': '3.21',
        };
      await open(tester, t);
      expect(inCheck(find.text('Egg roll')), findsOneWidget);
      expect(asRead, findsNothing);
      await stop(tester);
      return (t, slow, (DateTime then) => now = then);
    }

    /// A bar with room for whatever it has to say in whole.
    void wide(WidgetTester tester) => tester.view.physicalSize = const Size(2400, 900);

    testWidgets('one this screen read before opens as it was read then, and its bar says when', (tester) async {
      final (t, slow, at) = await readAtFive(tester);
      wide(tester);
      at(DateTime(2026, 12, 24, 21, 30));
      slow.away = (_) => true;
      await open(tester, t);
      // it stood on a mark that turned for as long as the outage lasted
      expect(inCheck(find.text('Egg roll')), findsOneWidget);
      expect(reading, findsNothing);
      expect(checkAway, findsNothing);
      expect(tester.widget<Text>(asRead).data, 'The hub is not answering: this check is as read at 5:02 PM');
      expect(tester.widget<AppBar>(find.byType(AppBar)).backgroundColor, isNotNull); // the colour of trouble
      // what the hub said it comes to, not a sum worked out here
      expect(find.text('3.21'), findsOneWidget);
      expect(find.text('Total'), findsOneWidget);
      expect(find.textContaining('updating'), findsNothing);
      await stop(tester);
    });

    testWidgets('one a hub that is there fails on stands as it was read, and its bar does not call the hub away', (
      tester,
    ) async {
      final (t, slow, _) = await readAtFive(tester);
      wide(tester);
      await open(tester, t);
      slow.refuse = (url) => url.path == '/orders/o1' ? http.Response('Internal Server Error', 500) : null;
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 500));
      expect(inCheck(find.text('Egg roll')), findsOneWidget);
      expect(tester.widget<Text>(asRead).data, 'Something went wrong on the hub: this check is as read at 5:02 PM');
      // it answers no more at all, and then it is read again
      slow.away = (_) => true;
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.widget<Text>(asRead).data, 'The hub is not answering: this check is as read at 5:02 PM');
      slow
        ..away = ((_) => false)
        ..refuse = ((_) => null);
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(milliseconds: 500));
      expect(asRead, findsNothing);
      await stop(tester);
    });

    testWidgets('one the hub stood by later is as read then: the time is of the last answer, not the first', (
      tester,
    ) async {
      var now = DateTime(2026, 12, 24, 17, 2);
      final (t, slow) = await slowTerminal(tester, (_) => false, clock: () => now);
      t.hub.orders.add(table('o1', {'L1': line('Egg roll')}));
      await open(tester, t);
      now = DateTime(2026, 12, 24, 17, 5);
      await tester.pump(const Duration(seconds: 3)); // asked again, and the hub says nothing changed
      await tester.pump(const Duration(milliseconds: 500));
      await stop(tester);
      now = DateTime(2026, 12, 24, 21, 30);
      slow.away = (_) => true;
      await open(tester, t);
      expect(tester.widget<Text>(asRead).data, 'As read at 5:05 PM');
      await stop(tester);
    });

    testWidgets('a dish it carried that the guest cannot have is marked as it opens, and not said again', (
      tester,
    ) async {
      final allergic = {
        ...table('o1', {
          'L1': {
            ...line('Egg roll'),
            'allergy': ['wheat'],
          },
        }),
        'allergies': [
          {
            'seat': 1,
            'allergens': ['wheat'],
            'note': '',
          },
        ],
      };
      final warning = find.byKey(const ValueKey('allergy-warning'));
      final mark = find.byKey(const ValueKey('allergy-mark:L1'));
      for (final known in [false, true]) {
        final (t, slow) = await slowTerminal(tester, (_) => false);
        t.hub.orders.add(allergic);
        await open(tester, t);
        expect(mark, findsOneWidget);
        await stop(tester);
        slow.away = (_) => true;
        if (known) t.api.connection.value = const Connection(error: hubAway);
        await open(tester, t);
        expect(asRead, findsOneWidget, reason: known ? 'outage known' : 'outage found out here');
        expect(mark, findsOneWidget);
        expect(warning, findsNothing);
        expect(tester.takeException(), isNull);
        await stop(tester);
      }
    });

    testWidgets('while orders are only taken down its bar says both: when it was read, and what that means', (
      tester,
    ) async {
      final (t, slow, _) = await readAtFive(tester);
      wide(tester);
      slow.away = (_) => true;
      await open(tester, t);
      // (a device with a saved menu takes orders down meanwhile: docs/adr/0006-capture-only-terminal-mode.md)
      final colour = tester.widget<Text>(asRead).style?.color;
      t.api.connection.value = const Connection(error: hubAway, capturing: true);
      await tester.pump();
      expect(tester.widget<Text>(asRead).data, 'As read at 5:02 PM. $captureWords');
      // one colour for the line either way: the bar's own for trouble, not the green of food that is ready
      expect(tester.widget<Text>(asRead).style?.color, colour);
      await stop(tester);
    });

    testWidgets('in an outage that is known already it stands from the first frame: no hub is waited for', (
      tester,
    ) async {
      final (t, slow, _) = await readAtFive(tester);
      // The bar of the home screen says already that no hub answers, and this one would not even refuse:
      // each address is waited for until its time is up, which was that long before the check showed.
      t.api.connection.value = const Connection(error: hubAway);
      slow.on = (_) => true;
      slow.hold();
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
        ),
      );
      expect(inCheck(find.text('Egg roll')), findsOneWidget);
      expect(reading, findsNothing);
      expect(asRead, findsOneWidget);
      slow.away = (_) => true;
      slow.answer();
      await stop(tester);
    });

    testWidgets('one the hub answered for a moment ago is still asked first: a copy is for a hub that is away', (
      tester,
    ) async {
      final (t, slow, _) = await readAtFive(tester);
      t.hub.orders.single['lines']['L9'] = line('Hot tea');
      slow.on = (_) => true;
      slow.hold();
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400)); // (it waits that long for what hangs on the check)
      expect(reading, findsOneWidget);
      expect(inCheck(find.text('Egg roll')), findsNothing, reason: 'an old copy flashed before the check as it is');
      slow.answer();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(inCheck(find.text('Hot tea')), findsOneWidget);
      await stop(tester);
    });

    testWidgets('when the hub is back, what hangs on the check comes with it in one step', (tester) async {
      // A7's check carries Linda's number: the line over it says her points, which the hub is asked for.
      final points = find.byKey(const ValueKey('check-guest-points'));
      var asked = 0;
      final (t, slow) = await slowTerminal(tester, (_) => false, clock: () => DateTime(2026, 12, 24, 17, 2));
      t.hub
        ..orders.add(lindasCheck())
        ..customers['7815551234'] = lindaCard();
      await open(tester, t);
      expect(points, findsOneWidget);
      await stop(tester);
      slow.away = (_) => true;
      await open(tester, t);
      expect(asRead, findsOneWidget);
      expect(points, findsNothing, reason: 'nobody to ask');
      final under = tester.getRect(rows);
      // The hub is back, with one more dish, and is slow to say what it knows of Linda.
      t.hub.orders.single['lines']['L9'] = line('Hot tea');
      slow.away = (_) => false;
      slow.on = (url) {
        if (url.path != '/customers/lookup') return false;
        asked++;
        return true;
      };
      slow.hold();
      for (var i = 0; i < 80 && asked == 0; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(asked, 1, reason: 'the check was read anew');
      await tester.pump();
      // (the check came first, and its line dropped in after and pushed it down: docs/nothing-shifts.md)
      expect(inCheck(find.text('Hot tea')), findsNothing, reason: 'the check is drawn with its line, not before');
      expect(tester.getRect(rows), under);
      slow.answer();
      await tester.pump();
      await tester.pump();
      expect(inCheck(find.text('Hot tea')), findsOneWidget);
      expect(points, findsOneWidget);
      expect(asRead, findsNothing);
      await stop(tester);
    });

    testWidgets('once read anew it is a check like any other: a dish the guest cannot have is said aloud', (
      tester,
    ) async {
      final (t, slow, _) = await readAtFive(tester);
      slow.away = (_) => true;
      await open(tester, t);
      expect(asRead, findsOneWidget);
      slow.away = (_) => false;
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 500));
      expect(asRead, findsNothing);
      // another screen rings a dish with wheat in it for the seat that cannot have wheat
      t.hub.orders.single['lines']['L9'] = {
        ...line('Lo mein'),
        'allergy': ['wheat'],
      };
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 500));
      expect(inCheck(find.text('Lo mein')), findsOneWidget);
      expect(find.byKey(const ValueKey('allergy-warning')), findsOneWidget);
      await tester.pump(const Duration(seconds: 9)); // the words go by themselves
      await stop(tester);
    });

    testWidgets('a bar with little room says when it was read before anything else', (tester) async {
      final (t, slow, _) = await readAtFive(tester);
      slow.away = (_) => true;
      await open(tester, t);
      expect(tester.widget<Text>(asRead).data, 'As read at 5:02 PM');
      t.api.connection.value = const Connection(error: hubAway, capturing: true);
      await tester.pump();
      expect(tester.widget<Text>(asRead).data, 'As read at 5:02 PM');
      await stop(tester);
    });

    test('what the bar says, from the most room to the least', () {
      expect(asReadWords('5:02 PM', capturing: false), 'The hub is not answering: this check is as read at 5:02 PM');
      expect(
        asReadWords('5:02 PM', capturing: false, why: hubFailed),
        'Something went wrong on the hub: this check is as read at 5:02 PM',
      );
      expect(asReadBriefer('5:02 PM', capturing: false), ['As read at 5:02 PM', 'No hub']);
      expect(asReadBriefer('5:02 PM', capturing: false, why: hubFailed).last, 'Not read');
      expect(
        asReadWords('5:02 PM', capturing: true),
        'As read at 5:02 PM. Nothing prints, cash only, prices are estimates',
      );
      expect(asReadBriefer('5:02 PM', capturing: true), [
        'As read at 5:02 PM. Nothing prints',
        'As read at 5:02 PM',
        'No hub',
      ]);
    });

    testWidgets('a dish added meanwhile stands under what was read, and the check is worked out anew', (tester) async {
      final (t, slow, _) = await readAtFive(tester);
      slow.away = (_) => true;
      await open(tester, t);
      final before = tester.getSize(rows);
      await t.outbox.add('o1', 'add_line', {'line_id': 'L2', 'item': 'Wonton soup', 'qty': 1});
      await tester.pump();
      expect(inCheck(find.text('Egg roll')), findsOneWidget);
      expect(inCheck(find.text('Wonton soup')), findsOneWidget);
      expect(tester.getSize(rows).height, greaterThanOrEqualTo(before.height));
      await stop(tester);
      t.outbox.dispose(); // it would try the hub again in three seconds
    });

    testWidgets('when the hub is back the check is read anew by itself, and the bar says no more of it', (
      tester,
    ) async {
      final (t, slow, _) = await readAtFive(tester);
      slow.away = (_) => true;
      await open(tester, t);
      expect(asRead, findsOneWidget);
      // another screen added a dish meanwhile
      (t.hub.orders.single['lines'] as Map<String, dynamic>)['L9'] = line('Hot tea');
      slow.away = (_) => false;
      await tester.pump(const Duration(seconds: 3)); // the check asks again by itself while no feed tells it
      await tester.pump(const Duration(milliseconds: 500));
      expect(inCheck(find.text('Hot tea')), findsOneWidget);
      expect(asRead, findsNothing);
      expect(tester.widget<AppBar>(find.byType(AppBar)).backgroundColor, isNull);
      await stop(tester);
    });

    testWidgets('nothing under the bar moves when the hub goes, or when it comes back', (tester) async {
      final (t, slow, _) = await readAtFive(tester);
      await open(tester, t);
      List<Rect> places() => [
        tester.getRect(find.byKey(const ValueKey('order-title'))),
        tester.getRect(rows),
        tester.getRect(inCheck(find.text('Egg roll'))),
      ];
      final before = places();
      slow.away = (_) => true;
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 500));
      expect(asRead, findsOneWidget); // the open check says it too: it is as old as its last read
      expect(places(), before);
      slow.away = (_) => false;
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 500));
      expect(asRead, findsNothing);
      expect(places(), before);
      await stop(tester);
    });

    testWidgets('one this screen never read says so in its middle, and Try again asks', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      t.hub.orders.add(table('o1', {'L1': line('Egg roll')}));
      slow.away = ofTheCheck;
      await open(tester, t);
      expect(
        tester.widget<MiddleWords>(middleOf(checkAway)).words,
        'This check could not be read. What you add is kept.',
      );
      expect(reading, findsNothing);
      expect(asRead, findsNothing);
      slow.away = (_) => false;
      await tester.tap(find.descendant(of: checkAway, matching: find.widgetWithText(OutlinedButton, 'Try again')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(checkAway, findsNothing);
      expect(inCheck(find.text('Egg roll')), findsOneWidget);
      await stop(tester);
    });

    final notReadNote = find.byKey(const ValueKey('not-read-note'));

    /// A check no hub gave this device, opened while none answers, and a pot of tea put on it here.
    Future<Terminal> teaOnAnUnread(WidgetTester tester, {bool wideBar = false}) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      if (wideBar) wide(tester);
      t.hub.orders.add(table('o1', {'L1': line('Egg roll')}));
      slow.away = (_) => true;
      await open(tester, t);
      expect(notReadNote, findsNothing, reason: 'the place of the check says it');
      await t.outbox.add('o1', 'add_line', {'line_id': 'L2', 'item': 'Hot tea', 'qty': 1});
      await tester.pump();
      expect(checkAway, findsNothing);
      expect(inCheck(find.text('Hot tea')), findsOneWidget);
      expect(inCheck(find.text('Egg roll')), findsNothing);
      return t;
    }

    testWidgets('one never read, with a dish added here, says in its bar that only what was added shows', (
      tester,
    ) async {
      // (the tea stood there alone, as if it were all the table had)
      final t = await teaOnAnUnread(tester, wideBar: true);
      expect(tester.widget<Text>(notReadNote).data, 'This check could not be read: only what you added shows');
      expect(tester.widget<AppBar>(find.byType(AppBar)).backgroundColor, isNotNull);
      t.api.connection.value = const Connection(error: hubAway, capturing: true);
      await tester.pump();
      expect(tester.widget<Text>(notReadNote).data, 'Only what you added shows. $captureWords');
      await stop(tester);
      t.outbox.dispose();
    });

    testWidgets('and in a bar with little room that comes before anything else', (tester) async {
      final t = await teaOnAnUnread(tester);
      expect(tester.widget<Text>(notReadNote).data, 'Only what you added shows');
      t.api.connection.value = const Connection(error: hubAway, capturing: true);
      await tester.pump();
      expect(tester.widget<Text>(notReadNote).data, 'Only what you added shows');
      await stop(tester);
      t.outbox.dispose();
    });

    testWidgets('one never read, with a dish added, is still called what the list of checks called it', (tester) async {
      // (a table's check stood there as a to-go order with no number: nothing here said what it was)
      final (t, slow) = await slowTerminal(tester, (_) => false);
      t.hub.orders.add(table('o1', {'L1': line('Egg roll')}));
      await t.api.listOrders(status: 'open'); // the home screen, a moment before
      slow.away = (_) => true;
      await open(tester, t);
      await t.outbox.add('o1', 'add_line', {'line_id': 'L2', 'item': 'Hot tea', 'qty': 1});
      await tester.pump();
      final title = find.byKey(const ValueKey('order-title'));
      expect(find.descendant(of: title, matching: find.textContaining('A1')), findsWidgets);
      expect(find.descendant(of: title, matching: find.textContaining('To go')), findsNothing);
      // the list's own copy of the dishes is not shown for the check: it has no prices and no choices
      expect(inCheck(find.text('Egg roll')), findsNothing);
      expect(inCheck(find.text('Hot tea')), findsOneWidget);
      expect(notReadNote, findsOneWidget);
      await stop(tester);
      t.outbox.dispose();
    });

    test('what the bar of an unread check says, from the most room to the least', () {
      expect(notReadWords(capturing: false), 'This check could not be read: only what you added shows');
      expect(notReadBriefer(capturing: false), ['Only what you added shows', 'Not read']);
      expect(
        notReadWords(capturing: true),
        'Only what you added shows. Nothing prints, cash only, prices are estimates',
      );
      expect(notReadBriefer(capturing: true), [
        'Only what you added shows. Nothing prints',
        'Only what you added shows',
        'Not read',
      ]);
    });

    testWidgets('once a hub answers the whole check stands there, and the bar says no more of it', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      t.hub.orders.add(table('o1', {'L1': line('Egg roll')}));
      slow.away = (_) => true;
      await open(tester, t);
      await t.outbox.add('o1', 'add_line', {'line_id': 'L2', 'item': 'Hot tea', 'qty': 1});
      await tester.pump();
      expect(notReadNote, findsOneWidget);
      slow.away = (_) => false;
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 500));
      expect(notReadNote, findsNothing);
      expect(inCheck(find.text('Egg roll')), findsOneWidget);
      await stop(tester);
      t.outbox.dispose();
    });

    testWidgets('a check started on this device while no hub answers says no such thing: all of it is here', (
      tester,
    ) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      slow.away = (_) => true;
      await t.outbox.add('o1', 'create', {'table': 'A1', 'guests': 2, 'order_type': 'dine_in'});
      await t.outbox.add('o1', 'add_line', {'line_id': 'L2', 'item': 'Hot tea', 'qty': 1});
      await open(tester, t);
      expect(inCheck(find.text('Hot tea')), findsOneWidget);
      expect(notReadNote, findsNothing);
      expect(checkAway, findsNothing);
      await stop(tester);
      t.outbox.dispose();
    });

    testWidgets('the words are the hub\'s own once one answers that it has no such check yet', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      slow.away = (_) => true;
      await open(tester, t);
      expect(checkAway, findsOneWidget);
      // (as before an order made on another screen a moment ago has reached this hub)
      slow.away = (_) => false;
      slow.refuse = (url) => ofTheCheck(url) ? http.Response('{"detail":"no such order"}', 404) : null;
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.widget<MiddleWords>(middleOf(checkAway)).words, 'The hub has no such check.');
      expect(reading, findsNothing);
      await stop(tester);
    });

    testWidgets('Try again shows that it is reading while a hub is asked, and says so again if none answers', (
      tester,
    ) async {
      final (t, slow) = await slowTerminal(tester, ofTheCheck);
      t.hub.orders.add(table('o1', {'L1': line('Egg roll')}));
      slow.away = ofTheCheck;
      await open(tester, t);
      expect(checkAway, findsOneWidget);
      slow.hold();
      await tester.tap(find.descendant(of: checkAway, matching: find.widgetWithText(OutlinedButton, 'Try again')));
      await tester.pump();
      expect(checkAway, findsNothing);
      expect(reading, findsOneWidget);
      slow.answer();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(checkAway, findsOneWidget);
      await stop(tester);
    });

    testWidgets('and it fills by itself once a hub answers', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      t.hub.orders.add(table('o1', {'L1': line('Egg roll')}));
      slow.away = ofTheCheck;
      await open(tester, t);
      expect(checkAway, findsOneWidget);
      slow.away = (_) => false;
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 500));
      expect(checkAway, findsNothing);
      expect(inCheck(find.text('Egg roll')), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a hub that answers and has no such check is not papered over with the copy', (tester) async {
      final (t, slow, _) = await readAtFive(tester);
      slow.refuse = (url) => ofTheCheck(url) ? http.Response('{"detail":"no such order"}', 404) : null;
      await open(tester, t);
      expect(inCheck(find.text('Egg roll')), findsNothing);
      expect(asRead, findsNothing);
      expect(tester.widget<MiddleWords>(middleOf(checkAway)).words, 'The hub has no such check.');
      await stop(tester);
    });

    testWidgets('a copy that stands is taken down when a hub answers that it has no such check', (tester) async {
      final (t, slow, _) = await readAtFive(tester);
      slow.away = (_) => true;
      await open(tester, t);
      expect(inCheck(find.text('Egg roll')), findsOneWidget);
      expect(asRead, findsOneWidget);
      // (another hub of the location answers, which never had it: its bar would go on saying that none does)
      slow.away = (_) => false;
      slow.refuse = (url) => ofTheCheck(url) ? http.Response('{"detail":"no such order"}', 404) : null;
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 500));
      expect(inCheck(find.text('Egg roll')), findsNothing);
      expect(asRead, findsNothing);
      expect(tester.widget<MiddleWords>(middleOf(checkAway)).words, 'The hub has no such check.');
      await stop(tester);
    });

    testWidgets('one that was open when the hub went keeps what it shows when a hub answers and refuses', (
      tester,
    ) async {
      final (t, slow, _) = await readAtFive(tester);
      await open(tester, t);
      slow.away = (_) => true;
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 500));
      expect(asRead, findsOneWidget);
      slow.away = (_) => false;
      // (not a 5xx: a hub in that much trouble counts as one that does not answer)
      slow.refuse = (url) => ofTheCheck(url) ? http.Response('{"detail":"not signed in"}', 401) : null;
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 500));
      expect(inCheck(find.text('Egg roll')), findsOneWidget, reason: 'it was read from a hub, and stood before');
      expect(asRead, findsNothing, reason: 'a hub answers: the bar no longer says that none does');
      await stop(tester);
    });

    testWidgets(
      'a hub from before answers had names leaves nothing to open with: the check says it could not be read',
      (tester) async {
        // (the copy is the answer the hub named; a hub that names none is read in full each time, and kept nowhere)
        final (t, slow) = await slowTerminal(tester, (_) => false);
        t.hub.orders.add(table('o1', {'L1': line('Egg roll')}));
        t.hub.namesAnswers = false;
        await open(tester, t);
        expect(inCheck(find.text('Egg roll')), findsOneWidget);
        await stop(tester);
        slow.away = (_) => true;
        await open(tester, t);
        expect(checkAway, findsOneWidget);
        expect(asRead, findsNothing);
        await stop(tester);
      },
    );
  });
}
