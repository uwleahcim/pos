// Which backend a terminal talks to (audit of 2026-11-29, 3.3): it goes back to the usual hub when that one
// is back, it is not thrown from one to the other by a single slow call or a late answer, and what puts
// paper out or sends a text is not sent a second time to another backend because the first was slow.

import 'dart:async';
import 'dart:convert';
import 'dart:io' show OSError, SocketException;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/print_layouts.dart';
import 'package:pos_app/prices_ahead.dart';
import 'package:pos_app/settings.dart';

const hub = 'http://hub:8000', hub2 = 'http://hub2:8000';

/// Two pretend backends a test can switch off, slow down, or make deaf to some calls.
class Backends {
  /// Nothing listens at these addresses: the connection is refused at once.
  final down = <String>{};

  /// How long each takes to answer; at once when not said.
  final slow = <String, Duration>{};

  /// Calls (`POST /orders/o1/bill`) these take and never answer, or every call for `*`.
  final deaf = <String, Set<String>>{};

  /// Calls these take, after which the connection is cut: no answer comes, and no time runs out.
  final cut = <String, Set<String>>{};

  /// What `/health` says each is; `primary` when not said.
  final roles = <String, String>{};

  /// These were made the standby: they answer what is read, and say of anything else that they only read.
  final readsOnly = <String>{};

  /// Calls (`POST /orders/o1/bill`) the door in front of these answers itself, with this status and a page of
  /// its own: the hub behind it has the call and says nothing, or is not there.
  final door = <String, Map<String, int>>{};

  /// Something that is not the hub stands at these addresses (a guest network's sign-in page) and answers
  /// every call with "go there instead".
  final sendsOn = <String>{};

  /// What the device says of a call to these instead of sending it: nothing reaches them.
  final fails = <String, Object>{};

  /// Every call that reached an address, as it came: the address and `GET /health`.
  final asked = <(String, String)>[];

  List<String> at(String base) => [
    for (final (where, what) in asked)
      if (where == base) what,
  ];

  http.Client get client => MockClient((request) async {
    final url = request.url;
    final base = '${url.scheme}://${url.host}:${url.port}';
    final call = '${request.method} ${url.path}';
    if (down.contains(base)) throw http.ClientException('Connection refused', url);
    if (fails[base] case final Object error) throw error;
    asked.add((base, call));
    if (sendsOn.contains(base)) return http.Response('{}', 302, headers: {'location': 'http://sign-in.example.com/'});
    final ignores = deaf[base] ?? const <String>{};
    if (ignores.contains('*') || ignores.contains(call)) await Completer<void>().future;
    if (cut[base]?.contains(call) ?? false) {
      throw http.ClientException('Connection closed before full header was received', url);
    }
    final wait = slow[base];
    if (wait != null) await Future<void>.delayed(wait);
    if (door[base]?[call] case final int status) return http.Response('<html>the door: $status</html>', status);
    if (readsOnly.contains(base) && request.method != 'GET') {
      return http.Response('{"detail":{"error":"read_only"}}', 503, headers: {'content-type': 'application/json'});
    }
    final Map<String, dynamic> body = switch (url.path) {
      '/health' => {'status': 'ok', 'role': roles[base] ?? 'primary'},
      '/menu/revision' => {'revision': 3},
      '/menu/86' => {'items': <Object?>[]},
      _ when url.path.endsWith('/ops') => {
        'accepted': [for (final op in jsonDecode(request.body) as List) (op as Map)['op_id']],
        'cursor': 1,
      },
      _ => {
        'printed_at': {'id': 'front', 'name': 'Front'},
        'bills': 1,
      },
    };
    return http.Response(jsonEncode(body), request.method == 'POST' && url.path.endsWith('/ops') ? 202 : 200);
  });
}

