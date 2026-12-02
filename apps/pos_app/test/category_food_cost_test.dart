import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/dishes_report.dart';
import 'package:pos_app/screens/dishes_screen.dart';
import 'package:pos_app/screens/span_report.dart';

import 'cost_per_dish_test.dart' show costs;
import 'dishes_advice_test.dart' as advice;
import 'dishes_report_test.dart' as sold;
import 'food_cost_aim_test.dart' as one;
import 'food_cost_categories_test.dart' as own;
import 'hub.dart';

/// A category's food cost as a whole (docs/food-cost-aim.md, "A category as a whole"): the hub holds
/// everything a category sold in the days read, as one food cost, against the number its dishes go by, says
/// by how much money it is over, and gives each category held its place, the furthest over first. These tests
/// are about Dishes sold saying it: the count on the button of the categories, the list of categories in the
/// order of the menu and by food cost, that the buttons between the two never move, and that an answer with
/// none of it reads as it always did.

Finder key(String name) => find.byKey(ValueKey(name));

/// What the hub says of a category it held as a whole.
Map<String, dynamic> whole(int aim, int place, [String? overBy]) => {
  'whole': {'aim_percent': aim, 'place': place, 'over_by': ?overBy},
};

/// The week of `food_cost_categories_test.dart` (the location aims for [rest], Beer for 15% of its own; with
/// [bar] false no category has its own) on a hub that holds each category as a whole. The appetizers cost
/// 560.00 of the 1,391.50 that 200 of their 240 sold for, 40.2%; the chef's specials 213.20 of 725.40, a cost
/// for 52 of 102, 29.4%; the beers 120.00 of 624.00, 19.2%. The rolls have no cost and the cocktails sold
/// none.
Map<String, dynamic> heldWeek({int? rest = 30, bool bar = true}) {
  final report = bar ? own.barWeek(rest: rest) : one.aimedWeek(aim: rest!);
  final categories = (report['categories'] as List).cast<Map<String, dynamic>>();
  Map<String, dynamic> of(String code) => categories.firstWhere((row) => row['code'] == code);
  of('sides').addAll(costs('560.00', 200, '1391.50', '831.50', '40.2'));
  of('chefs').addAll(costs('213.20', 52, '725.40', '512.20', '29.4'));
  of('beer').addAll(costs('120.00', 96, '624.00', '504.00', '19.2'));
  if (rest != null) {
    of('sides').addAll(whole(rest, 1, '142.55'));
    of('chefs').addAll(whole(rest, bar ? 3 : 2));
  }
  if (bar) {
    of('beer').addAll(whole(15, rest == null ? 1 : 2, '26.40'));
  } else {
    of('beer').addAll(whole(rest!, 3));
  }
  return report;
}

Future<sold.Dishes> pumpHeld(WidgetTester tester, {Map<String, dynamic>? week, Size size = const Size(1100, 3600)}) =>
    sold.pumpDishes(tester, size: size, dishes: {sold.theWeek: week ?? heldWeek(), '': sold.today()});

/// The count on the corner of the button of the categories; null where it carries none.
String? mark(WidgetTester tester) {
  if (key('dishes-category-mark').evaluate().isEmpty) return null;
  final badge = tester.widget<Badge>(key('dishes-category-mark'));
  expect(badge.isLabelVisible, isTrue);
  return (badge.label! as Text).data;
}

/// The categories of the sheet, top to bottom, by the id each is picked with.
List<String> sheet(WidgetTester tester) => [
  for (final element in find.byWidgetPredicate((w) => w.key is ValueKey<String>).evaluate())
    if ((element.widget.key! as ValueKey<String>).value case final String id when id.startsWith('dishes-category:'))
      id.substring('dishes-category:'.length),
];

/// Whether the row of a category is written strong: the one the list is showing.
bool strong(WidgetTester tester, String id) => tester
    .widget<ReportLine>(find.descendant(of: key('dishes-category:$id'), matching: find.byType(ReportLine)))
    .strong;

