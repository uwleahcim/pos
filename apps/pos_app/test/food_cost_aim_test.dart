import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/dishes_report.dart';
import 'package:pos_app/food_cost_aim.dart';
import 'package:pos_app/menu_admin.dart';
import 'package:pos_app/screens/dishes_screen.dart';
import 'package:pos_app/screens/menu_costs.dart';
import 'package:pos_app/screens/menu_editor.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/setting_search.dart';

import 'cost_per_dish_test.dart' show costs;
import 'costs_page_test.dart' as page;
import 'dishes_advice_test.dart' as advice;
import 'dishes_report_test.dart' as sold;
import 'hub.dart';
import 'location_rows.dart';
import 'location_search_test.dart' as location;

/// A food cost to aim for (docs/food-cost-aim.md): the owner types the percent of its price a dish may cost
/// to make, once, for the location. The costs page and a dish's own page then say of each size over it the
/// price that would meet it, and Dishes sold says the same of each dish the hub found over it in the days
/// read. The hub keeps the percent and holds what sold against it; these tests are about the box it is
/// typed in, what the screens say, that they say nothing of it while none is set or the hub is from before
/// it, and that nothing on them moves when a mark comes or goes.

Finder key(String name) => find.byKey(ValueKey(name));

/// What a line says, whether it is plain or has a part marked.
String says(WidgetTester tester, String name) {
  final text = tester.widget<Text>(key(name));
  return text.data ?? text.textSpan!.toPlainText();
}

/// The parts of [text] written in the amber of a mark, one after the other; nothing where none is.
String amber(WidgetTester tester, Finder text) {
  final ink = markedInk(tester.element(text));
  final parts = <String>[];
  tester.widget<Text>(text).textSpan?.visitChildren((span) {
    if (span is TextSpan && span.text != null && span.style?.color == ink) {
      expect(span.style?.fontWeight, FontWeight.w600);
      parts.add(span.text!);
    }
    return true;
  });
  return parts.join();
}

/// What a line of the costs page, or of a dish's own page, has marked.
String marked(WidgetTester tester, String name) => amber(tester, key(name));

/// What a row of Dishes sold has marked: the amber part of the quieter line under it.
String markedIn(WidgetTester tester, String row) => [
  for (final text in find.descendant(of: key(row), matching: find.bySubtype<Text>()).evaluate())
    amber(tester, find.byWidget(text.widget)),
].join();

/// That every word of a line is on the screen: none of its lines is cut off by the room kept for it.
void whole(WidgetTester tester, String name) {
  final words = tester.renderObject<RenderParagraph>(key(name));
  expect(words.getMaxIntrinsicHeight(words.size.width), lessThanOrEqualTo(words.size.height), reason: name);
}

/// The number beside the flag of a category of the costs page; null where its place holds no flag. Fails
/// where the heading keeps no place for one.
String? flag(WidgetTester tester, String category) {
  final place = key('costs-category-over:$category');
  expect(place, findsOneWidget, reason: 'the place of the flag of $category');
  // (a category with none over the aim keeps its flag laid out, drawn with no ink)
  final drawn = tester.widget<Opacity>(find.descendant(of: place, matching: find.byType(Opacity))).opacity > 0;
  final number = tester.widget<Text>(find.descendant(of: place, matching: find.bySubtype<Text>())).data;
  expect(drawn, number != '0', reason: 'a flag is drawn where there is something to count, and only there');
  return drawn ? number : null;
}

/// The small menu of `costs_page_test.dart` with costs that stand on both sides of 30%.
const aimed = <String, String?>{
  'EGGROLL:regular': '2.00', // of 4.95: 40.4%, over; 6.67 would meet 30%
  'WINGS:6pc': '2.98', // of 9.95: 29.9%
  'WINGS:12pc': '5.40', // of 17.95: 30.1%, over; 18.00 would meet it
  'GTC:quart': '4.10', // of 24.95: 16.4%
  'LOBSTER:regular': '18.00', // its price is typed when it is rung: held against nothing
  'TSINGTAO:bottle': '1.25', // of 6.50: 19.2%
  'TSINGTAO:pitcher': '9.00', // of 18.00: 50.0%, over; 30.00 would meet it
};

Map<String, dynamic> size(String price, String? cost) => {'base_price': price, 'cost': cost};

/// What the hub says of a dish or a size over the aim.
Map<String, dynamic> over(String each, String soldEach) => {'over_aim': true, 'aim_each': each, 'sold_each': soldEach};

/// The sorted week of `dishes_advice_test.dart` on a hub where the location aims for 30%: the spring roll,
/// the wings and the platter are over it, and General Tso's is within it while its quart is over.
Map<String, dynamic> aimedWeek({int aim = 30}) {
  final report = advice.sortedWeek();
  final rows = (report['dishes'] as List).cast<Map<String, dynamic>>();
  Map<String, dynamic> named(String item) => rows.firstWhere((row) => row['item'] == item);
  report['aim_percent'] = aim;
  named('SPRING').addAll(over('6.67', '2.50'));
  named('WINGS').addAll(over('21.67', '12.95'));
  named('PLATTER').addAll(over('20.00', '18.95'));
  final sizes = (named('GTC')['sizes'] as List).cast<Map<String, dynamic>>();
  named('GTC')['sizes'] = [
    sizes[0],
    {...sizes[1], ...costs('170.00', 34, '515.30', '345.30', '33.0'), ...over('16.67', '15.16')},
  ];
  return report;
}

