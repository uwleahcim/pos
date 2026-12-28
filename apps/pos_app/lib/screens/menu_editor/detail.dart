part of '../menu_editor.dart';

/// The right side: the editor of what is picked in the list (a dish, a category, an option group, what the
/// one-tap words charge, or the menus and their hours).
mixin _MenuEditorDetail on _MenuEditorCore {
  /// The room around an editor's cards, as a report's page has it around its own.
  static const _aroundParts = EdgeInsets.fromLTRB(12, 12, 12, 24);

  Widget _detail(MenuCatalog catalog) {
    final s = _selected;
    final Widget child;
    if (s?.kind == 'words') {
      child = SingleChildScrollView(
        key: ValueKey('words/${catalog.revision}'),
        padding: _aroundParts,
        child: WordsEditor(catalog: catalog, onChanged: _changed),
      );
    } else if (s?.kind == 'menus') {
      child = SingleChildScrollView(
        key: ValueKey('menus/${catalog.revision}'),
        padding: _aroundParts,
        child: MenusEditor(catalog: catalog, onChanged: _changed),
      );
    } else if (s == null || catalog.get(s.kind, s.key) == null) {
      child = const MiddleWords(
        key: ValueKey('empty-detail'),
        icon: Icons.restaurant_menu,
        words: 'Pick a dish, a category or an option group.',
      );
    } else {
      // what waits for a day, by size, by menu's own price and by option: a price among them says so on its
      // own page
      final waits = waitingByName(_ahead);
      // a course is named only where the hub keeps one: a hub from before refuses a field it does not know
      final courses = catalog.keepsCourses ? _coursing : null;
      final Widget editor = switch (s.kind) {
        'item' => ItemEditor(
          catalog: catalog,
          itemKey: s.key,
          onChanged: _changed,
          onDeleted: () => setState(() => _selected = null),
          stations: _stations,
          // the dish's own, else its category's, or that of the nearest category above it, else the
          // location's
          aim: _aim?.ofDish(
            catalog.get('item', s.key)?['code'] as String? ?? '',
            catalog.categoryChain(catalog.get('item', s.key)?['category'] as String? ?? ''),
          ),
          waits: waits.sizes,
          ownWaits: waits.menus,
          courses: courses,
        ),
        'category' => CategoryEditor(catalog: catalog, categoryKey: s.key, onChanged: _changed, courses: courses),
        _ => GroupEditor(
          catalog: catalog,
          groupKey: s.key,
          onChanged: _changed,
          stations: _stations,
          waits: waits.options,
        ),
      };
      child = SingleChildScrollView(
        key: ValueKey('${s.kind}/${s.key}/${catalog.revision}'),
        padding: _aroundParts,
        child: editor,
      );
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      // a short page (the location's rule for Extra) starts at the top like a long one, not in the middle
      layoutBuilder: (current, previous) => Stack(alignment: Alignment.topLeft, children: [...previous, ?current]),
      child: child,
    );
  }
}
