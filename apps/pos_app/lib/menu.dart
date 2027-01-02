/// The menu as the backend shows it. The app displays it and sends choices back; it never prices anything.
library;

import 'dart:convert';

import 'money.dart';

export 'eighty_six.dart';

class VariantOffer {
  const VariantOffer({
    required this.variantId,
    required this.name,
    required this.price,
    required this.status,
    this.left,
    this.counts = false,
    this.until,
    this.timed = false,
  });

  factory VariantOffer.fromJson(Map<String, dynamic> json) => VariantOffer(
    variantId: json['variant_id'] as String,
    name: json['name'] as String? ?? '',
    price: json['price'] as String? ?? '0.00',
    status: json['status'] as String? ?? 'available',
    left: json['left'] as int?,
    counts: json.containsKey('left'),
    until: DateTime.tryParse(json['until'] as String? ?? ''),
    timed: json.containsKey('until'),
  );

  final String variantId;
  final String name;
  final String price;
  final String status;

  /// How many more of it can be sold tonight, where someone typed a number left: every one sold takes it
  /// down and at zero the hub marks it sold out. Null when nobody is counting it.
  final int? left;

  /// The hub keeps numbers left at all: it says `left` for every size, null where there is none. An older
  /// hub says nothing, and the 86 sheet then offers no number to type.
  final bool counts;

  /// When it is on sale again by itself, or its number clears; null where somebody has to bring it back, and
  /// for a size nothing was marked on.
  final DateTime? until;

  /// The hub can mark a size sold out for today only: it says `until` for every size. An older hub says
  /// nothing, and a size marked there stays out until it is brought back.
  final bool timed;

  bool get available => status == 'available';
}

/// What a tile and a size button show in place of a price for a dish whose price is typed when it is rung.
const askedLabel = 'Ask';

class MenuEntry {
  const MenuEntry({
    required this.entryId,
    required this.item,
    required this.name,
    required this.variants,
    this.number,
    this.secondName,
    this.kitchenName,
    this.hasOptions = false,
    this.needsChoice = false,
    this.tags = const [],
    this.asksPrice = false,
    this.asksName = false,
    this.goesWith = const [],
    this.taxClass,
    this.course,
  });

  factory MenuEntry.fromJson(Map<String, dynamic> json) {
    final variants = (json['variants'] as List? ?? const [])
        .map((v) => VariantOffer.fromJson(v as Map<String, dynamic>))
        .toList();
    final hasOptions = json['has_options'] as bool? ?? false;
    return MenuEntry(
      entryId: json['entry_id'] as String,
      item: json['item'] as String,
      name: json['name'] as String? ?? '',
      number: json['number'] as String?,
      secondName: json['second_name'] as String?,
      kitchenName: json['kitchen_name'] as String?,
      hasOptions: hasOptions,
      // an older hub does not say: then assume a tap asks whenever there is anything to ask
      needsChoice: json['needs_choice'] as bool? ?? (hasOptions || variants.length > 1),
      tags: List<String>.from(json['tags'] as List? ?? const []),
      variants: variants,
      asksName: json['asks_name'] as bool? ?? false,
      asksPrice: (json['asks_price'] as bool? ?? false) || (json['asks_name'] as bool? ?? false),
      goesWith: [
        for (final code in json['goes_with'] as List? ?? const [])
          if (code is String) code,
      ],
      taxClass: json['tax_class'] is String && (json['tax_class'] as String).isNotEmpty
          ? json['tax_class'] as String
          : null,
      course: json['course'] is String && (json['course'] as String).isNotEmpty ? json['course'] as String : null,
    );
  }

  /// A line's dish when only its item is known (reopening a line from an order).
  factory MenuEntry.fromDetail(ItemDetail detail, {String? entryId}) => MenuEntry(
    entryId: entryId ?? '',
    item: detail.item,
    name: detail.name,
    secondName: detail.secondName,
    hasOptions: true,
    needsChoice: true,
    variants: detail.variants,
    asksPrice: detail.asksPrice,
    asksName: detail.asksName,
    taxClass: detail.taxClass,
    course: detail.course,
  );

  final String entryId;
  final String item;
  final String name;
  final String? number;
  final String? secondName;

  /// What the kitchen's ticket calls the dish, when that is not its name (`腰果蝦 SHMP CASHEW r`): the search
  /// finds a dish by it too. An older hub does not say.
  final String? kitchenName;
  final bool hasOptions;

  /// A tap has to ask something (a size, a required choice with no default) before the dish can go on the
  /// check. The tile shows its customize mark only then: a dish whose rice simply defaults says nothing.
  final bool needsChoice;
  final List<String> tags;
  final List<VariantOffer> variants;

  /// The dish has no price of its own: whoever rings it types the price (a market price). An older hub
  /// does not say, and has no such dish.
  final bool asksPrice;

  /// An off-menu dish (Open Food): whoever rings it types what it is, and its price.
  final bool asksName;

  /// The dishes the menu says go with this one, by item code in the order a manager put them in the menu
  /// editor: once this dish is rung, the order screen shows them as tiles under the dishes, one tap each
  /// (docs/goes-with.md). Empty for most dishes, and from an older hub, which does not say.
  final List<String> goesWith;

  /// The class the dish is taxed as (the menu's `tax_class`: food, an alcoholic drink, a gift card). A dish
  /// with nothing to ask is rung with one tap and its [ItemDetail] is never read, so this is where the
  /// screen learns it for its own total before the hub has priced the line. Null from a hub that does not
  /// say it on a tile; the dish is then taxed as food until the hub answers, as it was.
  final String? taxClass;

  /// The course the menu serves the dish in (docs/own-course.md): its own, or its category's, by the id of
  /// one of the location's courses. Rung in on a table's check with no course picked, the dish goes there
  /// (`Coursing.goesTo`). Null for a dish nobody said one for, and from an older hub, which does not say.
  final String? course;

  /// One tap adds it: a single variant and no questions to ask.
  bool get quickAdd => !hasOptions && variants.length == 1 && !asksPrice;
  bool get available => variants.any((v) => v.available);

  /// The hub keeps numbers left (see [VariantOffer.counts]).
  bool get counts => variants.any((v) => v.counts);

  /// The number left the tile shows: the dish's own, or with several sizes the lowest among the ones on
  /// sale when every one of them is counted (one size counted and another not says nothing about the
  /// dish; the size buttons say it per size). Null when the tile has no number to show.
  int? get left {
    int? least;
    for (final v in variants) {
      if (!v.available) continue;
      final n = v.left;
      if (n == null) return null;
      if (least == null || n < least) least = n;
    }
    return least;
  }

