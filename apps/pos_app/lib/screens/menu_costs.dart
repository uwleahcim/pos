import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../food_cost_aim.dart';
import '../menu_admin.dart';
import '../money.dart';
import '../own_prices.dart';
import 'fold_away.dart';
import 'from_the_top.dart';
import 'menu_editor.dart'
    show asksPrice, leavesLine, leavesOfAPriceTyped, leavesWords, longestLeavesWords, meetsAimWords, optionName;
import 'middle_words.dart';
import 'one_line.dart';
import 'same_again.dart';
import 'theme.dart' show markedInk;

/// Every cost on one page (docs/cost-per-dish.md, "All the costs on one page"): each dish and size of the
/// menu with a box for what one of it costs to make, so the whole menu is costed in one sitting and not a
/// dish at a time, and after the dishes each option group with a box for what a portion of each option
/// costs ("What an option costs"). It is a part of the menu editor and edits the editor's own catalog: a
/// cost typed here is the one the dish's or the group's own page shows, and the editor's Save, Check and
/// History are this page's too. Where the location has a food cost to aim for (docs/food-cost-aim.md), a
/// size over it says the price that would meet it, and its category's heading counts the sizes that are. A
/// dish that aims for one of its own says so after its name, and its sizes are held to that.

/// A dish as the page lists it: the dish and its sizes, in menu order.
class CostDish {
  const CostDish(this.item, this.sizes);
  final Map<String, dynamic> item;
  final List<Map<String, dynamic>> sizes;

  /// How many of its sizes are over the food cost the location aims for; none of a dish whose price is typed
  /// when it is rung, which has no price here to hold a cost against.
  int over(int aim) {
    final asks = asksPrice(item);
    return sizes.where((size) => meetsAimWords(size, aim, asks: asks).isNotEmpty).length;
  }
}

/// A category as the page lists it: its own dishes, and how many of their sizes say a cost.
class CostCategory {
  const CostCategory(this.category, this.dishes, [this.above = const []]);
  final Map<String, dynamic> category;
  final List<CostDish> dishes;

  /// The codes of the categories it stands under, nearest first; none for a category at the top.
  final List<String> above;

  String get code => category['code'] as String;
  int get sizes => dishes.fold(0, (n, dish) => n + dish.sizes.length);
  int get costed => dishes.fold(0, (n, dish) => n + dish.sizes.where(hasCost).length);

  /// How many of its sizes are over a food cost of [aim] whole percent of the price.
  int over(int aim) => dishes.fold(0, (n, dish) => n + dish.over(aim));

  /// The food cost its dishes are held to under [aim]: its own, that of the nearest category above it that
  /// has one, else the location's; null where there is none of these.
  int? aimOf(FoodCostAim? aim) => aim?.of([code, ...above]);

  /// Whether that is a category's own number, and not the location's.
  bool ownAim(FoodCostAim? aim) => aim != null && aim.ownOf([code, ...above]);

  /// What one of its dishes is held to under [aim], and the dish's sizes with it: the dish's own number, else
  /// what the category's dishes are ([aimOf]).
  int? aimOfDish(CostDish dish, FoodCostAim? aim) => aim?.ofDish(dish.item['code'] as String, [code, ...above]);

  /// Whether one of its dishes aims for a food cost of its own: its dishes then do not all go by one number.
  bool dishOwn(FoodCostAim? aim) => aim != null && dishes.any((dish) => aim.dishes.containsKey(dish.item['code']));

  /// How many of its sizes are over what they are held to under [aim], each dish by its own number where it
  /// has one; none where they are held to nothing.
  int overOf(FoodCostAim? aim) => dishes.fold(
    0,
    (n, dish) => switch (aimOfDish(dish, aim)) {
      final held? => n + dish.over(held),
      null => n,
    },
  );
}

/// Whether somebody said what a size (or an option) costs. Nothing typed is "not known", never free; 0.00
/// is a cost.
bool hasCost(Map<String, dynamic> size) => size['cost'] != null;

/// An option group as the page lists it: its options, in the group's own order.
class CostGroup {
  const CostGroup(this.group, this.options);
  final Map<String, dynamic> group;
  final List<Map<String, dynamic>> options;

  String get code => group['code'] as String;
  int get costed => options.where(hasCost).length;
}

/// The option groups as the page lists them after the dishes: every group that has an option, in the
/// editor's order. None on a hub that keeps no cost for an option: the page is then the dishes alone.
List<CostGroup> costGroups(MenuCatalog catalog) {
  if (!catalog.keepsOptionCosts) return const [];
  final options = catalog.optionsByGroup();
  return [
    for (final group in catalog.groups())
      if (options[group['code']] case final own?) CostGroup(group, own),
  ];
}

/// What an option adds to the price of a dish, in a few words: "adds $3.00", "no charge", "takes $1.00
/// off". The price as the group has it: a dish can charge its own for it.
String optionAddsWords(Map<String, dynamic> option) {
  final adds = cents('${option['price'] ?? ''}');
  return adds > 0
      ? 'adds \$${money(adds)}'
      : adds < 0
      ? 'takes \$${money(-adds)} off'
      : 'no charge';
}

/// What the line beside an option's box says once a cost is typed for it: what a portion leaves of what
/// it adds to the price, that it costs more than it adds, or, for an option nobody is charged for, that
/// its dish leaves that much less. Nothing while no cost is typed. In whole cents, never a double.
String optionLeavesWords(Map<String, dynamic> option) {
  final said = option['cost'];
  if (said == null || Dec.tryParse('$said') == null) return '';
  final cost = cents('$said'), adds = cents('${option['price'] ?? ''}');
  if (adds <= 0) return cost == 0 ? 'Costs you nothing' : optionNotCharged;
  return cost > adds
      ? 'Costs \$${money(cost - adds)} more than the \$${money(adds)} it adds'
      : 'Leaves \$${money(adds - cost)} of the \$${money(adds)} it adds';
}

/// What [optionLeavesWords] says of a cost typed for an option that adds nothing to the price.
const optionNotCharged = 'No charge for it: its dish leaves this much less';

