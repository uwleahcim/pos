import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/dishes_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/screens/today_screen.dart';
import 'package:pos_app/today.dart';
import 'package:pos_app/words.dart' show together;

import 'category_food_cost_test.dart' show appsFrom, namedWeek;
import 'day_report_test.dart' show row;
import 'dishes_report_test.dart' as sold;
import 'hub.dart';
import 'today_test.dart' show card, empty, pumpToday, said, tonight;

/// The food cost on Today (docs/today.md, docs/food-cost-aim.md "On Today"): the food cost of the seven whole
/// days before today against the number aimed for, how many categories are over theirs and which, and the
/// way to the list of categories by food cost in Dishes sold. The hub reckons every figure, from the same
/// report the list reads; these tests are about the card saying what the hub said, being there only where
/// the hub says anything, and the tap opening the list on the very days the hub read.

/// What the hub says of the seven days before Monday the 16th: a food cost of 32.6% where every dish goes by
/// 30, five categories held to it and the appetizers and the beers over it.
Map<String, dynamic> foodCost({
  int? aim = 30,
  List<(String, String, String)> over = const [('sides', 'Appetizers', '142.55'), ('beer', 'Beer', '26.40')],
  int? count,
  int held = 5,
}) => {
  'first': '2026-11-09',
  'last': '2026-11-15',
  'cost_percent': '32.6',
  'aim_percent': ?aim,
  'held': held,
  'over_count': count ?? over.length,
  'over': [
    for (final (code, name, by) in over) {'menu': 'dinner', 'code': code, 'name': name, 'over_by': by},
  ],
  if ((count ?? over.length) > over.length) 'over_more': (count ?? over.length) - over.length,
};

/// [tonight] on a hub that says the food cost of the days before.
Map<String, dynamic> costed([Map<String, dynamic>? said]) => {...tonight(), 'food_cost': said ?? foodCost()};

/// What the card says of the two categories of [foodCost].
final twoOver =
    '2 categories are over their number: Appetizers ${together(r'by $142.55 ·')} Beer ${together(r'by $26.40')}';

Finder key(String name) => find.byKey(ValueKey(name));

/// Today as the hub answers [today], with Dishes sold answering [dishes] for the week before.
Future<Terminal> pumpCosted(
  WidgetTester tester, {
  Map<String, dynamic>? today,
  Map<String, dynamic>? dishes,
  Size size = const Size(390, 3200),
  double textScale = 1,
  bool dark = false,
}) => pumpToday(
  tester,
  today: today ?? costed(),
  size: size,
  textScale: textScale,
  dark: dark,
  before: (hub) => hub.dishes = {sold.theWeek: dishes ?? namedWeek()},
);

