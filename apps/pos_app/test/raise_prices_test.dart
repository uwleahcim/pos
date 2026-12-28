import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/menu_admin.dart';
import 'package:pos_app/screens/menu_costs.dart';
import 'package:pos_app/screens/menu_prices.dart';
import 'package:pos_app/screens/raise_prices_dialog.dart';

import 'costs_page_test.dart' show CostsHub, costsCatalog, key, pumpCosts, said, stand;
import 'prices_page_test.dart' show boxOf, bring, costs, leaves, menusOfTheirOwn, open, pricesSent, pumpPrices, type;

/// Prices raised by a percent (docs/prices-page.md, "Every price raised by a percent"): on the page of every
/// price a button opens a box that takes a percent, how to round and which category, says what that comes
/// to, and on "Show the new prices" writes the raised prices into the page's boxes. These tests hold what a
/// raise comes to, that it is reckoned from the price the menu has (never from a raise before it), that a
/// price somebody typed stays as typed, that nothing is sent before Save, and that nothing in the box moves
/// while it is typed in.

MenuCatalog menu() => MenuCatalog.fromJson(costsCatalog(costs: costs));

RaisePlan plan(
  MenuCatalog catalog, {
  String percent = '10',
  RaiseRound round = RaiseRound.cent,
  String? category,
  Map<String, String> raised = const {},
}) => raisePlan(catalog, costCategories(catalog), percent: percent, round: round, category: category, raised: raised);

/// The page's own way to the box, and what is done in it.
Future<void> openRaise(WidgetTester tester) async {
  await bring(tester, 'prices-raise');
  await tester.tap(key('prices-raise'));
  await tester.pumpAndSettle();
}

Future<void> percent(WidgetTester tester, String text) async {
  await tester.enterText(key('raise-percent'), text);
  await tester.pumpAndSettle();
}

Future<void> round(WidgetTester tester, String which) async {
  await tester.ensureVisible(key('raise-round:$which'));
  await tester.tap(key('raise-round:$which'));
  await tester.pumpAndSettle();
}

