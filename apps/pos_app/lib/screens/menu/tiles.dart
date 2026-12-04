part of '../menu_panel.dart';

/// The tiles of the menu's grids: a category's and a dish's, built once for what they show and kept until
/// that changes, and the grid they are laid out in.
mixin _MenuTiles on _MenuPanelCore, _MenuFocus, _MenuTrays, _MenuRinging {
  final _tiles = <String, _Tiles>{}; // each grid's tiles as they were last built: see [_tilesOf]

  /// The tiles of one grid (`grid` names it: the categories, the open category's dishes, what the search
  /// found).
  ///
  /// While a tray opens or closes this panel is drawn again on every frame, to move the trays, and nothing
  /// on a tile changes in between. Handed the list it already has, a grid does not go through its tiles at
  /// all; handed new tiles, even ones that look the same, it builds every one of them again with everything
  /// inside: over 800 widgets a frame with a full category open, measured 2026-11-12, which is where the
  /// frames went on a slow tablet. So the tiles are kept, and a tile is built again only when what it shows
  /// changes: the dish itself (a new menu, an 86), whether it is the open one, its count from the check. A
  /// dish added to the check builds one tile, not the category.
  ///
  /// [focus] names the grid for the tiles' focus nodes: the same dish in the search and in its category is
  /// two tiles, each with its own.
  List<Widget> _tilesOf(
    String grid, {
    required String focus,
    required List<MenuSection> sections,
    required List<MenuEntry> entries,
    required int depth,
    MenuSection? selected,
  }) {
    final pending = _pending;
    final asking = pending == null ? -1 : entries.indexWhere((e) => _sameEntry(pending.entry, e));
    final last = _tiles[grid];
    final sameTiles =
        last != null &&
        last.focus == focus &&
        listEquals(last.sections, sections) &&
        listEquals(last.entries, entries) &&
        last.depth == depth;
    final sameState = sameTiles && last.selected == selected && last.asking == asking;
    if (sameState && last.counted == _counted) return last.widgets;
    // The counts are read from the check only when the check may have changed, not on every frame.
    final qty = [for (final e in entries) _qtyOf(e)];
    if (sameState && listEquals(last.qty, qty)) {
      last.counted = _counted;
      return last.widgets;
    }
    final widgets = <Widget>[
      for (final (i, s) in sections.indexed)
        if (sameTiles && (s == selected) == (s == last.selected))
          last.widgets[i]
        else
          _sectionTile(focus, depth, s, i, selected: s == selected, short: entries.isEmpty),
      for (final (i, e) in entries.indexed)
        if (sameTiles && qty[i] == last.qty[i] && (i == asking) == (i == last.asking))
          last.widgets[sections.length + i]
        else
          _entryTile(focus, e, qty: qty[i], selected: i == asking),
    ];
    _tiles[grid] = _Tiles(
      focus: focus,
      sections: sections,
      entries: entries,
      depth: depth,
      selected: selected,
      asking: asking,
      qty: qty,
      counted: _counted,
      widgets: widgets,
    );
    return widgets;
  }

  Widget _sectionTile(String grid, int depth, MenuSection s, int index, {required bool selected, required bool short}) {
    final node = _focusOf(grid, _sectionKey(s));
    return _SectionButton(
      key: ValueKey(_sectionKey(s)),
      section: s,
      index: index,
      selected: selected,
      short: short,
      focusNode: node,
      onTap: selected ? () => _close(from: node) : () => _openAt(depth, s, from: node),
    );
  }

  Widget _entryTile(String grid, MenuEntry e, {required int qty, required bool selected}) {
    final node = _focusOf(grid, _entryKey(e));
    _dishOf[node] = e;
    final offered = grid == _offerGrid; // a tile of the tray that says what goes with a dish
    return _EntryButton(
      key: ValueKey(_entryKey(e)),
      entry: e,
      qty: qty,
      // (the tap that rang it here, if one just did: its count jumps once, on this grid's tile of it)
      landing: _landed == '${e.entryId}:${e.item}' ? _landing : null,
      grid: grid,
      selected: selected,
      focusNode: node,
      onTap: () => _tap(e, from: node, offered: offered),
      onLongPress: () => _longPress(e, from: node, offered: offered),
    );
  }

  Widget _grid({
    required String tiles,
    required String focus,
    Key? key,
    ScrollController? controller,
    double extraBottomPadding = 0.0,
    required List<MenuSection> sections,
    required List<MenuEntry> entries,
    required int depth,
    required int crossAxisCount,
    required double tileHeight,
    MenuSection? selected,
  }) => GridView(
    key: key,
    controller: controller,
    padding: EdgeInsets.fromLTRB(_gridPadding, _gridPadding, _gridPadding, _gridPadding + extraBottomPadding),
    physics: DrillDown.physics,
    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: crossAxisCount,
      mainAxisSpacing: _gridSpacing,
      crossAxisSpacing: _gridSpacing,
      mainAxisExtent: tileHeight,
    ),
    children: _tilesOf(tiles, focus: focus, sections: sections, entries: entries, depth: depth, selected: selected),
  );
}

