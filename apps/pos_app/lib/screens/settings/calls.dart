part of '../settings_screen.dart';

/// What the device still needs allowed for calls with the screen off (Android), and the way to ask for it.
mixin _SettingsCalls on _SettingsCore {
  Map<String, bool> _readiness = const {};

  Future<void> _checkReadiness() async {
    final screen = widget.screen;
    if (screen == null) return;
    final found = await screen.readiness();
    if (mounted) setState(() => _readiness = found);
  }

  Future<void> _prepare() async {
    await widget.screen?.prepare();
    await _checkReadiness();
  }

  /// What Android still needs allowed for calls with the screen off, in words; null when all is allowed.
  String? get _missing {
    final missing = [
      if (_readiness['notifications'] == false) 'notifications',
      if (_readiness['fullScreen'] == false) 'full-screen alerts',
      if (_readiness['battery'] == false) 'running without battery limits',
    ];
    return missing.isEmpty ? null : missing.join(', ');
  }
}
