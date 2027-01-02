import 'day_report.dart' show dollars;
import 'sales_report.dart' show Change, FoodCost, calendarDays;
import 'words.dart' show together;

/// Dishes sold over a span of days as the hub reckons them (`GET /reports/dishes`, docs/dishes-sold.md):
/// every dish with how many and for how much, the same for as many days whole weeks earlier, the sizes it
/// went out in and every choice made on it. The hub does every sum; this is its answer read into names, and
/// the order the screen lists them in ([sortedDishes]). Amounts stay the hub's own words ("58.60").

String _s(Object? value, [String or = '']) => value is String ? value : or;
int _i(Object? value) => value is num ? value.toInt() : 0;
List<Map<String, dynamic>> _rows(Object? value) => [
  if (value is List)
    for (final row in value)
      if (row is Map) row.cast<String, dynamic>(),
];

/// What the hub says of a dish the menu shows, or of one of its sizes, whose food cost in the span is over
/// the one the location aims for (docs/food-cost-aim.md): the price each would have to sell for to meet it,
/// beside what one sold for, the options it went out with counted in both.
class OverAim {
  const OverAim({required this.each, this.soldEach = '', this.own});

  /// What a row of the report says of it, or null where it says nothing: no aim is set, it is not over, or
  /// the hub is from before there was one.
  static OverAim? of(Map<String, dynamic> json) {
    final each = json['aim_each'];
    return json['over_aim'] == true && each is String
        ? OverAim(each: each, soldEach: _s(json['sold_each']), own: _aim(json['aim_percent']))
        : null;
  }

  /// The price that would meet the aim, for one ("9.17").
  final String each;

  /// What one sold for in the span ("3.25"); nothing where the hub did not say.
  final String soldEach;

  /// The food cost it was held to where that is its category's own or the dish's own, whole percent; null
  /// where it was held to the location's ([DishesReport.aimPercent]).
  final int? own;
}

/// A whole percent as the hub says a food cost to aim for, or null.
int? _aim(Object? said) => said is num ? said.toInt() : null;

/// What is said of a dish or a size that is [over] the [aim], whole percent: the price that would meet it
/// and what one sold for. With [percent] ("food cost 84.6%") where the line does not say its food cost yet,
/// and without what one sold for ([sold] false) where the line has just said that very figure.
String overAimWords(OverAim over, int aim, {String percent = '', bool sold = true}) => [
  if (percent.isNotEmpty) '$percent, ',
  'over your $aim%: ${dollars(over.each)} each would meet it',
  if (sold && over.soldEach.isNotEmpty) ' (sold at ${dollars(over.soldEach)})',
].join();

/// How many and for how much, in the span and in the days before: a dish, one of its sizes, one of its
/// options, a name typed for an off-menu dish, or a category.
class SoldRow {
  const SoldRow({
    required this.name,
    this.group = '',
    this.count = 0,
    this.amount = '0.00',
    this.beforeCount = 0,
    this.beforeAmount = '0.00',
    this.cost,
    this.beforeCost,
    this.over,
    this.each,
    this.variant,
  });

  factory SoldRow.fromJson(Map<String, dynamic> json) => SoldRow(
    name: _s(json['name']),
    group: _s(json['group']),
    count: _i(json['count']),
    amount: _s(json['amount'], '0.00'),
    beforeCount: _i(json['before_count']),
    beforeAmount: _s(json['before_amount'], '0.00'),
    cost: FoodCost.of(json),
    beforeCost: FoodCost.of(json, 'before_'),
    over: OverAim.of(json),
    each: json['each'] is String ? json['each'] as String : null,
    variant: json['variant'] is String ? json['variant'] as String : null,
  );

  final String name;

  /// For an option: the group it belongs to ("Choice of rice"), or the choice it was made on and then its
  /// group ("General Tso's Chicken · Spice level").
  final String group;
  final int count;

  /// What it was sold for. For an option: what it added to its dishes, which is in the dish's amount already.
  final String amount;
  final int beforeCount;
  final String beforeAmount;

  /// What they cost to make and what they leave after it (docs/cost-per-dish.md), in the span and in the
  /// days before: of a dish, a size or a category. Null where no cost is known for any of them, and always
  /// for an option: what the options a dish went out with cost is in the dish's own.
  final FoodCost? cost;
  final FoodCost? beforeCost;