/// Picks a category in the box's list of them, by its name.
Future<void> of(WidgetTester tester, String name) async {
  await tester.ensureVisible(key('raise-of'));
  await tester.tap(key('raise-of'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(name).last);
  await tester.pumpAndSettle();
}

Future<void> show(WidgetTester tester) async {
  await tester.ensureVisible(key('raise-show'));
  await tester.tap(key('raise-show'));
  await tester.pumpAndSettle();
}

/// A raise of [by] percent from the page, rounded [how], of the category named [category] (every one where
/// none is named).
Future<void> raise(WidgetTester tester, String by, {String? how, String? category}) async {
  await openRaise(tester);
  await percent(tester, by);
  if (how != null) await round(tester, how);
  if (category != null) await of(tester, category);
  await show(tester);
}

bool canShow(WidgetTester tester) => tester.widget<FilledButton>(key('raise-show')).onPressed != null;

Future<void> save(WidgetTester tester) async {
  await tester.tap(find.textContaining(RegExp(r'^Save [1-9]\d*$')));
  await tester.pumpAndSettle();
}

void main() {
  group('what a raise comes to', () {
    test('the percent of the price is added, to the cent, a half going up', () {
      expect(raisedPrice(2495, '3', RaiseRound.cent), 2570); // 74.85 is 75 cents
      expect(raisedPrice(2495, '2.5', RaiseRound.cent), 2557); // 62.375 is 62
      expect(raisedPrice(495, '10', RaiseRound.cent), 545); // 49.5 is 50
      expect(raisedPrice(1200, '100', RaiseRound.cent), 2400);
      expect(raisedPrice(0, '10', RaiseRound.cent), 0);
    });

    test('rounded to the nearest 25 cents or dollar, a half going up', () {
      expect(raisedPrice(2495, '3', RaiseRound.quarter), 2575); // 25.70
      expect(raisedPrice(2495, '3', RaiseRound.dollar), 2600);
      expect(raisedPrice(1250, '10', RaiseRound.dollar), 1400); // 13.75
      expect(raisedPrice(1000, '5', RaiseRound.dollar), 1100); // 10.50: the half goes up
      expect(raisedPrice(1150, '2', RaiseRound.quarter), 1175); // 11.73
      expect(raisedPrice(1200, '1', RaiseRound.quarter), 1200); // 12.12 is nearer 12.00
    });

    test('with its cents kept, it goes to the nearest price that ends as it does now', () {
      expect(raisedPrice(2495, '3', RaiseRound.same), 2595); // 25.70 is nearer 25.95 than 24.95
      expect(raisedPrice(495, '3', RaiseRound.same), 495); // 5.10 is nearer 4.95 than 5.95
      expect(raisedPrice(650, '10', RaiseRound.same), 750); // 7.15
      expect(raisedPrice(1800, '3', RaiseRound.same), 1900); // 18.54
      expect(raisedPrice(1000, '5', RaiseRound.same), 1100); // 10.50: the half goes up
    });

    test('rounding never takes a price under the one it has', () {
      expect(raisedPrice(2420, '1', RaiseRound.dollar), 2420); // 24.44 would be 24.00
      expect(raisedPrice(1110, '1', RaiseRound.quarter), 1125); // 11.21
      expect(raisedPrice(1110, '0.1', RaiseRound.quarter), 1110); // 11.11 would be 11.00
    });

    test('a percent is a number over 0 and up to 100, with two places at the most', () {
      expect(
        [
          for (final typed in ['3', '2.5', ' 10 ', '100', '0.25', '.5', '7.']) raiseTyped(typed),
        ],
        ['3', '2.5', '10', '100', '0.25', '.5', '7.'],
      );
      for (final typed in ['', ' ', '0', '0.0', '.', '100.01', '250', '-3', '+3', '1e1', '3.555', 'three', '3%']) {
        expect(raiseTyped(typed), isNull, reason: '"$typed"');
      }
    });
  });

  group('the prices a raise gives', () {
    test('every size that has a price in the menu, reckoned from that price', () {
      final catalog = menu();
      final got = plan(catalog);
      expect(got.prices, {
        'EGGROLL:regular': '5.45',
        'WINGS:6pc': '10.95',
        'WINGS:12pc': '19.75',
        'GTC:lunch': '13.15',
        'GTC:pint': '15.35',
        'GTC:quart': '27.45',
        'OLD:regular': '24.15', // (a dish that is off sale has a price all the same)
        'TSINGTAO:bottle': '7.15',
        'TSINGTAO:pitcher': '19.80',
        'MAITAI:regular': '13.20',
      });
      expect((got.up, got.same, got.typed, got.all), (10, 0, 0, 10));
      expect(got.like, (dish: 'Egg Roll (2)', size: 'Regular', was: '4.95', now: '5.45'));
      // the dish whose price is typed when it is rung has none to raise
      expect(got.prices.keys, isNot(contains('LOBSTER:regular')));
    });

    test('of one category alone', () {
      final got = plan(menu(), category: 'drinks');
      expect(got.prices, {'TSINGTAO:bottle': '7.15', 'TSINGTAO:pitcher': '19.80', 'MAITAI:regular': '13.20'});
      expect((got.up, got.same, got.typed), (3, 0, 0));
      expect(got.like, (dish: 'Tsingtao', size: 'Bottle', was: '6.50', now: '7.15'));
    });

    test('a price that rounds back to what it is stays, is counted so, and is not the one shown', () {
      final got = plan(menu(), percent: '3', round: RaiseRound.same);
      expect(got.prices, {
        'EGGROLL:regular': '4.95',
        'WINGS:6pc': '9.95',
        'WINGS:12pc': '18.95',
        'GTC:lunch': '11.95',
        'GTC:pint': '13.95',
        'GTC:quart': '25.95',
        'OLD:regular': '22.95',
        'TSINGTAO:bottle': '6.50',
        'TSINGTAO:pitcher': '19.00',
        'MAITAI:regular': '12.00',
      });
      expect((got.up, got.same, got.typed), (4, 6, 0));
      expect(got.like, (dish: 'Chicken Wings', size: '12 pieces', was: '17.95', now: '18.95'));
    });

    test('a price somebody typed here stays as typed, and is counted so', () {
      final catalog = menu();
      catalog.get('variant', 'GTC:quart')!['base_price'] = '30.00';
      final got = plan(catalog);
      expect(got.prices.keys, isNot(contains('GTC:quart')));
      expect((got.up, got.same, got.typed, got.all), (9, 0, 1, 10));
    });

    test('a price the raise before put there is replaced, from the menu\'s price and not from the raised one', () {
      final catalog = menu();
      final first = plan(catalog);
      for (final MapEntry(key: id, value: price) in first.prices.entries) {
        catalog.get('variant', id)!['base_price'] = price;
      }
      final second = plan(catalog, percent: '5', raised: first.prices);
      expect(second.prices['EGGROLL:regular'], '5.20'); // 4.95 and 5%, not 5.45 and 5%
      expect(second.prices['GTC:quart'], '26.20');
      expect((second.up, second.same, second.typed), (10, 0, 0));
      // one of them typed over since: that one is somebody's own now
      catalog.get('variant', 'GTC:quart')!['base_price'] = '28.00';
      final third = plan(catalog, percent: '5', raised: first.prices);
      expect(third.prices.keys, isNot(contains('GTC:quart')));
      expect((third.up, third.typed), (9, 1));
    });

    test('a raise that rounds back after a raise gives the menu\'s price again', () {
      final catalog = menu();
      catalog.get('variant', 'EGGROLL:regular')!['base_price'] = '5.45';
      final got = plan(catalog, percent: '3', round: RaiseRound.same, raised: {'EGGROLL:regular': '5.45'});
      expect(got.prices['EGGROLL:regular'], '4.95');
      expect(got.same, 6);
    });

    test('a size that is new has no price in the menu to raise', () {
      final catalog = menu();
      catalog.put('variant', {'id': 'GTC:tray', 'item': 'GTC', 'code': 'tray', 'base_price': '60.00', 'sort': 9});
      final got = plan(catalog);
      expect(got.prices.keys, isNot(contains('GTC:tray')));
      expect(got.all, 10);
    });

    test('what the box says of it', () {
      final catalog = menu();
      expect(raiseSays(plan(catalog)), r'10 of 10 prices go up, like Egg Roll (2), Regular: $4.95 becomes $5.45.');
      expect(
        raiseSays(plan(catalog, percent: '3', round: RaiseRound.same)),
        r'4 of 10 prices go up, like Chicken Wings, 12 pieces: $17.95 becomes $18.95. '
        '6 stay as they are after rounding.',
      );
      catalog.get('variant', 'GTC:quart')!['base_price'] = '30.00';
      expect(
        raiseSays(plan(catalog, percent: '3', round: RaiseRound.same)),
        r'3 of 10 prices go up, like Chicken Wings, 12 pieces: $17.95 becomes $18.95. '
        '6 stay as they are after rounding. 1 you typed yourself stays as typed.',
      );
      expect(
        raiseSays(plan(catalog, percent: '0.5', round: RaiseRound.same, category: 'mains')),
        'No price goes up: rounded, each is the price it has now. 1 you typed yourself stays as typed.',
      );
      // one price, and one that stays
      catalog.get('variant', 'TSINGTAO:pitcher')!['base_price'] = '20.00';
      catalog.get('variant', 'MAITAI:regular')!['base_price'] = '14.00';
      expect(
        raiseSays(plan(catalog, category: 'drinks')),
        r'1 of 3 prices goes up, like Tsingtao, Bottle: $6.50 becomes $7.15. 2 you typed yourself stay as typed.',
      );
      expect(
        raiseSays(plan(menu(), percent: '3', round: RaiseRound.same, category: 'apps')),
        r'1 of 3 prices goes up, like Chicken Wings, 12 pieces: $17.95 becomes $18.95. '
        '2 stay as they are after rounding.',
      );
      expect(
        raiseSays(plan(menu(), percent: '5', round: RaiseRound.same, category: 'apps')),
        r'2 of 3 prices go up, like Chicken Wings, 6 pieces: $9.95 becomes $10.95. '
        '1 stays as it is after rounding.',
      );
    });

    test('one price in all is said as one', () {
      const like = (dish: 'Mai Tai', size: 'Regular', was: '12.00', now: '13.20');
      expect(
        raiseSays(const RaisePlan(prices: {'MAITAI:regular': '13.20'}, up: 1, same: 0, typed: 0, like: like)),
        r'1 of 1 price goes up, like Mai Tai, Regular: $12.00 becomes $13.20.',
      );
    });

    test('the longest it can say for a menu: every figure a 0, a digit more for a raised price', () {
      // (the longest name of a dish and its size that has a price here: the lobster has none)
      expect(
        longestRaiseSays(costCategories(menu())),
        r"00 of 00 prices go up, like General Tso's Chicken, Lunch: $00.00 becomes $000.00. "
        '00 stay as they are after rounding. 00 you typed yourself stay as typed.',
      );
    });
  });

  group('the box on the page of every price', () {
    testWidgets('a percent typed and shown: every box holds the raised price, and nothing is sent before Save', (
      tester,
    ) async {
      final hub = CostsHub(costs: costs);
      await pumpPrices(tester, hub);
      await openRaise(tester);
      expect(said(tester, 'raise-says'), raiseAsks);
      expect(canShow(tester), isFalse);
      expect(key('raise-back'), findsNothing);
      await percent(tester, '10');
      expect(said(tester, 'raise-says'), r'10 of 10 prices go up, like Egg Roll (2), Regular: $4.95 becomes $5.45.');
      expect(canShow(tester), isTrue);
      // what the box says is not done yet
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      await show(tester);
      expect(key('raise-percent'), findsNothing);
      expect(said(tester, 'prices-count'), 'New price for 10 of 10 sizes');
      expect(find.text('Save 10'), findsOneWidget);
      expect(hub.sent, isEmpty);
      await open(tester, 'apps');
      expect(boxOf(tester, 'EGGROLL:regular'), '5.45');
      // the line still says the price the menu has, and what the new one would leave
      expect(find.text(r'$4.95'), findsOneWidget);
      expect(leaves(tester, 'EGGROLL:regular'), r'Leaves $4.75 · food cost 12.8%');
      await save(tester);
      expect(
        {for (final (id, price, _) in pricesSent(hub.sent.single)) id: price},
        {
          'EGGROLL:regular': '5.45',
          'WINGS:6pc': '10.95',
          'WINGS:12pc': '19.75',
          'GTC:lunch': '13.15',
          'GTC:pint': '15.35',
          'GTC:quart': '27.45',
          'OLD:regular': '24.15',
          'TSINGTAO:bottle': '7.15',
          'TSINGTAO:pitcher': '19.80',
          'MAITAI:regular': '13.20',
        },
      );
    });

    testWidgets('rounded with the cents kept, the prices that round back are no new prices', (tester) async {
      final hub = CostsHub(costs: costs);
      await pumpPrices(tester, hub);
      await openRaise(tester);
      await percent(tester, '3');
      expect(said(tester, 'raise-round-says'), raiseRoundSays[RaiseRound.cent]);
      expect(said(tester, 'raise-says'), r'10 of 10 prices go up, like Egg Roll (2), Regular: $4.95 becomes $5.10.');
      await round(tester, 'same');
      expect(said(tester, 'raise-round-says'), raiseRoundSays[RaiseRound.same]);
      expect(
        said(tester, 'raise-says'),
        r'4 of 10 prices go up, like Chicken Wings, 12 pieces: $17.95 becomes $18.95. '
        '6 stay as they are after rounding.',
      );
      // (to the dollar, the Mai Tai's 12.36 is 12.00 again)
      await round(tester, 'dollar');
      expect(
        said(tester, 'raise-says'),
        r'9 of 10 prices go up, like Egg Roll (2), Regular: $4.95 becomes $5.00. 1 stays as it is after rounding.',
      );
      await round(tester, 'quarter');
      expect(said(tester, 'raise-says'), r'10 of 10 prices go up, like Egg Roll (2), Regular: $4.95 becomes $5.00.');
      await round(tester, 'same');
      await show(tester);
      expect(said(tester, 'prices-count'), 'New price for 4 of 10 sizes');
      expect(find.text('Save 4'), findsOneWidget);
      await open(tester, 'apps');
      expect((boxOf(tester, 'EGGROLL:regular'), boxOf(tester, 'WINGS:12pc')), ('4.95', '18.95'));
      await save(tester);
      expect(
        {for (final (id, price, _) in pricesSent(hub.sent.single)) id: price},
        {'WINGS:12pc': '18.95', 'GTC:quart': '25.95', 'OLD:regular': '22.95', 'TSINGTAO:pitcher': '19.00'},
      );
    });

    testWidgets('of one category: the others keep their prices', (tester) async {
      final hub = CostsHub(costs: costs);
      await pumpPrices(tester, hub);
      await openRaise(tester);
      await percent(tester, '10');
      // the categories that have a price to raise, and none that has no dish
      await tester.tap(key('raise-of'));
      await tester.pumpAndSettle();
      expect(find.text("Chef's Specials"), findsWidgets);
      expect(find.text('Catering'), findsNothing);
      await tester.tap(find.text('Drinks').last);
      await tester.pumpAndSettle();
      expect(said(tester, 'raise-says'), r'3 of 3 prices go up, like Tsingtao, Bottle: $6.50 becomes $7.15.');
      await show(tester);
      expect(said(tester, 'prices-count'), 'New price for 3 of 10 sizes');
      await open(tester, 'mains');
      expect(boxOf(tester, 'GTC:quart'), '24.95');
      await open(tester, 'drinks');
      expect((boxOf(tester, 'TSINGTAO:bottle'), boxOf(tester, 'MAITAI:regular')), ('7.15', '13.20'));
      // every category again
      await openRaise(tester);
      await percent(tester, '10');
      await of(tester, 'Drinks');
      await of(tester, 'Every category');
      expect(said(tester, 'raise-says'), startsWith('10 of 10 prices go up'));
    });

    testWidgets('a price somebody typed stays as typed, and a box on the screen follows the raise', (tester) async {
      final hub = CostsHub(costs: costs);
      await pumpPrices(tester, hub);
      await open(tester, 'mains');
      await type(tester, 'GTC:quart', '30');
      await openRaise(tester);
      await percent(tester, '10');
      expect(
        said(tester, 'raise-says'),
        r'9 of 10 prices go up, like Egg Roll (2), Regular: $4.95 becomes $5.45. '
        '1 you typed yourself stays as typed.',
      );
      await show(tester);
      expect((boxOf(tester, 'GTC:quart'), boxOf(tester, 'GTC:lunch')), ('30', '13.15'));
      expect(leaves(tester, 'GTC:lunch'), r'Leaves $6.65 · food cost 49.4%');
      expect(find.text('Save 10'), findsOneWidget);
      await save(tester);
      final sent = {for (final (id, price, _) in pricesSent(hub.sent.single)) id: price};
      expect((sent['GTC:quart'], sent['GTC:lunch']), ('30.00', '13.15'));
    });

    testWidgets('a box that held no price shows the raised one, and its line no longer says so', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      await open(tester, 'apps');
      await type(tester, 'EGGROLL:regular', '');
      expect(leaves(tester, 'EGGROLL:regular'), 'Not a price, so it is not kept');
      await raise(tester, '10');
      expect(boxOf(tester, 'EGGROLL:regular'), '5.45');
      expect(leaves(tester, 'EGGROLL:regular'), r'Leaves $4.75 · food cost 12.8%');
    });

    testWidgets('a raise after a raise starts from the menu\'s prices again', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      await raise(tester, '10');
      await openRaise(tester);
      await percent(tester, '5');
      // 4.95 and 5%, not 5.45 and 5%
      expect(said(tester, 'raise-says'), r'10 of 10 prices go up, like Egg Roll (2), Regular: $4.95 becomes $5.20.');
      await show(tester);
      await open(tester, 'apps');
      expect(boxOf(tester, 'EGGROLL:regular'), '5.20');
      expect(said(tester, 'prices-count'), 'New price for 10 of 10 sizes');
      // one that rounds everything back puts the menu's prices in the boxes
      await raise(tester, '0.5', how: 'same');
      expect(boxOf(tester, 'EGGROLL:regular'), '4.95');
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      expect(find.text('Saved'), findsOneWidget);
      // and with every price the menu's again, there is no raise to take back
      await openRaise(tester);
      expect(key('raise-back'), findsNothing);
    });

    testWidgets('a raised price typed over is somebody\'s own from then on', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      await raise(tester, '10');
      await open(tester, 'apps');
      await type(tester, 'EGGROLL:regular', '6');
      await raise(tester, '5');
      expect((boxOf(tester, 'EGGROLL:regular'), boxOf(tester, 'WINGS:6pc')), ('6', '10.45'));
    });

    testWidgets('the raise is taken back: the menu\'s prices again, and what was typed stays', (tester) async {
      final hub = CostsHub(costs: costs);
      await pumpPrices(tester, hub);
      // (nothing to take back before there is a raise)
      await openRaise(tester);
      expect(key('raise-back'), findsNothing);
      await tester.tap(key('raise-cancel'));
      await tester.pumpAndSettle();
      await raise(tester, '10');
      await open(tester, 'apps');
      await type(tester, 'WINGS:6pc', '12');
      await openRaise(tester);
      await tester.tap(key('raise-back'));
      await tester.pumpAndSettle();
      expect(key('raise-percent'), findsNothing);
      expect((boxOf(tester, 'EGGROLL:regular'), boxOf(tester, 'WINGS:6pc')), ('4.95', '12'));
      expect(said(tester, 'prices-count'), 'New price for 1 of 10 sizes');
      expect(find.text('Save 1'), findsOneWidget);
      expect(hub.sent, isEmpty);
      await openRaise(tester);
      expect(key('raise-back'), findsNothing);
    });

    testWidgets('once a raise is taken back, a price typed is somebody\'s own, also the one the raise had put', (
      tester,
    ) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      await raise(tester, '10');
      await openRaise(tester);
      await tester.tap(key('raise-back'));
      await tester.pumpAndSettle();
      await open(tester, 'apps');
      await type(tester, 'EGGROLL:regular', '5.45');
      await openRaise(tester);
      expect(key('raise-back'), findsNothing);
      await percent(tester, '20');
      await show(tester);
      expect((boxOf(tester, 'EGGROLL:regular'), boxOf(tester, 'WINGS:6pc')), ('5.45', '11.94'));
    });

    testWidgets('with every raised price typed over, there is no raise left to take back', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      await raise(tester, '10', category: 'Appetizers');
      await open(tester, 'apps');
      for (final size in ['EGGROLL:regular', 'WINGS:6pc', 'WINGS:12pc']) {
        await type(tester, size, '20');
      }
      await openRaise(tester);
      expect(key('raise-back'), findsNothing);
    });

    testWidgets(
      'the box opens in the percent box with "To the cent" picked: the one picked is lit, with no check mark',
      (tester) async {
        await pumpPrices(tester, CostsHub(costs: costs));
        await openRaise(tester);
        final box = find.descendant(of: key('raise-percent'), matching: find.byType(EditableText));
        expect(tester.widget<EditableText>(box).focusNode.hasFocus, isTrue);
        ChoiceChip chip(RaiseRound round) => tester.widget<ChoiceChip>(key('raise-round:${round.name}'));
        for (final picked in [RaiseRound.cent, RaiseRound.same, RaiseRound.dollar, RaiseRound.quarter]) {
          if (picked != RaiseRound.cent) await round(tester, picked.name);
          expect(
            {for (final round in RaiseRound.values) round: chip(round).selected},
            {for (final round in RaiseRound.values) round: round == picked},
            reason: picked.name,
          );
          expect(said(tester, 'raise-round-says'), raiseRoundSays[picked]);
        }
        for (final round in RaiseRound.values) {
          expect(chip(round).showCheckmark, isFalse);
          expect(
            find.descendant(of: key('raise-round:${round.name}'), matching: find.text(raiseRoundNames[round]!)),
            findsOneWidget,
          );
        }
      },
    );

    testWidgets('the categories to pick from are those that have a price to raise', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      await openRaise(tester);
      await tester.tap(key('raise-of'));
      await tester.pumpAndSettle();
      for (final name in ['Every category', 'Appetizers', "Chef's Specials", 'Drinks']) {
        expect(find.text(name), findsWidgets, reason: name);
      }
      expect(find.text('Catering'), findsNothing);
    });

    testWidgets('a category whose every dish has its price typed when rung is not one to pick', (tester) async {
      final hub = CostsHub(costs: costs)
        ..also = (catalog) {
          final lobster = (catalog['item'] as List).cast<Map<String, dynamic>>().singleWhere(
            (dish) => dish['code'] == 'LOBSTER',
          );
          lobster['category'] = 'catering';
        };
      await pumpPrices(tester, hub);
      // (the page lists it, with the box that takes nothing)
      expect(key('prices-category:catering'), findsOneWidget);
      await openRaise(tester);
      await tester.tap(key('raise-of'));
      await tester.pumpAndSettle();
      expect(find.text("Chef's Specials"), findsWidgets);
      expect(find.text('Catering'), findsNothing);
    });

    testWidgets('the percent box takes digits and a point, six of them at the most', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      await openRaise(tester);
      String holds() => tester.widget<TextField>(key('raise-percent')).controller!.text;
      await percent(tester, 'x3y');
      expect(holds(), '3');
      expect(canShow(tester), isTrue);
      await percent(tester, '-2,5%');
      expect(holds(), '25');
      await percent(tester, '12.3456789');
      expect(holds(), '12.345');
      expect(canShow(tester), isFalse);
    });

    testWidgets('on a screen too small for all of the box, a bar at its side says there is more', (tester) async {
      Scrollbar bar() =>
          tester.widget<Scrollbar>(find.ancestor(of: key('raise-scroll'), matching: find.byType(Scrollbar)).first);
      ScrollPosition list() => tester
          .state<ScrollableState>(find.descendant(of: key('raise-scroll'), matching: find.byType(Scrollable)).first)
          .position;
      await pumpPrices(tester, CostsHub(costs: costs), size: const Size(320, 568));
      await openRaise(tester);
      expect(list().maxScrollExtent, greaterThan(0));
      expect(bar().thumbVisibility, isTrue);
      expect(bar().controller!.position, same(list()));
      // what the raise comes to is at its foot, and is reached
      await percent(tester, '10');
      list().jumpTo(list().maxScrollExtent);
      await tester.pumpAndSettle();
      final room = tester.getRect(key('raise-says-room'));
      expect(room.bottom, lessThanOrEqualTo(tester.getRect(key('raise-scroll')).bottom));
      expect(tester.takeException(), isNull);
    });

    testWidgets('on a desk all of the box fits, and nothing scrolls', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      await openRaise(tester);
      final list = tester
          .state<ScrollableState>(find.descendant(of: key('raise-scroll'), matching: find.byType(Scrollable)).first)
          .position;
      expect(list.maxScrollExtent, 0);
    });

    testWidgets('a menu read again while the box is open is not raised: nothing of it was shown', (tester) async {
      var catalog = menu();
      late StateSetter again;
      var changed = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                again = setState;
                return PricesPage(catalog: catalog, onChanged: () => changed++, onClose: () {});
              },
            ),
          ),
        ),
      );
      await openRaise(tester);
      await percent(tester, '10');
      final before = catalog;
      again(() => catalog = menu());
      await tester.pump();
      await show(tester);
      expect(key('raise-percent'), findsNothing);
      expect(changed, 0);
      for (final read in [before, catalog]) {
        expect(read.get('variant', 'EGGROLL:regular')!['base_price'], '4.95');
      }
      // asked of the menu the page has now, it is raised
      await openRaise(tester);
      await percent(tester, '10');
      await show(tester);
      expect(changed, 1);
      expect(catalog.get('variant', 'EGGROLL:regular')!['base_price'], '5.45');
    });

    testWidgets('what is no percent shows nothing, and the line under the box says so', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      await openRaise(tester);
      String? wrong() => tester.widget<TextField>(key('raise-percent')).decoration!.errorText;
      expect(wrong(), isNull);
      for (final typed in ['0', '250', '.', '100.5']) {
        await percent(tester, typed);
        expect(wrong(), 'A percent over 0, up to 100, like 3 or 2.5', reason: typed);
        expect(said(tester, 'raise-says'), raiseAsks);
        expect(canShow(tester), isFalse);
        // (Enter shows nothing either)
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(key('raise-percent'), findsOneWidget);
      }
      await percent(tester, '');
      expect(wrong(), isNull);
      expect(canShow(tester), isFalse);
      await percent(tester, '100');
      expect(wrong(), isNull);
      expect(said(tester, 'raise-says'), r'10 of 10 prices go up, like Egg Roll (2), Regular: $4.95 becomes $9.90.');
    });

    testWidgets('Cancel changes nothing, and Enter in the percent box shows the new prices', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      await openRaise(tester);
      await percent(tester, '10');
      await tester.tap(key('raise-cancel'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      expect(find.text('Saved'), findsOneWidget);
      await openRaise(tester);
      // (the box opens as it did the first time: nothing of the last time is kept)
      expect(tester.widget<TextField>(key('raise-percent')).controller!.text, '');
      await percent(tester, '10');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(key('raise-percent'), findsNothing);
      expect(said(tester, 'prices-count'), 'New price for 10 of 10 sizes');
    });

    testWidgets('after a save, a raise starts from the prices that were saved', (tester) async {
      final hub = CostsHub(costs: costs);
      await pumpPrices(tester, hub);
      await raise(tester, '10');
      await save(tester);
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      await openRaise(tester);
      expect(key('raise-back'), findsNothing);
      await percent(tester, '10');
      expect(said(tester, 'raise-says'), r'10 of 10 prices go up, like Egg Roll (2), Regular: $5.45 becomes $6.00.');
      await show(tester);
      expect(find.text('Save 10'), findsOneWidget);
      expect(hub.sent, hasLength(1));
    });

    testWidgets('Reload forgets the raise with everything else', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      await raise(tester, '10');
      await tester.tap(find.byTooltip('Reload'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      await openRaise(tester);
      expect(key('raise-back'), findsNothing);
    });

    testWidgets('a search or the filter on the page does not narrow it', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs, aim: 30));
      await tester.enterText(key('prices-search'), 'tso');
      await tester.pumpAndSettle();
      await tester.tap(key('prices-missing'));
      await tester.pumpAndSettle();
      await openRaise(tester);
      await percent(tester, '10');
      expect(said(tester, 'raise-says'), startsWith('10 of 10 prices go up'));
      await show(tester);
      expect(said(tester, 'prices-count'), startsWith('New price for 10 of 10 sizes'));
    });

    testWidgets('only the sizes are sent where the prices menus have of their own are left out', (tester) async {
      // (they go with the raise unless somebody turns that off: `raise_own_test.dart`)
      final hub = CostsHub(costs: costs)..also = menusOfTheirOwn;
      await pumpPrices(tester, hub);
      await openRaise(tester);
      await percent(tester, '10');
      await of(tester, "Chef's Specials");
      await tester.ensureVisible(key('raise-own'));
      await tester.tap(key('raise-own'));
      await tester.pumpAndSettle();
      await show(tester);
      await save(tester);
      final changes = (hub.sent.single['changes'] as List).cast<Map<String, dynamic>>();
      expect({for (final change in changes) change['kind']}, {'variant'});
      expect(
        [for (final change in changes) change['data']['id']],
        ['GTC:lunch', 'GTC:pint', 'GTC:quart', 'OLD:regular'],
      );
    });

    testWidgets('it is there on a hub from before it kept costs', (tester) async {
      final hub = CostsHub(costs: costs, older: true);
      await pumpPrices(tester, hub);
      await raise(tester, '10');
      expect(find.text('Save 10'), findsOneWidget);
    });

    testWidgets('the page of every cost has no such button', (tester) async {
      await pumpCosts(tester, CostsHub(costs: costs));
      expect(key('costs-page-note'), findsOneWidget);
      expect(key('costs-raise'), findsNothing);
      expect(key('prices-raise'), findsNothing);
    });
  });

  group('nothing moves in the box', () {
    for (final (name, size, scale, dark) in [
      ('a desk screen', const Size(1400, 1000), 1.0, false),
      ('a tablet held upright', const Size(768, 1024), 1.0, false),
      ('a phone', const Size(390, 844), 1.0, false),
      ('a phone in the dark', const Size(390, 844), 1.0, true),
      ('a small phone', const Size(320, 568), 1.0, false),
      ('a phone with large type', const Size(390, 844), 1.6, false),
      ('a small phone with large type', const Size(320, 568), 1.6, false),
    ]) {
      testWidgets('while a percent is typed and a rounding picked, on $name', (tester) async {
        await pumpPrices(
          tester,
          CostsHub(costs: costs),
          size: size,
          scale: scale,
          dark: dark,
        );
        // (a price typed first, so the box has all three of its sentences to say)
        await open(tester, 'mains');
        await type(tester, 'GTC:quart', '30');
        await openRaise(tester);
        const parts = [
          'raise-of',
          'raise-round:cent',
          'raise-round:quarter',
          'raise-round:dollar',
          'raise-round:same',
          'raise-round-room',
          'raise-says-room',
        ];
        // Where each part stands from the percent box and how large it is: the same wherever the box's own
        // list was scrolled to, on a screen too small to show all of it. The buttons at the foot are not in
        // that list, and stand where they stand on the screen. A sentence is as long as its words, so what
        // is measured is the room kept for it, and that the sentence is within that room, from its top.
        List<Rect> where() {
          for (final (words, room) in [('raise-round-says', 'raise-round-room'), ('raise-says', 'raise-says-room')]) {
            final kept = tester.getRect(key(room));
            final says = tester.getRect(key(words));
            expect((says.top, says.left, says.right), (kept.top, kept.left, kept.right), reason: '$words in its room');
            expect(says.bottom, lessThanOrEqualTo(kept.bottom), reason: '$words is within its room');
          }
          final from = tester.getRect(key('raise-percent'));
          // (to the hundredth of a pixel: taking one place from another leaves a figure like 200.39999)
          double near(double at) => (at * 100).roundToDouble() / 100;
          return [
            for (final part in [from, ...stand(tester, parts)])
              Rect.fromLTRB(
                near(part.left - from.left),
                near(part.top - from.top),
                near(part.right - from.left),
                near(part.bottom - from.top),
              ),
          ];
        }

        final was = where();
        final foot = stand(tester, ['raise-cancel', 'raise-show']);
        for (final typed in ['3', '3.', '3.5', '0', '250', '', '10', '100', '0.5']) {
          await percent(tester, typed);
          expect(where(), was, reason: 'after "$typed"');
          for (final how in ['same', 'dollar', 'quarter', 'cent']) {
            await round(tester, how);
            expect(where(), was, reason: 'after "$typed", rounded $how');
          }
        }
        for (final category in ['Drinks', "Chef's Specials", 'Every category']) {
          await of(tester, category);
          expect(where(), was, reason: 'of $category');
        }
        expect(stand(tester, ['raise-cancel', 'raise-show']), foot);
        expect(tester.takeException(), isNull);
        // and from there the raise is shown
        await percent(tester, '10');
        await show(tester);
        expect(said(tester, 'prices-count'), 'New price for 10 of 10 sizes');
      });
    }
  });
}
