part of '../menu_editor.dart';

/// What the menu editor holds that more than one of its parts reads: the session's token, the menu as it
/// is being edited, the stations and the food cost aimed for, whether the hub is being asked, which list is
/// up and what is picked in it, whether the page of every cost or the page of every price stands in their
/// place, and [_changed], which every editor calls after it changed the menu.
abstract class _MenuEditorCore extends State<MenuEditorScreen> {
  String? _token;
  MenuCatalog? _catalog;
  StationList? _stations; // which stations have a printer, for the dish's Prints at line; null on an older hub
  // the food cost the location aims for, and the categories' own (docs/food-cost-aim.md); null while none is set
  FoodCostAim? _aim;
  bool _busy = false;
  _Pane _pane = _Pane.dishes;
  _Selection? _selected;
  bool _costs = false; // the page of every cost takes the place of the lists and the editors
  bool _prices = false; // or the page of every price does

  void _changed() => setState(() {});
}

enum _Pane { dishes, options }

class _Selection {
  const _Selection(this.kind, this.key);
  final String kind; // item | category | group | words (what Extra, On the side and Light charge: no key)
  final String key;
}
