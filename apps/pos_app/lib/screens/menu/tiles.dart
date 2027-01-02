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
    final called = theme.textTheme.titleSmall?.copyWith(color: fg, fontWeight: FontWeight.w700);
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
      child: Semantics(
        expanded: selected, // (which also keeps a double tap from shutting it again: [SecondTouch])
        child: Icon(selected ? Icons.expand_less : Icons.chevron_right, size: 15, color: fg),
      ),
    );
    return PressableScale(
      child: AnimatedContainer(
        duration: PosMotion.fastDuration,
        curve: PosMotion.fastSpatial,
        decoration: BoxDecoration(color: bg, borderRadius: radius),
        // (drawn over the tile, so that the wider one of an open category takes nothing of its words' room)
        foregroundDecoration: BoxDecoration(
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
                    padding: const EdgeInsets.fromLTRB(13, 7, 11, 7),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Flexible(child: FewLines(name, lines: 3, style: called)),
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
                    padding: const EdgeInsets.all(11),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: FewLines(name, lines: 3, style: called)),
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
    final colors = PosColors.of(context);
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
    // what stands over the names: the number, how many of it are on the check, the price
    final signs = theme.textTheme.labelMedium!.copyWith(fontWeight: FontWeight.w700, fontFeatures: PosTheme.tabular);
    return PressableScale(
      enabled: available,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: borderColor, width: selected ? 2 : (qty > 0 ? 1.5 : 1)),
        ),
        // (lit while its size or its choices are asked in the tray: the next tap puts them away)
        child: Semantics(
          button: true,
          selected: selected,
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
                  _EndToEnd(
                    // (the price in its pill is the tallest of them)
                    tall: 3 + wordsSize(context, entry.priceLabel, signs).height,
                    first: Text(entry.number ?? '', style: signs.copyWith(color: scheme.primary)),
                    rest: [
                      if (qty > 0) ...[
                        Landed(
                          landing: landing,
                          id: 'tile:$grid:${entry.entryId}:${entry.item}',
                          child: Container(
                            key: ValueKey('entry-qty:${entry.entryId}:${entry.item}'),
                            // (as tall as the price beside it: the names stay where they are as it comes)
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                            decoration: ShapeDecoration(
                              color: scheme.primary,
                              shape: const MorphPolygonBorder(ExpressiveShape.cookie8),
                            ),
                            child: Text(
                              '$qty×',
                              style: signs.copyWith(color: scheme.onPrimary, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      Container(
                        key: left == null ? null : ValueKey('entry-left:${entry.entryId}:${entry.item}'),
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                        decoration: BoxDecoration(
                          // (running out is in amber, beside the red of what did)
                          color: !available
                              ? scheme.errorContainer
                              : (left != null ? colors.waiting : scheme.secondaryContainer),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          !available ? '86' : (left != null ? '$left left' : entry.priceLabel),
                          style: signs.copyWith(
                            color: !available
                                ? scheme.onErrorContainer
                                : (left != null ? colors.waitingText : scheme.onSecondaryContainer),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Expanded(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: _DishNames(name, second, available: available, beforeASign: entry.needsChoice),
                        ),
                        // only where a tap will ask something; on every dish with a rice group it would say nothing
                        if (entry.needsChoice)
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: Icon(Icons.tune, size: 13, color: scheme.onSurfaceVariant),
                          ),
                      ],
                    ),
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

/// [first] at the left and [rest] at the right of a line that is [tall]. Where the line is too short for them they are
/// drawn smaller, all alike, and none is cut; what stands under the line stays where it is.
class _EndToEnd extends StatelessWidget {
  const _EndToEnd({required this.tall, required this.first, required this.rest});

  final double tall;
  final Widget first;
  final List<Widget> rest;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: tall,
    child: LayoutBuilder(
      builder: (context, box) => FittedBox(
        fit: BoxFit.scaleDown,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: box.maxWidth),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Padding(padding: const EdgeInsets.only(right: 4), child: first),
              Row(children: rest),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Both names of a dish on its tile, whole: the one the person at the screen reads, and the other one small under it.
/// Each takes up to three lines where the tile has room for them, and is drawn smaller before it is cut
/// ([drawnWithin]).
class _DishNames extends StatelessWidget {
  const _DishNames(this.name, this.second, {required this.available, required this.beforeASign});

  final String name;
  final String? second;
  final bool available;

  /// The sign of a dish that asks for something stands in the corner under them: the other name ends before it.
  final bool beforeASign;

  static const _lines = 3;
  static const _sign = 16.0;

  /// How small the other name is drawn, of its own size, in type of the usual size: its letters are as small then as the
  /// large one's may be. In larger type it may be drawn smaller than this before they are.
  static const _leastOfTheOther = 0.85;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final large = theme.textTheme.titleSmall!.copyWith(
      decoration: available ? null : TextDecoration.lineThrough,
      color: available ? scheme.onSurface : scheme.onSurfaceVariant,
      height: 1.15,
    );
    final small = theme.textTheme.bodySmall!.copyWith(color: scheme.onSurfaceVariant, fontSize: 11.5);
    return LayoutBuilder(
      builder: (context, box) {
        // (the other one has a line at the least)
        final second = this.second, under = second == null ? 0 : 1 + wordsSize(context, second, small).height;
        final it = drawnWithin(context, name, large, room: box.maxWidth, lines: _lines, tall: box.maxHeight - under);
        final called = Text(name, style: it.style, maxLines: it.lines, overflow: TextOverflow.ellipsis);
        if (second == null) return called;
        final right = beforeASign ? _sign : 0.0;
        final other = drawnWithin(
          context,
          second,
          small,
          room: box.maxWidth - right,
          lines: _lines,
          tall: box.maxHeight - 1 - tallestOf(context, [name], it.style, box.maxWidth, lines: it.lines),
          least: math.max(OneLine.least, _leastOfTheOther / _typeOf(context)),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            called,
            Padding(
              padding: EdgeInsets.only(top: 1, right: right),
              child: Text(second, style: other.style, maxLines: other.lines, overflow: TextOverflow.ellipsis),
            ),
          ],
        );
      },
    );
  }
}
