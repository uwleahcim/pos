import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/food_cost_aim.dart';
import 'package:pos_app/menu_admin.dart';
import 'package:pos_app/screens/dish_price_dialog.dart';
import 'package:pos_app/screens/menu_costs.dart';
import 'package:pos_app/screens/menu_prices.dart';

import 'costs_page_test.dart' show CostsHub, costsCatalog, key, pumpCosts, said, stand;
import 'food_cost_aim_test.dart' show aimed, amber;
import 'menu_editor_test.dart' show barSays, row;
import 'option_cost_test.dart' show OptionsHub;

/// All the prices on one page (docs/prices-page.md): the menu editor lists every dish and size with a box that
/// holds its price, so prices are raised down the list in one sitting. It is the page of every cost over
/// again (`SizesPageState`), and the tests of that page hold what the two share on the costs' side. These
/// hold it on this side, and what is a price's own: the box is never empty, what is no price leaves the
/// size at the price the menu has, the line beside a box says what the price in it would leave and what
/// would meet the food cost aimed for, one Save sends the prices that were typed and nothing else, and
/// nothing on the page moves while a price is typed.

/// The costs most of these tests give the small menu: seven of its eleven sizes have one.
const costs = <String, String?>{
  'EGGROLL:regular': '0.70', // 14.1% of 4.95
  'WINGS:6pc': '3.50', // 35.2% of 9.95: over 30%, and 11.67 would meet it
  'WINGS:12pc': '6.00', // 33.4% of 17.95: over, 20.00 would meet it
  'GTC:lunch': '6.50', // 54.4% of 11.95: over, 21.67 would meet it
  'GTC:quart': '4.10', // 16.4% of 24.95
  'TSINGTAO:bottle': '1.25', // 19.2% of 6.50
  'MAITAI:regular': '3.00', // 25.0% of 12.00
};

/// What the box of a size holds.
String boxOf(WidgetTester tester, String size) => tester.widget<TextField>(key('prices/$size')).controller!.text;

/// The editor on [hub] with the page of every price opened, on a screen of [size].
Future<void> pumpPrices(
  WidgetTester tester,
  CostsHub hub, {
  Size size = const Size(1400, 1000),
  bool dark = false,
  double scale = 1,
}) async {
  await pumpCosts(tester, hub, size: size, page: false, dark: dark, scale: scale);
  await tester.tap(key('prices-tile'));
  await tester.pumpAndSettle();
}

/// Brings a line of the page on to the screen. The list builds only the lines near what it shows, so one
/// that is not built is looked for from the top down.
Future<void> bring(WidgetTester tester, String name) async {
  if (key(name).evaluate().isEmpty) {
    final list = find.descendant(of: key('prices-list'), matching: find.byType(Scrollable)).first;
    tester.state<ScrollableState>(list).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(key(name), 300, scrollable: list, maxScrolls: 300);
  }
  await tester.ensureVisible(key(name));
  await tester.pumpAndSettle();
}

/// Opens a category of the page, or closes one that is open.
Future<void> open(WidgetTester tester, String category) async {
  await bring(tester, 'prices-category:$category');
  await tester.tap(key('prices-category:$category'));
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String size, String text) async {
  await bring(tester, 'prices/$size');
  await tester.enterText(key('prices/$size'), text);
  await tester.pumpAndSettle();
}