  String get priceLabel {
    if (asksPrice) return askedLabel; // no price until it is typed
    if (variants.isEmpty) return '';
    if (variants.length == 1) return variants.first.price;
    return '${variants.first.price}+';
  }
}

class MenuSection {
  const MenuSection({
    required this.sectionId,
    required this.name,
    required this.entries,
    this.sections = const [],
    this.color,
    this.secondName,
  });

  factory MenuSection.fromJson(Map<String, dynamic> json) => MenuSection(
    sectionId: json['section_id'] as String,
    name: json['name'] as String? ?? '',
    secondName: json['second_name'] as String?,
    color: json['color'] as String?,
    entries: (json['entries'] as List? ?? const []).map((e) => MenuEntry.fromJson(e as Map<String, dynamic>)).toList(),
    sections: (json['sections'] as List? ?? const [])
        .map((s) => MenuSection.fromJson(s as Map<String, dynamic>))
        .toList(),
  );

  final String sectionId;
  final String name;

  /// The category's name in the other language (Chinese beside an English name), where the menu holds one.
  /// An older hub does not say.
  final String? secondName;

  /// The tile colour the menu gives this category (`#RRGGBB`), or null for one from the app's palette.
  final String? color;
  final List<MenuEntry> entries;
  final List<MenuSection> sections;

  /// This section's entries followed by its subsections', for a flat grid.
  List<MenuEntry> get allEntries => [...entries, for (final s in sections) ...s.allEntries];
}

class Menu {
  const Menu({required this.menu, required this.name, required this.sections});

  factory Menu.fromJson(Map<String, dynamic> json) => Menu(
    menu: json['menu'] as String,
    name: json['name'] as String? ?? '',
    sections: (json['sections'] as List? ?? const [])
        .map((s) => MenuSection.fromJson(s as Map<String, dynamic>))
        .toList(),
  );

  final String menu;
  final String name;
  final List<MenuSection> sections;
}

class OptionDetail {
  const OptionDetail({
    required this.optionId,
    required this.name,
    required this.price,
    required this.isDefault,
    required this.status,
    this.linkedItem,
    this.linkedVariant,
    this.groups = const [],
    this.maxQty,
  });

  factory OptionDetail.fromJson(Map<String, dynamic> json) => OptionDetail(
    maxQty: json['max_qty'] as int?,
    optionId: json['option_id'] as String,
    name: json['name'] as String? ?? '',
    price: json['price'] as String? ?? '0.00',
    isDefault: json['is_default'] as bool? ?? false,
    status: json['status'] as String? ?? 'available',
    linkedItem: json['linked_item'] as String?,
    linkedVariant: json['linked_variant'] as String?,
    groups: (json['groups'] as List? ?? const []).map((g) => GroupDetail.fromJson(g as Map<String, dynamic>)).toList(),
  );

  final String optionId;
  final String name;

  /// What choosing it adds to the dish: for a choice that is a dish, what the slot charges for it.
  final String price;
  final bool isDefault;
  final String status;

  /// The dish this choice is (the soup with a lunch special, a roll of the maki combination), when it is one.
  final String? linkedItem;

  /// And the size of it: what is sold out when this choice is.
  final String? linkedVariant;

  /// That dish's own choices, asked one level down once the option is chosen.
  final List<GroupDetail> groups;

  /// How many of it one dish takes, in a group that takes several of the same choice; null for no limit.
  final int? maxQty;

  bool get available => status == 'available';
  bool get free => Dec.tryParse(price)?.isZero ?? false;
  bool get isDish => linkedItem != null;
}

class GroupDetail {
  const GroupDetail({
    required this.groupId,
    required this.name,
    required this.minSelect,
    required this.options,
    this.maxSelect,
    this.allowQuantity = false,
    this.words = const {},
  });

  factory GroupDetail.fromJson(Map<String, dynamic> json) => GroupDetail(
    allowQuantity: json['allow_quantity'] as bool? ?? false,
    words: {
      for (final e in (json['words'] as Map? ?? const {}).entries) '${e.key}': Dec.tryParse('${e.value}') ?? Dec.one,
    },
    groupId: json['group_id'] as String,
    name: json['name'] as String? ?? '',
    minSelect: json['min_select'] as int? ?? 0,
    maxSelect: json['max_select'] as int?,
    options: (json['options'] as List? ?? const [])
        .map((o) => OptionDetail.fromJson(o as Map<String, dynamic>))
        .toList(),
  );

  final String groupId;
  final String name;
  final int minSelect;
  final int? maxSelect;
  final List<OptionDetail> options;

  /// The same choice can go on a dish several times (two chicken fingers on an appetizer platter); each one
  /// counts toward [minSelect] and [maxSelect].
  final bool allowQuantity;

  /// What each one-tap word charges on this group's choices, as times the option's price (the hub's `words`):
  /// 2 for an Extra that charges the option again. Empty from a hub older than the rule, where every word but
  /// "no" charges the option once. Each is kept exactly as the hub wrote it: 1.15 is 1.15, and not the
  /// nearest thing a `double` holds.
  final Map<String, Dec> words;

  /// How many times its price a choice of this group costs with [word] on it: nothing with "no", once with
  /// no word, and what the menu says for Extra, On the side and Light.
  Dec factor(String? word) => word == null ? Dec.one : (word == 'no' ? Dec.zero : words[word] ?? Dec.one);

  bool get single => maxSelect == 1;
  bool get required => minSelect > 0;
}

class ItemDetail {
  const ItemDetail({
    required this.item,
    required this.name,
    required this.variants,
    required this.groups,
    this.secondName,
    this.asksPrice = false,
    this.asksName = false,
    this.taxClass,
    this.course,
  });

  factory ItemDetail.fromJson(Map<String, dynamic> json) => ItemDetail(
    item: json['item'] as String,
    name: json['name'] as String? ?? '',
    secondName: json['second_name'] as String?,
    taxClass: json['tax_class'] as String?,
    course: json['course'] is String && (json['course'] as String).isNotEmpty ? json['course'] as String : null,
    asksName: json['asks_name'] as bool? ?? false,
    asksPrice: (json['asks_price'] as bool? ?? false) || (json['asks_name'] as bool? ?? false),
    variants: (json['variants'] as List? ?? const [])
        .map((v) => VariantOffer.fromJson(v as Map<String, dynamic>))
        .toList(),
    groups: (json['groups'] as List? ?? const []).map((g) => GroupDetail.fromJson(g as Map<String, dynamic>)).toList(),
  );

  final String item;
  final String name;
  final String? secondName;
  final List<VariantOffer> variants;
  final List<GroupDetail> groups;

  /// See [MenuEntry.asksPrice] and [MenuEntry.asksName].
  final bool asksPrice;
  final bool asksName;

