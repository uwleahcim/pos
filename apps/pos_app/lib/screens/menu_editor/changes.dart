part of '../menu_editor.dart';

/// A new size of a dish. [costs] where the hub keeps what a dish costs to make: only then does the size
/// carry the field, with nobody having said yet (a hub from before it refuses a field it does not know).
Map<String, dynamic> newVariant(String item, String code, String name, String price, int sort, {bool costs = false}) =>
    {
      'id': '$item:$code',
      'item': item,
      'code': code,
      'names': {'en': name},
      'base_price': price,
      'recipe_scale': '1',
      'component_overrides': <dynamic>[],
      'plu': null,
      'sort': sort,
      'active': true,
      if (costs) 'cost': null,
    };

Map<String, dynamic> newEntry(MenuCatalog catalog, String item, Map<String, dynamic> section, String number) {
  final menu = section['menu'] as String;
  var id = '$menu:${number.isNotEmpty ? number : item}';
  for (var n = 2; catalog.get('entry', id) != null; n++) {
    id = '$menu:${number.isNotEmpty ? number : item}-$n';
  }
  return {
    'id': id,
    'menu': menu,
    'section': section['id'],
    'item': item,
    'number': number.isEmpty ? null : number,
    'variants': null,
    'price_overrides': <String, dynamic>{},
    'availability': <String, dynamic>{},
    'visible': true,
    'featured': false,
    'display': <String, dynamic>{},
    'sort': catalog.all('entry').where((e) => e['section'] == section['id']).length,
  };
}

/// A category's new name goes onto its section of every menu it is on, because the order screen names a
/// category's tile from the section (docs/dish-names.md). A section that was given a name of its own keeps it.
void renameCategorySections(MenuCatalog catalog, String categoryKey, String locale, String? was, String? now) {
  for (final section in catalog.all('section').where((s) => s['id'] == '${s['menu']}/$categoryKey')) {
    final names = Map<String, dynamic>.from(section['names'] as Map? ?? const {});
    final has = names[locale] as String?;
    if (has != null && has != was) continue;
    if (now == null) {
      names.remove(locale);
    } else {
      names[locale] = now;
    }
    section['names'] = names;
  }
}

/// Puts a category on a menu, as the import does: a section `menu/category` named like the category, under
/// the category's parent when that is on the menu too, and an entry for each of its dishes. A dish already on
/// another menu brings its number, the sizes it offers there and whether it shows, so the two menus agree.
void putCategoryOnMenu(MenuCatalog catalog, String categoryKey, String menu) {
  if (catalog.categoryOn(categoryKey, menu)) return;
  final category = catalog.get('category', categoryKey)!;
  final elsewhere = catalog.all('section').where((s) => s['id'] == '${s['menu']}/$categoryKey').firstOrNull;
  final parent = category['parent'] as String?;
  final sectionId = '$menu/$categoryKey';
  catalog.put('section', {
    'id': sectionId,
    'menu': menu,
    'names': copyRow((elsewhere?['names'] ?? category['names']) as Map<String, dynamic>),
    'parent': parent != null && catalog.categoryOn(parent, menu) ? '$menu/$parent' : null,
    'display': copyRow((elsewhere?['display'] as Map<String, dynamic>?) ?? const {}),
    'sort': (elsewhere?['sort'] ?? category['sort'] ?? 0) as int,
  });
  for (final item in catalog.itemsIn(categoryKey)) {
    final code = item['code'] as String;
    final others = catalog.entriesOf(code);
    final other =
        others.where((e) => (e['section'] as String).endsWith('/$categoryKey')).firstOrNull ?? others.firstOrNull;
    var id = '$menu:$code';
    for (var n = 2; catalog.get('entry', id) != null; n++) {
      id = '$menu:$code-$n';
    }
    catalog.put('entry', {
      'id': id,
      'menu': menu,
      'section': sectionId,
      'item': code,
      'number': other?['number'],
      'variants': other?['variants'] == null ? null : List<dynamic>.from(other!['variants'] as List),
      'price_overrides': <String, dynamic>{},
      'availability': <String, dynamic>{},
      'visible': other?['visible'] ?? true,
      'featured': false,
      'display': <String, dynamic>{},
      'sort': (other?['sort'] ?? item['sort'] ?? 0) as int,
    });
  }
}

