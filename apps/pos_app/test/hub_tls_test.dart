import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/hub_tls.dart';
import 'package:pos_app/local_network.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The hub's https on the restaurant's network (docs/tls.md): a screen takes the location's authority from its
/// hub once, and from then on every call to an address of the restaurant's own network goes over https on the
/// hub's port, trusting that authority and nothing else; never in the clear.
///
/// The fixtures (test/fixtures/tls) are a location's authority, another location's, and a hub's certificate
/// for 127.0.0.1 alone under the first, made by the hub's own code (backend `pos.tls`).
void main() {
  final fixtures = Directory('test/fixtures/tls');
  String fixture(String name) => File('${fixtures.path}/$name').readAsStringSync();
  final ca = fixture('ca.pem');
  final tls = {'ca': ca, 'port': 8443, 'fingerprint': '3A:CC:7E:DD:29:E2:67:ED:AE:28:36:5D:28:99:52:0F:3E'};

  late List<http.Request> plain; // what went out in the clear
  late List<http.Request> encrypted; // what went out over https, trusting the authority
  late List<String> trustedWith; // the authority each encrypted client was made with

  http.Response answer(http.Request request) {
    final path = request.url.path;
    if (path == '/screens/me') {
      return http.Response(jsonEncode({'enrolled': false, 'key': 'none', 'enrolled_only': false, 'tls': tls}), 200);
    }
    if (path == '/screens/enroll') {
      return http.Response(
        jsonEncode({'screen_id': 's1', 'name': 'ipad1', 'token': 'key-s1', 'expires': 1, 'tls': tls}),
        200,
      );
    }
    return http.Response('{"status":"ok"}', 200);
  }

  PosApi api(Settings settings, {bool learn = false, Object? failing}) => PosApi(
    settings,
    client: MockClient((request) async {
      plain.add(request);
      return answer(request);
    }),
    encrypted: (authority) {
      trustedWith.add(authority);
      return MockClient((request) async {
        if (failing != null) throw failing;
        encrypted.add(request);
        return answer(request);
      });
    },
    learnAuthority: learn,
  );

  Future<Settings> settings({List<String> endpoints = const ['http://172.19.1.179:8000'], bool held = false}) async {
    SharedPreferences.setMockInitialValues({
      'device': 'ipad1',
      'endpoints': endpoints,
      'screen_key': 'key-s1',
      'screen_id': 's1',
      if (held) 'hub_ca': ca,
      if (held) 'hub_ca_port': 8443,
      if (held) 'hub_ca_fingerprint': tls['fingerprint']!,
    });
    return Settings.load();
  }

  setUp(() {
    plain = [];
    encrypted = [];
    trustedWith = [];
  });

  group('which address a call goes to', () {
    test('an address of the restaurant\'s own network goes over https, on the hub\'s port', () {
      expect(
        overTls(Uri.parse('http://172.19.1.179:8000/menu?x=1'), 8443).toString(),
        'https://172.19.1.179:8443/menu?x=1',
      );
      expect(
        overTls(Uri.parse('http://pos-hub1.local:8000/live'), 8443).toString(),
        'https://pos-hub1.local:8443/live',
      );
      expect(overTls(Uri.parse('http://[fe80::1]:8000/health'), 8443).toString(), 'https://[fe80::1]:8443/health');
      // typed with https already: as it was typed, under the same trust
      expect(overTls(Uri.parse('https://hub:9443/x'), 8443).toString(), 'https://hub:9443/x');
    });

    test('an address out on the internet is the system\'s to trust, as before', () {
      expect(overTls(Uri.parse('https://cloud.example.com/menu'), 8443), isNull);
      expect(overTls(Uri.parse('http://203.0.113.9:8000/menu'), 8443), isNull);
    });

    test('what a hub says is an authority only when it is one', () {
      expect(HubAuthority.fromJson(tls)?.port, 8443);
      expect(HubAuthority.fromJson(tls)?.shortFingerprint, '3A:CC:7E:DD:29:E2:67:ED…');
      expect(HubAuthority.fromJson(null), isNull);
      expect(HubAuthority.fromJson({'ca': 'not a certificate', 'port': 8443}), isNull);
      expect(HubAuthority.fromJson({'ca': ca, 'port': 0}), isNull);
      expect(HubAuthority.fromJson({'ca': ca, 'port': '8443'}), isNull);
    });
  });

  group('a screen that holds the authority', () {
    test('sends every call to the hub over https, with everything it carries, and nothing in the clear', () async {
      final hub = api(await settings(held: true));
      hub.signedInToken = 'tok-amy';
      await hub.health();
      await hub.saveScreensRule('tok-manager', enrolledOnly: true);
      expect(plain, isEmpty);
      expect(trustedWith, [ca]);
      expect(encrypted.map((r) => r.url.toString()), [
        'https://172.19.1.179:8443/health',
        'https://172.19.1.179:8443/screens/rule',
      ]);
      final rule = encrypted.last;
      expect(rule.method, 'PUT');
      expect(rule.headers['x-pos-screen'], 'key-s1');
      expect(rule.headers['authorization'], 'Bearer tok-manager');
      expect(jsonDecode(rule.body), {'enrolled_only': true});
      expect(encrypted.first.headers['authorization'], 'Bearer tok-amy');
      // the screen still names the hub by the address typed: nothing else of the app changes
      expect(hub.connection.value.endpoint, 'http://172.19.1.179:8000');
    });

    test('reaches the cloud with the system\'s trust, as before', () async {
      final hub = api(await settings(held: true, endpoints: ['https://cloud.example.com']));
      await hub.health();
      expect(encrypted, isEmpty);
      expect(plain.single.url.toString(), 'https://cloud.example.com/health');
    });

    test('sends nothing at all to a hub whose certificate it does not trust, and goes on to the next', () async {
      final hub = api(
        await settings(held: true, endpoints: ['http://172.19.1.179:8000', 'https://cloud.example.com']),
        failing: const HandshakeException('CERTIFICATE_VERIFY_FAILED'),
      );
      await hub.health();
      expect(hub.notTrusted.value, '172.19.1.179');
      expect(plain.single.url.host, 'cloud.example.com', reason: 'never the LAN in the clear');
      expect(
        PosApi.neverReached(NotTrustedException(Uri.parse('https://172.19.1.179:8443/'), 'x')),
        isTrue,
        reason: 'a print or a text is safe to send to the next address: the hub never had it',
      );
    });

    test('keeps the authority it holds whatever a hub says next in the clear', () async {
      final kept = await settings(held: true);
      final hub = api(kept);
      hub.told({'ca': fixture('other_ca.pem'), 'port': 9443});
      await Future<void>.delayed(Duration.zero);
      expect(kept.hubAuthority?.ca, ca);
      expect(kept.hubAuthority?.port, 8443);
      await kept.forgetHubAuthority();
      expect(kept.hubAuthority, isNull);
      SharedPreferences.setMockInitialValues({});
    });
  });

  group('a screen takes the authority from its hub', () {
    test('when Settings asks the hub about this screen', () async {
      final kept = await settings();
      final hub = api(kept);
      await hub.screenStanding();
      expect(plain.single.url.toString(), 'http://172.19.1.179:8000/screens/me');
      expect(kept.hubAuthority?.ca, ca);
      // and from then on over https
      await hub.health();
      expect(encrypted.single.url.toString(), 'https://172.19.1.179:8443/health');
      final again = await Settings.load();
      expect(again.hubAuthority?.port, 8443, reason: 'kept on the device');
    });

    test('when it is enrolled', () async {
      final kept = await settings();
      await api(kept).enrollScreen('tok-manager', device: 'ipad1');
      expect(kept.hubAuthority?.ca, ca);
    });

    test('by itself in the app, once a call got through, and once', () async {
      final kept = await settings();
      final hub = api(kept, learn: true);
      await hub.health();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(plain.map((r) => r.url.path), ['/health', '/screens/me']);
      expect(kept.hubAuthority?.ca, ca);
      await hub.health();
      expect(plain.length, 2);
      expect(encrypted.single.url.path, '/health');
    });

    test('not in a test that did not ask for it, and not from a hub that serves none', () async {
      final kept = await settings();
      await api(kept).health();
      expect(plain.map((r) => r.url.path), ['/health']);
      expect(kept.hubAuthority, isNull);
    });
  });

  group('over a real connection', () {
    late HttpServer server;
    setUp(() async {
      final context = SecurityContext()
        ..useCertificateChainBytes(utf8.encode(fixture('hub.pem')))
        ..usePrivateKeyBytes(utf8.encode(fixture('hub.key')));
      server = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, context);
      server.listen((request) {
        request.response
          ..write('hub')
          ..close();
      });
    });
    tearDown(() => server.close(force: true));

    test('the location\'s authority opens the hub\'s certificate, for the address it names', () async {
      final client = trustingClient(ca);
      final response = await client.get(Uri.parse('https://127.0.0.1:${server.port}/health'));
      expect(response.body, 'hub');
      client.close();
    });

    /// The connection (by the port it came from) of each of three calls: two one after the other, and one
    /// a little over [idleFor] later, to a hub that says [keepAlive] of itself, or nothing.
    Future<List<int>> portsOfThreeCalls({String? keepAlive}) async {
      final ports = <int>[];
      final counting = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        SecurityContext()
          ..useCertificateChainBytes(utf8.encode(fixture('hub.pem')))
          ..usePrivateKeyBytes(utf8.encode(fixture('hub.key'))),
      );
      counting.listen((request) {
        ports.add(request.connectionInfo!.remotePort);
        if (keepAlive != null) request.response.headers.set('keep-alive', keepAlive);
        request.response
          ..write('hub')
          ..close();
      });
      final client = trustingClient(ca);
      final url = Uri.parse('https://127.0.0.1:${counting.port}/health');
      await client.get(url);
      await client.get(url);
      await Future<void>.delayed(idleFor + const Duration(milliseconds: 500));
      expect((await client.get(url)).body, 'hub');
      client.close();
      await counting.close(force: true);
      return ports;
    }

    test('a hub that does not say how long it keeps a connection: let go of before it would close it', () async {
      // The hub closed an idle connection after five seconds and the screen did not learn of it: the call
      // after that was never answered. The screen closes first, and the next call opens another.
      expect(idleFor, lessThan(const Duration(seconds: 5)));
      final ports = await portsOfThreeCalls();
      expect(ports[1], ports[0]); // one after the other: the same connection
      expect(ports[2], isNot(ports[0])); // let go of meanwhile: a new one
    });

    test('a hub that says it keeps one for 75 seconds: the next call goes out on the one that is open', () async {
      final ports = await portsOfThreeCalls(keepAlive: 'timeout=75');
      expect(ports, [ports[0], ports[0], ports[0]]); // nothing to make before the call: no wait for it
    });

    test('how long a connection is kept: less than the hub keeps it, by what the hub says', () {
      expect(keptFor('timeout=75'), const Duration(seconds: 60));
      expect(keptFor('timeout=75, max=100'), const Duration(seconds: 60));
      expect(keptFor('max=5, Timeout = 40'), const Duration(seconds: 25));
      // a hub that says nothing, or too little to stay ahead of, or nothing that can be read
      for (final said in [null, '', 'timeout=5', 'timeout=29', 'xtimeout=75', 'timeout=abc', 'max=100']) {
        expect(keptFor(said), idleFor, reason: '$said');
      }
    });

    test('another location\'s authority does not', () async {
      final client = trustingClient(fixture('other_ca.pem'));
      await expectLater(
        client.get(Uri.parse('https://127.0.0.1:${server.port}/health')),
        throwsA(isA<HandshakeException>()),
      );
      client.close();
    });

    test('nor does the system\'s list, which knows no hub', () async {
      final client = http.Client();
      await expectLater(client.get(Uri.parse('https://127.0.0.1:${server.port}/health')), throwsA(anything));
      client.close();
    });

    test('nor a certificate for another address', () async {
      final client = trustingClient(ca);
      await expectLater(
        client.get(Uri.parse('https://localhost:${server.port}/health')),
        throwsA(isA<HandshakeException>()),
      );
      client.close();
    });
  });
}
