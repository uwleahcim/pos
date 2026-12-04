import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/dishes_report.dart';
import 'package:pos_app/screens/dishes_screen.dart';

import 'cost_per_dish_test.dart' show costedDishes, costs;
import 'dishes_report_test.dart';
import 'hub.dart';

/// Which dishes to push or fix (docs/dishes-sold.md, "Push or fix"): the hub holds each dish the menu shows
/// against the other dishes of its category, by how often it sold and what one of it leaves, and puts it in
/// one of four groups. The hub does every sum and every sorting; these tests are about the screen putting
/// the list under the four headings where that is asked for, saying what the hub said of each dish, and
/// offering none of it where the hub sorted nothing.

/// A dish the hub put in one of the four.
Map<String, dynamic> put(String advice, String leftEach, {required bool often, required bool much}) => {
  'advice': advice,
  'often': often,
  'much': much,
  'left_each': leftEach,
};

/// A dish the menu shows that the hub put in none, and why.
Map<String, dynamic> none(String why) => {'advice_why': why};

/// A week on a hub that sorts dishes. Appetizers: four dishes with a cost, one in each group, and the crab
/// rangoon with none typed; a dish sells often there from 34 and leaves much from 4.16. Beer: the Tsingtao
/// kept and the draft, which sold none, to promote by its menu price. The other categories have nothing to
/// hold a dish against, and say why.
Map<String, dynamic> sortedWeek() => {
  'span': {
    'first': '2026-11-09',
    'last': '2026-11-15',
    'running': false,
    'count': 499,
    'amount': '4759.15',
    ...costs('893.20', 348, '2740.90', '1847.70', '32.6'),
  },
  'before': {'first': '2026-11-02', 'last': '2026-11-08', 'running': false, 'count': 480, 'amount': '4500.00'},
  'dishes': [
    {
      ...dish('EGGROLL', 'Egg roll', 'sides', 100, '350.00', 120, '420.00'),
      ...costs('50.00', 100, '350.00', '300.00', '14.3'),
      ...put('raise_price', '3.00', often: true, much: false),
    },
    {
      ...dish('TSINGTAO', 'Tsingtao', 'beer', 96, '624.00', 96, '624.00'),
      ...costs('120.00', 96, '624.00', '504.00', '19.2'),
      ...put('keep', '5.25', often: true, much: true),
    },
    {
      ...dish(
        'GTC',
        "General Tso's Chicken",
        'chefs',
        86,
        '1240.70',
        74,
        '1050.00',
        sizes: [sold('Pint', 52, '725.40', 48, '669.60'), sold('Quart', 34, '515.30', 26, '380.40')],
      ),
      ...costs('213.20', 52, '725.40', '512.20', '29.4'),
      ...none('nothing_beside'),
    },
    {...dish('DRAGON', 'Dragon roll', 'rolls', 61, '972.95', 0, '0.00'), ...none('no_cost')},
    {
      ...dish('WINGS', 'Chicken wings', 'sides', 60, '777.00', 50, '647.50'),
      ...costs('390.00', 60, '777.00', '387.00', '50.2'),
      ...put('keep', '6.45', often: true, much: true),
    },
    {...dish('RANGOON', 'Crab rangoon', 'sides', 40, '278.00', 44, '305.80'), ...none('no_cost')},
    {
      ...dish('SPRING', 'Spring roll', 'sides', 30, '75.00', 20, '50.00'),
      ...costs('60.00', 30, '75.00', '15.00', '80.0'),
      ...put('rethink', '0.50', often: false, much: false),
    },
    {...dish('C5', 'Combination Plate', 'chefs', 12, '184.00', 9, '130.50'), ...none('no_cost')},
    {
      ...dish('PLATTER', 'Pu pu platter', 'sides', 10, '189.50', 12, '227.40'),
      ...costs('60.00', 10, '189.50', '129.50', '31.7'),
      ...put('promote', '12.95', often: false, much: true),
    },
    {
      ...dish(
        'OPEN',
        'Open Food',
        'chefs',
        4,
        '68.00',
        2,
        '30.00',
        typed: [
          {'name': 'Lobster ginger scallion', 'count': 4, 'amount': '68.00'},
        ],
      ),
      ...none('typed'),
    },
    {...dish('DRAFT', 'Draft beer', 'beer', 0, '0.00', 0, '0.00'), ...put('promote', '6.00', often: false, much: true)},
    {...dish('MARKET', 'Market fish', 'chefs', 0, '0.00', 0, '0.00'), ...none('no_price')},
    {...dish('MAITAI', 'Mai Tai', 'cocktails', 0, '0.00', 3, '36.00'), ...none('nothing_beside')},
    dish(null, 'Scallion pancake', '', 0, '0.00', 12, '71.40', onMenu: false),
  ],
  'categories': [
    {
      ...category('dinner', 'Dinner', 'sides', 'Appetizers', 5, 240, '1669.50'),
      'often_from': 34,
      'left_each_from': '4.16',
    },
    category('dinner', 'Dinner', 'chefs', "Chef's Specials", 4, 102, '1492.70'),
    category('dinner', 'Dinner', 'rolls', 'Rolls', 1, 61, '972.95'),
    {...category('drinks', 'Drinks', 'beer', 'Beer', 2, 96, '624.00'), 'often_from': 34, 'left_each_from': '5.25'},
    category('drinks', 'Drinks', 'cocktails', 'Cocktails', 1, 0, '0.00'),
    category('', '', '', 'Off the menu now', 1, 0, '0.00'),
  ],
  'max_days': 92,
  'now_ms': ms(21),
};

