part of '../menu_editor.dart';

/// The list on the left: the dishes by category or the option groups, narrowed by what is typed in Search,
/// with the page of every cost, the page of every price, the menus and their hours, and what the one-tap
/// words charge ahead of them.
/// Its rows are cards of one make ([_ListRow]), laid out as they come into view.
mixin _MenuEditorList on _MenuEditorCore {
  final _find = TextEditingController();
  final _query = ValueNotifier('');

  /// The rows and the box over them as they were last built. The editor is built again for every letter typed
  /// anywhere on it, and a letter changes one row of the list or none.
  final _kept = SameAgain();

  @override
  void dispose() {
    _find.dispose();
    _query.dispose();
    super.dispose();
  }

  /// The list, for a menu that differs from the one that was read by [changes]. A letter typed in its Search
  /// builds the list again and nothing beside it.
  Widget _list(MenuCatalog catalog, List<Map<String, dynamic>> changes) {
    final changed = MenuCatalog.keysOf(changes);
    return ValueListenableBuilder(
      valueListenable: _query,
      builder: (context, query, _) => _listed(catalog, changed, query),
    );
  }

  Widget _listed(MenuCatalog catalog, Set<(String, String)> changed, String query) {
    final q = query.toLowerCase();
    bool matches(Map<String, dynamic> row) =>
        q.isEmpty ||
        '${row['code']}'.toLowerCase().contains(q) ||
        ((row['names'] as Map?)?.values.any((n) => '$n'.toLowerCase().contains(q)) ?? false);
    void pick(String kind, String key) => setState(() => _selected = _Selection(kind, key));
    bool picked(String kind, String key) => _selected?.kind == kind && _selected?.key == key;
    final rows = <Widget>[];
    // A row of a dish, a group or a category, and a page of its own ahead of them: each the one there was while it
    // says the same.
    void row(String kind, String key, String title, String subtitle, {bool off = false, bool mark = false}) {
      final lit = picked(kind, key);
      rows.add(
        _kept.of('$kind:$key', (title, subtitle, off, mark, lit), () {
          final at = ValueKey('editor-row:$kind:$key');
          void open() => pick(kind, key);
          return kind == 'category'
              ? _CategoryRow(key: at, name: title, picked: lit, onTap: open)
              : _ListRow(key: at, title: title, subtitle: subtitle, off: off, changed: mark, picked: lit, onTap: open);
        }),
      );
    }

    void page(
      String name,
      IconData icon,
      String title,
      String subtitle, {
      required VoidCallback onTap,
      Key? subtitleKey,
      bool opens = false,
      bool mark = false,
      bool lit = false,
    }) => rows.add(
      _kept.of(
        name,
        (title, subtitle, mark, lit),
        () => _ListRow(
          key: ValueKey(name),
          icon: icon,
          title: title,
          subtitle: subtitle,
          subtitleKey: subtitleKey,
          lines: 2,
          opens: opens,
          changed: mark,
          picked: lit,
          onTap: onTap,
        ),
      ),
    );

    var found = 0; // dishes or groups listed: none, and the list says so in its middle
    if (_pane == _Pane.dishes) {
      // (the dishes, their sizes and what the two pages list, worked out once for the whole menu)
      final dishes = catalog.itemsByCategory(), sizes = catalog.variantsByItem();
      if (q.isEmpty) {
        final listed = costCategories(catalog);
        if (catalog.keepsCosts) {
          // every dish's cost on one page, ahead of the dishes (docs/cost-per-dish.md)
          page(
            'costs-tile',
            Icons.request_quote_outlined,
            'All the costs on one page',
            costsLine(listed, costGroups(catalog)),
            subtitleKey: const ValueKey('costs-tile-count'),
            opens: true,
            onTap: () => setState(() => _costs = true),
          );
        }
        // and every dish's price, to raise prices down the list (docs/prices-page.md)
        page(
          'prices-tile',
          Icons.sell_outlined,
          'All the prices on one page',
          pricesLine(catalog, listed, null, priceGroups(catalog)),
          subtitleKey: const ValueKey('prices-tile-count'),
          opens: true,
          onTap: () => setState(() => _prices = true),
        );
        // and the menus the order screen tabs, with the hours of each (docs/menus.md)
        page(
          'menus-tile',
          Icons.schedule,
          'The menus and their hours',
          menusLine(catalog),
          subtitleKey: const ValueKey('menus-tile-line'),
          mark: catalog.menus().any((menu) => changed.contains(('menu', menu['code']))),
          lit: _selected?.kind == 'menus',
          onTap: () => setState(() => _selected = const _Selection('menus', '')),
        );
      }
      for (final category in catalog.categories()) {
        final code = category['code'] as String;
        final items = (dishes[code] ?? const <Map<String, dynamic>>[]).where(matches).toList();
        if (items.isEmpty && q.isNotEmpty) continue;
        row('category', code, nameOf(category), '');
        found += items.length;
        for (final item in items) {
          final key = item['code'] as String;
          final its = sizes[key] ?? const <Map<String, dynamic>>[];
          final name = nameOf(item), chinese = nameOf(item, 'zh');
          row(
            'item',
            key,
            name,
            [if (chinese != name) chinese, its.map((v) => '\$${v['base_price']}').join(' / ')].join(' · '),
            off: item['active'] == false,
            mark: changed.contains(('item', key)) || its.any((v) => changed.contains(('variant', v['id']))),
          );
        }
      }
    } else {
      if (catalog.pricesWords && q.isEmpty) {
        // what the one-tap words charge on every group, ahead of the groups
        page(
          'words-tile',
          Icons.price_change_outlined,
          pricedWords.values.join(', '),
          wordsLine(catalog),
          mark: pricedWords.keys.any((word) => changed.contains(('word', word))),
          lit: _selected?.kind == 'words',
          onTap: () => setState(() => _selected = const _Selection('words', '')),
        );
      }
      final options = catalog.optionsByGroup();
      for (final group in catalog.groups().where(matches)) {
        final key = group['code'] as String;
        found++;
        row('group', key, nameOf(group), (options[key] ?? const []).map((o) => optionName(catalog, o)).join(', '));
      }
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          // the app's buttons for which of two lists is up, as the order screen has them for its menus
          child: ExpressiveButtonGroup<_Pane>(
            key: const ValueKey('editor-lists'),
            expand: true,
            height: 40,
            compactPadding: true,
            segments: const [
              ExpressiveSegment(value: _Pane.dishes, label: 'Dishes', icon: Icons.restaurant_menu),
              ExpressiveSegment(value: _Pane.options, label: 'Option groups', icon: Icons.checklist),
            ],
            selected: _pane,
            onSelected: (pane) => setState(() => _pane = pane),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
          child: _kept.of(
            'find',
            query.isEmpty,
            () => TextField(
              key: const ValueKey('editor-find'),
              controller: _find,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 20),
                hintText: 'Search',
                suffixIcon: query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () {
                          _find.clear();
                          _query.value = '';
                        },
                      ),
              ),
              onChanged: (v) => _query.value = v,
            ),
          ),
        ),
        Expanded(
          child: FromTheTop(
            of: q.isEmpty ? null : (_pane, q),
            child: found == 0 && q.isNotEmpty
                ? MiddleWords(
                    key: const ValueKey('editor-none'),
                    icon: Icons.search_off,
                    words: _pane == _Pane.dishes
                        ? 'No dish has that in its name.'
                        : 'No option group has that in its name.',
                  )
                : ListView.builder(
                    // (one list for each of the two: each whole one keeps where it was scrolled to)
                    key: q.isEmpty
                        ? PageStorageKey('editor-list:${_pane.name}')
                        : ValueKey('editor-list:${_pane.name}'),
                    // the room under the last row is the button's that adds a dish or a group
                    padding: const EdgeInsets.fromLTRB(8, 2, 8, 88),
                    itemCount: rows.length,
                    itemBuilder: (context, i) => rows[i],
                  ),
          ),
        ),
      ],
    );
  }
}

