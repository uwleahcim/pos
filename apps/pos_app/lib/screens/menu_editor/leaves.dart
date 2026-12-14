part of '../menu_editor.dart';

/// What a size leaves after what it costs to make, for the line beside its cost: "Leaves $20.85 · food cost
/// 16.4%", or that it costs more than its price; nothing while no cost is typed. A dish whose price is typed
/// when it is rung ([asks]) has no price to take it from here. Reckoned in whole cents, the percentage to a
/// tenth with a half going up, as the hub's reports say it.
const leavesOfAPriceTyped = 'What it leaves is reckoned from the price typed when it is rung.';

String leavesWords(Map<String, dynamic> variant, {bool asks = false}) {
  final said = variant['cost'];
  if (said == null || m.Dec.tryParse('$said') == null) return '';
  if (asks) return leavesOfAPriceTyped;
  // (amounts in whole cents through lib/money.dart, never a double)
  final cost = m.cents('$said'), price = m.cents('${variant['base_price'] ?? ''}');
  final tenths = m.foodCostTenths(cost, price);
  final percent = tenths == null ? '' : ' · food cost ${tenths ~/ 10}.${tenths % 10}%';
  final dollars = '\$${m.money((price - cost).abs())}';
  return price < cost ? 'Costs $dollars more than its price$percent' : 'Leaves $dollars$percent';
}

/// What is said more of a size whose food cost is over the one the location aims for ([aim], whole percent;
/// docs/food-cost-aim.md): the price that would meet it, "$15.00 would meet your 30%". Nothing where no aim
/// is set, no cost is typed, the size is within the aim, or its price is typed when it is rung ([asks]):
/// there is no price here to hold the cost against. Held to the food cost as [leavesWords] says it, so that
/// nothing reading "food cost 30.0%" is said to be over 30.
String meetsAimWords(Map<String, dynamic> variant, int? aim, {bool asks = false}) {
  final said = variant['cost'];
  if (aim == null || asks || said == null || m.Dec.tryParse('$said') == null) return '';
  final cost = m.cents('$said'), price = m.cents('${variant['base_price'] ?? ''}');
  return m.overAim(cost, price, aim) ? meetsWords(m.aimPrice(cost, aim), aim) : '';
}

/// The longest the line beside a size's cost can come to say while the location aims for a food cost and a
/// cost up to the size's price is typed: what it leaves, its food cost and the price that would meet the
/// aim, every digit as wide as the widest. The costs page keeps the room this takes from the start.
String longestLeavesWords(Map<String, dynamic> variant, int aim) {
  final price = m.cents('${variant['base_price'] ?? ''}');
  final leaves = 'Leaves \$${m.money(price)} · food cost 100.0% · '.replaceAll(RegExp(r'\d'), '0');
  return '$leaves${longestMeetsWords(price, aim)}';
}

/// The line under a price box of a price that waits for its day (docs/prices-ahead.md, "What waits, where
/// a price is typed"): "$10.95 waits for Fri, Jan 1, 2027", in the colour of what is counted and a little
/// heavier, as the page of every price says it beside a box. It is whole however narrow the page: it takes
/// the lines it needs.
Text waitsLine(BuildContext context, WaitingFor waits, {Key? key}) {
  final theme = Theme.of(context);
  return Text(
    waitsWords(waits, DateTime.now()),
    key: key,
    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w600),
  );
}

/// The line beside a cost box: what the size leaves ([leaves]) and, after it in amber, what would meet the
/// food cost aimed for ([meets]; nothing where the size is within it, and the line is then as it always was).
Text leavesLine(
  BuildContext context,
  String leaves,
  String meets, {
  Key? key,
  TextStyle? style,
  TextOverflow? overflow,
}) => meets.isEmpty
    ? Text(leaves, key: key, style: style, overflow: overflow)
    : Text.rich(
        TextSpan(
          children: [
            TextSpan(text: '$leaves · '),
            TextSpan(
              text: meets,
              style: TextStyle(color: markedInk(context), fontWeight: FontWeight.w600),
            ),
          ],
        ),
        key: key,
        style: style,
        overflow: overflow,
      );