Future<sold.Dishes> pumpAimed(WidgetTester tester, {Map<String, dynamic>? week}) =>
    sold.pumpDishes(tester, dishes: {sold.theWeek: week ?? aimedWeek(), '': sold.today()});

String shown(WidgetTester tester) => tester.widget<Text>(key('dishes-shown')).data!;

/// Location settings with the row of the food cost to aim for on the screen.
Future<Terminal> pumpRow(
  WidgetTester tester, {
  Size size = wholeLocation,
  double textScale = 1,
  void Function(Hub hub)? hub,
}) async {
  final t = await location.pumpLocation(
    tester,
    size: size,
    textScale: textScale,
    hub: (h) {
      location.everything(h);
      hub?.call(h);
    },
  );
  await bringUp(tester, 'food-cost-aim');
  return t;
}

String rowSays(WidgetTester tester) => (tester.widget<ListTile>(key('food-cost-aim')).subtitle! as Text).data!;

Future<void> openBox(WidgetTester tester) async {
  await tester.tap(key('food-cost-aim'));
  await tester.pumpAndSettle();
}

Future<void> save(WidgetTester tester) async {
  await tester.tap(key('food-cost-aim-save'));
  await tester.pumpAndSettle();
}

String boxHolds(WidgetTester tester) => tester.widget<TextField>(key('food-cost-aim-box')).controller!.text;

/// What the line under the box says and whether it is in the colour of a mistake.
(String, bool) underBox(WidgetTester tester) {
  final decoration = tester.widget<TextField>(key('food-cost-aim-box')).decoration!;
  return (decoration.errorText ?? decoration.helperText!, decoration.errorText != null);
}

