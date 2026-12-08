import 'package:material_ui/material_ui.dart';

import '../menu_admin.dart';
import 'dish_sizes_box.dart';
import 'menu_costs.dart';
import 'menu_editor.dart' show asksPrice, leavesOfAPriceTyped, leavesWords, longestLeavesWords, meetsAimWords;

/// What [DishCostDialog] closes with once the hub kept what was typed: how many sizes the dish has on the
/// menu, how many of them say a cost now, and where the dish has one size, what that costs ([only]; null
/// where its box was emptied).
typedef DishCostSaved = ({int sizes, int costed, String? only});

/// What it closes with where the hub took the session for no manager's (the hour ran out, or the session was
/// never one): nothing is saved, and whoever opened the box asks for a manager's PIN and opens it again
/// holding the [costs] that were typed, by size, so nobody types them twice.
typedef DishCostNoManager = ({Map<String, String?> costs});

/// What one dish costs to make, typed from under the dish in Dishes sold (docs/cost-per-dish.md, "A dish's
/// cost from Dishes sold"): a line for each size the menu has of it, with the box the page of every cost
/// has ([CostRow]), so a cost is typed into the same box wherever it is typed. How it reads the menu and
/// saves is [DishSizesBox]'s: the menu editor's own save of those sizes and nothing else. It changes no
/// price and no sale.
class DishCostDialog extends DishSizesBox {
  const DishCostDialog({
    super.key,
    required super.api,
    required super.token,
    required super.dish,
    required super.name,
    super.held,
    Map<String, String?>? costs,
    super.soldIn,
  }) : super(typed: costs);

  /// What the box is called: the name its box has in the menu editor.
  static const title = 'Cost to make';

  static const about =
      'What one of it costs you to make, in dollars and cents: the food in it, and whatever else you count. '
      'It changes no price.';

  /// What the line under the boxes says while nothing is wrong.
  static const says = 'Empty is not known: left out of the cost figures, never counted as free.';

  /// What that line says where Save was pressed over a box that holds no amount.
  static const noAmount = 'A box holds no amount. Put it right or empty it, then save.';

  static const stale = DishSizesBox.stale;
  static const reading = DishSizesBox.reading;
  static const gone = DishSizesBox.gone;
  static const olderHub = 'Update the hub first: it keeps no cost for a dish yet.';
  static const noHub = DishSizesBox.noHub;

  @override
  State<DishCostDialog> createState() => _DishCostDialogState();
}

class _DishCostDialogState extends DishSizesBoxState<DishCostDialog> {
  /// A dish whose price is typed when it is rung has no price here to hold a cost against.
  bool get _asks => item != null && asksPrice(item!);

  @override
  String get keys => 'dish-cost';
  @override
  String get title => DishCostDialog.title;
  @override
  String get about => DishCostDialog.about;
  @override
  String get says => DishCostDialog.says;
  @override
  String get noAmount => DishCostDialog.noAmount;

  @override
  String get field => 'cost';
  @override
  String get hint => 'Cost';
  @override
  Object? reads(String typed) => costTyped(typed);
  @override
  String get bad => notAnAmountWords;

  @override
  String? unfit(MenuCatalog catalog, Map<String, dynamic> item) => catalog.keepsCosts ? null : DishCostDialog.olderHub;

  @override
  String priceWords(Map<String, dynamic> size) => _asks ? 'price typed when rung' : '\$${size['base_price']}';
  @override
  String leaves(Map<String, dynamic> size) => leavesWords(size, asks: _asks);
  @override
  String Function(Map<String, dynamic> size)? get meets {
    final held = widget.held;
    return held == null || _asks ? null : (size) => meetsAimWords(size, held);
  }

  @override
  String longest(Map<String, dynamic> size) {
    final held = widget.held;
    return _asks
        ? leavesOfAPriceTyped
        : held == null
        ? notAnAmountWords
        : longestLeavesWords(size, held);
  }

  @override
  Object saved() => (
    sizes: sizes.length,
    costed: sizes.where(hasCost).length,
    only: sizes.length == 1 ? sizes.single['cost']?.toString() : null,
  );
  @override
  Object noManager(Map<String, String?> typed) => (costs: typed);
}
