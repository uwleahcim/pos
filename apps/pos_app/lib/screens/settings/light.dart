part of '../settings_screen.dart';

/// The screen's light (docs/screen-light.md): kept on or left to the device's timer, and its brightness
/// following the room by the system's own automatic brightness. What the system says of that, and the way
/// to allow it (Android) or to its own page (a Mac).
mixin _SettingsLight on _SettingsCore {
  RoomLight? _room; // how the system's automatic brightness stands; null until the device answers
  AppLifecycleListener? _lightBack;

  ScreenLight get _light => widget.light ?? NativeScreenLight.shared;

  /// Asks the device again, now and whenever the app comes back from the system's own pages.
  void _watchRoom() {
    _lightBack ??= AppLifecycleListener(onResume: () => unawaited(_askRoom()));
    unawaited(_askRoom());
  }

  void _stopWatchingRoom() {
    _lightBack?.dispose();
    _lightBack = null;
  }

  Future<void> _askRoom() async {
    final room = await _light.room();
    if (mounted) setState(() => _room = room);
  }

  /// Android: the page where this app is allowed to modify system settings. Back from it, the device is asked
  /// again ([_watchRoom]).
  Future<void> _allowRoom() => _light.allow();

  /// Keep the screen on: a switch, kept with Save.
  Widget _keepOnRow() {
    final mac = _room?.way == RoomLight.macos;
    return KeyedSubtree(
      key: const ValueKey('terminal:keep-screen-on'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: SwitchListTile(
          key: const ValueKey('keep-screen-on'),
          value: _keepScreenOn,
          onChanged: (v) => setState(() => _keepScreenOn = v),
          secondary: const Icon(Icons.light_mode_outlined),
          title: const Text('Keep the screen on'),
          subtitle: Text(
            _keepScreenOn
                ? '${mac ? 'While the app runs' : 'While the app is open'}, this screen never dims or turns off '
                      'by itself. Its brightness still follows the room where that is on. Locking when idle '
                      'still locks.'
                : 'The screen dims and turns off after the device\'s own idle time. Turn on for a screen '
                      'that must always show: a register, a kitchen screen, the pickup board.',
            key: const ValueKey('keep-on-line'),
          ),
        ),
      ),
    );
  }

  /// Brightness that follows the room: a switch on Android, where the app turns the system's own adaptive
  /// brightness on; where the system lets no app do so, the words that say where it is switched.
  Widget _roomLightRow() {
    final room = _room;
    return KeyedSubtree(
      key: const ValueKey('terminal:room-light'),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: room != null && room.switchable ? _roomSwitch(room) : _roomWords(room),
      ),
    );
  }

  /// Android: the switch, and under it the one thing the system still asks for.
  Widget _roomSwitch(RoomLight room) {
    final noSensor = room.sensor == false;
    final needsAllowing = _adjustToRoom && !room.allowed;
    final String line;
    if (noSensor) {
      line = 'This device has no light sensor: Android cannot follow the room on it.';
    } else if (!_adjustToRoom) {
      line = room.automatic == true
          ? 'Android\'s adaptive brightness is on already. Turn on to keep it on: the app turns it back on '
                'whenever it comes to the front.'
          : 'The app leaves the brightness to Android. Turn on to have Android\'s adaptive brightness dim and '
                'brighten this screen with the room\'s light.';
    } else if (needsAllowing) {
      line = 'Android asks once: allow POS to modify system settings, then come back.';
    } else {
      line =
          'Android\'s adaptive brightness dims and brightens this screen with the room\'s light, and the app '
          'keeps it on. The app never sets the brightness itself.';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          key: const ValueKey('adjust-to-room'),
          value: _adjustToRoom,
          onChanged: noSensor && !_adjustToRoom ? null : (v) => setState(() => _adjustToRoom = v),
          secondary: const Icon(Icons.brightness_auto_outlined),
          title: const Text('Brightness follows the room'),
          subtitle: Text(line, key: const ValueKey('room-line')),
        ),
        if (needsAllowing)
          Padding(
            padding: const EdgeInsets.fromLTRB(72, 0, 20, 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                key: const ValueKey('allow-room'),
                onPressed: _allowRoom,
                icon: const Icon(Icons.settings_outlined),
                label: const Text('Allow'),
              ),
            ),
          ),
      ],
    );
  }

  /// An iPhone, an iPad or a Mac: Apple lets no app switch automatic brightness, so the row says where it is
  /// switched (and on a Mac opens the page).
  Widget _roomWords(RoomLight? room) {
    final line = switch (room?.way) {
      RoomLight.ios =>
        'An iPhone or iPad follows the room by itself with Auto-Brightness: Settings › Accessibility › Display & '
            'Text Size › Auto-Brightness. Apple lets no app switch it. This app never sets the brightness, so '
            'it never overrides it.',
      RoomLight.macos =>
        'A Mac follows the room with "Automatically adjust brightness" in System Settings › Displays, on a '
            'built-in display or an Apple display with a light sensor. Apple lets no app switch it. This app '
            'never sets the brightness, so it never overrides it.',
      null => 'Asking this device how its brightness is set…',
      _ => 'This device has no automatic brightness the app can reach.',
    };
    return ListTile(
      leading: const Icon(Icons.brightness_auto_outlined),
      title: const Text('Brightness follows the room'),
      subtitle: Text(line, key: const ValueKey('room-line')),
      isThreeLine: true,
      trailing: room?.way == RoomLight.macos
          ? TextButton(
              key: const ValueKey('open-displays'),
              onPressed: () => unawaited(_light.openDisplaySettings()),
              child: const Text('Open'),
            )
          : null,
    );
  }
}
