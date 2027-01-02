part of '../menu_editor.dart';

/// What the menu editor holds that more than one of its parts reads: the session's token, the menu as it
/// is being edited, the stations, the food cost aimed for, the prices that wait for a day and the location's courses, whether the hub
/// is being asked, which list is up and what is picked in it, whether the page of every cost or the page of
/// every price stands in their place, and [_changed], which every editor calls after it changed the menu.
abstract class _MenuEditorCore extends State<MenuEditorScreen> {
  String? _token;
  MenuCatalog? _catalog;
  StationList? _stations; // which stations have a printer, for the dish's Prints at line; null on an older hub
  // the food cost the location aims for, and the categories' own (docs/food-cost-aim.md); null while none is set
  FoodCostAim? _aim;
  // the sets of prices that wait for their day (docs/prices-ahead.md), as the hub listed them when the menu
  // was read and since on "Start on a day"; null where the hub said nothing
  PricesAhead? _ahead;
  // the location's courses, for the course a category or a dish names (docs/own-course.md); null where it
  // serves in no courses, or the hub said nothing
  Coursing? _coursing;
  bool _busy = false;
  _Pane _pane = _Pane.dishes;
  _Selection? _selected;
  bool _costs = false; // the page of every cost takes the place of the lists and the editors
  bool _prices = false; // or the page of every price does
  final _oneTap = OneTap(); // the history is read before its box comes up

  void _changed() => setState(() {});
}

enum _Pane { dishes, options }

class _Selection {
  const _Selection(this.kind, this.key);
  final String kind; // item | category | group | words (what Extra, On the side and Light charge) | menus
  final String key;

  /// A page of its own and no one definition of the menu: it has no key, and it is there after any reload.
  bool get isPage => kind == 'words' || kind == 'menus';
}
