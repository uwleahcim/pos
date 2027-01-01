import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/menu_admin.dart';
import 'package:pos_app/screens/menu_prices.dart';
import 'package:pos_app/screens/raise_prices_dialog.dart';

import 'costs_page_test.dart' show CostsHub, key, said, stand;
import 'option_cost_test.dart' show optionsCatalog;
import 'option_prices_test.dart' show AddsHub, boxOf, changesOf, leaves, onLine, openGroup, type;
import 'prices_page_test.dart' show bring, costs, open, pumpPrices;
import 'prices_page_test.dart' as sizes show boxOf, type;
import 'raise_prices_test.dart' show of, openRaise, percent, round, save, show;

/// What the options add, raised with the prices (docs/prices-page.md, "What the options add, raised too"):
/// the box of a raise by a percent has a switch, off until somebody turns it on, and with it on every option
/// that adds more than nothing goes up by the same percent, rounded the same way. These tests hold what
/// that comes to, that it is reckoned from what the menu has, that an amount somebody typed stays, that the
/// box says all of it before anything is shown, that nothing is sent before Save, and that nothing in the
/// box moves.

MenuCatalog menu() => MenuCatalog.fromJson(optionsCatalog());

RaisePlan plan(
  MenuCatalog catalog, {
  String percent = '10',
  RaiseRound round = RaiseRound.cent,
  Map<String, String> raised = const {},
}) => raiseOptionsPlan(catalog, priceGroups(catalog), percent: percent, round: round, raised: raised);

SwitchListTile toggle(WidgetTester tester) => tester.widget<SwitchListTile>(key('raise-options'));

/// Turns the switch of the box. (The switch itself is tapped: on a small phone with large type, in the wide
/// type of the tests, its row is taller than what the box shows of its list at a time.)
Future<void> options(WidgetTester tester) async {
  final knob = find.descendant(of: key('raise-options'), matching: find.byType(Switch));
  await tester.ensureVisible(knob);
  await tester.pumpAndSettle();
  await tester.tap(knob);
  await tester.pumpAndSettle();
}

/// What the box of an option holds, brought on to the screen first: the list builds only the lines near
/// what it shows.
Future<String> adds(WidgetTester tester, String option) async {
  await bring(tester, 'prices-option/$option');
  return boxOf(tester, option);
}

/// A raise of every category by [by] percent from the page, rounded [how], the options with it.
Future<void> raiseAll(WidgetTester tester, String by, {String? how, bool withOptions = true}) async {
  await openRaise(tester);
  await percent(tester, by);
  if (how != null) await round(tester, how);
  if (withOptions) await options(tester);
  await show(tester);
}

/// What a save sent of the options, as (option, what it adds), in the order they were sent.
List<(String, String?)> optionsSent(Map<String, dynamic> body) => [
  for (final (kind, id, adds) in changesOf(body))
    if (kind == 'option') (id, adds),
];

