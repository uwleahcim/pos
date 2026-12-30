import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../day_report.dart' show dollars, isMoney;
import '../dishes_report.dart';
import '../sales_report.dart';
import 'aim_from_sold.dart';
import 'dish_aim_dialog.dart';
import 'dish_cost_dialog.dart';
import 'dish_price_dialog.dart';
import 'fold_away.dart';
import 'grow_in.dart';
import 'report_cards.dart';
import 'span_report.dart';
import 'theme.dart';

/// Dishes sold over any days, best to worst, for a manager (docs/dishes-sold.md): every dish with how many
/// were sold and for how much, beside the same days whole weeks earlier, by how many or by the money, best
/// or worst first, for all the menu or one category of it, or the dishes whose name is typed. A dish opens
/// to the sizes it went out in and every choice made on it. Every dish the menu shows is in the list, so
/// worst first begins with what nobody ordered. Where the menu says what a dish costs to make
/// (docs/cost-per-dish.md), the head says what the dishes cost and leave, and the list can stand by what
/// each leaves after its cost. Where the location has a food cost to aim for (docs/food-cost-aim.md), or a
/// category one of its own, each dish the hub found over the one it is held to says so and the price that
/// would meet it, and the list can hold those alone. The hub holds each category's dishes together against
/// the same number too: the button of the categories counts the ones over theirs, and its list can stand by
/// food cost, the furthest over first, each beside what its food cost was in the days before. Under the food
/// cost of the days, a button opens the same food cost week after week ([_WeeksSheet]). A dish the menu shows
/// opens to a button that gives it a food cost of its own to aim for, behind a manager's PIN ([DishAimDialog]),
/// and the category the list is showing has the same button over the list ([CategoryAimDialog]).
/// The hub does every sum; this only puts them in order.
class DishesScreen extends StatefulWidget {
  const DishesScreen({
    super.key,
    required this.api,
    required this.token,
    this.now = DateTime.now,
    this.pickSpan = deviceSpan,
    this.choice = SalesChoice.week,
    this.other,
    this.measure = DishMeasure.count,
    this.categoriesByCost = false,
    this.edits = false,
  });

  final PosApi api;

  /// The manager's session (`POST /admin/session`): every call here carries it.
  final String token;

  /// The time on this device: which day yesterday was.
  final DateTime Function() now;
  final PickSpan pickSpan;

  /// The days it opens on: the ones Sales was reading, when it is opened from there.
  final SalesChoice choice;
  final DateTimeRange? other;

  /// What the list opens measured by: what each dish leaves after its cost, when it is opened from there.
  final DishMeasure measure;

  /// Opened from the food cost on Today: once the days are read, the list of categories opens by itself, by
  /// food cost, where the hub held any category as a whole. Once only: read again, the screen stays as it is.
  final bool categoriesByCost;

  /// Whether [token] is a manager's or an owner's session. The button that gives a dish or a category a food
  /// cost of its own then asks for no PIN; of anybody else who may read the reports it asks for a manager's.
  final bool edits;

  @override
  State<DishesScreen> createState() => _DishesScreenState();
}

class _DishesScreenState extends State<DishesScreen> {
  late SalesChoice _choice = widget.choice;
  late DateTimeRange? _other = widget.other;
  DishesReport? _report;
  String? _error;
  int _asked = 0;
  int _maxDays = 92;

  /// How many times the list was put in another order or read for other days: each time it is a new list,
  /// laid out from its top.
  int _laid = 0;
  late DishMeasure _wanted = widget.measure;
  bool _worstFirst = false;

  /// Whether the list was asked to stand in its four groups, "Push or fix" ([DishAdvice]). It does only
  /// where the hub sorted a dish of these days into one ([DishesReport.sorts]).
  bool _wantsGroups = false;

  /// Whether the list was asked to hold only the dishes over the food cost they are held to. It does only
  /// where the hub held a dish to one ([DishesReport.aims]).
  bool _wantsOver = false;

  /// Whether the list of categories was asked to stand by food cost, the furthest over its number first. It
  /// does only where the hub held a category as a whole ([DishesReport.holdsWholes]).
  bool _wantsByCost = false;

  /// Whether the list of categories is still to open by itself ([DishesScreen.categoriesByCost]).
  late bool _opensCategories = widget.categoriesByCost;

  /// The numbers typed from here, a dish's own food cost and a category's: behind a manager's PIN where the
  /// screen's own session is not one ([DishesScreen.edits]), asked for once while the screen stays open.
  late final _aims = AimsFromSold(widget.api, screens: widget.edits ? widget.token : null);

  /// The category shown ([DishCategory.id]); null for all the menu.
  String? _category;
  final _find = TextEditingController();
  final _open = <String>{};
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _find.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Whether these days say what any dish costs to make: only then can the list stand by what a dish leaves.
  static bool _costs(DishesReport? report) =>
      report != null && (report.span.cost != null || report.dishes.any((dish) => dish.cost != null));

  /// What the list is measured by: what was asked for, or how many where what a dish leaves was asked for
  /// and these days know no cost.
  DishMeasure get _measure => _wanted == DishMeasure.left && !_costs(_report) ? DishMeasure.count : _wanted;

  bool get _byMoney => _measure != DishMeasure.count;
  bool get _byLeft => _measure == DishMeasure.left;

  DishSort get _sort => switch (_measure) {
    DishMeasure.count => _worstFirst ? DishSort.least : DishSort.most,
    DishMeasure.money => _worstFirst ? DishSort.leastMoney : DishSort.mostMoney,
    DishMeasure.left => _worstFirst ? DishSort.leastLeft : DishSort.mostLeft,
  };

