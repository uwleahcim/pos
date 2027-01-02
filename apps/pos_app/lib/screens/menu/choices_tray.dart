part of '../menu_panel.dart';

/// The tray that asks a dish's size and required choices under the dishes: an answer tapped, a choice that
/// is a dish held, and the dish going on the order once nothing is left to ask.
mixin _MenuChoosing on _MenuPanelCore, _MenuMenus, _MenuFocus, _MenuTrays, _MenuGoesWith, _MenuLoading {
  // the choices tray as last built: see [_trayFor]
  (_PendingItemSelection, int, int, double, Menus?, Widget)? _trayBuilt;
  var _answered = 0; // goes up with every answer given in the choices tray
  final _trayScroll = ScrollController();

  void _selectPendingVariant(VariantOffer variant) {
    final pending = _pending;
    if (pending == null || !variant.available) return;
    pending.selectedVariantId = variant.variantId;
    _settlePending(pending);
  }

  void _togglePendingOption(_Ask ask, OptionDetail option) {
    final pending = _pending;
    if (pending == null || !ask.taps(option)) return;
    pending.toggle(ask, option);
    _settlePending(pending, answered: ask.answered);
  }

  /// What a hold on a choice opens, as it does in a dish's sheet ([ChoicesEditor]): the sheet of a dish that can
  /// be sold, else the 86 box where there is one to open.
  VoidCallback? _holdPendingOption(_Ask ask, OptionDetail option) {
    if (option.isDish && option.available) return () => _longPressPendingOption(ask, option);
    return (_menus?.marks(option) ?? false) ? () => _eightySixOption(option) : null;
  }

  /// The 86 box of a choice. The tray stays up, and has the choice as it was marked once the menu is read again
  /// ([_PendingItemSelection.stand]).
  Future<void> _eightySixOption(OptionDetail option) async {
    await eightySixChoice(context, widget.api, option, by: widget.by);
    await _load();
  }

  /// A hold on a choice that is a dish: that dish's own sheet, every choice on it and a note to the kitchen,
  /// as a hold on its menu tile would open it. Done chooses the dish with what was picked there.
  Future<void> _longPressPendingOption(_Ask ask, OptionDetail option) async {
    final pending = _pending;
    if (pending == null) return;
    final inside = await showDialog<Choices>(
      context: context,
      builder: (_) => DishChoicesSheet(
        api: widget.api,
        option: option,
        initial: ask.choices.nested[option.optionId],
        kitchenNotes: widget.api.kitchenNotesKnown,
        by: widget.by,
        onMarked: (_) => _load(),
        onEightySix: (_menus?.marks(option) ?? false) ? () => _eightySixOption(option) : null,
      ),
    );
    if (inside == null || !mounted || _pending != pending) return;
    pending.answered(ask, option, inside);
    _settlePending(pending);
  }

  /// The tray closes and the dish goes on the order once nothing is left to ask; otherwise it shows the rest.
  ///
  /// Once the dish is on the order the focus is on its tile, for one more of it or the next dish: the choice
  /// that was picked, with the keyboard, a finger or the mouse, is gone with the tray. While questions are
  /// left, a choice picked with the keyboard moves the focus on to the first of them as soon as the one just
  /// picked in has its answer ([answered]), and leaves it put while that one wants more; a choice touched or
  /// clicked keeps the focus ([TapTakesFocus]).
  void _settlePending(_PendingItemSelection pending, {bool answered = true}) {
    final keyed = _keying && _choiceLevel.hasFocus;
    if (pending.isComplete) {
      final chosen = pending.toChosenLine();
      _closePending();
      _choose(chosen);
      _rung(pending.entry, tile: pending.tile, offered: pending.offered);
      final tile = pending.tile;
      if (tile != null) _want(tile);
    } else {
      setState(() => _answered++);
      if (keyed && answered) _focusOpenChoice(pending);
    }
  }

  /// The focus goes to the first choice of the first question the tray still asks.
  void _focusOpenChoice(_PendingItemSelection pending) {
    final next = pending.firstOpen;
    if (next != null) _want(_focusOf('tray', next.$1), scroll: _trayScroll, index: next.$2);
  }

  /// The tray that asks a dish's size and choices, the same widget until an answer changes what it shows, or the
  /// menu what is sold out: every roll of the maki combination is a button in it, and none of them changes while
  /// the tray opens.
  Widget _trayFor(_PendingItemSelection pending, int crossAxisCount, double tileHeight) {
    final last = _trayBuilt;
    if (last != null &&
        identical(last.$1, pending) &&
        last.$2 == _answered &&
        last.$3 == crossAxisCount &&
        last.$4 == tileHeight &&
        identical(last.$5, _menus)) {
      return last.$6;
    }
    final tray = _RequiredSelectionsSection(
      pending: pending,
      crossAxisCount: crossAxisCount,
      tileHeight: tileHeight,
      onSelectVariant: _selectPendingVariant,
      onToggleOption: _togglePendingOption,
      holdOf: _holdPendingOption,
      onClose: _closePending,
      scroll: _trayScroll,
      focusOf: (tile) => _focusOf('tray', tile),
    );
    _trayBuilt = (pending, _answered, crossAxisCount, tileHeight, _menus, tray);
    return tray;
  }
}

