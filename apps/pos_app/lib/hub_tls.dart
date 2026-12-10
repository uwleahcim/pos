import 'dart:convert';
import 'dart:io' show HttpClient, SecurityContext;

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

/// How long a connection to the hub that no call is on is kept before this screen lets go of it: less than
/// any hub keeps one (5 seconds before the hub kept them for longer than a screen does; `KEEP_ALIVE` in
/// `pos.serve`), so it is always the screen that closes. A hub that closed an idle https connection first
/// did not reach the screen with it: the next call went out on the connection the hub had let go of, was
/// never answered, and ran out of time ("no backend answers"), at every call that came more than five
/// seconds after the one before.
const idleFor = Duration(seconds: 3);

/// A client that trusts the location's authority [caPem] and nothing else.
http.Client trustingClient(String caPem) {
  final context = SecurityContext(withTrustedRoots: false)..setTrustedCertificatesBytes(utf8.encode(caPem));
  final client = HttpClient(context: context)
    ..idleTimeout = idleFor
    // a certificate the authority did not sign is turned away, never asked about
    ..badCertificateCallback = ((_, _, _) => false);
  return IOClient(client);
}

/// The client a call in plain http goes out through: the system's, letting go of an idle connection as the
/// trusting one does ([idleFor]).
http.Client plainClient() => IOClient(HttpClient()..idleTimeout = idleFor);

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