void main() {
  group('what the hub said of the food cost', () {
    test('is read into names', () {
      final week = TodayReport.fromJson(costed()).foodCost!;
      expect((week.first, week.last, week.days), (DateTime(2026, 11, 9), DateTime(2026, 11, 15), 7));
      expect((week.percent, week.aimPercent, week.held, week.overCount, week.more), ('32.6', 30, 5, 2, 0));
      expect([for (final one in week.over) (one.name, one.overBy)], [('Appetizers', '142.55'), ('Beer', '26.40')]);
      // (a hub from before "better or worse" says no more of a category than that: docs/today.md)
      expect(week.over.every((one) => one.aimPercent == null && one.percent == null && one.before == null), isTrue);
      expect((week.before, week.rows, week.beside), (null, false, false));
      // more over than it names: the rest are counted
      final many = WeekFoodCost.of(foodCost(count: 5))!;
      expect((many.overCount, many.over.length, many.more), (5, 2, 3));
      // where a category has its own number the hub names no one number
      expect(WeekFoodCost.of(foodCost(aim: null))!.aimPercent, isNull);
    });

    test('an answer that says nothing of it, or nothing that can be read, has none', () {
      expect(TodayReport.fromJson(tonight()).foodCost, isNull);
      expect(TodayReport.fromJson(const {'day': empty}).foodCost, isNull);
      for (final said in <Object?>[
        null,
        'nonsense',
        const <Object>[],
        const <String, dynamic>{},
        foodCost(held: 0),
        {...foodCost(), 'first': 'soon'},
        {...foodCost(), 'last': null},
        {...foodCost(), 'first': '2026-11-15', 'last': '2026-11-09'},
      ]) {
        expect(WeekFoodCost.of(said), isNull, reason: '$said');
      }
    });

    test('what cannot be read of it is left out, and the rest stands', () {
      final week = WeekFoodCost.of({
        ...foodCost(),
        'cost_percent': 32.6,
        'aim_percent': '30',
        'over_count': 1,
        'over': [
          'nonsense',
          {'name': '', 'over_by': '9.00'},
          {'name': 'Soup'},
          {'name': 'Beer', 'over_by': '26.40'},
          {'name': 'Sushi', 'over_by': '8.00'},
        ],
      })!;
      expect((week.percent, week.aimPercent), (null, null));
      expect([for (final one in week.over) (one.name, one.overBy)], [('Beer', '26.40'), ('Sushi', '8.00')]);
      // never fewer over than it names
      expect((week.overCount, week.more), (2, 0));
    });
  });

  group('the words of the food cost', () {
    test('the days it is of, and the one number aimed for where there is one', () {
      expect(
        weekFoodCostWords(WeekFoodCost.of(foodCost())!),
        'The 7 days up to yesterday · ${together('you aim for 30%')}',
      );
      expect(weekFoodCostWords(WeekFoodCost.of(foodCost(aim: null))!), 'The 7 days up to yesterday');
    });

    test('the categories over their number, the money of each held to its "by"', () {
      expect(overCategoriesWords(WeekFoodCost.of(foodCost())!), twoOver);
      expect(
        overCategoriesWords(WeekFoodCost.of(foodCost(over: const [('beer', 'Beer', '26.40')]))!),
        '1 category is over its number: Beer ${together(r'by $26.40')}',
      );
      expect(
        overCategoriesWords(
          WeekFoodCost.of(
            foodCost(
              over: const [
                ('sides', 'Appetizers', '1142.55'),
                ('beer', 'Beer', '26.40'),
                ('rolls', 'Sushi rolls', '8.00'),
              ],
              count: 4,
            ),
          )!,
        ),
        '4 categories are over their number: Appetizers ${together(r'by $1,142.55 ·')} Beer '
        '${together(r'by $26.40 ·')} Sushi rolls ${together(r'by $8.00 ·')} ${together('and 1 more')}',
      );
      expect(overCategoriesWords(WeekFoodCost.of(foodCost(over: const []))!), 'No category is over its number.');
      // a hub that counts them and names none
      expect(
        overCategoriesWords(WeekFoodCost.of(foodCost(over: const [], count: 2))!),
        '2 categories are over their number.',
      );
      expect(
        overCategoriesWords(WeekFoodCost.of(foodCost(over: const [], count: 1))!),
        '1 category is over its number.',
      );
      // no line can begin with a dot, and no figure can stand alone on the next one
      expect(twoOver.contains(' ·'), isFalse);
      expect(twoOver.contains('by \$'), isFalse);
    });
  });

  group('the card on Today', () {
    testWidgets('says the food cost of the seven days before, the number aimed for, and the categories over', (
      tester,
    ) async {
      final t = await pumpCosted(tester);
      expect(row(tester, 'today-food-cost'), [
        'Food cost',
        '32.6%',
        'The 7 days up to yesterday · ${together('you aim for 30%')}',
        twoOver,
        'Categories by food cost',
      ]);
      // what is over is in the amber of every food cost over its number; the days are in the quiet grey
      final context = tester.element(key('today-food-cost-over'));
      final over = tester.widget<Text>(key('today-food-cost-over')).style!;
      final days = tester.widget<Text>(key('today-food-cost-days')).style!;
      expect(over.color, markedInk(context));
      expect(days.color, Theme.of(context).colorScheme.onSurfaceVariant);
      expect(over.fontSize, days.fontSize);
      // it came with the one reading of Today: nothing more was asked of the hub
      expect(t.hub.todayAsks, 1);
      expect(t.hub.dishesAsks, isEmpty);
      await stop(tester);
    });

    testWidgets('with no category over it says so, in the quiet grey', (tester) async {
      await pumpCosted(tester, today: costed(foodCost(over: const [])));
      expect(said(tester, 'today-food-cost-over'), 'No category is over its number.');
      final context = tester.element(key('today-food-cost-over'));
      expect(
        tester.widget<Text>(key('today-food-cost-over')).style!.color,
        Theme.of(context).colorScheme.onSurfaceVariant,
      );
      await stop(tester);
    });

    testWidgets('names no one number where a category has its own, and counts the ones it does not name', (
      tester,
    ) async {
      await pumpCosted(tester, today: costed(foodCost(aim: null, count: 4)));
      expect(said(tester, 'today-food-cost-days'), 'The 7 days up to yesterday');
      expect(
        said(tester, 'today-food-cost-over'),
        endsWith('Beer ${together(r'by $26.40 ·')} ${together('and 2 more')}'),
      );
      expect(said(tester, 'today-food-cost-over'), startsWith('4 categories are over their number: '));
      await stop(tester);
    });

    testWidgets('is not there on a hub that says nothing of it, and every other card stands as it did', (tester) async {
      await pumpToday(tester);
      expect(key('today-food-cost'), findsNothing);
      expect(find.text('Food cost'), findsNothing);
      final before = {
        for (final name in ['sales', 'open', 'off']) name: card(tester, name),
      };
      final next = card(tester, '86').top;
      await pumpCosted(tester);
      for (final name in before.keys) {
        expect(card(tester, name), before[name], reason: name);
      }
      // it stands under what came off the checks, and the board of what is sold out under it
      expect(card(tester, 'food-cost').top, next);
      expect(card(tester, 'food-cost').top >= card(tester, 'off').bottom, isTrue);
      expect(card(tester, '86').top >= card(tester, 'food-cost').bottom, isTrue);
      await stop(tester);
    });

    testWidgets('stands in the second column on a tablet', (tester) async {
      await pumpCosted(tester, size: const Size(1100, 1600));
      expect(card(tester, 'food-cost').left, card(tester, 'open').left);
      expect(card(tester, 'food-cost').left > card(tester, 'sales').right, isTrue);
      expect(card(tester, 'food-cost').top >= card(tester, 'off').bottom, isTrue);
      await stop(tester);
    });

    testWidgets('stays where it is, saying what it said, when Today reads again', (tester) async {
      final t = await pumpCosted(tester);
      final was = card(tester, 'food-cost');
      await tester.tap(key('today-refresh'));
      await tester.pumpAndSettle();
      expect(t.hub.todayAsks, 2);
      expect(card(tester, 'food-cost'), was);
      expect(said(tester, 'today-food-cost-over'), twoOver);
      // and while the hub is not answering it stays up, as every figure does
      t.hub.down = true;
      await tester.tap(key('today-refresh'));
      await tester.pumpAndSettle();
      expect(card(tester, 'food-cost'), was);
      await stop(tester);
    });

    testWidgets('a tap opens the list of categories by food cost, on the days the hub read, with the same PIN', (
      tester,
    ) async {
      final t = await pumpCosted(tester, size: const Size(390, 844));
      await sold.tapKey(tester, 'today-food-cost-list');
      expect(find.byType(DishesScreen), findsOneWidget);
      // the very days the card is of, asked once
      expect(t.hub.dishesAsks, [sold.theWeek]);
      expect(t.hub.dishesAuth, 'Bearer tok-admin');
      // the list of the categories is open over it, by food cost: the furthest over its number first, with
      // the dishes that put it there
      expect(key('dishes-categories'), findsOneWidget);
      expect(tester.widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>)).selected, {true});
      expect(row(tester, 'dishes-category:dinner:sides').first, 'Appetizers');
      expect(row(tester, 'dishes-category:dinner:sides').last, appsFrom);
      final first = tester.getTopLeft(key('dishes-category:dinner:sides')).dy;
      expect(first < tester.getTopLeft(key('dishes-category:drinks:beer')).dy, isTrue);
      // a category picked there is the one Dishes sold shows, and the way back is to Today
      await tester.tap(key('dishes-category:drinks:beer'));
      await tester.pumpAndSettle();
      expect(key('dishes-categories'), findsNothing);
      expect(find.byType(DishesScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(DishesScreen), findsNothing);
      expect(said(tester, 'today-food-cost-over'), twoOver);
      await stop(tester);
    });

    testWidgets('the list opens once: Dishes sold read again stays as it is', (tester) async {
      final t = await pumpCosted(tester, size: const Size(390, 844));
      await sold.tapKey(tester, 'today-food-cost-list');
      expect(key('dishes-categories'), findsOneWidget);
      // put away without picking
      await tester.tapAt(const Offset(195, 20));
      await tester.pumpAndSettle();
      expect(key('dishes-categories'), findsNothing);
      await tester.tap(key('dishes-refresh'));
      await tester.pumpAndSettle();
      expect(t.hub.dishesAsks, [sold.theWeek, sold.theWeek]);
      expect(key('dishes-categories'), findsNothing);
      await stop(tester);
    });

    testWidgets('where Dishes sold holds no category as a whole, it opens with no list over it', (tester) async {
      // (a hub read between two settings: the number was taken away after Today was read)
      await pumpCosted(tester, dishes: sold.week(), size: const Size(390, 844));
      await sold.tapKey(tester, 'today-food-cost-list');
      expect(find.byType(DishesScreen), findsOneWidget);
      expect(key('dishes-categories'), findsNothing);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('a reading that failed opens the list when it is read after all', (tester) async {
      final t = await pumpCosted(tester, size: const Size(390, 844));
      t.hub.refuseDishes = 401;
      await sold.tapKey(tester, 'today-food-cost-list');
      expect(find.byType(DishesScreen), findsOneWidget);
      expect(key('dishes-categories'), findsNothing);
      t.hub.refuseDishes = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(key('dishes-categories'), findsOneWidget);
      expect(tester.widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>)).selected, {true});
      await stop(tester);
    });

    testWidgets('Dishes sold opened any other way opens no list by itself', (tester) async {
      await sold.pumpDishes(tester, dishes: {sold.theWeek: namedWeek(), '': sold.today()});
      expect(key('dishes-categories'), findsNothing);
      // and with the list asked for, a week that holds no category opens none
      final t = await terminal(tester);
      t.hub.dishes = {sold.theWeek: sold.week()};
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          home: DishesScreen(api: t.api, token: 'tok-admin', now: () => sold.at(21), categoriesByCost: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(key('dishes-categories'), findsNothing);
    });

    for (final (name, size, scale) in [
      ('a desk', const Size(1100, 3600), 1.0),
      ('a tablet upright', const Size(768, 3200), 1.0),
      ('a phone', const Size(390, 3200), 1.0),
      ('a phone at large type', const Size(390, 4800), 1.6),
      ('a small phone', const Size(320, 3200), 1.0),
      ('a small phone at large type', const Size(320, 5600), 1.6),
    ]) {
      testWidgets('the money of a category is never parted from its "by" where a line ends, on $name', (tester) async {
        final long = foodCost(
          over: const [
            ('sides', 'Appetizers and small plates', '142.55'),
            ('rolls', 'Sushi rolls and sashimi', '926.40'),
            ('chefs', "Chef's Specials", '88.05'),
          ],
          count: 12,
        );
        for (final dark in [false, true]) {
          await pumpCosted(tester, today: costed(long), size: size, textScale: scale, dark: dark);
          final words = said(tester, 'today-food-cost-over');
          final line = tester.renderObject<RenderParagraph>(
            find.descendant(of: key('today-food-cost-over'), matching: find.byType(RichText)),
          );
          for (final part in [r'by $142.55 ·', r'by $926.40 ·', r'by $88.05 ·', 'and 9 more']) {
            final from = words.indexOf(together(part));
            expect(from, isNonNegative, reason: part);
            final boxes = line.getBoxesForSelection(TextSelection(baseOffset: from, extentOffset: from + part.length));
            expect({for (final box in boxes) box.top}.length, 1, reason: '$name: "$part" in $boxes');
            expect(
              // (a line as wide as its words is laid out to a part of a pixel less than they measure)
              boxes.every((box) => box.left >= 0 && box.right <= line.size.width + 1),
              isTrue,
              reason: '$part: $boxes in ${line.size}',
            );
          }
          // every line of the card is within it, and so is its button
          final box = card(tester, 'food-cost');
          for (final part in ['today-food-cost-days', 'today-food-cost-over', 'today-food-cost-list']) {
            final rect = tester.getRect(key(part));
            expect(rect.left >= box.left && rect.right <= box.right + 0.01, isTrue, reason: '$name, $part: $rect');
            expect(rect.top >= box.top && rect.bottom <= box.bottom + 0.01, isTrue, reason: '$name, $part: $rect');
          }
          expect(find.byType(TodayScreen), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
        await stop(tester);
      });
    }
  });
}
