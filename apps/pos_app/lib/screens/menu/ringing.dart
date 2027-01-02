part of '../menu_panel.dart';

/// A dish tapped or held: rung in at once, asked its choices in the tray, or opened in its sheet; and its
/// 86 sheet.
mixin _MenuRinging on _MenuPanelCore, _MenuFocus, _MenuTrays, _MenuGoesWith, _MenuLoading, _MenuChoosing {
  /// The 86 board from the order screen: mark a size sold out or back, or type how many are left. [over] is
  /// where it opens when it is asked for in a dish's box, which can outlive this menu ([_longPress]).
  Future<void> _eightySix(MenuEntry entry, {BuildContext? over}) async {
    final now = _menus?.standing(entry) ?? entry; // (its sheet was up, and another screen may have marked it)
    await showDialog<void>(
      context: over ?? context,
      builder: (context) => EightySixDialog(api: widget.api, entry: now, by: widget.by),
    );
    await _load();
  }

  /// Tapping an item auto-adds it immediately when all required selections already have defaults
  /// (or when it has only one size and no options). When required selections are still needed
  /// (such as choosing a size or a required modifier group with no defaults), it expands the
  /// inline required-selections section below. A dish whose price is typed when it is rung (a market
  /// price, an off-menu dish) opens its sheet, which asks for it.
  ///
  /// [from] is the tile tapped. When Enter was pressed on it, the focus goes into the choices that open; it
  /// is back on the tile once they are made ([_settlePending]). Touched or clicked, the tile keeps the focus.
  ///
  /// Once the dish is on the order, the dishes the menu says go with it open in the tray ([_rung]); a dish
  /// tapped there is [offered], and is rung the same way without suggesting anything itself.
  Future<void> _tap(MenuEntry entry, {FocusNode? from, bool offered = false}) async {
    if (!entry.available) return;
    final keyed = _byKey(from);
    final wentWith = _offeredWith(offered);
    if (_pending != null && _pending!.entry == entry) {
      _closePending();
      return;
    }
    final availableVariants = [
      for (final v in entry.variants)
        if (v.available) v,
    ];
    if (availableVariants.isEmpty) return;
    if (entry.asksPrice) {
      // its price, or what it is and its price, has to be typed: the dish's own sheet asks, a tap or a hold
      await _longPress(entry, from: from, offered: offered);
      return;
    }

    ItemDetail? detail;
    final choices = Choices();
    final requiredGroups = <GroupDetail>[];

    if (entry.hasOptions) {
      final cacheKey = '${entry.entryId}:${entry.item}';
      detail = _itemCache[cacheKey];
      if (detail == null) {
        try {
          final entryId = entry.entryId.isEmpty ? null : entry.entryId;
          detail = await widget.api.item(entry.item, entryId: entryId);
          _itemCache[cacheKey] = detail;
        } on ApiException catch (err) {
          // Added blind, the dish would reach the hub without its required choices and be refused there, and
          // the operator would only find out when the line vanished from the check. Say so now instead.
          if (!mounted) return;
          ScaffoldMessenger.maybeOf(context)
              ?.say(SnackBar(content: Text(notRead(err, 'The choices for ${entry.name}'))));
          return;
        }
      }
      if (!mounted) return;
      fillDefaults(detail.groups, choices);
      for (final g in detail.groups) {
        if (g.required && choices.units(g.groupId) < g.minSelect) requiredGroups.add(g);
      }
    }

    final needsVariant = availableVariants.length > 1;
    final pending = _PendingItemSelection(
      entry: entry,
      detail: detail,
      availableVariants: availableVariants,
      needsVariant: needsVariant,
      selectedVariantId: needsVariant ? null : availableVariants.first.variantId,
      requiredGroups: requiredGroups,
      choices: choices,
      tile: from,
      offered: offered,
      wentWith: wentWith,
    );

    if (pending.isComplete) {
      if (_pending != null) _closePending();
      _choose(pending.toChosenLine());
      _rung(entry, tile: from, offered: offered);
      return;
    }

    _openPending(pending);
    if (keyed) _focusOpenChoice(pending);
  }

  /// Long-pressing an item opens the popup [ItemSheet] to customize modifiers, size, quantity, or note.
  ///
  /// The box can outlive this menu: a check closed at another screen meanwhile takes the menu away from
  /// under it. What is tapped in the box still does what it says. The dish goes on the check, which opens
  /// again (docs/outbox.md, "A check that opened again"), and 86 opens the dish's board.
  Future<void> _longPress(MenuEntry entry, {FocusNode? from, bool offered = false}) async {
    if (!entry.available) {
      await _eightySix(entry);
      return;
    }
    if (_pending != null) _closePending();
    final wentWith = _offeredWith(offered);
    final over = Navigator.of(context, rootNavigator: true).context; // (there as long as the box is)
    final chosen = await showDialog<ChosenLine>(
      context: context,
      builder: (_) => ItemSheet(
        api: widget.api,
        entry: entry,
        by: widget.by,
        onEightySix: () => _eightySix(entry, over: over),
      ),
    );
    if (chosen == null) return;
    _choose(wentWith == null ? chosen : chosen.suggestedWith(wentWith));
    _rung(entry, tile: from, offered: offered);
  }
}
