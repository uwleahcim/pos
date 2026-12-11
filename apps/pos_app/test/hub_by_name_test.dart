// A hub on another network (the owner, 2026-12-11: "is there a way to find hubs on remote networks
// automatically?"): a terminal asks the network's own name service for the hub by the name hubs go by, and
// asks whatever answers there whether it is one. docs/finding-hubs.md, "A hub on another network".

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pos_app/hub_by_name.dart';
import 'package:pos_app/hub_finder.dart';

/// What a hub answers to `GET /health`.
http.Response health({String node = 'pos-hub1', String role = 'primary'}) => http.Response(
  jsonEncode({'status': 'ok', 'cursor': 41, 'role': role, 'node': node, 'screens': 3, 'schema': 8}),
  200,
  headers: {'content-type': 'application/json'},
);

/// A network's name service: the names it knows, and every name it was asked for.
class Names {
  Names(this.known);
  final Map<String, List<String>> known;
  final asked = <String>[];

  Future<List<InternetAddress>> call(String name) async {
    asked.add(name);
    final addresses = known[name];
    if (addresses == null) throw SocketException('Failed host lookup: $name');
    return [for (final address in addresses) InternetAddress(address)];
  }
}

void main() {
  group('a hub asked for by name', () {
    test('the names asked for are the ones a location\'s hubs are given', () {
      // (infra/hub/bootstrap.sh numbers them: pos-hub1, pos-hub2; `pos-hub` is for a network that gives the
      // hub one name whichever machine it is)
      expect(hubNames, ['pos-hub', 'pos-hub1', 'pos-hub2', 'pos-hub3', 'pos-hub4']);
    });

    test('a name the network knows, answered by a hub, is offered under the name the hub goes by', () async {
      final names = Names({
        'pos-hub1': ['172.19.1.179'],
      });
      final asked = <Uri>[];
      final search = NamedSearch(
        addressesOf: names.call,
        open: () => MockClient((request) async {
          asked.add(request.url);
          return health();
        }),
      );
      addTearDown(search.stop);
      expect(search.value.looking, isTrue);
      await search.start();
      expect(names.asked, hubNames);
      expect(asked, [Uri.parse('http://172.19.1.179:8000/health')]);
      expect(search.value.hubs, [const FoundHub(name: 'pos-hub1', address: 'http://172.19.1.179:8000')]);
      expect(search.value.looking, isFalse);
      expect(search.value.trouble, isNull);
    });

    test('a network that knows none of the names offers nothing, and says nothing went wrong', () async {
      var asked = 0;
      final search = NamedSearch(
        addressesOf: Names({}).call,
        open: () => MockClient((_) async {
          asked++;
          return health();
        }),
      );
      addTearDown(search.stop);
      await search.start();
      expect(asked, 0);
      expect(search.value.hubs, isEmpty);
      expect(search.value.looking, isFalse);
      expect(search.value.trouble, isNull);
    });

    test('an address out on the internet is never asked anything', () async {
      // (a name service that answers every name with its own page, as some providers' do)
      final everything = Names({
        for (final name in hubNames) name: ['203.0.113.9'],
      });
      var asked = 0;
      final search = NamedSearch(
        addressesOf: everything.call,
        open: () => MockClient((_) async {
          asked++;
          return health(); // (and it would even say it is a hub)
        }),
      );
      addTearDown(search.stop);
      await search.start();
      expect(asked, 0);
      expect(search.value.hubs, isEmpty);
    });

    test('the question carries nothing of the terminal, and follows nobody elsewhere', () async {
      http.BaseRequest? seen;
      final search = NamedSearch(
        names: const ['pos-hub1'],
        addressesOf: Names({
          'pos-hub1': ['10.27.1.9'],
        }).call,
        open: () => MockClient((request) async {
          seen = request;
          return health();
        }),
      );
      addTearDown(search.stop);
      await search.start();
      expect(seen!.method, 'GET');
      expect(seen!.followRedirects, isFalse);
      final sent = seen!.headers.keys.map((key) => key.toLowerCase());
      expect(sent, isNot(contains('authorization')));
      expect(sent, isNot(contains('x-pos-screen')));
    });

    test('something else that answers at the name is not a hub', () async {
      Future<List<FoundHub>> with_(http.Response answer) async {
        final search = NamedSearch(
          names: const ['pos-hub1'],
          addressesOf: Names({
            'pos-hub1': ['192.168.1.1'],
          }).call,
          open: () => MockClient((_) async => answer),
        );
        await search.start();
        search.stop();
        return search.value.hubs;
      }

      expect(await with_(http.Response('<html>router</html>', 200)), isEmpty);
      expect(await with_(http.Response('{"detail":"Not Found"}', 404)), isEmpty);
      expect(await with_(http.Response('{"status":"ok"}', 200)), isEmpty); // (no role: any server's health page)
      expect(await with_(http.Response('{"status":"down","role":"primary","node":"pos-hub1"}', 200)), isEmpty);
      expect(await with_(http.Response('["status","ok"]', 200)), isEmpty);
      expect(await with_(health()), hasLength(1));
    });

    test('nothing answering at the name is not a hub, and nothing is thrown', () async {
      final search = NamedSearch(
        names: const ['pos-hub1'],
        addressesOf: Names({
          'pos-hub1': ['172.19.1.179'],
        }).call,
        open: () => MockClient((_) async => throw http.ClientException('Connection refused')),
      );
      addTearDown(search.stop);
      await search.start();
      expect(search.value.hubs, isEmpty);
      expect(search.value.trouble, isNull);
    });

    test('a hub that says no name of its own is offered under the name it was found by', () async {
      final search = NamedSearch(
        names: const ['pos-hub2'],
        addressesOf: Names({
          'pos-hub2': ['172.19.1.180'],
        }).call,
        open: () => MockClient((_) async => health(node: '')),
      );
      addTearDown(search.stop);
      await search.start();
      expect(search.value.hubs, [const FoundHub(name: 'pos-hub2', address: 'http://172.19.1.180:8000')]);
    });

    test('a name that is no machine\'s is not put on a button', () async {
      final search = NamedSearch(
        names: const ['pos-hub1'],
        addressesOf: Names({
          'pos-hub1': ['172.19.1.179'],
        }).call,
        open: () => MockClient((_) async => health(node: 'tap here\nto win')),
      );
      addTearDown(search.stop);
      await search.start();
      expect(search.value.hubs.single.name, 'pos-hub1');
    });

    test('one hub the network knows by two names is asked once and offered once', () async {
      var asked = 0;
      final search = NamedSearch(
        addressesOf: Names({
          'pos-hub': ['172.19.1.179'],
          'pos-hub1': ['172.19.1.179'],
        }).call,
        open: () => MockClient((_) async {
          asked++;
          return health();
        }),
      );
      addTearDown(search.stop);
      await search.start();
      expect(asked, 1);
      expect(search.value.hubs, [const FoundHub(name: 'pos-hub1', address: 'http://172.19.1.179:8000')]);
    });

    test('the hub and its standby are offered in their order', () async {
      final search = NamedSearch(
        addressesOf: Names({
          'pos-hub2': ['172.19.1.180'],
          'pos-hub1': ['172.19.1.179'],
        }).call,
        open: () => MockClient(
          (request) async => health(
            node: request.url.host == '172.19.1.179' ? 'pos-hub1' : 'pos-hub2',
            role: request.url.host == '172.19.1.179' ? 'primary' : 'replica',
          ),
        ),
      );
      addTearDown(search.stop);
      await search.start();
      expect(search.value.hubs.map((hub) => hub.name), ['pos-hub1', 'pos-hub2']);
    });

    test('of a machine\'s addresses, the kind the hub\'s API answers on is the one asked', () async {
      final asked = <String>[];
      final search = NamedSearch(
        names: const ['pos-hub1'],
        addressesOf: Names({
          'pos-hub1': ['fd12::5', '172.19.1.179'],
        }).call,
        open: () => MockClient((request) async {
          asked.add(request.url.host);
          return health();
        }),
      );
      addTearDown(search.stop);
      await search.start();
      expect(asked, ['172.19.1.179']);
    });

    test('a name service or a machine that never answers is given up on', () {
      fakeAsync((async) {
        final never = Completer<List<InternetAddress>>();
        final search = NamedSearch(
          names: const ['pos-hub1', 'pos-hub2'],
          addressesOf: (name) => name == 'pos-hub1' ? never.future : Future.value([InternetAddress('172.19.1.180')]),
          open: () => MockClient((_) => Completer<http.Response>().future),
          wait: const Duration(seconds: 2),
        );
        unawaited(search.start());
        async.elapse(const Duration(milliseconds: 1900));
        expect(search.value.looking, isTrue);
        async.elapse(const Duration(seconds: 3));
        expect(search.value.looking, isFalse);
        expect(search.value.hubs, isEmpty);
        expect(search.value.trouble, isNull);
        search.stop();
      });
    });

    test('however slowly a name service and a machine answer, the first asking is over within twice the wait', () {
      // (the line says "Looking for hubs…" for five seconds at most: docs/finding-hubs.md)
      fakeAsync((async) {
        final search = NamedSearch(
          names: const ['pos-hub1'],
          addressesOf: (_) => Future.delayed(const Duration(milliseconds: 1900), () => [InternetAddress('10.27.1.9')]),
          open: () => MockClient.streaming((request, _) async {
            await Future<void>.delayed(const Duration(milliseconds: 1900));
            return http.StreamedResponse(StreamController<List<int>>().stream, 200); // (an answer that never ends)
          }),
          wait: const Duration(seconds: 2),
        );
        unawaited(search.start());
        async.elapse(const Duration(milliseconds: 3800));
        expect(search.value.looking, isTrue);
        async.elapse(const Duration(milliseconds: 300));
        expect(search.value.looking, isFalse);
        expect(search.value.hubs, isEmpty);
        search.stop();
      });
    });

    test('a hub that comes up later is found at the next asking, and is not asked for again', () {
      fakeAsync((async) {
        var up = false;
        final names = Names({
          'pos-hub1': ['172.19.1.179'],
        });
        final search = NamedSearch(
          names: const ['pos-hub1', 'pos-hub2'],
          addressesOf: names.call,
          open: () => MockClient((_) async => up ? health() : throw http.ClientException('Connection refused')),
          again: const Duration(seconds: 15),
        );
        unawaited(search.start());
        async.flushMicrotasks();
        expect(search.value.hubs, isEmpty);
        expect(search.value.looking, isFalse);
        up = true;
        async.elapse(const Duration(seconds: 14));
        expect(search.value.hubs, isEmpty);
        async.elapse(const Duration(seconds: 2));
        expect(search.value.hubs, hasLength(1));
        names.asked.clear();
        async.elapse(const Duration(seconds: 15));
        expect(names.asked, ['pos-hub2']); // (the one found keeps its button; only the other is still asked for)
        search.stop();
      });
    });

    test('once stopped, nothing more is asked and nothing more is said', () {
      fakeAsync((async) {
        final names = Names({
          'pos-hub1': ['172.19.1.179'],
        });
        final answer = Completer<http.Response>();
        final search = NamedSearch(
          names: const ['pos-hub1'],
          addressesOf: names.call,
          open: () => MockClient((_) => answer.future),
        );
        var said = 0;
        search.addListener(() => said++);
        unawaited(search.start());
        async.flushMicrotasks();
        search.stop();
        answer.complete(health()); // (an answer that was on its way)
        async.elapse(const Duration(minutes: 1));
        expect(said, 0);
        expect(search.value.hubs, isEmpty);
        expect(names.asked, ['pos-hub1']);
        expect(async.pendingTimers, isEmpty); // (nothing is left running behind a closed screen)
      });
    });

    test('a search that made its own connection lets it go when stopped', () async {
      final made = <_Counted>[];
      final search = NamedSearch(
        names: const ['pos-hub1'],
        addressesOf: Names({}).call,
        open: () {
          final client = _Counted();
          made.add(client);
          return client;
        },
      );
      await search.start();
      expect(made.single.closed, isFalse);
      search.stop();
      expect(made.single.closed, isTrue);
    });
  });

  group('two ways of looking, as one search', () {
    late _Hand near, far;
    late HubSearch both;

    const hub1 = FoundHub(name: 'pos-hub1', address: 'http://172.19.1.179:8000');
    const hub2 = FoundHub(name: 'pos-hub2', address: 'http://172.19.1.180:8000');

    setUp(() {
      near = _Hand();
      far = _Hand();
      both = FindersTogether([_Hands(near), _Hands(far)]).look();
    });

    tearDown(() => both.stop());

    test('it is looking for as long as either is and nothing is found', () {
      expect(both.value.looking, isTrue);
      near.value = const HubsFound();
      expect(both.value.looking, isTrue);
      far.value = const HubsFound();
      expect(both.value.looking, isFalse);
    });

    test('what either finds is offered, each hub once, the first hub before its standby', () {
      far.value = const HubsFound(hubs: [hub2]);
      expect(both.value.hubs, [hub2]);
      expect(both.value.looking, isFalse); // (a hub is found: the line has something to show)
      near.value = const HubsFound(hubs: [hub1]);
      expect(both.value.hubs, [hub1, hub2]);
      far.value = const HubsFound(hubs: [hub1, hub2]); // (the same hub, found the other way too)
      expect(both.value.hubs, [hub1, hub2]);
    });

    test('a hub one way has lost is still offered while the other way has it', () {
      near.value = const HubsFound(hubs: [hub1]);
      far.value = const HubsFound(hubs: [hub1]);
      near.value = const HubsFound();
      expect(both.value.hubs, [hub1]);
      far.value = const HubsFound();
      expect(both.value.hubs, isEmpty);
    });

    test('a way that could not look says so through the whole', () {
      near.value = const HubsFound(trouble: 'This device could not look for hubs on its network (refused).');
      far.value = const HubsFound();
      expect(both.value.trouble, contains('refused'));
      expect(both.value.looking, isFalse);
    });

    test('it tells whoever listens, and only when something changed', () {
      var said = 0;
      both.addListener(() => said++);
      near.value = const HubsFound(hubs: [hub1]);
      expect(said, 1);
      far.value = const HubsFound(hubs: [hub1]);
      expect(said, 1);
    });

    test('stopping it stops both, and nothing more is said', () {
      var said = 0;
      both.addListener(() => said++);
      both.stop();
      expect(near.stopped, isTrue);
      expect(far.stopped, isTrue);
      near.value = const HubsFound(hubs: [hub1]);
      expect(said, 0);
    });
  });

  test('the finder of a device looks both ways where the device has a search of its own', () {
    final own = _Hands(_Hand());
    expect(withNames(own), isA<FindersTogether>());
    expect(withNames(null), isNull); // (a system the app has no search on: no line, as before)
  });
}

/// A search moved by hand.
class _Hand extends ValueNotifier<HubsFound> implements HubSearch {
  _Hand() : super(const HubsFound(looking: true));
  bool stopped = false;

  @override
  void stop() => stopped = true;
}

class _Hands implements HubFinder {
  _Hands(this.search);
  final _Hand search;

  @override
  HubSearch look() => search;
}

class _Counted extends http.BaseClient {
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async => throw http.ClientException('no network');

  @override
  void close() => closed = true;
}