/// The menu as the page lists it: every category that has a dish of its own, in menu order, with each of
/// its dishes and their sizes.
List<CostCategory> costCategories(MenuCatalog catalog) {
  final sizes = catalog.variantsByItem(), dishes = catalog.itemsByCategory();
  return [
    for (final category in catalog.categories())
      CostCategory(category, [
        for (final item in dishes[category['code']] ?? const <Map<String, dynamic>>[])
          if (sizes[item['code']] case final own?) CostDish(item, own),
      ], catalog.categoryChain(category['code'] as String).skip(1).toList()),
  ].where((category) => category.dishes.isNotEmpty).toList();
}

/// "Cost typed for 12 of 564 sizes": how far along the menu is, for the editor's tile and the page's top.
/// With a cost typed for some options it says how many, "and 3 options", and never of how many: an option
/// with no cost adds nothing, which is right for most of them. Where the location aims for a food cost
/// ([aim]), the page's line ends with how many sizes are over it: "· 5 over your 30%", or, where a category
/// or a dish aims for one of its own and there is no one number to name, "· 5 over the aim".
String costsLine(Iterable<CostCategory> categories, [Iterable<CostGroup> groups = const [], FoodCostAim? aim]) {
  final all = categories.fold(0, (n, category) => n + category.sizes);
  final costed = categories.fold(0, (n, category) => n + category.costed);
  final options = groups.fold(0, (n, group) => n + group.costed);
  final more = options == 0 ? '' : ' and $options ${options == 1 ? 'option' : 'options'}';
  final over = aim == null ? '' : sizesOverWords(categories.fold(0, (n, category) => n + category.overOf(aim)), aim);
  return 'Cost typed for $costed of $all ${all == 1 ? 'size' : 'sizes'}$more$over';
}

/// How [costsLine] ends where [over] sizes are over what [aim] holds them to, and the line of the page of
/// every price (menu_prices.dart) as well.
String sizesOverWords(int over, FoodCostAim aim) =>
    aim.categories.isEmpty && aim.dishes.isEmpty ? ' · $over over your ${aim.percent}%' : ' · $over over the aim';

/// The longest [costsLine] can become for this menu, with a cost typed for every size and every option, and
/// every figure written in the digit that is widest in most type. The page keeps the room this takes from
/// the start, so the line can grow as costs are typed and nothing under it moves.
String longestCostsLine(Iterable<CostCategory> categories, [Iterable<CostGroup> groups = const [], FoodCostAim? aim]) {
  final all = categories.fold(0, (n, category) => n + category.sizes);
  final options = groups.fold(0, (n, group) => n + group.options.length);
  final more = options == 0 ? '' : ' and $options ${options == 1 ? 'option' : 'options'}';
  final over = aim == null ? '' : sizesOverWords(all, aim); // (every size over it)
  return 'Cost typed for $all of $all ${all == 1 ? 'size' : 'sizes'}$more$over'.replaceAll(RegExp(r'\d'), '0');
}

/// What was typed in a cost box, as the menu keeps it: null for an empty box (nobody said), dollars and
/// cents for an amount the hub would take (".35" is 0.35; `typedCents` of lib/money.dart: a number, not
/// finer than cents, not below nothing), and [notAnAmount] for anything else, which is not kept.
Object? costTyped(String typed) {
  if (typed.trim().isEmpty) return null;
  final amount = typedCents(typed);
  return amount == null ? notAnAmount : money(amount);
}

/// What [costTyped] says of text that is no amount.
const notAnAmount = Object();

/// What the page's note says more where the location aims for a food cost; `{aim}` is the percent.
const aimNote =
    'You aim for a food cost of {aim}% (Location settings, Food cost to aim for): a size over it says the '
    'price that would meet it, and the flag on a category counts its sizes that are over. No price changes '
    'by itself.';

/// What the note says more where a category aims for a food cost of its own; `{rest}` is what it says of
/// the others.
const aimsNote =
    'A category that aims for a food cost of its own says so on its heading (Location settings, Food cost '
    'for each category){rest}: a size over what its category aims for says the price that would meet it, and the '
    'flag on a category counts its sizes that are over. No price changes by itself.';

/// What the note says more where a dish aims for a food cost of its own.
const dishAimNote = ' A dish that aims for a food cost of its own says so after its name, and its sizes go by that.';

/// What the note says where dishes alone aim for a food cost, each for its own.
const dishAimsNote =
    'A dish that aims for a food cost of its own says so after its name (Location settings, Food cost for '
    'each category): a size of it over that says the price that would meet it, and the flag on a category '
    'counts its sizes that are over. No price changes by itself.';

/// The page's note of the food cost aimed for, by what is set.
String aimNoteWords(FoodCostAim aim) {
  if (aim.categories.isEmpty && aim.percent == null) return dishAimsNote;
  final said = aim.categories.isEmpty
      ? aimNote.replaceAll('{aim}', '${aim.percent}')
      : aimsNote.replaceAll('{rest}', aim.percent == null ? '' : ', and the others aim for ${aim.percent}%');
  return aim.dishes.isEmpty ? said : said + dishAimNote;
}

/// What a category's heading says after its count where it is held to a category's own number, and a dish
/// after its name where it is held to its own.
String ownAimWords(int aim) => ' · aims for $aim%';

/// What the line beside a box says while the box holds no amount.
const notAnAmountWords = 'Not an amount, so it is not kept';

/// A page of the menu editor that lists every dish and size of the menu with a box, by category: the page of
/// every cost ([CostsPage]) and the page of every price (`PricesPage`, menu_prices.dart). What the two share
/// is in [SizesPageState]: the categories that open in place, Search, the filter, the line at the top and
/// the room everything keeps from the start. What they differ in is what a state of one says for itself.
abstract class SizesPage extends StatefulWidget {
  const SizesPage({super.key, required this.catalog, this.aim, required this.onChanged, required this.onClose});

  /// The editor's own catalog: what is typed here is changed there, and saved with the editor's Save.
  final MenuCatalog catalog;

  /// The food cost the location aims for, with the categories' own; null while none is set anywhere, and
  /// then the page holds no cost against anything.
  final FoodCostAim? aim;

