// What the outbox does with what a hub would not take (audit of 2026-11-29, 3.1; docs/outbox.md).
//
// Until now any answer under 500 threw the batch away: "sign in again", "too many requests", a proxy's 408
// and "your clock is ahead" each cost the orders and the cash payments a screen had taken. Now nothing leaves
// the queue except what a hub accepted, and what a hub said of the operation itself that it can never take:
// that is set aside on disk, where it can be looked at and sent again.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/status_bar.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

const base = 'http://hub1:8000';
const fiveMinutes = 5 * 60 * 1000;

/// A hub that takes operations as the real one does, and can be told what to answer instead.
class Hub {
  /// What it answers the next calls with, one each, before it goes back to taking them: null takes the call.
  final next = <http.Response? Function(List<Map<String, dynamic>> ops)>[];

  /// Every batch that reached it, as it came.
  final calls = <List<Map<String, dynamic>>>[];

  /// What it took, in the order it took it.
  final taken = <Map<String, dynamic>>[];
  final known = <String>{'create', 'add_line', 'fire', 'pay', 'close'};
  var up = true;

  /// How far this hub's clock is from the device's, and whether it says the time with its answers.
  var aheadMs = 0;
  var most = 2000;

  int get now => DateTime.now().millisecondsSinceEpoch + aheadMs;
  Map<String, String> get _date => {'date': HttpDate.format(DateTime.fromMillisecondsSinceEpoch(now))};

  http.Response _say(int status, Object? detail) =>
      http.Response(jsonEncode({'detail': detail}), status, headers: {..._date, 'content-type': 'application/json'});

  http.Client client() => MockClient((request) async {
    if (!up) throw http.ClientException('connection refused', request.url);
    if (request.method != 'POST') return http.Response('{}', 200, headers: _date);
    final ops = (jsonDecode(request.body) as List).cast<Map<String, dynamic>>();
    calls.add(ops);
    if (next.isNotEmpty) {
      final said = next.removeAt(0)(ops);
      if (said != null) return said;
    }
    if (ops.length > most) return _say(413, {'error': 'too_many', 'most': most});
    for (final op in ops) {
      if (!known.contains(op['kind'])) return _say(422, {'error': 'unknown_kind', 'op_id': op['op_id']});
      final wall = int.parse((op['hlc'] as String).split('-').first);
      if (wall > now + fiveMinutes) return _say(422, {'error': 'clock_drift', 'op_id': op['op_id']});
    }
    final accepted = <String>[];
    for (final op in ops) {
      if (taken.every((t) => t['op_id'] != op['op_id'])) {
        taken.add(op);
        accepted.add(op['op_id'] as String);
      }
    }
    return http.Response(jsonEncode({'accepted': accepted, 'cursor': taken.length}), 202, headers: _date);
  });

  http.Response Function(List<Map<String, dynamic>>) says(int status, [Object? detail]) =>
      (_) => detail == null ? http.Response('<html>not the hub</html>', status, headers: _date) : _say(status, detail);

  List<String> get kinds => [for (final op in taken) op['kind'] as String];
}

class Bench {
  Bench(this.settings, this.api, this.hub, this.store, this.aside);
  final Settings settings;
  final PosApi api;
  final Hub hub;
  final QueueStore store;
  final QueueStore aside;

  /// An outbox as the app builds one (main.dart): the two files, and nothing said about the clock.
  Outbox outbox() => Outbox(api, settings, store: store, aside: aside);
}

Future<Bench> bench({QueueStore? store, QueueStore? aside}) async {
  SharedPreferences.setMockInitialValues({});
  final settings = Settings(device: 't1', endpoints: const [base], prefs: await SharedPreferences.getInstance());
  final hub = Hub();
  final api = PosApi(settings, client: hub.client(), timeout: const Duration(milliseconds: 200));
  return Bench(settings, api, hub, store ?? MemoryStore(), aside ?? MemoryStore());
}

/// Lets everything happen that needs no time to pass: a pretend hub's answers, a store's writes in memory.
Future<void> settle() async {
  for (var turn = 0; turn < 20; turn++) {
    await Future<void>.delayed(Duration.zero);
  }
}

int wallOf(Map<String, dynamic> op) => int.parse((op['hlc'] as String).split('-').first);

