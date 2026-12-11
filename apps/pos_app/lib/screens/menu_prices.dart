import 'package:material_ui/material_ui.dart';

import '../food_cost_aim.dart';
import '../menu_admin.dart';
import '../money.dart' show cents;
import 'dish_price_dialog.dart';
import 'menu_costs.dart';
import 'menu_editor.dart' show asksPrice, meetsAimWords;
import 'raise_prices_dialog.dart';

/// Every price on one page (docs/prices-page.md): each dish and size of the menu
/// with a box that holds what it sells for, so prices are raised down the list in one sitting and not a
/// dish at a time. It is the page of every cost over again ([SizesPageState]), and what this file says is
/// what a price differs in: the box is never empty, the line beside it says what the price in it would
/// leave after the size's cost, and where the size is held to a food cost, the price that would meet it.
/// It is a part of the menu editor and edits the editor's own catalog, so the editor's Save, Check and
/// History are this page's too. A price is typed, or every price is raised by a percent where somebody
/// asks for that ([RaisePricesDialog]); either way it is kept only once Save is pressed. What the saves
/// changed, price by price, is a list of its own, opened from here (docs/price-changes.md).

/// The sizes that have a price to type here, in menu order: every size but those of a dish whose price is
/// typed each time it is rung.
List<Map<String, dynamic>> pricedSizes(Iterable<CostCategory> categories) => [
  for (final category in categories)
    for (final dish in category.dishes)
      if (!asksPrice(dish.item)) ...dish.sizes,
];

/// Whether a size has another price now than the menu had for it when it was read. A size that is new had
/// none, so its price is not another.
bool newPrice(MenuCatalog catalog, Map<String, dynamic> size) {
  final was = catalog.saved('variant', size['id'] as String);
  return was != null && was['base_price'] != size['base_price'];
}

/// "New price for 3 of 564 sizes": how many prices wait for Save, for the editor's tile and the page's top.
/// Where the location aims for a food cost ([aim]), the line ends with how many sizes are over it at the
/// prices that stand in the boxes: "· 5 over your 30%", as the page of every cost says it ([sizesOverWords]).
String pricesLine(MenuCatalog catalog, Iterable<CostCategory> categories, [FoodCostAim? aim]) {
  final sizes = pricedSizes(categories);
  final changed = sizes.where((size) => newPrice(catalog, size)).length;
  final over = aim == null ? '' : sizesOverWords(categories.fold(0, (n, category) => n + category.overOf(aim)), aim);
  return 'New price for $changed of ${sizes.length} ${sizes.length == 1 ? 'size' : 'sizes'}$over';
}

/// The longest [pricesLine] can become for this menu, a new price for every size and every size over, each
/// figure written in the digit that is widest in most type. The page keeps the room this takes from the
/// start, so the line can grow as prices are typed and nothing under it moves.
String longestPricesLine(Iterable<CostCategory> categories, [FoodCostAim? aim]) {
  final all = pricedSizes(categories).length;
  final over = aim == null ? '' : sizesOverWords(all, aim); // (every size over it)
  return 'New price for $all of $all ${all == 1 ? 'size' : 'sizes'}$over'.replaceAll(RegExp(r'\d'), '0');
}

/// What the page's filter is called: the sizes over the food cost they are held to. "Over your 30%" where
/// the whole menu goes by one number, "Over the aim" where a category or a dish goes by its own.
String overFilterWords(FoodCostAim aim) =>
    aim.categories.isEmpty && aim.dishes.isEmpty ? 'Over your ${aim.percent}%' : 'Over the aim';

/// What the page's note says, before what it says of a food cost aimed for.
const pricesNote =
    'Type what one of each size sells for, then press Save. A new price counts for what is rung from then '
    'on: what is rung already keeps its price. The menu on your website and a printed menu are not changed '
    'from here.';

/// What the line beside a box says of a size nobody typed a cost for, as the box of one dish's prices says
/// it; and of a dish whose price is typed each time it is rung, which has no price here.
const priceNoCost = DishPriceDialog.noCost;
const priceTypedWhenRung = 'Its price is typed when it is rung, so there is none to type here.';

