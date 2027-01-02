import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/cache.dart';
import 'package:pos_app/hub_tls.dart';
import 'package:pos_app/local_network.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A device whose own date or time is wrong and the hub's https (docs/tls.md, "A device with a wrong
/// date"). The hub's certificate is good from an hour before it was made, for 397 days. A device that
/// believes it is another year finds it "not yet valid" or "expired", sends nothing, and is cut off from
/// the hub: no sign-in, no orders sent. Until the audit of 2026-12-24 it said the certificate was "not the
/// hub's" and advised forgetting the location's authority, which cures nothing. It says what it found: the
/// certificate is not good at the date and time this device has, which it names.
///
/// The fixtures `hub_past.pem` (ran out in 2021) and `hub_ahead.pem` (good from 2099) are to a device with
/// the right date what a good certificate is to one with the wrong date (test/fixtures/tls/README.md).
///
/// No widget is pumped in this file: a widget test's binding answers every real connection itself (400),
/// and the tests "over a real connection" would test nothing. What the screens say is in
/// device_date_screens_test.dart.

const notYet = '\n\tCERTIFICATE_VERIFY_FAILED: certificate is not yet valid(handshake.cc:319)';
const ranOut = '\n\tCERTIFICATE_VERIFY_FAILED: certificate has expired(handshake.cc:319)';
const notOurs = '\n\tCERTIFICATE_VERIFY_FAILED: unable to get local issuer certificate(handshake.cc:319)';

/// What a Mac, an iPad or an iPhone says of any certificate its own check refused: not why.
const silent = '\n\tCERTIFICATE_VERIFY_FAILED: application verification failure(handshake.cc:393)';

HandshakeException handshake(String system) => HandshakeException('Handshake error in client', OSError(system, -1));

/// What this device believes the date and time to be, in the tests that read it in words.
final believed = DateTime(2001, 1, 1, 9, 5);

String fixture(String name) => File('test/fixtures/tls/$name').readAsStringSync();
final ca = fixture('ca.pem');

/// A screen that holds the location's authority, with the hub's https on [port].
Future<Settings> settings({List<String> endpoints = const ['http://10.27.1.224:8000'], int port = 8443}) async {
  SharedPreferences.setMockInitialValues({
    'device': 'ipad1',
    'endpoints': endpoints,
    'hub_ca': ca,
    'hub_ca_port': port,
    'hub_ca_fingerprint': '3A:CC:7E:DD:29:E2:67:ED:AE:28:36:5D:28:99:52:0F:3E',
  });
  return Settings.load();
}

/// An api whose calls over the hub's https fail with [lan] (go through when it gives null), and whose
/// other calls are answered by [other] (with "ok" when there is none).
PosApi api(
  Settings settings, {
  Object? Function()? lan,
  Future<http.Response> Function(http.Request)? other,
  ReadCache? cache,
}) => PosApi(
  settings,
  cache: cache,
  client: MockClient(other ?? (request) async => http.Response('{"status":"ok"}', 200)),
  encrypted: (_) => MockClient((request) async {
    final failing = lan?.call();
    if (failing != null) throw failing;
    return http.Response('{"status":"ok"}', 200);
  }),
  clock: () => believed,
);

void main() {
  group('what a handshake that failed says', () {
    test('the words every message has for it', () {
      // the guides and the printed runbook say them (docs/offline-runbook.md)
      expect(clockLooksWrong, 'This device\'s date or time looks wrong');
    });

    test('a certificate not yet valid, or run out, is about the date; anything else is not', () {
      expect(datedOut(handshake(notYet)), isTrue);
      expect(datedOut(handshake(ranOut)), isTrue);
      expect(datedOut(handshake(notOurs)), isFalse);
      expect(datedOut(const HandshakeException('CERTIFICATE_VERIFY_FAILED')), isFalse);
      // whatever the capitals, and with the words in the error's own line where a system puts them there
      expect(datedOut(const HandshakeException('Certificate Has Expired')), isTrue);
    });

    group('where the system does not say why', () {
      // Apple's own check answers yes or no. The app is handed the certificate that was turned away, and
      // reads from when until when it is good.
      final hubAt = Uri.parse('https://10.27.1.224:8443/health');
      final from = DateTime.utc(2026, 1, 1);
      final until = DateTime.utc(2027, 2, 2);
      void noted() => noteTurnedAway('10.27.1.224', 8443, from: from, until: until);

      test('a device before the certificate\'s first day, or after its last, has it as the date', () {
        noted();
        expect(datedOut(handshake(silent), url: hubAt, now: DateTime.utc(2001)), isTrue);
        noted();
        expect(datedOut(handshake(silent), url: hubAt, now: DateTime.utc(2030)), isTrue);
        noted();
        expect(datedOut(handshake(silent), url: hubAt, now: from.subtract(const Duration(seconds: 1))), isTrue);
        noted();
        expect(datedOut(handshake(silent), url: hubAt, now: until.add(const Duration(seconds: 1))), isTrue);
      });

      test('a certificate turned away on a day it is good is not a matter of the date', () {
        for (final now in [from, DateTime.utc(2026, 6, 1), until]) {
          noted();
          expect(
            datedOut(handshake(silent), url: hubAt, now: now),
            isFalse,
            reason: '$now',
          );
        }
      });

      test('what was noted of one failure explains that failure only, at that address only', () {
        noted();
        final then = DateTime.utc(2001);
        expect(datedOut(handshake(silent), url: Uri.parse('https://10.27.1.225:8443/health'), now: then), isFalse);
        expect(datedOut(handshake(silent), url: Uri.parse('https://10.27.1.224:8444/health'), now: then), isFalse);
        expect(datedOut(handshake(silent), url: hubAt, now: then), isTrue);
        expect(
          datedOut(handshake(silent), url: hubAt, now: then),
          isFalse,
          reason: 'taken with the failure',
        );
        // and a failure the system did explain takes it too
        noted();
        expect(datedOut(handshake(notOurs), url: hubAt, now: then), isFalse);
        expect(datedOut(handshake(silent), url: hubAt, now: then), isFalse);
      });

      test('with nothing noted there is nothing to go by', () {
        expect(datedOut(handshake(silent), url: hubAt, now: DateTime.utc(2001)), isFalse);
        expect(datedOut(handshake(silent)), isFalse);
      });

      test('a system that names another fault is believed: whose certificate it is comes before its dates', () {
        for (final fault in [
          notOurs,
          'CERTIFICATE_VERIFY_FAILED: self signed certificate in certificate chain(handshake.cc:319)',
          'CERTIFICATE_VERIFY_FAILED: Self-Signed certificate(handshake.cc:319)',
        ]) {
          noted();
          expect(
            datedOut(handshake(fault), url: hubAt, now: DateTime.utc(2001)),
            isFalse,
            reason: fault,
          );
        }
      });
    });

    test('the reason is the system\'s line, which the error\'s own words do not carry', () {
      expect(
        handshakeWords(handshake(notYet)),
        'CERTIFICATE_VERIFY_FAILED: certificate is not yet valid(handshake.cc:319)',
      );
      expect(handshakeWords(const HandshakeException('CERTIFICATE_VERIFY_FAILED')), 'CERTIFICATE_VERIFY_FAILED');
    });

    test('the date and time a device has, as somebody reads it off its clock: with the year', () {
      expect(deviceClockWords(believed), 'Jan 1, 2001, 9:05 AM');
      expect(deviceClockWords(DateTime(2026, 12, 24, 18, 53)), 'Dec 24, 2026, 6:53 PM');
    });

    test('the words of a call that was not sent for it name the date, and what to do', () {
      final url = Uri.parse('https://10.27.1.224:8443/health');
      final dated = NotTrustedException(url, 'certificate is not yet valid', deviceSays: believed);
      expect(dated.byDate, isTrue);
      expect(dated.message, contains('not good at the date and time this device has, Jan 1, 2001, 9:05 AM'));
      expect(dated.message, contains('certificate is not yet valid'));
      expect(dated.message, contains('set the date and time on this device'));
      expect(dated.message, isNot(contains('forget')), reason: 'forgetting the authority cures nothing here');
      expect(PosApi.neverReached(dated), isTrue, reason: 'nothing of the call reached a hub: the next is safe to ask');
      final other = NotTrustedException(url, 'unable to get local issuer certificate');
      expect(other.byDate, isFalse);
      expect(other.message, contains('is not the hub\'s'));
      expect(other.message, contains('forget its authority'));
    });
  });

  group('over a real connection', () {
    /// A hub at this device's own address that shows [certificate].
    Future<HttpServer> hubShowing(String certificate) async {
      final context = SecurityContext()
        ..useCertificateChainBytes(utf8.encode(fixture(certificate)))
        ..usePrivateKeyBytes(utf8.encode(fixture('hub.key')));
      final server = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, context);
      server.listen((request) {
        request.response
          ..write('{"status":"ok"}')
          ..close();
      });
      addTearDown(() => server.close(force: true));
      return server;
    }

    /// A screen with the real clients, whose hub is [server].
    Future<PosApi> screenOf(HttpServer server) async {
      final kept = await settings(endpoints: ['http://127.0.0.1:8000'], port: server.port);
      final hub = PosApi(kept, timeout: const Duration(seconds: 5), clock: () => believed);
      addTearDown(hub.dispose);
      return hub;
    }

    for (final (certificate, words) in [
      ('hub_ahead.pem', 'certificate is not yet valid'),
      ('hub_past.pem', 'certificate has expired'),
    ]) {
      test('a certificate that says "$words" is said as this device\'s date, not as a hub that is away', () async {
        final hub = await screenOf(await hubShowing(certificate));
        await expectLater(
          hub.health(),
          throwsA(isA<ApiException>().having((err) => err.message, 'message', clockLooksWrong)),
        );
        expect(hub.notTrusted.value, '127.0.0.1');
        expect(hub.clockDoubted.value, believed);
        final connection = hub.connection.value;
        expect(connection.error, clockLooksWrong);
        expect('${connection.cause}', contains(words));
        expect('${connection.cause}', contains('Jan 1, 2001, 9:05 AM'));
      });
    }

    test('a certificate the location\'s authority did not sign is still "not the hub\'s"', () async {
      final server = await hubShowing('hub.pem');
      SharedPreferences.setMockInitialValues({
        'device': 'ipad1',
        'endpoints': ['http://127.0.0.1:8000'],
        'hub_ca': fixture('other_ca.pem'),
        'hub_ca_port': server.port,
        'hub_ca_fingerprint': 'AA:BB',
      });
      final hub = PosApi(await Settings.load(), timeout: const Duration(seconds: 5), clock: () => believed);
      addTearDown(hub.dispose);
      await expectLater(hub.health(), throwsA(isA<ApiException>().having((err) => err.message, 'message', hubAway)));
      expect(hub.notTrusted.value, '127.0.0.1');
      expect(hub.clockDoubted.value, isNull, reason: 'the system said whose it is not: its dates are not asked');
      expect('${hub.connection.value.cause}', contains('is not the hub\'s'));
      expect('${hub.connection.value.cause}', contains('CERTIFICATE_VERIFY_FAILED'), reason: 'the system\'s reason');
    });

    test('the system hands over the certificate it turned away, and its dates are noted', () async {
      // through the client the app really uses: the certificate ran out in 2021, and whatever a system
      // says of it, its last day is there to read
      final server = await hubShowing('hub_past.pem');
      final url = Uri.parse('https://127.0.0.1:${server.port}/health');
      final client = trustingClient(ca);
      addTearDown(client.close);
      await expectLater(client.get(url), throwsA(isA<HandshakeException>()));
      expect(
        datedOut(handshake(silent), url: url, now: DateTime.utc(2021, 1, 31)),
        isFalse,
        reason: 'its last day',
      );
      await expectLater(client.get(url), throwsA(isA<HandshakeException>()));
      expect(
        datedOut(handshake(silent), url: url, now: DateTime.utc(2021, 2, 2)),
        isTrue,
        reason: 'the day after',
      );
      await expectLater(client.get(url), throwsA(isA<HandshakeException>()));
      expect(
        datedOut(handshake(silent), url: url, now: DateTime.utc(2019, 12, 31, 22)),
        isTrue,
        reason: 'before',
      );
    });

    test('a certificate that is turned away is never let through for having been looked at', () async {
      final server = await hubShowing('hub_past.pem');
      final client = trustingClient(ca);
      addTearDown(client.close);
      for (var times = 0; times < 2; times++) {
        await expectLater(
          client.get(Uri.parse('https://127.0.0.1:${server.port}/health')),
          throwsA(isA<HandshakeException>()),
        );
      }
    });

    test('a good certificate goes through, and nothing is doubted', () async {
      final hub = await screenOf(await hubShowing('hub.pem'));
      await hub.health();
      expect(hub.notTrusted.value, isNull);
      expect(hub.clockDoubted.value, isNull);
      expect(hub.connection.value.error, isNull);
    });
  });

  group('on a device whose system does not say why', () {
    Object refusedWith({required DateTime from, required DateTime until}) {
      noteTurnedAway('10.27.1.224', 8443, from: from, until: until);
      return handshake(silent);
    }

    test('a certificate not good at the date the device has is said as the device\'s date', () async {
      final hub = api(
        await settings(),
        lan: () => refusedWith(from: DateTime.utc(2026), until: DateTime.utc(2027, 2, 2)),
      );
      await expectLater(
        hub.health(),
        throwsA(isA<ApiException>().having((err) => err.message, 'message', clockLooksWrong)),
      );
      expect(hub.clockDoubted.value, believed);
      expect(hub.notTrusted.value, '10.27.1.224');
      final cause = '${hub.connection.value.cause}';
      expect(cause, contains('is not good at the date and time this device has, Jan 1, 2001, 9:05 AM'));
      expect(cause, contains('application verification failure'), reason: 'what the system did say');
      hub.dispose();
    });

    test('a certificate good at that date is still "not the hub\'s"', () async {
      final hub = api(
        await settings(),
        lan: () => refusedWith(from: DateTime.utc(2000), until: DateTime.utc(2002)),
      );
      await expectLater(hub.health(), throwsA(isA<ApiException>().having((err) => err.message, 'message', hubAway)));
      expect(hub.clockDoubted.value, isNull);
      expect('${hub.connection.value.cause}', contains('is not the hub\'s'));
      hub.dispose();
    });
  });

  group('as the calls go on', () {
    test('once the date is set right the next call goes through, and nothing is doubted any more', () async {
      Object? failing = handshake(notYet);
      final hub = api(await settings(), lan: () => failing);
      await expectLater(hub.health(), throwsA(isA<ApiException>()));
      expect(hub.clockDoubted.value, believed);
      failing = null;
      await hub.health();
      expect(hub.clockDoubted.value, isNull);
      expect(hub.notTrusted.value, isNull);
      expect(hub.connection.value.error, isNull);
      hub.dispose();
    });

    test('whoever hears that an address was turned away can read the doubt of the clock at once', () async {
      final hub = api(await settings(), lan: () => handshake(notYet));
      final heard = <(String?, DateTime?)>[];
      hub.notTrusted.addListener(() => heard.add((hub.notTrusted.value, hub.clockDoubted.value)));
      await expectLater(hub.health(), throwsA(isA<ApiException>()));
      expect(heard, [('10.27.1.224', believed)]);
      hub.dispose();
    });

    test('a certificate that then turns out not to be the hub\'s is said as that', () async {
      Object? failing = handshake(notYet);
      final hub = api(await settings(), lan: () => failing);
      await expectLater(hub.health(), throwsA(isA<ApiException>()));
      failing = handshake(notOurs);
      await expectLater(hub.health(), throwsA(isA<ApiException>().having((err) => err.message, 'message', hubAway)));
      expect(hub.clockDoubted.value, isNull);
      expect(hub.notTrusted.value, '10.27.1.224');
      hub.dispose();
    });

    test('with another backend that answers there is no outage, and Settings still has it to say', () async {
      final hub = api(
        await settings(endpoints: ['http://10.27.1.224:8000', 'https://cloud.example.com']),
        lan: () => handshake(ranOut),
      );
      await hub.health();
      expect(hub.connection.value.error, isNull);
      expect(hub.notTrusted.value, '10.27.1.224');
      expect(hub.clockDoubted.value, believed);
      hub.dispose();
    });

    test(
      'with a second hub that is switched off it is still the date that is said: that is what can be cured',
      () async {
        var hub1 = true;
        final hub = api(
          await settings(endpoints: ['http://10.27.1.224:8000', 'http://10.27.1.225:8000']),
          lan: () {
            final first = hub1;
            hub1 = !hub1;
            return first ? handshake(notYet) : const SocketException('Connection refused');
          },
        );
        await expectLater(
          hub.health(),
          throwsA(isA<ApiException>().having((err) => err.message, 'message', clockLooksWrong)),
        );
        hub.dispose();
      },
    );

    test('a backend out on the internet whose certificate is not good at this date says the same', () async {
      final hub = api(
        await settings(endpoints: ['https://cloud.example.com']),
        other: (request) async => throw handshake(ranOut),
      );
      await expectLater(
        hub.health(),
        throwsA(isA<ApiException>().having((err) => err.message, 'message', clockLooksWrong)),
      );
      expect(hub.notTrusted.value, isNull, reason: 'that one is the system\'s to trust, not the location\'s');
      hub.dispose();
    });

    test('a hub that is simply away is said as before', () async {
      final hub = api(await settings(), lan: () => const SocketException('Connection refused'));
      await expectLater(hub.health(), throwsA(isA<ApiException>().having((err) => err.message, 'message', hubAway)));
      expect(hub.clockDoubted.value, isNull);
      hub.dispose();
    });
  });
}