Future<Dishes> pumpSorted(WidgetTester tester, {Size size = const Size(1100, 3600)}) =>
    pumpDishes(tester, size: size, dishes: {theWeek: sortedWeek(), '': today()});

/// The headings and the dishes of the list, top to bottom: a heading as its key's word in capitals.
List<String> laidOut(WidgetTester tester) => [
  for (final element in find.byWidgetPredicate((w) => w.key is ValueKey<String>).evaluate())
    if ((element.widget.key! as ValueKey<String>).value case final String key)
      if (key.startsWith('dishes-group:'))
        key.substring('dishes-group:'.length).toUpperCase()
      else if (key.startsWith('dish-row:'))
        row(tester, key)[1],
];

/// What stands under the list.
String note(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('dishes-note'))).data!;

bool chipOn(WidgetTester tester) => tester.widget<FilterChip>(find.byKey(const ValueKey('dishes-advice'))).selected;

void main() {
  group('what the list reads', () {
    test('a dish\'s group, what one of it leaves, and the two lines of its category', () {
      final report = DishesReport.fromJson(sortedWeek());
      DishSold named(String id) => report.dishes.firstWhere((dish) => dish.id == id);
      final wings = named('WINGS');
      expect((wings.advice, wings.often, wings.much, wings.leftEach), (DishAdvice.keep, true, true, '6.45'));
      expect(named('EGGROLL').advice, DishAdvice.raisePrice);
      expect(named('PLATTER').advice, DishAdvice.promote);
      final spring = named('SPRING');
      expect((spring.advice, spring.often, spring.much, spring.leftEach), (DishAdvice.rethink, false, false, '0.50'));
      final sides = report.categoryOf(wings)!;
      expect((sides.name, sides.oftenFrom, sides.leftEachFrom), ('Appetizers', 34, '4.16'));
      expect(report.categoryOf(named('TSINGTAO'))!.leftEachFrom, '5.25');
      expect(report.sorts, isTrue);
    });

    test('a dish in none says why, and a dish the menu no longer has says nothing', () {
      final report = DishesReport.fromJson(sortedWeek());
      DishSold named(String name) => report.dishes.firstWhere((dish) => dish.name == name);
      final rangoon = named('Crab rangoon');
      expect(
        (rangoon.advice, rangoon.adviceWhy, rangoon.often, rangoon.much, rangoon.leftEach),
        (null, 'no_cost', false, false, null),
      );
      expect(named("General Tso's Chicken").adviceWhy, 'nothing_beside');
      expect(named('Open Food').adviceWhy, 'typed');
      expect(named('Market fish').adviceWhy, 'no_price');
      expect((named('Scallion pancake').advice, named('Scallion pancake').adviceWhy), (null, ''));
      // a category none of whose dishes was sorted has no line to hold a dish against
      final chefs = report.categoryOf(named('Open Food'))!;
      expect((chefs.oftenFrom, chefs.leftEachFrom), (null, null));
      expect(notSortedWords('no_cost'), 'no cost typed');
      expect(notSortedWords('a reason of a newer hub'), '');
    });

    test('a hub that sorts no dish: no dish has a group, with costs typed or without', () {
      for (final plain in [week(), costedDishes(), today()]) {
        final report = DishesReport.fromJson(plain);
        expect(report.sorts, isFalse);
        expect(report.dishes.every((dish) => dish.advice == null && dish.adviceWhy.isEmpty), isTrue);
        expect(report.categories.every((one) => one.oftenFrom == null && one.leftEachFrom == null), isTrue);
      }
      // a word this app does not know is no group, not a guess at one
      expect(DishAdvice.of('star'), isNull);
      expect(DishAdvice.of(null), isNull);
      expect([for (final advice in DishAdvice.values) DishAdvice.of(advice.word)], DishAdvice.values);
    });

    test('under the four headings in their order, the dishes in none after them, no heading with no dish', () {
      final report = DishesReport.fromJson(sortedWeek());
      final groups = groupedDishes(sortedDishes(report.dishes, DishSort.most));
      expect([for (final group in groups) group.id], ['keep', 'raise_price', 'promote', 'rethink', 'none']);
      expect(
        [for (final group in groups) group.heading],
        ['Keep', 'Raise the price', 'Promote', 'Rethink', 'Not sorted'],
      );
      expect([for (final dish in groups.first.dishes) dish.name], ['Tsingtao', 'Chicken wings']);
      expect([for (final dish in groups[2].dishes) dish.name], ['Pu pu platter', 'Draft beer']);
      expect(groups.last.dishes, hasLength(8));
      // each dish is under one heading and no dish is lost
      expect(groups.fold<int>(0, (sum, group) => sum + group.dishes.length), report.dishes.length);
      final rolls = groupedDishes(dishesNamed(report.dishes, 'roll'));
      expect([for (final group in rolls) group.id], ['raise_price', 'rethink', 'none']);
      expect(groupedDishes(const []), isEmpty);
    });
  });

  group('Dishes sold', () {
    testWidgets('Push or fix is offered only where the hub sorted a dish', (tester) async {
      await pumpDishes(tester); // no cost typed
      expect(find.byKey(const ValueKey('dishes-advice')), findsNothing);
      expect(note(tester), isNot(contains('Push or fix')));
      await pumpDishes(tester, dishes: {theWeek: costedDishes()}); // costs typed, on a hub that sorts nothing
      expect(find.byKey(const ValueKey('dishes-advice')), findsNothing);
      expect(note(tester), isNot(contains('Push or fix')));
      await pumpSorted(tester);
      expect(find.byKey(const ValueKey('dishes-advice')), findsOneWidget);
      expect(chipOn(tester), isFalse);
      // until it is asked for the list is the one it always was
      expect(laidOut(tester).take(3), ['Egg roll', 'Tsingtao', "General Tso's Chicken"]);
      expect(row(tester, 'dish-row:EGGROLL'), [
        '1',
        'Egg roll',
        '100×',
        r'$350.00',
        'Appetizers · 120 before · down 16.7%',
      ]);
      expect(note(tester), contains('against the other dishes of its own category'));
      expect(note(tester), contains('A dish that sold none goes by its menu price and the cost typed for it.'));
    });

    testWidgets('it puts the list under four headings, each saying how many dishes and what it means', (tester) async {
      await pumpSorted(tester);
      await tapKey(tester, 'dishes-advice');
      expect(chipOn(tester), isTrue);
      expect(laidOut(tester), [
        'KEEP',
        'Tsingtao',
        'Chicken wings',
        'RAISE_PRICE',
        'Egg roll',
        'PROMOTE',
        'Pu pu platter',
        'Draft beer',
        'RETHINK',
        'Spring roll',
        'NONE',
        "General Tso's Chicken",
        'Dragon roll',
        'Crab rangoon',
        'Combination Plate',
        'Open Food',
        'Mai Tai',
        'Market fish',
        'Scallion pancake',
      ]);
      expect(row(tester, 'dishes-group:keep'), ['Keep · 2 dishes', 'sells often and leaves much']);
      expect(row(tester, 'dishes-group:raise_price'), ['Raise the price · 1 dish', 'sells often but leaves little']);
      expect(row(tester, 'dishes-group:promote'), ['Promote · 2 dishes', 'leaves much but sells seldom']);
      expect(row(tester, 'dishes-group:rethink'), ['Rethink · 1 dish', 'sells seldom and leaves little']);
      expect(row(tester, 'dishes-group:none'), [
        'Not sorted · 8 dishes',
        'no cost typed, or nothing to hold the dish against',
      ]);
      // the figures above the list are not touched
      expect(row(tester, 'dishes-total'), ['Dishes sold', '499', 'up 4%', '480 before']);
      expect(find.text('14 dishes · 3 on the menu sold none'), findsOneWidget);
      // and off again it is the one list it was
      await tapKey(tester, 'dishes-advice');
      expect(laidOut(tester).take(3), ['Egg roll', 'Tsingtao', "General Tso's Chicken"]);
      expect(find.byKey(const ValueKey('dishes-group:keep')), findsNothing);
    });

    testWidgets('a dish says what one of it leaves beside its category, and from how many a dish sells often', (
      tester,
    ) async {
      await pumpSorted(tester);
      await tapKey(tester, 'dishes-advice');
      expect(row(tester, 'dish-row:WINGS'), [
        '2',
        'Chicken wings',
        '60×',
        r'$777.00',
        r'Appetizers · leaves $6.45 each (its category averages $4.16) · often means 34 or more',
      ]);
      expect(
        row(tester, 'dish-row:EGGROLL').last,
        r'Appetizers · leaves $3.00 each (its category averages $4.16) · often means 34 or more',
      );
      expect(
        row(tester, 'dish-row:PLATTER').last,
        r'Appetizers · leaves $12.95 each (its category averages $4.16) · often means 34 or more',
      );
      // a dish that sold none is held by its menu price and the cost typed, against its own category
      expect(row(tester, 'dish-row:DRAFT'), [
        '2',
        'Draft beer',
        '0×',
        r'$0.00',
        r'Beer · leaves $6.00 each (its category averages $5.25) · often means 34 or more',
      ]);
      // the days before are not what a dish is held against: none of them is said here
      for (final id in ['WINGS', 'EGGROLL', 'PLATTER', 'SPRING', 'TSINGTAO', 'DRAFT', 'RANGOON', 'GTC']) {
        expect(row(tester, 'dish-row:$id').join(' '), isNot(contains('before')));
      }
    });

    testWidgets('a dish in none says why', (tester) async {
      await pumpSorted(tester);
      await tapKey(tester, 'dishes-advice');
      expect(row(tester, 'dish-row:RANGOON'), ['3', 'Crab rangoon', '40×', r'$278.00', 'Appetizers · no cost typed']);
      expect(
        row(tester, 'dish-row:GTC').last,
        "Chef's Specials · nothing in its category to hold it against in these days",
      );
      expect(row(tester, 'dish-row:DRAGON').last, 'Rolls · no cost typed');
      expect(row(tester, 'dish-row:OPEN').last, "Chef's Specials · typed when it is rung");
      expect(row(tester, 'dish-row:MARKET').last, "Chef's Specials · its price is typed when it is rung, and none was");
      expect(row(tester, 'dish-row:gone:Scallion pancake'), [
        '8',
        'Scallion pancake',
        '0×',
        r'$0.00',
        'Off the menu now',
      ]);
    });

    testWidgets('each heading numbers its dishes from one, in the order the list stands in', (tester) async {
      await pumpSorted(tester);
      await tapKey(tester, 'dishes-advice');
      List<String> kept() => laidOut(tester).skip(1).take(2).toList();
      String rank(String id) => row(tester, 'dish-row:$id').first;
      expect(kept(), ['Tsingtao', 'Chicken wings']);
      expect(
        [rank('TSINGTAO'), rank('WINGS'), rank('EGGROLL'), rank('PLATTER'), rank('DRAFT')],
        ['1', '2', '1', '1', '2'],
      );
      await tapKey(tester, 'dishes-by:money');
      expect(kept(), ['Chicken wings', 'Tsingtao']);
      expect([rank('WINGS'), rank('TSINGTAO')], ['1', '2']);
      await tapKey(tester, 'dishes-by:left');
      expect(kept(), ['Tsingtao', 'Chicken wings']);
      expect(row(tester, 'dish-row:TSINGTAO'), [
        '1',
        'Tsingtao',
        '96×',
        r'$504.00',
        r'Beer · leaves $5.25 each (its category averages $5.25) · often means 34 or more',
      ]);
      await tapKey(tester, 'dishes-worst');
      expect(kept(), ['Chicken wings', 'Tsingtao']);
      // the headings stay in their order whichever way the dishes stand
      expect(laidOut(tester).where((line) => line == line.toUpperCase() && line.length > 3), [
        'KEEP',
        'RAISE_PRICE',
        'PROMOTE',
        'RETHINK',
        'NONE',
      ]);
      // a bar is still drawn against the best of all that is shown
      expect(bar(tester, 'GTC'), 1.0);
      expect(bar(tester, 'TSINGTAO'), closeTo(504.00 / 512.20, 0.0001));
      expect(bar(tester, 'WINGS'), closeTo(387.00 / 512.20, 0.0001));
    });

    testWidgets('one category or a name typed: a heading keeps the dishes shown, and one with none is gone', (
      tester,
    ) async {
      await pumpSorted(tester);
      await tapKey(tester, 'dishes-advice');
      await tapKey(tester, 'dishes-category');
      await tapKey(tester, 'dishes-category:dinner:sides');
      expect(laidOut(tester), [
        'KEEP',
        'Chicken wings',
        'RAISE_PRICE',
        'Egg roll',
        'PROMOTE',
        'Pu pu platter',
        'RETHINK',
        'Spring roll',
        'NONE',
        'Crab rangoon',
      ]);
      expect(row(tester, 'dishes-group:keep').first, 'Keep · 1 dish');
      // the category is on the button, so a row does not repeat it
      expect(row(tester, 'dish-row:WINGS'), [
        '1',
        'Chicken wings',
        '60×',
        r'$777.00',
        r'leaves $6.45 each (its category averages $4.16) · often means 34 or more',
      ]);
      expect(row(tester, 'dish-row:RANGOON').last, 'no cost typed');
      await tapKey(tester, 'dishes-category');
      await tapKey(tester, 'dishes-category:all');
      await tester.enterText(find.byKey(const ValueKey('dishes-find')), 'roll');
      await tester.pumpAndSettle();
      expect(laidOut(tester), ['RAISE_PRICE', 'Egg roll', 'RETHINK', 'Spring roll', 'NONE', 'Dragon roll']);
      await tester.enterText(find.byKey(const ValueKey('dishes-find')), 'zzz');
      await tester.pumpAndSettle();
      expect(laidOut(tester), isEmpty);
      expect(find.text('No dish by that name.'), findsOneWidget);
      // a category with nothing sorted is all "Not sorted"
      await tapKey(tester, 'dishes-find-clear');
      await tapKey(tester, 'dishes-category');
      await tapKey(tester, 'dishes-category:dinner:chefs');
      expect(laidOut(tester).first, 'NONE');
      expect(row(tester, 'dishes-group:none').first, 'Not sorted · 4 dishes');
    });

    testWidgets('a dish under a heading still opens to its sizes', (tester) async {
      await pumpSorted(tester);
      await tapKey(tester, 'dishes-advice');
      await tapKey(tester, 'dish-row:GTC');
      expect(find.byKey(const ValueKey('dish-more:GTC')), findsOneWidget);
      expect(row(tester, 'dish-size:GTC:Pint'), ['Pint', '48 before · up 8.3%', '52×', r'$725.40']);
      await tapKey(tester, 'dish-row:GTC');
      expect(find.byKey(const ValueKey('dish-more:GTC')), findsNothing);
    });

    testWidgets('days the hub sorted nothing in are the one list, with no button; back, it is still on', (
      tester,
    ) async {
      final d = await pumpSorted(tester);
      await tapKey(tester, 'dishes-advice');
      await tapKey(tester, 'dishes:today');
      expect(find.byKey(const ValueKey('dishes-advice')), findsNothing);
      expect(laidOut(tester), ['Egg roll', 'Chicken wings']);
      expect(row(tester, 'dish-row:EGGROLL').last, 'Appetizers · nothing before');
      await tapKey(tester, 'dishes:week');
      expect(chipOn(tester), isTrue);
      expect(laidOut(tester).first, 'KEEP');
      // reading again keeps it; the hub was asked for nothing but the dishes of the days
      await tapKey(tester, 'dishes-refresh');
      expect(laidOut(tester).first, 'KEEP');
      expect(d.t.hub.dishesAsks, [theWeek, '', theWeek, theWeek]);
    });

    testWidgets('turning it on or off starts the list from its top', (tester) async {
      final many = sortedWeek();
      many['dishes'] = [
        for (var i = 0; i < 60; i++)
          {
            ...dish('D$i', 'Dish number $i', 'sides', 200 - i, '${900 - i}.00', 100, '500.00'),
            ...put(i.isEven ? 'keep' : 'rethink', '4.50', often: i.isEven, much: i.isEven),
          },
      ];
      await pumpDishes(tester, size: const Size(390, 844), dishes: {theWeek: many});
      double offset() => tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
      Future<void> down() async {
        await tester.drag(find.byKey(const ValueKey('dishes-list')), const Offset(0, -150));
        await tester.pumpAndSettle();
      }

      await down();
      expect(offset(), greaterThan(100));
      await tester.tap(find.byKey(const ValueKey('dishes-advice')));
      await tester.pumpAndSettle();
      expect(offset(), 0);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('dish-row:D0')),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(row(tester, 'dishes-group:keep').first, 'Keep · 30 dishes');
      expect(row(tester, 'dish-row:D0').take(2), ['1', 'Dish number 0']);
      await tester.drag(find.byKey(const ValueKey('dishes-list')), const Offset(0, 5000));
      await tester.pumpAndSettle();
      await down();
      expect(offset(), greaterThan(100));
      await tester.tap(find.byKey(const ValueKey('dishes-advice')));
      await tester.pumpAndSettle();
      expect(offset(), 0);
      // far down a long list the second heading stands over its own dishes, numbered from one
      // (in the test's wide letters the figures' tiles are tall enough to put the button under the fold)
      await tapKey(tester, 'dishes-advice');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('dishes-group:rethink')),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(row(tester, 'dishes-group:rethink').first, 'Rethink · 30 dishes');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('dish-row:D1')),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(row(tester, 'dish-row:D1').take(2), ['1', 'Dish number 1']);
    });

    testWidgets('on a small phone, at large type and in the dark, long names and big figures fit', (tester) async {
      final big = sortedWeek();
      const advices = ['keep', 'raise_price', 'promote', 'rethink'];
      big['dishes'] = [
        for (var i = 0; i < 40; i++)
          {
            ...dish(
              'D$i',
              'Chef\'s seasonal speciality number $i with three delights',
              'sides',
              123456 - i,
              '1234567.89',
              120000,
              '1200000.00',
              sizes: [sold('Small for the table', 100000, '1000000.00', 90000, '900000.00')],
            ),
            ...costs('234567.89', 123456 - i, '1234567.89', '1000000.00', '19.0'),
            if (i % 5 < 4)
              ...put(advices[i % 5], '12345.67', often: i % 5 < 2, much: i % 5 == 0 || i % 5 == 2)
            else
              ...none(const ['no_cost', 'no_price', 'nothing_beside', 'typed'][i % 4]),
          },
      ];
      big['categories'] = [
        {
          ...category('dinner', 'Dinner', 'sides', 'Appetizers and small plates for the table', 40, 4938240, '1.00'),
          'often_from': 123456,
          'left_each_from': '12345.67',
        },
      ];
      for (final (size, scale, dark) in [
        (const Size(320, 568), 1.0, false),
        (const Size(320, 568), 1.6, false),
        (const Size(390, 844), 1.6, true),
        (const Size(1024, 768), 1.0, false),
      ]) {
        final t = await terminal(tester);
        t.hub.dishes = {theWeek: big};
        tester.view.physicalSize = size;
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? ThemeData.dark() : null,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: DishesScreen(api: t.api, token: 'tok-admin', now: () => at(21)),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tapKey(tester, 'dishes-advice');
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('dish-row:D0')),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(const ValueKey('dishes-group:keep')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pump(); // (the row is laid out where the list was scrolled to before its top is tapped)
        // (in the test's wide letters a row at large type is taller than a small phone: its top is tapped)
        await tester.tapAt(tester.getTopLeft(find.byKey(const ValueKey('dish-row:D0'))) + const Offset(60, 12));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('dish-more:D0')), findsOneWidget);
        expect(tester.takeException(), isNull);
        for (var i = 0; i < 14; i++) {
          await tester.drag(find.byKey(const ValueKey('dishes-list')), const Offset(0, -500));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
        await tester.drag(find.byKey(const ValueKey('dishes-list')), const Offset(0, 50000));
        await tester.pumpAndSettle();
        await tapKey(tester, 'dishes-by:left');
        await tapKey(tester, 'dishes-worst');
        expect(tester.takeException(), isNull);
      }
    });
  });
}