  /// The class the dish is taxed as (the menu's `tax_class`: "prepared_food", "alcohol", "gift_card"), so a
  /// check priced on this screen while no hub answers taxes it as the hub will. Null where the menu on
  /// disk is from a hub that did not say.
  final String? taxClass;

  /// The course the menu serves the dish in, as its tile says it ([MenuEntry.course]).
  final String? course;
}

/// The one-tap instructions a choice can carry, as the backend spells them, with the word shown for each.
const instructions = {'no': 'No', 'extra': 'Extra', 'side': 'On the side', 'light': 'Light'};

/// What [qty] of [option] adds to one of the dish with [word] on it, in cents, as the hub charges it: nothing
/// for a free choice or one marked "no", and the word's factor in its group for the others ("extra shrimp"
/// charges the shrimp again). A choice that is a dish is never charged again for its word.
///
/// Rounded where the hub rounds (pos.menu.engine): the price of so many to the cent, then that times the
/// word's factor to the cent, a half going up each time, and never through a `double`.
int choiceCents(GroupDetail group, OptionDetail option, String? word, [int qty = 1]) {
  if (option.free || word == 'no') return 0;
  final all = cents(option.price) * qty;
  if (word == null || option.isDish) return all;
  return (Dec.cents(all) * group.factor(word)).cents;
}

/// [choiceCents] as the app writes money: "6.00".
String choicePrice(GroupDetail group, OptionDetail option, String? word, [int qty = 1]) =>
    money(choiceCents(group, option, word, qty));

/// What was chosen on a dish: the options picked in each of its groups, the word on any of them, and, for a
/// choice that is itself a dish (the soup with a lunch special, each roll of a maki combination), the choices
/// made on that dish, one level down. A screen asks a dish's choices the same way at every level.
class Choices {
  Choices({
    Map<String, List<String>>? selections,
    Map<String, String>? prefixes,
    Map<String, Choices>? nested,
    Map<String, int>? quantities,
    this.notes,
  }) : selections = selections ?? {},
       prefixes = prefixes ?? {},
       nested = nested ?? {},
       quantities = quantities ?? {};

  final Map<String, List<String>> selections; // group id -> option ids

  /// An instruction on a chosen option (option id -> no | extra | side | light): "no peanuts" without an
  /// option of its own. The backend prints it in front of the kitchen label and makes a "no" free.
  final Map<String, String> prefixes;

  /// The choices on the dish behind a chosen option, by option id; sent as the selection's `children`.
  final Map<String, Choices> nested;

  /// A note to the kitchen on the dish these choices are on: the line's `notes` on the order line, a
  /// selection's `notes` on a dish chosen as a choice ("no sesame" on a roll of the maki combination). The
  /// kitchen prints it with that dish and the check shows it under it.
  String? notes;

  /// How many of a chosen option, where it is more than one (option id -> count): two chicken fingers on an
  /// appetizer platter. Sent as the selection's `qty`; only a group that takes quantities fills it.
  final Map<String, int> quantities;

  bool picked(String groupId, String optionId) => selections[groupId]?.contains(optionId) ?? false;

  /// How many of [optionId] are on the line once it is picked.
  int qty(String optionId) => quantities[optionId] ?? 1;

  /// What a group's picks count for toward its least and most: each choice times how many of it.
  int units(String groupId) => (selections[groupId] ?? const <String>[]).fold(0, (n, id) => n + qty(id));

  /// How many of a group's most its picks take up: a choice marked "no" takes no place, so the platter's crab
  /// rangoon marked "no" leaves room for a second chicken finger.
  int taken(String groupId) =>
      (selections[groupId] ?? const <String>[]).fold(0, (n, id) => n + (prefixes[id] == 'no' ? 0 : qty(id)));

  /// Whether [group] has room for one more pick.
  bool room(GroupDetail group) => group.maxSelect == null || taken(group.groupId) < group.maxSelect!;

  /// Whether one more of [option], already on the line, can go on it: the group takes quantities, has room,
  /// the option is under its own limit, it is not sold out since, and it is not marked "no" (none of it,
  /// however many).
  bool canAddOne(GroupDetail group, OptionDetail option) =>
      group.allowQuantity &&
      option.available &&
      picked(group.groupId, option.optionId) &&
      prefixes[option.optionId] != 'no' &&
      (option.maxQty == null || qty(option.optionId) < option.maxQty!) &&
      room(group);

  /// One more of a choice already on the line; false when it cannot take another.
  bool addOne(GroupDetail group, OptionDetail option) {
    if (!canAddOne(group, option)) return false;
    quantities[option.optionId] = qty(option.optionId) + 1;
    return true;
  }

  /// One fewer of a choice on the line; the last one takes the choice, and its word, off.
  void removeOne(GroupDetail group, String optionId) {
    final n = qty(optionId);
    if (n > 2) {
      quantities[optionId] = n - 1;
    } else if (n == 2) {
      quantities.remove(optionId);
    } else {
      selections[group.groupId] = [...?selections[group.groupId]]..remove(optionId);
      prefixes.remove(optionId);
    }
  }

  /// Forgets the counts and words of the choices no longer on the line in [group].
  void settle(GroupDetail group) {
    final kept = selections[group.groupId] ?? const <String>[];
    for (final o in group.options) {
      if (!kept.contains(o.optionId)) {
        prefixes.remove(o.optionId);
        quantities.remove(o.optionId);
      } else if (prefixes[o.optionId] == 'no') {
        quantities.remove(o.optionId);
      }
    }
  }

  /// Puts [optionId] on the line in [group] as a tap does: a single-pick group takes it alone, a multi-pick
  /// group adds it while there is room. A word on a choice that leaves the line goes with it.
  void take(GroupDetail group, String optionId) {
    final current = selections[group.groupId] ?? const <String>[];
    if (group.single) {
      selections[group.groupId] = [optionId];
    } else if (!current.contains(optionId) && room(group)) {
      selections[group.groupId] = [...current, optionId];
    }
    settle(group);
  }

  /// The choices on the dish behind [optionId], started empty when there are none yet.
  Choices inside(String optionId) => nested.putIfAbsent(optionId, Choices.new);

  /// The backend's `selections`: one entry per chosen option, with its word and the choices on its dish.
  List<Map<String, dynamic>> selectionsJson() => [
    for (final e in selections.entries)
      for (final option in e.value)
        {
          'group_id': e.key,
          'option_id': option,
          if (qty(option) > 1) 'qty': qty(option),
          if (prefixes[option] != null) 'prefix': prefixes[option],
          if (nested[option] case final inside? when inside.selections.isNotEmpty) 'children': inside.selectionsJson(),
          if (nested[option]?.notes case final notes? when notes.isNotEmpty) 'notes': notes,
        },
  ];

