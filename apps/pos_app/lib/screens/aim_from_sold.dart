import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../dishes_report.dart';
import '../powers.dart';
import 'dish_aim_dialog.dart';
import 'menu_editor.dart' show ManagerPinDialog;

/// The numbers typed from Dishes sold (docs/food-cost-aim.md, "A dish's number from Dishes sold", "A
/// category's number from Dishes sold" and "The restaurant's number from Dishes sold"): a dish's own food
/// cost to aim for, a category's and the restaurant's go the same way, a manager's PIN first where the
/// reports were not opened with one, then the box. One of these lives as long as the screen does, so the PIN
/// is asked once while Dishes sold stays open.
class AimsFromSold {
  AimsFromSold(this.api, {this.screens});

  final PosApi api;

  /// The screen's own session where that is a manager's or an owner's: no PIN is asked then. Null where
  /// the reports were opened by anybody else who may read them.
  final String? screens;

  /// The manager's session a PIN bought here, where the screen's own is not one or is over: asked for once
  /// while the screen stays open, as Contests asks for its own.
  String? _bought;

  /// One number typed. A manager's PIN first where there is no manager's session yet ([what] is what only a
  /// manager can do, as the PIN box says it to anybody else), then the [box], which is handed the session
  /// and what it is to hold where it comes a second time. Once the hub kept the number the bar at the foot
  /// says so under the key [saved], in the words [kept] has for the number (null: its own was taken away).
  /// Whether the hub kept one: the days are then to be read again.
  Future<bool> type(
    BuildContext context, {
    required String what,
    required String saved,
    required String Function(int? percent) kept,
    required Widget Function(String token, String? typed) box,
  }) async {
    // the screen's own session where that is a manager's, else the one a PIN bought here
    var token = _bought ?? screens;
    // (what was typed before the hub asked for the PIN again: the box comes back holding it)
    String? typed;
    for (;;) {
      if (!context.mounted) return false;
      token ??= _bought = await showDialog<String>(
        context: context,
        builder: (_) =>
            ManagerPinDialog(api: api, device: api.settings.device, action: 'Go on', what: what, power: settingsPower),
      );
      if (token == null || !context.mounted) return false;
      final session = token;
      final closed = await showDialog<Object>(context: context, builder: (_) => box(session, typed));
      if (!context.mounted) return false;
      if (closed is DishAimNoManager) {
        // The hub took the session for no manager's (its hour is over): the PIN is asked for, and the box
        // comes again with what was typed.
        token = _bought = null;
        typed = closed.typed;
        continue;
      }
      if (closed is! DishAimSaved) return false;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(key: ValueKey(saved), content: Text(kept(closed.percent))));
      return true;
    }
  }

  /// A dish's own food cost to aim for, typed from under the dish ("A dish's number from Dishes sold"), with
  /// [DishAimDialog] for the box. [report] is what the list is showing: it says what the dish goes by now.
  Future<bool> dish(BuildContext context, DishesReport report, DishSold dish) {
    final category = report.categoryOf(dish);
    return type(
      context,
      what: 'give a dish its own food cost',
      saved: 'dish-aim-saved',
      kept: (percent) =>
          percent == null ? '${dish.name} has no food cost of its own now' : '${dish.name} aims for $percent% now',
      box: (token, typed) => DishAimDialog(
        api: api,
        token: token,
        dish: dish.item!,
        name: dish.name,
        own: dish.aimOwn,
        // (what it goes by without its own: its category's where the category has one, else the restaurant's)
        otherwise: category?.aimPercent ?? report.aimPercent,
        ofCategory: category?.aimPercent != null,
        typed: typed,
      ),
    );
  }

  /// The own food cost of the category the list is showing, typed from over the list ("A category's number
  /// from Dishes sold"): the same way as a dish's, with [CategoryAimDialog] for the box. [whose] is what the
  /// box and the bar at the foot call the category.
  Future<bool> category(BuildContext context, DishesReport report, DishCategory category, String whose) => type(
    context,
    what: 'give a category its own food cost',
    saved: 'category-aim-saved',
    // (a category's name may be one thing or many, "Beer" or "Appetizers": the words fit both)
    kept: (percent) =>
        percent == null ? '$whose: no food cost of its own now' : '$whose: its own food cost is $percent% now',
    box: (token, typed) => CategoryAimDialog(
      api: api,
      token: token,
      category: category.code,
      name: whose,
      own: category.aimOwn,
      above: category.aimAbove,
      restaurants: report.aimPercent,
      typed: typed,
    ),
  );

  /// The restaurant's food cost to aim for, typed from over the list of all the dishes ("The restaurant's
  /// number from Dishes sold"): the same way again, with [RestaurantAimDialog] for the box. It is the first
  /// number of all too, where nothing is aimed for yet.
  Future<bool> restaurant(BuildContext context, DishesReport report) => type(
    context,
    what: 'say what food cost the restaurant aims for',
    saved: 'restaurant-aim-saved',
    kept: (percent) =>
        percent == null ? 'The restaurant has no food cost to aim for now' : 'The restaurant aims for $percent% now',
    box: (token, typed) => RestaurantAimDialog(api: api, token: token, percent: report.aimPercent, typed: typed),
  );
}