void main() {
  group('what the app reckons', () {
    test('the hub\'s answer, read: a whole percent it would take, or none', () {
      expect(FoodCostAim.fromJson({'aim_percent': 30}).percent, 30);
      expect(FoodCostAim.fromJson({'aim_percent': 30.0}).percent, 30);
      expect(FoodCostAim.fromJson({'aim_percent': 1}).percent, 1);
      expect(FoodCostAim.fromJson({'aim_percent': 99}).percent, 99);
      for (final said in [null, 0, 100, -5, 30.5, '30', true, double.nan, double.infinity]) {
        expect(FoodCostAim.fromJson({'aim_percent': said}).percent, isNull, reason: '$said');
      }
      expect(FoodCostAim.fromJson(const {}).percent, isNull); // a hub that says nothing of it
      expect(const FoodCostAim(30).toJson(), {'aim_percent': 30});
      expect(const FoodCostAim().toJson(), {'aim_percent': null}); // an empty box takes the aim away
      expect(const FoodCostAim(30), const FoodCostAim(30));
      expect(const FoodCostAim(30) == const FoodCostAim(31), isFalse);
      expect(const FoodCostAim().summary, startsWith('None set'));
      expect(const FoodCostAim(28).summary, startsWith('A dish may cost you 28% of its price'));
    });

    test('what is typed in the box: empty is none, a whole number from 1 to 99, nothing else', () {
      expect(aimTyped(''), isNull);
      expect(aimTyped('  '), isNull);
      expect(aimTyped('30'), 30);
      expect(aimTyped(' 30 '), 30);
      expect(aimTyped('1'), 1);
      expect(aimTyped('99'), 99);
      expect(aimTyped('07'), 7);
      for (final text in ['0', '00', '100', '30.5', '-5', 'thirty', '3 0', '30%']) {
        expect(aimTyped(text), same(notAnAim), reason: text);
      }
    });

    test('a size is over where its food cost, as it is shown, is more than the aim', () {
      // 5.09 of 16.95 is 30.03%, shown as 30.0%: nothing that reads 30.0% is over 30
      expect(leavesWords(size('16.95', '5.09')), r'Leaves $11.86 · food cost 30.0%');
      expect(meetsAimWords(size('16.95', '5.09'), 30), '');
      // a cent more reads 30.1%, and the price said is the lowest that does meet it
      expect(leavesWords(size('16.95', '5.10')), r'Leaves $11.85 · food cost 30.1%');
      expect(meetsAimWords(size('16.95', '5.10'), 30), r'$17.00 would meet your 30%');
      expect(meetsAimWords(size('4.95', '2.00'), 30), r'$6.67 would meet your 30%'); // 6.666… goes up
      expect(meetsAimWords(size('4.95', '2.00'), 45), '');
      expect(meetsAimWords(size('4.95', '2.00'), 40), r'$5.00 would meet your 40%');
      // it costs more than it sells for: the price said still meets the aim
      expect(meetsAimWords(size('5.00', '6.00'), 30), r'$20.00 would meet your 30%');
    });

    test('nothing is held against an aim where there is none, no cost, or no price to hold it against', () {
      expect(meetsAimWords(size('4.95', '2.00'), null), '');
      expect(meetsAimWords(size('4.95', null), 30), '');
      expect(meetsAimWords(size('4.95', 'x'), 30), '');
      expect(meetsAimWords(size('4.95', '0.00'), 30), ''); // costs nothing: never over
      expect(meetsAimWords(size('0.00', '2.00'), 30), ''); // sells for nothing: there is no food cost to say
      expect(meetsAimWords(size('0.00', '18.00'), 30, asks: true), ''); // its price is typed when it is rung
      expect(meetsAimWords(size('24.95', '18.00'), 30, asks: true), '');
    });

    test('the room kept for a line is that of the longest it says for a cost up to the price', () {
      expect(longestMeetsWords(1695, 30), r'$00.00 would meet your 00%');
      expect(
        longestLeavesWords(size('16.95', null), 30),
        r'Leaves $00.00 · food cost 000.0% · $00.00 would meet your 00%',
      );
      // every cost from nothing to the price says no more than that
      for (var cost = 0; cost <= 1695; cost++) {
        final one = size('16.95', '${cost ~/ 100}.${(cost % 100).toString().padLeft(2, '0')}');
        final meets = meetsAimWords(one, 30);
        final line = meets.isEmpty ? leavesWords(one) : '${leavesWords(one)} · $meets';
        expect(line.length, lessThanOrEqualTo(longestLeavesWords(one, 30).length), reason: '$cost: $line');
      }
    });

    test('how many sizes are over it: by category, and in the line at the top of the page', () {
      final catalog = MenuCatalog.fromJson(page.costsCatalog(costs: aimed));
      final listed = costCategories(catalog);
      expect([for (final c in listed) (c.code, c.over(30))], [('apps', 2), ('mains', 0), ('drinks', 1)]);
      expect([for (final c in listed) c.over(50)], [0, 0, 0]); // 50.0% is not over 50
      expect([for (final c in listed) c.over(10)], [3, 1, 2]); // the lobster, typed when rung, is in none
      expect(costsLine(listed, const [], const FoodCostAim(30)), 'Cost typed for 7 of 11 sizes · 3 over your 30%');
      expect(costsLine(listed, const [], const FoodCostAim(50)), 'Cost typed for 7 of 11 sizes · 0 over your 50%');
      expect(costsLine(listed), 'Cost typed for 7 of 11 sizes'); // no aim: as it always was
      expect(
        longestCostsLine(listed, const [], const FoodCostAim(30)),
        'Cost typed for 00 of 00 sizes · 00 over your 00%',
      );
      expect(longestCostsLine(listed), 'Cost typed for 00 of 00 sizes');
    });

    test('what the hub says of a dish over the aim, read into names and words', () {
      final report = DishesReport.fromJson(aimedWeek());
      expect(report.aimPercent, 30);
      DishSold named(String item) => report.dishes.firstWhere((dish) => dish.item == item);
      expect((named('SPRING').over!.each, named('SPRING').over!.soldEach), ('6.67', '2.50'));
      expect(named('EGGROLL').over, isNull);
      expect((named('GTC').over, named('GTC').sizes[0].over, named('GTC').sizes[1].over!.each), (null, null, '16.67'));
      expect(
        [
          for (final dish in report.dishes)
            if (dish.anyOver) dish.item,
        ],
        ['GTC', 'WINGS', 'SPRING', 'PLATTER'],
      );
      expect(overAimWords(named('SPRING').over!, 30), r'over your 30%: $6.67 each would meet it (sold at $2.50)');
      expect(
        overAimWords(named('SPRING').over!, 30, percent: 'food cost 80.0%'),
        r'food cost 80.0%, over your 30%: $6.67 each would meet it (sold at $2.50)',
      );
      expect(overAimWords(const OverAim(each: '1234.5'), 28), r'over your 28%: $1,234.50 each would meet it');
      // a hub that says nothing of an aim, or a row that is not over, or one that names no price
      expect(DishesReport.fromJson(advice.sortedWeek()).aimPercent, isNull);
      expect(OverAim.of(const {'over_aim': false, 'aim_each': '6.67'}), isNull);
      expect(OverAim.of(const {'over_aim': true}), isNull);
      expect(OverAim.of(const {}), isNull);
    });

    test('the search of Location settings finds it by what people call it', () {
      for (final typed in ['food cost', 'aim', 'target', 'margin', 'percent', 'food cost to aim for']) {
        final found = findSettings(typed, locationSettings).map((entry) => entry.title);
        expect(found, contains('Food cost to aim for'), reason: typed);
      }
      expect(findSettings('food cost to aim for', locationSettings).first.row, 'food-cost-aim');
    });
  });

  group('the box under Location settings', () {
    testWidgets('none is set until a manager types one; the hub keeps it and the row says it', (tester) async {
      final t = await pumpRow(tester);
      expect(find.text('Food cost to aim for'), findsOneWidget);
      expect(rowSays(tester), startsWith('None set'));
      await openBox(tester);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(boxHolds(tester), '');
      expect(underBox(tester), ('A whole number, 1 to 99. Empty is none', false));
      await tester.enterText(key('food-cost-aim-box'), '30');
      await save(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(t.hub.foodCostSaves, [
        {'aim_percent': 30},
      ]);
      expect(t.hub.foodCostAuth, 'Bearer tok-admin'); // with the manager's session
      expect(rowSays(tester), startsWith('A dish may cost you 30% of its price'));
      expect(find.text('Food cost to aim for: 30%'), findsOneWidget);

      // opened again it holds what was saved; another figure takes its place
      await openBox(tester);
      expect(boxHolds(tester), '30');
      await tester.enterText(key('food-cost-aim-box'), '28');
      await save(tester);
      expect(t.hub.foodCostSaves.last, {'aim_percent': 28});
      expect(rowSays(tester), startsWith('A dish may cost you 28% of its price'));

      // and an empty box takes the aim away
      await openBox(tester);
      await tester.enterText(key('food-cost-aim-box'), '');
      await save(tester);
      expect(t.hub.foodCostSaves.last, {'aim_percent': null});
      expect(rowSays(tester), startsWith('None set'));
      expect(find.text('No food cost to aim for now'), findsOneWidget);
    });

    testWidgets('the row says what the hub keeps when the screen opens', (tester) async {
      await pumpRow(tester, hub: (hub) => hub.foodCost = {'aim_percent': 32});
      expect(rowSays(tester), startsWith('A dish may cost you 32% of its price'));
      await openBox(tester);
      expect(boxHolds(tester), '32');
    });

    testWidgets('the box takes two digits and nothing else; 0 is said and not sent, and nothing moves', (tester) async {
      final t = await pumpRow(tester);
      await openBox(tester);
      await tester.enterText(key('food-cost-aim-box'), 'a3.5x');
      expect(boxHolds(tester), '35');
      await tester.enterText(key('food-cost-aim-box'), '357'); // a third digit is not taken
      expect(boxHolds(tester), '35');
      List<Rect> places() => [
        tester.getRect(key('food-cost-aim-box')),
        tester.getRect(key('food-cost-aim-save')),
        tester.getRect(find.text('Cancel')),
        tester.getRect(find.byType(AlertDialog)),
      ];
      await tester.enterText(key('food-cost-aim-box'), '');
      await tester.pumpAndSettle();
      final before = places();
      await tester.enterText(key('food-cost-aim-box'), '0');
      await save(tester);
      expect(find.byType(AlertDialog), findsOneWidget, reason: 'it stays open');
      expect(underBox(tester), ('A whole number, 1 to 99. Empty is none', true));
      expect(t.hub.foodCostSaves, isEmpty);
      expect(places(), before);
      // typing again takes the colour of a mistake away, and still nothing moves
      await tester.enterText(key('food-cost-aim-box'), '3');
      await tester.pumpAndSettle();
      expect(underBox(tester), ('A whole number, 1 to 99. Empty is none', false));
      expect(places(), before);
      await tester.enterText(key('food-cost-aim-box'), '30');
      await save(tester);
      expect(t.hub.foodCostSaves.single, {'aim_percent': 30});
    });

    testWidgets('Enter saves; Cancel saves nothing', (tester) async {
      final t = await pumpRow(tester);
      await openBox(tester);
      await tester.enterText(key('food-cost-aim-box'), '33');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.foodCostSaves, isEmpty);
      expect(rowSays(tester), startsWith('None set'));
      await openBox(tester);
      expect(boxHolds(tester), '');
      await tester.enterText(key('food-cost-aim-box'), '33');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(t.hub.foodCostSaves.single, {'aim_percent': 33});
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('what the hub does not take, and a hub that does not answer, are said under the box', (tester) async {
      final t = await pumpRow(tester);
      await openBox(tester);
      t.hub.refuseFoodCost = 'the food cost to aim for is 1 to 99 percent';
      await tester.enterText(key('food-cost-aim-box'), '30');
      await save(tester);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(underBox(tester), ('the food cost to aim for is 1 to 99 percent', true));
      t.hub
        ..refuseFoodCost = null
        ..foodCostDown = true;
      await save(tester);
      expect(underBox(tester), ('The hub is not answering: nothing was saved.', true));
      expect(rowSays(tester), startsWith('None set'), reason: 'nothing was saved');
      t.hub.foodCostDown = false;
      await save(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(rowSays(tester), startsWith('A dish may cost you 30% of its price'));
    });

    testWidgets('a hub from before it: the row says so and opens nothing', (tester) async {
      await pumpRow(tester, hub: (hub) => hub.foodCost = null);
      expect(rowSays(tester), 'This hub is older than the food cost to aim for: update it (sudo hubctl update)');
      await openBox(tester);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('the search of the screen goes to it', (tester) async {
      await location.pumpLocation(tester);
      await location.search(tester, 'food cost');
      expect(location.listed(tester).first, 'Food cost to aim for');
      // a row that opens a box: the search opens the box
      await location.pick(tester, 'food-cost-aim');
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(boxHolds(tester), '');
    });

    for (final (name, size, scale) in [
      ('a phone', location.phone, 1.0),
      // (1.3 as the other tests of this screen: at 1.6 a row further down it, of hands-free switching, does not
      // lay out in the wide letters of the tests)
      ('a small phone with large type', location.smallPhone, 1.3),
      ('a tablet', location.tablet, 1.0),
    ]) {
      testWidgets('the row and the box fit $name', (tester) async {
        final t = await pumpRow(tester, size: size, textScale: scale);
        expect(tester.takeException(), isNull);
        await openBox(tester);
        expect(tester.takeException(), isNull);
        await tester.enterText(key('food-cost-aim-box'), '0');
        await save(tester);
        expect(tester.takeException(), isNull);
        await tester.enterText(key('food-cost-aim-box'), '30');
        await tester.ensureVisible(key('food-cost-aim-save'));
        await tester.pumpAndSettle();
        expect(key('food-cost-aim-save').hitTestable(), findsOneWidget);
        await save(tester);
        expect(tester.takeException(), isNull);
        expect(t.hub.foodCostSaves.single, {'aim_percent': 30});
      });
    }
  });

  group('the page of every cost', () {
    testWidgets('with no aim the page is as it was, and keeps no place for a flag', (tester) async {
      final hub = page.CostsHub(costs: aimed);
      await page.pumpCosts(tester, hub);
      expect((hub.aimAsks, hub.aimAuth), (1, 'Bearer tok')); // asked once, with the editor's own session
      expect(says(tester, 'costs-count'), 'Cost typed for 7 of 11 sizes');
      expect(says(tester, 'costs-page-note'), isNot(contains('aim')));
      expect(key('costs-category-over:apps'), findsNothing);
      await page.open(tester, 'apps');
      expect(says(tester, 'costs-leaves/EGGROLL:regular'), r'Leaves $2.95 · food cost 40.4%');
      expect(marked(tester, 'costs-leaves/EGGROLL:regular'), '');
    });

    testWidgets('with an aim, a size over it says the price that would meet it, in amber', (tester) async {
      await page.pumpCosts(tester, page.CostsHub(costs: aimed, aim: 30));
      expect(says(tester, 'costs-count'), 'Cost typed for 7 of 11 sizes · 3 over your 30%');
      expect(says(tester, 'costs-page-note'), contains('You aim for a food cost of 30%'));
      expect(says(tester, 'costs-page-note'), contains('Location settings, Food cost to aim for'));
      // the flag of each category counts its sizes that are over, and a category with none has its place
      expect((flag(tester, 'apps'), flag(tester, 'mains'), flag(tester, 'drinks')), ('2', null, '1'));
      final spoken = find.descendant(of: key('costs-category-over:apps'), matching: find.byType(Semantics)).first;
      expect(tester.widget<Semantics>(spoken).properties.label, '2 over your 30%');

      await page.open(tester, 'apps');
      expect(
        says(tester, 'costs-leaves/EGGROLL:regular'),
        r'Leaves $2.95 · food cost 40.4% · $6.67 would meet your 30%',
      );
      expect(marked(tester, 'costs-leaves/EGGROLL:regular'), r'$6.67 would meet your 30%');
      expect(says(tester, 'costs-leaves/WINGS:6pc'), r'Leaves $6.97 · food cost 29.9%');
      expect(marked(tester, 'costs-leaves/WINGS:6pc'), '');
      expect(says(tester, 'costs-leaves/WINGS:12pc'), r'Leaves $12.55 · food cost 30.1% · $18.00 would meet your 30%');
      await page.open(tester, 'mains');
      // a price typed when the dish is rung is held against nothing
      expect(says(tester, 'costs-leaves/LOBSTER:regular'), leavesOfAPriceTyped);
      expect(marked(tester, 'costs-leaves/LOBSTER:regular'), '');
      await page.open(tester, 'drinks');
      expect(marked(tester, 'costs-leaves/TSINGTAO:pitcher'), r'$30.00 would meet your 30%'); // off sale, still said
      for (final one in ['EGGROLL:regular', 'WINGS:12pc', 'TSINGTAO:pitcher']) {
        whole(tester, 'costs-leaves/$one');
      }
    });

    testWidgets('a cost typed takes a size over the aim or back under it, and the counts follow', (tester) async {
      await page.pumpCosts(tester, page.CostsHub(costs: aimed, aim: 30));
      await page.open(tester, 'mains');
      await page.type(tester, 'GTC:lunch', '3.59'); // of 11.95: 30.04%, which reads 30.0%
      expect(says(tester, 'costs-leaves/GTC:lunch'), r'Leaves $8.36 · food cost 30.0%');
      expect(flag(tester, 'mains'), isNull);
      await page.type(tester, 'GTC:lunch', '3.60');
      expect(says(tester, 'costs-leaves/GTC:lunch'), r'Leaves $8.35 · food cost 30.1% · $12.00 would meet your 30%');
      expect(marked(tester, 'costs-leaves/GTC:lunch'), r'$12.00 would meet your 30%');
      expect(flag(tester, 'mains'), '1');
      expect(says(tester, 'costs-count'), 'Cost typed for 8 of 11 sizes · 4 over your 30%');
      // costing more than it sells for is over it too
      await page.type(tester, 'GTC:lunch', '14');
      expect(
        says(tester, 'costs-leaves/GTC:lunch'),
        r'Costs $2.05 more than its price · food cost 117.2% · $46.67 would meet your 30%',
      );
      // what is no amount says so and is marked no more; the cost kept is still the last good one
      await page.type(tester, 'GTC:lunch', '1.2.3');
      expect(says(tester, 'costs-leaves/GTC:lunch'), notAnAmountWords);
      expect(marked(tester, 'costs-leaves/GTC:lunch'), '');
      await page.type(tester, 'GTC:lunch', '3');
      expect(says(tester, 'costs-leaves/GTC:lunch'), r'Leaves $8.95 · food cost 25.1%');
      expect(flag(tester, 'mains'), isNull);
      await page.type(tester, 'GTC:lunch', '');
      expect(says(tester, 'costs-leaves/GTC:lunch'), '');
      expect(says(tester, 'costs-count'), 'Cost typed for 7 of 11 sizes · 3 over your 30%');
    });

    for (final (name, size, scale) in [
      ('a desk screen', const Size(1400, 1000), 1.0),
      ('a phone', const Size(390, 2200), 1.0),
      ('a small phone with large type', const Size(320, 4200), 1.6),
    ]) {
      testWidgets('nothing moves when a mark comes or goes while a cost is typed, on $name', (tester) async {
        await page.pumpCosts(tester, page.CostsHub(aim: 30), size: size, scale: scale);
        await page.open(tester, 'mains');
        const lines = [
          'costs-row/GTC:lunch',
          'costs/GTC:lunch',
          'costs-row/GTC:pint',
          'costs/GTC:pint',
          'costs-row/GTC:quart',
          'costs-row/LOBSTER:regular',
          'costs-category:mains',
          'costs-category-over:mains',
          'costs-category:drinks',
          'costs-category-over:drinks',
          'costs-category-count:mains',
          'costs-search',
          'costs-missing',
          'costs-back',
        ];
        final where = page.stand(tester, lines);
        expect(says(tester, 'costs-leaves/GTC:lunch'), '');
        expect(flag(tester, 'mains'), isNull);
        for (final text in ['3', '3.5', '3.59', '3.6', '3.60', '9', '11.95', '', '.', '3.6', '2', '11.9']) {
          await tester.enterText(key('costs/GTC:lunch'), text);
          await tester.pumpAndSettle();
          expect(page.stand(tester, lines), where, reason: 'after "$text"');
          if (text != '.') whole(tester, 'costs-leaves/GTC:lunch');
        }
        expect(marked(tester, 'costs-leaves/GTC:lunch'), r'$39.67 would meet your 30%');
        expect(flag(tester, 'mains'), '1');
        // a second and a third size over it: the flag counts on in the place it has
        await tester.enterText(key('costs/GTC:pint'), '13.95');
        await tester.enterText(key('costs/GTC:quart'), '24.95');
        await tester.pumpAndSettle();
        expect(flag(tester, 'mains'), '3');
        expect(page.stand(tester, lines), where);
        whole(tester, 'costs-leaves/GTC:pint');
        whole(tester, 'costs-leaves/GTC:quart');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the aim is read again with the menu: after a save the page holds the new one', (tester) async {
      final hub = page.CostsHub(costs: aimed, aim: 30);
      await page.pumpCosts(tester, hub);
      expect(flag(tester, 'apps'), '2');
      hub.aim = 50; // changed under Location on another device
      await page.open(tester, 'apps');
      await page.type(tester, 'WINGS:6pc', '3');
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(hub.aimAsks, 2);
      expect(says(tester, 'costs-count'), 'Cost typed for 7 of 11 sizes · 0 over your 50%');
      expect(flag(tester, 'apps'), isNull);
      expect(says(tester, 'costs-leaves/EGGROLL:regular'), r'Leaves $2.95 · food cost 40.4%');
    });

    testWidgets('a hub from before it, and one that does not answer about it: the page as it was', (tester) async {
      for (final hub in [
        page.CostsHub(costs: aimed, knowsAim: false),
        page.CostsHub(costs: aimed, aim: 30)..aimDown = true,
      ]) {
        await tester.pumpWidget(const SizedBox());
        await page.pumpCosts(tester, hub);
        expect(says(tester, 'costs-count'), 'Cost typed for 7 of 11 sizes');
        expect(key('costs-category-over:apps'), findsNothing);
        expect(says(tester, 'costs-page-note'), isNot(contains('aim')));
        await page.open(tester, 'apps');
        expect(says(tester, 'costs-leaves/EGGROLL:regular'), r'Leaves $2.95 · food cost 40.4%');
        // and a cost is typed and saved as ever
        await page.type(tester, 'WINGS:6pc', '3');
        await tester.tap(find.text('Save 1'));
        await tester.pumpAndSettle();
        expect(page.costsSent(hub.sent.single), [('WINGS:6pc', '3.00')]);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('a dish\'s own page says it too, and nothing under the line moves', (tester) async {
      await page.pumpCosts(tester, page.CostsHub(costs: aimed, aim: 30), page: false);
      await tester.tap(find.text('Egg Roll (2)'));
      await tester.pumpAndSettle();
      expect(says(tester, 'EGGROLL:regular/leaves'), r'Leaves $2.95 · food cost 40.4% · $6.67 would meet your 30%');
      expect(marked(tester, 'EGGROLL:regular/leaves'), r'$6.67 would meet your 30%');
      final under = tester.getRect(key('costs-note'));
      await tester.enterText(key('EGGROLL:regular/cost'), '1');
      await tester.pumpAndSettle();
      expect(says(tester, 'EGGROLL:regular/leaves'), r'Leaves $3.95 · food cost 20.2%');
      expect(marked(tester, 'EGGROLL:regular/leaves'), '');
      expect(tester.getRect(key('costs-note')), under);
      await tester.enterText(key('EGGROLL:regular/cost'), '4.95');
      await tester.pumpAndSettle();
      expect(marked(tester, 'EGGROLL:regular/leaves'), r'$16.50 would meet your 30%');
      expect(tester.getRect(key('costs-note')), under);
    });

    testWidgets('in the dark the mark is the light amber', (tester) async {
      await page.pumpCosts(tester, page.CostsHub(costs: aimed, aim: 30), dark: true);
      await page.open(tester, 'apps');
      expect(markedInk(tester.element(key('costs-leaves/EGGROLL:regular'))), PosColors.dark.waitingBorder);
      expect(marked(tester, 'costs-leaves/EGGROLL:regular'), r'$6.67 would meet your 30%');
    });
  });

  group('Dishes sold', () {
    testWidgets('with no aim nothing is held against one: the button for the first is all there is of it', (
      tester,
    ) async {
      await sold.pumpDishes(tester, dishes: {sold.theWeek: advice.sortedWeek(), '': sold.today()});
      expect(key('dishes-over-aim'), findsNothing);
      expect(shown(tester), '14 dishes · 3 on the menu sold none');
      expect(sold.row(tester, 'dishes-left').join(' '), isNot(contains('aim')));
      // (the dishes have costs, so the first number can be typed here: docs/food-cost-aim.md, "The
      // restaurant's number from Dishes sold". The note says where, and nothing else of an aim.)
      expect(key('restaurant-aim'), findsOneWidget);
      const first =
          ' Over the list of all the dishes, "Food cost to aim for" is the restaurant\'s number: with a manager\'s '
          'PIN it is typed right here, the first one too.';
      expect(advice.note(tester), contains(first));
      expect(advice.note(tester).replaceAll(first, ''), isNot(contains('aim')));
      await sold.tapKey(tester, 'dishes-advice');
      expect(markedIn(tester, 'dish-row:SPRING'), '');
    });

    testWidgets('the head says the aim and how many dishes are over it', (tester) async {
      await pumpAimed(tester);
      expect(sold.row(tester, 'dishes-left').join(' '), contains('food cost 32.6% (you aim for 30%)'));
      expect(shown(tester), '14 dishes · 3 on the menu sold none · 4 over your 30%');
      expect(tester.widget<FilterChip>(key('dishes-over-aim')).selected, isFalse);
      expect(find.descendant(of: key('dishes-over-aim'), matching: find.text('Over 30%')), findsOneWidget);
      expect(advice.note(tester), contains('over the 30% you aim for (Location settings, Food cost to aim for)'));
      // by how many and by the money, a list about what sold, no dish says it
      expect(markedIn(tester, 'dish-row:SPRING'), '');
      await sold.tapKey(tester, 'dishes-by:money');
      expect(markedIn(tester, 'dish-row:SPRING'), '');
    });

    testWidgets('Push or fix marks each dish over it with the price that would meet it', (tester) async {
      await pumpAimed(tester);
      await sold.tapKey(tester, 'dishes-advice');
      expect(
        sold.row(tester, 'dish-row:SPRING').last,
        r'Appetizers · leaves $0.50 each (its category averages $4.16) · often means 34 or more · '
        r'food cost 80.0%, over your 30%: $6.67 each would meet it (sold at $2.50)',
      );
      expect(
        markedIn(tester, 'dish-row:SPRING'),
        r'food cost 80.0%, over your 30%: $6.67 each would meet it (sold at $2.50)',
      );
      expect(
        markedIn(tester, 'dish-row:WINGS'),
        r'food cost 50.2%, over your 30%: $21.67 each would meet it (sold at $12.95)',
      );
      expect(
        markedIn(tester, 'dish-row:PLATTER'),
        r'food cost 31.7%, over your 30%: $20.00 each would meet it (sold at $18.95)',
      );
      // within it, no cost typed, sold none: nothing is said
      for (final id in ['EGGROLL', 'TSINGTAO', 'GTC', 'RANGOON', 'DRAFT', 'MARKET']) {
        expect(markedIn(tester, 'dish-row:$id'), '', reason: id);
      }
      // a dish within it whose quart is over: the size says it where the dish is opened
      await sold.tapKey(tester, 'dish-row:GTC');
      expect(
        markedIn(tester, 'dish-size:GTC:Quart'),
        r'food cost 33.0%, over your 30%: $16.67 each would meet it (sold at $15.16)',
      );
      expect(markedIn(tester, 'dish-size:GTC:Pint'), '');
    });

    testWidgets('After cost says it after the food cost, which it does not say twice', (tester) async {
      await pumpAimed(tester);
      await sold.tapKey(tester, 'dishes-by:left');
      expect(
        sold.row(tester, 'dish-row:SPRING').last,
        startsWith(
          r'Appetizers · sold for $75.00 · cost $60.00 · food cost 80.0% · '
          r'over your 30%: $6.67 each would meet it (sold at $2.50)',
        ),
      );
      expect(markedIn(tester, 'dish-row:SPRING'), r'over your 30%: $6.67 each would meet it (sold at $2.50)');
      await sold.tapKey(tester, 'dish-row:GTC');
      expect(
        sold.row(tester, 'dish-size:GTC:Quart')[1], // (under its name; its figures come after)
        startsWith(
          r'sold for $515.30 · cost $170.00 · food cost 33.0% · '
          r'over your 30%: $16.67 each would meet it (sold at $15.16)',
        ),
      );
    });

    testWidgets('"Over 30%" holds the list to the dishes over it, each saying why, in any order', (tester) async {
      await pumpAimed(tester);
      await sold.tapKey(tester, 'dishes-over-aim');
      expect(tester.widget<FilterChip>(key('dishes-over-aim')).selected, isTrue);
      expect(sold.listed(tester), ["General Tso's Chicken", 'Chicken wings', 'Spring roll', 'Pu pu platter']);
      expect(shown(tester), '4 dishes');
      expect(
        markedIn(tester, 'dish-row:SPRING'),
        r'food cost 80.0%, over your 30%: $6.67 each would meet it (sold at $2.50)',
      );
      // the dish that is in the list for its quart says so on the quart
      expect(markedIn(tester, 'dish-row:GTC'), '');
      await sold.tapKey(tester, 'dish-row:GTC');
      expect(markedIn(tester, 'dish-size:GTC:Quart'), contains(r'$16.67 each would meet it'));

      // with a category, a name, the worst first and the four groups
      await sold.tapKey(tester, 'dishes-worst');
      expect(sold.listed(tester), ['Pu pu platter', 'Spring roll', 'Chicken wings', "General Tso's Chicken"]);
      await sold.tapKey(tester, 'dishes-advice');
      expect(advice.laidOut(tester), [
        'KEEP',
        'Chicken wings',
        'PROMOTE',
        'Pu pu platter',
        'RETHINK',
        'Spring roll',
        'NONE',
        "General Tso's Chicken",
      ]);
      await tester.enterText(key('dishes-find'), 'roll');
      await tester.pumpAndSettle();
      expect(sold.listed(tester), ['Spring roll']);
      expect(shown(tester), '1 dish');
      await tester.enterText(key('dishes-find'), 'egg');
      await tester.pumpAndSettle();
      expect(shown(tester), 'No dish by that name.');

      // turned off, the whole list is back
      await tester.enterText(key('dishes-find'), '');
      await tester.pumpAndSettle();
      await sold.tapKey(tester, 'dishes-over-aim');
      expect(shown(tester), '14 dishes · 3 on the menu sold none · 4 over your 30%');
    });

    testWidgets('days with no dish over it say so; days the hub says no aim for drop the button', (tester) async {
      final none = advice.sortedWeek()..['aim_percent'] = 30;
      final d = await sold.pumpDishes(tester, dishes: {sold.theWeek: none, '': sold.today()});
      expect(shown(tester), '14 dishes · 3 on the menu sold none'); // none over: nothing is said of it
      await sold.tapKey(tester, 'dishes-over-aim');
      expect(shown(tester), 'No dish here is over your 30% in these days.');
      expect(sold.listed(tester), isEmpty);
      // the aim was taken away under Location: read again, there is no button and the list is whole
      d.t.hub.dishes = {sold.theWeek: advice.sortedWeek(), '': sold.today()};
      await sold.tapKey(tester, 'dishes-refresh');
      expect(key('dishes-over-aim'), findsNothing);
      expect(shown(tester), '14 dishes · 3 on the menu sold none');
    });

    testWidgets('on a small phone, at large type and in the dark, long names and big figures fit', (tester) async {
      final big = aimedWeek(aim: 99);
      big['dishes'] = [
        for (var i = 0; i < 30; i++)
          {
            ...sold.dish(
              'D$i',
              'Chef\'s seasonal speciality number $i with three delights',
              'sides',
              123456 - i,
              '1234567.89',
              120000,
              '1200000.00',
              sizes: [
                {
                  ...sold.sold('Small for the table', 100000, '1000000.00', 90000, '900000.00'),
                  ...costs('234567.89', 100000, '1000000.00', '765432.11', '99.9'),
                  ...over('123456.78', '123456.77'),
                },
              ],
            ),
            ...costs('1234567.00', 123456 - i, '1234567.89', '0.89', '99.9'),
            ...advice.put('rethink', '12345.67', often: false, much: false),
            ...over('123456.78', '123456.77'),
          },
      ];
      for (final (size, scale, dark) in [
        (const Size(320, 568), 1.0, false),
        (const Size(320, 568), 1.6, false),
        (const Size(390, 844), 1.6, true),
        (const Size(1024, 768), 1.0, false),
      ]) {
        final t = await terminal(tester);
        t.hub.dishes = {sold.theWeek: big};
        tester.view.physicalSize = size;
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? ThemeData.dark() : null,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: DishesScreen(api: t.api, token: 'tok-admin', now: () => sold.at(21)),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final chip in ['dishes-over-aim', 'dishes-advice', 'dishes-by:left']) {
          await sold.tapKey(tester, chip);
          expect(tester.takeException(), isNull, reason: '$chip at $size, $scale');
        }
        await tester.scrollUntilVisible(key('dish-row:D0'), 100, scrollable: find.byType(Scrollable).first);
        await tester.ensureVisible(key('dish-row:D0')); // (built is not yet on the screen: its top is brought up)
        await tester.pumpAndSettle();
        expect(markedIn(tester, 'dish-row:D0'), contains('over your 99%'));
        await tester.tapAt(tester.getTopLeft(key('dish-row:D0')) + const Offset(60, 12));
        await tester.pumpAndSettle();
        expect(key('dish-more:D0'), findsOneWidget);
        for (var i = 0; i < 10; i++) {
          await tester.drag(key('dishes-list'), const Offset(0, -500));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      }
    });
  });
}
