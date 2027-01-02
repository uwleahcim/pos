import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/menu_admin.dart';
import 'package:pos_app/screens/menu_costs.dart';
import 'package:pos_app/screens/menu_prices.dart';
import 'package:pos_app/screens/raise_prices_dialog.dart';

import 'costs_page_test.dart' show CostsHub, costsCatalog, key, said, stand;
import 'option_cost_test.dart' show optionsCatalog;
import 'option_prices_test.dart' show AddsHub, openGroup;
import 'prices_page_test.dart' show boxOf, costs, open, pricesSent, pumpPrices, type;
import 'raise_options_test.dart' show adds, options, optionsSent, toggle;
import 'raise_prices_test.dart' show canShow, of, openRaise, percent, round, save, show;

/// Prices raised or lowered, by a percent or by an amount of money (docs/prices-page.md, "Raised or lowered,
/// by a percent or by an amount"): the box that raised every price by a percent has two picks at its top
/// since 25 December 2026. These tests hold what a lowering and an amount come to, that a price is never
/// lowered to nothing, that what the box says is what it does, that everything is still reckoned from the
/// price the menu has and nothing is sent before Save, and that nothing in the box moves when a pick is
/// made. What a raise by a percent does is held where it was: raise_prices_test.dart and
/// raise_options_test.dart.

MenuCatalog menu() => MenuCatalog.fromJson(costsCatalog(costs: costs));
MenuCatalog optionsMenu() => MenuCatalog.fromJson(optionsCatalog());

RaiseHow lower(String by) => (by: by, amount: false, down: true);
RaiseHow add(String by) => (by: by, amount: true, down: false);
RaiseHow off(String by) => (by: by, amount: true, down: true);

RaisePlan plan(
  MenuCatalog catalog,
  RaiseHow how, {
  RaiseRound round = RaiseRound.cent,
  String? category,
  Map<String, String> raised = const {},
}) => raisePlan(catalog, costCategories(catalog), how: how, round: round, category: category, raised: raised);

RaisePlan optionsPlan(
  MenuCatalog catalog,
  RaiseHow how, {
  RaiseRound round = RaiseRound.cent,
  Map<String, String> raised = const {},
}) => raiseOptionsPlan(catalog, priceGroups(catalog), how: how, round: round, raised: raised);

/// One of the picks at the top of the box: 'way:up', 'way:down', 'by:percent', 'by:amount'.
Future<void> pick(WidgetTester tester, String which) async {
  await tester.ensureVisible(key('raise-$which'));
  await tester.pumpAndSettle();
  await tester.tap(key('raise-$which'));
  await tester.pumpAndSettle();
}

bool picked(WidgetTester tester, String which) => tester.widget<ChoiceChip>(key('raise-$which')).selected;

/// How the box that is typed in is drawn: its name, what stands before and after what is typed, the line
/// under it, and that line again where it is in the colour of a mistake.
InputDecoration typedIn(WidgetTester tester) => tester.widget<TextField>(key('raise-percent')).decoration!;

/// How many lines [words] break into at [width], in the type of the tests.
int lines(String words, double width) {
  final painter = TextPainter(
    text: TextSpan(text: words, style: const TextStyle(fontSize: 14)),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: width);
  final count = painter.computeLineMetrics().length;
  painter.dispose();
  return count;
}

