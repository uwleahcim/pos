import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../dishes_report.dart';
import '../powers.dart';
import '../prices_ahead.dart' show PricesAhead;
import 'close_box.dart';
import 'dish_aim_dialog.dart';
import 'dish_cost_dialog.dart';
import 'dish_price_dialog.dart';
import 'menu_editor.dart' show ManagerPinDialog;
import 'say.dart';

/// What is typed from Dishes sold behind a manager's PIN: the numbers to aim for (docs/food-cost-aim.md, "A
/// dish's number from Dishes sold", "A category's number from Dishes sold" and "The restaurant's number
/// from Dishes sold"), what a dish costs to make (docs/cost-per-dish.md, "A dish's cost from Dishes sold")
/// and what it sells for (docs/dishes-sold.md, "A dish's price from Dishes sold"). Each goes the same way, a manager's PIN first where the reports were not opened with one, then
/// its box. One of these lives as long as the screen does, so the PIN is asked once while Dishes sold stays
/// open, whichever of the buttons is tapped.
class AimsFromSold {
  AimsFromSold(this.api, {this.screens});

  final PosApi api;

  /// The screen's own session where that is a manager's or an owner's: no PIN is asked then. Null where
  /// the reports were opened by anybody else who may read them.
  final String? screens;

  /// The manager's session a PIN bought here, where the screen's own is not one or is over: asked for once
  /// while the screen stays open, as Contests asks for its own.
  String? _bought;

  /// One thing typed behind a manager's PIN. The PIN first where there is no manager's session yet ([what]
  /// is what only a manager can do, as the PIN box says it to anybody else), then the [box], which is handed
  /// the session and what it is to hold where it comes a second time. What the box closed with is read by
  /// [again] (what it held, where the hub took the session for no manager's: the PIN is asked for and the
  /// box comes again holding it; null otherwise) and by [kept] (the words for the bar at the foot, under the
  /// key [saved], where the hub kept what was typed; null where nothing was saved). Whether the hub kept
  /// anything: the days are then to be read again. [first] is what is asked of the hub with that session
  /// before the box is there, each time it comes: what the box is to have the room of from its first frame.
  Future<bool> _behindPin<T extends Object>(
    BuildContext context, {
    required String what,
    required String saved,
    Future<void> Function(String token)? first,
    required Widget Function(String token, T? typed) box,
    required T? Function(Object? closed) again,
    required String? Function(Object? closed) kept,
  }) async {
    // the screen's own session where that is a manager's, else the one a PIN bought here
    var token = _bought ?? screens;
    // (what was typed before the hub asked for the PIN again: the box comes back holding it)
    T? typed;
    for (;;) {
      if (!context.mounted) return false;
      token ??= _bought = await showDialog<String>(
        context: context,
        builder: (_) =>
            ManagerPinDialog(api: api, device: api.settings.device, action: 'Go on', what: what, power: settingsPower),
      );
      if (token == null || !context.mounted) return false;
      final session = token;
      await first?.call(session);
      if (!context.mounted || !inFront(context)) return false;
      final closed = await showDialog<Object>(context: context, builder: (_) => box(session, typed));
      if (!context.mounted) return false;
      if (again(closed) case final held?) {
        // The hub took the session for no manager's (its hour is over): the PIN is asked for, and the box
        // comes again with what was typed.
        token = _bought = null;
        typed = held;
        continue;
      }
      final words = kept(closed);
      if (words == null) return false;
      ScaffoldMessenger.of(context).say(SnackBar(key: ValueKey(saved), content: Text(words)));
      return true;
    }
  }

  /// One number to aim for typed: [_behindPin] with a box that closes as the three of `dish_aim_dialog.dart`
  /// do. The bar at the foot says what [kept] has for the number (null: its own was taken away).
  Future<bool> type(
    BuildContext context, {
    required String what,
    required String saved,
    required String Function(int? percent) kept,
    required Widget Function(String token, String? typed) box,
  }) => _behindPin<String>(
    context,
    what: what,
    saved: saved,
    box: box,
    again: (closed) => closed is DishAimNoManager ? closed.typed : null,
    kept: (closed) => closed is DishAimSaved ? kept(closed.percent) : null,
  );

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

