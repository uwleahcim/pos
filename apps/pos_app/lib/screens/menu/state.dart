part of '../menu_panel.dart';

/// What the menu panel holds that more than one of its parts reads: the dish whose choices the tray asks,
/// the dishes that go with the one just rung, what is typed in the search, and a dish going on the order
/// with the count its tile shows ([_choose], [_qtyOf]). What one part keeps is in that part's file, though
/// the panel draws it.
abstract class _MenuPanelCore extends State<MenuPanel> with SingleTickerProviderStateMixin {
  final _localCounts = <String, int>{}; // fallback item counts when widget.qtyOf is not provided
  var _counted = 0; // goes up whenever the count on a tile may have changed: see [_tilesOf]
  Arrival? _landing; // the dish rung here last: the count on its tile gives a small jump ([Landed])
  String? _landed; // which dish that was, as [_localCounts] names it
  _PendingItemSelection? _pending;
  _PendingItemSelection? _lastPending; // kept while the required-selections tray animates closed
  _Offer? _offer; // the dishes that go with the dish rung last, in the same tray once it asks nothing: [_rung]
  _Offer? _lastOffer; // kept while that tray animates closed
  final _search = TextEditingController();

  /// The dish goes on the order, whether its tile is still there to show the count or this menu went from
  /// under the dish's box meanwhile (`_longPress`).
  void _choose(ChosenLine chosen) {
    final key = '${chosen.request.entryId ?? ''}:${chosen.itemId ?? ''}';
    if (mounted) {
      setState(() {
        _localCounts[key] = (_localCounts[key] ?? 0) + chosen.qty;
        _counted++;
        _landing = Arrival();
        _landed = key;
      });
    }
    widget.onChosen(chosen);
  }

  int _qtyOf(MenuEntry entry) {
    if (widget.qtyOf != null) return widget.qtyOf!(entry);
    return _localCounts['${entry.entryId}:${entry.item}'] ?? 0;
  }
}

// The measures of the menu's grids, and of what stands between them: the panel lays its trays out by them,
// and the trays and the tiles that are widgets of their own draw by the same ones.
const _gridPadding = 10.0;
const _gridSpacing = 10.0;
const _maxCrossAxisExtent = 185.0;
const _childAspectRatio = 1.55;

/// How tall a dish's tile is at the least: what stands around its words, and the words in type of the usual size. Those
/// are its number and its price, and under them two lines of its name and one of its other name; or, for who reads the
/// menu in Chinese, one line and up to three of the small English under it. Where three tiles stand side by side on a
/// phone, and with larger type, 1.55 times as wide as tall is too low for them.
const _aroundADish = 18.0, _wordsOfADish = 74.0, _wordsInChinese = 80.0;

/// How much larger than usual the letters are, and never less than 1: a tile's words take so much more room. (Asked of
/// letters as large as a name's: from Android 14 on, the larger letters are, the less they grow.)
double _typeOf(BuildContext context) => math.max(1, MediaQuery.textScalerOf(context).scale(14) / 14);

/// How tall a category's tile is in a grid of categories alone: its name on up to two lines over its count of
/// dishes, with nothing empty between them, so that a long menu's categories take half the scrolling. As wide
/// as a dish's tile, on every screen. A grid that also holds dishes keeps every tile at a dish's height.
const _categoryTileHeight = 72.0;
const _itemsDividerHeight = 1.0;
const _offerGrid = 'offer'; // the grid of the dishes that go with a dish: its tiles and their focus

// What a category's tile and a dish's tile are called: their keys, and the names their focus goes by.
String _sectionKey(MenuSection s) => 's:${s.sectionId}';
String _entryKey(MenuEntry e) => 'e:${e.entryId}:${e.item}';

bool _sameEntry(MenuEntry a, MenuEntry b) => a.entryId == b.entryId && a.item == b.item;

/// Whether the screen was touched last, not a key or the mouse: the focus shows no highlight then, and no
/// grid scrolls to show where it went. A finger put it there; the screen stays as the finger left it.
bool get _touched => FocusManager.instance.highlightMode == FocusHighlightMode.touch;