  /// Set where its food cost in the span is over the one the location aims for: a dish the menu shows, or
  /// a size of one. Null everywhere else, and wherever no aim is set.
  final OverAim? over;

  /// What one of them sold for in these days, as the hub works it out: what all of them sold for over how
  /// many, their options in it; of a dish every size in it, of a size that size alone. The hub says it of a
  /// dish's own week and of each of its sizes there (docs/dishes-sold.md, "A dish week after week", "Each
  /// size week after week") and nowhere else; null where it does not, and in a week none sold.
  final String? each;

  /// Which size of its dish this is, by the size's code on the menu: said of a size in a dish's own weeks,
  /// where the same size is found again week after week by it. Null everywhere else.
  final String? variant;

  num get money => double.tryParse(amount) ?? 0;
  num get beforeMoney => double.tryParse(beforeAmount) ?? 0;
}

/// What to do with a dish, as the hub puts it beside the other dishes of its category by how often it sold
/// and what one of it leaves (docs/dishes-sold.md, "Push or fix"): the hub's word, the heading the dishes
/// stand under, and what the heading means.
enum DishAdvice {
  keep('keep', 'Keep', 'sells often and leaves much'),
  raisePrice('raise_price', 'Raise the price', 'sells often but leaves little'),
  promote('promote', 'Promote', 'leaves much but sells seldom'),
  rethink('rethink', 'Rethink', 'sells seldom and leaves little');

  const DishAdvice(this.word, this.heading, this.means);

  final String word;
  final String heading;
  final String means;

  static DishAdvice? of(Object? word) {
    for (final advice in values) {
      if (advice.word == word) return advice;
    }
    return null;
  }
}

/// Why the hub puts a dish in none of the four, in words for under its name; nothing where it gave no reason.
String notSortedWords(String why) => switch (why) {
  'no_cost' => 'no cost typed',
  'no_price' => 'its price is typed when it is rung, and none was',
  'nothing_beside' => 'nothing in its category to hold it against in these days',
  'typed' => 'typed when it is rung',
  _ => '',
};

/// One dish of the menu, or one sold that the menu no longer has.
class DishSold extends SoldRow {
  const DishSold({
    required super.name,
    this.item,
    this.menu = '',
    this.menuName = '',
    this.category = '',
    this.categoryName = '',
    this.onMenu = true,
    super.count,
    super.amount,
    super.beforeCount,
    super.beforeAmount,
    super.cost,
    super.beforeCost,
    super.over,
    this.sizes = const [],
    this.typed = const [],
    this.options = const [],
    this.advice,
    this.adviceWhy = '',
    this.often = false,
    this.much = false,
    this.leftEach,
    super.each,
    this.aimOwn,
  });

  factory DishSold.fromJson(Map<String, dynamic> json) => DishSold(
    name: _s(json['name']),
    item: json['item'] is String ? json['item'] as String : null,
    menu: _s(json['menu']),
    menuName: _s(json['menu_name']),
    category: _s(json['category']),
    categoryName: _s(json['category_name']),
    onMenu: json['on_menu'] != false,
    count: _i(json['count']),
    amount: _s(json['amount'], '0.00'),
    beforeCount: _i(json['before_count']),
    beforeAmount: _s(json['before_amount'], '0.00'),
    cost: FoodCost.of(json),
    beforeCost: FoodCost.of(json, 'before_'),
    over: OverAim.of(json),
    sizes: [for (final row in _rows(json['sizes'])) SoldRow.fromJson(row)],
    typed: [for (final row in _rows(json['typed'])) SoldRow.fromJson(row)],
    options: [for (final row in _rows(json['options'])) SoldRow.fromJson(row)],
    advice: DishAdvice.of(json['advice']),
    adviceWhy: _s(json['advice_why']),
    often: json['often'] == true,
    much: json['much'] == true,
    leftEach: json['left_each'] is String ? json['left_each'] as String : null,
    each: json['each'] is String ? json['each'] as String : null,
    aimOwn: _aim(json['aim_own']),
  );

  /// The food cost the dish aims for where it has one of its own, whole percent (docs/food-cost-aim.md, "A
  /// dish's own"): the hub held it and its sizes to that, before its category's. The hub says it of a dish
  /// the menu shows, over it or not; null of every other dish, and from a hub older than it.
  final int? aimOwn;

