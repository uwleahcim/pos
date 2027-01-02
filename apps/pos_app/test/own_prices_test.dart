import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/menu_admin.dart';
import 'package:pos_app/menu_hours.dart';
import 'package:pos_app/own_prices.dart';
import 'package:pos_app/screens/dish_price_dialog.dart' show notAPriceWords;
import 'package:pos_app/screens/menu_costs.dart';
import 'package:pos_app/screens/menu_prices.dart';

import 'costs_page_test.dart' as cost show open;
import 'costs_page_test.dart' show CostsHub, costsCatalog, key, pumpCosts, said, stand;
import 'menu_editor_test.dart' show row;
import 'menu_hours_test.dart' show pumpDish, tapOn, threeMenus;
import 'prices_page_test.dart';

/// The prices menus have of their own on the page of every price (docs/prices-page.md, "The prices a menu has
/// of its own"): Lunch's price for a size has a line and a box under the size's, so it is read and typed where
/// every other price is. The hub keeps such a price as it did, in the dish's place on that menu
/// (docs/menus.md, "A price of its own on a menu"); these tests are about what the page lists of them, what a
/// box keeps, that Save sends that place and nothing else, and that nothing moves while one is typed. How a
/// raise takes them along is in `raise_own_test.dart`, and how they are kept for a day and put back in
/// `own_prices_ahead_test.dart`.

const lunchPint = 'lunch:GTC@GTC:pint';
const latePint = 'late:GTC@GTC:pint';
const lateQuart = 'late:GTC@GTC:quart';

/// The small menu with [menusOfTheirOwn], or with what [also] puts on its menus.
MenuCatalog menu([void Function(Map<String, dynamic>) also = menusOfTheirOwn]) {
  final json = costsCatalog(costs: costs);
  also((json['catalog'] as Map).cast<String, dynamic>());
  return MenuCatalog.fromJson(json);
}

/// The small menu's own prices, and those of four more menus for the same two sizes: with its four sizes that
/// category has more than nine prices.
void manyOwn(Map<String, dynamic> catalog) {
  menusOfTheirOwn(catalog);
  for (final code in ['brunch', 'party', 'staff', 'sunday']) {
    (catalog['menu'] as List).add(
      row(code, {
        'code': code,
        'names': {'en': code},
      }),
    );
    (catalog['entry'] as List).add(
      row('$code:GTC', {
        'id': '$code:GTC',
        'menu': code,
        'item': 'GTC',
        'price_overrides': {'GTC:pint': '11.00', 'GTC:quart': '15.00'},
      }),
    );
  }
}

/// A hub with that menu, which keeps the own prices that are saved ([keepingOwn]).
CostsHub ownHub({int? aim, bool older = false, void Function(Map<String, dynamic>) also = menusOfTheirOwn}) =>
    keepingOwn(CostsHub(costs: costs, aim: aim, older: older), also);

/// [hub] with what [also] puts on its menus. It keeps the own prices that are saved as it keeps the usual ones:
/// the menu read after a save says them.
T keepingOwn<T extends CostsHub>(T hub, [void Function(Map<String, dynamic>) also = menusOfTheirOwn]) {
  hub.also = (catalog) {
    also(catalog);
    final entries = (catalog['entry'] as List).cast<Map<String, dynamic>>();
    for (final body in hub.sent) {
      for (final change in (body['changes'] as List).cast<Map<String, dynamic>>()) {
        if (change['kind'] != 'entry') continue;
        final sent = change['data'] as Map;
        final kept = entries.singleWhere((entry) => entry['id'] == sent['id']);
        kept['price_overrides'] = {...(sent['price_overrides'] as Map).cast<String, dynamic>()};
      }
    }
  };
  return hub;
}

/// The own price of [catalog] called [id].
OwnPrice own(MenuCatalog catalog, String id) =>
    ownPricesOf(catalog, catalog.all('variant')).singleWhere((price) => price.id == id);

/// What the box of a menu's own price holds.
String ownBoxOf(WidgetTester tester, String id) => tester.widget<TextField>(key('prices-own/$id')).controller!.text;

Future<void> typeOwn(WidgetTester tester, String id, String text) async {
  await bring(tester, 'prices-own/$id');
  await tester.enterText(key('prices-own/$id'), text);
  await tester.pumpAndSettle();
}

/// What the line beside that box says.
String ownLeaves(WidgetTester tester, String id) {
  final words = tester.widget<Text>(key('prices-own-leaves/$id'));
  return words.data ?? words.textSpan!.toPlainText();
}

/// Words that stand in the line of a menu's own price.
Finder inRow(String id, String words) =>
    find.descendant(of: key('prices-own-row/$id'), matching: find.text(words, findRichText: true));

/// The dishes' places on the menus that a save sent, each with the prices of the menu's own it has for the dish.
/// Fails where the save sent anything else.
Map<String, Map<String, dynamic>> placesSent(Map<String, dynamic> body) {
  final changes = (body['changes'] as List).cast<Map<String, dynamic>>();
  expect({for (final change in changes) (change['kind'], change['op'])}, {('entry', 'put')});
  return {
    for (final change in changes)
      '${(change['data'] as Map)['id']}': ((change['data'] as Map)['price_overrides'] as Map).cast<String, dynamic>(),
  };
}