/// A row of the editor's list: a dish with its prices, an option group with its options, or one of the
/// pages that stand ahead of them. A card as the app's other rows are, lit while it is the one open beside
/// the list. The mark of a change not saved yet has its room at the row's end from the start, so the words
/// of a row are no narrower once it is there.
class _ListRow extends StatelessWidget {
  const _ListRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.subtitleKey,
    this.icon,
    this.opens = false,
    this.lines = 1,
    this.off = false,
    this.changed = false,
    this.picked = false,
  });

  final String title;
  final String subtitle;
  final Key? subtitleKey;
  final VoidCallback onTap;

  /// A sign at its front: the two pages have one, a dish and a group none.
  final IconData? icon;

  /// It opens a page of its own over the whole editor: an arrow stands at its end in place of the mark of a change.
  final bool opens;

  /// How many lines the words under the name may take.
  final int lines;

  /// Not on sale: its name is struck through.
  final bool off;
  final bool changed;
  final bool picked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = theme.textTheme.bodyMedium;
    return PressableScale(
      pressedScale: 0.985,
      child: Card(
        color: picked ? scheme.secondaryContainer : null,
        margin: const EdgeInsets.symmetric(vertical: 3),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 9, 10, 9),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 20, color: picked ? scheme.onSecondaryContainer : scheme.onSurfaceVariant),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: off
                            ? name?.copyWith(color: scheme.outline, decoration: TextDecoration.lineThrough)
                            : name?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: picked ? scheme.onSecondaryContainer : null,
                              ),
                      ),
                      if (subtitle.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: UnbrokenText(
                            subtitle,
                            key: subtitleKey,
                            maxLines: lines,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: picked ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
                              fontFeatures: PosTheme.tabular,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 24,
                  child: opens
                      ? Icon(Icons.chevron_right, size: 18, color: scheme.onSurfaceVariant)
                      : changed
                      ? Tooltip(
                          message: 'Changed, not saved yet',
                          child: Icon(Icons.edit, size: 16, color: scheme.primary),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A category's name over its dishes in the list. A tap opens the category itself, and it is lit while
/// that is what is open beside the list.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({super.key, required this.name, required this.picked, required this.onTap});

  final String name;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ink = picked ? scheme.onSecondaryContainer : scheme.primary;
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 1),
      child: Material(
        color: picked ? scheme.secondaryContainer : Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    name.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(color: ink, letterSpacing: 0.6),
                  ),
                ),
                SizedBox(width: 24, child: Icon(Icons.tune, size: 18, color: ink)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Where the button that adds a dish or an option group stands while the list has an editor beside it: at
/// the foot of the list it adds to, [pane] wide, and never over the editor.
class _InListPane extends StandardFabLocation with FabFloatOffsetY {
  const _InListPane(this.pane);

  final double pane;

  @override
  double getOffsetX(ScaffoldPrelayoutGeometry scaffoldGeometry, double adjustment) {
    final button = scaffoldGeometry.floatingActionButtonSize.width;
    final left = pane - kFloatingActionButtonMargin - button;
    return switch (scaffoldGeometry.textDirection) {
      TextDirection.ltr => left + scaffoldGeometry.minInsets.left,
      TextDirection.rtl => scaffoldGeometry.scaffoldSize.width - pane + kFloatingActionButtonMargin,
    };
  }

  @override
  bool operator ==(Object other) => other is _InListPane && other.pane == pane;

  @override
  int get hashCode => pane.hashCode;
}
