/// The bags of a to-go order (docs/bags.md): one order that leaves in several bags, each dish rung into its
/// bag the way a table's dish is rung in on a seat, and a bag named when somebody wants ("Mom", "Office").
///
/// A to-go order has no seats, so a dish's `seat` is its bag there: `seat: 2` is "Bag 2". What a bag is
/// called is the order's `bag_names`, `{"1": "Mom"}`, for whichever bags were given a name. It stays one
/// order, with one number, one total and one payment; the hub's tickets say which dish goes in which bag.
library;

import 'api.dart';
import 'check_order.dart';

/// The most bags one order leaves in, as the hub has it.
const bagsMost = 20;

/// How long a bag's name may be, as the hub has it: a chip on a phone, and a bar of the ticket.
const bagNameMax = 20;

/// The order field that says what the bags are called.
const bagNamesField = 'bag_names';

/// The bag a to-go order's dish goes in, by number; null for a dish in no bag. Only for the lines of a
/// to-go order: a table's dish is on a seat there.
int? bagOf(Line line) {
  final bag = line.seat;
  return bag != null && bag >= 1 && bag <= bagsMost ? bag : null;
}

/// What the order's bags are called, by number, for the ones that were given a name. Read the way the hub
/// reads it: a name is one line of at most [bagNameMax] letters, and anything unreadable is no names at all.
Map<int, String> bagNamesOf(Map<String, dynamic> fields) {
  final said = fields[bagNamesField];
  if (said is! Map) return const {};
  final names = <int, String>{};
  for (final entry in said.entries) {
    final bag = int.tryParse('${entry.key}') ?? 0;
    if (bag < 1 || bag > bagsMost) return const {};
    final value = entry.value;
    if (value == null) continue;
    if (value is! String) return const {};
    final name = value.trim().split(RegExp(r'\s+')).join(' ');
    if (name.length > bagNameMax) return const {};
    if (name.isNotEmpty) names[bag] = name;
  }
  return names;
}

/// The names as the order field keeps them: by number in words, lowest first; null for none, which takes
/// the field off.
Map<String, String>? bagNamesToField(Map<int, String> names) {
  final bags = names.keys.toList()..sort();
  return bags.isEmpty ? null : {for (final bag in bags) '$bag': names[bag]!};
}

/// Whether the order's dishes can be put in bags: a to-go order, as the hub tells one (anything not eaten
/// in). A table's dish and a bar tab's are on a seat.
bool takesBags(Order order) => order.isTakeout && (order.fields['order_type'] ?? 'dine_in') != 'dine_in';

/// How many bags a to-go order has: the highest bag that holds a dish still on the order or was given a
/// name. None for an order nobody put in bags, and for a table's check, whose dishes are on seats.
int bagsOn(Order order) {
  if (!takesBags(order)) return 0;
  var bags = 0;
  for (final line in order.activeLines) {
    final bag = bagOf(line);
    if (bag != null && bag > bags) bags = bag;
  }
  for (final bag in bagNamesOf(order.fields).keys) {
    if (bag > bags) bags = bag;
  }
  return bags;
}

/// The highest bag that holds a dish still on the order: how many bags the food was rung into, which is
/// how many labels say each bag's name (docs/bag-labels.md). None for an order in no bags.
int bagsPacked(Order order) {
  if (!takesBags(order)) return 0;
  var bags = 0;
  for (final line in order.activeLines) {
    final bag = bagOf(line);
    if (bag != null && bag > bags) bags = bag;
  }
  return bags;
}

/// How many dishes of the order go in [bag], a line of two as two.
int dishesIn(Order order, int bag) => order.activeLines.where((l) => bagOf(l) == bag).fold(0, (n, l) => n + l.qty);

/// A bag as a screen says it: "Bag 2", "Bag 2 · Office".
String bagLabel(int bag, Map<int, String> names) {
  final name = names[bag];
  return name == null ? 'Bag $bag' : 'Bag $bag · $name';
}

/// What stands over the dishes of an order in bags that are in none: whoever packs puts them where they fit.
const anyBag = 'Any bag';

/// The rows of a to-go order's check when it leaves in bags: a header for each of its [bags], empty or not,
/// so a dish can be dragged into any of them, and the dishes under each by rank; then, only when there are
/// some, the dishes in no bag under "Any bag". A header is a [CourseRow] whose [CourseRow.bag] says which
/// bag (0: none), so the check lists, drags and drops them as it does courses.
List<CheckRow> bagRows(Order order, {required int bags, Map<int, String> names = const {}}) {
  final shown = order.shownLines
    ..sort((a, b) {
      final byRank = a.rank.compareTo(b.rank);
      return byRank != 0 ? byRank : a.lineId.compareTo(b.lineId);
    });
  final rows = <CheckRow>[];
  void group(int bag) {
    final lines = [
      for (final line in shown)
        if ((bagOf(line) ?? 0) == bag) line,
    ];
    if (bag == 0 && lines.isEmpty) return;
    final id = bag == 0 ? '' : '$bag';
    final state = courseState(lines);
    final sent = sentOf(lines);
    rows.add(CourseRow(id: id, name: bag == 0 ? anyBag : bagLabel(bag, names), state: state, sentMs: sent, bag: bag));
    rows.addAll([
      for (final line in lines)
        LineRow(
          line,
          course: id,
          courseState: state,
          sentMs: line.isActive && sentApart(line.sentMs, sent) ? line.sentMs : null,
        ),
    ]);
  }

  for (var bag = 1; bag <= bags; bag++) {
    group(bag);
  }
  group(0);
  return rows;
}
