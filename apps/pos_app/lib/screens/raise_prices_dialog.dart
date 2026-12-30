import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../menu_admin.dart';
import '../money.dart';
import '../own_prices.dart';
import 'compact.dart';
import 'menu_costs.dart';
import 'menu_editor.dart' show asksPrice, optionName;

/// Prices raised by a percent (docs/prices-page.md, "Every price raised by a percent"). The page of every
/// price has a button for it; the box here takes the percent, how to round and which category, says what
/// that comes to, and closes with what was asked. The page then writes the raised prices into its boxes,
/// where each can be typed over. Nothing is kept by it: the editor's Save keeps what the boxes hold.
///
/// Since 25 December 2026 the same box lowers prices too, and raises or lowers them by an amount of money
/// in place of a percent ("Raised or lowered, by a percent or by an amount" there): [RaiseHow] is what is
/// asked of each price, and [changedPrice] what that comes to. A price is never lowered to nothing: one
/// that would be stays, and the box says how many.
///
/// A raise is reckoned from the price the menu has, never from a price a raise before it put in a box: 3%
/// asked twice is 3%, and 5% asked after 3% is 5%. A price somebody typed here is theirs and stays.
///
/// The prices menus have of their own, such as Lunch's, go with the usual ones unless somebody turns that
/// off ("Lunch's own prices, too"), and one menu's can be raised alone ("Only Lunch's own prices"); what the
/// options add goes up with the prices only where somebody turns the box's switch on ("What options add,
/// too"), and only with every category: an option is shared by the dishes of several. Each is the same
/// raise, reckoned the same way ([raiseOwnPlan], [raiseOptionsPlan]), and the box says what it comes to in a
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

/// The same of prices that are lowered.
const lowerRoundSays = {
  RaiseRound.cent: 'Each price is lowered and written to the cent.',
  RaiseRound.quarter: 'Each lowered price goes to the nearest 25 cents.',
  RaiseRound.dollar: 'Each lowered price goes to the nearest dollar.',
  RaiseRound.same: 'Each lowered price goes to the nearest one that ends as it does now: .95 stays .95.',
};

/// What is asked of each price: that it goes up, or down ([down]), by a percent of itself, or by an amount
/// of money ([amount]). [by] is the percent ("3", "2.5") or the amount ("0.50", "1") as it was typed.
typedef RaiseHow = ({String by, bool amount, bool down});

/// A raise by [percent]: all the box did before it could do more.
RaiseHow raiseBy(String percent) => (by: percent, amount: false, down: false);

/// A price of [price] cents changed as [how] says, and rounded. Raised: the percent of it, or the amount,
/// is added, to the cent with a half going up, and that is rounded as [round] says, a half going up again.
/// Lowered: the same is taken off. Rounding never takes a raised price under the one it has, nor a lowered
/// one over it: such a price stays. What sells for nothing stays as it is: there is no percent of it, and
/// an amount on top would put a price on what is free.
///
/// Null for a price that would be lowered to nothing or under it, by what is taken off or by the rounding
/// after: a price is never lowered to nothing.
int? changedPrice(int price, RaiseHow how, RaiseRound round) {
  if (price <= 0) return price;
  final step = how.amount ? cents(how.by) : percentOf(price, how.by);
  final ends = price % 100;
  int rounded(int moved) => switch (round) {
    RaiseRound.cent => moved,
    RaiseRound.quarter => nearest(moved, 25),
    RaiseRound.dollar => nearest(moved, 100),
    // (a price lowered under the cents it ends in has those cents left and no dollar)
    RaiseRound.same => (moved > ends ? nearest(moved - ends, 100) : 0) + ends,
  };
  if (!how.down) {
    final raised = rounded(price + step);
    return raised < price ? price : raised;
  }
  if (step >= price) return null;
  final lowered = rounded(price - step);
  if (lowered <= 0) return null;
  return lowered > price ? price : lowered;
}

/// A price of [price] cents raised by [percent] ("3", "2.5") and rounded ([changedPrice]).
int raisedPrice(int price, String percent, RaiseRound round) => changedPrice(price, raiseBy(percent), round)!;

final _percent = RegExp(r'^\d{0,3}(\.\d{0,2})?$');
final _amount = RegExp(r'^\d{0,2}(\.\d{0,2})?$');