  /// Called after a box changed the menu, so the editor counts what there is to save.
  final VoidCallback onChanged;

  /// Back to the dishes.
  final VoidCallback onClose;
}

class CostsPage extends SizesPage {
  const CostsPage({super.key, required super.catalog, super.aim, required super.onChanged, required super.onClose});

  @override
  State<CostsPage> createState() => _CostsPageState();
}

/// A line of the page's list: a category's heading, one size of a dish, a price a menu has of its own for the
/// size over it, the words that begin the options, an option group's heading, or one option.
class _Line {
  const _Line.head(CostCategory this.category, {required this.open})
    : dish = null,
      size = null,
      first = false,
      own = null,
      group = null,
      option = null,
      options = false;
  const _Line.size(CostDish this.dish, Map<String, dynamic> this.size, {required this.first})
    : category = null,
      open = false,
      own = null,
      group = null,
      option = null,
      options = false;
  const _Line.own(CostDish this.dish, Map<String, dynamic> this.size, OwnPrice this.own)
    : category = null,
      open = false,
      first = false,
      group = null,
      option = null,
      options = false;
  const _Line.options()
    : category = null,
      open = false,
      dish = null,
      size = null,
      first = false,
      own = null,
      group = null,
      option = null,
      options = true;
  const _Line.group(CostGroup this.group, {required this.open})
    : category = null,
      dish = null,
      size = null,
      first = false,
      own = null,
      option = null,
      options = false;
  const _Line.option(Map<String, dynamic> this.option)
    : category = null,
      open = false,
      dish = null,
      size = null,
      first = false,
      own = null,
      group = null,
      options = false;

  final CostCategory? category;
  final bool open;
  final CostDish? dish;
  final Map<String, dynamic>? size;

  /// The first line of its dish, which says the dish's name.
  final bool first;

  /// The price a menu has of its own for the [size], where the line is that price's.
  final OwnPrice? own;

  final CostGroup? group;
  final Map<String, dynamic>? option;

  /// The line between the dishes and the option groups, which says what an option's cost is.
  final bool options;

  /// Its key on a page whose keys begin with [keys].
  Key key(String keys) => options
      ? ValueKey('$keys-options')
      : category != null
      ? ValueKey('$keys-category:${category!.code}')
      : group != null
      ? ValueKey('$keys-group:${group!.code}')
      : option != null
      ? ValueKey('$keys-option-row/${option!['id']}')
      : own != null
      ? ValueKey('$keys-own-row/${own!.id}')
      : ValueKey('$keys-row/${size!['id']}');
}

/// The most lines the line at the top of those pages takes, on a small phone with large type.
const _countLines = 4;

/// What the page of every cost and the page of every price do alike. A page is the state that says the
/// rest: what its keys begin with ([keys]), the option groups it lists after the dishes ([groupsOf]), the
/// line at its top ([line], [longestLine]), its filter ([filter], [filtered]), what it says where it has
/// nothing to list ([none], [noneIcon]), the note over its lines ([note]), what a category's heading counts
/// ([headCount], [longestHeadCount]), the line of one size ([sizeRow]) and of the prices menus have of their
/// own for it ([ownOf], [ownRow]), and of the options: the words that begin them ([optionsTitle],
/// [optionsNote]), what a group's heading counts ([groupCount]) and the line of one option ([optionRow]).
abstract class SizesPageState<W extends SizesPage> extends State<W> {
  String get keys;
  List<CostGroup> groupsOf(MenuCatalog catalog);

  /// What stands between the dishes and the option groups: a few words for what an option's box holds
  /// here, and the note under them.
  String get optionsTitle;
  String get optionsNote;

  /// What an option group's heading says of its options.
  String groupCount(CostGroup group);

  /// The line of one [option] of a group.
  Widget optionRow({required Key key, required Map<String, dynamic> option, required bool wide});
  String line(List<CostCategory> categories, List<CostGroup> groups);
  String longestLine(List<CostCategory> categories, List<CostGroup> groups);

  /// What the filter is called; null where the page has none to offer.
  String? get filter;

  /// The sizes the filter lists, by id, read as it is turned on.
  Set<String> filtered(List<CostCategory> categories);

  /// What the page says in its middle where it has no line to show: of a search for [query] (nothing where
  /// none is typed), with the filter on ([filtering]), on a page that lists options too ([options]).
  String none(String query, {required bool filtering, required bool options});
  IconData get noneIcon;
  String get note;

  /// What a category's heading says of its sizes, before the food cost it aims for; and the longest that
  /// can become, every figure as written.
  String headCount(CostCategory category);
  String longestHeadCount(CostCategory category);

  /// What a heading says under its count, of something no box changes (how many of its prices wait for a
  /// day): nothing on a page that has none to say, and the heading then has no line for it.
  String headUnder(CostCategory category) => '';
  String groupUnder(CostGroup group) => '';

  /// What stands under the note at the top of the list, for a page that has something to do to all its
  /// [categories] at once (every price raised by a percent); nothing on a page that has not.
  Widget? underNote(BuildContext context, List<CostCategory> categories) => null;

  /// The line of one [size] of a [dish]: [first] says the dish's name. The dish aims for [own] where it has
  /// a food cost of its own to aim for, and is held to [held]: that, else its category's, else the
  /// location's; null where it is held to nothing.
  Widget sizeRow({
    required Key key,
    required CostDish dish,
    required Map<String, dynamic> size,
    required bool first,
    required bool wide,
    required int? own,
    required int? held,
  });

  /// The prices menus have of their own for a [size], each a line under the size's ([ownRow]): none on a page
  /// that has no box for them.
  List<OwnPrice> ownOf(Map<String, dynamic> size) => const [];

  /// The line of one of them ([own]), for a [size] of a [dish].
  Widget ownRow({
    required Key key,
    required CostDish dish,
    required Map<String, dynamic> size,
    required OwnPrice own,
    required bool wide,
  }) => SizedBox.shrink(key: key);

  /// The lines as they were last built. The page is built again for every figure typed in a box, which changes its
  /// own line and what the heading over it counts (docs/menu-editor-look.md, "As a letter is typed").
  final _kept = SameAgain();

