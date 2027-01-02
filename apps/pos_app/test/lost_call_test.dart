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
import 'package:pos_app/menu.dart' show Standing;
import 'package:pos_app/outbox.dart';
import 'package:pos_app/printers.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/settings.dart';

import 'copies.dart' show Copies;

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

  /// What a hub says to a read, by its path. Every other read is answered `{"status": "ok"}`.
  final says = <String, Object>{};

  /// What goes on while one kind of call (`GET /health`) is out.
  final meanwhile = <String, Future<void> Function()>{};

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
    await meanwhile[what]?.call();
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
    Object? answer = what == 'GET /reports/sales' ? {'span': <String, Object>{}} : {'status': 'ok'};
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
    if (request.method == 'GET') answer = says[request.url.path] ?? answer;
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

/// Copies that take their time to be read, as files do: [meanwhile] goes on in it.
class _OffTheDisk extends Copies {
  Future<void> Function()? meanwhile;

  @override
  Future<Map<String, dynamic>?> get(String name) async {
    await meanwhile?.call();
    return super.get(name);
  }
}

/// A screen whose time a test moves by hand: the transport's clock goes with it.
Screen timed(FakeAsync async, Road road, {List<String> endpoints = const [hub]}) {
  final start = DateTime.utc(2026, 12, 25, 18);
  return Screen(road, endpoints: endpoints, clock: () => start.add(async.elapsed));
}

