part of '../menu_panel.dart';

/// What goes with a dish: the dishes the menu suggests for the one just rung, as they can be rung right
/// now, shown in the tray under the dishes.
mixin _MenuGoesWith on _MenuPanelCore, _MenuMenus, _MenuMotion, _MenuTrays {
  /// The dishes the menu says go with [rung], as they can be rung right now, in the order the manager put
  /// them: each where it is on the menu on screen, else on another menu that is open (a beer with the duck,
  /// from the Drinks tab). One that is on no open menu, or sold out, is not suggested.
  List<MenuEntry> _goingWith(MenuEntry rung) {
    if (rung.goesWith.isEmpty) return const [];
    final here = _menu?.menu;
    final places = _places;
    final out = <MenuEntry>[];
    for (final code in rung.goesWith) {
      final sold = [
        for (final place in places[code] ?? const <(String, MenuEntry)>[])
          if (place.$2.available) place,
      ];
      final entry = (sold.where((place) => place.$1 == here).firstOrNull ?? sold.firstOrNull)?.$2;
      if (entry != null && !out.any((e) => e.item == entry.item)) out.add(entry);
    }
    return out;
  }

  /// A dish from the menu just went on the order ([tile] is its tile): the dishes the menu says go with it
  /// open in the tray under the dishes, each as its own tile, one tap to add. Only a suggestion: nothing goes
  /// on the order by itself, and a dish that names none opens nothing. Another of the same dish leaves the
  /// tray as it is; another dish replaces it with its own, or closes it.
  ///
  /// A dish rung from that tray ([offered]) changes nothing here: what was suggested suggests nothing
  /// further, and the tray stays for the next of them.
  void _rung(MenuEntry entry, {FocusNode? tile, bool offered = false}) {
    if (offered || !mounted) return;
    final with_ = _goingWith(entry);
    final open = _offer;
    if (with_.isEmpty) {
      _closeOffer();
      return;
    }
    if (open != null && _sameEntry(open.of, entry) && listEquals(open.entries, with_)) return;
    final offer = _Offer(entry, with_, tile);
    _startTransition(resetScroll: false);
    setState(() {
      _offer = offer;
      _lastOffer = offer;
    });
  }

  /// The menu was read again while the tray showed what goes with a dish: the same dish as the menu has it
  /// now, with what goes with it now (a dish just 86'd is gone from the tray, one a manager added is in it).
  _Offer? _offerOn(_Offer? offer) {
    if (offer == null) return null;
    final of = (_places[offer.of.item] ?? const <(String, MenuEntry)>[])
        .map((place) => place.$2)
        .where((e) => _sameEntry(e, offer.of))
        .firstOrNull;
    if (of == null) return null;
    final with_ = _goingWith(of);
    return with_.isEmpty ? null : _Offer(of, with_, offer.tile);
  }

  /// The dish whose suggestions the tray shows, by its item code, for a tile tapped there ([offered]): what
  /// the line says it went with. Read when the tile is tapped, not when it was built: the tiles are kept
  /// while the same dishes are suggested, and two dishes can suggest the same ones.
  String? _offeredWith(bool offered) => offered ? (_offer ?? _lastOffer)?.of.item : null;
}

/// The dishes the menu says go with a dish that was just rung ([_MenuPanelState._rung]), as the tray under
/// the dishes shows them.
class _Offer {
  const _Offer(this.of, this.entries, this.tile);

  /// The dish that was rung.
  final MenuEntry of;

  /// What goes with it, each as it can be rung right now.
  final List<MenuEntry> entries;

  /// The focus node of the tile it was rung from: Escape in the tray takes the keyboard's focus back there.
  final FocusNode? tile;
}

/// The tray that says what goes with the dish just rung: a line naming that dish, then each suggestion as the
/// dish's own tile, in the menu's grid. A tap adds one, a hold opens its sheet, and it shows how many are on
/// the order, exactly as its tile in its own category does. Closed with its button, by pulling down, or by
/// going on to another dish or category.
class _GoesWithSection extends StatelessWidget {
  const _GoesWithSection({
    required this.of,
    required this.crossAxisCount,
    required this.tileHeight,
    required this.onClose,
    required this.scroll,
    required this.tiles,
  });

  final MenuEntry of;
  final int crossAxisCount;
  final double tileHeight;
  final VoidCallback onClose;
  final ScrollController scroll;
  final List<Widget> tiles;

  static const _lineHeight = 32.0;
  static const _topPadding = 2.0;

  /// The room the tray takes beyond a plain grid of its tiles: the rule on top and the line that names the
  /// dish, less the padding it does without over its first row. The line grows with large type.
  static double heightOver(BuildContext context) => _itemsDividerHeight + _line(context) + _topPadding - _gridPadding;

  /// The least height it can be laid out in: its rule, the line that names the dish, and a sliver of tiles.
  static double least(BuildContext context) => _itemsDividerHeight + _line(context) + 1.0;

  static double _line(BuildContext context) =>
      math.max(_lineHeight, MediaQuery.textScalerOf(context).scale(12) * 1.5 + 8);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (name, _) = namesShown(of.name, of.secondName, chineseFirst: DishLanguage.chineseOf(context));
    return ColoredBox(
      color: scheme.surfaceContainer,
      child: DrillDown(
        onClose: onClose,
        header: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Divider(height: _itemsDividerHeight, thickness: _itemsDividerHeight),
            SizedBox(
              height: _line(context),
              child: Padding(
                padding: const EdgeInsets.only(left: 14, right: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Goes with $name',
                        key: const ValueKey('goes-with-title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('goes-with-close'),
                      tooltip: 'Close',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 40, minHeight: _lineHeight),
                      icon: Icon(Icons.close, size: 18, color: scheme.onSurfaceVariant),
                      onPressed: onClose,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        child: GridView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(_gridPadding, _topPadding, _gridPadding, _gridPadding),
          physics: DrillDown.physics,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            mainAxisSpacing: _gridSpacing,
            crossAxisSpacing: _gridSpacing,
            mainAxisExtent: tileHeight,
          ),
          children: tiles,
        ),
      ),
    );
  }
}
