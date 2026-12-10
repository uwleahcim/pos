// The screen kept on, and its brightness following the room (docs/screen-light.md): what the device keeps,
// what the app tells the device's own side and when, what the Settings screen offers on each kind of device,
// and that the three native sides answer what the app asks by the names it asks under.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screen_light.dart';
import 'package:pos_app/screens/settings_screen.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart' show wholeSettings;

/// The device's side, as a test holds it: what it was told, and what it answers.
class FakeLight implements ScreenLight {
  FakeLight([this.answer = const RoomLight()]);

  RoomLight answer;
  final told = <String>[];

  @override
  void keepOn(bool on) => told.add('keepOn $on');

  @override
  Future<RoomLight> room() async => answer;

  @override
  Future<RoomLight> adjustToRoom(bool on) async {
    told.add('adjustToRoom $on');
    return answer;
  }

  @override
  Future<void> allow() async => told.add('allow');

  @override
  Future<void> openDisplaySettings() async => told.add('openDisplaySettings');
}

const android = RoomLight(way: RoomLight.android, sensor: true, automatic: false, allowed: false);

Future<Settings> freshSettings() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return Settings(device: 't1', endpoints: const ['http://hub:8000'], prefs: prefs);
}

Future<void> openSettings(WidgetTester tester, Settings settings, ScreenLight light) async {
  tester.view
    ..physicalSize = wholeSettings
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettingsScreen(settings: settings, light: light),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

String roomLine(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('room-line'))).data!;

