part of '../menu_panel.dart';

/// Where the keyboard's focus goes in the menu: every tile has a node of its own, and one that is not on
/// screen yet takes the focus as soon as it is.
mixin _MenuFocus on _MenuPanelCore, _MenuMotion {
  // The keyboard. Every tile has a focus node of its own, named by the grid it is in and its key, so that the
  // focus can be sent to a tile that is only just coming on screen (the first dish of a category that opens)
  // and the panel knows which dish a key was pressed on. The three levels (the top grid, an open category's
  // dishes, a dish's choices) each sit in a node that says whether the focus is somewhere inside it.
  final _focus = <String, FocusNode>{};
  final _dishOf = <FocusNode, MenuEntry>{}; // the dish on each dish tile's node
  final _searchFocus = FocusNode(debugLabel: 'menu search');
  // the search's box with its cross: a press of the cross takes the focus from the words to the cross
  final _searchLevel = FocusNode(debugLabel: 'menu search box', canRequestFocus: false, skipTraversal: true);
  final _topLevel = FocusNode(debugLabel: 'menu top', canRequestFocus: false, skipTraversal: true);
  final _dishLevel = FocusNode(debugLabel: 'menu dishes', canRequestFocus: false, skipTraversal: true);
  final _choiceLevel = FocusNode(debugLabel: 'menu choices', canRequestFocus: false, skipTraversal: true);
  _Wanted? _wanted; // the tile the focus goes to as soon as it is on screen
  var _keying = false; // a key is being handled right now: what a tile does this moment, the keyboard did
  var _columns = 1; // the grids as last laid out: how many tiles across, how tall each
  var _tileHeight = 0.0;
  // (the tiles of the top grid and of the grid under an open category are short where it holds categories alone)
  var _categoriesTileHeight = 0.0;
  var _itemsTileHeight = 0.0;

  FocusNode _focusOf(String grid, String tile) =>
      _focus.putIfAbsent('$grid|$tile', () => FocusNode(debugLabel: '$grid|$tile'));

  /// Sends the keyboard's focus to a tile. One that is not on screen yet takes it as soon as it is: a tray
  /// has no height in its first frame, and a grid only builds the tiles near what it shows, so a tile too far
  /// down ([index] is its place in the grid [scroll] moves) has its row scrolled to first.
  void _want(FocusNode node, {ScrollController? scroll, int index = 0}) {
    _wanted = _Wanted(node, scroll, index);
    _nextFrame();
  }

  void _nextFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _giveFocus());
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _giveFocus() {
    final wanted = _wanted;
    if (!mounted || wanted == null) return;
    // (a tile that was built and then scrolled away keeps its old context, so only a mounted one counts)
    if (wanted.node.context?.mounted ?? false) {
      _wanted = null;
      wanted.node.requestFocus();
      _toShow = wanted.node;
      if (!_transition.isAnimating) _show(asked: true);
      return;
    }
    // Not built. While the trays move it may only need its tray to open; once they rest, its row is scrolled
    // to, and a tile that still is not there after a few frames is not coming (the menu changed under it).
    if (!_transition.isAnimating) {
      if (++wanted.tries > 4) {
        _wanted = null;
        return;
      }
      final scroll = _touched ? null : wanted.scroll;
      if (scroll != null && scroll.hasClients && scroll.position.haveDimensions) {
        final position = scroll.position;
        final row = wanted.index ~/ _columns;
        final height = identical(scroll, _categoriesScroll)
            ? _categoriesTileHeight
            : _itemsScrolls.containsValue(scroll)
            ? _itemsTileHeight
            : _tileHeight;
        position.jumpTo((row * (height + _gridSpacing)).clamp(position.minScrollExtent, position.maxScrollExtent));
      }
    }
    _nextFrame();
  }

  /// Whether what a tile does right now was done with the keyboard: Enter on [from], which has the focus,
  /// while that key is being handled ([_onKey]). A touch or a click on a tile that happens to have the focus
  /// is not.
  bool _byKey(FocusNode? from) => _keying && (from?.hasPrimaryFocus ?? false);
}

/// A tile the keyboard's focus is to go to ([_MenuPanelState._want]).
class _Wanted {
  _Wanted(this.node, this.scroll, this.index);

  final FocusNode node;
  final ScrollController? scroll; // the grid the tile is in, and its place there
  final int index;
  var tries = 0; // frames it was looked for since the trays came to rest
}
