import 'package:material_ui/material_ui.dart';

import '../food_cost_aim.dart';
import '../menu_admin.dart';
import '../menu_hours.dart' show listed;
import '../money.dart' show Dec, cents, money;
import '../own_prices.dart';
import '../prices_ahead.dart';
import 'dish_price_dialog.dart';
import 'menu_costs.dart';
import 'menu_editor.dart' show asksPrice, meetsAimWords, optionName;
import 'prices_ahead_screen.dart';
import 'raise_prices_dialog.dart';
import 'theme.dart' show PosPageRoute;

/// Every price on one page (docs/prices-page.md): each dish and size of the menu
/// with a box that holds what it sells for, so prices are raised down the list in one sitting and not a
/// dish at a time. It is the page of every cost over again ([SizesPageState]), and what this file says is
/// what a price differs in: the box is never empty, the line beside it says what the price in it would
/// leave after the size's cost, and where the size is held to a food cost, the price that would meet it.
/// A price a menu has of its own for a size, such as Lunch's, has a line and a box under the size's ("The
/// prices a menu has of its own"). After the dishes come the option groups, and an option has a box that
/// holds what it adds to the price of a dish ("What the options add"). It is a part of the menu editor and
/// edits the editor's own catalog, so the editor's Save, Check and History are this page's too. A price is
/// typed, or every price is raised by a percent where somebody asks for that ([RaisePricesDialog]); either
/// way it is kept only once Save is pressed. What the saves changed, price by price, is a list of its own,
/// opened from here (docs/price-changes.md). And the prices that stand in the boxes can be kept for a day
/// instead of saved for today: "Start on a day" (docs/prices-ahead.md). A price that waits for its day says
/// so beside the box of what it is the price of, and a heading says under its count how many of its prices
/// wait ("What waits, beside each box" there).

/// The new prices that stand in the boxes of the page, as the hub is asked to keep them for a day: every
/// size whose price is another than the menu's, in menu order, then the menus' own prices that are another
/// ([OwnPrice.isNew]), then every option that adds another amount. A size or an option that is new has no
/// price the menu had, and is not one of them, nor is a menu's own price typed since: it is saved first.
List<PriceToKeep> pricesToKeep(MenuCatalog catalog) {
  final sizes = pricedSizes(costCategories(catalog));
  return [
    for (final size in sizes)
      if (newPrice(catalog, size)) PriceToKeep.size(size['id'] as String, '${size['base_price']}'),
    for (final own in ownPricesOf(catalog, sizes))
      if (own.isNew) PriceToKeep.menu(own.id, own.price, menu: own.menu),
    for (final group in priceGroups(catalog))
      for (final option in group.options)
        if (newOptionPrice(catalog, option)) PriceToKeep.option(option['id'] as String, '${option['price']}'),
  ];
}

/// Puts each box that held one of [kept] back to the price the menu has: they were kept for a day, and Save
/// must not save them for today as well.
void pricesPutBack(MenuCatalog catalog, Iterable<PriceToKeep> kept) {
  final own = {for (final price in ownPricesOf(catalog, catalog.all('variant'))) price.id: price};
  for (final price in kept) {
    if (own[price.id] case final its? when price.kind == PriceToKeep.ofMenu) {
      if (its.was case final was?) its.set(was);
      continue;
    }
    final (kind, field) = price.kind == 'size' ? ('variant', 'base_price') : ('option', 'price');
    final row = catalog.get(kind, price.id), was = catalog.saved(kind, price.id);
    if (row != null && was != null) row[field] = was[field];
  }
}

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

/// Whether an option has an amount to type on this page: one the menu adds to the price of a dish, or
/// charges as it stands. Not one that takes money off (no box of the app holds an amount under nothing),
/// and not the number of an option that is free or that rings at the price of another dish, which the menu
/// does not charge.
bool addsAPrice(Map<String, dynamic> option) {
  final mode = option['price_mode'];
  return (mode == null || mode == 'delta' || mode == 'absolute') && cents('${option['price'] ?? ''}') >= 0;
}

/// The option groups as the page lists them after the dishes: every group that has an option with an amount
/// to type ([addsAPrice]), in the editor's order, with those options in the group's own.
List<CostGroup> priceGroups(MenuCatalog catalog) {
  final options = catalog.optionsByGroup();
  return [
    for (final group in catalog.groups())
      if (options[group['code']]?.where(addsAPrice).toList() case final own? when own.isNotEmpty) CostGroup(group, own),
  ];
}

