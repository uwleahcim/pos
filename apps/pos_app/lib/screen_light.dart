import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'settings.dart';

/// How the device's own automatic brightness stands (docs/screen-light.md), as its native side tells it.
@immutable
class RoomLight {
  const RoomLight({this.way = none, this.sensor, this.automatic, this.allowed = false});

  /// Which kind of device answered: [android], [ios], [macos], or [none] (no native side, as in tests).
  final String way;

  static const android = 'android';
  static const ios = 'ios';
  static const macos = 'macos';
  static const none = 'none';

  /// Whether the device has a light sensor to follow the room with; null when the system does not say.
  final bool? sensor;

  /// Whether the system's automatic brightness is on right now; null when the system does not tell an app.
  final bool? automatic;

  /// Android: whether this app may switch the system's automatic brightness ("Modify system settings").
  final bool allowed;

  /// Whether the app itself can turn the system's automatic brightness on: Android alone lets it.
  bool get switchable => way == android;

  static RoomLight from(Object? answer) {
    final map = answer is Map ? answer : const {};
    return RoomLight(
      way: map['way'] as String? ?? none,
      sensor: map['sensor'] as bool?,
      automatic: map['automatic'] as bool?,
      allowed: map['allowed'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RoomLight &&
      other.way == way &&
      other.sensor == sensor &&
      other.automatic == automatic &&
      other.allowed == allowed;

  @override
  int get hashCode => Object.hash(way, sensor, automatic, allowed);

  @override
  String toString() => 'RoomLight($way, sensor: $sensor, automatic: $automatic, allowed: $allowed)';
}

/// The device's screen as the app may hold it (docs/screen-light.md): kept on, and its brightness left to
/// the system's own automatic brightness, which follows the room by the device's light sensor. Nothing here
/// ever sets how bright the screen is: that would override the system's automatic brightness.
abstract interface class ScreenLight {
  /// Keep the screen from dimming and turning off by itself while the app is in front (Android, iOS), or
  /// while the app runs (a Mac). Off gives the screen back to the device's own timer.
  void keepOn(bool on);

  /// How the system's automatic brightness stands.
  Future<RoomLight> room();

  /// Android: turns the system's automatic brightness on, once the app is allowed to ([allow]); off turns it
  /// back off only where this app was the one that turned it on. Elsewhere it changes nothing.
  Future<RoomLight> adjustToRoom(bool on);

  /// Android: opens the system's page where this app is allowed to modify system settings.
  Future<void> allow();

  /// Opens the system's own display settings, where automatic brightness is switched: Android's Display, a
  /// Mac's Displays. Nothing on an iPhone or iPad, which let no app open that page.
  Future<void> openDisplaySettings();
}

/// No native side (tests, and a platform the app does not ship on).
class NoScreenLight implements ScreenLight {
  const NoScreenLight();
  @override
  void keepOn(bool on) {}
  @override
  Future<RoomLight> room() async => const RoomLight();
  @override
  Future<RoomLight> adjustToRoom(bool on) async => const RoomLight();
  @override
  Future<void> allow() async {}
  @override
  Future<void> openDisplaySettings() async {}
}

/// The screen over a method channel to the native side (android/.../ScreenChannel.kt, ios/Runner/AppDelegate,
/// macos/Runner/MainFlutterWindow). A call that fails there is logged, never thrown.
class NativeScreenLight implements ScreenLight {
  NativeScreenLight({MethodChannel? channel}) : _channel = channel ?? const MethodChannel('org.chinasky.pos/screen');

  /// The one for this platform: native on Android, iOS and macOS, none elsewhere (and in tests).
  static ScreenLight forPlatform() {
    if (kIsWeb) return const NoScreenLight();
    if (Platform.isIOS || Platform.isAndroid || Platform.isMacOS) return NativeScreenLight();
    return const NoScreenLight();
  }

  /// The app's own, for the Settings screen when it is not handed one.
  static ScreenLight shared = forPlatform();

  final MethodChannel _channel;

  @override
  void keepOn(bool on) => unawaited(_call('keepOn', {'on': on}));

  @override
  Future<RoomLight> room() async => RoomLight.from(await _call('room'));

  @override
  Future<RoomLight> adjustToRoom(bool on) async => RoomLight.from(await _call('adjustToRoom', {'on': on}));

  @override
  Future<void> allow() => _call('allow');

  @override
  Future<void> openDisplaySettings() => _call('openDisplaySettings');

  Future<Object?> _call(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, args);
    } on PlatformException catch (err) {
      debugPrint('screen: $method failed: ${err.message}');
    } on MissingPluginException {
      // no native side: nothing to hold
    }
    return null;
  }
}

/// Holds the screen as this device's Settings say (docs/screen-light.md), for as long as the app runs: kept
/// on or not ([Settings.keepScreenOn]), and the system's automatic brightness turned on or left alone
/// ([Settings.adjustToRoom]). Both are told again when the app comes back to the front ([resumed]): an
/// iPhone can let go of a screen kept on while the app was away, and somebody may have switched automatic
/// brightness off meanwhile.
class ScreenAwake {
  ScreenAwake(this.settings, this.light);

  final Settings settings;
  final ScreenLight light;

  bool? _on;
  bool? _room;
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    settings.addListener(_changed);
    _apply(again: true);
  }

  /// Back in front: everything is told again.
  void resumed() {
    if (_started) _apply(again: true);
  }

  void _changed() => _apply();

  void _apply({bool again = false}) {
    final on = settings.keepScreenOn;
    if (again || on != _on) light.keepOn(_on = on);
    final room = settings.adjustToRoom;
    if (again || room != _room) unawaited(light.adjustToRoom(_room = room));
  }

  void stop() {
    if (!_started) return;
    _started = false;
    settings.removeListener(_changed);
  }
}