/// The percent somebody typed, less the spaces around it, or null for what is none: a number over 0 and up
/// to 100, with two places at the most.
String? raiseTyped(String text) {
  final typed = text.trim();
  if (!_percent.hasMatch(typed)) return null;
  final percent = Dec.tryParse(typed);
  return percent == null || percent.sign <= 0 || percent > Dec.whole(100) ? null : typed;
}

/// The amount of money somebody typed, less the spaces around it, or null for what is none: over 0 and up
/// to 99.99, with two places at the most.
String? amountTyped(String text) {
  final typed = text.trim();
  if (!_amount.hasMatch(typed)) return null;
  final amount = Dec.tryParse(typed);
  return amount == null || amount.sign <= 0 ? null : typed;
}

/// What somebody typed as the percent, or as the amount where the box takes one ([amount]).
String? changeTyped(String text, {required bool amount}) => amount ? amountTyped(text) : raiseTyped(text);

/// A price that goes up, to show what the raise does: the dish, its size, and the two prices. Of what an
/// option adds: its group where the dish is, and the option where the size is.
typedef RaiseLike = ({String dish, String size, String was, String now});

/// What a raise would do to the menu.
class RaisePlan {
  const RaisePlan({
    required this.prices,
    required this.up,
    required this.same,
    required this.typed,
    this.like,
    this.nothing = 0,
    this.down = false,
  });

  /// The price it gives each size it touches, by the size's id: the menu's price raised and rounded, which
  /// for some is the menu's price itself.
  final Map<String, String> prices;

  /// How many prices go up (down, where it lowers: [down]); how many round back to the price the menu
  /// has; and how many somebody typed here, which it leaves as typed.
  final int up;
  final int same;
  final int typed;

  /// The first price that goes up (or down), in menu order; null where none does.
  final RaiseLike? like;

  /// How many prices it would lower to nothing or under it, which stay as they are ([changedPrice]).
  final int nothing;

  /// It lowers: what [up] counts goes down.
  final bool down;

  int get all => up + same + typed + nothing;
}

/// A price a raise can reach: the id it goes by, what the menu has it at ([was]), what stands in its box
/// ([has]), and what it is called where it is the one shown as an example ([RaiseLike]).
typedef _Reached = ({String id, String was, Object? has, String dish, String size});

/// What is asked of [prices] as [how] says, rounded as [round] says, would do to them, in their order. A price
/// that is neither the menu's nor what a raise before this one put in its box ([raised], by id) was typed by
/// somebody, and is left as typed.
RaisePlan _planOf(Iterable<_Reached> prices, RaiseHow how, RaiseRound round, Map<String, String> raised) {
  final becomes = <String, String>{};
  var up = 0, same = 0, typed = 0, nothing = 0;
  RaiseLike? like;
  for (final (:id, :was, :has, :dish, :size) in prices) {
    if (has != was && has != raised[id]) {
      typed++;
      continue;
    }
    final changed = changedPrice(cents(was), how, round);
    // (one that would go to nothing stays: its box says the menu's price, as one that rounds back does)
    final now = changed == null || changed == cents(was) ? was : money(changed);
    becomes[id] = now;
    if (changed == null) {
      nothing++;
    } else if (now == was) {
      same++;
    } else {
      up++;
      like ??= (dish: dish, size: size, was: money(cents(was)), now: now);
    }
  }
  return RaisePlan(prices: becomes, up: up, same: same, typed: typed, like: like, nothing: nothing, down: how.down);
}

/// The dishes of [categories] that have a price to raise, or of the one [category] (its code).
Iterable<CostDish> _dishes(Iterable<CostCategory> categories, String? category) => [
  for (final listed in categories)
    if (category == null || listed.code == category)
      for (final dish in listed.dishes)
        if (!asksPrice(dish.item)) dish,
];

/// What a raise of [percent] rounded as [round] would do, or what is asked as [how] says where it is more
/// than a raise by a percent (one of the two is given): to every size the page of every price has a box
/// for, or to those of the one [category] (its code). A size that is new has no price in the menu and is
/// left out. A size whose price is neither the menu's nor what a raise before this one put there
/// ([raised], by id) was typed by somebody, and is left as typed.
RaisePlan raisePlan(
  MenuCatalog catalog,
  Iterable<CostCategory> categories, {
  String? percent,
  RaiseHow? how,
  required RaiseRound round,
  String? category,
  Map<String, String> raised = const {},
}) {
  assert((percent == null) != (how == null), 'a percent, or how the prices change: one of the two');
  return _planOf(
    [
      for (final dish in _dishes(categories, category))
        for (final size in dish.sizes)
          if (catalog.saved('variant', size['id'] as String)?['base_price'] case final String was)
            (id: size['id'] as String, was: was, has: size['base_price'], dish: nameOf(dish.item), size: nameOf(size)),
    ],
    how ?? raiseBy(percent!),
    round,
    raised,
  );
}