  /// The dish's code on the menu; null for one the menu no longer has.
  final String? item;
  final String menu;
  final String menuName;
  final String category;
  final String categoryName;

  /// Whether the menu shows it today.
  final bool onMenu;

  /// The sizes it went out in, where it has more than one. They add up to the dish.
  final List<SoldRow> sizes;

  /// The names typed for an off-menu dish.
  final List<SoldRow> typed;

  /// Every choice made on it, in the order of its groups.
  final List<SoldRow> options;

  /// Which of the four it is beside the other dishes of its category; null where the hub sorted it into none
  /// ([adviceWhy] says why, for a dish the menu shows) or sorts no dish at all.
  final DishAdvice? advice;
  final String adviceWhy;

  /// Whether it sells often and whether one of it leaves much, as the hub held it against its category
  /// ([DishCategory.oftenFrom], [DishCategory.leftEachFrom]); both false where [advice] is null.
  final bool often;
  final bool much;

  /// What one of it leaves after what it costs to make ("8.75"); null where [advice] is.
  final String? leftEach;

  /// What tells it apart from every other line of the list.
  String get id => item ?? 'gone:$name';

  bool get hasMore => sizes.isNotEmpty || typed.isNotEmpty || options.isNotEmpty;

  /// Whether it, or a size of it, is over the food cost the location aims for.
  bool get anyOver => over != null || sizes.any((size) => size.over != null);
}

/// What the hub says of a category's dishes together against the food cost they are held to
/// (docs/food-cost-aim.md, "A category as a whole"): everything the category sold in the span that a cost is
/// known for, as one food cost ([SoldRow.cost] of [DishCategory.held]: without the dishes that aim for
/// their own), against the category's own number, else that of the category above it, else the location's.
/// The hub holds it and says where it stands; this is its answer.
class CategoryWhole {
  const CategoryWhole({
    required this.aimPercent,
    required this.place,
    this.overBy,
    this.from = const [],
    this.more = 0,
  });

  /// What a category's row says of it, or null where it says nothing: the category has no number to go by,
  /// no cost is known for anything it sold in the span, or the hub is from before it held a category.
  static CategoryWhole? of(Object? said) {
    if (said is! Map) return null;
    final aim = _aim(said['aim_percent']), place = said['place'], by = said['over_by'];
    if (aim == null || place is! num) return null;
    // the dishes that put it over: only a category that is over names any
    final named = by is String ? said['over_from'] : null, more = by is String ? said['over_more'] : null;
    return CategoryWhole(
      aimPercent: aim,
      place: place.toInt(),
      overBy: by is String ? by : null,
      from: [
        if (named is List)
          for (final dish in named)
            if (dish case {'name': final String name, 'over_by': final String over} when name.isNotEmpty)
              (name: name, overBy: over),
      ],
      more: more is num && more > 0 ? more.toInt() : 0,
    );
  }

  /// The food cost the category's dishes together were held to, whole percent.
  final int aimPercent;

  /// Where it stands among the categories held, from 1: the furthest over its number first, the furthest
  /// within it last.
  final int place;

  /// By how much money it is over its number ("38.20": what its dishes cost more than [aimPercent]
  /// hundredths of what they sold for); null where it is within it.
  final String? overBy;

  /// The dishes that put it over its number (docs/food-cost-aim.md, "The dishes that put a category over"):
  /// those of its dishes that are over that number themselves, the most money first as the hub lists them,
  /// three at the most. None where it is within its number, where no dish of it is over by itself, or where
  /// the hub is from before it named any.
  final List<OverDish> from;

  /// How many more of its dishes are over than [from] names.
  final int more;

  bool get over => overBy != null;
}

/// A dish that put its category over its number: what the menu calls it, and by how much money it is over
/// that number itself ("6.30": what it cost more than so many hundredths of what it sold for).
typedef OverDish = ({String name, String overBy});

/// What a category says where the hub held it without some of its dishes ([DishCategory.apart]): "without
/// 1 dish that aims for its own", "without 3 dishes that aim for their own" (docs/food-cost-aim.md, "A dish
/// with its own number is left out"). Nothing where it left none out.
String apartWords(int apart) => switch (apart) {
  <= 0 => '',
  1 => 'without 1 dish that aims for its own',
  _ => 'without $apart dishes that aim for their own',
};