void main() {
  group('what a raise does to what the options add', () {
    test('what the box answers with takes the options only with every category, whatever was asked for', () {
      expect(const RaiseBy('5', RaiseRound.cent, null, options: true).options, isTrue);
      expect(const RaiseBy('5', RaiseRound.cent, 'mains', options: true).options, isFalse);
      expect(const RaiseBy('5', RaiseRound.cent, null).options, isFalse);
      expect(const RaiseBy('5', RaiseRound.cent, 'mains').options, isFalse);
    });

    test('a choice that is a dish of the menu is called what the dish is called, in the example and its room', () {
      final json = optionsCatalog();
      final options = ((json['catalog'] as Map)['option'] as List).cast<Map<String, dynamic>>();
      for (final option in options) {
        option['price'] = option['id'] == 'side:EGGROLL' ? '2.00' : '0.00';
      }
      final catalog = MenuCatalog.fromJson(json);
      final got = plan(catalog);
      expect(got.like, (dish: 'Choice of side', size: 'Egg Roll (2)', was: '2.00', now: '2.20'));
      expect(
        raiseOptionsSays(got),
        r'What options add: 1 of 1 goes up, like Choice of side, Egg Roll (2): $2.00 becomes $2.20.',
      );
      expect(longestRaiseOptionsSays(catalog, priceGroups(catalog)).first, contains('Choice of side, Egg Roll (2)'));
    });

    test('every option that adds more than nothing goes up, reckoned from what the menu has', () {
      final got = plan(menu());
      expect(got.prices, {
        'addons:shrimp': '3.30',
        'addons:sauce': '0.55',
        'addons:scallops': '5.50', // (one that is off sale adds an amount all the same)
        'rice:brown': '1.10',
      });
      expect((got.up, got.same, got.typed, got.all), (4, 0, 0, 4));
      // the first that goes up, by its group and its name
      expect(got.like, (dish: 'Add-ons', size: 'Add shrimp', was: '3.00', now: '3.30'));
    });

    test('rounded as the prices are, and one that rounds back to what it adds stays', () {
      final catalog = menu();
      final quarter = plan(catalog, round: RaiseRound.quarter);
      expect(quarter.prices, {
        'addons:shrimp': '3.25',
        'addons:sauce': '0.50', // 0.55 is nearer 0.50
        'addons:scallops': '5.50',
        'rice:brown': '1.00',
      });
      expect((quarter.up, quarter.same, quarter.typed), (2, 2, 0));
      // to the dollar, the first to go up is the second of them
      final dollar = plan(catalog, percent: '5', round: RaiseRound.dollar);
      expect(dollar.prices, {
        'addons:shrimp': '3.00',
        'addons:sauce': '1.00', // 0.53 is nearer a dollar than nothing
        'addons:scallops': '5.00',
        'rice:brown': '1.00',
      });
      expect((dollar.up, dollar.same), (1, 3));
      expect(dollar.like, (dish: 'Add-ons', size: 'Extra sauce', was: '0.50', now: '1.00'));
      // a half goes up, to the cent
      expect(plan(catalog, percent: '3').prices['addons:sauce'], '0.52'); // 0.515
      // none goes up
      final none = plan(catalog, percent: '1', round: RaiseRound.quarter);
      expect((none.up, none.same, none.like), (0, 4, null));
    });

    test('an amount somebody typed stays as typed; one a raise before put there is raised anew', () {
      final catalog = menu();
      catalog.get('option', 'addons:shrimp')!['price'] = '3.75'; // typed
      catalog.get('option', 'rice:brown')!['price'] = '1.03'; // a raise of 3% before this one
      final got = plan(catalog, raised: const {'rice:brown': '1.03'});
      expect(got.prices, {'addons:sauce': '0.55', 'addons:scallops': '5.50', 'rice:brown': '1.10'}); // not 1.13
      expect((got.up, got.same, got.typed, got.all), (3, 0, 1, 4));
      expect(got.like, (dish: 'Add-ons', size: 'Extra sauce', was: '0.50', now: '0.55'));
      // a raised amount typed over is somebody's own
      catalog.get('option', 'rice:brown')!['price'] = '1.25';
      final then = plan(catalog, raised: const {'rice:brown': '1.03'});
      expect(then.prices.keys.toList(), ['addons:sauce', 'addons:scallops']);
      expect(then.typed, 2);
    });

    test('not counted: one that adds nothing in the menu, one that is new, and one the page does not list', () {
      final catalog = menu();
      // an amount typed for one that added nothing is somebody's own, and the raise has nothing to reckon
      catalog.get('option', 'addons:nomsg')!['price'] = '0.25';
      catalog.put('option', {...catalog.get('option', 'addons:shrimp')!, 'id': 'addons:crab', 'code': 'crab'});
      catalog.get('option', 'addons:sauce')!['price_mode'] = 'free';
      final got = plan(catalog);
      expect(got.prices.keys.toList(), ['addons:shrimp', 'addons:scallops', 'rice:brown']);
      expect((got.all, raisableOptions(catalog, priceGroups(catalog))), (3, 3));
      // (and one that takes money off is not raised, whatever the percent)
      expect(got.prices.containsKey('rice:none'), isFalse);
    });

    test('how many options a raise can reach', () {
      final catalog = menu();
      expect(raisableOptions(catalog, priceGroups(catalog)), 4);
      expect(raisableOptions(catalog, const []), 0);
      // the menu of the tests of the sizes has one option, which adds nothing
      final small = MenuCatalog.fromJson(CostsHub(costs: costs).catalog());
      expect((priceGroups(small).length, raisableOptions(small, priceGroups(small))), (1, 0));
    });

    test('what the box says it comes to', () {
      final catalog = menu();
      expect(
        raiseOptionsSays(plan(catalog)),
        r'What options add: 4 of 4 go up, like Add-ons, Add shrimp: $3.00 becomes $3.30.',
      );
      expect(
        raiseOptionsSays(plan(catalog, round: RaiseRound.quarter)),
        r'What options add: 2 of 4 go up, like Add-ons, Add shrimp: $3.00 becomes $3.25. '
        '2 stay as they are after rounding.',
      );
      expect(
        raiseOptionsSays(plan(catalog, percent: '5', round: RaiseRound.dollar)),
        r'What options add: 1 of 4 goes up, like Add-ons, Extra sauce: $0.50 becomes $1.00. '
        '3 stay as they are after rounding.',
      );
      expect(
        raiseOptionsSays(plan(catalog, percent: '1', round: RaiseRound.quarter)),
        'What options add does not go up: rounded, each adds what it adds now.',
      );
      catalog.get('option', 'addons:shrimp')!['price'] = '3.75';
      expect(
        raiseOptionsSays(plan(catalog)),
        r'What options add: 3 of 4 go up, like Add-ons, Extra sauce: $0.50 becomes $0.55. '
        '1 you typed yourself stays as typed.',
      );
      expect(
        raiseOptionsSays(plan(catalog, percent: '1', round: RaiseRound.quarter)),
        'What options add does not go up: rounded, each adds what it adds now. '
        '1 you typed yourself stays as typed.',
      );
    });

    test('what it says where the raise leaves the options as they are', () {
      expect(raiseOptionsStay(0), 'What options add stays as it is.');
      expect(raiseOptionsStay(1), 'What options add stays as it is, 1 of them as the raise before left it.');
      expect(raiseOptionsStay(4), 'What options add stays as it is, 4 of them as the raise before left them.');
    });

    test('the longest it can say for this menu, which the box keeps room for', () {
      final catalog = menu();
      final groups = priceGroups(catalog);
      final longest = longestRaiseOptionsSays(catalog, groups);
      expect(
        longest.first,
        // (with the longer of the words a count of one and a count of several take: "goes", "stays")
        r'What options add: 0 of 0 goes up, like Add-ons, Add scallops: $0.00 becomes $00.00. '
        '0 stay as they are after rounding. 0 you typed yourself stays as typed.',
      );
      expect(longest, contains('What options add stays as it is, 0 of them as the raise before left them.'));
      expect(longest, contains('What options add does not go up: rounded, each adds what it adds now.'));
      // whatever is asked, what it says is no longer than the longest
      catalog.get('option', 'rice:brown')!['price'] = '1.25';
      for (final by in ['1', '3', '10', '100']) {
        for (final how in RaiseRound.values) {
          final says = raiseOptionsSays(plan(catalog, percent: by, round: how));
          expect(says.length, lessThanOrEqualTo(longest.first.length), reason: '$by% $how: $says');
        }
      }
      // a menu with no option to raise keeps room for what it says of them all the same
      expect(longestRaiseOptionsSays(catalog, const []), contains(raiseOptionsStay(0)));
    });

    test('the room is for the longest amount an option adds, wherever in the menu it stands', () {
      final json = optionsCatalog();
      final options = ((json['catalog'] as Map)['option'] as List).cast<Map<String, dynamic>>();
      options.singleWhere((option) => option['id'] == 'rice:brown')['price'] = '12.00';
      final catalog = MenuCatalog.fromJson(json);
      expect(
        longestRaiseOptionsSays(catalog, priceGroups(catalog)).first,
        contains(r'Add-ons, Add scallops: $00.00 becomes $000.00.'),
      );
    });

    test('the room has a line to spare: a sentence with a long word breaks into a line more than the longest', () {
      // The longest name is of short words, and the option the box names first is one long word.
      final json = optionsCatalog();
      final options = ((json['catalog'] as Map)['option'] as List).cast<Map<String, dynamic>>();
      options.singleWhere((option) => option['id'] == 'addons:shrimp')['names'] = {'en': 'Pneumonoultramicroscopic'};
      options.singleWhere((option) => option['id'] == 'rice:brown')['names'] = {
        'en': 'a b c d e f g h i j k l m n o p',
      };
      final catalog = MenuCatalog.fromJson(json);
      final groups = priceGroups(catalog);
      int lines(String words, double width) {
        final painter = TextPainter(
          text: TextSpan(text: words, style: const TextStyle(fontSize: 14)),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: width);
        final count = painter.computeLineMetrics().length;
        painter.dispose();
        return count;
      }

      int most(Iterable<String> all, double width) => all.map((words) => lines(words, width)).reduce(math.max);
      // everything the box can say of the options: with the switch off, and of a raise by each rounding
      final says = <String>{for (var standing = 0; standing <= 4; standing++) raiseOptionsStay(standing)};
      void raises() {
        for (final by in ['1', '3', '5', '10', '12.5', '25', '50', '100']) {
          for (final how in RaiseRound.values) {
            says.add(raiseOptionsSays(raiseOptionsPlan(catalog, groups, percent: by, round: how)));
          }
        }
      }

      raises();
      catalog.get('option', 'addons:sauce')!['price'] = '0.75'; // (one typed, for the sentence that says so)
      raises();
      final longest = longestRaiseOptionsSays(catalog, groups), room = raiseOptionsRoom(catalog, groups);
      expect(room, [for (final words in longest) '$words\n']);
      // Since 25 December 2026 the box lowers too and takes an amount, and keeps room for what it says of
      // those (the entries after the first three): what it can say of them is held to the room as well.
      final lowered = <String>{
        for (var standing = 1; standing <= 4; standing++) raiseOptionsStay(standing, lowered: true),
        for (final by in ['0.25', '1', '3', '5', '10', '25', '50', '99.99'])
          for (final how in RaiseRound.values)
            for (final (amount, down) in [(false, true), (true, false), (true, true)])
              raiseOptionsSays(
                raiseOptionsPlan(catalog, groups, how: (by: by, amount: amount, down: down), round: how),
              ),
      };
      var over = 0;
      for (var width = 150.0; width <= 1200; width++) {
        final has = most(room, width);
        for (final words in [...says, ...lowered]) {
          expect(lines(words, width), lessThanOrEqualTo(has), reason: '$width wide: $words');
        }
        // (without the line to spare, it would not have had the room: held of a raise by a percent against
        // the three sentences that are the longest of those, as before the box did more)
        if (most(says, width) > most(longest.take(3), width)) over++;
      }
      expect(over, greaterThan(0));
    });
  });

  group('the box', () {
    testWidgets('the switch is off as the box opens, and with it off no option changes', (tester) async {
      final hub = AddsHub();
      await pumpPrices(tester, hub);
      await openRaise(tester);
      expect(find.text('What options add, too'), findsOneWidget);
      expect((toggle(tester).value, toggle(tester).onChanged != null), (false, true));
      expect(said(tester, 'raise-options-about'), raiseOptionsCan);
      // its row begins where the sentences of the box begin, as a switch of the app does
      expect(
        tester.getTopLeft(find.text('What options add, too')).dx,
        tester.getTopLeft(key('raise-options-says-room')).dx,
      );
      expect(said(tester, 'raise-options-says'), ''); // nothing before a percent is typed
      await percent(tester, '10');
      expect(said(tester, 'raise-options-says'), 'What options add stays as it is.');
      await show(tester);
      expect(said(tester, 'prices-count'), 'New price for 11 of 11 sizes');
      await openGroup(tester, 'addons');
      expect((boxOf(tester, 'addons:shrimp'), boxOf(tester, 'addons:sauce')), ('3.00', '0.50'));
      await save(tester);
      expect(optionsSent(hub.sent.single), isEmpty);
      // and it is off again the next time, whatever it was
      await openRaise(tester);
      await options(tester);
      expect(toggle(tester).value, isTrue);
      await tester.tap(key('raise-cancel'));
      await tester.pumpAndSettle();
      await openRaise(tester);
      expect(toggle(tester).value, isFalse);
    });

    testWidgets('turned on, the box says what the options come to, and Show writes them into their boxes', (
      tester,
    ) async {
      final hub = AddsHub();
      await pumpPrices(tester, hub);
      await openRaise(tester);
      await options(tester);
      expect(toggle(tester).value, isTrue);
      expect(said(tester, 'raise-options-says'), ''); // still no percent
      await percent(tester, '10');
      expect(
        said(tester, 'raise-options-says'),
        r'What options add: 4 of 4 go up, like Add-ons, Add shrimp: $3.00 becomes $3.30.',
      );
      // its room is that of the longest it can say for this menu, each with a line to spare
      final catalog = menu();
      expect(
        [
          for (final kept in tester.widgetList<Text>(
            find.descendant(of: key('raise-options-says-room'), matching: find.bySubtype<Text>()),
          ))
            kept.data,
        ],
        [...raiseOptionsRoom(catalog, priceGroups(catalog)), said(tester, 'raise-options-says')],
      );
      await round(tester, 'quarter');
      expect(
        said(tester, 'raise-options-says'),
        r'What options add: 2 of 4 go up, like Add-ons, Add shrimp: $3.00 becomes $3.25. '
        '2 stay as they are after rounding.',
      );
      await round(tester, 'cent');
      await show(tester);
      // nothing is kept by it: the boxes say the new amounts, and Save has them to send
      expect(hub.sent, isEmpty);
      expect(said(tester, 'prices-count'), 'New price for 11 of 11 sizes and 4 options');
      await openGroup(tester, 'addons');
      expect(
        [
          for (final option in ['shrimp', 'sauce', 'nomsg', 'scallops']) boxOf(tester, 'addons:$option'),
        ],
        ['3.30', '0.55', '0.00', '5.50'],
      );
      // the line still says what the menu has, and what the new amount leaves
      expect(onLine('addons:shrimp', r'adds $3.00'), findsOneWidget);
      expect(leaves(tester, 'addons:shrimp'), r'Leaves $2.10 of the $3.30 it adds');
      expect(said(tester, 'prices-group-count:addons'), 'new price for 3 of 4');
      await openGroup(tester, 'rice');
      expect((boxOf(tester, 'rice:white'), boxOf(tester, 'rice:brown')), ('0.00', '1.10'));
      // any of them can be typed over before it is saved
      await type(tester, 'addons:sauce', '0.6');
      await save(tester);
      expect(optionsSent(hub.sent.single), [
        ('addons:shrimp', '3.30'),
        ('addons:sauce', '0.60'),
        ('addons:scallops', '5.50'),
        ('rice:brown', '1.10'),
      ]);
      expect(changesOf(hub.sent.single).where((change) => change.$1 == 'variant').length, 11);
      // saved, they are the menu's: no raise stands, and the next is reckoned from them
      await openRaise(tester);
      expect(key('raise-back'), findsNothing);
      await percent(tester, '10');
      await options(tester);
      expect(
        said(tester, 'raise-options-says'),
        r'What options add: 4 of 4 go up, like Add-ons, Add shrimp: $3.30 becomes $3.63.',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('asked again, it is reckoned from what the menu has, and an amount somebody typed stays', (
      tester,
    ) async {
      final hub = AddsHub();
      await pumpPrices(tester, hub);
      await raiseAll(tester, '10');
      await openGroup(tester, 'addons');
      await type(tester, 'addons:shrimp', '3.75');
      await openRaise(tester);
      await percent(tester, '5');
      await options(tester);
      expect(
        said(tester, 'raise-options-says'),
        r'What options add: 3 of 4 go up, like Add-ons, Extra sauce: $0.50 becomes $0.53. '
        '1 you typed yourself stays as typed.',
      );
      await show(tester);
      // 5% of what the menu has, not of what the raise before put there; a box on the screen follows
      expect(
        [
          for (final option in ['shrimp', 'sauce', 'scallops']) boxOf(tester, 'addons:$option'),
        ],
        ['3.75', '0.53', '5.25'],
      );
      await openGroup(tester, 'rice');
      expect(boxOf(tester, 'rice:brown'), '1.05');
      expect(hub.sent, isEmpty);
    });

    testWidgets('a raise that rounds an option back to what the menu has leaves no new amount in it', (tester) async {
      await pumpPrices(tester, AddsHub());
      await raiseAll(tester, '10');
      await raiseAll(tester, '10', how: 'quarter');
      await openGroup(tester, 'addons');
      await openGroup(tester, 'rice');
      // sauce and brown rice are back at the menu's amounts: no change of theirs waits for Save
      expect((boxOf(tester, 'addons:sauce'), boxOf(tester, 'rice:brown')), ('0.50', '1.00'));
      expect(said(tester, 'prices-group-count:addons'), 'new price for 2 of 4');
      expect(said(tester, 'prices-group-count:rice'), 'new price for 0 of 2');
      // and no raise stands in those two: the box counts the two that are still raised
      await openRaise(tester);
      await percent(tester, '10');
      expect(
        said(tester, 'raise-options-says'),
        'What options add stays as it is, 2 of them as the raise before left them.',
      );
      await tester.tap(key('raise-cancel'));
      await tester.pumpAndSettle();
      // typed now, one of them is somebody's own: the next raise goes around it
      await type(tester, 'rice:brown', '1.4');
      await openRaise(tester);
      await percent(tester, '10');
      await options(tester);
      expect(said(tester, 'raise-options-says'), contains('1 you typed yourself stays as typed.'));
    });

    testWidgets('with one category picked the switch is off and says why, and no option changes', (tester) async {
      await pumpPrices(tester, AddsHub());
      await openRaise(tester);
      await percent(tester, '10');
      await options(tester);
      await of(tester, 'Appetizers');
      expect((toggle(tester).value, toggle(tester).onChanged), (false, null));
      expect(said(tester, 'raise-options-about'), raiseOptionsOneCategory);
      expect(said(tester, 'raise-options-says'), 'What options add stays as it is.');
      // back on every category it is as it was turned
      await of(tester, 'Every category');
      expect((toggle(tester).value, toggle(tester).onChanged != null), (true, true));
      expect(said(tester, 'raise-options-about'), raiseOptionsCan);
      expect(said(tester, 'raise-options-says'), startsWith('What options add: 4 of 4 go up'));
      await of(tester, 'Appetizers');
      await show(tester);
      expect(said(tester, 'prices-count'), 'New price for 3 of 11 sizes');
      await openGroup(tester, 'addons');
      expect(boxOf(tester, 'addons:shrimp'), '3.00');
    });

    testWidgets('a raise with the switch off leaves the options as they are, also where a raise before stands in '
        'them, and the box says so', (tester) async {
      await pumpPrices(tester, AddsHub());
      await raiseAll(tester, '10');
      await openGroup(tester, 'addons');
      await type(tester, 'addons:sauce', '0.6'); // typed over: no longer the raise's
      await openRaise(tester);
      await percent(tester, '5');
      expect(
        said(tester, 'raise-options-says'),
        'What options add stays as it is, 3 of them as the raise before left them.',
      );
      await show(tester);
      await open(tester, 'apps');
      expect(sizes.boxOf(tester, 'EGGROLL:regular'), '5.20'); // 5% of 4.95
      expect((await adds(tester, 'addons:shrimp'), await adds(tester, 'addons:sauce')), ('3.30', '0.6'));
      expect(said(tester, 'prices-count'), 'New price for 11 of 11 sizes and 4 options');
    });

    testWidgets('Take the raise back takes the options back too, and leaves what was typed', (tester) async {
      final hub = AddsHub();
      await pumpPrices(tester, hub);
      await raiseAll(tester, '10');
      await openGroup(tester, 'addons');
      await openGroup(tester, 'rice');
      await type(tester, 'addons:sauce', '0.6');
      await open(tester, 'apps');
      await sizes.type(tester, 'EGGROLL:regular', '6');
      await openRaise(tester);
      await tester.tap(key('raise-back'));
      await tester.pumpAndSettle();
      expect(
        [
          for (final option in ['addons:shrimp', 'addons:sauce', 'addons:scallops', 'rice:brown'])
            await adds(tester, option),
        ],
        ['3.00', '0.6', '5.00', '1.00'],
      );
      await bring(tester, 'prices/EGGROLL:regular');
      expect(sizes.boxOf(tester, 'EGGROLL:regular'), '6');
      expect(said(tester, 'prices-count'), 'New price for 1 of 11 sizes and 1 option');
      // and there is no raise left to take back
      await openRaise(tester);
      expect(key('raise-back'), findsNothing);
      expect(hub.sent, isEmpty);
    });

    testWidgets('after the raise is taken back, an amount typed is somebody\'s own, also the very amount the raise '
        'had put there', (tester) async {
      await pumpPrices(tester, AddsHub());
      await raiseAll(tester, '10');
      await openRaise(tester);
      await tester.tap(key('raise-back'));
      await tester.pumpAndSettle();
      await openGroup(tester, 'addons');
      await type(tester, 'addons:shrimp', '3.30'); // what the raise had made of it
      await open(tester, 'apps');
      await sizes.type(tester, 'EGGROLL:regular', '5.45'); // and of the egg roll
      await openRaise(tester);
      await percent(tester, '5');
      await options(tester);
      expect(said(tester, 'raise-says'), contains('1 you typed yourself stays as typed.'));
      expect(said(tester, 'raise-options-says'), contains('1 you typed yourself stays as typed.'));
      await show(tester);
      expect(await adds(tester, 'addons:shrimp'), '3.30');
      await bring(tester, 'prices/EGGROLL:regular');
      expect(sizes.boxOf(tester, 'EGGROLL:regular'), '5.45');
    });

    testWidgets('a raise that stands in the options alone can be taken back', (tester) async {
      await pumpPrices(tester, AddsHub());
      await raiseAll(tester, '10');
      // every raised price of a size typed over: what is left of the raise is in the options
      for (final category in ['apps', 'mains', 'drinks', 'rice']) {
        await open(tester, category);
      }
      for (final size in [
        'EGGROLL:regular',
        'WINGS:6pc',
        'WINGS:12pc',
        'GTC:lunch',
        'GTC:pint',
        'GTC:quart',
        'OLD:regular',
        'TSINGTAO:bottle',
        'TSINGTAO:pitcher',
        'MAITAI:regular',
        'PFR:regular',
      ]) {
        await sizes.type(tester, size, '50');
      }
      await openRaise(tester);
      expect(key('raise-back'), findsOneWidget);
      await tester.tap(key('raise-back'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-count'), 'New price for 11 of 11 sizes');
      await openGroup(tester, 'addons');
      expect(boxOf(tester, 'addons:shrimp'), '3.00');
    });

    testWidgets('Reload forgets a raise that stands in the options with everything else', (tester) async {
      await pumpPrices(tester, AddsHub());
      await raiseAll(tester, '10');
      await tester.tap(find.byTooltip('Reload'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard changes')); // (it asks first)
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes');
      await openRaise(tester);
      expect(key('raise-back'), findsNothing);
      await percent(tester, '5');
      expect(said(tester, 'raise-options-says'), 'What options add stays as it is.');
    });

    testWidgets('a menu with no option that adds to a price: the switch is off and says so', (tester) async {
      await pumpPrices(tester, CostsHub(costs: costs));
      await openRaise(tester);
      expect((toggle(tester).value, toggle(tester).onChanged), (false, null));
      expect(said(tester, 'raise-options-about'), raiseOptionsNone);
      await percent(tester, '10');
      expect(said(tester, 'raise-options-says'), 'What options add stays as it is.');
      await options(tester); // a tap on it does nothing
      expect(toggle(tester).value, isFalse);
      await show(tester);
      expect(said(tester, 'prices-count'), 'New price for 10 of 10 sizes');
    });

    testWidgets('Enter in the percent box shows the options with the prices where the switch is on', (tester) async {
      await pumpPrices(tester, AddsHub());
      await openRaise(tester);
      await options(tester);
      await percent(tester, '10');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-count'), 'New price for 11 of 11 sizes and 4 options');
    });
  });

  group('nothing moves in the box', () {
    // (On the small phone with large type no raise stands as the box opens: in the type of the tests, twice
    // as wide as the app's, the three buttons at the foot of the box would leave its list no room at all.)
    for (final (name, size, scale, dark, standing) in [
      ('a desk screen', const Size(1400, 1000), 1.0, false, true),
      ('a tablet held upright', const Size(768, 1024), 1.0, false, true),
      ('a phone', const Size(390, 844), 1.0, false, true),
      ('a phone in the dark', const Size(390, 844), 1.0, true, true),
      ('a small phone', const Size(320, 568), 1.0, false, true),
      ('a phone with large type', const Size(390, 844), 1.6, false, true),
      ('a small phone with large type', const Size(320, 568), 1.6, false, false),
    ]) {
      testWidgets('while a percent is typed, the switch turned and a category picked, on $name', (tester) async {
        await pumpPrices(tester, AddsHub(), size: size, scale: scale, dark: dark);
        // (a raise first, and an amount typed over it, so the box has every one of its sentences to say)
        if (standing) await raiseAll(tester, '3');
        await openGroup(tester, 'addons');
        await type(tester, 'addons:shrimp', '3.75');
        await openRaise(tester);
        expect(key('raise-back'), standing ? findsOneWidget : findsNothing);
        const parts = [
          'raise-of',
          'raise-round:cent',
          'raise-round:same',
          'raise-round-room',
          'raise-options',
          'raise-options-about-room',
          'raise-says-room',
          'raise-options-says-room',
        ];
        // Where each part stands from the percent box and how large it is, as the tests of the raise measure
        // it: the same wherever the box's own list was scrolled to. A sentence is as long as its words, so
        // what is measured is the room kept for it, and that the sentence is within that room, from its top.
        List<Rect> where() {
          for (final (words, room) in [
            ('raise-options-about', 'raise-options-about-room'),
            ('raise-says', 'raise-says-room'),
            ('raise-options-says', 'raise-options-says-room'),
          ]) {
            final kept = tester.getRect(key(room));
            final says = tester.getRect(key(words));
            expect((says.top, says.left, says.right), (kept.top, kept.left, kept.right), reason: '$words in its room');
            expect(
              says.bottom,
              lessThanOrEqualTo(kept.bottom),
              reason: '$words is within its room: "${said(tester, words)}"',
            );
          }
          final from = tester.getRect(key('raise-percent'));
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
        final buttons = [if (standing) 'raise-back', 'raise-cancel', 'raise-show'];
        final foot = stand(tester, buttons);
        for (final typed in ['3', '3.', '0', '', '10', '100']) {
          await percent(tester, typed);
          expect(where(), was, reason: 'after "$typed"');
          await options(tester);
          expect(where(), was, reason: 'after "$typed", the switch turned');
          for (final how in ['same', 'dollar', 'quarter', 'cent']) {
            await round(tester, how);
            expect(where(), was, reason: 'after "$typed", rounded $how');
          }
        }
        // (the switch was turned six times: it is off, as it began)
        expect(toggle(tester).value, isFalse);
        await options(tester);
        for (final category in ['Drinks', 'Every category']) {
          await of(tester, category);
          expect(where(), was, reason: 'of $category');
        }
        expect(stand(tester, buttons), foot);
        expect(tester.takeException(), isNull);
        // and from there the raise is shown, the options with it
        await percent(tester, '10');
        await show(tester);
        expect(said(tester, 'prices-count'), 'New price for 11 of 11 sizes and 4 options');
      });
    }

    testWidgets('on a small phone the switch and what the options come to are reached, and said whole', (tester) async {
      await pumpPrices(tester, AddsHub(), size: const Size(320, 568), scale: 1.6);
      await openRaise(tester);
      await percent(tester, '10');
      await options(tester);
      expect(toggle(tester).value, isTrue);
      final list = tester
          .state<ScrollableState>(find.descendant(of: key('raise-scroll'), matching: find.byType(Scrollable)).first)
          .position;
      list.jumpTo(list.maxScrollExtent);
      await tester.pumpAndSettle();
      final room = tester.getRect(key('raise-options-says-room'));
      expect(room.bottom, lessThanOrEqualTo(tester.getRect(key('raise-scroll')).bottom));
      expect(tester.getRect(key('raise-options-says')).bottom, lessThanOrEqualTo(room.bottom));
      expect(room.right, lessThanOrEqualTo(320));
      expect(tester.takeException(), isNull);
    });
  });
}