  /// Reads the backend's `selections` into this, children and all.
  void readSelections(List<dynamic>? list) {
    for (final s in list ?? const []) {
      final m = s as Map<String, dynamic>;
      final option = m['option_id'] as String;
      selections.putIfAbsent(m['group_id'] as String, () => []).add(option);
      if (m['prefix'] != null) prefixes[option] = m['prefix'] as String;
      if (m['qty'] case final int n when n > 1) quantities[option] = n;
      final children = m['children'] as List?;
      if (children != null && children.isNotEmpty) inside(option).readSelections(children);
      if (m['notes'] case final String notes when notes.isNotEmpty) inside(option).notes = notes;
    }
  }

  /// A copy deep enough to edit without touching this.
  Choices copyChoices() => Choices(
    selections: {
      for (final e in selections.entries) e.key: [...e.value],
    },
    prefixes: {...prefixes},
    nested: {for (final e in nested.entries) e.key: e.value.copyChoices()},
    quantities: {...quantities},
    notes: notes,
  );
}

/// What the customer chose for one line; the backend's `request` on `add_line`.
class LineRequest extends Choices {
  LineRequest({
    required this.variantId,
    this.entryId,
    super.selections,
    super.prefixes,
    super.nested,
    super.quantities,
    super.notes,
    this.price,
    this.name,
  });

  factory LineRequest.fromJson(Map<String, dynamic> json) => LineRequest(
    variantId: json['variant_id'] as String,
    entryId: json['entry_id'] as String?,
    notes: json['notes'] as String?,
    price: json['price']?.toString(),
    name: json['name'] as String?,
  )..readSelections(json['selections'] as List?);

  /// The same dish with the same choices, from a copy of [choices] when given (the tray's picks), and with
  /// what was typed for it, when the dish asks its price or its name.
  factory LineRequest.withChoices(String variantId, String? entryId, Choices choices, {String? price, String? name}) {
    final copy = choices.copyChoices();
    return LineRequest(
      variantId: variantId,
      entryId: entryId,
      selections: copy.selections,
      prefixes: copy.prefixes,
      nested: copy.nested,
      quantities: copy.quantities,
      notes: copy.notes,
      price: price,
      name: name,
    );
  }

  LineRequest copy() => LineRequest.withChoices(variantId, entryId, this, price: price, name: name);

  String variantId;
  final String? entryId;

  /// The price typed for a dish that asks its price ([MenuEntry.asksPrice]), in dollars ("18.50"); null for
  /// every other dish, whose price is the menu's. The hub refuses a price on a dish that does not ask.
  String? price;

  /// What was typed for an off-menu dish ([MenuEntry.asksName]): what the check, the bill and the kitchen's
  /// ticket call it.
  String? name;

  Map<String, dynamic> toJson() => {
    'variant_id': variantId,
    'entry_id': ?entryId,
    'selections': selectionsJson(),
    if (notes != null && notes!.isNotEmpty) 'notes': notes,
    'price': ?price,
    'name': ?name,
  };
}

/// Whether two requests are for the same dish made the same way, in whatever order they name the choices: what the
/// hub goes by where a line takes the place of another at its price (`same_choices`).
bool sameDish(LineRequest one, LineRequest other) {
  Object? inOrder(Object? said) => switch (said) {
    final List<dynamic> list => [for (final each in list) jsonEncode(inOrder(each))]..sort(),
    final Map<String, dynamic> map => {for (final MapEntry(:key, :value) in map.entries) key: inOrder(value)},
    _ => said,
  };
  return jsonEncode(inOrder(one.toJson())) == jsonEncode(inOrder(other.toJson()));
}

/// The price somebody typed for a dish, as the hub wants it ("18.50"), or null when it is not one the hub
/// would take: above zero (a free dish is a comp), at most 9999.99, in dollars and cents. A leading "\$" and
/// spaces are let through.
String? typedPrice(String text) {
  final said = text.trim().replaceFirst(RegExp(r'^\$\s*'), '');
  // digits and a point, as a price is typed: the reader would also take a sign and an exponent ("1e3")
  if (!RegExp(r'^[\d.]+$').hasMatch(said)) return null;
  final typed = typedCents(said, most: 999999);
  return typed == null || typed <= 0 ? null : money(typed);
}

/// The longest name the hub takes for an off-menu dish: about a line of a kitchen ticket.
const typedNameMax = 40;

/// A fresh [Choices] holding the menu's defaults for [groups].
Choices defaultChoices(List<GroupDetail> groups) {
  final choices = Choices();
  fillDefaults(groups, choices);
  return choices;
}

/// The required groups on a dish chosen as a choice that the menu's defaults do not answer: what choosing the
/// dish still has to ask. A dish whose defaults answer everything is simply chosen, as its tile would be, and
/// everything else on it waits behind a hold.
List<GroupDetail> openGroups(OptionDetail option) => [
  for (final g in option.groups)
    if (g.required && g.options.where((o) => o.isDefault && o.available).length < g.minSelect) g,
];

/// Whether every required group in [groups] has its picks, and there is all that was picked (or it is left off),
/// down through the dishes chosen as choices.
bool choicesComplete(List<GroupDetail> groups, Choices choices) {
  for (final g in groups) {
    final picked = choices.selections[g.groupId] ?? const <String>[];
    if (choices.units(g.groupId) < g.minSelect) return false;
    for (final o in g.options) {
      if (!picked.contains(o.optionId)) continue;
      if (!o.available && choices.prefixes[o.optionId] != 'no') return false;
      if (o.groups.isEmpty) continue;
      if (!choicesComplete(o.groups, choices.nested[o.optionId] ?? defaultChoices(o.groups))) return false;
    }
  }
  return true;
}

/// Puts the menu's defaults into [choices] for [groups]: what a dish comes with before anyone changes anything.
/// A default that is a dish brings that dish's own defaults one level down, unless choices were made on it.
void fillDefaults(List<GroupDetail> groups, Choices choices) {
  for (final g in groups) {
    final defaults = [
      for (final o in g.options)
        if (o.isDefault && o.available) o.optionId,
    ];
    if (defaults.isEmpty) continue;
    choices.selections[g.groupId] = defaults;
    for (final o in g.options) {
      if (defaults.contains(o.optionId) && o.groups.isNotEmpty && !choices.nested.containsKey(o.optionId)) {
        fillDefaults(o.groups, choices.inside(o.optionId));
      }
    }
  }
}