  /// [build], with a line it makes that says what it said before being the very one there was.
  IndexedWidgetBuilder _keeping(IndexedWidgetBuilder build) =>
      (context, n) => switch (build(context, n)) {
        final CostRow row => _kept.of(row.key!, row.says, () => row),
        final _HeadRow head => _kept.of(head.key!, head.says, () => head),
        final other => other,
      };

  // The categories opened, by code, and the option groups, as "group:" and their code: the page begins
  // with the categories and the groups alone.
  final _open = <String>{};
  String _query = '';

  /// The filter ("No cost yet"): the sizes it listed when it was turned on. A size stays listed once its box
  /// is typed in, so no row leaves from under the hand that types; the filter turned on again reads anew.
  Set<String>? _missing;

  bool _matches(Map<String, dynamic> item, String q) =>
      '${item['code']}'.toLowerCase().contains(q) ||
      ((item['names'] as Map?)?.values.any((name) => '$name'.toLowerCase().contains(q)) ?? false);

  List<_Line> _lines(List<CostCategory> categories, List<CostGroup> groups) {
    final q = _query.trim().toLowerCase();
    final missing = _missing;
    final lines = <_Line>[];
    for (final category in categories) {
      final dishes = <CostDish>[];
      for (final dish in category.dishes) {
        if (q.isNotEmpty && !_matches(dish.item, q)) continue;
        final sizes = missing == null ? dish.sizes : dish.sizes.where((v) => missing.contains(v['id'])).toList();
        if (sizes.isNotEmpty) dishes.add(CostDish(dish.item, sizes));
      }
      if (dishes.isEmpty) continue;
      final open = q.isNotEmpty || _open.contains(category.code); // what was searched for is shown
      lines.add(_Line.head(category, open: open));
      if (!open) continue;
      for (final dish in dishes) {
        for (final (n, size) in dish.sizes.indexed) {
          lines
            ..add(_Line.size(dish, size, first: n == 0))
            ..addAll(asksPrice(dish.item) ? const [] : ownOf(size).map((own) => _Line.own(dish, size, own)));
        }
      }
    }
    // The options, after the dishes. A filter is about the sizes, so none is listed with one on: an option
    // with no cost adds nothing, which is right for most of them ("No cost yet"), and an option is held to
    // no food cost ("Over your 30%").
    if (missing != null) return lines;
    final found = <_Line>[];
    for (final group in groups) {
      final named = q.isEmpty || _matches(group.group, q); // a group searched for by its name shows them all
      final options = named
          ? group.options
          : group.options.where((o) => optionName(widget.catalog, o).toLowerCase().contains(q)).toList();
      if (options.isEmpty) continue;
      final open = q.isNotEmpty || _open.contains('group:${group.code}');
      found.add(_Line.group(group, open: open));
      if (open) found.addAll(options.map(_Line.option));
    }
    if (found.isNotEmpty) {
      lines
        ..add(const _Line.options())
        ..addAll(found);
    }
    return lines;
  }

