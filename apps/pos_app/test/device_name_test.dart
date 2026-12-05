// A terminal's name starts as the device's own name (the owner, 2026-12-05: "device name should default to
// the name of the device"): what each system says of the device, written as a terminal's name is, and with a
// number after it when the hub already hears from a screen so named. docs/finding-hubs.md.

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pos_app/device_name.dart';

void main() {
  group('a name as a terminal keeps one', () {
    test("a Mac's name loses what is no letter and no digit", () {
      expect(asDeviceName("Michael's MacBook Pro"), 'MichaelsMacBookPro');
      expect(asDeviceName('Michaels-MBP-2.local'), 'MichaelsMBP2');
      expect(asDeviceName('Bar iPad 3'), 'BariPad3');
    });

    test('a host name gives its first word, not the network it is on', () {
      expect(asDeviceName('pos-mac-2.lan'), 'posmac2');
      expect(asDeviceName('front.home.arpa'), 'front');
    });

    test('it is no longer than the hub takes a name', () {
      final long = asDeviceName('A' * 90);
      expect(long.length, deviceNameLongest);
    });

    test('a name with nothing a terminal can keep is no name', () {
      expect(asDeviceName('吧台'), '');
      expect(asDeviceName('  '), '');
      expect(asDeviceName('localhost'), ''); // what a system says when it has no name to give
    });
  });

  group('what the device says of itself', () {
    test('its own name, when it has one', () {
      expect(nameOf(const OwnDevice(name: 'Kitchen Tab', kind: 'SM-X710')), 'KitchenTab');
    });

    test('its kind when it has no name, or one nothing can be kept of', () {
      // (Apple hands an app "iPhone" or "iPad" for every device since iOS 16: that is the name then)
      expect(nameOf(const OwnDevice(name: 'iPad', kind: 'iPad')), 'iPad');
      expect(nameOf(const OwnDevice(name: '', kind: 'SM-X710')), 'SMX710');
      expect(nameOf(const OwnDevice(name: '吧台', kind: 'iPhone')), 'iPhone');
    });

    test('nothing at all leaves the box to the person', () {
      expect(nameOf(const OwnDevice()), '');
    });
  });

  group('a name no other screen has', () {
    test('the name itself while nobody has it', () {
      expect(freeDeviceName('iPad', const []), 'iPad');
      expect(freeDeviceName('iPad', const ['mac1', 'iPhone']), 'iPad');
    });

    test('the first number from 2 that is free, whatever the case of the others', () {
      expect(freeDeviceName('iPad', const ['ipad']), 'iPad2');
      expect(freeDeviceName('iPad', const ['iPad', 'IPAD2', 'iPad4']), 'iPad3');
    });

    test('a long name gives up its end for the number', () {
      final name = 'A' * deviceNameLongest;
      final next = freeDeviceName(name, [name]);
      expect(next.length, deviceNameLongest);
      expect(next, endsWith('A2'));
    });

    test('no name is no name', () {
      expect(freeDeviceName('', const ['iPad']), '');
    });
  });

  group('asking a hub which names it hears from', () {
    test('the names, as the hub has them', () async {
      final seen = <Uri>[];
      final client = MockClient((request) async {
        seen.add(request.url);
        return http.Response('{"devices": [{"device": "mac1", "seen_ms": 5}, {"device": "iPad", "seen_ms": 9}]}', 200);
      });
      expect(await namesHeardAt('http://172.19.1.179:8000', client: client), ['mac1', 'iPad']);
      expect(seen.single.toString(), 'http://172.19.1.179:8000/devices');
    });

    test('nothing is sent in the clear to an address off the local network', () async {
      var sent = 0;
      final client = MockClient((request) async {
        sent++;
        return http.Response('{"devices": []}', 200);
      });
      expect(await namesHeardAt('http://hub.example.com:8000', client: client), isNull);
      expect(sent, 0);
    });

    test('a hub that does not answer, or answers something else, says nothing', () async {
      expect(await namesHeardAt('http://hub:8000', client: MockClient((_) async => http.Response('no', 500))), isNull);
      expect(
        await namesHeardAt('http://hub:8000', client: MockClient((_) async => http.Response('<html>', 200))),
        isNull,
      );
      expect(
        await namesHeardAt('http://hub:8000', client: MockClient((_) async => throw http.ClientException('down'))),
        isNull,
      );
    });

    test('it is not sent anywhere else: an answer that says "go there" is no answer', () async {
      final client = MockClient((request) async {
        expect(request.followRedirects, isFalse);
        return http.Response('', 302, headers: {'location': 'http://elsewhere.example.com/devices'});
      });
      expect(await namesHeardAt('http://hub:8000', client: client), isNull);
    });
  });
}
