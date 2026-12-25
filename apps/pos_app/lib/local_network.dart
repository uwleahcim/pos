import 'dart:io' show InternetAddress;

import 'package:http/http.dart' as http;

/// Plain http is for the restaurant's own network. The hub answers plain http on the LAN, and every call
/// carries who is signed in: sent in the clear to an address out on the internet, a sign-in and the orders
/// behind it are anybody's on the way. An address out there is reached with https or not at all.
///
/// The app keeps to this itself, in the one client every call goes out through ([PosApi]). The systems'
/// own switches cannot: the app's calls are Dart's, which do not go through Android's network security
/// settings or Apple's App Transport Security, and Android's settings can name a host but not a network
/// (docs/security.md, "Plain http").
bool plainHttpAllowed(Uri url) => !url.isScheme('http') || isLocalHost(url.host);

/// Whether [host] is on the restaurant's own network, as far as its name or address says:
///
/// - an address of a private network (10.x, 172.16 to 172.31, 192.168.x; fc00::/7), of this device itself
///   (127.x, ::1), of a link with no router (169.254.x, fe80::/10), or of a private overlay network
///   (100.64.0.0/10);
/// - a name of the network's own: one word that starts with a letter (`hub`, `pos-hub1`, `localhost`), or
///   one ending in `.local` (as a hub announces itself), `.lan`, `.home.arpa` or `.internal` (`1hub.local`
///   too: with such an ending no system reads it as a number).
///
/// Anything else is out there. That includes whatever is neither a name nor an address as people write
/// one (`3405803785`, `0x0a.0.0.1`): the system might read such a thing as an address after all. And a
/// name with a `%` in it (`hub%25.example.com`, or `café.example.com`, which arrives here as
/// `caf%C3%A9.example.com`): what stands before the `%` is not the name the call would go to.
bool isLocalHost(String host) {
  var name = host.toLowerCase();
  if (name.endsWith('.')) name = name.substring(0, name.length - 1);
  // An IPv6 address may name its link after a % (fe80::1%eth0), and only an address may: it is the colon
  // that says this is one.
  final address = InternetAddress.tryParse(name.contains(':') ? name.split('%').first : name);
  if (address != null) return _local(address.rawAddress);
  if (!_hostName.hasMatch(name)) return false;
  if (!name.contains('.')) return !name.startsWith(_digit);
  return _ownEndings.any(name.endsWith);
}

/// Labels of letters, digits and hyphens.
final _hostName = RegExp(r'^[a-z0-9][a-z0-9-]*(\.[a-z0-9-]+)*$');
final _digit = RegExp('[0-9]');
const _ownEndings = ['.local', '.lan', '.home.arpa', '.internal'];

bool _local(List<int> bytes) {
  if (bytes.length == 4) {
    final a = bytes[0], b = bytes[1];
    return a == 10 ||
        a == 127 ||
        (a == 172 && b >= 16 && b <= 31) ||
        (a == 192 && b == 168) ||
        (a == 169 && b == 254) ||
        (a == 100 && b >= 64 && b <= 127);
  }
  if (bytes.length != 16) return false;
  final head = bytes.sublist(0, 10);
  if (head.every((byte) => byte == 0)) {
    // an IPv4 address written as an IPv6 one (::ffff:10.0.0.5), and this device itself (::1)
    if (bytes[10] == 0xff && bytes[11] == 0xff) return _local(bytes.sublist(12));
    return bytes.sublist(10, 15).every((byte) => byte == 0) && bytes[15] == 1;
  }
  return (bytes[0] & 0xfe) == 0xfc || (bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80);
}

/// A backend address as Settings keeps it: its `http://` or `https://` in small letters however it was
/// typed (a tablet's keyboard starts a line with a capital: `Http://…`), and `http://` before an address
/// typed with neither.
String withScheme(String typed) {
  final scheme = _scheme.firstMatch(typed);
  if (scheme == null) return 'http://$typed';
  return scheme[0]!.toLowerCase() + typed.substring(scheme.end);
}

final _scheme = RegExp('^https?://', caseSensitive: false);

/// Of the backend addresses as they are typed in Settings (read as Settings keeps them: [withScheme]),
/// the hosts the app will not send anything to: plain http, and not on the local network.
List<String> notLocal(Iterable<String> typed) {
  final hosts = <String>[];
  for (final line in typed) {
    if (line.trim().isEmpty) continue;
    final url = Uri.tryParse(withScheme(line.trim()));
    if (url != null && url.host.isNotEmpty && !plainHttpAllowed(url)) hosts.add(url.host);
  }
  return hosts;
}

/// Whether a line typed in Settings is an address at all, read as Settings keeps it ([withScheme]): the
/// system can read it, there is a host in it, and no blank. Two addresses on one line, a note after the
/// port and a letter O for a zero are none (`http://192.168.1.10:8000 192.168.1.11:8000`, `… (hub)`,
/// `…:8OOO`): the system refuses to read any of them, and did so where the app started, before its first
/// frame, at every start from then on.
bool isAddress(String typed) {
  final line = typed.trim();
  if (line.isEmpty || line.contains(_blank)) return false;
  final url = Uri.tryParse(withScheme(line));
  return url != null && url.host.isNotEmpty;
}

final _blank = RegExp(r'\s');

/// A call was not sent: it would have gone in the clear to an address that is not on the local network.
/// Its words say "refused", which is how [PosApi] knows that nothing of the call ever left the device.
class NotLocalException extends http.ClientException {
  NotLocalException(Uri url)
    : super(
        "refused by the POS itself: plain http is for the restaurant's own network, and ${url.host} is not "
        'on it. An address outside it is typed with https://',
        url,
      );
}

/// A call over https to the restaurant's own network was not sent: the certificate that answered is not one
/// the location's authority signed for that address (hub_tls.dart; docs/tls.md). Its words say "refused", which
/// is how [PosApi] knows that nothing of the call ever reached a hub.
///
/// With [deviceSays], the certificate was turned away for its dates ("not yet valid", "expired"; `datedOut`
/// in hub_tls.dart): it is not good at the date and time this device has, which the words name. Setting
/// the device's clock cures that; forgetting the authority, which the other words advise, cures nothing.
class NotTrustedException extends http.ClientException {
  NotTrustedException(Uri url, String why, {this.deviceSays})
    : super(
        deviceSays == null
            ? "refused by the POS itself: the certificate at ${url.host} is not the hub's, as this screen knows "
                  'the location ($why). If the hub was set up afresh, forget its authority in Settings, This screen'
            : 'refused by the POS itself: the certificate at ${url.host} is not good at the date and time '
                  'this device has, ${deviceClockWords(deviceSays)} ($why). If that is not right, set the date and '
                  'time on this device',
        url,
      );

  /// The date and time this device had when the certificate was turned away for its dates; null when it was
  /// turned away for anything else.
  final DateTime? deviceSays;

  /// Whether it was the certificate's dates, by this device's clock, and nothing else.
  bool get byDate => deviceSays != null;
}

/// The date and time a device has, as somebody reads it off its clock: "Dec 24, 2026 18:53". With the year:
/// a clock that lost its battery is years off, not hours.
String deviceClockWords(DateTime at) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  String two(int n) => n.toString().padLeft(2, '0');
  return '${months[at.month - 1]} ${at.day}, ${at.year} ${two(at.hour)}:${two(at.minute)}';
}
