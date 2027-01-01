import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/dishes_report.dart';
import 'package:pos_app/food_cost_aim.dart';
import 'package:pos_app/menu_admin.dart';
import 'package:pos_app/screens/dishes_screen.dart';
import 'package:pos_app/screens/fold_away.dart';
import 'package:pos_app/screens/food_cost_categories_screen.dart';
import 'package:pos_app/screens/menu_costs.dart';
import 'package:pos_app/setting_search.dart';

import 'costs_page_test.dart' as page;
import 'dishes_advice_test.dart' as advice;
import 'dishes_report_test.dart' as sold;
import 'food_cost_aim_test.dart' as one;
import 'food_cost_categories_test.dart' as cat;
import 'food_cost_weeks_test.dart' as weeks;
import 'hub.dart';
import 'location_rows.dart';

/// A food cost for one dish (docs/food-cost-aim.md, "A dish's own"): a dish kept cheap on purpose, or one
/// that must earn more, may aim for a percent of its own, and it and its sizes are then held to that, before
/// anything its category says. The hub keeps the numbers and holds what sold against them; these tests are
/// about where a dish's number is typed (a category of the page "Food cost for each category" opens to its
/// dishes), what the costs page, a dish's own page and Dishes sold then say, that a hub from before it and
/// an answer without it read as before, and that nothing moves.

Finder key(String name) => find.byKey(ValueKey(name));

TextField dishBox(WidgetTester tester, String code) => tester.widget<TextField>(key('food-cost-dish:$code'));
String dishHolds(WidgetTester tester, String code) => dishBox(tester, code).controller!.text;

/// What a dish's box shows in grey while it is empty: what the dish goes by.
String? dishGoesBy(WidgetTester tester, String code) => dishBox(tester, code).decoration!.hintText;

/// What the edge of a dish's box says is wrong with it; null where nothing is.
String? dishWrong(WidgetTester tester, String code) => dishBox(tester, code).decoration!.labelText;

/// Opens a category of the page to its dishes with a tap on its name, or closes one that is open.
Future<void> open(WidgetTester tester, String category) async {
  await bring(tester, 'food-cost-category-open:$category');
  await tester.tap(key('food-cost-category-open:$category'));
  await tester.pumpAndSettle();
  await tester.pump(const Duration(milliseconds: 300)); // (what folded away is gone)
}