/// What is said of a category that is over the number its dishes together are held to.
String overWholeWords(CategoryWhole whole) => 'over your ${whole.aimPercent}% by ${dollars(whole.overBy ?? '0.00')}';

/// What a category over its number says of the dishes that put it there, on a line of its own: "Its dishes
/// over 30%: Spring roll by $6.30 · Chicken wings by $4.26 · and 2 more". Nothing where it names none. The
/// money of a dish holds together with its "by" ([together]) and with the dot after it, so a figure never
/// stands alone on the next line and no line begins with a dot. The dishes within the number give some back,
/// so those named can come to more than the category is over by.
String overFromWords(CategoryWhole whole) {
  if (whole.from.isEmpty) return '';
  final one = whole.from.length + whole.more == 1;
  return [
    for (final (n, dish) in whole.from.indexed)
      '${n == 0 ? '${one ? 'Its dish' : 'Its dishes'} over ${whole.aimPercent}%: ' : ''}'
          '${dish.name} ${together('by ${dollars(dish.overBy)}')}',
    if (whole.more > 0) together('and ${whole.more} more'),
  ].join('\u00A0· ');
}

/// How a food cost stands against the one of the days before ([was]), for the quieter line under it
/// (docs/food-cost-aim.md, "Beside the days before"): "up from 17.5%", "down from 21.0%", or "the same as
/// before" where the two read the same. Each is held as it is shown, to a tenth, and nothing is reckoned
/// here: the words carry the hub's own figure. `up` is true where it rose, which for a food cost is the
/// worse way ([ReportLine.lessIsBetter]). Null where either is not known: nothing with a cost was sold, or
/// it sold for nothing. The words hold together on one line (no-break spaces, [together]): a figure that
/// stood alone on the next line would read as another figure.
Change? foodCostBeside(FoodCost? now, FoodCost? was) => percentBeside(now?.percent, was?.percent);

/// [foodCostBeside] of two food costs as the hub said them ("36.3", "31.0"), for a line that has the figures
/// and not the rows they are of (a category Today names): the same words, held to what is shown.
Change? percentBeside(String? said, String? before) {
  final a = double.tryParse(said ?? ''), b = double.tryParse(before ?? '');
  if (a == null || b == null) return null;
  if (a == b) return (words: together('the same as before'), up: null);
  return (words: together('${a > b ? 'up' : 'down'} from $before%'), up: a > b);
}

/// How many categories were, as a whole, over the number they are held to, for the line of all the dishes
/// in a week (docs/food-cost-aim.md, "Week after week"): "2 categories over their number", "1 category over
/// its number"; nothing where none is.
String wholesOverWords(int over) => switch (over) {
  <= 0 => '',
  1 => '1 category over its number',
  _ => '$over categories over their number',
};

/// A category of a menu with what its dishes came to.
class DishCategory extends SoldRow {
  const DishCategory({
    required super.name,
    this.menu = '',
    this.menuName = '',
    this.code = '',
    this.dishes = 0,
    super.count,
    super.amount,
    super.beforeCount,
    super.beforeAmount,
    super.cost,
    super.beforeCost,
    this.oftenFrom,
    this.leftEachFrom,
    this.aimPercent,
    this.aimOwn,
    this.aimAbove,
    this.whole,
    this.apart = 0,
    this.rest,
  });

  factory DishCategory.fromJson(Map<String, dynamic> json) {
    // (the hub says the two together or neither; one without the other is taken for neither)
    final rest = json['rest'];
    final apart = rest is Map ? _i(json['apart']) : 0;
    return DishCategory(
      apart: apart > 0 ? apart : 0,
      rest: apart > 0 && rest is Map ? SoldRow.fromJson(rest.cast<String, dynamic>()) : null,
      aimPercent: _aim(json['aim_percent']),
      aimOwn: _aim(json['aim_own']),
      aimAbove: _aim(json['aim_above']),
      whole: CategoryWhole.of(json['whole']),
      name: _s(json['name']),
      menu: _s(json['menu']),
      menuName: _s(json['menu_name']),
      code: _s(json['code']),
      dishes: _i(json['dishes']),
      count: _i(json['count']),
      amount: _s(json['amount'], '0.00'),
      beforeCount: _i(json['before_count']),
      beforeAmount: _s(json['before_amount'], '0.00'),
      cost: FoodCost.of(json),
      beforeCost: FoodCost.of(json, 'before_'),
      oftenFrom: json['often_from'] is num ? (json['often_from'] as num).toInt() : null,
      leftEachFrom: json['left_each_from'] is String ? json['left_each_from'] as String : null,
    );
  }