void main() {
  group('what the app reads', () {
    test('what the hub says of a category as a whole', () {
      final report = DishesReport.fromJson(heldWeek());
      CategoryWhole? of(String id) => report.categories.firstWhere((category) => category.id == id).whole;
      final apps = of('dinner:sides')!, chefs = of('dinner:chefs')!, beer = of('drinks:beer')!;
      expect((apps.aimPercent, apps.place, apps.overBy, apps.over), (30, 1, '142.55', true));
      expect((beer.aimPercent, beer.place, beer.overBy, beer.over), (15, 2, '26.40', true));
      expect((chefs.aimPercent, chefs.place, chefs.overBy, chefs.over), (30, 3, null, false));
      for (final id in ['dinner:rolls', 'drinks:cocktails', ':']) {
        expect(of(id), isNull, reason: id);
      }
      expect((report.holdsWholes, report.wholesOver), (true, 2));
      expect(overWholeWords(apps), r'over your 30% by $142.55');
      expect(overWholeWords(beer), r'over your 15% by $26.40');
    });

    test('by food cost: the categories held in the places the hub gave them, then the rest as the menu has them', () {
      final report = DishesReport.fromJson(heldWeek());
      const byMenu = ['dinner:sides', 'dinner:chefs', 'dinner:rolls', 'drinks:beer', 'drinks:cocktails', ':'];
      expect([for (final category in report.categories) category.id], byMenu);
      expect(
        [for (final category in report.byFoodCost) category.id],
        ['dinner:sides', 'drinks:beer', 'dinner:chefs', 'dinner:rolls', 'drinks:cocktails', ':'],
      );
      // the places are the hub's: this app holds nothing against anything itself
      final turned = heldWeek();
      final rows = (turned['categories'] as List).cast<Map<String, dynamic>>();
      rows.firstWhere((row) => row['code'] == 'chefs').addAll(whole(30, 1));
      rows.firstWhere((row) => row['code'] == 'sides').addAll(whole(30, 3, '142.55'));
      expect([for (final category in DishesReport.fromJson(turned).byFoodCost) category.id].take(3), [
        'dinner:chefs',
        'drinks:beer',
        'dinner:sides',
      ]);
    });

    test('an answer with none of it, or with it in no way this app knows, holds no category', () {
      final older = DishesReport.fromJson(own.barWeek());
      expect((older.holdsWholes, older.wholesOver), (false, 0));
      expect([for (final c in older.byFoodCost) c.id], [for (final c in older.categories) c.id]);
      for (final said in <Object?>[
        null,
        'yes',
        true,
        30,
        <Object?>[],
        {'aim_percent': 30},
        {'place': 1},
        {'aim_percent': '30', 'place': 1},
        {'aim_percent': 30, 'place': '1'},
      ]) {
        expect(CategoryWhole.of(said), isNull, reason: '$said');
      }
      // money this app cannot read is no money over: the category is held, and is not said to be over
      final odd = CategoryWhole.of({'aim_percent': 30.0, 'place': 2.0, 'over_by': 5})!;
      expect((odd.aimPercent, odd.place, odd.overBy, odd.over), (30, 2, null, false));
    });
  });

  group('the button of the categories', () {
    testWidgets('counts the categories over the number they are held to', (tester) async {
      await pumpHeld(tester);
      expect(mark(tester), '2');
      // read aloud as what it counts
      final label = tester.widget<Badge>(key('dishes-category-mark')).label! as Text;
      expect(label.semanticsLabel, '2 categories over the food cost aimed for');
      // the one category shown changes nothing of it: it counts them all
      await sold.tapKey(tester, 'dishes-category');
      await sold.tapKey(tester, 'dishes-category:dinner:chefs');
      expect(sold.row(tester, 'dishes-category'), ["Chef's Specials", '2']);
      expect(mark(tester), '2');
    });

    testWidgets('carries nothing where none is over, and where the hub held none', (tester) async {
      final within = heldWeek(rest: 45);
      for (final row in (within['categories'] as List).cast<Map<String, dynamic>>()) {
        if (row['whole'] case final Map<String, dynamic> said) {
          said
            ..remove('over_by')
            ..['aim_percent'] = 45;
        }
      }
      await pumpHeld(tester, week: within);
      expect(mark(tester), isNull);
      expect(sold.row(tester, 'dishes-category'), ['All dishes']);
      // a hub from before it held a category
      await pumpHeld(tester, week: own.barWeek());
      expect(mark(tester), isNull);
      // one category over
      await pumpHeld(tester, week: heldWeek(rest: null));
      expect(mark(tester), '1');
      expect(
        (tester.widget<Badge>(key('dishes-category-mark')).label! as Text).semanticsLabel,
        '1 category over the food cost aimed for',
      );
    });

    testWidgets('is as wide and as high with the count as without, and its name starts where it did', (tester) async {
      for (final size in [const Size(320, 568), const Size(390, 844), const Size(1100, 800)]) {
        await pumpHeld(tester, week: own.barWeek(), size: size);
        final name = find.descendant(of: key('dishes-category'), matching: find.text('All dishes'));
        final plain = (tester.getRect(key('dishes-category')), tester.getRect(key('dishes-find')));
        final words = tester.getRect(name), icon = tester.getRect(find.byIcon(Icons.filter_list));
        await pumpHeld(tester, size: size);
        expect(mark(tester), '2');
        expect((tester.getRect(key('dishes-category')), tester.getRect(key('dishes-find'))), plain, reason: '$size');
        expect(tester.getRect(find.byIcon(Icons.filter_list)), icon, reason: '$size');
        expect(
          (tester.getRect(name).topLeft, tester.getRect(name).height),
          (words.topLeft, words.height),
          reason: '$size',
        );
      }
    });

    for (final (name, size, scale) in [
      ('a small phone at large type', const Size(320, 568), 1.6),
      ('a small phone', const Size(320, 568), 1.0),
      ('a phone at large type', const Size(390, 844), 1.6),
      ('a tablet', const Size(1100, 800), 1.0),
    ]) {
      testWidgets('the count stands in the button, after its name and over none of it, on $name', (tester) async {
        // two categories over, and a hundred and twenty
        for (final over in [2, 120]) {
          final week = heldWeek();
          final categories = (week['categories'] as List).cast<Map<String, dynamic>>();
          week['categories'] = [
            ...categories,
            for (var n = 2; n < over; n++)
              {...categories.first, 'code': 'more$n', 'name': 'More $n', ...whole(30, n + 2, '1.00')},
          ];
          final t = await terminal(tester);
          t.hub.dishes = {sold.theWeek: week};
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
          await tester.ensureVisible(key('dishes-category'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(mark(tester), over == 2 ? '2' : '99+');
          final count = tester.getRect(key('dishes-category-mark'));
          final button = tester.getRect(key('dishes-category'));
          final words = tester.getRect(find.descendant(of: key('dishes-category'), matching: find.text('All dishes')));
          final reason = '$over over: the count $count, the button $button, its words $words';
          // whole inside the button, after the words, and the words keep room to say something
          expect(button.contains(count.topLeft) && button.contains(count.bottomRight), isTrue, reason: reason);
          expect(count.left >= words.right && words.width > 20, isTrue, reason: reason);
          // at the button's end, wherever its name ends
          expect(count.right, button.right - 12, reason: reason);
          expect(count.overlaps(tester.getRect(find.byIcon(Icons.filter_list))), isFalse, reason: reason);
          // a tap on the count is a tap on the button
          await tester.tapAt(count.center);
          await tester.pumpAndSettle();
          expect(key('dishes-categories'), findsOneWidget);
        }
      });
    }
  });

  group('the list of categories', () {
    testWidgets('in the order of the menu, a category over its number says so and the others read as before', (
      tester,
    ) async {
      await pumpHeld(tester);
      await sold.tapKey(tester, 'dishes-category');
      expect(sheet(tester), [
        'all',
        'dinner:sides',
        'dinner:chefs',
        'dinner:rolls',
        'drinks:beer',
        'drinks:cocktails',
        ':',
      ]);
      expect(sold.row(tester, 'dishes-category:all'), ['All dishes', '14 dishes', '499×', r'$4,759.15']);
      // (what it is over by runs under the figures too: it is long for a phone)
      expect(sold.row(tester, 'dishes-category:dinner:sides'), [
        'Appetizers',
        '240×',
        r'$1,669.50',
        r'5 dishes · food cost 40.2%, over your 30% by $142.55',
      ]);
      expect(one.markedIn(tester, 'dishes-category:dinner:sides'), r'food cost 40.2%, over your 30% by $142.55');
      expect(one.markedIn(tester, 'dishes-category:drinks:beer'), r'food cost 19.2%, over your 15% by $26.40');
      // within its number: not a word more than before
      expect(sold.row(tester, 'dishes-category:dinner:chefs'), ["Chef's Specials", '4 dishes', '102×', r'$1,492.70']);
      expect(sold.row(tester, 'dishes-category:dinner:rolls'), ['Rolls', '1 dish', '61×', r'$972.95']);
      // each menu still stands over its categories
      final words = sold.row(tester, 'dishes-categories');
      expect(words.indexOf('Dinner'), lessThan(words.indexOf('Appetizers')));
      expect(words.indexOf('Drinks'), greaterThan(words.indexOf('Rolls')));
      expect(find.byKey(const ValueKey('dishes-categories-note')), findsNothing);
    });

    testWidgets('by food cost: the furthest over its number first, each with its food cost and what it is of', (
      tester,
    ) async {
      await pumpHeld(tester);
      await sold.tapKey(tester, 'dishes-category');
      await sold.tapKey(tester, 'dishes-categories-by:cost');
      expect(sheet(tester), [
        'all',
        'dinner:sides',
        'drinks:beer',
        'dinner:chefs',
        'dinner:rolls',
        'drinks:cocktails',
        ':',
      ]);
      // all the dishes: no one number where the categories do not all go by one
      expect(sold.row(tester, 'dishes-category:all'), [
        'All dishes',
        '32.6%',
        r'sold for $2,740.90 · cost $893.20 · a cost for 348 of 499',
      ]);
      expect(sold.row(tester, 'dishes-category:dinner:sides'), [
        'Appetizers',
        '40.2%',
        r'Dinner · over your 30% by $142.55 · sold for $1,391.50 · cost $560.00 · a cost for 200 of 240',
      ]);
      expect(one.markedIn(tester, 'dishes-category:dinner:sides'), r'over your 30% by $142.55');
      expect(sold.row(tester, 'dishes-category:drinks:beer'), [
        'Beer',
        '19.2%',
        r'Drinks · over your 15% by $26.40 · sold for $624.00 · cost $120.00',
      ]);
      // within its number: the number, and nothing marked
      expect(sold.row(tester, 'dishes-category:dinner:chefs'), [
        "Chef's Specials",
        '29.4%',
        r'Dinner · you aim for 30% · sold for $725.40 · cost $213.20 · a cost for 52 of 102',
      ]);
      expect(one.markedIn(tester, 'dishes-category:dinner:chefs'), '');
      // nothing to hold: no cost typed, none sold
      expect(sold.row(tester, 'dishes-category:dinner:rolls'), ['Rolls', '–', 'Dinner · no cost typed']);
      expect(sold.row(tester, 'dishes-category:drinks:cocktails'), ['Cocktails', '–', 'Drinks · none sold']);
      expect(sold.row(tester, 'dishes-category::'), ['Off the menu now', '–', 'none sold']);
      // no menu stands over them: they are in one order across the menus
      expect(sold.row(tester, 'dishes-categories'), isNot(contains('Dinner')));
      expect(tester.widget<Text>(key('dishes-categories-note')).data, contains('The furthest over its number'));
    });

    testWidgets('a category is picked from either order, and the order asked for is kept', (tester) async {
      await pumpHeld(tester);
      await sold.tapKey(tester, 'dishes-category');
      expect(strong(tester, 'all'), isTrue);
      await sold.tapKey(tester, 'dishes-categories-by:cost');
      expect(strong(tester, 'all'), isTrue);
      await sold.tapKey(tester, 'dishes-category:drinks:beer');
      expect(find.byKey(const ValueKey('dishes-categories')), findsNothing);
      expect(sold.listed(tester), ['Tsingtao', 'Draft beer']);
      expect(sold.row(tester, 'dishes-category'), ['Beer', '2']);
      // opened again it stands as it was left, and says which category the list shows
      await sold.tapKey(tester, 'dishes-category');
      expect(sheet(tester).take(3), ['all', 'dinner:sides', 'drinks:beer']);
      expect(
        (strong(tester, 'drinks:beer'), strong(tester, 'all'), strong(tester, 'dinner:sides')),
        (true, false, false),
      );
      await sold.tapKey(tester, 'dishes-categories-by:menu');
      expect(sheet(tester).take(3), ['all', 'dinner:sides', 'dinner:chefs']);
      expect(strong(tester, 'drinks:beer'), isTrue);
      await sold.tapKey(tester, 'dishes-category:all');
      expect(sold.listed(tester), hasLength(14));
      // the days read again: the order asked for stays
      await sold.tapKey(tester, 'dishes-category');
      await sold.tapKey(tester, 'dishes-categories-by:cost');
      await sold.tapKey(tester, 'dishes-category:all');
      await sold.tapKey(tester, 'dishes-refresh');
      await sold.tapKey(tester, 'dishes-category');
      expect(sheet(tester).take(3), ['all', 'dinner:sides', 'drinks:beer']);
    });

    testWidgets('one number for every dish: all the dishes say it too', (tester) async {
      await pumpHeld(tester, week: heldWeek(bar: false));
      expect(mark(tester), '1');
      await sold.tapKey(tester, 'dishes-category');
      await sold.tapKey(tester, 'dishes-categories-by:cost');
      expect(sheet(tester).take(4), ['all', 'dinner:sides', 'dinner:chefs', 'drinks:beer']);
      expect(sold.row(tester, 'dishes-category:all'), [
        'All dishes',
        '32.6%',
        r'you aim for 30% · sold for $2,740.90 · cost $893.20 · a cost for 348 of 499',
      ]);
      expect(sold.row(tester, 'dishes-category:drinks:beer'), [
        'Beer',
        '19.2%',
        r'Drinks · you aim for 30% · sold for $624.00 · cost $120.00',
      ]);
    });

    testWidgets('where the restaurant aims for nothing, a category with a cost and no number says so', (tester) async {
      await pumpHeld(tester, week: heldWeek(rest: null));
      expect(mark(tester), '1');
      await sold.tapKey(tester, 'dishes-category');
      // in the order of the menu the kitchen reads as before
      expect(sold.row(tester, 'dishes-category:dinner:sides'), ['Appetizers', '5 dishes', '240×', r'$1,669.50']);
      await sold.tapKey(tester, 'dishes-categories-by:cost');
      expect(sheet(tester), [
        'all',
        'drinks:beer',
        'dinner:sides',
        'dinner:chefs',
        'dinner:rolls',
        'drinks:cocktails',
        ':',
      ]);
      expect(sold.row(tester, 'dishes-category:dinner:sides'), [
        'Appetizers',
        '40.2%',
        r'Dinner · no number to aim for · sold for $1,391.50 · cost $560.00 · a cost for 200 of 240',
      ]);
      expect(one.markedIn(tester, 'dishes-category:dinner:sides'), '');
      expect(
        sold.row(tester, 'dishes-category:all').last,
        r'sold for $2,740.90 · cost $893.20 · a cost for 348 of 499',
      );
    });

    testWidgets('with one menu no row names it', (tester) async {
      final week = heldWeek();
      week['categories'] = [
        for (final row in (week['categories'] as List).cast<Map<String, dynamic>>())
          if (row['menu'] != 'drinks') row,
      ];
      await pumpHeld(tester, week: week);
      await sold.tapKey(tester, 'dishes-category');
      await sold.tapKey(tester, 'dishes-categories-by:cost');
      expect(sold.row(tester, 'dishes-category:dinner:sides').last, startsWith('over your 30% by'));
      expect(sold.row(tester, 'dishes-category:dinner:chefs').last, startsWith('you aim for 30%'));
      expect(sold.row(tester, 'dishes-category:dinner:rolls'), ['Rolls', '–', 'no cost typed']);
    });

    testWidgets('a hub that held no category: the list as it always was, with no second order', (tester) async {
      await pumpHeld(tester, week: own.barWeek());
      await sold.tapKey(tester, 'dishes-category');
      expect(find.byType(SegmentedButton<bool>), findsNothing);
      expect(key('dishes-categories-by:cost'), findsNothing);
      expect(sold.row(tester, 'dishes-category:dinner:sides'), ['Appetizers', '5 dishes', '240×', r'$1,669.50']);
      expect(sold.row(tester, 'dishes-category:drinks:beer'), ['Beer', '2 dishes', '96×', r'$624.00']);
      expect(advice.note(tester), isNot(contains('held as a whole')));
      // asked for on days that held some, then other days that hold none: the order of the menu
      final t = await terminal(tester);
      t.hub.dishes = {sold.theWeek: heldWeek(), '': sold.today()};
      tester.view.physicalSize = const Size(1100, 3600);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          home: DishesScreen(api: t.api, token: 'tok-admin', now: () => sold.at(21)),
        ),
      );
      await tester.pumpAndSettle();
      await sold.tapKey(tester, 'dishes-category');
      await sold.tapKey(tester, 'dishes-categories-by:cost');
      await sold.tapKey(tester, 'dishes-category:all');
      await sold.tapKey(tester, 'dishes:today');
      expect(mark(tester), isNull);
      await sold.tapKey(tester, 'dishes-category');
      expect(find.byType(SegmentedButton<bool>), findsNothing);
      expect(sold.row(tester, 'dishes-category:dinner:sides'), ['Appetizers', '2 dishes', '3×', r'$15.95']);
    });

    testWidgets('the note under the list says what a category is held by, only where one is held', (tester) async {
      await pumpHeld(tester);
      expect(
        advice.note(tester),
        allOf(contains('A category is held as a whole too'), contains('the furthest over first')),
      );
      await pumpHeld(tester, week: own.barWeek());
      expect(advice.note(tester), isNot(contains('A category is held as a whole too')));
    });

    for (final (name, size, scale) in [
      ('a small phone at large type', const Size(320, 568), 1.6),
      ('a phone', const Size(390, 844), 1.0),
      ('a phone on its side', const Size(844, 390), 1.0),
      ('a tablet', const Size(1100, 800), 1.0),
    ]) {
      testWidgets('the two buttons stay where they are when the list changes its order, on $name', (tester) async {
        final t = await terminal(tester);
        t.hub.dishes = {sold.theWeek: heldWeek()};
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
        await sold.tapKey(tester, 'dishes-category');
        expect(tester.takeException(), isNull);
        final buttons = tester.getRect(find.byType(SegmentedButton<bool>));
        final list = tester.getRect(key('dishes-categories'));
        // (whole on the screen, and each of the two can be tapped)
        expect(buttons.left >= 0 && buttons.right <= size.width && buttons.top >= 0, isTrue, reason: '$buttons');
        for (final order in ['cost', 'menu', 'cost']) {
          await sold.tapKey(tester, 'dishes-categories-by:$order');
          expect(tester.takeException(), isNull, reason: order);
          expect(tester.getRect(find.byType(SegmentedButton<bool>)), buttons, reason: order);
          expect(tester.getRect(key('dishes-categories')), list, reason: order);
          final picked = tester.widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>)).selected;
          expect(picked, {order == 'cost'});
        }
        // the list runs to its end under them, and its last row can be brought up and picked
        await tester.drag(key('dishes-categories'), const Offset(0, -3000));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.getRect(find.byType(SegmentedButton<bool>)), buttons);
        await sold.tapKey(tester, 'dishes-category::');
        expect(sold.row(tester, 'dishes-category'), ['Off the menu now', '2']);
      });
    }

    testWidgets('the other order is a list from its top, wherever the one before was left', (tester) async {
      await pumpHeld(tester, size: const Size(320, 568));
      await sold.tapKey(tester, 'dishes-category');
      for (final order in ['cost', 'menu']) {
        for (var i = 0; i < 3; i++) {
          await tester.drag(key('dishes-categories'), const Offset(0, -3000));
          await tester.pumpAndSettle();
        }
        final list = find.descendant(of: key('dishes-categories'), matching: find.byType(Scrollable)).first;
        expect(tester.state<ScrollableState>(list).position.pixels, greaterThan(0));
        await sold.tapKey(tester, 'dishes-categories-by:$order');
        final other = find.descendant(of: key('dishes-categories'), matching: find.byType(Scrollable)).first;
        expect(tester.state<ScrollableState>(other).position.pixels, 0, reason: order);
        expect(key('dishes-category:all').hitTestable(), findsOneWidget, reason: order);
      }
    });

    testWidgets('long names and long figures fit a small phone at large type, in the dark too', (tester) async {
      final big = heldWeek();
      big['span'] = {
        ...big['span'] as Map<String, dynamic>,
        'count': 1234567,
        'amount': '12345678.90',
        ...costs('1234567.89', 123456, '12345678.90', '11111111.01', '100.0'),
      };
      for (final row in (big['categories'] as List).cast<Map<String, dynamic>>()) {
        row
          ..['name'] = 'Appetizers and small plates for the whole table to share ${row['code']}'
          ..['menu_name'] = 'The long dinner menu of the house'
          ..['count'] = 1234567
          ..['amount'] = '12345678.90';
        if (row['whole'] case final Map<String, dynamic> said) {
          row.addAll(costs('1234567.89', 123456, '12345678.90', '11111111.01', '100.0'));
          said['aim_percent'] = 99;
          if (said.containsKey('over_by')) said['over_by'] = '1234567.89';
        }
      }
      for (final dark in [false, true]) {
        final t = await terminal(tester);
        t.hub.dishes = {sold.theWeek: big};
        tester.view.physicalSize = const Size(320, 568);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? ThemeData.dark() : null,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.6)),
              child: child!,
            ),
            home: DishesScreen(api: t.api, token: 'tok-admin', now: () => sold.at(21)),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(mark(tester), '2');
        await sold.tapKey(tester, 'dishes-category');
        expect(tester.takeException(), isNull);
        for (final order in ['cost', 'menu', 'cost']) {
          await sold.tapKey(tester, 'dishes-categories-by:$order');
          expect(tester.takeException(), isNull, reason: order);
          for (var i = 0; i < 4; i++) {
            await tester.drag(key('dishes-categories'), const Offset(0, -400));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: '$order, $i');
          }
        }
      }
    });
  });
}
