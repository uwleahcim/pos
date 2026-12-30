/// The prices menus have of their own (docs/menus.md, "A price of its own on a menu"), all of them at once:
/// for the page of every price, which gives each a box under the size it is a price of
/// (docs/prices-page.md, "The prices a menu has of its own"), for a raise, and for new prices that start on a
/// day. One price of one size, as the dish's own page types it, is [ownPrice] and [setOwnPrice]
/// (menu_hours.dart). What is changed here is changed in the editor's own catalog: nothing is saved by it.
library;

import 'menu_admin.dart';
import 'menu_hours.dart';
import 'money.dart' show cents;

/// What the hub and the app call a menu's own price for a size, as a size is called by its id: the dish's
/// place on the menu, and the size ("lunch:GTC@GTC:quart"). It is only ever built and looked up, never taken
/// apart: a code from the spreadsheet may hold any sign.
String ownPriceId(String entry, String size) => '$entry@$size';

/// A price a menu has of its own for one size of a dish: what the size rings at from that menu's tab, in
/// place of its usual price.
class OwnPrice {
  const OwnPrice({
    required this.id,
    required this.entry,
    required this.size,
    required this.menuCode,
    required this.menu,
    required this.sold,
    this.was,
  });

  /// [ownPriceId].
  final String id;

  /// The dish's place on the menu, which holds the price, and the id of the size.
  final Map<String, dynamic> entry;
  final String size;

  /// The menu: its code, and its name ("Lunch").
  final String menuCode;
  final String menu;

  /// Whether the menu sells the size now: the menu is on, shows the dish and offers the size. A price of one
  /// it does not is kept all the same, for when it does again.
  final bool sold;

  /// The price as the menu had it when it was read ("9.95"); null for one typed since, which the menu had not.
  final String? was;

  /// The prices of the menu's own for the dish, by size: the row a box holds one of. The same map until
  /// [set] writes another.
  Map<String, dynamic> get prices => entry['price_overrides'] as Map<String, dynamic>;

  /// The price that stands in its box, as the menu keeps it: the one that was read, where it is the same
  /// amount ("9.5" of the spreadsheet is 9.50, and no other price).
  String get price => kept('${prices[size]}')!;

  /// [typed] as it is kept: as the menu wrote it, where it is the amount the menu had.
  String? kept(String? typed) => was != null && typed != null && cents(typed) == cents(was) ? was : typed;

  /// Whether it is another price than the menu had. One the menu had not is no other price.
  bool get isNew => was != null && price != was;

  void set(String price) => setOwnPrice(entry, size, kept(price));
}

/// Whether a menu can have a price of its own: a dish stands on more menus than one, so that another price can
/// be typed for the second, or a menu has such a price already. The page of every price says where they are
/// only then.
bool ownPricesCanBe(MenuCatalog catalog) {
  final dishes = <Object?>{};
  return catalog
      .all('entry')
      .any((entry) => !dishes.add(entry['item']) || (entry['price_overrides'] as Map? ?? const {}).isNotEmpty);
}

/// Every price the menus have of their own, by the id of the size it is a price of, each size's in the order
/// of the menus' tabs. In one pass over the dishes on the menus, for a page that lists them all.
Map<String, List<OwnPrice>> ownPricesBySize(MenuCatalog catalog) {
  final on = <Object?, List<Map<String, dynamic>>>{};
  for (final entry in catalog.all('entry')) {
    if ((entry['price_overrides'] as Map? ?? const {}).isNotEmpty) (on[entry['menu']] ??= []).add(entry);
  }
  final by = <String, List<OwnPrice>>{};
  for (final menu in catalog.menus()) {
    for (final entry in on[menu['code']] ?? const <Map<String, dynamic>>[]) {
      final id = entry['id'] as String, offered = entry['variants'] as List?;
      final saved = catalog.saved('entry', id);
      for (final size in (entry['price_overrides'] as Map).keys.cast<String>()) {
        // (a price for no size of this dish rings nowhere: the hub keeps it, and nobody can type it)
        if (ownPrice(entry, size) == null || catalog.get('variant', size)?['item'] != entry['item']) continue;
        (by[size] ??= []).add(
          OwnPrice(
            id: ownPriceId(id, size),
            entry: entry,
            size: size,
            menuCode: '${menu['code']}',
            menu: nameOf(menu),
            sold: menu['active'] != false && entry['visible'] != false && (offered == null || offered.contains(size)),
            was: ownPrice(saved, size),
          ),
        );
      }
    }
  }
  return by;
}

/// The prices the menus have of their own for [sizes], in their order.
List<OwnPrice> ownPricesOf(MenuCatalog catalog, Iterable<Map<String, dynamic>> sizes) {
  final by = ownPricesBySize(catalog);
  return [for (final size in sizes) ...?by[size['id']]];
}

/// "On Lunch": what a line says of a price that menu has of its own, where a size says its name.
String onMenu(String menu) => 'On $menu';

/// "Lunch's", and "Specials'" of a name that ends in an s: what is a menu's.
String whose(String menu) => menu.toLowerCase().endsWith('s') ? "$menu'" : "$menu's";

/// What the prices of menus' own are called together, by the names of those menus: "Lunch's own prices", and
/// "Other menus' own prices" where they are more than one.
String ownPricesCalled(Iterable<String> menus) =>
    menus.toSet().length == 1 ? '${whose(menus.first)} own prices' : "Other menus' own prices";

/// How many prices of a count are menus' own: "2 Lunch prices", "1 Lunch price", and "5 prices on other menus"
/// where they are not all one menu's. The name of its menu is given for each of them ([menus]).
String ownPricesCounted(Iterable<String> menus) {
  final name = menusCounted(menus), prices = menus.length == 1 ? 'price' : 'prices';
  return menus.toSet().length == 1 ? '${menus.length} $name $prices' : '${menus.length} $prices on $name';
}

/// What prices of menus' own are on, one menu's name given for each: "Lunch", and "other menus" where they are
/// not all one menu's.
String menusCounted(Iterable<String> menus) => menus.toSet().length == 1 ? menus.first : 'other menus';
