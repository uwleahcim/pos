import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The device's own safe for the two secrets a terminal holds, the screen's key and the phone's secret: on an
/// iPhone or iPad the keychain, which keeps each to this device (`DeviceKeys` in ios/Runner/AppDelegate.swift;
/// docs/security.md, "What a backup of the device carries"). The settings file is no place for them there: an
/// iCloud or computer backup carries it, and a backup put onto another device would bring the key along.
///
/// Nothing here throws, and nothing waits for good. A keychain that refuses, is not there to answer, or does
/// not answer in time is said by what comes back, and [Settings] then keeps the secret in its file, as a
/// device with no such safe does.
class DeviceKeys {
  const DeviceKeys({this._channel = const MethodChannel(channelName), this.patience = const Duration(seconds: 5)});

  static const channelName = 'org.chinasky.pos/keys';

  /// The safe of the device the app runs on, or null where the app keeps the secrets in its settings: on
  /// Android, where no backup may take the app's data (its manifest), and on a Mac.
  static DeviceKeys? forPlatform() => !kIsWeb && Platform.isIOS ? const DeviceKeys() : null;

  final MethodChannel _channel;

  /// How long the keychain has to answer. It answers in milliseconds; the app waits for the screen's key
  /// before it shows anything, and a device's side that never answered would keep it from starting.
  final Duration patience;

  static const _refused = Object();

  /// Asks the device; what it answered, or [_refused] when it refused, was not there, or took too long.
  Future<Object?> _ask(String method, Map<String, String> said) async {
    try {
      return await _channel.invokeMethod<Object?>(method, said).timeout(patience);
    } on PlatformException {
      return _refused;
    } on MissingPluginException {
      return _refused;
    } on TimeoutException {
      return _refused;
    }
  }

  /// What is kept under [name]; null when nothing is, and when the keychain did not answer.
  Future<String?> read(String name) async {
    final kept = await _ask('read', {'name': name});
    return kept is String ? kept : null;
  }

  /// Keeps [value] under [name], in place of what was there. True only once the keychain gave the same value
  /// back: the settings file's copy is taken out on the strength of this.
  Future<bool> keep(String name, String value) async {
    if (identical(await _ask('write', {'name': name, 'value': value}), _refused)) return false;
    return await read(name) == value;
  }

  /// Takes out what is kept under [name]. True when nothing is kept there any more.
  Future<bool> forget(String name) async => !identical(await _ask('remove', {'name': name}), _refused);
}
