part of '../settings_screen.dart';

/// The search of the Settings screen (docs/location-settings.md, "Finding a setting"): its box and its key,
/// what can be found from here (this terminal's settings, the signed-in person's display, the location's),
/// and where a result goes.
mixin _SettingsSearch on _SettingsCore {
  final TextEditingController _find = TextEditingController();
  final FocusNode _findFocus = FocusNode();
  bool _searching = false;

  bool _searchKey(KeyEvent event) {
    if (widget.firstRun) return false;
    if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.keyF) return false;
    final kb = HardwareKeyboard.instance;
    if (!(kb.isMetaPressed || kb.isControlPressed) || kb.isAltPressed) return false;
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    _openSearch();
    return true;
  }

  void _openSearch() {
    if (_searching) {
      _findFocus.requestFocus();
      return;
    }
    setState(() => _searching = true);
  }

  void _closeSearch() {
    if (!_searching) return;
    setState(() {
      _searching = false;
      _find.clear();
    });
  }

  List<SettingEntry> get _searchable => [
    for (final entry in terminalSettings)
      if ((entry.row != 'terminal:face-status' || widget.api != null) &&
          (entry.row != 'terminal:this-screen' || widget.api != null) &&
          (entry.row != 'terminal:smoothness' || !widget.firstRun) &&
          (entry.row != 'terminal:bill-printer' || (_billSettings?.printers.isNotEmpty ?? false)))
        entry,
    if (widget.onOpenDisplay != null) ...displaySettings,
    if (widget.onOpenLocation != null)
      for (final entry in locationSettings)
        if (entry.isRow && entry.row != 'time-clock-none') entry,
  ];

  Map<String, RowSeen> get _searchRows => {
    for (final entry in terminalSettings) entry.row: (icon: Icons.devices_outlined, opens: false),
    for (final entry in displaySettings) entry.row: (icon: Icons.text_fields, opens: true),
    if (widget.onOpenLocation != null)
      for (final entry in locationSettings)
        if (entry.isRow) entry.row: (icon: Icons.storefront_outlined, opens: true),
  };

  Future<void> _pickSearchResult(SettingEntry entry) async {
    if (entry.row.startsWith('display:')) {
      final spot = switch (entry.row) {
        'display:high-contrast' => const Spot.key('high-contrast'),
        'display:my-tables' => const Spot.key('my-tables'),
        _ => Spot.key(entry.row),
      };
      await widget.onOpenDisplay?.call(spot);
      return;
    }
    if (!entry.row.startsWith('terminal:')) {
      await widget.onOpenLocation?.call(entry);
      return;
    }
    final hadCategory = _selectedCategory != null;
    if (hadCategory) setState(() => _selectedCategory = null);
    _closeSearch();
    if (hadCategory) await WidgetsBinding.instance.endOfFrame;
    await _spotlight.currentState?.show(Spot.key(entry.row), focus: true);
  }
}
