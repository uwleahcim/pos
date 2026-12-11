import 'dart:async';
import 'dart:convert';
import 'dart:io' show InternetAddress, InternetAddressType;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'hub_finder.dart';
import 'local_network.dart';

// A hub on another network (the owner, 2026-12-11: "is there a way to find hubs on remote networks
// automatically?"). docs/finding-hubs.md, "A hub on another network".
//
// The system's own search (hub_finder.dart) is a call to everything on the network the device is on, and a
// router does not pass it on: a tablet on the office Wi-Fi does not hear a hub on the wired network. What
// does reach across is the network's name service, the thing every device already asks where a name is. So
// a terminal's Settings also ask it for the names a location's hubs are given ([hubNames]), and ask whatever
// answers there whether it is a hub (`GET /health`, which a hub answers to anybody on its networks).
//
// This finds a hub wherever the network both knows its name and has a way to it: another network of the
// same router, another building over a private link. It adds no way to a hub, and it keeps nothing: what is
// found is offered beside the box, as a hub that announced itself is.

/// The names a location's hubs are given (`infra/hub/bootstrap.sh` numbers them: `pos-hub1`, its standby
/// `pos-hub2`), and `pos-hub` for a network that gives its hub one name whichever machine it is.
const hubNames = ['pos-hub', 'pos-hub1', 'pos-hub2', 'pos-hub3', 'pos-hub4'];

/// The port a hub's API answers plain http on (`infra/hub/docker-compose.yml`). A hub that announces itself
/// says its port; one found by its name is asked at this one.
const hubPort = 8000;

/// Asks the network's name service where [name] is; throws, as the system's own does, for a name nobody
/// there knows.
typedef AddressesOf = Future<List<InternetAddress>> Function(String name);

/// The hub's API answers on the older kind of address alone (docs/hub-operations.md, "Who reaches the hub").
Future<List<InternetAddress>> _systemSays(String name) => InternetAddress.lookup(name, type: InternetAddressType.IPv4);

/// [own], the search of the system this app runs on, with the asking by name beside it; nothing where the
/// app has no search of its own (no line of hubs there, as before).
HubFinder? withNames(HubFinder? own) => own == null ? null : FindersTogether([own, NamedHubFinder()]);

/// Finds hubs by asking the network's name service for them.
class NamedHubFinder implements HubFinder {
  @override
  HubSearch look() {
    final search = NamedSearch();
    unawaited(search.start());
    return search;
  }
}

/// One search for hubs by their names. It says [HubsFound.looking] until every name was asked once, and
/// asks again every [again] for the names that led to no hub, for as long as it runs: a hub that comes up
/// later is offered when it does.
///
/// A name leads to a hub when the name service says an address of the restaurant's own kind for it
/// (local_network.dart: an answer out on the internet is never asked anything) and what answers there says
/// it is a hub. Nothing it meets is thrown or said as trouble: a network that knows no such name is the
/// usual case, not a fault.
class NamedSearch extends ValueNotifier<HubsFound> implements HubSearch {
  NamedSearch({
    this.names = hubNames,
    AddressesOf? addressesOf,
    http.Client Function()? open,
    this.wait = const Duration(seconds: 2),
    this.again = const Duration(seconds: 15),
  }) : _addressesOf = addressesOf ?? _systemSays,
       _open = open ?? http.Client.new,
       super(const HubsFound(looking: true));

  /// The names asked for.
  final List<String> names;

  /// How long the name service, and then the machine at the address, each get to answer. The first asking
  /// is over within twice this, which is inside the five seconds the system's own search takes to say that
  /// it found nothing ([BonjourSearch.quiet]).
  final Duration wait;

  /// How long until the names that led to no hub are asked for again.
  final Duration again;

  final AddressesOf _addressesOf;
  final http.Client Function() _open;

  http.Client? _client; // the search's own, let go when it stops
  Timer? _next;
  bool _stopped = false;
  bool _asking = false;
  final _hubs = <String, FoundHub>{}; // by the address each answered at
  final _led = <String>{}; // the names that led to a hub: not asked for again

  Future<void> start() async {
    if (_stopped || _client != null) return;
    _client = _open();
    _next = Timer.periodic(again, (_) => unawaited(_round()));
    await _round();
    if (value.looking) _say(looking: false);
  }

  @override
  void stop() {
    if (_stopped) return;
    _stopped = true;
    _next?.cancel();
    _client?.close();
  }

  Future<void> _round() async {
    if (_stopped || _asking) return;
    _asking = true;
    final asked = <String, Future<FoundHub?>>{}; // one machine known by two names is asked once
    try {
      await Future.wait([
        for (final name in names)
          if (!_led.contains(name)) _ask(name, asked),
      ]);
    } finally {
      _asking = false;
    }
  }

  Future<void> _ask(String name, Map<String, Future<FoundHub?>> asked) async {
    final List<InternetAddress> addresses;
    try {
      addresses = await _addressesOf(name).timeout(wait);
    } catch (_) {
      // (a name the network does not know, or a name service that did not answer)
      return;
    }
    for (final address in addresses) {
      if (address.type != InternetAddressType.IPv4) continue;
      final hub = await (asked[address.address] ??= _hubAt(address.address, name));
      if (hub == null) continue;
      _led.add(name);
      if (_hubs[address.address] == hub) continue;
      _hubs[address.address] = hub;
      _say(looking: false);
    }
  }

  /// The hub that answers at [host], or null for anything else there, and for an address the app sends
  /// nothing to in the clear (local_network.dart), which is never asked. Asked aside from the app's own
  /// calls (`PosApi`), which only go to the addresses a terminal keeps, and with nothing of the terminal: no
  /// sign-in, no screen's key, no name.
  Future<FoundHub?> _hubAt(String host, String name) async {
    final url = Uri(scheme: 'http', host: host, port: hubPort, path: '/health');
    final client = _client;
    if (client == null || !plainHttpAllowed(url)) return null;
    try {
      final request = http.Request('GET', url)..followRedirects = false;
      // (one wait for the whole answer: its first word and its last)
      final answer = await client.send(request).then(http.Response.fromStream).timeout(wait);
      if (answer.statusCode != 200) return null;
      final said = jsonDecode(answer.body);
      // (`status` alone is any server's health page; a hub also says which of a location's hubs it is)
      if (said is! Map || said['status'] != 'ok' || said['role'] is! String) return null;
      final node = said['node'];
      return FoundHub(name: node is String && isMachineName(node) ? node : name, address: 'http://$host:$hubPort');
    } catch (_) {
      // (nothing listening there, something that is no hub, an answer that never ended)
      return null;
    }
  }

  void _say({required bool looking}) {
    if (_stopped) return;
    value = HubsFound(hubs: List.unmodifiable(inOrder(_hubs.values)), looking: looking);
  }
}
