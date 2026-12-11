import 'dart:convert';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/food_cost_aim.dart';
import 'package:pos_app/menu_admin.dart';
import 'package:pos_app/screens/dish_price_dialog.dart' show notAPriceWords;
import 'package:pos_app/screens/menu_costs.dart';
import 'package:pos_app/screens/menu_prices.dart';
import 'package:pos_app/settings.dart';

import 'costs_page_test.dart' show key, pumpCosts, said;
import 'option_cost_test.dart' show OptionsHub, openGroupPage, optionsCatalog, typedIn, wordsFit;
import 'prices_page_test.dart' show bring, open, pumpPrices;
import 'prices_page_test.dart' as sizes show type;

/// What the options add, on the page of every price (docs/prices-page.md, "What the options add"): after the
/// dishes the page lists each option group, and an option has a box that holds what it adds to the price of
/// a dish, as a size has one for its price. These tests are about what is listed and what is not, what a
/// box keeps, that one Save sends the options with the sizes, and that nothing moves while an amount is
/// typed. The raise by a percent that takes the options along is in `raise_options_test.dart`.

/// A hub for the editor that keeps what is saved of the sizes and of the options, the prices too: the menu
/// read after a save says what each size sells for and what each option adds as it was saved. It says the
/// food cost aimed for where a test gives it one.
class AddsHub extends OptionsHub {
  AddsHub({super.options, super.keeps, int? aim}) {
    this.aim = aim;
  }

  /// What the options add as it was saved since the hub began, by option.
  final adds = <String, String>{};

  @override
  Map<String, dynamic> catalog() {
    final json = super.catalog();
    final catalog = (json['catalog'] as Map).cast<String, dynamic>();
    for (final size in (catalog['variant'] as List).cast<Map<String, dynamic>>()) {
      if (prices[size['id']] case final price?) size['base_price'] = price;
    }
    for (final option in (catalog['option'] as List).cast<Map<String, dynamic>>()) {
      if (adds[option['id']] case final price?) option['price'] = price;
    }
    also?.call(catalog);
    return json;
  }

  @override
  PosApi api() => PosApi(
    Settings(device: 'mac1', endpoints: ['http://hub:8000']),
    client: MockClient((request) async {
      switch (request.url.path) {
        case '/settings/food_cost':
          return http.Response(jsonEncode({'aim_percent': aim}), 200, headers: {'content-type': 'application/json'});
        case '/admin/menu':
          reads++;
          return http.Response.bytes(
            utf8.encode(jsonEncode(catalog())),
            200,
            headers: {'content-type': 'application/json'},
          );
        case '/admin/menu/changes':
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          sent.add(body);
          for (final change in (body['changes'] as List).cast<Map<String, dynamic>>()) {
            final data = change['data'] as Map<String, dynamic>?;
            if (change['op'] != 'put' || data == null) continue;
            if (change['kind'] == 'variant') {
              costs['${data['id']}'] = data['cost'] as String?;
              prices['${data['id']}'] = '${data['base_price']}';
            }
            if (change['kind'] == 'option') {
              if (data.containsKey('cost')) options['${data['id']}'] = data['cost'] as String?;
              adds['${data['id']}'] = '${data['price']}';
            }
          }
          revision++;
          return http.Response(jsonEncode({'revision': revision, 'updated': 1, 'errors': [], 'warnings': []}), 200);
      }
      return http.Response('{}', 404);
    }),
  );
}

/// What the box of an option holds, on the page of every price.
String boxOf(WidgetTester tester, String option) =>
    tester.widget<TextField>(key('prices-option/$option')).controller!.text;

/// What the line beside the box of an option says.
String leaves(WidgetTester tester, String option) => said(tester, 'prices-option-leaves/$option');

/// The words [text] on the line of an option.
Finder onLine(String option, String text) =>
    find.descendant(of: key('prices-option-row/$option'), matching: find.text(text));

/// Opens an option group of the page of every price, or closes one that is open.
Future<void> openGroup(WidgetTester tester, String group) async {
  await bring(tester, 'prices-group:$group');
  await tester.tap(key('prices-group:$group'));
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String option, String text) async {
  await bring(tester, 'prices-option/$option');
  await tester.enterText(key('prices-option/$option'), text);
  await tester.pumpAndSettle();
}

