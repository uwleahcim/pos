import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../menu_admin.dart';
import '../money.dart';
import 'compact.dart';
import 'menu_costs.dart';
import 'menu_editor.dart' show asksPrice, optionName;

/// Prices raised by a percent (docs/prices-page.md, "Every price raised by a percent"). The page of every
/// price has a button for it; the box here takes the percent, how to round and which category, says what
/// that comes to, and closes with what was asked. The page then writes the raised prices into its boxes,
/// where each can be typed over. Nothing is kept by it: the editor's Save keeps what the boxes hold.
///
/// A raise is reckoned from the price the menu has, never from a price a raise before it put in a box: 3%
/// asked twice is 3%, and 5% asked after 3% is 5%. A price somebody typed here is theirs and stays.
///
/// What the options add goes up with the prices only where somebody turns the box's switch on ("What
/// options add, too"), and only with every category: an option is shared by the dishes of several. It is
/// the same raise, reckoned the same way ([raiseOptionsPlan]), and the box says what it comes to in a
/// sentence of its own before anything is shown.

/// How a raised price is rounded: to the cent it comes to, to the nearest 25 cents, to the nearest dollar,
/// or to the nearest price with the cents it has now ($24.95 goes to $25.95).
enum RaiseRound { cent, quarter, dollar, same }

/// What each way of rounding is called on its button, and what the box says of the one picked.
const raiseRoundNames = {
  RaiseRound.cent: 'To the cent',
  RaiseRound.quarter: 'To 25¢',
  RaiseRound.dollar: 'To the dollar',
  RaiseRound.same: 'Keep the cents',
};
const raiseRoundSays = {
  RaiseRound.cent: 'Each price is raised and written to the cent.',
  RaiseRound.quarter: 'Each raised price goes to the nearest 25 cents.',
  RaiseRound.dollar: 'Each raised price goes to the nearest dollar.',
  RaiseRound.same: 'Each raised price goes to the nearest one that ends as it does now: .95 stays .95.',
};

/// A price of [price] cents raised by [percent] ("3", "2.5") and rounded: the percent of it added, to the
/// cent with a half going up, and that rounded as [round] says, a half going up again. Rounding never
/// takes a price under the one it has: such a price stays.
int raisedPrice(int price, String percent, RaiseRound round) {
  final raised = price + percentOf(price, percent);
  final rounded = switch (round) {
    RaiseRound.cent => raised,
    RaiseRound.quarter => nearest(raised, 25),
    RaiseRound.dollar => nearest(raised, 100),
    RaiseRound.same => nearest(raised - price % 100, 100) + price % 100,
  };
  return rounded < price ? price : rounded;
}

final _percent = RegExp(r'^\d{0,3}(\.\d{0,2})?$');

/// The percent somebody typed, less the spaces around it, or null for what is none: a number over 0 and up
/// to 100, with two places at the most.
String? raiseTyped(String text) {
  final typed = text.trim();
  if (!_percent.hasMatch(typed)) return null;
  final percent = Dec.tryParse(typed);
  return percent == null || percent.sign <= 0 || percent > Dec.whole(100) ? null : typed;
}

/// A price that goes up, to show what the raise does: the dish, its size, and the two prices. Of what an
/// option adds: its group where the dish is, and the option where the size is.
typedef RaiseLike = ({String dish, String size, String was, String now});

/// What a raise would do to the menu.
class RaisePlan {
  const RaisePlan({required this.prices, required this.up, required this.same, required this.typed, this.like});

  /// The price it gives each size it touches, by the size's id: the menu's price raised and rounded, which
  /// for some is the menu's price itself.
  final Map<String, String> prices;

  /// How many prices go up; how many round back to the price the menu has; and how many somebody typed
  /// here, which it leaves as typed.
  final int up;
  final int same;
  final int typed;

  /// The first price that goes up, in menu order; null where none does.
  final RaiseLike? like;

  int get all => up + same + typed;
}

