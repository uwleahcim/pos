part of '../menu_panel.dart';

/// What opens and closes in the menu: another menu's tab, a category, the tray that asks a dish's choices
/// and the tray of what goes with a dish. Each starts the trays moving from where they stand.
mixin _MenuTrays on _MenuPanelCore, _MenuMenus, _MenuMotion, _MenuFocus {
  /// Shows another menu's categories: whatever was open on this one closes.
  void _showMenu(String code) {
    if (code == _menu?.menu || !_openMenus.any((m) => m.menu == code)) return;
    _startTransition(resetScroll: true);
    setState(() {
      _menuCode = code;
      _path = <String>[];
      _pending = null;
      _offer = null;
      _search.clear();
    });
  }

  /// Opens `section` at `depth`. The categories stay the same size in their grid above, smoothly
  /// collapsing or expanding to match the rows needed by `section`'s items.
  ///
  /// [from] is the tile it was opened from. Opened with the keyboard (Enter on that tile), the focus goes to
  /// the first of what opened. Touched or clicked, the focus is the tile's ([TapTakesFocus]) and stays with
  /// it: a category inside a category shows among the categories above once it is open, and the focus goes
  /// there with it.
  void _openAt(int depth, MenuSection section, {FocusNode? from}) {
    final keyed = _byKey(from);
    final currentDepth = _open.isEmpty ? 0 : _open.length - 1;
    _startTransition(resetScroll: depth != currentDepth, resetItemsSectionId: section.sectionId);
    setState(() {
      _path = [..._path.take(depth), section.sectionId];
      _pending = null;
      _offer = null;
      _search.clear();
    });
    if (!keyed) {
      final shown = _focusOf('categories-$depth', _sectionKey(section));
      if (from != null && from != shown) _want(shown);
      return;
    }
    final first = section.sections.isNotEmpty
        ? _sectionKey(section.sections.first)
        : section.entries.isNotEmpty
        ? _entryKey(section.entries.first)
        : null;
    if (first != null) {
      _want(_focusOf('items-${section.sectionId}', first), scroll: _itemsScrollFor(section.sectionId));
    }
  }

  /// Closes the open category (the innermost one). Closed from its own tile ([from]: Enter on it, a touch or
  /// a click), the focus stays with that tile where it shows now.
  void _close({FocusNode? from}) => _closeTo(_open.length - 1, focus: from != null);

  /// Backs out to the first [keep] open categories: the ones under them close, and a dish's choices with
  /// them. With [focus], the keyboard's focus goes to the tile of the category that closed, where it shows now:
  /// among the top categories, or among the dishes of the category it is in.
  void _closeTo(int keep, {bool focus = false}) {
    final open = _open;
    if (keep < 0 || keep >= open.length) return;
    _startTransition(resetScroll: math.max(0, keep - 1) != open.length - 1);
    setState(() {
      _path = [for (final s in open.take(keep)) s.sectionId];
      _pending = null;
      _offer = null;
    });
    if (!focus) return;
    final closed = open[keep];
    if (keep == 0) {
      _want(_focusOf('categories-0', _sectionKey(closed)), scroll: _categoriesScroll, index: _top.indexOf(closed));
    } else {
      final parent = open[keep - 1];
      _want(
        _focusOf('items-${parent.sectionId}', _sectionKey(closed)),
        scroll: _itemsScrollFor(parent.sectionId),
        index: parent.sections.indexOf(closed),
      );
    }
  }

  void _openPending(_PendingItemSelection pending) {
    _startTransition(resetScroll: false);
    setState(() {
      _pending = pending;
      _lastPending = pending;
      // another dish from the menu: what went with the one before is over. A suggested dish asking its
      // size keeps the suggestions, which are back in the tray once it is answered.
      if (!pending.offered) _offer = null;
    });
  }

  void _closePending() {
    if (_pending == null) return;
    _startTransition(resetScroll: false);
    setState(() => _pending = null);
  }

  void _closeOffer() {
    if (_offer == null) return;
    _startTransition(resetScroll: false);
    setState(() => _offer = null);
  }
}
