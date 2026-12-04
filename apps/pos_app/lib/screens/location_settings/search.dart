part of '../location_settings_screen.dart';

/// The search of the settings (the magnifier at the top; docs/location-settings.md, "Finding a setting"):
/// which rows stand on the screen now, what is typed and what that finds, and going to what was found.
/// A page a row opens is wrapped in [_lit], so that the setting the search is headed for is lit on it.
mixin _LocationSearch on _LocationSettingsCore {
  // The search of the settings (the magnifier at the top).
  bool _searching = false; // the search box stands in the place of the title
  final TextEditingController _find = TextEditingController();
  final FocusNode _findFocus = FocusNode();
  final GlobalKey _list = GlobalKey(); // the list of this screen's rows: the search reads what it shows
  final GlobalKey<SpotlightState> _page = GlobalKey(); // scrolls this screen to a row and lights it
  Map<String, RowSeen> _there = const {}; // the rows the screen shows now, by their key
  Spot? _lookFor; // what the search is headed for on the page a row is just opening

  // The search. It reads the screen as it is built: a row counts when it is on the screen for whoever
  // opened it (their powers, what this hub has answered), and a result opens a page the way a tap on its
  // row does, so nothing about the rows is written down a second time for the search.

  /// What stands on the screen now: every row by its key, with its icon and whether a tap opens something.
  /// The list builds all of its rows, so a row that is not found here is not on the screen at all.
  Map<String, RowSeen> _readRows() {
    final there = <String, RowSeen>{};
    void visit(Element element) {
      final widget = element.widget;
      if (widget.key case ValueKey<String>(value: final key)) {
        final leading = switch (widget) {
          ListTile(:final leading) => leading,
          SwitchListTile(:final secondary) => secondary,
          _ => null,
        };
        there[key] = (
          icon: leading is Icon ? leading.icon : null,
          opens: widget is ListTile && widget.enabled && widget.onTap != null,
        );
      }
      element.visitChildren(visit);
    }

    _list.currentContext?.visitChildElements(visit);
    return there;
  }

  /// Takes the rows as they stand after a frame: the hub answers one row at a time, and the results follow.
  void _followRows() {
    if (!mounted || !_searching) return;
    final there = _readRows();
    if (!mapEquals(there, _there)) setState(() => _there = there);
  }

  /// Command-F on a Mac, Control-F elsewhere: the search, wherever on this screen the keyboard is. Not
  /// while a page or a dialog is open over the screen.
  bool _searchKey(KeyEvent event) {
    if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.keyF) return false;
    final keyboard = HardwareKeyboard.instance;
    if (!(keyboard.isMetaPressed || keyboard.isControlPressed) || keyboard.isAltPressed) return false;
    if (!mounted || _loadError != null || _coursing == null) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    _openSearch();
    return true;
  }

  void _openSearch() {
    if (_searching) return _findFocus.requestFocus();
    setState(() {
      _searching = true;
      _there = _readRows();
    });
  }

  void _closeSearch() {
    if (!_searching) return;
    setState(() {
      _searching = false;
      _find.clear();
    });
  }

  /// What the search finds for what is typed, among the settings whose row is on the screen (and, when
  /// opened from the home screen, this terminal's own settings and personal display preferences).
  List<SettingEntry> get _found => findSettings(_find.text, [
    for (final entry in locationSettings)
      if (_there.containsKey(entry.row) || (entry.under != null && _there.containsKey(entry.under))) entry,
    if (widget.onOpenTerminalSettings != null && _may(settingsPower)) ...terminalSettings,
    if (widget.onOpenDisplay != null) ...displaySettings,
  ]);

  Map<String, RowSeen> get _allRows => {
    ..._there,
    if (widget.onOpenTerminalSettings != null && _may(settingsPower))
      for (final entry in terminalSettings) entry.row: (icon: Icons.devices_outlined, opens: true),
    if (widget.onOpenDisplay != null)
      for (final entry in displaySettings) entry.row: (icon: Icons.text_fields, opens: true),
  };

  /// Goes to a setting the search found. One that is set on this screen: the search closes, the screen
  /// scrolls to its row and the row is lit. One on a page or in a dialog: that opens over the results, at
  /// the setting, which is lit there; closed again, the results are still here. A row that cannot open
  /// yet (the hub has not answered for it) is shown where it stands, where it says why.
  Future<void> _goTo(SettingEntry entry) async {
    if (entry.row.startsWith('terminal:')) {
      await widget.onOpenTerminalSettings?.call(Spot.key(entry.row));
      return;
    }
    if (entry.row.startsWith('display:')) {
      final spot = switch (entry.row) {
        'display:high-contrast' => const Spot.key('high-contrast'),
        'display:my-tables' => const Spot.key('my-tables'),
        _ => Spot.key(entry.row),
      };
      await widget.onOpenDisplay?.call(spot);
      return;
    }
    final there = _readRows();
    final key = there.containsKey(entry.row) ? entry.row : entry.under;
    if (key == null || !there.containsKey(key)) return;
    final row = Spotlight.find(_list.currentContext! as Element, Spot.key(key))?.widget;
    if (key == entry.row && row is ListTile && row.enabled && row.onTap != null) {
      _lookFor = entry.spot;
      try {
        row.onTap!();
      } finally {
        _lookFor = null;
      }
      return;
    }
    final hadCategory = _selectedCategory != null;
    if (hadCategory) setState(() => _selectedCategory = null);
    _closeSearch();
    if (hadCategory) await WidgetsBinding.instance.endOfFrame;
    await _page.currentState?.show(Spot.key(key), focus: true);
  }

  /// Wraps a page a row opens so that what the search is headed for on it is lit. Taken at the top of
  /// whatever opens the page (the row's own tap opens it with nothing to look for).
  Widget Function(Widget page) get _lit {
    final spot = _lookFor;
    return (page) => spot == null ? page : Spotlight(spot: spot, child: page);
  }
}