/// The choices on a dish as the check lists them before the hub has priced the line: every choice that is not
/// the menu's default or carries a word, with what it adds (a choice marked "no" is free and an Extra is
/// charged again where the menu says so, as the hub has it: [choiceCents]). A choice that is a dish is
/// followed by the changed choices on that dish and its note to the kitchen
/// one level deeper, and a dish the menu picked by default is listed when a choice on it changed, so the
/// change reads under its dish.
List<CheckModifier> pickedModifiers(List<GroupDetail> groups, Choices choices, {int depth = 0}) {
  final rows = <CheckModifier>[];
  for (final g in groups) {
    for (final o in g.options) {
      if (!choices.picked(g.groupId, o.optionId)) continue;
      final word = choices.prefixes[o.optionId];
      final dish = choices.nested[o.optionId];
      final inside = [
        if (o.groups.isNotEmpty) ...pickedModifiers(o.groups, dish ?? Choices(), depth: depth + 1),
        if (dish?.notes case final String notes when notes.isNotEmpty) CheckModifier(notes, depth: depth + 1),
      ];
      final n = choices.qty(o.optionId);
      if (word == null && o.isDefault && inside.isEmpty && n == 1) continue;
      final name = word == null ? o.name : '${instructions[word]} ${o.name}';
      rows.add(
        CheckModifier(
          n > 1 ? '${n}x $name' : name, // two of the same choice, as the hub lists them
          price: choicePrice(g, o, word, n),
          depth: depth,
        ),
      );
      rows.addAll(inside);
    }
  }
  return rows;
}

/// The backend's price for a configured line: what it costs and anything wrong with it.
class Priced {
  const Priced({
    required this.name,
    required this.unitPrice,
    required this.problems,
    this.estimated = false,
    this.taxClass,
  });

  factory Priced.fromJson(Map<String, dynamic> json) => Priced(
    name: json['name'] as String? ?? '',
    unitPrice: json['unit_price'] as String? ?? '0.00',
    taxClass: json['tax_class'] is String && (json['tax_class'] as String).isNotEmpty
        ? json['tax_class'] as String
        : null,
    problems: (json['problems'] as List? ?? const [])
        .map((p) => (p as Map<String, dynamic>)['message'] as String? ?? '')
        .toList(),
  );

  final String name;
  final String unitPrice;
  final List<String> problems;

  /// The class the dish is taxed as ([ItemDetail.taxClass]); null where nobody said.
  final String? taxClass;

  /// Worked out on this screen from the menu it has, because no backend answered (ADR 6).
  final bool estimated;

  bool get ok => problems.isEmpty;
}

/// One choice on a check line as the hub lists it: what it is called, the price of one, and what it adds
/// for the line's quantity. A choice that costs nothing ("No scallions", the rice a dish comes with) has no
/// amount to show. An older hub sends the label alone.
class CheckModifier {
  const CheckModifier(this.label, {this.price = '0.00', this.amount = '0.00', this.depth = 0});

  factory CheckModifier.fromJson(Object? json) {
    if (json is! Map) return CheckModifier(json?.toString() ?? '');
    final price = json['price']?.toString() ?? '0.00';
    return CheckModifier(
      json['label'] as String? ?? '',
      price: price,
      amount: json['amount']?.toString() ?? price,
      depth: json['depth'] as int? ?? 0,
    );
  }

  final String label;

  /// Of one; [amount] is for the line's quantity.
  final String price;
  final String amount;

  /// 0 for a choice on the dish; 1 for a choice on a choice that is a dish (the sauce on a roll of the maki
  /// combination), listed under it; and so on. The check indents each level.
  final int depth;

  /// As the hub writes one, and [CheckModifier.fromJson] reads it.
  Map<String, dynamic> toJson() => {'label': label, 'price': price, 'amount': amount, 'depth': depth};

  /// It costs something: the check shows its amount on its line.
  bool get charged => cents(price) != 0;
}

class CheckLine {
  const CheckLine({
    required this.lineId,
    required this.name,
    required this.qty,
    required this.total,
    this.seat,
    this.modifiers = const [],
    this.discount = '0.00',
    this.unitPrice,
    this.taxClass,
  });

  factory CheckLine.fromJson(Map<String, dynamic> json) => CheckLine(
    lineId: json['line_id'] as String,
    name: json['name'] as String? ?? '',
    qty: json['qty'] as int? ?? 1,
    total: json['total'] as String? ?? '0.00',
    seat: json['seat'] as int?,
    modifiers: [for (final m in json['modifiers'] as List? ?? const []) CheckModifier.fromJson(m)],
    discount: json['discount'] as String? ?? '0.00',
    unitPrice: json['unit_price'] as String?,
    taxClass: json['tax_class'] as String?,
  );

  final String lineId;
  final String name;
  final int qty;
  final String total;
  final int? seat;

  /// Its choices, each its own line on the check under the dish; [total] includes what they add.
  final List<CheckModifier> modifiers;

  /// What came off this line itself (a comp, a percentage or an amount on it); a check discount is its own row.
  final String discount;

  /// The price of one with its choices, as the hub sold it; null on a line priced on this screen.
  final String? unitPrice;

  /// The class the dish is taxed as; null where nobody said, and the hub then taxes it as food.
  final String? taxClass;

  bool get isDiscounted => discount != '0.00' && discount != '0';

  CheckLine withQty(int qty, String total, {String? discount, List<CheckModifier>? modifiers}) => CheckLine(
    lineId: lineId,
    name: name,
    qty: qty,
    total: total,
    seat: seat,
    modifiers: modifiers ?? this.modifiers,
    discount: discount ?? this.discount,
    unitPrice: unitPrice,
    taxClass: taxClass,
  );
}

/// A discount on the check as the backend applied it: its reason, who put it on and who approved it.
class CheckDiscount {
  const CheckDiscount({
    required this.discountId,
    required this.reason,
    required this.name,
    required this.kind,
    required this.value,
    required this.amount,
    this.lineId,
    this.note = '',
    this.appliedBy = '',
    this.approvedBy,
    this.points,
    this.notOn = const [],
    this.reward,
  });

  factory CheckDiscount.fromJson(Map<String, dynamic> json) => CheckDiscount(
    discountId: json['discount_id'] as String,
    reason: json['reason'] as String? ?? '',
    name: json['name'] as String? ?? json['reason'] as String? ?? '',
    kind: json['kind'] as String? ?? 'percent',
    value: json['value']?.toString() ?? '0',
    amount: json['amount'] as String? ?? '0.00',
    lineId: json['line_id'] as String?,
    note: json['note'] as String? ?? '',
    appliedBy: json['applied_by'] as String? ?? '',
    approvedBy: (json['approved_by'] as Map?)?['name'] as String?,
    points: json['points'] is num ? (json['points'] as num).toInt() : null,
    notOn: [
      for (final taxClass in json['not_on'] as List? ?? const [])
        if (taxClass is String) taxClass,
    ],
    reward: json['reward'] as String?,
  );

