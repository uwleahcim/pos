import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../choosing.dart';
import '../dish_names.dart';
import '../kitchen_notes.dart';
import '../live.dart';
import '../local_order.dart' show choicesMissing, choicesWrong, localPrice;
import '../menu.dart';
import '../menu_search.dart';
import '../money.dart';
import 'comes_up_whole.dart';
import 'compact.dart';
import 'drill_down.dart';
import 'expressive.dart';
import 'foot_in_view.dart';
import 'landed.dart';
import 'middle_words.dart';
import 'not_read.dart';
import 'number_room.dart';
import 'one_line.dart';
import 'one_of_each.dart';
import 'say.dart';
import 'second_touch.dart' show Turns;
import 'tap_focus.dart';
import 'text_arrows.dart';
import 'theme.dart';
import 'under_a_box.dart';
import 'words_room.dart';

part 'menu/state.dart';
part 'menu/menus.dart';
part 'menu/motion.dart';
part 'menu/focus.dart';
part 'menu/trays.dart';
part 'menu/goes_with.dart';
part 'menu/loading.dart';
part 'menu/choices_tray.dart';
part 'menu/ringing.dart';
part 'menu/search.dart';
part 'menu/keys.dart';
part 'menu/tiles.dart';
part 'menu/view.dart';
part 'menu/choice_tile.dart';
part 'menu/item_sheet.dart';
part 'menu/choices_editor.dart';
part 'menu/eighty_six_dialog.dart';

/// A line the operator configured: what to send in `add_line`.
class ChosenLine {
  const ChosenLine({
    required this.name,
    required this.request,
    this.qty = 1,
    this.note = '',
    this.unitPrice,
    this.modifiers = const [],
    this.itemId,
    this.zhName,
    this.wentWith,
    this.taxClass,
    this.course,
  });

  /// What the line is recorded as: the dish's English name, whoever rings it in.
  final String name;

  /// The dish's Chinese name, where the menu holds one: what the check calls the line for a person who
  /// reads the names in Chinese (docs/dish-names.md). Never what is recorded.
  final String? zhName;
  final LineRequest request;
  final int qty;
  final String note;

  /// The price of one as the menu showed it, so the check can show the line before the hub prices it.
  final String? unitPrice;

  /// The choices that differ from the menu's defaults, each with the price of one, as the check lists them.
  final List<CheckModifier> modifiers;
  final String? itemId;

  /// The class the dish is taxed as, as the menu or the hub's price gave it, so the check taxes the line as
  /// the hub will before the hub has priced it; null where neither said.
  final String? taxClass;

  /// The course the menu serves the dish in ([MenuEntry.course]), for whoever puts it on a check: a table's
  /// check with no course picked sends it there (`Coursing.goesTo`). Null for a dish that has none.
  final String? course;

  /// The dish (its item code) whose suggestion this one was added from, in the tray "Goes with ..."; null
  /// for a dish rung any other way. The hub keeps it on the line for the report of suggestions taken
  /// (docs/goes-with.md); nothing else about the line is different.
  final String? wentWith;

  /// The same line as one taken from what goes with [dish].
  ChosenLine suggestedWith(String dish) => ChosenLine(
    name: name,
    request: request,
    qty: qty,
    note: note,
    unitPrice: unitPrice,
    modifiers: modifiers,
    itemId: itemId,
    zhName: zhName,
    wentWith: dish,
    taxClass: taxClass,
    course: course,
  );
}

/// How often a menu on screen asks whether it changed, and how long one read is kept at most: lunch ends
/// and dinner starts without anyone saving anything.
abstract final class MenuPanelCheck {
  static const every = Duration(seconds: 5);
  static const reload = Duration(minutes: 5);
}