/// What a raise of [percent] rounded as [round] would do: to every size the page of every price has a box
/// for, or to those of the one [category] (its code). A size that is new has no price in the menu and is
/// left out. A size whose price is neither the menu's nor what a raise before this one put there
/// ([raised], by id) was typed by somebody, and is left as typed.
RaisePlan raisePlan(
  MenuCatalog catalog,
  Iterable<CostCategory> categories, {
  required String percent,
  required RaiseRound round,
  String? category,
  Map<String, String> raised = const {},
}) {
  final prices = <String, String>{};
  var up = 0, same = 0, typed = 0;
  RaiseLike? like;
  for (final listed in categories) {
    if (category != null && listed.code != category) continue;
    for (final dish in listed.dishes) {
      if (asksPrice(dish.item)) continue;
      for (final size in dish.sizes) {
        final id = size['id'] as String;
        final was = catalog.saved('variant', id)?['base_price'] as String?;
        if (was == null) continue;
        final has = size['base_price'];
        if (has != was && has != raised[id]) {
          typed++;
          continue;
        }
        final now = money(raisedPrice(cents(was), percent, round));
        prices[id] = now;
        if (now == was) {
          same++;
          continue;
        }
        up++;
        like ??= (dish: nameOf(dish.item), size: nameOf(size), was: was, now: now);
      }
    }
  }
  return RaisePlan(prices: prices, up: up, same: same, typed: typed, like: like);
}

/// The options of [groups] (as the page of every price lists them) that add more than nothing in the menu:
/// those a raise can reach, each with its group and with what the menu has it add. One that adds nothing has
/// nothing to raise, and one that is new has no amount in the menu.
Iterable<({CostGroup group, Map<String, dynamic> option, String was})> _adding(
  MenuCatalog catalog,
  Iterable<CostGroup> groups,
) sync* {
  for (final group in groups) {
    for (final option in group.options) {
      final was = catalog.saved('option', option['id'] as String)?['price'] as String?;
      if (was != null && cents(was) > 0) yield (group: group, option: option, was: was);
    }
  }
}

/// How many options a raise can reach: none is why the box's switch cannot be turned.
int raisableOptions(MenuCatalog catalog, Iterable<CostGroup> groups) => _adding(catalog, groups).length;

/// What a raise of [percent] rounded as [round] would do to what the options of [groups] add, as
/// [raisePlan] says it of the sizes: each amount the menu has, raised and rounded, by the option's id. An
/// amount that is neither the menu's nor what a raise before this one put there ([raised]) was typed by
/// somebody, and is left as typed.
RaisePlan raiseOptionsPlan(
  MenuCatalog catalog,
  Iterable<CostGroup> groups, {
  required String percent,
  required RaiseRound round,
  Map<String, String> raised = const {},
}) {
  final prices = <String, String>{};
  var up = 0, same = 0, typed = 0;
  RaiseLike? like;
  for (final (:group, :option, :was) in _adding(catalog, groups)) {
    final id = option['id'] as String;
    final has = option['price'];
    if (has != was && has != raised[id]) {
      typed++;
      continue;
    }
    final now = money(raisedPrice(cents(was), percent, round));
    prices[id] = now;
    if (now == was) {
      same++;
      continue;
    }
    up++;
    like ??= (dish: nameOf(group.group), size: optionName(catalog, option), was: was, now: now);
  }
  return RaisePlan(prices: prices, up: up, same: same, typed: typed, like: like);
}

String _stay(int n) => n == 1 ? '1 stays as it is after rounding.' : '$n stay as they are after rounding.';
String _typed(int n) => '$n you typed yourself ${n == 1 ? 'stays' : 'stay'} as typed.';

/// What the box says a raise comes to: how many prices go up, one of them to see, and how many stay.
String raiseSays(RaisePlan plan) {
  final like = plan.like;
  final all = plan.all;
  return [
    if (like == null)
      'No price goes up: rounded, each is the price it has now.'
    else ...[
      '${plan.up} of $all ${all == 1 ? 'price' : 'prices'} ${plan.up == 1 ? 'goes' : 'go'} up, '
          'like ${like.dish}, ${like.size}: \$${like.was} becomes \$${like.now}.',
      if (plan.same > 0) _stay(plan.same),
    ],
    if (plan.typed > 0) _typed(plan.typed),
  ].join(' ');
}