/// Whether an option adds another amount now than the menu had for it when it was read. An option that is
/// new had none, so its amount is not another.
bool newOptionPrice(MenuCatalog catalog, Map<String, dynamic> option) {
  final was = catalog.saved('option', option['id'] as String);
  return was != null && was['price'] != option['price'];
}

/// How many of the options of [groups] add another amount than the menu had.
int newOptionPrices(MenuCatalog catalog, Iterable<CostGroup> groups) =>
    groups.fold(0, (n, group) => n + group.options.where((option) => newOptionPrice(catalog, option)).length);

/// "New price for 3 of 564 sizes, 2 Lunch prices and 1 option": the new prices of a menu, what is counted of
/// the sizes said first. [own] has the name of the menu for each price of a menu's own.
String _newPriceFor(String sizes, Iterable<String> own, int options) =>
    'New price for ${listed([sizes, if (own.isNotEmpty) ownPricesCounted(own), if (options > 0) '$options ${options == 1 ? 'option' : 'options'}'])}';

/// "New price for 3 of 564 sizes": how many prices wait for Save, for the editor's tile and the page's top.
/// With new prices of a menu's own it says how many, "2 Lunch prices", and with another amount typed for
/// some options ([groups], as the page lists them) how many of those, "and 2 options": of neither it says
/// of how many. Where the location aims for a food cost ([aim]), the line ends with how many sizes are over
/// it at the prices that stand in the boxes: "· 5 over your 30%", as the page of every cost says it
/// ([sizesOverWords]).
String pricesLine(
  MenuCatalog catalog,
  Iterable<CostCategory> categories, [
  FoodCostAim? aim,
  Iterable<CostGroup> groups = const [],
]) {
  final sizes = pricedSizes(categories);
  final changed = sizes.where((size) => newPrice(catalog, size)).length;
  final own = ownPricesOf(catalog, sizes).where((price) => price.isNew).map((price) => price.menu);
  final over = aim == null ? '' : sizesOverWords(categories.fold(0, (n, category) => n + category.overOf(aim)), aim);
  final said = '$changed of ${sizes.length} ${sizes.length == 1 ? 'size' : 'sizes'}';
  return '${_newPriceFor(said, own, newOptionPrices(catalog, groups))}$over';
}

/// The longest [pricesLine] can become for this menu, a new price for every size, for every price of a
/// menu's own ([own]) and for every option, and every size over, each figure written in the digit that is
/// widest in most type. The page keeps the room this takes from the start, so the line can grow as prices are
/// typed and nothing under it moves.
String longestPricesLine(
  Iterable<CostCategory> categories, [
  FoodCostAim? aim,
  Iterable<CostGroup> groups = const [],
  Iterable<OwnPrice> own = const [],
]) {
  final all = pricedSizes(categories).length;
  final options = groups.fold(0, (n, group) => n + group.options.length);
  final over = aim == null ? '' : sizesOverWords(all, aim); // (every size over it)
  // The prices of more menus than one are counted as those of "other menus", and as one menu's while only its
  // own have changed: the longest of these, for as many as there are.
  final menus = [for (final price in own) price.menu];
  final counts = [
    menus,
    for (final menu in menus.toSet()) [for (final _ in menus) menu],
  ].map((names) => _newPriceFor('$all of $all ${all == 1 ? 'size' : 'sizes'}', names, options));
  final longest = counts.reduce((a, b) => b.length > a.length ? b : a);
  return '$longest$over'.replaceAll(RegExp(r'\d'), '0');
}

/// What the page says over the option groups, and the note under that.
const optionsAddTitle = 'What the options add';
const optionsAddNote =
    'What an option adds to the price of a dish each time it is picked: the extra shrimp, the brown rice. '
    'Type the new amount, then press Save. An option that takes money off is not listed.';

/// What the line beside an option's box says of the amount in the box, once a cost is typed for the option
/// (the page of every cost): what a portion leaves of what it adds, or that it costs more than it adds, as
/// the line beside its cost says it ([optionLeavesWords]); and of an amount of nothing, what the portion
/// costs. Nothing while no cost is typed. In whole cents, never a double.
String optionPriceLeavesWords(Map<String, dynamic> option) {
  final said = option['cost'];
  if (said == null || Dec.tryParse('$said') == null) return '';
  if (cents('${option['price'] ?? ''}') > 0) return optionLeavesWords(option);
  final cost = cents('$said');
  return cost == 0 ? 'Costs you nothing' : 'Costs you \$${money(cost)} and adds nothing';
}

