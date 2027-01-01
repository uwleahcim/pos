part of '../menu_panel.dart';

/// What the menu panel draws: the tabs and the search field in one row, the categories, the open category's
/// dishes below them, and the tray under the dishes, each at the height the trays' motion gives it.
mixin _MenuView
    on
        _MenuPanelCore,
        _MenuMenus,
        _MenuMotion,
        _MenuFocus,
        _MenuTrays,
        _MenuLoading,
        _MenuChoosing,
        _MenuSearching,
        _MenuKeys,
        _MenuTiles {
  List<MenuSection> _lastOpen = const []; // kept while the items tray animates closed
  (List<Menu>, String, double, Widget)? _tabsBuilt; // the tabs as last built: which, the one on screen, how tall
  var _trayOffered = false; // what the tray showed last: the dishes that go with one, not a dish's choices
  final _offerScroll = ScrollController();

  Widget _tabsFor(List<Menu> menus, String selected, double tall) {
    final last = _tabsBuilt;
    if (last != null && identical(last.$1, menus) && last.$2 == selected && last.$3 == tall) return last.$4;
    final tabs = _MenuTabs(menus: menus, selected: selected, tall: tall, onSelected: _showMenu);
    _tabsBuilt = (menus, selected, tall, tabs);
    return tabs;
  }

  @override
  Widget build(BuildContext context) {
    if (_menus == null) {
      final failed = _error;
      if (failed == null) return const Center(child: ExpressiveLoadingIndicator());
      // Said as every place the hub could not fill says it (docs/one-look.md). It was a line of the
      // program's own words over a button called Retry.
      return NotRead.because(
        failed,
        key: const ValueKey('menu-away'),
        onAgain: () {
          setState(() => _error = null); // reading again, and it shows
          unawaited(_load());
        },
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final usableWidth = math.max(1.0, constraints.maxWidth - _gridPadding * 2);
        final crossAxisCount = (usableWidth / (_maxCrossAxisExtent + _gridSpacing)).ceil().clamp(1, 99);
        final tileWidth = (usableWidth - _gridSpacing * (crossAxisCount - 1)) / crossAxisCount;
        final type = _typeOf(context);
        final words = DishLanguage.chineseOf(context) ? _wordsInChinese : _wordsOfADish;
        final tileHeight = math.max(tileWidth / _childAspectRatio, _aroundADish + words * type);
        _columns = crossAxisCount;
        _tileHeight = tileHeight;
        double gridHeightForRows(int rows) =>
            rows <= 0 ? 0.0 : _gridPadding * 2 + rows * tileHeight + (rows - 1) * _gridSpacing;

        final open = _open;
        if (open.isNotEmpty) {
          _lastOpen = open;
        }
        // The top row holds the menu tabs (Food, Drinks; Lunch at lunch) and the search field. With tabs it
        // stays while a category is open, so the other menu is always one tap away, and only the search field
        // fades; with one menu there are no tabs and the row folds away to give the dishes its room.
        final tabs = _openMenus.length > 1 ? _openMenus : const <Menu>[];
        final line = _topLine(context, constraints.maxWidth, tabs);
        final searching = open.isEmpty && _search.text.trim().isNotEmpty;
        final depth = open.isEmpty ? 0 : open.length - 1;
        final here = open.lastOrNull;
        final siblings = depth == 0 ? _top : open[depth - 1].sections;
        final topEntries = depth == 0 ? _topEntries : const <MenuEntry>[]; // a single category's own dishes

        // A grid of categories alone has their short tiles ([_categoryTileHeight], taller with larger type). A grid
        // that holds dishes as well keeps a dish's height for every tile: the top grid of a menu with one category,
        // which shows that category's dishes, and the grid under an open category that has dishes of its own beside
        // its categories (docs/how-much-fits.md).
        final shortTileHeight = _categoryTileHeight * type;
        final categoriesTileHeight = topEntries.isEmpty ? shortTileHeight : tileHeight;
        double tileHeightUnder(MenuSection open) =>
            open.entries.isEmpty && open.sections.isNotEmpty ? shortTileHeight : tileHeight;
        _categoriesTileHeight = categoriesTileHeight;
        double categoriesHeightForRows(int rows) =>
            rows <= 0 ? 0.0 : _gridPadding * 2 + rows * categoriesTileHeight + (rows - 1) * _gridSpacing;
        double heightUnder(MenuSection open, int rows) =>
            _gridPadding * 2 + rows * tileHeightUnder(open) + (rows - 1) * _gridSpacing;

        final found = searching ? _found : const <MenuEntry>[];
        final totalCategoryRows = ((siblings.length + topEntries.length) / crossAxisCount).ceil();
        final totalCategoriesContentHeight = categoriesHeightForRows(math.max(1, totalCategoryRows));
        final totalSearchRows = (found.length / crossAxisCount).ceil();
        // (that nothing was found is said in the middle of all the room there is)
        final totalSearchContentHeight = found.isEmpty ? constraints.maxHeight : gridHeightForRows(totalSearchRows);
        final topContentHeight = searching ? totalSearchContentHeight : totalCategoriesContentHeight;
        final minCategoriesHeight = math.min(
          topContentHeight,
          searching ? gridHeightForRows(1) : categoriesHeightForRows(1),
        );

        // The tray under the dishes: a dish's size and choices while one asks, else the dishes that go with
        // the dish rung last ([_rung]). One tray, so the two never stack on a phone.
        double targetRequiredHeight = 0.0;
        final pending = _pending;
        final offer = pending == null ? _offer : null;
        if (pending != null || offer != null) {
          final double neededRequiredHeight;
          if (pending != null) {
            final requiredCount =
                (pending.needsVariant ? pending.availableVariants.length : 0) +
                pending.asks.fold<int>(0, (sum, a) => sum + a.group.options.length);
            final requiredRows = requiredCount == 0 ? 1 : (requiredCount / crossAxisCount).ceil();
            neededRequiredHeight = _itemsDividerHeight + gridHeightForRows(requiredRows);
          } else {
            final rows = (offer!.entries.length / crossAxisCount).ceil();
            neededRequiredHeight = _GoesWithSection.heightOver(context) + gridHeightForRows(rows);
          }
          _trayOffered = pending == null;
          final minTopReserve = searching ? (line.high + gridHeightForRows(1)) : minCategoriesHeight;
          final minItemsReserve = here != null ? (_itemsDividerHeight + heightUnder(here, 1)) : 0.0;
          final maxRequiredHeight = math.max(0.0, constraints.maxHeight - minTopReserve - minItemsReserve);
          targetRequiredHeight = neededRequiredHeight.clamp(0.0, maxRequiredHeight);
        }

        double targetItemsHeight = 0.0;
        if (here != null) {
          final itemCount = here.sections.length + here.entries.length;
          final itemRows = itemCount == 0 ? 1 : (itemCount / crossAxisCount).ceil();
          final neededItemsHeight = _itemsDividerHeight + heightUnder(here, itemRows);
          final maxItemsHeight = math.max(0.0, constraints.maxHeight - minCategoriesHeight - targetRequiredHeight);
          targetItemsHeight = neededItemsHeight.clamp(0.0, maxItemsHeight);
        }

        double topHeight(double searchFactor) => tabs.isEmpty ? line.high * searchFactor : line.high;
        final targetSearchFactor = open.isEmpty ? 1.0 : 0.0;
        final availableForCategories = math.max(
          minCategoriesHeight,
          constraints.maxHeight - topHeight(targetSearchFactor) - targetItemsHeight - targetRequiredHeight,
        );
        final targetCategoriesHeight = math.min(topContentHeight, availableForCategories);

        final t = Curves.easeInOutCubic.transform(_transition.value);
        final currentSearchFactor = ui.lerpDouble(_fromSearchFactor, targetSearchFactor, t)!.clamp(0.0, 1.0);
        final showSearch = !(currentSearchFactor <= 0.005 && open.isNotEmpty);
        final showTop = tabs.isNotEmpty || showSearch;
        // (on a small phone on its side with large type the pane is lower than the row)
        final currentSearchHeight = showTop ? math.min(topHeight(currentSearchFactor), constraints.maxHeight) : 0.0;

        final rawCategoriesHeight = math.max(0.0, ui.lerpDouble(_fromCategoriesHeight, targetCategoriesHeight, t)!);
        final double currentCategoriesHeight = rawCategoriesHeight.clamp(
          0.0,
          math.max(0.0, constraints.maxHeight - currentSearchHeight),
        );
        final rawItemsHeight = math.max(0.0, ui.lerpDouble(_fromItemsHeight, targetItemsHeight, t)!);
        final double currentItemsHeight = rawItemsHeight.clamp(
          0.0,
          math.max(0.0, constraints.maxHeight - currentSearchHeight - currentCategoriesHeight),
        );
        final rawRequiredHeight = math.max(0.0, ui.lerpDouble(_fromRequiredHeight, targetRequiredHeight, t)!);
        final double currentRequiredHeight = rawRequiredHeight.clamp(
          0.0,
          math.max(0.0, constraints.maxHeight - currentSearchHeight - currentCategoriesHeight - currentItemsHeight),
        );

        _currentSearchFactor = currentSearchFactor;
        _currentCategoriesHeight = currentCategoriesHeight;
        _currentItemsHeight = currentItemsHeight;
        _currentRequiredHeight = currentRequiredHeight;

        final displayOpen = open.isNotEmpty ? open : _lastOpen;
        final displayHere = displayOpen.lastOrNull;
        // while the tray closes it still shows what it showed last
        final displayPending = pending ?? (_trayOffered ? null : _lastPending);
        final displayOffer = offer ?? (pending == null && _trayOffered ? _lastOffer : null);
        // the dish the tray is about stays in view while the tray opens under it
        final subject = pending?.entry ?? offer?.of;

        final pendingTopIndex = subject != null && here == null
            ? topEntries.indexWhere((e) => _sameEntry(e, subject))
            : -1;
        final extraBottomSpace = _categoriesScroll.syncViewport(
          totalTileCount: siblings.length + topEntries.length,
          selectedTileIndex: here != null
              ? siblings.indexOf(here)
              : pendingTopIndex >= 0
              ? siblings.length + pendingTopIndex
              : -1,
          crossAxisCount: crossAxisCount,
          tileHeight: categoriesTileHeight,
          gridPadding: _gridPadding,
          gridSpacing: _gridSpacing,
          currentViewportHeight: currentCategoriesHeight,
          targetViewportHeight: targetCategoriesHeight,
          progress: t,
        );

        final searchExtraBottomSpace = searching
            ? _searchScroll.syncViewport(
                totalTileCount: found.length,
                selectedTileIndex: subject != null ? found.indexWhere((e) => _sameEntry(e, subject)) : -1,
                crossAxisCount: crossAxisCount,
                tileHeight: tileHeight,
                gridPadding: _gridPadding,
                gridSpacing: _gridSpacing,
                currentViewportHeight: currentCategoriesHeight,
                targetViewportHeight: targetCategoriesHeight,
                progress: t,
              )
            : 0.0;

        _CategoryScrollController? itemsScroll;
        double itemsExtraBottomSpace = 0.0;
        if (displayHere != null) {
          itemsScroll = _itemsScrollFor(displayHere.sectionId);
          _itemsTileHeight = tileHeightUnder(displayHere);
          final entryIdx = subject != null ? displayHere.entries.indexWhere((e) => _sameEntry(e, subject)) : -1;
          final selectedItemTileIndex = entryIdx >= 0 ? displayHere.sections.length + entryIdx : -1;
          itemsExtraBottomSpace = itemsScroll.syncViewport(
            totalTileCount: displayHere.sections.length + displayHere.entries.length,
            selectedTileIndex: selectedItemTileIndex,
            crossAxisCount: crossAxisCount,
            tileHeight: tileHeightUnder(displayHere),
            gridPadding: _gridPadding,
            gridSpacing: _gridSpacing,
            currentViewportHeight: math.max(0.0, currentItemsHeight - _itemsDividerHeight),
            targetViewportHeight: math.max(0.0, targetItemsHeight - _itemsDividerHeight),
            progress: t,
          );
        }

        if (_categoriesScroll.syncActive ||
            _searchScroll.syncActive ||
            (itemsScroll != null && itemsScroll.syncActive)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _categoriesScroll.syncToDesired();
            _searchScroll.syncToDesired();
            itemsScroll?.syncToDesired();
          });
        }

        // The field and the tabs are the same widgets from frame to frame, like the tiles ([_tilesOf]): only
        // the fade and the heights around them move.
        // Once a category is open the field takes no taps, from its first frame on (a quick tap on it brought
        // up a phone's keyboard for a field that nobody saw), and the arrows do not stop on it either.
        final going = open.isNotEmpty || currentSearchFactor < 0.5;
        final searchField = Opacity(
          opacity: currentSearchFactor,
          child: ExcludeFocusTraversal(
            excluding: going,
            child: IgnorePointer(ignoring: going, child: _level(_searchLevel, _searchField(line))),
          ),
        );
        final alone = _searchAlone;

        // Each part has a key of its own: the top row and the trays come and go, and without keys the grids
        // after them would be taken for other widgets and built from nothing, every tile, in a single frame.
        final column = Column(
          children: [
            if (showTop)
              SizedBox(
                key: const ValueKey('menu-top'),
                height: currentSearchHeight,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    minHeight: line.high,
                    maxHeight: line.high,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(_TopLine.side, _TopLine.over, _TopLine.side, _TopLine.under),
                      // The field stands in the same place of this row whatever it shares the line with, so that
                      // what is typed in it, and its keyboard, stay.
                      child: Row(
                        children: [
                          ExcludeFocus(
                            excluding: alone,
                            child: Offstage(
                              offstage: alone || tabs.isEmpty,
                              child: SizedBox(
                                width: line.menus,
                                child: tabs.isEmpty ? null : _tabsFor(tabs, _menu!.menu, line.tall - 4),
                              ),
                            ),
                          ),
                          SizedBox(width: alone || tabs.isEmpty ? 0 : _TopLine.between),
                          Expanded(child: searchField),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            SizedBox(
              key: const ValueKey('menu-categories'),
              height: currentCategoriesHeight,
              child: _level(
                _topLevel,
                searching && found.isEmpty
                    ? const MiddleWords(
                        key: ValueKey('menu-none'),
                        icon: Icons.search_off,
                        words: 'No dish on the menu is called that.',
                      )
                    : searching
                    ? _grid(
                        tiles: 'search',
                        focus: 'search',
                        key: const ValueKey('search-grid'),
                        controller: _searchScroll,
                        extraBottomPadding: searchExtraBottomSpace,
                        sections: const [],
                        entries: found,
                        depth: 0,
                        crossAxisCount: crossAxisCount,
                        tileHeight: tileHeight,
                      )
                    : _grid(
                        tiles: 'categories',
                        focus: 'categories-$depth',
                        key: ValueKey('categories-$depth'),
                        controller: _categoriesScroll,
                        extraBottomPadding: extraBottomSpace,
                        sections: siblings,
                        entries: topEntries,
                        depth: depth,
                        selected: here,
                        crossAxisCount: crossAxisCount,
                        tileHeight: categoriesTileHeight,
                      ),
              ),
            ),
            if (currentItemsHeight > 0.5 && displayHere != null)
              SizedBox(
                key: const ValueKey('menu-dishes'),
                height: currentItemsHeight,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    minHeight: math.max(currentItemsHeight, _itemsDividerHeight + 1.0),
                    maxHeight: math.max(currentItemsHeight, _itemsDividerHeight + 1.0),
                    child: ColoredBox(
                      color: Theme.of(context).colorScheme.surfaceContainerLow,
                      child: _level(
                        _dishLevel,
                        DrillDown(
                          onClose: _close,
                          header: const Divider(height: _itemsDividerHeight, thickness: _itemsDividerHeight),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            layoutBuilder: oneOfEach(),
                            child: _grid(
                              tiles: 'items',
                              focus: 'items-${displayHere.sectionId}',
                              key: ValueKey('items-${displayHere.sectionId}'),
                              controller: itemsScroll,
                              extraBottomPadding: itemsExtraBottomSpace,
                              sections: displayHere.sections,
                              entries: displayHere.entries,
                              depth: displayOpen.length,
                              crossAxisCount: crossAxisCount,
                              tileHeight: tileHeightUnder(displayHere),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (currentRequiredHeight > 0.5 && displayPending != null)
              SizedBox(
                key: const ValueKey('required-selections'),
                height: currentRequiredHeight,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    minHeight: math.max(currentRequiredHeight, _itemsDividerHeight + 1.0),
                    maxHeight: math.max(currentRequiredHeight, _itemsDividerHeight + 1.0),
                    child: _level(_choiceLevel, _trayFor(displayPending, crossAxisCount, tileHeight)),
                  ),
                ),
              )
            else if (currentRequiredHeight > 0.5 && displayOffer != null)
              SizedBox(
                key: const ValueKey('goes-with'),
                height: currentRequiredHeight,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    // never laid out shorter than its own top line: while the tray opens and closes that
                    // line is cut by the tray's edge, not squeezed
                    minHeight: math.max(currentRequiredHeight, _GoesWithSection.least(context)),
                    maxHeight: math.max(currentRequiredHeight, _GoesWithSection.least(context)),
                    child: _level(
                      _choiceLevel,
                      // While the trays move a tile here is not where it was a moment ago: a second tap meant
                      // for the dish above (two of it, quickly) must not ring a suggestion instead.
                      IgnorePointer(
                        ignoring: _transition.isAnimating,
                        child: _GoesWithSection(
                          of: displayOffer.of,
                          crossAxisCount: crossAxisCount,
                          tileHeight: tileHeight,
                          onClose: _closeOffer,
                          scroll: _offerScroll,
                          tiles: _tilesOf(
                            _offerGrid,
                            focus: _offerGrid,
                            sections: const [],
                            entries: displayOffer.entries,
                            depth: 0,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
        // every key pressed with the focus in the menu passes here on its way up: [_onKey]
        return Focus(
          canRequestFocus: false,
          skipTraversal: true,
          includeSemantics: false,
          onKeyEvent: _onKey,
          child: column,
        );
      },
    );
  }

  /// One level of the menu, in the node that says whether the keyboard's focus is somewhere in it.
  Widget _level(FocusNode node, Widget child) =>
      Focus(focusNode: node, canRequestFocus: false, skipTraversal: true, includeSemantics: false, child: child);
}

/// The menus open now as M3 Expressive connected tabs (Food, Drinks; Lunch at lunch), the one on screen
/// morphed into a stadium pill. One row shared with the search field: a tap switches the categories below,
/// whatever was open on the other menu closes. More of them than the line holds slide sideways, as the seats of a
/// table do, and the one on screen is kept in view.
class _MenuTabs extends StatefulWidget {
  const _MenuTabs({required this.menus, required this.selected, required this.tall, required this.onSelected});

  final List<Menu> menus;
  final String selected;
  final double tall;
  final ValueChanged<String> onSelected;

  static double wide(BuildContext context, List<Menu> menus) =>
      ExpressiveButtonGroup.wide(context, [for (final m in menus) m.name], compactPadding: true);

  @override
  State<_MenuTabs> createState() => _MenuTabsState();
}

class _MenuTabsState extends State<_MenuTabs> {
  final _slide = ScrollController();
  final _tabs = <String, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    _bringIn(Duration.zero);
  }

  @override
  void didUpdateWidget(_MenuTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) _bringIn(const Duration(milliseconds: 220));
  }

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  /// Slides the menu on screen into view, as far as it has to; one that is in view stays where it is.
  void _bringIn(Duration duration) => WidgetsBinding.instance.addPostFrameCallback((_) {
    final tab = _tabs[widget.selected]?.currentContext?.findRenderObject();
    if (!mounted || tab == null || !_slide.hasClients) return;
    for (final policy in const [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      // (only this line: what else can be scrolled around the menu stays)
      unawaited(_slide.position.ensureVisible(tab, duration: duration, curve: Curves.easeOut, alignmentPolicy: policy));
    }
  });

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: _slide,
    scrollDirection: Axis.horizontal,
    child: ExpressiveButtonGroup<String>(
      key: const ValueKey('menu-tabs'),
      height: widget.tall,
      compactPadding: true,
      segments: [
        for (final m in widget.menus)
          ExpressiveSegment(value: m.menu, label: m.name, segmentKey: _tabs.putIfAbsent(m.menu, GlobalKey.new)),
      ],
      selected: widget.selected,
      onSelected: widget.onSelected,
    ),
  );
}
