import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/device_keys.dart';

/// An iPhone's or iPad's keychain as the app reaches it (lib/device_keys.dart): what it holds, behind the
/// method channel the device answers on. It can refuse every question (a device not unlocked since it was
/// started), take a secret and not keep it, never answer, or not be there to answer at all.
class Keychain {
  Keychain() {
    _messenger.setMockMethodCallHandler(_channel, _answer);
    addTearDown(gone);
  }

  static const _channel = MethodChannel(DeviceKeys.channelName);
  static TestDefaultBinaryMessenger get _messenger => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// The app's way to it.
  final keys = const DeviceKeys();

  /// What it holds, by name.
  final held = <String, String>{};

  /// What it was asked, in order: `read screen_key`, `write phone_secret`, `remove screen_key`.
  final asked = <String>[];

  /// It answers every question with an error.
  bool refuses = false;

  /// It takes what it is given, says nothing is wrong, and does not keep it.
  bool keepsNothing = false;

  /// It takes every question and never answers.
  bool silent = false;

  /// Nobody answers on the channel: a build whose device side is not there.
  void gone() => _messenger.setMockMethodCallHandler(_channel, null);

  Future<Object?> _answer(MethodCall call) async {
    final said = (call.arguments as Map).cast<String, Object?>();
    final name = said['name']! as String;
    asked.add('${call.method} $name');
    if (silent) return Completer<Object?>().future;
    if (refuses) throw PlatformException(code: 'keychain', message: '${call.method}: -25308');
    switch (call.method) {
      case 'read':
        return held[name];
      case 'write':
        if (!keepsNothing) held[name] = said['value']! as String;
        return null;
      case 'remove':
        held.remove(name);
        return null;
      default:
        throw MissingPluginException();
    }
  }
}