  final String discountId;
  final String reason;
  final String name;
  final String kind; // percent | amount | comp
  final String value;
  final String amount;
  final String? lineId;
  final String note;
  final String appliedBy;
  final String? approvedBy;

  /// Set on a discount that spends a guest's points (docs/points.md): how many it spends as the check
  /// stands. Null on every other discount.
  final int? points;

  /// The classes of dish it takes nothing off: a guest's points and alcoholic drinks, unless the owner said
  /// otherwise. Empty on a discount that comes off everything, and from a hub that does not say.
  final List<String> notOn;

  /// Set on points traded for a dish (docs/points.md): which reward. It pays for one of the dish.
  final String? reward;

  /// It spends a guest's points: the hub alone says what it takes off.
  bool get spendsPoints => reason == 'points';

  /// The same discount worked out again: its amount on the lines as they are now, and, after an edit, on
  /// the line that took its line's place.
  CheckDiscount withAmount(String amount, {String? lineId}) => CheckDiscount(
    discountId: discountId,
    reason: reason,
    name: name,
    kind: kind,
    value: value,
    amount: amount,
    lineId: lineId ?? this.lineId,
    note: note,
    appliedBy: appliedBy,
    approvedBy: approvedBy,
    points: points,
    notOn: notOn,
    reward: reward,
  );
}

/// A service charge on the check: automatic from the rules (a party's gratuity, a delivery fee) or put on by staff.
class CheckCharge {
  const CheckCharge({
    required this.chargeId,
    required this.name,
    required this.kind,
    required this.value,
    required this.amount,
    this.gratuity = false,
    this.automatic = false,
    this.taxed = false,
    this.appliedBy,
    this.taxClass,
  });

  factory CheckCharge.fromJson(Map<String, dynamic> json) => CheckCharge(
    chargeId: json['charge_id'] as String,
    name: json['name'] as String? ?? '',
    kind: json['kind'] as String? ?? 'amount',
    value: json['value']?.toString() ?? '0',
    amount: json['amount'] as String? ?? '0.00',
    gratuity: json['gratuity'] as bool? ?? false,
    automatic: json['automatic'] as bool? ?? false,
    taxed: json['taxed'] as bool? ?? false,
    appliedBy: json['applied_by'] as String?,
    taxClass: json['tax_class'] as String?,
  );

  final String chargeId;
  final String name;
  final String kind; // percent | amount
  final String value;
  final String amount;
  final bool gratuity;
  final bool automatic;
  final bool taxed;
  final String? appliedBy;

  /// The class it is taxed as, for a screen's own estimate; null for one that is not taxed, and from a hub
  /// that does not say (then [taxed] is all there is to go by).
  final String? taxClass;

  /// What a delivery costs the customer (docs/delivery.md, "The delivery fee"): picked with how the order
  /// leaves, not put on or taken off like a charge.
  bool get isDeliveryFee => chargeId == deliveryFee;

  /// The id the hub gives the row of that fee.
  static const deliveryFee = 'fee:delivery';

  CheckCharge withAmount(String amount) => CheckCharge(
    chargeId: chargeId,
    name: name,
    kind: kind,
    value: value,
    amount: amount,
    gratuity: gratuity,
    automatic: automatic,
    taxed: taxed,
    appliedBy: appliedBy,
    taxClass: taxClass,
  );
}

/// A charge the location puts on a check by itself, and where it stands on this one (docs/discounts.md, "A big
/// party's gratuity"). A screen works its own estimate from these while no hub answers, as from the [TaxTable].
class OwnCharge {
  const OwnCharge({required this.charge, this.minParty, this.stands = ''});

  /// The charges [value] lists, of what a hub sent or this device kept: one that says no name of its own is
  /// left out. Null where there is no list: a hub from before it, or a check that is not open.
  static List<OwnCharge>? listOf(Object? value) => value is! List
      ? null
      : [
          for (final row in value)
            if (row case {'charge_id': String _, 'name': String _})
              OwnCharge(
                charge: CheckCharge.fromJson({...row.cast<String, dynamic>(), 'automatic': true}),
                minParty: switch (row['min_party']) {
                  final int guests => guests,
                  _ => null,
                },
                stands: '${row['stands'] ?? ''}',
              ),
        ];

  /// The charge as it stands on a check, but for what it comes to there.
  final CheckCharge charge;

  /// From how many guests on; null: whatever the party.
  final int? minParty;

  /// On the check the hub answered with: `on`; `off`, taken off; `waits`, for as many guests as the check says
  /// it has, and nobody counted them; or `few`, for a larger party. Empty where no hub said.
  final String stands;

  String get chargeId => charge.chargeId;
  String get name => charge.name;
  bool get waits => stands == 'waits';

  /// Where it stands on a check that says [guests], of which somebody counted [counted]. One that was taken
  /// off stays off.
  OwnCharge at({required int guests, required int counted}) {
    final least = minParty ?? 0;
    final now = stands == 'off'
        ? stands
        : counted >= least
        ? 'on'
        : guests >= least
        ? 'waits'
        : 'few';
    return now == stands ? this : OwnCharge(charge: charge, minParty: minParty, stands: now);
  }
}

class TaxLine {
  const TaxLine({required this.name, required this.ratePct, required this.amount, this.component = ''});

  factory TaxLine.fromJson(Map<String, dynamic> json) => TaxLine(
    component: json['component'] as String? ?? '',
    name: json['name'] as String? ?? '',
    ratePct: json['rate_pct'] as String? ?? '',
    amount: json['amount'] as String? ?? '0.00',
  );

  /// The rate's code in the location's tax profile ("ma_meals"): what the hub's table of rates names it by.
  final String component;
  final String name;
  final String ratePct;
  final String amount;

  TaxLine withAmount(String amount) => TaxLine(component: component, name: name, ratePct: ratePct, amount: amount);
}

/// A payment as the backend's check lists it.
class CheckPayment {
  const CheckPayment({
    required this.paymentId,
    required this.method,
    required this.amount,
    this.tendered,
    this.by = '',
  });

  factory CheckPayment.fromJson(Map<String, dynamic> json) => CheckPayment(
    paymentId: json['payment_id'] as String,
    method: json['method'] as String? ?? 'cash',
    amount: json['amount']?.toString() ?? '0',
    tendered: json['tendered']?.toString(),
    by: json['by'] as String? ?? '',
  );

  final String paymentId;
  final String method;
  final String amount;
  final String? tendered;
  final String by;
}

/// The most checks one table splits into, as the hub has it.
const maxChecks = 20;

/// How a table pays (the order's `split`, as the hub reads it): `seat` a check for each seat, `dish` the
/// dishes put on checks by hand, `even` the total in [ways] equal parts; empty for one check.
class SplitMode {
  const SplitMode(this.by, [this.ways = 0]);