/// The prices menus have of their own that a raise can reach, each with its dish and its size, in the order
/// of the page: of every category or of the one [category] (its code), and of every menu or of the one [menu]
/// (its code). One typed since the menu was read is new there, and has no price in the menu.
List<({CostDish dish, Map<String, dynamic> size, OwnPrice own})> raisableOwn(
  MenuCatalog catalog,
  Iterable<CostCategory> categories, {
  String? category,
  String? menu,
}) {
  final by = ownPricesBySize(catalog);
  return [
    for (final dish in _dishes(categories, category))
      for (final size in dish.sizes)
        for (final own in by[size['id']] ?? const <OwnPrice>[])
          if (own.was != null && (menu == null || own.menuCode == menu)) (dish: dish, size: size, own: own),
  ];
}

/// What the same raise would do to the prices menus have of their own, as [raisePlan] says it of the usual
/// ones: each reckoned from the price that menu has, by what the price is called ([OwnPrice.id]). Where more
/// menus than one have any, the example says which menu's it is, also of a category where one menu alone has:
/// the sentence it stands in calls them "Other menus' own prices" ([raiseOwnSays]).
RaisePlan raiseOwnPlan(
  MenuCatalog catalog,
  Iterable<CostCategory> categories, {
  required RaiseHow how,
  required RaiseRound round,
  String? category,
  String? menu,
  Map<String, String> raised = const {},
}) {
  final all = raisableOwn(catalog, categories, category: category, menu: menu);
  final several = raisableOwn(catalog, categories, menu: menu).map((one) => one.own.menu).toSet().length > 1;
  return _planOf(
    [
      for (final (:dish, :size, :own) in all)
        (
          id: own.id,
          was: own.was!,
          has: own.price,
          dish: nameOf(dish.item),
          size: nameOf(size) + (several ? ', on ${own.menu}' : ''),
        ),
    ],
    how,
    round,
    raised,
  );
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
  String? percent,
  RaiseHow? how,
  required RaiseRound round,
  Map<String, String> raised = const {},
}) {
  assert((percent == null) != (how == null), 'a percent, or how the amounts change: one of the two');
  return _planOf(
    [
      for (final (:group, :option, :was) in _adding(catalog, groups))
        (
          id: option['id'] as String,
          was: was,
          has: option['price'],
          dish: nameOf(group.group),
          size: optionName(catalog, option),
        ),
    ],
    how ?? raiseBy(percent!),
    round,
    raised,
  );
}

String _stay(int n) => n == 1 ? '1 stays as it is after rounding.' : '$n stay as they are after rounding.';
String _typed(int n) => '$n you typed yourself ${n == 1 ? 'stays' : 'stay'} as typed.';
String _nothing(int n) =>
    n == 1 ? '1 would go to nothing and stays as it is.' : '$n would go to nothing and stay as they are.';

/// What the box says a raise comes to: how many prices go up, one of them to see, and how many stay.
String raiseSays(RaisePlan plan) {
  final like = plan.like;
  final all = plan.all;
  final way = plan.down ? 'down' : 'up';
  return [
    if (like != null) ...[
      '${plan.up} of $all ${all == 1 ? 'price' : 'prices'} ${plan.up == 1 ? 'goes' : 'go'} $way, '
          'like ${like.dish}, ${like.size}: \$${like.was} becomes \$${like.now}.',
      if (plan.same > 0) _stay(plan.same),
    ] else if (plan.nothing == 0)
      'No price goes $way: rounded, each is the price it has now.'
    else ...[
      // (it is not the rounding that keeps them, or not that alone)
      'No price goes $way.',
      if (plan.same > 0) _stay(plan.same),
    ],
    if (plan.nothing > 0) _nothing(plan.nothing),
    if (plan.typed > 0) _typed(plan.typed),
  ].join(' ');
}