  void _toggle(String code) => setState(() => _open.contains(code) ? _open.remove(code) : _open.add(code));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final categories = costCategories(widget.catalog);
    final groups = groupsOf(widget.catalog);
    final lines = _lines(categories, groups);
    final index = {for (final (n, line) in lines.indexed) line.key(keys): n};
    final filter = this.filter;
    final searching = _query.trim().isNotEmpty;
    // What the page is for, and what can be done with all of it, stands over its lines. What was searched for has
    // that room, and the buttons under it: a phone with its keyboard up shows a few lines, and they were not there.
    final first = searching ? 0 : 1;
    final aim = widget.aim;
    final heldTo = {for (final category in categories) category.code: category.aimOf(aim)};
    // the dishes that aim for a food cost of their own, by code: a dish and its sizes go by that first
    final ownTo = aim?.dishes ?? const <String, int>{};
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 700; // a line for each size; under that, what it leaves goes under its name
        final stacked = !wide && MediaQuery.textScalerOf(context).scale(16) / 16 > 1.3;
        final count = theme.textTheme.bodyMedium!.copyWith(fontWeight: FontWeight.w600);
        // (a phone has no room for the longer words beside "No cost yet")
        final hint = groups.isEmpty
            ? 'Search dishes'
            : wide
            ? 'Search dishes and options'
            : 'Search';
        final search = _kept.of(
          'search',
          hint,
          () => TextField(
            key: ValueKey('$keys-search'),
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: hint, isDense: true),
            onChanged: (text) => setState(() => _query = text),
          ),
        );
        final missing = filter == null
            ? null
            : FilterChip(
                key: ValueKey('$keys-missing'),
                label: Text(filter),
                showCheckmark: false, // (a tick would widen the chip and push the search box)
                selected: _missing != null,
                onSelected: (on) => setState(() => _missing = on ? filtered(categories) : null),
              );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 16, 0),
              child: Row(
                children: [
                  TextButton.icon(
                    key: ValueKey('$keys-back'),
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Dishes'),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    // The room the longest thing it can say takes, from the start: the line grows as costs
                    // are typed ("and 1 option"), and where that takes it on to another line on a phone,
                    // what is under it must not move. Four lines at the most, which hold it in the app's
                    // type on a small phone with large type, every price of a large menu another and the
                    // prices of its other menus with them; the page is not given over to it.
                    child: _Room(
                      style: count,
                      lines: 1,
                      longest: longestLine(categories, groups),
                      longestLines: _countLines,
                      alignment: Alignment.centerRight,
                      textAlign: TextAlign.end,
                      child: Text(
                        line(categories, groups),
                        key: ValueKey('$keys-count'),
                        textAlign: TextAlign.end,
                        maxLines: _countLines,
                        overflow: TextOverflow.ellipsis,
                        style: count,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              // side by side; one under the other where large type on a phone leaves no room for both
              child: missing == null
                  ? search
                  : stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [search, const SizedBox(height: 8), missing],
                    )
                  : Row(
                      children: [
                        Expanded(child: search),
                        const SizedBox(width: 12),
                        missing,
                      ],
                    ),
            ),
            const Divider(height: 1),
            Expanded(
              child: FromTheTop(
                of: searching || _missing != null ? (_query.trim(), _missing) : null,
                child: lines.isEmpty
                    ? MiddleWords(
                        icon: searching ? Icons.search_off : noneIcon,
                        words: none(_query.trim(), filtering: _missing != null, options: groups.isNotEmpty),
                        wordsKey: ValueKey('$keys-none'),
                      )
                    : ListView.builder(
                        key: ValueKey('$keys-list'),
                        padding: const EdgeInsets.only(bottom: 32),
                        itemCount: lines.length + 1,
                        findChildIndexCallback: (key) {
                          final n = index[key];
                          return n == null ? null : n + first;
                        },
                        itemBuilder: _keeping((context, n) {
                          final at = n - first;
                          if (at < 0 || at == lines.length) {
                            final under = underNote(context, categories);
                            return Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (!searching)
                                    Text(
                                      note,
                                      key: ValueKey('$keys-page-note'),
                                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                    ),
                                  ?under,
                                ],
                              ),
                            );
                          }
                          final line = lines[at];
                          final category = line.category;
                          if (category != null) {
                            final held = category.aimOf(aim);
                            // (a category held to a category's own number says the number)
                            final own = held != null && category.ownAim(aim) ? ownAimWords(held) : '';
                            return _HeadRow(
                              key: line.key(keys),
                              name: nameOf(category.category),
                              count: '${headCount(category)}$own',
                              // with the number the count is long: it keeps the room of the longest it can
                              // come to say, so a box typed in never takes it on to another line
                              longestCount: own.isEmpty
                                  ? null
                                  : '${longestHeadCount(category)}$own'.replaceAll(RegExp(r'\d'), '0'),
                              under: headUnder(category),
                              underKey: ValueKey('$keys-category-under:${category.code}'),
                              countKey: ValueKey('$keys-category-count:${category.code}'),
                              // with an aim anywhere every heading keeps the flag's place, also that of a
                              // category held to nothing: the headings stand in one line
                              over: aim == null ? null : category.overOf(aim),
                              overKey: ValueKey('$keys-category-over:${category.code}'),
                              // (no one number to name where a dish of it goes by its own)
                              aim: category.dishOwn(aim) ? null : held,
                              open: line.open,
                              countWidth: box.maxWidth * 0.55,
                              // while a search shows what it found, a heading has nothing to open or close
                              onTap: searching ? null : () => _toggle(category.code),
                            );
                          }
                          if (line.options) {
                            return Padding(
                              key: line.key(keys),
                              // (where a search found options alone they are the first of the list)
                              padding: EdgeInsets.fromLTRB(16, at == 0 ? 12 : 20, 16, 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (at > 0) ...[const Divider(height: 1), const SizedBox(height: 16)],
                                  Text(optionsTitle, style: theme.textTheme.titleSmall),
                                  if (!searching) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      optionsNote,
                                      key: ValueKey('$keys-options-note'),
                                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          }
                          final group = line.group;
                          if (group != null) {
                            return _HeadRow(
                              key: line.key(keys),
                              name: nameOf(group.group),
                              count: groupCount(group),
                              countKey: ValueKey('$keys-group-count:${group.code}'),
                              under: groupUnder(group),
                              underKey: ValueKey('$keys-group-under:${group.code}'),
                              open: line.open,
                              countWidth: box.maxWidth * 0.55,
                              onTap: searching ? null : () => _toggle('group:${group.code}'),
                            );
                          }
                          final option = line.option;
                          if (option != null) return optionRow(key: line.key(keys), option: option, wide: wide);
                          if (line.own case final own?) {
                            return ownRow(
                              key: line.key(keys),
                              dish: line.dish!,
                              size: line.size!,
                              own: own,
                              wide: wide,
                            );
                          }
                          final item = line.dish!.item;
                          // what it is held to: the dish's own number, else what its category is (its own, the
                          // one above it, or the location's)
                          final own = ownTo[item['code']];
                          return sizeRow(
                            key: line.key(keys),
                            dish: line.dish!,
                            size: line.size!,
                            first: line.first,
                            wide: wide,
                            own: own,
                            held: own ?? heldTo[item['category']],
                          );
                        }),
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The page of every cost: what [SizesPageState] leaves a page to say for itself.
class _CostsPageState extends SizesPageState<CostsPage> {
  @override
  String get keys => 'costs';

  @override
  List<CostGroup> groupsOf(MenuCatalog catalog) => costGroups(catalog);

  @override
  String get optionsTitle => 'What the options cost';

  @override
  String get optionsNote =>
      'What one portion of an option adds to what a dish costs you to make: the extra shrimp, the brown rice. '
      'It is counted each time the option goes out on a dish, also where the dish comes with it, twice for '
      'Extra and not for No. Leave a box empty where the option is already in the dish\'s own cost, or where '
      'you do not know: empty adds nothing.';

  @override
  String groupCount(CostGroup group) => group.costed == 0 ? 'none with a cost' : '${group.costed} with a cost';

  @override
  Widget optionRow({required Key key, required Map<String, dynamic> option, required bool wide}) => CostRow(
    key: key,
    row: option,
    saved: widget.catalog.saved('option', option['id'] as String),
    boxKey: ValueKey('costs-option/${option['id']}'),
    saidKey: ValueKey('costs-option-leaves/${option['id']}'),
    name: optionName(widget.catalog, option),
    struck: option['active'] == false,
    what: '',
    price: optionAddsWords(option),
    leaves: optionLeavesWords,
    longest: optionNotCharged,
    wide: wide,
    onChanged: widget.onChanged,
  );

  @override
  String line(List<CostCategory> categories, List<CostGroup> groups) => costsLine(categories, groups, widget.aim);

  @override
  String longestLine(List<CostCategory> categories, List<CostGroup> groups) =>
      longestCostsLine(categories, groups, widget.aim);

  @override
  String get filter => 'No cost yet';

  @override
  Set<String> filtered(List<CostCategory> categories) => {
    for (final size in widget.catalog.all('variant'))
      if (!hasCost(size)) size['id'] as String,
  };

  @override
  String none(String query, {required bool filtering, required bool options}) => query.isNotEmpty
      ? filtering
            ? 'No dish matches "$query" among the sizes with no cost.'
            : 'No dish${options ? ' or option' : ''} matches "$query".'
      : filtering
      ? 'Every size has a cost.'
      : 'The menu has no dishes yet.';

  @override
  IconData get noneIcon => Icons.payments_outlined;

  @override
  String get note =>
      'Type what one of each size costs you to make, then press Save. Leave a box empty '
      'where you do not know: empty means not known, never free. Only this editor and a '
      'manager\'s reports show a cost.'
      '${widget.aim == null ? '' : ' ${aimNoteWords(widget.aim!)}'}';

  @override
  String headCount(CostCategory category) => 'cost for ${category.costed} of ${category.sizes}';

  @override
  String longestHeadCount(CostCategory category) => 'cost for ${category.sizes} of ${category.sizes}';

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
    final item = dish.item;
    final asks = asksPrice(item);
    return CostRow(
      key: key,
      row: size,
      saved: widget.catalog.saved('variant', size['id'] as String),
      boxKey: ValueKey('costs/${size['id']}'),
      saidKey: ValueKey('costs-leaves/${size['id']}'),
      name: first ? nameOf(item) : null,
      nameKey: ValueKey('costs-dish/${item['code']}'),
      aims: own == null ? '' : ownAimWords(own),
      struck: item['active'] == false,
      what: nameOf(size) + (size['active'] == false ? ' (off sale)' : ''),
      price: asks ? 'price typed when rung' : '\$${size['base_price']}',
      leaves: (size) => leavesWords(size, asks: asks),
      // over the food cost aimed for: the price that would meet it, after what it leaves
      meets: held == null || asks ? null : (size) => meetsAimWords(size, held),
      longest: asks
          ? leavesOfAPriceTyped
          : held == null
          ? notAnAmountWords
          : longestLeavesWords(size, held),
      wide: wide,
      onChanged: widget.onChanged,
    );
  }
}

/// A category's heading, or an option group's: its name and how many of its sizes (its options) have a
/// cost. A tap opens it in place.
class _HeadRow extends StatelessWidget {
  const _HeadRow({
    super.key,
    required this.name,
    required this.count,
    this.longestCount,
    required this.countKey,
    this.under = '',
    this.underKey,
    this.over,
    this.overKey,
    this.aim,
    required this.open,
    required this.countWidth,
    required this.onTap,
  });

  final String name;
  final String count;

  /// The longest [count] can come to say, for a count that may take more than two lines on a small phone
  /// (one with the food cost its category aims for): the heading keeps the room of this from the start, and
  /// the count is never cut short. Null keeps the count to two lines, as wide and as tall as its words.
  final String? longestCount;
  final Key countKey;

  /// What the heading says under its count, in the colour of what is counted: how many of its prices wait
  /// for a day. A line of its own, there as the heading is built or not at all: nothing typed in a box
  /// changes it, so it needs no room kept, and a heading with nothing to say here is as it was.
  final String under;
  final Key? underKey;

  /// How many of its sizes are over the food cost the location aims for ([aim], whole percent; null where
  /// its dishes do not all go by one number). Null where there is no aim, and for an option group: the
  /// heading then keeps no place for the flag. With an aim the place is there from the start, flag or none,
  /// so the first size to go over it moves nothing.
  final int? over;
  final Key? overKey;
  final int? aim;
  final bool open;

  /// The most of the line the count may take; the name has the rest.
  final double countWidth;
  final VoidCallback? onTap;

  /// All that it shows: the same again, and the heading is the same ([SameAgain]).
  Object get says => (name, count, longestCount, under, over, aim, open, countWidth, onTap != null);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final over = this.over;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final ink = markedInk(context);
    // (the place of the flag comes out of the count's share of the line, not out of the name's)
    final flagWidth = over == null ? 0.0 : 24 + 22 * scale;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final longest = longestCount;
    final said = Text(
      count,
      key: countKey,
      textAlign: TextAlign.end,
      // (with the number it is never cut short: it takes the lines it needs, in room kept for them)
      maxLines: longest == null ? 2 : null,
      overflow: longest == null ? TextOverflow.ellipsis : TextOverflow.clip,
      style: small,
    );
    final counted = longest == null
        ? said
        : Stack(
            alignment: Alignment.centerRight,
            children: [
              ExcludeSemantics(
                child: Text(
                  longest,
                  textAlign: TextAlign.end,
                  style: small?.copyWith(color: Colors.transparent),
                ),
              ),
              said,
            ],
          );
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              FoldArrow(out: open, size: 20, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: FewLines(
                  name.toUpperCase(),
                  style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary, letterSpacing: 0.6),
                ),
              ),
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: countWidth - flagWidth),
                child: under.isEmpty
                    ? counted
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          counted,
                          Text(
                            under,
                            key: underKey,
                            textAlign: TextAlign.end,
                            style: small?.copyWith(color: scheme.primary, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
              ),
              // The place of the flag, as wide as a flag and three figures at the size of type the device is
              // set to. While the category has no size over the aim the flag is laid out all the same and
              // drawn with no ink, so the place is the same whether there is a flag in it or not.
              if (over != null)
                SizedBox(
                  key: overKey,
                  width: flagWidth,
                  child: Opacity(
                    opacity: over == 0 ? 0 : 1,
                    child: Semantics(
                      label: over == 0
                          ? null
                          : aim == null
                          ? '$over over the aim'
                          : '$over over your $aim%',
                      child: ExcludeSemantics(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.flag, size: 16, color: ink),
                              const SizedBox(width: 2),
                              Text(
                                '$over',
                                style: theme.textTheme.bodySmall?.copyWith(color: ink, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One size of a dish, or one option of a group: its name and price, the box for its cost, and what it
/// leaves. The page of every cost lists them, and the box of one dish's costs in Dishes sold is made of
/// them too ([DishCostDialog]), so a cost is typed into the same box wherever it is typed.
class CostRow extends StatefulWidget {
  const CostRow({
    super.key,
    required this.row,
    required this.boxKey,
    required this.saidKey,
    required this.name,
    this.nameKey,
    this.aims = '',
    required this.struck,
    required this.what,
    required this.price,
    required this.leaves,
    this.meets,
    this.waits = '',
    this.waitsKey,
    required this.longest,
    this.alsoLong = const [],
    required this.wide,
    required this.onChanged,
    this.onText,
    this.inset = 16,
    this.autofocus = false,
    this.field = 'cost',
    this.hint = 'Cost',
    this.reads = costTyped,
    this.bad = notAnAmountWords,
    this.selects = false,
    this.saved,
    this.locked = false,
    this.under = false,
  });

  /// The size or the option: its [field] is what the box holds.
  final Map<String, dynamic> row;

  /// The row as the menu had it when it was read; null for one that is new, and where whoever builds the
  /// row does not say. While the box holds what is not kept, the row has what this has, and not the last
  /// amount typed on the way there ("4.12" of "4.123", "1" of a price that was cleared); without it, what
  /// the row had as its line was built.
  final Map<String, dynamic>? saved;

  /// The box takes nothing and holds nothing, for a row that has no amount of this kind to type (a price,
  /// on a dish whose price is typed when it is rung). It stands where a box stands, so the lines are alike.
  final bool locked;
  final Key boxKey;
  final Key saidKey;

  /// The dish's name on the first of its sizes, or the option's own; null on a dish's later sizes.
  final String? name;
  final Key? nameKey;

  /// What the name says after it, quieter, of a dish that aims for a food cost of its own (" · aims for
  /// 85%"); nothing of any other.
  final String aims;

  /// Off sale: the name is struck through.
  final bool struck;

  /// The size's name; nothing for an option.
  final String what;

  /// Its price as the line says it: "$24.95", "adds $3.00".
  final String price;

  /// What the line beside the box says of the cost the row has now.
  final String Function(Map<String, dynamic> row) leaves;

  /// What the line says after that, in amber, of a size over the food cost the location aims for: the price
  /// that would meet it; nothing of a size within it. Null where nothing is held against an aim: no aim is
  /// set, the price is typed when the dish is rung, or the row is an option.
  final String Function(Map<String, dynamic> row)? meets;

  /// What the row says over that line of an amount that waits for its day ("$10.95 waits for Fri, Jan 1"):
  /// a line of its own, there as the row is built or not at all. Nothing typed in the box changes it, and
  /// a row with nothing to say here has no room for it.
  final String waits;
  final Key? waitsKey;

  /// The longest sentence that line can come to say, which it keeps room for from the start; and others
  /// it can come to say that may break into more lines than that one where the row is narrow ([alsoLong]):
  /// the room is that of the tallest.
  final String longest;
  final List<String> alsoLong;
  final bool wide;
  final VoidCallback onChanged;

  /// Told what the box holds each time it is typed in, an amount or not: for whoever has to know of a box
  /// that holds no amount before sending anything.
  final ValueChanged<String>? onText;

  /// The room left and right of the row: none where what it stands in has its own.
  final double inset;

  /// The box is typed in as soon as it is there.
  final bool autofocus;

  /// What of the [row] the box holds and writes, and what the empty box says it is for: a cost, unless
  /// whoever builds the row says otherwise (a size's price, in the box of `dish_price_dialog.dart`).
  final String field;
  final String hint;

  /// What was typed, as the menu keeps it, or [notAnAmount] for what is not kept; and what the line beside
  /// the box says of that ([bad]).
  final Object? Function(String typed) reads;
  final String bad;

  /// What the box holds is selected whenever the box is entered other than by a tap in it, so that typing
  /// takes its place: for a box that is never empty. Otherwise it is as the device does it.
  final bool selects;

  /// The row is a part of the one over it, a price a menu has of its own under the size it is a price of: its
  /// words stand in from that one's, and its box under that one's box.
  final bool under;

  /// All that the row shows now, on a page whose rows hold one kind of amount: the same again, and the row is the
  /// same ([SameAgain]). The amount is in it, the row it is kept in and what that goes back to: an amount put there
  /// by somebody other than its box is seen by the box, and so is a menu that was read again.
  Object get says => (
    (row, row[field], saved != null, saved?[field], locked),
    (name, aims, struck, what, price),
    (leaves(row), meets?.call(row), waits, longest, alsoLong.join('\n')),
    (wide, under),
  );

  @override
  State<CostRow> createState() => _CostRowState();
}

class _CostRowState extends State<CostRow> {
  late final TextEditingController _box = TextEditingController(text: _kept);
  bool _bad = false; // the box holds what is no amount: said in the line beside it, and not kept

  /// What the row had when its line was built: what it goes back to while the box holds what is not kept,
  /// where nobody said what the menu had ([CostRow.saved]).
  Object? _first;

  /// What the row had when the box last left it: as the line was built, or as the box wrote it since.
  /// Another amount there was put by somebody other than this box (every price raised by a percent), and
  /// the box says that one.
  Object? _has;

  String get _kept => widget.locked ? '' : widget.row[widget.field]?.toString() ?? '';

  @override
  void initState() {
    super.initState();
    _first = _has = widget.row[widget.field];
    // (A box entered as it comes is not told it was entered: what it holds is selected from the start.)
    if (widget.selects && widget.autofocus) _box.selection = TextSelection(baseOffset: 0, extentOffset: _kept.length);
  }

  @override
  void didUpdateWidget(CostRow old) {
    super.didUpdateWidget(old);
    // Another row (the menu was read again, after a save or Reload), or another amount in this one than the
    // box left there (every price raised by a percent): the box says what the row has, whatever it held, and
    // that is what the row goes back to where nobody says what the menu has.
    if (!identical(old.row, widget.row) || widget.row[widget.field] != _has) {
      _box.text = _kept;
      _bad = false;
      _first = _has = widget.row[widget.field];
    }
  }

  @override
  void dispose() {
    _box.dispose();
    super.dispose();
  }

  void _typed(String text) {
    widget.onText?.call(text);
    final amount = widget.reads(text);
    final bad = identical(amount, notAnAmount);
    // (what is no amount is not kept, and nothing typed on the way to it either: the row is as it was)
    final keeps = !bad
        ? amount
        : widget.saved != null
        ? widget.saved![widget.field]
        : _first;
    if (widget.row[widget.field] != keeps) {
      widget.row[widget.field] = _has = keeps;
      widget.onChanged();
    }
    if (mounted) setState(() => _bad = bad);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall!;
    final first = widget.name != null;
    final sizeName = widget.what, price = widget.price;

    final name = Text.rich(
      TextSpan(
        text: widget.name ?? '',
        children: [
          // (its own number is no part of its name: quieter, and never struck through)
          if (widget.aims.isNotEmpty)
            TextSpan(
              text: widget.aims,
              style: small.copyWith(color: scheme.onSurfaceVariant, decoration: TextDecoration.none),
            ),
        ],
      ),
      key: widget.nameKey,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: widget.struck
          ? theme.textTheme.bodyMedium?.copyWith(color: scheme.outline, decoration: TextDecoration.lineThrough)
          : theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
    );
    final border = _bad ? OutlineInputBorder(borderSide: BorderSide(color: scheme.error, width: 2)) : null;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final box = SizedBox(
      width: 64 + 48 * scale, // (as wide as its amount needs at the size of type the device is set to)
      child: TextField(
        key: widget.boxKey,
        controller: _box,
        enabled: !widget.locked,
        autofocus: widget.autofocus,
        selectAllOnFocus: widget.selects ? true : null,
        decoration: InputDecoration(
          hintText: widget.locked ? null : widget.hint,
          prefixText: '\$',
          isDense: true,
          border: const OutlineInputBorder(),
          enabledBorder: border,
          focusedBorder: border,
        ),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.next, // Enter goes on to the next box
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]')), LengthLimitingTextInputFormatter(8)],
        onChanged: _typed,
      ),
    );
    // What the size leaves, or that the box holds no amount. Its room is there from the start, words or
    // none, so nothing under it moves while a cost is typed: two lines, three where the type is large, and
    // always as much as the longest of the sentences this size can say takes on this screen, so that a
    // small phone cuts none of them short.
    final leaves = _Room(
      style: small,
      lines: scale > 1.3 ? 3 : 2,
      longest: widget.longest.length > widget.bad.length ? widget.longest : widget.bad,
      others: widget.alsoLong,
      // (where a part of the line can stand in heavier letters, the room is that of the whole in them)
      heavy: widget.meets != null,
      child: leavesLine(
        context,
        _bad ? widget.bad : widget.leaves(widget.row),
        _bad ? '' : widget.meets?.call(widget.row) ?? '',
        key: widget.saidKey,
        overflow: TextOverflow.fade,
        style: small.copyWith(color: _bad ? scheme.error : scheme.onSurfaceVariant),
      ),
    );

    // Over it, where an amount waits for its day, a line that says so, in the colour of what is counted and
    // not of trouble. It is whole however narrow the row: it takes the lines it needs.
    final said = widget.waits.isEmpty
        ? leaves
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.waits,
                key: widget.waitsKey,
                style: small.copyWith(color: scheme.primary, fontWeight: FontWeight.w600),
              ),
              leaves,
            ],
          );

    final stands = EdgeInsets.only(left: widget.under ? 16 : 0);
    if (widget.wide) {
      return Padding(
        padding: EdgeInsets.fromLTRB(widget.inset, first ? 10 : 2, widget.inset, 2),
        child: Row(
          children: [
            Expanded(flex: 3, child: first ? name : const SizedBox.shrink()),
            const SizedBox(width: 12),
            if (sizeName.isEmpty)
              // (an option has no size to name: what it adds has the room of both, so that "takes $1.00 off"
              // is one line, and its box stands under the boxes of the sizes)
              SizedBox(
                width: 216,
                child: Text(price, textAlign: TextAlign.end, maxLines: 2, overflow: TextOverflow.ellipsis),
              )
            else ...[
              SizedBox(
                width: 120,
                child: Padding(
                  padding: stands,
                  child: Text(sizeName, maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(width: 84, child: FewLines(price, textAlign: TextAlign.end)),
            ],
            const SizedBox(width: 16),
            box,
            const SizedBox(width: 16),
            Expanded(flex: 4, child: said),
          ],
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(widget.inset, first ? 10 : 4, widget.inset, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (first) Padding(padding: const EdgeInsets.only(bottom: 4), child: name),
          Row(
            // (the box beside the size it is for, however much room is kept under that for what may come to be said)
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: stands,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        sizeName.isEmpty ? price : '$sizeName · $price',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      said,
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              box,
            ],
          ),
        ],
      ),
    );
  }
}

/// Room for [lines] lines of [style] and for the sentence [longest] at the width there is, whether [child]
/// has that many lines of words, fewer or none.
class _Room extends StatelessWidget {
  const _Room({
    required this.style,
    required this.lines,
    required this.longest,
    required this.child,
    this.alignment = Alignment.centerLeft,
    this.textAlign = TextAlign.start,
    this.longestLines,
    this.heavy = false,
    this.others = const [],
  });

  final TextStyle style;
  final int lines;
  final String longest;
  final Widget child;
  final Alignment alignment;
  final TextAlign textAlign;

  /// The most lines kept for [longest]; null keeps as many as it takes.
  final int? longestLines;

  /// [longest] is measured in the heavier letters a part of [child] can stand in.
  final bool heavy;

  /// Other sentences [child] can come to say: the room is that of the tallest of them and [longest].
  final List<String> others;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Stack(
      children: [
        ExcludeSemantics(
          child: Text(List.filled(lines, ' ').join('\n'), style: style.copyWith(color: Colors.transparent)),
        ),
        for (final words in [longest, ...others])
          ExcludeSemantics(
            child: Text(
              words,
              textAlign: textAlign,
              maxLines: longestLines,
              style: style.copyWith(color: Colors.transparent, fontWeight: heavy ? FontWeight.w600 : null),
            ),
          ),
        Positioned.fill(
          child: Align(alignment: alignment, child: child),
        ),
      ],
    ),
  );
}