/// The menu as buttons. It opens on its categories; a category opens its dishes below and collapses the
/// categories section only by the number of rows needed to show the dishes (keeping category buttons the
/// same size), and pulling down at the top of the dishes goes back (see [DrillDown]). Switching between
/// categories with different item counts smoothly expands or shrinks the items section and the categories
/// section in lockstep. Tapping an item whose required choices already have defaults adds it immediately;
/// tapping an item that needs required selections (such as size or a required modifier group without
/// defaults) expands an inline section below until those selections are made. Long-pressing an item opens
/// [ItemSheet] as a popup to customize any modifiers, quantity, or kitchen note.
///
/// The same on every screen: a Mac or a tablet only fits more tiles per row. The categories never collapse to
/// a strip of chips (Mike, 2026-11-01).
///
/// With a keyboard (Mike, 2026-11-14): Down from the search field goes to the first tile under it, once the
/// cursor is at the end of what was typed (an arrow leaves a text box only when it can move the cursor no
/// further, [ArrowsLeaveTextBoxes]), and the arrows move from tile to tile. Enter on a tile that opens something takes the focus into what opened: a
/// category's first dish, the first choice a dish asks for. Once the choices are made and the dish is on the
/// order, the focus is back on the dish. Escape backs out of the level the focus is on, to the tile that
/// opened it, and closes whatever is open under that level: from the choices to the dish, from the dishes to
/// their category (the choices close too), from the categories to the search field. Delete or Backspace on a
/// dish takes one of it off the order ([onRemove]); in the search field they edit the text.
///
/// A touch or a click puts the focus on what was touched ([TapTakesFocus], around the whole app), so the
/// keyboard goes on from there. Only Enter moves the focus into what a tile opens: a tile touched or clicked
/// keeps it.
class MenuPanel extends StatefulWidget {
  const MenuPanel({super.key, required this.api, required this.onChosen, this.qtyOf, this.onRemove, this.by});

  /// How long the trays take to open, close or change size.
  static const transition = Duration(milliseconds: 280);

  final PosApi api;
  final ValueChanged<ChosenLine> onChosen;
  final int Function(MenuEntry entry)? qtyOf;

  /// Delete or Backspace pressed on a dish's tile: one of that dish comes off the order, if it is on it.
  final ValueChanged<MenuEntry>? onRemove;

  /// Who is at the screen, by name: the 86 board says who marked a dish sold out or typed its number left.
  final String? by;

  @override
  State<MenuPanel> createState() => _MenuPanelState();
}

/// The menu panel's start and end: what it reads first, what it listens to, and what it lets go of. The
/// rest of it is in `menu/`, a file for each thing the panel does, each a mixin on [_MenuPanelCore]
/// (`menu/state.dart`), which holds what more than one of them reads; the sheets and the tiles that are
/// widgets of their own are in files of their own there too. Nothing but the start and the end is written
/// here (test/screens_shape_test.dart).
class _MenuPanelState extends _MenuPanelCore
    with
        _MenuMenus,
        _MenuMotion,
        _MenuFocus,
        _MenuTrays,
        _MenuGoesWith,
        _MenuLoading,
        _MenuChoosing,
        _MenuRinging,
        _MenuSearching,
        _MenuKeys,
        _MenuTiles,
        _MenuView {
  Timer? _watch;
  StreamSubscription<LiveChange>? _live;

  @override
  void initState() {
    super.initState();
    // The menu as this screen read it last is there from the first frame; the hub is asked whether it still
    // stands, and answers "the one you have" when it does.
    final held = widget.api.menusHeld();
    if (held != null) {
      _revision = held.$1;
      _menus = held.$2;
    }
    _load();
    unawaited(_readKitchenNotes());
    unawaited(_readCentRounding());
    _searchLevel.addListener(_onSearchFocus);
    _watch = Timer.periodic(MenuPanelCheck.every, (_) => _check());
    _live = widget.api.live.changes.listen(_onLive);
  }

  /// The screen above drew again: the order may have changed, and with it the counts on the tiles.
  @override
  void didUpdateWidget(MenuPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _counted++;
  }

  @override
  void dispose() {
    _watch?.cancel();
    unawaited(_live?.cancel());
    _transition.dispose();
    _search.dispose();
    _categoriesScroll.dispose();
    _searchScroll.dispose();
    for (final c in _itemsScrolls.values) {
      c.dispose();
    }
    _trayScroll.dispose();
    _offerScroll.dispose();
    for (final node in [..._focus.values, _searchFocus, _searchLevel, _topLevel, _dishLevel, _choiceLevel]) {
      node.dispose();
    }
    super.dispose();
  }
}
