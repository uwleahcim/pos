import 'dart:convert';
import 'dart:io' show HandshakeException, HttpClient, SecurityContext;

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'local_network.dart';

/// The hub's https on the restaurant's network (docs/tls.md).
///
/// A hub has no name on the internet, so no company vouches for its certificate. Instead each location has an
/// authority of its own, made from the hub's secret and the same on every hub of the location, and a screen
/// takes it from its hub once (`GET /screens/tls`, also in `GET /screens/me` and in the answer to an
/// enrollment). From then on the screen reaches every address of the restaurant's network over https, on the
/// port the hub named, trusting that authority **and no other**: not the system's list, not a certificate a
/// guest network's sign-in page shows. An address out on the internet (the cloud) is reached with the
/// system's own trust, as before.
class HubAuthority {
  const HubAuthority({required this.ca, required this.port, this.fingerprint = ''});

  /// The authority's certificate, as PEM.
  final String ca;

  /// The port the hub answers https on (8443).
  final int port;

  /// The SHA-256 of the authority's certificate, as `hubctl tls` shows it: what a manager checks once.
  final String fingerprint;

  /// What the hub said (`tls` in its answers), or null when it said none or what it said is not one.
  static HubAuthority? fromJson(Object? json) {
    if (json is! Map) return null;
    final ca = json['ca'];
    final port = json['port'];
    if (ca is! String || !ca.contains('-----BEGIN CERTIFICATE-----') || port is! int || port <= 0 || port > 65535) {
      return null;
    }
    final fingerprint = json['fingerprint'];
    return HubAuthority(ca: ca, port: port, fingerprint: fingerprint is String ? fingerprint : '');
  }

  /// The fingerprint's first eight pairs, as a line of Settings shows it.
  String get shortFingerprint {
    final pairs = fingerprint.split(':');
    return pairs.length <= 8 ? fingerprint : '${pairs.take(8).join(':')}…';
  }
}

/// The address a call to [url] goes to once this screen holds the location's authority: an address of the
/// restaurant's own network, in plain http, is reached over https on [port]; an https one of the network's own
/// is reached as it was typed. Null for an address out on the internet: that one is the system's to trust.
Uri? overTls(Uri url, int port) {
  if (!isLocalHost(url.host)) return null;
  if (url.isScheme('https')) return url;
  if (!url.isScheme('http')) return null;
  return url.replace(scheme: 'https', port: port);
}

/// How long a connection to the hub that no call is on is kept before this screen lets go of it, at a hub
/// that does not say how long it keeps one itself: less than any such hub does (5 seconds), so it is always
/// the screen that closes. A hub that closed an idle https connection first did not reach the screen with
/// it: the next call went out on the connection the hub had let go of, was never answered, and ran out of
/// time ("no backend answers"), at every call that came more than five seconds after the one before.
const idleFor = Duration(seconds: 3);

/// How much sooner than the hub this screen lets go of an idle connection, where the hub says how long it
/// keeps one ([keptFor]).
const idleAhead = Duration(seconds: 15);

/// How long this screen keeps a connection no call is on, by what the hub's answer said of it (its
/// `Keep-Alive` header, `timeout=75`): [idleAhead] less than the hub does, so the screen still closes first
/// and the next tap, a minute after the last, goes out on a connection that is open already instead of
/// making one. [idleFor] from a hub that says nothing, or names less than twice [idleAhead].
Duration keptFor(String? keepAlive) {
  final said = RegExp(r'(?:^|[,;\s])timeout\s*=\s*(\d{1,5})(?:$|[,;\s])').firstMatch(keepAlive?.toLowerCase() ?? '');
  final hub = Duration(seconds: said == null ? 0 : int.parse(said.group(1)!));
  return hub >= idleAhead * 2 ? hub - idleAhead : idleFor;
}

/// The client of [trustingClient]: it goes by what each answer says of how long the hub keeps a connection
/// ([keptFor]). The answer's head is read before its body is through, so the connection the answer came on
/// is kept by the new word already.
class _Trusting extends IOClient {
  _Trusting(this._client) : super(_client);

  final HttpClient _client;

  @override
  Future<IOStreamedResponse> send(http.BaseRequest request) async {
    final response = await super.send(request);
    final keep = keptFor(response.headers['keep-alive']);
    if (_client.idleTimeout != keep) _client.idleTimeout = keep;
    return response;
  }
}

/// A client that trusts the location's authority [caPem] and nothing else.
http.Client trustingClient(String caPem) {
  final context = SecurityContext(withTrustedRoots: false)..setTrustedCertificatesBytes(utf8.encode(caPem));
  final client = HttpClient(context: context)
    ..idleTimeout = idleFor
    // a certificate the system turned away is never let through: it is only looked at, to say why
    ..badCertificateCallback = (certificate, host, port) {
      noteTurnedAway(host, port, from: certificate.startValidity, until: certificate.endValidity);
      return false;
    };
  return _Trusting(client);
}

/// From when until when the certificate last turned away at each address ("host:port") is good, as the
/// system handed it to [trustingClient]. [datedOut] takes it with the failure it explains.
final _turnedAway = <String, (DateTime, DateTime)>{};

/// Notes that the system turned a certificate away at [host]:[port] that is good [from] a moment [until]
/// another.
void noteTurnedAway(String host, int port, {required DateTime from, required DateTime until}) =>
    _turnedAway['$host:$port'] = (from, until);

/// Whether a handshake that failed, at [url], was about the certificate's dates alone: it is not good at
/// [now], the date and time this device has. A hub's certificate is good from an hour before the hub made
/// it, for 397 days, and the hub makes the next one in the last month of those. To a device with the right
/// date it is neither too early nor too late, so this is said of a device whose own clock is off far more
/// often than of a hub (docs/tls.md, "A device with a wrong date").
///
/// The system's line of the error says it where the system says why: "certificate is not yet valid",
/// "certificate has expired". Where it names another fault (no known issuer, self signed), that is believed:
/// whose certificate it is comes before its dates. A Mac, an iPad and an iPhone ask their own check, which
/// answers yes or no and not why: there the dates of the certificate that was turned away are read
/// ([noteTurnedAway]), once, for the failure they came with.
bool datedOut(HandshakeException err, {Uri? url, DateTime? now}) {
  final noted = url == null ? null : _turnedAway.remove('${url.host}:${url.port}');
  final said = '${err.message} ${err.osError?.message ?? ''}'.toLowerCase();
  if (said.contains('not yet valid') || said.contains('has expired')) return true;
  if (said.contains('issuer') || said.contains('self signed') || said.contains('self-signed')) return false;
  if (noted == null || now == null) return false;
  final (from, until) = noted;
  return now.isBefore(from) || now.isAfter(until);
}

/// Why a handshake failed, in the system's words. The error's own are "Handshake error in client", whatever
/// happened.
String handshakeWords(HandshakeException err) {
  final system = err.osError?.message.trim() ?? '';
  return system.isEmpty ? err.message : system;
}

/// [request] once more, to [url]: the same method, headers and body. Only a plain [http.Request] is copied:
/// that is the kind every call of the app's is.
http.Request copiedTo(http.BaseRequest request, Uri url) {
  if (request is! http.Request) {
    throw http.ClientException('this call cannot be sent encrypted, and is not sent in the clear', request.url);
  }
  final copy = http.Request(request.method, url)
    ..headers.addAll(request.headers)
    ..followRedirects = request.followRedirects
    ..maxRedirects = request.maxRedirects
    ..persistentConnection = request.persistentConnection;
  if (request.bodyBytes.isNotEmpty) copy.bodyBytes = request.bodyBytes;
  return copy;
}
