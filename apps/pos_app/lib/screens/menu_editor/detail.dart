part of '../menu_editor.dart';

/// The right side: the editor of what is picked in the list (a dish, a category, an option group, or what
/// the one-tap words charge).
mixin _MenuEditorDetail on _MenuEditorCore {
  Widget _detail(MenuCatalog catalog) {
    final s = _selected;
    final Widget child;
    if (s?.kind == 'words') {
      child = SingleChildScrollView(
        key: ValueKey('words/${catalog.revision}'),
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 96),
        child: WordsEditor(catalog: catalog, onChanged: _changed),
      );
    } else if (s == null || catalog.get(s.kind, s.key) == null) {
      child = const Center(key: ValueKey('empty-detail'), child: Text('Pick a dish, a category or an option group.'));
    } else {
      final Widget editor = switch (s.kind) {
        'item' => ItemEditor(
          catalog: catalog,
          itemKey: s.key,
          onChanged: _changed,
          onDeleted: () => setState(() => _selected = null),
          stations: _stations,
          // its category's own, or that of the nearest category above it, else the location's
          aim: _aim?.of(catalog.categoryChain(catalog.get('item', s.key)?['category'] as String? ?? '')),
        ),
        'category' => CategoryEditor(catalog: catalog, categoryKey: s.key, onChanged: _changed),
        _ => GroupEditor(catalog: catalog, groupKey: s.key, onChanged: _changed, stations: _stations),
      };
      child = SingleChildScrollView(
        key: ValueKey('${s.kind}/${s.key}/${catalog.revision}'),
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 96),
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
