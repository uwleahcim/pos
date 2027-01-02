/// Splitting a check: one table, several checks. The dishes stay on the one order; the order says how the
/// table pays (`split`) and a dish can be put on other checks than that gives it (the line's `checks`). The
/// hub reckons what each check comes to (pos.orders.split). Here: which dish is on which check, worked out
/// the hub's way so a tap shows at once, and the operations each gesture on the split screen sends.
library;

import 'api.dart';
import 'bags.dart';
import 'menu.dart';
import 'money.dart';
import 'takeout.dart' show ToPay;

/// An operation to append to the order: its kind and its data.
typedef SplitOp = (String, Map<String, dynamic>);

/// Which checks a table has, by number, and which of them each live dish is on (several: shared between
/// them in equal parts). Empty while the table is not split by its dishes.
class Placed {
  const Placed(this.numbers, this.on);

  static const none = Placed([], {});

  final List<int> numbers;
  final Map<String, List<int>> on;

  /// Two checks or more: a table with every dish on one check is not split, whatever was asked.
  bool get isSplit => numbers.length > 1;

  /// The number a new check takes: the one after the highest, or the lowest one free once the numbers run out.
  int get next {
    final top = numbers.isEmpty ? 1 : numbers.last;
    if (top < maxChecks) return top + 1;
    for (var n = 1; n <= maxChecks; n++) {
      if (!numbers.contains(n)) return n;
    }
    return maxChecks;
  }
}

/// How the order says its table pays.
SplitMode splitOf(Order order) => SplitMode.of(order.fields['split']);

/// The hub's rule (`placed` in pos.orders.split): a dish put on checks by hand is on those; otherwise by
/// seat it is on its seat's check and a dish for the table is shared by every check, and by hand it is on
/// check 1.
Placed placedOn(Order order) {
  final mode = splitOf(order);
  if (!mode.byDishes) return Placed.none;
  final own = <String, List<int>?>{};
  for (final line in order.activeLines) {
    final seat = line.seat;
    own[line.lineId] =
        line.checks ??
        (mode.by == 'dish'
            ? const [1]
            : seat != null && seat >= 1 && seat <= maxChecks
            ? [seat]
            : null);
  }
  final numbers = <int>{for (final on in own.values) ...?on}.toList()..sort();
  if (numbers.isEmpty) return Placed.none;
  return Placed(numbers, {for (final MapEntry(:key, :value) in own.entries) key: value ?? numbers});
}

/// How many checks the table pays on as it stands on this screen: the parts of an even split, the checks its
/// dishes are on, or one.
int checksOf(Order order) {
  final mode = splitOf(order);
  if (mode.isEven) return mode.ways;
  final placed = placedOn(order);
  return placed.isSplit ? placed.numbers.length : 1;
}

/// What each of a split table's checks has paid and still owes, by the [payments] this screen knows of: the
/// ones taken here count at the tap. The hub's rule (`_paid` in pos.orders.split), held to the same examples
/// (golden.json): a payment that names a check is that check's, up to what it comes to. What is over there,
/// and one that names none or a check no longer there, goes to the checks in order, each up to what it still
/// owes. So what they owe adds up to what the table owes. More than the whole table comes to stays with the
/// check it was paid on, or with the first.
List<CheckPart> paidParts(List<CheckPart> parts, List<Payment> payments) {
  if (parts.isEmpty) return parts;
  final at = {for (final (i, part) in parts.indexed) part.number: i};
  final owed = [for (final part in parts) cents(part.total)];
  final paid = [for (final _ in parts) 0];
  final left = [for (final payment in payments) cents(payment.amount)];
  void put(int payment, int check) {
    final take = left[payment] < owed[check] ? left[payment] : owed[check];
    paid[check] += take;
    owed[check] -= take;
    left[payment] -= take;
  }

  for (final (i, payment) in payments.indexed) {
    if (at[payment.check] case final own?) put(i, own); // each check's own money first
  }
  for (final (i, payment) in payments.indexed) {
    for (final check in at.values) {
      put(i, check);
    }
    paid[at[payment.check] ?? 0] += left[i];
  }
  return [for (final (i, part) in parts.indexed) part.withPaid(paid: money(paid[i]), due: money(owed[i]))];
}

/// What check [number] comes to, once the hub has reckoned the same dishes on it as this screen shows
/// ([placed]); null until then.
CheckPart? reckoned(Check? check, Placed placed, int number) {
  final part = check?.part(number);
  if (check == null || part == null || check.estimated) return null;
  final mine = {
    for (final MapEntry(key: id, value: on) in placed.on.entries)
      if (on.contains(number)) id: on.where((n) => n != number).join(','),
  };
  final hubs = {for (final line in part.lines) line.lineId: line.shared.join(',')};
  if (mine.length != hubs.length || mine.entries.any((e) => hubs[e.key] != e.value)) return null;
  return part;
}