/// A dish tapped on the grid whose tap could not add it yet: the size or the required choices it still needs,
/// asked in the tray under the dishes. A choice that is a dish (a roll of the maki combination) brings that
/// dish's defaults and asks, under it, what they leave open ("Kappa Maki · Sauce"); the tray grows and shrinks
/// with the questions. Once everything is answered the line goes on the check.
class _PendingItemSelection {
  _PendingItemSelection({
    required this.entry,
    this.detail,
    required this.availableVariants,
    required this.needsVariant,
    this.selectedVariantId,
    required this.requiredGroups,
    required this.choices,
    this.tile,
    this.offered = false,
    this.wentWith,
  }) {
    _askPicked(detail?.groups ?? const [], choices, '');
  }

  /// The focus node of the tile that was tapped: the keyboard's focus goes back to it from the tray.
  final FocusNode? tile;

  /// It was tapped among the dishes that go with another dish: once it is on the order those are back in the
  /// tray, and it suggests nothing itself ([_MenuPanelState._rung]).
  final bool offered;

  /// That other dish, by its item code: what the line says it went with ([ChosenLine.wentWith]).
  final String? wentWith;

  static String variantKey(VariantOffer v) => 'req-variant:${v.variantId}';
  static String optionKey(_Ask ask, OptionDetail o) => 'req-option:${ask.path}${ask.group.groupId}:${o.optionId}';

  /// The first choice of the first question still open, by its button's key and its place among the tray's
  /// buttons (the sizes first, then each question's choices): where the keyboard's focus goes next.
  (String, int)? get firstOpen {
    var at = 0;
    if (needsVariant) {
      if (selectedVariantId == null) {
        for (final (i, v) in availableVariants.indexed) {
          if (v.available) return (variantKey(v), i);
        }
      }
      at = availableVariants.length;
    }
    for (final ask in asks) {
      if (!ask.answered) {
        for (final (i, o) in ask.group.options.indexed) {
          if (o.available) return (optionKey(ask, o), at + i);
        }
      }
      at += ask.group.options.length;
    }
    return null;
  }

  final MenuEntry entry;
  ItemDetail? detail;
  List<VariantOffer> availableVariants;
  final bool needsVariant;
  String? selectedVariantId;

  /// The dish's own required groups that its defaults do not answer.
  List<GroupDetail> requiredGroups;
  final Choices choices;

  /// For each chosen choice that is a dish (by its path of option ids): that dish's required groups its
  /// defaults did not answer, asked under it for as long as it stays chosen.
  final Map<String, List<GroupDetail>> _nestedAsks = {};

  /// Every question the tray asks, the dish's own first, then those on each chosen dish in menu order.
  List<_Ask> get asks => [
    for (final g in requiredGroups) _Ask(g, choices, path: ''),
    ..._asksInside(detail?.groups ?? const [], choices, ''),
  ];

  List<_Ask> _asksInside(List<GroupDetail> groups, Choices choices, String path) => [
    for (final g in groups)
      for (final o in g.options)
        if (o.groups.isNotEmpty && choices.picked(g.groupId, o.optionId)) ...[
          for (final ng in _nestedAsks['$path${o.optionId}'] ?? const <GroupDetail>[])
            _Ask(ng, choices.inside(o.optionId), path: '$path${o.optionId}/', under: o.name),
          ..._asksInside(o.groups, choices.inside(o.optionId), '$path${o.optionId}/'),
        ],
  ];

  void _askPicked(List<GroupDetail> groups, Choices choices, String path) {
    for (final g in groups) {
      for (final o in g.options) {
        if (o.groups.isEmpty || !choices.picked(g.groupId, o.optionId)) continue;
        _askInside(o, choices, '$path${o.optionId}');
        _askPicked(o.groups, choices.inside(o.optionId), '$path${o.optionId}/');
      }
    }
  }

