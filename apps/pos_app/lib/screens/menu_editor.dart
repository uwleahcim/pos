import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../coursing.dart';
import '../food_cost_aim.dart';
import '../menu_admin.dart';
import '../menu_history.dart';
import '../menu_hours.dart';
import '../money.dart' as m;
import '../own_prices.dart' show ownPriceId;
import '../price_changes.dart' show savedByWords, savedWhenWords;
import '../prices_ahead.dart' show PricesAhead, WaitingFor, waitingByName, waitsWords;
import '../printers.dart';
import '../settings.dart';
import 'bar_note.dart';
import 'close_box.dart';
import 'comes_over.dart';
import 'compact.dart';
import 'expressive.dart';
import 'from_the_top.dart';
import 'menu_costs.dart';
import 'menu_prices.dart';
import 'middle_words.dart';
import 'moment.dart';
import 'not_read.dart';
import 'one_line.dart';
import 'one_of_each.dart';
import 'one_tap.dart';
import 'pick_row.dart';
import 'pin_prompt.dart';
import 'price_changes_screen.dart';
import 'prices_ahead_screen.dart' show AheadDoor;
import 'report_cards.dart';
import 'same_again.dart';
import 'say.dart';
import 'theme.dart' show goodInk, markedInk, PosColors, PosPageRoute, PosTheme, PressableScale;
import 'unbroken_text.dart';
import 'under_a_box.dart';

part 'menu_editor/state.dart';
part 'menu_editor/loading.dart';
part 'menu_editor/saving.dart';
part 'menu_editor/history.dart';
part 'menu_editor/adding.dart';
part 'menu_editor/list.dart';
part 'menu_editor/detail.dart';
part 'menu_editor/view.dart';
part 'menu_editor/item_editor.dart';
part 'menu_editor/category_editor.dart';
part 'menu_editor/group_editor.dart';
part 'menu_editor/words_editor.dart';
part 'menu_editor/menus_editor.dart';
part 'menu_editor/stations.dart';
part 'menu_editor/blocks.dart';
part 'menu_editor/parts.dart';
part 'menu_editor/dish_attrs.dart';
part 'menu_editor/money_box.dart';
part 'menu_editor/leaves.dart';
part 'menu_editor/changes.dart';
part 'menu_editor/dialogs.dart';

/// The menu editor, for managers: dishes by category on the left, the chosen dish, category or option
/// group on the right. Edits stay on this screen until Save; the backend checks the whole menu and saves
/// it in one go, or says what is wrong and saves nothing. Every terminal picks up a save within seconds.
class MenuEditorScreen extends StatefulWidget {
  const MenuEditorScreen({super.key, required this.api, required this.settings, this.token, this.now});

  final PosApi api;
  final Settings settings;

  /// A token from an earlier sign-in (tests); otherwise the screen asks for a manager PIN.
  final String? token;

  /// What time it is, for "Today at 9:05 AM" (tests); otherwise by this device's clock.
  final DateTime Function()? now;

  @override
  State<MenuEditorScreen> createState() => _MenuEditorScreenState();
}

/// The menu editor's start: the token it was handed, and the sign-in and first read once it is on the
/// screen. The rest of it is in `menu_editor/`, a file for each thing the screen does, each a mixin on
/// [_MenuEditorCore] (`menu_editor/state.dart`), and the editors, their building blocks and the dialogs in
/// files of their own; nothing but the start is written here (test/screens_shape_test.dart).
class _MenuEditorScreenState extends _MenuEditorCore
    with
        _MenuEditorLoading,
        _MenuEditorSaving,
        _MenuEditorHistory,
        _MenuEditorAdding,
        _MenuEditorList,
        _MenuEditorDetail,
        _MenuEditorView {
  @override
  void initState() {
    super.initState();
    _token = widget.token;
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }
}
