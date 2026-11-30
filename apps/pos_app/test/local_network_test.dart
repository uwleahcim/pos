// Plain http is for the restaurant's own network (audit of 2026-11-29, 5.3). The hub answers plain http on
// the LAN, and every call carries who is signed in: sent in the clear to an address out on the internet, a
// sign-in and the orders with it are anybody's on the way. The systems' own switches cannot say "the local
// network only" for the app's calls (Dart's calls do not go through them, and Android's cannot name a
// network at all), so the app itself keeps to it: lib/local_network.dart, and the one client every call
// goes out through.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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

    test('a call that is sent once goes on to the next address too: nothing of it ever left', () {
      expect(PosApi.neverReached(NotLocalException(Uri.parse('http://203.0.113.9:8000/print'))), isTrue);
    });
  });

  group('Settings', () {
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

    testWidgets('an address saved before the app kept to this is said at once', (tester) async {
      await pump(tester, ['http://203.0.113.9:8000']);
      expect(find.textContaining('Not used: 203.0.113.9'), findsOneWidget);
    });
  });
}