/// What a raise comes to for the amounts called [of] ("What options add"), under what the box says of the
/// usual prices: how many go up, one of them to see, and how many stay. [rounded] is what it says where each
/// rounds back to what it is now, and [none] where some would go to nothing and no other changes.
String _comesTo(RaisePlan plan, {required String of, required String rounded, required String none}) {
  final like = plan.like;
  return [
    if (like != null) ...[
      '$of: ${plan.up} of ${plan.all} ${plan.up == 1 ? 'goes' : 'go'} ${plan.down ? 'down' : 'up'}, '
          'like ${like.dish}, ${like.size}: \$${like.was} becomes \$${like.now}.',
      if (plan.same > 0) _stay(plan.same),
    ] else if (plan.nothing == 0)
      rounded
    else ...[
      none,
      if (plan.same > 0) _stay(plan.same),
    ],
    if (plan.nothing > 0) _nothing(plan.nothing),
    if (plan.typed > 0) _typed(plan.typed),
  ].join(' ');
}

/// What the box says of prices the raise leaves as they are ([stay]: "What options add stays as it is"):
/// [standing] of them hold what a raise before this one put there, and go on holding it. Where what was asked
/// before lowered one of them ([lowered]), it is a change and not a raise that left them.
String _left(String stay, int standing, {required bool lowered}) => standing == 0
    ? '$stay.'
    : '$stay, $standing of them as the ${lowered ? 'change' : 'raise'} before left ${standing == 1 ? 'it' : 'them'}.';

/// What the box says a raise comes to for what the options add ([raiseOptionsPlan]).
String raiseOptionsSays(RaisePlan plan) => _comesTo(
  plan,
  of: 'What options add',
  rounded: plan.down ? _optionsNoneDown : _optionsNoneUp,
  none: 'What options add does not go down.',
);

const _optionsNoneUp = 'What options add does not go up: rounded, each adds what it adds now.';
const _optionsNoneDown = 'What options add does not go down: rounded, each adds what it adds now.';

/// What it says of the options where the raise leaves them as they are: the switch is off, or it is not of
/// every category.
String raiseOptionsStay(int standing, {bool lowered = false}) =>
    _left('What options add stays as it is', standing, lowered: lowered);

/// What the box says a raise comes to for the prices menus have of their own ([raiseOwnPlan]): of the menus
/// named ([menus]), "Lunch's own prices: 40 of 42 go up, like ...".
String raiseOwnSays(RaisePlan plan, Iterable<String> menus) {
  final of = ownPricesCalled(menus);
  final none = '$of do not go ${plan.down ? 'down' : 'up'}';
  return _comesTo(plan, of: of, rounded: '$none: rounded, each is the price it has now.', none: '$none.');
}

/// What it says of them where the raise leaves them as they are: the switch is off, or the category picked
/// has none.
String raiseOwnStay(Iterable<String> menus, int standing, {bool lowered = false}) =>
    _left('${ownPricesCalled(menus)} stay as they are', standing, lowered: lowered);

/// What it says of the usual prices, where one menu's own are raised alone.
String raiseUsualStay(int standing, {bool lowered = false}) =>
    _left('The usual prices stay as they are', standing, lowered: lowered);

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
  final comes = _longestComesTo('What options add', n, name, price);
  return [
    comes.first,
    _wide(raiseOptionsStay(n < 2 ? 2 : n)),
    _optionsNoneUp,
    ...comes.sublist(1),
    _wide(raiseOptionsStay(n < 2 ? 2 : n, lowered: true)),
    _optionsNoneDown,
  ];
}

String _wide(String words) => words.replaceAll(RegExp(r'\d'), '0');

/// The longest [_comesTo] can come to for [n] amounts called [of], the longest [name] and the longest [price]
/// among them: as they go up, as they go down where some would go to nothing, and as they go up by an amount
/// of money, which can make one two figures longer ($0.50 and $99.99 are $100.49).
List<String> _longestComesTo(String of, int n, String name, String price) => [
  for (final (way, becomes, nothing) in [
    ('up', '0$price', ''),
    ('down', price, '$n would go to nothing and stay as they are. '),
    ('up', '00$price', ''),
  ])
    _wide('$of: $n of $n goes $way, like ') +
        name +
        _wide(
          ': \$$price becomes \$$becomes. $n stay as they are after rounding. '
          '$nothing$n you typed yourself stays as typed.',
        ),
];

