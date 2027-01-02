part of '../menu_panel.dart';

/// The keys pressed with the focus anywhere in the menu (see [MenuPanel]), and Escape backing out of the
/// level the focus is on.
mixin _MenuKeys on _MenuPanelCore, _MenuMenus, _MenuFocus, _MenuTrays, _MenuSearching {
  /// Keys pressed with the focus anywhere in the menu: see [MenuPanel]. What is not for the menu goes on to
  /// whoever has it next (the search field edits its text with Backspace and Delete as it always did).
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    final down = event is KeyDownEvent;
    if (event is! KeyUpEvent && !_keying) {
      _keying = true;
      scheduleMicrotask(() => _keying = false);
    }
    if (key == LogicalKeyboardKey.escape) {
      return down && _backOut() ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.backspace || key == LogicalKeyboardKey.delete) {
      final dish = _dishOf[FocusManager.instance.primaryFocus];
      if (dish == null || widget.onRemove == null) return KeyEventResult.ignored;
      // one press, one dish: a key held down does not empty the order
      if (down) widget.onRemove!(dish);
      return KeyEventResult.handled;
    }
    // Down in the search field, once the cursor is at the end of what was typed and has nowhere left to go
    // (the rule of every text box, see [ArrowsLeaveTextBoxes]): to the first tile under the field, which may
    // have to be scrolled to. The other arrows leave the field by that rule, to whatever is that way.
    if (key == LogicalKeyboardKey.arrowDown &&
        _searchFocus.hasPrimaryFocus &&
        ArrowsLeaveTextBoxes.isPlainPress(event) &&
        ArrowsLeaveTextBoxes.cursorAtEdge(_search.value, TraversalDirection.down) &&
        _focusFirstOfTop()) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Escape: out of the level the focus is on, onto the tile that opened it, and whatever is open under that
  /// level closes too. From a dish's choices to the dish; from a category's dishes to the category (the
  /// choices close with them); from sub-categories to the category they are in; from the top of the menu to
  /// the search field, where it clears what was typed, and then gives a phone's line back to the menus. False when
  /// there is nothing to back out of.
  bool _backOut() {
    final open = _open;
    if (_choiceLevel.hasFocus) {
      final offer = _offer;
      if (_pending == null && offer != null) {
        // from the dishes that go with a dish, back to that dish
        _closeOffer();
        if (offer.tile != null) _want(offer.tile!);
        return true;
      }
      final tile = (_pending ?? _lastPending)?.tile;
      _closePending();
      if (tile != null) _want(tile);
      return true;
    }
    if (_dishLevel.hasFocus && open.isNotEmpty) {
      _closeTo(open.length - 1, focus: true);
      return true;
    }
    if (_topLevel.hasFocus) {
      if (open.length > 1) {
        _closeTo(open.length - 2, focus: true);
        return true;
      }
      if (open.isNotEmpty) {
        _closeTo(0);
      } else {
        _closePending();
        _closeOffer();
      }
      _want(_searchFocus);
      return true;
    }
    if (_searchFocus.hasPrimaryFocus && !_search.value.composing.isValid) {
      if (open.isNotEmpty) {
        _closeTo(0);
        return true;
      }
      if (_pending == null && _offer == null && _search.text.isEmpty) return _closeSearch();
      _clearSearch();
      return true;
    }
    return false;
  }
}
