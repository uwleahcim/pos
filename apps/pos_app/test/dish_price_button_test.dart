import 'dart:async';
import 'dart:convert';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/screens/aim_from_sold.dart';
import 'package:pos_app/screens/dish_price_dialog.dart';
import 'package:pos_app/screens/dish_sizes_box.dart';
import 'package:pos_app/screens/menu_costs.dart' show CostRow, notAnAmount;
import 'package:pos_app/settings.dart';

import 'dish_aim_button_test.dart' as dish;
import 'dish_apart_test.dart' as apart;
import 'dish_cost_button_test.dart' as cost;
import 'dishes_report_test.dart' as sold;
import 'food_cost_weeks_test.dart' as weeks;
import 'hub.dart';
import 'menu_editor_test.dart' show row;
import 'powers_test.dart' show typePin;
import 'restaurant_aim_button_test.dart' show nothingKept;

/// A dish's price from Dishes sold (docs/dishes-sold.md, "A dish's price from Dishes sold"): a dish the menu
/// shows opens to a button, "Price", that types what one of it sells for right there, behind a manager's
/// PIN, a line for each size the menu has of it. It is the box of the dish's cost (`dish_cost_button_test.dart`
/// holds how that reads the menu, keeps its room and asks for the PIN) holding another amount of the same
/// sizes. These tests are about what is the price's own: the button, what the lines say as a price is
/// typed, what is a price and what is not, what is sent, and that it goes the same way as the cost where
/// the two are one piece of code.

Finder key(String name) => find.byKey(ValueKey(name));

/// Dishes sold on the week and the menu of `dish_cost_button_test.dart`: the restaurant aims for 30%, the
/// wings for their own 45%.
final pumpPrices = cost.pumpCosts;

/// Opens a dish where it is closed, and taps the button for what it sells for.
Future<void> priceOf(WidgetTester tester, String id) async {
  if (key('dish-price:$id').evaluate().isEmpty) await weeks.openDish(tester, id, weeks: false);
  await sold.tapKey(tester, 'dish-price:$id');
}

TextField boxOf(WidgetTester tester, String size) => tester.widget<TextField>(key('dish-price-box/$size'));

/// What the box of a size holds.
String holds(WidgetTester tester, String size) => boxOf(tester, size).controller!.text;

/// What the line beside the box of a size says: what the price leaves, or that the box holds no price.
String leaves(WidgetTester tester, String size) => cost.wordsOf(tester, 'dish-price-leaves/$size');

/// That the line beside the box of [size] says all it has to say: none of its lines is cut off by the room
/// kept for it. Not asked where a word is wider than the line, as the test font's are at large type on the
/// smallest phone (every letter of it is as wide as it is tall): a word is broken in the middle then, and
/// how many lines that comes to says nothing of a device's letters.
void whole(WidgetTester tester, String size) {
  final words = tester.renderObject<RenderParagraph>(key('dish-price-leaves/$size'));
  if (words.getMinIntrinsicWidth(double.infinity) > words.size.width) return;
  expect(words.getMaxIntrinsicHeight(words.size.width), lessThanOrEqualTo(words.size.height), reason: size);
}

/// What the line under the boxes says, and whether in the colour of a mistake.
(String, bool) said(WidgetTester tester) {
  final text = tester.widget<Text>(key('dish-price-said'));
  final context = tester.element(key('dish-price-said'));
  return (text.data ?? '', text.style?.color == Theme.of(context).colorScheme.error);
}

Future<void> type(WidgetTester tester, String size, String text) async {
  await tester.enterText(key('dish-price-box/$size'), text);
  await tester.pump();
}

Future<void> save(WidgetTester tester) async {
  await tester.tap(key('dish-price-save'));
  await tester.pumpAndSettle();
}

Future<void> cancel(WidgetTester tester) async {
  await tester.tap(find.text('Cancel'));
  await tester.pumpAndSettle();
}

bool canSave(WidgetTester tester) => tester.widget<FilledButton>(key('dish-price-save')).onPressed != null;

/// What the bar at the foot of the screen says once a price is kept; null where there is none.
String? saved(WidgetTester tester) => key('dish-price-saved').evaluate().isEmpty
    ? null
    : tester.widget<Text>(find.descendant(of: key('dish-price-saved'), matching: find.bySubtype<Text>())).data;

/// Where the box of a size and the buttons stand, and how big the whole box is: what must not move while
/// somebody types, whatever the lines beside the boxes and under them come to say.
(Rect, Rect, Size) stands(WidgetTester tester, String size) => (
  tester.getRect(key('dish-price-box/$size')),
  tester.getRect(key('dish-price-save')),
  tester.getSize(find.byType(AlertDialog)),
);

/// The sizes a save put, each with the price and the cost it was sent with.
List<(String, String?, String?)> put(Map<String, dynamic> sent) => [
  for (final change in (sent['changes'] as List).cast<Map<String, dynamic>>())
    (
      (change['data'] as Map)['id'] as String,
      (change['data'] as Map)['base_price'] as String?,
      (change['data'] as Map)['cost'] as String?,
    ),
];

const about =
    'What one of it sells for, in dollars and cents. A new price counts for what is rung from then on: what is '
    'rung already keeps its price.';

const says = 'The menu on your website and a printed menu are not changed from here.';