void main() {
  final start = DateTime(2026, 11, 30, 18);

  (Backends, PosApi) device(FakeAsync async, {List<String> endpoints = const [hub, hub2]}) {
    final backends = Backends();
    final api = PosApi(
      Settings(device: 't1', endpoints: endpoints),
      client: backends.client,
      clock: () => start.add(async.elapsed),
    );
    return (backends, api);
  }

  /// A read a screen makes all the time; whether it came back, once the microtasks ran.
  bool Function() read(FakeAsync async, PosApi api) {
    var done = false;
    unawaited(api.menuRevision().then((_) => done = true, onError: (Object _) => done = true));
    async.flushMicrotasks();
    return () => done;
  }

  /// A read every second for [seconds], as a terminal in use makes them.
  void use(FakeAsync async, PosApi api, int seconds) {
    for (var s = 0; s < seconds; s++) {
      async.elapse(const Duration(seconds: 1));
      read(async, api);
    }
  }

  String? on(PosApi api) => api.connection.value.endpoint;
  int probes(Backends backends, String base) => backends.at(base).where((c) => c == 'GET /health').length;

  group('going back to the usual hub', () {
    test('a terminal on the standby goes back once the hub has answered twice, ten seconds apart', () {
      fakeAsync((async) {
        final (backends, api) = device(async);
        backends.down.add(hub);
        read(async, api);
        expect(on(api), hub2);
        expect(api.connection.value.levelWith(api.settings.endpoints), ConnectionLevel.backup);

        backends.down.clear(); // the hub is back a moment later
        use(async, api, 9);
        expect(on(api), hub2);
        expect(backends.at(hub), isEmpty, reason: 'left alone for the first ten seconds');
        use(async, api, 10);
        expect((on(api), probes(backends, hub)), (hub2, 1), reason: 'one answer is not yet a hub that is back');
        use(async, api, 1);
        expect(on(api), hub, reason: 'it stayed on the standby for good');
        expect(probes(backends, hub), 2);
        expect(api.connection.value.levelWith(api.settings.endpoints), ConnectionLevel.usual);

        final before = backends.asked.length;
        use(async, api, 30);
        expect(probes(backends, hub), 2, reason: 'on the usual hub nothing is asked aside');
        expect(backends.at(hub2).where((c) => c == 'GET /menu/revision'), hasLength(21));
        expect(backends.asked.length - before, 30);
        api.dispose();
      });
    });

    test('a hub that answers once and is gone again has to answer twice anew', () {
      fakeAsync((async) {
        final (backends, api) = device(async);
        backends.down.add(hub);
        read(async, api);
        backends.down.clear();
        use(async, api, 10); // asked once: it answered
        expect(probes(backends, hub), 1);
        backends.down.add(hub); // and went away again
        use(async, api, 10); // asked again: nothing
        backends.down.clear();
        use(async, api, 10); // answered: the first of two
        expect(on(api), hub2);
        use(async, api, 10);
        expect(on(api), hub);
        api.dispose();
      });
    });

    test('an address where something sends every call on is not the hub come back', () {
      fakeAsync((async) {
        final (backends, api) = device(async);
        backends.down.add(hub);
        read(async, api);
        backends.down.clear();
        backends.sendsOn.add(hub); // the hub's address answers again, but it is not the hub that answers
        final went = <String?>[];
        api.connection.addListener(() => went.add(on(api)));
        use(async, api, 60);
        expect(probes(backends, hub), greaterThan(2), reason: 'it was asked');
        expect(went, isNot(contains(hub)), reason: 'and never gone back to, not for one call');
        expect(on(api), hub2);
        api.dispose();
      });
    });

    test('a hub that came back as the standby, reads only, is not gone back to', () {
      fakeAsync((async) {
        final (backends, api) = device(async);
        backends.down.add(hub);
        read(async, api);
        backends.down.clear();
        backends.roles[hub] = 'replica'; // the other hub took over: this one follows it now
        use(async, api, 60);
        expect(on(api), hub2, reason: 'every step would be refused there, and the terminal thrown back');
        backends.roles[hub] = 'primary';
        use(async, api, 20);
        expect(on(api), hub);
        api.dispose();
      });
    });

    test('asking the usual hub costs the calls nothing, and it is asked once in ten seconds at most', () {
      fakeAsync((async) {
        final (backends, api) = device(async);
        backends.deaf[hub] = {'*'}; // the machine is there and says nothing: every call to it runs out
        final first = read(async, api);
        async.elapse(const Duration(seconds: 2));
        expect((first(), on(api)), (true, hub2));
        backends.asked.clear();
        for (var s = 0; s < 60; s++) {
          async.elapse(const Duration(seconds: 1));
          expect(read(async, api)(), isTrue, reason: 'a read on the standby waited for the hub at ${s + 1} s');
        }
        expect(backends.at(hub), hasLength(inInclusiveRange(4, 6)));
        expect(on(api), hub2);
        api.dispose();
      });
    });
  });

  group('not thrown from one backend to the other', () {
    test('an answer that comes late from the hub the terminal left does not pull it back', () {
      fakeAsync((async) {
        final (backends, api) = device(async);
        read(async, api);
        expect(on(api), hub);
        backends.slow[hub] = const Duration(seconds: 3); // the hub is going under
        final first = read(async, api); // runs out at 2 s, answered by the standby
        async.elapse(const Duration(milliseconds: 1500));
        backends.slow[hub] = const Duration(seconds: 1);
        final second = read(async, api); // asked of the hub at 1.5 s, answered by it at 2.5 s
        async.elapse(const Duration(milliseconds: 600));
        expect((first(), on(api)), (true, hub2));
        async.elapse(const Duration(milliseconds: 500));
        expect(second(), isTrue);
        expect(on(api), hub2, reason: 'back on the hub it had just left: the feed and every screen start over');
        api.dispose();
      });
    });

    test('one call the hub is slow with does not turn the terminal from a hub that answers the others', () {
      fakeAsync((async) {
        final (backends, api) = device(async);
        read(async, api);
        backends.deaf[hub] = {'GET /menu/86'}; // one heavy read
        var board = false;
        unawaited(api.board().then((_) => board = true));
        async.elapse(const Duration(seconds: 1));
        expect(read(async, api)(), isTrue); // the hub answers everything else
        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();
        expect(board, isTrue, reason: 'the slow read is still answered, by the standby');
        expect(on(api), hub, reason: 'the whole terminal moved to the standby for one slow read');
        api.dispose();
      });
    });

    test('with one hub, a call it is slow with is not shown as an outage', () {
      fakeAsync((async) {
        final (backends, api) = device(async, endpoints: const [hub]);
        read(async, api);
        backends.deaf[hub] = {'GET /menu/86'};
        Object? failed;
        unawaited(api.board().then((_) {}, onError: (Object err) => failed = err));
        async.elapse(const Duration(seconds: 1));
        expect(read(async, api)(), isTrue);
        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();
        expect(failed, isA<ApiException>()); // that read failed, and says so
        expect(api.connection.value.isOnline, isTrue, reason: 'red cloud and orders kept on the screen');
        api.dispose();
      });
    });

    test('an address taken off the list in Settings is left at the next answer', () {
      fakeAsync((async) {
        final (backends, api) = device(async, endpoints: const [hub]);
        read(async, api);
        expect(on(api), hub);
        unawaited(api.settings.save(device: 't1', endpoints: const [hub2])); // the hub got another address
        async.flushMicrotasks();
        read(async, api);
        expect(backends.at(hub2), ['GET /menu/revision']);
        expect(on(api), hub2, reason: 'the icon, and the change feed, stayed on an address nobody asks any more');
        expect(api.connection.value.levelWith(api.settings.endpoints), ConnectionLevel.usual);

        // and when the new address does not answer, that is an outage, whatever the old one once answered
        backends.down.add(hub2);
        read(async, api);
        expect(api.connection.value.isOnline, isFalse);
        api.dispose();
      });
    });

    test('an address taken off the list that was the only one answering shows the outage', () {
      fakeAsync((async) {
        final (backends, api) = device(async, endpoints: const [hub]);
        read(async, api);
        backends.down.add(hub2);
        unawaited(api.settings.save(device: 't1', endpoints: const [hub2]));
        async.flushMicrotasks();
        read(async, api);
        expect(api.connection.value.isOnline, isFalse, reason: 'green on an address that is not on the list');
        api.dispose();
      });
    });

    test('a hub that answers nothing any more is left at the first call that runs out', () {
      fakeAsync((async) {
        final (backends, api) = device(async);
        read(async, api);
        backends.deaf[hub] = {'*'};
        final slow = read(async, api);
        async.elapse(const Duration(seconds: 2));
        expect((slow(), on(api)), (true, hub2));
        backends.down.add(hub2);
        final lost = read(async, api);
        async.elapse(const Duration(seconds: 2));
        expect((lost(), api.connection.value.isOnline), (true, false)); // and an outage shows at once
        api.dispose();
      });
    });
  });

  group('a hub made the standby under the terminal', () {
    const step = {'op_id': 'a', 'order_id': 'o1', 'kind': 'add_line'};

    test('is left at the first step it refuses, although it answers what the screens read meanwhile', () {
      fakeAsync((async) {
        final (backends, api) = device(async);
        read(async, api);
        expect(on(api), hub);
        // The other hub took over: this one reads only now, and says so of every step.
        backends
          ..roles[hub] = 'replica'
          ..readsOnly.add(hub)
          ..slow[hub] = const Duration(milliseconds: 300);
        AppendResult? result;
        unawaited(api.appendOps('o1', [step]).then((r) => result = r));
        async.elapse(const Duration(milliseconds: 100));
        backends.slow.remove(hub);
        expect(read(async, api)(), isTrue); // a screen's read, which the standby answers while the step is out
        async.elapse(const Duration(milliseconds: 300));
        expect(result?.accepted, ['a'], reason: 'the hub that takes orders now took the step');
        expect(on(api), hub2, reason: 'stayed on a hub that only reads: every step is refused there first');

        use(async, api, 40);
        expect(on(api), hub2, reason: 'and it is not gone back to while it says it is the standby');
        unawaited(api.appendOps('o1', [step]));
        async.flushMicrotasks();
        expect(backends.at(hub).where((call) => call.startsWith('POST')), hasLength(1), reason: 'no step goes there');
        api.dispose();
      });
    });

    test('a hub that fails a step for a reason of its own, and answers the rest, is still not left', () {
      fakeAsync((async) {
        final (backends, api) = device(async);
        read(async, api);
        backends
          ..door[hub] =
              {'POST /orders/o1/ops': 503} // busy with that one, by its door's word: not "I only read"
          ..slow[hub] = const Duration(milliseconds: 300);
        AppendResult? result;
        unawaited(api.appendOps('o1', [step]).then((r) => result = r));
        async.elapse(const Duration(milliseconds: 100));
        backends.slow.remove(hub);
        expect(read(async, api)(), isTrue);
        async.elapse(const Duration(milliseconds: 300));
        expect(result?.accepted, ['a']);
        expect(on(api), hub, reason: 'one call it could not do moved the whole terminal');
        api.dispose();
      });
    });
  });

  group('sent once', () {
    final once = <String, Future<Object?> Function(PosApi api)>{
      'POST /orders/o1/bill': (api) => api.printBill('o1'),
      'POST /print/bill-sample': (api) => api.printBillSample('t', printer: null, header: const [], footer: const []),
      'POST /orders/ahead/prep/print': (api) => api.printPrep('2026-12-01'),
      'POST /orders/o1/pack-sheet': (api) => api.printPackSheet('o1'),
      'POST /orders/o1/bag-labels': (api) => api.printBagLabels('o1', 2),
      'POST /reports/day/print': (api) => api.printDay('t'),
      'POST /admin/menu/price-changes/print': (api) => api.printPriceChanges('t', 17),
      'POST /admin/menu/price-changes/17/back': (api) =>
          api.putPricesBack('t', 17, revision: 7, prices: const [PriceToKeep.size('WINGS:6pc', '9.95')]),
      'POST /admin/menu/prices-ahead': (api) => api.keepPricesAhead(
        't',
        day: '2027-01-01',
        prices: const [PriceToKeep.size('WINGS:6pc', '10.95')],
        revision: 7,
      ),
      'PUT /admin/menu/prices-ahead/3': (api) => api.changePricesAhead('t', 3, day: '2027-01-02'),
      'POST /admin/menu/prices-ahead/print': (api) => api.printPricesAhead('t', 3),
      'POST /admin/menu/prices-ahead/3/now': (api) =>
          api.endPricesNow('t', 3, revision: 7, prices: const [PriceToKeep.size('WINGS:6pc', '9.95')]),
      'POST /admin/menu/prices-ahead/3/start': (api) =>
          api.startPricesNow('t', 3, revision: 7, prices: const [PriceToKeep.size('WINGS:6pc', '10.95')]),
      'POST /admin/menu/prices-ahead/3/prices': (api) => api.addPricesAhead(
        't',
        3,
        day: '2027-01-01',
        prices: const [PriceToKeep.size('EGGROLL:regular', '5.45')],
        revision: 7,
      ),
      'POST /print/test': (api) => api.testPrint('front'),
      'POST /print/log/reprint': (api) => api.reprint('t', 'job1'),
      'POST /print/layouts/sample': (api) => api.printLayoutSample(
        't',
        profile: const LayoutProfile(id: 'ticket-default', name: 'Kitchen ticket', docType: 'ticket'),
      ),
      'POST /texts/with/7815550100': (api) => api.sendText('s1', '7815550100', body: 'Ready!', id: 'x1'),
      'POST /hub/texts/try': (api) => api.tryTexts('t', '7815550100'),
      'POST /shipday/send': (api) => api.shipdaySend('o1', staffId: 's1'),
    };

    for (final MapEntry(key: call, value: send) in once.entries) {
      test('$call the hub is slow to answer is not sent again to the standby', () {
        fakeAsync((async) {
          final (backends, api) = device(async);
          read(async, api);
          backends.deaf[hub] = {call}; // the hub has it, and the printer or the phone company takes its time
          Object? failed;
          var done = false;
          unawaited(send(api).then((_) => done = true, onError: (Object err) => failed = err));
          async.elapse(const Duration(minutes: 2));
          expect(backends.at(hub), contains(call));
          expect(backends.at(hub2), isNot(contains(call)), reason: 'printed or sent a second time');
          expect(done, isFalse);
          expect(failed, isA<ApiException>().having((e) => e.unsure, 'unsure', isTrue));
          expect(on(api), hub, reason: 'a slow printer is not a hub that is gone');
          api.dispose();
        });
      });
    }

    test('a bill whose connection was cut after it left is not sent again to the standby either', () {
      fakeAsync((async) {
        final (backends, api) = device(async);
        read(async, api);
        backends.cut[hub] = {'POST /orders/o1/bill'}; // the hub restarted with the bill in hand
        Object? failed;
        unawaited(api.printBill('o1').then((_) {}, onError: (Object err) => failed = err));
        async.flushMicrotasks();
        expect(backends.at(hub2), isNot(contains('POST /orders/o1/bill')));
        expect(failed, isA<ApiException>().having((e) => e.unsure, 'unsure', isTrue));
        // (words for the staff, on a screen that has none of its own for it; the address is the cause)
        expect((failed! as ApiException).message, 'The hub took too long to answer');
        expect('${(failed! as ApiException).cause}', contains(hub));
        expect(
          tookTooLong(failed! as ApiException, may: 'The bill may still have printed', again: 'printing'),
          'The hub took too long to answer. The bill may still have printed: look before printing again.',
        );
        api.dispose();
      });
    });

    test('a call nothing answered at all is not one that may have gone through', () {
      fakeAsync((async) {
        final (backends, api) = device(async);
        backends.down.addAll([hub, hub2]);
        Object? failed;
        unawaited(api.printBill('o1').then((_) {}, onError: (Object err) => failed = err));
        async.flushMicrotasks();
        expect(failed, isA<ApiException>().having((e) => e.unsure, 'unsure', isFalse));
        expect(tookTooLong(failed! as ApiException, may: 'x', again: 'y'), isNull);
        api.dispose();
      });
    });

    test('with no hub at the address at all, a bill still prints through the standby', () {
      fakeAsync((async) {
        final (backends, api) = device(async);
        backends.down.add(hub); // refused: nothing reached it, so nothing can have printed there
        String? printed;
        unawaited(api.printBill('o1').then((bill) => printed = bill.at));
        async.flushMicrotasks();
        expect(printed, 'Front');
        expect(backends.at(hub2), ['POST /orders/o1/bill']);
        api.dispose();
      });
    });

    test('a hub that is switched off, as a Mac or an iPad says it, still lets a bill print through the standby', () {
      fakeAsync((async) {
        final (backends, api) = device(async);
        backends.fails[hub] = http.ClientException(
          'SocketException: Host is down (OS Error: Host is down, errno = 64), address = hub, port = 8000',
        );
        String? printed;
        Object? failed;
        unawaited(api.printBill('o1').then((bill) => printed = bill.at, onError: (Object err) => failed = err));
        async.flushMicrotasks();
        expect(failed, isNull, reason: 'taken for a hub that has the bill and is slow with it');
        expect(printed, 'Front');
        expect(backends.at(hub2), ['POST /orders/o1/bill']);
        api.dispose();
      });
    });

    test('what the device says of a call tells whether it can have reached a hub at all', () {
      SocketException socket(String words, int number) =>
          SocketException(words, osError: OSError(words, number), port: 8000);
      // By its words, on any device.
      for (final words in [
        'Connection refused',
        'Host is down',
        'No route to host',
        'Network is unreachable',
        'Network is down',
        'Failed host lookup: \'hub\'',
      ]) {
        expect(PosApi.neverReached(http.ClientException('SocketException: $words')), isTrue, reason: words);
      }
      // By the system's number, whatever words came with it: Apple's numbers on a Mac, an iPad, an iPhone ...
      for (final number in [50, 51, 61, 64, 65]) {
        expect(PosApi.neverReached(socket('?', number), apple: true), isTrue, reason: 'Apple $number');
        expect(PosApi.neverReached(socket('?', number), apple: false), isFalse, reason: 'not Linux\'s $number');
      }
      // ... and Linux's on the Android tablet.
      for (final number in [100, 101, 111, 112, 113]) {
        expect(PosApi.neverReached(socket('?', number), apple: false), isTrue, reason: 'Linux $number');
        expect(PosApi.neverReached(socket('?', number), apple: true), isFalse, reason: 'not Apple\'s $number');
      }
      // What may have come after the hub read the call is not "never reached".
      for (final Object after in [
        TimeoutException('no answer in time'),
        http.ClientException('Connection closed before full header was received'),
        socket('Connection reset by peer', 54),
        socket('Connection reset by peer', 104),
        socket('Broken pipe', 32),
      ]) {
        expect(PosApi.neverReached(after, apple: true), isFalse, reason: '$after');
        expect(PosApi.neverReached(after, apple: false), isFalse, reason: '$after');
      }
    });

    for (final status in [502, 504]) {
      test('a bill the hub\'s door answers $status for is not sent again to the standby', () {
        fakeAsync((async) {
          final (backends, api) = device(async);
          read(async, api);
          // The door in front of the hub passed the bill on, and the hub said nothing back (in time, or at
          // all): the printer may be at it.
          backends.door[hub] = {'POST /orders/o1/bill': status};
          Object? failed;
          var done = false;
          unawaited(api.printBill('o1').then((_) => done = true, onError: (Object err) => failed = err));
          async.flushMicrotasks();
          expect(backends.at(hub2), isNot(contains('POST /orders/o1/bill')), reason: 'printed a second time');
          expect(done, isFalse);
          expect(failed, isA<ApiException>().having((e) => e.unsure, 'unsure', isTrue));
          expect(
            tookTooLong(failed! as ApiException, may: 'The bill may still have printed', again: 'printing'),
            'The hub took too long to answer. The bill may still have printed: look before printing again.',
          );
          api.dispose();
        });
      });
    }

    for (final status in [500, 503]) {
      test('a bill the hub fails with $status, by its own word, still prints through the standby', () {
        fakeAsync((async) {
          final (backends, api) = device(async);
          read(async, api);
          backends.door[hub] = {'POST /orders/o1/bill': status};
          String? printed;
          unawaited(api.printBill('o1').then((bill) => printed = bill.at));
          async.flushMicrotasks();
          expect(printed, 'Front');
          expect(backends.at(hub2), ['POST /orders/o1/bill']);
          api.dispose();
        });
      });
    }

    test('what is read is still answered by the standby when the hub\'s door answers 502 or 504', () {
      fakeAsync((async) {
        final (backends, api) = device(async);
        backends.door[hub] = {'GET /menu/revision': 504};
        expect(read(async, api)(), isTrue);
        expect(backends.at(hub2), ['GET /menu/revision']);
        api.dispose();
      });
    });

    test('a step with an id of its own still goes to the standby when the hub is slow', () {
      fakeAsync((async) {
        final (backends, api) = device(async);
        read(async, api);
        backends.deaf[hub] = {'*'};
        AppendResult? result;
        unawaited(
          api
              .appendOps('o1', [
                {'op_id': 'a', 'order_id': 'o1', 'kind': 'add_line'},
              ])
              .then((r) => result = r),
        );
        // Steps are waited for longer than a read since the shift test of 2026-12-25 (a big check, a slow
        // road: [PosTransport.stepsTimeout]), so with nothing else asked the hub has that long to answer.
        async.elapse(const Duration(seconds: 2));
        expect(result, isNull);
        async.elapse(PosTransport.stepsTimeout - const Duration(seconds: 2));
        expect(result?.accepted, ['a']); // a hub that sees the same id twice takes it once
        expect(backends.at(hub2), ['POST /orders/o1/ops']);
        api.dispose();
      });
    });

    test('and goes there as soon as a read has found the hub silent, without waiting its own time out', () {
      fakeAsync((async) {
        final (backends, api) = device(async);
        read(async, api);
        backends.deaf[hub] = {'*'};
        AppendResult? result;
        unawaited(
          api
              .appendOps('o1', [
                {'op_id': 'a', 'order_id': 'o1', 'kind': 'add_line'},
              ])
              .then((r) => result = r),
        );
        async.elapse(const Duration(seconds: 1));
        final found = read(async, api); // a screen reads something, as screens do all the time
        async.elapse(const Duration(seconds: 2));
        expect((found(), on(api)), (true, hub2));
        expect(result?.accepted, ['a'], reason: '3 seconds in, not ${PosTransport.stepsTimeout.inSeconds}');
        expect(backends.at(hub2), ['GET /menu/revision', 'POST /orders/o1/ops']);
        api.dispose();
      });
    });
  });
}