/// One grid's tiles as they were last built, and what they were built from ([_MenuPanelState._tilesOf]).
class _Tiles {
  _Tiles({
    required this.focus,
    required this.sections,
    required this.entries,
    required this.depth,
    required this.selected,
    required this.asking,
    required this.qty,
    required this.counted,
    required this.widgets,
  });

  final String focus; // the grid the tiles' focus nodes are named by
  final List<MenuSection> sections;
  final List<MenuEntry> entries;
  final int depth;
  final MenuSection? selected;
  final int asking; // which of the dishes has its size or choices asked in the tray below, or -1
  final List<int> qty; // the count on each dish's tile
  int counted; // [_MenuPanelState._counted] when the counts were last read
  final List<Widget> widgets;
}

/// A category tile, in the colour the menu gives the category or one from the palette by its place among its
/// siblings, so a glance tells the sections apart.
class _SectionButton extends StatelessWidget {
  const _SectionButton({
    super.key,
    required this.section,
    required this.index,
    required this.onTap,
    this.selected = false,
    this.short = false,
    this.focusNode,
  });

  final MenuSection section;
  final int index;
  final bool selected;

  /// In a grid of categories alone ([_categoryTileHeight]): the name and the count stand together at the
  /// middle of a low tile. Among dishes the tile is as tall as theirs, the name at its top.
  final bool short;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final count = section.allEntries.length;
    final (name, _) = namesShown(section.name, section.secondName, chineseFirst: DishLanguage.chineseOf(context));
    final tint = categoryTint(scheme, hex: section.color, index: index);
    final bg = tint.fill;
    final fg = tint.text;
    final border = selected ? scheme.primary : tint.border.withValues(alpha: 0.65);
    // M3 Expressive shape morph: rounded 20dp card at rest -> asymmetric 24dp top / 8dp bottom tab opening
    // toward its dish grid when selected!
    final radius = selected
        ? const BorderRadius.vertical(top: Radius.circular(24), bottom: Radius.circular(8))
        : BorderRadius.circular(20);
    Widget title(int lines) => Text(
      name,
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleSmall?.copyWith(color: fg, fontWeight: FontWeight.w700),
    );
    final dishes = Text(
      count == 1 ? '1 dish' : '$count dishes',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.labelSmall?.copyWith(color: fg.withValues(alpha: 0.82)),
    );
    final arrow = Container(
      key: selected ? const ValueKey('menu-back') : null,
      padding: const EdgeInsets.all(3),
      decoration: ShapeDecoration(
        color: fg.withValues(alpha: selected ? 0.18 : 0.12),
        shape: MorphPolygonBorder(selected ? ExpressiveShape.cookie8 : ExpressiveShape.circle),
      ),
      child: Icon(selected ? Icons.expand_less : Icons.chevron_right, size: 15, color: fg),
    );
    return PressableScale(
      child: AnimatedContainer(
        duration: PosMotion.fastDuration,
        curve: PosMotion.fastSpatial,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: radius,
          border: Border.all(color: border, width: selected ? 2 : 1),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            focusNode: focusNode,
            onTap: onTap,
            child: short
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 10, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Flexible(child: title(2)),
                              dishes,
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        arrow,
                      ],
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: title(3)),
                        Row(
                          children: [
                            Expanded(child: dishes),
                            arrow,
                          ],
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _EntryButton extends StatelessWidget {
  const _EntryButton({
    super.key,
    required this.entry,
    required this.onTap,
    required this.onLongPress,
    this.qty = 0,
    this.landing,
    this.grid = '',
    this.selected = false,
    this.focusNode,
  });

  final MenuEntry entry;
  final int qty;

  /// The tap at this screen that just rang the dish, where one did: its count gives one small jump.
  final Arrival? landing;

  /// Which of the menu's grids the tile is in: a dish on two of them has a count on each.
  final String grid;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final available = entry.available;
    // The name the person at the screen reads is the big one; the other goes small under it.
    final (name, second) = namesShown(entry.name, entry.secondName, chineseFirst: DishLanguage.chineseOf(context));
    // Someone typed a number left: it stands where the price does, as 86 does once none are left.
    final left = available ? entry.left : null;
    final bg = !available
        ? scheme.surfaceContainerHighest
        : (selected ? scheme.primaryContainer : scheme.surfaceContainerLowest);
    final borderColor = !available
        ? scheme.outlineVariant.withValues(alpha: 0.5)
        : (selected ? scheme.primary : (qty > 0 ? scheme.primary.withValues(alpha: 0.65) : scheme.outlineVariant));
    // M3 Expressive shape morph: soft 18dp rounded card at rest -> crisp 10dp-12dp squircle when selected or rung!
    final radius = BorderRadius.circular(selected ? 10 : (qty > 0 ? 12 : 18));
    return PressableScale(
      enabled: available,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: borderColor, width: selected ? 2 : (qty > 0 ? 1.5 : 1)),
        ),
        child: InkWell(
          borderRadius: radius,
          focusNode: focusNode,
          onTap: available ? onTap : null,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.all(9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        entry.number ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w700,
                          fontFeatures: PosTheme.tabular,
                        ),
                      ),
                    ),
                    if (qty > 0) ...[
                      Landed(
                        landing: landing,
                        id: 'tile:$grid:${entry.entryId}:${entry.item}',
                        child: Container(
                          key: ValueKey('entry-qty:${entry.entryId}:${entry.item}'),
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: ShapeDecoration(
                            color: scheme.primary,
                            shape: const MorphPolygonBorder(ExpressiveShape.cookie8),
                          ),
                          child: Text(
                            '$qty×',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.onPrimary,
                              fontWeight: FontWeight.w800,
                              fontFeatures: PosTheme.tabular,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Container(
                      key: left == null ? null : ValueKey('entry-left:${entry.entryId}:${entry.item}'),
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: !available
                            ? scheme.errorContainer
                            : (left != null ? scheme.tertiaryContainer : scheme.secondaryContainer),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        !available ? '86' : (left != null ? '$left left' : entry.priceLabel),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: !available
                              ? scheme.onErrorContainer
                              : (left != null ? scheme.onTertiaryContainer : scheme.onSecondaryContainer),
                          fontWeight: FontWeight.w700,
                          fontFeatures: PosTheme.tabular,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            decoration: available ? null : TextDecoration.lineThrough,
                            color: available ? scheme.onSurface : scheme.onSurfaceVariant,
                            height: 1.15,
                          ),
                        ),
                      ),
                      if (second != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(
                            second,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontSize: 11.5),
                          ),
                        ),
                    ],
                  ),
                ),
                // only where a tap will ask something; on every dish with a rice group it would say nothing
                if (entry.needsChoice)
                  Align(
                    alignment: Alignment.bottomRight,
                    child: Icon(Icons.tune, size: 13, color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