/// The sentences whose room the box keeps for what it says of the prices menus have of their own ([owned],
/// [raisableOwn]): what a raise comes to at its longest, and that they stay. Where more menus than one have
/// any, those of all of them together: one menu's alone are shorter, with its name where these say "Other
/// menus'" and none after it in the example. (None has a line to spare, as those of the options have: the
/// longest says at once that some stay after rounding and that some would go to nothing, which it takes prices
/// of a few cents to come to, so it has the one of the two to spare.)
List<String> raiseOwnRoom(List<({CostDish dish, Map<String, dynamic> size, OwnPrice own})> owned) {
  final menus = {for (final one in owned) one.own.menu};
  String longest(Iterable<String> words) => words.reduce((a, b) => b.length > a.length ? b : a);
  return [
    ..._longestComesTo(
      ownPricesCalled(menus),
      owned.length,
      longest([
        for (final (:dish, :size, :own) in owned)
          '${nameOf(dish.item)}, ${nameOf(size)}${menus.length > 1 ? ', on ${own.menu}' : ''}',
      ]),
      longest([for (final one in owned) money(cents(one.own.was))]),
    ),
    for (final lowered in const [false, true])
      _wide(raiseOwnStay(menus, owned.length < 2 ? 2 : owned.length, lowered: lowered)),
    for (final down in const [false, true])
      raiseOwnSays(RaisePlan(prices: const {}, up: 0, same: 1, typed: 0, down: down), menus),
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

/// What the switch does ([raiseOptionsCan]) where the box lowers, or takes an amount of money.
String raiseOptionsCanSay({required bool amount, required bool down}) =>
    'Each amount an option adds goes ${down ? 'down' : 'up'} by the same ${amount ? 'amount' : 'percent'}, '
    'rounded the same way.';

/// What the switch for the prices menus have of their own says under its name: what it does, that it is no
/// choice while one menu's are picked alone, and why it cannot be turned.
String raiseOwnCanSay({required bool amount, required bool down}) =>
    'Each price a menu has of its own goes ${down ? 'down' : 'up'} by the same ${amount ? 'amount' : 'percent'}, '
    'rounded the same way.';
const raiseOwnAlone = 'Only these change, as picked above. The usual prices stay.';
const raiseOwnNone = 'No menu has a price of its own in this category.';

/// What it says before a percent is typed, and before an amount is.
const raiseAsks = 'Type the percent to see what it comes to.';
const amountAsks = 'Type the amount to see what it comes to.';

/// What the line under the box that is typed in says, in the colour of a mistake once what is typed is
/// none: of a percent, and of an amount of money.
const raisePercentSays = 'A percent over 0, up to 100, like 3 or 2.5';
const raiseAmountSays = 'An amount over 0, up to 99.99, like 0.50 or 1';

/// The longest [raiseSays] can come to for this menu, which the box keeps room for from the start: every
/// count as long as the count of all the prices, the longest name of a dish and its size, and prices as
/// long as the menu's longest (a digit more for the raised one), every figure the digit that is widest in
/// most type. With [down], the longest of prices that go down, where some would go to nothing; with
/// [amount], of prices that go up by an amount of money, which can make one two figures longer ($9.95 and
/// $99.99 are $109.94).
String longestRaiseSays(Iterable<CostCategory> categories, {bool down = false, bool amount = false}) {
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
  final becomes = down ? price : '${amount ? '00' : '0'}$price';
  final nothing = down ? ' $n would go to nothing and stay as they are.' : '';
  return '$n of $n prices go ${down ? 'down' : 'up'}, like '.replaceAll(RegExp(r'\d'), '0') +
      name +
      ': \$$price becomes \$$becomes. $n stay as they are after rounding.$nothing '
              '$n you typed yourself stay as typed.'
          .replaceAll(RegExp(r'\d'), '0');
}

/// What the box closes with: a raise to show in the page's boxes, or the raise that stands taken back.
sealed class RaiseAnswer {
  const RaiseAnswer();
}

class RaiseBy extends RaiseAnswer {
  /// [options] counts only where the raise is of every category: an option is shared by the dishes of
  /// several, so a raise of one category never takes the options with it, whatever is asked for here; nor
  /// does one of a [menu]'s own prices alone, which takes nothing but those.
  const RaiseBy(
    this.by,
    this.round,
    this.category, {
    this.menu,
    bool own = false,
    bool options = false,
    this.amount = false,
    this.down = false,
  }) : own = own || menu != null,
       options = options && category == null && menu == null;

  /// The percent as it was typed, or the amount of money where [amount] says so; and whether the prices go
  /// down by it ([down]) and not up.
  final String by;
  final bool amount;
  final bool down;
  final RaiseRound round;

  /// What is asked of each price ([changedPrice]).
  RaiseHow get how => (by: by, amount: amount, down: down);

  /// The code of the one category it is for; null for every category.
  final String? category;

  /// The code of the one menu whose own prices alone it is for, and no usual price; null for the usual ones.
  final String? menu;

  /// The prices menus have of their own go up too.
  final bool own;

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
    this.raisedOwn = const {},
    this.raisedOptions = const {},
  });

  /// The editor's own catalog, and the categories and option groups the page lists: read here, never
  /// changed.
  final MenuCatalog catalog;
  final List<CostCategory> categories;
  final List<CostGroup> groups;

  /// The prices a raise before this one put in the page's boxes, by size, those it put in the boxes of the
  /// menus' own prices, by what each is called ([OwnPrice.id]), and the amounts it put in the boxes of the
  /// options, by option: where there are any, the box offers to take that raise back.
  final Map<String, String> raised;
  final Map<String, String> raisedOwn;
  final Map<String, String> raisedOptions;

  @override
  State<RaisePricesDialog> createState() => _RaisePricesDialogState();
}

