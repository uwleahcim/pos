part of '../menu_panel.dart';

/// The search: the dishes it looks through, what it finds on every menu open, the field with its Clear
/// button, and where the focus goes from the field.
mixin _MenuSearching on _MenuPanelCore, _MenuMenus, _MenuMotion, _MenuFocus {
  (String, List<Menu>?, List<MenuEntry>)? _lastFound; // what the search last found, for what words on what menus
  (List<Menu>?, MenuSearch<MenuEntry>)? _searchable; // the dishes prepared for the search, for what menus
  (bool, Widget)? _searchBuilt; // the search field as last built, with or without its Clear button

  /// What the search finds, on every menu open, whichever tab is showing: a soda typed on the Food tab is
  /// found at the bar too. The best match comes first ([MenuSearch]: "beef broccoli" finds Beef with Broccoli,
  /// then the other beef dishes), so Down or Enter in the search field lands on it. A dish on two menus at
  /// the same sizes and prices (the soft drinks) is listed once, under its first menu; a dish the lunch menu
  /// sells as another size or price is listed from both.
  ///
  /// Looked up once for the words typed, not on every frame while a tray moves under the results.
  List<MenuEntry> get _found {
    final q = _search.text.trim().toLowerCase();
    final last = _lastFound;
    if (last != null && last.$1 == q && identical(last.$2, _menus)) return last.$3;
    final seen = <String>{};
    String offer(MenuEntry e) => '${e.item}|${e.variants.map((v) => '${v.variantId}=${v.price}').join(',')}';
    final found = [
      for (final e in _dishes.find(q))
        if (seen.add(offer(e))) e,
    ];
    _lastFound = (q, _menus, found);
    return found;
  }

  /// The dishes the search looks through, in the menus' order: prepared once for the menus as they were
  /// read, not on every key pressed.
  MenuSearch<MenuEntry> get _dishes {
    final last = _searchable;
    if (last != null && identical(last.$1, _menus)) return last.$2;
    final dishes = MenuSearch<MenuEntry>([
      for (final m in _openMenus)
        for (final s in m.sections) ...s.allEntries,
    ], (e) => SearchText(number: e.number, names: [e.name, e.secondName], labels: [e.kitchenName]));
    _searchable = (_menus, dishes);
    return dishes;
  }

  /// The focus goes to the first tile under the search field: what it found, or the first category. False
  /// when there is none.
  bool _focusFirstOfTop() {
    final open = _open;
    if (open.isEmpty && _search.text.trim().isNotEmpty) {
      final found = _found;
      if (found.isNotEmpty) _want(_focusOf('search', _entryKey(found.first)), scroll: _searchScroll);
      return found.isNotEmpty;
    }
    final depth = open.isEmpty ? 0 : open.length - 1;
    final siblings = depth == 0 ? _top : open[depth - 1].sections;
    final first = siblings.isNotEmpty
        ? _sectionKey(siblings.first)
        : depth == 0 && _topEntries.isNotEmpty
        ? _entryKey(_topEntries.first)
        : null;
    if (first != null) _want(_focusOf('categories-$depth', first), scroll: _categoriesScroll);
    return first != null;
  }

  /// Enter (or the on-screen keyboard's Done) in the search field goes to what was found, like Down. With
  /// nothing found it only lets go of the field, as it always did.
  void _submitSearch() {
    if (!_focusFirstOfTop()) _searchFocus.unfocus();
  }

  void _clearSearch() => setState(() {
    _search.clear();
    _pending = null;
    _offer = null;
  });

  /// The field's Clear button: the button goes away with the text, so the focus (its own while it was being
  /// pressed, [TapTakesFocus]) goes to the field it cleared, ready for the next search.
  void _clearFromButton() {
    _clearSearch();
    _want(_searchFocus);
  }

  Widget _searchField(bool searching) {
    final last = _searchBuilt;
    if (last != null && last.$1 == searching) return last.$2;
    final field = Center(
      child: TextField(
        controller: _search,
        focusNode: _searchFocus,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search),
          suffixIcon: searching
              ? IconButton(tooltip: 'Clear', icon: const Icon(Icons.close), onPressed: _clearFromButton)
              : null,
          hintText: 'Number or name',
          isDense: true,
        ),
        onEditingComplete: _submitSearch,
        onChanged: (_) => setState(() {
          _pending = null;
          _offer = null;
        }),
      ),
    );
    _searchBuilt = (searching, field);
    return field;
  }
}