  /// What a dish costs to make, typed from under the dish ("A dish's cost from Dishes sold"), with
  /// [DishCostDialog] for the box: a line for each size the menu has of it. [report] is what the list is
  /// showing: it says what food cost the dish is held to.
  Future<bool> cost(BuildContext context, DishesReport report, DishSold dish) => _behindPin<Map<String, String?>>(
    context,
    what: 'type what a dish costs to make',
    saved: 'dish-cost-saved',
    box: (token, costs) => DishCostDialog(
      api: api,
      token: token,
      dish: dish.item!,
      name: dish.name,
      held: _heldTo(report, dish),
      costs: costs,
      soldIn: [for (final size in dish.sizes) size.name],
    ),
    again: (closed) => closed is DishCostNoManager ? closed.costs : null,
    kept: (closed) => closed is DishCostSaved ? costKeptWords(dish.name, closed) : null,
  );

  /// What a dish sells for, typed from under the dish ("A dish's price from Dishes sold"), with
  /// [DishPriceDialog] for the box: the same way as its cost. The prices that wait for their day
  /// (docs/prices-ahead.md, "What waits, where a price is typed") are asked for at the press, with the
  /// session the box will have and before the box is there, so a size of which one waits says so from the
  /// box's first frame and nothing comes into it later. A hub that says nothing of them (an older one, or
  /// none answering) leaves the box as it was before it said any.
  Future<bool> price(BuildContext context, DishesReport report, DishSold dish) {
    PricesAhead? waiting;
    return _behindPin<Map<String, String?>>(
      context,
      what: 'change what a dish sells for',
      saved: 'dish-price-saved',
      first: (token) async => waiting = await _waiting(token),
      box: (token, prices) => DishPriceDialog(
        api: api,
        token: token,
        dish: dish.item!,
        name: dish.name,
        held: _heldTo(report, dish),
        prices: prices,
        soldIn: [for (final size in dish.sizes) size.name],
        waiting: waiting,
      ),
      again: (closed) => closed is DishPriceNoManager ? closed.prices : null,
      kept: (closed) => closed is DishPriceSaved ? priceKeptWords(dish.name, closed) : null,
    );
  }

  Future<PricesAhead?> _waiting(String token) async {
    try {
      return await api.orOnceMore(() => api.pricesAhead(token));
    } on ApiException {
      return null;
    }
  }

  /// The food cost a dish is held to: its own, its category's, else the restaurant's; null where nothing is
  /// aimed for.
  static int? _heldTo(DishesReport report, DishSold dish) =>
      dish.aimOwn ?? report.categoryOf(dish)?.aimPercent ?? report.aimPercent;
}

/// What the bar at the foot of Dishes sold says once the hub kept what [DishPriceDialog] sent for the dish
/// called [name]: its price where it has one size, else how many of its sizes have another now.
String priceKeptWords(String name, DishPriceSaved kept) {
  if (kept.sizes == 1) return '$name is \$${kept.only} now';
  return kept.changed == kept.sizes
      ? '$name: a new price for each of its ${kept.sizes} sizes'
      : '$name: a new price for ${kept.changed} of its ${kept.sizes} sizes';
}

/// What the bar at the foot of Dishes sold says once the hub kept what [DishCostDialog] sent for the dish
/// called [name]: its cost where it has one size, else how many of its sizes say one now.
String costKeptWords(String name, DishCostSaved kept) {
  if (kept.costed == 0) return '$name has no cost typed now';
  if (kept.sizes == 1) return '$name costs \$${kept.only} to make now';
  return kept.costed == kept.sizes
      ? '$name: a cost for each of its ${kept.sizes} sizes now'
      : '$name: a cost for ${kept.costed} of its ${kept.sizes} sizes now';
}
