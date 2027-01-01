import 'dart:async';
import 'dart:io' show InternetAddress, InternetAddressType, Platform;

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';

import 'local_network.dart';
import 'words.dart';

// Hubs found on the network (the owner, 2026-12-05: "Backend address should have a method to auto discover
// hubs on the same network"). docs/finding-hubs.md.
//
// A hub says on the restaurant's network that it is one: avahi, on the hub's machine, announces a service of
// the kind [hubServiceType] on the API's port (infra/hub/hubctl, `announced`). A terminal's Settings look
// for that kind with the system's own search (Bonjour on an iPhone, an iPad and a Mac, NSD on Android) and
// offer what they find beside the box the addresses are typed in. Nothing found is ever kept by itself: a
// found hub is an address the person puts into the box with a tap, and the box is kept with Save.

/// The kind of service a hub says it is. The same words stand in the file avahi reads on the hub
/// (infra/hub/hubctl and bootstrap.sh) and in the two Info.plist files, which name every kind of service an
/// app of Apple's may look for; test/platform_settings_test.dart keeps the four together.
const hubServiceType = '_pos-hub._tcp';

/// A hub found on the network: the [name] it goes by (`pos-hub1`) and the [address] its API answers at,
/// written as a terminal keeps a backend's address (`http://172.19.1.179:8000`).
@immutable
class FoundHub {
  const FoundHub({required this.name, required this.address});
  final String name;
  final String address;

  @override
  bool operator ==(Object other) => other is FoundHub && other.name == name && other.address == address;

  @override
  int get hashCode => Object.hash(name, address);

  @override
  String toString() => '$name at $address';
}

/// How a search stands: the [hubs] found so far, in the order they are offered; whether it is still in its
/// first moments with nothing found ([looking]); and, when the device could not look at all, why ([trouble]).
@immutable
class HubsFound {
  const HubsFound({this.hubs = const [], this.looking = false, this.trouble});
  final List<FoundHub> hubs;
  final bool looking;
  final String? trouble;
}

/// Looks for hubs on the network this device is on.
abstract class HubFinder {
  /// Starts looking. What is found comes and goes on the search for as long as it runs; whoever started it
  /// stops it.
  HubSearch look();

  /// The finder of the system this app runs on; none where the app has no search to ask.
  static HubFinder? forPlatform() =>
      !kIsWeb && (Platform.isIOS || Platform.isMacOS || Platform.isAndroid) ? BonjourHubFinder() : null;
}

/// A search that runs: what it has found, kept up to date, until it is stopped.
abstract class HubSearch implements ValueListenable<HubsFound> {
  void stop();
}

/// Several ways of looking, as one finder: what any of them finds is offered, each hub once.
class FindersTogether implements HubFinder {
  const FindersTogether(this.finders);
  final List<HubFinder> finders;

  @override
  HubSearch look() => _SearchesTogether([for (final finder in finders) finder.look()]);
}

/// The searches of [FindersTogether], as one. It is looking for as long as any of them is and none has found
/// a hub; a way that could not look says so through the whole, which matters only while nothing is found
/// (the line of hubs shows what was found before it shows why it could not look).
class _SearchesTogether extends ValueNotifier<HubsFound> implements HubSearch {
  _SearchesTogether(this._searches) : super(_whole(_searches)) {
    for (final search in _searches) {
      search.addListener(_heard);
    }
  }

  final List<HubSearch> _searches;
  bool _stopped = false;

  static HubsFound _whole(List<HubSearch> searches) {
    final hubs = inOrder([for (final search in searches) ...search.value.hubs]);
    return HubsFound(
      hubs: List.unmodifiable(hubs),
      looking: hubs.isEmpty && searches.any((search) => search.value.looking),
      trouble: [for (final search in searches) search.value.trouble].nonNulls.firstOrNull,
    );
  }

  void _heard() {
    if (_stopped) return;
    final next = _whole(_searches);
    if (listEquals(next.hubs, value.hubs) && next.looking == value.looking && next.trouble == value.trouble) return;
    value = next;
  }

  @override
  void stop() {
    if (_stopped) return;
    _stopped = true;
    for (final search in _searches) {
      search.removeListener(_heard);
      search.stop();
    }
  }
}

/// What something that says it is a hub turns into, or null for what is not offered.
///
/// The address is one the app sends plain http to (local_network.dart): of the addresses the hub's machine
/// has, the first of the restaurant's own kind (172.19.1.179), which is the kind the hub's API answers on
/// (docs/hub-operations.md, "Who reaches the hub"). Else the name the machine answers to (`pos-hub1.local`),
/// which the device's system turns into whichever address works. Else one of the newer kind that holds
/// beyond one cable (not `fe80::`, which means nothing without the name of the device's own link). The name
/// is the one the hub goes by ([attributes]' `node`), or the name its machine announced itself under.
FoundHub? hubFrom({
  required String service,
  required List<String> addresses,
  String? hostname,
  required int port,
  Map<String, String> attributes = const {},
}) {
  if (port < 1 || port > 65535) return null;
  final host = _hostOf(addresses, hostname);
  if (host == null) return null;
  final node = attributes['node'] ?? '';
  final name = isMachineName(node) ? node : _said(service);
  return FoundHub(name: name.isEmpty ? host : name, address: 'http://$host:$port');
}