/// Types [text] into the box of an option a key at a time, as a hand does: the box is emptied first, a
/// backspace at a time, so it holds every text there is on the way.
Future<void> typeByKey(WidgetTester tester, String option, String text) async {
  await bring(tester, 'prices-option/$option');
  var holds = boxOf(tester, option);
  while (holds.isNotEmpty) {
    holds = holds.substring(0, holds.length - 1);
    await tester.enterText(key('prices-option/$option'), holds);
    await tester.pump();
  }
  for (var n = 1; n <= text.length; n++) {
    await tester.enterText(key('prices-option/$option'), text.substring(0, n));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// The changes of a save as (kind, id, what it sells for or adds), in the order they were sent.
List<(String, String, String?)> changesOf(Map<String, dynamic> body) => [
  for (final change in (body['changes'] as List).cast<Map<String, dynamic>>())
    (
      '${change['kind']}',
      '${change['data']['id']}',
      (change['kind'] == 'option' ? change['data']['price'] : change['data']['base_price']) as String?,
    ),
];

List<Rect> stand(WidgetTester tester, List<String> names) => [for (final name in names) tester.getRect(key(name))];

void main() {
  group('what the page reckons', () {
    test('the options that have an amount to type, group by group in the editor\'s order', () {
      final catalog = MenuCatalog.fromJson(optionsCatalog());
      // (a group's code, and the codes of its options as one line of words)
      List<(String, String)> listed() => [
        for (final group in priceGroups(catalog))
          (group.code, [for (final option in group.options) option['code']].join(' ')),
      ];
      expect(listed(), [
        ('addons', 'shrimp sauce nomsg scallops'), // one that adds nothing and one off sale too
        ('rice', 'white brown'), // "No rice" takes money off: no amount of this kind to type
        ('side', 'EGGROLL soup'), // "Nothing yet" has no option
      ]);
      // what the menu does not charge as an amount on top is no price: the number of an option that is free,
      // or that rings at the price of another dish
      final sauce = catalog.get('option', 'addons:sauce')!;
      for (final (mode, lists) in [('free', false), ('linked', false), ('absolute', true), ('delta', true)]) {
        sauce['price_mode'] = mode;
        expect(addsAPrice(sauce), lists, reason: mode);
        expect(listed().first.$2, lists ? 'shrimp sauce nomsg scallops' : 'shrimp nomsg scallops', reason: mode);
      }
      sauce.remove('price_mode'); // (a menu that says no way of pricing adds the amount)
      expect(addsAPrice(sauce), isTrue);
      expect(addsAPrice({'price_mode': 'delta', 'price': '-0.01'}), isFalse);
      expect(addsAPrice({'price_mode': 'delta', 'price': '0.00'}), isTrue);
      expect(addsAPrice({'price_mode': 'delta'}), isTrue);
      // a group none of whose options has such an amount is not listed
      catalog.get('option', 'rice:white')!['price_mode'] = 'free';
      catalog.get('option', 'rice:brown')!['price_mode'] = 'free';
      expect([for (final (code, _) in listed()) code], ['addons', 'side']);
    });

    test('a hub that keeps no cost for an option has the options listed all the same', () {
      final catalog = MenuCatalog.fromJson(optionsCatalog(keeps: false));
      expect(catalog.keepsOptionCosts, isFalse);
      expect(
        [for (final group in priceGroups(catalog)) (group.code, group.options.length)],
        [('addons', 4), ('rice', 2), ('side', 2)],
      );
    });

    test('an option has a new amount where it adds another than the menu had; one that is new has none', () {
      final catalog = MenuCatalog.fromJson(optionsCatalog());
      final shrimp = catalog.get('option', 'addons:shrimp')!;
      expect(newOptionPrice(catalog, shrimp), isFalse);
      shrimp['price'] = '3.25';
      expect(newOptionPrice(catalog, shrimp), isTrue);
      shrimp['price'] = '3.00';
      expect(newOptionPrice(catalog, shrimp), isFalse);
      shrimp['cost'] = '2.00'; // (another cost is no other price)
      expect(newOptionPrice(catalog, shrimp), isFalse);
      final fresh = {...shrimp, 'id': 'addons:crab', 'code': 'crab', 'price': '4.00'};
      catalog.put('option', fresh);
      expect(newOptionPrice(catalog, catalog.get('option', 'addons:crab')!), isFalse);
    });

    test('the line at the top counts the options with a new amount, and never of how many', () {
      final catalog = MenuCatalog.fromJson(optionsCatalog());
      String line([FoodCostAim? aim]) => pricesLine(catalog, costCategories(catalog), aim, priceGroups(catalog));
      expect(line(), 'New price for 0 of 11 sizes');
      catalog.get('option', 'addons:shrimp')!['price'] = '3.25';
      expect(line(), 'New price for 0 of 11 sizes and 1 option');
      catalog.get('option', 'rice:brown')!['price'] = '1.50';
      catalog.get('variant', 'EGGROLL:regular')!['base_price'] = '5.25';
      expect(line(), 'New price for 1 of 11 sizes and 2 options');
      // before what it says of the food cost aimed for
      expect(line(const FoodCostAim(30)), 'New price for 1 of 11 sizes and 2 options · 0 over your 30%');
      // one that is not listed is not counted, whatever stands in it
      catalog.get('option', 'rice:none')!['price'] = '-2.00';
      expect(line(), 'New price for 1 of 11 sizes and 2 options');
      // with no group said it is the sizes alone, as it was
      expect(pricesLine(catalog, costCategories(catalog)), 'New price for 1 of 11 sizes');
    });

    test('the longest the line can become: a new amount for every option listed, in the widest digit', () {
      final catalog = MenuCatalog.fromJson(optionsCatalog());
      final categories = costCategories(catalog);
      expect(longestPricesLine(categories, null, priceGroups(catalog)), 'New price for 00 of 00 sizes and 0 options');
      expect(
        longestPricesLine(categories, const FoodCostAim(30), priceGroups(catalog)),
        'New price for 00 of 00 sizes and 0 options · 00 over your 00%',
      );
      expect(longestPricesLine(categories), 'New price for 00 of 00 sizes');
      // it is never shorter than the line itself, whatever is typed
      for (final option in catalog.all('option')) {
        option['price'] = '9.99';
      }
      for (final size in catalog.all('variant')) {
        size['base_price'] = '99.99';
      }
      final line = pricesLine(catalog, categories, null, priceGroups(catalog));
      expect(line, 'New price for 11 of 11 sizes and 9 options'); // ("No rice" adds now, so it is listed)
      expect(longestPricesLine(categories, null, priceGroups(catalog)).length, line.length);
    });

    test('what the line beside an option\'s box says of the amount in it, once a cost is typed for the option', () {
      Map<String, dynamic> option(String price, String? cost) => {'price': price, 'cost': cost};
      // nothing while no cost is typed, whatever it adds
      expect(optionPriceLeavesWords(option('3.00', null)), '');
      expect(optionPriceLeavesWords({'price': '3.00'}), '');
      expect(optionPriceLeavesWords(option('3.00', 'x')), '');
      expect(optionPriceLeavesWords(option('3.00', '1.20')), r'Leaves $1.80 of the $3.00 it adds');
      expect(optionPriceLeavesWords(option('3.00', '3.00')), r'Leaves $0.00 of the $3.00 it adds');
      expect(optionPriceLeavesWords(option('3.00', '0.00')), r'Leaves $3.00 of the $3.00 it adds');
      expect(optionPriceLeavesWords(option('0.50', '0.80')), r'Costs $0.30 more than the $0.50 it adds');
      // an amount of nothing: the box holds no cost to point at, so the cost is said
      expect(optionPriceLeavesWords(option('0.00', '0.30')), r'Costs you $0.30 and adds nothing');
      expect(optionPriceLeavesWords(option('0.00', '0.00')), 'Costs you nothing');
      // to the cent, however large: never through a double
      expect(optionPriceLeavesWords(option('99999.99', '0.01')), r'Leaves $99999.98 of the $99999.99 it adds');
    });

    test('the room that line keeps: every sentence it can come to say, at its longest', () {
      expect(longestOptionPriceWords({'price': '3.00', 'cost': null}), ['']);
      expect(longestOptionPriceWords({'price': '3.00'}), ['']);
      final long = longestOptionPriceWords({'price': '3.00', 'cost': '1.20'});
      expect(long, [
        r'Leaves $00000.00 of the $00000.00 it adds',
        r'Costs $0.00 more than the $0.00 it adds',
        r'Costs you $0.00 and adds nothing',
      ]);
      // whatever is typed in the box, what the line says is no longer than one of them
      for (final price in ['0', '0.01', '1.19', '1.20', '3.00', '99999.99']) {
        final says = optionPriceLeavesWords({'price': price, 'cost': '1.20'});
        expect(long.any((words) => words.length >= says.length), isTrue, reason: '$price: $says');
      }
    });
  });

  group('the page of every price', () {
    testWidgets('after the dishes come the option groups, shut, each saying how many have a new amount', (
      tester,
    ) async {
      await pumpPrices(tester, AddsHub());
      expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes');
      expect(tester.widget<TextField>(key('prices-search')).decoration!.hintText, 'Search dishes and options');
      await bring(tester, 'prices-options');
      expect(find.text('What the options add'), findsOneWidget);
      expect(said(tester, 'prices-options-note'), optionsAddNote);
      expect(optionsAddNote, contains('press Save'));
      expect(optionsAddNote, contains('takes money off'));
      for (final (code, name, count) in [
        ('addons', 'ADD-ONS', 'new price for 0 of 4'),
        ('rice', 'RICE', 'new price for 0 of 2'),
        ('side', 'CHOICE OF SIDE', 'new price for 0 of 2'),
      ]) {
        await bring(tester, 'prices-group:$code');
        expect(find.descendant(of: key('prices-group:$code'), matching: find.text(name)), findsOneWidget);
        expect(said(tester, 'prices-group-count:$code'), count);
      }
      expect(key('prices-group:later'), findsNothing); // no option, nothing to price
      // under the last of the dishes
      final rice = tester.getTopLeft(key('prices-category:rice')).dy;
      expect(tester.getTopLeft(key('prices-options')).dy, greaterThan(rice));
      expect(
        tester.getTopLeft(key('prices-group:addons')).dy,
        greaterThan(tester.getTopLeft(key('prices-options')).dy),
      );
      // no option and no box until a group is opened
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Add shrimp'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a group opens in place: each option says what the menu has it add, and its box holds that', (
      tester,
    ) async {
      await pumpPrices(tester, AddsHub());
      await openGroup(tester, 'addons');
      for (final (option, name, adds, box, says) in [
        ('addons:shrimp', 'Add shrimp', r'adds $3.00', '3.00', r'Leaves $1.80 of the $3.00 it adds'),
        ('addons:sauce', 'Extra sauce', r'adds $0.50', '0.50', ''),
        ('addons:nomsg', 'No MSG', 'no charge', '0.00', ''),
        ('addons:scallops', 'Add scallops', r'adds $5.00', '5.00', ''),
      ]) {
        await bring(tester, 'prices-option/$option');
        expect(onLine(option, name), findsOneWidget, reason: option);
        expect(onLine(option, adds), findsOneWidget, reason: option);
        expect(boxOf(tester, option), box, reason: option);
        expect(leaves(tester, option), says, reason: option);
        expect(tester.widget<TextField>(key('prices-option/$option')).decoration!.hintText, 'Adds');
      }
      // an option off sale is listed, struck through
      expect(tester.widget<Text>(find.text('Add scallops')).style?.decoration, TextDecoration.lineThrough);
      expect(tester.widget<Text>(find.text('Add shrimp')).style?.decoration, isNot(TextDecoration.lineThrough));
      expect(key('prices-option/rice:brown'), findsNothing); // the others stay shut
      // one that takes money off has no line here
      await openGroup(tester, 'rice');
      await bring(tester, 'prices-option/rice:brown');
      expect(key('prices-option/rice:white'), findsOneWidget);
      expect(key('prices-option-row/rice:none'), findsNothing);
      expect(find.text('No rice'), findsNothing);
      // a choice that is a dish is called what the dish is called
      await openGroup(tester, 'side');
      await bring(tester, 'prices-option/side:EGGROLL');
      expect(onLine('side:EGGROLL', 'Egg Roll (2)'), findsOneWidget);
      // shut again, its boxes go
      await openGroup(tester, 'addons');
      expect(key('prices-option/addons:shrimp'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a category and a group of one name open one at a time', (tester) async {
      await pumpPrices(tester, AddsHub());
      await open(tester, 'rice');
      expect(key('prices/PFR:regular'), findsOneWidget);
      await bring(tester, 'prices-group:rice');
      expect(key('prices-option/rice:brown'), findsNothing);
      await openGroup(tester, 'rice');
      expect(key('prices-option/rice:brown'), findsOneWidget);
      await open(tester, 'rice');
      await bring(tester, 'prices-option/rice:brown');
      expect(key('prices-option/rice:brown'), findsOneWidget);
      expect(key('prices/PFR:regular'), findsNothing);
    });

    testWidgets('an amount typed is counted, the menu\'s stays on the line, and one Save sends the options with the '
        'sizes', (tester) async {
      final hub = AddsHub();
      await pumpPrices(tester, hub);
      await open(tester, 'mains');
      await sizes.type(tester, 'GTC:lunch', '12.5');
      await openGroup(tester, 'addons');
      await type(tester, 'addons:shrimp', '3.5');
      // what the menu has stays where it was, and the line says what the new amount leaves
      expect(onLine('addons:shrimp', r'adds $3.00'), findsOneWidget);
      expect(leaves(tester, 'addons:shrimp'), r'Leaves $2.30 of the $3.50 it adds');
      expect(said(tester, 'prices-group-count:addons'), 'new price for 1 of 4');
      expect(said(tester, 'prices-count'), 'New price for 1 of 11 sizes and 1 option');
      // an option nobody was charged for gets an amount (".25" is 0.25)
      await type(tester, 'addons:nomsg', '.25');
      expect(onLine('addons:nomsg', 'no charge'), findsOneWidget);
      expect(said(tester, 'prices-count'), 'New price for 1 of 11 sizes and 2 options');
      expect(said(tester, 'prices-group-count:addons'), 'new price for 2 of 4');
      // under what a portion costs, and at nothing
      await type(tester, 'addons:shrimp', '1');
      expect(leaves(tester, 'addons:shrimp'), r'Costs $0.20 more than the $1.00 it adds');
      await type(tester, 'addons:shrimp', '0');
      expect(leaves(tester, 'addons:shrimp'), r'Costs you $1.20 and adds nothing');
      await type(tester, 'addons:shrimp', '3.25');
      await tester.tap(find.text('Save 3'));
      await tester.pumpAndSettle();
      expect(changesOf(hub.sent.single), [
        ('variant', 'GTC:lunch', '12.50'),
        ('option', 'addons:shrimp', '3.25'),
        ('option', 'addons:nomsg', '0.25'),
      ]);
      // an option goes as the editor sends one: whole, its cost and its way of pricing as they were
      final shrimp = (hub.sent.single['changes'] as List)[1]['data'] as Map<String, dynamic>;
      expect((shrimp['cost'], shrimp['price_mode'], shrimp['group']), ('1.20', 'delta', 'addons'));
      // the page is where it was, and says what the hub keeps
      expect(find.text('Saved'), findsOneWidget);
      expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes');
      await bring(tester, 'prices-option/addons:shrimp');
      expect((boxOf(tester, 'addons:shrimp'), boxOf(tester, 'addons:nomsg')), ('3.25', '0.25'));
      expect(onLine('addons:shrimp', r'adds $3.25'), findsOneWidget);
      expect(onLine('addons:nomsg', r'adds $0.25'), findsOneWidget);
      expect(said(tester, 'prices-group-count:addons'), 'new price for 0 of 4');
      expect(tester.takeException(), isNull);
    });

    testWidgets('what is no price is said beside its box and is not kept, and nothing typed on the way either', (
      tester,
    ) async {
      final hub = AddsHub();
      await pumpPrices(tester, hub);
      await openGroup(tester, 'addons');
      // "3.12" of "3.123" is a price: the option keeps what the menu has, and not that
      await typeByKey(tester, 'addons:shrimp', '3.123');
      expect(leaves(tester, 'addons:shrimp'), notAPriceWords);
      expect(find.text('Saved'), findsOneWidget);
      expect(said(tester, 'prices-group-count:addons'), 'new price for 0 of 4');
      expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes');
      // a box here is never empty: emptied, it holds no price, and the option adds what it added
      await type(tester, 'addons:sauce', '');
      expect(leaves(tester, 'addons:sauce'), notAPriceWords);
      await type(tester, 'addons:scallops', 'x'); // (a box takes digits and a point)
      expect(boxOf(tester, 'addons:scallops'), '');
      expect(leaves(tester, 'addons:scallops'), notAPriceWords);
      await type(tester, 'addons:nomsg', '..');
      expect(leaves(tester, 'addons:nomsg'), notAPriceWords);
      expect(find.text('Saved'), findsOneWidget);
      // a line built anew (its group closed and opened) says what the menu has
      await openGroup(tester, 'addons');
      await openGroup(tester, 'addons');
      expect((boxOf(tester, 'addons:shrimp'), boxOf(tester, 'addons:sauce')), ('3.00', '0.50'));
      // put right, it is kept
      await type(tester, 'addons:shrimp', '3.10');
      expect(leaves(tester, 'addons:shrimp'), r'Leaves $1.90 of the $3.10 it adds');
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(changesOf(hub.sent.single), [('option', 'addons:shrimp', '3.10')]);
    });

    testWidgets('what is no price, in a line built with an amount that was typed, takes the option back to what '
        'the menu has', (tester) async {
      final hub = AddsHub();
      await pumpPrices(tester, hub);
      await openGroup(tester, 'addons');
      await type(tester, 'addons:shrimp', '3.5');
      expect(find.text('Save 1'), findsOneWidget);
      // the group shut and opened: the line is built anew, with the amount that was typed
      await openGroup(tester, 'addons');
      await openGroup(tester, 'addons');
      expect(boxOf(tester, 'addons:shrimp'), '3.50');
      await type(tester, 'addons:shrimp', '3.5.1');
      expect(leaves(tester, 'addons:shrimp'), notAPriceWords);
      // not the 3.50 the line was built with, which nobody saved: the option adds what the menu has
      expect(find.text('Saved'), findsOneWidget);
      expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes');
      expect(said(tester, 'prices-group-count:addons'), 'new price for 0 of 4');
      expect(hub.sent, isEmpty);
    });

    testWidgets('an amount typed back to what the menu has is no change', (tester) async {
      final hub = AddsHub();
      await pumpPrices(tester, hub);
      await openGroup(tester, 'rice');
      await type(tester, 'rice:brown', '1.5');
      expect(find.text('Save 1'), findsOneWidget);
      await type(tester, 'rice:brown', '1'); // "1" is 1.00, which the menu has
      expect(find.text('Saved'), findsOneWidget);
      expect(said(tester, 'prices-group-count:rice'), 'new price for 0 of 2');
      expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes');
      expect(hub.sent, isEmpty);
    });

    testWidgets('a search finds an option by its name and a group by its own, beside the dishes it finds', (
      tester,
    ) async {
      await pumpPrices(tester, AddsHub());
      await tester.enterText(key('prices-search'), 'rice');
      await tester.pumpAndSettle();
      // the dish called so, and every listed option of the group called so, each under its heading, open
      expect(key('prices/PFR:regular'), findsOneWidget);
      for (final option in ['rice:white', 'rice:brown']) {
        await bring(tester, 'prices-option/$option');
        expect(key('prices-option/$option'), findsOneWidget, reason: option);
      }
      expect(key('prices-option-row/rice:none'), findsNothing); // not listed, so not found
      expect(key('prices-group:addons'), findsNothing);
      await tester.enterText(key('prices-search'), 'SHRIMP');
      await tester.pumpAndSettle();
      expect(key('prices-option/addons:shrimp'), findsOneWidget);
      expect(key('prices-option/addons:sauce'), findsNothing); // of its group, the one that was asked for
      expect(key('prices-options'), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(2));
      // a dish option is found by the dish's name
      await tester.enterText(key('prices-search'), 'egg roll');
      await tester.pumpAndSettle();
      expect(key('prices/EGGROLL:regular'), findsOneWidget);
      expect(key('prices-option/side:EGGROLL'), findsOneWidget);
      // a group found by its own name shows all its options, though none of them is called so
      await tester.enterText(key('prices-search'), 'choice of');
      await tester.pumpAndSettle();
      expect(key('prices-option/side:EGGROLL'), findsOneWidget);
      expect(key('prices-option/side:soup'), findsOneWidget);
      expect(key('prices-group:rice'), findsNothing);
      // only dishes found: the options and their words stay out of the way
      await tester.enterText(key('prices-search'), 'tsingtao');
      await tester.pumpAndSettle();
      expect(key('prices-options'), findsNothing);
      // nothing found, and one that is not listed is not found
      for (final words in ['zzz', 'no rice']) {
        await tester.enterText(key('prices-search'), words);
        await tester.pumpAndSettle();
        expect(said(tester, 'prices-none'), 'No dish or option matches "$words".');
      }
      // the search emptied gives the page back, every group shut as it was
      await tester.enterText(key('prices-search'), '');
      await tester.pumpAndSettle();
      await bring(tester, 'prices-group:addons');
      expect(key('prices-option/addons:shrimp'), findsNothing);
    });

    testWidgets('the filter for sizes over the food cost aimed for lists sizes alone', (tester) async {
      final hub = AddsHub(aim: 30);
      hub.costs['WINGS:6pc'] = '3.50'; // 35.2% of 9.95
      await pumpPrices(tester, hub);
      expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes · 1 over your 30%');
      await openGroup(tester, 'addons');
      await type(tester, 'addons:sauce', '0.75');
      expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes and 1 option · 1 over your 30%');
      await bring(tester, 'prices-missing');
      await tester.tap(key('prices-missing'));
      await tester.pumpAndSettle();
      expect(key('prices-category:apps'), findsOneWidget);
      expect(key('prices-options'), findsNothing);
      expect(key('prices-group:addons'), findsNothing);
      expect(key('prices-option/addons:sauce'), findsNothing);
      await tester.enterText(key('prices-search'), 'shrimp');
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-none'), 'No dish matches "shrimp" among the sizes over the food cost you aim for.');
      await tester.enterText(key('prices-search'), '');
      await tester.tap(key('prices-missing'));
      await tester.pumpAndSettle();
      // turned off, the options are back, the group that was open is open, and what was typed is there
      await bring(tester, 'prices-option/addons:sauce');
      expect(boxOf(tester, 'addons:sauce'), '0.75');
      expect(find.text('Save 1'), findsOneWidget);
    });

    // (the phone is as wide as one and taller, so every line asked about is on it and built)
    for (final (name, size) in [('a desk screen', const Size(1400, 1400)), ('a phone', const Size(390, 2400))]) {
      testWidgets('nothing moves while an option\'s amount is typed, on $name', (tester) async {
        await pumpPrices(tester, AddsHub(), size: size);
        await openGroup(tester, 'addons');
        await openGroup(tester, 'rice');
        final still = [
          'prices-back',
          'prices-search',
          'prices-options',
          'prices-group:addons',
          'prices-option-row/addons:shrimp',
          'prices-option/addons:shrimp',
          'prices-option-row/addons:sauce',
          'prices-option/addons:sauce',
          'prices-option-row/addons:scallops',
          'prices-group:rice',
          'prices-option-row/rice:white',
          'prices-option-row/rice:brown',
          'prices-group:side',
        ];
        final where = stand(tester, still);
        // an option with a cost says what its amount leaves, in room that was there before
        for (final text in ['', '1', '1.', '1.2', '1.234', '.', '.4', '0', '0.80', '99999.99']) {
          await tester.enterText(key('prices-option/addons:shrimp'), text);
          await tester.pumpAndSettle();
          expect(stand(tester, still), where, reason: 'after "$text"');
        }
        // and one with none says only that what is typed is no price
        expect(leaves(tester, 'addons:sauce'), '');
        for (final text in ['', '9', '9.9.9', '0.75']) {
          await tester.enterText(key('prices-option/addons:sauce'), text);
          await tester.pumpAndSettle();
          expect(stand(tester, still), where, reason: 'after "$text"');
        }
        expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes and 2 options');
        expect(tester.takeException(), isNull);
      });
    }

    // The line at the top grows as amounts are typed: "and 1 option" with the first. Where that takes it on
    // to another line, the room is there from the start, and the line is said whole. (The sizes are as in
    // the tests of the page of every cost: tall so that every line asked about is built, and several so
    // that the line breaks on some of them. In the type of the tests, twice as wide as the app's, the three
    // lines kept do not hold the line on a phone with large type, and there it is cut.)
    for (final (name, size, scale, whole) in [
      ('a desk screen', const Size(1400, 1400), 1.0, true),
      ('a narrow window with large type', const Size(900, 3600), 1.6, true),
      ('a tablet held upright', const Size(768, 2400), 1.0, true),
      ('a wide phone', const Size(600, 2400), 1.0, true),
      ('a phone', const Size(390, 2400), 1.0, true),
      ('a phone with large type', const Size(390, 7000), 1.6, false),
      ('a small phone with large type', const Size(320, 9000), 1.6, false),
    ]) {
      testWidgets('nothing moves as the line at the top grows with the options that get an amount, on $name', (
        tester,
      ) async {
        await pumpPrices(tester, AddsHub(), size: size, scale: scale);
        for (final group in ['addons', 'rice', 'side']) {
          await openGroup(tester, group);
        }
        final still = [
          'prices-back',
          'prices-search',
          'prices-options',
          'prices-group:addons',
          'prices-option-row/addons:shrimp',
          'prices-option/addons:shrimp',
          'prices-group:rice',
          'prices-option/rice:brown',
          'prices-group:side',
          'prices-option/side:soup',
        ];
        final where = stand(tester, still);
        expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes');
        var options = 0;
        for (final option in [
          'addons:shrimp',
          'addons:sauce',
          'addons:nomsg',
          'addons:scallops',
          'rice:white',
          'rice:brown',
          'side:EGGROLL',
          'side:soup',
        ]) {
          await tester.enterText(key('prices-option/$option'), '7.77');
          await tester.pumpAndSettle();
          options++;
          expect(
            said(tester, 'prices-count'),
            'New price for 0 of 11 sizes and $options ${options == 1 ? 'option' : 'options'}',
          );
          expect(stand(tester, still), where, reason: 'after $option');
          // said whole: no line of it is cut, and it runs into nothing under it
          final line = tester.renderObject<RenderParagraph>(key('prices-count'));
          if (whole) {
            expect(line.didExceedMaxLines, isFalse, reason: 'after $option');
            expect(wordsFit(line), isTrue, reason: 'after $option');
          }
          expect(
            tester.getRect(key('prices-count')).bottom,
            lessThanOrEqualTo(tester.getRect(key('prices-search')).top),
          );
          expect(tester.getRect(key('prices-count')).right, lessThanOrEqualTo(size.width));
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Enter in an option\'s box goes on to the next box, and what stands in a box is selected', (
      tester,
    ) async {
      await pumpPrices(tester, AddsHub());
      await openGroup(tester, 'addons');
      EditableText box(String option) => tester.widget<EditableText>(
        find.descendant(of: key('prices-option/$option'), matching: find.byType(EditableText)),
      );
      await tester.tap(key('prices-option/addons:shrimp'));
      await tester.pumpAndSettle();
      expect(box('addons:shrimp').focusNode.hasFocus, isTrue);
      await tester.enterText(key('prices-option/addons:shrimp'), '3.5');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect((box('addons:shrimp').focusNode.hasFocus, box('addons:sauce').focusNode.hasFocus), (false, true));
      // entered by Enter, what it holds is selected: what is typed takes its place
      final selected = box('addons:sauce').controller.selection;
      expect((selected.start, selected.end), (0, 4));
      expect(boxOf(tester, 'addons:shrimp'), '3.5'); // and what was typed stays as typed
      expect(find.text('Save 1'), findsOneWidget);
    });

    testWidgets('an amount typed here is the one on the group\'s own page, and the other way round', (tester) async {
      final hub = AddsHub();
      await pumpCosts(tester, hub, page: false);
      expect(said(tester, 'prices-tile-count'), 'New price for 0 of 11 sizes');
      await tester.tap(key('prices-tile'));
      await tester.pumpAndSettle();
      await openGroup(tester, 'addons');
      await type(tester, 'addons:sauce', '0.75');
      await tester.tap(key('prices-back'));
      await tester.pumpAndSettle();
      // the editor's tile counts it as the page does
      expect(said(tester, 'prices-tile-count'), 'New price for 0 of 11 sizes and 1 option');
      await openGroupPage(tester, 'Add-ons');
      expect(typedIn(tester, 'addons:sauce/price'), '0.75');
      await tester.enterText(key('addons:nomsg/price'), '0.5');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dishes'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-tile-count'), 'New price for 0 of 11 sizes and 2 options');
      await tester.tap(key('prices-tile'));
      await tester.pumpAndSettle();
      await openGroup(tester, 'addons');
      await bring(tester, 'prices-option/addons:nomsg');
      expect((boxOf(tester, 'addons:sauce'), boxOf(tester, 'addons:nomsg')), ('0.75', '0.50'));
      expect(said(tester, 'prices-group-count:addons'), 'new price for 2 of 4');
      await tester.tap(find.text('Save 2'));
      await tester.pumpAndSettle();
      expect(changesOf(hub.sent.single), [('option', 'addons:sauce', '0.75'), ('option', 'addons:nomsg', '0.50')]);
    });

    testWidgets('an option added and not saved yet is listed as new, and is no new price', (tester) async {
      final hub = AddsHub();
      await pumpCosts(tester, hub, page: false);
      await openGroupPage(tester, 'Add-ons');
      await tester.ensureVisible(find.text('Add an option'));
      await tester.tap(find.text('Add an option'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dishes'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-tile-count'), 'New price for 0 of 11 sizes');
      await tester.tap(key('prices-tile'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-group-count:addons'), 'new price for 0 of 5');
      await openGroup(tester, 'addons');
      final added = find.descendant(of: key('prices-list'), matching: find.text('new option'));
      await tester.scrollUntilVisible(
        added,
        200,
        scrollable: find.descendant(of: key('prices-list'), matching: find.byType(Scrollable)).first,
      );
      expect(added, findsOneWidget);
      // it has no amount in the menu, so one typed for it is not another: the group counts the four it had
      final box = find.descendant(
        of: find.ancestor(of: added, matching: find.byType(CostRow)),
        matching: find.byType(TextField),
      );
      expect(tester.widget<TextField>(box).controller!.text, '0.00');
      await tester.enterText(box, '2');
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-group-count:addons'), 'new price for 0 of 5');
      expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes');
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(changesOf(hub.sent.single).single.$3, '2.00');
    });

    testWidgets('a hub that keeps no cost for an option: the options are listed and typed, and say nothing of '
        'what they leave', (tester) async {
      final hub = AddsHub(keeps: false);
      await pumpPrices(tester, hub);
      expect(tester.widget<TextField>(key('prices-search')).decoration!.hintText, 'Search dishes and options');
      await openGroup(tester, 'addons');
      expect((boxOf(tester, 'addons:shrimp'), leaves(tester, 'addons:shrimp')), ('3.00', ''));
      await type(tester, 'addons:shrimp', '3.5');
      expect(leaves(tester, 'addons:shrimp'), '');
      await type(tester, 'addons:sauce', '1.2.3');
      expect(leaves(tester, 'addons:sauce'), notAPriceWords);
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(changesOf(hub.sent.single), [('option', 'addons:shrimp', '3.50')]);
      final data = (hub.sent.single['changes'] as List).single['data'] as Map<String, dynamic>;
      expect(data.containsKey('cost'), isFalse); // (such a hub refuses the field)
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
      testWidgets('the options are reached, typed and saved on $name', (tester) async {
        final hub = AddsHub(options: const {'addons:shrimp': '1.20', 'addons:sauce': '0.80'});
        await pumpPrices(tester, hub, size: size, dark: dark, scale: scale);
        expect(tester.widget<TextField>(key('prices-search')).decoration!.hintText, 'Search');
        for (final group in ['addons', 'rice', 'side']) {
          await openGroup(tester, group);
        }
        expect(tester.takeException(), isNull);
        // each sentence a line is known to say is said whole, however narrow the phone and large the type
        void saidWhole(String option, String words) {
          final line = tester.renderObject<RenderParagraph>(key('prices-option-leaves/$option'));
          expect(leaves(tester, option), words);
          expect(line.getMaxIntrinsicHeight(line.size.width), lessThanOrEqualTo(line.size.height), reason: option);
        }

        await bring(tester, 'prices-option/addons:sauce');
        saidWhole('addons:sauce', r'Costs $0.30 more than the $0.50 it adds');
        await type(tester, 'addons:sauce', '0');
        saidWhole('addons:sauce', r'Costs you $0.80 and adds nothing');
        await type(tester, 'addons:sauce', '99999.99');
        saidWhole('addons:sauce', r'Leaves $99999.19 of the $99999.99 it adds');
        await type(tester, 'addons:scallops', '1.234');
        saidWhole('addons:scallops', notAPriceWords);
        await type(tester, 'rice:brown', '1.5');
        expect(tester.takeException(), isNull);
        // under its name, what the menu has it add and what the amount leaves; beside them, its box
        await bring(tester, 'prices-option/addons:shrimp');
        final box = tester.getRect(key('prices-option/addons:shrimp'));
        final says = tester.getRect(key('prices-option-leaves/addons:shrimp'));
        final adds = tester.getRect(onLine('addons:shrimp', r'adds $3.00'));
        expect(says.right, lessThanOrEqualTo(box.left));
        expect(says.top, greaterThan(adds.top));
        expect(adds.top, greaterThan(tester.getRect(find.text('Add shrimp')).top));
        expect(box.right, lessThanOrEqualTo(size.width));
        // how many changes wait is a mark on Save
        final mark = tester.widget<Badge>(key('menu-save-count'));
        expect((mark.isLabelVisible, (mark.label as Text).data), (true, '2'));
        await tester.tap(key('menu-save'));
        await tester.pumpAndSettle();
        expect(changesOf(hub.sent.single), [('option', 'addons:sauce', '99999.99'), ('option', 'rice:brown', '1.50')]);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('on a desk an option\'s box is under the boxes of the sizes, and what it leaves beside it', (
      tester,
    ) async {
      await pumpPrices(tester, AddsHub(), size: const Size(1440, 900));
      await open(tester, 'rice');
      await openGroup(tester, 'addons');
      await bring(tester, 'prices-option/addons:shrimp');
      final box = tester.getRect(key('prices-option/addons:shrimp'));
      expect(box.left, tester.getRect(key('prices/PFR:regular')).left);
      expect(tester.getRect(key('prices-option-leaves/addons:shrimp')).left, greaterThanOrEqualTo(box.right));
      expect(tester.getRect(find.text('Add shrimp')).center.dy, closeTo(box.center.dy, 1));
      expect(tester.takeException(), isNull);
    });
  });
}