  /// What an order's `split` field or a check's `split` says; whatever cannot be read is one check.
  factory SplitMode.of(Object? said) {
    if (said is! Map) return one;
    final by = said['by'];
    if (by == 'seat' || by == 'dish') return SplitMode(by as String);
    final ways = said['ways'];
    if (by == 'even' && ways is int && ways >= 2 && ways <= maxChecks) return SplitMode('even', ways);
    return one;
  }

  static const one = SplitMode('');

  final String by;
  final int ways;

  bool get isOne => by.isEmpty;
  bool get isEven => by == 'even';

  /// By seat or by hand: the dishes themselves are on separate checks.
  bool get byDishes => by == 'seat' || by == 'dish';

  Map<String, dynamic>? toJson() => isOne ? null : {'by': by, if (isEven) 'ways': ways};

  @override
  bool operator ==(Object other) => other is SplitMode && other.by == by && other.ways == ways;

  @override
  int get hashCode => Object.hash(by, ways);
}

/// One check of a split table as the hub reckons it: its dishes (a shared dish with this check's part of
/// it) and what it comes to with its part of every discount, charge and the tax.
class CheckPart {
  const CheckPart({
    required this.number,
    required this.total,
    this.lines = const [],
    this.paid = '0.00',
    this.due = '0.00',
  });

  factory CheckPart.fromJson(Map<String, dynamic> json) => CheckPart(
    number: (json['check'] as num?)?.toInt() ?? 0,
    total: json['total'] as String? ?? '0.00',
    lines: [
      for (final line in json['lines'] as List? ?? const [])
        if (line is Map<String, dynamic>)
          (
            lineId: line['line_id'] as String? ?? '',
            shared: [
              for (final n in line['shared'] as List? ?? const [])
                if (n is int) n,
            ],
            total: line['total'] as String? ?? '0.00',
          ),
    ],
    paid: json['paid'] as String? ?? '0.00',
    due: json['due'] as String? ?? json['total'] as String? ?? '0.00',
  );

  final int number;
  final String total;

  /// Each dish on this check: the other checks it is shared with, and this check's part of it.
  final List<({String lineId, List<int> shared, String total})> lines;
  final String paid;
  final String due;

  CheckPart withPaid({required String paid, required String due}) =>
      CheckPart(number: number, total: total, lines: lines, paid: paid, due: due);
}

/// A check a manager marked exempt from sales tax: who it is for, under which certificate, who approved,
/// and the tax that was not charged. Only the hub writes one, after the manager's PIN.
class TaxExempt {
  const TaxExempt({
    required this.organisation,
    required this.certificate,
    this.approvedBy = '',
    this.by = '',
    this.tax = '0.00',
  });

  /// The longest name and certificate number the hub takes.
  static const organisationMax = 60;
  static const certificateMax = 40;

  /// What the hub says of a check's exemption, or null for a check that pays its tax.
  static TaxExempt? of(Object? json) {
    if (json is! Map) return null;
    final organisation = json['organisation']?.toString() ?? '';
    if (organisation.isEmpty) return null;
    return TaxExempt(
      organisation: organisation,
      certificate: json['certificate']?.toString() ?? '',
      approvedBy: json['approved_by']?.toString() ?? '',
      by: json['by']?.toString() ?? '',
      tax: json['tax']?.toString() ?? '0.00',
    );
  }

  final String organisation;
  final String certificate;
  final String approvedBy;
  final String by;

  /// The tax the check would have paid.
  final String tax;

  /// The same exemption with what the check would have paid worked out again.
  TaxExempt withTax(String tax) =>
      TaxExempt(organisation: organisation, certificate: certificate, approvedBy: approvedBy, by: by, tax: tax);
}

/// Which of a location's tax rates fall on which class of thing sold on a check, and how the cents are
/// rounded (the check's `tax_table`, written by the hub's `TaxProfile.table`): what a screen works its own
/// estimate from while no hub answers, the way the hub's `TaxProfile.compute` works the real one.
class TaxTable {
  const TaxTable({required this.rates, required this.classes, this.byLine = false});

  /// What a check says of its rates, or null from a hub that does not say.
  static TaxTable? of(Object? json) {
    if (json is! Map) return null;
    final rates = json['rates'], classes = json['classes'];
    if (rates is! List || classes is! Map) return null;
    return TaxTable(
      byLine: json['rounding'] == 'line',
      rates: [
        for (final rate in rates)
          if (rate is Map) TaxLine.fromJson(rate.cast<String, dynamic>()),
      ],
      classes: {
        for (final MapEntry(:key, :value) in classes.entries)
          if (value is List)
            '$key': [
              for (final code in value)
                if (code is String) code,
            ],
      },
    );
  }

  /// The rates in force on the check's day, in the order the tax lines come in (each at 0.00).
  final List<TaxLine> rates;

  /// For each class the location names: the rates ([TaxLine.component]) that tax it, none for an exempt one.
  final Map<String, List<String>> classes;

  /// Each dish's tax is rounded by itself and then added; otherwise each rate's tax is added exactly over
  /// the check and rounded once.
  final bool byLine;

  /// The rates that tax a dish or a charge of [taxClass]: its own; where the location does not name it,
  /// those of `default`; and none where there is no `default` either.
  List<String> ratesOn(String taxClass) => classes[taxClass] ?? classes['default'] ?? const [];

  /// The tax on [taxable], the class and the cents of each dish and of each charge that is taxed: a line
  /// for every rate that falls on any of it, in the order of [rates] (the hub's `TaxProfile.compute`).
  /// With nothing to tax it is the rates of `default` at 0.00, so an empty check still names its rates.
  /// Each tax is to the cent by [rule], the rule of the check it is worked out for.
  List<TaxLine> taxOn(List<(String, int)> taxable, [CentRule rule = CentRule.standard]) {
    final whole = <String, int>{}; // for each rate: the cents it falls on
    final each = <String, int>{}; // and its tax on each of them, rounded by itself and added up
    for (final (taxClass, amount) in taxable.isEmpty ? const [('default', 0)] : taxable) {
      for (final code in ratesOn(taxClass)) {
        final rate = rates.where((r) => r.component == code).firstOrNull;
        if (rate == null) continue;
        whole[code] = (whole[code] ?? 0) + amount;
        each[code] = (each[code] ?? 0) + percentOf(amount, rate.ratePct, rule);
      }
    }
    return [
      for (final rate in rates)
        if (whole.containsKey(rate.component))
          rate.withAmount(
            money(byLine ? each[rate.component]! : percentOf(whole[rate.component]!, rate.ratePct, rule)),
          ),
    ];
  }
}