/// Brings a thing of the page onto the screen: the page is a list that builds only what is near it.
Future<void> bring(WidgetTester tester, String name) async {
  if (key(name).evaluate().isEmpty) {
    final list = find.descendant(of: find.byType(FoodCostCategoriesScreen), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(key(name), 100, scrollable: list);
  }
  await tester.ensureVisible(key(name));
  await tester.pumpAndSettle();
}

Future<void> typeDish(WidgetTester tester, String code, String text) async {
  await bring(tester, 'food-cost-dish:$code');
  await tester.enterText(key('food-cost-dish:$code'), text);
  await tester.pumpAndSettle();
}

/// The dishes a category shows under its line, top to bottom, as their lines name them.
List<String?> dishesOf(WidgetTester tester, String category) => [
  for (final line
      in find
          .descendant(
            of: key('food-cost-category-its-dishes:$category'),
            matching: find.byWidgetPredicate(
              (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('food-cost-dish-line:'),
            ),
          )
          .evaluate())
    tester.widget<Text>(find.descendant(of: find.byWidget(line.widget), matching: find.bySubtype<Text>()).first).data,
];

/// The count on the arrow of a category: how many of its dishes have a number of their own; null where the
/// arrow carries no mark.
String? mark(WidgetTester tester, String category) {
  final badge = tester.widget<Badge>(key('food-cost-category-dishes:$category'));
  return badge.isLabelVisible ? (badge.label! as Text).data : null;
}

/// What the arrow of a category is called for somebody who does not see it.
String? arrowSays(WidgetTester tester, String category) => tester
    .widget<FoldArrow>(
      find.descendant(of: key('food-cost-category-dishes:$category'), matching: find.byType(FoldArrow)),
    )
    .semanticLabel;

/// Whether the arrow of a category is turned: the category is open to its dishes.
bool arrowOut(WidgetTester tester, String category) => tester
    .widget<FoldArrow>(
      find.descendant(of: key('food-cost-category-dishes:$category'), matching: find.byType(FoldArrow)),
    )
    .out;

/// Where every line and box of the categories stands, the arrows of the ones with dishes, and the lines and
/// boxes of [dishes].
List<Rect> places(WidgetTester tester, [List<String> dishes = const []]) => [
  ...cat.places(tester),
  for (final code in const ['apps', 'mains', 'drinks']) tester.getRect(key('food-cost-category-dishes:$code')),
  for (final code in dishes) ...[
    tester.getRect(key('food-cost-dish-line:$code')),
    tester.getRect(key('food-cost-dish:$code')),
  ],
];

/// The week of `food_cost_aim_test.dart`, where the restaurant aims for 30%, on a hub where two dishes aim for
/// their own: the spring roll, kept cheap on purpose, for 85% (at 80.0% it is within that, and marked no
/// more), and the wings for 45% (at 50.2% they are over it, and the hub says which number they were held to).
Map<String, dynamic> ownWeek({bool bar = false}) {
  final report = bar ? cat.barWeek() : one.aimedWeek();
  final rows = (report['dishes'] as List).cast<Map<String, dynamic>>();
  rows.firstWhere((row) => row['item'] == 'SPRING')
    ..remove('over_aim')
    ..remove('aim_each')
    ..remove('sold_each')
    ..['aim_own'] = 85;
  rows.firstWhere((row) => row['item'] == 'WINGS').addAll({
    ...one.over('14.45', '12.95'),
    'aim_percent': 45,
    'aim_own': 45,
  });
  return report;
}

Future<sold.Dishes> pumpOwn(WidgetTester tester, {bool bar = false}) => sold.pumpDishes(
  tester,
  dishes: {
    sold.theWeek: ownWeek(bar: bar),
    '': sold.today(),
  },
);

/// General Tso's chicken in the weeks of `food_cost_weeks_test.dart` on a hub where the restaurant aims for
/// 30% and the dish for 27% of its own: every week's row of the dish says so, and a row or a size over it
/// says which number it was held to.
List<Map<String, dynamic>> chickenOwnWeeks() => [
  for (final week in weeks.chickenWeeks())
    {
      ...week,
      'aim_percent': 30,
      'dishes': [
        for (final row in (week['dishes'] as List).cast<Map<String, dynamic>>())
          {
            ...row,
            'aim_own': 27,
            if (row['over_aim'] == true) 'aim_percent': 27,
            'sizes': [
              for (final size in (row['sizes'] as List).cast<Map<String, dynamic>>())
                {...size, if (size['over_aim'] == true) 'aim_percent': 27},
            ],
          },
      ],
    },
];

void main() {
  group('what the app reckons', () {
    test('the hub\'s answer, read: the dishes with a percent it would take, and whether it keeps any', () {
      final aim = FoodCostAim.fromJson({
        'aim_percent': 30,
        'categories': {'drinks': 22},
        'dishes': {'SPRING': 85, 'WINGS': 45.0, 'a': 0, 'b': 100, 'c': '45', 'd': 30.5, 'e': null, 'f': true},
      });
      expect((aim.percent, aim.keepsCategories, aim.keepsDishes), (30, true, true));
      expect(aim.categories, {'drinks': 22});
      expect(aim.dishes, {'SPRING': 85, 'WINGS': 45});
      // a hub from before it says the location's and the categories' alone
      final older = FoodCostAim.fromJson({
        'aim_percent': 30,
        'categories': {'drinks': 22},
      });
      expect((older.keepsCategories, older.keepsDishes), (true, false));
      expect(older.dishes, isEmpty);
      expect(FoodCostAim.fromJson({'aim_percent': 30, 'dishes': 'x'}).keepsDishes, isFalse);
      expect(FoodCostAim.fromJson({'aim_percent': null, 'dishes': <String, dynamic>{}}).keepsDishes, isTrue);
    });

    test('what is sent: the location\'s alone, or with every category and every dish that has its own', () {
      const aim = FoodCostAim(30, {'drinks': 22}, true, {'SPRING': 85});
      // the box for the one number: the hub keeps the categories and the dishes
      expect(aim.toJson(), {'aim_percent': 30});
      expect(aim.toJson(withCategories: true), {
        'aim_percent': 30,
        'categories': {'drinks': 22},
        'dishes': {'SPRING': 85},
      });
      // a hub that keeps none for a dish is sent none
      expect(const FoodCostAim(30, {'drinks': 22}, true, {}, false).toJson(withCategories: true), {
        'aim_percent': 30,
        'categories': {'drinks': 22},
      });
    });

    test('two are the same where the percent, every category\'s and every dish\'s are', () {
      const aim = FoodCostAim(30, {'drinks': 22}, true, {'SPRING': 85});
      expect(aim, const FoodCostAim(30, {'drinks': 22}, true, {'SPRING': 85}));
      expect(aim.hashCode, const FoodCostAim(30, {'drinks': 22}, true, {'SPRING': 85}).hashCode);
      expect(aim == const FoodCostAim(30, {'drinks': 22}, true, {'SPRING': 84}), isFalse);
      expect(aim == const FoodCostAim(30, {'drinks': 22}, true, {'WINGS': 85}), isFalse);
      expect(aim == const FoodCostAim(30, {'drinks': 22}), isFalse);
      expect(aim == const FoodCostAim(30, {'drinks': 22}, true, {'SPRING': 85, 'WINGS': 45}), isFalse);
      expect(const FoodCostAim(30) == const FoodCostAim(30, {}, true, {}, false), isFalse);
    });

    test('what a dish is held to: its own, else its category\'s, the nearest above, the location\'s', () {
      const aim = FoodCostAim(30, {'drinks': 22, 'beer': 15}, true, {'TSINGTAO': 25, 'SPRING': 85});
      expect(aim.ofDish('TSINGTAO', ['beer', 'drinks']), 25); // before its category's own
      expect(aim.ofDish('DRAFT', ['beer', 'drinks']), 15);
      expect(aim.ofDish('MAITAI', ['cocktails', 'drinks']), 22);
      expect(aim.ofDish('SPRING', ['sides']), 85); // before the location's
      expect(aim.ofDish('WINGS', ['sides']), 30);
      // the location and the categories aim for nothing: only the dish with its own is held to anything
      const cheap = FoodCostAim(null, {}, true, {'SPRING': 85});
      expect((cheap.ofDish('SPRING', ['sides']), cheap.ofDish('WINGS', ['sides']), cheap.none), (85, null, false));
    });

    test('the line under the row counts the categories and the dishes with their own', () {
      expect(
        const FoodCostAim(30, {}, true, {'SPRING': 85}).categoriesSummary,
        '1 dish aims for its own. The others go by your 30%',
      );
      expect(
        const FoodCostAim(30, {}, true, {'SPRING': 85, 'WINGS': 45}).categoriesSummary,
        '2 dishes aim for their own. The others go by your 30%',
      );
      expect(
        const FoodCostAim(30, {'drinks': 22}, true, {'SPRING': 85}).categoriesSummary,
        '1 category and 1 dish aim for their own. The others go by your 30%',
      );
      expect(
        const FoodCostAim(null, {'drinks': 22, 'sushi': 35}, true, {'SPRING': 85, 'WINGS': 45}).categoriesSummary,
        '2 categories and 2 dishes aim for their own. The others are held against nothing',
      );
      // a hub that keeps none for a dish is not told to give one its own
      expect(
        const FoodCostAim(30, {}, true, {}, false).categoriesSummary,
        'Every category goes by your 30%. Give the bar or the sushi its own',
      );
      expect(
        const FoodCostAim(null, {}, true, {}, false).categoriesSummary,
        'None has its own. Give the bar or the sushi a percent of its own',
      );
    });

    test('the costs page counts a dish\'s sizes over the dish\'s own number, and names no one number', () {
      final listed = costCategories(MenuCatalog.fromJson(page.costsCatalog(costs: one.aimed)));
      // the egg roll, at 40.4%, is within its 45%; the Tsingtao's bottle, at 19.2%, is over its 15%
      const aim = FoodCostAim(30, {}, true, {'EGGROLL': 45, 'TSINGTAO': 15});
      expect(
        [for (final c in listed) (c.code, c.aimOf(aim), c.dishOwn(aim), c.overOf(aim))],
        [('apps', 30, true, 1), ('mains', 30, false, 0), ('drinks', 30, true, 2)],
      );
      final apps = listed.first;
      expect([for (final dish in apps.dishes) apps.aimOfDish(dish, aim)], [45, 30]);
      expect(costsLine(listed, const [], aim), 'Cost typed for 7 of 11 sizes · 3 over the aim');
      expect(longestCostsLine(listed, const [], aim), 'Cost typed for 00 of 00 sizes · 00 over the aim');
      // a dish's own number counts before its category's
      const bar = FoodCostAim(30, {'drinks': 15}, true, {'TSINGTAO': 25});
      expect(listed.last.overOf(bar), 1); // the pitcher at 50.0%; the bottle is within 25%
      // with no number anywhere else, only the dish with its own is held to anything
      const cheap = FoodCostAim(null, {}, true, {'EGGROLL': 35});
      expect([for (final c in listed) (c.aimOf(cheap), c.overOf(cheap))], [(null, 1), (null, 0), (null, 0)]);
      expect(costsLine(listed, const [], cheap), 'Cost typed for 7 of 11 sizes · 1 over the aim');
      expect(listed.first.overOf(null), 0);
      // what the page's note says
      expect(aimNoteWords(aim), allOf(contains('You aim for a food cost of 30%'), endsWith(dishAimNote)));
      expect(aimNoteWords(bar), allOf(contains('the others aim for 30%'), endsWith(dishAimNote)));
      expect(aimNoteWords(cheap), dishAimsNote);
      expect(aimNoteWords(const FoodCostAim(30)), isNot(contains('of its own')));
    });

    test('what the hub says of a dish\'s own in Dishes sold, read', () {
      final report = DishesReport.fromJson(ownWeek());
      DishSold named(String item) => report.dishes.firstWhere((dish) => dish.item == item);
      DishCategory of(String code) => report.categories.firstWhere((category) => category.code == code);
      expect(named('SPRING').aimOwn, 85);
      expect(named('SPRING').over, isNull);
      expect((named('WINGS').aimOwn, named('WINGS').over!.own, named('WINGS').over!.each), (45, 45, '14.45'));
      expect((named('PLATTER').aimOwn, named('PLATTER').over!.own), (null, null)); // held to the location's
      expect(
        (report.aimPercent, report.categoryAims, report.dishAims, report.ownAims, report.aims),
        (30, false, true, true, true),
      );
      // no one number for the whole list, nor for the category of a dish that goes by its own
      expect((report.aimOf(null), report.aimOf(of('sides')), report.aimOf(of('chefs'))), (null, null, 30));
      // with a category's own too
      final bar = DishesReport.fromJson(ownWeek(bar: true));
      final beer = bar.categories.firstWhere((category) => category.code == 'beer');
      expect((bar.categoryAims, bar.dishAims, bar.aimOf(beer), bar.aimOf(null)), (true, true, 15, null));
      // no dish has its own: the list goes by the location's, as it did
      final plain = DishesReport.fromJson(one.aimedWeek());
      expect((plain.dishAims, plain.ownAims, plain.aimOf(null), plain.aimOf(of('sides'))), (false, false, 30, 30));
      // a number that is no number reads as none
      expect(DishSold.fromJson(const {'name': 'Spring roll', 'item': 'SPRING', 'aim_own': '85'}).aimOwn, isNull);
      // only the dishes aim for anything
      final none = advice.sortedWeek();
      ((none['dishes'] as List).cast<Map<String, dynamic>>()).firstWhere((row) => row['item'] == 'SPRING')['aim_own'] =
          85;
      final cheap = DishesReport.fromJson(none);
      expect((cheap.aimPercent, cheap.ownAims, cheap.aims, cheap.aimOf(null)), (null, true, true, null));
    });

    test('the search of Location settings finds where a dish\'s number is typed', () {
      for (final typed in ['one dish', 'single dish', 'loss leader', 'cheap on purpose', 'dish food cost']) {
        final found = findSettings(typed, locationSettings).map((entry) => entry.row);
        expect(found, contains('food-cost-categories'), reason: typed);
      }
      // what names the one number and the categories finds them in the order it did
      expect(findSettings('food cost', locationSettings).map((entry) => entry.row).take(2), [
        'food-cost-aim',
        'food-cost-categories',
      ]);
    });
  });

  group('the page under Location settings', () {
    testWidgets('a category that has dishes opens to them with a tap on its name, each with a box of its own', (
      tester,
    ) async {
      final opened = await cat.pumpPage(tester, aim: const FoodCostAim(30, {'drinks': 22}, true, {'EGGROLL': 45}));
      // the categories alone at first
      expect(find.byType(TextField), findsNWidgets(cat.listedCodes.length));
      expect(key('food-cost-dish:EGGROLL'), findsNothing);
      // the ones that have a dish of their own have an arrow, the others none
      for (final code in ['apps', 'mains', 'drinks']) {
        expect(key('food-cost-category-dishes:$code'), findsOneWidget, reason: code);
      }
      for (final code in ['beer', 'cocktails', 'sake', 'catering']) {
        expect(key('food-cost-category-dishes:$code'), findsNothing, reason: code);
        expect(tester.widget<InkWell>(key('food-cost-category-open:$code')).onTap, isNull, reason: code);
      }
      // and every name starts where the others of its depth do, arrow or none
      // (the name is the last words of what is tapped: a mark on the arrow comes before it)
      double left(String code) => tester
          .getTopLeft(find.descendant(of: key('food-cost-category-open:$code'), matching: find.bySubtype<Text>()).last)
          .dx;
      expect((left('apps'), left('mains'), left('drinks')), (left('catering'), left('catering'), left('catering')));
      expect(left('beer'), left('cocktails'));
      expect(left('beer'), greaterThan(left('drinks')));
      expect(
        tester.widget<Text>(key('food-cost-categories-intro')).data,
        contains('Tap a category to give one of its dishes a percent of its own.'),
      );

      await open(tester, 'apps');
      expect(dishesOf(tester, 'apps'), ['Egg Roll (2)', 'Chicken Wings']);
      expect(
        (
          dishHolds(tester, 'EGGROLL'),
          dishGoesBy(tester, 'EGGROLL'),
          dishHolds(tester, 'WINGS'),
          dishGoesBy(tester, 'WINGS'),
        ),
        ('45', '30', '', '30'),
      );
      expect(key('food-cost-dish:GTC'), findsNothing); // the others stay closed
      await open(tester, 'mains');
      // (a dish that is off is listed too, and says so)
      expect(dishesOf(tester, 'mains'), [
        "General Tso's Chicken",
        'Lobster with Ginger and Scallion',
        'Pineapple Duck (off)',
      ]);
      await open(tester, 'drinks');
      // a dish of a category with its own goes by that
      expect((dishGoesBy(tester, 'TSINGTAO'), dishGoesBy(tester, 'MAITAI')), ('22', '22'));
      // a dish stands in from its category, and every box stands in one line with the categories'
      expect(tester.getTopLeft(find.text('Egg Roll (2)')).dx, greaterThan(left('apps') - 1));
      expect({
        for (final code in cat.listedCodes) tester.getRect(key('food-cost-category:$code')).right,
        for (final code in ['EGGROLL', 'WINGS', 'GTC', 'OLD', 'TSINGTAO'])
          tester.getRect(key('food-cost-dish:$code')).right,
      }, hasLength(1));
      expect(tester.getSize(key('food-cost-dish:EGGROLL')), tester.getSize(key('food-cost-category:apps')));

      // a tap on the name again puts them away
      await open(tester, 'apps');
      expect(key('food-cost-dish:EGGROLL'), findsNothing);
      expect(key('food-cost-dish:GTC'), findsOneWidget);
      expect(key('food-cost-categories-save'), findsNothing); // nothing to save yet
      expect(opened.t.hub.foodCostSaves, isEmpty);
      expect(opened.t.hub.adminMenuAsks, 1); // the menu was read once: opening a category asks nothing
    });

    testWidgets('a number typed for a dish is saved with the categories, by the one Save', (tester) async {
      final opened = await cat.pumpPage(tester, aim: const FoodCostAim(30, {'drinks': 22}));
      await open(tester, 'apps');
      await typeDish(tester, 'EGGROLL', '45');
      expect(saveWaiting(tester), '1 dish not saved');
      await cat.type(tester, 'mains', '28');
      expect(saveWaiting(tester), '1 category and 1 dish not saved');
      await typeDish(tester, 'WINGS', '33');
      expect(saveWaiting(tester), '1 category and 2 dishes not saved');
      await cat.type(tester, 'mains', '');
      expect(saveWaiting(tester), '2 dishes not saved');
      await cat.type(tester, 'apps', '26');
      await cat.type(tester, 'catering', '35');
      expect(saveWaiting(tester), '2 categories and 2 dishes not saved');
      expect(opened.t.hub.foodCostSaves, isEmpty);
      await cat.save(tester);
      expect(opened.t.hub.foodCostSaves.single, {
        'aim_percent': 30,
        'categories': {'apps': 26, 'drinks': 22, 'catering': 35},
        'dishes': {'EGGROLL': 45, 'WINGS': 33},
      });
      expect(opened.t.hub.foodCostAuth, 'Bearer tok-admin'); // with the manager's session
      // the page closes with what the hub keeps
      expect(find.byType(FoodCostCategoriesScreen), findsNothing);
      expect(
        opened.saved.single,
        const FoodCostAim(30, {'apps': 26, 'drinks': 22, 'catering': 35}, true, {'EGGROLL': 45, 'WINGS': 33}),
      );
    });

    testWidgets('a number is saved for a dish in a category left closed too, and one emptied is taken away', (
      tester,
    ) async {
      final opened = await cat.pumpPage(tester, aim: const FoodCostAim(30, {}, true, {'EGGROLL': 45, 'GTC': 25}));
      await open(tester, 'mains');
      await typeDish(tester, 'GTC', '');
      expect(saveWaiting(tester), '1 dish not saved');
      await open(tester, 'mains'); // closed again: what was typed in it is not lost
      await cat.save(tester);
      expect(opened.t.hub.foodCostSaves.single['dishes'], {'EGGROLL': 45});
    });

    testWidgets('a dish\'s empty box goes by what its category goes by, at once', (tester) async {
      await cat.pumpPage(
        tester,
        hub: (hub) {
          // the Tsingtao is a beer, and Beer stands under Drinks
          final menu = cat.barMenu();
          ((menu['catalog'] as Map)['item'] as List).cast<Map<String, dynamic>>().firstWhere(
            (item) => item['code'] == 'TSINGTAO',
          )['category'] = 'beer';
          hub.adminMenu = menu;
        },
      );
      await open(tester, 'beer');
      await open(tester, 'drinks');
      expect((dishGoesBy(tester, 'TSINGTAO'), dishGoesBy(tester, 'MAITAI')), ('30', '30'));
      await cat.type(tester, 'drinks', '22');
      expect((dishGoesBy(tester, 'TSINGTAO'), dishGoesBy(tester, 'MAITAI')), ('22', '22'));
      await cat.type(tester, 'beer', '15');
      expect((dishGoesBy(tester, 'TSINGTAO'), dishGoesBy(tester, 'MAITAI')), ('15', '22'));
      await cat.type(tester, 'drinks', '0'); // what is no percent is nothing to go by
      expect((dishGoesBy(tester, 'TSINGTAO'), dishGoesBy(tester, 'MAITAI')), ('15', '30'));
      // its own number is the dish's alone: no other box goes by it
      await typeDish(tester, 'TSINGTAO', '9');
      expect((dishGoesBy(tester, 'MAITAI'), cat.goesBy(tester, 'cocktails')), ('30', '30'));
    });

    testWidgets('where the restaurant has no number, a dish\'s empty box goes by none', (tester) async {
      await cat.pumpPage(tester, aim: const FoodCostAim(null, {'drinks': 22}, true, {'EGGROLL': 45}));
      await open(tester, 'apps');
      await open(tester, 'drinks');
      expect(
        (dishHolds(tester, 'EGGROLL'), dishGoesBy(tester, 'EGGROLL'), dishGoesBy(tester, 'WINGS')),
        ('45', null, null),
      );
      expect(dishGoesBy(tester, 'TSINGTAO'), '22');
    });

    testWidgets('the arrow of a category counts its dishes with their own, and a number typed moves nothing', (
      tester,
    ) async {
      await cat.pumpPage(tester, aim: const FoodCostAim(30, {}, true, {'EGGROLL': 45}));
      expect((mark(tester, 'apps'), mark(tester, 'mains'), mark(tester, 'drinks')), ('1', null, null));
      expect((arrowSays(tester, 'apps'), arrowSays(tester, 'mains')), ('Its dishes, 1 with its own', 'Its dishes'));
      expect((arrowOut(tester, 'apps'), arrowOut(tester, 'mains')), (false, false));
      await open(tester, 'mains');
      expect(arrowSays(tester, 'mains'), 'Close');
      // (the arrow of the one opened is turned, and no other)
      expect((arrowOut(tester, 'apps'), arrowOut(tester, 'mains')), (false, true));
      const dishes = ['GTC', 'LOBSTER', 'OLD'];
      final before = places(tester, dishes);
      await typeDish(tester, 'GTC', '2');
      expect(mark(tester, 'mains'), '1');
      expect(places(tester, dishes), before);
      await typeDish(tester, 'GTC', '25');
      await typeDish(tester, 'LOBSTER', '40');
      expect((mark(tester, 'mains'), arrowSays(tester, 'mains')), ('2', 'Close, 2 with their own'));
      expect(places(tester, dishes), before);
      await typeDish(tester, 'GTC', '');
      expect(mark(tester, 'mains'), '1');
      await typeDish(tester, 'LOBSTER', '0'); // what is no percent is no number of its own
      expect(mark(tester, 'mains'), isNull);
      expect(places(tester, dishes), before);
      // closed, the arrow says how many all the same
      await typeDish(tester, 'OLD', '50');
      await open(tester, 'mains');
      expect((mark(tester, 'mains'), mark(tester, 'apps')), ('1', '1'));
      expect(arrowSays(tester, 'mains'), 'Its dishes, 1 with its own');
      expect(arrowOut(tester, 'mains'), isFalse);
    });

    // The count is a mark beside the arrow, in the room kept for it: it grows with the type the device is set
    // to only so far, and the room grows with it, so the name beside it is never touched.
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('the count on an arrow stands clear of the name beside it, at $scale times the type', (tester) async {
        await cat.pumpPage(
          tester,
          aim: const FoodCostAim(30, {}, true, {'EGGROLL': 45}),
          size: const Size(320, 568),
          scale: scale,
        );
        await bring(tester, 'food-cost-category-dishes:apps');
        final count = find.descendant(of: key('food-cost-category-dishes:apps'), matching: find.text('1'));
        // (the filled shape the count stands in)
        final shape = find.ancestor(of: count, matching: find.byType(Container)).first;
        final name = find.descendant(of: key('food-cost-category-open:apps'), matching: find.bySubtype<Text>()).last;
        expect(tester.widget<Text>(name).data, 'Appetizers');
        expect(tester.getRect(name).left - tester.getRect(shape).right, greaterThanOrEqualTo(6), reason: '$scale');
        // and it is clear of the arrow's own lines: up and to the right of its middle
        final arrow = tester.getRect(
          find.descendant(of: key('food-cost-category-dishes:apps'), matching: find.byType(FoldArrow)),
        );
        expect(tester.getRect(shape).left, greaterThan(arrow.center.dx));
        expect(tester.getRect(shape).center.dy, lessThan(arrow.center.dy));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('0 for a dish is said on its box\'s own edge and in the bar, nothing is sent, and no line moves', (
      tester,
    ) async {
      final opened = await cat.pumpPage(tester);
      await open(tester, 'apps');
      await typeDish(tester, 'WINGS', '33');
      const dishes = ['EGGROLL', 'WINGS'];
      final before = places(tester, dishes);
      await typeDish(tester, 'EGGROLL', '0');
      expect(places(tester, dishes), before);
      await cat.save(tester);
      expect(opened.t.hub.foodCostSaves, isEmpty);
      expect(find.byType(FoodCostCategoriesScreen), findsOneWidget);
      expect(saveProblem(tester), 'A food cost is a whole number from 1 to 99, or empty.');
      expect(
        (dishWrong(tester, 'EGGROLL'), dishWrong(tester, 'WINGS'), cat.wrong(tester, 'apps')),
        ('1 to 99', null, null),
      );
      expect(places(tester, dishes), before);
      // typed again, the box's edge says nothing more, and still nothing moves
      await typeDish(tester, 'EGGROLL', '4');
      expect(dishWrong(tester, 'EGGROLL'), isNull);
      expect(places(tester, dishes), before);
      await typeDish(tester, 'EGGROLL', '45');
      await cat.save(tester);
      expect(opened.t.hub.foodCostSaves.single['dishes'], {'EGGROLL': 45, 'WINGS': 33});
    });

    testWidgets('Save opens a category that was closed over a box that holds no percent', (tester) async {
      final opened = await cat.pumpPage(tester);
      await open(tester, 'mains');
      await typeDish(tester, 'GTC', '00');
      await open(tester, 'mains');
      expect(key('food-cost-dish:GTC'), findsNothing);
      await cat.save(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(opened.t.hub.foodCostSaves, isEmpty);
      expect(saveProblem(tester), 'A food cost is a whole number from 1 to 99, or empty.');
      expect((dishWrong(tester, 'GTC'), dishWrong(tester, 'LOBSTER')), ('1 to 99', null));
      expect(key('food-cost-dish:EGGROLL'), findsNothing); // the others stay closed
    });

    testWidgets('a dish the menu no longer has loses its number with the next save', (tester) async {
      final opened = await cat.pumpPage(tester, aim: const FoodCostAim(30, {}, true, {'GONE': 40, 'EGGROLL': 45}));
      expect(mark(tester, 'apps'), '1');
      await cat.type(tester, 'apps', '25');
      await cat.save(tester);
      expect(opened.t.hub.foodCostSaves.single, {
        'aim_percent': 30,
        'categories': {'apps': 25},
        'dishes': {'EGGROLL': 45},
      });
    });

    testWidgets('a hub that keeps no number for a dish: the page is the categories alone, as it was', (tester) async {
      final opened = await cat.pumpPage(tester, aim: const FoodCostAim(30, {'drinks': 22}, true, {}, false));
      for (final code in cat.listedCodes) {
        expect(key('food-cost-category-open:$code'), findsNothing, reason: code);
        expect(key('food-cost-category-dishes:$code'), findsNothing, reason: code);
        // (its name starts where its line does: no place is kept for an arrow)
        final line = key('food-cost-category-line:$code');
        final name = find.descendant(of: line, matching: find.bySubtype<Text>()).first;
        final depth = switch (code) {
          'beer' || 'cocktails' => 1,
          'sake' => 2,
          _ => 0,
        };
        expect(tester.getTopLeft(name).dx, tester.getTopLeft(line).dx + 16.0 * depth, reason: code);
      }
      expect(find.byType(FoldArrow), findsNothing);
      // (and nothing is laid out under a category that could open)
      expect(find.byType(Unfold), findsNothing);
      expect(tester.widget<Text>(key('food-cost-categories-intro')).data, isNot(contains('Tap a category')));
      // a tap on a name opens nothing
      await tester.tap(find.text('Appetizers'));
      await tester.pumpAndSettle();
      expect(key('food-cost-dish:EGGROLL'), findsNothing);
      expect(find.byType(TextField), findsNWidgets(cat.listedCodes.length));
      await cat.type(tester, 'apps', '25');
      expect(saveWaiting(tester), '1 category not saved');
      await cat.save(tester);
      // and the hub is sent nothing of the dishes
      expect(opened.t.hub.foodCostSaves.single, {
        'aim_percent': 30,
        'categories': {'apps': 25, 'drinks': 22},
      });
    });

    testWidgets('leaving with a dish\'s box changed asks first, and says the dishes are not saved', (tester) async {
      final opened = await cat.pumpPage(tester);
      await open(tester, 'apps');
      await typeDish(tester, 'EGGROLL', '45');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Your food costs for the categories and the dishes are not saved.'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(dishHolds(tester, 'EGGROLL'), '45');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard changes'));
      await tester.pumpAndSettle();
      expect(find.byType(FoodCostCategoriesScreen), findsNothing);
      expect(opened.t.hub.foodCostSaves, isEmpty);
    });

    for (final (name, size, scale) in [
      ('a phone', const Size(390, 844), 1.0),
      ('a small phone with large type', const Size(320, 568), 1.6),
      ('a tablet', const Size(1100, 800), 1.0),
    ]) {
      testWidgets('the dishes of a category fit $name, and Save is in reach', (tester) async {
        final opened = await cat.pumpPage(
          tester,
          size: size,
          scale: scale,
          aim: const FoodCostAim(30, {'drinks': 22}, true, {'GTC': 25}),
        );
        expect(tester.takeException(), isNull);
        await open(tester, 'mains'); // the longest names of the menu
        expect(tester.takeException(), isNull);
        expect(mark(tester, 'mains'), '1');
        // a dish's box is as wide as a category's and ends where it does
        await bring(tester, 'food-cost-dish:LOBSTER');
        expect(tester.getRect(key('food-cost-dish:LOBSTER')).right, tester.getRect(key('food-cost-dish:GTC')).right);
        // its name has room beside the box, however long
        final named = find.text('Lobster with Ginger and Scallion');
        expect(tester.getRect(named).right, lessThanOrEqualTo(tester.getRect(key('food-cost-dish:LOBSTER')).left));
        expect(tester.getSize(named).width, greaterThan(60));
        await typeDish(tester, 'OLD', '0');
        await cat.save(tester);
        expect(tester.takeException(), isNull);
        expect(saveProblem(tester), startsWith('A food cost is a whole number'));
        await typeDish(tester, 'OLD', '50');
        expect(key('food-cost-dish:OLD').hitTestable(), findsOneWidget);
        expect(key('food-cost-categories-save').hitTestable(), findsOneWidget);
        await cat.save(tester);
        expect(tester.takeException(), isNull);
        expect(opened.t.hub.foodCostSaves.single['dishes'], {'GTC': 25, 'OLD': 50});
      });
    }
  });

  group('the row of Location settings', () {
    testWidgets('it counts the dishes with their own, opens the page, and says what was saved', (tester) async {
      final t = await cat.pumpRow(
        tester,
        hub: (hub) => hub.foodCost = {
          'aim_percent': 30,
          'categories': {'drinks': 22},
          'dishes': {'EGGROLL': 45, 'GTC': 25},
        },
      );
      expect(cat.rowSays(tester), '1 category and 2 dishes aim for their own. The others go by your 30%');
      await cat.openRow(tester);
      expect((mark(tester, 'apps'), mark(tester, 'mains'), mark(tester, 'drinks')), ('1', '1', null));
      await open(tester, 'apps');
      expect(dishHolds(tester, 'EGGROLL'), '45');
      await typeDish(tester, 'WINGS', '33');
      await cat.save(tester);
      expect(find.byType(FoodCostCategoriesScreen), findsNothing);
      expect(find.text('Food cost for each category saved'), findsOneWidget);
      expect(cat.rowSays(tester), '1 category and 3 dishes aim for their own. The others go by your 30%');
      expect(t.hub.foodCost, {
        'aim_percent': 30,
        'categories': {'drinks': 22},
        'dishes': {'EGGROLL': 45, 'GTC': 25, 'WINGS': 33},
      });

      // the one number, saved after it, sends the one number alone, and the hub keeps the dishes
      await bringUp(tester, 'food-cost-aim');
      await tester.tap(key('food-cost-aim'));
      await tester.pumpAndSettle();
      await tester.enterText(key('food-cost-aim-box'), '28');
      await tester.tap(key('food-cost-aim-save'));
      await tester.pumpAndSettle();
      expect(t.hub.foodCostSaves.last, {'aim_percent': 28});
      expect(t.hub.foodCost!['dishes'], {'EGGROLL': 45, 'GTC': 25, 'WINGS': 33});
      expect(cat.rowSays(tester), '1 category and 3 dishes aim for their own. The others go by your 28%');
    });

    testWidgets('on a hub that keeps no number for a dish the row offers none, and the page has no dish', (
      tester,
    ) async {
      await cat.pumpRow(tester, hub: (hub) => hub.foodCost = {'aim_percent': 30, 'categories': <String, dynamic>{}});
      expect(cat.rowSays(tester), 'Every category goes by your 30%. Give the bar or the sushi its own');
      await cat.openRow(tester);
      expect(find.byType(FoodCostCategoriesScreen), findsOneWidget);
      expect(find.byType(FoldArrow), findsNothing);
    });

    for (final (name, size, scale) in [
      ('a phone', const Size(390, 844), 1.0),
      ('a small phone with large type', const Size(320, 568), 1.3),
    ]) {
      testWidgets('the row with categories and dishes fits $name', (tester) async {
        await cat.pumpRow(
          tester,
          size: size,
          textScale: scale,
          hub: (hub) => hub.foodCost = {
            'aim_percent': 30,
            'categories': {'drinks': 22, 'apps': 28},
            'dishes': {'EGGROLL': 45, 'GTC': 25},
          },
        );
        expect(tester.takeException(), isNull);
        expect(cat.rowSays(tester), '2 categories and 2 dishes aim for their own. The others go by your 30%');
      });
    }
  });

  group('the page of every cost', () {
    testWidgets('a dish with its own says so after its name, and its sizes are held to that', (tester) async {
      await page.pumpCosts(
        tester,
        page.CostsHub(costs: one.aimed, aim: 30, aims: {}, dishAims: {'EGGROLL': 45, 'TSINGTAO': 15}),
      );
      // the egg roll is within its 45%; the wings' 12 pieces over the 30%; the Tsingtao's two over its 15%
      expect(one.says(tester, 'costs-count'), 'Cost typed for 7 of 11 sizes · 3 over the aim');
      expect(one.says(tester, 'costs-page-note'), contains('You aim for a food cost of 30%'));
      expect(one.says(tester, 'costs-page-note'), endsWith(dishAimNote));
      expect((one.flag(tester, 'apps'), one.flag(tester, 'mains'), one.flag(tester, 'drinks')), ('1', null, '2'));
      // a heading whose dishes do not all go by one number names none; the others name theirs
      String? spoken(String category) => tester
          .widget<Semantics>(
            find.descendant(of: key('costs-category-over:$category'), matching: find.byType(Semantics)).first,
          )
          .properties
          .label;
      expect((spoken('apps'), spoken('drinks'), spoken('mains')), ('1 over the aim', '2 over the aim', null));
      // (the category has no number of its own to say)
      expect(one.says(tester, 'costs-category-count:drinks'), 'cost for 2 of 3');

      await page.open(tester, 'apps');
      expect(one.says(tester, 'costs-dish/EGGROLL'), 'Egg Roll (2) · aims for 45%');
      expect(one.says(tester, 'costs-dish/WINGS'), 'Chicken Wings');
      expect(one.says(tester, 'costs-leaves/EGGROLL:regular'), r'Leaves $2.95 · food cost 40.4%');
      expect(one.marked(tester, 'costs-leaves/EGGROLL:regular'), '');
      expect(one.marked(tester, 'costs-leaves/WINGS:12pc'), r'$18.00 would meet your 30%');
      await page.open(tester, 'drinks');
      expect(one.says(tester, 'costs-dish/TSINGTAO'), 'Tsingtao · aims for 15%');
      expect(
        one.says(tester, 'costs-leaves/TSINGTAO:bottle'),
        r'Leaves $5.25 · food cost 19.2% · $8.34 would meet your 15%',
      );
      expect(one.marked(tester, 'costs-leaves/TSINGTAO:pitcher'), r'$60.00 would meet your 15%');
      for (final size in ['TSINGTAO:bottle', 'TSINGTAO:pitcher', 'EGGROLL:regular', 'WINGS:12pc']) {
        one.whole(tester, 'costs-leaves/$size');
      }
      // the number is said in the quieter letters, after the name in its own
      final name = tester.widget<Text>(key('costs-dish/EGGROLL')).textSpan! as TextSpan;
      expect((name.text, name.children!.single.toPlainText()), ('Egg Roll (2)', ' · aims for 45%'));
      expect(name.children!.single.style!.fontSize, lessThan(14));
    });

    testWidgets('a dish\'s own number counts before its category\'s', (tester) async {
      await page.pumpCosts(
        tester,
        page.CostsHub(costs: one.aimed, aim: 30, aims: {'drinks': 15}, dishAims: {'TSINGTAO': 25}),
      );
      expect(one.says(tester, 'costs-category-count:drinks'), 'cost for 2 of 3 · aims for 15%');
      expect(one.flag(tester, 'drinks'), '1');
      await page.open(tester, 'drinks');
      // 19.2% is over the bar's 15% and within the beer's own 25%
      expect(one.says(tester, 'costs-leaves/TSINGTAO:bottle'), r'Leaves $5.25 · food cost 19.2%');
      expect(one.marked(tester, 'costs-leaves/TSINGTAO:pitcher'), r'$36.00 would meet your 25%');
      expect(one.says(tester, 'costs-dish/TSINGTAO'), 'Tsingtao · aims for 25%');
      expect(one.says(tester, 'costs-dish/MAITAI'), 'Mai Tai');
    });

    testWidgets('where nothing else aims for anything, only the dish with its own is held to anything', (tester) async {
      await page.pumpCosts(tester, page.CostsHub(costs: one.aimed, aims: {}, dishAims: {'EGGROLL': 35}));
      expect(one.says(tester, 'costs-count'), 'Cost typed for 7 of 11 sizes · 1 over the aim');
      expect(one.says(tester, 'costs-page-note'), endsWith(dishAimsNote));
      expect((one.flag(tester, 'apps'), one.flag(tester, 'mains'), one.flag(tester, 'drinks')), ('1', null, null));
      await page.open(tester, 'apps');
      expect(one.marked(tester, 'costs-leaves/EGGROLL:regular'), r'$5.72 would meet your 35%');
      expect(one.says(tester, 'costs-leaves/WINGS:12pc'), r'Leaves $12.55 · food cost 30.1%');
      expect(one.marked(tester, 'costs-leaves/WINGS:12pc'), '');
    });

    testWidgets('a hub that says no dish\'s own: the page as it was', (tester) async {
      await page.pumpCosts(tester, page.CostsHub(costs: one.aimed, aim: 30, aims: {'drinks': 15}));
      expect(one.says(tester, 'costs-count'), 'Cost typed for 7 of 11 sizes · 4 over the aim');
      expect(one.says(tester, 'costs-page-note'), isNot(contains('A dish that aims')));
      await page.open(tester, 'apps');
      expect(one.says(tester, 'costs-dish/EGGROLL'), 'Egg Roll (2)');
      expect(one.marked(tester, 'costs-leaves/EGGROLL:regular'), r'$6.67 would meet your 30%');
    });

    for (final (name, size, scale) in [
      ('a desk screen', const Size(1400, 1000), 1.0),
      ('a phone', const Size(390, 2200), 1.0),
      ('a small phone with large type', const Size(320, 4200), 1.6),
    ]) {
      testWidgets('nothing moves when a mark comes or goes for a dish with its own, on $name', (tester) async {
        await page.pumpCosts(
          tester,
          page.CostsHub(aim: 30, aims: {}, dishAims: {'GTC': 9}),
          size: size,
          scale: scale,
        );
        expect(tester.takeException(), isNull);
        await page.open(tester, 'mains');
        expect(one.says(tester, 'costs-dish/GTC'), "General Tso's Chicken · aims for 9%");
        const lines = [
          'costs-dish/GTC',
          'costs-row/GTC:lunch',
          'costs/GTC:lunch',
          'costs-row/GTC:pint',
          'costs-row/GTC:quart',
          'costs-category:mains',
          'costs-category-over:mains',
          'costs-category-count:mains',
          'costs-category:drinks',
          'costs-category-over:drinks',
          'costs-search',
          'costs-missing',
          'costs-back',
        ];
        final where = page.stand(tester, lines);
        for (final text in ['1', '1.07', '1.08', '9', '11.95', '', '.', '1.08', '11.9']) {
          await tester.enterText(key('costs/GTC:lunch'), text);
          await tester.pumpAndSettle();
          expect(page.stand(tester, lines), where, reason: 'after "$text"');
          if (text != '.') one.whole(tester, 'costs-leaves/GTC:lunch');
        }
        // the room kept is that of the dish's own number, which asks a higher price than the restaurant's
        expect(one.marked(tester, 'costs-leaves/GTC:lunch'), r'$132.23 would meet your 9%');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a dish\'s own page holds it to its own number', (tester) async {
      await page.pumpCosts(
        tester,
        page.CostsHub(costs: one.aimed, aim: 30, aims: {'drinks': 15}, dishAims: {'TSINGTAO': 25}),
        page: false,
      );
      // (the pages ahead of the dishes put the drinks under the button that adds a dish: scrolled clear of it)
      await tester.ensureVisible(find.text('DRINKS'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('DRINKS'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tsingtao'));
      await tester.pumpAndSettle();
      expect(one.says(tester, 'TSINGTAO:bottle/leaves'), r'Leaves $5.25 · food cost 19.2%');
      expect(one.marked(tester, 'TSINGTAO:bottle/leaves'), '');
      expect(one.marked(tester, 'TSINGTAO:pitcher/leaves'), r'$36.00 would meet your 25%');
    });
  });

  group('Dishes sold', () {
    testWidgets('a dish over its own number says that number, and one within its own says what it aims for', (
      tester,
    ) async {
      await pumpOwn(tester);
      // by how many sold, a line says nothing of what a dish costs
      expect(sold.row(tester, 'dish-row:SPRING').join(' '), isNot(contains('aims for')));
      await sold.tapKey(tester, 'dishes-advice');
      expect(
        one.markedIn(tester, 'dish-row:WINGS'),
        r'food cost 50.2%, over your 45%: $14.45 each would meet it (sold at $12.95)',
      );
      // at 80.0% the spring roll is far over everybody else's 30%, and within its own: no mark, and why
      expect(one.markedIn(tester, 'dish-row:SPRING'), '');
      expect(sold.row(tester, 'dish-row:SPRING').join(' '), endsWith(' · aims for 85%'));
      // the others are held to the restaurant's, and say nothing of a number where they are within it
      expect(one.markedIn(tester, 'dish-row:PLATTER'), contains('over your 30%'));
      expect(sold.row(tester, 'dish-row:EGGROLL').join(' '), isNot(contains('aims for')));
      // a dish over its own says the number once, in the mark
      expect(sold.row(tester, 'dish-row:WINGS').join(' '), isNot(contains('aims for')));
      // by what each leaves, the line says the food cost already
      await sold.tapKey(tester, 'dishes-advice');
      await sold.tapKey(tester, 'dishes-by:left');
      expect(one.markedIn(tester, 'dish-row:WINGS'), r'over your 45%: $14.45 each would meet it (sold at $12.95)');
      expect(sold.row(tester, 'dish-row:SPRING').join(' '), endsWith('food cost 80.0% · aims for 85%'));
    });

    testWidgets('the head names no one number where a dish goes by its own, and the note says whose counts', (
      tester,
    ) async {
      await pumpOwn(tester);
      expect(sold.row(tester, 'dishes-left').join(' '), isNot(contains('you aim for')));
      // (the spring roll is over nothing now: the wings, the platter and General Tso's quart)
      expect(one.shown(tester), '14 dishes · 3 on the menu sold none · 3 over the aim');
      expect(find.descendant(of: key('dishes-over-aim'), matching: find.text('Over the aim')), findsOneWidget);
      expect(
        advice.note(tester),
        contains(
          'over what you aim for: the dish\'s own percent where it has one (Location settings, Food cost for each '
          'category), and your 30% otherwise',
        ),
      );
      await sold.tapKey(tester, 'dishes-over-aim');
      expect(sold.listed(tester), isNot(contains('Spring roll')));
      expect(sold.listed(tester), containsAll(['Chicken wings', 'Pu pu platter', "General Tso's Chicken"]));
      // the category of the two has no one number either; another category says the restaurant's
      await sold.tapKey(tester, 'dishes-over-aim');
      await sold.tapKey(tester, 'dishes-category');
      await sold.tapKey(tester, 'dishes-category:dinner:sides');
      expect(one.shown(tester), endsWith(' · 2 over the aim'));
      await sold.tapKey(tester, 'dishes-category');
      await sold.tapKey(tester, 'dishes-category:dinner:chefs');
      expect(one.shown(tester), endsWith(' · 1 over your 30%'));
    });

    testWidgets('with a category\'s own as well, the note says the dish\'s counts first', (tester) async {
      await pumpOwn(tester, bar: true);
      expect(
        advice.note(tester),
        contains(
          'the dish\'s own percent where it has one, else the percent of its category where the category has its '
          'own (Location settings, Food cost for each category), and your 30% otherwise',
        ),
      );
      await sold.tapKey(tester, 'dishes-advice');
      expect(one.markedIn(tester, 'dish-row:TSINGTAO'), contains('over your 15%'));
      expect(one.markedIn(tester, 'dish-row:WINGS'), contains('over your 45%'));
    });

    testWidgets('a hub that says no dish\'s own: the list as it was', (tester) async {
      await one.pumpAimed(tester);
      expect(find.descendant(of: key('dishes-over-aim'), matching: find.text('Over 30%')), findsOneWidget);
      expect(advice.note(tester), isNot(contains('the dish\'s own percent')));
      await sold.tapKey(tester, 'dishes-advice');
      expect(find.textContaining('aims for'), findsNothing);
    });

    testWidgets('on a small phone at large type, in the dark too, a dish that says what it aims for fits', (
      tester,
    ) async {
      for (final dark in [false, true]) {
        final t = await terminal(tester);
        t.hub.dishes = {sold.theWeek: ownWeek(), '': sold.today()};
        tester.view.physicalSize = const Size(320, 4800);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? ThemeData.dark() : ThemeData.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.6)),
              child: child!,
            ),
            home: DishesScreen(api: t.api, token: 'tok-admin', now: () => sold.at(21)),
          ),
        );
        await tester.pumpAndSettle();
        await sold.tapKey(tester, 'dishes-by:left');
        expect(tester.takeException(), isNull);
        expect(sold.row(tester, 'dish-row:SPRING').join(' '), contains('aims for 85%'));
      }
    });
  });

  group('a dish week after week', () {
    testWidgets('the note says the dish aims for its own, and a row over it says that number', (tester) async {
      await weeks.pumpWeeks(tester, ofDish: {'GTC': chickenOwnWeeks(), 'EGGROLL': weeks.eggRollWeeks()});
      await weeks.openDish(tester, 'GTC');
      expect(
        weeks.said(tester, 'weeks-note'),
        endsWith(
          ' This dish aims for a food cost of its own, 27% (Location settings, Food cost for each category): every '
          'week holds it and its sizes to that.',
        ),
      );
      // (the restaurant aims for 30%: the rows are held to the dish's 27%)
      expect(weeks.rows(tester)[1].join(' '), contains('over your 27%'));
      expect(weeks.rows(tester)[0].join(' '), contains('over your 27%'));
      await weeks.pickSize(tester, 'GTC:quart');
      expect(weeks.rows(tester)[0].join(' '), contains('over your 27%'));
      expect(weeks.said(tester, 'weeks-note'), contains('of its own, 27%'));
    });

    testWidgets('a dish that goes by its category\'s or the restaurant\'s says nothing of its own', (tester) async {
      await weeks.pumpWeeks(tester);
      await weeks.openDish(tester, 'EGGROLL');
      expect(weeks.said(tester, 'weeks-note'), isNot(contains('of its own')));
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await weeks.openDish(tester, 'GTC');
      expect(weeks.said(tester, 'weeks-note'), isNot(contains('of its own')));
    });
  });
}
