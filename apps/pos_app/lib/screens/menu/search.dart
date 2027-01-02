part of '../menu_panel.dart';

/// The search: the dishes it looks through, what it finds on every menu open, the field with its cross, the line it
/// shares with the menus, and where the focus goes from the field.
mixin _MenuSearching on _MenuPanelCore, _MenuMenus, _MenuMotion, _MenuFocus {
  (String, List<Menu>?, List<MenuEntry>)? _lastFound; // what the search last found, for what words on what menus
  (List<Menu>?, MenuSearch<MenuEntry>)? _searchable; // the dishes prepared for the search, for what menus
  (_TopLine, bool, bool, Widget)? _searchBuilt; // the search field as last built: where, over all of it, with words
  (double, TextScaler, List<Menu>, _TopLine)? _lineBuilt; // the line as last worked out: how wide, for what menus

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

  /// How the menus and the search share a line of [wide] (docs/menus.md, "The menus and the search on one line").
  /// The field stands beside the menus with all that it says, or, where that has no room, with a shorter word of its
  /// own or with none. Menus that are more than the line holds slide sideways, their names as large as ever.
  _TopLine _topLine(BuildContext context, double wide, List<Menu> menus) {
    final last = _lineBuilt, scaler = MediaQuery.textScalerOf(context);
    if (last != null && last.$1 == wide && last.$2 == scaler && identical(last.$3, menus)) return last.$4;
    final style = Theme.of(context).textTheme.bodyLarge;
    final room = wide - 2 * _TopLine.side;
    // (menus and field are as tall as large type asks for, and never lower than a finger needs)
    final tall = math.max(44.0, wordsSize(context, _searchSays.first, style).height + 2 * _searchInside);
    final names = menus.isEmpty ? 0.0 : _MenuTabs.wide(context, menus);
    final tabs = math.min(names, math.max(0.0, room - _TopLine.between - _shortSearch));
    final field = menus.isEmpty ? room : room - tabs - _TopLine.between;
    final line = _TopLine(
      tall: tall,
      menus: tabs,
      says: firstThatFits(context, _searchSays, style, field - _beforeWords - _afterWords),
      alone: firstThatFits(context, _searchSays, style, room - _beforeWords - _crossWide),
    );
    _lineBuilt = (wide, scaler, menus, line);
    return line;
  }

  /// Whether the field has the line to itself: it has no room beside the menus, and somebody types in it or left words
  /// in it. So all of what is typed is read, from its first letter. With a category open the field is put away.
  bool get _searchAlone =>
      (_lineBuilt?.$4.short ?? false) && _open.isEmpty && (_searchLevel.hasFocus || _search.text.isNotEmpty);

  void _onSearchFocus() {
    if (mounted && (_lineBuilt?.$4.short ?? false)) setState(() {});
  }

  /// Gives the line back to the menus, and puts a phone's keyboard down. False where the field did not have it.
  bool _closeSearch() {
    if (!_searchAlone) return false;
    _searchLevel.unfocus();
    return true;
  }

  Widget _searchField(_TopLine line) {
    final last = _searchBuilt, words = _search.text.isNotEmpty, alone = _searchAlone;
    if (last != null && identical(last.$1, line) && last.$2 == alone && last.$3 == words) return last.$4;
    final field = Center(
      child: TextField(
        key: const ValueKey('menu-search'),
        controller: _search,
        focusNode: _searchFocus,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search),
          // The words go first, and with the next press the field: two presses, each with a cross of its own, so that
          // a double tap is one ([SecondTouch]).
          suffixIcon: words
              ? IconButton(
                  key: const ValueKey('menu-search-clear'),
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close),
                  onPressed: _clearFromButton,
                )
              : alone
              ? IconButton(
                  key: const ValueKey('menu-search-close'),
                  tooltip: 'Close search',
                  icon: const Icon(Icons.close),
                  onPressed: _closeSearch,
                )
              : null,
          hintText: alone ? line.alone : line.says,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: _afterWords - _toTheWords, vertical: _searchInside),
        ),
        onEditingComplete: _submitSearch,
        onChanged: (_) {
          // What is looked for is read from its top, and the categories come back where they were
          // (docs/nothing-shifts.md, "Something else looked for").
          _categoriesScroll.keepPlace();
          if (_searchScroll.hasClients) _searchScroll.jumpTo(0);
          setState(() {
            _pending = null;
            _offer = null;
          });
        },
      ),
    );
    _searchBuilt = (line, alone, words, field);
    return field;
  }
}

/// What the menu's search says while nothing is typed in it, the longest first. Its sign says it too.
const _searchSays = ['Number or name', 'Search', ''];

// The field's own measures: over and under its words, and at their sides, where its sign and its cross stand.
const _searchInside = 10.0;
const _toTheWords = 4.0; // (Flutter's own, between what stands in a field and its words)
const _beforeWords = 48 + _toTheWords;
const _afterWords = 14 + _toTheWords;
const _crossWide = 48 + _toTheWords;
const _shortSearch = 48.0; // the least there is of it: its sign alone, as wide as a finger needs

/// How the menus and the search stand on their one line ([_MenuSearching._topLine]).
class _TopLine {
  const _TopLine({required this.tall, required this.menus, required this.says, required this.alone});

  /// The room at the sides of the line, over and under it, and between the menus and the field.
  static const side = 12.0, over = 8.0, under = 4.0, between = 8.0;

  /// How tall the field is; the menus are 4 lower.
  final double tall;

  /// How much of the line the menus have; 0 for a single one, which has no tab.
  final double menus;

  /// What the field says beside the menus, and what it says with the line to itself.
  final String says, alone;

  /// The line with the room over and under it.
  double get high => over + tall + under;

  /// Whether the field beside the menus is too narrow for what it says, and so for what is typed in it.
  bool get short => menus > 0 && says != _searchSays.first;
}