/// Whether [name] is one a machine can have on a network (`pos-hub1`): what a hub's own word for its name
/// has to be before it is put on a button.
bool isMachineName(String name) => _machineName.hasMatch(name);

final _machineName = RegExp(r'^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$');

/// A name as it was announced, fit to be said on a button: one line, no longer than 40 letters.
String _said(String name) {
  final plain = name.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
  return cut(plain, 40).trim();
}

String? _hostOf(List<String> addresses, String? hostname) {
  String? newer;
  for (final raw in addresses) {
    final address = InternetAddress.tryParse(raw.split('%').first);
    if (address == null || !isLocalHost(address.address)) continue;
    if (address.type == InternetAddressType.IPv4) return address.address;
    if (address.isLinkLocal || address.isLoopback) continue;
    newer ??= '[${address.address}]';
  }
  var name = (hostname ?? '').toLowerCase();
  if (name.endsWith('.')) name = name.substring(0, name.length - 1);
  return name.endsWith('.local') && isLocalHost(name) ? name : newer;
}

/// [hubs] as they are offered: each once, by name as people count (`pos-hub2` before `pos-hub10`), which
/// puts a location's first hub before its standby.
List<FoundHub> inOrder(Iterable<FoundHub> hubs) => {...hubs}.toList()
  ..sort((a, b) {
    final byName = _natural(a.name.toLowerCase(), b.name.toLowerCase());
    return byName != 0 ? byName : a.address.compareTo(b.address);
  });

final _run = RegExp(r'\d+|\D+');

int _natural(String a, String b) {
  final left = [for (final m in _run.allMatches(a)) m[0]!];
  final right = [for (final m in _run.allMatches(b)) m[0]!];
  for (var i = 0; i < left.length && i < right.length; i++) {
    final x = BigInt.tryParse(left[i]), y = BigInt.tryParse(right[i]);
    final order = x != null && y != null ? x.compareTo(y) : left[i].compareTo(right[i]);
    if (order != 0) return order;
  }
  return left.length.compareTo(right.length);
}

/// A line of the addresses as it was typed, read as Settings keep it; null for what is no address.
Uri? _lineUrl(String line) {
  if (line.trim().isEmpty) return null;
  final url = Uri.tryParse(withScheme(line.trim()));
  return url == null || url.host.isEmpty ? null : url;
}

bool _same(Uri? a, Uri? b) =>
    a != null && b != null && a.scheme == b.scheme && a.host.toLowerCase() == b.host.toLowerCase() && a.port == b.port;

List<String> _lines(String typed) => [
  for (final line in typed.split('\n'))
    if (line.trim().isNotEmpty) line.trim(),
];

/// Whether [hub] is among the backend addresses as they stand in the box ([typed], one a line), however
/// its line was typed (`172.19.1.179:8000/` is `http://172.19.1.179:8000`).
bool holds(String typed, FoundHub hub) {
  final url = Uri.tryParse(hub.address);
  return _lines(typed).any((line) => _same(_lineUrl(line), url));
}

/// The box's addresses with [hub] among them. The order of the lines is the order a terminal tries them in:
/// hub, standby hub, then the cloud. So a hub goes over the first line that is a later hub of those found
/// ([among]: `pos-hub1` over `pos-hub2`, whichever was put in first), else after the addresses of the
/// restaurant's own network and before the first one out there (the cloud). The lines that stand keep
/// their order, and nothing changes when the hub is there already.
String withHub(String typed, FoundHub hub, {Iterable<FoundHub> among = const []}) {
  if (holds(typed, hub)) return typed;
  final lines = _lines(typed);
  final name = hub.name.toLowerCase();
  var at = lines.indexWhere((line) {
    final url = _lineUrl(line);
    return among.any(
      (later) => _natural(name, later.name.toLowerCase()) < 0 && _same(url, Uri.tryParse(later.address)),
    );
  });
  if (at < 0) {
    at = lines.indexWhere((line) {
      final url = _lineUrl(line);
      return url != null && !isLocalHost(url.host);
    });
  }
  lines.insert(at < 0 ? lines.length : at, hub.address);
  return lines.join('\n');
}

/// The box's addresses without [hub]: its line goes, the others stay as they were typed.
String withoutHub(String typed, FoundHub hub) {
  final url = Uri.tryParse(hub.address);
  return _lines(typed).where((line) => !_same(_lineUrl(line), url)).join('\n');
}

