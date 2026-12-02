import 'money.dart';

/// The food cost the location aims for (docs/food-cost-aim.md): the percent of its price a dish may cost to
/// make. One whole number for the whole location, kept by the hub; none until a manager types one, and
/// until then nothing is held against anything. A category may aim for one of its own (the bar and the
/// sushi do not cost what the kitchen does), and its dishes then go by that. No ordering screen is told.

/// The least and the most the hub takes.
const aimLeast = 1, aimMost = 99;

/// A whole percent the hub would take, or null: anything else reads as none, so a screen never holds a
/// dish against a figure nobody could have typed.
int? _percent(Object? said) =>
    // (first within the range, which nothing without end and nothing that is no number is)
    said is num && said >= aimLeast && said <= aimMost && said == said.truncate() ? said.toInt() : null;

class FoodCostAim {
  const FoodCostAim([this.percent, this.categories = const {}, this.keepsCategories = true]);

  /// What the hub answers.
  factory FoodCostAim.fromJson(Map<String, dynamic> json) {
    final said = json['categories'];
    return FoodCostAim(_percent(json['aim_percent']), {
      if (said is Map)
        for (final MapEntry(:key, :value) in said.entries)
          if (key is String && _percent(value) != null) key: _percent(value)!,
    }, said is Map);
  }

  /// Whole percent of the price; null while none is set.
  final int? percent;

  /// The categories that aim for a food cost of their own, by code, each a whole percent.
  final Map<String, int> categories;

  /// The hub keeps a food cost for a category. One from before it answers with the location's alone, and
  /// is then asked to keep none.
  final bool keepsCategories;

  /// Nothing is held against anything: neither the location nor any category aims for a food cost.
  bool get none => percent == null && categories.isEmpty;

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

  /// What is sent to the hub: the location's alone ([withCategories] false, as the box for it saves: the hub
  /// then keeps what the categories have), or with every category that has its own.
  Map<String, dynamic> toJson({bool withCategories = false}) => {
    'aim_percent': percent,
    if (withCategories) 'categories': categories,
  };

  /// The line under the row of Location settings.
  String get summary => percent == null
      ? 'None set. Type the percent of its price a dish may cost you, and what is over it is marked'
      : 'A dish may cost you $percent% of its price. The menu editor and Dishes sold mark what is over it';

  /// The line under the row for the categories.
  String get categoriesSummary {
    final rest = percent == null ? 'The others are held against nothing' : 'The others go by your $percent%';
    return switch (categories.length) {
      0 =>
        percent == null
            ? 'None has its own. Give the bar or the sushi a percent of its own'
            : 'Every category goes by your $percent%. Give the bar or the sushi its own',
      1 => '1 category aims for its own. $rest',
      final n => '$n categories aim for their own. $rest',
    };
  }

  @override
  bool operator ==(Object other) =>
      other is FoodCostAim &&
      other.percent == percent &&
      other.keepsCategories == keepsCategories &&
      other.categories.length == categories.length &&
      categories.entries.every((own) => other.categories[own.key] == own.value);

  @override
  int get hashCode => Object.hash(
    percent,
    keepsCategories,
    Object.hashAllUnordered(categories.entries.map((e) => Object.hash(e.key, e.value))),
  );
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
