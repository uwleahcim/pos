import 'price_changes.dart' show SaveOfMenu;

/// The menu's history as the hub tells it (`GET /admin/menu/history`, docs/menu-editor-look.md): every save of the
/// menu, newest first, with what it changed in words. The hub reads its own log and decides everything here: what a
/// thing is called, what is said of it and in which order. This is its answer read into names.

/// One thing a save touched: a dish, a category, an option group, a menu.
class MenuSaveLine {
  const MenuSaveLine({required this.what, this.did = '', this.says = const []});

  MenuSaveLine.fromJson(Map<String, dynamic> json)
    : what = json['what'] as String,
      did = json['did'] as String,
      says = [for (final words in json['says'] as List) words as String];

  /// What it is called: "General Tso's Chicken", "Option group: Rice", "New dish: Crab Rangoon".
  final String what;

  /// `added`, `removed` or `changed`: the sign before it. [what] says it in words where it was put on the menu or
  /// taken off.
  final String did;

  /// What was changed of it, a sentence each: "Quart: $24.95 to $25.95". None where [what] says it all.
  final List<String> says;
}

/// One save of the menu, in words.
class MenuSave extends SaveOfMenu {
  const MenuSave({
    required super.save,
    super.at,
    super.ahead,
    super.aheadName,
    super.by,
    required this.lines,
    this.more = 0,
  });

  MenuSave.fromJson(super.json)
    : lines = [for (final line in json['lines'] as List) MenuSaveLine.fromJson(line as Map<String, dynamic>)],
      more = json['more'] as int,
      super.fromJson();

  final List<MenuSaveLine> lines;

  /// How many things it touched beyond those: the hub says forty of a save at the most.
  final int more;
}

/// A page of the menu's saves, newest first, and whether there are [older] ones: they are asked for by the number of
/// the last one here ([SaveOfMenu.save]).
class MenuHistory {
  const MenuHistory(this.saves, {this.older = false});

  MenuHistory.fromJson(Map<String, dynamic> json)
    : saves = [for (final save in json['saves'] as List) MenuSave.fromJson(save as Map<String, dynamic>)],
      older = json['older'] as bool;

  final List<MenuSave> saves;
  final bool older;
}
