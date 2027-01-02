/// What the kitchen is out of (docs/eighty-six.md), as the app reads it: how a size or a choice stands, the
/// choices the menu has beside its dishes, and what was saved on the device as it stands by now. Nothing here is
/// drawn and nothing is marked: the box for that is `screens/menu/eighty_six_dialog.dart`.
library;

import 'dart:collection';

import 'menu.dart';

/// How a size or a choice stands: on sale, out until the night is over, or out until somebody brings it back.
enum Standing {
  onSale('On sale'),
  today('Out today'),
  stays('Stays out');

  const Standing(this.label);

  /// As the hub says it: [status], and [until] where it is on sale again by itself.
  factory Standing.of(String status, DateTime? until) =>
      status == 'available' ? onSale : (until == null ? stays : today);

  final String label;
}

/// A row of the 86 board: a size or a choice that is sold out, or a dish with a number left.
class BoardRow {
  const BoardRow({
    required this.targetId,
    required this.name,
    required this.status,
    this.by,
    this.left,
    this.total,
    this.until,
    this.timed = false,
    this.groups = const [],
    this.also = const [],
  });

  factory BoardRow.fromJson(Map<String, dynamic> json) => BoardRow(
    targetId: json['target_id'] as String,
    name: json['name'] as String? ?? '',
    status: json['status'] as String? ?? 'sold_out',
    by: json['by'] as String?,
    left: json['left'] as int?,
    total: json['total'] as int?,
    until: DateTime.tryParse(json['until'] as String? ?? ''),
    timed: json.containsKey('until'),
    groups: List<String>.from(json['groups'] as List? ?? const []),
    also: List<String>.from(json['also'] as List? ?? const []),
  );

  final String targetId;
  final String name;
  final String status;

  /// Who set it, when the screen that did said so.
  final String? by;

  /// How many are left of the [total] that was typed; both null for a dish that was marked sold out by hand.
  final int? left;
  final int? total;

  /// When it ends by itself; null where somebody has to bring it back. Only a [timed] row says either: a hub
  /// older than that never said when.
  final DateTime? until;
  final bool timed;

  /// For a choice: the names of the groups it is out in, and the ids of the same choice in the others of them,
  /// which come back with it.
  final List<String> groups;
  final List<String> also;

  bool get soldOut => status != 'available';
  bool get counted => left != null;

  /// What the board says about it, in the words of the buttons that marked it ([Standing]): "Out today",
  /// "Stays out · in Rice, Lunch Rice", "Out today · all 12 sold", "3 of 12 left".
  String get said {
    if (!soldOut) return total == null ? '$left left' : '$left of $total left';
    return [
      !timed ? 'Sold out' : Standing.of(status, until).label,
      if (counted && total != null) 'all $total sold',
      if (groups.isNotEmpty) 'in ${groups.join(', ')}',
    ].join(' · ');
  }
}

/// A choice that is only a word (brown rice, cucumber), in one of the groups dishes ask. A choice that is a dish
/// (the soup with a lunch special) is none of these: what runs out is the dish.
class MenuChoice {
  const MenuChoice({
    required this.optionId,
    required this.name,
    required this.group,
    this.status = 'available',
    this.until,
  });

  factory MenuChoice.fromJson(Map<String, dynamic> json) => MenuChoice(
    optionId: json['option_id'] as String,
    name: json['name'] as String? ?? '',
    group: json['group'] as String? ?? '',
    status: json['status'] as String? ?? 'available',
    until: DateTime.tryParse(json['until'] as String? ?? ''),
  );

  final String optionId;
  final String name;

  /// The group it stands in, by name: "Rice", "Lunch Rice", "Sushi options".
  final String group;
  final String status;

  /// When it is on sale again by itself; null where somebody has to bring it back, and while it is on sale.
  final DateTime? until;

  bool get available => status == 'available';
}

/// The menus open now, with the choices their dishes ask for.
class Menus extends UnmodifiableListView<Menu> {
  Menus(super.menus, {this.choices = const []});

  factory Menus.fromJson(Map<String, dynamic> json) => Menus(
    [for (final m in json['menus'] as List) Menu.fromJson(m as Map<String, dynamic>)],
    choices: [for (final c in json['choices'] as List? ?? const []) MenuChoice.fromJson(c as Map<String, dynamic>)],
  );

  /// Group after group, as the menu has them. None from a hub older than them, which has no screen mark one.
  final List<MenuChoice> choices;

  late final _choice = {for (final choice in choices) choice.optionId: choice};
  late final _byName = () {
    final byName = <String, List<MenuChoice>>{};
    for (final choice in choices) {
      byName.putIfAbsent(choice.name.toLowerCase(), () => []).add(choice);
    }
    return byName;
  }();

  /// Each choice once, with everywhere it stands: the same brown rice comes with a dinner, with a lunch and in a
  /// roll, and each of those is a choice of its own to the hub.
  Iterable<List<MenuChoice>> get choicesByName => _byName.values;