  /// A dish was chosen as a choice: it comes with its defaults, and what they leave open is asked under it.
  void _askInside(OptionDetail option, Choices choices, String key) {
    final inside = choices.inside(option.optionId);
    if (inside.selections.isEmpty) fillDefaults(option.groups, inside);
    _nestedAsks[key] = _asked(option.groups, inside, _nestedAsks[key] ?? const []);
  }

  /// Which of [groups] the tray asks: those it asked [before], and every required one still without its picks.
  static List<GroupDetail> _asked(List<GroupDetail> groups, Choices choices, List<GroupDetail> before) => [
    for (final g in groups)
      if (before.any((b) => b.groupId == g.groupId) || (g.required && !_Ask(g, choices, path: '').answered)) g,
  ];

  /// The dish as it stands now that something was sold out or brought back ([onSale], by the id of a size or a
  /// choice): here, or at another screen while the tray was up. What was picked and is gone is asked again, and a
  /// question its default had answered is asked where that is gone.
  void stand(Map<String, bool> onSale) {
    availableVariants = [for (final size in availableVariants) markedSize(size, onSale)];
    if (needsVariant && !availableVariants.any((v) => v.available && v.variantId == selectedVariantId)) {
      selectedVariantId = null;
    }
    final read = detail;
    if (read == null) return;
    final now = detail = markedDish(read, onSale);
    requiredGroups = _asked(now.groups, choices, requiredGroups);
    _askPicked(now.groups, choices, '');
  }

  /// A tap on a choice in the tray: a single-pick group takes it, a multi-pick group adds or removes it up to
  /// its limit. A choice that is a dish starts asking that dish's open questions; one taken off stops.
  void toggle(_Ask ask, OptionDetail option) {
    final group = ask.group;
    final choices = ask.choices;
    final current = choices.selections[group.groupId] ?? const <String>[];
    if (group.single) {
      choices.selections[group.groupId] = [option.optionId];
    } else if (current.contains(option.optionId)) {
      // where the group takes several of one choice, a tap on a chosen one adds another while there is room; one
      // sold out since it was picked comes off
      if (!choices.addOne(group, option)) {
        choices.selections[group.groupId] = [...current]..remove(option.optionId);
      }
    } else if (choices.room(group)) {
      choices.selections[group.groupId] = [...current, option.optionId];
    }
    choices.settle(group);
    _followPicks(ask, group);
  }

  /// The dish's own sheet answered for a choice that is a dish: its choices are taken as they are and the
  /// dish is chosen, so the tray asks about it only what the sheet left open, which is nothing.
  void answered(_Ask ask, OptionDetail option, Choices inside) {
    ask.choices.nested[option.optionId] = inside;
    ask.choices.take(ask.group, option.optionId);
    _nestedAsks.remove('${ask.path}${option.optionId}'); // asked again from what the sheet chose
    _followPicks(ask, ask.group);
  }

  /// After a pick in [group]: a dish now chosen starts asking its open questions, one taken off stops.
  void _followPicks(_Ask ask, GroupDetail group) {
    final choices = ask.choices;
    for (final o in group.options) {
      if (o.groups.isEmpty) continue;
      final key = '${ask.path}${o.optionId}';
      if (!choices.picked(group.groupId, o.optionId)) {
        _nestedAsks.remove(key);
      } else if (!_nestedAsks.containsKey(key)) {
        _askInside(o, choices, key);
      }
    }
  }

  bool get isComplete => selectedVariantId != null && asks.every((a) => a.answered);

  ChosenLine toChosenLine() {
    final variant = availableVariants.firstWhere(
      (v) => v.variantId == selectedVariantId,
      orElse: () => availableVariants.first,
    );
    final name = entry.variants.length > 1 ? '${entry.name} (${variant.name})' : entry.name;
    final zh = namesShown(entry.name, entry.secondName, chineseFirst: true).$2 == null ? null : entry.secondName;
    final request = LineRequest.withChoices(variant.variantId, entry.entryId, choices);
    final groups = detail?.groups ?? const <GroupDetail>[];
    return ChosenLine(
      name: name,
      zhName: zh == null ? null : (entry.variants.length > 1 ? '$zh (${variant.name})' : zh),
      request: request,
      // the menu's own prices until the hub answers, as the sheet does when no hub answers
      unitPrice: localPrice(name, availableVariants, detail, request).unitPrice,
      modifiers: pickedModifiers(groups, request),
      itemId: entry.item,
      wentWith: wentWith,
      // a dish with nothing to ask has no detail here: its tile says what it is taxed as
      taxClass: detail?.taxClass ?? entry.taxClass,
      // and the course it is served in, which a table's check with none picked sends it to
      course: entry.course ?? detail?.course,
    );
  }
}