void main() {
  group('what a price comes to', () {
    test('lowered by a percent: the percent of it is taken off, to the cent, a half going up', () {
      expect(changedPrice(2495, lower('3'), RaiseRound.cent), 2420); // 74.85 is 75 cents
      expect(changedPrice(2495, lower('2.5'), RaiseRound.cent), 2433); // 62.375 is 62
      expect(changedPrice(495, lower('10'), RaiseRound.cent), 445); // 49.5 is 50
      expect(changedPrice(1200, lower('50'), RaiseRound.cent), 600);
      expect(changedPrice(10, lower('1'), RaiseRound.cent), 10); // a tenth of a cent is none
    });

    test('a lowered price is rounded as a raised one is, a half going up', () {
      expect(changedPrice(2495, lower('3'), RaiseRound.quarter), 2425); // 24.20
      expect(changedPrice(2495, lower('3'), RaiseRound.dollar), 2400);
      expect(changedPrice(2495, lower('3'), RaiseRound.same), 2395); // 24.20 is nearer 23.95 than 24.95
      expect(changedPrice(650, lower('10'), RaiseRound.same), 550); // 5.85
      expect(changedPrice(1800, lower('3'), RaiseRound.same), 1700); // 17.46
      expect(changedPrice(1110, lower('1'), RaiseRound.quarter), 1100); // 10.99
    });

    test('rounding never takes a lowered price over the one it has: such a price stays', () {
      expect(changedPrice(2480, lower('1'), RaiseRound.dollar), 2480); // 24.55 would be 25.00
      expect(changedPrice(1120, lower('0.1'), RaiseRound.quarter), 1120); // 11.19 would be 11.25
      expect(changedPrice(2495, lower('1'), RaiseRound.same), 2495); // 24.70 is nearer 24.95 than 23.95
      expect(changedPrice(1000, lower('5'), RaiseRound.dollar), 1000); // 9.50: the half goes up, to what it has
    });

    test('a price is never lowered to nothing, by what is taken off or by the rounding after', () {
      expect(changedPrice(1200, lower('100'), RaiseRound.cent), isNull);
      expect(changedPrice(495, off('4.95'), RaiseRound.cent), isNull);
      expect(changedPrice(495, off('5'), RaiseRound.cent), isNull);
      expect(changedPrice(495, off('4.94'), RaiseRound.cent), 1);
      expect(changedPrice(80, off('0.50'), RaiseRound.dollar), isNull); // 0.30 rounds to nothing
      expect(changedPrice(80, off('0.50'), RaiseRound.quarter), 25);
      expect(changedPrice(200, off('1.80'), RaiseRound.same), isNull); // 0.20, and no dollar under it
      // with its cents kept, a price under a dollar has only the price it has to go to
      expect(changedPrice(95, off('0.50'), RaiseRound.same), 95);
      expect(changedPrice(195, off('1.80'), RaiseRound.same), 95);
      // the whole price taken off, or more, is nothing whatever the rounding: its cents are not left over
      for (final round in RaiseRound.values) {
        expect(changedPrice(495, off('4.95'), round), isNull, reason: '$round');
        expect(changedPrice(495, off('5'), round), isNull, reason: '$round');
        expect(changedPrice(495, lower('100'), round), isNull, reason: '$round');
      }
    });

    test('by an amount: the amount is added or taken off, and that is rounded', () {
      expect(changedPrice(995, add('0.50'), RaiseRound.cent), 1045);
      expect(changedPrice(995, add('.5'), RaiseRound.cent), 1045);
      expect(changedPrice(995, add('1.'), RaiseRound.cent), 1095);
      expect(changedPrice(995, add('0.50'), RaiseRound.quarter), 1050);
      expect(changedPrice(995, add('0.50'), RaiseRound.dollar), 1000);
      expect(changedPrice(995, add('0.50'), RaiseRound.same), 1095); // 10.45: the half goes up
      expect(changedPrice(1800, add('1'), RaiseRound.same), 1900);
      expect(changedPrice(995, add('99.99'), RaiseRound.cent), 10994);
      expect(changedPrice(995, off('0.50'), RaiseRound.cent), 945);
      expect(changedPrice(995, off('0.50'), RaiseRound.quarter), 950); // 9.45
      expect(changedPrice(1800, off('1'), RaiseRound.dollar), 1700);
      // rounding never takes a raised price under the one it has
      expect(changedPrice(1020, add('0.10'), RaiseRound.dollar), 1020); // 10.30 would be 10.00
    });

    test('what sells for nothing stays as it is, whatever is asked', () {
      for (final how in [raiseBy('10'), lower('10'), add('0.50'), off('0.50')]) {
        for (final round in RaiseRound.values) {
          expect(changedPrice(0, how, round), 0, reason: '$how $round');
        }
      }
    });

    test('a raise by a percent is what it was', () {
      for (final price in [1, 95, 495, 650, 1000, 1110, 2420, 2495]) {
        for (final by in ['0.1', '1', '3', '5', '10', '100']) {
          for (final round in RaiseRound.values) {
            expect(changedPrice(price, raiseBy(by), round), raisedPrice(price, by, round));
          }
        }
      }
      expect(raiseBy('3'), (by: '3', amount: false, down: false));
    });

    test('an amount is a number over 0 and up to 99.99, with two places at the most', () {
      expect(
        [
          for (final typed in ['0.50', '.5', '1', ' 2 ', '99.99', '7.', '0.01']) amountTyped(typed),
        ],
        ['0.50', '.5', '1', '2', '99.99', '7.', '0.01'],
      );
      for (final typed in ['', ' ', '0', '0.0', '0.00', '.', '100', '250', '9.999', '-1', '+1', '1e1', 'one', r'$1']) {
        expect(amountTyped(typed), isNull, reason: '"$typed"');
      }
      // what is typed is read as the pick says
      expect((changeTyped('100', amount: false), changeTyped('100', amount: true)), ('100', null));
      expect((changeTyped('3', amount: false), changeTyped('3', amount: true)), ('3', '3'));
    });
  });

  group('the prices it gives', () {
    test('lowered by a percent: every size that has a price in the menu, reckoned from that price', () {
      final got = plan(menu(), lower('10'));
      expect(got.prices, {
        'EGGROLL:regular': '4.45',
        'WINGS:6pc': '8.95',
        'WINGS:12pc': '16.15',
        'GTC:lunch': '10.75',
        'GTC:pint': '12.55',
        'GTC:quart': '22.45',
        'OLD:regular': '19.75',
        'TSINGTAO:bottle': '5.85',
        'TSINGTAO:pitcher': '16.20',
        'MAITAI:regular': '10.80',
      });
      expect((got.up, got.same, got.typed, got.nothing, got.all, got.down), (10, 0, 0, 0, 10, true));
    });

    test('by an amount, up and down', () {
      final up = plan(menu(), add('0.50')), down = plan(menu(), off('0.50'));
      expect(up.prices, {
        'EGGROLL:regular': '5.45',
        'WINGS:6pc': '10.45',
        'WINGS:12pc': '18.45',
        'GTC:lunch': '12.45',
        'GTC:pint': '14.45',
        'GTC:quart': '25.45',
        'OLD:regular': '22.45',
        'TSINGTAO:bottle': '7.00',
        'TSINGTAO:pitcher': '18.50',
        'MAITAI:regular': '12.50',
      });
      expect((up.up, up.same, up.nothing, up.down), (10, 0, 0, false));
      expect(down.prices, {
        'EGGROLL:regular': '4.45',
        'WINGS:6pc': '9.45',
        'WINGS:12pc': '17.45',
        'GTC:lunch': '11.45',
        'GTC:pint': '13.45',
        'GTC:quart': '24.45',
        'OLD:regular': '21.45',
        'TSINGTAO:bottle': '6.00',
        'TSINGTAO:pitcher': '17.50',
        'MAITAI:regular': '11.50',
      });
      expect((down.up, down.same, down.nothing, down.down), (10, 0, 0, true));
    });

    test('a price that would go to nothing stays, is counted so, and is not the one shown', () {
      final got = plan(menu(), off('5'));
      expect(got.prices['EGGROLL:regular'], '4.95'); // the price the menu has
      expect(got.prices['WINGS:6pc'], '4.95');
      expect(got.prices['TSINGTAO:bottle'], '1.50');
      expect((got.up, got.same, got.typed, got.nothing, got.all), (9, 0, 0, 1, 10));
      expect(got.like, (dish: 'Chicken Wings', size: '6 pieces', was: '9.95', now: '4.95'));
      final more = plan(menu(), off('10'));
      expect((more.up, more.nothing, more.all), (7, 3, 10));
      expect(
        {
          for (final id in ['EGGROLL:regular', 'WINGS:6pc', 'TSINGTAO:bottle', 'WINGS:12pc']) id: more.prices[id],
        },
        {'EGGROLL:regular': '4.95', 'WINGS:6pc': '9.95', 'TSINGTAO:bottle': '6.50', 'WINGS:12pc': '7.95'},
      );
      final all = plan(menu(), lower('100'));
      expect((all.up, all.nothing), (0, 10));
      expect(all.like, isNull);
      expect(all.prices.values.toSet(), {
        '4.95',
        '9.95',
        '17.95',
        '11.95',
        '13.95',
        '24.95',
        '21.95',
        '6.50',
        '18.00',
        '12.00',
      });
    });

    test('of one category alone, and with a price somebody typed left as typed', () {
      final catalog = menu();
      expect(plan(catalog, off('1'), category: 'drinks').prices, {
        'TSINGTAO:bottle': '5.50',
        'TSINGTAO:pitcher': '17.00',
        'MAITAI:regular': '11.00',
      });
      catalog.get('variant', 'GTC:quart')!['base_price'] = '30.00';
      final got = plan(catalog, lower('10'));
      expect(got.prices.containsKey('GTC:quart'), isFalse);
      expect((got.up, got.typed, got.all), (9, 1, 10));
    });

    test('a price a raise before put there is replaced, from the menu\'s price and not from the raised one', () {
      final catalog = menu();
      catalog.get('variant', 'EGGROLL:regular')!['base_price'] = '5.45'; // as a raise of 10% left it
      const raised = {'EGGROLL:regular': '5.45'};
      expect(plan(catalog, off('0.50'), raised: raised).prices['EGGROLL:regular'], '4.45');
      expect(plan(catalog, lower('10'), raised: raised).prices['EGGROLL:regular'], '4.45');
      // one that would now go to nothing has the menu's price again, not the raised one
      final none = plan(catalog, off('5'), raised: raised);
      expect((none.prices['EGGROLL:regular'], none.nothing), ('4.95', 1));
      // (without the raise to know it by, the price is somebody's own)
      expect(plan(catalog, off('0.50')).prices.containsKey('EGGROLL:regular'), isFalse);
    });

    test('what the options add: lowered, by an amount, and never to nothing', () {
      final down = optionsPlan(optionsMenu(), lower('10'));
      expect(down.prices, {
        'addons:shrimp': '2.70',
        'addons:sauce': '0.45',
        'addons:scallops': '4.50',
        'rice:brown': '0.90',
      });
      expect((down.up, down.nothing, down.down), (4, 0, true));
      final off50 = optionsPlan(optionsMenu(), off('0.50'));
      expect(off50.prices, {
        'addons:shrimp': '2.50',
        'addons:sauce': '0.50', // what the menu has it add: it would add nothing
        'addons:scallops': '4.50',
        'rice:brown': '0.50',
      });
      expect((off50.up, off50.same, off50.nothing, off50.all), (3, 0, 1, 4));
      final up = optionsPlan(optionsMenu(), add('0.25'));
      expect(up.prices, {
        'addons:shrimp': '3.25',
        'addons:sauce': '0.75',
        'addons:scallops': '5.25',
        'rice:brown': '1.25',
      });
      expect((up.up, up.down), (4, false));
      // an option that adds nothing is not reached by an amount either: it would no longer be free
      expect(up.prices.containsKey('addons:nomsg'), isFalse);
      expect(up.prices.containsKey('rice:white'), isFalse);
    });
  });

  group('what the box says of it', () {
    test('of prices that go down', () {
      expect(
        raiseSays(plan(menu(), lower('10'))),
        r'10 of 10 prices go down, like Egg Roll (2), Regular: $4.95 becomes $4.45.',
      );
      expect(
        raiseSays(plan(menu(), lower('3'), round: RaiseRound.same)),
        r'4 of 10 prices go down, like Chicken Wings, 12 pieces: $17.95 becomes $16.95. '
        '6 stay as they are after rounding.',
      );
      expect(
        raiseSays(plan(menu(), off('1'), category: 'drinks')),
        r'3 of 3 prices go down, like Tsingtao, Bottle: $6.50 becomes $5.50.',
      );
      expect(
        raiseSays(plan(menu(), lower('0.5'), round: RaiseRound.same, category: 'mains')),
        'No price goes down: rounded, each is the price it has now.',
      );
      final catalog = menu();
      catalog.get('variant', 'GTC:quart')!['base_price'] = '30.00';
      expect(
        raiseSays(plan(catalog, lower('10'))),
        r'9 of 10 prices go down, like Egg Roll (2), Regular: $4.95 becomes $4.45. '
        '1 you typed yourself stays as typed.',
      );
    });

    test('of prices that would go to nothing', () {
      expect(
        raiseSays(plan(menu(), off('5'))),
        r'9 of 10 prices go down, like Chicken Wings, 6 pieces: $9.95 becomes $4.95. '
        '1 would go to nothing and stays as it is.',
      );
      expect(
        raiseSays(plan(menu(), off('10'))),
        r'7 of 10 prices go down, like Chicken Wings, 12 pieces: $17.95 becomes $7.95. '
        '3 would go to nothing and stay as they are.',
      );
      expect(raiseSays(plan(menu(), lower('100'))), 'No price goes down. 10 would go to nothing and stay as they are.');
      // every sentence at once, in the order the box says them
      expect(
        raiseSays(const RaisePlan(prices: {}, up: 0, same: 2, typed: 1, nothing: 3, down: true)),
        'No price goes down. 2 stay as they are after rounding. 3 would go to nothing and stay as they are. '
        '1 you typed yourself stays as typed.',
      );
      const like = (dish: 'Mai Tai', size: 'Regular', was: '12.00', now: '11.00');
      expect(
        raiseSays(const RaisePlan(prices: {}, up: 1, same: 1, typed: 2, nothing: 1, down: true, like: like)),
        r'1 of 5 prices goes down, like Mai Tai, Regular: $12.00 becomes $11.00. 1 stays as it is after rounding. '
        '1 would go to nothing and stays as it is. 2 you typed yourself stay as typed.',
      );
    });

    test('of prices that go up by an amount, as of any raise', () {
      expect(
        raiseSays(plan(menu(), add('0.50'))),
        r'10 of 10 prices go up, like Egg Roll (2), Regular: $4.95 becomes $5.45.',
      );
      expect(
        raiseSays(plan(menu(), add('0.10'), round: RaiseRound.dollar, category: 'drinks')),
        r'1 of 3 prices goes up, like Tsingtao, Bottle: $6.50 becomes $7.00. 2 stay as they are after rounding.',
      );
    });

    test('of what the options add', () {
      expect(
        raiseOptionsSays(optionsPlan(optionsMenu(), lower('10'))),
        r'What options add: 4 of 4 go down, like Add-ons, Add shrimp: $3.00 becomes $2.70.',
      );
      expect(
        raiseOptionsSays(optionsPlan(optionsMenu(), off('0.50'))),
        r'What options add: 3 of 4 go down, like Add-ons, Add shrimp: $3.00 becomes $2.50. '
        '1 would go to nothing and stays as it is.',
      );
      expect(
        raiseOptionsSays(optionsPlan(optionsMenu(), add('0.25'))),
        r'What options add: 4 of 4 go up, like Add-ons, Add shrimp: $3.00 becomes $3.25.',
      );
      expect(
        raiseOptionsSays(optionsPlan(optionsMenu(), off('5'))),
        'What options add does not go down. 4 would go to nothing and stay as they are.',
      );
      // (1% off 50 cents is 49, which is nothing to the dollar; the others round back)
      expect(
        raiseOptionsSays(optionsPlan(optionsMenu(), lower('1'), round: RaiseRound.dollar)),
        'What options add does not go down. 3 stay as they are after rounding. '
        '1 would go to nothing and stays as it is.',
      );
      expect(
        raiseOptionsSays(optionsPlan(optionsMenu(), lower('1'), round: RaiseRound.quarter)),
        'What options add does not go down: rounded, each adds what it adds now.',
      );
    });

    test('where the options are left as they are after a lowering, it is a change that left them', () {
      expect(raiseOptionsStay(0, lowered: true), 'What options add stays as it is.');
      expect(
        raiseOptionsStay(1, lowered: true),
        'What options add stays as it is, 1 of them as the change before left it.',
      );
      expect(
        raiseOptionsStay(4, lowered: true),
        'What options add stays as it is, 4 of them as the change before left them.',
      );
    });

    test('what the switch says it does, for each pick', () {
      expect(raiseOptionsCanSay(amount: false, down: false), raiseOptionsCan);
      expect(
        raiseOptionsCanSay(amount: false, down: true),
        'Each amount an option adds goes down by the same percent, rounded the same way.',
      );
      expect(
        raiseOptionsCanSay(amount: true, down: false),
        'Each amount an option adds goes up by the same amount, rounded the same way.',
      );
      expect(
        raiseOptionsCanSay(amount: true, down: true),
        'Each amount an option adds goes down by the same amount, rounded the same way.',
      );
    });

    test('how each rounding is said of prices that are lowered', () {
      expect(lowerRoundSays.keys, RaiseRound.values);
      for (final round in RaiseRound.values) {
        // (each says of a lowered price what it says of a raised one, and nothing else)
        expect(lowerRoundSays[round], isNot(raiseRoundSays[round]));
        expect(lowerRoundSays[round], raiseRoundSays[round]!.replaceAll('raised', 'lowered'));
      }
    });

    test('the longest it can say for a menu, of prices that go down and of an amount on top', () {
      final categories = costCategories(menu());
      expect(
        longestRaiseSays(categories, down: true),
        r"00 of 00 prices go down, like General Tso's Chicken, Lunch: $00.00 becomes $00.00. "
        '00 stay as they are after rounding. 00 would go to nothing and stay as they are. '
        '00 you typed yourself stay as typed.',
      );
      // (an amount of 99.99 on top can make a price two figures longer)
      expect(
        longestRaiseSays(categories, amount: true),
        r"00 of 00 prices go up, like General Tso's Chicken, Lunch: $00.00 becomes $0000.00. "
        '00 stay as they are after rounding. 00 you typed yourself stay as typed.',
      );
    });

    test('the longest it can say of the options, lowered and with an amount on top', () {
      final catalog = optionsMenu();
      final longest = longestRaiseOptionsSays(catalog, priceGroups(catalog));
      expect(longest.sublist(3), [
        r'What options add: 0 of 0 goes down, like Add-ons, Add scallops: $0.00 becomes $0.00. '
            '0 stay as they are after rounding. 0 would go to nothing and stay as they are. '
            '0 you typed yourself stays as typed.',
        // (an amount of 99.99 on top can make what an option adds two figures longer)
        r'What options add: 0 of 0 goes up, like Add-ons, Add scallops: $0.00 becomes $000.00. '
            '0 stay as they are after rounding. 0 you typed yourself stays as typed.',
        'What options add stays as it is, 0 of them as the change before left them.',
        'What options add does not go down: rounded, each adds what it adds now.',
      ]);
      expect(raiseOptionsRoom(catalog, priceGroups(catalog)), [for (final words in longest) '$words\n']);
    });

    test('whatever is asked, what it says takes no more lines than the room the box keeps', () {
      final catalog = menu();
      final categories = costCategories(catalog);
      final says = <String>{raiseAsks, amountAsks};
      void all() {
        for (final round in RaiseRound.values) {
          for (final category in [null, 'apps', 'mains', 'drinks']) {
            for (final by in ['0.1', '0.5', '1', '3', '10', '50', '100']) {
              says.add(raiseSays(plan(catalog, raiseBy(by), round: round, category: category)));
              says.add(raiseSays(plan(catalog, lower(by), round: round, category: category)));
            }
            for (final by in ['0.01', '0.25', '0.50', '1', '5', '10', '25', '99.99']) {
              says.add(raiseSays(plan(catalog, add(by), round: round, category: category)));
              says.add(raiseSays(plan(catalog, off(by), round: round, category: category)));
            }
          }
        }
      }

      all();
      catalog.get('variant', 'GTC:quart')!['base_price'] = '30.00'; // (one typed, for the sentence that says so)
      all();
      expect(says.length, greaterThan(100));
      final room = [
        longestRaiseSays(categories),
        longestRaiseSays(categories, down: true),
        longestRaiseSays(categories, amount: true),
        raiseAsks,
        amountAsks,
      ];
      for (var width = 150.0; width <= 1200; width++) {
        final has = room.map((words) => lines(words, width)).reduce(math.max);
        for (final words in says) {
          expect(lines(words, width), lessThanOrEqualTo(has), reason: '$width wide: $words');
        }
      }
    });
  });

  group('the box on the page of every price', () {
    testWidgets('it opens as a raise by a percent, under the name of all it does', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      expect(find.descendant(of: key('prices-raise'), matching: find.text('Raise or lower prices')), findsOneWidget);
      await openRaise(tester);
      expect(find.widgetWithText(AlertDialog, 'Raise or lower prices'), findsOneWidget);
      expect(
        [
          for (final which in ['way:up', 'way:down', 'by:percent', 'by:amount']) picked(tester, which),
        ],
        [true, false, true, false],
      );
      expect(find.text('Raise'), findsOneWidget);
      expect(find.text('Lower'), findsOneWidget);
      expect(find.text('By a percent'), findsOneWidget);
      expect(find.text('By an amount'), findsOneWidget);
      // the picks are drawn as the rounding is: a picked one is filled in, and none has a check mark
      for (final chip in tester.widgetList<ChoiceChip>(find.byType(ChoiceChip))) {
        expect(chip.showCheckmark, isFalse);
      }
      final box = typedIn(tester);
      expect((box.labelText, box.prefixText, box.suffixText), ('Raise by', null, '%'));
      expect((box.helperText, box.errorText), (raisePercentSays, null));
      expect(said(tester, 'raise-says'), raiseAsks);
      expect(said(tester, 'raise-round-says'), raiseRoundSays[RaiseRound.cent]);
      expect(said(tester, 'raise-options-about'), raiseOptionsNone); // (this menu has no option that adds)
    });

    testWidgets('Lower: the box says what goes down, Show writes it, and nothing is sent before Save', (tester) async {
      final hub = CostsHub(costs: costs);
      await pumpPrices(tester, hub);
      await openRaise(tester);
      await pick(tester, 'way:down');
      expect((picked(tester, 'way:up'), picked(tester, 'way:down')), (false, true));
      expect(typedIn(tester).labelText, 'Lower by');
      expect(said(tester, 'raise-round-says'), lowerRoundSays[RaiseRound.cent]);
      expect(canShow(tester), isFalse);
      await percent(tester, '10');
      expect(said(tester, 'raise-says'), r'10 of 10 prices go down, like Egg Roll (2), Regular: $4.95 becomes $4.45.');
      await round(tester, 'same');
      expect(said(tester, 'raise-round-says'), lowerRoundSays[RaiseRound.same]);
      expect(
        said(tester, 'raise-says'),
        r'9 of 10 prices go down, like Chicken Wings, 6 pieces: $9.95 becomes $8.95. '
        '1 stays as it is after rounding.',
      );
      await round(tester, 'cent');
      // what the box says is not done yet
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      await show(tester);
      expect(key('raise-percent'), findsNothing);
      expect(said(tester, 'prices-count'), 'New price for 10 of 10 sizes');
      expect(hub.sent, isEmpty);
      await open(tester, 'apps');
      expect(boxOf(tester, 'EGGROLL:regular'), '4.45');
      expect(find.text(r'$4.95'), findsOneWidget); // the line still says the price the menu has
      await save(tester);
      expect(
        {for (final (id, price, _) in pricesSent(hub.sent.single)) id: price},
        {
          'EGGROLL:regular': '4.45',
          'WINGS:6pc': '8.95',
          'WINGS:12pc': '16.15',
          'GTC:lunch': '10.75',
          'GTC:pint': '12.55',
          'GTC:quart': '22.45',
          'OLD:regular': '19.75',
          'TSINGTAO:bottle': '5.85',
          'TSINGTAO:pitcher': '16.20',
          'MAITAI:regular': '10.80',
        },
      );
    });

    testWidgets('By an amount: 50 cents on every price, shown before anything is kept', (tester) async {
      final hub = CostsHub(costs: costs);
      await pumpPrices(tester, hub);
      await openRaise(tester);
      await pick(tester, 'by:amount');
      expect((picked(tester, 'by:percent'), picked(tester, 'by:amount')), (false, true));
      final box = typedIn(tester);
      expect((box.labelText, box.prefixText, box.suffixText), ('Raise by', r'$', null));
      expect((box.helperText, box.errorText), (raiseAmountSays, null));
      expect(said(tester, 'raise-says'), amountAsks);
      await percent(tester, '0.50');
      expect(said(tester, 'raise-says'), r'10 of 10 prices go up, like Egg Roll (2), Regular: $4.95 becomes $5.45.');
      await show(tester);
      expect(said(tester, 'prices-count'), 'New price for 10 of 10 sizes');
      expect(hub.sent, isEmpty);
      await open(tester, 'drinks');
      expect(
        [
          for (final size in ['TSINGTAO:bottle', 'TSINGTAO:pitcher', 'MAITAI:regular']) boxOf(tester, size),
        ],
        ['7.00', '18.50', '12.50'],
      );
      await save(tester);
      expect({for (final (id, price, _) in pricesSent(hub.sent.single)) id: price}['WINGS:12pc'], '18.45');
      expect(pricesSent(hub.sent.single), hasLength(10));
    });

    testWidgets('an amount taken off: a price that would go to nothing stays, and the box says how many', (
      tester,
    ) async {
      final hub = CostsHub(costs: costs);
      await pumpPrices(tester, hub);
      await openRaise(tester);
      await pick(tester, 'way:down');
      await pick(tester, 'by:amount');
      expect(typedIn(tester).labelText, 'Lower by');
      await percent(tester, '5');
      expect(
        said(tester, 'raise-says'),
        r'9 of 10 prices go down, like Chicken Wings, 6 pieces: $9.95 becomes $4.95. '
        '1 would go to nothing and stays as it is.',
      );
      await show(tester);
      expect(said(tester, 'prices-count'), 'New price for 9 of 10 sizes');
      await open(tester, 'apps');
      expect(
        [
          for (final size in ['EGGROLL:regular', 'WINGS:6pc', 'WINGS:12pc']) boxOf(tester, size),
        ],
        ['4.95', '4.95', '12.95'],
      );
      await save(tester);
      expect({for (final (id, _, _) in pricesSent(hub.sent.single)) id}, isNot(contains('EGGROLL:regular')));
      expect(pricesSent(hub.sent.single), hasLength(9));
    });

    testWidgets('what is typed stays when a pick is made, and is read as the pick says', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      await openRaise(tester);
      String holds() => tester.widget<TextField>(key('raise-percent')).controller!.text;
      await percent(tester, '3');
      expect(said(tester, 'raise-says'), r'10 of 10 prices go up, like Egg Roll (2), Regular: $4.95 becomes $5.10.');
      await pick(tester, 'by:amount');
      expect(holds(), '3');
      expect(said(tester, 'raise-says'), r'10 of 10 prices go up, like Egg Roll (2), Regular: $4.95 becomes $7.95.');
      await pick(tester, 'way:down');
      expect(holds(), '3');
      expect(said(tester, 'raise-says'), r'10 of 10 prices go down, like Egg Roll (2), Regular: $4.95 becomes $1.95.');
      await pick(tester, 'by:percent');
      expect(holds(), '3');
      expect(said(tester, 'raise-says'), r'10 of 10 prices go down, like Egg Roll (2), Regular: $4.95 becomes $4.80.');
      // 100 is a percent and no amount: the line under the box says so, and nothing is shown
      await percent(tester, '100');
      expect((typedIn(tester).errorText, canShow(tester)), (null, true));
      await pick(tester, 'by:amount');
      expect(holds(), '100');
      expect((typedIn(tester).errorText, canShow(tester)), (raiseAmountSays, false));
      expect(said(tester, 'raise-says'), amountAsks);
      await tester.testTextInput.receiveAction(TextInputAction.done); // (Enter shows nothing either)
      await tester.pumpAndSettle();
      expect(key('raise-percent'), findsOneWidget);
      await pick(tester, 'by:percent');
      expect((typedIn(tester).errorText, canShow(tester)), (null, true));
    });

    testWidgets('what is no amount shows nothing, and the line under the box says so', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      await openRaise(tester);
      await pick(tester, 'by:amount');
      for (final typed in ['0', '0.00', '100', '.', '1.234']) {
        await percent(tester, typed);
        expect(typedIn(tester).errorText, raiseAmountSays, reason: typed);
        expect(said(tester, 'raise-says'), amountAsks);
        expect(canShow(tester), isFalse);
      }
      await percent(tester, '');
      expect((typedIn(tester).errorText, canShow(tester)), (null, false));
      await percent(tester, '99.99');
      expect(typedIn(tester).errorText, isNull);
      expect(said(tester, 'raise-says'), r'10 of 10 prices go up, like Egg Roll (2), Regular: $4.95 becomes $104.94.');
      // Enter in the box shows the new prices, as of a percent
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(key('raise-percent'), findsNothing);
      await open(tester, 'apps');
      expect(boxOf(tester, 'EGGROLL:regular'), '104.94');
    });

    testWidgets('each time the box opens it is a raise by a percent again, and Cancel changes nothing', (tester) async {
      final hub = CostsHub(costs: costs);
      await pumpPrices(tester, hub);
      await openRaise(tester);
      await pick(tester, 'way:down');
      await pick(tester, 'by:amount');
      await percent(tester, '1');
      await tester.tap(key('raise-cancel'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      await openRaise(tester);
      expect(
        [
          for (final which in ['way:up', 'way:down', 'by:percent', 'by:amount']) picked(tester, which),
        ],
        [true, false, true, false],
      );
      expect(key('raise-back'), findsNothing);
    });

    testWidgets('a lowering after a raise starts from the menu\'s prices, and is taken back as a raise is', (
      tester,
    ) async {
      final hub = CostsHub(costs: costs);
      await pumpPrices(tester, hub);
      await openRaise(tester);
      await percent(tester, '10');
      await show(tester);
      await open(tester, 'apps');
      expect(boxOf(tester, 'EGGROLL:regular'), '5.45');
      await openRaise(tester);
      expect(find.descendant(of: key('raise-back'), matching: find.text('Take the new prices back')), findsOneWidget);
      await pick(tester, 'way:down');
      await pick(tester, 'by:amount');
      await percent(tester, '0.50');
      // reckoned from the $4.95 the menu has, not from the $5.45 in the box
      expect(said(tester, 'raise-says'), r'10 of 10 prices go down, like Egg Roll (2), Regular: $4.95 becomes $4.45.');
      await show(tester);
      expect(
        [
          for (final size in ['EGGROLL:regular', 'WINGS:6pc', 'WINGS:12pc']) boxOf(tester, size),
        ],
        ['4.45', '9.45', '17.45'],
      );
      // an amount no price of the appetizers under $5 can bear: the egg roll has the menu's price again
      await openRaise(tester);
      await pick(tester, 'way:down');
      await pick(tester, 'by:amount');
      await percent(tester, '5');
      await show(tester);
      expect(
        [
          for (final size in ['EGGROLL:regular', 'WINGS:6pc', 'WINGS:12pc']) boxOf(tester, size),
        ],
        ['4.95', '4.95', '12.95'],
      );
      expect(said(tester, 'prices-count'), 'New price for 9 of 10 sizes');
      // taken back: the menu's prices again, and nothing left to save
      await openRaise(tester);
      await tester.tap(key('raise-back'));
      await tester.pumpAndSettle();
      expect(
        [
          for (final size in ['EGGROLL:regular', 'WINGS:6pc', 'WINGS:12pc']) boxOf(tester, size),
        ],
        ['4.95', '9.95', '17.95'],
      );
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      expect(hub.sent, isEmpty);
      await openRaise(tester);
      expect(key('raise-back'), findsNothing);
    });

    testWidgets('of one category, and around a price somebody typed', (tester) async {
      final hub = CostsHub(costs: costs);
      await pumpPrices(tester, hub);
      await open(tester, 'drinks');
      await type(tester, 'MAITAI:regular', '14');
      await openRaise(tester);
      await pick(tester, 'way:down');
      await pick(tester, 'by:amount');
      await percent(tester, '1');
      await of(tester, 'Drinks');
      expect(
        said(tester, 'raise-says'),
        r'2 of 3 prices go down, like Tsingtao, Bottle: $6.50 becomes $5.50. 1 you typed yourself stays as typed.',
      );
      await show(tester);
      expect(
        [
          for (final size in ['TSINGTAO:bottle', 'TSINGTAO:pitcher', 'MAITAI:regular']) boxOf(tester, size),
        ],
        ['5.50', '17.00', '14'],
      );
      await open(tester, 'apps');
      expect(boxOf(tester, 'EGGROLL:regular'), '4.95');
      expect(said(tester, 'prices-count'), 'New price for 3 of 10 sizes');
    });
  });

  group('what the options add, lowered or by an amount', () {
    testWidgets('the switch says what it does for each pick, and lowers what the options add', (tester) async {
      final hub = AddsHub();
      await pumpPrices(tester, hub);
      await openRaise(tester);
      expect(said(tester, 'raise-options-about'), raiseOptionsCan);
      await pick(tester, 'way:down');
      expect(said(tester, 'raise-options-about'), raiseOptionsCanSay(amount: false, down: true));
      await pick(tester, 'by:amount');
      expect(said(tester, 'raise-options-about'), raiseOptionsCanSay(amount: true, down: true));
      await pick(tester, 'way:up');
      expect(said(tester, 'raise-options-about'), raiseOptionsCanSay(amount: true, down: false));
      await pick(tester, 'way:down');
      await options(tester);
      expect(toggle(tester).value, isTrue);
      await percent(tester, '0.50');
      expect(
        said(tester, 'raise-options-says'),
        r'What options add: 3 of 4 go down, like Add-ons, Add shrimp: $3.00 becomes $2.50. '
        '1 would go to nothing and stays as it is.',
      );
      await show(tester);
      expect(hub.sent, isEmpty);
      await openGroup(tester, 'addons');
      await openGroup(tester, 'rice');
      expect(
        [
          for (final option in ['addons:shrimp', 'addons:sauce', 'addons:nomsg', 'addons:scallops'])
            await adds(tester, option),
        ],
        ['2.50', '0.50', '0.00', '4.50'],
      );
      expect(await adds(tester, 'rice:brown'), '0.50');
      await save(tester);
      expect(optionsSent(hub.sent.single).toSet(), {
        ('addons:shrimp', '2.50'),
        ('addons:scallops', '4.50'),
        ('rice:brown', '0.50'),
      });
    });

    testWidgets('left as they are after a lowering, the box says a change left them; after a raise, a raise', (
      tester,
    ) async {
      await pumpPrices(tester, AddsHub());
      // lowered by 10% with the options
      await openRaise(tester);
      await pick(tester, 'way:down');
      await options(tester);
      await percent(tester, '10');
      expect(
        said(tester, 'raise-options-says'),
        r'What options add: 4 of 4 go down, like Add-ons, Add shrimp: $3.00 becomes $2.70.',
      );
      await show(tester);
      await openGroup(tester, 'addons');
      expect(await adds(tester, 'addons:shrimp'), '2.70');
      // the box again, the switch off as it opens: what the lowering left stands, and is called a change
      await openRaise(tester);
      await percent(tester, '5');
      expect(
        said(tester, 'raise-options-says'),
        'What options add stays as it is, 4 of them as the change before left them.',
      );
      // raised with the options in its place: what stands is a raise again
      await options(tester);
      await show(tester);
      expect(await adds(tester, 'addons:shrimp'), '3.15');
      await openRaise(tester);
      await percent(tester, '5');
      expect(
        said(tester, 'raise-options-says'),
        'What options add stays as it is, 4 of them as the raise before left them.',
      );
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
      testWidgets('when a pick is made and while an amount is typed, on $name', (tester) async {
        await pumpPrices(tester, AddsHub(), size: size, scale: scale, dark: dark);
        await openRaise(tester);
        const parts = [
          'raise-way:up',
          'raise-way:down',
          'raise-by:percent',
          'raise-by:amount',
          'raise-typed-room',
          'raise-of',
          'raise-round:cent',
          'raise-round:quarter',
          'raise-round:dollar',
          'raise-round:same',
          'raise-round-room',
          'raise-options',
          'raise-options-about-room',
          'raise-says-room',
          'raise-options-says-room',
        ];
        // Where each part stands from the first pick and how large it is: the same wherever the box's own
        // list was scrolled to, on a screen too small to show all of it. A sentence is as long as its
        // words, so what is measured is the room kept for it, and that the sentence is within that room;
        // of the box that is typed in, the room it stands in, and that it is within it from its top.
        List<Rect> where() {
          for (final (words, room) in [
            ('raise-round-says', 'raise-round-room'),
            ('raise-options-about', 'raise-options-about-room'),
            ('raise-says', 'raise-says-room'),
            ('raise-options-says', 'raise-options-says-room'),
            ('raise-percent', 'raise-typed-room'),
          ]) {
            final kept = tester.getRect(key(room));
            final says = tester.getRect(key(words));
            expect((says.top, says.left, says.right), (kept.top, kept.left, kept.right), reason: '$words in its room');
            expect(says.bottom, lessThanOrEqualTo(kept.bottom), reason: '$words is within its room');
          }
          final from = tester.getRect(key('raise-way:up')).topLeft;
          // (to the hundredth of a pixel: taking one place from another leaves a figure like 200.39999)
          double near(double at) => (at * 100).roundToDouble() / 100;
          return [
            for (final part in stand(tester, parts))
              Rect.fromLTRB(
                near(part.left - from.dx),
                near(part.top - from.dy),
                near(part.right - from.dx),
                near(part.bottom - from.dy),
              ),
          ];
        }

        final was = where();
        final foot = stand(tester, ['raise-cancel', 'raise-show']);
        await options(tester);
        expect(where(), was, reason: 'with the options');
        for (final picks in [
          ['way:down'],
          ['by:amount'],
          ['way:up'],
          ['by:percent', 'way:down'],
          ['way:up'],
        ]) {
          for (final which in picks) {
            await pick(tester, which);
            expect(where(), was, reason: 'after $which');
          }
          for (final typed in ['3', '0.50', '0', '100', '', '99.99']) {
            await percent(tester, typed);
            expect(where(), was, reason: 'after $picks, "$typed"');
            for (final how in ['same', 'cent']) {
              await round(tester, how);
              expect(where(), was, reason: 'after $picks, "$typed", rounded $how');
            }
          }
        }
        expect(stand(tester, ['raise-cancel', 'raise-show']), foot);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('each sentence has the room of everything it can say, lowered or by an amount too', (tester) async {
      await pumpPrices(tester, AddsHub());
      await openRaise(tester);
      List<String?> kept(String room) => [
        for (final words in tester.widgetList<Text>(find.descendant(of: key(room), matching: find.bySubtype<Text>())))
          words.data,
      ];
      final catalog = optionsMenu();
      final categories = costCategories(catalog);
      // (in each room, everything it can say, and last what it says now)
      expect(kept('raise-round-room'), [
        ...raiseRoundSays.values,
        ...lowerRoundSays.values,
        raiseRoundSays[RaiseRound.cent],
      ]);
      expect(kept('raise-options-about-room'), [
        'Each amount an option adds goes up by the same percent, rounded the same way.',
        'Each amount an option adds goes down by the same percent, rounded the same way.',
        'Each amount an option adds goes up by the same amount, rounded the same way.',
        'Each amount an option adds goes down by the same amount, rounded the same way.',
        raiseOptionsOneCategory,
        raiseOptionsNone,
        raiseOptionsCan,
      ]);
      expect(kept('raise-says-room'), [
        longestRaiseSays(categories),
        longestRaiseSays(categories, down: true),
        longestRaiseSays(categories, amount: true),
        raiseAsks,
        amountAsks,
        raiseAsks,
      ]);
      expect(kept('raise-options-says-room'), [...raiseOptionsRoom(catalog, priceGroups(catalog)), '']);
    });

    testWidgets('the room under the box that is typed in is that of the taller of its two lines', (tester) async {
      // (a small phone with large type: where a line under the box is likeliest to break in two)
      await pumpPrices(tester, CostsHub(costs: costs), size: const Size(320, 568), scale: 1.6);
      await openRaise(tester);
      final unseen = find.descendant(of: key('raise-typed-room'), matching: find.byType(TextField));
      // the box itself, and an unseen copy for each line it can say under itself
      expect(unseen, findsNWidgets(3));
      final copies = [
        for (final field in tester.widgetList<TextField>(unseen))
          if (field.key == null) field,
      ];
      expect([for (final copy in copies) copy.decoration!.helperText], [raisePercentSays, raiseAmountSays]);
      for (final copy in copies) {
        expect(copy.enabled, isFalse); // nothing is typed into one, and nothing goes to it
      }
      // the room is as tall as the tallest of the three, and stays so whichever line the box says
      double room() => tester.getSize(key('raise-typed-room')).height;
      double tallest() =>
          [for (final field in unseen.evaluate()) (field.renderObject! as RenderBox).size.height].reduce(math.max);
      final was = room();
      expect(was, tallest());
      await pick(tester, 'by:amount');
      expect((room(), tallest()), (was, was));
      await percent(tester, '100'); // (no amount: the line is in the colour of a mistake)
      expect(typedIn(tester).errorText, raiseAmountSays);
      expect((room(), tallest()), (was, was));
      // what is typed goes to the one box a person sees
      await percent(tester, '2');
      expect(said(tester, 'raise-says'), startsWith('10 of 10 prices go up'));
      expect(tester.takeException(), isNull);
    });
  });
}