/// What the screen that made [call] is told.
Future<ApiException> told(Future<Object?> call) async {
  try {
    await call;
  } on ApiException catch (err) {
    return err;
  }
  fail('the call was answered');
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
        isA<ApiException>()
            .having((e) => e.faulted, 'faulted', isTrue)
            .having((e) => e.status, 'status', null)
            // (whoever read "The hub is not answering" went to look at a hub that works)
            .having((e) => e.message, 'message', 'Something went wrong on the hub'),
      );
      expect(road.calls('GET /health'), 2, reason: 'asked once whether it is there');
      for (var again = 0; again < 5; again++) {
        await expectLater(screen.api.listOrders(), throwsA(isA<ApiException>()));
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

  // On slow Wi-Fi a save the hub had taken, whose answer alone was lost, was said to have come to nothing ("The
  // hub is not answering: nothing was saved"), and whoever read that looked for the fault in the wrong place.
  group('a call that changes something', () {
    void maybe(ApiException err) {
      expect((err.unsure, err.again), (true, true), reason: 'it may be done, and sent again it is done once');
      expect((err.status, err.message), (null, hubTookTooLong));
    }

    void never(ApiException err) {
      expect((err.unsure, err.again), (false, false));
      expect((err.status, err.message), (null, hubAway));
    }

    final changes = <String, Future<Object?> Function(PosApi api)>{
      'a dish that is sold out': (api) => api.set86('GTC', Standing.stays, by: 'Amy'),
      'a note about a customer': (api) => api.saveCustomerNote('781-555-0142', 'Side door', by: 'Amy'),
      'a phone that rings no more': (api) => api.unregisterPush('tok'),
    };
    for (final MapEntry(key: what, value: change) in changes.entries) {
      test('($what) whose connection was cut may be done all the same', () async {
        final road = Road();
        final screen = Screen(road);
        await screen.api.health();
        road.next[hub] = ['cut'];
        maybe(await told(change(screen.api)));
        expect(screen.away, isFalse, reason: 'one lost call is no outage, as before');
        screen.api.dispose();
      });

      test('($what) that never reached the hub is not done', () async {
        final road = Road();
        final screen = Screen(road);
        await screen.api.health();
        road.next[hub] = ['refused'];
        never(await told(change(screen.api)));
        screen.api.dispose();
      });
    }

    final change = changes.values.first;

    test('and runs out of time may be done all the same, and the bar goes on saying what it says of any call', () {
      fakeAsync((async) {
        final road = Road();
        final screen = timed(async, road);
        Ended(screen.api.health());
        async.flushMicrotasks();
        road.rest[hub] = 'silent';
        final answers = <ApiException>[];
        for (var time = 0; time < 2; time++) {
          told(change(screen.api)).then(answers.add);
          async.elapse(two);
        }
        answers.forEach(maybe);
        expect(answers, hasLength(2));
        expect(screen.api.connection.value.error, hubAway, reason: 'two in a row are an outage');
        screen.api.dispose();
      });
    });

    test('in an outage that is known is not done: there is no hub that could have it', () {
      fakeAsync((async) {
        final road = Road()..rest[hub] = 'silent';
        final screen = timed(async, road);
        Ended(screen.api.health());
        async.elapse(two);
        expect(screen.away, isTrue);
        ApiException? answer;
        told(change(screen.api)).then((err) => answer = err);
        async.elapse(two);
        never(answer!);
        screen.api.dispose();
      });
    });

    test('is unlike a read, which changes nothing and is only not answered', () async {
      final road = Road();
      final screen = Screen(road);
      await screen.api.health();
      road.next[hub] = ['cut'];
      never(await told(screen.api.listOrders()));
      screen.api.dispose();
    });

    test(
      'and that something else than the hub answered (a page) is not done; behind its door (502) it may be',
      () async {
        for (final (fate, says) in [('page', never), ('502', maybe)]) {
          final road = Road();
          final screen = Screen(road);
          await screen.api.health();
          road.next[hub] = [fate];
          says(await told(change(screen.api)));
          screen.api.dispose();
        }
      },
    );

    test('with two hubs: it may be done where one of them may have it, whatever the other says', () async {
      for (final (first, second, says) in [
        ('cut', 'refused', maybe),
        ('refused', 'cut', maybe),
        ('refused', 'refused', never),
      ]) {
        final road = Road();
        final screen = Screen(road, endpoints: const [hub, hub2]);
        await screen.api.health();
        road.next[hub] = [first];
        road.next[hub2] = [second];
        says(await told(change(screen.api)));
        screen.api.dispose();
      }
      // the second is there and fails on it, by its own word: the first may have it for all that
      final road = Road();
      final screen = Screen(road, endpoints: const [hub, hub2]);
      await screen.api.health();
      road.next[hub] = ['cut'];
      road.next[hub2] = ['500'];
      final err = await told(change(screen.api));
      expect((err.faulted, err.unsure, err.again), (true, true, true));
      screen.api.dispose();
    });

    test('and the hub failed on is not done, and it is told so as before', () async {
      final road = Road();
      final screen = Screen(road);
      await screen.api.health();
      road.next[hub] = ['500'];
      final err = await told(change(screen.api));
      expect((err.faulted, err.unsure, err.message), (true, false, hubFailed));
      screen.api.dispose();
    });

    test('and is sent once (a print) is not one to send again', () async {
      final road = Road();
      final screen = Screen(road);
      await screen.api.health();
      road.next[hub] = ['cut'];
      final err = await told(screen.api.printBill('a1'));
      expect((err.unsure, err.again), (true, false));
      screen.api.dispose();
    });
  });

  // What was lost is asked for again by itself, and what a hub answered is not (docs/which-backend.md): whoever asked
  // is told which it was, and hands it on to the place that was not filled (`Unread.lost`).
  group('whoever asked is told whether the answer was lost on its way', () {
    final asks = <(String, String, Future<Object?> Function(PosApi api))>[
      ('a list', 'GET /orders', (api) => api.listOrders()),
      // (these are sent once: no other address is asked, and they are told so too)
      ('the picture of a text', 'GET /texts/picture/t1/0', (api) => api.textPicture('s3', 't1', 0)),
      ("a PDF's page in a text", 'GET /texts/picture/t1/0', (api) => api.textFile('s3', 't1', 0, as: 'page')),
      ('what a file of a text is', 'GET /texts/card/t1/0', (api) => api.textCard('s3', 't1', 0)),
      ('what a link leads to', 'GET /texts/link/t1/0', (api) => api.textLink('s3', 't1', 0)),
      ("a link's picture", 'GET /texts/link/t1/0/image', (api) => api.textLinkImage('s3', 't1', 0)),
      ('the picture taken with a step', 'GET /events/photos/p1', (api) => api.eventPhoto('tok', 'p1')),
    ];
    for (final (what, call, ask) in asks) {
      test(what, () async {
        final road = Road();
        final screen = Screen(road);
        for (final (fate, was, name) in const [
          ('cut', true, 'one that was cut'),
          ('502', true, 'one that the door answered in the place of a hub'),
          ('500', false, 'one that the hub failed on'),
        ]) {
          await screen.api.health();
          road.of[call] = fate;
          expect((await told(ask(screen.api))).away, was, reason: name);
        }
        screen.api.dispose();
      });
    }
  });

  // What a device keeps a copy of (the floor, the waitlist, the book, the menu, the quote times) was read from the copy
  // after one lost answer, though the hub was there. The copy passed for what the hub says now: the table that was
  // booked a moment ago stood on no screen for half a minute, and nothing said so.
  group('a read this device keeps a copy of', () {
    const path = '/settings/seats';

    /// A screen on its hub, which says since a moment ago that no table has seats. The copy still says that they have.
    Future<(Road, Screen)> moved({bool copy = true}) async {
      final folder = await Directory.systemTemp.createTemp('pos_lost_read');
      addTearDown(() => folder.delete(recursive: true));
      final cache = await ReadCache.open(folder);
      addTearDown(cache.settled); // (what it still writes is written before the folder goes)
      if (copy) await cache.put('seats', {'enabled': true});
      final road = Road()..says[path] = {'enabled': false};
      final screen = Screen(road, cache: cache);
      addTearDown(screen.api.dispose);
      await screen.api.health();
      return (road, screen);
    }

    test('is asked for again at once where its answer was lost: the hub is there', () async {
      final (road, screen) = await moved();
      road.next[hub] = ['cut'];
      expect(await screen.api.seatsSetting(), isFalse, reason: 'what the hub says, not what the copy says');
      expect(screen.api.whyCopied('seats'), isNull);
      expect(road.calls('GET $path'), 2);
      expect(screen.turns, 0, reason: 'and it was no outage');
    });

    test('is read from the copy where the answer is lost a second time: that is an outage', () async {
      final (road, screen) = await moved();
      road.rest[hub] = 'cut';
      expect(await screen.api.seatsSetting(), isTrue);
      expect(screen.api.whyCopied('seats')?.away, isTrue, reason: 'and whoever asked can see that it is the copy');
      expect(road.calls('GET $path'), 2, reason: 'and not for ever');
      expect(screen.away, isTrue);
      expect(await screen.api.seatsSetting(), isTrue, reason: 'and from then on at once');
      expect(screen.api.whyCopied('seats')?.message, hubAway);
    });

    test('and where it is lost twice though the hub answers everything else', () async {
      final (road, screen) = await moved();
      road
        ..of['GET $path'] = 'cut'
        ..meanwhile['GET $path'] = () async {
          await screen.api.health();
          if (road.calls('GET $path') > 5) road.of.remove('GET $path'); // (one that asks for ever comes to an end)
        };
      expect(await screen.api.seatsSetting(), isTrue);
      expect(screen.api.whyCopied('seats')?.away, isTrue);
      expect(road.calls('GET $path'), 2, reason: 'no more than once more');
      expect(screen.away, isFalse);

      road.of.clear();
      expect(await screen.api.seatsSetting(), isFalse);
      expect(screen.api.whyCopied('seats'), isNull);
    });

    test('is read from the copy at once where nothing listens at the hub, or the hub fails on it', () async {
      final (road, screen) = await moved();
      road.of['GET $path'] = '500';
      expect(await screen.api.seatsSetting(), isTrue);
      expect(screen.api.whyCopied('seats')?.away, isFalse, reason: 'the hub is there');
      expect(road.calls('GET $path'), 1, reason: 'it would only fail on it again');
      expect(screen.away, isFalse);
      road.of['GET $path'] = 'refused';
      expect(await screen.api.seatsSetting(), isTrue);
      expect(screen.api.whyCopied('seats')?.away, isTrue);
      expect(road.calls('GET $path'), 2);
      expect(screen.away, isTrue);
    });

    // Found by random tapping on 2027-01-01: with the hub back nothing said any more why it had been away, and the dish
    // that was tapped in that very moment did not open.
    test('is asked of a hub that came back while the copy was read off the disk', () async {
      final road = Road()..says[path] = {'enabled': false};
      final copies = _OffTheDisk();
      await copies.put('seats', {'enabled': true});
      final screen = Screen(road, cache: copies);
      addTearDown(screen.api.dispose);
      road.rest[hub] = 'refused';
      await told(screen.api.health());
      expect(screen.away, isTrue);

      road.rest.clear();
      copies.meanwhile = screen.api.health;
      expect(await screen.api.seatsSetting(), isFalse, reason: 'what the hub says, not what the copy says');
      expect(screen.api.whyCopied('seats'), isNull);
      expect(road.calls('GET $path'), 1);
    });

    test('is lost for whoever asked where there is no copy: the screen says so, and asks again by itself', () async {
      final (road, screen) = await moved(copy: false);
      road.next[hub] = ['cut'];
      await expectLater(screen.api.seatsSetting(), throwsA(isA<ApiException>().having((e) => e.away, 'away', isTrue)));
      expect(road.calls('GET $path'), 1);
    });
  });

  // What a screen asks for once, as it comes up or after a save, it did without for good when that one answer was lost.
  group('what is asked for only once', () {
    const path = '/print/stations';

    Future<(Road, Screen)> asked() async {
      final road = Road()..says[path] = {'stations': <Object>[], 'missing': <Object>[]};
      final screen = Screen(road);
      addTearDown(screen.api.dispose);
      await screen.api.health();
      return (road, screen);
    }

    test('is asked for once more where its answer was lost, and no more than once', () async {
      final (road, screen) = await asked();
      expect(await screen.api.orOnceMore(screen.api.printStations), isA<StationList>());
      expect(road.calls('GET $path'), 1, reason: 'an answer is an answer');
      road.next[hub] = ['cut'];
      expect(await screen.api.orOnceMore(screen.api.printStations), isA<StationList>());
      expect(road.calls('GET $path'), 3);
      expect(screen.turns, 0);
      road.next[hub] = ['cut', 'cut'];
      await expectLater(screen.api.orOnceMore(screen.api.printStations), throwsA(isA<ApiException>()));
      expect(road.calls('GET $path'), 5);
    });

    for (final (what, fate) in const [('a hub failed on it', '500'), ('no hub is there', 'refused')]) {
      test('and not again where $what', () async {
        final (road, screen) = await asked();
        road.of['GET $path'] = fate;
        await expectLater(screen.api.orOnceMore(screen.api.printStations), throwsA(isA<ApiException>()));
        expect(road.calls('GET $path'), 1);
      });
    }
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

  // The reports are waited for a minute and a half, since the first reading of many days takes a hub some
  // seconds. A machine that is switched off says nothing at all, so a page of them showed its reading mark for
  // all of that before it said that no hub answers, while the bar had said so all along.
  group('a report asked for while no hub answers', () {
    Future<Object?> report(Screen screen) => screen.api.salesReport('tok-admin');

    test('says so after the usual wait, not after a minute and a half', () {
      fakeAsync((async) {
        final road = Road()..rest[hub] = 'silent';
        final screen = timed(async, road);
        Ended(screen.api.health());
        async.elapse(two);
        expect(screen.away, isTrue);
        final asked = Ended(report(screen));
        async.elapse(const Duration(milliseconds: 1900));
        expect(asked.how, isNull);
        async.elapse(const Duration(milliseconds: 200));
        expect(asked.how, 'failed');
        expect(road.calls('GET /reports/sales'), 0, reason: 'a hub that is not there is not given an hour\'s work');
        screen.api.dispose();
      });
    });

    test('is given all its time once a hub is there again', () {
      fakeAsync((async) {
        final road = Road()..rest[hub] = 'silent';
        final screen = timed(async, road);
        Ended(screen.api.health());
        async.elapse(two);
        road
          ..rest.clear()
          ..of['GET /reports/sales'] = 'silent';
        final asked = Ended(report(screen));
        async.elapse(const Duration(seconds: 85));
        expect((asked.how, screen.away), (null, false));
        expect(road.calls('GET /reports/sales'), 1);
        async.elapse(const Duration(seconds: 10));
        expect(asked.how, 'failed');
        screen.api.dispose();
      });
    });

    test('that was out when its hub lost its power is given up on once no hub has answered for 10 seconds', () {
      fakeAsync((async) {
        final road = Road()..of['GET /reports/sales'] = 'silent';
        final screen = timed(async, road);
        Ended(screen.api.health());
        async.flushMicrotasks();
        final asked = Ended(report(screen));
        async.elapse(const Duration(seconds: 5));
        road.rest[hub] = 'silent';
        Ended(screen.api.health());
        async.elapse(two);
        Ended(screen.api.health());
        async.elapse(two);
        expect((asked.how, screen.away), (null, true));
        async.elapse(const Duration(seconds: 9));
        expect(asked.how, isNull);
        async.elapse(const Duration(seconds: 2));
        expect(asked.how, 'failed', reason: 'before, a minute and a half after it was asked');
        screen.api.dispose();
      });
    });

    test('is not given up on for a call or two that its hub misses while it adds up', () {
      fakeAsync((async) {
        final road = Road()..takes[hub] = const Duration(seconds: 20);
        final screen = timed(async, road);
        final asked = Ended(report(screen));
        Ended(screen.api.health());
        async.elapse(two);
        Ended(screen.api.health());
        async.elapse(two);
        expect(screen.away, isTrue, reason: 'two calls in a row that nothing answered in time');
        road.takes.clear();
        async.elapse(const Duration(seconds: 5));
        Ended(screen.api.health());
        async.elapse(const Duration(seconds: 12));
        expect((asked.how, screen.away), ('answered', false));
        screen.api.dispose();
      });
    });

    test('with a hub that answers it goes out at once, and nothing goes before it', () async {
      final road = Road();
      final screen = Screen(road);
      await screen.api.health();
      road.asked.clear();
      await report(screen);
      expect([for (final (_, what) in road.asked) what], ['GET /reports/sales']);
      screen.api.dispose();
    });

    test('goes to the backup that is found', () {
      fakeAsync((async) {
        final road = Road()
          ..rest[hub] = 'silent'
          ..rest[hub2] = 'silent';
        final screen = timed(async, road, endpoints: const [hub, hub2]);
        Ended(screen.api.health());
        async.elapse(two * 2);
        expect(screen.away, isTrue);
        road.rest.remove(hub2);
        Ended(report(screen));
        async.elapse(two * 2);
        expect(road.asked.where((call) => call.$2 == 'GET /reports/sales').map((call) => call.$1), [hub2]);
        screen.api.dispose();
      });
    });
  });

  // A PIN is waited for 6 seconds, a save of the menu 15, Shipday a minute. With the hub's machine switched off, and
  // the bar saying so, each press turned for all of that, and what is sent once ended with "It may be done all the
  // same".
  group('what is given longer than the usual wait, pressed while no hub answers,', () {
    for (final (what, call, ask) in <(String, String, Future<Object?> Function(PosApi api))>[
      ('a PIN', 'POST /signin', (api) => api.signIn(device: 't1', pin: '1111')),
      ("a manager's PIN", 'POST /approvals', (api) => api.approve(device: 't1', pin: '9999', orderId: 'o1')),
      ('a save of the menu', 'POST /admin/menu/changes', (api) => api.saveMenu('tok', const [], revision: 7)),
      ('a bill', 'POST /orders/o1/bill', (api) => api.printBill('o1')),
      ('a look at Shipday', 'POST /shipday/ask', (api) => api.shipdayAsk()),
    ]) {
      test('$what: fails after the usual wait, for certain, and was never sent', () {
        fakeAsync((async) {
          final road = Road()..rest[hub] = 'silent';
          final screen = timed(async, road);
          Ended(screen.api.health());
          async.elapse(two);
          expect(screen.away, isTrue);
          ApiException? failed;
          unawaited(ask(screen.api).then((_) {}, onError: (Object err) => failed = err as ApiException));
          async.elapse(two + const Duration(milliseconds: 100));
          expect((failed?.message, failed?.unsure), (hubAway, false));
          expect(road.calls(call), 0);
          screen.api.dispose();
        });
      });
    }

    test('goes out all the same once a hub is there again, though the bar has not turned yet', () {
      fakeAsync((async) {
        final road = Road()..rest[hub] = 'silent';
        final screen = timed(async, road);
        Ended(screen.api.health());
        async.elapse(two);
        road.rest.clear();
        Ended(screen.api.printBill('o1'));
        async.flushMicrotasks();
        expect([for (final (_, what) in road.asked) what], ['GET /health', 'GET /health', 'POST /orders/o1/bill']);
        screen.api.dispose();
      });
    });

    test('and with a hub that answers it goes out at once, and nothing goes before it', () async {
      final road = Road();
      final screen = Screen(road);
      await screen.api.health();
      road.asked.clear();
      await lost(screen.api.printBill('o1')).then((_) {}, onError: (_) {}); // (this hub's answer is no bill's)
      expect([for (final (_, what) in road.asked) what], ['POST /orders/o1/bill']);
      screen.api.dispose();
    });
  });

  // A picture of a text is given 20 seconds, a recorded call a minute and a video two: the hub fetches them first. With
  // the hub's machine switched off their places turned for all of that.
  group('what is fetched for a screen', () {
    final fetched = <(String, String, Future<Object?> Function(PosApi api))>[
      ('the picture of a text', 'GET /texts/picture/t1/0', (api) => api.textPicture('s3', 't1', 0)),
      ('a video in a text', 'GET /texts/picture/t1/0', (api) => api.textFile('s3', 't1', 0, as: 'video')),
      ('what a file is', 'GET /texts/card/t1/0', (api) => api.textCard('s3', 't1', 0)),
      ('what a link leads to', 'GET /texts/link/t1/0', (api) => api.textLink('s3', 't1', 0)),
      ("a link's picture", 'GET /texts/link/t1/0/image', (api) => api.textLinkImage('s3', 't1', 0)),
      ('a recorded call', 'GET /orders/o1/calls/c1/audio', (api) => api.callAudio('tok', 'o1', 'c1')),
      ('the picture taken with a step', 'GET /events/photos/p1', (api) => api.eventPhoto('tok', 'p1')),
    ];
    for (final (what, call, ask) in fetched) {
      test('$what is not asked for while no hub answers, and says so after the usual wait', () {
        fakeAsync((async) {
          final road = Road()..rest[hub] = 'silent';
          final screen = timed(async, road);
          Ended(screen.api.health());
          async.elapse(two);
          final asked = Ended(ask(screen.api));
          async.elapse(two + const Duration(milliseconds: 100));
          expect(asked.how, isNotNull);
          expect(road.calls(call), 0);
          screen.api.dispose();
        });
      });

      test('$what that was out when the hub lost its power is given up on 10 seconds later', () {
        fakeAsync((async) {
          final road = Road()..of[call] = 'silent';
          final screen = timed(async, road);
          Ended(screen.api.health());
          async.flushMicrotasks();
          final asked = Ended(ask(screen.api));
          async.elapse(const Duration(seconds: 1));
          road.rest[hub] = 'silent';
          Ended(screen.api.health());
          async.elapse(two);
          Ended(screen.api.health());
          async.elapse(two);
          expect((asked.how, screen.away), (null, true), reason: 'it is waited for a little longer');
          async.elapse(PosTransport.givenUpAfter + const Duration(milliseconds: 100));
          expect(asked.how, isNotNull);
          screen.api.dispose();
        });
      });
    }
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