void main() {
  group('the words', () {
    test('of the bar: a dish of one size says its price, one of several how many of them have another', () {
      expect(priceKeptWords('Egg roll', (sizes: 1, changed: 1, only: '3.75')), r'Egg roll is $3.75 now');
      expect(
        priceKeptWords('Lo mein', (sizes: 2, changed: 2, only: null)),
        'Lo mein: a new price for each of its 2 sizes',
      );
      expect(
        priceKeptWords('Lo mein', (sizes: 3, changed: 1, only: null)),
        'Lo mein: a new price for 1 of its 3 sizes',
      );
    });

    test('what a price leaves is said as beside a cost; a price under the cost by how much, and no more', () {
      Map<String, dynamic> at(String price, String? cost) => {'id': 'x', 'base_price': price, 'cost': cost};
      expect(priceLeavesWords(at('15.95', '5.00')), r'Leaves $10.95 · food cost 31.3%');
      expect(priceLeavesWords(at('5.00', '5.00')), r'Leaves $0.00 · food cost 100.0%');
      // (its food cost would be 125.0%, 500.0% at a price of 1.00: no such number is said)
      expect(priceLeavesWords(at('4.00', '5.00')), r'Costs $1.00 more than its price');
      expect(priceLeavesWords(at('1.00', '5.00')), r'Costs $4.00 more than its price');
      expect(priceLeavesWords(at('0.00', '5.00')), r'Costs $5.00 more than its price');
      expect(priceLeavesWords(at('0.00', '0.00')), r'Leaves $0.00');
    });

    test('the room of a line is that of all it can come to say, reckoned from the cost and never the price', () {
      // a price over the number, a price under the cost, no cost: every digit as wide as the widest
      expect(longestPriceWords(500, 30), [
        r'Leaves $00.00 · food cost 000.0% · $00.00 would meet your 00%',
        r'Costs $00.00 more than its price · $00.00 would meet your 00%',
        DishPriceDialog.noCost,
      ]);
      // no amount counts as shorter than 10.00, so a size with no cost, one not read yet and one that costs
      // cents are given the same room
      expect(longestPriceWords(null, 30), longestPriceWords(500, 30));
      expect(longestPriceWords(45, 30), longestPriceWords(500, 30));
      // a dish that costs hundreds asks hundreds more: its lines are longer
      expect(longestPriceWords(12000, 30), [
        r'Leaves $000.00 · food cost 000.0% · $000.00 would meet your 00%',
        r'Costs $000.00 more than its price · $000.00 would meet your 00%',
        DishPriceDialog.noCost,
      ]);
      // held to nothing, no line says what would meet it
      expect(longestPriceWords(500, null), [
        r'Leaves $00.00 · food cost 000.0%',
        r'Costs $00.00 more than its price',
        DishPriceDialog.noCost,
      ]);
    });

    test('what is typed is a price in dollars and cents, or it is none: an empty box too', () {
      expect(priceTyped('15'), '15.00');
      expect(priceTyped('15.5'), '15.50');
      expect(priceTyped('.5'), '0.50');
      expect(priceTyped('0'), '0.00');
      expect(priceTyped(' 12.95 '), '12.95');
      for (final none in ['', '  ', '.', '1.2.3', '12.955', '-1', 'abc']) {
        expect(identical(priceTyped(none), notAnAmount), isTrue, reason: '"$none"');
      }
    });
  });

  group('the button', () {
    testWidgets('stands after Cost to make under a dish the menu shows, with a cost or without', (tester) async {
      await pumpPrices(tester);
      for (final id in ['EGGROLL', 'DRAGON']) {
        await weeks.openDish(tester, id, weeks: false);
        final before = tester.getRect(key('dish-cost:$id')), price = tester.getRect(key('dish-price:$id'));
        // (beside it where there is room, under it where there is not)
        expect(price.top == before.top ? price.left >= before.right - 0.01 : price.top >= before.bottom, isTrue);
        expect(
          tester.widget<Text>(find.descendant(of: key('dish-price:$id'), matching: find.bySubtype<Text>())).data,
          'Price',
          reason: id,
        );
      }
      expect(weeks.said(tester, 'dishes-note'), contains(cost.noted));
      await stop(tester);
    });

    testWidgets('is not there for a dish the menu shows no more', (tester) async {
      final week = apart.apartWeek();
      (week['dishes'] as List).cast<Map<String, dynamic>>().firstWhere((row) => row['item'] == 'MAITAI')['on_menu'] =
          false;
      await pumpPrices(tester, of: week);
      await weeks.openDish(tester, 'MAITAI', weeks: false);
      expect(key('dish-weeks:MAITAI'), findsOneWidget);
      expect(key('dish-price:MAITAI'), findsNothing);
      await stop(tester);
    });

    testWidgets('is there before any cost is typed and before anything is aimed for', (tester) async {
      await pumpPrices(tester, of: sold.week(), before: (hub) => hub.foodCost = nothingKept());
      await weeks.openDish(tester, 'EGGROLL', weeks: false);
      expect(key('dish-aim:EGGROLL'), findsNothing);
      expect(key('dish-price:EGGROLL'), findsOneWidget);
      await stop(tester);
    });
  });

  group('a manager\'s session', () {
    testWidgets('opens the box at once, with no PIN: the dish, a line for its size, and its price', (tester) async {
      final d = await pumpPrices(tester);
      await priceOf(tester, 'EGGROLL');
      expect(find.text('Manager PIN'), findsNothing);
      expect(d.t.hub.pins, isEmpty);
      // the menu was read once, with the screen's own session
      expect(d.t.hub.adminMenuAuths, ['Bearer tok-admin']);
      expect((tester.widget<AlertDialog>(find.byType(AlertDialog)).title! as Text).data, 'Price');
      expect((weeks.said(tester, 'dish-price-name'), weeks.said(tester, 'dish-price-about')), ('Egg roll', about));
      // the price the menu has is in the line and in the box, which is typed in at once
      expect(find.text(r'Regular · $3.50'), findsOneWidget);
      expect(holds(tester, 'EGGROLL:regular'), '3.50');
      expect(boxOf(tester, 'EGGROLL:regular').autofocus, isTrue);
      expect(boxOf(tester, 'EGGROLL:regular').decoration!.hintText, 'Price');
      // (and what stands in it is selected, so that a price typed takes its place)
      expect(boxOf(tester, 'EGGROLL:regular').selectAllOnFocus, isTrue);
      expect(
        boxOf(tester, 'EGGROLL:regular').controller!.selection,
        const TextSelection(baseOffset: 0, extentOffset: 4),
      );
      expect(leaves(tester, 'EGGROLL:regular'), r'Leaves $3.00 · food cost 14.3%');
      expect(said(tester), (says, false));
      expect(canSave(tester), isTrue);
      // none of the cost's own box is here
      expect(key('dish-cost-name'), findsNothing);
      await stop(tester);
    });

    testWidgets('tapped twice while the hub says which prices wait, it opens one box', (tester) async {
      final d = await pumpPrices(tester);
      await weeks.openDish(tester, 'EGGROLL', weeks: false);
      final waits = d.t.hub.pricesAheadHeld = Completer<void>();
      for (var tap = 0; tap < 2; tap++) {
        await tester.tap(key('dish-price:EGGROLL'));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(DishPriceDialog), findsNothing);
      waits.complete();
      await tester.pumpAndSettle();
      expect(find.byType(DishPriceDialog, skipOffstage: false), findsOneWidget);
      await cancel(tester);
      expect(find.byType(DishPriceDialog, skipOffstage: false), findsNothing);
      await stop(tester);
    });

    testWidgets('as a price is typed the line says what it would leave, and the menu\'s price stays beside it', (
      tester,
    ) async {
      await pumpPrices(tester);
      // the quart costs 5.00 and goes by the restaurant's 30%
      await priceOf(tester, 'GTC');
      expect(leaves(tester, 'GTC:quart'), r'Leaves $10.95 · food cost 31.3% · $16.67 would meet your 30%');
      await type(tester, 'GTC:quart', '10');
      expect(leaves(tester, 'GTC:quart'), r'Leaves $5.00 · food cost 50.0% · $16.67 would meet your 30%');
      // the price that was said to meet it does
      await type(tester, 'GTC:quart', '16.67');
      expect(leaves(tester, 'GTC:quart'), r'Leaves $11.67 · food cost 30.0%');
      await type(tester, 'GTC:quart', '18');
      expect(leaves(tester, 'GTC:quart'), r'Leaves $13.00 · food cost 27.8%');
      // under what it costs, and for nothing
      await type(tester, 'GTC:quart', '4');
      expect(leaves(tester, 'GTC:quart'), r'Costs $1.00 more than its price · $16.67 would meet your 30%');
      // (as every price is for a keystroke on its way: "1" of "17.00")
      await type(tester, 'GTC:quart', '1');
      expect(leaves(tester, 'GTC:quart'), r'Costs $4.00 more than its price · $16.67 would meet your 30%');
      await type(tester, 'GTC:quart', '0');
      expect(leaves(tester, 'GTC:quart'), r'Costs $5.00 more than its price');
      // what the menu has is still said, whatever stands in the box
      expect(find.text(r'Quart · $15.95'), findsOneWidget);
      await cancel(tester);
      // the wings by their own 45%
      await priceOf(tester, 'WINGS');
      expect(leaves(tester, 'WINGS:regular'), r'Leaves $6.45 · food cost 50.2% · $14.45 would meet your 45%');
      await type(tester, 'WINGS:regular', '14.45');
      expect(leaves(tester, 'WINGS:regular'), r'Leaves $7.95 · food cost 45.0%');
      await stop(tester);
    });

    testWidgets('a dish with no number of its own is held to its category\'s, before the restaurant\'s', (
      tester,
    ) async {
      // the chef's specials aim for 35% of their own, the restaurant for 30%; the quart costs 5.00
      final week = apart.apartWeek();
      apart.of(week, 'chefs').addAll({'aim_percent': 35, 'aim_own': 35});
      await pumpPrices(tester, of: week);
      await priceOf(tester, 'GTC');
      // (31.3% is over the restaurant's 30 and within the category's 35: nothing is said to meet)
      expect(leaves(tester, 'GTC:quart'), r'Leaves $10.95 · food cost 31.3%');
      await type(tester, 'GTC:quart', '14');
      expect(leaves(tester, 'GTC:quart'), r'Leaves $9.00 · food cost 35.7% · $14.29 would meet your 35%');
      await cancel(tester);
      // a dish with a number of its own goes by that, whatever its category's: the wings by their 45%
      apart.of(week, 'sides').addAll({'aim_percent': 35, 'aim_own': 35});
      await priceOf(tester, 'WINGS');
      expect(leaves(tester, 'WINGS:regular'), r'Leaves $6.45 · food cost 50.2% · $14.45 would meet your 45%');
      await stop(tester);
    });

    testWidgets('a size with no cost says so, whatever price is typed', (tester) async {
      await pumpPrices(tester);
      await priceOf(tester, 'DRAGON');
      expect(holds(tester, 'DRAGON:regular'), '15.95');
      expect(leaves(tester, 'DRAGON:regular'), DishPriceDialog.noCost);
      await type(tester, 'DRAGON:regular', '17');
      expect(leaves(tester, 'DRAGON:regular'), DishPriceDialog.noCost);
      await stop(tester);
    });

    testWidgets('a price under what a size costs is said whole, where its words take a line more than any other', (
      tester,
    ) async {
      // (on a phone this wide the sentence of a price under the cost breaks into a line more than the longest
      // of the others: the tray costs 140.00, and the price that would meet 30% is 466.67)
      await pumpPrices(
        tester,
        size: const Size(402, 874),
        before: (hub) =>
            cost.sizesOf(hub.adminMenu!).add(cost.size('GTC', 'tray', 'Party tray', '450.00', cost: '140.00', sort: 2)),
      );
      await priceOf(tester, 'GTC');
      await type(tester, 'GTC:tray', '450.00');
      await tester.pumpAndSettle();
      final before = stands(tester, 'GTC:tray');
      for (final (price, said) in [
        ('1', r'Costs $139.00 more than its price · $466.67 would meet your 30%'),
        ('140', r'Leaves $0.00 · food cost 100.0% · $466.67 would meet your 30%'),
        ('400', r'Leaves $260.00 · food cost 35.0% · $466.67 would meet your 30%'),
        ('466.67', r'Leaves $326.67 · food cost 30.0%'),
        ('4..', notAPriceWords),
      ]) {
        await type(tester, 'GTC:tray', price);
        expect(leaves(tester, 'GTC:tray'), said);
        whole(tester, 'GTC:tray');
        expect(stands(tester, 'GTC:tray'), before, reason: price);
      }
      // each line has the room of every sentence, from the cost of its size: the row says them to its line
      final row = tester.widget<CostRow>(key('dish-price-row/GTC:tray'));
      expect([row.longest, ...row.alsoLong], longestPriceWords(14000, 30));
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('a dish with sizes has a line for each the menu has, in the menu\'s order', (tester) async {
      await pumpPrices(
        tester,
        // (a size nobody bought this week, and off sale: the report does not know it, the menu does)
        before: (hub) => cost
            .sizesOf(hub.adminMenu!)
            .add(cost.size('GTC', 'tray', 'Party tray', '45.00', cost: '14.00', sort: 2, active: false)),
      );
      await priceOf(tester, 'GTC');
      expect(weeks.said(tester, 'dish-price-name'), "General Tso's Chicken");
      final lines = [
        for (final id in ['GTC:pint', 'GTC:quart', 'GTC:tray']) tester.getRect(key('dish-price-box/$id')).top,
      ];
      expect(lines[0] < lines[1] && lines[1] < lines[2], isTrue);
      expect(find.text(r'Pint · $13.95'), findsOneWidget);
      expect(find.text(r'Quart · $15.95'), findsOneWidget);
      expect(find.text(r'Party tray (off sale) · $45.00'), findsOneWidget);
      expect(
        (holds(tester, 'GTC:pint'), holds(tester, 'GTC:quart'), holds(tester, 'GTC:tray')),
        ('13.95', '15.95', '45.00'),
      );
      expect((boxOf(tester, 'GTC:pint').autofocus, boxOf(tester, 'GTC:quart').autofocus), (true, false));
      // the first is selected as the box opens, and Enter goes on to the next, which is selected in its turn
      TextSelection picked(String id) => boxOf(tester, id).controller!.selection;
      expect(picked('GTC:pint'), const TextSelection(baseOffset: 0, extentOffset: 5));
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(picked('GTC:quart'), const TextSelection(baseOffset: 0, extentOffset: 5));
      await stop(tester);
    });

    testWidgets('Save sends the one size as the menu editor would, its cost as it was, and the days are read again', (
      tester,
    ) async {
      final d = await pumpPrices(tester);
      await priceOf(tester, 'EGGROLL');
      await type(tester, 'EGGROLL:regular', '3.75');
      await save(tester);
      // the size as the menu has it, with its price and nothing else changed, from the revision that was read
      expect(d.t.hub.menuSaves, [
        {
          'changes': [
            {
              'kind': 'variant',
              'op': 'put',
              'data': {
                'id': 'EGGROLL:regular',
                'item': 'EGGROLL',
                'code': 'regular',
                'names': {'en': 'Regular'},
                'base_price': '3.75',
                'cost': '0.50',
                'sort': 0,
                'active': true,
              },
            },
          ],
          'revision': 7,
          'dry_run': false,
        },
      ]);
      expect(d.t.hub.menuSaveAuths, ['Bearer tok-admin']);
      expect(key('dish-price-box/EGGROLL:regular'), findsNothing);
      expect(saved(tester), r'Egg roll is $3.75 now');
      expect(d.t.hub.dishesAsks, [sold.theWeek, sold.theWeek]);
      // neither the menu was read a second time, nor any number to aim for touched
      expect(d.t.hub.adminMenuAsks, 1);
      expect(d.t.hub.foodCostSaveAuths, isEmpty);
      expect(d.t.hub.dishFoodCostAuths, isEmpty);
      // and the box opens again with the price that was kept, in its line too
      await priceOf(tester, 'EGGROLL');
      expect(find.text(r'Regular · $3.75'), findsOneWidget);
      expect(holds(tester, 'EGGROLL:regular'), '3.75');
      await stop(tester);
    });

    testWidgets('of a dish with sizes only the sizes typed in are sent, and a price is kept in dollars and cents', (
      tester,
    ) async {
      final d = await pumpPrices(tester);
      await priceOf(tester, 'GTC');
      await type(tester, 'GTC:quart', '17');
      await save(tester);
      expect(put(d.t.hub.menuSaves.single), [('GTC:quart', '17.00', '5.00')]);
      expect(saved(tester), "General Tso's Chicken: a new price for 1 of its 2 sizes");
      await priceOf(tester, 'GTC');
      expect((holds(tester, 'GTC:pint'), holds(tester, 'GTC:quart')), ('13.95', '17.00'));
      await type(tester, 'GTC:pint', '14.5');
      await type(tester, 'GTC:quart', '.5');
      await save(tester);
      expect(put(d.t.hub.menuSaves.last), [('GTC:pint', '14.50', null), ('GTC:quart', '0.50', '5.00')]);
      expect(d.t.hub.menuSaves.last['revision'], 8);
      expect(saved(tester), "General Tso's Chicken: a new price for each of its 2 sizes");
      await stop(tester);
    });

    testWidgets('Save with nothing typed, or with the price typed back, closes the box and sends nothing', (
      tester,
    ) async {
      final d = await pumpPrices(tester);
      await priceOf(tester, 'EGGROLL');
      await save(tester);
      expect(key('dish-price-box/EGGROLL:regular'), findsNothing);
      await priceOf(tester, 'EGGROLL');
      await type(tester, 'EGGROLL:regular', '9');
      await type(tester, 'EGGROLL:regular', '3.5');
      await save(tester);
      expect(key('dish-price-box/EGGROLL:regular'), findsNothing);
      expect(d.t.hub.menuSaveAuths, isEmpty);
      expect((saved(tester), d.t.hub.dishesAsks.length), (null, 1));
      await stop(tester);
    });

    testWidgets('Cancel sends nothing, and the box opens again as the menu has it', (tester) async {
      final d = await pumpPrices(tester);
      await priceOf(tester, 'EGGROLL');
      await type(tester, 'EGGROLL:regular', '9.00');
      await cancel(tester);
      expect(d.t.hub.menuSaveAuths, isEmpty);
      expect((saved(tester), d.t.hub.dishesAsks.length), (null, 1));
      await priceOf(tester, 'EGGROLL');
      expect(holds(tester, 'EGGROLL:regular'), '3.50');
      await stop(tester);
    });

    testWidgets('the box takes digits and a dot and nothing else', (tester) async {
      await pumpPrices(tester);
      await priceOf(tester, 'DRAGON');
      await type(tester, 'DRAGON:regular', r'a16.2x5$');
      expect(holds(tester, 'DRAGON:regular'), '16.25');
      await stop(tester);
    });

    testWidgets('what is no price is not sent, an empty box either: the line says so, and nothing moves', (
      tester,
    ) async {
      final d = await pumpPrices(tester);
      await priceOf(tester, 'GTC');
      final before = stands(tester, 'GTC:quart');
      for (final none in ['', '14.9.5']) {
        await type(tester, 'GTC:pint', none);
        // the line beside the box says it as it is typed
        expect(leaves(tester, 'GTC:pint'), notAPriceWords, reason: '"$none"');
        expect(said(tester), (says, false));
        expect(stands(tester, 'GTC:quart'), before);
        await save(tester);
        expect(said(tester), (DishPriceDialog.noPrice, true));
        expect(d.t.hub.menuSaveAuths, isEmpty);
        expect(key('dish-price-box/GTC:pint'), findsOneWidget);
        expect(stands(tester, 'GTC:quart'), before);
        // typed right, the line under the boxes says what it said before, in the same room
        await type(tester, 'GTC:pint', '14.95');
        expect(said(tester), (says, false));
        expect(leaves(tester, 'GTC:pint'), DishPriceDialog.noCost);
        expect(stands(tester, 'GTC:quart'), before);
      }
      await save(tester);
      expect(put(d.t.hub.menuSaves.single), [('GTC:pint', '14.95', null)]);
      await stop(tester);
    });

    testWidgets('a mistake the hub finds in the menu is said under the boxes, and with no hub nothing is saved', (
      tester,
    ) async {
      final d = await pumpPrices(tester, before: (hub) => hub.refuseMenuSave = 'Lunch has no dishes.');
      await priceOf(tester, 'DRAGON');
      await type(tester, 'DRAGON:regular', '17.00');
      await save(tester);
      expect(said(tester), ('Not saved. The menu has a mistake: Lunch has no dishes.', true));
      expect(d.t.hub.menuSaves, isEmpty);
      d.t.hub
        ..refuseMenuSave = null
        ..menuSaveDown = true;
      await save(tester);
      expect(said(tester), ('The hub is not answering: nothing was saved.', true));
      expect(holds(tester, 'DRAGON:regular'), '17.00');
      expect((saved(tester), d.t.hub.dishesAsks.length), (null, 1));
      d.t.hub.menuSaveDown = false;
      await save(tester);
      expect(put(d.t.hub.menuSaves.single), [('DRAGON:regular', '17.00', null)]);
      expect(saved(tester), r'Dragon roll is $17.00 now');
      await stop(tester);
    });

    testWidgets('somebody saved the menu meanwhile: it is read again with what was typed, and Save keeps it', (
      tester,
    ) async {
      final d = await pumpPrices(tester);
      await priceOf(tester, 'GTC');
      await type(tester, 'GTC:pint', '14.50');
      final before = stands(tester, 'GTC:quart');
      // in the menu editor somebody prices the quart anew and saves, while the box is open
      final theirs = cost.menu(revision: 8);
      cost.sizesOf(theirs).firstWhere((row) => row['id'] == 'GTC:quart')['base_price'] = '16.95';
      d.t.hub.adminMenu = theirs;
      await save(tester);
      // nothing was kept, and the box says why: their quart, in its line too, and the pint as it was typed here
      expect(d.t.hub.menuSaves, isEmpty);
      expect(d.t.hub.adminMenuAsks, 2);
      expect(said(tester), (DishSizesBox.stale, true));
      expect((holds(tester, 'GTC:pint'), holds(tester, 'GTC:quart')), ('14.50', '16.95'));
      expect(find.text(r'Pint · $13.95'), findsOneWidget);
      expect(find.text(r'Quart · $16.95'), findsOneWidget);
      expect(stands(tester, 'GTC:quart'), before);
      expect(saved(tester), isNull);
      await save(tester);
      // the pint alone, from the menu as it is now: their quart is not sent back as it was read first
      expect(put(d.t.hub.menuSaves.single), [('GTC:pint', '14.50', null)]);
      expect(d.t.hub.menuSaves.single['revision'], 8);
      expect(cost.sizesOf(d.t.hub.adminMenu!).firstWhere((row) => row['id'] == 'GTC:quart')['base_price'], '16.95');
      expect(saved(tester), "General Tso's Chicken: a new price for 1 of its 2 sizes");
      await stop(tester);
    });

    testWidgets('an answer that was lost: Save again finds the price kept, and the box closes as after any save', (
      tester,
    ) async {
      final d = await pumpPrices(tester);
      await priceOf(tester, 'DRAGON');
      await type(tester, 'DRAGON:regular', '17.00');
      d.t.hub.deaf = true;
      await save(tester);
      expect(said(tester), (
        'The hub took too long to answer. It may be done all the same: try again to be sure.',
        true,
      ));
      expect(holds(tester, 'DRAGON:regular'), '17.00');
      d.t.hub.deaf = false;
      await save(tester);
      // (sent from the menu as the box read it, and that is one save older than the menu is now: this one)
      expect((d.t.hub.menuSaves.length, d.t.hub.menuSaveAuths.length), (1, 2));
      expect(saved(tester), r'Dragon roll is $17.00 now');
      // of a dish of two sizes it says how many were changed, though the menu read again has nothing to change
      await priceOf(tester, 'GTC');
      await type(tester, 'GTC:quart', '17');
      d.t.hub.deaf = true;
      await save(tester);
      d.t.hub.deaf = false;
      await save(tester);
      expect((d.t.hub.menuSaves.length, d.t.hub.menuSaveAuths.length), (2, 4));
      expect(saved(tester), "General Tso's Chicken: a new price for 1 of its 2 sizes");
      await stop(tester);
    });

    // The room of the lines is kept while the menu is read, as many as the dish sold in, so its name over
    // them and the buttons under them are where they were once the lines are there.
    for (final (name, id, size, scale) in [
      ('a dish of one size', 'DRAGON', const Size(1100, 3600), 1.0),
      ('a dish that aims for its own number', 'WINGS', const Size(1100, 3600), 1.0),
      ('a dish of two sizes on a phone', 'GTC', const Size(390, 844), 1.0),
      ('a dish of two sizes on a small phone', 'GTC', const Size(320, 568), 1.0),
      // (as wide as the sentence of a price under the cost takes a line more than any other: its room is
      // kept while the menu is read too)
      ('a dish of two sizes on a wider phone', 'GTC', const Size(402, 874), 1.0),
      ('a dish of two sizes on a tablet at larger type', 'GTC', const Size(1180, 820), 1.3),
    ]) {
      testWidgets('$name: the box says it reads the menu, and stands as it stood once it is read', (tester) async {
        final d = await pumpPrices(tester, size: size, scale: scale);
        final waits = d.t.hub.adminMenuHeld = Completer<void>();
        await weeks.openDish(tester, id, weeks: false);
        await tester.ensureVisible(key('dish-price:$id'));
        await tester.pump();
        await tester.tap(key('dish-price:$id'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        // (the first of the two that say "Price": the other is what an empty box says it is for)
        final title = find.descendant(of: find.byType(AlertDialog), matching: find.text(DishPriceDialog.title)).first;
        List<Rect> stood() => [
          tester.getRect(title),
          tester.getRect(key('dish-price-name')),
          tester.getRect(key('dish-price-save')),
        ];
        expect(find.descendant(of: key('dish-price-reading'), matching: find.text('Reading the menu')), findsOneWidget);
        expect((said(tester), canSave(tester)), (('', false), false));
        // (nothing of the room that is kept is typed in, tapped or read out)
        expect(find.byType(TextField).hitTestable(), findsNothing);
        final before = stood();
        d.t.hub.adminMenuHeld = null;
        waits.complete();
        await tester.pumpAndSettle();
        expect(key('dish-price-reading'), findsNothing);
        expect(find.byType(TextField).hitTestable(), findsWidgets);
        expect(stood(), before);
        expect((said(tester), canSave(tester)), ((says, false), true));
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }

    testWidgets('a menu that is not read says why, and Try again reads it', (tester) async {
      final d = await pumpPrices(tester, before: (hub) => hub.adminMenuDown = true);
      await priceOf(tester, 'DRAGON');
      expect(cost.notReadWords(tester), 'The menu could not be read. The hub is not answering.');
      expect(key('dish-price-box/DRAGON:regular'), findsNothing);
      expect(canSave(tester), isFalse);
      d.t.hub.adminMenuDown = false;
      await cost.askAgain(tester);
      expect(key('dish-price-trouble'), findsNothing);
      expect(holds(tester, 'DRAGON:regular'), '15.95');
      await stop(tester);
    });

    testWidgets('a dish the menu has no more says so and has no box', (tester) async {
      final d = await pumpPrices(
        tester,
        before: (hub) => (hub.adminMenu!['catalog'] as Map)['item'] = [cost.item('EGGROLL', 'Egg roll', 'sides')],
      );
      await priceOf(tester, 'DRAGON');
      expect(weeks.said(tester, 'dish-price-trouble'), DishSizesBox.gone);
      expect(find.text('Try again'), findsNothing);
      expect(canSave(tester), isFalse);
      await cancel(tester);
      expect(d.t.hub.menuSaveAuths, isEmpty);
      await stop(tester);
    });

    testWidgets('a dish whose price is typed when it is rung says so and has no box', (tester) async {
      final d = await pumpPrices(tester);
      await priceOf(tester, 'OPEN');
      expect(weeks.said(tester, 'dish-price-trouble'), DishPriceDialog.typedWhenRung);
      expect(key('dish-price-box/OPEN:regular'), findsNothing);
      expect(find.text('Try again'), findsNothing);
      expect(canSave(tester), isFalse);
      await cancel(tester);
      expect(d.t.hub.menuSaveAuths, isEmpty);
      await stop(tester);
    });

    testWidgets('a hub from before it kept costs takes a price all the same', (tester) async {
      final d = await pumpPrices(
        tester,
        before: (hub) {
          for (final size in cost.sizesOf(hub.adminMenu!)) {
            size.remove('cost');
          }
        },
      );
      await priceOf(tester, 'DRAGON');
      expect(key('dish-price-trouble'), findsNothing);
      await type(tester, 'DRAGON:regular', '17');
      await save(tester);
      // (and the size goes back without a cost, as it came)
      expect((d.t.hub.menuSaves.single['changes'] as List).single['data'], isNot(contains('cost')));
      expect(saved(tester), r'Dragon roll is $17.00 now');
      await stop(tester);
    });

    testWidgets('a price of its own on one menu is said beside the size, and is left as it is', (tester) async {
      final d = await pumpPrices(
        tester,
        before: (hub) {
          final catalog = hub.adminMenu!['catalog'] as Map;
          catalog['menu'] = [
            row('food', {
              'code': 'food',
              'names': {'en': 'Food'},
            }),
            row('lunch', {
              'code': 'lunch',
              'names': {'en': 'Lunch'},
            }),
            row('late', {
              'code': 'late',
              'names': {'en': 'Late night'},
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
        },
      );
      await priceOf(tester, 'GTC');
      // (each menu that rings the size at a price of its own is named, and no other)
      expect(find.text(r'Pint · $13.95 ($9.95 on Lunch, $11.95 on Late night stay)'), findsOneWidget);
      expect(find.text(r'Quart · $15.95 ($14.00 on Late night stays)'), findsOneWidget);
      await type(tester, 'GTC:pint', '14.95');
      // what the menu has, and what stays, are still said while another price stands in the box
      expect(find.text(r'Pint · $13.95 ($9.95 on Lunch, $11.95 on Late night stay)'), findsOneWidget);
      await save(tester);
      // the size alone is sent: nothing of where it is on the menus
      expect([for (final change in d.t.hub.menuSaves.single['changes'] as List) (change as Map)['kind']], ['variant']);
      expect(put(d.t.hub.menuSaves.single), [('GTC:pint', '14.95', null)]);
      await stop(tester);
    });

    testWidgets('the list stands where it stood, the dish still open', (tester) async {
      await pumpPrices(tester);
      await weeks.openDish(tester, 'EGGROLL', weeks: false);
      final before = (tester.getRect(key('dish-row:EGGROLL')), tester.getRect(key('dish-price:EGGROLL')));
      await priceOf(tester, 'EGGROLL');
      await type(tester, 'EGGROLL:regular', '3.75');
      await save(tester);
      expect(saved(tester), r'Egg roll is $3.75 now');
      expect((tester.getRect(key('dish-row:EGGROLL')), tester.getRect(key('dish-price:EGGROLL'))), before);
      await stop(tester);
    });
  });

  group('somebody else\'s session', () {
    testWidgets('is asked for a manager\'s PIN first, and that session reads the menu and carries the price', (
      tester,
    ) async {
      final d = await pumpPrices(tester, edits: false, token: 'tok-s1');
      await priceOf(tester, 'DRAGON');
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(key('dish-price-name'), findsNothing);
      expect(d.t.hub.adminMenuAsks, 0); // nothing of the menu is read before the PIN
      await typePin(tester, '1111'); // Amy, a server
      expect(find.text('Only a manager can change what a dish sells for'), findsOneWidget);
      expect(key('dish-price-name'), findsNothing);
      expect(d.t.hub.adminMenuAsks, 0);
      await typePin(tester, '9999');
      expect(d.t.hub.pins, ['1111', '9999']);
      expect(d.t.hub.sessionsFor, ['settings', 'settings']);
      expect(find.text('Manager PIN'), findsNothing);
      expect(weeks.said(tester, 'dish-price-name'), 'Dragon roll');
      expect(d.t.hub.adminMenuAuths, ['Bearer tok-admin']);
      await type(tester, 'DRAGON:regular', '17.00');
      await save(tester);
      // the manager's session carried the price; the days are read again with the screen's own
      expect(d.t.hub.menuSaveAuths, ['Bearer tok-admin']);
      expect(put(d.t.hub.menuSaves.single), [('DRAGON:regular', '17.00', null)]);
      expect(d.t.hub.dishesAsks, [sold.theWeek, sold.theWeek]);
      expect(d.t.hub.dishesAuth, 'Bearer tok-s1');
      expect(saved(tester), r'Dragon roll is $17.00 now');
      await stop(tester);
    });

    testWidgets('one PIN serves the price, the cost and the numbers to aim for while Dishes sold stays open', (
      tester,
    ) async {
      final d = await pumpPrices(tester, edits: false, token: 'tok-s1');
      await priceOf(tester, 'DRAGON');
      await typePin(tester, '9999');
      await cancel(tester);
      await cost.costOf(tester, 'DRAGON');
      expect(find.text('Manager PIN'), findsNothing);
      expect(key('dish-cost-box/DRAGON:regular'), findsOneWidget);
      await cancel(tester);
      await dish.ownOf(tester, 'EGGROLL');
      expect(find.text('Manager PIN'), findsNothing);
      expect(key('dish-aim-box'), findsOneWidget);
      await cancel(tester);
      // and a PIN typed for the cost serves the price of another dish
      await priceOf(tester, 'EGGROLL');
      expect(find.text('Manager PIN'), findsNothing);
      expect(holds(tester, 'EGGROLL:regular'), '3.50');
      expect(d.t.hub.pins, ['9999']);
      await stop(tester);
    });

    testWidgets('the PIN box put away opens nothing and reads nothing, and the button asks again', (tester) async {
      final d = await pumpPrices(tester, edits: false, token: 'tok-s1');
      await priceOf(tester, 'DRAGON');
      await cancel(tester);
      expect(find.text('Manager PIN'), findsNothing);
      expect(key('dish-price-name'), findsNothing);
      expect(d.t.hub.pins, isEmpty);
      expect(d.t.hub.adminMenuAsks, 0);
      expect(d.t.hub.menuSaveAuths, isEmpty);
      expect(d.t.hub.dishesAsks, hasLength(1));
      await priceOf(tester, 'DRAGON');
      expect(find.text('Manager PIN'), findsOneWidget);
      await stop(tester);
    });
  });

  group('a session whose hour is over', () {
    testWidgets('the screen\'s own, found out as the menu is read: the PIN is asked, then the box comes', (
      tester,
    ) async {
      final d = await pumpPrices(tester, token: 'tok-old');
      await priceOf(tester, 'DRAGON');
      expect(d.t.hub.adminMenuAuths, ['Bearer tok-old']);
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(key('dish-price-name'), findsNothing);
      await typePin(tester, '9999');
      expect(weeks.said(tester, 'dish-price-name'), 'Dragon roll');
      expect(d.t.hub.adminMenuAuths, ['Bearer tok-old', 'Bearer tok-admin']);
      await type(tester, 'DRAGON:regular', '17.00');
      await save(tester);
      expect(d.t.hub.menuSaveAuths, ['Bearer tok-admin']);
      expect(saved(tester), r'Dragon roll is $17.00 now');
      await stop(tester);
    });

    testWidgets('one that runs out with the box open: the PIN is asked, and the box comes again as it was typed', (
      tester,
    ) async {
      final d = await pumpPrices(tester, edits: false, token: 'tok-s1');
      await priceOf(tester, 'GTC');
      await typePin(tester, '9999');
      d.t.hub.expiredTokens.add('tok-admin'); // its hour runs out with the box open
      await type(tester, 'GTC:pint', '14.50');
      await save(tester);
      // nothing was kept: the hub wants a manager's PIN
      expect(d.t.hub.menuSaves, isEmpty);
      expect(saved(tester), isNull);
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(key('dish-price-name'), findsNothing);
      d.t.hub.expiredTokens.clear();
      await typePin(tester, '9999');
      // the box again, for the same dish: the pint as it was typed, beside the price the menu has
      expect(weeks.said(tester, 'dish-price-name'), "General Tso's Chicken");
      expect((holds(tester, 'GTC:pint'), holds(tester, 'GTC:quart')), ('14.50', '15.95'));
      expect(find.text(r'Pint · $13.95'), findsOneWidget);
      await save(tester);
      expect(d.t.hub.pins, ['9999', '9999']);
      expect(put(d.t.hub.menuSaves.single), [('GTC:pint', '14.50', null)]);
      expect(saved(tester), "General Tso's Chicken: a new price for 1 of its 2 sizes");
      await stop(tester);
    });
  });

  group('the box by itself, at a hub that answers as it likes', () {
    http.Response answer(Object body, [int status = 200]) =>
        http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

    for (final (whose, status, word) in [
      ('a session whose hour is over', 401, 'sign_in'),
      ("a session that is no manager's", 403, 'not_allowed'),
    ]) {
      testWidgets('a save the hub turns away as $whose closes the box with what was typed, for the PIN', (
        tester,
      ) async {
        final api = PosApi(
          Settings(device: 'mac1', endpoints: ['http://hub:8000']),
          client: MockClient(
            (request) async => request.url.path == '/admin/menu'
                ? answer(cost.menu())
                : answer({
                    'detail': {'error': word, 'message': 'sign in with a manager PIN'},
                  }, status),
          ),
        );
        Object? closed;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () async => closed = await showDialog<Object>(
                  context: context,
                  builder: (_) => DishPriceDialog(api: api, token: 'tok', dish: 'GTC', name: "General Tso's Chicken"),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        await type(tester, 'GTC:quart', '17');
        await save(tester);
        expect(key('dish-price-name'), findsNothing);
        // what was typed, and nothing of a size that was left as it was
        expect(closed, isA<DishPriceNoManager>());
        expect((closed! as DishPriceNoManager).prices, {'GTC:quart': '17.00'});
      });
    }

    testWidgets('a save the hub turns away in words of its own: those words, and the box stays', (tester) async {
      final api = PosApi(
        Settings(device: 'mac1', endpoints: ['http://hub:8000']),
        client: MockClient(
          (request) async => request.url.path == '/admin/menu'
              ? answer(cost.menu())
              : answer({
                  'detail': {'error': 'bad_change', 'message': 'variant DRAGON:regular: base_price is too large'},
                }, 422),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DishPriceDialog(api: api, token: 'tok', dish: 'DRAGON', name: 'Dragon roll'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await type(tester, 'DRAGON:regular', '17.00');
      await save(tester);
      expect(said(tester), ('Not saved: variant DRAGON:regular: base_price is too large', true));
      expect(holds(tester, 'DRAGON:regular'), '17.00');
      expect(canSave(tester), isTrue);
    });
  });

  group('on every screen', () {
    for (final (name, size, scale, dark) in [
      ('a small phone', const Size(320, 568), 1.0, false),
      ('a small phone at large type, dark', const Size(320, 568), 1.6, true),
      ('a phone', const Size(390, 844), 1.0, false),
      ('a tablet on its side, dark', const Size(1180, 820), 1.3, true),
    ]) {
      testWidgets('$name: the four buttons and the box fit, and nothing moves under the boxes', (tester) async {
        final d = await pumpPrices(tester, edits: false, token: 'tok-s1', size: size, scale: scale, dark: dark);
        await weeks.openDish(tester, 'GTC', weeks: false);
        await tester.ensureVisible(key('dish-price:GTC'));
        await tester.pump();
        final buttons = [
          for (final part in ['dish-weeks:GTC', 'dish-aim:GTC', 'dish-cost:GTC', 'dish-price:GTC'])
            tester.getRect(key(part)),
        ];
        // side by side where there is room, one under the other where there is not: none is cut, none overlaps
        for (final (index, button) in buttons.indexed) {
          expect((button.left >= 0, button.right <= size.width), (true, true), reason: '$index');
          if (index == 0) continue;
          final last = buttons[index - 1];
          expect(button.top == last.top ? button.left >= last.right : button.top >= last.bottom, isTrue);
        }
        await priceOf(tester, 'GTC');
        await typePin(tester, '9999');
        // The buttons of the box are on the screen, and at type of the usual size its name and boxes are too:
        // at large type on the small phone the lines are longer than the screen and scroll under the title.
        final screen = Offset.zero & size;
        for (final part in [
          if (scale == 1.0) ...['dish-price-name', 'dish-price-box/GTC:pint', 'dish-price-box/GTC:quart'],
          'dish-price-save',
        ]) {
          final at = tester.getRect(key(part));
          expect(screen.contains(at.topLeft) && screen.contains(at.bottomRight), isTrue, reason: part);
        }
        // (the second box is typed in: where the lines are longer than the screen it is brought into view first)
        await type(tester, 'GTC:quart', '15.95');
        await tester.pumpAndSettle();
        final before = stands(tester, 'GTC:pint');
        // every line says all it has to say, however narrow the screen and large the type
        expect(leaves(tester, 'GTC:pint'), DishPriceDialog.noCost);
        expect(leaves(tester, 'GTC:quart'), r'Leaves $10.95 · food cost 31.3% · $16.67 would meet your 30%');
        whole(tester, 'GTC:pint');
        whole(tester, 'GTC:quart');
        await type(tester, 'GTC:quart', '1..7');
        expect(leaves(tester, 'GTC:quart'), notAPriceWords);
        whole(tester, 'GTC:quart');
        expect(stands(tester, 'GTC:pint'), before);
        await tester.ensureVisible(key('dish-price-save'));
        await save(tester);
        expect(said(tester), (DishPriceDialog.noPrice, true));
        expect(stands(tester, 'GTC:pint'), before);
        // a longer price than the menu had, and one under what the size costs: the lines say more, in the same room
        await type(tester, 'GTC:quart', '117.00');
        expect(leaves(tester, 'GTC:quart'), r'Leaves $112.00 · food cost 4.3%');
        whole(tester, 'GTC:quart');
        expect(stands(tester, 'GTC:pint'), before);
        // (the sentence of a price under the cost breaks into more lines than any other where the box is
        // narrow: it has its room too)
        for (final (price, costs) in [('4.00', '1.00'), ('1', '4.00'), ('.01', '4.99')]) {
          await type(tester, 'GTC:quart', price);
          expect(
            leaves(tester, 'GTC:quart'),
            'Costs \$$costs more than its price · \$16.67 would meet your 30%',
            reason: price,
          );
          whole(tester, 'GTC:quart');
          expect(stands(tester, 'GTC:pint'), before, reason: price);
        }
        await type(tester, 'GTC:quart', '5');
        expect(leaves(tester, 'GTC:quart'), r'Leaves $0.00 · food cost 100.0% · $16.67 would meet your 30%');
        whole(tester, 'GTC:quart');
        expect(stands(tester, 'GTC:pint'), before);
        await type(tester, 'GTC:quart', '17.00');
        expect(leaves(tester, 'GTC:quart'), r'Leaves $12.00 · food cost 29.4%');
        whole(tester, 'GTC:quart');
        expect(stands(tester, 'GTC:pint'), before);
        await save(tester);
        expect(put(d.t.hub.menuSaves.single), [('GTC:quart', '17.00', '5.00')]);
        expect(saved(tester), "General Tso's Chicken: a new price for 1 of its 2 sizes");
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }
  });
}
