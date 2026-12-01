import 'money.dart';

/// The food cost the location aims for (docs/food-cost-aim.md): the percent of its price a dish may cost to
/// make. One whole number for the whole location, kept by the hub; none until a manager types one, and
/// until then nothing is held against anything. No ordering screen is told it.

/// The least and the most the hub takes.
const aimLeast = 1, aimMost = 99;

class FoodCostAim {
  const FoodCostAim([this.percent]);

  /// What the hub answers. Anything that is no whole percent it would take reads as none, so a screen never
  /// holds a dish against a figure nobody could have typed.
  factory FoodCostAim.fromJson(Map<String, dynamic> json) {
    final said = json['aim_percent'];
    return FoodCostAim(
      // (first within the range, which nothing without end and nothing that is no number is)
      said is num && said >= aimLeast && said <= aimMost && said == said.truncate() ? said.toInt() : null,
    );
  }

  /// Whole percent of the price; null while none is set.
  final int? percent;

  Map<String, dynamic> toJson() => {'aim_percent': percent};

  /// The line under the row of Location settings.
  String get summary => percent == null
      ? 'None set. Type the percent of its price a dish may cost you, and what is over it is marked'
      : 'A dish may cost you $percent% of its price. The menu editor and Dishes sold mark what is over it';

  @override
  bool operator ==(Object other) => other is FoodCostAim && other.percent == percent;

  @override
  int get hashCode => percent.hashCode;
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
