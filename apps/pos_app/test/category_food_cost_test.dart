import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/dishes_report.dart';
import 'package:pos_app/sales_report.dart' show FoodCost;
import 'package:pos_app/screens/dishes_screen.dart';
import 'package:pos_app/screens/span_report.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/words.dart' show together;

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
/// none of it reads as it always did. And, since the hub names them, the dishes that put a category over its
/// number ("The dishes that put a category over"): on a line of their own in the list by food cost.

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

/// [heldWeek] on a hub that says the days before too (docs/food-cost-aim.md, "Beside the days before"): the
/// appetizers' food cost was 37.5% then (it rose to 40.2), the chef's specials' 31.0% (it fell to 29.4), the
/// beers' 19.2% (the same as shown). The cocktails, which sold none this week, had one then; the rolls have
/// none in either. All the dishes together were at 31.9% (now 32.6).
Map<String, dynamic> besideWeek({int? rest = 30, bool bar = true}) {
  final report = heldWeek(rest: rest, bar: bar);
  final categories = (report['categories'] as List).cast<Map<String, dynamic>>();
  Map<String, dynamic> of(String code) => categories.firstWhere((row) => row['code'] == code);
  of('sides').addAll(costs('510.00', 190, '1360.00', '850.00', '37.5', prefix: 'before_'));
  of('chefs').addAll(costs('217.00', 50, '700.00', '483.00', '31.0', prefix: 'before_'));
  of('beer').addAll(costs('115.20', 90, '600.00', '484.80', '19.2', prefix: 'before_'));
  of('cocktails').addAll(costs('30.00', 12, '120.00', '90.00', '25.0', prefix: 'before_'));
  report['before'] = {
    ...report['before'] as Map<String, dynamic>,
    ...costs('872.20', 342, '2734.00', '1861.80', '31.9'),
  };
  return report;
}

/// [besideWeek] on a hub that names the dishes that put a category over its number: of the appetizers, over
/// their 30% by 142.55, the spring rolls (by 71.80), the wings (52.40) and the platter (31.15), and one more
/// dish is over; of the beers, over their 15% by 26.40, the Tsingtao alone.
Map<String, dynamic> namedWeek({int? rest = 30, bool bar = true}) {
  final report = besideWeek(rest: rest, bar: bar);
  final categories = (report['categories'] as List).cast<Map<String, dynamic>>();
  void names(String code, Map<String, dynamic> more) {
    final row = categories.firstWhere((row) => row['code'] == code);
    row['whole'] = <String, dynamic>{...row['whole'] as Map, ...more};
  }

  if (rest != null) {
    names('sides', {
      'over_from': [
        {'item': 'SPRINGROLL', 'name': 'Spring roll', 'over_by': '71.80'},
        {'item': 'WINGS', 'name': 'Chicken wings', 'over_by': '52.40'},
        {'item': 'PUPU', 'name': 'Pu Pu Platter', 'over_by': '31.15'},
      ],
      'over_more': 1,
    });
  }
  if (bar) {
    names('beer', {
      'over_from': [
        {'item': 'TSINGTAO', 'name': 'Tsingtao', 'over_by': '26.40'},
      ],
    });
  }
  return report;
}

/// What the appetizers and the beers of [namedWeek] say of their dishes, as the line under each reads.
final appsFrom =
    'Its dishes over 30%: Spring roll ${together(r'by $71.80 ·')} Chicken wings ${together(r'by $52.40 ·')} '
    'Pu Pu Platter ${together(r'by $31.15 ·')} ${together('and 1 more')}';
final beerFrom = 'Its dish over 15%: Tsingtao ${together(r'by $26.40')}';

/// The line under a category of the sheet that names its dishes; null where it has none.
Text? fromLine(WidgetTester tester, String id) => tester
    .widgetList<Text>(find.descendant(of: key('dishes-category:$id'), matching: find.bySubtype<Text>()))
    .where((text) => (text.data ?? '').startsWith('Its dish'))
    .firstOrNull;

