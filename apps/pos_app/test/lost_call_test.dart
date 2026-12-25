// One lost call is not an outage, and a slow answer is not a lost one (shift test of 2026-12-25, findings 5
// and 6; docs/outbox.md, "A lost call, a slow road").
//
// Until now a single call that nothing answered turned the bar to "the hub is not answering" and the next
// answer turned it back, so on patchy Wi-Fi the screen flipped at every lost call and about half of what was
// rung in was written down as taken offline. And the steps of a check were waited for as long as a read, 2
// seconds: on a road slower than that the hub took every send and the screen sent it again for ever.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/cache.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/settings.dart';

const hub = 'http://hub:8000', hub2 = 'http://hub2:8000';
const json = {'content-type': 'application/json'};

/// The road to the hubs, which a test can make lose calls, cut them, slow them down or turn them away.
class Road {
  /// What becomes of the next calls to an address, one each, and of every call after those (`ok` when not
  /// said): `ok` is answered; `cut` is lost on the way, at once; `silent` is taken and never answered;
  /// `refused` is turned away, nothing listens there; `500` is read by the hub, which fails on it; `502` is
  /// answered by the door in front of a hub that is not there, `stuck` by a hub whose order log takes no write
  /// just now (503 `not_written`), and `page` by something that is not the hub.
  final next = <String, List<String>>{};
  final rest = <String, String>{};

  /// What becomes of one kind of call (`GET /health`) whatever the address: said here, it goes first.
  final of = <String, String>{};

  /// How long an answer takes to come back from an address.
  final takes = <String, Duration>{};

  /// Every call that was sent: the address, and `GET /health`.
  final asked = <(String, String)>[];

  /// The steps each address took, each once by its id, and how many sends reached it.
  final taken = <String, List<String>>{};
  final sends = <String, int>{};

  /// Every step that was taken, as it came.
  final steps = <Map<String, dynamic>>[];

  int calls(String what) => asked.where((call) => call.$2 == what).length;

  http.Client get client => MockClient((request) async {
    final base = '${request.url.scheme}://${request.url.authority}';
    final what = '${request.method} ${request.url.path}';
    asked.add((base, what));
    final queue = next[base];
    final fate = of[what] ?? (queue != null && queue.isNotEmpty ? queue.removeAt(0) : rest[base] ?? 'ok');
    switch (fate) {
      case 'refused':
        throw const SocketException('Connection refused', osError: OSError('Connection refused', 111));
      case 'cut':
        throw http.ClientException('Connection closed before full header was received', request.url);
      case 'silent':
        return Completer<http.Response>().future;
      case '502':
        return http.Response('<html>Bad Gateway</html>', 502);
      case 'stuck':
        return http.Response(
          jsonEncode({
            'detail': {
              'error': 'not_written',
              'message': 'The hub cannot write this down just now. Try again in a moment.',
            },
          }),
          503,
          headers: json,
        );
      case 'page':
        return http.Response('<html>Sign in to the guest network</html>', 200, headers: {'content-type': 'text/html'});
    }
    // The hub has the call: what it does with it is done, however long the answer takes to come back.
    Object? answer = {'status': 'ok'};
    var status = 200;
    if (request.method == 'POST' && request.url.path.endsWith('/ops')) {
      sends[base] = (sends[base] ?? 0) + 1;
      final had = taken.putIfAbsent(base, () => []);
      final accepted = <String>[];
      if (fate != '500') {
        for (final op in (jsonDecode(request.body) as List).cast<Map<String, dynamic>>()) {
          final id = op['op_id'] as String;
          if (had.contains(id)) continue;
          had.add(id);
          steps.add(op);
          accepted.add(id);
        }
      }
      answer = {'accepted': accepted, 'cursor': had.length};
      status = 202;
    }
    if (request.url.path == '/orders') answer = {'orders': <Object>[]};
    final wait = takes[base];
    if (wait != null) await Future<void>.delayed(wait);
    if (fate == '500') return http.Response('Internal Server Error', 500);
    return http.Response(jsonEncode(answer), status, headers: json);
  });
}

