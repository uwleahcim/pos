// What the three systems are told about the app (audit of 2026-11-29, 5.3), read off the files a build takes
// it from: nothing of a terminal goes into a backup, and nothing is let through in the clear by a switch
// that means "anywhere". (What keeps the app's own calls to the local network is lib/local_network.dart.)

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/hub_finder.dart';

String read(String path) => File(path).readAsStringSync();

/// What follows `<key>name</key>` in a property list: the next element, as written.
String? plistValue(String plist, String name) =>
    RegExp('<key>$name</key>\\s*(<\\w+/>|<(\\w+)>[^<]*</\\2>)').firstMatch(plist)?.group(1);

void main() {
  group('Android', () {
    final manifest = read('android/app/src/main/AndroidManifest.xml');

    test('nothing a terminal keeps goes into a backup, or over to another device', () {
      // the hub's address, the device's name and the phone's secret are in its preferences
      expect(manifest, contains('android:allowBackup="false"'));
      expect(manifest, contains('android:dataExtractionRules="@xml/data_extraction_rules"'));
      final rules = read('android/app/src/main/res/xml/data_extraction_rules.xml');
      for (final part in ['cloud-backup', 'device-transfer']) {
        final inside = RegExp('<$part>(.*?)</$part>', dotAll: true).firstMatch(rules)?.group(1) ?? '';
        expect(inside, contains('<exclude domain="sharedpref"'), reason: part);
        expect(inside, contains('<exclude domain="file"'), reason: part);
        expect(inside, isNot(contains('<include')), reason: part);
      }
    });

    test('no switch lets plain http through to anywhere', () {
      expect(manifest, isNot(contains('usesCleartextTraffic')));
      expect(manifest, contains('android:networkSecurityConfig="@xml/network_security_config"'));
      final config = read('android/app/src/main/res/xml/network_security_config.xml');
      expect(config, contains('<base-config cleartextTrafficPermitted="false"'));
      // what is let through by name is this device itself, and nothing else
      final named = RegExp('<domain[^>]*>([^<]+)</domain>').allMatches(config).map((m) => m.group(1)).toSet();
      expect(named, {'localhost', '127.0.0.1'});
    });

    test('the release is signed with its own key when one is given, and with the debug key only when none is', () {
      final gradle = read('android/app/build.gradle.kts');
      expect(gradle, contains('POS_ANDROID_KEYSTORE'));
      expect(gradle, contains('signingConfigs.getByName(if (hasReleaseKey) "release" else "debug")'));
    });

    test("R8 keeps the app's own classes, which the systems call by name", () {
      expect(read('android/app/proguard-rules.pro'), contains('-keep class org.chinasky.pos_app.** { *; }'));
    });
  });

  for (final plist in ['ios/Runner/Info.plist', 'macos/Runner/Info.plist']) {
    group(plist, () {
      final text = read(plist);

      test('plain http is for the local network, not for anywhere', () {
        expect(text, isNot(contains('NSAllowsArbitraryLoads')));
        expect(plistValue(text, 'NSAllowsLocalNetworking'), '<true/>');
      });

      test('the question about the local network says what the POS wants there', () {
        final asked = plistValue(text, 'NSLocalNetworkUsageDescription') ?? '';
        expect(asked, startsWith('<string>'));
        expect(asked, contains('hub'));
      });

      test('the one kind of service the app looks for on the network is named: a hub', () {
        // Apple's systems answer a search only for the kinds an app names here; a kind that is not named
        // finds nothing, and says nothing about why (docs/finding-hubs.md).
        final kinds = RegExp(r'<key>NSBonjourServices</key>\s*<array>(.*?)</array>', dotAll: true).firstMatch(text);
        expect(kinds, isNotNull);
        final named = RegExp('<string>([^<]*)</string>').allMatches(kinds!.group(1)!).map((m) => m.group(1)).toList();
        expect(named, [hubServiceType]);
      });
    });
  }

  group('the kind of service a hub says it is', () {
    test('is the same words on the hub as in the app', () {
      // the file avahi reads is written by both of the hub's scripts (a new hub, and every update)
      for (final script in ['../../infra/hub/hubctl', '../../infra/hub/bootstrap.sh']) {
        expect(read(script), contains('<type>$hubServiceType</type>'), reason: script);
      }
    });

    test('is one the systems take: a name of letters, digits and hyphens, fifteen at most, over TCP', () {
      expect(hubServiceType, matches(RegExp(r'^_[a-z0-9]([a-z0-9-]{0,13}[a-z0-9])?\._tcp$')));
    });
  });

  test('Android is asked for the local network when, and only when, the app is built for Android 17', () {
    // Android 17 (API 37) puts everything an app sends to the local network behind ACCESS_LOCAL_NETWORK, which
    // the person is asked for, for apps built for it. The app is built for the version Flutter names. When a
    // newer Flutter names 37, this fails: the whole app then needs the permission and the question (every
    // call to a hub, the printers, the phones), not only the search for hubs (docs/finding-hubs.md).
    expect(read('android/app/build.gradle.kts'), contains('targetSdk = flutter.targetSdkVersion'));
    final flutter = File(
      '${Platform.environment['FLUTTER_ROOT']}/packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt',
    );
    expect(flutter.existsSync(), isTrue, reason: 'Flutter names the Android it builds for somewhere else now');
    final target = RegExp(r'val targetSdkVersion: Int = (\d+)').firstMatch(flutter.readAsStringSync())?.group(1);
    expect(target, isNotNull, reason: '${flutter.path} no longer says which Android an app is built for');
    final asked = read('android/app/src/main/AndroidManifest.xml').contains('ACCESS_LOCAL_NETWORK');
    expect(asked, int.parse(target!) >= 37, reason: 'built for Android API $target');
  });
}