/// The system's search for one kind of service, as [BonjourSearch] uses it: the part of the `bonsoir`
/// package the app needs, so a test can stand in for the system.
abstract class HubBrowse {
  Future<void> initialize();
  Stream<BonsoirDiscoveryEvent> get events;
  Future<void> start();

  /// Asks where a service that was found is: its addresses come with a later event.
  Future<void> resolve(BonsoirService service);
  Future<void> stop();
}

class _BonsoirBrowse implements HubBrowse {
  _BonsoirBrowse(String type) : _discovery = BonsoirDiscovery(type: type, printLogs: false);
  final BonsoirDiscovery _discovery;

  @override
  Future<void> initialize() => _discovery.initialize();

  @override
  Stream<BonsoirDiscoveryEvent> get events => _discovery.eventStream!;

  @override
  Future<void> start() => _discovery.start();

  @override
  Future<void> resolve(BonsoirService service) => service.resolve(_discovery.serviceResolver);

  @override
  Future<void> stop() => _discovery.stop();
}

/// Finds hubs with the system's own search: Bonjour on Apple's systems, NSD on Android.
class BonjourHubFinder implements HubFinder {
  @override
  HubSearch look() {
    final search = BonjourSearch();
    unawaited(search.start());
    return search;
  }
}

/// One search for hubs. It says [HubsFound.looking] until a hub is found or [quiet] has passed, and goes on
/// looking after that for as long as it runs: a hub that comes up later is offered when it does.
///
/// Nothing it meets is thrown: a device that may not look at its network (an iPhone whose owner said no to
/// the question about the local network), or a system with no search, says so in [HubsFound.trouble].
class BonjourSearch extends ValueNotifier<HubsFound> implements HubSearch {
  BonjourSearch({HubBrowse Function(String type)? open, this.quiet = const Duration(seconds: 5)})
    : _open = open ?? _BonsoirBrowse.new,
      super(const HubsFound(looking: true));

  final HubBrowse Function(String type) _open;

  /// How long nothing may be found before the search says so.
  final Duration quiet;

  HubBrowse? _browse;
  bool _ready = false; // the system's search was set up: from then on it has to be let go
  StreamSubscription<BonsoirDiscoveryEvent>? _events;
  Timer? _settle;
  bool _stopped = false;
  final _byService = <String, FoundHub>{}; // by the name each announced itself under

  Future<void> start() async {
    if (_stopped || _browse != null) return;
    final HubBrowse browse;
    try {
      browse = _open(hubServiceType);
    } on Object {
      _failed();
      return;
    }
    _browse = browse;
    _settle = Timer(quiet, () {
      if (!_stopped && value.looking) _say(looking: false);
    });
    try {
      await browse.initialize();
      _ready = true;
      if (_stopped) {
        await _letGo(browse);
        return;
      }
      _events = browse.events.listen(_heard, onError: (Object _) => _failed());
      await browse.start();
    } on Object {
      _failed();
    }
  }

  @override
  void stop() {
    if (_stopped) return;
    _stopped = true;
    _settle?.cancel();
    unawaited(_events?.cancel());
    _events = null;
    final browse = _browse;
    if (browse != null && _ready) unawaited(_letGo(browse));
  }

  Future<void> _letGo(HubBrowse browse) async {
    try {
      await browse.stop();
    } catch (_) {
      // (a search the system already ended)
    }
  }

  void _heard(BonsoirDiscoveryEvent event) {
    if (_stopped) return;
    switch (event) {
      case BonsoirDiscoveryServiceFoundEvent(:final service):
        if (service.hostAddresses.isNotEmpty) {
          _take(service);
        } else {
          unawaited(_browse?.resolve(service).catchError((Object _) {}));
        }
      case BonsoirDiscoveryServiceResolvedEvent(:final service) || BonsoirDiscoveryServiceUpdatedEvent(:final service):
        _take(service);
      case BonsoirDiscoveryServiceLostEvent(:final service):
        if (_byService.remove(service.name) != null) _say();
      default:
        break;
    }
  }

  void _take(BonsoirService service) {
    final hub = hubFrom(
      service: service.name,
      addresses: service.hostAddresses,
      hostname: service.hostname,
      port: service.port,
      attributes: service.attributes,
    );
    if (hub == null) {
      if (_byService.remove(service.name) != null) _say();
      return;
    }
    if (_byService[service.name] == hub) return;
    _byService[service.name] = hub;
    _say(looking: false);
  }

  void _failed() {
    if (_stopped) return;
    _say(
      looking: false,
      trouble:
          "This device could not look for hubs on its network: allow it in the device's settings, or type the address "
          'below.',
    );
  }

  void _say({bool? looking, String? trouble}) {
    if (_stopped) return;
    value = HubsFound(
      hubs: List.unmodifiable(inOrder(_byService.values)),
      looking: looking ?? value.looking,
      trouble: trouble ?? value.trouble,
    );
  }
}