/// What the box says a raise comes to for what the options add ([raiseOptionsPlan]), under what it says of
/// the prices: how many go up, one of them to see, and how many stay.
String raiseOptionsSays(RaisePlan plan) {
  final like = plan.like;
  return [
    if (like == null)
      _optionsNoneUp
    else ...[
      'What options add: ${plan.up} of ${plan.all} ${plan.up == 1 ? 'goes' : 'go'} up, '
          'like ${like.dish}, ${like.size}: \$${like.was} becomes \$${like.now}.',
      if (plan.same > 0) _stay(plan.same),
    ],
    if (plan.typed > 0) _typed(plan.typed),
  ].join(' ');
}

const _optionsNoneUp = 'What options add does not go up: rounded, each adds what it adds now.';

/// What it says of the options where the raise leaves them as they are (the switch is off, or one category
/// is picked): [standing] of them hold what a raise before this one put there, and go on holding it.
String raiseOptionsStay(int standing) => standing == 0
    ? 'What options add stays as it is.'
    : 'What options add stays as it is, $standing of them as the raise before left '
          '${standing == 1 ? 'it' : 'them'}.';

/// The longest sentences the box can come to say of the options for this menu, which it keeps room for
/// from the start: first what a raise comes to at its longest ([raiseOptionsSays], reckoned as
/// [longestRaiseSays] is, with the longer of the words one and several take: "goes", "stays"), then the
/// others.
List<String> longestRaiseOptionsSays(MenuCatalog catalog, Iterable<CostGroup> groups) {
  var n = 0;
  var name = '', price = '';
  for (final (:group, :option, :was) in _adding(catalog, groups)) {
    n++;
    final named = '${nameOf(group.group)}, ${optionName(catalog, option)}';
    if (named.length > name.length) name = named;
    if (was.length > price.length) price = was;
  }
  // (a menu with no option to raise says only that they stay)
  if (n == 0) return [raiseOptionsStay(0)];
  String wide(String words) => words.replaceAll(RegExp(r'\d'), '0');
  return [
    wide('What options add: $n of $n goes up, like ') +
        name +
        wide(
          ': \$$price becomes \$0$price. $n stay as they are after rounding. '
          '$n you typed yourself stays as typed.',
        ),
    wide(raiseOptionsStay(n < 2 ? 2 : n)),
    _optionsNoneUp,
  ];
}

/// The sentences whose room the box keeps for what it says of the options: the longest it can say
/// ([longestRaiseOptionsSays]), each with a line to spare. A sentence of fewer letters can break into a line
/// more than a longer one, where it has a long word the longer one has not (the name of an option), and a
/// line the room did not have would be cut off.
List<String> raiseOptionsRoom(MenuCatalog catalog, Iterable<CostGroup> groups) => [
  for (final words in longestRaiseOptionsSays(catalog, groups)) '$words\n',
];

/// What the switch says under its name: what it does, or why it cannot be turned.
const raiseOptionsCan = 'Each amount an option adds goes up by the same percent, rounded the same way.';
const raiseOptionsOneCategory = 'Only with every category: an option is shared by the dishes of several.';
const raiseOptionsNone = 'No option of the menu adds to a price.';

/// What it says before a percent is typed.
const raiseAsks = 'Type the percent to see what it comes to.';

/// The longest [raiseSays] can come to for this menu, which the box keeps room for from the start: every
/// count as long as the count of all the prices, the longest name of a dish and its size, and prices as
/// long as the menu's longest (a digit more for the raised one), every figure the digit that is widest in
/// most type.
String longestRaiseSays(Iterable<CostCategory> categories) {
  var n = 0;
  var name = '', price = '';
  for (final listed in categories) {
    for (final dish in listed.dishes) {
      if (asksPrice(dish.item)) continue;
      for (final size in dish.sizes) {
        n++;
        final named = '${nameOf(dish.item)}, ${nameOf(size)}';
        if (named.length > name.length) name = named;
        final costs = '${size['base_price']}';
        if (costs.length > price.length) price = costs;
      }
    }
  }
  return '$n of $n prices go up, like '.replaceAll(RegExp(r'\d'), '0') +
      name +
      ': \$$price becomes \$0$price. $n stay as they are after rounding. $n you typed yourself stay as typed.'
          .replaceAll(RegExp(r'\d'), '0');
}