/// A screen: its settings, its calls, and how often the top bar changed what it says of the hub.
class Screen {
  Screen(this.road, {List<String> endpoints = const [hub], DateTime Function()? clock, ReadCache? cache})
    : settings = Settings(device: 't1', endpoints: endpoints) {
    api = PosApi(settings, client: road.client, clock: clock, cache: cache);
    api.connection.addListener(() {
      final away = api.connection.value.error != null;
      if (away != _away) turns += 1;
      _away = away;
    });
  }

  final Road road;
  final Settings settings;
  late final PosApi api;
  var _away = false;

  /// How many times the bar went from fine to "not answering" or back.
  var turns = 0;

  bool get away => api.connection.value.error != null;

  Outbox outbox() => Outbox(api, settings, store: MemoryStore(), now: () => 1000);
}

/// A screen whose time a test moves by hand: the transport's clock goes with it.
Screen timed(FakeAsync async, Road road, {List<String> endpoints = const [hub]}) {
  final start = DateTime.utc(2026, 12, 25, 18);
  return Screen(road, endpoints: endpoints, clock: () => start.add(async.elapsed));
}

/// Whether [call] failed as a call nothing answered.
Future<bool> lost(Future<Object?> call) async {
  try {
    await call;
    return false;
  } on ApiException catch (err) {
    expect(err.status, isNull);
    expect(err.message, hubAway);
    return true;
  }
}

/// How [call] ended, inside a test whose time is moved by hand: null while it is still out.
class Ended {
  Ended(Future<Object?> call) {
    call.then((_) => how = 'answered', onError: (Object err) => how = err is ApiException ? 'failed' : '$err');
  }
  String? how;
}

const two = Duration(seconds: 2);

