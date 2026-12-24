// The app never shows a dead screen (audit of 2026-12-24, round 1).
//
// Four ways it could: an address in Settings that is no address stopped every later start before the first
// frame; an answer the app could not read was an error no screen expects, so a loop ended or a pad stayed
// busy for good; whatever stood at the hub's address and answered 200 counted as the hub; and the words of
// the system's own error were shown to the staff. Each is held here once, through the classes the screens
// hold. What is drawn when something does break is in broken_part_test.dart and start_test.dart.

import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/cache.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/desk_phone_watcher.dart';
import 'package:pos_app/local_network.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/settings_screen.dart';
import 'package:pos_app/screens/signin_screen.dart';
import 'package:pos_app/screens/status_bar.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

const hub = 'http://hub:8000', hub2 = 'http://hub2:8000';

// What people type into the box of addresses that is no address: two on one line, a note after the port, a
// letter O for a zero. Each one made `Uri.parse` throw where the app started.
const twoOnALine = 'http://192.168.1.10:8000 192.168.1.11:8000';
const withAComma = 'http://192.168.1.10:8000, 192.168.1.11:8000';
const withANote = 'http://192.168.1.10:8000 (hub)';
const lettersForZeros = 'http://192.168.1.10:8OOO';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: const {'content-type': 'application/json'});

/// A sign-in page of a guest network, or a proxy's page: 200, and not a word of the hub's.
http.Response page() => http.Response(
  '<html><body>Sign in to Guest Wi-Fi</body></html>',
  200,
  headers: const {'content-type': 'text/html; charset=utf-8'},
);

Never refused(http.BaseRequest request) => throw http.ClientException('Connection refused', request.url);

/// Settings that hand out whatever they were given: a line that got kept by some way nobody thought of.
class _Kept extends Settings {
  _Kept(this.kept) : super(device: 't1', endpoints: const []);
  final List<String> kept;

  @override
  List<String> get endpoints => kept;
}

/// A session whose sign-in ends in an error nobody wrote for.
class _Tripping extends Session {
  _Tripping(super.api);

  @override
  Future<String?> signInWithPin(String device, String pin) async => throw StateError('nobody wrote for this');
}

Future<Directory> folder() async {
  final dir = await Directory.systemTemp.createTemp('pos_dead_screen');
  addTearDown(() => dir.delete(recursive: true));
  return dir;
}