/// Takes a category off a menu: its section there goes, with every entry in it. The dishes stay in the catalog
/// and on the other menus; a dish on no menu at all cannot be ordered until it is put back on one.
void takeCategoryOffMenu(MenuCatalog catalog, String categoryKey, String menu) {
  final sectionId = '$menu/$categoryKey';
  for (final e in catalog.all('entry').where((e) => e['section'] == sectionId).toList()) {
    catalog.delete('entry', e['id'] as String);
  }
  for (final s in catalog.all('section').where((s) => s['parent'] == sectionId).toList()) {
    takeCategoryOffMenu(catalog, (s['id'] as String).substring(menu.length + 1), menu);
  }
  catalog.delete('section', sectionId);
}

/// A size goes, and with it the menu entries' mentions of it.
void removeVariant(MenuCatalog catalog, String variantId) {
  catalog.delete('variant', variantId);
  for (final e in catalog.all('entry')) {
    final offered = e['variants'] as List?;
    if (offered != null && offered.contains(variantId)) e['variants'] = [...offered.where((v) => v != variantId)];
    final overrides = e['price_overrides'] as Map?;
    if (overrides != null && overrides.containsKey(variantId)) {
      e['price_overrides'] = Map<String, dynamic>.from(overrides)..remove(variantId);
    }
  }
}

/// A dish goes with its sizes, its places on the menus and its own option groups, and no other dish goes on
/// suggesting it ([goesWith]). The backend refuses the save if something else still needs it (a combo that
/// offers it), and says what.
void removeItem(MenuCatalog catalog, String itemKey) {
  for (final other in catalog.all('item')) {
    final named = _attrs(other)['goes_with'];
    if (named is List && named.contains(itemKey)) {
      setGoesWith(other, [
        for (final code in named)
          if (code is String && code != itemKey) code,
      ]);
    }
  }
  for (final v in catalog.variantsOf(itemKey)) {
    catalog.delete('variant', v['id'] as String);
  }
  for (final e in catalog.entriesOf(itemKey)) {
    catalog.delete('entry', e['id'] as String);
  }
  for (final a in catalog.attachmentsOf('item', itemKey)) {
    catalog.delete('attachment', keyOf('attachment', a));
  }
  catalog.delete('item', itemKey);
}

/// The pick that stands for "a new group from a category" in the add-a-group dialog.
const _fromCategory = '__from_category__';

/// A new group that offers the dishes of a category (the Roll category for the maki combination): named like
/// the category, one pick, its options from the category. The dish's editor sets how many picks after.
String newSourcedGroup(MenuCatalog catalog, String categoryKey) {
  final category = catalog.get('category', categoryKey)!;
  final code = _uniqueCode(catalog, 'group', _slug(nameOf(category)));
  catalog.put('group', {
    'code': code,
    'names': Map<String, dynamic>.from(category['names'] as Map? ?? {'en': categoryKey}),
    'min_select': 1,
    'max_select': 1,
    'free_count': 0,
    'allow_quantity': false,
    'allow_duplicates': false,
    'display': 'inline',
    'source_category': categoryKey,
    'sort': catalog.groups().length,
  });
  syncSourcedOptions(catalog, code);
  return code;
}