class PricesPage extends SizesPage {
  const PricesPage({
    super.key,
    required super.catalog,
    super.aim,
    required super.onChanged,
    required super.onClose,
    this.onList,
  });

  /// Opens the list of the prices that saves changed (docs/price-changes.md): the editor does, with the
  /// session it has. The page has no button for it without.
  final VoidCallback? onList;

  @override
  State<PricesPage> createState() => _PricesPageState();
}

class _PricesPageState extends SizesPageState<PricesPage> {
  /// The prices a raise by a percent put in the boxes, by size, while they stand there: the next raise
  /// replaces them and no others, and they are what "Take the raise back" takes back.
  final _raised = <String, String>{};

  @override
  void didUpdateWidget(PricesPage old) {
    super.didUpdateWidget(old);
    // (the menu read again, after a save or Reload, has no raise standing in it)
    if (!identical(old.catalog, widget.catalog)) _raised.clear();
  }

  /// Asks for a percent, and writes the raised prices into the menu the page edits: the boxes then say
  /// them. Reckoned from the price the menu has; a price somebody typed is left as typed ([raisePlan]).
  Future<void> _raise(List<CostCategory> categories) async {
    final catalog = widget.catalog;
    // A raised price that was typed over since is somebody's own, and a size that is gone has none: what is
    // left stands in its box as the raise put it.
    _raised.removeWhere((id, price) => catalog.get('variant', id)?['base_price'] != price);
    final answer = await showDialog<RaiseAnswer>(
      context: context,
      builder: (_) => RaisePricesDialog(catalog: catalog, categories: categories, raised: Map.of(_raised)),
    );
    // (a menu read again meanwhile is another menu: what was asked of the one before is not done to it)
    if (answer == null || !mounted || !identical(catalog, widget.catalog)) return;
    switch (answer) {
      case RaiseBy(:final percent, :final round, :final category):
        final plan = raisePlan(
          catalog,
          costCategories(catalog),
          percent: percent,
          round: round,
          category: category,
          raised: _raised,
        );
        for (final MapEntry(key: id, value: price) in plan.prices.entries) {
          catalog.get('variant', id)!['base_price'] = price;
          if (price == catalog.saved('variant', id)!['base_price']) {
            _raised.remove(id);
          } else {
            _raised[id] = price;
          }
        }
      case RaiseBack():
        // (what is left in [_raised] still stands in its box as the raise put it: see above)
        for (final id in _raised.keys) {
          catalog.get('variant', id)!['base_price'] = catalog.saved('variant', id)!['base_price'];
        }
        _raised.clear();
    }
    widget.onChanged();
  }

  @override
  Widget? underNote(BuildContext context, List<CostCategory> categories) => Padding(
    padding: const EdgeInsets.only(top: 4),
    // side by side; one under the other where a phone has no room for both
    child: Wrap(
      spacing: 8,
      children: [
        TextButton.icon(
          key: const ValueKey('prices-raise'),
          onPressed: () => _raise(categories),
          icon: const Icon(Icons.trending_up),
          label: const Text('Raise prices by a percent'),
        ),
        if (widget.onList case final open?)
          TextButton.icon(
            key: const ValueKey('prices-changed'),
            onPressed: open,
            icon: const Icon(Icons.history),
            label: const Text('Prices that changed'),
          ),
      ],
    ),
  );

  @override
  String get keys => 'prices';

  /// (The dishes alone: what an option adds is typed on its group's own page.)
  @override
  List<CostGroup> groupsOf(MenuCatalog catalog) => const [];

  @override
  String line(List<CostCategory> categories, List<CostGroup> groups) =>
      pricesLine(widget.catalog, categories, widget.aim);

  @override
  String longestLine(List<CostCategory> categories, List<CostGroup> groups) =>
      longestPricesLine(categories, widget.aim);

