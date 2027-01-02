import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/dishes_report.dart';
import 'package:pos_app/food_cost_aim.dart';
import 'package:pos_app/menu_admin.dart';
import 'package:pos_app/screens/dishes_screen.dart';
import 'package:pos_app/screens/food_cost_categories_screen.dart';
import 'package:pos_app/screens/menu_costs.dart';
import 'package:pos_app/setting_search.dart';

import 'cost_per_dish_test.dart' show costs;
import 'costs_page_test.dart' as page;
import 'dishes_advice_test.dart' as advice;
import 'dishes_report_test.dart' as sold;
import 'food_cost_aim_test.dart' as one;
import 'hub.dart';
import 'location_rows.dart';
import 'location_search_test.dart' as location;
import 'menu_editor_test.dart' show row;

/// A food cost for each category (docs/food-cost-aim.md, "A category's own"): the bar and the sushi do not
/// cost what the kitchen does, so a category may aim for a percent of its own. Its dishes are held to that,
/// those of a category under it too, and every other dish to the location's. The hub keeps the numbers and
/// holds what sold against them; these tests are about the page they are typed on, what the costs page and
/// Dishes sold then say, that an older hub and an older answer read as before, and that nothing moves.

Finder key(String name) => find.byKey(ValueKey(name));

/// That a line is not cut short at its last line: every word of it is on the screen.
void uncut(WidgetTester tester, String name) =>
    expect(tester.renderObject<RenderParagraph>(key(name)).didExceedMaxLines, isFalse, reason: name);

Map<String, dynamic> category(String code, String name, int sort, {String? parent, bool active = true}) => row(code, {
  'code': code,
  'names': {'en': name},
  'parent': parent,
  'station': 'wok1',
  'sort': sort,
  if (!active) 'active': false,
});

/// The small menu of `costs_page_test.dart` with a bar under its drinks: Beer and Cocktails stand under
/// Drinks, and Sake, which is off, under Cocktails.
Map<String, dynamic> barMenu() {
  final json = page.costsCatalog(costs: one.aimed);
  final catalog = (json['catalog'] as Map).cast<String, dynamic>();
  catalog['category'] = [
    ...(catalog['category'] as List),
    category('beer', 'Beer', 0, parent: 'drinks'),
    category('cocktails', 'Cocktails', 1, parent: 'drinks'),
    category('sake', 'Sake', 0, parent: 'cocktails', active: false),
  ];
  json['catalog'] = catalog;
  return json;
}

/// The categories of [barMenu] as the page lists them.
const listedCodes = ['apps', 'mains', 'drinks', 'beer', 'cocktails', 'sake', 'catering'];

/// The page of a food cost for each category, opened from another page as Location opens it, on a hub that
/// keeps [aim]. What the page hands back when it closes is in [Opened.saved].
class Opened {
  Opened(this.t);
  final Terminal t;
  final saved = <FoodCostAim?>[];
}