Future<void> save(WidgetTester tester) async {
  await tester.tap(find.textContaining(RegExp(r'^Save [1-9]\d*$')));
  await tester.pumpAndSettle();
}

/// That every word of the line beside the box is on the screen (as `whole` holds it of a size's).
void ownWhole(WidgetTester tester, String id) {
  final words = tester.renderObject<RenderParagraph>(key('prices-own-leaves/$id'));
  if (words.getMinIntrinsicWidth(double.infinity) > words.size.width) return;
  expect(words.getMaxIntrinsicHeight(words.size.width), lessThanOrEqualTo(words.size.height), reason: id);
}

void main() {
  group('the prices menus have of their own', () {
    test('are read by the size each is a price of, in the order of the menus\' tabs', () {
      final by = ownPricesBySize(menu());
      expect(by.keys, unorderedEquals(['GTC:pint', 'GTC:quart']));
      expect(
        [
          for (final price in by['GTC:pint']!)
            (price.id, price.menuCode, price.menu, price.size, price.price, price.was, price.sold, price.isNew),
        ],
        [
          (latePint, 'late', 'Late night', 'GTC:pint', '11.95', '11.95', true, false),
          (lunchPint, 'lunch', 'Lunch', 'GTC:pint', '9.95', '9.95', true, false),
        ],
      );
      expect([for (final price in by['GTC:quart']!) price.id], [lateQuart]);
      // the tabs' order is their priority, the first tab first
      final first = menu();
      first.get('menu', 'lunch')!['priority'] = 10;
      expect([for (final price in ownPricesBySize(first)['GTC:pint']!) price.id], [lunchPint, latePint]);
      // and of sizes given, theirs alone, in the order of the sizes
      final sizes = [
        for (final id in ['GTC:quart', 'GTC:lunch', 'GTC:pint']) first.get('variant', id)!,
      ];
      expect([for (final price in ownPricesOf(first, sizes)) price.id], [lateQuart, lunchPint, latePint]);
    });

    test('a price for a size of another dish is none, nor is one of a dish on a menu that is gone', () {
      final catalog = menu((catalog) {
        menusOfTheirOwn(catalog);
        final entries = (catalog['entry'] as List).cast<Map<String, dynamic>>();
        // (a workbook can hold the one, and an older hub may have left the other)
        entries.singleWhere((entry) => entry['id'] == 'food:GTC')['price_overrides'] = {
          'WINGS:6pc': '8.00',
          'GTC:tray': '50.00',
        };
        entries.singleWhere((entry) => entry['id'] == 'late:GTC')['menu'] = 'gone';
      });
      expect([for (final prices in ownPricesBySize(catalog).values) ...prices].map((price) => price.id), [lunchPint]);
    });

    test('is off sale there where the menu is off, does not show the dish or does not offer the size', () {
      bool sold(void Function(MenuCatalog catalog) change) {
        final catalog = menu();
        change(catalog);
        return own(catalog, lunchPint).sold;
      }

      expect(sold((catalog) {}), isTrue);
      expect(sold((catalog) => catalog.get('entry', 'lunch:GTC')!['variants'] = ['GTC:pint', 'GTC:lunch']), isTrue);
      expect(sold((catalog) => catalog.get('entry', 'lunch:GTC')!['variants'] = ['GTC:lunch']), isFalse);
      expect(sold((catalog) => catalog.get('entry', 'lunch:GTC')!['visible'] = false), isFalse);
      expect(sold((catalog) => catalog.get('menu', 'lunch')!['active'] = false), isFalse);
      expect(sold((catalog) => catalog.get('menu', 'late')!['active'] = false), isTrue);
    });

    test('the amount the menu has, written another way, is no other price', () {
      final catalog = menu((catalog) {
        menusOfTheirOwn(catalog);
        final entries = (catalog['entry'] as List).cast<Map<String, dynamic>>();
        entries.singleWhere((entry) => entry['id'] == 'lunch:GTC')['price_overrides'] = {'GTC:pint': '9.5'};
      });
      final price = own(catalog, lunchPint)..set('9.50');
      expect((price.price, price.isNew, catalog.dirty), ('9.5', false, false)); // as the menu wrote it
      expect((price.kept('9.50'), price.kept('9.51'), price.kept(null)), ('9.5', '9.51', null));
      price.set('10.00');
      expect((price.price, price.isNew, catalog.dirty), ('10.00', true, true));
      expect(own(catalog, lunchPint).isNew, isTrue); // read again, it is the same
      expect(own(catalog, lunchPint).was, '9.5');
      price.set('9.5');
      expect((own(catalog, lunchPint).isNew, catalog.dirty), (false, false));
      // the dish's own page keeps it as it was typed there, and it is no other price here either
      setOwnPrice(catalog.get('entry', 'lunch:GTC')!, 'GTC:pint', '9.50');
      expect((own(catalog, lunchPint).price, own(catalog, lunchPint).isNew), ('9.5', false));
    });

    test('changing one touches no other price of that dish there, nor on another menu', () {
      final catalog = menu();
      own(catalog, latePint).set('12.45');
      expect(catalog.get('entry', 'late:GTC')!['price_overrides'], {'GTC:pint': '12.45', 'GTC:quart': '14.00'});
      expect(catalog.get('entry', 'lunch:GTC')!['price_overrides'], {'GTC:pint': '9.95'});
      expect(catalog.get('variant', 'GTC:pint')!['base_price'], '13.95');
    });

    test('one typed since the menu was read is a price the menu had not, and no other one than it had', () {
      final catalog = menu();
      setOwnPrice(catalog.get('entry', 'lunch:GTC')!, 'GTC:quart', '18.00');
      final price = own(catalog, 'lunch:GTC@GTC:quart');
      expect((price.price, price.was, price.isNew), ('18.00', null, false));
      price.set('19.00');
      expect((own(catalog, price.id).price, own(catalog, price.id).isNew), ('19.00', false));
    });

    test('each one that is new is a change of its own, and the rest of the dish\'s place on the menu is one more', () {
      final catalog = menu();
      final late = catalog.get('entry', 'late:GTC')!, lunch = catalog.get('entry', 'lunch:GTC')!;
      expect(catalog.changed, 0);
      own(catalog, latePint).set('12.45');
      expect((catalog.changed, catalog.changes().length), (1, 1));
      own(catalog, lateQuart).set('15.00'); // in the same place on that menu, which is sent whole
      expect((catalog.changed, catalog.changes().length), (2, 1));
      late['visible'] = false;
      expect((catalog.changed, catalog.changes().length), (3, 1));
      own(catalog, lunchPint).set('10.00');
      expect((catalog.changed, catalog.changes().length), (4, 2));
      // one typed since, and one emptied, are each a change as well
      setOwnPrice(lunch, 'GTC:quart', '18.00');
      setOwnPrice(lunch, 'GTC:pint', null);
      expect((catalog.changed, catalog.changes().length), (5, 2));
      // back to what the menu has, there is none
      own(catalog, latePint).set('11.95');
      own(catalog, lateQuart).set('14.00');
      expect(catalog.changed, 3); // (the dish shown there no more, and the two on Lunch)
      late.remove('visible'); // (as the hub sent it)
      setOwnPrice(lunch, 'GTC:quart', null);
      setOwnPrice(lunch, 'GTC:pint', '9.95');
      expect((catalog.changed, catalog.dirty), (0, false));
    });

    test('a dish put on a menu or taken off one is one change, whatever it sells for there', () {
      final catalog = menu();
      catalog.put('entry', {
        'id': 'late:WINGS',
        'menu': 'late',
        'item': 'WINGS',
        'visible': true,
        'price_overrides': {'WINGS:6pc': '9.00', 'WINGS:12pc': '15.00'},
      });
      expect(catalog.changed, 1);
      catalog.delete('entry', 'late:GTC'); // (which had two prices there)
      expect(catalog.changed, 2);
      // and everything else is one for each, as it was
      catalog.get('variant', 'GTC:pint')!['base_price'] = '14.95';
      catalog.get('item', 'GTC')!['printed_name'] = 'GTSO';
      expect((catalog.changed, catalog.changes().length), (4, 4));
    });

    test('a menu can have one where a dish stands on two, or where one has a price of its own', () {
      expect(ownPricesCanBe(MenuCatalog.fromJson(costsCatalog())), isFalse);
      expect(ownPricesCanBe(menu()), isTrue);
      MenuCatalog with_(List<String> places, {Map<String, dynamic> prices = const {}}) => menu((catalog) {
        menusOfTheirOwn(catalog);
        catalog['entry'] = [
          for (final entry in (catalog['entry'] as List).cast<Map<String, dynamic>>())
            if (places.contains(entry['id'])) {...entry, 'price_overrides': prices},
        ];
      });
      expect(ownPricesCanBe(with_(['food:GTC'])), isFalse);
      expect(ownPricesCanBe(with_(['food:GTC', 'lunch:GTC'])), isTrue);
      expect(ownPricesCanBe(with_(['lunch:GTC'], prices: {'GTC:pint': '9.95'})), isTrue);
    });
  });

  group('what they are called', () {
    test('one menu\'s by its name, and more menus\' together', () {
      expect(onMenu('Lunch'), 'On Lunch');
      expect((whose('Lunch'), whose('Specials'), whose('BUS')), ("Lunch's", "Specials'", "BUS'"));
      expect(ownPricesCalled(['Lunch']), "Lunch's own prices");
      expect(ownPricesCalled(['Lunch', 'Lunch']), "Lunch's own prices");
      expect(ownPricesCalled(['Lunch', 'Late night']), "Other menus' own prices");
    });

    test('counted, with the name of the menu for each', () {
      expect(ownPricesCounted(['Lunch']), '1 Lunch price');
      expect(ownPricesCounted(['Lunch', 'Lunch']), '2 Lunch prices');
      expect(ownPricesCounted(['Lunch', 'Late night', 'Lunch']), '3 prices on other menus');
      expect((menusCounted(['Lunch']), menusCounted(['Lunch', 'Late night'])), ('Lunch', 'other menus'));
    });
  });

  group('the line at the top of the page', () {
    test('counts the new ones by their menu, after the sizes and before the options', () {
      final catalog = menu(), listed = costCategories(catalog), groups = priceGroups(catalog);
      String line() => pricesLine(catalog, listed, null, groups);
      expect(line(), 'New price for 0 of 10 sizes');
      own(catalog, lunchPint).set('10.95');
      expect(line(), 'New price for 0 of 10 sizes and 1 Lunch price');
      catalog.get('variant', 'GTC:quart')!['base_price'] = '26.00';
      catalog.get('option', 'rice:white')!['price'] = '1.50';
      expect(line(), 'New price for 1 of 10 sizes, 1 Lunch price and 1 option');
      own(catalog, latePint).set('12.95');
      expect(line(), 'New price for 1 of 10 sizes, 2 prices on other menus and 1 option');
      own(catalog, lunchPint).set('9.95');
      own(catalog, lateQuart).set('15.00');
      expect(line(), 'New price for 1 of 10 sizes, 2 Late night prices and 1 option');
      // one the menu had not is not counted: it had no other price before
      setOwnPrice(catalog.get('entry', 'lunch:GTC')!, 'GTC:quart', '18.00');
      expect(line(), 'New price for 1 of 10 sizes, 2 Late night prices and 1 option');
    });

    test('and keeps the room of all of them, of one menu or of several, whichever is longer', () {
      final catalog = menu(), listed = costCategories(catalog), groups = priceGroups(catalog);
      List<OwnPrice> all() => ownPricesOf(catalog, pricedSizes(listed));
      expect(
        longestPricesLine(listed, null, groups, all()),
        'New price for 00 of 00 sizes, 0 prices on other menus and 0 option',
      );
      catalog.get('menu', 'late')!['names'] = {'en': 'Late night, after the show'};
      expect(
        longestPricesLine(listed, null, groups, all()),
        'New price for 00 of 00 sizes, 0 Late night, after the show prices and 0 option',
      );
      expect(longestPricesLine(listed, null, groups), 'New price for 00 of 00 sizes and 0 option');
    });
  });

  group('on the page', () {
    testWidgets('each has a line under its size: the menu, the price it has there, a box, and what it leaves', (
      tester,
    ) async {
      await pumpPrices(tester, ownHub());
      expect(said(tester, 'prices-category-count:mains'), 'new price for 0 of 7'); // four sizes, and these three
      expect(said(tester, 'prices-category-count:apps'), 'new price for 0 of 3');
      expect(said(tester, 'prices-page-note'), '$pricesNote $ownPricesNote');
      await open(tester, 'mains');
      final tops = [
        for (final line in [
          'prices-row/GTC:lunch',
          'prices-row/GTC:pint',
          'prices-own-row/$latePint',
          'prices-own-row/$lunchPint',
          'prices-row/GTC:quart',
          'prices-own-row/$lateQuart',
          'prices-row/LOBSTER:regular',
        ])
          tester.getTopLeft(key(line)).dy,
      ];
      expect(tops, [...tops]..sort());
      for (final (id, name, price, box, says) in [
        (latePint, 'On Late night', r'$11.95', '11.95', ''), // (nobody typed what a pint costs)
        (lunchPint, 'On Lunch', r'$9.95', '9.95', ''),
        (lateQuart, 'On Late night', r'$14.00', '14.00', r'Leaves $9.90 · food cost 29.3%'),
      ]) {
        expect(inRow(id, name), findsOneWidget, reason: id);
        expect(inRow(id, price), findsOneWidget, reason: id);
        expect((ownBoxOf(tester, id), ownLeaves(tester, id)), (box, says), reason: id);
      }
      // the size's own line is as it was: its usual price, and what that leaves
      expect((boxOf(tester, 'GTC:pint'), leaves(tester, 'GTC:pint')), ('13.95', priceNoCost));
      expect((boxOf(tester, 'GTC:quart'), leaves(tester, 'GTC:quart')), ('24.95', r'Leaves $20.85 · food cost 16.4%'));
      // its box stands under the size's box, and is as wide
      final size = tester.getRect(key('prices/GTC:pint')), lunch = tester.getRect(key('prices-own/$lunchPint'));
      expect((lunch.left, lunch.width, lunch.height), (size.left, size.width, size.height));
    });

    testWidgets('where no menu can have one, the note at the top says nothing of them', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      expect(said(tester, 'prices-page-note'), pricesNote);
    });

    for (final (name, screen, words) in [
      ('a desk screen', const Size(1400, 1000), 'On Late night'),
      ('a phone', const Size(390, 1800), r'On Late night · $14.00'),
    ]) {
      testWidgets('its name stands in from the size\'s, whose price it is on that menu, on $name', (tester) async {
        await pumpPrices(tester, ownHub(aim: 30), size: screen);
        await open(tester, 'mains');
        final wide = screen.width > 700;
        final size = find.descendant(
          of: key('prices-row/GTC:quart'),
          matching: find.text(wide ? 'Quart' : r'Quart · $24.95'),
        );
        expect(tester.getTopLeft(inRow(lateQuart, words)).dx - tester.getTopLeft(size).dx, 16);
        // what it leaves is under its name on a phone, and in the column of what the sizes leave elsewhere
        final said = tester.getTopLeft(key('prices-own-leaves/$lateQuart')).dx;
        expect(said - tester.getTopLeft(key('prices-leaves/GTC:quart')).dx, wide ? 0 : 16);
        // the boxes stand one under the other all the same, and so do the ends of the prices
        final box = tester.getRect(key('prices/GTC:quart')), own = tester.getRect(key('prices-own/$lateQuart'));
        expect((own.left, own.right), (box.left, box.right));
      });
    }

    testWidgets('one of a size nobody typed a cost for keeps no room for what it would leave, on a phone', (
      tester,
    ) async {
      await pumpPrices(tester, ownHub(), size: const Size(390, 1800));
      await open(tester, 'mains');
      double tall(String id) => tester.getSize(key('prices-own-row/$id')).height;
      expect(tall(lunchPint), lessThan(tall(lateQuart)));
    });

    testWidgets('two of one dish on one menu are two changes on the Save button, and in what it says after', (
      tester,
    ) async {
      final hub = ownHub();
      await pumpPrices(tester, hub);
      await open(tester, 'mains');
      await typeOwn(tester, latePint, '12.45');
      expect(find.text('Save 1'), findsOneWidget);
      await typeOwn(tester, lateQuart, '15');
      expect(find.text('Save 2'), findsOneWidget);
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes and 2 Late night prices');
      await save(tester);
      expect(placesSent(hub.sent.single), {
        'late:GTC': {'GTC:pint': '12.45', 'GTC:quart': '15.00'},
      });
      expect(find.text('Saved 2 changes. Every terminal has the new menu within seconds.'), findsOneWidget);
      expect(find.text('Saved'), findsOneWidget);
    });

    testWidgets('typed, it says what it leaves and is counted, and Save sends the dish\'s place on that menu alone', (
      tester,
    ) async {
      final hub = ownHub();
      await pumpPrices(tester, hub);
      await open(tester, 'mains');
      await typeOwn(tester, lateQuart, '16.5');
      expect(ownLeaves(tester, lateQuart), r'Leaves $12.40 · food cost 24.8%');
      expect(inRow(lateQuart, r'$14.00'), findsOneWidget); // the price the menu has stays there
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes and 1 Late night price');
      expect(said(tester, 'prices-category-count:mains'), 'new price for 1 of 7');
      expect((boxOf(tester, 'GTC:quart'), ownBoxOf(tester, latePint)), ('24.95', '11.95'));
      await typeOwn(tester, lunchPint, '10');
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes and 2 prices on other menus');
      expect(hub.sent, isEmpty); // nothing before Save
      expect(find.text('Save 2'), findsOneWidget);
      await save(tester);
      expect(placesSent(hub.sent.single), {
        'lunch:GTC': {'GTC:pint': '10.00'},
        'late:GTC': {'GTC:pint': '11.95', 'GTC:quart': '16.50'},
      });
      // saved, they are what the menu has
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      expect(inRow(lateQuart, r'$16.50'), findsOneWidget);
      expect(ownBoxOf(tester, lateQuart), '16.50');
      expect(tester.takeException(), isNull);
    });

    testWidgets('under what the size costs it says how much, and typed back to what the menu has it is no change', (
      tester,
    ) async {
      await pumpPrices(tester, ownHub());
      await open(tester, 'mains');
      await typeOwn(tester, lateQuart, '4');
      expect(ownLeaves(tester, lateQuart), r'Costs $0.10 more than its price');
      await typeOwn(tester, lateQuart, '14');
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      expect(find.textContaining(RegExp(r'^Save [1-9]')), findsNothing);
    });

    testWidgets('what is no price is said beside its box, and that menu keeps the price it has', (tester) async {
      final hub = ownHub();
      await pumpPrices(tester, hub);
      await open(tester, 'mains');
      await typeOwn(tester, lateQuart, '15.125');
      expect(ownLeaves(tester, lateQuart), notAPriceWords);
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      // emptied, it is no price either: a menu goes back to the usual price on the dish's own page
      await typeOwn(tester, lunchPint, '');
      expect(ownLeaves(tester, lunchPint), notAPriceWords);
      expect(find.textContaining(RegExp(r'^Save [1-9]')), findsNothing);
      await typeOwn(tester, lateQuart, '15.12');
      expect(ownLeaves(tester, lateQuart), r'Leaves $11.02 · food cost 27.1%');
      await save(tester);
      expect(placesSent(hub.sent.single), {
        'late:GTC': {'GTC:pint': '11.95', 'GTC:quart': '15.12'},
      });
    });

    testWidgets('no price typed over a new one, its category closed and opened between: back to the menu\'s', (
      tester,
    ) async {
      await pumpPrices(tester, ownHub());
      await open(tester, 'mains');
      await typeOwn(tester, lateQuart, '15');
      await open(tester, 'mains'); // (closed)
      expect(key('prices-own/$lateQuart'), findsNothing);
      await open(tester, 'mains');
      await bring(tester, 'prices-own/$lateQuart');
      expect(ownBoxOf(tester, lateQuart), '15.00');
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes and 1 Late night price');
      await typeOwn(tester, lateQuart, '15.125');
      expect(ownLeaves(tester, lateQuart), notAPriceWords);
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      expect(find.textContaining(RegExp(r'^Save [1-9]')), findsNothing);
    });

    testWidgets('an amount the spreadsheet wrote short is said in dollars and cents, and typed whole is no change', (
      tester,
    ) async {
      final hub = ownHub(
        also: (catalog) {
          menusOfTheirOwn(catalog);
          final entries = (catalog['entry'] as List).cast<Map<String, dynamic>>();
          entries.singleWhere((entry) => entry['id'] == 'lunch:GTC')['price_overrides'] = {'GTC:pint': '9.5'};
        },
      );
      await pumpPrices(tester, hub);
      await open(tester, 'mains');
      expect(inRow(lunchPint, r'$9.50'), findsOneWidget);
      await typeOwn(tester, lunchPint, '9.50');
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      expect(find.textContaining(RegExp(r'^Save [1-9]')), findsNothing);
      await typeOwn(tester, lunchPint, '9.55');
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes and 1 Lunch price');
    });

    testWidgets('Enter goes from the size\'s box to each menu\'s own and on to the next size', (tester) async {
      await pumpPrices(tester, ownHub());
      await open(tester, 'mains');
      String? at() =>
          switch (FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TextField>()?.key) {
            ValueKey<String>(:final value) => value,
            _ => null,
          };
      await tester.tap(key('prices/GTC:pint'));
      await tester.pumpAndSettle();
      final went = <String?>[at()];
      for (var n = 0; n < 4; n++) {
        await tester.testTextInput.receiveAction(TextInputAction.next);
        await tester.pumpAndSettle();
        went.add(at());
      }
      expect(went, [
        'prices/GTC:pint',
        'prices-own/$latePint',
        'prices-own/$lunchPint',
        'prices/GTC:quart',
        'prices-own/$lateQuart',
      ]);
      // what stands in the box is selected as it is entered: what is typed takes its place
      final box = tester.widget<TextField>(key('prices-own/$lateQuart')).controller!;
      expect(box.selection, const TextSelection(baseOffset: 0, extentOffset: 5));
    });

    testWidgets('a price of a menu that does not sell the size now says so, and is typed all the same', (tester) async {
      final hub = ownHub(
        also: (catalog) {
          menusOfTheirOwn(catalog);
          for (final menu in (catalog['menu'] as List).cast<Map<String, dynamic>>()) {
            if (menu['code'] == 'late') menu['active'] = false;
          }
          final entries = (catalog['entry'] as List).cast<Map<String, dynamic>>();
          entries.singleWhere((entry) => entry['id'] == 'lunch:GTC')['variants'] = ['GTC:lunch'];
        },
      );
      await pumpPrices(tester, hub);
      await open(tester, 'mains');
      expect(inRow(lunchPint, 'On Lunch (off sale)'), findsOneWidget);
      expect(inRow(lateQuart, 'On Late night (off sale)'), findsOneWidget);
      await typeOwn(tester, lunchPint, '10.50');
      await save(tester);
      expect(placesSent(hub.sent.single), {
        'lunch:GTC': {'GTC:pint': '10.50'},
      });
    });

    testWidgets('it is held to no food cost: no amber, no flag, and no count of the sizes over it', (tester) async {
      final hub = ownHub(aim: 30);
      await pumpPrices(tester, hub);
      await open(tester, 'mains');
      const over = 'New price for 0 of 10 sizes · 3 over your 30%';
      expect(said(tester, 'prices-count'), over);
      expect(flag(tester, 'mains'), '1');
      await typeOwn(tester, lateQuart, '5'); // 4.10 of 5.00
      expect(ownLeaves(tester, lateQuart), r'Leaves $0.90 · food cost 82.0%');
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes and 1 Late night price · 3 over your 30%');
      expect(flag(tester, 'mains'), '1');
      // the filter lists the sizes over the number, each with the menus' prices for it under it, and no other
      await type(tester, 'GTC:quart', '10'); // 41%
      await bring(tester, 'prices-missing');
      await tester.tap(key('prices-missing'));
      await tester.pumpAndSettle();
      expect(key('prices/GTC:quart'), findsOneWidget);
      expect(key('prices-own/$lateQuart'), findsOneWidget);
      expect(key('prices/GTC:pint'), findsNothing);
      expect(key('prices-own/$lunchPint'), findsNothing);
    });

    testWidgets('a search finds them with their dish, and not by the name of the menu', (tester) async {
      await pumpPrices(tester, ownHub());
      await tester.enterText(key('prices-search'), 'tso');
      await tester.pumpAndSettle();
      expect(key('prices-own/$lunchPint'), findsOneWidget);
      await tester.enterText(key('prices-search'), 'lunch');
      await tester.pumpAndSettle();
      expect(key('prices-own/$lunchPint'), findsNothing);
    });

    testWidgets('on a hub from before it kept costs its line has nothing to say', (tester) async {
      await pumpPrices(tester, ownHub(older: true));
      await open(tester, 'mains');
      expect((ownBoxOf(tester, lateQuart), ownLeaves(tester, lateQuart)), ('14.00', ''));
      await typeOwn(tester, lateQuart, 'x.');
      expect(ownLeaves(tester, lateQuart), notAPriceWords);
      await typeOwn(tester, lateQuart, '15');
      expect(ownLeaves(tester, lateQuart), '');
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes and 1 Late night price');
    });

    testWidgets('a dish whose price is typed when it is rung has none, whatever the spreadsheet says', (tester) async {
      final hub = ownHub(
        also: (catalog) {
          threeMenus()(catalog);
          final entries = (catalog['entry'] as List).cast<Map<String, dynamic>>();
          entries.singleWhere((entry) => entry['id'] == 'lunch:LOBSTER')['price_overrides'] = {
            'LOBSTER:regular': '30.00',
          };
        },
      );
      await pumpPrices(tester, hub);
      expect(said(tester, 'prices-category-count:mains'), 'new price for 0 of 5'); // four sizes, and the pint on Lunch
      await open(tester, 'mains');
      expect(key('prices-row/LOBSTER:regular'), findsOneWidget);
      expect(key('prices-own-row/lunch:LOBSTER@LOBSTER:regular'), findsNothing);
      expect(key('prices-own-row/$lunchPint'), findsOneWidget);
    });

    testWidgets('the first price of a menu is typed on the dish\'s page and has its line here from then on', (
      tester,
    ) async {
      final hub = ownHub(also: threeMenus());
      await pumpDish(tester, hub, 'EGGROLL');
      await tapOn(tester, 'drinks:EGGROLL/EGGROLL:regular/own');
      await tester.enterText(key('drinks:EGGROLL/EGGROLL:regular/own'), '4.5');
      await tester.pumpAndSettle();
      await tapOn(tester, 'prices-tile');
      const id = 'drinks:EGGROLL@EGGROLL:regular';
      // the menu had no price there: the line says so, and it is not counted as another price
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      await open(tester, 'apps');
      expect(inRow(id, 'On Drinks'), findsOneWidget);
      expect(inRow(id, 'new price'), findsOneWidget);
      expect((ownBoxOf(tester, id), ownLeaves(tester, id)), ('4.50', r'Leaves $3.80 · food cost 15.6%'));
      // what is no price leaves it at what was typed before
      await typeOwn(tester, id, '4.123');
      expect(ownLeaves(tester, id), notAPriceWords);
      await typeOwn(tester, id, '4.25');
      await save(tester);
      expect(placesSent(hub.sent.single), {
        'drinks:EGGROLL': {'EGGROLL:regular': '4.25'},
      });
      expect(inRow(id, r'$4.25'), findsOneWidget);
    });

    testWidgets('emptied on the dish\'s page, that menu has none and its line is gone', (tester) async {
      final hub = ownHub(also: threeMenus());
      await pumpDish(tester, hub, 'GTC');
      await tapOn(tester, 'lunch:GTC/GTC:pint/own');
      await tester.enterText(key('lunch:GTC/GTC:pint/own'), '');
      await tester.pumpAndSettle();
      await tapOn(tester, 'prices-tile');
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      expect(said(tester, 'prices-category-count:mains'), 'new price for 0 of 4');
      await open(tester, 'mains');
      expect(key('prices-own-row/$lunchPint'), findsNothing);
      await save(tester);
      expect(placesSent(hub.sent.single), {'lunch:GTC': <String, dynamic>{}});
    });

    testWidgets('Reload puts back what the hub keeps, and the page of every cost has no line of them', (tester) async {
      final hub = ownHub();
      await pumpPrices(tester, hub);
      await open(tester, 'mains');
      await typeOwn(tester, lateQuart, '16.5');
      await tester.tap(find.byTooltip('Reload'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard changes'));
      await tester.pumpAndSettle();
      expect(ownBoxOf(tester, lateQuart), '14.00');
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      await pumpCosts(tester, hub);
      await cost.open(tester, 'mains');
      expect(key('costs-row/GTC:pint'), findsOneWidget);
      expect(find.textContaining('On Lunch'), findsNothing);
      expect(find.textContaining('On Late night'), findsNothing);
    });
  });

  group('nothing moves', () {
    for (final (name, size, scale, dark) in [
      ('a desk screen', const Size(1400, 1000), 1.0, false),
      ('a tablet held upright', const Size(768, 1400), 1.0, false),
      ('a phone', const Size(390, 1800), 1.0, false),
      ('a phone in the dark', const Size(390, 1800), 1.0, true),
      ('a wider phone', const Size(402, 1800), 1.0, false),
      ('a small phone', const Size(320, 2400), 1.0, false),
      ('a small phone with large type', const Size(320, 12000), 1.6, false),
    ]) {
      testWidgets('while the price of a menu\'s own is typed, on $name', (tester) async {
        await pumpPrices(tester, ownHub(aim: 30), size: size, scale: scale, dark: dark);
        await open(tester, 'mains');
        const lines = [
          'prices-row/GTC:pint',
          'prices-own-row/$latePint',
          'prices-own/$latePint',
          'prices-own-row/$lunchPint',
          'prices-own/$lunchPint',
          'prices-row/GTC:quart',
          'prices/GTC:quart',
          'prices-own-row/$lateQuart',
          'prices-own/$lateQuart',
          'prices-row/LOBSTER:regular',
          'prices-category:drinks',
          'prices-search',
          'prices-list',
        ];
        final where = stand(tester, lines);
        for (final id in [lateQuart, lunchPint]) {
          for (final text in ['1', '15', '15.', '15.125', '', '.', '4.10', '4.09', '99999.99', '14.00']) {
            await tester.enterText(key('prices-own/$id'), text);
            await tester.pumpAndSettle();
            expect(stand(tester, lines), where, reason: '$id after "$text"');
            ownWhole(tester, id);
          }
        }
        // the size over it too, whose line says nothing of them
        for (final text in ['1', '', '99999.99']) {
          await tester.enterText(key('prices/GTC:quart'), text);
          await tester.pumpAndSettle();
          expect(stand(tester, lines), where, reason: 'the quart after "$text"');
        }
        expect(tester.takeException(), isNull);
      });
    }

    // (The tests' type is twice as wide as the app's, so that a phone cuts the line at its fourth line here and not
    // in the app. Half of a tablet's screen has it in four lines, and a small tablet in three.)
    for (final (name, size, scale, whole) in [
      ('a phone', const Size(390, 3200), 1.0, false),
      ('a small phone', const Size(320, 3600), 1.0, false),
      ('a small phone with large type', const Size(320, 14000), 1.6, false),
      ('half of a tablet', const Size(535, 3000), 1.0, true),
      ('a small tablet held upright', const Size(744, 2400), 1.0, true),
    ]) {
      testWidgets('the line at the top grows to its longest and pushes nothing down, on $name', (tester) async {
        await pumpPrices(tester, ownHub(aim: 30), size: size, scale: scale);
        for (final category in ['apps', 'mains', 'drinks']) {
          await open(tester, category);
        }
        await bring(tester, 'prices-group:rice');
        await tester.tap(key('prices-group:rice'));
        await tester.pumpAndSettle();
        const lines = ['prices-search', 'prices-missing', 'prices-back', 'prices-list', 'prices-row/MAITAI:regular'];
        final where = stand(tester, lines);
        for (final size in [...costs.keys, 'GTC:pint', 'OLD:regular', 'TSINGTAO:pitcher']) {
          await tester.enterText(key('prices/$size'), '1');
        }
        for (final id in [lateQuart, latePint, lunchPint]) {
          await tester.enterText(key('prices-own/$id'), '1');
          await tester.pumpAndSettle();
          expect(stand(tester, lines), where, reason: id);
        }
        await tester.enterText(key('prices-option/rice:white'), '9');
        await tester.pumpAndSettle();
        expect(stand(tester, lines), where);
        expect(
          said(tester, 'prices-count'),
          'New price for 10 of 10 sizes, 3 prices on other menus and 1 option · 7 over your 30%',
        );
        if (whole) {
          // in no more lines than it may take, and in the room it has
          final words = tester.renderObject<RenderParagraph>(key('prices-count'));
          expect(words.didExceedMaxLines, isFalse);
          expect(words.getMaxIntrinsicHeight(words.size.width), lessThanOrEqualTo(words.size.height));
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a heading that says its food cost keeps the room of the most it can count, theirs with it', (
      tester,
    ) async {
      // (four sizes and eleven prices of menus' own, on half of a small tablet: with a second figure the count
      // goes on to another line)
      final hub = keepingOwn(CostsHub(costs: costs, aims: {'mains': 25}), manyOwn);
      await pumpPrices(tester, hub, size: const Size(507, 3000));
      await open(tester, 'mains');
      expect(said(tester, 'prices-category-count:mains'), 'new price for 0 of 15 · aims for 25%');
      const lines = [
        'prices-category:mains',
        'prices-row/GTC:lunch',
        'prices-own/$lateQuart',
        'prices-category:drinks',
      ];
      final where = stand(tester, lines);
      for (final code in ['late', 'brunch', 'party', 'staff', 'sunday']) {
        for (final size in ['pint', 'quart']) {
          await tester.enterText(key('prices-own/$code:GTC@GTC:$size'), '1');
          await tester.pumpAndSettle();
          expect(stand(tester, lines), where, reason: '$size on $code');
        }
      }
      expect(said(tester, 'prices-category-count:mains'), 'new price for 10 of 15 · aims for 25%');
    });
  });
}