  /// The sizes over the food cost they are held to, where anything is aimed for; with no number to hold a
  /// size against there is nothing to pick out, and the page has no filter.
  @override
  String? get filter => switch (widget.aim) {
    final aim? => overFilterWords(aim),
    null => null,
  };

  @override
  Set<String> filtered(List<CostCategory> categories) {
    final aim = widget.aim;
    return {
      for (final category in categories)
        for (final dish in category.dishes)
          for (final size in dish.sizes)
            if (meetsAimWords(size, category.aimOfDish(dish, aim), asks: asksPrice(dish.item)).isNotEmpty)
              size['id'] as String,
    };
  }

  @override
  String none(String query, {required bool filtering, required bool options}) => query.isNotEmpty
      ? filtering
            ? 'No dish matches "$query" among the sizes over the food cost you aim for.'
            : 'No dish matches "$query".'
      : filtering
      ? 'No size is over the food cost you aim for.'
      : 'The menu has no dishes yet.';

  @override
  IconData get noneIcon => Icons.sell_outlined;

  @override
  String get note => '$pricesNote${widget.aim == null ? '' : ' ${aimNoteWords(widget.aim!)}'}';

  @override
  String headCount(CostCategory category) {
    final sizes = pricedSizes([category]);
    return 'new price for ${sizes.where((size) => newPrice(widget.catalog, size)).length} of ${sizes.length}';
  }

  @override
  String longestHeadCount(CostCategory category) {
    final sizes = pricedSizes([category]).length;
    return 'new price for $sizes of $sizes';
  }

  @override
  Widget sizeRow({
    required Key key,
    required CostDish dish,
    required Map<String, dynamic> size,
    required bool first,
    required bool wide,
    required int? own,
    required int? held,
  }) {
    final catalog = widget.catalog;
    final item = dish.item;
    final asks = asksPrice(item);
    final id = size['id'] as String;
    final was = catalog.saved('variant', id);
    // what a menu rings the size at of its own, which no box here changes: said after what the price leaves
    // (a dish whose price is typed when it is rung has its own words, and says none of it)
    final theirs = ownPrices(catalog, item['code'] as String, id);
    final stays = theirs.isEmpty ? '' : ' · ${staysWords(theirs)}';
    // (a hub from before it kept costs says none: the line has nothing to reckon, and says nothing of it)
    final costs = catalog.keepsCosts;
    final long = asks
        ? const [priceTypedWhenRung]
        : costs
        ? longestPriceWords(hasCost(size) ? cents('${size['cost']}') : null, held, stays)
        : [staysWords(theirs)];
    return CostRow(
      key: key,
      row: size,
      saved: was,
      boxKey: ValueKey('prices/$id'),
      saidKey: ValueKey('prices-leaves/$id'),
      name: first ? nameOf(item) : null,
      nameKey: ValueKey('prices-dish/${item['code']}'),
      aims: own == null ? '' : ownAimWords(own),
      struck: item['active'] == false,
      what: nameOf(size) + (size['active'] == false ? ' (off sale)' : ''),
      // the price the menu has, which stays there while another is typed
      price: asks
          ? 'price typed when rung'
          : was == null
          ? 'new size'
          : '\$${was['base_price']}',
      leaves: (size) => asks
          ? priceTypedWhenRung
          : !costs
          ? staysWords(theirs)
          : '${hasCost(size) ? priceLeavesWords(size) : priceNoCost}$stays',
      // over the food cost the dish is held to: the price that would meet it, after what it leaves
      meets: held == null || asks || !costs ? null : (size) => meetsAimWords(size, held),
      // (reckoned from what the size costs, which no price typed here changes: the room is the same whatever
      // is typed. The sentence of a price under the cost may break into more lines than the longest.)
      longest: long.first,
      alsoLong: long.sublist(1),
      wide: wide,
      onChanged: widget.onChanged,
      field: 'base_price',
      hint: 'Price',
      reads: priceTyped,
      bad: notAPriceWords,
      // (a box here is never empty: entered by Enter or Tab, what stands in it is selected, and what is typed
      // takes its place)
      selects: true,
      locked: asks,
    );
  }
}