/// Types [text] into the box of [size] a key at a time, as a hand does: the box is emptied first, a
/// backspace at a time, so it holds every text there is on the way.
Future<void> typeByKey(WidgetTester tester, String size, String text) async {
  await bring(tester, 'prices/$size');
  var holds = boxOf(tester, size);
  while (holds.isNotEmpty) {
    holds = holds.substring(0, holds.length - 1);
    await tester.enterText(key('prices/$size'), holds);
    await tester.pump();
  }
  for (var n = 1; n <= text.length; n++) {
    await tester.enterText(key('prices/$size'), text.substring(0, n));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// What the first line of a dish says where its name is: the name, and after it the food cost it aims for
/// where it has one of its own.
String dishSays(WidgetTester tester, String dish) =>
    tester.widget<Text>(key('prices-dish/$dish')).textSpan!.toPlainText();

/// What the line beside the box of [size] says, the part in amber too.
String leaves(WidgetTester tester, String size) {
  final words = tester.widget<Text>(key('prices-leaves/$size'));
  return words.data ?? words.textSpan!.toPlainText();
}

/// The part of that line in amber: the price that would meet the food cost aimed for; nothing where the
/// size is within it.
String meets(WidgetTester tester, String size) => amber(tester, key('prices-leaves/$size'));

/// That every word of the line beside the box of [size] is on the screen: none of its lines is cut off by
/// the room kept for it. On a screen so narrow in the test's type that a word is wider than the line, how
/// many lines a sentence takes says nothing of a device, and nothing is held.
void whole(WidgetTester tester, String size) {
  final words = tester.renderObject<RenderParagraph>(key('prices-leaves/$size'));
  if (words.getMinIntrinsicWidth(double.infinity) > words.size.width) return;
  expect(words.getMaxIntrinsicHeight(words.size.width), lessThanOrEqualTo(words.size.height), reason: size);
}

/// The number beside the flag of a category; null where its place holds no flag. Fails where the heading
/// keeps no place for one.
String? flag(WidgetTester tester, String category) {
  final place = key('prices-category-over:$category');
  expect(place, findsOneWidget, reason: 'the place of the flag of $category');
  final drawn = tester.widget<Opacity>(find.descendant(of: place, matching: find.byType(Opacity))).opacity > 0;
  final number = tester.widget<Text>(find.descendant(of: place, matching: find.bySubtype<Text>())).data;
  expect(drawn, number != '0', reason: 'a flag is drawn where there is something to count, and only there');
  return drawn ? number : null;
}

/// The changes of a save as (size, price, cost), in the order they were sent.
List<(String, String?, String?)> pricesSent(Map<String, dynamic> body) => [
  for (final change in (body['changes'] as List).cast<Map<String, dynamic>>())
    ('${change['data']['id']}', change['data']['base_price'] as String?, change['data']['cost'] as String?),
];

bool focused(WidgetTester tester, String size) => tester
    .widget<EditableText>(find.descendant(of: key('prices/$size'), matching: find.byType(EditableText)))
    .focusNode
    .hasFocus;

/// Two menus that ring sizes of General Tso's at prices of their own: the pint on Lunch and on Late night,
/// the quart on Late night.
void menusOfTheirOwn(Map<String, dynamic> catalog) {
  catalog['menu'] = [
    for (final (code, name) in [('food', 'Food'), ('lunch', 'Lunch'), ('late', 'Late night')])
      row(code, {
        'code': code,
        'names': {'en': name},
      }),
  ];
  catalog['entry'] = [
    row('food:GTC', {'id': 'food:GTC', 'menu': 'food', 'item': 'GTC', 'price_overrides': <String, dynamic>{}}),
    row('lunch:GTC', {
      'id': 'lunch:GTC',
      'menu': 'lunch',
      'item': 'GTC',
      'price_overrides': {'GTC:pint': '9.95'},
    }),
    row('late:GTC', {
      'id': 'late:GTC',
      'menu': 'late',
      'item': 'GTC',
      'price_overrides': {'GTC:pint': '11.95', 'GTC:quart': '14.00'},
    }),
  ];
}

void main() {
  group('what the page reckons', () {
    test('the sizes that have a price here, and which of them have another than the menu had', () {
      final catalog = MenuCatalog.fromJson(costsCatalog(costs: costs));
      final listed = costCategories(catalog);
      // every size but the lobster's, whose price is typed when it is rung
      expect(pricedSizes(listed).length, 10);
      expect([for (final size in pricedSizes(listed)) size['id']], isNot(contains('LOBSTER:regular')));
      expect(pricesLine(catalog, listed), 'New price for 0 of 10 sizes');
      catalog.get('variant', 'GTC:quart')!['base_price'] = '26.00';
      catalog.get('variant', 'GTC:pint')!['cost'] = '5.00'; // a cost is no price
      catalog.get('variant', 'LOBSTER:regular')!['base_price'] = '1.00'; // (not one of them)
      expect(newPrice(catalog, catalog.get('variant', 'GTC:quart')!), isTrue);
      expect(newPrice(catalog, catalog.get('variant', 'GTC:pint')!), isFalse);
      expect(pricesLine(catalog, listed), 'New price for 1 of 10 sizes');
      // back at what the menu had, it is no other price
      catalog.get('variant', 'GTC:quart')!['base_price'] = '24.95';
      expect(pricesLine(catalog, listed), 'New price for 0 of 10 sizes');
      // a size that is new had no price to have another than
      catalog.put('variant', {'id': 'GTC:tray', 'item': 'GTC', 'code': 'tray', 'base_price': '60.00', 'sort': 9});
      expect(newPrice(catalog, catalog.get('variant', 'GTC:tray')!), isFalse);
      expect(pricesLine(catalog, costCategories(catalog)), 'New price for 0 of 11 sizes');
    });

    test('the line says how many sizes are over the food cost aimed for, and the longest it can become', () {
      final catalog = MenuCatalog.fromJson(costsCatalog(costs: costs));
      final listed = costCategories(catalog);
      expect(pricesLine(catalog, listed, const FoodCostAim(30)), 'New price for 0 of 10 sizes · 3 over your 30%');
      expect(
        pricesLine(catalog, listed, const FoodCostAim(30, {'apps': 40})),
        'New price for 0 of 10 sizes · 1 over the aim',
      );
      catalog.get('variant', 'GTC:lunch')!['base_price'] = '21.67';
      expect(pricesLine(catalog, listed, const FoodCostAim(30)), 'New price for 1 of 10 sizes · 2 over your 30%');
      expect(longestPricesLine(listed), 'New price for 00 of 00 sizes');
      expect(longestPricesLine(listed, const FoodCostAim(30)), 'New price for 00 of 00 sizes · 00 over your 00%');
      final one = MenuCatalog.fromJson(costsCatalog())..delete('item', 'WINGS');
      for (final dish in ['GTC', 'OLD', 'TSINGTAO', 'MAITAI']) {
        one.delete('item', dish);
      }
      expect(pricesLine(one, costCategories(one)), 'New price for 0 of 1 size');
      expect(longestPricesLine(costCategories(one)), 'New price for 0 of 0 size');
    });

    test('what the filter is called', () {
      expect(overFilterWords(const FoodCostAim(30)), 'Over your 30%');
      expect(overFilterWords(const FoodCostAim(30, {'apps': 40})), 'Over the aim');
      expect(overFilterWords(const FoodCostAim(30, {}, true, {'GTC': 40})), 'Over the aim');
      expect(overFilterWords(const FoodCostAim(null, {'apps': 40})), 'Over the aim');
    });

    test('the prices menus have of their own for a size, and that they stay', () {
      final json = costsCatalog();
      menusOfTheirOwn((json['catalog'] as Map).cast<String, dynamic>());
      final catalog = MenuCatalog.fromJson(json);
      expect(ownPrices(catalog, 'GTC', 'GTC:lunch'), isEmpty);
      expect(ownPrices(catalog, 'GTC', 'GTC:quart'), [r'$14.00 on Late night']);
      expect(ownPrices(catalog, 'GTC', 'GTC:pint'), [r'$9.95 on Lunch', r'$11.95 on Late night']);
      expect(ownPrices(catalog, 'WINGS', 'GTC:pint'), isEmpty);
      expect(staysWords(const []), '');
      expect(staysWords(ownPrices(catalog, 'GTC', 'GTC:quart')), r'$14.00 on Late night stays');
      expect(staysWords(ownPrices(catalog, 'GTC', 'GTC:pint')), r'$9.95 on Lunch, $11.95 on Late night stay');
    });

    test('what a line keeps room for', () {
      expect(longestPriceWords(410, 30), [
        r'Leaves $00.00 · food cost 000.0% · $00.00 would meet your 00%',
        r'Costs $00.00 more than its price · $00.00 would meet your 00%',
        'No cost typed: what it leaves is not known',
      ]);
      expect(longestPriceWords(null, null), [
        r'Leaves $00.00 · food cost 000.0%',
        r'Costs $00.00 more than its price',
        'No cost typed: what it leaves is not known',
      ]);
    });
  });

  group('the tile in the menu editor', () {
    testWidgets('is the second line of the list of dishes, and opens the page with the categories alone', (
      tester,
    ) async {
      final hub = CostsHub(costs: costs);
      await pumpCosts(tester, hub, page: false);
      expect(find.text('All the prices on one page'), findsOneWidget);
      expect(said(tester, 'prices-tile-count'), 'New price for 0 of 10 sizes');
      // after the page of every cost, before the first category
      expect(tester.getTopLeft(key('costs-tile')).dy, lessThan(tester.getTopLeft(key('prices-tile')).dy));
      expect(tester.getTopLeft(key('prices-tile')).dy, lessThan(tester.getTopLeft(key('editor-row:category:apps')).dy));
      await tester.tap(key('prices-tile'));
      await tester.pumpAndSettle();
      expect(barSays(tester), ('All the prices', 'revision 7'));
      expect(key('prices-tile'), findsNothing);
      expect(find.text('New dish'), findsNothing); // the page has the editor's place to itself
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      expect(said(tester, 'prices-category-count:apps'), 'new price for 0 of 3');
      expect(said(tester, 'prices-category-count:mains'), 'new price for 0 of 4'); // the lobster has none here
      expect(said(tester, 'prices-category-count:drinks'), 'new price for 0 of 3');
      expect(key('prices-category:catering'), findsNothing); // it has no dish
      expect(find.byType(TextField), findsOneWidget); // Search alone: no category is open
      expect(key('prices-missing'), findsNothing); // nothing is aimed for: no filter
      expect(key('prices-category-over:apps'), findsNothing); // and no place for a flag
      // after the dishes, the one option group of this menu, shut (`option_prices_test.dart` has the rest)
      expect(key('prices-options'), findsOneWidget);
      expect(said(tester, 'prices-group-count:rice'), 'new price for 0 of 1');
      expect(
        tester.getTopLeft(key('prices-options')).dy,
        greaterThan(tester.getTopLeft(key('prices-category:drinks')).dy),
      );
      expect(said(tester, 'prices-page-note'), pricesNote);
      expect(tester.widget<TextField>(key('prices-search')).decoration?.hintText, 'Search dishes and options');
    });

    testWidgets('back from the page is back to the dishes, by its own button and by the bar\'s', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      await tester.tap(key('prices-back'));
      await tester.pumpAndSettle();
      expect(key('prices-tile'), findsOneWidget);
      expect(barSays(tester), ('Menu editor', 'revision 7'));
      await tester.tap(key('prices-tile'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(key('prices-tile'), findsOneWidget);
      expect(barSays(tester), ('Menu editor', 'revision 7'));
      // and the page of every cost is still the first line's
      await tester.tap(key('costs-tile'));
      await tester.pumpAndSettle();
      expect(barSays(tester), ('All the costs', 'revision 7'));
      expect(key('prices-count'), findsNothing);
    });

    testWidgets('a search of the dishes leaves the tile out, and gives it back', (tester) async {
      await pumpCosts(tester, CostsHub(costs: costs), page: false);
      await tester.enterText(find.byType(TextField).first, 'wing');
      await tester.pumpAndSettle();
      expect(key('prices-tile'), findsNothing);
      await tester.enterText(find.byType(TextField).first, '');
      await tester.pumpAndSettle();
      expect(key('prices-tile'), findsOneWidget);
    });

    testWidgets('the tile counts a price typed on a dish\'s own page before it is saved', (tester) async {
      await pumpCosts(tester, CostsHub(costs: costs), page: false);
      await tester.tap(find.text("General Tso's Chicken"));
      await tester.pumpAndSettle();
      await tester.enterText(key('GTC:pint/price'), '14.5');
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-tile-count'), 'New price for 1 of 10 sizes');
    });

    testWidgets('a hub from before it kept costs has the page all the same, and says nothing of what is left', (
      tester,
    ) async {
      final hub = CostsHub(older: true)..also = menusOfTheirOwn;
      await pumpCosts(tester, hub, page: false);
      expect(key('costs-tile'), findsNothing);
      expect(said(tester, 'prices-tile-count'), 'New price for 0 of 10 sizes');
      await tester.tap(key('prices-tile'));
      await tester.pumpAndSettle();
      await open(tester, 'mains');
      // (a price a menu has of its own has a line of its own there too: `own_prices_test.dart`)
      for (final (size, price) in [('GTC:lunch', '11.95'), ('GTC:pint', '13.95'), ('GTC:quart', '24.95')]) {
        expect((boxOf(tester, size), leaves(tester, size)), (price, ''), reason: size);
      }
      await type(tester, 'GTC:quart', '26.123');
      expect(leaves(tester, 'GTC:quart'), notAPriceWords);
      await type(tester, 'GTC:quart', '26');
      expect(leaves(tester, 'GTC:quart'), '');
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(pricesSent(hub.sent.single), [('GTC:quart', '26.00', null)]);
      expect((hub.sent.single['changes'] as List).single['data'], isNot(contains('cost')));
    });
  });

  group('the page', () {
    testWidgets('the note over the lines says what a new price changes and what it does not', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      expect(
        said(tester, 'prices-page-note'),
        'Type what one of each size sells for, then press Save. A new price counts for what is rung from then '
        'on: what is rung already keeps its price. The menu on your website and a printed menu are not changed '
        'from here.',
      );
      // (the line at the top has the room of the longest it can say with nothing aimed for, and no more)
      expect(find.text('New price for 00 of 00 sizes and 0 option'), findsOneWidget);
      // with nothing aimed for there is no filter, and Search has the row to itself
      expect(key('prices-missing'), findsNothing);
      expect(tester.getSize(key('prices-search')).width, 1400 - 32);
    });

    testWidgets('what the options add comes after the last of the dishes, and a search looks for an option too', (
      tester,
    ) async {
      // (what a box of an option keeps and says is in `option_prices_test.dart`)
      await pumpPrices(tester, OptionsHub());
      expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes');
      expect(tester.widget<TextField>(key('prices-search')).decoration!.hintText, 'Search dishes and options');
      for (final category in ['apps', 'mains', 'drinks', 'rice']) {
        await open(tester, category);
      }
      await bring(tester, 'prices-options');
      expect(
        tester.getTopLeft(key('prices-options')).dy,
        greaterThan(tester.getBottomLeft(key('prices/PFR:regular')).dy),
      );
      await bring(tester, 'prices-group:addons');
      expect(key('prices-option/addons:shrimp'), findsNothing); // shut, as a category is
      await tester.enterText(key('prices-search'), 'shrimp');
      await tester.pumpAndSettle();
      expect(key('prices-option/addons:shrimp'), findsOneWidget);
      expect(key('prices-category:apps'), findsNothing);
      await tester.enterText(key('prices-search'), 'zzz');
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-none'), 'No dish or option matches "zzz".');
      expect(find.byIcon(Icons.search_off), findsOneWidget);
    });

    testWidgets('a category opens in place and closes again', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      expect(key('prices/EGGROLL:regular'), findsNothing);
      await open(tester, 'apps');
      for (final size in ['EGGROLL:regular', 'WINGS:6pc', 'WINGS:12pc']) {
        expect(key('prices/$size'), findsOneWidget);
      }
      expect(key('prices/GTC:quart'), findsNothing);
      await open(tester, 'apps');
      expect(key('prices/EGGROLL:regular'), findsNothing);
    });

    testWidgets('a line for each size: its price as the menu has it, the price in its box, what that leaves', (
      tester,
    ) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      await open(tester, 'mains');
      expect(dishSays(tester, 'GTC'), "General Tso's Chicken");
      for (final (size, price, says) in [
        ('GTC:lunch', '11.95', r'Leaves $5.45 · food cost 54.4%'),
        ('GTC:pint', '13.95', priceNoCost),
        ('GTC:quart', '24.95', r'Leaves $20.85 · food cost 16.4%'),
        ('OLD:regular', '21.95', priceNoCost),
      ]) {
        expect(boxOf(tester, size), price, reason: size);
        expect(leaves(tester, size), says, reason: size);
        expect(meets(tester, size), '', reason: size); // nothing is aimed for
        final box = tester.widget<TextField>(key('prices/$size'));
        // a box here is never empty: what stands in it is selected when it is entered by Enter or Tab
        expect((box.decoration?.hintText, box.selectAllOnFocus, box.enabled), ('Price', true, true), reason: size);
        expect(box.controller!.selection.isCollapsed, isTrue, reason: size); // (not before anybody enters it)
      }
      expect(priceNoCost, 'No cost typed: what it leaves is not known');
      for (final words in [r'$11.95', r'$13.95', r'$24.95', r'$21.95', 'Lunch', 'Pint', 'Quart']) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      // a dish off sale is struck through, and a size off sale says so
      expect(tester.widget<Text>(key('prices-dish/OLD')).style?.decoration, TextDecoration.lineThrough);
      expect(tester.widget<Text>(key('prices-dish/GTC')).style?.decoration, isNot(TextDecoration.lineThrough));
      await open(tester, 'drinks');
      expect(find.text('Pitcher (off sale)'), findsOneWidget);
      expect(boxOf(tester, 'TSINGTAO:pitcher'), '18.00');
    });

    testWidgets('a price typed says what it leaves, is counted, and one Save sends it and nothing else', (
      tester,
    ) async {
      final hub = CostsHub(costs: costs);
      await pumpPrices(tester, hub);
      await open(tester, 'mains');
      await type(tester, 'GTC:lunch', '21.5');
      expect(leaves(tester, 'GTC:lunch'), r'Leaves $15.00 · food cost 30.2%');
      expect(boxOf(tester, 'GTC:lunch'), '21.5'); // what was typed stays as typed
      expect(find.text(r'$11.95'), findsOneWidget); // the price the menu has stays while another is typed
      expect(said(tester, 'prices-count'), 'New price for 1 of 10 sizes');
      expect(said(tester, 'prices-category-count:mains'), 'new price for 1 of 4');
      expect(said(tester, 'prices-category-count:apps'), 'new price for 0 of 3');
      await type(tester, 'GTC:quart', '26');
      expect(leaves(tester, 'GTC:quart'), r'Leaves $21.90 · food cost 15.8%');
      expect(said(tester, 'prices-count'), 'New price for 2 of 10 sizes');
      await tester.tap(find.text('Save 2'));
      await tester.pumpAndSettle();
      // the two sizes, each with its new price and the cost it had: nothing else of the menu
      expect(pricesSent(hub.sent.single), [('GTC:lunch', '21.50', '6.50'), ('GTC:quart', '26.00', '4.10')]);
      expect(
        [for (final change in hub.sent.single['changes'] as List) (change as Map)['kind']],
        ['variant', 'variant'],
      );
      expect(hub.sent.single['revision'], 7);
      // the page is still open where it was, on the menu as the hub has it now
      expect(barSays(tester), ('All the prices', 'revision 8'));
      expect((boxOf(tester, 'GTC:lunch'), boxOf(tester, 'GTC:quart')), ('21.50', '26.00'));
      expect(find.text(r'$21.50'), findsOneWidget);
      expect(find.text(r'$11.95'), findsNothing);
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      expect(said(tester, 'prices-category-count:mains'), 'new price for 0 of 4');
      expect(find.text('Saved'), findsOneWidget);
      // and what is typed next is sent alone
      await type(tester, 'GTC:pint', '15');
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(pricesSent(hub.sent.last), [('GTC:pint', '15.00', null)]);
      expect(hub.sent.last['revision'], 8);
    });

    testWidgets('a price typed back to what the menu has is no change', (tester) async {
      final hub = CostsHub(costs: costs);
      await pumpPrices(tester, hub);
      await open(tester, 'mains');
      await type(tester, 'GTC:quart', '25');
      expect(find.text('Save 1'), findsOneWidget);
      await type(tester, 'GTC:quart', '24.95');
      expect(find.text('Saved'), findsOneWidget);
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      await type(tester, 'GTC:quart', '0'); // nothing at all is a price
      expect(leaves(tester, 'GTC:quart'), r'Costs $4.10 more than its price');
      expect(find.text('Save 1'), findsOneWidget);
      expect(hub.sent, isEmpty);
    });

    testWidgets('what is no price is said beside its box, and the size keeps the price the menu has', (tester) async {
      final hub = CostsHub(costs: costs);
      await pumpPrices(tester, hub);
      await open(tester, 'mains');
      await type(tester, 'GTC:quart', '26.123');
      expect(leaves(tester, 'GTC:quart'), notAPriceWords);
      expect(notAPriceWords, 'Not a price, so it is not kept');
      expect(find.text('Saved'), findsOneWidget); // the 24.95 the menu has is still its price
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      // an emptied box is no price either: a size always has one
      await type(tester, 'GTC:quart', '');
      expect(leaves(tester, 'GTC:quart'), notAPriceWords);
      expect(find.text('Saved'), findsOneWidget);
      // A hand on its way to what is no price passes what is one ("13.12" of "13.123"), and a box emptied a
      // key at a time holds "1" before it holds nothing: none of that is kept either.
      await typeByKey(tester, 'GTC:lunch', '13.123');
      expect(leaves(tester, 'GTC:lunch'), notAPriceWords);
      expect(find.text('Saved'), findsOneWidget);
      await typeByKey(tester, 'GTC:pint', '');
      expect((boxOf(tester, 'GTC:pint'), leaves(tester, 'GTC:pint')), ('', notAPriceWords));
      expect(find.text('Saved'), findsOneWidget);
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      // a price that was typed and then spoiled is not kept either: the size is back at the menu's
      await type(tester, 'OLD:regular', '23');
      expect(find.text('Save 1'), findsOneWidget);
      await type(tester, 'OLD:regular', '23..5');
      expect(find.text('Saved'), findsOneWidget);
      // (a box takes digits and a point: anything else never gets into it)
      await type(tester, 'OLD:regular', r'$2x1,95');
      expect(boxOf(tester, 'OLD:regular'), '2195');
      await type(tester, 'OLD:regular', '');
      // mended, it is kept and the line says what it leaves again
      await type(tester, 'GTC:quart', '26');
      expect(leaves(tester, 'GTC:quart'), r'Leaves $21.90 · food cost 15.8%');
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(pricesSent(hub.sent.single), [('GTC:quart', '26.00', '4.10')]);
      // read again, every box says what the hub keeps, the spoiled ones too
      expect(
        (boxOf(tester, 'GTC:lunch'), boxOf(tester, 'GTC:pint'), boxOf(tester, 'OLD:regular')),
        ('11.95', '13.95', '21.95'),
      );
    });

    testWidgets('a dish whose price is typed when it is rung has a box that takes nothing', (tester) async {
      final hub = CostsHub(costs: costs);
      await pumpPrices(tester, hub);
      await open(tester, 'mains');
      final box = tester.widget<TextField>(key('prices/LOBSTER:regular'));
      expect((box.enabled, box.controller!.text, box.decoration?.hintText), (false, '', null));
      expect(leaves(tester, 'LOBSTER:regular'), priceTypedWhenRung);
      expect(find.text('price typed when rung'), findsOneWidget);
      expect(dishSays(tester, 'LOBSTER'), 'Lobster with Ginger and Scallion');
      // it stands where a box stands: the lines are alike
      expect(tester.getRect(key('prices/LOBSTER:regular')).left, tester.getRect(key('prices/GTC:quart')).left);
      expect(tester.getSize(key('prices/LOBSTER:regular')), tester.getSize(key('prices/GTC:quart')));
      await tester.tap(key('prices/LOBSTER:regular'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(focused(tester, 'LOBSTER:regular'), isFalse);
      expect(find.text('Saved'), findsOneWidget);
    });

    testWidgets('Enter in a box goes on to the next box, and what stands there is selected', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      await open(tester, 'mains');
      await tester.tap(key('prices/GTC:lunch'));
      await tester.pumpAndSettle();
      expect(focused(tester, 'GTC:lunch'), isTrue);
      await tester.enterText(key('prices/GTC:lunch'), '12.5');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect((focused(tester, 'GTC:lunch'), focused(tester, 'GTC:pint')), (false, true));
      // so that what is typed takes the place of the price that stands there
      expect(
        tester.widget<TextField>(key('prices/GTC:pint')).controller!.selection,
        const TextSelection(baseOffset: 0, extentOffset: 5),
      );
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(focused(tester, 'GTC:quart'), isTrue);
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      // on to the next dish that has a price here: past the lobster, whose box takes nothing
      expect((focused(tester, 'LOBSTER:regular'), focused(tester, 'OLD:regular')), (false, true));
      expect(boxOf(tester, 'GTC:lunch'), '12.5'); // and what was typed stays as typed
      expect(find.text('Save 1'), findsOneWidget);
    });

    testWidgets('a search shows the dishes it finds with their category open, and an option by its name', (
      tester,
    ) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      await open(tester, 'drinks');
      await tester.enterText(key('prices-search'), 'wing');
      await tester.pumpAndSettle();
      expect(key('prices/WINGS:6pc'), findsOneWidget);
      expect(key('prices/WINGS:12pc'), findsOneWidget);
      expect(key('prices/EGGROLL:regular'), findsNothing); // of its category, only what was found
      expect(key('prices-category:mains'), findsNothing);
      expect(key('prices/TSINGTAO:bottle'), findsNothing);
      // by its code too, and a dish whose price is typed when it is rung is found as any other
      await tester.enterText(key('prices-search'), 'LOBSTER');
      await tester.pumpAndSettle();
      expect(key('prices/LOBSTER:regular'), findsOneWidget);
      // an option is found by its name, under its group, with no dish beside it
      await tester.enterText(key('prices-search'), 'white');
      await tester.pumpAndSettle();
      expect(key('prices-option/rice:white'), findsOneWidget);
      expect(key('prices-category:mains'), findsNothing);
      await tester.enterText(key('prices-search'), 'zzz');
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-none'), 'No dish or option matches "zzz".');
      // the search emptied, the page is as it was: what was open is open
      await tester.enterText(key('prices-search'), '');
      await tester.pumpAndSettle();
      expect(key('prices/TSINGTAO:bottle'), findsOneWidget);
      expect(key('prices/WINGS:6pc'), findsNothing);
    });

    testWidgets('what was found stands at the top, and the buttons under it', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs), size: const Size(390, 844));
      expect(key('prices-page-note'), findsOneWidget);
      expect(tester.getRect(key('prices-raise')).top, lessThan(tester.getRect(key('prices-category:apps')).top));
      await tester.enterText(key('prices-search'), 'wing');
      await tester.pumpAndSettle();
      expect(key('prices-page-note'), findsNothing);
      expect(tester.getRect(key('prices-category:apps')).top, tester.getRect(key('prices-list')).top);
      expect(tester.getRect(key('prices-raise')).top, greaterThan(tester.getRect(key('prices/WINGS:12pc')).bottom));
      // a price typed there can be started on a day from there
      await type(tester, 'WINGS:12pc', '20');
      expect(key('prices-ahead').hitTestable(), findsOneWidget);
      await tester.enterText(key('prices-search'), '');
      await tester.pumpAndSettle();
      expect(key('prices-page-note'), findsOneWidget);
    });

    testWidgets('a price typed in what was found stands in the whole list, which is where it was', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs), size: const Size(1400, 420));
      await open(tester, 'mains');
      await type(tester, 'GTC:pint', '13');
      ScrollPosition list() => tester
          .state<ScrollableState>(find.descendant(of: key('prices-list'), matching: find.byType(Scrollable)).first)
          .position;
      final was = list()..jumpTo(60);
      await tester.pumpAndSettle();
      await tester.enterText(key('prices-search'), 'general');
      await tester.pumpAndSettle();
      expect(list().pixels, 0);
      expect(boxOf(tester, 'GTC:pint'), '13.00');
      await type(tester, 'GTC:pint', '20');
      await tester.enterText(key('prices-search'), '');
      await tester.pumpAndSettle();
      expect(list(), same(was));
      expect(list().pixels, 60);
      expect(boxOf(tester, 'GTC:pint'), '20.00');
      expect(leaves(tester, 'GTC:pint'), isNot(''));
    });

    testWidgets('a cost typed on the page of every cost is what a price is held against here, and a price typed '
        'here is the price on the dish\'s own page', (tester) async {
      final hub = CostsHub(costs: costs);
      await pumpCosts(tester, hub);
      await tester.tap(key('costs-category:mains'));
      await tester.pumpAndSettle();
      await tester.enterText(key('costs/GTC:pint'), '5');
      await tester.pumpAndSettle();
      await tester.tap(key('costs-back'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-tile-count'), 'New price for 0 of 10 sizes'); // a cost is no price
      await tester.tap(key('prices-tile'));
      await tester.pumpAndSettle();
      await open(tester, 'mains');
      expect(leaves(tester, 'GTC:pint'), r'Leaves $8.95 · food cost 35.8%');
      await type(tester, 'GTC:pint', '20');
      expect(leaves(tester, 'GTC:pint'), r'Leaves $15.00 · food cost 25.0%');
      await tester.tap(key('prices-back'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-tile-count'), 'New price for 1 of 10 sizes');
      await tester.tap(find.text("General Tso's Chicken"));
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(key('GTC:pint/price')).initialValue, '20.00');
      expect(said(tester, 'GTC:pint/leaves'), r'Leaves $15.00 · food cost 25.0%');
      // and the other way round
      await tester.enterText(key('GTC:quart/price'), '27');
      await tester.pumpAndSettle();
      await tester.tap(key('prices-tile'));
      await tester.pumpAndSettle();
      await open(tester, 'mains');
      expect((boxOf(tester, 'GTC:pint'), boxOf(tester, 'GTC:quart')), ('20.00', '27.00'));
      expect(find.text(r'$24.95'), findsOneWidget); // (the price the menu has)
      expect(said(tester, 'prices-count'), 'New price for 2 of 10 sizes');
      await tester.tap(find.text('Save 2'));
      await tester.pumpAndSettle();
      expect(pricesSent(hub.sent.single), [('GTC:pint', '20.00', '5.00'), ('GTC:quart', '27.00', '4.10')]);
    });

    testWidgets('Reload puts back what the hub keeps', (tester) async {
      final hub = CostsHub(costs: costs);
      await pumpPrices(tester, hub);
      await open(tester, 'mains');
      await type(tester, 'GTC:quart', '29');
      await type(tester, 'GTC:lunch', '1.2.3');
      expect(find.text('Save 1'), findsOneWidget);
      await tester.tap(find.byTooltip('Reload'));
      await tester.pumpAndSettle();
      expect(find.text('Reload without saving?'), findsOneWidget);
      await tester.tap(find.text('Discard changes'));
      await tester.pumpAndSettle();
      expect((boxOf(tester, 'GTC:quart'), boxOf(tester, 'GTC:lunch')), ('24.95', '11.95'));
      expect(leaves(tester, 'GTC:quart'), r'Leaves $20.85 · food cost 16.4%');
      expect(leaves(tester, 'GTC:lunch'), r'Leaves $5.45 · food cost 54.4%');
      expect(find.text('Saved'), findsOneWidget);
      expect(hub.sent, isEmpty);
    });

    testWidgets('a save the hub refuses saves nothing and keeps what was typed', (tester) async {
      final hub = CostsHub(costs: costs)..refuse = 422;
      await pumpPrices(tester, hub);
      await open(tester, 'mains');
      await type(tester, 'GTC:lunch', '12.5');
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(find.text('Not saved'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(boxOf(tester, 'GTC:lunch'), '12.5');
      expect(find.text(r'$11.95'), findsOneWidget);
      expect(find.text('Save 1'), findsOneWidget);
      expect(barSays(tester), ('All the prices', 'revision 7'));
      // and it goes once the hub takes it
      hub.refuse = null;
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(pricesSent(hub.sent.last), [('GTC:lunch', '12.50', '6.50')]);
      expect(find.text('Saved'), findsOneWidget);
    });

    testWidgets('leaving the editor with prices typed asks first, from the page too', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      await open(tester, 'mains');
      await type(tester, 'GTC:lunch', '12.5');
      await tester.pageBack(); // to the dishes
      await tester.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsNothing);
      expect(key('prices-tile'), findsOneWidget);
      await tester.pageBack(); // out of the editor
      await tester.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('Save 1'), findsOneWidget);
    });

    testWidgets('a price a menu has of its own for a size is no word of its line, and is left as it is', (
      tester,
    ) async {
      // (it has a line and a box of its own under this one: `own_prices_test.dart`)
      final hub = CostsHub(costs: costs)..also = menusOfTheirOwn;
      await pumpPrices(tester, hub);
      await open(tester, 'mains');
      expect(leaves(tester, 'GTC:lunch'), r'Leaves $5.45 · food cost 54.4%'); // no menu has one for it
      expect(leaves(tester, 'GTC:pint'), priceNoCost);
      expect(leaves(tester, 'GTC:quart'), r'Leaves $20.85 · food cost 16.4%');
      await type(tester, 'GTC:quart', '3');
      expect(leaves(tester, 'GTC:quart'), r'Costs $1.10 more than its price');
      await type(tester, 'GTC:quart', '26');
      expect(leaves(tester, 'GTC:quart'), r'Leaves $21.90 · food cost 15.8%');
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      // the size alone is sent: nothing of where it is on the menus
      expect([for (final change in hub.sent.single['changes'] as List) (change as Map)['kind']], ['variant']);
      expect(pricesSent(hub.sent.single), [('GTC:quart', '26.00', '4.10')]);
    });

    testWidgets('a size that is new says so, and is not counted as another price', (tester) async {
      final catalog = MenuCatalog.fromJson(costsCatalog(costs: costs));
      catalog.put('variant', {
        'id': 'GTC:tray',
        'item': 'GTC',
        'code': 'tray',
        'names': {'en': 'Party tray'},
        'base_price': '60.00',
        'sort': 9,
        'active': true,
        'cost': null,
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) =>
                  PricesPage(catalog: catalog, onChanged: () => setState(() {}), onClose: () {}),
            ),
          ),
        ),
      );
      expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes');
      await open(tester, 'mains');
      expect(find.text('new size'), findsOneWidget);
      expect(boxOf(tester, 'GTC:tray'), '60.00');
      await type(tester, 'GTC:tray', '65');
      expect(catalog.get('variant', 'GTC:tray')!['base_price'], '65.00');
      expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes'); // it had no other price before
      // what is no price leaves it at what it had when its line was built: the menu had nothing for it
      await type(tester, 'GTC:tray', '65.123');
      expect(catalog.get('variant', 'GTC:tray')!['base_price'], '60.00');
      expect(leaves(tester, 'GTC:tray'), notAPriceWords);
    });

    testWidgets('a long menu builds only the lines near the screen', (tester) async {
      final json = costsCatalog();
      final catalog = json['catalog'] as Map<String, dynamic>;
      final one = (catalog['item'] as List).first as Map<String, dynamic>;
      final size = (catalog['variant'] as List).first as Map<String, dynamic>;
      catalog['item'] = [
        for (var n = 0; n < 120; n++)
          {
            ...one,
            'key': 'D$n',
            'code': 'D$n',
            'category': 'mains',
            'names': {'en': 'Dish number $n'},
            'sort': n,
          },
      ];
      catalog['variant'] = [
        for (var n = 0; n < 120; n++)
          for (final (i, name) in ['Small', 'Medium', 'Large', 'Tray', 'Half tray'].indexed)
            {
              ...size,
              'key': 'D$n:s$i',
              'id': 'D$n:s$i',
              'item': 'D$n',
              'code': 's$i',
              'names': {'en': name},
              'base_price': '${10 + i}.00',
              'sort': i,
              'cost': null,
            },
      ];
      final hub = _OneMenuHub(json);
      await pumpPrices(tester, hub);
      expect(said(tester, 'prices-count'), 'New price for 0 of 600 sizes');
      await open(tester, 'mains');
      expect(find.byType(TextField).evaluate().length, lessThan(60)); // 600 boxes, and a screenful of them built
      await type(tester, 'D119:s4', '17');
      expect(said(tester, 'prices-count'), 'New price for 1 of 600 sizes');
      // a price typed far up the list is still kept when its line is no longer built
      await type(tester, 'D0:s0', '11.5');
      await bring(tester, 'prices/D119:s4');
      expect(key('prices/D0:s0'), findsNothing);
      expect(boxOf(tester, 'D119:s4'), '17.00'); // (built anew, it says what the menu keeps)
      // and built anew, a box that comes to hold no price still puts its size back at the menu's price
      await type(tester, 'D119:s4', '');
      expect(said(tester, 'prices-count'), 'New price for 1 of 600 sizes');
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(pricesSent(hub.sent.single), [('D0:s0', '11.50', null)]);
    });
  });

  group('with a food cost to aim for', () {
    testWidgets('the line counts the sizes over it, a category flags them, and a size over says the price that '
        'would meet it', (tester) async {
      final hub = CostsHub(costs: aimed, aim: 30);
      await pumpPrices(tester, hub);
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes · 3 over your 30%');
      // (the room it keeps is that of every size over)
      expect(find.text('New price for 00 of 00 sizes and 0 option · 00 over your 00%'), findsOneWidget);
      expect(said(tester, 'prices-page-note'), startsWith(pricesNote));
      expect(said(tester, 'prices-page-note'), contains('You aim for a food cost of 30%'));
      expect(said(tester, 'prices-page-note'), endsWith('No price changes by itself.'));
      expect((flag(tester, 'apps'), flag(tester, 'mains'), flag(tester, 'drinks')), ('2', null, '1'));
      final spoken = find.descendant(of: key('prices-category-over:apps'), matching: find.byType(Semantics)).first;
      expect(tester.widget<Semantics>(spoken).properties.label, '2 over your 30%');

      await open(tester, 'apps');
      expect(leaves(tester, 'EGGROLL:regular'), r'Leaves $2.95 · food cost 40.4% · $6.67 would meet your 30%');
      expect(meets(tester, 'EGGROLL:regular'), r'$6.67 would meet your 30%');
      expect((leaves(tester, 'WINGS:6pc'), meets(tester, 'WINGS:6pc')), (r'Leaves $6.97 · food cost 29.9%', ''));
      expect(meets(tester, 'WINGS:12pc'), r'$18.00 would meet your 30%');
      // a higher price that is still over says so still; the price it names takes it off the count
      await type(tester, 'EGGROLL:regular', '6.5');
      expect(leaves(tester, 'EGGROLL:regular'), r'Leaves $4.50 · food cost 30.8% · $6.67 would meet your 30%');
      expect(said(tester, 'prices-count'), 'New price for 1 of 10 sizes · 3 over your 30%');
      await type(tester, 'EGGROLL:regular', '6.67');
      expect(
        (leaves(tester, 'EGGROLL:regular'), meets(tester, 'EGGROLL:regular')),
        (r'Leaves $4.67 · food cost 30.0%', ''),
      );
      expect(said(tester, 'prices-count'), 'New price for 1 of 10 sizes · 2 over your 30%');
      expect(flag(tester, 'apps'), '1');
      // a price under what the size costs is said by how much, and with no food cost: it tells nothing more
      await type(tester, 'EGGROLL:regular', '1');
      expect(leaves(tester, 'EGGROLL:regular'), r'Costs $1.00 more than its price · $6.67 would meet your 30%');
      expect(meets(tester, 'EGGROLL:regular'), r'$6.67 would meet your 30%');
      expect(flag(tester, 'apps'), '2');
      // nothing fills a price in: the box holds what was typed, and Save what was typed
      expect(boxOf(tester, 'WINGS:12pc'), '17.95');
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(pricesSent(hub.sent.single), [('EGGROLL:regular', '1.00', '2.00')]);
      // a dish whose price is typed when it is rung is held against nothing, and a size off sale still is
      await open(tester, 'mains');
      expect((leaves(tester, 'LOBSTER:regular'), meets(tester, 'LOBSTER:regular')), (priceTypedWhenRung, ''));
      await open(tester, 'drinks');
      expect(meets(tester, 'TSINGTAO:pitcher'), r'$30.00 would meet your 30%');
      for (final size in ['EGGROLL:regular', 'WINGS:12pc', 'TSINGTAO:pitcher']) {
        await bring(tester, 'prices/$size');
        whole(tester, size);
      }
    });

    testWidgets('the filter lists the sizes over it, and a size stays while its price is typed', (tester) async {
      final hub = CostsHub(costs: aimed, aim: 30);
      await pumpPrices(tester, hub);
      final chip = tester.widget<FilterChip>(key('prices-missing'));
      expect(((chip.label as Text).data, chip.selected, chip.showCheckmark), ('Over your 30%', false, false));
      await tester.tap(key('prices-missing'));
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(key('prices-missing')).selected, isTrue);
      // the categories that have a size over, closed as they were: Chef's Specials has none
      expect(key('prices-category:mains'), findsNothing);
      expect(key('prices-category:apps'), findsOneWidget);
      expect(key('prices-category:drinks'), findsOneWidget);
      await open(tester, 'apps');
      expect(key('prices/EGGROLL:regular'), findsOneWidget);
      expect(key('prices/WINGS:6pc'), findsNothing); // within it
      expect(key('prices/WINGS:12pc'), findsOneWidget);
      expect(dishSays(tester, 'WINGS'), 'Chicken Wings'); // (its name is on the first of its sizes listed)
      // its price typed, a size stays where it is: no row leaves from under the hand
      await type(tester, 'EGGROLL:regular', '6.67');
      expect(said(tester, 'prices-count'), 'New price for 1 of 10 sizes · 2 over your 30%');
      expect(key('prices/EGGROLL:regular'), findsOneWidget);
      // a search looks among them only
      await tester.enterText(key('prices-search'), 'tso');
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-none'), 'No dish matches "tso" among the sizes over the food cost you aim for.');
      expect(find.byIcon(Icons.search_off), findsOneWidget);
      await tester.enterText(key('prices-search'), '');
      await tester.pumpAndSettle();
      // turned off, the page lists every size again; turned on, it reads anew
      await tester.tap(key('prices-missing'));
      await tester.pumpAndSettle();
      expect(key('prices/WINGS:6pc'), findsOneWidget);
      expect(key('prices-category:mains'), findsOneWidget);
      await tester.tap(key('prices-missing'));
      await tester.pumpAndSettle();
      expect(key('prices/EGGROLL:regular'), findsNothing);
      expect(key('prices/WINGS:12pc'), findsOneWidget);
      // the rest raised, nothing is over, and the page says so
      await type(tester, 'WINGS:12pc', '18');
      await open(tester, 'drinks');
      await type(tester, 'TSINGTAO:pitcher', '30');
      expect(said(tester, 'prices-count'), 'New price for 3 of 10 sizes · 0 over your 30%');
      await tester.tap(key('prices-missing'));
      await tester.pumpAndSettle();
      await tester.tap(key('prices-missing'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-none'), 'No size is over the food cost you aim for.');
      expect(find.byIcon(Icons.sell_outlined), findsOneWidget); // (the page's own picture: nothing was searched for)
      expect(find.byIcon(Icons.search_off), findsNothing);
      await tester.tap(find.text('Save 3'));
      await tester.pumpAndSettle();
      expect(pricesSent(hub.sent.single), [
        ('EGGROLL:regular', '6.67', '2.00'),
        ('WINGS:12pc', '18.00', '5.40'),
        ('TSINGTAO:pitcher', '30.00', '9.00'),
      ]);
    });

    testWidgets('a category\'s own number and a dish\'s own are what their sizes are held to', (tester) async {
      await pumpPrices(tester, CostsHub(costs: aimed, aim: 30, aims: {'apps': 45}, dishAims: {'TSINGTAO': 40}));
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes · 1 over the aim');
      expect((tester.widget<FilterChip>(key('prices-missing')).label as Text).data, 'Over the aim');
      expect(said(tester, 'prices-category-count:apps'), 'new price for 0 of 3 · aims for 45%');
      // (with its number the count keeps the room of the longest it can come to say)
      expect(find.text('new price for 0 of 0 · aims for 00%'), findsOneWidget);
      expect(said(tester, 'prices-category-count:drinks'), 'new price for 0 of 3');
      expect((flag(tester, 'apps'), flag(tester, 'mains'), flag(tester, 'drinks')), (null, null, '1'));
      await open(tester, 'apps');
      // 40.4% is within the 45% its category aims for
      expect(
        (leaves(tester, 'EGGROLL:regular'), meets(tester, 'EGGROLL:regular')),
        (r'Leaves $2.95 · food cost 40.4%', ''),
      );
      await type(tester, 'EGGROLL:regular', '4');
      expect(leaves(tester, 'EGGROLL:regular'), r'Leaves $2.00 · food cost 50.0% · $4.45 would meet your 45%');
      expect(said(tester, 'prices-category-count:apps'), 'new price for 1 of 3 · aims for 45%');
      await open(tester, 'drinks');
      expect(dishSays(tester, 'TSINGTAO'), 'Tsingtao · aims for 40%');
      expect(dishSays(tester, 'MAITAI'), 'Mai Tai');
      expect(leaves(tester, 'TSINGTAO:pitcher'), r'Leaves $9.00 · food cost 50.0% · $22.50 would meet your 40%');
      await tester.tap(key('prices-missing'));
      await tester.pumpAndSettle();
      expect(key('prices/TSINGTAO:pitcher'), findsOneWidget);
      expect(key('prices/EGGROLL:regular'), findsOneWidget); // over since its price was typed, and read as it is
      expect(key('prices/TSINGTAO:bottle'), findsNothing);
    });

    testWidgets('the filter holds a dish to its own number, and lists no dish whose price is typed when it is rung', (
      tester,
    ) async {
      // the egg roll (40.4%) is within the 45% it aims for; the mai tai (25.0%) is over its 20%; the lobster
      // costs 18.00 and the menu has a price for it all the same, which nothing is rung at
      final hub = CostsHub(
        costs: {...aimed, 'MAITAI:regular': '3.00'},
        aim: 30,
        dishAims: {'EGGROLL': 45, 'MAITAI': 20},
      )..prices['LOBSTER:regular'] = '10.00';
      await pumpPrices(tester, hub);
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes · 3 over the aim');
      await open(tester, 'mains');
      expect((leaves(tester, 'LOBSTER:regular'), meets(tester, 'LOBSTER:regular')), (priceTypedWhenRung, ''));
      expect(boxOf(tester, 'LOBSTER:regular'), '');
      await open(tester, 'mains');
      await tester.tap(key('prices-missing'));
      await tester.pumpAndSettle();
      expect(key('prices-category:mains'), findsNothing);
      await open(tester, 'apps');
      await open(tester, 'drinks');
      expect(key('prices/EGGROLL:regular'), findsNothing);
      expect(key('prices/WINGS:12pc'), findsOneWidget);
      expect(key('prices/MAITAI:regular'), findsOneWidget);
      expect(key('prices/TSINGTAO:pitcher'), findsOneWidget);
      expect(key('prices/TSINGTAO:bottle'), findsNothing);
      expect(meets(tester, 'MAITAI:regular'), r'$15.00 would meet your 20%');
    });

    testWidgets('a heading with its own number keeps the room of a new price for every size', (tester) async {
      final hub = CostsHub(costs: aimed, aim: 30, aims: {'apps': 45})
        ..also = (catalog) {
          final sizes = catalog['variant'] as List;
          final one = (sizes.first as Map).cast<String, dynamic>();
          expect(one['id'], 'EGGROLL:regular');
          for (var n = 1; n <= 9; n++) {
            sizes.add({
              ...one,
              'key': 'EGGROLL:box$n',
              'id': 'EGGROLL:box$n',
              'code': 'box$n',
              'names': {'en': 'Box of $n'},
              'sort': n,
            });
          }
        };
      await pumpPrices(tester, hub);
      expect(said(tester, 'prices-category-count:apps'), 'new price for 0 of 12 · aims for 45%');
      // (two figures of two digits: "new price for 12 of 12" is the longest it comes to say)
      expect(find.text('new price for 00 of 00 · aims for 00%'), findsOneWidget);
    });

    testWidgets('where only dishes aim for a number, the others are held to nothing', (tester) async {
      await pumpPrices(tester, CostsHub(costs: aimed, dishAims: {'EGGROLL': 35}));
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes · 1 over the aim');
      await open(tester, 'apps');
      expect(leaves(tester, 'EGGROLL:regular'), r'Leaves $2.95 · food cost 40.4% · $5.72 would meet your 35%');
      expect((leaves(tester, 'WINGS:12pc'), meets(tester, 'WINGS:12pc')), (r'Leaves $12.55 · food cost 30.1%', ''));
    });
  });

  group('nothing moves', () {
    // (taller than a device, so every line asked about is on the screen and built)
    for (final (name, size, scale, dark) in [
      ('a desk screen', const Size(1400, 1000), 1.0, false),
      ('a tablet held upright', const Size(768, 1400), 1.0, false),
      ('a phone', const Size(390, 1800), 1.0, false),
      ('a phone in the dark', const Size(390, 1800), 1.0, true),
      ('a wider phone', const Size(402, 1800), 1.0, false),
      ('a small phone', const Size(320, 2400), 1.0, false),
      // (in the test's type, as wide as it is tall, a line of this page is a screen high there)
      ('a small phone with large type', const Size(320, 9000), 1.6, false),
    ]) {
      testWidgets('while a price is typed, on $name', (tester) async {
        final hub = CostsHub(costs: costs, aim: 30)..also = menusOfTheirOwn;
        await pumpPrices(tester, hub, size: size, scale: scale, dark: dark);
        await open(tester, 'mains');
        const lines = [
          'prices-row/GTC:lunch',
          'prices/GTC:lunch',
          'prices-row/GTC:pint',
          'prices/GTC:pint',
          'prices-row/GTC:quart',
          'prices/GTC:quart',
          'prices-row/LOBSTER:regular',
          'prices-row/OLD:regular',
          'prices-category:drinks',
          'prices-category-over:mains',
          'prices-search',
          'prices-missing',
          'prices-back',
          'prices-list',
        ];
        final where = stand(tester, lines);
        // the lunch size costs 6.50 and is held to 30%: under its cost, over the number, at it, far past it
        for (final text in ['1', '12', '12.', '12.5', '12.555', '', '.', '6.5', '6.49', '21.66', '21.67', '99999.99']) {
          await tester.enterText(key('prices/GTC:lunch'), text);
          await tester.pumpAndSettle();
          expect(stand(tester, lines), where, reason: 'after "$text"');
          whole(tester, 'GTC:lunch');
        }
        // a size with no cost, and one a menu has a price of its own for: the longest things a line says
        for (final text in ['1', '', '14.95', '99999.99']) {
          await tester.enterText(key('prices/GTC:pint'), text);
          await tester.pumpAndSettle();
          expect(stand(tester, lines), where, reason: 'the pint after "$text"');
          whole(tester, 'GTC:pint');
        }
        for (final text in ['1', '13.66', '13.67', '']) {
          await tester.enterText(key('prices/GTC:quart'), text);
          await tester.pumpAndSettle();
          expect(stand(tester, lines), where, reason: 'the quart after "$text"');
          whole(tester, 'GTC:quart');
        }
        whole(tester, 'LOBSTER:regular');
        whole(tester, 'OLD:regular');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the line at the top grows to its longest and pushes nothing down, on a phone', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs, aim: 30), size: const Size(390, 2400));
      for (final category in ['apps', 'mains', 'drinks']) {
        await open(tester, category);
      }
      const lines = ['prices-search', 'prices-missing', 'prices-back', 'prices-list', 'prices-row/MAITAI:regular'];
      final where = stand(tester, lines);
      for (final size in [...costs.keys, 'GTC:pint', 'OLD:regular', 'TSINGTAO:pitcher']) {
        await tester.enterText(key('prices/$size'), '1');
        await tester.pumpAndSettle();
        expect(stand(tester, lines), where, reason: size);
      }
      expect(said(tester, 'prices-count'), 'New price for 10 of 10 sizes · 7 over your 30%');
      // (the room kept is that of the longest the line can become: every size with a new price, and over)
      expect(
        longestPricesLine(costCategories(MenuCatalog.fromJson(costsCatalog())), const FoodCostAim(30)).length,
        greaterThanOrEqualTo(said(tester, 'prices-count').length),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('on a phone', () {
    for (final (name, size, dark, scale) in [
      ('a phone', const Size(390, 844), false, 1.0),
      ('a phone in the dark', const Size(390, 844), true, 1.0),
      ('a small phone', const Size(320, 568), false, 1.0),
      ('a small phone with large type', const Size(320, 568), false, 1.6),
    ]) {
      testWidgets('the tile is reached and the page fits on $name', (tester) async {
        final hub = CostsHub(costs: costs, aim: 30);
        await pumpCosts(tester, hub, size: size, dark: dark, scale: scale, page: false);
        expect(find.byTooltip('Saved'), findsOneWidget);
        await bring2(tester, 'prices-tile');
        await tester.tap(key('prices-tile'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.getSize(key('prices-list')).width, size.width);
        for (final category in ['apps', 'mains', 'drinks']) {
          await open(tester, category);
        }
        await type(tester, 'WINGS:6pc', '11.67');
        await type(tester, 'GTC:pint', '15');
        await type(tester, 'GTC:lunch', '1');
        whole(tester, 'GTC:lunch');
        expect(leaves(tester, 'GTC:lunch'), r'Costs $5.50 more than its price · $21.67 would meet your 30%');
        await type(tester, 'OLD:regular', '4.123');
        whole(tester, 'OLD:regular');
        expect(leaves(tester, 'OLD:regular'), notAPriceWords);
        await bring(tester, 'prices/LOBSTER:regular');
        whole(tester, 'LOBSTER:regular');
        await type(tester, 'MAITAI:regular', '99999.99');
        expect(tester.takeException(), isNull);
        // under its name, what a size leaves; beside them, its box
        await bring(tester, 'prices/GTC:pint');
        final box = tester.getRect(key('prices/GTC:pint')), words = tester.getRect(key('prices-leaves/GTC:pint'));
        expect(words.right, lessThanOrEqualTo(box.left));
        expect(words.top, greaterThan(tester.getRect(find.text(r'Pint · $13.95')).top));
        expect(box.right, lessThanOrEqualTo(size.width));
        // (a line keeps the room it always had at the edges of the page, left and right)
        final line = tester.getRect(key('prices-row/GTC:pint'));
        expect((tester.getRect(find.text(r'Pint · $13.95')).left - line.left, line.right - box.right), (16, 16));
        // how many changes wait is a mark on Save
        final mark = tester.widget<Badge>(key('menu-save-count'));
        expect((mark.isLabelVisible, (mark.label as Text).data), (true, '4'));
        await tester.tap(key('menu-save'));
        await tester.pumpAndSettle();
        expect(pricesSent(hub.sent.single), [
          ('WINGS:6pc', '11.67', '3.50'),
          ('GTC:lunch', '1.00', '6.50'),
          ('GTC:pint', '15.00', null),
          ('MAITAI:regular', '99999.99', '3.00'),
        ]);
        expect(tester.widget<Badge>(key('menu-save-count')).isLabelVisible, isFalse);
        await tester.tap(key('prices-missing'));
        await tester.pumpAndSettle();
        await tester.enterText(key('prices-search'), 'tso');
        await tester.pumpAndSettle();
        expect(key('prices/GTC:lunch'), findsOneWidget);
        expect(key('prices/GTC:quart'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('on a tablet each size is one line, with what its price leaves beside its box', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs, aim: 30), size: const Size(768, 1024));
      expect(find.text('Check'), findsOneWidget);
      await open(tester, 'mains');
      await type(tester, 'GTC:lunch', '1');
      final box = tester.getRect(key('prices/GTC:lunch')), words = tester.getRect(key('prices-leaves/GTC:lunch'));
      expect(words.left, greaterThanOrEqualTo(box.right));
      whole(tester, 'GTC:lunch');
      final line = tester.getRect(key('prices-row/GTC:lunch'));
      expect((tester.getRect(find.text("General Tso's Chicken")).left - line.left, line.right - words.right), (16, 16));
      expect(tester.takeException(), isNull);
    });
  });
}

/// Brings a row of the editor's list of dishes on to the screen (the tile, on a phone with large type).
Future<void> bring2(WidgetTester tester, String name) async {
  await tester.ensureVisible(key(name));
  await tester.pumpAndSettle();
}

/// A hub that sends one menu, with the prices saved since.
class _OneMenuHub extends CostsHub {
  _OneMenuHub(this.json);

  final Map<String, dynamic> json;

  @override
  Map<String, dynamic> catalog() {
    for (final size in ((json['catalog'] as Map)['variant'] as List).cast<Map<String, dynamic>>()) {
      if (prices[size['id']] case final price?) size['base_price'] = price;
    }
    return {...json, 'revision': revision};
  }
}