/// What the table owes, as the backend adds it up. `taxLines` split the tax by jurisdiction for the back
/// office; screens and receipts show the single `tax` line.
class Check {
  const Check({
    required this.lines,
    required this.subtotal,
    required this.taxLines,
    required this.tax,
    required this.taxRatePct,
    required this.total,
    this.discounts = const [],
    this.discountTotal = '0.00',
    this.charges = const [],
    this.chargeTotal = '0.00',
    this.own,
    this.payments = const [],
    this.paid = '0.00',
    this.due = '0.00',
    this.estimated = false,
    this.split = SplitMode.one,
    this.parts = const [],
    this.splits = false,
    this.moves = false,
    this.holds = false,
    this.exempt,
    this.exempts = false,
    this.bags = false,
    this.taxTable,
    this.centRule = CentRule.standard,
  });

  factory Check.fromJson(Map<String, dynamic> json) => Check(
    lines: (json['lines'] as List? ?? const []).map((l) => CheckLine.fromJson(l as Map<String, dynamic>)).toList(),
    subtotal: json['subtotal'] as String? ?? '0.00',
    discounts: (json['discounts'] as List? ?? const [])
        .map((d) => CheckDiscount.fromJson(d as Map<String, dynamic>))
        .toList(),
    discountTotal: json['discount_total'] as String? ?? '0.00',
    charges: (json['charges'] as List? ?? const [])
        .map((c) => CheckCharge.fromJson(c as Map<String, dynamic>))
        .toList(),
    chargeTotal: json['charge_total'] as String? ?? '0.00',
    own: OwnCharge.listOf(json['charge_table']),
    taxLines: (json['tax_lines'] as List? ?? const []).map((t) => TaxLine.fromJson(t as Map<String, dynamic>)).toList(),
    tax: json['tax'] as String? ?? '0.00',
    taxRatePct: json['tax_rate_pct'] as String? ?? '',
    total: json['total'] as String? ?? '0.00',
    payments: (json['payments'] as List? ?? const [])
        .map((p) => CheckPayment.fromJson(p as Map<String, dynamic>))
        .toList(),
    paid: json['paid'] as String? ?? '0.00',
    due: json['due'] as String? ?? json['total'] as String? ?? '0.00',
    split: SplitMode.of(json['split']),
    parts: [
      for (final part in json['checks'] as List? ?? const [])
        if (part is Map<String, dynamic>) CheckPart.fromJson(part),
    ],
    splits: json.containsKey('checks'),
    moves: json['moves'] == true,
    holds: json['on_hold'] == true,
    exempt: TaxExempt.of(json['tax_exempt']),
    exempts: json['exempts'] == true,
    bags: json['bags'] == true,
    taxTable: TaxTable.of(json['tax_table']),
    centRule: CentRule.of(json['cent_rule']),
  );

  final List<CheckLine> lines;
  final String subtotal; // the lines before any discount
  final List<CheckDiscount> discounts;
  final String discountTotal;
  final List<CheckCharge> charges;
  final String chargeTotal;

  /// The charges the location puts on a check like this by itself, and where each stands on this one: what
  /// [estimateCheck] puts on and takes off as the party grows and shrinks. Null from a hub older than the list,
  /// where the estimate keeps the charges the hub had on, and on a check that is not open.
  final List<OwnCharge>? own;

  /// The ones that would be on if somebody had counted the guests: the check offers them (docs/discounts.md).
  Iterable<OwnCharge> get waiting => (own ?? const <OwnCharge>[]).where((c) => c.waits);
  final List<TaxLine> taxLines;
  final String tax;
  final String taxRatePct; // the combined rate, e.g. 7.00: customers see one tax line
  final String total;

  /// Counter mode pays before the kitchen sees the order; `due` is what is still owed.
  final List<CheckPayment> payments;
  final String paid;
  final String due;

  /// How much more was paid than the check comes to, or null: a dish that came off after it was paid for,
  /// or a payment two people took (docs/voids.md, "A check that is paid already").
  String? get over => cents(paid) > cents(total) ? money(cents(paid) - cents(total)) : null;

  /// Worked out on this device for lines the backend has not priced yet; replaced by its next answer.
  final bool estimated;

  /// A table that pays on several checks: how it is split and what each check comes to, as the hub
  /// reckons it. [parts] is empty while the table is one check, and on this device's own estimate.
  final SplitMode split;
  final List<CheckPart> parts;

  /// Whether the hub knows of splitting at all: one older than it sends no `checks`.
  final bool splits;

  /// Whether the hub can pass a dish from this check to another: one older than moving cannot, and the
  /// screen then offers no Move.
  final bool moves;

  /// Whether the hub keeps a dish back from a fire when asked to (docs/hold.md): one older than that would
  /// send it all the same, and the screen then offers no Hold.
  final bool holds;

  /// Set on a check a manager marked exempt from sales tax: [tax] is then nothing, and this says for whom.
  final TaxExempt? exempt;

  /// Whether the hub can mark a check tax exempt: one older than that cannot, and the screen does not offer it.
  final bool exempts;

  /// Whether the hub knows the bags of a to-go order (bags.dart): one older than that keeps no names for
  /// them and prints a bag as a seat, so the screen then offers no Bags.
  final bool bags;

  /// Which rates tax which class of dish on this check: what [estimateCheck] works the tax from. Null from
  /// a hub older than the table, where the estimate puts every rate on everything, as it always did.
  final TaxTable? taxTable;

  /// The rule a part of a cent is rounded by on this check, since it was opened (the hub's `cent_rule`,
  /// docs/rounding.md): what [estimateCheck] rounds by. The standard one from a hub that does not say.
  final CentRule centRule;

  /// This check with other money paid on it. What it comes to is not in question, and neither is what each of
  /// a split table's checks comes to.
  Check withPaid({required String paid, required String due}) => Check(
    lines: lines,
    subtotal: subtotal,
    discounts: discounts,
    discountTotal: discountTotal,
    charges: charges,
    chargeTotal: chargeTotal,
    own: own,
    taxLines: taxLines,
    tax: tax,
    taxRatePct: taxRatePct,
    total: total,
    payments: payments,
    paid: paid,
    due: due,
    estimated: estimated,
    split: split,
    parts: parts,
    splits: splits,
    moves: moves,
    holds: holds,
    exempt: exempt,
    exempts: exempts,
    bags: bags,
    taxTable: taxTable,
    centRule: centRule,
  );

  CheckPart? part(int number) {
    for (final p in parts) {
      if (p.number == number) return p;
    }
    return null;
  }

  CheckLine? line(String lineId) {
    for (final l in lines) {
      if (l.lineId == lineId) return l;
    }
    return null;
  }
}