Future<Opened> pumpPage(
  WidgetTester tester, {
  FoodCostAim aim = const FoodCostAim(30),
  Size size = const Size(800, 1400),
  double scale = 1,
  void Function(Hub hub)? hub,
}) async {
  final t = await terminal(tester);
  t.hub
    ..adminMenu = barMenu()
    // (a hub that keeps a food cost for a dish says the dishes' own too)
    ..foodCost = {'aim_percent': aim.percent, 'categories': aim.categories, if (aim.keepsDishes) 'dishes': aim.dishes};
  hub?.call(t.hub);
  tester.view.physicalSize = size;
  final opened = Opened(t);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              key: const ValueKey('open-page'),
              onPressed: () async => opened.saved.add(
                await Navigator.of(context).push<FoodCostAim>(
                  MaterialPageRoute(
                    builder: (_) => FoodCostCategoriesScreen(api: t.api, token: 'tok-admin', aim: aim),
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(key('open-page'));
  await tester.pumpAndSettle();
  return opened;
}

TextField box(WidgetTester tester, String code) => tester.widget<TextField>(key('food-cost-category:$code'));
String holds(WidgetTester tester, String code) => box(tester, code).controller!.text;

/// What a box shows in grey while it is empty: what its category goes by.
String? goesBy(WidgetTester tester, String code) => box(tester, code).decoration!.hintText;

/// What the edge of a box says is wrong with it; null where nothing is.
String? wrong(WidgetTester tester, String code) => box(tester, code).decoration!.labelText;

/// Brings the box of a category onto the screen: the page is a list that builds only what is near it.
Future<void> bring(WidgetTester tester, String code) async {
  final box = key('food-cost-category:$code');
  if (box.evaluate().isEmpty) {
    final list = find.descendant(of: find.byType(FoodCostCategoriesScreen), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(box, 100, scrollable: list);
  }
  await tester.ensureVisible(box);
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String code, String text) async {
  await bring(tester, code);
  await tester.enterText(key('food-cost-category:$code'), text);
  await tester.pumpAndSettle();
}

Future<void> save(WidgetTester tester) async {
  await tester.tap(key('food-cost-categories-save'));
  await tester.pumpAndSettle();
}

/// Where every line and every box of the page stands.
List<Rect> places(WidgetTester tester) => [
  for (final code in listedCodes) ...[
    tester.getRect(key('food-cost-category-line:$code')),
    tester.getRect(key('food-cost-category:$code')),
  ],
];

String rowSays(WidgetTester tester) => (tester.widget<ListTile>(key('food-cost-categories')).subtitle! as Text).data!;

/// Location settings with the row of a food cost for each category on the screen.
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
      h.adminMenu = barMenu();
      hub?.call(h);
    },
  );
  await bringUp(tester, 'food-cost-categories');
  return t;
}

Future<void> openRow(WidgetTester tester) async {
  await tester.tap(key('food-cost-categories'));
  await tester.pumpAndSettle();
}

/// The week of `food_cost_aim_test.dart`, where the location aims for 30%, on a hub where Beer aims for 15%
/// of its own: the Tsingtao, at 19.2%, is over that, and the hub says which number each was held to.
Map<String, dynamic> barWeek({int? rest = 30}) {
  final report = rest == null ? advice.sortedWeek() : one.aimedWeek(aim: rest);
  final rows = (report['dishes'] as List).cast<Map<String, dynamic>>();
  rows.firstWhere((row) => row['item'] == 'TSINGTAO').addAll({...one.over('8.34', '6.50'), 'aim_percent': 15});
  final categories = (report['categories'] as List).cast<Map<String, dynamic>>();
  categories.firstWhere((row) => row['code'] == 'beer')['aim_percent'] = 15;
  return report;
}

Future<sold.Dishes> pumpBar(WidgetTester tester, {int? rest = 30}) => sold.pumpDishes(
  tester,
  dishes: {
    sold.theWeek: barWeek(rest: rest),
    '': sold.today(),
  },
);

void main() {
  group('what the app reckons', () {
    test('the hub\'s answer, read: the categories with a percent it would take, and whether it keeps any', () {
      final aim = FoodCostAim.fromJson({
        'aim_percent': 30,
        'categories': {'drinks': 22, 'sushi': 35.0, 'a': 0, 'b': 100, 'c': '22', 'd': 30.5, 'e': null, 'f': true},
      });
      expect((aim.percent, aim.keepsCategories), (30, true));
      expect(aim.categories, {'drinks': 22, 'sushi': 35});
      // a hub from before it says the location's alone
      final older = FoodCostAim.fromJson({'aim_percent': 30});
      expect((older.percent, older.keepsCategories), (30, false));
      expect(older.categories, isEmpty);
      expect(FoodCostAim.fromJson({'aim_percent': 30, 'categories': 'x'}).keepsCategories, isFalse);
      expect(FoodCostAim.fromJson({'aim_percent': null, 'categories': <String, dynamic>{}}).keepsCategories, isTrue);
    });

    test('what is sent: the location\'s alone, or with every category that has its own', () {
      const aim = FoodCostAim(30, {'drinks': 22});
      expect(aim.toJson(), {'aim_percent': 30}); // the box for the one number: the hub keeps the categories
      expect(aim.toJson(withCategories: true), {
        'aim_percent': 30,
        'categories': {'drinks': 22},
        'dishes': <String, int>{},
      });
      expect(const FoodCostAim().toJson(withCategories: true), {
        'aim_percent': null,
        'categories': <String, int>{},
        'dishes': <String, int>{},
      });
    });

    test('two are the same where the percent and every category\'s are', () {
      expect(const FoodCostAim(30, {'drinks': 22}), const FoodCostAim(30, {'drinks': 22}));
      expect(const FoodCostAim(30, {'drinks': 22}).hashCode, const FoodCostAim(30, {'drinks': 22}).hashCode);
      expect(const FoodCostAim(30, {'drinks': 22}) == const FoodCostAim(30, {'drinks': 23}), isFalse);
      expect(const FoodCostAim(30, {'drinks': 22}) == const FoodCostAim(30, {'beer': 22}), isFalse);
      expect(const FoodCostAim(30, {'drinks': 22}) == const FoodCostAim(30), isFalse);
      expect(const FoodCostAim(30) == const FoodCostAim(30, {}, false), isFalse);
    });

    test('what a dish is held to: its category\'s own, else the nearest above with one, else the location\'s', () {
      const aim = FoodCostAim(30, {'drinks': 22, 'beer': 15});
      expect(aim.of(['beer', 'drinks']), 15);
      expect(aim.of(['cocktails', 'drinks']), 22);
      expect(aim.of(['sake', 'cocktails', 'drinks']), 22);
      expect(aim.of(['mains']), 30);
      expect(aim.of(const []), 30);
      expect(
        (aim.ownOf(['beer', 'drinks']), aim.ownOf(['cocktails', 'drinks']), aim.ownOf(['mains'])),
        (true, true, false),
      );
      // the location aims for nothing: a dish of the rest is held against nothing
      const bar = FoodCostAim(null, {'drinks': 22});
      expect((bar.of(['beer', 'drinks']), bar.of(['mains']), bar.none), (22, null, false));
      expect((const FoodCostAim().none, const FoodCostAim(30).none), (true, false));
    });

    test('the line under the row says how many have their own and what the others go by', () {
      expect(
        const FoodCostAim().categoriesSummary,
        'None has its own. Give the bar, the sushi or one dish a percent of its own',
      );
      expect(
        const FoodCostAim(30).categoriesSummary,
        'Every category goes by your 30%. Give the bar, the sushi or one dish its own',
      );
      expect(
        const FoodCostAim(30, {'drinks': 22}).categoriesSummary,
        '1 category aims for its own. The others go by your 30%',
      );
      expect(
        const FoodCostAim(30, {'drinks': 22, 'sushi': 35}).categoriesSummary,
        '2 categories aim for their own. The others go by your 30%',
      );
      expect(
        const FoodCostAim(null, {'drinks': 22}).categoriesSummary,
        '1 category aims for its own. The others are held against nothing',
      );
    });

    test('the page lists a category, then the ones under it, each a step in', () {
      List<(String, int)> listed(Map<String, dynamic> menu) => [
        for (final (:category, :depth) in categoriesInOrder(MenuCatalog.fromJson(menu))) ('${category['code']}', depth),
      ];
      expect(listed(barMenu()), [
        ('apps', 0),
        ('mains', 0),
        ('drinks', 0),
        ('beer', 1),
        ('cocktails', 1),
        ('sake', 2),
        ('catering', 0),
      ]);
      // one whose category above is not in the menu stands at the top, and two under one another are listed
      // all the same
      final odd = barMenu();
      final categories = ((odd['catalog'] as Map)['category'] as List).cast<Map<String, dynamic>>();
      categories.firstWhere((c) => c['code'] == 'beer')['parent'] = 'gone';
      categories.firstWhere((c) => c['code'] == 'apps')['parent'] = 'mains';
      categories.firstWhere((c) => c['code'] == 'mains')['parent'] = 'apps';
      expect(listed(odd).toSet(), {
        ('drinks', 0),
        ('cocktails', 1),
        ('sake', 2),
        ('beer', 0),
        ('catering', 0),
        ('apps', 0),
        ('mains', 0),
      });
      expect(listed(odd), hasLength(7));
    });

    test('the costs page counts each category\'s sizes over what it is held to', () {
      final catalog = MenuCatalog.fromJson(page.costsCatalog(costs: one.aimed));
      final listed = costCategories(catalog);
      const aim = FoodCostAim(30, {'drinks': 15});
      expect(
        [for (final c in listed) (c.code, c.aimOf(aim), c.ownAim(aim), c.overOf(aim))],
        [
          ('apps', 30, false, 2),
          ('mains', 30, false, 0),
          ('drinks', 15, true, 2), // the bottle at 19.2% and the pitcher at 50.0%
        ],
      );
      expect(costsLine(listed, const [], aim), 'Cost typed for 7 of 11 sizes · 4 over the aim');
      expect(longestCostsLine(listed, const [], aim), 'Cost typed for 00 of 00 sizes · 00 over the aim');
      // the location aims for nothing: only the bar's are held against anything
      const bar = FoodCostAim(null, {'drinks': 15});
      expect([for (final c in listed) (c.aimOf(bar), c.overOf(bar))], [(null, 0), (null, 0), (15, 2)]);
      expect(costsLine(listed, const [], bar), 'Cost typed for 7 of 11 sizes · 2 over the aim');
      expect(ownAimWords(15), ' · aims for 15%');
      expect(aimNoteWords(aim), allOf(contains('Food cost for each category'), contains('the others aim for 30%')));
      expect(aimNoteWords(bar), isNot(contains('the others')));
      expect(aimNoteWords(const FoodCostAim(30)), contains('You aim for a food cost of 30%'));
    });

    test('a category under another goes by the one above it until it has its own', () {
      final menu = page.costsCatalog(costs: one.aimed);
      for (final category in ((menu['catalog'] as Map)['category'] as List).cast<Map<String, dynamic>>()) {
        if (category['code'] == 'drinks') category['parent'] = 'mains';
      }
      final listed = costCategories(MenuCatalog.fromJson(menu));
      final drinks = listed.firstWhere((c) => c.code == 'drinks');
      expect(drinks.above, ['mains']);
      expect(
        (drinks.aimOf(const FoodCostAim(30, {'mains': 20})), drinks.ownAim(const FoodCostAim(30, {'mains': 20}))),
        (20, true),
      );
      expect(drinks.aimOf(const FoodCostAim(30, {'mains': 20, 'drinks': 15})), 15);
      expect((drinks.aimOf(const FoodCostAim(30)), drinks.ownAim(const FoodCostAim(30))), (30, false));
    });

    test('what the hub says of a category\'s own in Dishes sold, read', () {
      final report = DishesReport.fromJson(barWeek());
      DishSold named(String item) => report.dishes.firstWhere((dish) => dish.item == item);
      DishCategory of(String code) => report.categories.firstWhere((category) => category.code == code);
      expect((report.aimPercent, report.ownAims, report.aims), (30, true, true));
      expect((named('TSINGTAO').over!.own, named('TSINGTAO').over!.each), (15, '8.34'));
      expect(named('SPRING').over!.own, isNull); // held to the location's
      expect((of('beer').aimPercent, of('sides').aimPercent), (15, null));
      // the one number of the whole list, and of a category
      expect((report.aimOf(null), report.aimOf(of('beer')), report.aimOf(of('sides'))), (null, 15, 30));
      // no category has its own: the list goes by the location's, as it did
      final plain = DishesReport.fromJson(one.aimedWeek());
      expect(
        (plain.ownAims, plain.aims, plain.aimOf(null), plain.aimOf(plain.categories.first)),
        (false, true, 30, 30),
      );
      // the location aims for nothing, the bar for its own
      final bar = DishesReport.fromJson(barWeek(rest: null));
      expect((bar.aimPercent, bar.ownAims, bar.aims, bar.aimOf(null)), (null, true, true, null));
      expect(
        (bar.aimOf(bar.categories.firstWhere((c) => c.code == 'beer')), bar.aimOf(bar.categories.first)),
        (15, null),
      );
      // and nothing at all
      final none = DishesReport.fromJson(advice.sortedWeek());
      expect((none.ownAims, none.aims, none.aimOf(null)), (false, false, null));
      // a number that is no number reads as none
      expect(OverAim.of(const {'over_aim': true, 'aim_each': '8.34', 'aim_percent': '15'})!.own, isNull);
    });

    test('the search of Location settings finds it by what people call it', () {
      for (final typed in ['category', 'bar', 'sushi', 'each category', 'food cost for each category', 'beer']) {
        final found = findSettings(typed, locationSettings).map((entry) => entry.title);
        expect(found, contains('Food cost for each category'), reason: typed);
      }
      // the one number comes first for what names both
      expect(findSettings('food cost', locationSettings).map((entry) => entry.row).take(2), [
        'food-cost-aim',
        'food-cost-categories',
      ]);
    });
  });

  group('the page under Location settings', () {
    testWidgets('every category of the menu has a box, those under another a step in, each saying what it goes by', (
      tester,
    ) async {
      final opened = await pumpPage(tester);
      expect(find.text('Food cost for each category'), findsOneWidget);
      expect(opened.t.hub.adminMenuAsks, 1);
      expect(
        [
          for (final code in listedCodes)
            tester
                .widget<Text>(
                  find.descendant(of: key('food-cost-category-line:$code'), matching: find.bySubtype<Text>()).first,
                )
                .data,
        ],
        ['Appetizers', "Chef's Specials", 'Drinks', 'Beer', 'Cocktails', 'Sake (off)', 'Catering'],
      );
      double left(String code) => tester
          .getTopLeft(find.descendant(of: key('food-cost-category-line:$code'), matching: find.bySubtype<Text>()).first)
          .dx;
      expect(left('beer'), greaterThan(left('drinks')));
      expect(left('sake'), greaterThan(left('beer')));
      expect(left('catering'), left('drinks'));
      // the boxes stand in one line all the same
      expect({for (final code in listedCodes) tester.getRect(key('food-cost-category:$code')).right}, hasLength(1));
      for (final code in listedCodes) {
        expect((holds(tester, code), goesBy(tester, code)), ('', '30'), reason: code);
      }
      expect(
        tester.widget<Text>(key('food-cost-categories-intro')).data,
        contains('A category with an empty box goes by the restaurant\'s 30%.'),
      );
      expect(key('food-cost-categories-save'), findsNothing); // nothing to save yet
    });

    testWidgets('where the restaurant has no number, an empty box goes by none, and the page says so', (tester) async {
      await pumpPage(tester, aim: const FoodCostAim(null, {'drinks': 22}));
      expect((holds(tester, 'drinks'), goesBy(tester, 'apps'), goesBy(tester, 'beer')), ('22', null, '22'));
      expect(
        tester.widget<Text>(key('food-cost-categories-intro')).data,
        contains('held against nothing, because the restaurant has no number yet (Food cost to aim for)'),
      );
    });

    testWidgets('a percent typed is what the categories under it go by at once, and Save sends them all', (
      tester,
    ) async {
      final opened = await pumpPage(tester, aim: const FoodCostAim(30, {'apps': 28}));
      expect(holds(tester, 'apps'), '28');
      await type(tester, 'drinks', '22');
      expect((goesBy(tester, 'beer'), goesBy(tester, 'cocktails'), goesBy(tester, 'sake')), ('22', '22', '22'));
      expect(goesBy(tester, 'mains'), '30');
      expect(saveWaiting(tester), '1 category not saved');
      await type(tester, 'cocktails', '18');
      expect((goesBy(tester, 'beer'), goesBy(tester, 'sake')), ('22', '18'));
      expect(saveWaiting(tester), '2 categories not saved');
      await type(tester, 'apps', '');
      expect(saveWaiting(tester), '3 categories not saved');
      expect(opened.t.hub.foodCostSaves, isEmpty);
      await save(tester);
      expect(opened.t.hub.foodCostSaves.single, {
        'aim_percent': 30,
        'categories': {'drinks': 22, 'cocktails': 18},
        'dishes': <String, dynamic>{},
      });
      expect(opened.t.hub.foodCostAuth, 'Bearer tok-admin'); // with the manager's session
      // the page closes with what the hub keeps
      expect(find.byType(FoodCostCategoriesScreen), findsNothing);
      expect(opened.saved.single, const FoodCostAim(30, {'drinks': 22, 'cocktails': 18}));
    });

    testWidgets('a box takes two digits and nothing else', (tester) async {
      await pumpPage(tester);
      await type(tester, 'drinks', 'a2.2x');
      expect(holds(tester, 'drinks'), '22');
      await type(tester, 'drinks', '227');
      expect(holds(tester, 'drinks'), '22');
    });

    testWidgets('0 is said on the box\'s own edge and in the bar, nothing is sent, and no line moves', (tester) async {
      final opened = await pumpPage(tester);
      await type(tester, 'drinks', '22');
      final before = places(tester);
      await type(tester, 'beer', '0');
      await type(tester, 'apps', '00');
      expect(places(tester), before);
      await save(tester);
      expect(opened.t.hub.foodCostSaves, isEmpty);
      expect(find.byType(FoodCostCategoriesScreen), findsOneWidget);
      expect(saveProblem(tester), 'A food cost is a whole number from 1 to 99, or empty.');
      expect((wrong(tester, 'beer'), wrong(tester, 'apps'), wrong(tester, 'drinks')), ('1 to 99', '1 to 99', null));
      expect(places(tester), before);
      // typed again, the box's edge says nothing more, and still nothing moves
      await type(tester, 'beer', '1');
      expect((wrong(tester, 'beer'), wrong(tester, 'apps')), (null, '1 to 99'));
      expect(places(tester), before);
      await type(tester, 'apps', '');
      await type(tester, 'beer', '15');
      await save(tester);
      expect(opened.t.hub.foodCostSaves.single['categories'], {'drinks': 22, 'beer': 15});
    });

    testWidgets('what the hub does not take, and a hub that does not answer, are said in the bar', (tester) async {
      final opened = await pumpPage(tester);
      await type(tester, 'drinks', '22');
      opened.t.hub.refuseFoodCost = 'a food cost for a category is 1 to 99 percent';
      await save(tester);
      expect(saveProblem(tester), 'a food cost for a category is 1 to 99 percent');
      opened.t.hub
        ..refuseFoodCost = null
        ..foodCostDown = true;
      await save(tester);
      expect(saveProblem(tester), 'The hub is not answering: nothing was saved.');
      expect(find.byType(FoodCostCategoriesScreen), findsOneWidget);
      expect(holds(tester, 'drinks'), '22', reason: 'what was typed is still there');
      opened.t.hub.foodCostDown = false;
      await save(tester);
      expect(find.byType(FoodCostCategoriesScreen), findsNothing);
      expect(opened.saved.single!.categories, {'drinks': 22});
    });

    testWidgets('a menu that could not be read says so, and Try again reads it', (tester) async {
      final opened = await pumpPage(tester, hub: (hub) => hub.adminMenu = null);
      expect(key('food-cost-categories-unread'), findsOneWidget);
      expect(key('food-cost-category:drinks'), findsNothing);
      opened.t.hub.adminMenu = barMenu();
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(key('food-cost-categories-unread'), findsNothing);
      expect(holds(tester, 'drinks'), '');
    });

    testWidgets('a category the menu no longer has loses its number with the next save', (tester) async {
      final opened = await pumpPage(tester, aim: const FoodCostAim(30, {'gone': 40, 'drinks': 22}));
      expect(key('food-cost-category:gone'), findsNothing);
      await type(tester, 'apps', '25');
      await save(tester);
      expect(opened.t.hub.foodCostSaves.single['categories'], {'apps': 25, 'drinks': 22});
    });

    testWidgets('leaving with a box changed asks first; with none changed it does not', (tester) async {
      final opened = await pumpPage(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(FoodCostCategoriesScreen), findsNothing);
      await tester.tap(key('open-page'));
      await tester.pumpAndSettle();
      await type(tester, 'drinks', '22');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Your food costs for the categories are not saved.'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(holds(tester, 'drinks'), '22');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard changes'));
      await tester.pumpAndSettle();
      expect(find.byType(FoodCostCategoriesScreen), findsNothing);
      expect(opened.t.hub.foodCostSaves, isEmpty);
      expect(opened.saved, [null, null]);
    });

    for (final (name, size, scale) in [
      ('a phone', const Size(390, 844), 1.0),
      ('a small phone with large type', const Size(320, 568), 1.6),
      ('a tablet', const Size(1100, 800), 1.0),
    ]) {
      testWidgets('the page fits $name, and Save is in reach', (tester) async {
        final opened = await pumpPage(tester, size: size, scale: scale);
        expect(tester.takeException(), isNull);
        await type(tester, 'drinks', '0');
        await save(tester);
        expect(tester.takeException(), isNull);
        expect(saveProblem(tester), startsWith('A food cost is a whole number'));
        await type(tester, 'drinks', '22');
        await type(tester, 'catering', '35'); // the last line, brought up over the bar
        expect(key('food-cost-category:catering').hitTestable(), findsOneWidget);
        expect(key('food-cost-categories-save').hitTestable(), findsOneWidget);
        await save(tester);
        expect(tester.takeException(), isNull);
        expect(opened.t.hub.foodCostSaves.single['categories'], {'drinks': 22, 'catering': 35});
      });
    }
  });

  group('the row of Location settings', () {
    testWidgets('it says what the hub keeps, opens the page, and says what was saved', (tester) async {
      final t = await pumpRow(
        tester,
        hub: (hub) =>
            hub.foodCost = {'aim_percent': 30, 'categories': <String, dynamic>{}, 'dishes': <String, dynamic>{}},
      );
      expect(find.text('Food cost for each category'), findsOneWidget);
      expect(rowSays(tester), 'Every category goes by your 30%. Give the bar, the sushi or one dish its own');
      await openRow(tester);
      expect(find.byType(FoodCostCategoriesScreen), findsOneWidget);
      await type(tester, 'drinks', '22');
      await save(tester);
      expect(find.byType(FoodCostCategoriesScreen), findsNothing);
      expect(find.text('Food cost for each category saved'), findsOneWidget);
      expect(rowSays(tester), '1 category aims for its own. The others go by your 30%');
      expect(t.hub.foodCost, {
        'aim_percent': 30,
        'categories': {'drinks': 22},
        'dishes': <String, dynamic>{},
      });

      // the one number, saved after it, sends the one number alone, and the hub keeps the categories
      await bringUp(tester, 'food-cost-aim');
      await tester.tap(key('food-cost-aim'));
      await tester.pumpAndSettle();
      await tester.enterText(key('food-cost-aim-box'), '28');
      await tester.tap(key('food-cost-aim-save'));
      await tester.pumpAndSettle();
      expect(t.hub.foodCostSaves.last, {'aim_percent': 28});
      expect(t.hub.foodCost!['categories'], {'drinks': 22});
      expect(rowSays(tester), '1 category aims for its own. The others go by your 28%');

      // and the page opened again holds what was saved, going by the new number
      await bringUp(tester, 'food-cost-categories');
      await openRow(tester);
      expect((holds(tester, 'drinks'), goesBy(tester, 'apps'), goesBy(tester, 'beer')), ('22', '28', '22'));
    });

    testWidgets('with no number anywhere it says none has its own', (tester) async {
      await pumpRow(tester);
      expect(rowSays(tester), 'None has its own. Give the bar, the sushi or one dish a percent of its own');
    });

    testWidgets('a hub that keeps the one number alone, and one from before that: it says so and opens nothing', (
      tester,
    ) async {
      for (final (kept, what) in <(Map<String, dynamic>?, String)>[
        ({'aim_percent': 30}, 'a food cost for each category'),
        (null, 'the food cost to aim for'),
      ]) {
        await tester.pumpWidget(const SizedBox());
        final t = await pumpRow(tester, hub: (hub) => hub.foodCost = kept);
        expect(rowSays(tester), 'This hub is older than $what: update it (sudo hubctl update)');
        await openRow(tester);
        expect(find.byType(FoodCostCategoriesScreen), findsNothing);
        expect(t.hub.adminMenuAsks, 0);
      }
    });

    testWidgets('the search of the screen goes to it', (tester) async {
      await location.pumpLocation(
        tester,
        hub: (hub) {
          location.everything(hub);
          hub.adminMenu = barMenu();
        },
      );
      await location.search(tester, 'each category');
      expect(location.listed(tester).first, 'Food cost for each category');
      await location.pick(tester, 'food-cost-categories');
      expect(find.byType(FoodCostCategoriesScreen), findsOneWidget);
      expect(holds(tester, 'drinks'), '');
    });

    for (final (name, size, scale) in [
      ('a phone', location.phone, 1.0),
      ('a small phone with large type', location.smallPhone, 1.3),
    ]) {
      testWidgets('the row fits $name', (tester) async {
        await pumpRow(
          tester,
          size: size,
          textScale: scale,
          hub: (hub) => hub.foodCost = {
            'aim_percent': 30,
            'categories': {'drinks': 22, 'apps': 28},
          },
        );
        expect(tester.takeException(), isNull);
        expect(rowSays(tester), '2 categories aim for their own. The others go by your 30%');
        await openRow(tester);
        expect(tester.takeException(), isNull);
        await bring(tester, 'drinks');
        expect(holds(tester, 'drinks'), '22');
      });
    }
  });

  group('the page of every cost', () {
    testWidgets('a category with its own says so on its heading, and its sizes are held to that', (tester) async {
      await page.pumpCosts(tester, page.CostsHub(costs: one.aimed, aim: 30, aims: {'drinks': 15}));
      expect(one.says(tester, 'costs-count'), 'Cost typed for 7 of 11 sizes · 4 over the aim');
      expect(one.says(tester, 'costs-page-note'), contains('Location settings, Food cost for each category'));
      expect(one.says(tester, 'costs-page-note'), contains('the others aim for 30%'));
      expect(one.says(tester, 'costs-category-count:drinks'), 'cost for 2 of 3 · aims for 15%');
      expect(one.says(tester, 'costs-category-count:apps'), 'cost for 3 of 3');
      expect((one.flag(tester, 'apps'), one.flag(tester, 'mains'), one.flag(tester, 'drinks')), ('2', null, '2'));
      final spoken = find.descendant(of: key('costs-category-over:drinks'), matching: find.byType(Semantics)).first;
      expect(tester.widget<Semantics>(spoken).properties.label, '2 over your 15%');

      await page.open(tester, 'drinks');
      // 19.2% is within the restaurant's 30% and over the bar's 15%
      expect(
        one.says(tester, 'costs-leaves/TSINGTAO:bottle'),
        r'Leaves $5.25 · food cost 19.2% · $8.34 would meet your 15%',
      );
      expect(one.marked(tester, 'costs-leaves/TSINGTAO:bottle'), r'$8.34 would meet your 15%');
      expect(one.marked(tester, 'costs-leaves/TSINGTAO:pitcher'), r'$60.00 would meet your 15%');
      await page.open(tester, 'apps');
      expect(one.marked(tester, 'costs-leaves/EGGROLL:regular'), r'$6.67 would meet your 30%');
      for (final size in ['TSINGTAO:bottle', 'TSINGTAO:pitcher', 'EGGROLL:regular']) {
        one.whole(tester, 'costs-leaves/$size');
      }
      uncut(tester, 'costs-category-count:drinks');
    });

    testWidgets('where the restaurant aims for nothing, only the category with its own is held to anything', (
      tester,
    ) async {
      await page.pumpCosts(tester, page.CostsHub(costs: one.aimed, aims: {'drinks': 15}));
      expect(one.says(tester, 'costs-count'), 'Cost typed for 7 of 11 sizes · 2 over the aim');
      expect(one.says(tester, 'costs-page-note'), isNot(contains('the others')));
      // every heading keeps the place of a flag, so they stand in one line
      expect((one.flag(tester, 'apps'), one.flag(tester, 'mains'), one.flag(tester, 'drinks')), (null, null, '2'));
      await page.open(tester, 'apps');
      expect(one.says(tester, 'costs-leaves/EGGROLL:regular'), r'Leaves $2.95 · food cost 40.4%');
      expect(one.marked(tester, 'costs-leaves/EGGROLL:regular'), '');
      await page.open(tester, 'drinks');
      expect(one.marked(tester, 'costs-leaves/TSINGTAO:bottle'), r'$8.34 would meet your 15%');
    });

    testWidgets('a category under another goes by the one above it, until it has its own', (tester) async {
      final hub = page.CostsHub(costs: one.aimed, aim: 30, aims: {'mains': 20}, above: {'drinks': 'mains'});
      await page.pumpCosts(tester, hub);
      expect(one.says(tester, 'costs-category-count:drinks'), 'cost for 2 of 3 · aims for 20%');
      expect(one.says(tester, 'costs-category-count:mains'), endsWith(' · aims for 20%'));
      await page.open(tester, 'drinks');
      expect(one.marked(tester, 'costs-leaves/TSINGTAO:bottle'), ''); // 19.2% is within 20%
      expect(one.marked(tester, 'costs-leaves/TSINGTAO:pitcher'), r'$45.00 would meet your 20%');

      await tester.pumpWidget(const SizedBox());
      await page.pumpCosts(
        tester,
        page.CostsHub(costs: one.aimed, aim: 30, aims: {'mains': 20, 'drinks': 15}, above: {'drinks': 'mains'}),
      );
      expect(one.says(tester, 'costs-category-count:drinks'), 'cost for 2 of 3 · aims for 15%');
    });

    for (final (name, size, scale) in [
      ('a desk screen', const Size(1400, 1000), 1.0),
      ('a phone', const Size(390, 2200), 1.0),
      ('a small phone with large type', const Size(320, 4200), 1.6),
    ]) {
      testWidgets('nothing moves when a mark comes or goes in a category with its own, on $name', (tester) async {
        await page.pumpCosts(
          tester,
          page.CostsHub(aim: 30, aims: {'mains': 9}),
          size: size,
          scale: scale,
        );
        await page.open(tester, 'mains');
        const lines = [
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
        expect(one.marked(tester, 'costs-leaves/GTC:lunch'), r'$132.23 would meet your 9%');
        // the heading says its number whole, however many lines that takes, and a second and a third size
        // with a cost take it on to no line more
        expect(one.says(tester, 'costs-category-count:mains'), 'cost for 2 of 5 · aims for 9%');
        uncut(tester, 'costs-category-count:mains');
        await tester.enterText(key('costs/GTC:pint'), '1');
        await tester.pumpAndSettle();
        expect(one.says(tester, 'costs-category-count:mains'), 'cost for 3 of 5 · aims for 9%');
        expect(page.stand(tester, lines), where);
        await tester.enterText(key('costs/GTC:pint'), '');
        await tester.enterText(key('costs/GTC:lunch'), '');
        await tester.pumpAndSettle();
        expect(one.says(tester, 'costs-category-count:mains'), 'cost for 1 of 5 · aims for 9%');
        expect(page.stand(tester, lines), where);
        uncut(tester, 'costs-category-count:mains');
        // the room is that of the longest count the heading can come to say, drawn unseen under it
        final kept = find.descendant(
          of: key('costs-category:mains'),
          matching: find.text('cost for 0 of 0 · aims for 0%'),
        );
        expect(kept, findsOneWidget);
        expect(
          tester.getSize(kept).height,
          greaterThanOrEqualTo(tester.getSize(key('costs-category-count:mains')).height),
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a hub that keeps the one number alone: the page as it was with the one number', (tester) async {
      await page.pumpCosts(tester, page.CostsHub(costs: one.aimed, aim: 30));
      expect(one.says(tester, 'costs-count'), 'Cost typed for 7 of 11 sizes · 3 over your 30%');
      expect(one.says(tester, 'costs-category-count:drinks'), 'cost for 2 of 3');
      expect(one.says(tester, 'costs-page-note'), contains('You aim for a food cost of 30%'));
    });

    testWidgets('the numbers are read again with the menu: after a save the page holds the new ones', (tester) async {
      final hub = page.CostsHub(costs: one.aimed, aim: 30, aims: {});
      await page.pumpCosts(tester, hub);
      expect(one.says(tester, 'costs-count'), 'Cost typed for 7 of 11 sizes · 3 over your 30%');
      hub.aims = {'drinks': 15}; // typed under Location on another device
      await page.open(tester, 'apps');
      await page.type(tester, 'WINGS:6pc', '2.90');
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(one.says(tester, 'costs-count'), 'Cost typed for 7 of 11 sizes · 4 over the aim');
      expect(one.says(tester, 'costs-category-count:drinks'), 'cost for 2 of 3 · aims for 15%');
    });

    testWidgets('a dish\'s own page holds it to its category\'s number', (tester) async {
      await page.pumpCosts(tester, page.CostsHub(costs: one.aimed, aim: 30, aims: {'drinks': 15}), page: false);
      // (the pages ahead of the dishes put the drinks under the button that adds a dish: scrolled clear of it)
      await tester.ensureVisible(find.text('DRINKS'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('DRINKS'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tsingtao'));
      await tester.pumpAndSettle();
      expect(one.says(tester, 'TSINGTAO:bottle/leaves'), r'Leaves $5.25 · food cost 19.2% · $8.34 would meet your 15%');
      expect(one.marked(tester, 'TSINGTAO:bottle/leaves'), r'$8.34 would meet your 15%');
    });
  });

  group('Dishes sold', () {
    testWidgets('a dish over its category\'s own says that number; the others say the restaurant\'s', (tester) async {
      await pumpBar(tester);
      await sold.tapKey(tester, 'dishes-advice');
      expect(
        one.markedIn(tester, 'dish-row:TSINGTAO'),
        r'food cost 19.2%, over your 15%: $8.34 each would meet it (sold at $6.50)',
      );
      expect(
        one.markedIn(tester, 'dish-row:SPRING'),
        r'food cost 80.0%, over your 30%: $6.67 each would meet it (sold at $2.50)',
      );
      // by what each leaves, the line says the food cost already
      await sold.tapKey(tester, 'dishes-advice');
      await sold.tapKey(tester, 'dishes-by:left');
      expect(one.markedIn(tester, 'dish-row:TSINGTAO'), r'over your 15%: $8.34 each would meet it (sold at $6.50)');
    });

    testWidgets('the head names no one number where the categories do not all go by one', (tester) async {
      await pumpBar(tester);
      expect(sold.row(tester, 'dishes-left').join(' '), contains('food cost 32.6%'));
      expect(sold.row(tester, 'dishes-left').join(' '), isNot(contains('you aim for')));
      expect(one.shown(tester), '14 dishes · 3 on the menu sold none · 5 over the aim');
      expect(find.descendant(of: key('dishes-over-aim'), matching: find.text('Over the aim')), findsOneWidget);
      expect(
        advice.note(tester),
        allOf(contains('Location settings, Food cost for each category'), contains('and your 30% otherwise')),
      );
    });

    testWidgets('a category shown says the number its dishes are held to', (tester) async {
      await pumpBar(tester);
      await sold.tapKey(tester, 'dishes-category');
      await sold.tapKey(tester, 'dishes-category:drinks:beer');
      expect(one.shown(tester), '2 dishes · 1 on the menu sold none · 1 over your 15%');
      // the button says the same whichever category is shown
      expect(find.descendant(of: key('dishes-over-aim'), matching: find.text('Over the aim')), findsOneWidget);
      await sold.tapKey(tester, 'dishes-over-aim');
      expect(sold.listed(tester), ['Tsingtao']);
      await sold.tapKey(tester, 'dishes-category');
      await sold.tapKey(tester, 'dishes-category:drinks:cocktails');
      expect(one.shown(tester), 'No dish here is over your 30% in these days.');
      await sold.tapKey(tester, 'dishes-category');
      await sold.tapKey(tester, 'dishes-category:dinner:sides');
      expect(sold.listed(tester), ['Chicken wings', 'Spring roll', 'Pu pu platter']);
      await sold.tapKey(tester, 'dishes-category');
      await sold.tapKey(tester, 'dishes-category:all');
      expect(sold.listed(tester), [
        'Tsingtao',
        "General Tso's Chicken",
        'Chicken wings',
        'Spring roll',
        'Pu pu platter',
      ]);
      expect(one.shown(tester), '5 dishes');
    });

    testWidgets('where the restaurant aims for nothing, only the bar\'s dishes are held to anything', (tester) async {
      await pumpBar(tester, rest: null);
      expect(find.descendant(of: key('dishes-over-aim'), matching: find.text('Over the aim')), findsOneWidget);
      expect(one.shown(tester), '14 dishes · 3 on the menu sold none · 1 over the aim');
      expect(advice.note(tester), contains('and nothing otherwise'));
      await sold.tapKey(tester, 'dishes-advice');
      expect(one.markedIn(tester, 'dish-row:TSINGTAO'), contains('over your 15%'));
      expect(one.markedIn(tester, 'dish-row:SPRING'), '');
      await sold.tapKey(tester, 'dishes-over-aim');
      expect(sold.listed(tester), ['Tsingtao']);
      await sold.tapKey(tester, 'dishes-category');
      await sold.tapKey(tester, 'dishes-category:dinner:sides');
      expect(one.shown(tester), 'No dish here is over the aim in these days.');
    });

    testWidgets('on a small phone at large type the button and the lines fit', (tester) async {
      final big = barWeek();
      for (final dish in (big['dishes'] as List).cast<Map<String, dynamic>>()) {
        if (dish['item'] == 'TSINGTAO') {
          dish.addAll({
            ...costs('1234567.00', 123456, '1234567.89', '0.89', '99.9'),
            ...one.over('123456.78', '123456.77'),
            'aim_percent': 99,
          });
        }
      }
      for (final (size, scale) in [(const Size(320, 568), 1.6), (const Size(390, 844), 1.0)]) {
        final t = await terminal(tester);
        t.hub.dishes = {sold.theWeek: big};
        tester.view.physicalSize = size;
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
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
        await tester.scrollUntilVisible(key('dish-row:TSINGTAO'), 100, scrollable: find.byType(Scrollable).first);
        await tester.ensureVisible(key('dish-row:TSINGTAO'));
        await tester.pumpAndSettle();
        expect(one.markedIn(tester, 'dish-row:TSINGTAO'), contains('over your 99%'));
        expect(tester.takeException(), isNull);
      }
    });
  });
}