/// What the box closes with: a raise to show in the page's boxes, or the raise that stands taken back.
sealed class RaiseAnswer {
  const RaiseAnswer();
}

class RaiseBy extends RaiseAnswer {
  /// [options] counts only where the raise is of every category: an option is shared by the dishes of
  /// several, so a raise of one category never takes the options with it, whatever is asked for here.
  const RaiseBy(this.percent, this.round, this.category, {bool options = false})
    : options = options && category == null;
  final String percent;
  final RaiseRound round;

  /// The code of the one category it is for; null for every category.
  final String? category;

  /// What the options add goes up too: never with one [category].
  final bool options;
}

class RaiseBack extends RaiseAnswer {
  const RaiseBack();
}

class RaisePricesDialog extends StatefulWidget {
  const RaisePricesDialog({
    super.key,
    required this.catalog,
    required this.categories,
    this.groups = const [],
    this.raised = const {},
    this.raisedOptions = const {},
  });

  /// The editor's own catalog, and the categories and option groups the page lists: read here, never
  /// changed.
  final MenuCatalog catalog;
  final List<CostCategory> categories;
  final List<CostGroup> groups;

  /// The prices a raise before this one put in the page's boxes, by size, and the amounts it put in the
  /// boxes of the options, by option: where there are any, the box offers to take that raise back.
  final Map<String, String> raised;
  final Map<String, String> raisedOptions;

  @override
  State<RaisePricesDialog> createState() => _RaisePricesDialogState();
}

class _RaisePricesDialogState extends State<RaisePricesDialog> {
  final _box = TextEditingController();
  final _scroll = ScrollController();
  RaiseRound _round = RaiseRound.cent;
  String? _category; // the code of the one category; null is every category

  /// The switch as somebody turned it: off each time the box opens. It counts only with every category.
  bool _options = false;

  /// What the line under the percent box says, in the colour of a mistake once what is typed is none: the
  /// same words, so the line is as tall as before and nothing under it moves.
  static const _says = 'A percent over 0, up to 100, like 3 or 2.5';

