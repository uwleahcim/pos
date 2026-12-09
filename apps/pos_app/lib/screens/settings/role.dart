part of '../settings_screen.dart';

/// What this screen is while nobody is signed in: a terminal, the pickup board, the guest's side of another
/// screen, or a kitchen screen. The stations and the screens the hub names to pick from, and the one choice
/// among the four.
mixin _SettingsRole on _SettingsCore {
  StationList? _stations; // the location's stations, to pick a kitchen screen's from; null until the hub says
  bool _noStations = false; // the hub did not say
  List<String>? _screens; // the screens the hub hears from, to pick that one from; null until the hub says
  bool _noScreens = false; // the hub did not say

  Future<void> _askStations() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final stations = await api.printStations();
      if (mounted) setState(() => _stations = stations);
    } on ApiException {
      if (mounted) setState(() => _noStations = true);
    }
  }

  Future<void> _askScreens() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final screens = await api.devicesSeen();
      if (mounted) setState(() => _screens = screens);
    } on ApiException {
      if (mounted) setState(() => _noScreens = true);
    }
  }

  /// The screens a guest display can be linked to: the ones the hub hears from, without this one, and the
  /// one this device is already linked to (it may be switched off right now).
  List<String> get _linkable {
    final own = widget.settings.device.toLowerCase();
    final found = [
      for (final screen in _screens ?? const <String>[])
        if (screen.toLowerCase() != own) screen,
    ];
    final kept = widget.settings.guestDisplayOf;
    return [...found, if (kept.isNotEmpty && !found.any((screen) => screen.toLowerCase() == kept.toLowerCase())) kept];
  }

  /// The stations a kitchen screen can stand at: the location's, and any this device was already set to.
  List<({String code, String name})> get _offered => [
    for (final station in _stations?.stations ?? const <StationInfo>[]) (code: station.code, name: station.name),
    for (final code in _kitchen)
      if (_stations?.byCode(code) == null) (code: code, name: code),
  ];

  /// "Wok", "Wok and Fryer", "Wok, Fryer and Sushi bar": the stations picked, by name.
  String get _kitchenNames {
    final names = [
      for (final station in _offered)
        if (_kitchen.contains(station.code)) station.name,
    ];
    if (names.length < 2) return names.join();
    return '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
  }

  /// Active standby mode when nobody is signed in on this terminal.
  String get _standbyMode {
    if (_pickupBoard) return 'pickup';
    if (_guestOf.isNotEmpty) return 'guest';
    if (_kitchen.isNotEmpty || _pass) return 'kitchen';
    return 'pos';
  }

  void _selectStandbyMode(String mode) {
    setState(() {
      switch (mode) {
        case 'pos':
          _pickupBoard = false;
          _guestOf = '';
          _kitchen.clear();
          _pass = false;
        case 'pickup':
          _pickupBoard = true;
          _guestOf = '';
          _kitchen.clear();
          _pass = false;
        case 'guest':
          _pickupBoard = false;
          _kitchen.clear();
          _pass = false;
          if (_guestOf.isEmpty && _linkable.isNotEmpty) _guestOf = _linkable.first;
        case 'kitchen':
          _pickupBoard = false;
          _guestOf = '';
          if (_kitchen.isEmpty && !_pass) {
            if (_offered.isNotEmpty) {
              _kitchen.add(_offered.first.code);
            } else {
              _pass = true;
            }
          }
      }
    });
  }
}