void main() {
  group('a line that is no address', () {
    test('is told apart from one that is, as Settings would keep it', () {
      for (final line in [twoOnALine, withAComma, withANote, lettersForZeros, 'http://', 'http://:8000', 'hub one']) {
        expect(isAddress(line), isFalse, reason: line);
      }
      for (final line in ['172.19.1.179:8000', ' http://hub:8000/ ', 'HTTPS://pos.example.com', 'pos-hub1.local']) {
        expect(isAddress(line), isTrue, reason: line);
      }
    });

    test('is never kept by Save, whatever hands it over', () async {
      final settings = Settings(device: 't1', endpoints: const []);
      await settings.save(device: 't1', endpoints: [twoOnALine, '172.19.1.179:8000', withANote]);
      expect(settings.endpoints, ['http://172.19.1.179:8000']);
    });

    test('that a device kept before is left out when the app starts, and the device runs on the others', () async {
      SharedPreferences.setMockInitialValues({
        'device': 't1',
        'endpoints': [twoOnALine, hub],
      });
      final settings = await Settings.load();
      expect(settings.endpoints, [hub]);
      expect(settings.isConfigured, isTrue);
    });

    test('alone on a device leaves it as one that was never set up: Settings open at the start', () async {
      SharedPreferences.setMockInitialValues({
        'device': 't1',
        'endpoints': [lettersForZeros],
      });
      final settings = await Settings.load();
      expect(settings.endpoints, isEmpty);
      expect(settings.isConfigured, isFalse);
    });

    test('never stops the connections being kept warm, which the app starts before its first frame', () {
      fakeAsync((async) {
        for (final line in [twoOnALine, withAComma, withANote, lettersForZeros]) {
          final asked = <String>[];
          final api = PosApi(
            _Kept([line, hub]),
            client: MockClient((request) async {
              asked.add(request.url.host);
              return json({'status': 'ok'});
            }),
          );
          expect(api.keepWarm, returnsNormally, reason: line);
          async.flushMicrotasks();
          expect(asked, isEmpty, reason: 'nothing is sent to what is no address');
          api.dispose();
        }
      });
    });
  });

  group('when no hub answers', () {
    test('the call says so in words for the staff, and keeps what the system said for whoever looks into it', () async {
      final api = PosApi(
        Settings(device: 't1', endpoints: const [hub]),
        client: MockClient(refused),
      );
      addTearDown(api.dispose);
      final err = await api.health().then<Object?>((_) => null, onError: (Object err) => err);
      expect(err, isA<ApiException>());
      err as ApiException;
      expect((err.message, err.status), ('The hub is not answering', null));
      expect('${err.cause}', contains('Connection refused'));
      expect(api.connection.value.error, 'The hub is not answering');
      expect('${api.connection.value.cause}', contains('Connection refused'));
    });

    test('and with no address kept at all, that is what it says', () async {
      final api = PosApi(
        Settings(device: 't1', endpoints: const []),
        client: MockClient(refused),
      );
      addTearDown(api.dispose);
      await expectLater(
        api.health(),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', 'No hub address is set in Settings')),
      );
    });
  });

  group('a page that is not the hub\'s', () {
    test('answering 200 at the hub\'s address is not taken for the hub: the next address is asked', () async {
      final asked = <String>[];
      final api = PosApi(
        Settings(device: 't1', endpoints: const [hub, hub2]),
        client: MockClient((request) async {
          asked.add(request.url.host);
          return request.url.host == 'hub' ? page() : json({'status': 'ok'});
        }),
      );
      addTearDown(api.dispose);
      expect((await api.health())['status'], 'ok');
      expect(asked, ['hub', 'hub2']);
      expect(api.connection.value.endpoint, hub2);
    });

    test(
      'with no other address is an outage like any other: orders are taken down, and the saved menu is read',
      () async {
        var away = false;
        final cache = await ReadCache.open(await folder());
        final api = PosApi(
          Settings(device: 't1', endpoints: const [hub]),
          cache: cache,
          client: MockClient((request) async => away ? page() : json({'revision': 7, 'menus': const <Object>[]})),
        );
        addTearDown(api.dispose);
        expect((await api.menus()).$1, 7);
        expect(cache.hasMenu, isTrue);

        away = true;
        expect((await api.menus()).$1, 7);
        final conn = api.connection.value;
        expect((conn.isOnline, conn.capturing, conn.error), (false, true, 'The hub is not answering'));
        expect('${conn.cause}', contains('is not the hub'));
      },
    );

    test('a call that is sent once goes to the next address: the page never had it', () async {
      final printed = <String>[];
      final api = PosApi(
        Settings(device: 't1', endpoints: const [hub, hub2]),
        client: MockClient((request) async {
          if (request.url.host == 'hub') return page();
          printed.add(request.url.path);
          return json({'jobs': const <Object>[]}, 202);
        }),
      );
      addTearDown(api.dispose);
      await api.printBill('o1');
      expect(printed, ['/orders/o1/bill']);
    });
  });

  group('an answer the app cannot read', () {
    PosApi answering(http.Response Function(http.Request request) answer, {ReadCache? cache}) {
      final api = PosApi(
        Settings(device: 't1', endpoints: const [hub]),
        cache: cache,
        client: MockClient((request) async => answer(request)),
      );
      addTearDown(api.dispose);
      return api;
    }

    final unreadable = isA<ApiException>()
        .having((e) => e.message, 'message', "The hub's answer could not be read")
        .having((e) => e.status, 'status', 200)
        .having((e) => e.cause, 'cause', isNotNull);

    test('is a failure of the call like any other, when it is not JSON at all', () async {
      final api = answering((_) => http.Response('<<<', 200));
      await expectLater(api.health(), throwsA(unreadable));
      await expectLater(api.listOrders(status: 'open'), throwsA(unreadable));
    });

    test('and when it is JSON of another shape than an answer has: a list, a word', () async {
      for (final body in ['[]', '"ok"', '7', 'null']) {
        final api = answering((_) => http.Response(body, 200));
        await expectLater(api.health(), throwsA(unreadable), reason: body);
        await expectLater(api.listOrders(status: 'open'), throwsA(unreadable), reason: body);
      }
    });

    test('and when the dishes, read all at once, are not the dishes as this app reads them', () async {
      for (final body in ['<<<', '[]', '{"revision": 7, "items": "none"}', '{"revision": 7, "items": [{"item": 5}]}']) {
        final api = answering((_) => http.Response(body, 200), cache: await ReadCache.open(await folder()));
        await expectLater(api.prefetchItems(revision: 7), throwsA(unreadable), reason: body);
      }
    });

    test('and when a read a screen repeats holds something else than this app knows', () async {
      // a hub of another version: `orders` is there, and is not the list this app reads
      final api = answering((_) => json({'orders': 'forty-two', 'cursor': 1}));
      await expectLater(api.listOrders(status: 'open'), throwsA(unreadable));
    });

    test('is never saved over the last answer that could be read', () async {
      var broken = false;
      final good = {'revision': 7, 'menus': const <Object>[]};
      final cache = await ReadCache.open(await folder());
      final api = answering((_) => broken ? json({'revision': 8, 'menus': 'none'}) : json(good), cache: cache);
      await api.menus();
      expect(await cache.get('menu:pos:en'), good);

      broken = true;
      await expectLater(api.menus(), throwsA(unreadable));
      expect(await cache.get('menu:pos:en'), good, reason: 'what the device falls back on in an outage stays readable');
    });
  });

  group('a saved answer that is damaged on the disk', () {
    test('and is asked for in an outage is no copy: the call fails as the outage it is', () async {
      final cache = await ReadCache.open(await folder());
      await cache.put('menu:pos:en', {'revision': 7, 'menus': 'none'}); // not the menus this app reads
      final api = PosApi(
        Settings(device: 't1', endpoints: const [hub]),
        cache: cache,
        client: MockClient(refused),
      );
      addTearDown(api.dispose);
      await expectLater(
        api.menus(),
        throwsA(isA<ApiException>().having((e) => (e.message, e.status), 'what it says', (hubAway, null))),
      );
    });

    test('of the tax rates stops no check: it reads as none saved, and is forgotten', () async {
      final dir = await folder();
      final first = await ReadCache.open(dir);
      await first.put('taxes', {'tax_rate_pct': '7.00'});
      await File('${dir.path}/${ReadCache.fileName('taxes')}').writeAsString('{"tax_rate_pct": "7.0'); // cut short

      final cache = await ReadCache.open(dir);
      expect(cache.has('taxes'), isTrue);
      expect(cache.peek('taxes'), isNull);
      expect(cache.has('taxes'), isFalse, reason: 'forgotten, so the hub is asked for the rates again');
      expect(cache.peek('taxes'), isNull, reason: 'and again: not thrown at every check');
      await cache.put('taxes', {'tax_rate_pct': '7.00'});
      expect(cache.peek('taxes'), {'tax_rate_pct': '7.00'});
    });

    test('of another shape than an answer has is none saved either', () async {
      final dir = await folder();
      final first = await ReadCache.open(dir);
      await first.put('taxes', {'tax_rate_pct': '7.00'});
      await File('${dir.path}/${ReadCache.fileName('taxes')}').writeAsString('[1, 2]');
      final cache = await ReadCache.open(dir);
      expect(cache.peek('taxes'), isNull);
      expect(await cache.get('taxes'), isNull);
      await cache.put('taxes', {'tax_rate_pct': '6.25'}); // (and the index it was struck from is written by now)
      expect(cache.peek('taxes'), {'tax_rate_pct': '6.25'});
    });

    test('an index of another shape than the app writes starts the device over, as one cut short does', () async {
      final dir = await folder();
      for (final index in [
        '[]',
        '{"saved": []}',
        '{"saved": {"taxes": "yesterday"}}',
        '{"items_revision": {"pos:en": "7"}}',
      ]) {
        await File('${dir.path}/index.json').writeAsString(index);
        final cache = await ReadCache.open(dir);
        expect(cache.has('taxes'), isFalse, reason: index);
        await cache.put('floor', {'tables': const <Object>[]});
        expect(await cache.get('floor'), {'tables': const <Object>[]}, reason: index);
      }
    });
  });

  group('Settings', () {
    const box = ValueKey('terminal:endpoints');
    const save = ValueKey('settings-save');

    Future<Settings> pump(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(device: 't1', endpoints: const [], prefs: await SharedPreferences.getInstance());
      // (the app's own theme: its boxes are outlined, and words on the edge of an outline take no room)
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: SettingsScreen(settings: settings, firstRun: true),
        ),
      );
      await tester.pumpAndSettle();
      return settings;
    }

    testWidgets('say under the box which line is no address, in the line its hint has, and move nothing', (
      tester,
    ) async {
      await pump(tester);
      final under = find.text('Print relay');
      // as tall as it gets with three lines in it, so that only the words under it could move what follows
      await tester.enterText(find.byKey(box), '$hub\nhttp://192.168.1.10:8000\nhttp://192.168.1.11:8000');
      await tester.pumpAndSettle();
      final was = tester.getTopLeft(under);
      expect(find.textContaining('is not an address'), findsNothing);

      await tester.enterText(find.byKey(box), '$hub\nhttp://192.168.1.10:8OOO\nhttp://192.168.1.11:8000');
      await tester.pumpAndSettle();
      // (few words, which take the one line the hint has: docs/nothing-shifts.md, "Under a box")
      expect(find.text('Line 2 is not an address'), findsOneWidget);
      expect(tester.getTopLeft(under), was, reason: 'the words came, and nothing under the box moved');

      await tester.enterText(
        find.byKey(box),
        'http://192.168.1.9:8OOO\nhttp://192.168.1.10:8OOO\nhttp://192.168.1.11:8000',
      );
      await tester.pumpAndSettle();
      expect(find.text('Line 1 is not an address'), findsOneWidget, reason: 'the first of them');
      expect(tester.getTopLeft(under), was);

      await tester.enterText(find.byKey(box), '$hub\nhttp://192.168.1.10:8000\nhttp://192.168.1.11:8000');
      await tester.pumpAndSettle();
      expect(find.textContaining('is not an address'), findsNothing);
      expect(tester.getTopLeft(under), was, reason: 'the words went, and nothing moved back');
    });

    testWidgets('keep nothing while a line is no address, and say so at the press of Save', (tester) async {
      final settings = await pump(tester);
      await tester.enterText(find.byKey(box), '$hub\n$lettersForZeros');
      await tester.pump();
      await tester.tap(find.byKey(save));
      await tester.pump();
      expect(settings.endpoints, isEmpty, reason: 'not the good line alone either: the person meant two');
      expect(find.text('Not saved: line 2 of the backend addresses is not an address'), findsOneWidget);
      expect(find.text('Saved'), findsNothing);

      // put right, it is kept
      await tester.enterText(find.byKey(box), '$hub\nhttp://192.168.1.10:8000');
      await tester.pump();
      await tester.tap(find.byKey(save));
      await tester.pumpAndSettle();
      expect(settings.endpoints, [hub, 'http://192.168.1.10:8000']);
    });
  });

  group('the status details in an outage', () {
    testWidgets('say it in words, and what the system said under them for whoever looks into it', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(device: 't1', endpoints: const [hub], prefs: await SharedPreferences.getInstance());
      final api = PosApi(settings, client: MockClient(refused));
      final outbox = Outbox(api, settings, store: MemoryStore());
      addTearDown(outbox.dispose);
      addTearDown(api.dispose);
      await tester.runAsync(() => api.health().then<void>((_) {}, onError: (Object _) {}));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showStatusDetails(context, api: api, outbox: outbox),
                child: const Text('status'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('status'));
      await tester.pumpAndSettle();
      expect(find.text('The hub is not answering'), findsOneWidget);
      final said = tester.widget<ListTile>(find.byKey(const ValueKey('what-the-system-said')));
      expect((said.title! as Text).data, 'What the system said');
      expect((said.subtitle! as Text).data, contains('Connection refused'));
      expect(find.textContaining('no backend answers'), findsNothing);
    });
  });

  group('an answer of another shape than this app knows', () {
    test('to what the outbox sent stops no sending: the steps wait, it says why, and it asks again', () {
      fakeAsync((async) {
        SharedPreferences.setMockInitialValues({});
        var readable = false;
        final taken = <String>[];
        final settings = Settings(device: 't1', endpoints: const [hub]);
        final api = PosApi(
          settings,
          client: MockClient((request) async {
            if (request.method != 'POST') return json({'status': 'ok'});
            // a hub of another version took them, and says so in a way this app does not know
            if (!readable) return json({'took': 2}, 202);
            final ops = (jsonDecode(request.body) as List).cast<Map<String, dynamic>>();
            taken.addAll([for (final op in ops) op['kind'] as String]);
            return json({
              'accepted': [for (final op in ops) op['op_id']],
              'cursor': 2,
            }, 202);
          }),
        );
        final outbox = Outbox(api, settings, store: MemoryStore());
        outbox.add('o1', 'create', {'table': 4});
        outbox.add('o1', 'fire');
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 1));
        expect(outbox.pending, 2, reason: 'nothing is lost, and nothing is set aside');
        expect(outbox.setAside, isEmpty);
        expect(outbox.holdup, "The hub's answer could not be read.");

        readable = true;
        async.elapse(const Duration(minutes: 2));
        expect(outbox.pending, 0, reason: 'asked again by itself');
        expect(taken, ['create', 'fire']);
        expect(outbox.holdup, isNull);
        outbox.dispose();
        api.dispose();
      });
    });

    test('to the question of calls taken on a desk phone ends no asking', () async {
      SharedPreferences.setMockInitialValues({});
      var readable = false;
      final settings = Settings(device: 't1', endpoints: const [hub]);
      final api = PosApi(
        settings,
        client: MockClient(
          (request) async => readable
              ? json({'linked': true, 'calls': const <Object>[], 'cursor': 3})
              : json({'linked': 'yes', 'calls': 'none'}),
        ),
      );
      addTearDown(api.dispose);
      final watcher = DeskPhoneWatcher(api, settings);
      addTearDown(watcher.dispose);
      await watcher.poll(); // threw an error of the program's own, which ended the loop that asks
      expect(watcher.linked, isFalse);
      readable = true;
      await watcher.poll();
      expect(watcher.linked, isTrue);
    });

    test('to a PIN is said on the pad like any other answer, and nobody is signed in', () async {
      final session = Session(
        PosApi(
          Settings(device: 't1', endpoints: const [hub]),
          client: MockClient((request) async => json({'name': 'Amy', 'role': 'server'})), // and no staff_id
        ),
      );
      expect(await session.signInWithPin('t1', '1111'), "The hub's answer could not be read");
      expect(session.signedIn, isFalse);
    });

    testWidgets('and a sign-in that ends in an error nobody wrote for leaves the pad free for the next PIN', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(device: 't1', endpoints: const [hub], prefs: await SharedPreferences.getInstance());
      final api = PosApi(settings, client: MockClient((request) async => json({'auto': false})));
      addTearDown(api.dispose);
      final session = _Tripping(api);
      await tester.pumpWidget(
        MaterialApp(
          home: SignInScreen(session: session, settings: settings, camera: NoCamera()),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> type() async {
        for (var i = 0; i < 4; i++) {
          await tester.tap(find.widgetWithText(FilledButton, '1'));
          await tester.pump();
        }
        final ok = find.byKey(const ValueKey('pin-ok'));
        if (ok.evaluate().isNotEmpty) await tester.tap(ok);
        await tester.pumpAndSettle();
      }

      await type();
      expect(find.byKey(const ValueKey('busy')), findsNothing, reason: 'it turned for good, and took no key');
      expect(find.text('Could not sign in: try again'), findsOneWidget);
      expect(find.byKey(const ValueKey('pin-dot:0')), findsOneWidget);
      await type(); // and the next PIN is taken like the first
      expect(find.text('Could not sign in: try again'), findsOneWidget);
    });
  });
}
