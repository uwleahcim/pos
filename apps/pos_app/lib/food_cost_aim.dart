import 'money.dart';

/// The food cost the location aims for (docs/food-cost-aim.md): the percent of its price a dish may cost to
/// make. One whole number for the whole location, kept by the hub; none until a manager types one, and
/// until then nothing is held against anything. A category may aim for one of its own (the bar and the
/// sushi do not cost what the kitchen does), and its dishes then go by that. One dish may aim for its own
/// too (a dish kept cheap on purpose, one that must earn more), and it and its sizes then go by that, before
/// its category's. No ordering screen is told.

/// The least and the most the hub takes.
const aimLeast = 1, aimMost = 99;

/// A whole percent the hub would take, or null: anything else reads as none, so a screen never holds a
/// dish against a figure nobody could have typed.
int? _percent(Object? said) =>
    // (first within the range, which nothing without end and nothing that is no number is)
    said is num && said >= aimLeast && said <= aimMost && said == said.truncate() ? said.toInt() : null;

class FoodCostAim {
  const FoodCostAim([
    this.percent,
    this.categories = const {},
    this.keepsCategories = true,
    this.dishes = const {},
    this.keepsDishes = true,
  ]);

  /// What the hub answers.
  factory FoodCostAim.fromJson(Map<String, dynamic> json) {
    final categories = json['categories'], dishes = json['dishes'];
    return FoodCostAim(_percent(json['aim_percent']), _own(categories), categories is Map, _own(dishes), dishes is Map);
  }

  /// The percents of their own as the hub says them, by code; what is no whole percent is left out.
  static Map<String, int> _own(Object? said) => {
    if (said is Map)
      for (final MapEntry(:key, :value) in said.entries)
        if (key is String && _percent(value) != null) key: _percent(value)!,
  };

  /// Whole percent of the price; null while none is set.
  final int? percent;

  /// The categories that aim for a food cost of their own, by code, each a whole percent.
  final Map<String, int> categories;

  /// The hub keeps a food cost for a category. One from before it answers with the location's alone, and
  /// is then asked to keep none.
  final bool keepsCategories;

  /// The dishes that aim for a food cost of their own, by the dish's code, each a whole percent. A dish and
  /// its sizes go by it before anything its category says.
  final Map<String, int> dishes;

  /// The hub keeps a food cost for a dish. One from before it answers without, and is then sent none: no
  /// screen offers a box for a dish.
  final bool keepsDishes;

  /// Nothing is held against anything: neither the location nor any category nor any dish aims for a food
  /// cost.
  bool get none => percent == null && categories.isEmpty && dishes.isEmpty;

  /// What a dish of a category is held to: the category's own, else that of the nearest category above it
  /// that has one, else the location's; null where there is none. [chain] is the category's code and those
  /// of the categories above it, nearest first (`MenuCatalog.categoryChain`).
  int? of(Iterable<String> chain) {
    for (final code in chain) {
      if (categories[code] case final own?) return own;
    }
    return percent;
  }

  /// Whether that is a category's own, and not the location's.
  bool ownOf(Iterable<String> chain) => chain.any(categories.containsKey);

  /// What the dish with the code [dish] is held to, and its sizes with it: its own, else what its category
  /// is held to ([of]; [chain] is the dish's category and those above it, nearest first).
  int? ofDish(String dish, Iterable<String> chain) => dishes[dish] ?? of(chain);

  /// What is sent to the hub: the location's alone ([withCategories] false, as the box for it saves: the hub
  /// then keeps what the categories and the dishes have), or with every category and every dish that has
  /// its own. A hub that keeps none for a dish is sent none.
  Map<String, dynamic> toJson({bool withCategories = false}) => {
    'aim_percent': percent,
    if (withCategories) 'categories': categories,
    if (withCategories && keepsDishes) 'dishes': dishes,
  };

  /// The line under the row of Location settings.
  String get summary => percent == null
      ? 'None set. Type the percent of its price a dish may cost you, and what is over it is marked'
      : 'A dish may cost you $percent% of its price. The menu editor and Dishes sold mark what is over it';

  /// The line under the row for the categories: how many categories and how many dishes have their own.
  String get categoriesSummary {
    final rest = percent == null ? 'The others are held against nothing' : 'The others go by your $percent%';
    // (a hub that keeps none for a dish is not told to give one its own)
    final or = keepsDishes ? ', the sushi or one dish' : ' or the sushi';
    final own = [
      if (categories.isNotEmpty) categories.length == 1 ? '1 category' : '${categories.length} categories',
      if (dishes.isNotEmpty) dishes.length == 1 ? '1 dish' : '${dishes.length} dishes',
    ];
    return own.isEmpty
        ? percent == null
              ? 'None has its own. Give the bar$or a percent of its own'
              : 'Every category goes by your $percent%. Give the bar$or its own'
        : '${own.join(' and ')} ${categories.length + dishes.length == 1 ? 'aims for its own' : 'aim for their own'}. '
              '$rest';
  }

  @override
  bool operator ==(Object other) =>
      other is FoodCostAim &&
      other.percent == percent &&
      other.keepsCategories == keepsCategories &&
      other.keepsDishes == keepsDishes &&
      _same(other.categories, categories) &&
      _same(other.dishes, dishes);

  static bool _same(Map<String, int> one, Map<String, int> other) =>
      one.length == other.length && one.entries.every((own) => other[own.key] == own.value);

  static int _hash(Map<String, int> own) =>
      Object.hashAllUnordered(own.entries.map((e) => Object.hash(e.key, e.value)));

  @override
  int get hashCode => Object.hash(percent, keepsCategories, keepsDishes, _hash(categories), _hash(dishes));
}

/// What stands in the box is no percent the hub would take.
const notAnAim = Object();

/// What is typed in the box, read: null for an empty box (no aim), the whole percent, or [notAnAim].
Object? aimTyped(String typed) {
  final text = typed.trim();
  if (text.isEmpty) return null;
  if (!RegExp(r'^\d{1,2}$').hasMatch(text)) return notAnAim;
  final percent = int.parse(text);
  return percent >= aimLeast && percent <= aimMost ? percent : notAnAim;
}

/// What is said of a size or a dish over the aim: the price that would meet it. [price] in cents.
String meetsWords(int price, int aim) => '\$${money(price)} would meet your $aim%';

/// The longest [meetsWords] can say of what sells for [price] cents while its cost is typed, for the room
/// kept from the start: a cost of the whole price is the most one types before the line says it costs more
/// than it sells for, and that asks the highest price. Every digit as wide as the widest.
String longestMeetsWords(int price, int aim) => meetsWords(aimPrice(price, aim), aim).replaceAll(RegExp(r'\d'), '0');