  /// Everywhere the choice [optionId] stands: itself, then every other choice of its name. Empty for one the menu
  /// does not list here.
  List<MenuChoice> places(String optionId) {
    final one = _choice[optionId];
    if (one == null) return const [];
    return [one, ..._byName[one.name.toLowerCase()]!.where((other) => !identical(other, one))];
  }

  Iterable<MenuEntry> get _entries => expand((menu) => menu.sections).expand((section) => section.allEntries);
  late final _tile = {
    for (final entry in _entries)
      for (final size in entry.variants) size.variantId: entry,
  };

  /// The dish [option] is, as the tile that sells that size of it has it; null for a choice that is only a word, and
  /// for a size that no tile of a menu open now has (the chicken of a combination).
  MenuEntry? dishOf(OptionDetail option) => _tile[option.linkedVariant];

  /// [tile] as the menus have it now: one that was held a while ago may have been marked at another screen since.
  MenuEntry standing(MenuEntry tile) => _tile[tile.variants.firstOrNull?.variantId] ?? tile;

  /// Whether [option] can be marked sold out, or brought back: a dish on a menu open now, or a choice the hub lists.
  bool marks(OptionDetail option) => option.isDish ? dishOf(option) != null : _choice.containsKey(option.optionId);

  /// Whether each size and each choice can be sold, by its id.
  late final Map<String, bool> onSale = {
    for (final choice in choices) choice.optionId: choice.available,
    for (final entry in _entries)
      for (final size in entry.variants) size.variantId: size.available,
  };

  /// The sizes that are out because the last one is sold, and not because somebody marked them: the number left that
  /// was typed is at zero. A line that has one can still be changed, since it gives its own back first.
  late final Set<String> allSold = {
    for (final entry in _entries)
      for (final size in entry.variants)
        if (size.left == 0) size.variantId,
  };
}

/// [groups] with what was marked since they were read: [onSale] says by id whether a size or a choice can be sold
/// now. A choice that is a dish goes by its dish. What [onSale] does not name stays as it was read.
List<GroupDetail> marked(List<GroupDetail> groups, Map<String, bool> onSale) => [
  for (final g in groups)
    GroupDetail(
      groupId: g.groupId,
      name: g.name,
      minSelect: g.minSelect,
      maxSelect: g.maxSelect,
      freeCount: g.freeCount,
      allowQuantity: g.allowQuantity,
      words: g.words,
      options: [
        for (final o in g.options)
          OptionDetail(
            optionId: o.optionId,
            name: o.name,
            price: o.price,
            isDefault: o.isDefault,
            status: _status(o.status, onSale[o.linkedVariant ?? o.optionId]),
            takesFree: o.takesFree,
            linkedItem: o.linkedItem,
            linkedVariant: o.linkedVariant,
            groups: marked(o.groups, onSale),
            maxQty: o.maxQty,
          ),
      ],
    ),
];

/// [marked] for a whole dish, its sizes as well.
ItemDetail markedDish(ItemDetail dish, Map<String, bool> onSale) => ItemDetail(
  item: dish.item,
  name: dish.name,
  secondName: dish.secondName,
  asksPrice: dish.asksPrice,
  asksName: dish.asksName,
  taxClass: dish.taxClass,
  course: dish.course,
  groups: marked(dish.groups, onSale),
  variants: [for (final size in dish.variants) markedSize(size, onSale)],
);

/// [marked] for a size.
VariantOffer markedSize(VariantOffer size, Map<String, bool> onSale) => VariantOffer(
  variantId: size.variantId,
  name: size.name,
  price: size.price,
  status: _status(size.status, onSale[size.variantId]),
  left: size.left,
  counts: size.counts,
  until: size.until,
  timed: size.timed,
);

String _status(String read, bool? now) => switch (now) {
  null => read,
  true => 'available',
  false => read == 'available' ? 'sold_out' : read,
};

/// A saved answer of the hub as it stands at [now] (the hub's clock, in milliseconds): what was marked until a
/// time that is past is on sale again, and a number left is gone. The hub says so itself whenever it answers.
/// This is for the copy on the device, which would keep last night's brown rice sold out for as long as no hub
/// answers.
Map<String, dynamic> asOf(Map<String, dynamic> json, int now) {
  Object? read(Object? value) => switch (value) {
    final List<dynamic> list => [for (final one in list) read(one)],
    final Map<String, dynamic> map => {
      for (final MapEntry(:key, :value) in map.entries) key: read(value),
      if (_over(map['until'], now)) ...{
        'status': 'available',
        'until': null,
        if (map.containsKey('left')) 'left': null,
      },
    },
    _ => value,
  };
  return read(json)! as Map<String, dynamic>;
}

bool _over(Object? until, int now) {
  final ends = until is String ? DateTime.tryParse(until) : null;
  return ends != null && ends.millisecondsSinceEpoch <= now;
}
