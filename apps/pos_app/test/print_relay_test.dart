import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/print_relay.dart';
import 'package:pos_app/settings.dart';

/// A backend with one printer and a queue of jobs that relays claim, finish or fail.
class FakePrintBackend {
  final List<Map<String, dynamic>> queued = [];
  final Map<String, String> doneBy = {};
  final List<String> failures = [];
  String? leased;

  /// Nobody answers, and somebody answers what is no print.
  bool down = false, garbled = false;

  http.Client client() => MockClient((request) async {
    final path = request.url.path;
    if (down) throw const SocketException('Connection refused', osError: OSError('Connection refused', 111));
    if (garbled) return http.Response('not what this app knows', 200);
    if (path == '/print/printers') {
      return http.Response(
        jsonEncode({
          'printers': [
            {'name': 'kitchen', 'address': '127.0.0.1:9100', 'dialect': 'escpos'},
          ],
          'direct': false,
        }),
        200,
      );
    }
    if (path == '/print/jobs/claim') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (leased != null || queued.isEmpty || !(body['printers'] as List).contains('127.0.0.1:9100')) {
        return http.Response(jsonEncode({'job': null}), 200);
      }
      leased = body['relay'] as String;
      return http.Response(jsonEncode({'job': queued.first}), 200);
    }
    final done = RegExp(r'^/print/jobs/(.+)/done$').firstMatch(path);
    if (done != null) {
      doneBy[done[1]!] = (jsonDecode(request.body) as Map)['by'] as String;
      queued.removeWhere((j) => j['job_id'] == done[1]);
      leased = null;
      return http.Response('{}', 200);
    }
    final failed = RegExp(r'^/print/jobs/(.+)/failed$').firstMatch(path);
    if (failed != null) {
      failures.add((jsonDecode(request.body) as Map)['error'] as String);
      leased = null;
      return http.Response('{}', 200);
    }
    return http.Response('{"detail":"nope"}', 404);
  });
}