void main() {
  group('what the device keeps', () {
    test('both are off to start, and each is kept on the device', () async {
      SharedPreferences.setMockInitialValues({});
      final loaded = await Settings.load();
      expect((loaded.keepScreenOn, loaded.adjustToRoom), (false, false));
      final settings = await freshSettings();
      final prefs = await SharedPreferences.getInstance();
      var told = 0;
      settings.addListener(() => told += 1);
      await settings.saveKeepScreenOn(true);
      await settings.saveAdjustToRoom(true);
      expect((prefs.getBool('keep_screen_on'), prefs.getBool('adjust_to_room'), told), (true, true, 2));
      final again = await Settings.load();
      expect((again.keepScreenOn, again.adjustToRoom), (true, true));
      await settings.saveKeepScreenOn(false);
      await settings.saveAdjustToRoom(false);
      expect((prefs.containsKey('keep_screen_on'), prefs.containsKey('adjust_to_room')), (false, false));
    });
  });

  group('the device is told', () {
    test('both at the start, then only what changed, and both again back in front', () async {
      final settings = await freshSettings();
      final light = FakeLight();
      final awake = ScreenAwake(settings, light)..start();
      expect(light.told, ['keepOn false', 'adjustToRoom false']);
      light.told.clear();

      await settings.saveKeepScreenOn(true);
      expect(light.told, ['keepOn true']);
      await settings.saveSignOutAfterSend(true); // another setting: nothing told
      expect(light.told, ['keepOn true']);
      await settings.saveAdjustToRoom(true);
      expect(light.told, ['keepOn true', 'adjustToRoom true']);
      light.told.clear();

      awake.resumed();
      expect(light.told, ['keepOn true', 'adjustToRoom true']);
      light.told.clear();

      awake.stop();
      await settings.saveKeepScreenOn(false);
      awake.resumed();
      expect(light.told, isEmpty);
    });

    test('over the screen channel, by the names the native sides answer', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('org.chinasky.pos/screen');
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'room' || 'adjustToRoom' => {'way': 'android', 'sensor': true, 'automatic': true, 'allowed': true},
          _ => null,
        };
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null),
      );
      final light = NativeScreenLight(channel: channel);
      light.keepOn(true);
      await Future<void>.delayed(Duration.zero);
      expect(
        await light.adjustToRoom(true),
        const RoomLight(way: RoomLight.android, sensor: true, automatic: true, allowed: true),
      );
      await light.room();
      await light.allow();
      await light.openDisplaySettings();
      expect(
        [for (final call in calls) '${call.method} ${call.arguments}'],
        ['keepOn {on: true}', 'adjustToRoom {on: true}', 'room null', 'allow null', 'openDisplaySettings null'],
      );
    });

    test('nothing, and no error, where there is no native side', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final light = NativeScreenLight(channel: const MethodChannel('nobody/answers'));
      light.keepOn(true);
      expect(await light.room(), const RoomLight());
      expect((await light.room()).switchable, isFalse);
    });
  });

  group('the Settings screen', () {
    testWidgets('keeps the screen on with a switch, kept with Save', (tester) async {
      final settings = await freshSettings();
      final light = FakeLight();
      await openSettings(tester, settings, light);
      expect(find.text('Screen & brightness'), findsWidgets);
      final tile = find.byKey(const ValueKey('keep-screen-on'));
      expect(tester.widget<SwitchListTile>(tile).value, isFalse);
      expect(find.textContaining("after the device's own idle time"), findsOneWidget);
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pump();
      expect(find.textContaining('never dims or turns off by itself'), findsOneWidget);
      expect(settings.keepScreenOn, isFalse); // not until Save
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(settings.keepScreenOn, isTrue);
    });

    testWidgets('on Android: a switch, and Allow while the app may not change the brightness mode', (tester) async {
      final settings = await freshSettings();
      final light = FakeLight(android);
      await openSettings(tester, settings, light);
      final tile = find.byKey(const ValueKey('adjust-to-room'));
      expect(tester.widget<SwitchListTile>(tile).value, isFalse);
      expect(roomLine(tester), startsWith('The app leaves the brightness to Android'));
      expect(find.byKey(const ValueKey('allow-room')), findsNothing);

      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pump();
      expect(roomLine(tester), contains('allow POS to modify system settings'));
      await tester.tap(find.byKey(const ValueKey('allow-room')));
      expect(light.told, ['allow']);

      // allowed, and back in the app: the device is asked again
      light.answer = const RoomLight(way: RoomLight.android, sensor: true, automatic: true, allowed: true);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.byKey(const ValueKey('allow-room')), findsNothing);
      expect(roomLine(tester), contains('the app keeps it on'));

      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(settings.adjustToRoom, isTrue);
    });

    testWidgets('on Android without a light sensor: says so, and the switch cannot be turned on', (tester) async {
      final light = FakeLight(const RoomLight(way: RoomLight.android, sensor: false, automatic: false, allowed: true));
      await openSettings(tester, await freshSettings(), light);
      expect(roomLine(tester), contains('no light sensor'));
      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('adjust-to-room'))).onChanged, isNull);
    });

    testWidgets("on an iPhone or iPad: where Auto-Brightness is, and no switch Apple doesn't allow", (tester) async {
      await openSettings(tester, await freshSettings(), FakeLight(const RoomLight(way: RoomLight.ios)));
      expect(find.byKey(const ValueKey('adjust-to-room')), findsNothing);
      expect(roomLine(tester), contains('Display & Text Size › Auto-Brightness'));
      expect(find.byKey(const ValueKey('open-displays')), findsNothing);
    });

    testWidgets("on a Mac: where it is switched, and a button to that page", (tester) async {
      final light = FakeLight(const RoomLight(way: RoomLight.macos));
      await openSettings(tester, await freshSettings(), light);
      expect(find.byKey(const ValueKey('adjust-to-room')), findsNothing);
      expect(roomLine(tester), contains('System Settings › Displays'));
      await tester.ensureVisible(find.byKey(const ValueKey('open-displays')));
      await tester.tap(find.byKey(const ValueKey('open-displays')));
      expect(light.told, ['openDisplaySettings']);
    });
  });

  group('the native sides', () {
    // A pull request's CI builds neither for iOS nor for a Mac, so this reads what each side answers; that it
    // does it is checked on a device.
    final sides = {
      'android': File('android/app/src/main/kotlin/org/chinasky/pos_app/ScreenChannel.kt').readAsStringSync(),
      'ios': File('ios/Runner/AppDelegate.swift').readAsStringSync(),
      'macos': File('macos/Runner/MainFlutterWindow.swift').readAsStringSync(),
    };

    for (final MapEntry(key: way, value: text) in sides.entries) {
      test('$way answers every method on the screen channel, and says which way it is', () {
        expect(text, contains('"org.chinasky.pos/screen"'));
        for (final method in ['keepOn', 'room', 'adjustToRoom', 'allow', 'openDisplaySettings']) {
          expect(text, contains('"$method"'), reason: method);
        }
        expect(text, contains(way == 'android' ? '"way" to "android"' : '"way": "$way"'));
      });

      test('$way never sets a brightness of its own, which would override the system\'s automatic one', () {
        for (final override in ['screenBrightness =', 'SCREEN_BRIGHTNESS,', '.brightness =', 'DisplayServices']) {
          expect(text, isNot(contains(override)), reason: override);
        }
      });
    }

    test('an iPhone keeps the screen lit while either the phone or the setting wants it', () {
      final ios = sides['ios']!;
      expect(ios, contains('UIApplication.shared.isIdleTimerDisabled = forCalls || forScreen'));
      expect(RegExp('isIdleTimerDisabled =').allMatches(ios).length, 1);
    });

    test('Android asks for "Modify system settings", and nothing else for it', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('<uses-permission android:name="android.permission.WRITE_SETTINGS"/>'));
      expect(sides['android'], contains('Settings.System.canWrite(activity)'));
    });
  });
}