/// The sentences that line can come to say whatever amount is typed in the box, each at its longest and
/// every digit as wide as the widest: what it leaves of an amount as long as the box takes, and the two
/// that say its cost. One empty sentence of an option with no cost, whose line says nothing of an amount.
List<String> longestOptionPriceWords(Map<String, dynamic> option) {
  final said = option['cost'];
  if (said == null || Dec.tryParse('$said') == null) return const [''];
  final cost = money(cents('$said'));
  return [
    for (final words in [
      'Leaves \$99999.99 of the \$99999.99 it adds',
      'Costs \$$cost more than the \$$cost it adds',
      'Costs you \$$cost and adds nothing',
    ])
      words.replaceAll(RegExp(r'\d'), '0'),
  ];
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

/// What the note says more where a menu can have a price of its own for a dish ([ownPricesCanBe]): where such a
/// price is, and where the first is typed.
const ownPricesNote =
    'A price a menu has of its own for a size, such as Lunch, has a box under the size. The first time, type '
    'it on the dish\'s own page.';

class PricesPage extends SizesPage {
  const PricesPage({
    super.key,
    required super.catalog,
    super.aim,
    required super.onChanged,
    required super.onClose,
    this.onList,
    this.ahead,
    this.waiting,
    this.onWaiting,
    this.onEnded,
  });

  /// Opens the list of the prices that saves changed (docs/price-changes.md): the editor does, with the
  /// session it has. The page has no button for it without.
  final VoidCallback? onList;

  /// The hub and the session the editor has, for prices that start on a day (docs/prices-ahead.md). The
  /// page has no button for them without.
  final AheadDoor? ahead;

  /// The sets of prices that wait for their day, as the hub listed them when the menu was read, and since
  /// then on "Start on a day": each price of them is said beside its box, and the button is marked with how
  /// many sets there are. Whoever shows the page has it before the page is drawn, so no line comes to a row
  /// that is on the screen (docs/nothing-shifts.md). Null where the hub said nothing (one from before
  /// prices were kept for a day, one that did not answer): the page then says of no price that one waits.
  final PricesAhead? waiting;

  /// Told what the hub lists each time "Start on a day" read it or changed it: whoever holds [waiting]
  /// hands the page that list from then on.
  final ValueChanged<PricesAhead>? onWaiting;

  /// A stretch of days was ended at a press on "Start on a day", so the menu at the hub has other prices
  /// than the one this page edits: whoever holds the menu reads it again. Nothing is ended while the page
  /// holds a change nobody saved, so nothing typed is lost to that.
  final VoidCallback? onEnded;

  @override
  State<PricesPage> createState() => _PricesPageState();
}

class _PricesPageState extends SizesPageState<PricesPage> {
  /// The prices a raise by a percent put in the boxes, by size, while they stand there: the next raise
  /// replaces them and no others, and they are what "Take the new prices back" takes back.
  final _raised = <String, String>{};

  /// The same of the prices menus have of their own, by what each is called ([OwnPrice.id]).
  final _raisedOwn = <String, String>{};

  /// The same of what the options add, by option: the amounts a raise put in their boxes where somebody
  /// asked for the options too.
  final _raisedOptions = <String, String>{};

  /// The prices menus have of their own, by size, as the page is drawn: a line each under the size's, and
  /// counted with the category's.
  Map<String, List<OwnPrice>> _own = const {};

  /// What waits for each size, each price of a menu's own and each option, by its id, as
  /// [PricesPage.waiting] lists it: said beside the box, and counted in the headings.
  late WaitingByName _waits = waitingByName(widget.waiting);

  /// What time it is, for the year of a day: the clock of "Start on a day", the device's where it has none.
  DateTime get _now => (widget.ahead?.now ?? DateTime.now)();

  @override
  void didUpdateWidget(PricesPage old) {
    super.didUpdateWidget(old);
    // (the menu read again, after a save or Reload, has no raise standing in it)
    if (!identical(old.catalog, widget.catalog)) {
      _raised.clear();
      _raisedOwn.clear();
      _raisedOptions.clear();
    }
    if (!identical(old.waiting, widget.waiting)) _waits = waitingByName(widget.waiting);
  }

  @override
  Widget build(BuildContext context) {
    _own = ownPricesBySize(widget.catalog);
    return super.build(context);
  }

  /// Opens "Start on a day" with the new prices that stand in the boxes. Once they are kept there, the
  /// boxes hold the menu's prices again ([pricesPutBack]). A raise that stood in them stands no longer:
  /// [_raise] finds each of its prices gone from its box, as it finds one that was typed over.
  Future<void> _startOnADay(AheadDoor door) async {
    final catalog = widget.catalog;
    final fresh = pricesToKeep(catalog);
    await Navigator.of(context).push(
      PosPageRoute<void>(
        builder: (_) => PricesAheadScreen(
          api: door.api,
          token: door.token,
          signIn: door.signIn,
          now: door.now,
          fresh: fresh,
          revision: catalog.revision,
          onKept: () {
            // (a menu read again meanwhile is another menu: its boxes hold what it has)
            if (!mounted || !identical(catalog, widget.catalog)) return;
            pricesPutBack(catalog, fresh);
            widget.onChanged();
          },
          // (what waits now is said beside the boxes once this page is back in front)
          onWaiting: widget.onWaiting,
          // (the menu as the page holds it then: one read again meanwhile is the one asked)
          unsaved: () => mounted && widget.catalog.dirty,
          onEnded: widget.onEnded,
        ),
      ),
    );
  }

  /// Asks for a percent, and writes the raised prices into the menu the page edits: the boxes then say
  /// them. Reckoned from the price the menu has; a price somebody typed is left as typed ([raisePlan]).
  Future<void> _raise(List<CostCategory> categories) async {
    final catalog = widget.catalog;
    // A raised price that was typed over since is somebody's own, and a size that is gone has none: what is
    // left stands in its box as the raise put it.
    final own = {for (final price in ownPricesOf(catalog, pricedSizes(categories))) price.id: price};
    _raised.removeWhere((id, price) => catalog.get('variant', id)?['base_price'] != price);
    _raisedOwn.removeWhere((id, price) => own[id]?.price != price);
    _raisedOptions.removeWhere((id, price) => catalog.get('option', id)?['price'] != price);
    final answer = await showDialog<RaiseAnswer>(
      context: context,
      builder: (_) => RaisePricesDialog(
        catalog: catalog,
        categories: categories,
        groups: priceGroups(catalog),
        raised: Map.of(_raised),
        raisedOwn: Map.of(_raisedOwn),
        raisedOptions: Map.of(_raisedOptions),
      ),
    );
    // (a menu read again meanwhile is another menu: what was asked of the one before is not done to it)
    if (answer == null || !mounted || !identical(catalog, widget.catalog)) return;
    switch (answer) {
      case RaiseBy(:final how, :final round, :final category, :final menu, :final own, :final options):
        final listed = costCategories(catalog);
        // (of one menu's own prices alone, the usual prices are not raised)
        final plan = menu != null
            ? null
            : raisePlan(catalog, listed, how: how, round: round, category: category, raised: _raised);
        for (final MapEntry(key: id, value: price) in plan?.prices.entries ?? const <MapEntry<String, String>>[]) {
          catalog.get('variant', id)!['base_price'] = price;
          if (price == catalog.saved('variant', id)!['base_price']) {
            _raised.remove(id);
          } else {
            _raised[id] = price;
          }
        }
        // the prices menus have of their own, where they go with it ([RaiseBy.own]): the same raise, kept track
        // of the same way
        if (own) {
          final theirs = raiseOwnPlan(
            catalog,
            listed,
            how: how,
            round: round,
            category: category,
            menu: menu,
            raised: _raisedOwn,
          );
          final prices = {for (final price in ownPricesOf(catalog, pricedSizes(listed))) price.id: price};
          for (final MapEntry(key: id, value: price) in theirs.prices.entries) {
            final its = prices[id]!..set(price);
            if (its.isNew) {
              _raisedOwn[id] = price;
            } else {
              _raisedOwn.remove(id);
            }
          }
        }
        // what the options add, where that was asked for too ([RaiseBy.options], never with one category):
        // the same raise, kept track of the same way
        if (options) {
          final adds = raiseOptionsPlan(catalog, priceGroups(catalog), how: how, round: round, raised: _raisedOptions);
          for (final MapEntry(key: id, value: price) in adds.prices.entries) {
            catalog.get('option', id)!['price'] = price;
            if (price == catalog.saved('option', id)!['price']) {
              _raisedOptions.remove(id);
            } else {
              _raisedOptions[id] = price;
            }
          }
        }
      case RaiseBack():
        // (what is left in [_raised] still stands in its box as the raise put it: see above)
        for (final id in _raised.keys) {
          catalog.get('variant', id)!['base_price'] = catalog.saved('variant', id)!['base_price'];
        }
        for (final id in _raisedOwn.keys) {
          final its = own[id]!;
          its.set(its.was!);
        }
        for (final id in _raisedOptions.keys) {
          catalog.get('option', id)!['price'] = catalog.saved('option', id)!['price'];
        }
        _raised.clear();
        _raisedOwn.clear();
        _raisedOptions.clear();
    }
    widget.onChanged();
  }

  @override
  Widget? underNote(BuildContext context, List<CostCategory> categories) {
    final scheme = Theme.of(context).colorScheme;
    final sets = widget.waiting?.waiting.length ?? 0;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      // side by side; one under the other where a phone has no room for them
      child: Wrap(
        spacing: 8,
        children: [
          TextButton.icon(
            key: const ValueKey('prices-raise'),
            onPressed: () => _raise(categories),
            icon: const Icon(Icons.trending_up),
            label: const Text('Raise or lower prices'),
          ),
          if (widget.ahead case final door?)
            TextButton.icon(
              key: const ValueKey('prices-ahead'),
              onPressed: () => _startOnADay(door),
              // How many sets wait is a mark on the button's sign: it lies over the sign and takes no room.
              // In the colour of a count, not of trouble.
              icon: Badge(
                key: const ValueKey('prices-ahead-mark'),
                isLabelVisible: sets > 0,
                label: Text(sets > 99 ? '99+' : '$sets'),
                backgroundColor: scheme.primary,
                textColor: scheme.onPrimary,
                child: const Icon(Icons.event_outlined),
              ),
              label: const Text('Start on a day'),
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
  }

  @override
  String get keys => 'prices';

  /// After the dishes, the options that have an amount to type.
  @override
  List<CostGroup> groupsOf(MenuCatalog catalog) => priceGroups(catalog);

  @override
  String get optionsTitle => optionsAddTitle;

  @override
  String get optionsNote => optionsAddNote;

  @override
  String groupCount(CostGroup group) {
    final changed = group.options.where((option) => newOptionPrice(widget.catalog, option)).length;
    return 'new price for $changed of ${group.options.length}';
  }

  /// How many of a group's options have an amount that waits for its day.
  @override
  String groupUnder(CostGroup group) =>
      waitCountWords(group.options.where((option) => _waits.options.containsKey(option['id'])).length);

  /// How many of a category's prices, the menus' own among them, wait for their day.
  @override
  String headUnder(CostCategory category) => waitCountWords(
    pricedSizes([category]).where((size) => _waits.sizes.containsKey(size['id'])).length +
        _ownIn(category).where((own) => _waits.menus.containsKey(own.id)).length,
  );

  @override
  Widget optionRow({required Key key, required Map<String, dynamic> option, required bool wide}) {
    final catalog = widget.catalog;
    final id = option['id'] as String;
    final was = catalog.saved('option', id);
    // (reckoned from what a portion costs, which no amount typed here changes: the room is the same
    // whatever is typed)
    final long = longestOptionPriceWords(option);
    return CostRow(
      key: key,
      row: option,
      saved: was,
      boxKey: ValueKey('prices-option/$id'),
      saidKey: ValueKey('prices-option-leaves/$id'),
      name: optionName(catalog, option),
      struck: option['active'] == false,
      what: '',
      // what the menu has it add, which stays there while another amount is typed
      price: was == null ? 'new option' : optionAddsWords(was),
      leaves: optionPriceLeavesWords,
      // the amount that waits for its day, where one does
      waits: switch (_waits.options[id]) {
        final waits? => waitsWords(waits, _now),
        null => '',
      },
      waitsKey: ValueKey('prices-option-waits/$id'),
      longest: long.first,
      alsoLong: long.sublist(1),
      wide: wide,
      onChanged: widget.onChanged,
      field: 'price',
      hint: 'Adds',
      reads: priceTyped,
      bad: notAPriceWords,
      selects: true, // (never empty, as the box of a size's price)
    );
  }

  @override
  String line(List<CostCategory> categories, List<CostGroup> groups) =>
      pricesLine(widget.catalog, categories, widget.aim, groups);

  @override
  String longestLine(List<CostCategory> categories, List<CostGroup> groups) =>
      longestPricesLine(categories, widget.aim, groups, [for (final category in categories) ..._ownIn(category)]);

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
            : 'No dish${options ? ' or option' : ''} matches "$query".'
      : filtering
      ? 'No size is over the food cost you aim for.'
      : 'The menu has no dishes yet.';

  @override
  IconData get noneIcon => Icons.sell_outlined;

  @override
  String get note => [
    pricesNote,
    if (ownPricesCanBe(widget.catalog)) ownPricesNote,
    if (widget.aim case final aim?) aimNoteWords(aim),
  ].join(' ');

  /// The prices menus have of their own for the sizes of [category]: they are counted with it, a box each.
  List<OwnPrice> _ownIn(CostCategory category) => [
    for (final size in pricedSizes([category])) ..._own[size['id']] ?? const [],
  ];

  @override
  String headCount(CostCategory category) {
    final sizes = pricedSizes([category]), own = _ownIn(category);
    final changed =
        sizes.where((size) => newPrice(widget.catalog, size)).length + own.where((price) => price.isNew).length;
    return 'new price for $changed of ${sizes.length + own.length}';
  }

  @override
  String longestHeadCount(CostCategory category) {
    final all = pricedSizes([category]).length + _ownIn(category).length;
    return 'new price for $all of $all';
  }

  @override
  List<OwnPrice> ownOf(Map<String, dynamic> size) => _own[size['id']] ?? const [];

  /// The line of a price a menu has of its own: the menu where the size says its name, the price the menu
  /// has there, a box, and what the price in it would leave after what the size costs. Such a price is
  /// somebody's own for that menu, and is held to no food cost: no amber, no flag, not in the filter.
  @override
  Widget ownRow({
    required Key key,
    required CostDish dish,
    required Map<String, dynamic> size,
    required OwnPrice own,
    required bool wide,
  }) {
    // (what the size leaves is not known without a cost, or on a hub that keeps none: the size's own line says
    // so where there is a word to say)
    final known = widget.catalog.keepsCosts && hasCost(size);
    final long = known ? longestPriceWords(cents('${size['cost']}'), null) : const [''];
    return CostRow(
      key: key,
      // the menu's own prices for the dish, of which the box holds this size's
      row: own.prices,
      field: own.size,
      // (one typed since the menu was read has no price the menu had to go back to)
      saved: own.was == null ? null : {own.size: own.was},
      boxKey: ValueKey('prices-own/${own.id}'),
      saidKey: ValueKey('prices-own-leaves/${own.id}'),
      name: null,
      struck: false,
      what: onMenu(own.menu) + (own.sold ? '' : ' (off sale)'),
      // the price the menu has, which stays there while another is typed
      price: own.was == null ? 'new price' : '\$${money(cents(own.was))}',
      leaves: (_) => known ? priceLeavesWords({...size, 'base_price': own.price}) : '',
      waits: switch (_waits.menus[own.id]) {
        final waits? => waitsWords(waits, _now),
        null => '',
      },
      waitsKey: ValueKey('prices-own-waits/${own.id}'),
      longest: long.first,
      alsoLong: long.sublist(1),
      wide: wide,
      onChanged: widget.onChanged,
      hint: 'Price',
      // (the amount the menu has, typed again, is no other price however the menu wrote it)
      reads: (typed) => switch (priceTyped(typed)) {
        final String price => own.kept(price),
        final none => none,
      },
      bad: notAPriceWords,
      selects: true, // (never empty, as the box of a size's price)
      under: true,
    );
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
    // (a hub from before it kept costs says none: the line has nothing to reckon, and says nothing of it)
    final costs = catalog.keepsCosts;
    final long = asks
        ? const [priceTypedWhenRung]
        : costs
        ? longestPriceWords(hasCost(size) ? cents('${size['cost']}') : null, held)
        : const [''];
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
          ? ''
          : hasCost(size)
          ? priceLeavesWords(size)
          : priceNoCost,
      // over the food cost the dish is held to: the price that would meet it, after what it leaves
      meets: held == null || asks || !costs ? null : (size) => meetsAimWords(size, held),
      // the price that waits for its day, where one does
      waits: switch (_waits.sizes[id]) {
        final waits? => waitsWords(waits, _now),
        null => '',
      },
      waitsKey: ValueKey('prices-waits/$id'),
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