void main() {
  group('a lost call', () {
    test('between two that are answered is not said as an outage: the bar does not turn', () async {
      final road = Road();
      final screen = Screen(road);
      await screen.api.health();
      road.next[hub] = ['cut'];
      expect(await lost(screen.api.health()), isTrue, reason: 'the call itself failed, and its screen knows');
      expect(screen.away, isFalse);
      expect(screen.api.connection.value.isOnline, isTrue);
      await screen.api.health();
      expect(screen.turns, 0, reason: 'before, the bar went red and back');
      screen.api.dispose();
    });

    test('followed by another is: the bar says that the hub is not answering, and takes it back at the next '
        'answer', () async {
      final road = Road();
      final screen = Screen(road);
      await screen.api.health();
      road.next[hub] = ['cut', 'cut'];
      await lost(screen.api.health());
      expect(screen.away, isFalse);
      await lost(screen.api.health());
      expect(screen.api.connection.value.error, hubAway);
      expect(screen.api.connection.value.isOnline, isFalse);
      expect(screen.turns, 1);
      await screen.api.health();
      expect(screen.away, isFalse);
      expect(screen.turns, 2);
      screen.api.dispose();
    });

    test('is one however many calls were out with it: calls lost together count once', () async {
      final road = Road();
      final screen = Screen(road);
      await screen.api.health();
      road.next[hub] = ['cut', 'cut', 'cut'];
      await Future.wait([lost(screen.api.health()), lost(screen.api.health()), lost(screen.api.health())]);
      expect(screen.away, isFalse, reason: 'one moment without Wi-Fi, three calls in it');
      road.next[hub] = ['cut'];
      await lost(screen.api.health());
      expect(screen.away, isTrue);
      screen.api.dispose();
    });

    test('is forgotten at the next answer: every other call lost is never an outage', () async {
      final road = Road();
      final screen = Screen(road);
      await screen.api.health();
      for (var round = 0; round < 10; round++) {
        road.next[hub] = ['cut'];
        await lost(screen.api.health());
        await screen.api.health();
      }
      expect(screen.turns, 0);
      screen.api.dispose();
    });

    test('that ran out of time counts like one that was cut', () {
      fakeAsync((async) {
        final road = Road();
        final screen = timed(async, road);
        screen.api.health();
        async.flushMicrotasks();
        road.rest[hub] = 'silent';
        final first = Ended(screen.api.health());
        async.elapse(two);
        expect(first.how, 'failed', reason: 'after the 2 seconds a read is waited for, as before');
        expect(screen.away, isFalse);
        final second = Ended(screen.api.health());
        async.elapse(two);
        expect(second.how, 'failed');
        expect(screen.away, isTrue);
        screen.api.dispose();
      });
    });

    test('to a hub that turns it away outright is an outage at once: nothing listens there', () async {
      final road = Road();
      final screen = Screen(road);
      await screen.api.health();
      road.rest[hub] = 'refused';
      await lost(screen.api.health());
      expect(screen.api.connection.value.error, hubAway);
      expect(screen.turns, 1);
      screen.api.dispose();
    });

    for (final (what, fate) in [
      ('a door that answers 502 for it', '502'),
      ('a page that answers in its place', 'page'),
    ]) {
      test('is not what $what is: that hub is not there, and it is said at once', () async {
        final road = Road();
        final screen = Screen(road);
        await screen.api.health();
        road.rest[hub] = fate;
        await lost(screen.api.health());
        expect(screen.api.connection.value.error, hubAway);
        expect(screen.turns, 1);
        screen.api.dispose();
      });
    }

    test('on a screen that no hub has answered yet is said at once, as before', () async {
      final road = Road()..rest[hub] = 'cut';
      final screen = Screen(road);
      await lost(screen.api.health());
      expect(screen.api.connection.value.error, hubAway);
      // and once it is said, every failed call keeps it said
      await lost(screen.api.health());
      expect(screen.turns, 1);
      screen.api.dispose();
    });

    test('does not write down what is rung in next as taken offline', () async {
      final folder = await Directory.systemTemp.createTemp('pos_lost_call');
      addTearDown(() => folder.delete(recursive: true));
      final cache = await ReadCache.open(folder);
      await cache.put('menu:pos:en', {'categories': <Object>[]});
      expect(cache.hasMenu, isTrue, reason: 'this screen can take orders with no hub');
      final road = Road();
      final screen = Screen(road, cache: cache);
      final outbox = screen.outbox();
      await screen.api.health();
      road.next[hub] = ['cut'];
      await lost(screen.api.health());
      await outbox.add('a1', 'add_line', {'item': 'Hot tea'});
      await outbox.flush();
      expect((road.steps.single['data'] as Map)['offline'], isNull, reason: 'before, the kitchen ticket said "late"');
      // while through a real outage it is, as before: the kitchen ticket says "late"
      road.rest[hub] = 'cut';
      await lost(screen.api.health());
      await lost(screen.api.health());
      expect(screen.api.connection.value.capturing, isTrue);
      await outbox.add('a1', 'add_line', {'item': 'Egg roll'});
      expect((outbox.pendingOps.single['data'] as Map)['offline'], isTrue);
      await outbox.flush();
      outbox.dispose();
      screen.api.dispose();
    });
  });

  group('a hub that fails on one call', () {
    test('and answers its health is not away: the call fails, the bar stays, and the caller is told which it '
        'was', () async {
      final road = Road();
      final screen = Screen(road);
      await screen.api.health();
      road.of['GET /orders'] = '500';
      Object? err;
      try {
        await screen.api.listOrders();
      } on ApiException catch (caught) {
        err = caught;
      }
      expect(
        err,
        isA<ApiException>().having((e) => e.faulted, 'faulted', isTrue).having((e) => e.status, 'status', null),
      );
      expect(road.calls('GET /health'), 2, reason: 'asked once whether it is there');
      for (var again = 0; again < 5; again++) {
        await lost(screen.api.listOrders());
      }
      expect(screen.turns, 0, reason: 'five more, and the hub is still there');
      screen.api.dispose();
    });

    test('and does not answer its health is counted as a call nothing answered', () async {
      final road = Road();
      final screen = Screen(road);
      await screen.api.health();
      road.of['GET /orders'] = '500';
      road.of['GET /health'] = 'cut';
      Object? first;
      try {
        await screen.api.listOrders();
      } on ApiException catch (caught) {
        first = caught;
      }
      expect(first, isA<ApiException>().having((e) => e.faulted, 'faulted', isFalse));
      expect(screen.away, isFalse, reason: 'one call, counted once though two were sent for it');
      await lost(screen.api.listOrders());
      expect(screen.away, isTrue);
      screen.api.dispose();
    });
  });

  group('a hub that takes nothing down just now', () {
    const ops = 'POST /orders/a1/ops';

    test('is there: the bar stays, nothing is written down as offline, and what waits says why', () async {
      final folder = await Directory.systemTemp.createTemp('pos_stuck_log');
      addTearDown(() => folder.delete(recursive: true));
      final cache = await ReadCache.open(folder);
      await cache.put('menu:pos:en', {'categories': <Object>[]});
      final road = Road();
      final screen = Screen(road, cache: cache);
      final outbox = screen.outbox();
      await screen.api.health();
      road.of[ops] = 'stuck';
      await outbox.add('a1', 'add_line', {'item': 'Hot tea'});
      await outbox.flush();
      expect(screen.turns, 0, reason: 'what is read is answered: before, every try turned the bar');
      expect(outbox.holdup, 'The hub cannot write anything down just now.');
      expect(outbox.held, isEmpty, reason: 'it is no check\'s own trouble: none is set aside for it');
      await outbox.add('a1', 'add_line', {'item': 'Egg roll'});
      expect((outbox.pendingOps.last['data'] as Map)['offline'], isNull);
      // the hub takes steps again: all of it goes, each once, and nothing is said any more
      road.of.remove(ops);
      await outbox.flush();
      expect(outbox.pending, 0);
      expect(outbox.holdup, isNull);
      expect([for (final op in road.steps) (op['data'] as Map)['item']], ['Hot tea', 'Egg roll']);
      expect(screen.turns, 0);
      outbox.dispose();
      screen.api.dispose();
    });

    test('is asked again every 3 seconds by itself, for as long as it takes', () {
      fakeAsync((async) {
        final road = Road()..of[ops] = 'stuck';
        final screen = timed(async, road);
        final outbox = screen.outbox();
        screen.api.health();
        async.flushMicrotasks();
        outbox.add('a1', 'add_line', {'item': 'Hot tea'});
        async.elapse(const Duration(seconds: 31));
        expect(road.calls(ops), 11, reason: 'at once and every 3 seconds: a wait of a minute would keep a dish back');
        expect(screen.turns, 0);
        road.of.remove(ops);
        async.elapse(const Duration(seconds: 3));
        expect(outbox.pending, 0);
        outbox.dispose();
        screen.api.dispose();
      });
    });

    test('is no lost call: it answered, so the count of lost calls starts over', () async {
      final road = Road();
      final screen = Screen(road);
      await screen.api.health();
      road.next[hub] = ['cut'];
      await lost(screen.api.health());
      road.of[ops] = 'stuck';
      await expectLater(screen.api.appendOps('a1', const []), throwsA(isA<ApiException>()));
      road.next[hub] = ['cut'];
      await lost(screen.api.health());
      expect(screen.away, isFalse, reason: 'two calls lost, and an answer between them');
      screen.api.dispose();
    });

    test('with a backup that takes steps: they go there, as before', () async {
      final road = Road()..next[hub] = ['ok', 'stuck'];
      final screen = Screen(road, endpoints: const [hub, hub2]);
      final outbox = screen.outbox();
      await screen.api.health();
      await outbox.add('a1', 'add_line', {'item': 'Hot tea'});
      await outbox.flush();
      expect(outbox.pending, 0);
      expect(road.taken[hub2], hasLength(1));
      expect(screen.away, isFalse);
      outbox.dispose();
      screen.api.dispose();
    });
  });

  group('a slow road', () {
    test('steps that take 5 seconds to be answered are sent once, not again and again', () {
      fakeAsync((async) {
        final road = Road()..takes[hub] = const Duration(seconds: 5);
        final screen = timed(async, road);
        final outbox = screen.outbox();
        outbox.add('a1', 'add_line', {'item': 'Hot tea'});
        async.elapse(const Duration(seconds: 30));
        expect(outbox.pending, 0, reason: 'before, the hub took it and the screen never heard so');
        expect(road.sends[hub], 1, reason: 'before, sent every 5 seconds for as long as the road was slow');
        expect(road.taken[hub], hasLength(1));
        outbox.dispose();
        screen.api.dispose();
      });
    });

    test('a big check that takes 12 seconds goes in one send', () {
      fakeAsync((async) {
        final road = Road()..takes[hub] = const Duration(seconds: 12);
        final screen = timed(async, road);
        final outbox = screen.outbox();
        outbox.addAll('a1', [
          for (var n = 0; n < 300; n++) ('add_line', {'item': 'Dish $n', 'line_id': 'L$n'}),
        ]);
        async.elapse(const Duration(seconds: 13));
        expect(outbox.pending, 0);
        expect(road.sends[hub], 1);
        expect(road.taken[hub], hasLength(300));
        outbox.dispose();
        screen.api.dispose();
      });
    });

    test('an answer slower than the wait for steps is sent for again, and the hub takes each step once', () {
      fakeAsync((async) {
        final road = Road()..takes[hub] = PosTransport.stepsTimeout + const Duration(seconds: 5);
        final screen = timed(async, road);
        final outbox = screen.outbox();
        outbox.addAll('a1', [
          ('add_line', {'item': 'Hot tea'}),
          ('fire', <String, dynamic>{}),
        ]);
        async.elapse(const Duration(seconds: 60));
        expect(road.sends[hub], greaterThan(1));
        expect(road.taken[hub], hasLength(2), reason: 'a step is known by its id');
        expect(outbox.pending, 2, reason: 'nothing leaves the queue that no answer vouched for');
        road.takes.remove(hub);
        async.elapse(const Duration(seconds: 30));
        expect(outbox.pending, 0);
        expect(road.taken[hub], hasLength(2));
        outbox.dispose();
        screen.api.dispose();
      });
    });

    test('a tap on a hub that says nothing still waits 2 seconds and no longer, while steps are out', () {
      fakeAsync((async) {
        final road = Road();
        final screen = timed(async, road);
        final outbox = screen.outbox();
        screen.api.health();
        async.flushMicrotasks();
        road.rest[hub] = 'silent';
        outbox.add('a1', 'add_line', {'item': 'Hot tea'});
        async.flushMicrotasks();
        final read = Ended(screen.api.listOrders());
        async.elapse(two - const Duration(milliseconds: 1));
        expect(read.how, isNull);
        async.elapse(const Duration(milliseconds: 1));
        expect(read.how, 'failed', reason: 'the screen shows its saved copy now, as it did before');
        outbox.dispose();
        screen.api.dispose();
      });
    });

    test('steps that wait on a hub that says nothing go to the backup as soon as the screen has moved there', () {
      fakeAsync((async) {
        final road = Road()..rest[hub] = 'silent';
        final screen = timed(async, road, endpoints: const [hub, hub2]);
        final outbox = screen.outbox();
        outbox.add('a1', 'add_line', {'item': 'Hot tea'});
        async.flushMicrotasks();
        // a read finds the hub silent after its 2 seconds, and the backup answers it
        final read = Ended(screen.api.health());
        async.elapse(two);
        expect(read.how, 'answered');
        expect(screen.api.connection.value.endpoint, hub2);
        async.flushMicrotasks();
        expect(road.taken[hub2], hasLength(1), reason: 'not held on the silent hub for the rest of its long wait');
        expect(outbox.pending, 0);
        outbox.dispose();
        screen.api.dispose();
      });
    });

    test('on a road of 5 seconds the bar says once that the hub is not answering and stays so, while the '
        'steps go', () {
      fakeAsync((async) {
        final road = Road();
        final screen = timed(async, road);
        final outbox = screen.outbox();
        screen.api.health();
        async.flushMicrotasks();
        road.takes[hub] = const Duration(seconds: 5);
        // a minute of service: something is read every 4 seconds, a dish is rung in every 6
        for (var second = 0; second < 60; second++) {
          if (second % 4 == 0) Ended(screen.api.listOrders());
          if (second % 6 == 0) outbox.add('a1', 'add_line', {'item': 'Dish $second', 'line_id': 'L$second'});
          async.elapse(const Duration(seconds: 1));
        }
        async.elapse(const Duration(seconds: 20));
        expect(screen.away, isTrue, reason: 'no read is answered in time: the screens show their saved copies');
        expect(screen.turns, 1, reason: 'said once, not taken back at every step the road carries');
        expect(outbox.pending, 0, reason: 'and every step went all the same');
        expect(road.taken[hub], hasLength(10));
        // the road is mended: the first answer in time takes it back
        road.takes.remove(hub);
        screen.api.health();
        async.flushMicrotasks();
        expect(screen.away, isFalse);
        outbox.dispose();
        screen.api.dispose();
      });
    });
  });
}
