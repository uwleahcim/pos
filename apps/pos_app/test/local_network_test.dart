// Plain http is for the restaurant's own network (audit of 2026-11-29, 5.3). The hub answers plain http on
// the LAN, and every call carries who is signed in: sent in the clear to an address out on the internet, a
// sign-in and the orders with it are anybody's on the way. The systems' own switches cannot say "the local
// network only" for the app's calls (Dart's calls do not go through them, and Android's cannot name a
// network at all), so the app itself keeps to it: lib/local_network.dart, and the one client every call
// goes out through.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/local_network.dart';
import 'package:pos_app/screens/settings_screen.dart';
import 'package:pos_app/settings.dart';

void main() {
  group('which addresses take plain http', () {
    const local = [
      'http://172.19.1.179:8000', // the hub
      'http://10.27.1.20:8000',
      'http://192.168.1.5',
      'http://172.16.0.1:8000',
      'http://172.31.255.254:8000',
      'http://127.0.0.1:8000',
      'http://169.254.10.10:8000', // two devices on a cable
      'http://100.64.0.7:8000', // a private overlay network's addresses
      'http://localhost:8000',
      'http://hub:8000', // a name of the network's own
      'http://pos-hub1.local:8000', // as the hub announces itself
      'http://POS-HUB1.LOCAL.:8000',
      'http://hub.lan:8000',
      'http://hub.home.arpa:8000',
      'http://[::1]:8000',
      'http://[fd12:3456:789a::5]:8000',
      'http://[fe80::1]:8000',
      'http://[::ffff:10.0.0.5]:8000',
      'http://[fe80::1%25eth0]:8000', // an address of a link, with the link named after a %
      'http://[fe80::1%eth0]:8000',
      'http://1hub.local:8000', // a name of the network's own may start with a digit
      'http://2nd-floor.pos.lan:8000',
    ];
    const elsewhere = [
      'http://203.0.113.9:8000',
      'http://8.8.8.8',
      'http://172.15.0.1:8000', // just under the private range
      'http://172.32.0.1:8000', // just over it
      'http://192.169.1.1:8000',
      'http://100.128.0.1:8000',
      'http://11.0.0.1:8000',
      'http://orders.example.com:8000',
      'http://example.com',
      'http://hub.local.example.com:8000', // "local" in the middle of a name out there
      'http://10.0.0.1.example.com:8000', // a name that begins as an address
      'http://[2001:db8::1]:8000',
      'http://[::ffff:8.8.8.8]:8000',
      'http://0x0a.0.0.1:8000', // no address as anybody writes one: a name, and one out there
      'http://3405803785:8000', // 203.0.113.9 as one number, which a system may well read as that address
      'http://0xcb007109:8000',
      'http://1hub:8000', // one word that starts with a digit: the system may read it as a number
      'http://0x0a.local.example.com:8000',
      // a % belongs in an IPv6 address only (it names the link there): in a name, what stands before it
      // is not the whole name
      'http://caf%C3%A9.example.com:8000',
      'http://café.example.com:8000',
      'http://hub%25.example.com:8000',
      'http://hub%.example.com:8000',
      'http://hub%25:8000',
      'http://pos-hub1.local%25.example.com:8000',
      'http://[2001:db8::1%25eth0]:8000', // an address out there stays one, whatever link is named
      'HTTP://orders.example.com:8000', // however the http is written
      'Http://203.0.113.9:8000',
    ];
    for (final url in local) {
      test('$url: yes', () => expect(plainHttpAllowed(Uri.parse(url)), isTrue));
    }
    for (final url in elsewhere) {
      test('$url: no', () => expect(plainHttpAllowed(Uri.parse(url)), isFalse));
    }

    test('https goes anywhere', () {
      for (final url in ['https://orders.example.com', 'https://203.0.113.9:8443', 'https://hub:8000']) {
        expect(plainHttpAllowed(Uri.parse(url)), isTrue);
      }
    });

    test('of the addresses typed, the ones that will not be used', () {
      expect(notLocal(['http://172.19.1.179:8000', 'http://orders.example.com:8000', 'https://pos.example.com']), [
        'orders.example.com',
      ]);
    });

    test('an address typed with HTTP:// in capitals is read as the same address', () {
      // (a tablet's keyboard starts a line with a capital: Http://…)
      final typed = ['Http://172.19.1.179:8000', 'HTTP://orders.example.com:8000', 'HTTPS://pos.example.com'];
      expect(notLocal(typed), ['orders.example.com']);
    });

    test('a name with a % in it is said too', () {
      expect(notLocal(['hub%25.example.com:8000', 'http://caf%C3%A9.example.com']), [
        'hub%25.example.com',
        'caf%C3%A9.example.com',
      ]);
    });
  });

  group('the client every call goes out through', () {
    Future<Settings> settingsFor(List<String> endpoints) async {
      final settings = Settings(device: 't1', endpoints: endpoints);
      return settings;
    }

    test('nothing is sent in the clear to an address out there: the next address is asked', () async {
      final asked = <Uri>[];
      final api = PosApi(
        await settingsFor(['http://203.0.113.9:8000', 'http://hub:8000']),
        client: MockClient((request) async {
          asked.add(request.url);
          return http.Response('{"status": "ok"}', 200, headers: {'content-type': 'application/json'});
        }),
      )..signedInToken = 'who-is-at-the-screen';
      expect((await api.health())['status'], 'ok');
      expect(asked.map((url) => url.host), ['hub']); // the sign-in never left for 203.0.113.9
      expect(api.connection.value.endpoint, 'http://hub:8000');
    });

    test('with no other address, the call fails as one to a hub that is not there', () async {
      final asked = <Uri>[];
      final api = PosApi(
        await settingsFor(['http://orders.example.com:8000']),
        client: MockClient((request) async {
          asked.add(request.url);
          return http.Response('{}', 200);
        }),
      );
      await expectLater(api.health(), throwsA(anything));
      expect(asked, isEmpty);
    });

    test('nor to a name that only begins as one of the network\'s own', () async {
      final asked = <Uri>[];
      final api = PosApi(
        await settingsFor(['http://hub%25.example.com:8000', 'HTTP://orders.example.com:8000', 'http://hub:8000']),
        client: MockClient((request) async {
          asked.add(request.url);
          return http.Response('{"status": "ok"}', 200, headers: {'content-type': 'application/json'});
        }),
      )..signedInToken = 'who-is-at-the-screen';
      expect((await api.health())['status'], 'ok');
      expect(asked.map((url) => url.host), ['hub']);
    });

    test('a call that is sent once goes on to the next address too: nothing of it ever left', () {
      expect(PosApi.neverReached(NotLocalException(Uri.parse('http://203.0.113.9:8000/print'))), isTrue);
    });
  });

  // A call goes to the address it was sent to and no further. Something that is not the hub may answer at
  // the hub's address (a guest network's sign-in page, a proxy) and say "go there instead": followed, the
  // call would leave for an address nobody typed, one out on the internet and in the clear as likely as not.
  group('an answer that sends the call elsewhere', () {
    http.Response goThere(int status) =>
        http.Response('', status, headers: {'location': 'http://sign-in.example.com/welcome'});

    test('no call is sent to be followed', () async {
      final sent = <http.BaseRequest>[];
      final api = PosApi(
        Settings(device: 't1', endpoints: ['http://hub:8000']),
        client: MockClient.streaming((request, body) async {
          sent.add(request);
          return http.StreamedResponse(Stream.value('{"status": "ok"}'.codeUnits), 200);
        }),
      );
      await api.health();
      await api.printPackSheet('o1').catchError((Object _) => ''); // a call with a body
      await api.openLive('http://hub:8000'); // and the one that stays open
      expect(sent.map((request) => request.method), ['GET', 'POST', 'GET']);
      expect(sent.map((request) => request.followRedirects), everyElement(isFalse));
    });

    for (final status in [301, 302, 303, 307, 308]) {
      test('$status is not the hub\'s answer: the next address is asked', () async {
        final asked = <String>[];
        final api = PosApi(
          Settings(device: 't1', endpoints: ['http://172.19.1.179:8000', 'http://hub:8000']),
          client: MockClient((request) async {
            asked.add(request.url.host);
            if (request.url.host != 'hub') return goThere(status);
            return http.Response('{"status": "ok"}', 200, headers: {'content-type': 'application/json'});
          }),
        );
        expect((await api.health())['status'], 'ok');
        expect(asked, ['172.19.1.179', 'hub']);
        expect(api.connection.value.endpoint, 'http://hub:8000');
      });
    }

    test('with no other address the hub is away, not answering', () async {
      final api = PosApi(
        Settings(device: 't1', endpoints: ['http://172.19.1.179:8000']),
        client: MockClient((request) async => goThere(302)),
      );
      await expectLater(api.health(), throwsA(isA<ApiException>()));
      expect(api.connection.value.endpoint, isNull);
      expect(api.connection.value.error, 'The hub is not answering');
      expect('${api.connection.value.cause}', contains('sign-in.example.com')); // where it was sent, for whoever looks
    });

    test('a call that is sent once goes on to the next address: the hub never had it', () async {
      final asked = <String>[];
      final api = PosApi(
        Settings(device: 't1', endpoints: ['http://172.19.1.179:8000', 'http://hub:8000']),
        client: MockClient((request) async {
          asked.add(request.url.host);
          if (request.url.host != 'hub') return goThere(307);
          return http.Response('{"printer": "Bar"}', 200, headers: {'content-type': 'application/json'});
        }),
      );
      await api.printPackSheet('o1');
      expect(asked, ['172.19.1.179', 'hub']);
    });

    test('304, the hub\'s own "nothing new", is an answer as before', () async {
      final api = PosApi(
        Settings(device: 't1', endpoints: ['http://hub:8000']),
        client: MockClient((request) async => http.Response('', 304)),
      );
      await api.health().catchError((Object _) => <String, dynamic>{});
      expect(api.connection.value.endpoint, 'http://hub:8000');
    });

    test('over a real connection: the address it names gets no call', () async {
      final before = HttpOverrides.current;
      HttpOverrides.global = null; // the real client, where the test framework would give a stand-in
      addTearDown(() => HttpOverrides.global = before);
      final named = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final hub = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => named.close(force: true));
      addTearDown(() => hub.close(force: true));
      final reached = <String>[];
      named.listen((request) {
        reached.add('${request.method} ${request.uri.path}');
        request.response
          ..write('{"status": "ok"}')
          ..close();
      });
      hub.listen((request) {
        request.response
          ..statusCode = 302
          ..headers.set('location', 'http://127.0.0.1:${named.port}/health')
          ..close();
      });
      final api = PosApi(Settings(device: 't1', endpoints: ['http://127.0.0.1:${hub.port}']));
      addTearDown(api.dispose);
      await expectLater(api.health(), throwsA(isA<ApiException>()));
      expect(reached, isEmpty);
    });
  });

  group('Settings', () {
    test('keep an address typed with HTTP:// in capitals as the address it is', () async {
      final settings = Settings(device: 't1', endpoints: const []);
      await settings.save(
        device: 't1',
        endpoints: ['Http://172.19.1.179:8000/', 'HTTPS://pos.example.com', 'hTTp://hub:8000', '10.27.1.20:8000'],
      );
      expect(settings.endpoints, [
        'http://172.19.1.179:8000',
        'https://pos.example.com',
        'http://hub:8000',
        'http://10.27.1.20:8000',
      ]);
    });

    Future<void> pump(WidgetTester tester, List<String> endpoints) async {
      final settings = Settings(device: 't1', endpoints: endpoints);
      await tester.pumpWidget(MaterialApp(home: SettingsScreen(settings: settings)));
      await tester.pumpAndSettle();
    }

    testWidgets('an address that will not be used is said under the box, as it is typed', (tester) async {
      await pump(tester, ['http://172.19.1.179:8000']);
      expect(find.textContaining('Not used'), findsNothing);
      final box = find.widgetWithText(TextField, 'Backend addresses, one per line, in failover order');
      await tester.enterText(box, 'http://172.19.1.179:8000\nhttp://orders.example.com:8000');
      await tester.pump();
      expect(find.textContaining('Not used: orders.example.com'), findsOneWidget);
      expect(find.textContaining('https'), findsOneWidget); // and what to type instead
      await tester.enterText(box, 'http://172.19.1.179:8000\nhttps://orders.example.com');
      await tester.pump();
      expect(find.textContaining('Not used'), findsNothing);
    });

    testWidgets('an address out there typed with HTTP:// in capitals is said just the same', (tester) async {
      await pump(tester, ['http://172.19.1.179:8000']);
      final box = find.widgetWithText(TextField, 'Backend addresses, one per line, in failover order');
      await tester.enterText(box, 'Http://172.19.1.179:8000\nHTTP://orders.example.com:8000');
      await tester.pump();
      expect(find.textContaining('Not used: orders.example.com'), findsOneWidget);
    });

    testWidgets('an address saved before the app kept to this is said at once', (tester) async {
      await pump(tester, ['http://203.0.113.9:8000']);
      expect(find.textContaining('Not used: 203.0.113.9'), findsOneWidget);
    });
  });
}