/// The last part of the quieter line under a category of the sheet: its words, their colour and their weight.
({String words, Color? color, FontWeight? weight}) last(WidgetTester tester, String id) {
  final line = tester
      .widgetList<Text>(find.descendant(of: key('dishes-category:$id'), matching: find.bySubtype<Text>()))
      .firstWhere((text) => text.textSpan != null);
  final part = (line.textSpan! as TextSpan).children!.last as TextSpan;
  return (words: part.text ?? '', color: part.style?.color, weight: part.style?.fontWeight);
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

  group('beside the days before', () {
    test('how a food cost stands against the one before, in words', () {
      FoodCost cost(String? percent) => FoodCost(cost: '1.00', sales: '4.00', left: '3.00', count: 1, percent: percent);
      expect(foodCostBeside(cost('19.2'), cost('17.5')), (words: together('up from 17.5%'), up: true));
      expect(foodCostBeside(cost('29.4'), cost('31.0')), (words: together('down from 31.0%'), up: false));
      expect(foodCostBeside(cost('19.2'), cost('19.2')), (words: together('the same as before'), up: null));
      // held as each is shown: a tenth apart is apart
      expect(foodCostBeside(cost('30.1'), cost('30.0')), (words: together('up from 30.0%'), up: true));
      expect(foodCostBeside(cost('29.9'), cost('30.0')), (words: together('down from 30.0%'), up: false));
      // by what they come to, not letter by letter
      expect(foodCostBeside(cost('9.9'), cost('10.0')), (words: together('down from 10.0%'), up: false));
      expect(foodCostBeside(cost('120.5'), cost('95.0')), (words: together('up from 95.0%'), up: true));
      expect(foodCostBeside(cost('0.0'), cost('0.0')), (words: together('the same as before'), up: null));
      // nothing where either is not known: no cost for anything sold, sold for nothing, or words that are
      // no number
      for (final (now, was) in [
        (null, cost('17.5')),
        (cost('19.2'), null),
        (cost(null), cost('17.5')),
        (cost('19.2'), cost(null)),
        (cost('much'), cost('17.5')),
        (cost('19.2'), cost('')),
        (null, null),
      ]) {
        expect(foodCostBeside(now, was), isNull, reason: '${now?.percent} against ${was?.percent}');
      }
      // the words give a line no place to break in
      expect(together('up from 37.5%'), 'up\u00A0from\u00A037.5%');
      for (final was in ['17.5', '19.2', '31.0']) {
        expect(foodCostBeside(cost('19.2'), cost(was))!.words, isNot(contains(' ')), reason: was);
      }
    });

    for (final (name, size, scale) in [
      ('a desk', const Size(1440, 900), 1.0),
      ('a tablet', const Size(1024, 768), 1.0),
      ('a tablet upright', const Size(768, 1024), 1.0),
      ('a phone', const Size(390, 844), 1.0),
      ('a phone at large type', const Size(390, 844), 1.6),
      ('a small phone', const Size(320, 568), 1.0),
      ('a small phone at large type', const Size(320, 568), 1.6),
    ]) {
      testWidgets('what it was before is written on one line, not broken where a line ends, on $name', (tester) async {
        final t = await terminal(tester);
        t.hub.dishes = {sold.theWeek: besideWeek()};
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
        await sold.tapKey(tester, 'dishes-categories-by:cost');
        for (final id in ['all', 'dinner:sides', 'drinks:beer', 'dinner:chefs']) {
          await tester.ensureVisible(key('dishes-category:$id'));
          await tester.pumpAndSettle();
          final words = last(tester, id).words;
          final line = find
              .descendant(of: key('dishes-category:$id'), matching: find.byType(RichText))
              .evaluate()
              .map((element) => element.renderObject! as RenderParagraph)
              .firstWhere((paragraph) => paragraph.text.toPlainText().endsWith(words));
          final from = line.text.toPlainText().length - words.length;
          final boxes = line.getBoxesForSelection(TextSelection(baseOffset: from, extentOffset: from + words.length));
          // (words wider than the whole row, as "the same as before" is in the wide letters of a test at the
          // largest type, begin a line of their own and run on from there)
          final lines = {for (final box in boxes) box.top};
          expect(lines.length == 1 || boxes.first.left < 1, isTrue, reason: '$id: "$words" in $boxes');
          // and whole within the row
          expect(boxes.every((box) => box.left >= 0 && box.right <= line.size.width + 0.01), isTrue, reason: id);
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('by food cost a category says what it was: up in red, down in green, the same in neither', (
      tester,
    ) async {
      await pumpHeld(tester, week: besideWeek());
      await sold.tapKey(tester, 'dishes-category');
      await sold.tapKey(tester, 'dishes-categories-by:cost');
      expect(sold.row(tester, 'dishes-category:dinner:sides'), [
        'Appetizers',
        '40.2%',
        r'Dinner · over your 30% by $142.55 · sold for $1,391.50 · cost $560.00 · a cost for 200 of 240 · ' +
            together('up from 37.5%'),
      ]);
      expect(sold.row(tester, 'dishes-category:drinks:beer'), [
        'Beer',
        '19.2%',
        r'Drinks · over your 15% by $26.40 · sold for $624.00 · cost $120.00 · ' + together('the same as before'),
      ]);
      expect(sold.row(tester, 'dishes-category:dinner:chefs'), [
        "Chef's Specials",
        '29.4%',
        r'Dinner · you aim for 30% · sold for $725.40 · cost $213.20 · a cost for 52 of 102 · ' +
            together('down from 31.0%'),
      ]);
      // all the dishes together say it as well
      expect(sold.row(tester, 'dishes-category:all'), [
        'All dishes',
        '32.6%',
        r'sold for $2,740.90 · cost $893.20 · a cost for 348 of 499 · ' + together('up from 31.9%'),
      ]);
      // nothing where there is no food cost in these days to hold beside it: none typed, or none sold (the
      // cocktails had one in the days before)
      expect(sold.row(tester, 'dishes-category:dinner:rolls'), ['Rolls', '–', 'Dinner · no cost typed']);
      expect(sold.row(tester, 'dishes-category:drinks:cocktails'), ['Cocktails', '–', 'Drinks · none sold']);
      expect(sold.row(tester, 'dishes-category::'), ['Off the menu now', '–', 'none sold']);
      // a food cost that rose is the worse for it: red, and one that fell green; the same is neither
      final context = tester.element(key('dishes-categories'));
      final red = Theme.of(context).colorScheme.error, green = PosColors.of(context).firedText;
      expect(red, isNot(green));
      expect(last(tester, 'dinner:sides'), (words: together('up from 37.5%'), color: red, weight: FontWeight.w600));
      expect(last(tester, 'all'), (words: together('up from 31.9%'), color: red, weight: FontWeight.w600));
      expect(last(tester, 'dinner:chefs'), (words: together('down from 31.0%'), color: green, weight: FontWeight.w600));
      expect(last(tester, 'drinks:beer'), (words: together('the same as before'), color: null, weight: null));
      // what a category is over by is still the one thing marked, and the order is still the hub's
      expect(one.markedIn(tester, 'dishes-category:dinner:sides'), r'over your 30% by $142.55');
      expect(one.markedIn(tester, 'dishes-category:dinner:chefs'), '');
      expect(sheet(tester), [
        'all',
        'dinner:sides',
        'drinks:beer',
        'dinner:chefs',
        'dinner:rolls',
        'drinks:cocktails',
        ':',
      ]);
    });

    testWidgets('in the order of the menu nothing is said of the days before', (tester) async {
      await pumpHeld(tester, week: besideWeek());
      await sold.tapKey(tester, 'dishes-category');
      expect(sold.row(tester, 'dishes-category:all'), ['All dishes', '14 dishes', '499×', r'$4,759.15']);
      expect(sold.row(tester, 'dishes-category:dinner:sides'), [
        'Appetizers',
        '240×',
        r'$1,669.50',
        r'5 dishes · food cost 40.2%, over your 30% by $142.55',
      ]);
      expect(sold.row(tester, 'dishes-category:dinner:chefs'), ["Chef's Specials", '4 dishes', '102×', r'$1,492.70']);
      expect(sold.row(tester, 'dishes-categories').join(' '), isNot(contains('from')));
    });

    testWidgets('a category with no food cost in the days before says nothing of them', (tester) async {
      final week = besideWeek();
      final categories = (week['categories'] as List).cast<Map<String, dynamic>>();
      // the beers sold nothing with a cost then; the chef's specials were given away
      categories.firstWhere((row) => row['code'] == 'beer').removeWhere((name, _) => name.startsWith('before_cost'));
      categories
          .firstWhere((row) => row['code'] == 'chefs')
          .addAll(costs('5.00', 3, '0.00', '-5.00', null, prefix: 'before_'));
      week['before'] = (week['before'] as Map<String, dynamic>)..remove('cost');
      await pumpHeld(tester, week: week);
      await sold.tapKey(tester, 'dishes-category');
      await sold.tapKey(tester, 'dishes-categories-by:cost');
      expect(sold.row(tester, 'dishes-category:drinks:beer'), [
        'Beer',
        '19.2%',
        r'Drinks · over your 15% by $26.40 · sold for $624.00 · cost $120.00',
      ]);
      expect(sold.row(tester, 'dishes-category:dinner:chefs'), [
        "Chef's Specials",
        '29.4%',
        r'Dinner · you aim for 30% · sold for $725.40 · cost $213.20 · a cost for 52 of 102',
      ]);
      expect(sold.row(tester, 'dishes-category:all'), [
        'All dishes',
        '32.6%',
        r'sold for $2,740.90 · cost $893.20 · a cost for 348 of 499',
      ]);
      // the others say theirs as they did
      expect(last(tester, 'dinner:sides').words, together('up from 37.5%'));
    });

    testWidgets('the note at the foot of Dishes sold says the list holds each beside the days before', (tester) async {
      await pumpHeld(tester, week: besideWeek());
      expect(advice.note(tester), contains('the furthest over first, each beside what it was in the days before.'));
      // and nothing of it where the hub held no category
      await pumpHeld(tester, week: own.barWeek());
      expect(advice.note(tester), isNot(contains('days before.')));
    });

    testWidgets('a line where less is better writes up in red and down in green; any other line as it did', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                ReportLine(
                  'a',
                  '1',
                  key: ValueKey('rose'),
                  change: (words: 'up from 1%', up: true),
                  lessIsBetter: true,
                ),
                ReportLine(
                  'b',
                  '1',
                  key: ValueKey('fell'),
                  change: (words: 'down from 3%', up: false),
                  lessIsBetter: true,
                ),
                ReportLine(
                  'c',
                  '1',
                  key: ValueKey('same'),
                  change: (words: 'the same as before', up: null),
                  lessIsBetter: true,
                ),
                ReportLine(
                  'd',
                  '1',
                  key: ValueKey('unjudged'),
                  change: (words: 'up from 1%', up: true),
                  judged: false,
                  lessIsBetter: true,
                ),
                ReportLine('e', '1', key: ValueKey('more'), change: (words: 'up 2%', up: true)),
                ReportLine('f', '1', key: ValueKey('less'), change: (words: 'down 2%', up: false)),
              ],
            ),
          ),
        ),
      );
      Color? ink(String name) {
        final line = tester
            .widgetList<Text>(find.descendant(of: key(name), matching: find.bySubtype<Text>()))
            .firstWhere((text) => text.textSpan != null);
        return ((line.textSpan! as TextSpan).children!.last as TextSpan).style!.color;
      }

      final context = tester.element(key('rose'));
      final red = Theme.of(context).colorScheme.error, green = PosColors.of(context).firedText;
      expect((ink('rose'), ink('fell'), ink('same'), ink('unjudged')), (red, green, null, null));
      expect((ink('more'), ink('less')), (green, red));
    });

    testWidgets('on a small phone at large type, in the dark too, long names with the days before fit', (tester) async {
      final big = besideWeek();
      for (final row in (big['categories'] as List).cast<Map<String, dynamic>>()) {
        row
          ..['name'] = 'Appetizers and small plates for the whole table to share ${row['code']}'
          ..['menu_name'] = 'The long dinner menu of the house'
          ..['count'] = 1234567
          ..['amount'] = '12345678.90';
        if (row['whole'] case final Map<String, dynamic> said) {
          row
            ..addAll(costs('1234567.89', 123456, '12345678.90', '11111111.01', '100.0'))
            ..addAll(costs('1234567.89', 123456, '1234567.89', '0.00', '1000.0', prefix: 'before_'));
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
        await sold.tapKey(tester, 'dishes-category');
        await sold.tapKey(tester, 'dishes-categories-by:cost');
        expect(tester.takeException(), isNull, reason: 'dark: $dark');
        // the first category held: it fell from ten times its sales, written in the green of the theme
        final context = tester.element(key('dishes-categories'));
        final colors = PosColors.of(context);
        final first = sheet(tester)[1];
        expect(last(tester, first).words, together('down from 1000.0%'));
        expect(last(tester, first).color, dark ? colors.firedBorder : colors.firedText);
        // every word of it is on the screen, within the width of the sheet
        final words = tester.getRect(
          find.descendant(of: key('dishes-category:$first'), matching: find.bySubtype<Text>()).last,
        );
        expect(words.left >= 0 && words.right <= 320, isTrue, reason: '$words');
        for (var i = 0; i < 4; i++) {
          await tester.drag(key('dishes-categories'), const Offset(0, -400));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'dark: $dark, $i');
        }
      }
    });
  });

  group('the dishes that put a category over', () {
    test('what the hub says of them, and the line they make', () {
      final report = DishesReport.fromJson(namedWeek());
      CategoryWhole of(String id) => report.categories.firstWhere((category) => category.id == id).whole!;
      final apps = of('dinner:sides'), beer = of('drinks:beer'), chefs = of('dinner:chefs');
      expect(apps.from, [
        (name: 'Spring roll', overBy: '71.80'),
        (name: 'Chicken wings', overBy: '52.40'),
        (name: 'Pu Pu Platter', overBy: '31.15'),
      ]);
      expect((apps.more, apps.overBy), (1, '142.55'));
      expect(beer.from, [(name: 'Tsingtao', overBy: '26.40')]);
      expect(beer.more, 0);
      expect(chefs.from, isEmpty);
      expect((chefs.more, chefs.over), (0, false));
      expect(report.namesOver, isTrue);
      expect(overFromWords(apps), appsFrom);
      expect(overFromWords(beer), beerFrom);
      expect(overFromWords(chefs), '');
      // the order is the hub's: nothing is put in order here
      final turned = CategoryWhole.of({
        'aim_percent': 30,
        'place': 1,
        'over_by': '9.00',
        'over_from': [
          {'name': 'Small', 'over_by': '1.00'},
          {'name': 'Big', 'over_by': '8.00'},
        ],
      })!;
      expect(
        overFromWords(turned),
        'Its dishes over 30%: Small ${together(r'by $1.00 ·')} Big ${together(r'by $8.00')}',
      );
      // one named and more over: they are several
      final more = CategoryWhole.of({
        'aim_percent': 22,
        'place': 1,
        'over_by': '9.00',
        'over_from': [
          {'name': 'Big', 'over_by': '1234.50'},
        ],
        'over_more': 2,
      })!;
      expect(overFromWords(more), 'Its dishes over 22%: Big ${together(r'by $1,234.50 ·')} ${together('and 2 more')}');
    });

    test('an answer that names none, or names them in no way this app knows, names none', () {
      // a hub from before it named any
      final older = DishesReport.fromJson(besideWeek());
      expect(older.namesOver, isFalse);
      for (final category in older.categories) {
        expect(category.whole?.from ?? const [], isEmpty, reason: category.id);
        expect(category.whole?.more ?? 0, 0, reason: category.id);
        if (category.whole case final whole?) expect(overFromWords(whole), '');
      }
      CategoryWhole of(Object? from, [Object? more]) =>
          CategoryWhole.of({'aim_percent': 30, 'place': 1, 'over_by': '9.00', 'over_from': ?from, 'over_more': ?more})!;
      for (final from in <Object?>[
        'Spring roll',
        3,
        true,
        <String, Object?>{'name': 'Spring roll', 'over_by': '1.00'},
      ]) {
        expect(of(from).from, isEmpty, reason: '$from');
      }
      // one of a list that cannot be read is left out, and the others stand
      final part = of([
        'Spring roll',
        {'name': 'No money'},
        {'name': '', 'over_by': '1.00'},
        {'name': 7, 'over_by': '1.00'},
        {'name': 'Money as a number', 'over_by': 1.5},
        {'name': 'Egg roll', 'over_by': '2.00'},
      ]);
      expect(part.from, [(name: 'Egg roll', overBy: '2.00')]);
      // how many more: a whole number above nothing, else none
      expect(
        [
          for (final more in <Object?>[2, 2.0, 0, -1, '2', null, true]) of(const <Object?>[], more).more,
        ],
        [2, 2, 0, 0, 0, 0, 0],
      );
      // only a category over its number names any, whatever is said beside it
      final within = CategoryWhole.of({
        'aim_percent': 30,
        'place': 2,
        'over_from': [
          {'name': 'Spring roll', 'over_by': '1.00'},
        ],
        'over_more': 4,
      })!;
      expect(within.from, isEmpty);
      expect((within.over, within.more), (false, 0));
      expect(overFromWords(within), '');
    });

    testWidgets('by food cost a category over its number says on a line of its own which dishes put it there', (
      tester,
    ) async {
      await pumpHeld(tester, week: namedWeek());
      await sold.tapKey(tester, 'dishes-category');
      await sold.tapKey(tester, 'dishes-categories-by:cost');
      expect(sold.row(tester, 'dishes-category:dinner:sides'), [
        'Appetizers',
        '40.2%',
        r'Dinner · over your 30% by $142.55 · sold for $1,391.50 · cost $560.00 · a cost for 200 of 240 · ' +
            together('up from 37.5%'),
        appsFrom,
      ]);
      expect(sold.row(tester, 'dishes-category:drinks:beer'), [
        'Beer',
        '19.2%',
        r'Drinks · over your 15% by $26.40 · sold for $624.00 · cost $120.00 · ' + together('the same as before'),
        beerFrom,
      ]);
      // a category within its number names none, and neither do all the dishes together
      expect(sold.row(tester, 'dishes-category:dinner:chefs'), [
        "Chef's Specials",
        '29.4%',
        r'Dinner · you aim for 30% · sold for $725.40 · cost $213.20 · a cost for 52 of 102 · ' +
            together('down from 31.0%'),
      ]);
      expect(sold.row(tester, 'dishes-category:all').length, 3);
      for (final id in ['all', 'dinner:chefs', 'dinner:rolls', 'drinks:cocktails', ':']) {
        expect(fromLine(tester, id), isNull, reason: id);
      }
      // it is a quiet line: the small grey of the line above it, with nothing marked and nothing in a colour
      final context = tester.element(key('dishes-categories'));
      final theme = Theme.of(context);
      final line = fromLine(tester, 'dinner:sides')!;
      expect(line.style?.color, theme.colorScheme.onSurfaceVariant);
      expect(
        (line.style?.fontSize, line.style?.fontWeight),
        (theme.textTheme.bodySmall?.fontSize, theme.textTheme.bodySmall?.fontWeight),
      );
      // it stands under the line of the category, as wide as that one, and inside the row that is tapped
      final above = tester.getRect(
        find.descendant(of: key('dishes-category:dinner:sides'), matching: find.bySubtype<Text>()).at(2),
      );
      final words = tester.getRect(find.text(appsFrom));
      expect(words.top >= above.bottom - 0.01, isTrue, reason: '$words under $above');
      expect(words.left, above.left);
      final tapped = tester.getRect(key('dishes-category:dinner:sides'));
      expect(tapped.contains(words.topLeft) && tapped.contains(words.bottomRight - const Offset(1, 1)), isTrue);
      // what the category is over by is still the one thing marked, the days before still stand last on
      // their line, and the order is still the hub's
      expect(one.markedIn(tester, 'dishes-category:dinner:sides'), r'over your 30% by $142.55');
      expect(last(tester, 'dinner:sides').words, together('up from 37.5%'));
      expect(sheet(tester), [
        'all',
        'dinner:sides',
        'drinks:beer',
        'dinner:chefs',
        'dinner:rolls',
        'drinks:cocktails',
        ':',
      ]);
      expect(mark(tester), '2');
    });

    testWidgets('a tap on the line of its dishes picks the category, as a tap on the row does', (tester) async {
      await pumpHeld(tester, week: namedWeek());
      await sold.tapKey(tester, 'dishes-category');
      await sold.tapKey(tester, 'dishes-categories-by:cost');
      await tester.tap(find.text(appsFrom));
      await tester.pumpAndSettle();
      expect(key('dishes-categories'), findsNothing);
      expect(find.descendant(of: key('dishes-category'), matching: find.text('Appetizers')), findsOneWidget);
    });

    testWidgets('in the order of the menu no dish is named', (tester) async {
      await pumpHeld(tester, week: namedWeek());
      await sold.tapKey(tester, 'dishes-category');
      expect(sold.row(tester, 'dishes-category:dinner:sides'), [
        'Appetizers',
        '240×',
        r'$1,669.50',
        r'5 dishes · food cost 40.2%, over your 30% by $142.55',
      ]);
      expect(
        sold.row(tester, 'dishes-category:drinks:beer').last,
        r'2 dishes · food cost 19.2%, over your 15% by $26.40',
      );
      expect(find.textContaining('Its dish'), findsNothing);
      expect(sold.row(tester, 'dishes-categories').join(' '), isNot(contains('Spring roll')));
    });

    testWidgets('with a hub that names none the list by food cost reads as it did', (tester) async {
      await pumpHeld(tester, week: besideWeek());
      await sold.tapKey(tester, 'dishes-category');
      await sold.tapKey(tester, 'dishes-categories-by:cost');
      for (final id in sheet(tester)) {
        expect(sold.row(tester, 'dishes-category:$id').length, 3, reason: id);
        expect(fromLine(tester, id), isNull, reason: id);
      }
      expect(find.textContaining('Its dish'), findsNothing);
    });

    testWidgets('the note at the foot of Dishes sold says a category names its dishes, where one does', (tester) async {
      const says =
          ' One over its percent names the dishes that put it there, each with the money that dish is over by.';
      await pumpHeld(tester, week: namedWeek());
      expect(advice.note(tester), endsWith('each beside what it was in the days before.$says'));
      // not a word of it where no category names any: a hub from before, or a week with none over
      await pumpHeld(tester, week: besideWeek());
      expect(advice.note(tester), endsWith('each beside what it was in the days before.'));
      await pumpHeld(tester, week: own.barWeek());
      expect(advice.note(tester), isNot(contains('names the dishes')));
    });

    for (final (name, size, scale) in [
      ('a desk', const Size(1100, 3600), 1.0),
      ('a tablet', const Size(1024, 768), 1.0),
      ('a tablet upright', const Size(768, 1024), 1.0),
      ('a phone', const Size(390, 844), 1.0),
      ('a phone at large type', const Size(390, 844), 1.6),
      ('a small phone', const Size(320, 568), 1.0),
      ('a small phone at large type', const Size(320, 568), 1.6),
    ]) {
      testWidgets('the money of a dish is never parted from its "by" where a line ends, on $name', (tester) async {
        final t = await terminal(tester);
        t.hub.dishes = {sold.theWeek: namedWeek()};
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
        await sold.tapKey(tester, 'dishes-categories-by:cost');
        for (final (id, words, parts) in [
          ('dinner:sides', appsFrom, [r'by $71.80 ·', r'by $52.40 ·', r'by $31.15 ·', 'and 1 more']),
          ('drinks:beer', beerFrom, [r'by $26.40']),
        ]) {
          await tester.ensureVisible(find.text(words));
          await tester.pumpAndSettle();
          final line = tester.renderObject<RenderParagraph>(
            find.descendant(of: find.text(words), matching: find.byType(RichText)),
          );
          for (final part in parts) {
            final from = words.indexOf(together(part));
            expect(from, isNonNegative, reason: part);
            final boxes = line.getBoxesForSelection(TextSelection(baseOffset: from, extentOffset: from + part.length));
            expect({for (final box in boxes) box.top}.length, 1, reason: '$id: "$part" in $boxes');
            expect(
              // (a line as wide as its words is laid out to a part of a pixel less than they measure)
              boxes.every((box) => box.left >= 0 && box.right <= line.size.width + 1),
              isTrue,
              reason: '$part: $boxes in ${line.size}',
            );
          }
          // the whole line is within the row
          final row = tester.getRect(key('dishes-category:$id')), rect = tester.getRect(find.text(words));
          expect(rect.left >= row.left && rect.right <= row.right + 0.01, isTrue, reason: '$id: $rect in $row');
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a line of the reports says one more quiet line under it only where it is given one', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                ReportLine('a', '1', key: ValueKey('wide'), under: 'under a', underWide: true, below: 'below a'),
                ReportLine('b', '1', key: ValueKey('narrow'), under: 'under b', below: 'below b'),
                ReportLine('c', '1', key: ValueKey('alone'), underWide: true, below: 'below c'),
                ReportLine('d', '1', key: ValueKey('none'), under: 'under d', underWide: true),
                ReportLine('e', '1', key: ValueKey('bare')),
              ],
            ),
          ),
        ),
      );
      List<String> texts(String name) => sold.row(tester, name);
      expect(texts('wide'), ['a', '1', 'under a', 'below a']);
      expect(texts('narrow'), ['b', 'under b', 'below b', '1']);
      expect(texts('alone'), ['c', '1', 'below c']);
      expect(texts('none'), ['d', '1', 'under d']);
      expect(texts('bare'), ['e', '1']);
      // under the quieter line, and written as that one is
      for (final (below, under) in [('below a', 'under a'), ('below b', 'under b')]) {
        expect(tester.getRect(find.text(below)).top >= tester.getRect(find.text(under)).bottom - 0.01, isTrue);
        expect(tester.getRect(find.text(below)).left, tester.getRect(find.text(under)).left);
        final quiet = tester.widget<Text>(find.text(below)).style!;
        final context = tester.element(find.text(below));
        expect(quiet.color, Theme.of(context).colorScheme.onSurfaceVariant);
        expect(quiet.fontSize, Theme.of(context).textTheme.bodySmall!.fontSize);
      }
      // a wide one runs under the figure too; one that is not stays beside it
      expect(tester.getRect(find.text('below a')).top >= tester.getRect(find.text('1').first).bottom - 0.01, isTrue);
    });

    testWidgets('on a small phone at large type, in the dark too, long dishes with much money fit', (tester) async {
      final big = namedWeek();
      for (final row in (big['categories'] as List).cast<Map<String, dynamic>>()) {
        row['name'] = 'Appetizers and small plates for the whole table to share ${row['code']}';
        if (row['whole'] case final Map<String, dynamic> said when said.containsKey('over_by')) {
          said
            ..['aim_percent'] = 99
            ..['over_by'] = '1234567.89'
            ..['over_from'] = [
              for (final n in [1, 2, 3])
                {
                  'item': 'D$n',
                  'name': "General Tso's chicken with broccoli and extra sauce for the whole table number $n",
                  'over_by': '1234567.89',
                },
            ]
            ..['over_more'] = 123;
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
        await sold.tapKey(tester, 'dishes-category');
        await sold.tapKey(tester, 'dishes-categories-by:cost');
        expect(tester.takeException(), isNull, reason: 'dark: $dark');
        final first = sheet(tester)[1];
        final line = fromLine(tester, first)!;
        expect(line.data, startsWith("Its dishes over 99%: General Tso's chicken"));
        expect(line.data, endsWith(together('and 123 more')));
        expect(line.style?.color, Theme.of(tester.element(key('dishes-categories'))).colorScheme.onSurfaceVariant);
        // every word of it is within the width of the sheet
        final words = tester.getRect(find.text(line.data!));
        expect(words.left >= 0 && words.right <= 320, isTrue, reason: '$words');
        for (var i = 0; i < 6; i++) {
          await tester.drag(key('dishes-categories'), const Offset(0, -400));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'dark: $dark, $i');
        }
      }
    });
  });
}
