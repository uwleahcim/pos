part of '../menu_panel.dart';

/// The menus as they stand: which are open now (the tabs), the one on screen, its categories and the ones
/// that are open, and every place a dish has on them.
mixin _MenuMenus on _MenuPanelCore {
  List<Menu>? _menus;
  String? _menuCode; // the menu whose categories show (Food, Drinks, Lunch); the first one until a tab is tapped
  var _path = <String>[]; // the open categories, outermost first, by section id
  (List<Menu>?, Map<String, List<(String, MenuEntry)>>)? _placed; // where each dish is, for what menus: [_places]

  /// The menus open now (Food and Drinks all day, Lunch at lunch), in the hub's order: the tabs.
  List<Menu> get _openMenus => _menus ?? const <Menu>[];

  /// The menu on screen: the one whose tab was tapped, else the first. A menu that closed (lunch is over)
  /// gives way to the first without anyone doing anything.
  Menu? get _menu {
    final menus = _openMenus;
    if (menus.isEmpty) return null;
    return menus.where((m) => m.menu == _menuCode).firstOrNull ?? menus.first;
  }

  List<MenuSection> get _sections => _menu?.sections ?? const <MenuSection>[];

  /// A menu with a single category has no tile worth tapping: that category is the menu's root, and what it
  /// holds shows where the categories would. The Lunch tab opens on the specials themselves.
  MenuSection? get _root => _sections.length == 1 ? _sections.single : null;

  /// The categories tiled at the top: the menu's, or a single category's own sub-categories.
  List<MenuSection> get _top => _root?.sections ?? _sections;

  /// The dishes tiled with the top categories: a single category's own, else none.
  List<MenuEntry> get _topEntries => _root?.entries ?? const <MenuEntry>[];

  /// The open categories, as far as the menu still has them: a category a manager removed closes.
  List<MenuSection> get _open {
    final open = <MenuSection>[];
    var level = _top;
    for (final id in _path) {
      final s = level.where((s) => s.sectionId == id).firstOrNull;
      if (s == null) break;
      open.add(s);
      level = s.sections;
    }
    return open;
  }

  /// Every place a dish has on the menus open now, by its item code: where the dishes that go with a dish are
  /// looked up. Prepared once for the menus as they were read.
  Map<String, List<(String, MenuEntry)>> get _places {
    final last = _placed;
    if (last != null && identical(last.$1, _menus)) return last.$2;
    final places = <String, List<(String, MenuEntry)>>{};
    for (final m in _openMenus) {
      for (final s in m.sections) {
        for (final e in s.allEntries) {
          places.putIfAbsent(e.item, () => []).add((m.menu, e));
        }
      }
    }
    _placed = (_menus, places);
    return places;
  }
}