/// A question the tray asks: a group on the dish itself, or on a chosen choice that is a dish, with the
/// choices it is answered in.
class _Ask {
  const _Ask(this.group, this.choices, {required this.path, this.under});

  final GroupDetail group;
  final Choices choices;

  /// The option ids of the dishes this group sits under, slash-separated and slash-terminated; '' on the dish.
  final String path;

  /// The chosen dish this group is on, when it is on one.
  final String? under;

  String get label => under == null ? group.name : '$under · ${group.name}';

  /// What heads its choices on a tile with no room for the [label]: the dish, since they say themselves what they are.
  String? get briefer => under;

  /// How many are picked that can be sold: one sold out since it was picked answers nothing.
  int get count => group.options
      .where((o) => o.available && choices.picked(group.groupId, o.optionId))
      .fold(0, (n, o) => n + choices.qty(o.optionId));

  /// How many of them are picked, where it takes more than one: " (1/3)".
  String get soFar => group.minSelect > 1 ? ' ($count/${group.minSelect})' : '';
  bool get answered => count >= group.minSelect;

  /// Whether a tap on [option] does something: one sold out since it was picked can be taken off.
  bool taps(OptionDetail option) => option.available || choices.picked(group.groupId, option.optionId);
}

class _RequiredSelectionsSection extends StatelessWidget {
  const _RequiredSelectionsSection({
    required this.pending,
    required this.crossAxisCount,
    required this.tileHeight,
    required this.onSelectVariant,
    required this.onToggleOption,
    required this.holdOf,
    required this.onClose,
    required this.scroll,
    required this.focusOf,
  });

  final _PendingItemSelection pending;
  final int crossAxisCount;
  final double tileHeight;
  final ValueChanged<VariantOffer> onSelectVariant;
  final void Function(_Ask ask, OptionDetail option) onToggleOption;

  /// What a hold on a choice opens: a dish's own sheet, or the 86 box.
  final VoidCallback? Function(_Ask ask, OptionDetail option) holdOf;
  final VoidCallback onClose;
  final ScrollController scroll;

  /// The focus node of a button, by its key: the panel sends the keyboard's focus to the buttons.
  final FocusNode Function(String tile) focusOf;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainer,
      child: DrillDown(
        onClose: onClose,
        header: const Divider(height: _itemsDividerHeight, thickness: _itemsDividerHeight),
        child: GridView(
          controller: scroll,
          padding: const EdgeInsets.all(_gridPadding),
          physics: DrillDown.physics,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            mainAxisSpacing: _gridSpacing,
            crossAxisSpacing: _gridSpacing,
            mainAxisExtent: tileHeight,
          ),
          children: [
            if (pending.needsVariant)
              for (final v in pending.availableVariants)
                ChoiceTile(
                  key: ValueKey(_PendingItemSelection.variantKey(v)),
                  focusNode: focusOf(_PendingItemSelection.variantKey(v)),
                  groupLabel: sizeLabel(v),
                  name: v.name,
                  priceLabel: v.price,
                  available: v.available,
                  selected: pending.selectedVariantId == v.variantId,
                  onTap: () => onSelectVariant(v),
                ),
            for (final ask in pending.asks)
              for (final o in ask.group.options)
                ChoiceTile(
                  key: ValueKey(_PendingItemSelection.optionKey(ask, o)),
                  focusNode: focusOf(_PendingItemSelection.optionKey(ask, o)),
                  groupLabel: ask.label + ask.soFar,
                  briefer: ask.briefer == null ? null : ask.briefer! + ask.soFar,
                  name: ask.choices.picked(ask.group.groupId, o.optionId) && ask.choices.qty(o.optionId) > 1
                      ? '${ask.choices.qty(o.optionId)}x ${o.name}'
                      : o.name,
                  priceLabel: o.free ? null : '+${o.price}',
                  available: o.available,
                  selected: ask.choices.picked(ask.group.groupId, o.optionId),
                  counts: ask.group.allowQuantity && o.available,
                  taps: ask.taps(o),
                  dish: o.isDish,
                  onTap: () => onToggleOption(ask, o),
                  onLongPress: holdOf(ask, o),
                ),
          ],
        ),
      ),
    );
  }
}
