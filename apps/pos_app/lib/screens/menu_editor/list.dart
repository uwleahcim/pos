part of '../menu_editor.dart';

/// The list on the left: the dishes by category or the option groups, narrowed by what is typed in Search,
/// with the page of every cost and what the one-tap words charge ahead of them.
mixin _MenuEditorList on _MenuEditorCore {
  String _query = '';

  Widget _list(MenuCatalog catalog) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final q = _query.toLowerCase();
    bool matches(Map<String, dynamic> row) =>
        q.isEmpty ||
        '${row['code']}'.toLowerCase().contains(q) ||
        ((row['names'] as Map?)?.values.any((n) => '$n'.toLowerCase().contains(q)) ?? false);
    final tiles = <Widget>[];
    if (_pane == _Pane.dishes) {
      if (catalog.keepsCosts && q.isEmpty) {
        // every dish's cost on one page, ahead of the dishes (docs/cost-per-dish.md)
        tiles.add(
          ListTile(
            key: const ValueKey('costs-tile'),
            dense: true,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            leading: const Icon(Icons.request_quote_outlined, size: 20),
            title: Text(
              'All the costs on one page',
              style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              costsLine(costCategories(catalog), costGroups(catalog)),
              key: const ValueKey('costs-tile-count'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.chevron_right, size: 18),
            onTap: () => setState(() => _costs = true),
          ),
        );
      }
      for (final category in catalog.categories()) {
        final items = catalog.itemsIn(category['code'] as String).where(matches).toList();
        if (items.isEmpty && q.isNotEmpty) continue;
        tiles.add(
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: ListTile(
              dense: true,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              selectedTileColor: scheme.primaryContainer.withValues(alpha: 0.55),
              title: Text(
                nameOf(category).toUpperCase(),
                style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary, letterSpacing: 0.6),
              ),
              trailing: const Icon(Icons.tune, size: 18),
              selected: _selected?.kind == 'category' && _selected?.key == category['code'],
              onTap: () => setState(() => _selected = _Selection('category', category['code'] as String)),
            ),
          ),
        );
        for (final item in items) {
          final key = item['code'] as String;
          final sizes = catalog.variantsOf(key);
          tiles.add(
            ListTile(
              dense: true,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              selectedTileColor: scheme.primaryContainer.withValues(alpha: 0.55),
              contentPadding: const EdgeInsets.only(left: 28, right: 14),
              title: Text(
                nameOf(item),
                style: item['active'] == false
                    ? TextStyle(color: scheme.outline, decoration: TextDecoration.lineThrough)
                    : theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                [
                  if (nameOf(item, 'zh') != nameOf(item)) nameOf(item, 'zh'),
                  sizes.map((v) => '\$${v['base_price']}').join(' / '),
                ].join(' · '),
              ),
              trailing: catalog.isChanged('item', key) || sizes.any((v) => catalog.isChanged('variant', v['id']))
                  ? Icon(Icons.edit, size: 16, color: scheme.primary)
                  : null,
              selected: _selected?.kind == 'item' && _selected?.key == key,
              onTap: () => setState(() => _selected = _Selection('item', key)),
            ),
          );
        }
      }
    } else {
      if (catalog.pricesWords && q.isEmpty) {
        // what the one-tap words charge on every group, ahead of the groups
        tiles.add(
          ListTile(
            key: const ValueKey('words-tile'),
            dense: true,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            selectedTileColor: scheme.primaryContainer.withValues(alpha: 0.55),
            leading: const Icon(Icons.price_change_outlined, size: 20),
            title: Text(
              pricedWords.values.join(', '),
              style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(wordsLine(catalog), maxLines: 2, overflow: TextOverflow.ellipsis),
            trailing: pricedWords.keys.any((word) => catalog.isChanged('word', word))
                ? Icon(Icons.edit, size: 16, color: scheme.primary)
                : null,
            selected: _selected?.kind == 'words',
            onTap: () => setState(() => _selected = const _Selection('words', '')),
          ),
        );
      }
      for (final group in catalog.groups().where(matches)) {
        final key = group['code'] as String;
        tiles.add(
          ListTile(
            dense: true,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            selectedTileColor: scheme.primaryContainer.withValues(alpha: 0.55),
            title: Text(nameOf(group), style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
            subtitle: Text(
              catalog.optionsOf(key).map((o) => optionName(catalog, o)).join(', '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            selected: _selected?.kind == 'group' && _selected?.key == key,
            onTap: () => setState(() => _selected = _Selection('group', key)),
          ),
        );
      }
    }
    return Material(
      color: scheme.surfaceContainerLowest,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SegmentedButton<_Pane>(
              segments: const [
                ButtonSegment(value: _Pane.dishes, label: Text('Dishes'), icon: Icon(Icons.restaurant_menu)),
                ButtonSegment(value: _Pane.options, label: Text('Option groups'), icon: Icon(Icons.checklist)),
              ],
              selected: {_pane},
              onSelectionChanged: (s) => setState(() => _pane = s.first),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search', isDense: true),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), children: tiles),
          ),
        ],
      ),
    );
  }
}