void main() {
  final settings = Settings(device: 'ipad1', endpoints: ['http://hub:8000'], printRelay: true);
  final job = {
    'job_id': 'f:kitchen',
    'printer': '127.0.0.1:9100',
    'data_b64': base64Encode([27, 64, 65, 10]),
  };

  test('a claimed job is written to the printer and reported done', () async {
    final backend = FakePrintBackend()..queued.add(job);
    final api = PosApi(settings, client: backend.client());
    final sent = <(String, Uint8List)>[];
    final relay = PrintRelay(api, settings, send: (address, data) async => sent.add((address, data)));

    expect(await relay.poll(), isTrue);
    expect(sent.single.$1, '127.0.0.1:9100');
    expect(sent.single.$2, [27, 64, 65, 10]);
    expect(backend.doneBy, {'f:kitchen': 'ipad1'});
    expect(relay.printed, 1);
    expect(await relay.poll(), isFalse); // queue empty now
  });

  test('a printer that cannot be reached sends the job back to the queue', () async {
    final backend = FakePrintBackend()..queued.add(job);
    final api = PosApi(settings, client: backend.client());
    final relay = PrintRelay(api, settings, send: (address, data) async => throw Exception('no route'));

    expect(await relay.poll(), isFalse);
    expect(backend.failures.single, contains('no route'));
    expect(backend.doneBy, isEmpty);
    expect(relay.failed, 1);
    expect(relay.lastError, 'the printer cannot be reached on the network');
    expect(backend.leased, isNull); // free for the next relay
  });

  test('what went wrong last is said in words, whoever failed', () async {
    final backend = FakePrintBackend();
    final api = PosApi(settings, client: backend.client());
    Object fails = '';
    final relay = PrintRelay(api, settings, send: (address, data) async => throw fails);
    for (final (failed, says) in <(Object, String)>[
      (const SocketException('Connection refused', port: 50122), 'the printer refused the connection'),
      (const SocketException('Connection timed out'), 'the printer did not answer'),
      (TimeoutException('Future not completed', const Duration(seconds: 4)), 'the printer did not answer'),
      (const FormatException('not a printer address', 'wok'), "what is set as the printer's address is not one"),
    ]) {
      fails = failed;
      backend.queued
        ..clear()
        ..add(job);
      await relay.poll();
      expect(relay.lastError, says);
    }
    backend.down = true;
    await relay.poll();
    expect(relay.lastError, 'The hub is not answering');
    backend
      ..down = false
      ..garbled = true;
    await relay.poll();
    expect(relay.lastError, "The hub's answer could not be read");
  });

  test('the relay follows the setting', () async {
    final backend = FakePrintBackend();
    final api = PosApi(settings, client: backend.client());
    final own = Settings(device: 'mac1', endpoints: ['http://hub:8000']);
    final relay = PrintRelay(api, own, send: (a, d) async {})..bind();
    expect(relay.running, isFalse);
    await own.save(device: 'mac1', endpoints: ['http://hub:8000'], printRelay: true);
    expect(relay.running, isTrue);
    await own.save(device: 'mac1', endpoints: ['http://hub:8000'], printRelay: false);
    expect(relay.running, isFalse);
    relay.dispose();
  });

  test('a real socket receives the bytes and the status reply does not break the send', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final payload = server.first.then((socket) async {
      socket.add([0, 0, 0, 0]); // status bytes, unasked, like a Star
      final bytes = <int>[];
      await for (final chunk in socket) {
        bytes.addAll(chunk);
      }
      await socket.close();
      await server.close();
      return bytes;
    });
    await sendRaw('127.0.0.1:${server.port}', Uint8List.fromList([1, 2, 3]));
    expect(await payload, [1, 2, 3]);
  });

  group('a printer that stops taking bytes (out of paper, its cover open)', () {
    /// Takes the connection and never reads from it, as a printer that has stopped does.
    Future<ServerSocket> stuck() async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final held = <Socket>[];
      server.listen(held.add); // accepted, never read
      addTearDown(() async {
        for (final socket in held) {
          socket.destroy();
        }
        await server.close();
      });
      return server;
    }

    // more than this machine's sockets hold between them: the rest waits on the printer
    final ticket = Uint8List(48 * 1024 * 1024);

    test('fails the send within its time: it does not wait on the printer for ever', () async {
      final server = await stuck();
      final watch = Stopwatch()..start();
      Object? failed;
      try {
        await sendRaw(
          '127.0.0.1:${server.port}',
          ticket,
          writeTimeout: const Duration(milliseconds: 400),
        ).timeout(const Duration(seconds: 8));
      } catch (err) {
        failed = err;
      }
      expect(failed, isA<TimeoutException>());
      expect(watch.elapsed, lessThan(const Duration(seconds: 4)), reason: 'by its own clock, not this test\'s');
    });

    test('costs the relay one job, reported failed, and the next round runs', () async {
      final server = await stuck();
      final stuckJob = {'job_id': 'f:kitchen', 'printer': '127.0.0.1:${server.port}', 'data_b64': base64Encode(ticket)};
      final backend = FakePrintBackend()..queued.add(stuckJob);
      final api = PosApi(settings, client: backend.client());
      final relay = PrintRelay(
        api,
        settings,
        send: (address, data) => sendRaw(address, data, writeTimeout: const Duration(milliseconds: 400)),
      );
      expect(await relay.poll().timeout(const Duration(seconds: 8), onTimeout: () => true), isFalse);
      expect(backend.failures.single, contains('TimeoutException'));
      expect(backend.leased, isNull, reason: 'the job is free for another relay');
      backend.queued
        ..clear()
        ..add(job);
      final sent = <String>[];
      final next = PrintRelay(api, settings, send: (address, data) async => sent.add(address));
      expect(await next.poll(), isTrue);
      // and the relay that met the stuck printer is not busy for ever either
      backend.queued.add(stuckJob);
      expect(await relay.poll().timeout(const Duration(seconds: 8), onTimeout: () => true), isFalse);
      expect(backend.failures, hasLength(2));
    });
  });

  test('a printer\'s address is read whole: a name, an IPv4 or an IPv6 address, with or without a port', () {
    expect(printerAddress('10.27.1.50'), ('10.27.1.50', 9100));
    expect(printerAddress('10.27.1.50:9101'), ('10.27.1.50', 9101));
    expect(printerAddress('kitchen.local:9100'), ('kitchen.local', 9100));
    expect(printerAddress(' 10.27.1.50:9100 '), ('10.27.1.50', 9100));
    expect(printerAddress('[fe80::1ff:fe23:4567:890a]:9101'), ('fe80::1ff:fe23:4567:890a', 9101));
    expect(printerAddress('[::1]'), ('::1', 9100));
    expect(printerAddress('fe80::1ff:fe23:4567:890a'), ('fe80::1ff:fe23:4567:890a', 9100), reason: 'no port in it');
    for (final bad in ['', '10.27.1.50:', '10.27.1.50:ticket', '10.27.1.50:70000', '[fe80::1', '[fe80::1]9100']) {
      expect(() => printerAddress(bad), throwsFormatException, reason: '"$bad"');
    }
  });

  test('a relay closed while it asks the hub does nothing more when the answer comes', () async {
    final backend = FakePrintBackend()..queued.add(job);
    final gate = Completer<void>();
    final inner = backend.client();
    final api = PosApi(
      settings,
      client: MockClient((request) async {
        if (request.url.path == '/print/printers') await gate.future;
        return inner.send(request).then(http.Response.fromStream);
      }),
    );
    final sent = <String>[];
    final relay = PrintRelay(api, settings, send: (address, data) async => sent.add(address));
    final round = relay.poll();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    relay.dispose();
    gate.complete();
    expect(await round, isFalse); // nothing thrown at a closed relay
    expect(backend.leased, isNull, reason: 'it claims no job it will not print');
    expect(sent, isEmpty);
  });
}
