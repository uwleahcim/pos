// What every call of the app goes out through (audit of 2026-11-29, workstream 7, item 3): the things it
// must keep doing whatever file its code lives in, each held once here, through `PosApi` as the screens
// hold it.
//
// These were written against `lib/api.dart` while it was one file, before the transport was taken out of it
// (`lib/api/transport.dart`), and pass unchanged against the files it was taken apart into. The long tests
// of each are older and were not touched by that either: failback_test.dart (which backend a terminal is
// on), repeated_reads_test.dart (a read with nothing new), local_network_test.dart (plain http, an answer
// that sends the call elsewhere), signed_in_test.dart (who is acting), capture_only_test.dart (the saved
// rates).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/cache.dart';
import 'package:pos_app/local_order.dart';
import 'package:pos_app/menu.dart' show CheckDoes;
import 'package:pos_app/settings.dart';

import 'hub.dart' show fixture;

const hub = 'http://hub:8000', hub2 = 'http://hub2:8000';

http.Response ok([Map<String, dynamic> body = const {'status': 'ok', 'role': 'primary'}]) =>
    http.Response(jsonEncode(body), 200, headers: const {'content-type': 'application/json'});

Never refused(http.BaseRequest request) => throw http.ClientException('Connection refused', request.url);

void main() {
  final start = DateTime(2026, 12, 1, 18);
  Settings two() => Settings(device: 't1', endpoints: const [hub, hub2]);
  ConnectionLevel level(PosApi api) => api.connection.value.levelWith(api.settings.endpoints);

  test('failover: the next address answers what the first does not, and the terminal stays on it', () async {
    final asked = <String>[];
    final api = PosApi(
      two(),
      clock: () => start,
      client: MockClient((request) async {
        asked.add(request.url.host);
        return request.url.host == 'hub' ? refused(request) : ok();
      }),
    );
    expect(api.connection.value.isOnline, isFalse);
    expect((await api.health())['status'], 'ok');
    expect(asked, ['hub', 'hub2']);
    expect((api.connection.value.endpoint, level(api)), (hub2, ConnectionLevel.backup));
    await api.health();
    expect(asked, ['hub', 'hub2', 'hub2'], reason: 'the address that answers is asked first from then on');
    api.dispose();
  });

  test('keepWarm: a few small calls at once, now and every 45 seconds, and never a word about a hub that is away', () {
    fakeAsync((async) {
      var up = true;
      final asked = <String>[];
      final api = PosApi(
        two(),
        clock: () => start,
        client: MockClient((request) async {
          asked.add('${request.url.host}${request.url.path}');
          return up ? ok() : refused(request);
        }),
      );
      async.flushMicrotasks();
      expect(asked, isEmpty, reason: 'nothing until the app starts it');
      api.keepWarm();
      api.keepWarm(); // started once, however often it is said
      async.flushMicrotasks();
      expect(asked, List.filled(4, 'hub/health'), reason: 'at once, so each takes a connection of its own');
      async.elapse(const Duration(seconds: 44));
      expect(asked, hasLength(4));
      async.elapse(const Duration(seconds: 1));
      expect(asked, hasLength(8));
      // the hub is away: the calls fail quietly, the hub is not said to be away for them, nothing moves
      up = false;
      async.elapse(const Duration(seconds: 45));
      expect(asked, List.filled(12, 'hub/health'));
      expect(api.connection.value.error, isNull);
      expect(api.connection.value.endpoint, isNull);
      // on the backup, it is the backup's connections that are kept
      up = true;
      api.connection.value = const Connection(endpoint: hub2);
      async.elapse(const Duration(seconds: 45));
      expect(asked.sublist(12), List.filled(4, 'hub2/health'));
      api.dispose();
      async.elapse(const Duration(minutes: 2));
      expect(asked, hasLength(16), reason: 'nothing once the app has let go of it');
    });
  });

  test('failback: back on the usual address once it has answered failbackAfter times, probeEvery apart', () {
    fakeAsync((async) {
      var back = false;
      final probes = <String>[];
      final api = PosApi(
        two(),
        clock: () => start.add(async.elapsed),
        client: MockClient((request) async {
          if (request.url.host != 'hub') return ok();
          if (!back) refused(request);
          probes.add(request.url.path);
          return ok();
        }),
      );
      void use(int seconds) {
        for (var s = 0; s < seconds; s++) {
          async.elapse(const Duration(seconds: 1));
          unawaited(api.menuRevision().then((_) {}, onError: (Object _) {}));
          async.flushMicrotasks();
        }
      }

      use(1);
      expect(api.connection.value.endpoint, hub2);
      back = true;
      use(PosApi.probeEvery.inSeconds * PosApi.failbackAfter - 1);
      expect(api.connection.value.endpoint, hub2, reason: 'one answer short of being back');
      expect(probes, List.filled(PosApi.failbackAfter - 1, '/health'));
      use(1);
      expect((api.connection.value.endpoint, level(api)), (hub, ConnectionLevel.usual));
      expect(probes, List.filled(PosApi.failbackAfter, '/health'), reason: 'asked aside, not with the calls');
      api.dispose();
    });
  });

  test('Connection: says which address answers, that none does and since when, and that one does again', () async {
    var up = true;
    final api = PosApi(
      Settings(device: 't1', endpoints: const [hub]),
      client: MockClient((request) async => up ? ok() : refused(request)),
    );
    final seen = <ConnectionLevel>[];
    api.connection.addListener(() => seen.add(level(api)));
    await api.health();
    expect((api.connection.value.endpoint, api.connection.value.isOnline), (hub, true));

    up = false;
    await expectLater(api.health(), throwsA(isA<ApiException>()));
    final lost = api.connection.value;
    expect((lost.endpoint, lost.isOnline, lost.capturing), (null, false, false));
    expect(lost.error, 'The hub is not answering'); // in words for the staff
    expect('${lost.cause}', contains('Connection refused')); // and what the system said, for whoever looks
    expect(lost.since, isNotNull);
    await expectLater(api.health(), throwsA(isA<ApiException>()));
    expect(api.connection.value.since, lost.since, reason: 'the same outage, not a new one');

    up = true;
    await api.health();
    expect(seen, [ConnectionLevel.usual, ConnectionLevel.lost, ConnectionLevel.lost, ConnectionLevel.usual]);
    expect(api.connection.value.error, isNull);
    api.dispose();
  });

  test('304: a read with nothing new names the answer it has and gets the very same object back', () async {
    final named = <String?>[];
    final api = PosApi(
      Settings(device: 't1', endpoints: const [hub]),
      client: MockClient((request) async {
        final has = request.headers['if-none-match'];
        named.add(has);
        if (has == '"r1"') return http.Response('', 304, headers: const {'etag': '"r1"'});
        return http.Response('{"orders": []}', 200, headers: const {'etag': '"r1"'});
      }),
    );
    final first = await api.listOrders(status: 'open');
    final again = await api.listOrders(status: 'open');
    expect(named, [null, '"r1"']);
    expect(identical(first, again), isTrue);
    await api.listOrders(status: 'paid'); // another question has no answer yet
    expect(named.last, isNull);
    api.dispose();
  });

  test('once: true: what prints is not sent to the next address when the first took it and said nothing', () {
    fakeAsync((async) {
      final asked = <String>[];
      final api = PosApi(
        two(),
        clock: () => start.add(async.elapsed),
        client: MockClient((request) async {
          asked.add('${request.url.host} ${request.method} ${request.url.path}');
          if (request.url.host == 'hub') await Completer<void>().future; // it has the call
          return ok();
        }),
      );
      Object? failed;
      unawaited(api.printBill('o1').then((_) {}, onError: (Object err) => failed = err));
      async.elapse(const Duration(minutes: 1));
      expect(asked, ['hub POST /orders/o1/bill'], reason: 'printed a second time');
      expect(failed, isA<ApiException>().having((err) => err.unsure, 'unsure', isTrue));

      // a read the same address does not answer is asked of the next: reading twice does no harm
      asked.clear();
      var read = false;
      unawaited(api.health().then((_) => read = true));
      async.elapse(const Duration(minutes: 1));
      expect(asked, ['hub GET /health', 'hub2 GET /health']);
      expect(read, isTrue);
      api.dispose();
    });
  });

  test('once: true: a call that never reached the first address is sent to the next, and done once', () async {
    final asked = <String>[];
    final api = PosApi(
      two(),
      clock: () => start,
      client: MockClient((request) async {
        if (request.url.host == 'hub') refused(request);
        asked.add('${request.url.host} ${request.method} ${request.url.path}');
        return ok({
          'printed_at': {'id': 'front', 'name': 'Front'},
          'bills': 1,
        });
      }),
    );
    expect((await api.printBill('o1')).bills, 1);
    expect(asked, ['hub2 POST /orders/o1/bill']);
    api.dispose();
  });

  test('followRedirects = false: no call is sent to be followed, and "go there instead" is no answer', () async {
    final sent = <http.BaseRequest>[];
    final api = PosApi(
      two(),
      clock: () => start,
      client: MockClient.streaming((request, body) async {
        sent.add(request);
        if (request.url.host == 'hub') {
          return http.StreamedResponse(const Stream.empty(), 302, headers: const {'location': 'http://example.com/'});
        }
        return http.StreamedResponse(Stream.value(utf8.encode('{"status": "ok"}')), 200);
      }),
    );
    expect((await api.health())['status'], 'ok');
    expect(sent.map((request) => request.url.host), ['hub', 'hub2']);
    expect(sent.map((request) => request.followRedirects), everyElement(isFalse));
    expect(api.connection.value.endpoint, hub2);
    api.dispose();
  });

  test('plain http: nothing leaves in the clear for an address that is not on the local network', () async {
    final asked = <Uri>[];
    http.Client client() => MockClient((request) async {
      asked.add(request.url);
      return ok();
    });
    final api = PosApi(
      Settings(device: 't1', endpoints: const ['http://203.0.113.9:8000', hub]),
      client: client(),
    )..signedInToken = 'who-is-at-the-screen';
    expect((await api.health())['status'], 'ok');
    expect(asked.map((url) => url.host), ['hub'], reason: 'neither the call nor who is signed in went out there');
    expect(api.connection.value.endpoint, hub);

    final alone = PosApi(
      Settings(device: 't1', endpoints: const ['http://orders.example.com:8000']),
      client: client(),
    );
    await expectLater(alone.health(), throwsA(isA<ApiException>()));
    expect(asked, hasLength(1));
    // and over https the same address is asked
    final safe = PosApi(
      Settings(device: 't1', endpoints: const ['https://orders.example.com']),
      client: client(),
    );
    await safe.health();
    expect(asked.last.host, 'orders.example.com');
    for (final made in [api, alone, safe]) {
      made.dispose();
    }
  });

  test('who is signed in goes with every call, a call with a token of its own keeps it, and the hub\'s '
      '"signed out" is passed on', () async {
    final carried = <String?>[];
    var signedOut = false;
    final api = PosApi(
      Settings(device: 't1', endpoints: const [hub]),
      client: MockClient((request) async {
        carried.add(request.headers['authorization']);
        if (signedOut) return http.Response('{"detail": "signed out"}', 401, headers: const {'x-pos-signed-out': '1'});
        return ok({'staff': <Object?>[]});
      }),
    );
    final told = <String?>[];
    api.onSignedOut = told.add;
    await api.health();
    api.signedInToken = 'amy';
    await api.health();
    await api.adminStaff('the-manager'); // the back office's own session
    expect(carried, [null, 'Bearer amy', 'Bearer the-manager']);

    signedOut = true;
    await expectLater(api.health(), throwsA(isA<ApiException>().having((err) => err.status, 'status', 401)));
    expect(told, ['amy']);
    api.dispose();
  });

  test('savedTaxesFor: the rates a check came with are kept for each kind of order, for when nothing '
      'answers', () async {
    final folder = await Directory.systemTemp.createTemp('pos_api_transport');
    addTearDown(() => folder.delete(recursive: true));
    Map<String, dynamic> check(String kind, String rate) => {
      ...fixture('check'),
      'order_type': kind,
      'tax_rate_pct': rate,
    };
    const gratuity = [
      {
        'charge_id': 'auto_gratuity',
        'name': 'Gratuity 18% (party of 6 or more)',
        'kind': 'percent',
        'value': '18',
        'gratuity': true,
        'taxed': false,
        'tax_class': 'gratuity',
        'min_party': 6,
        'stands': 'few',
      },
    ];
    var up = true;
    Future<PosApi> device() async => PosApi(
      Settings(device: 't1', endpoints: const [hub]),
      cache: await ReadCache.open(folder),
      client: MockClient((request) async {
        if (!up) refused(request);
        return switch (request.url.path) {
          '/orders/o1/check' => ok({...check('dine_in', '7.00'), 'charge_table': gratuity}),
          '/orders/o2/check' => ok({...check('dine_in', '7.00'), 'status': 'closed'}),
          '/orders/o5/check' => ok({...check('takeout', '6.25'), 'charge_table': const <Object>[]}),
          _ => http.Response('{"detail": "no such thing"}', 404),
        };
      }),
    );
    final api = await device();
    expect(api.savedTaxes, isNull, reason: 'no check was read on this device yet');
    await api.check('o5');
    await api.check('o1'); // the last one read
    expect(api.savedTaxesFor('takeout')!.taxRatePct, '6.25');
    expect(api.savedTaxesFor('dine_in')!.taxRatePct, '7.00');
    expect(api.savedTaxesFor('delivery')!.taxRatePct, '7.00', reason: 'no check of that kind: the last one read');
    expect(api.savedTaxes!.taxRatePct, '7.00');
    expect((api.savedTaxes!.estimated, api.savedTaxes!.total), (true, '0.00'), reason: 'rates, and no money');

    // and the charges that go on such a check by themselves, which are nothing to one of another kind: not
    // where they stood on the one that was read, and a closed check, which lists none, takes none away
    await api.check('o2');
    expect(
      [for (final c in api.savedTaxesFor('dine_in')!.own!) (c.chargeId, c.minParty, c.stands)],
      [('auto_gratuity', 6, '')],
    );
    expect(api.savedTaxesFor('takeout')!.own, isEmpty);
    expect(api.savedTaxesFor('delivery')!.own, isNull);
    expect(api.savedTaxes!.own, isNull);

    up = false; // and the app starts again with no hub
    final restarted = await device();
    const eight = Order(
      orderId: 'o9',
      status: 'open',
      fields: {'guests': 8, 'order_type': 'dine_in'},
      lines: [Line(lineId: 'L1', item: 'Tea', qty: 1, status: 'active')],
      fired: {},
    );
    final told = estimateCheck(restarted.savedTaxesFor(eight.orderType), eight, {
      'L1': const LocalLine(unitPrice: '10.00'),
    });
    expect([for (final c in told.charges) (c.name, c.amount)], [('Gratuity 18% (party of 6 or more)', '1.80')]);
    expect(restarted.savedTaxesFor('takeout')!.taxRatePct, '6.25');
    expect(restarted.savedTaxesFor('dine_in')!.taxRatePct, '7.00');
    api.dispose();
    restarted.dispose();
  });

  test('what a hub does for a check is known to the first one after a start of the app: that it splits it, moves a '
      'dish, holds one back, marks it tax exempt and knows bags, and that it reads recorded calls', () async {
    final folder = await Directory.systemTemp.createTemp('pos_api_transport');
    addTearDown(() => folder.delete(recursive: true));
    const all = {'checks': <dynamic>[], 'moves': true, 'on_hold': true, 'exempts': true, 'bags': true};
    var does = <String, dynamic>{...all}; // what the hub says of itself
    Future<PosApi> device() async => PosApi(
      Settings(device: 't1', endpoints: const [hub]),
      cache: await ReadCache.open(folder),
      client: MockClient(
        (request) async => switch (request.url.path) {
          '/orders/o1/check' => ok({
            for (final MapEntry(:key, :value) in fixture('check').entries)
              if (!all.containsKey(key)) key: value,
            ...does,
          }),
          '/orders/o1/calls' => ok({'linked': does.isNotEmpty, 'calls': <dynamic>[], 'may_listen': <dynamic>[]}),
          _ => http.Response('{"detail": "no such thing"}', 404),
        },
      ),
    );
    String said(CheckDoes it) => [
      if (it.splits) 'checks',
      if (it.moves) 'moves',
      if (it.holds) 'on_hold',
      if (it.exempts) 'exempts',
      if (it.bags) 'bags',
    ].join(' ');
    final everything = all.keys.join(' ');

    final api = await device();
    expect((said(api.checksDo), api.recordsCalls), ('', false), reason: 'no hub said so yet');
    await api.check('o1');
    await api.orderCalls('o1');
    expect((said(api.checksDo), api.recordsCalls), (everything, true));
    api.dispose();

    final restarted = await device();
    expect((said(restarted.checksDo), restarted.recordsCalls), (everything, true));
    expect(said(restarted.savedTaxes!.does), said(restarted.checksDo), reason: 'what a check with no hub goes by');
    // each stands for itself, and the hub's last word goes, whatever was kept
    for (final one in all.keys) {
      does = {one: all[one]};
      await restarted.check('o1');
      expect(said(restarted.checksDo), one);
      final next = await device();
      expect(said(next.checksDo), one, reason: 'as it was kept');
      next.dispose();
    }
    does = {};
    await restarted.check('o1');
    await restarted.orderCalls('o1');
    expect((said(restarted.checksDo), restarted.recordsCalls), ('', false));
    restarted.dispose();

    final again = await device();
    expect((said(again.checksDo), again.recordsCalls), ('', false));
    again.dispose();
  });
}