/// The app bar's status icon, and the card a tap on it opens.
Future<void> openStatus(WidgetTester tester, Bench b, Outbox outbox) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        appBar: AppBar(
          actions: [StatusIcon(api: b.api, outbox: outbox)],
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('status')));
  await tester.pumpAndSettle();
}

/// What a row of the status card says under its title.
String under(WidgetTester tester, String key) =>
    (tester.widget<ListTile>(find.byKey(ValueKey(key))).subtitle! as Text).data!;

void main() {
  test('an outbox as the app builds it stamps by the hub\'s clock once the hub has said the time', () async {
    final b = await bench();
    b.hub.aheadMs = -20 * 60 * 1000; // this device's clock is twenty minutes ahead of the hub's
    final outbox = b.outbox();
    await b.api.health(); // any answer says the time
    await outbox.add('o1', 'create');
    await outbox.flush();
    expect(outbox.pending, 0);
    expect((wallOf(b.hub.taken.single) - b.hub.now).abs(), lessThan(5000), reason: 'stamped by the hub\'s clock');
  });

  for (final (status, why) in [(401, 'sign in'), (403, null), (404, null), (408, null), (409, null), (429, null)]) {
    test('nothing is thrown away when a hub answers $status', () async {
      final b = await bench();
      final outbox = b.outbox();
      final answer = status == 401
          ? b.hub.says(401, {'error': 'signed_out', 'message': 'Sign in again.'})
          : b.hub.says(status);
      b.hub.next.add(answer);
      await outbox.add('o1', 'create', {'table': 4});
      await outbox.addAll('o1', [
        ('add_line', {'line_id': 'L1'}),
        ('pay', {'amount': '12.00', 'method': 'cash'}),
      ]);
      await outbox.add('o2', 'create');
      await outbox.flush();
      expect(outbox.pending, 4, reason: 'the hub said nothing of the operations: they wait');
      expect(outbox.setAside, isEmpty);
      expect(outbox.lastRefusal, isNull, reason: 'nothing was refused');
      expect(outbox.holdup, isNotNull);
      if (why != null) expect(outbox.holdup!.toLowerCase(), contains(why));
      // and they go, in order, once the hub takes them
      await outbox.flush();
      expect(outbox.pending, 0);
      expect(outbox.holdup, isNull);
      expect(b.hub.kinds, ['create', 'add_line', 'pay', 'create']);
      outbox.dispose();
    });
  }

  test('what waits for a hub that turned it away is asked again by itself, less and less often', () {
    fakeAsync((async) {
      late Bench b;
      bench().then((made) => b = made);
      async.flushMicrotasks();
      final outbox = b.outbox();
      for (var i = 0; i < 6; i++) {
        b.hub.next.add(b.hub.says(429));
      }
      outbox.add('o1', 'create');
      async.flushMicrotasks();
      expect(b.hub.calls, hasLength(1));
      async.elapse(const Duration(seconds: 6));
      expect(b.hub.calls, hasLength(2), reason: 'asked again within a few seconds');
      async.elapse(const Duration(minutes: 5));
      expect(outbox.pending, 0, reason: 'and it went once the hub took it');
      expect(b.hub.calls.length, lessThan(9), reason: 'not every three seconds for five minutes');
      outbox.dispose();
    });
  });

  test('operations stamped ahead of the hub\'s clock are stamped again, kept in order, and go through', () async {
    final dir = await Directory.systemTemp.createTemp('pos_outbox');
    addTearDown(() => dir.delete(recursive: true));
    JournalStore journal() => JournalStore(File('${dir.path}/outbox.log'), id: Outbox.idField);
    final b = await bench(store: journal());
    b.hub.aheadMs = -24 * 60 * 60 * 1000; // the device's clock is a day ahead: its battery went, somebody set it
    b.hub.up = false; // and it took an evening's orders with no hub at all, so nothing told it the time
    final outbox = b.outbox();
    await outbox.add('o1', 'create', {'table': 4});
    await outbox.addAll('o1', [
      ('add_line', {'line_id': 'L1'}),
      ('fire', {'course': '*'}),
    ]);
    await outbox.add('o2', 'create');
    await outbox.add('o1', 'pay', {'amount': '12.00', 'method': 'cash'});
    final ids = [for (final op in outbox.pendingOps) op['op_id']];
    final stampedAhead = wallOf(outbox.pendingOps.first);
    expect(stampedAhead, greaterThan(b.hub.now + fiveMinutes));

    b.hub.up = true;
    b.hub.next.add((_) => null); // the first batch is judged as the hub judges it: too far ahead
    b.hub.next.add((_) {
      b.hub.up = false; // and the hub is gone again before the second try
      throw http.ClientException('connection refused');
    });
    await outbox.flush();
    expect(outbox.pending, 5, reason: 'nothing was thrown away');
    expect([for (final op in outbox.pendingOps) op['op_id']], ids, reason: 'the same operations, in the same order');
    final stamps = [for (final op in outbox.pendingOps) op['hlc'] as String];
    expect(stamps, [...stamps]..sort(), reason: 'still stamped in the order they were taken');
    expect(wallOf(outbox.pendingOps.last), lessThan(b.hub.now + fiveMinutes), reason: 'by the hub\'s clock now');
    // what is on disk is what is in the queue: a restart sends the stamps the hub will take
    expect(await journal().load(), outbox.pendingOps);

    b.hub.up = true;
    await outbox.flush();
    expect(outbox.pending, 0);
    expect(outbox.setAside, isEmpty);
    expect([for (final op in b.hub.taken) op['op_id']], ids, reason: 'in the order they were rung in');
    // and what is rung in next is stamped after all of it, by the hub's clock
    await outbox.add('o1', 'close');
    await outbox.flush();
    expect(b.hub.taken.last['kind'], 'close');
    expect((b.hub.taken.last['hlc'] as String).compareTo(stamps.last), greaterThan(0));
    expect(wallOf(b.hub.taken.last), lessThan(b.hub.now + fiveMinutes));
    outbox.dispose();
  });

  test(
    'a hub that still finds the stamps ahead after they were stamped again is asked later: nothing is set aside',
    () {
      fakeAsync((async) {
        late Bench b;
        bench().then((made) => b = made);
        async.flushMicrotasks();
        final outbox = b.outbox();
        outbox.add('o1', 'create');
        outbox.add('o1', 'pay', {'amount': '12.00', 'method': 'cash'});
        // a hub whose answers say no time (a proxy in between took the header out), so stamping again
        // by its clock changes nothing, twice
        http.Response drift(List<Map<String, dynamic>> ops) => http.Response(
          jsonEncode({
            'detail': {'error': 'clock_drift', 'op_id': ops.first['op_id']},
          }),
          422,
        );
        b.hub.next.addAll([drift, drift, drift]);
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 1));
        expect(outbox.pending, 2, reason: 'a clock that is wrong is no fault of the order');
        expect(outbox.setAside, isEmpty);
        expect(outbox.holdup, isNotNull);
        async.elapse(const Duration(minutes: 5));
        expect(outbox.pending, 0);
        expect(b.hub.kinds, ['create', 'pay']);
        expect(outbox.holdup, isNull);
        outbox.dispose();
      });
    },
  );

  test('an operation a hub can never take is set aside on disk with the reason, and the rest goes on', () async {
    final dir = await Directory.systemTemp.createTemp('pos_outbox');
    addTearDown(() => dir.delete(recursive: true));
    JournalStore kept() => JournalStore(File('${dir.path}/outbox_aside.log'), id: Outbox.idField);
    final b = await bench(aside: kept());
    final outbox = b.outbox();
    await outbox.addAll('o1', [
      ('create', {'table': 4}),
      ('tip_pool', {'amount': '3.00'}), // a kind this hub is too old to know
      ('pay', {'amount': '12.00', 'method': 'cash'}),
    ]);
    await outbox.add('o2', 'create');
    await outbox.flush();
    expect(outbox.pending, 0);
    expect(b.hub.kinds, ['create', 'pay', 'create'], reason: 'the cash payment beside it was not thrown away');
    expect(outbox.lastRefusal, isNotNull);
    expect(outbox.setAside.single['kind'], 'tip_pool');
    expect(outbox.setAside.single['refused'], containsPair('reason', 'unknown_kind'));
    expect(outbox.setAside.single['refused'], containsPair('status', 422));

    // the app restarts: what was set aside is still there
    final restarted = Outbox(b.api, b.settings, store: b.store, aside: kept());
    await restarted.restore();
    expect(restarted.setAside.single['kind'], 'tip_pool');
    expect(restarted.pending, 0, reason: 'and it is not sent again by itself');

    // the hub is updated and knows the kind: sent again, it is taken, with the stamp it was rung in with
    b.hub.known.add('tip_pool');
    await restarted.sendAgain();
    await restarted.flush();
    expect(restarted.setAside, isEmpty);
    expect(await kept().load(), isEmpty);
    expect(b.hub.taken.last['kind'], 'tip_pool');
    expect(b.hub.taken.last['hlc'], outbox.setAside.single['hlc']);
    expect(b.hub.taken.last.containsKey('refused'), isFalse, reason: 'sent as it was rung in');
    outbox.dispose();
    restarted.dispose();
  });

  test('Try again while a tap is being sent loses nothing the hub refuses once more', () async {
    final slow = _Held();
    final b = await bench(store: slow);
    final outbox = b.outbox();
    await outbox.add('o1', 'tip_pool', {'amount': '3.00'}); // a kind this hub is too old to know
    await outbox.flush();
    expect(outbox.setAside, hasLength(1));

    // Try again on a disk that takes its time over the queue's file, and a tap in the same moment. The hub
    // answers the tap's send (it still does not know the kind) before the disk is done.
    slow.hold = Completer<void>();
    final again = outbox.sendAgain();
    await outbox.add('o2', 'create');
    await settle();
    slow.hold!.complete();
    await again;
    await outbox.flush();
    expect(b.hub.kinds, ['create']);
    expect(outbox.pending, 0);
    expect(outbox.setAside.single['kind'], 'tip_pool', reason: 'refused once more, set aside once more');
    expect(slow.items, isEmpty);

    // the app restarts: it is where the screen said it was
    final restarted = b.outbox();
    await restarted.restore();
    expect(
      [for (final op in restarted.setAside) op['kind']],
      ['tip_pool'],
      reason: 'set aside again while the pile was being put back, then wiped with it: in no file any more',
    );
    outbox.dispose();
    restarted.dispose();
  });

  test('Try again while the retry comes due does not send behind the pile\'s back', () {
    fakeAsync((async) {
      final slow = _Held();
      late Bench b;
      bench(store: slow).then((made) => b = made);
      async.flushMicrotasks();
      final outbox = b.outbox();
      outbox.add('o1', 'tip_pool', {'amount': '3.00'});
      async.flushMicrotasks();
      expect(outbox.setAside, hasLength(1));
      b.hub.next.add(b.hub.says(429)); // busy: the next check waits, and is asked again in five seconds
      outbox.add('o2', 'create');
      async.flushMicrotasks();
      expect(outbox.pending, 1);

      slow.hold = Completer<void>();
      outbox.sendAgain();
      async.elapse(const Duration(seconds: 6)); // the retry comes due while the disk is still writing
      expect(b.hub.calls, hasLength(2), reason: 'nothing is sent until the pile is back in the queue\'s file');
      slow.hold!.complete();
      async.elapse(const Duration(seconds: 1));
      expect(b.hub.kinds, ['create']);
      expect(outbox.pending, 0);
      expect(outbox.setAside.single['kind'], 'tip_pool');

      final restarted = b.outbox();
      restarted.restore();
      async.flushMicrotasks();
      expect([for (final op in restarted.setAside) op['kind']], ['tip_pool'], reason: 'in no file any more');
      expect(restarted.pending, 0);
      outbox.dispose();
      restarted.dispose();
    });
  });

  test('an operation found both waiting and set aside at the start leaves the pile for good', () async {
    final dir = await Directory.systemTemp.createTemp('pos_outbox');
    addTearDown(() => dir.delete(recursive: true));
    JournalStore queue() => JournalStore(File('${dir.path}/outbox.log'), id: Outbox.idField);
    JournalStore pile() => JournalStore(File('${dir.path}/${Outbox.asideFile}'), id: Outbox.idField);
    Map<String, dynamic> op(String id, String kind) => {
      'op_id': id,
      'order_id': 'o1',
      'hlc': '${DateTime.now().millisecondsSinceEpoch.toString().padLeft(13, '0')}-0000-t1',
      'device': 't1',
      'kind': kind,
      'data': <String, dynamic>{},
    };
    const refused = {'at_ms': 1, 'status': 422, 'reason': 'unknown_kind'};
    final a = op('a', 'tip_pool'), other = op('b', 'send_course');
    // The app closed in the middle of Try again: `a` is back in the queue and not yet out of the pile.
    await queue().add([a]);
    await pile().add([
      {...a, 'refused': refused},
      {...other, 'refused': refused},
    ]);
    final b = await bench(store: queue(), aside: pile());
    b.hub.known.add('tip_pool'); // the hub was updated meanwhile
    final outbox = b.outbox();
    await outbox.restore();
    await outbox.flush();
    expect(b.hub.kinds, ['tip_pool']);
    expect([for (final op in outbox.setAside) op['op_id']], ['b']);

    // the next start: what was sent and taken is not in the pile again
    final next = Outbox(b.api, b.settings, store: queue(), aside: pile());
    await next.restore();
    expect([for (final op in next.setAside) op['op_id']], ['b'], reason: 'taken by the hub, and back in the pile');
    expect(next.pending, 0);
    outbox.dispose();
    next.dispose();
  });

  test('a hub that names the operations it cannot read sets those aside and no others', () async {
    final b = await bench();
    final outbox = b.outbox();
    b.hub.next.add(
      b.hub.says(422, [
        {
          'type': 'missing',
          'loc': ['body', 1, 'kind'],
          'msg': 'Field required',
        },
        {
          'type': 'missing',
          'loc': ['body', 1, 'device'],
          'msg': 'Field required',
        },
      ]),
    );
    await outbox.addAll('o1', [
      ('create', {}),
      ('add_line', {'line_id': 'L1'}),
      ('fire', {}),
    ]);
    await outbox.flush();
    expect(b.hub.kinds, ['create', 'fire']);
    expect(outbox.setAside.single['kind'], 'add_line');
    expect(outbox.pending, 0);
    outbox.dispose();
  });

  test('a refusal that names no operation sets the whole batch aside, and the next check still goes', () async {
    final b = await bench();
    final outbox = b.outbox();
    b.hub.next.add(b.hub.says(400, 'op x belongs to order y'));
    await outbox.addAll('o1', [('create', {}), ('fire', {})]);
    await outbox.add('o2', 'create');
    await outbox.flush();
    expect([for (final op in outbox.setAside) op['kind']], ['create', 'fire']);
    expect([for (final op in b.hub.taken) op['order_id']], ['o2']);
    outbox.dispose();
  });

  test('more operations than a hub takes in one call go in several, and none is lost', () async {
    final b = await bench();
    b.hub.most = 2;
    final outbox = b.outbox();
    b.hub.up = false;
    await outbox.add('o1', 'create');
    for (var i = 0; i < 4; i++) {
      await outbox.add('o1', 'add_line', {'line_id': 'L$i'});
    }
    b.hub.up = true;
    await outbox.flush();
    expect(outbox.pending, 0);
    expect(outbox.setAside, isEmpty);
    expect(b.hub.kinds, ['create', 'add_line', 'add_line', 'add_line', 'add_line']);
    expect([for (final op in b.hub.taken.skip(1)) (op['data'] as Map)['line_id']], ['L0', 'L1', 'L2', 'L3']);
    expect(b.hub.calls.every((call) => call.length <= 5), isTrue);
    // one operation too big for any call is set aside, and what is behind it goes
    b.hub.next.add(b.hub.says(413, {'error': 'too_large'}));
    await outbox.add('o2', 'create');
    await outbox.add('o3', 'create');
    await outbox.flush();
    expect(outbox.setAside.single['order_id'], 'o2');
    expect(b.hub.taken.last['order_id'], 'o3');
    outbox.dispose();
  });

  test('what is rung in after a restart is stamped after what was waiting, whatever the clock says now', () async {
    final b = await bench();
    b.hub.up = false;
    final ahead = DateTime.now().millisecondsSinceEpoch + 3 * 60 * 1000; // rung in while the clock ran 3 minutes fast
    final waiting = {
      'op_id': 'a',
      'order_id': 'o1',
      'hlc': '${ahead.toString().padLeft(13, '0')}-0007-t1',
      'device': 't1',
      'kind': 'add_line',
      'data': <String, dynamic>{'line_id': 'L1'},
    };
    await b.store.add([waiting]);
    final outbox = b.outbox();
    await outbox.restore();
    await outbox.add('o1', 'fire'); // the clock was put right meanwhile: now is before that stamp
    final stamps = [for (final op in outbox.pendingOps) op['hlc'] as String];
    expect(stamps[1].compareTo(stamps[0]), greaterThan(0), reason: 'the dish, then its fire: never the other way');
    expect(stamps[1], startsWith('${ahead.toString().padLeft(13, '0')}-0008-'));
    outbox.dispose();
  });

  test('a disk that cannot be written to loses no tap: the operation is sent, and the screen is told', () async {
    final store = _Failing();
    final b = await bench(store: store);
    final outbox = b.outbox();
    store.broken = true;
    final id = await outbox.add('o1', 'create');
    await outbox.flush();
    expect(b.hub.taken.single['op_id'], id);
    expect(outbox.pending, 0);
    expect(outbox.diskTrouble, isNotNull);
    // and a failed removal is no reason to stop sending what is behind it
    await outbox.add('o2', 'create');
    await outbox.flush();
    expect(b.hub.taken, hasLength(2));
    store.broken = false;
    await outbox.add('o3', 'create');
    await outbox.flush();
    expect(outbox.diskTrouble, isNull, reason: 'the disk takes writes again');
    outbox.dispose();
  });

  test('what was accepted is not kept for ever when no screen reads the check again', () async {
    final b = await bench();
    var now = 1_800_000_000_000;
    final outbox = Outbox(b.api, b.settings, store: b.store, aside: b.aside, now: () => now);
    void pass(int ms) {
      now += ms;
      b.hub.aheadMs = now - DateTime.now().millisecondsSinceEpoch; // the hub's clock goes with it
    }

    pass(0);
    for (var i = 0; i < 40; i++) {
      await outbox.add('o$i', 'create');
      pass(1000);
    }
    await outbox.flush();
    expect(outbox.localOps('o39'), hasLength(1), reason: 'a read that began before it was accepted may not show it');
    pass(5 * 60 * 1000); // no screen read any of these checks again
    await outbox.add('p1', 'create');
    await outbox.flush();
    expect(outbox.localOps('o39'), isEmpty);
    expect(outbox.acceptedKept, 1);
    // and however fast they come, only so many are held
    for (var i = 0; i < Outbox.acceptedMost + 50; i++) {
      await outbox.add('q$i', 'create');
    }
    await outbox.flush();
    expect(outbox.acceptedKept, Outbox.acceptedMost);
    outbox.dispose();
  });

  test('an outbox closed while a batch is on its way does nothing more when the answer comes', () {
    fakeAsync((async) {
      late Bench b;
      bench().then((made) => b = made);
      async.flushMicrotasks();
      final gate = Completer<void>();
      var asked = 0;
      final api = PosApi(
        b.settings,
        client: MockClient((request) async {
          asked++;
          await gate.future;
          return http.Response('<html>busy</html>', 429); // an answer that would have it ask again
        }),
      );
      final outbox = Outbox(api, b.settings, store: b.store, aside: b.aside);
      Object? failed;
      outbox.add('o1', 'create').catchError((Object err) {
        failed = err;
        return '';
      });
      async.flushMicrotasks();
      var done = false;
      outbox.flush().then(
        (_) {
          done = true;
        },
        onError: (Object err) {
          failed = err;
        },
      );
      outbox.dispose();
      gate.complete();
      async.flushMicrotasks();
      async.elapse(const Duration(minutes: 2));
      expect(failed, isNull, reason: 'nothing thrown at a closed outbox');
      expect(done, isTrue);
      expect(async.pendingTimers, isEmpty, reason: 'and it asks no hub again');
      expect(asked, 1);
    });
  });

  testWidgets('the status card lists what the hub did not take, with why, and sends it again on a tap', (tester) async {
    final b = await bench();
    final outbox = b.outbox();
    await outbox.add('o1', 'create');
    await outbox.add('o1', 'send_course', {'course': 2}); // a step this hub is too old to know
    await outbox.flush();
    expect(outbox.setAside, hasLength(1));
    await openStatus(tester, b, outbox);
    expect(find.text('1 the hub did not take, kept here'), findsOneWidget);
    expect(under(tester, 'set-aside'), contains('unknown_kind'));

    b.hub.known.add('send_course'); // the hub was updated
    await tester.tap(find.byKey(const ValueKey('set-aside-again')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('set-aside')), findsNothing);
    expect(b.hub.kinds, ['create', 'send_course']);
    outbox.dispose();
  });

  testWidgets('the status icon keeps its red mark for as long as something is set aside, after a restart too', (
    tester,
  ) async {
    final b = await bench();
    final first = b.outbox();
    await first.add('o1', 'send_course', {'course': 2}); // a step this hub is too old to know
    await first.flush();
    first.dispose();
    final outbox = b.outbox(); // the app starts again: what was set aside is still in its file
    await outbox.restore();
    expect(outbox.setAside, hasLength(1));
    expect(outbox.lastRefusal, isNull, reason: 'the words of the refusal went with the last run');
    final mark = find.descendant(of: find.byType(AppBar), matching: find.text('!'));
    await openStatus(tester, b, outbox);
    expect(mark, findsOneWidget, reason: 'nothing on the screen says a step of an order was not taken');
    expect(find.text('1 the hub did not take, kept here'), findsOneWidget);

    b.hub.known.add('send_course'); // the hub was updated
    await tester.tap(find.byKey(const ValueKey('set-aside-again')));
    await tester.pumpAndSettle();
    expect(b.hub.kinds, ['send_course']);
    expect(mark, findsNothing, reason: 'taken now: nothing left to look at');
    outbox.dispose();
  });

  testWidgets('with nothing set aside the card has no row for it', (tester) async {
    final b = await bench();
    final outbox = b.outbox();
    await outbox.add('o1', 'create');
    await outbox.flush();
    await openStatus(tester, b, outbox);
    expect(find.text('Everything is sent'), findsOneWidget);
    expect(find.byKey(const ValueKey('set-aside')), findsNothing);
    expect(find.byKey(const ValueKey('disk-trouble')), findsNothing);
    outbox.dispose();
  });

  testWidgets('the status card says why what is waiting has not gone while a hub answers', (tester) async {
    final b = await bench();
    final outbox = b.outbox();
    b.hub.next.add(b.hub.says(429));
    await outbox.add('o1', 'create');
    await outbox.flush();
    await openStatus(tester, b, outbox);
    expect(find.text('1 waiting to send'), findsOneWidget);
    expect(under(tester, 'waiting'), 'The hub is busy. It is asked again by itself.');
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Everything is sent'), findsOneWidget);
    outbox.dispose();
  });

  testWidgets('a screen whose disk takes no write says so, on the icon and in the card', (tester) async {
    final store = _Failing()..broken = true;
    final b = await bench(store: store);
    final outbox = b.outbox();
    b.hub.up = false;
    await outbox.add('o1', 'create');
    await openStatus(tester, b, outbox);
    expect(find.descendant(of: find.byType(AppBar), matching: find.text('!')), findsOneWidget);
    expect(find.text('This screen cannot save what it takes'), findsOneWidget);
    expect(under(tester, 'disk-trouble'), contains('No space left on device'));
    expect(under(tester, 'disk-trouble'), contains('Keep the app open'));
    outbox.dispose();
  });
}

/// A store whose disk takes its time over writing the whole queue out: a test holds that write and lets go.
class _Held extends MemoryStore {
  Completer<void>? hold;

  @override
  Future<void> replace(List<Map<String, dynamic>> all) async {
    await hold?.future;
    await super.replace(all);
  }
}

/// A store whose disk can be made to fail.
class _Failing extends MemoryStore {
  var broken = false;

  @override
  Future<void> add(List<Map<String, dynamic>> added) async {
    if (broken) throw const FileSystemException('No space left on device');
    await super.add(added);
  }

  @override
  Future<void> remove(List<Map<String, dynamic>> removed, {required bool empty}) async {
    if (broken) throw const FileSystemException('No space left on device');
    await super.remove(removed, empty: empty);
  }
}
