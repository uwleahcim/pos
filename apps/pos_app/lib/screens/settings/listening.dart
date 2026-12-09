part of '../settings_screen.dart';

/// What the Settings screen is told while it is open: the camera came up or went, and the search of the
/// network found a hub or lost one.
mixin _SettingsListening on _SettingsCore {
  void _changed() {
    if (mounted) setState(() {});
  }

  /// The search found a hub, or lost one.
  void _hubsHeard() {
    final found = _hubs?.value;
    if (found != null) _defaults.found(found);
  }
}