/// Gives a group whose options come from a category (`source_category`) the options the category's dishes
/// call for, as the hub does on every save (pos.menu.linked.sync): one option per dish on sale in the category
/// or the categories under it, one per size when a dish has several, each linked to the dish and named after
/// it. Options linked to a dish no longer there go; options typed by hand, and the prices and defaults set on
/// the ones kept, stay. Returns what changed, as text.
List<String> syncSourcedOptions(MenuCatalog catalog, String groupKey) {
  final group = catalog.get('group', groupKey);
  final category = group?['source_category'] as String?;
  if (group == null || category == null || catalog.get('category', category) == null) return const [];
  final wanted = <String, Map<String, dynamic>>{};
  for (final item in catalog.itemsUnder(category)) {
    if (item['active'] == false) continue;
    final itemCode = item['code'] as String;
    final sizes = catalog.variantsOf(itemCode).where((v) => v['active'] != false).toList();
    for (final (n, v) in sizes.indexed) {
      final code = sizes.length > 1 ? '$itemCode-${v['code']}' : itemCode;
      wanted['$groupKey:$code'] = {
        'id': '$groupKey:$code',
        'group': groupKey,
        'code': code,
        'names': <String, dynamic>{},
        'kitchen_label': null,
        'price_mode': 'delta',
        'price': '0.00',
        'is_default': false,
        'max_qty': null,
        'effects': <dynamic>[],
        'linked_variant': v['id'],
        'child_groups': <String>[],
        'station': null,
        'routes_to': null,
        'sort': ((item['sort'] as int?) ?? 0) * 10 + n,
        'active': true,
        if (catalog.keepsOptionCosts) 'cost': null,
      };
    }
  }
  final changed = <String>[];
  for (final o in catalog.optionsOf(groupKey)) {
    final id = o['id'] as String;
    final fresh = wanted.remove(id);
    if (fresh != null) {
      o['linked_variant'] = fresh['linked_variant'];
      o['sort'] = fresh['sort'];
    } else if (o['linked_variant'] != null) {
      catalog.delete('option', id);
      changed.add('removed $id');
    }
  }
  for (final fresh in wanted.values) {
    catalog.put('option', fresh);
    changed.add('added ${fresh['id']}');
  }
  return changed;
}

/// What an option is called: its own name, or, for an option that is a dish, the dish's name, with the size
/// when the dish has several (as the hub shows it, pos.menu.defs.Definitions.option_names).
String optionName(MenuCatalog catalog, Map<String, dynamic> option, [String locale = 'en']) {
  final names = (option['names'] as Map?)?.cast<String, dynamic>() ?? const {};
  final linked = option['linked_variant'] as String?;
  final variant = linked == null ? null : catalog.get('variant', linked);
  if (variant == null || names.entries.any((e) => !kitchenNames.contains(e.key) && '${e.value}'.isNotEmpty)) {
    return nameOf(option, locale);
  }
  final dish = nameOf(catalog.get('item', variant['item'] as String), locale);
  return catalog.variantsOf(variant['item'] as String).length > 1 ? '$dish (${nameOf(variant, locale)})' : dish;
}

/// Every size of every dish, by variant id, for the dish picker: "Miso Soup", "Sweet & Sour Sauce (Medium)".
Map<String, String> dishChoices(MenuCatalog catalog) {
  final out = <String, String>{};
  for (final category in catalog.categories()) {
    for (final item in catalog.itemsIn(category['code'] as String)) {
      final sizes = catalog.variantsOf(item['code'] as String);
      for (final v in sizes) {
        final name = sizes.length > 1 ? '${nameOf(item)} (${nameOf(v)})' : nameOf(item);
        out[v['id'] as String] = '$name · ${nameOf(category)}';
      }
    }
  }
  return out;
}

String _uniqueCode(MenuCatalog catalog, String kind, String base, {String prefix = ''}) {
  final clean = base.isEmpty ? kind : base;
  if (catalog.get(kind, '$prefix$clean') == null) return clean;
  for (var n = 2; ; n++) {
    if (catalog.get(kind, '$prefix$clean$n') == null) return '$clean$n';
  }
}

String _slug(String name) => name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_|_$'), '');