  final String menu;
  final String menuName;
  final String code;

  /// How many dishes it lists.
  final int dishes;

  /// The food cost its dishes were held to where that is a category's own (its own, or that of a category
  /// above it), whole percent; null where they went by the location's, or by none.
  final int? aimPercent;

  /// The number of its own the category has, as the hub keeps it; null where it has none (its dishes may
  /// still go by [aimAbove]), and from a hub older than the button that types it.
  final int? aimOwn;

  /// The number of the nearest category above it that has one: what its dishes go by without [aimOwn].
  /// Null where none above it has one, and from an older hub.
  final int? aimAbove;

  /// Its dishes together against the food cost they are held to; null where the hub held it to none.
  final CategoryWhole? whole;

  /// How many of its dishes aim for a food cost of their own and were therefore left out of what it is held
  /// for ([whole]): each is held to its own number, and to no other (docs/food-cost-aim.md, "A dish with
  /// its own number is left out"). 0 where none was, where the category has no number to go by, and from a
  /// hub older than that.
  final int apart;

  /// What its other dishes came to, in the span and in the days before, where some were left out ([apart]):
  /// how many, for how much, and what they cost. It is what the hub held. The category's own figures stay
  /// every dish's. Null where none was left out.
  final SoldRow? rest;

  /// What the hub held against the category's number: its dishes that go by that number ([rest]) where some
  /// aim for their own, else all of them.
  SoldRow get held => rest ?? this;

  /// The two lines its dishes were held against: a dish sells often from so many sold, and one of it leaves
  /// much from so much ("4.16"). Null where the hub sorted none of its dishes.
  final int? oftenFrom;
  final String? leftEachFrom;

  String get id => '$menu:$code';
}

/// The food cost week after week as the hub says it (`GET /reports/dishes/weeks`, docs/food-cost-aim.md, "Week
/// after week"): the last eight spans of seven whole days before today, the newest first, each as the hub
/// reads Dishes sold for those seven days beside the seven before them, without the dishes
/// ([DishesReport.dishes] is empty). So a week says what the list of categories by food cost says of its
/// days, to the cent, and nothing is reckoned here.
///
/// Asked for one dish (`?dish=` and its code; docs/dishes-sold.md, "A dish week after week"), each week also
/// has that dish's own row of the list in [DishesReport.dishes], or none in a week whose list has no such
/// dish, and the hub says the code back ([dish]). A hub from before that says no code: its weeks are of no
/// dish.
class FoodCostWeeks {
  const FoodCostWeeks({this.weeks = const [], this.dish, this.sizes = const []});

  factory FoodCostWeeks.fromJson(Map<String, dynamic> json) => FoodCostWeeks(
    weeks: [for (final week in _rows(json['weeks'] as List)) DishesReport.fromJson(week, week: true)],
    dish: json['dish'] is String ? json['dish'] as String : null,
    sizes: [
      for (final size in _rows(json['sizes']))
        if (size['variant'] case final String variant when variant.isNotEmpty)
          (variant: variant, name: _s(size['name'], variant)),
    ],
  );

  /// The newest first: the first ends the day before today.
  final List<DishesReport> weeks;

  /// The code of the dish these weeks were read for, as the hub says it back; null where it read them for
  /// no dish.
  final String? dish;

  /// The sizes of that dish its weeks tell apart, in the hub's order, each with its code on the menu and
  /// its name: every week's row of the dish has a row of each ([DishSold.sizes], found by
  /// [SoldRow.variant]). Empty for a dish of one size, for no dish, and from a hub older than each size
  /// week after week.
  final List<({String variant, String name})> sizes;

  /// Whether the dish has sizes to pick between: more than one.
  bool get tellsSizes => sizes.length > 1;
}

/// The days of a span and what all their dishes come to.
class DishesSpan {
  const DishesSpan({
    required this.first,
    required this.last,
    this.running = false,
    this.count = 0,
    this.amount = '0.00',
    this.cost,
  });

