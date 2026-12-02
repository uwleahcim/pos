part of '../menu_editor.dart';

/// Whether a dish's price is typed when it is rung (`attrs.asks_price`; a dish that asks its name asks its
/// price as well), and whether its name is typed too (`attrs.asks_name`: an off-menu dish).
bool asksPrice(Map<String, dynamic> item) => _attrs(item)['asks_price'] == true || asksName(item);
bool asksName(Map<String, dynamic> item) => _attrs(item)['asks_name'] == true;

Map<String, dynamic> _attrs(Map<String, dynamic> item) => (item['attrs'] as Map?)?.cast<String, dynamic>() ?? const {};

/// Sets what a dish asks to be typed, leaving the rest of its `attrs` as they are. A dish that asks nothing
/// carries neither key, as before there was anything to ask.
void setAsks(Map<String, dynamic> item, {required bool price, required bool name}) {
  item['attrs'] = <String, dynamic>{
    for (final e in _attrs(item).entries)
      if (e.key != 'asks_price' && e.key != 'asks_name') e.key: e.value,
    if (price || name) 'asks_price': true,
    if (name) 'asks_name': true,
  };
}

/// How many dishes one dish can suggest (the hub's `GOES_WITH_MOST`): two rows of tiles on a phone.
const goesWithMost = 4;

/// The dishes a dish goes with (`attrs.goes_with`: item codes, in the order the order screen shows them once
/// the dish is rung; docs/goes-with.md). Only dishes the catalog still has, never the dish itself and none
/// twice, and no more than [goesWithMost]: what the hub would make of the list.
List<String> goesWith(MenuCatalog catalog, Map<String, dynamic> item) {
  final named = _attrs(item)['goes_with'];
  if (named is! List) return const [];
  final out = <String>[];
  for (final code in named) {
    if (code is! String || code == item['code'] || out.contains(code)) continue;
    if (catalog.get('item', code) != null) out.add(code);
  }
  return out.length > goesWithMost ? out.sublist(0, goesWithMost) : out;
}

/// Sets the dishes a dish goes with, leaving the rest of its `attrs` as they are. A dish that goes with
/// nothing carries no key, as before there was anything to go with.
void setGoesWith(Map<String, dynamic> item, List<String> codes) {
  item['attrs'] = <String, dynamic>{
    for (final e in _attrs(item).entries)
      if (e.key != 'goes_with') e.key: e.value,
    if (codes.isNotEmpty) 'goes_with': [...codes],
  };
}

/// Every dish by its code, for picking a whole dish and not one of its sizes: "Name · Category", in the
/// catalog's order, without [except].
Map<String, String> wholeDishes(MenuCatalog catalog, {Set<String> except = const {}}) => {
  for (final category in catalog.categories())
    for (final item in catalog.itemsIn(category['code'] as String))
      if (!except.contains(item['code'])) item['code'] as String: '${nameOf(item)} · ${nameOf(category)}',
};
