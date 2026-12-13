import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../food_cost_aim.dart' show meetsWords;
import '../menu_admin.dart';
import '../money.dart' show aimPrice, cents, money, typedCents;
import '../prices_ahead.dart';
import 'dish_sizes_box.dart';
import 'menu_costs.dart';
import 'menu_editor.dart' show asksPrice, leavesWords, meetsAimWords;

/// What [DishPriceDialog] closes with once the hub kept what was typed: how many sizes the dish has on the
/// menu, how many of them got another price, and where the dish has one size, what it sells for now
/// ([only]).
typedef DishPriceSaved = ({int sizes, int changed, String? only});

/// What it closes with where the hub took the session for no manager's (the hour ran out, or the session was
/// never one): nothing is saved, and whoever opened the box asks for a manager's PIN and opens it again
/// holding the [prices] that were typed, by size, so nobody types them twice.
typedef DishPriceNoManager = ({Map<String, String?> prices});

/// What was typed in a price box, as the menu keeps it: dollars and cents for an amount the hub would take
/// ("15" is 15.00), and [notAnAmount] for anything else, an empty box too: a size always has a price.
Object? priceTyped(String typed) {
  final amount = typedCents(typed);
  return amount == null ? notAnAmount : money(amount);
}

/// What the line beside a price box says of what is no price.
const notAPriceWords = 'Not a price, so it is not kept';

/// What the line beside a price box says the price in it would leave after what the size costs to make, as
/// the line beside a cost says it ([leavesWords]). A price under the cost is said by how much and with no
/// food cost: that is over 100% then, a number that tells nothing more, and after it the line still has the
/// price that would meet the food cost aimed for to say. (Every price on its way to being typed is under
/// the cost for a keystroke: "1" of "17.00".)
String priceLeavesWords(Map<String, dynamic> size) {
  final cost = cents('${size['cost']}'), price = cents('${size['base_price'] ?? ''}');
  return price < cost ? 'Costs \$${money(cost - price)} more than its price' : leavesWords(size);
}

/// The sentences the line beside a price box can come to say whatever price is typed in it, each at its
/// longest and every digit as wide as the widest: of a size that costs [cost] cents (null where no cost is
/// typed, or none is known yet) on a dish held to a food cost of [held] percent (null: to none). The first
/// is that of a price over the food cost aimed for, then that of a price under the cost, then that of no
/// cost. An amount counts as no shorter than "10.00", so the room they take is the same for every size at
/// the usual prices, a size with no cost too, and the same before the menu is read as after. [stays] is
/// what the line says of the size after what it leaves, whatever is typed (the page of every price: what a
/// menu rings it at of its own); it stands where the line has it, before the price that would meet.
List<String> longestPriceWords(int? cost, int? held, [String stays = '']) {
  String wide(int amount) => money(math.max(amount, 1000));
  final costs = cost ?? 0;
  final meet = held == null ? null : aimPrice(costs, held);
  final meets = meet == null ? '' : ' · ${meetsWords(math.max(meet, 1000), held!)}';
  return [
    for (final words in [
      'Leaves \$${wide((meet ?? costs) - costs)} · food cost 100.0%$stays$meets',
      'Costs \$${wide(costs)} more than its price$stays$meets',
      '${DishPriceDialog.noCost}$stays',
    ])
      words.replaceAll(RegExp(r'\d'), '0'),
  ];
}

/// The prices menus have of their own for a size of a dish (`Entry.price_overrides`), which nothing typed
/// for the size changes: "$9.95 on Lunch". None for most sizes.
List<String> ownPrices(MenuCatalog catalog, String dish, String size) => [
  for (final entry in catalog.entriesOf(dish))
    if ((entry['price_overrides'] as Map?)?[size] case final price?)
      '\$$price on ${nameOf(catalog.get('menu', entry['menu'] as String))}',
];

/// That those stay as they are: "$9.95 on Lunch stays", "$9.95 on Lunch, $11.95 on Late night stay".
/// Nothing of a size no menu has a price of its own for.
String staysWords(List<String> own) => own.isEmpty ? '' : '${own.join(', ')} ${own.length == 1 ? 'stays' : 'stay'}';

