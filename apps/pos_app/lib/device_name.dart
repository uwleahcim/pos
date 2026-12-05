import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'local_network.dart';

// A terminal's name starts as the device's own (the owner, 2026-12-05: "device name should default to the
// name of the device"). docs/finding-hubs.md, "The device's name".
//
// The name is offered in the box of a terminal that has none yet, and kept only with Save: a name a terminal
// has is never changed by anything but the person. It has to be one no other terminal has (the hub tells the
// screens apart by it, and it is part of every stamp), so a name the hub already hears from gets a number
// after it ([freeDeviceName]).

/// The longest a terminal's name is: what the screens that take one by hand allow.
const deviceNameLongest = 40;

/// What a device says of itself: the [name] its owner gave it, as far as its system tells an app, and the
/// [kind] of device it is (`iPad`, `SM-X710`), for one with no name to give.
class OwnDevice {
  const OwnDevice({this.name = '', this.kind = ''});
  final String name;
  final String kind;
}

/// Asks the device's own system what the device is called.
///
/// - A Mac says its name as it stands under General › About ("Michael's MacBook Pro").
/// - An Android device says the name under Settings › About (`DEVICE_NAME`), and its model for a kind.
/// - An iPhone or iPad says "iPhone" or "iPad", whatever its owner called it: since iOS 16 Apple hands an
///   app the device's real name only with a permission of Apple's own that it grants on request, to apps
///   that show the name to the person and nowhere else.
/// - Anything else (a developer's Linux or Windows machine) says its host name.
///
/// Nothing at all, quietly, where the system does not answer: the box is then the person's to fill.
Future<OwnDevice> askOwnDevice({DeviceInfoPlugin? plugin}) async {
  try {
    final info = plugin ?? DeviceInfoPlugin();
    if (kIsWeb) return const OwnDevice();
    if (Platform.isIOS) {
      final ios = await info.iosInfo.timeout(_patience);
      return OwnDevice(name: ios.name, kind: ios.model);
    }
    if (Platform.isAndroid) {
      final android = await info.androidInfo.timeout(_patience);
      return OwnDevice(name: android.name, kind: android.model);
    }
    if (Platform.isMacOS) {
      final mac = await info.macOsInfo.timeout(_patience);
      return OwnDevice(name: mac.computerName.isNotEmpty ? mac.computerName : mac.hostName, kind: 'Mac');
    }
    return OwnDevice(name: Platform.localHostname);
  } catch (_) {
    // (no such plugin on this system, a system that took too long, a name it would not give)
    return const OwnDevice();
  }
}

const _patience = Duration(seconds: 2);

/// The name a terminal starts with on a device that says [own] of itself: its name, or its kind when
/// nothing of the name can be kept. Empty when neither gives one.
String nameOf(OwnDevice own) {
  final name = asDeviceName(own.name);
  return name.isNotEmpty ? name : asDeviceName(own.kind);
}

/// What a device calls itself, written as a terminal's name is: its letters and digits (the stamps put a
/// dash between their parts, so a name has none), no longer than [deviceNameLongest]. A host name gives its
/// first part, without the network it is on (`Michaels-MBP-2.local`). Empty when nothing is left, and for
/// `localhost`, which is what a system says when it has no name to give.
String asDeviceName(String raw) {
  var name = raw.trim();
  for (final ending in _networks) {
    if (name.toLowerCase().endsWith(ending)) name = name.substring(0, name.length - ending.length);
  }
  name = name.replaceAll(_notKept, '');
  if (name.toLowerCase() == 'localhost') return '';
  return name.length > deviceNameLongest ? name.substring(0, deviceNameLongest) : name;
}

final _notKept = RegExp(r'[^A-Za-z0-9]');
const _networks = ['.local', '.lan', '.home.arpa', '.internal', '.localdomain'];

/// [wanted] when no screen in [taken] has that name, whatever its case; otherwise [wanted] with the first
/// number from 2 that makes it free (`iPad`, `iPad2`, `iPad3`). A name already at its longest gives up its
/// end for the number.
String freeDeviceName(String wanted, Iterable<String> taken) {
  if (wanted.isEmpty) return wanted;
  final has = {for (final name in taken) name.toLowerCase()};
  if (!has.contains(wanted.toLowerCase())) return wanted;
  for (var n = 2; ; n++) {
    final room = deviceNameLongest - '$n'.length;
    final next = '${wanted.length > room ? wanted.substring(0, room) : wanted}$n';
    if (!has.contains(next.toLowerCase())) return next;
  }
}

/// The names of the screens the hub at [base] hears from (`GET /devices`, which asks for no sign-in), or
/// null when it does not say: no answer in time, an answer that is not the hub's, or an address the app
/// sends nothing to in the clear (local_network.dart).
///
/// Asked aside from [PosApi], which only talks to the addresses a terminal keeps: [base] is a hub that was
/// found on the network and is not kept yet. Nothing about who is signed in goes with the question.
Future<List<String>?> namesHeardAt(
  String base, {
  http.Client? client,
  Duration wait = const Duration(seconds: 2),
}) async {
  final url = Uri.tryParse('$base/devices');
  if (url == null || url.host.isEmpty || !plainHttpAllowed(url)) return null;
  final asked = client ?? http.Client();
  try {
    final request = http.Request('GET', url)..followRedirects = false;
    final answer = await http.Response.fromStream(await asked.send(request).timeout(wait)).timeout(wait);
    if (answer.statusCode != 200) return null;
    final said = jsonDecode(answer.body);
    if (said is! Map || said['devices'] is! List) return null;
    return [
      for (final seen in said['devices'] as List)
        if (seen is Map && seen['device'] is String && (seen['device'] as String).isNotEmpty) seen['device'] as String,
    ];
  } catch (_) {
    return null;
  } finally {
    if (client == null) asked.close();
  }
}
