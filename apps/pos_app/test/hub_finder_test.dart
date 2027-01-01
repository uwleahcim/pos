// Hubs found on the network (the owner, 2026-12-05: "Backend address should have a method to auto discover
// hubs on the same network"): what a hub that says it is one turns into, and how a found hub goes into and
// out of the addresses a terminal keeps. docs/finding-hubs.md.

import 'dart:async';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/hub_finder.dart';

void main() {
  group('a hub as it says it is one', () {
    test('its name is the one the hub goes by, its address the one it answers plain http at', () {
      final hub = hubFrom(
        service: 'pos-hub1',
        addresses: ['172.19.1.179'],
        port: 8000,
        attributes: {'node': 'pos-hub1'},
      );
      expect(hub, const FoundHub(name: 'pos-hub1', address: 'http://172.19.1.179:8000'));
    });

    test('the address of the restaurant network comes before the others it has', () {
      // (avahi says every address of the machine: the ones with no router first, as often as not)
      final hub = hubFrom(
        service: 'pos-hub1',
        addresses: ['fe80::1c2:3ff:fe04:506', 'fd12::5', '10.27.1.9'],
        port: 8000,
      );
      expect(hub?.address, 'http://10.27.1.9:8000');
    });

    test('with no such address, the name the hub answers to is kept', () {
      // (the hub's API answers on the older kind of address alone: the name lets the device find that one)
      final hub = hubFrom(
        service: 'pos-hub1',
        addresses: ['fe80::1', 'fd12::5'],
        hostname: 'pos-hub1.local.',
        port: 8000,
      );
      expect(hub?.address, 'http://pos-hub1.local:8000');
    });

    test('with neither, an address of the newer kind goes between brackets', () {
      final hub = hubFrom(service: 'pos-hub1', addresses: ['fe80::1', 'fd12::5'], port: 8000);
      expect(hub?.address, 'http://[fd12::5]:8000');
    });

    test('an address that only holds on one cable is not kept', () {
      expect(hubFrom(service: 'pos-hub1', addresses: ['fe80::1'], port: 8000), isNull);
      final named = hubFrom(service: 'pos-hub1', addresses: ['fe80::1'], hostname: 'pos-hub1.local.', port: 8000);
      expect(named?.address, 'http://pos-hub1.local:8000');
    });

    test('a thing that says it is a hub out on the internet is not offered', () {
      expect(hubFrom(service: 'hub', addresses: ['8.8.8.8'], port: 8000), isNull);
      expect(hubFrom(service: 'hub', addresses: [], hostname: 'hub.example.com', port: 8000), isNull);
      expect(hubFrom(service: 'hub', addresses: ['10.0.0.5'], port: 0), isNull);
      expect(hubFrom(service: 'hub', addresses: ['10.0.0.5'], port: 70000), isNull);
    });

    test('a hub that does not say what it goes by is named as the machine is', () {
      expect(hubFrom(service: 'pos-hub2', addresses: ['10.0.0.5'], port: 8000)?.name, 'pos-hub2');
      // a name that is no machine's name is not taken from what was said
      final odd = hubFrom(service: 'pos-hub2', addresses: ['10.0.0.5'], port: 8000, attributes: {'node': 'a b\nc'});
      expect(odd?.name, 'pos-hub2');
    });

    test('a long or odd name of the service is cut to what a button can say', () {
      final hub = hubFrom(service: '  Kitchen\u0007 hub ${'x' * 80}', addresses: ['10.0.0.5'], port: 8000);
      expect(hub!.name.length, lessThanOrEqualTo(40));
      expect(hub.name, startsWith('Kitchen hub'));
    });
  });

  group('the hubs in the order they are offered', () {
    test('by their names as people count them: hub 2 before hub 10', () {
      const hubs = [
        FoundHub(name: 'pos-hub10', address: 'http://10.0.0.10:8000'),
        FoundHub(name: 'pos-hub2', address: 'http://10.0.0.2:8000'),
        FoundHub(name: 'pos-hub1', address: 'http://10.0.0.1:8000'),
      ];
      expect([for (final hub in inOrder(hubs)) hub.name], ['pos-hub1', 'pos-hub2', 'pos-hub10']);
    });

    test('a hub found twice (two addresses of one machine) is offered once', () {
      const hubs = [
        FoundHub(name: 'pos-hub1', address: 'http://10.0.0.1:8000'),
        FoundHub(name: 'pos-hub1', address: 'http://10.0.0.1:8000'),
      ];
      expect(inOrder(hubs), hasLength(1));
    });
  });

  group('the addresses a terminal keeps', () {
    const hub1 = FoundHub(name: 'pos-hub1', address: 'http://172.19.1.179:8000');
    const hub2 = FoundHub(name: 'pos-hub2', address: 'http://172.19.1.180:8000');

    test('a found hub is among them however its address was typed', () {
      expect(holds('', hub1), isFalse);
      expect(holds('http://172.19.1.179:8000', hub1), isTrue);
      expect(holds('172.19.1.179:8000/\nhttps://pos.example.com', hub1), isTrue);
      expect(holds('Http://172.19.1.179:8000', hub1), isTrue);
      expect(holds('http://172.19.1.179:8001', hub1), isFalse);
      expect(holds('https://172.19.1.179:8000', hub1), isFalse);
    });

    test('a hub goes into an empty box as its only line', () {
      expect(withHub('', hub1), 'http://172.19.1.179:8000');
      expect(withHub('  \n', hub1), 'http://172.19.1.179:8000');
    });

    test('a second hub goes after the first, and both stay before the cloud', () {
      expect(withHub('http://172.19.1.179:8000', hub2), 'http://172.19.1.179:8000\nhttp://172.19.1.180:8000');
      expect(
        withHub('http://172.19.1.179:8000\nhttps://pos.example.com', hub2),
        'http://172.19.1.179:8000\nhttp://172.19.1.180:8000\nhttps://pos.example.com',
      );
      expect(withHub('https://pos.example.com', hub1), 'http://172.19.1.179:8000\nhttps://pos.example.com');
    });

    test('the first hub goes over its standby when the standby was put in first', () {
      const found = [hub1, hub2];
      expect(
        withHub('http://172.19.1.180:8000', hub1, among: found),
        'http://172.19.1.179:8000\nhttp://172.19.1.180:8000',
      );
      // the lines that stand keep their order: one typed by hand stays first
      expect(
        withHub('http://10.0.0.5:8000\n172.19.1.180:8000\nhttps://pos.example.com', hub1, among: found),
        'http://10.0.0.5:8000\nhttp://172.19.1.179:8000\n172.19.1.180:8000\nhttps://pos.example.com',
      );
      // (and the standby still goes after the first hub)
      expect(
        withHub('http://172.19.1.179:8000', hub2, among: found),
        'http://172.19.1.179:8000\nhttp://172.19.1.180:8000',
      );
      // a line that is no hub of those found says nothing about the order
      expect(withHub('http://172.19.1.180:8000', hub1), 'http://172.19.1.180:8000\nhttp://172.19.1.179:8000');
    });

    test('a hub that is there already is not put there twice', () {
      expect(withHub('172.19.1.179:8000', hub1), '172.19.1.179:8000');
    });

    test('taking a hub off takes its line and leaves the others as they were typed', () {
      expect(
        withoutHub('172.19.1.179:8000\nhttp://172.19.1.180:8000\nhttps://pos.example.com', hub1),
        'http://172.19.1.180:8000\nhttps://pos.example.com',
      );
      expect(withoutHub('http://172.19.1.180:8000', hub1), 'http://172.19.1.180:8000');
      expect(withoutHub('http://172.19.1.179:8000', hub1), '');
    });
  });

  group('looking, with the system\'s own search behind it', () {
    late FakeBrowse browse;
    late BonjourSearch search;

    BonsoirService service(String name, {List<String> at = const [], Map<String, String> says = const {}}) =>
        BonsoirService.ignoreNorms(name: name, type: hubServiceType, port: 8000, hostAddresses: at, attributes: says);

    setUp(() {
      browse = FakeBrowse();
      search = BonjourSearch(open: (_) => browse, quiet: const Duration(seconds: 5));
    });

    tearDown(() => search.stop());

    test('it looks for the kind of service the hub says it is', () async {
      String? asked;
      final other = BonjourSearch(
        open: (type) {
          asked = type;
          return browse;
        },
      );
      await other.start();
      expect(asked, '_pos-hub._tcp');
      other.stop();
    });

    test('a hub that is found is asked where it is, and offered once it says', () async {
      await search.start();
      expect(search.value.hubs, isEmpty);
      expect(search.value.looking, isTrue);
      browse.say(BonsoirDiscoveryServiceFoundEvent(service: service('pos-hub1')));
      await pumpEventQueue();
      expect(browse.resolved.single.name, 'pos-hub1');
      expect(search.value.hubs, isEmpty); // not before it has an address
      browse.say(BonsoirDiscoveryServiceResolvedEvent(service: service('pos-hub1', at: ['172.19.1.179'])));
      await pumpEventQueue();
      expect(search.value.hubs, [const FoundHub(name: 'pos-hub1', address: 'http://172.19.1.179:8000')]);
      expect(search.value.looking, isFalse);
    });

    test('a hub that leaves the network is offered no more', () async {
      await search.start();
      browse.say(BonsoirDiscoveryServiceResolvedEvent(service: service('pos-hub1', at: ['172.19.1.179'])));
      browse.say(BonsoirDiscoveryServiceResolvedEvent(service: service('pos-hub2', at: ['172.19.1.180'])));
      await pumpEventQueue();
      expect(search.value.hubs, hasLength(2));
      browse.say(BonsoirDiscoveryServiceLostEvent(service: service('pos-hub1')));
      await pumpEventQueue();
      expect([for (final hub in search.value.hubs) hub.name], ['pos-hub2']);
    });

    test('a hub that moved is offered at its new address', () async {
      await search.start();
      browse.say(BonsoirDiscoveryServiceResolvedEvent(service: service('pos-hub1', at: ['172.19.1.179'])));
      browse.say(BonsoirDiscoveryServiceUpdatedEvent(service: service('pos-hub1', at: ['172.19.1.200'])));
      await pumpEventQueue();
      expect(search.value.hubs.single.address, 'http://172.19.1.200:8000');
    });

    test('with nothing found after a while it says so, and goes on looking', () async {
      final soon = BonjourSearch(open: (_) => browse, quiet: const Duration(milliseconds: 20));
      addTearDown(soon.stop);
      await soon.start();
      expect(soon.value.looking, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(soon.value.looking, isFalse);
      expect(soon.value.trouble, isNull);
      browse.say(BonsoirDiscoveryServiceResolvedEvent(service: service('pos-hub1', at: ['172.19.1.179'])));
      await pumpEventQueue();
      expect(soon.value.hubs, hasLength(1));
    });

    test('a device that may not look says so, and nothing is thrown', () async {
      await search.start();
      browse.fail(const SocketException('Local network access was refused'));
      await pumpEventQueue();
      // (with the way on, and none of the device's own words for it)
      expect(
        search.value.trouble,
        "This device could not look for hubs on its network: allow it in the device's settings, or type the address "
        'below.',
      );
      expect(search.value.looking, isFalse);
    });

    test('a system with no search at all says so too', () async {
      final none = BonjourSearch(open: (_) => throw UnsupportedError('no such plugin'));
      await none.start();
      expect(none.value.trouble, isNotNull);
      none.stop();
    });

    test('once stopped, the search is let go and nothing more is said', () async {
      await search.start();
      var told = 0;
      search.addListener(() => told++);
      search.stop();
      await pumpEventQueue();
      expect(browse.stopped, isTrue);
      browse.say(BonsoirDiscoveryServiceResolvedEvent(service: service('pos-hub1', at: ['172.19.1.179'])));
      await pumpEventQueue();
      expect(told, 0);
      expect(search.value.hubs, isEmpty);
    });

    test('a search stopped before the system was ready is still let go', () async {
      final slow = SlowBrowse();
      final early = BonjourSearch(open: (_) => slow);
      final starting = early.start();
      early.stop();
      slow.ready.complete();
      await starting;
      expect(slow.started, isFalse);
      expect(slow.stopped, isTrue);
    });
  });
}

/// The system's search as the app sees it, in the test's hands.
class FakeBrowse implements HubBrowse {
  final _events = StreamController<BonsoirDiscoveryEvent>.broadcast();
  final resolved = <BonsoirService>[];
  bool started = false;
  bool stopped = false;

  void say(BonsoirDiscoveryEvent event) => _events.add(event);
  void fail(Object error) => _events.addError(error);

  @override
  Future<void> initialize() async {}

  @override
  Stream<BonsoirDiscoveryEvent> get events => _events.stream;

  @override
  Future<void> start() async => started = true;

  @override
  Future<void> resolve(BonsoirService service) async => resolved.add(service);

  // (the stream stays open: what the system still says after the search was let go must change nothing)
  @override
  Future<void> stop() async => stopped = true;
}

/// A search whose system takes its time to be ready.
class SlowBrowse extends FakeBrowse {
  final ready = Completer<void>();

  @override
  Future<void> initialize() => ready.future;
}