/// What one dish sells for, typed from under the dish in Dishes sold (docs/dishes-sold.md, "A dish's price
/// from Dishes sold"): a line for each size the menu has of it, which says the price the menu has, holds
/// the new one in its box, and says what that would leave after the size's cost and, where the dish is held
/// to a food cost, the price that would meet it. How it reads the menu and saves is [DishSizesBox]'s: the
/// menu editor's own save of those sizes and nothing else. Nothing here fills a price in: it is typed, and
/// kept only once Save is pressed. It changes no cost, and no sale that was rung.
///
/// A size whose price waits for its day says so over that line, with the amount and the day
/// (docs/prices-ahead.md, "What waits, where a price is typed"): what is typed and saved here rings from
/// then on, and on the day the price that waits takes its place. The box is handed what waits ([waiting])
/// by whoever opens it, read before it is there: it has the room of those lines from the start.
class DishPriceDialog extends DishSizesBox {
  const DishPriceDialog({
    super.key,
    required super.api,
    required super.token,
    required super.dish,
    required super.name,
    super.held,
    Map<String, String?>? prices,
    super.soldIn,
    this.waiting,
  }) : super(typed: prices);

  /// The sets of prices that wait for their day, as the hub listed them just before the box was opened;
  /// null where it said nothing (an older hub, or none answering): no size then says that one waits.
  final PricesAhead? waiting;

  static const title = 'Price';

  static const about =
      'What one of it sells for, in dollars and cents. A new price counts for what is rung from then on: '
      'what is rung already keeps its price.';

  /// What the line under the boxes says while nothing is wrong.
  static const says = 'The menu on your website and a printed menu are not changed from here.';

  /// What that line says where Save was pressed over a box that holds no price.
  static const noPrice = 'A box holds no price. Put it right, then save.';

  /// What the box says in place of its lines of a dish whose price is typed each time it is rung.
  static const typedWhenRung = 'Its price is typed when it is rung, so there is none to change here.';

  /// What the line beside a box says of a size nobody typed a cost for.
  static const noCost = 'No cost typed: what it leaves is not known';

  @override
  State<DishPriceDialog> createState() => _DishPriceDialogState();
}

class _DishPriceDialogState extends DishSizesBoxState<DishPriceDialog> {
  @override
  String get keys => 'dish-price';
  @override
  String get title => DishPriceDialog.title;
  @override
  String get about => DishPriceDialog.about;
  @override
  String get says => DishPriceDialog.says;
  @override
  String get noAmount => DishPriceDialog.noPrice;

  @override
  String get field => 'base_price';
  @override
  String get hint => 'Price';
  @override
  Object? reads(String typed) => priceTyped(typed);
  @override
  String get bad => notAPriceWords;

  /// (A box here is never empty: the price that stands in it is selected, and what is typed takes its place.)
  @override
  bool get selects => true;

  @override
  String? unfit(MenuCatalog catalog, Map<String, dynamic> item) =>
      asksPrice(item) ? DishPriceDialog.typedWhenRung : null;

  /// The price the menu has, which stays there while another is typed, and where a menu rings the size at
  /// a price of its own, that: this box does not change it.
  @override
  String priceWords(Map<String, dynamic> size) {
    final id = size['id'] as String;
    final own = switch (catalog) {
      final catalog? => ownPrices(catalog, widget.dish, id),
      null => const <String>[],
    };
    final stays = own.isEmpty ? '' : ' (${staysWords(own)})';
    return '\$${was[id] ?? size['base_price']}$stays';
  }

  @override
  String leaves(Map<String, dynamic> size) => hasCost(size) ? priceLeavesWords(size) : DishPriceDialog.noCost;

  /// What waits by size, and the day it is said beside (the year is said of a day of another year).
  late final _waits = waitingByName(widget.waiting).sizes;
  final _today = DateTime.now();

  @override
  String waits(Map<String, dynamic> size) => switch (_waits[size['id']]) {
    final waits? => waitsWords(waits, _today),
    null => '',
  };

  /// (Of the dish's sizes as the hub names them, "WINGS:6pc": the menu's own are not read yet.)
  @override
  late final List<String> waitsToCome = [
    for (final waits in waitingOfDish(widget.waiting, widget.dish)) waitsWords(waits, _today),
  ];

  @override
  String Function(Map<String, dynamic> size)? get meets {
    final held = widget.held;
    return held == null ? null : (size) => meetsAimWords(size, held);
  }

  /// (Reckoned from what the size costs, which no price typed here changes: the room is the same whatever is
  /// typed. The sentence of a price under the cost may break into more lines than the longest: room for both.)
  @override
  String longest(Map<String, dynamic> size) => _long(size).first;
  @override
  List<String> alsoLong(Map<String, dynamic> size) => _long(size).sublist(1);

  List<String> _long(Map<String, dynamic> size) =>
      longestPriceWords(hasCost(size) ? cents('${size['cost']}') : null, widget.held);

  @override
  Object saved() => (
    sizes: sizes.length,
    changed: sizes.where((size) => catalog!.isChanged('variant', size['id'] as String)).length,
    only: sizes.length == 1 ? sizes.single['base_price']?.toString() : null,
  );
  @override
  Object noManager(Map<String, String?> typed) => (prices: typed);
}