/// The checks of a split table as they stand on this screen: what each comes to, has paid and still owes.
/// Empty for a table on one check, and for the moment until the hub has reckoned a dish that was rung in or
/// changed checks. The parts of an even split are one sum on both sides, so they need no hub.
List<CheckPart> partsNow(Check? check, Order order) {
  if (check == null) return const [];
  final mode = splitOf(order);
  if (mode.isEven) {
    return paidParts([
      for (final (i, part) in equalParts(cents(check.total), mode.ways).indexed)
        CheckPart(number: i + 1, total: money(part)),
    ], order.payments);
  }
  final placed = placedOn(order);
  if (!placed.isSplit) return const [];
  final parts = [for (final number in placed.numbers) ?reckoned(check, placed, number)];
  return parts.length == placed.numbers.length ? paidParts(parts, order.payments) : const [];
}

/// Whether the order is paid a check a bag (docs/bags.md): a to-go order in bags, split the way By bag splits
/// it, where a dish's seat is its bag.
bool paidByBag(Order order) => takesBags(order) && splitOf(order).by == 'seat' && placedOn(order).isSplit;

/// What check [number] of a split table is called. The check of a bag goes by the bag, with what that is
/// called: "Bag 2 · Office". A part of an even split is "Part 2", and any other check its number, one made by
/// hand beside the bags' among them.
String partName(Order order, int number) => splitOf(order).isEven
    ? 'Part $number'
    : paidByBag(order) && number <= bagsOn(order)
    ? bagLabel(number, bagNamesOf(order.fields))
    : 'Check $number';

/// What the checks are checks of, in a sentence: the table, the tab, or a to-go order.
String wholeName(Order order) => order.isTakeout
    ? 'order'
    : order.isTab
    ? 'tab'
    : 'table';

/// The checks of a split table that still owe something, as the box that takes the money lists them.
List<ToPay> checksOwing(Check? check, Order order) => [
  for (final part in partsNow(check, order))
    if (cents(part.due) > 0) (check: part.number, name: partName(order, part.number), due: part.due),
];

/// [amount] cents in [n] equal parts that add up to it, the odd cents on the first parts: the hub's `parts`.
List<int> equalParts(int amount, int n) => [for (var i = 0; i < n; i++) amount ~/ n + (i < amount % n ? 1 : 0)];

/// What a dish worth [total] comes to on check [number] when it is on the checks [on].
String partOf(String total, List<int> on, int number) {
  final at = on.indexOf(number);
  return at < 0 ? '0.00' : money(equalParts(cents(total), on.length)[at]);
}

/// Every dish goes back to where the split places it: what was put by hand is forgotten, [except] for these.
List<SplitOp> _forget(Order order, {Set<String> except = const {}}) => [
  for (final line in order.activeLines)
    if (line.checks != null && !except.contains(line.lineId)) ('set_line', {'line_id': line.lineId, 'checks': null}),
];

/// A check for each seat, in one tap: the seats place the dishes, and whatever was moved by hand before
/// starts over.
List<SplitOp> bySeatOps(Order order) => [
  ..._forget(order),
  (
    'set_field',
    {
      'split': {'by': 'seat'},
    },
  ),
];

/// The total in [ways] equal parts; the dishes stay together.
List<SplitOp> evenOps(Order order, int ways) => [
  ..._forget(order),
  (
    'set_field',
    {
      'split': {'by': 'even', 'ways': ways.clamp(2, maxChecks)},
    },
  ),
];

/// One check again.
List<SplitOp> oneCheckOps(Order order) => [
  ..._forget(order),
  ('set_field', {'split': null}),
];

/// Puts [lines] on [checks]: one number moves them there, several share each of them between those checks.
/// On a table not split by its dishes yet this starts the split by hand, everything else on check 1.
List<SplitOp> putOps(Order order, Iterable<Line> lines, List<int> checks) {
  final on = checkNumbers(checks);
  if (on == null) return const [];
  final moved = {for (final line in lines) line.lineId};
  return [
    if (!splitOf(order).byDishes) ...[
      ..._forget(order, except: moved),
      (
        'set_field',
        {
          'split': {'by': 'dish'},
        },
      ),
    ],
    for (final id in moved) ('set_line', {'line_id': id, 'checks': on}),
  ];
}