/// What a raise is of: every price, the prices of one category (its code), or one menu's own prices alone.
typedef _Of = ({String? category, String? menu});

class _RaisePricesDialogState extends State<RaisePricesDialog> {
  final _box = TextEditingController();
  final _scroll = ScrollController();
  RaiseRound _round = RaiseRound.cent;

  static const _Of _every = (category: null, menu: null);
  _Of _of = _every;

  /// The switch for the prices menus have of their own as somebody turned it: on each time the box opens, so
  /// that a raise of every price leaves none behind.
  bool _own = true;

  /// The switch for the options as somebody turned it: off each time the box opens. It counts only with
  /// every category.
  bool _options = false;

  /// Up or down, and by a percent or by an amount of money: a raise by a percent each time the box opens.
  bool _down = false;
  bool _amount = false;

  @override
  void dispose() {
    _box.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _show() {
    final by = changeTyped(_box.text, amount: _amount);
    if (by != null) {
      Navigator.of(context).pop(
        RaiseBy(by, _round, _of.category, menu: _of.menu, own: _own, options: _options, amount: _amount, down: _down),
      );
    }
  }

  /// How the box that is typed in is drawn, with [line] under it: in the colour of a mistake where [wrong],
  /// the same words, so the line is as tall as before and nothing under it moves.
  InputDecoration _typedIn(String line, {bool wrong = false}) => InputDecoration(
    labelText: _down ? 'Lower by' : 'Raise by',
    prefixText: _amount ? r'$' : null,
    suffixText: _amount ? null : '%',
    border: const OutlineInputBorder(),
    helperText: line,
    helperMaxLines: 2,
    errorText: wrong ? line : null,
    errorMaxLines: 2,
  );

  /// One of the two picks at the top of the box, as the rounding is picked: a button for each, the picked
  /// one filled in.
  Widget _pick(String name, List<(bool, String, String)> of, bool picked, ValueChanged<bool> onPicked) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final (value, id, says) in of)
        ChoiceChip(
          key: ValueKey('raise-$name:$id'),
          label: Text(says),
          showCheckmark: false,
          visualDensity: VisualDensity.compact,
          selected: picked == value,
          onSelected: (_) => onPicked(value),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall!.copyWith(color: scheme.onSurfaceVariant);
    final by = changeTyped(_box.text, amount: _amount);
    final wrong = by == null && _box.text.trim().isNotEmpty;
    final RaiseHow? how = by == null ? null : (by: by, amount: _amount, down: _down);
    final line = _amount ? raiseAmountSays : raisePercentSays;
    // the categories that have a price to raise, in menu order
    final listed = [
      for (final category in widget.categories)
        if (category.dishes.any((dish) => !asksPrice(dish.item))) category,
    ];
    // (what was asked before lowered a price where its box holds less than the menu has for it)
    bool lowered(Map<String, String> put, String? Function(String id) was) =>
        put.entries.any((one) => cents(one.value) < cents(was(one.key)));
    final says = how == null
        ? (_amount ? amountAsks : raiseAsks)
        : _of.menu != null
        ? raiseUsualStay(
            widget.raised.length,
            lowered: lowered(widget.raised, (id) => widget.catalog.saved('variant', id)?['base_price'] as String?),
          )
        : raiseSays(
            raisePlan(
              widget.catalog,
              widget.categories,
              how: how,
              round: _round,
              category: _of.category,
              raised: widget.raised,
            ),
          );
    // The prices menus have of their own: the switch can be turned where there are any in what is raised, and
    // is no choice where one menu's are picked alone. It is drawn as what counts. A menu with none at all has
    // no switch and no word of them.
    final owned = raisableOwn(widget.catalog, widget.categories);
    final menus = {
      for (final menu in widget.catalog.menus())
        if (owned.any((one) => one.own.menuCode == menu['code'])) '${menu['code']}': nameOf(menu),
    };
    final canOwn =
        _of.menu == null &&
        (_of.category == null || raisableOwn(widget.catalog, widget.categories, category: _of.category).isNotEmpty);
    final own = _of.menu != null || (canOwn && _own);
    final theirs = _of.menu == null ? menus.values : [menus[_of.menu]!];
    final ownSays = how == null
        ? ''
        : own
        ? raiseOwnSays(
            raiseOwnPlan(
              widget.catalog,
              widget.categories,
              how: how,
              round: _round,
              category: _of.category,
              menu: _of.menu,
              raised: widget.raisedOwn,
            ),
            theirs,
          )
        : raiseOwnStay(
            theirs,
            widget.raisedOwn.length,
            lowered: lowered(widget.raisedOwn, (id) => owned.where((one) => one.own.id == id).firstOrNull?.own.was),
          );
    // The options: the switch can be turned where the raise is of every category and an option adds
    // something; what it is turned to counts only then, and it is drawn as what counts.
    final reach = raisableOptions(widget.catalog, widget.groups);
    final can = reach > 0 && _of == _every;
    final options = can && _options;
    final optionsSay = how == null
        ? ''
        : options
        ? raiseOptionsSays(
            raiseOptionsPlan(widget.catalog, widget.groups, how: how, round: _round, raised: widget.raisedOptions),
          )
        : raiseOptionsStay(
            widget.raisedOptions.length,
            lowered: lowered(widget.raisedOptions, (id) => widget.catalog.saved('option', id)?['price'] as String?),
          );
    return AlertDialog(
      title: const Text('Raise or lower prices'),
      insetPadding: boxInset(context),
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context, const EdgeInsets.fromLTRB(20, 12, 8, 0)),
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
                  'Each price the menu has is raised or lowered by what you type and rounded as you pick. The '
                  'boxes of the page then show the new prices, and you can type over any of them. Nothing is '
                  'kept until you press Save.',
                  style: small,
                ),
                const SizedBox(height: 10),
                // Up or down, and by what: two picks, each drawn as the rounding is. What is typed stays as
                // typed when one is picked: it is read as the pick says.
                _pick(
                  'way',
                  const [(false, 'up', 'Raise'), (true, 'down', 'Lower')],
                  _down,
                  (down) => setState(() => _down = down),
                ),
                const SizedBox(height: 6),
                _pick(
                  'by',
                  const [(false, 'percent', 'By a percent'), (true, 'amount', 'By an amount')],
                  _amount,
                  (amount) => setState(() => _amount = amount),
                ),
                const SizedBox(height: 14),
                // The box that is typed in stands over unseen copies of itself, one for each line it can say
                // under itself: the room it takes is that of the taller, whichever of them it says, so
                // nothing under it moves when the other pick is made.
                Stack(
                  key: const ValueKey('raise-typed-room'),
                  children: [
                    for (final other in const [raisePercentSays, raiseAmountSays])
                      Visibility(
                        visible: false,
                        maintainSize: true,
                        maintainAnimation: true,
                        maintainState: true,
                        child: ExcludeFocus(child: TextField(enabled: false, decoration: _typedIn(other))),
                      ),
                    TextField(
                      key: const ValueKey('raise-percent'),
                      controller: _box,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                        LengthLimitingTextInputFormatter(6),
                      ],
                      decoration: _typedIn(line, wrong: wrong),
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => _show(),
                    ),
                  ],
                ),
                // (clear of the line under the percent box, also where large type wraps it)
                const SizedBox(height: 20),
                DropdownButtonFormField<_Of>(
                  key: const ValueKey('raise-of'),
                  initialValue: _of,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Of', isDense: true, border: OutlineInputBorder()),
                  items: [
                    const DropdownMenuItem(value: _every, child: Text('Every category')),
                    for (final category in listed)
                      DropdownMenuItem(
                        value: (category: category.code, menu: null),
                        child: Text(nameOf(category.category), overflow: TextOverflow.ellipsis),
                      ),
                    for (final MapEntry(key: code, value: menu) in menus.entries)
                      DropdownMenuItem(
                        value: (category: null, menu: code),
                        child: Text('Only ${ownPricesCalled([menu])}', overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (of) => setState(() => _of = of ?? _every),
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
                  longest: [...raiseRoundSays.values, ...lowerRoundSays.values],
                  style: small,
                  child: Text(
                    (_down ? lowerRoundSays : raiseRoundSays)[_round]!,
                    key: const ValueKey('raise-round-says'),
                    style: small,
                  ),
                ),
                // The switch for the prices menus have of their own, as any switch of the app: there where a
                // menu has one. Under its name it says what it does, or why it cannot be turned, in the room
                // of the longest of those.
                if (owned.isNotEmpty)
                  SwitchListTile(
                    key: const ValueKey('raise-own'),
                    contentPadding: EdgeInsets.zero,
                    title: Text('${ownPricesCalled(menus.values)}, too'),
                    subtitle: _Kept(
                      key: const ValueKey('raise-own-about-room'),
                      longest: [
                        for (final amount in const [false, true])
                          for (final down in const [false, true]) raiseOwnCanSay(amount: amount, down: down),
                        raiseOwnAlone,
                        raiseOwnNone,
                      ],
                      style: small,
                      child: Text(
                        _of.menu != null
                            ? raiseOwnAlone
                            : canOwn
                            ? raiseOwnCanSay(amount: _amount, down: _down)
                            : raiseOwnNone,
                        key: const ValueKey('raise-own-about'),
                        style: small,
                      ),
                    ),
                    value: own,
                    onChanged: canOwn ? (on) => setState(() => _own = on) : null,
                  ),
                // The switch for what the options add, drawn the same way.
                SwitchListTile(
                  key: const ValueKey('raise-options'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('What options add, too'),
                  subtitle: _Kept(
                    key: const ValueKey('raise-options-about-room'),
                    longest: [
                      for (final amount in const [false, true])
                        for (final down in const [false, true]) raiseOptionsCanSay(amount: amount, down: down),
                      raiseOptionsOneCategory,
                      raiseOptionsNone,
                    ],
                    style: small,
                    child: Text(
                      reach == 0
                          ? raiseOptionsNone
                          : can
                          ? raiseOptionsCanSay(amount: _amount, down: _down)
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
                  longest: [
                    longestRaiseSays(widget.categories),
                    longestRaiseSays(widget.categories, down: true),
                    longestRaiseSays(widget.categories, amount: true),
                    raiseAsks,
                    amountAsks,
                    if (owned.isNotEmpty)
                      for (final lowered in const [false, true]) _wide(raiseUsualStay(10000, lowered: lowered)),
                  ],
                  style: theme.textTheme.bodyMedium!,
                  child: Text(says, key: const ValueKey('raise-says'), style: theme.textTheme.bodyMedium),
                ),
                const SizedBox(height: 8),
                // What it comes to for the prices menus have of their own, in a sentence of its own with room of
                // its own ([raiseOwnRoom]), and for the options in another ([raiseOptionsRoom]).
                if (owned.isNotEmpty) ...[
                  _Kept(
                    key: const ValueKey('raise-own-says-room'),
                    longest: raiseOwnRoom(owned),
                    style: theme.textTheme.bodyMedium!,
                    child: Text(ownSays, key: const ValueKey('raise-own-says'), style: theme.textTheme.bodyMedium),
                  ),
                  const SizedBox(height: 8),
                ],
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
        if (widget.raised.isNotEmpty || widget.raisedOwn.isNotEmpty || widget.raisedOptions.isNotEmpty)
          TextButton(
            key: const ValueKey('raise-back'),
            onPressed: () => Navigator.of(context).pop(const RaiseBack()),
            child: const Text('Take the new prices back'),
          ),
        TextButton(
          key: const ValueKey('raise-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('raise-show'),
          onPressed: by == null ? null : _show,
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