  Future<void> _load() async {
    final ask = ++_asked;
    setState(() => _error = null);
    final (from, to) = spanOf(_choice, widget.now(), first: _other?.start, last: _other?.end);
    try {
      final report = await widget.api.dishesReport(widget.token, from: from, to: to);
      if (!mounted || ask != _asked) return;
      setState(() {
        _report = report;
        _maxDays = report.maxDays;
        // a category the menu no longer has cannot be the one shown
        if (report.categories.every((category) => category.id != _category)) _category = null;
      });
      if (_opensCategories) {
        // what the tap on Today asked for: the categories by food cost, over the list these days brought
        _opensCategories = false;
        if (report.holdsWholes) {
          _wantsByCost = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && identical(_report, report)) _pickCategory(report);
          });
        }
      }
    } on ApiException catch (err) {
      if (!mounted || ask != _asked) return;
      setState(() => _error = reportError(err, 'the list of dishes sold'));
    }
  }

  /// Another order, category or name: the list starts again from its top.
  void _relay(VoidCallback change) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      change();
      _laid++;
    });
  }

  void _pick(SalesChoice choice) {
    _relay(() {
      _choice = choice;
      _report = null;
      _open.clear();
    });
    _load();
  }

  Future<void> _pickOther() async {
    final picked = await askOtherDays(context, widget.pickSpan, _other, maxDays: _maxDays, prefix: 'dishes');
    if (picked == null || !mounted) return;
    _other = picked;
    _pick(SalesChoice.other);
  }

  static String _many(int n) {
    final digits = '$n';
    final grouped = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) grouped.write(',');
      grouped.write(digits[i]);
    }
    return grouped.toString();
  }

  static const _adviceNote =
      ' Push or fix holds each dish the menu shows against the other dishes of its own category in these days. '
      'A dish sells often from seven tenths of an even share of what they sold, and leaves much from what one '
      'dish of the category left on average. Keep what does both; raise the price, or make it for less, where '
      'a dish sells often but leaves little; promote what leaves much but sells seldom; rethink what does '
      'neither. A dish that sold none goes by its menu price and the cost typed for it.';

  /// What stands under a dish where the list is in its four groups: what one of it leaves and from how many
  /// sold a dish sells often, each beside the line of its category that it was held against; or why a dish
  /// the menu shows is in none of the four.
  static String _adviceWords(DishSold dish, DishCategory? category) {
    final each = dish.leftEach;
    // (a dish the menu no longer has says so where its category stands)
    if (dish.advice == null || each == null) return dish.onMenu ? notSortedWords(dish.adviceWhy) : '';
    final from = category?.leftEachFrom, often = category?.oftenFrom;
    return [
      'leaves ${dollars(each)} each${from == null ? '' : ' (its category averages ${dollars(from)})'}',
      if (often != null) 'often means ${_many(often)} or more',
    ].join(' · ');
  }

  static const _costNote =
      ' What a dish leaves is what it was sold for minus what it costs you to make, as the menu editor has it '
      'for its size, and for each option it went out with where a cost is typed for the option. Comps and '
      'discounts are not taken off. A dish with no cost typed is left out of those figures, not counted as '
      'free.';

  /// What the note at the foot says more where the location aims for a food cost.
  static String _aimNote(int aim) =>
      ' A dish the menu shows, or a size of one, is marked where its food cost in these days is over the '
      '$aim% you aim for (Location settings, Food cost to aim for), with what each would have to sell for to '
      'meet it, the options it went out with counted. Nothing changes a price by itself.';

  /// The same where a category or a dish aims for a food cost of its own ([categories], [dishes]); [rest] is
  /// the location's, null while none.
  static String _aimsNote(int? rest, {bool categories = true, bool dishes = false}) =>
      ' A dish the menu shows, or a size of one, is marked where its food cost in these days is over what you '
      'aim for: ${[if (dishes) 'the dish\'s own percent where it has one', if (categories) 'the percent of its category where the category has its own'].join(', else ')} (Location settings, Food cost for '
      'each category), and ${rest == null ? 'nothing otherwise' : 'your $rest% otherwise'}, with what each would '
      'have to sell for to meet it, the options it went out with counted. Nothing changes a price by itself.';

  /// What the note at the foot says more where a dish opens to the button for a food cost of its own.
  static const _ownButtonNote =
      ' A dish the menu shows opens to "Its own food cost": with a manager\'s PIN the dish is given a percent '
      'of its own to aim for, right here. A category has the same button over the list once it is picked.';

  /// Whether all the dishes have the button for the restaurant's food cost over them: where something is
  /// aimed for already, and where these days say what a dish costs, so that the first number of all is typed
  /// here too. With neither there is nothing a number could be held against.
  static bool _restaurants(DishesReport report) => report.aims || _costs(report);

  /// What the note at the foot says more where all the dishes have that button.
  static const _restaurantButtonNote =
      ' Over the list of all the dishes, "${RestaurantAimDialog.title}" is the restaurant\'s number: with a '
      'manager\'s PIN it is typed right here, the first one too.';

  /// Whether a dish opens to the button for what it costs to make: a dish the menu shows, with a cost or not.
  static bool _costed(DishSold dish) => dish.item != null && dish.onMenu;

  /// What the note at the foot says more where a dish has that button, and the one for its price.
  static const _costButtonNote =
      ' A dish the menu shows opens to "${DishCostDialog.title}" and "${DishPriceDialog.title}": with a '
      'manager\'s PIN what one of it costs you, and what it sells for, is typed right here, for each of its sizes.';

  /// What the line under a dish says more where the dish aims for a food cost of its own ([DishSold.aimOwn])
  /// and is within it: over it, the mark says the number.
  static String ownAimWords(int own) => 'aims for $own%';

  /// What the note at the foot says more where the hub held a category's dishes together.
  static const _wholeNote =
      ' A category is held as a whole too: what its dishes cost in these days against what they sold for, every '
      'dish of it that has a cost, against the same percent. The button of the categories counts the ones over '
      'theirs, and its list can stand by food cost, the furthest over first, each beside what it was in the '
      'days before.';

  /// What the note at the foot says more where the hub held a category without a dish that aims for its own.
  static const _apartNote =
      ' A dish that aims for a percent of its own is no part of that: it is held to its own, and its category '
      'is held without it.';

  /// The same under the list of categories by food cost.
  static const _apartSheetNote =
      ' A dish that aims for a food cost of its own is held to that, and its category is held without it.';

  /// What the note at the foot says more where a category names the dishes that put it over.
  static const _fromNote =
      ' One over its percent names the dishes that put it there, each with the money that dish is over by.';

  static String _count(int n, String one, String more) => '${_many(n)} ${n == 1 ? one : more}';

  /// What stands under a category, or under all the dishes, where the list of categories stands by food
  /// cost: what they sold for and what they cost, and that a cost is known for a part of them only; that none
  /// is typed; or that none was sold in these days. Of a category held without its dishes that aim for
  /// their own ([DishCategory.rest]) it is of the others, and where those sold nothing it says so.
  static String _wholeWords(FoodCost? cost, int count, {bool rest = false}) {
    // ([rest]: of a category's dishes without the ones that aim for their own, which did sell)
    if (cost == null) return count == 0 ? (rest ? 'nothing else sold' : 'none sold') : 'no cost typed';
    return [
      'sold for ${dollars(cost.sales)}',
      'cost ${dollars(cost.cost)}',
      if (cost.count < count) 'a cost for ${_many(cost.count)} of ${_many(count)}',
    ].join(' · ');
  }

  /// The figure before and how far the two are apart, by how many or by the money.
  static ({String before, Change change}) _beside(SoldRow row, {required bool byMoney}) {
    final change = byMoney ? changeWords(row.money, row.beforeMoney) : changeWords(row.count, row.beforeCount);
    final said = byMoney ? dollars(row.beforeAmount) : _many(row.beforeCount);
    return (before: change.words == 'nothing before' || change.words.isEmpty ? '' : '$said before', change: change);
  }

  /// What a dish or a size left in the days before and how far the two are apart; nothing where either is
  /// not known.
  static ({String before, Change? change}) _besideLeft(SoldRow row) => leftBeside(row.cost, row.beforeCost);

  /// What stands under a dish or a size where the list says what each leaves: what it was sold for, what
  /// it cost and its food cost; that a cost is known for a part of it only; that none is typed; or that
  /// none was sold in these days.
  static String _costWords(SoldRow row) {
    final cost = row.cost;
    if (cost == null) return row.count == 0 ? 'none sold' : 'no cost typed';
    return [
      'sold for ${dollars(cost.sales)}',
      'cost ${dollars(cost.cost)}',
      cost.percentWords,
      if (cost.count < row.count) 'a cost for ${_many(cost.count)} of ${_many(row.count)}',
    ].where((words) => words.isNotEmpty).join(' · ');
  }

  /// The list of categories, to pick the one whose dishes are shown: as the menu lists them, each with what
  /// its dishes sold for; or, where the hub held any as a whole ([DishCategory.whole]) and that is asked for,
  /// by food cost, the furthest over its number first, each with its food cost in these days.
  Future<void> _pickCategory(DishesReport report) async {
    final menus = <String>[];
    for (final category in report.categories) {
      if (!menus.contains(category.menu)) menus.add(category.menu);
    }
    final high = MediaQuery.sizeOf(context).height * 0.8;
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) {
          final theme = Theme.of(context);
          final label = theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary);
          final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
          final byCost = _wantsByCost && report.holdsWholes;
          Widget row(String id, ReportLine line) => InkWell(
            key: ValueKey('dishes-category:$id'),
            onTap: () => Navigator.of(context).pop(id),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5), child: line),
          );
          // the one the list is showing
          bool shown(String id) => (_category ?? 'all') == id;
          // As the menu lists them: what its dishes sold for, and where they are over their number together,
          // that.
          Widget sold(String id, String name, int dishes, int count, String amount, {String marked = ''}) => row(
            id,
            ReportLine(
              name,
              dollars(amount),
              count: '${_many(count)}×',
              under: _count(dishes, 'dish', 'dishes'),
              marked: marked,
              strong: shown(id),
              // (what it is over by is long: it runs under the figures too, where a phone has little width)
              underWide: marked.isNotEmpty,
            ),
          );
          // By food cost: the food cost is the figure, and under it the number it is held to, or that it is
          // over it and by how much, what it is the food cost of, and what it was in the days before ([was]).
          // A category over its number says on one more line which of its dishes put it there.
          Widget held(
            String id,
            String name,
            FoodCost? cost,
            FoodCost? was,
            int count, {
            String first = '',
            CategoryWhole? whole,
            bool rest = false,
          }) {
            final percent = cost?.percent;
            final aim = whole != null && !whole.over ? 'you aim for ${whole.aimPercent}%' : '';
            return row(
              id,
              ReportLine(
                name,
                percent == null ? '–' : '$percent%',
                under: [first, aim].where((words) => words.isNotEmpty).join(' · '),
                marked: whole != null && whole.over ? overWholeWords(whole) : '',
                after: _wholeWords(cost, count, rest: rest),
                // (a food cost that rose is the worse for it)
                change: foodCostBeside(cost, was),
                lessIsBetter: true,
                strong: shown(id),
                underWide: true,
                below: whole != null && whole.over ? overFromWords(whole) : '',
              ),
            );
          }

          final all = report.aimOf(null);
          final list = ListView(
            key: const ValueKey('dishes-categories'),
            shrinkWrap: true,
            children: [
              if (byCost) ...[
                held(
                  'all',
                  'All dishes',
                  report.span.cost,
                  report.before.cost,
                  report.span.count,
                  // beside the food cost of all of them, the one aimed for where they all go by one
                  first: all == null || report.span.cost?.percent == null ? '' : 'you aim for $all%',
                ),
                // A category is said as the hub held it ([DishCategory.held]): without its dishes that aim
                // for a food cost of their own, and the row says how many those are.
                for (final category in report.byFoodCost)
                  held(
                    category.id,
                    category.name,
                    category.held.cost,
                    category.held.beforeCost,
                    category.held.count,
                    // (two menus may each have a category of one name)
                    first: [
                      if (menus.where((menu) => menu.isNotEmpty).length > 1) category.menuName,
                      if (category.apart > 0)
                        apartWords(category.apart)
                      else if (category.whole == null && category.cost?.percent != null)
                        'no number to aim for',
                    ].where((words) => words.isNotEmpty).join(' · '),
                    whole: category.whole,
                    rest: category.rest != null,
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Text(
                    'The food cost of a category is what its dishes cost in these days against what they sold '
                    'for, every dish of it that has a cost. The furthest over its number stands first.'
                    '${report.leavesOut ? _apartSheetNote : ''}',
                    key: const ValueKey('dishes-categories-note'),
                    style: small,
                  ),
                ),
              ] else ...[
                sold('all', 'All dishes', report.dishes.length, report.span.count, report.span.amount),
                for (final menu in menus) ...[
                  // what the menu no longer has is one line, and says so itself
                  if (menus.length > 1 && menu.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                      child: Text(report.categories.firstWhere((c) => c.menu == menu).menuName, style: label),
                    ),
                  for (final category in report.categories.where((c) => c.menu == menu))
                    sold(
                      category.id,
                      category.name,
                      category.dishes,
                      category.count,
                      category.amount,
                      // (the food cost it is over with is of what the hub held: without its dishes that
                      // aim for their own, where it has any)
                      marked: switch (category.whole) {
                        final whole? when whole.over => [
                          if (category.held.cost?.percentWords case final words? when words.isNotEmpty)
                            '${[words, apartWords(category.apart)].where((part) => part.isNotEmpty).join(' ')}, ',
                          overWholeWords(whole),
                        ].join(),
                        _ => '',
                      },
                    ),
                ],
              ],
            ],
          );
          return SafeArea(
            child: !report.holdsWholes
                ? ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: high),
                    child: list,
                  )
                // With the two orders to pick from the sheet is as high in the one as in the other, so the
                // buttons at its top stay where they are when the list under them is put in the other order.
                : SizedBox(
                    height: high,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: SegmentedButton<bool>(
                              showSelectedIcon: false,
                              style: const ButtonStyle(visualDensity: VisualDensity.compact),
                              segments: const [
                                ButtonSegment(
                                  value: false,
                                  label: Text('Menu order', key: ValueKey('dishes-categories-by:menu')),
                                ),
                                ButtonSegment(
                                  value: true,
                                  label: Text('Food cost', key: ValueKey('dishes-categories-by:cost')),
                                ),
                              ],
                              selected: {byCost},
                              onSelectionChanged: (picked) {
                                _wantsByCost = picked.first;
                                setSheet(() {});
                              },
                            ),
                          ),
                        ),
                        // (the other order is another list, laid out from its top)
                        Expanded(
                          child: KeyedSubtree(key: ValueKey(byCost), child: list),
                        ),
                      ],
                    ),
                  ),
          );
        },
      ),
    );
    if (picked == null || !mounted) return;
    _relay(() => _category = picked == 'all' ? null : picked);
  }

  /// The food cost week after week, of the category the list is showing or of all the dishes
  /// ([_WeeksSheet]); [whose] is what the sheet calls them.
  Future<void> _showWeeks(DishCategory? category, String whose, {String? dish}) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _WeeksSheet(api: widget.api, token: widget.token, category: category?.id, dish: dish, whose: whose),
  );

  /// A number typed from here, a dish's own, a category's own or the restaurant's ([AimsFromSold]): once the
  /// hub [kept] it the days are read again, the list where it stands. Until then the list stays as it is.
  Future<void> _typed(Future<bool> kept) async {
    if (await kept && mounted) await _load();
  }

  /// What stands over the list: the days, what all the dishes came to, and how the list is ordered.
  Widget _head(BuildContext context, DishesReport report, List<DishSold> shown) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final span = report.span, before = report.before;
    final category = report.categories.where((one) => one.id == _category).firstOrNull;
    final all = SoldRow(
      name: '',
      count: span.count,
      amount: span.amount,
      beforeCount: before.count,
      beforeAmount: before.amount,
    );
    final byCount = _beside(all, byMoney: false), byMoney = _beside(all, byMoney: true);
    final none = shown.where((dish) => dish.onMenu && dish.count == 0).length;
    // the one food cost every dish was held to: of all of them (none where a category has its own), and of
    // the category shown
    final aim = report.aimOf(null), held = report.aimOf(category);
    final onlyOver = _wantsOver && report.aims;
    final over = shown.where((dish) => dish.anyOver).length;
    final overWords = held == null ? 'over the aim' : 'over your $held%';
    // the categories that are, as a whole, over the number they are held to
    final wholesOver = report.wholesOver;
    final named = Text(category?.name ?? 'All dishes', maxLines: 1, overflow: TextOverflow.ellipsis);
    // what the buttons over the list call what it is showing (two menus may each have a category of one name)
    final whose = category == null
        ? 'All dishes'
        : report.categories.map((one) => one.menu).where((menu) => menu.isNotEmpty).toSet().length > 1
        ? '${category.menuName} · ${category.name}'
        : category.name;
    // The category shown takes a number of its own here, as a dish does under its line: one the menu has, and
    // only where something is aimed for already.
    final aimed = category != null && category.code.isNotEmpty && report.aims ? category : null;
    // All the dishes take the restaurant's number here, the first number of all too ([_restaurants]).
    final restaurants = category == null && _restaurants(report);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SpanHeading(
          prefix: 'dishes',
          first: span.first,
          last: span.last,
          beforeFirst: before.first,
          beforeLast: before.last,
          running: span.running,
          nowMs: report.nowMs,
        ),
        const SizedBox(height: 10),
        // The figures the list is under, each on a tile (docs/reports-look.md): how many is the one the
        // report is about.
        FigureTiles(
          key: const ValueKey('dishes-figures'),
          tiles: [
            FigureTile(
              key: const ValueKey('dishes-total'),
              label: 'Dishes sold',
              figure: _many(span.count),
              before: byCount.before,
              change: byCount.change,
              headline: true,
            ),
            FigureTile(
              key: const ValueKey('dishes-money'),
              label: 'They were sold for',
              figure: dollars(span.amount),
              before: byMoney.before,
              change: byMoney.change,
            ),
            if (span.cost case final cost?) ...[
              FigureTile(
                key: const ValueKey('dishes-cost'),
                label: 'They cost to make',
                figure: dollars(cost.cost),
                // a cost for some of them only: the figures below are of those, and say so
                before: cost.count < span.count
                    ? '${_many(cost.count)} of them have a cost: those sold for ${dollars(cost.sales)}'
                    : '',
              ),
              FigureTile(
                key: const ValueKey('dishes-left'),
                label: 'That leaves',
                figure: dollars(cost.left),
                before: [
                  // beside the food cost of all of them, the one aimed for where they all go by one
                  aim == null || cost.percentWords.isEmpty
                      ? cost.percentWords
                      : '${cost.percentWords} (you aim for $aim%)',
                  leftBeside(cost, before.cost).before,
                ].where((words) => words.isNotEmpty).join(' · '),
                change: leftBeside(cost, before.cost).change,
              ),
            ],
          ],
        ),
        if (span.cost != null || aimed != null || restaurants)
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              children: [
                // The same food cost in each of the eight weeks before today, of what the list is showing.
                // It is there with the two lines over it, from the first time they are laid out.
                if (span.cost != null)
                  TextButton(
                    key: const ValueKey('dishes-weeks'),
                    onPressed: () => _showWeeks(category, whose),
                    child: const Text('Food cost week after week'),
                  ),
                // The own food cost of the category shown, typed here ([AimsFromSold.category]): beside the weeks from
                // the moment the category is picked, and it reads the same whether it has one or not.
                if (aimed != null)
                  TextButton(
                    key: const ValueKey('category-aim'),
                    onPressed: () => _typed(_aims.category(context, report, aimed, whose)),
                    child: const Text('Its own food cost'),
                  ),
                // The restaurant's number, typed here over all the dishes: in the same place, and it reads
                // the same whether there is one or not. It is called what the row under Location is.
                if (restaurants)
                  TextButton(
                    key: const ValueKey('restaurant-aim'),
                    onPressed: () => _typed(_aims.restaurant(context, report)),
                    child: const Text(RestaurantAimDialog.title),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 2),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SegmentedButton<DishMeasure>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: [
                const ButtonSegment(
                  value: DishMeasure.count,
                  label: Text('How many', key: ValueKey('dishes-by:count')),
                ),
                const ButtonSegment(
                  value: DishMeasure.money,
                  label: Text('Money', key: ValueKey('dishes-by:money')),
                ),
                // only where these days say what a dish costs: there is nothing to stand by otherwise
                if (_costs(report))
                  const ButtonSegment(
                    value: DishMeasure.left,
                    label: Text('After cost', key: ValueKey('dishes-by:left')),
                  ),
              ],
              selected: {_measure},
              onSelectionChanged: (picked) => _relay(() => _wanted = picked.first),
            ),
            FilterChip(
              key: const ValueKey('dishes-worst'),
              label: const Text('Worst first'),
              selected: _worstFirst,
              onSelected: (on) => _relay(() => _worstFirst = on),
            ),
            // only where the hub could hold a dish of these days against another: there are no groups otherwise
            if (report.sorts)
              FilterChip(
                key: const ValueKey('dishes-advice'),
                label: const Text('Push or fix'),
                selected: _wantsGroups,
                onSelected: (on) => _relay(() => _wantsGroups = on),
              ),
            // only where a dish is held to a food cost: there is nothing to be over otherwise. It says the
            // number where every dish goes by one, and the same whichever category is shown.
            if (report.aims)
              FilterChip(
                key: const ValueKey('dishes-over-aim'),
                label: Text(aim == null ? 'Over the aim' : 'Over $aim%'),
                selected: _wantsOver,
                onSelected: (on) => _relay(() => _wantsOver = on),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 44,
                child: OutlinedButton.icon(
                  key: const ValueKey('dishes-category'),
                  style: OutlinedButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.filter_list, size: 18),
                  // How many categories are over their food cost is counted at the button's own end, in the
                  // room the name leaves there: the button is as wide and as high with it as without, and a
                  // long name is cut a little sooner.
                  label: wholesOver == 0
                      ? named
                      : Row(
                          children: [
                            Expanded(child: named),
                            const SizedBox(width: 6),
                            Badge(
                              key: const ValueKey('dishes-category-mark'),
                              label: Text(
                                wholesOver > 99 ? '99+' : '$wholesOver',
                                semanticsLabel:
                                    '${_count(wholesOver, 'category', 'categories')} over the food cost aimed for',
                              ),
                              backgroundColor: theme.colorScheme.error,
                            ),
                          ],
                        ),
                  onPressed: () => _pickCategory(report),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const ValueKey('dishes-find'),
                controller: _find,
                textInputAction: TextInputAction.search,
                style: theme.textTheme.bodyMedium,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Find a dish',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 44),
                  suffixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 44),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                  border: const OutlineInputBorder(),
                  suffixIcon: _find.text.isEmpty
                      ? null
                      : IconButton(
                          key: const ValueKey('dishes-find-clear'),
                          tooltip: 'Every dish again',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () => _relay(_find.clear),
                        ),
                ),
                // the list is not laid out anew: that would take the keyboard from the field
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 2),
          child: Text(
            shown.isEmpty
                ? (_find.text.trim().isNotEmpty
                      ? 'No dish by that name.'
                      : onlyOver
                      ? 'No dish here is $overWords in these days.'
                      : 'No dish here.')
                : [
                    _count(shown.length, 'dish', 'dishes'),
                    if (none > 0) '${_many(none)} on the menu sold none',
                    if (over > 0 && !onlyOver) '${_many(over)} $overWords',
                  ].join(' · '),
            key: const ValueKey('dishes-shown'),
            style: small,
          ),
        ),
      ],
    );
  }

  /// The heading of one of the four groups, or of the dishes in none: what to do with its dishes, how many
  /// they are, and what puts a dish there.
  Widget _groupHead(BuildContext context, DishGroup group) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      key: ValueKey('dishes-group:${group.id}'),
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${group.heading} · ${_count(group.dishes.length, 'dish', 'dishes')}',
            style: theme.textTheme.titleSmall?.copyWith(color: scheme.primary, fontWeight: FontWeight.w700),
          ),
          Text(group.means, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }

  /// One dish of the list. [sorted] is the report where the list stands in its four groups: the line under
  /// the dish then says what put it in its group, not the days before. [aim] is the food cost the location
  /// aims for: a dish or a size the hub found over it, or over its category's own ([OverAim.own]), says so
  /// where the list is about what a dish leaves (its four groups, After cost) and where it holds the dishes
  /// over theirs alone.
  Widget _dish(
    BuildContext context,
    DishSold dish,
    int rank,
    num most, {
    DishesReport? sorted,
    int? aim,
    VoidCallback? onAim,
    VoidCallback? onCost,
    VoidCallback? onPrice,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final open = _open.contains(dish.id);
    // A dish of the menu opens for its weeks even where it has no sizes and no options to show.
    final opens = dish.hasMore || dish.item != null;
    final cost = dish.cost;
    final beside = _byLeft ? _besideLeft(dish) : _beside(dish, byMoney: _byMoney);
    final measure = _byLeft ? (cost?.leftMoney ?? 0) : (_byMoney ? dish.money : dish.count);
    final advice = sorted == null ? '' : _adviceWords(dish, sorted.categoryOf(dish));
    final where = _category == null ? dish.categoryName : (dish.onMenu ? '' : 'Off the menu now');
    // what the line under the dish says, and after it the figure before, which the change is read with
    final (String said, String after) = sorted != null
        ? (advice, '')
        : dish.count == 0 && dish.beforeCount == 0
        ? ('none sold', '')
        : _byLeft
        ? (_costWords(dish), beside.before)
        : ('', beside.before);
    final marks = sorted != null || _byLeft || _wantsOver;
    // (a dish held to a number of its own and within it says the number, where the line is about what a
    // dish costs: it tells why a food cost over everybody else's number is not marked)
    final own = marks && dish.over == null && dish.aimOwn != null ? ownAimWords(dish.aimOwn!) : '';
    // (with its food cost where the line does not say it already)
    String mark(SoldRow row, {required bool costed}) {
      final over = row.over, held = over?.own ?? aim;
      return marks && over != null && held != null
          ? overAimWords(over, held, percent: costed ? '' : (row.cost?.percentWords ?? ''))
          : '';
    }

    final groups = <String>[];
    for (final option in dish.options) {
      if (!groups.contains(option.group)) groups.add(option.group);
    }
    // A size is the dish sold, so more of it is green. A choice is how the dish went out (more "Mild" is
    // not better than more "Medium"), so its change is said in plain letters.
    Widget part(String key, SoldRow row, {bool before = true, bool judged = true, bool costed = false}) {
      // a size by what it leaves, where the list stands by that; a choice has no cost of its own
      if (costed && _byLeft) {
        final beside = _besideLeft(row);
        return ReportLine(
          key: ValueKey(key),
          row.name,
          row.cost == null ? '–' : dollars(row.cost!.left),
          count: '${_many(row.count)}×',
          under: _costWords(row),
          marked: mark(row, costed: true),
          after: beside.before,
          change: beside.change,
        );
      }
      final beside = _beside(row, byMoney: false);
      return ReportLine(
        key: ValueKey(key),
        row.name,
        isMoney(row.amount) ? dollars(row.amount) : '',
        count: '${_many(row.count)}×',
        marked: costed ? mark(row, costed: false) : '',
        after: before ? beside.before : '',
        change: before ? beside.change : null,
        judged: judged,
      );
    }

    Widget label(String words) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(words, style: theme.textTheme.labelMedium?.copyWith(color: scheme.primary)),
    );

    return Column(
      key: ValueKey('dish:${dish.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          key: ValueKey('dish-row:${dish.id}'),
          onTap: opens ? () => setState(() => open ? _open.remove(dish.id) : _open.add(dish.id)) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 30,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text('$rank', style: small?.copyWith(fontFeatures: PosTheme.tabular)),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ReportLine(
                        dish.name,
                        _byLeft ? (cost == null ? '–' : dollars(cost.left)) : dollars(dish.amount),
                        count: '${_many(dish.count)}×',
                        under: [
                          if (where.isNotEmpty) where,
                          if (said.isNotEmpty) said,
                          if (own.isNotEmpty) own,
                        ].join(' · '),
                        marked: mark(dish, costed: sorted == null && _byLeft && dish.cost != null),
                        after: after,
                        change: sorted != null ? null : beside.change,
                        underWide: true,
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: MeterBar(
                          key: ValueKey('dish-bar:${dish.id}'),
                          share: most <= 0 ? 0 : (measure / most).clamp(0.0, 1.0).toDouble(),
                          color: scheme.primary,
                          height: 6,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 28,
                  child: opens
                      ? Padding(
                          padding: const EdgeInsets.only(top: 3, left: 4),
                          child: FoldArrow(
                            out: open,
                            size: 22,
                            color: scheme.onSurfaceVariant,
                            semanticLabel: open
                                ? 'Close'
                                : dish.hasMore
                                ? 'Sizes and options'
                                : 'More',
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
        Unfold(
          open: open,
          builder: (context) => Padding(
            key: ValueKey('dish-more:${dish.id}'),
            padding: const EdgeInsets.only(left: 30, right: 28, bottom: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (dish.sizes.isNotEmpty) ...[
                  label('Sizes'),
                  for (final size in dish.sizes) part('dish-size:${dish.id}:${size.name}', size, costed: true),
                ],
                if (dish.typed.isNotEmpty) ...[
                  label('As it was typed'),
                  for (final typed in dish.typed) part('dish-typed:${dish.id}:${typed.name}', typed, before: false),
                ],
                for (final group in groups) ...[
                  label(group.isEmpty ? 'Options' : group),
                  for (final option in dish.options.where((option) => option.group == group))
                    part('dish-option:${dish.id}:$group:${option.name}', option, judged: false),
                ],
                // The dish by itself in each of the eight weeks before today (docs/dishes-sold.md, "A dish
                // week after week"): of a dish the menu has, whatever the days here sold of it.
                if (dish.item case final item?)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      children: [
                        TextButton(
                          key: ValueKey('dish-weeks:${dish.id}'),
                          onPressed: () => _showWeeks(null, dish.name, dish: item),
                          child: const Text('Week after week'),
                        ),
                        // The dish's own food cost to aim for, typed here ([AimsFromSold.dish]): beside the weeks from
                        // the moment the dish opens, and it reads the same whether the dish has one or not.
                        if (onAim != null)
                          TextButton(
                            key: ValueKey('dish-aim:${dish.id}'),
                            onPressed: onAim,
                            child: const Text('Its own food cost'),
                          ),
                        // What the dish costs to make, typed here for each of its sizes ([AimsFromSold.cost]).
                        if (onCost != null)
                          TextButton(
                            key: ValueKey('dish-cost:${dish.id}'),
                            onPressed: onCost,
                            child: const Text(DishCostDialog.title),
                          ),
                        // What it sells for, typed here for each of its sizes ([AimsFromSold.price]).
                        if (onPrice != null)
                          TextButton(
                            key: ValueKey('dish-price:${dish.id}'),
                            onPressed: onPrice,
                            child: const Text(DishPriceDialog.title),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        const Divider(height: 9),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final Widget body;
    if (_error != null) {
      body = SpanError(prefix: 'dishes', message: _error!, onRetry: _load);
    } else if (report == null) {
      body = SpanReading(prefix: 'dishes', many: _choice == SalesChoice.fourWeeks || _choice == SalesChoice.other);
    } else {
      final category = report.categories.where((one) => one.id == _category).firstOrNull;
      final aim = report.aimPercent;
      final onlyOver = _wantsOver && report.aims;
      final shown = sortedDishes(
        dishesNamed(
          report.dishes.where(
            (dish) =>
                (category == null || (dish.menu == category.menu && dish.category == category.code)) &&
                (!onlyOver || dish.anyOver),
          ),
          _find.text,
        ),
        _sort,
      );
      var most = 0.0;
      for (final dish in shown) {
        final measure = _byLeft ? (dish.cost?.leftMoney ?? 0) : (_byMoney ? dish.money : dish.count);
        if (measure > most) most = measure.toDouble();
      }
      final small = Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
      // In its four groups where that was asked for and the hub sorted any dish: each group's heading, then
      // its dishes in the order the list stands in, numbered from the top of their group.
      final groups = _wantsGroups && report.sorts ? groupedDishes(shown) : null;
      final lines = <({DishGroup? group, DishSold? dish, int rank})>[
        if (groups == null)
          for (final (index, dish) in shown.indexed) (group: null, dish: dish, rank: index + 1)
        else
          for (final group in groups) ...[
            (group: group, dish: null, rank: 0),
            for (final (index, dish) in group.dishes.indexed) (group: null, dish: dish, rank: index + 1),
          ],
      ];
      body = KeyedSubtree(
        key: ValueKey(_laid),
        // (the bars of the dishes in sight grow in as the list opens; one scrolled to later is whole)
        child: GrowIn(
          child: ListView.builder(
            key: const ValueKey('dishes-list'),
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            itemCount: lines.length + 2,
            itemBuilder: (context, index) {
              if (index == 0) return _head(context, report, shown);
              if (index <= lines.length) {
                final line = lines[index - 1];
                final dish = line.dish;
                if (dish == null) return _groupHead(context, line.group!);
                return _dish(
                  context,
                  dish,
                  line.rank,
                  most,
                  sorted: groups == null ? null : report,
                  aim: aim,
                  // Only a dish the menu shows is held to a number of its own, and the button is there only
                  // where something is aimed for already: until a number is typed under Location, the list
                  // is what it was.
                  onAim: dish.item != null && dish.onMenu && report.aims
                      ? () => _typed(_aims.dish(context, report, dish))
                      : null,
                  // What a dish the menu shows costs to make is typed under it, a first cost too.
                  onCost: _costed(dish) ? () => _typed(_aims.cost(context, report, dish)) : null,
                  onPrice: _costed(dish) ? () => _typed(_aims.price(context, report, dish)) : null,
                );
              }
              return Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  'What a dish was sold for has its options in it and is before comps and discounts: together the '
                  'dishes are the "Dishes sold" of Sales. Under a dish, an option counts what the dish comes with '
                  'as well as what was picked, and its money is part of the dish\'s, not on top. A dish chosen '
                  'inside another (the soup of a lunch special) is counted under that dish. A dish voided or taken '
                  'off is not counted. A day runs from 4 AM to 4 AM.'
                  '${_costs(report) ? _costNote : ''}${report.sorts ? _adviceNote : ''}'
                  '${report.ownAims
                      ? _aimsNote(aim, categories: report.categoryAims, dishes: report.dishAims)
                      : aim == null
                      ? ''
                      : _aimNote(aim)}'
                  '${report.aims ? _ownButtonNote : ''}${_restaurants(report) ? _restaurantButtonNote : ''}'
                  '${report.dishes.any(_costed) ? _costButtonNote : ''}'
                  '${report.holdsWholes ? _wholeNote : ''}'
                  '${report.leavesOut ? _apartNote : ''}'
                  '${report.namesOver ? _fromNote : ''}',
                  key: const ValueKey('dishes-note'),
                  style: small,
                ),
              );
            },
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dishes sold'),
        actions: [
          IconButton(
            key: const ValueKey('dishes-refresh'),
            tooltip: 'Read again',
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: ReportPage.columnAtMost),
          child: Column(
            children: [
              SpanChips(prefix: 'dishes', choice: _choice, other: _other, onPick: _pick, onOther: _pickOther),
              Expanded(child: body),
            ],
          ),
        ),
      ),
    );
  }
}

/// The food cost week after week (docs/food-cost-aim.md, "Week after week"), over Dishes sold: the eight weeks
/// before today, the newest first, of all the dishes or of one category. Each row is the hub's own reading
/// of those seven days, said as the list of categories by food cost says it: the food cost, the number it is
/// held to or by how much it is over it, what the dishes sold for and cost, and what the food cost was the
/// week before. The sheet is as high while the hub adds up as with the weeks in it, and its heading is there
/// from the start, so nothing moves when they come. Of one dish it says the dish's own weeks, and where the
/// dish has sizes each size's by itself, picked over the rows.
class _WeeksSheet extends StatefulWidget {
  const _WeeksSheet({required this.api, required this.token, required this.whose, this.category, this.dish});

  final PosApi api;
  final String token;

  /// What the heading calls the dishes whose weeks these are: "All dishes", the category's name, or the
  /// dish's.
  final String whose;

  /// The category whose weeks are shown ([DishCategory.id]); null for all the dishes, and for one dish.
  final String? category;

  /// The one dish whose weeks are shown, by its code on the menu ([DishSold.item]); null for a category's
  /// weeks and for all the dishes'.
  final String? dish;

  @override
  State<_WeeksSheet> createState() => _WeeksSheetState();
}

class _WeeksSheetState extends State<_WeeksSheet> {
  FoodCostWeeks? _weeks;
  String? _error;

  /// The size of the dish whose weeks are shown, by its code ([SoldRow.variant]), where the dish has sizes
  /// and one was picked; null for all of them together, which is how the sheet opens.
  String? _size;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Asks the hub for the weeks: once when the sheet opens, and again from "Try again", which is there only
  /// after an asking has failed. The sheet may have been put away before the hub answers.
  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final weeks = await widget.api.foodCostWeeks(widget.token, dish: widget.dish);
      if (!mounted) return;
      // A hub that reads the weeks but not yet a dish's own answers without the dish: its weeks say nothing
      // of this dish, and are not shown as if nothing of it had sold.
      if (widget.dish != null && weeks.dish != widget.dish) {
        setState(() => _error = 'This hub is older than a dish week after week. Update the hub to see it here.');
      } else {
        setState(() => _weeks = weeks);
      }
    } on ApiException catch (err) {
      if (mounted) setState(() => _error = reportError(err, 'the food cost week after week'));
    }
  }

  static const _sizesNote =
      ' With a size picked, the rows are of that size alone: what one sold for then moves with its price and '
      'its options, and not with how many of each size went out.';

  /// What the note says more where a week held the category without a dish that aims for its own.
  static const _apartNote =
      ' A dish that aims for a food cost of its own is held to that, and the category is held without it: the '
      'row says how many such dishes a week left out.';

  /// What the note says more of a dish that aims for a food cost of its own.
  static String _ownNote(int own) =>
      ' This dish aims for a food cost of its own, $own% (Location settings, Food cost for each category): '
      'every week holds it and its sizes to that.';

  /// The days of a week as the button of the days writes a span: "Nov 9 to Nov 15".
  static String _days(BuildContext context, DishesReport week) {
    final local = MaterialLocalizations.of(context);
    return '${local.formatShortMonthDay(week.span.first)} to ${local.formatShortMonthDay(week.span.last)}';
  }

  /// The sizes of the one dish, to pick between (docs/dishes-sold.md, "Each size week after week"): all of
  /// them together, which is how the sheet opens, or one by itself. They are the hub's, in its order, and
  /// come with the weeks: the buttons of the days are made the same way ([SpanChips]).
  Widget _sizes(FoodCostWeeks weeks) {
    Widget chip(String? variant, String label) => ChoiceChip(
      key: ValueKey('weeks-size:${variant ?? 'all'}'),
      label: Text(label),
      selected: _size == variant,
      onSelected: (_) => setState(() => _size = variant),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Wrap(
        key: const ValueKey('weeks-sizes'),
        spacing: 8,
        runSpacing: 6,
        children: [chip(null, 'All sizes'), for (final size in weeks.sizes) chip(size.variant, size.name)],
      ),
    );
  }

  /// One week of the one dish, or of the one size of it that is picked: its days, how many sold and for
  /// how much, and under them what one sold for where the hub says it, its food cost, what it cost, and
  /// where it is over its number the price that would meet it, as the list says it of a dish. The hub says
  /// the dish's own row of the week and under it each size's; a week whose list has no such dish, or no
  /// such size of it, sold none.
  Widget _dishRow(BuildContext context, int at, DishesReport week) {
    final dish = week.dishes.where((one) => one.item == widget.dish).firstOrNull;
    final SoldRow? row = _size == null ? dish : dish?.sizes.where((one) => one.variant == _size).firstOrNull;
    if (row == null || row.count == 0) {
      return ReportLine(key: ValueKey('weeks-row:$at'), _days(context, week), '–', under: 'none sold', underWide: true);
    }
    final cost = row.cost;
    // (held to the dish's own number where it has one, else to its category's own where the category has
    // one, else to the location's)
    final over = row.over, held = over?.own ?? week.aimPercent;
    // ("sold at" is left out where it would repeat what one sold for, which the row says first; it stays
    // where the two differ: the mark is of the ones with a cost, and some may have sold without one)
    final marked = over != null && held != null
        ? overAimWords(over, held, percent: cost?.percentWords ?? '', sold: over.soldEach != row.each)
        : '';
    return ReportLine(
      key: ValueKey('weeks-row:$at'),
      _days(context, week),
      dollars(row.amount),
      count: '${_DishesScreenState._many(row.count)}×',
      // (what one sold for comes first, so it stands in the same place on every row that says it)
      under: [
        if (row.each case final each?) '${dollars(each)} each',
        if (cost == null) 'no cost typed' else if (marked.isEmpty) cost.percentWords,
      ].join(' · '),
      marked: marked,
      after: cost == null
          ? ''
          : [
              'cost ${dollars(cost.cost)}',
              if (cost.count < row.count)
                'a cost for ${_DishesScreenState._many(cost.count)} of ${_DishesScreenState._many(row.count)}',
            ].join(' · '),
      // (a food cost that rose is the worse for it)
      change: foodCostBeside(cost, row.beforeCost),
      lessIsBetter: true,
      underWide: true,
    );
  }

  /// One week: its days, its food cost, and under them what the list by food cost says of such a row.
  Widget _row(BuildContext context, int at, DishesReport week) {
    if (widget.dish != null) return _dishRow(context, at, week);
    final days = _days(context, week);
    final FoodCost? cost, was;
    final int count;
    var under = '', marked = '', rest = false;
    if (widget.category == null) {
      cost = week.span.cost;
      was = week.before.cost;
      count = week.span.count;
      // beside the food cost of all of them, the one aimed for where they all go by one
      final aim = week.aimOf(null);
      if (aim != null && cost?.percent != null) under = 'you aim for $aim%';
      marked = wholesOverWords(week.wholesOver);
    } else {
      // (a category the menu did not list in a week sold nothing in it)
      final its = week.categories.where((one) => one.id == widget.category).firstOrNull;
      // (as the hub held it: without its dishes that aim for a food cost of their own, and the row says so)
      final held = its?.held;
      cost = held?.cost;
      was = held?.beforeCost;
      count = held?.count ?? 0;
      rest = its?.rest != null;
      final whole = its?.whole, apart = apartWords(its?.apart ?? 0);
      if (whole != null && whole.over) {
        under = apart;
        marked = overWholeWords(whole);
      } else if (whole != null) {
        under = [apart, 'you aim for ${whole.aimPercent}%'].where((words) => words.isNotEmpty).join(' · ');
      } else if (apart.isNotEmpty) {
        under = apart;
      } else if (cost?.percent != null) {
        under = 'no number to aim for';
      }
    }
    return ReportLine(
      key: ValueKey('weeks-row:$at'),
      days,
      cost?.percent == null ? '–' : '${cost!.percent}%',
      under: under,
      marked: marked,
      after: _DishesScreenState._wholeWords(cost, count, rest: rest),
      // (a food cost that rose is the worse for it)
      change: foodCostBeside(cost, was),
      lessIsBetter: true,
      underWide: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final weeks = _weeks;
    final Widget body;
    if (_error != null) {
      body = SpanError(prefix: 'weeks', message: _error!, onRetry: _load);
    } else if (weeks == null) {
      body = const SpanReading(prefix: 'weeks', many: true);
    } else {
      // a dish with sizes: its sizes to pick between, where the hub names them
      final sized = widget.dish != null && weeks.tellsSizes;
      // whether any week held the category shown without a dish that aims for its own (with all the dishes
      // shown there is no such category: the id of none is null)
      final apart = weeks.weeks.any((week) => week.categories.any((one) => one.id == widget.category && one.apart > 0));
      // the dish's own number to aim for, where it has one: as the newest week that lists the dish says it
      final own = weeks.weeks
          .expand((week) => week.dishes)
          .where((dish) => widget.dish != null && dish.item == widget.dish)
          .map((dish) => dish.aimOwn)
          .nonNulls
          .firstOrNull;
      body = ListView(
        key: const ValueKey('weeks-list'),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          // (the sizes come with the weeks, over them: nothing that was there moves for them)
          if (sized) _sizes(weeks),
          for (final (at, week) in weeks.weeks.indexed) _row(context, at, week),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              widget.dish == null
                  ? 'The first row ends yesterday: it is the seven days the button "7 days" reads. A food cost is '
                        'what the dishes cost in those days against what they sold for, every dish that has a cost.'
                        '${apart ? _apartNote : ''}'
                  : 'The first row ends yesterday: it is the seven days the button "7 days" reads. A row says how '
                        'many of the dish sold and for how much, and under them what one sold for, its options and '
                        'sizes in it, and its food cost where it has a cost.'
                        '${sized ? _sizesNote : ''}${own == null ? '' : _ownNote(own)}',
              key: const ValueKey('weeks-note'),
              style: small,
            ),
          ),
        ],
      );
    }
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.8,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.dish == null ? 'Food cost week after week' : 'Week after week',
                    key: const ValueKey('weeks-title'),
                    style: theme.textTheme.titleMedium,
                  ),
                  Text(
                    '${widget.whose} · each row is seven days, the newest first',
                    key: const ValueKey('weeks-whose'),
                    style: small,
                  ),
                ],
              ),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}