  @override
  void dispose() {
    _box.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _show() {
    final percent = raiseTyped(_box.text);
    if (percent != null) {
      Navigator.of(context).pop(RaiseBy(percent, _round, _category, options: _options));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall!.copyWith(color: scheme.onSurfaceVariant);
    final percent = raiseTyped(_box.text);
    final wrong = percent == null && _box.text.trim().isNotEmpty;
    // the categories that have a price to raise, in menu order
    final listed = [
      for (final category in widget.categories)
        if (category.dishes.any((dish) => !asksPrice(dish.item))) category,
    ];
    final says = percent == null
        ? raiseAsks
        : raiseSays(
            raisePlan(
              widget.catalog,
              widget.categories,
              percent: percent,
              round: _round,
              category: _category,
              raised: widget.raised,
            ),
          );
    // The options: the switch can be turned where the raise is of every category and an option adds
    // something; what it is turned to counts only then, and it is drawn as what counts.
    final reach = raisableOptions(widget.catalog, widget.groups);
    final can = reach > 0 && _category == null;
    final options = can && _options;
    final optionsSay = percent == null
        ? ''
        : options
        ? raiseOptionsSays(
            raiseOptionsPlan(
              widget.catalog,
              widget.groups,
              percent: percent,
              round: _round,
              raised: widget.raisedOptions,
            ),
          )
        : raiseOptionsStay(widget.raisedOptions.length);
    return AlertDialog(
      title: const Text('Raise prices by a percent'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
      content: SizedBox(
        width: adaptiveDialogWidth(context, compactWidth: 340, mediumWidth: 460, expandedWidth: 520) + 12,
        // On a screen too small for all of it the box scrolls, and what the raise comes to is at its foot:
        // the bar at its side says there is more (it is drawn only when there is more than fits).
        child: Scrollbar(
          controller: _scroll,
          thumbVisibility: true,
          child: SingleChildScrollView(
            key: const ValueKey('raise-scroll'),
            controller: _scroll,
            padding: const EdgeInsets.only(right: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Each price the menu has is raised by the percent you type and rounded as you pick. The '
                  'boxes of the page then show the new prices, and you can type over any of them. Nothing is '
                  'kept until you press Save.',
                  style: small,
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const ValueKey('raise-percent'),
                  controller: _box,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                    LengthLimitingTextInputFormatter(6),
                  ],
                  decoration: InputDecoration(
                    labelText: 'Raise by',
                    suffixText: '%',
                    border: const OutlineInputBorder(),
                    helperText: _says,
                    helperMaxLines: 2,
                    errorText: wrong ? _says : null,
                    errorMaxLines: 2,
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _show(),
                ),
                // (clear of the line under the percent box, also where large type wraps it)
                const SizedBox(height: 20),
                DropdownButtonFormField<String>(
                  key: const ValueKey('raise-of'),
                  initialValue: _category ?? '',
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Of', isDense: true, border: OutlineInputBorder()),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Every category')),
                    for (final category in listed)
                      DropdownMenuItem(
                        value: category.code,
                        child: Text(nameOf(category.category), overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (code) => setState(() => _category = code == null || code.isEmpty ? null : code),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final round in RaiseRound.values)
                      ChoiceChip(
                        key: ValueKey('raise-round:${round.name}'),
                        label: Text(raiseRoundNames[round]!),
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        selected: _round == round,
                        onSelected: (_) => setState(() => _round = round),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                // What the rounding picked does, and under it what the raise comes to. Each keeps the room of
                // the longest it can say from the start, so nothing in the box moves while it is typed in.
                _Kept(
                  key: const ValueKey('raise-round-room'),
                  longest: raiseRoundSays.values.toList(),
                  style: small,
                  child: Text(raiseRoundSays[_round]!, key: const ValueKey('raise-round-says'), style: small),
                ),
                // The switch for what the options add, as any switch of the app. Under its name it says what
                // it does, or why it cannot be turned, in the room of the longest of those.
                SwitchListTile(
                  key: const ValueKey('raise-options'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('What options add, too'),
                  subtitle: _Kept(
                    key: const ValueKey('raise-options-about-room'),
                    longest: const [raiseOptionsCan, raiseOptionsOneCategory, raiseOptionsNone],
                    style: small,
                    child: Text(
                      reach == 0
                          ? raiseOptionsNone
                          : can
                          ? raiseOptionsCan
                          : raiseOptionsOneCategory,
                      key: const ValueKey('raise-options-about'),
                      style: small,
                    ),
                  ),
                  value: options,
                  onChanged: can ? (on) => setState(() => _options = on) : null,
                ),
                const SizedBox(height: 6),
                _Kept(
                  key: const ValueKey('raise-says-room'),
                  longest: [longestRaiseSays(widget.categories), raiseAsks],
                  style: theme.textTheme.bodyMedium!,
                  child: Text(says, key: const ValueKey('raise-says'), style: theme.textTheme.bodyMedium),
                ),
                const SizedBox(height: 8),
                // What it comes to for the options, in a sentence of its own with room of its own
                // ([raiseOptionsRoom]).
                _Kept(
                  key: const ValueKey('raise-options-says-room'),
                  longest: raiseOptionsRoom(widget.catalog, widget.groups),
                  style: theme.textTheme.bodyMedium!,
                  child: Text(optionsSay, key: const ValueKey('raise-options-says'), style: theme.textTheme.bodyMedium),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
      actions: [
        if (widget.raised.isNotEmpty || widget.raisedOptions.isNotEmpty)
          TextButton(
            key: const ValueKey('raise-back'),
            onPressed: () => Navigator.of(context).pop(const RaiseBack()),
            child: const Text('Take the raise back'),
          ),
        TextButton(
          key: const ValueKey('raise-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('raise-show'),
          onPressed: percent == null ? null : _show,
          child: const Text('Show the new prices'),
        ),
      ],
    );
  }
}

/// Room for the tallest of the sentences [longest] at the width there is, whatever [child] says: the words
/// stand at its top.
class _Kept extends StatelessWidget {
  const _Kept({super.key, required this.longest, required this.style, required this.child});

  final List<String> longest;
  final TextStyle style;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Stack(
      children: [
        for (final words in longest)
          ExcludeSemantics(
            child: Text(words, style: style.copyWith(color: Colors.transparent)),
          ),
        Positioned(left: 0, right: 0, top: 0, child: child),
      ],
    ),
  );
}