  factory DishesSpan.fromJson(Map<String, dynamic> json) => DishesSpan(
    first: DateTime.tryParse(_s(json['first'])) ?? DateTime(2000),
    last: DateTime.tryParse(_s(json['last'])) ?? DateTime(2000),
    running: json['running'] == true,
    count: _i(json['count']),
    amount: _s(json['amount'], '0.00'),
    cost: FoodCost.of(json),
  );

  final DateTime first;
  final DateTime last;
  final bool running;

  /// How many dishes were sold, and for how much before comps and discounts: Sales' "Dishes sold".
  final int count;
  final String amount;

  /// What those dishes cost to make, as far as it is known; null where it is known for none.
  final FoodCost? cost;

  int get dayCount => calendarDays(first, last);
}

class DishesReport {
  const DishesReport({
    required this.span,
    required this.before,
    this.dishes = const [],
    this.categories = const [],
    this.maxDays = 92,
    this.nowMs = 0,
    this.aimPercent,
  });

  /// [week]: one of the food cost's weeks, which lists its dishes only where one dish's weeks were asked for.
  factory DishesReport.fromJson(Map<String, dynamic> json, {bool week = false}) => DishesReport(
    span: DishesSpan.fromJson((json['span'] as Map).cast<String, dynamic>()),
    before: DishesSpan.fromJson((json['before'] as Map?)?.cast<String, dynamic>() ?? const {}),
    dishes: [for (final row in _rows(week ? json['dishes'] : json['dishes'] as List)) DishSold.fromJson(row)],
    categories: [for (final row in _rows(json['categories'])) DishCategory.fromJson(row)],
    maxDays: json['max_days'] is num ? (json['max_days'] as num).toInt() : 92,
    nowMs: _i(json['now_ms']),
    aimPercent: _aim(json['aim_percent']),
  );

  final DishesSpan span;

  /// As many days, whole weeks earlier.
  final DishesSpan before;

  /// Every dish sold in either, and every dish on the menu that sold none.
  final List<DishSold> dishes;

  /// The same by menu and category, in the order of the menu.
  final List<DishCategory> categories;
  final int maxDays;
  final int nowMs;

  /// The food cost the location aims for, whole percent of the price (docs/food-cost-aim.md); null while
  /// none is set and from a hub older than it. The hub held each dish against it ([SoldRow.over]), or
  /// against its category's own where the category has one ([DishCategory.aimPercent]), or against the
  /// dish's own where the dish has one ([DishSold.aimOwn]).
  final int? aimPercent;

  /// Whether some category aims for a food cost of its own.
  bool get categoryAims => categories.any((category) => category.aimPercent != null);

  /// Whether some dish aims for a food cost of its own.
  bool get dishAims => dishes.any((dish) => dish.aimOwn != null);

  /// Whether some category or some dish aims for a food cost of its own: there is then no one number for
  /// the whole list.
  bool get ownAims => categoryAims || dishAims;

  /// Whether the hub held any dish against a food cost: the location's, a category's own or a dish's own.
  bool get aims => aimPercent != null || ownAims;

  /// The one food cost every dish of [category] was held to, or of the whole list for null; null where
  /// there is none, for the whole list where the categories and the dishes do not all go by one, and for a
  /// category one of whose dishes goes by its own.
  int? aimOf(DishCategory? category) {
    if (category == null) return ownAims ? null : aimPercent;
    final own = dishes.any(
      (dish) => dish.aimOwn != null && dish.menu == category.menu && dish.category == category.code,
    );
    return own ? null : category.aimPercent ?? aimPercent;
  }

  /// Whether the hub held any category's dishes together against a food cost ([DishCategory.whole]).
  bool get holdsWholes => categories.any((category) => category.whole != null);

  /// How many categories are, as a whole, over the food cost they are held to.
  int get wholesOver => categories.where((category) => category.whole?.over ?? false).length;

  /// Whether the hub held any category without a dish that aims for its own ([DishCategory.apart]).
  bool get leavesOut => categories.any((category) => category.apart > 0);

  /// Whether any category names the dishes that put it over its number ([CategoryWhole.from]).
  bool get namesOver => categories.any((category) => category.whole?.from.isNotEmpty ?? false);

  /// The categories by their food cost as a whole: the ones the hub held, in the places it gave them (the
  /// furthest over its number first), and after them the ones it held to nothing, as the menu lists them.
  List<DishCategory> get byFoodCost => [
    ...categories.where((category) => category.whole != null).toList()
      ..sort((a, b) => a.whole!.place.compareTo(b.whole!.place)),
    ...categories.where((category) => category.whole == null),
  ];

  /// Dishes the menu shows that nobody ordered in the span.
  int get unsold => dishes.where((dish) => dish.onMenu && dish.count == 0).length;

  /// Whether the hub put any dish into one of the four: only then can the list stand in them.
  bool get sorts => dishes.any((dish) => dish.advice != null);

  /// The category a dish stands in, for the lines it was held against; null where the report has none.
  DishCategory? categoryOf(DishSold dish) {
    for (final category in categories) {
      if (category.menu == dish.menu && category.code == dish.category) return category;
    }
    return null;
  }
}

/// Some dishes under one heading of "Push or fix": one of the four, or ([advice] null) the dishes in none.
class DishGroup {
  const DishGroup(this.advice, this.dishes);

  final DishAdvice? advice;
  final List<DishSold> dishes;

  /// What tells the heading apart: the hub's word, or "none".
  String get id => advice?.word ?? 'none';
  String get heading => advice?.heading ?? 'Not sorted';
  String get means => advice?.means ?? 'no cost typed, or nothing to hold the dish against';
}

/// [dishes] under the four headings, in the order keep, raise the price, promote, rethink, and after them
/// the dishes in none; each heading's dishes in the order they came in, and no heading with no dish.
List<DishGroup> groupedDishes(Iterable<DishSold> dishes) => [
  for (final advice in <DishAdvice?>[...DishAdvice.values, null])
    DishGroup(advice, [
      for (final dish in dishes)
        if (dish.advice == advice) dish,
    ]),
].where((group) => group.dishes.isNotEmpty).toList();

/// The orders the list can stand in.
enum DishSort {
  most('Most sold', byMoney: false, worstFirst: false),
  least('Least sold', byMoney: false, worstFirst: true),
  mostMoney('Most money', byMoney: true, worstFirst: false),
  leastMoney('Least money', byMoney: true, worstFirst: true),
  mostLeft('Leaves most', byMoney: true, worstFirst: false, afterCost: true),
  leastLeft('Leaves least', byMoney: true, worstFirst: true, afterCost: true);

  const DishSort(this.words, {required this.byMoney, required this.worstFirst, this.afterCost = false});

  final String words;

  /// Ranked by what they were sold for, not by how many.
  final bool byMoney;
  final bool worstFirst;

  /// Ranked by what they leave after their cost (docs/cost-per-dish.md): the dishes a cost is known for,
  /// and after them, either way round, the ones it is not known for.
  final bool afterCost;
}

/// What the list is measured by.
enum DishMeasure { count, money, left }

/// [dishes] in the order [sort] asks: by how many, by the money or by what they leave after their cost, best
/// or worst first, the other figures telling equals apart and then the name. Worst first lists what the menu
/// still shows before what it no longer has: a dish taken off the menu sold none because it could not.
List<DishSold> sortedDishes(Iterable<DishSold> dishes, DishSort sort) {
  int byName(DishSold a, DishSold b) => a.name.toLowerCase().compareTo(b.name.toLowerCase());
  int compare(DishSold a, DishSold b) {
    if (sort.afterCost) {
      // what is not known is not the worst: it comes after everything that is, best first or worst first
      final known = a.cost, other = b.cost;
      if ((known == null) != (other == null)) return known == null ? 1 : -1;
      if (known != null && other != null) {
        final left = known.leftMoney.compareTo(other.leftMoney);
        if (left != 0) return sort.worstFirst ? left : -left;
      }
    }
    final count = a.count.compareTo(b.count), money = a.money.compareTo(b.money);
    final first = sort.byMoney ? money : count, second = sort.byMoney ? count : money;
    final order = first != 0 ? first : second;
    if (order != 0) return sort.worstFirst ? order : -order;
    if (sort.worstFirst && a.onMenu != b.onMenu) return a.onMenu ? -1 : 1;
    return byName(a, b);
  }

  return dishes.toList()..sort(compare);
}

/// The dishes whose name has every word of [words], whatever the case and the order.
List<DishSold> dishesNamed(Iterable<DishSold> dishes, String words) {
  final wanted = words.toLowerCase().split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();
  if (wanted.isEmpty) return dishes.toList();
  return [
    for (final dish in dishes)
      if (wanted.every(dish.name.toLowerCase().contains)) dish,
  ];
}
