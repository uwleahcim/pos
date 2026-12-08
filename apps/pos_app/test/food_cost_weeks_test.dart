import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/dishes_report.dart';
import 'package:pos_app/screens/dishes_screen.dart';
import 'package:pos_app/screens/span_report.dart';
import 'package:pos_app/screens/theme.dart';

import 'category_food_cost_test.dart' as held;
import 'cost_per_dish_test.dart' show costs;
import 'dishes_report_test.dart' as sold;
import 'hub.dart';

/// The food cost week after week (docs/food-cost-aim.md, "Week after week"): under the food cost of the days
/// Dishes sold is reading, a button opens the eight weeks before today, the newest first, of all the dishes
/// or of the category the list is showing. The hub reads each week as it reads Dishes sold for those seven
/// days; these tests are about the app saying it: where the button stands, what a row says and in which
/// colours, that the sheet does not move when the weeks come, and that Dishes sold reads as it did.
///
/// One dish week after week (docs/dishes-sold.md, "A dish week after week"): every dish of the menu opens,
/// and a button under what it opens to shows the same eight weeks of that dish alone: how many sold and for
/// how much, and its food cost. The hub says the dish's own row of each week; the app lays it out.
///
/// Each size week after week (docs/dishes-sold.md, "Each size week after week"): a dish with sizes has them to
/// pick between over its weeks, and a size picked shows the same eight weeks of that size alone. The hub names
/// the sizes and says each one's row of every week; the app finds the size picked in each week and lays it out.

Finder key(String name) => find.byKey(ValueKey(name));

/// What a cost says of the dishes it is known for: what they cost, how many they are, what they sold for
/// and their food cost.
Map<String, dynamic> cost(String spent, int count, String amount, String percent, {String prefix = ''}) => costs(
  spent,
  count,
  amount,
  (double.parse(amount) - double.parse(spent)).toStringAsFixed(2),
  percent,
  prefix: prefix,
);

/// The same of the seven days before.
Map<String, dynamic> was(String spent, int count, String amount, String percent) =>
    cost(spent, count, amount, percent, prefix: 'before_');

/// A category of a week as the hub writes it.
Map<String, dynamic> category(
  String menu,
  String code,
  String name, {
  int count = 0,
  Map<String, dynamic> more = const {},
}) => {
  'menu': menu,
  'menu_name': menu == 'dinner' ? 'Dinner' : 'Drinks',
  'code': code,
  'name': name,
  'dishes': 4,
  'count': count,
  'amount': '0.00',
  'before_count': 0,
  'before_amount': '0.00',
  ...more,
};

/// A week as the hub writes it: Dishes sold for those seven days and the seven before, without the dishes.
Map<String, dynamic> aWeek(
  String first,
  String last, {
  int count = 0,
  int? aim = 30,
  Map<String, dynamic> all = const {},
  Map<String, dynamic> allBefore = const {},
  List<Map<String, dynamic>> categories = const [],
}) {
  String back(String day) => DateTime.parse(day).subtract(const Duration(days: 7)).toIso8601String().substring(0, 10);
  return {
    'aim_percent': ?aim,
    'span': {'first': first, 'last': last, 'running': false, 'count': count, 'amount': '0.00', ...all},
    'before': {'first': back(first), 'last': back(last), 'running': false, 'count': 0, 'amount': '0.00', ...allBefore},
    'categories': categories,
  };
}

/// Eight weeks up to Sunday the 15th of November, the newest first. The location aims for [rest] and, with
/// [bar], Beer for 15% of its own (so no one number holds the whole menu). The newest week is the week of
/// `category_food_cost_test.dart`: all the dishes at 32.6% (31.9% the week before), the appetizers at 40.2%,
/// over their 30% by 142.55. The fourth week has no week before it with a cost, in the fifth nothing has a
/// cost, in the sixth the menu listed no category, and the last two sold nothing.
List<Map<String, dynamic>> eightWeeks({int? rest = 30, bool bar = true}) {
  Map<String, dynamic> whole(int place, [String? overBy]) => rest == null ? const {} : held.whole(rest, place, overBy);
  Map<String, dynamic> beer(int place, String overBy) => bar
      ? {'aim_percent': 15, ...held.whole(15, place, overBy)}
      : rest == null
      ? const {}
      : held.whole(rest, 3);
  // a category says its own number whether or not any dish of it has a cost
  final Map<String, dynamic> own = bar ? {'aim_percent': 15} : const {};
  return [
    aWeek(
      '2026-11-09',
      '2026-11-15',
      count: 499,
      aim: rest,
      all: cost('893.20', 348, '2740.90', '32.6'),
      allBefore: cost('872.20', 342, '2734.00', '31.9'),
      categories: [
        category(
          'dinner',
          'sides',
          'Appetizers',
          count: 240,
          more: {
            ...cost('560.00', 200, '1391.50', '40.2'),
            ...was('510.00', 190, '1360.00', '37.5'),
            ...whole(1, '142.55'),
          },
        ),
        category(
          'dinner',
          'chefs',
          "Chef's Specials",
          count: 102,
          more: {
            ...cost('213.20', 52, '725.40', '29.4'),
            ...was('217.00', 50, '700.00', '31.0'),
            ...whole(bar ? 3 : 2),
          },
        ),
        category('dinner', 'rolls', 'Rolls', count: 61),
        category(
          'drinks',
          'beer',
          'Beer',
          count: 96,
          more: {...cost('120.00', 96, '624.00', '19.2'), ...was('115.20', 90, '600.00', '19.2'), ...beer(2, '26.40')},
        ),
        category('drinks', 'cocktails', 'Cocktails'),
      ],
    ),
    aWeek(
      '2026-11-02',
      '2026-11-08',
      count: 480,
      aim: rest,
      all: cost('872.20', 342, '2734.00', '31.9'),
      allBefore: cost('861.30', 330, '2700.00', '31.9'),
      categories: [
        category(
          'dinner',
          'sides',
          'Appetizers',
          count: 230,
          more: {
            ...cost('510.00', 190, '1360.00', '37.5'),
            ...was('486.00', 180, '1350.00', '36.0'),
            ...whole(1, '102.00'),
          },
        ),
        category(
          'dinner',
          'chefs',
          "Chef's Specials",
          count: 98,
          more: {...cost('217.00', 50, '700.00', '31.0'), ...was('190.40', 48, '680.00', '28.0'), ...whole(3, '7.00')},
        ),
        category(
          'drinks',
          'beer',
          'Beer',
          count: 90,
          more: {...cost('115.20', 90, '600.00', '19.2'), ...was('126.00', 92, '600.00', '21.0'), ...beer(2, '25.20')},
        ),
      ],
    ),
    aWeek(
      '2026-10-26',
      '2026-11-01',
      count: 470,
      aim: rest,
      all: cost('861.30', 330, '2700.00', '31.9'),
      allBefore: cost('891.00', 320, '2700.00', '33.0'),
      categories: [
        category(
          'dinner',
          'sides',
          'Appetizers',
          count: 220,
          more: {
            ...cost('486.00', 180, '1350.00', '36.0'),
            ...was('486.00', 180, '1350.00', '36.0'),
            ...whole(1, '81.00'),
          },
        ),
        category(
          'dinner',
          'chefs',
          "Chef's Specials",
          count: 90,
          more: {...cost('190.40', 48, '680.00', '28.0'), ...whole(3)},
        ),
        category(
          'drinks',
          'beer',
          'Beer',
          count: 92,
          more: {...cost('126.00', 92, '600.00', '21.0'), ...beer(2, '36.00')},
        ),
      ],
    ),
    aWeek(
      '2026-10-19',
      '2026-10-25',
      count: 455,
      aim: rest,
      all: cost('891.00', 320, '2700.00', '33.0'),
      categories: [
        category(
          'dinner',
          'sides',
          'Appetizers',
          count: 210,
          more: {...cost('486.00', 180, '1350.00', '36.0'), ...whole(1, '81.00')},
        ),
        category('dinner', 'chefs', "Chef's Specials"),
        // sold, and no cost was known for any of them in those days
        category('drinks', 'beer', 'Beer', count: 80, more: own),
      ],
    ),
    aWeek(
      '2026-10-12',
      '2026-10-18',
      count: 400,
      aim: rest,
      categories: [
        category('dinner', 'sides', 'Appetizers', count: 200),
        category('drinks', 'beer', 'Beer', count: 70, more: own),
      ],
    ),
    aWeek('2026-10-05', '2026-10-11', aim: rest),
    for (final (first, last) in [('2026-09-28', '2026-10-04'), ('2026-09-21', '2026-09-27')])
      aWeek(
        first,
        last,
        aim: rest,
        categories: [
          category('dinner', 'sides', 'Appetizers'),
          category('drinks', 'beer', 'Beer', more: own),
        ],
      ),
  ];
}

/// A week of one dish as the hub writes it: the week, and in `dishes` the dish's own row of the list (none
/// where the list of that week has no such dish).
Map<String, dynamic> dishWeek(String first, String last, Map<String, dynamic>? row, {int? aim = 30}) => {
  ...aWeek(first, last, aim: aim),
  'dishes': [?row],
};

/// What the hub says of a dish that is over its number: the price that would meet it and what one sold for,
/// and the number itself where it is its category's own.
Map<String, dynamic> over(String each, String soldEach, {int? own}) => {
  'over_aim': true,
  'aim_each': each,
  'sold_each': soldEach,
  'aim_percent': ?own,
};

/// The egg roll in the eight weeks of [eightWeeks], the newest first: 14.3% after 15.0%; 15.0% after 12.0%;
/// 12.0% as the week before; over the 30% aimed for, with no cost known the week before; a cost for 60 of
/// the 90 sold; sold with no cost typed; on the menu and none sold; and a week whose list did not have it.
/// One sold for 3.50 in the two newest weeks and for 3.00 before: its price went up. Without [each] the hub
/// is one from before it said what one sold for.
List<Map<String, dynamic>> eggRollWeeks({int? aim = 30, bool each = true}) {
  Map<String, dynamic> egg(int count, String amount, [Map<String, dynamic> more = const {}]) => {
    ...sold.dish('EGGROLL', 'Egg roll', 'sides', count, amount, 0, '0.00'),
    if (each && count > 0) 'each': count >= 140 ? '3.50' : '3.00',
    ...more,
  };
  return [
    dishWeek(
      '2026-11-09',
      '2026-11-15',
      egg(140, '490.00', {...cost('70.00', 140, '490.00', '14.3'), ...was('78.75', 150, '525.00', '15.0')}),
      aim: aim,
    ),
    dishWeek(
      '2026-11-02',
      '2026-11-08',
      egg(150, '525.00', {...cost('78.75', 150, '525.00', '15.0'), ...was('43.20', 120, '360.00', '12.0')}),
      aim: aim,
    ),
    dishWeek(
      '2026-10-26',
      '2026-11-01',
      egg(120, '360.00', {...cost('43.20', 120, '360.00', '12.0'), ...was('36.00', 100, '300.00', '12.0')}),
      aim: aim,
    ),
    dishWeek(
      '2026-10-19',
      '2026-10-25',
      egg(100, '300.00', {...cost('96.00', 100, '300.00', '32.0'), if (aim != null) ...over('3.20', '3.00')}),
      aim: aim,
    ),
    dishWeek('2026-10-12', '2026-10-18', egg(90, '270.00', cost('18.00', 60, '180.00', '10.0')), aim: aim),
    dishWeek('2026-10-05', '2026-10-11', egg(80, '240.00'), aim: aim),
    dishWeek('2026-09-28', '2026-10-04', egg(0, '0.00'), aim: aim),
    dishWeek('2026-09-21', '2026-09-27', null, aim: aim),
  ];
}

/// The sizes the hub names of General Tso's chicken, in the menu's order.
const chickenSizes = [
  {'variant': 'GTC:pint', 'name': 'Pint'},
  {'variant': 'GTC:quart', 'name': 'Quart'},
  {'variant': 'GTC:lunch', 'name': 'Lunch'},
];

/// General Tso's chicken in the eight weeks of [eightWeeks], the newest first, each week with every size by
/// itself. A pint sold for 13.95 until it went to 14.95 in the newest week, a quart for 24.95 all along; what
/// one of the dish sold for moves with how many of each went out (17.45 after 19.45 after 13.95). Held to
/// [aim], the pint at 13.95 and the quart are over 27% and the pint at 14.95 is within it. In the fourth week
/// two of the four quarts have a cost and those sold at another price; in the fifth only the lunch size sold,
/// which has no cost typed; in the sixth none; the seventh names no sizes; and the last has no row of the dish.
List<Map<String, dynamic>> chickenWeeks({int? aim = 27}) {
  Map<String, dynamic> size(
    String code,
    String name,
    int count,
    String amount, [
    String? each,
    Map<String, dynamic> more = const {},
  ]) => {...sold.sold(name, count, amount, 0, '0.00'), 'variant': 'GTC:$code', 'each': ?each, ...more};
  Map<String, dynamic> chicken(
    int count,
    String amount,
    String? each,
    List<Map<String, dynamic>> sizes, [
    Map<String, dynamic> more = const {},
  ]) => {
    ...sold.dish('GTC', "General Tso's Chicken", 'chefs', count, amount, 0, '0.00', sizes: sizes),
    'each': ?each,
    ...more,
  };
  Map<String, dynamic> marked(String each, String soldEach) => aim == null ? const {} : over(each, soldEach);
  final nonePint = size('pint', 'Pint', 0, '0.00');
  final noneQuart = size('quart', 'Quart', 0, '0.00');
  final noneLunch = size('lunch', 'Lunch', 0, '0.00');
  return [
    dishWeek(
      '2026-11-09',
      '2026-11-15',
      chicken(
        40,
        '698.00',
        '17.45',
        [
          size('pint', 'Pint', 30, '448.50', '14.95', {
            ...cost('120.00', 30, '448.50', '26.8'),
            ...was('80.00', 20, '279.00', '28.7'),
          }),
          size('quart', 'Quart', 10, '249.50', '24.95', {
            ...cost('70.00', 10, '249.50', '28.1'),
            ...was('140.00', 20, '499.00', '28.1'),
            ...marked('25.93', '24.95'),
          }),
          noneLunch,
        ],
        {...cost('190.00', 40, '698.00', '27.2'), ...was('220.00', 40, '778.00', '28.3'), ...marked('17.60', '17.45')},
      ),
      aim: aim,
    ),
    dishWeek(
      '2026-11-02',
      '2026-11-08',
      chicken(
        40,
        '778.00',
        '19.45',
        [
          size('pint', 'Pint', 20, '279.00', '13.95', {
            ...cost('80.00', 20, '279.00', '28.7'),
            ...was('160.00', 40, '558.00', '28.7'),
            ...marked('14.82', '13.95'),
          }),
          size('quart', 'Quart', 20, '499.00', '24.95', {
            ...cost('140.00', 20, '499.00', '28.1'),
            ...marked('25.93', '24.95'),
          }),
          noneLunch,
        ],
        {...cost('220.00', 40, '778.00', '28.3'), ...was('160.00', 40, '558.00', '28.7'), ...marked('20.38', '19.45')},
      ),
      aim: aim,
    ),
    dishWeek(
      '2026-10-26',
      '2026-11-01',
      chicken(
        40,
        '558.00',
        '13.95',
        [
          size('pint', 'Pint', 40, '558.00', '13.95', {
            ...cost('160.00', 40, '558.00', '28.7'),
            ...marked('14.82', '13.95'),
          }),
          noneQuart,
          noneLunch,
        ],
        {...cost('160.00', 40, '558.00', '28.7'), ...marked('14.82', '13.95')},
      ),
      aim: aim,
    ),
    dishWeek(
      '2026-10-19',
      '2026-10-25',
      chicken(
        14,
        '243.30',
        '17.38',
        [
          size('pint', 'Pint', 10, '139.50', '13.95', {
            ...cost('40.00', 10, '139.50', '28.7'),
            ...marked('14.82', '13.95'),
          }),
          // four quarts, two with options that cost nothing and two plain ones with a cost: those sold at 24.95
          size('quart', 'Quart', 4, '103.80', '25.95', {
            ...cost('14.00', 2, '49.90', '28.1'),
            ...marked('25.93', '24.95'),
          }),
          noneLunch,
        ],
        {...cost('54.00', 12, '189.40', '28.5'), ...marked('16.67', '15.78')},
      ),
      aim: aim,
    ),
    dishWeek(
      '2026-10-12',
      '2026-10-18',
      chicken(5, '47.50', '9.50', [nonePint, noneQuart, size('lunch', 'Lunch', 5, '47.50', '9.50')]),
      aim: aim,
    ),
    dishWeek('2026-10-05', '2026-10-11', chicken(0, '0.00', null, [nonePint, noneQuart, noneLunch]), aim: aim),
    dishWeek('2026-09-28', '2026-10-04', chicken(3, '41.85', '13.95', const []), aim: aim),
    dishWeek('2026-09-21', '2026-09-27', null, aim: aim),
  ];
}

/// Opens a dish of Dishes sold, and with [weeks] its weeks.
Future<void> openDish(WidgetTester tester, String id, {bool weeks = true}) async {
  await sold.tapKey(tester, 'dish-row:$id');
  if (weeks) await sold.tapKey(tester, 'dish-weeks:$id');
}

const eggRoll = 'Egg roll · each row is seven days, the newest first';

/// Dishes sold on the week of `category_food_cost_test.dart`, on a hub that says [weeks].
Future<sold.Dishes> pumpWeeks(
  WidgetTester tester, {
  List<Map<String, dynamic>>? weeks,
  bool older = false,
  Map<String, dynamic>? week,
  Map<String, List<Map<String, dynamic>>>? ofDish,
  Map<String, List<Map<String, dynamic>>>? sizes,
  bool noDish = false,
  Size size = const Size(1100, 3600),
  double scale = 1.0,
  bool dark = false,
  void Function(Hub hub)? before,
}) async {
  final t = await terminal(tester);
  t.hub.dishes = {sold.theWeek: week ?? held.namedWeek(), '': sold.today()};
  t.hub.weeks = older ? null : (weeks ?? eightWeeks());
  // (with [noDish] the hub reads the weeks and not yet a dish's own)
  t.hub.dishWeeks = noDish ? null : (ofDish ?? {'EGGROLL': eggRollWeeks(), 'GTC': chickenWeeks()});
  // (the egg roll comes in one size: the hub names none of it)
  t.hub.dishSizes = sizes ?? {'EGGROLL': const [], 'GTC': chickenSizes};
  before?.call(t.hub);
  tester.view.physicalSize = size;
  final d = sold.Dishes(t);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? PosTheme.dark() : PosTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: DishesScreen(api: t.api, token: 'tok-admin', now: () => sold.at(21), pickSpan: d.pickSpan),
    ),
  );
  await tester.pumpAndSettle();
  return d;
}

/// The rows of the sheet, top to bottom: the days, the food cost, and the quieter line under them.
List<List<String>> rows(WidgetTester tester) => [
  for (var at = 0; key('weeks-row:$at').evaluate().isNotEmpty; at++) sold.row(tester, 'weeks-row:$at'),
];

/// The parts of the quieter line of a row, without the dots between them: their words, colour and weight.
List<({String words, Color? color, FontWeight? weight})> parts(WidgetTester tester, int at) {
  final line = tester
      .widgetList<Text>(find.descendant(of: key('weeks-row:$at'), matching: find.byType(Text)))
      .firstWhere((text) => text.textSpan != null);
  return [
    for (final part in (line.textSpan! as TextSpan).children!.cast<TextSpan>())
      if (part.text != ' · ') (words: part.text ?? '', color: part.style?.color, weight: part.style?.fontWeight),
  ];
}

String said(WidgetTester tester, String name) => tester.widget<Text>(key(name)).data ?? '';

/// Picks a category of Dishes sold from the list of categories.
Future<void> show(WidgetTester tester, String id) async {
  await sold.tapKey(tester, 'dishes-category');
  await sold.tapKey(tester, 'dishes-category:$id');
}

const allDishes = 'All dishes · each row is seven days, the newest first';

const chicken = "General Tso's Chicken · each row is seven days, the newest first";

/// The buttons of the sizes in the sheet, left to right and top to bottom: what each says, and whether it is
/// the one picked.
List<(String, bool)> sizeButtons(WidgetTester tester) => [
  for (final chip in tester.widgetList<ChoiceChip>(
    find.descendant(of: key('weeks-sizes'), matching: find.byType(ChoiceChip)),
  ))
    ((chip.label as Text).data ?? '', chip.selected),
];

/// Picks a size in the sheet: its code, or "all" for all of them together.
Future<void> pickSize(WidgetTester tester, String id) async {
  await tester.tap(key('weeks-size:$id'));
  await tester.pumpAndSettle();
}

void main() {
  group('what the app reads', () {
    test('the weeks in the order the hub says them, each as Dishes sold reads its days', () {
      final weeks = FoodCostWeeks.fromJson({'weeks': eightWeeks(), 'now_ms': 0}).weeks;
      expect(weeks, hasLength(8));
      expect(
        [for (final week in weeks.take(3)) week.span.first],
        [DateTime(2026, 11, 9), DateTime(2026, 11, 2), DateTime(2026, 10, 26)],
      );
      final newest = weeks.first;
      expect(newest.dishes, isEmpty);
      expect((newest.span.cost?.percent, newest.before.cost?.percent, newest.span.count), ('32.6', '31.9', 499));
      expect((newest.aimPercent, newest.ownAims, newest.aimOf(null), newest.wholesOver), (30, true, null, 2));
      final apps = newest.categories.firstWhere((one) => one.id == 'dinner:sides');
      expect((apps.cost?.percent, apps.beforeCost?.percent, apps.whole?.overBy), ('40.2', '37.5', '142.55'));
      // a week with nothing in it is a week all the same
      expect((weeks[5].span.count, weeks[5].span.cost), (0, null));
      expect(weeks[5].categories, isEmpty);
    });

    test('an answer that says no weeks reads as none', () {
      for (final answer in <Map<String, dynamic>>[
        {},
        {'weeks': null},
        {'weeks': 'eight'},
        {'weeks': <Object>[]},
      ]) {
        expect(FoodCostWeeks.fromJson(answer).weeks, isEmpty, reason: '$answer');
      }
      // what is no week is left out, and the others keep their order
      final some = FoodCostWeeks.fromJson({
        'weeks': [eightWeeks()[1], 7, null, eightWeeks()[0]],
      }).weeks;
      expect([for (final week in some) week.span.first.day], [2, 9]);
    });

    test('how many categories are over, in words', () {
      expect(wholesOverWords(0), '');
      expect(wholesOverWords(-1), '');
      expect(wholesOverWords(1), '1 category over its number');
      expect(wholesOverWords(2), '2 categories over their number');
      expect(wholesOverWords(12), '12 categories over their number');
    });
  });

  group('the button in Dishes sold', () {
    testWidgets('stands under the food cost of the days, and asks the hub nothing until it is tapped', (tester) async {
      final d = await pumpWeeks(tester);
      expect(key('dishes-weeks'), findsOneWidget);
      expect(
        find.descendant(of: key('dishes-weeks'), matching: find.text('Food cost week after week')),
        findsOneWidget,
      );
      // under "That leaves", over the buttons that put the list in order
      final button = tester.getRect(key('dishes-weeks'));
      expect(button.top, greaterThanOrEqualTo(tester.getRect(key('dishes-left')).bottom));
      expect(button.bottom, lessThanOrEqualTo(tester.getRect(key('dishes-by:count')).top));
      expect(d.t.hub.weeksAsks, 0);
      expect(key('weeks-title'), findsNothing);
      await stop(tester);
    });

    testWidgets('is not there where the days know no cost, and Dishes sold reads as it did', (tester) async {
      await pumpWeeks(tester, week: sold.week());
      expect(key('dishes-weeks'), findsNothing);
      expect(key('dishes-cost'), findsNothing);
      expect(key('dishes-total'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('keeps its place when the days are read again and when another category is shown', (tester) async {
      final d = await pumpWeeks(tester);
      final at = tester.getRect(key('dishes-weeks'));
      await sold.tapKey(tester, 'dishes-refresh');
      expect(tester.getRect(key('dishes-weeks')), at);
      await show(tester, 'dinner:sides');
      expect(tester.getRect(key('dishes-weeks')), at);
      expect(d.t.hub.weeksAsks, 0);
      await stop(tester);
    });
  });

  group('the weeks of all the dishes', () {
    testWidgets('a tap opens eight weeks, the newest first, read once with the same PIN', (tester) async {
      final d = await pumpWeeks(tester);
      final asked = d.t.hub.dishesAsks.length;
      await sold.tapKey(tester, 'dishes-weeks');
      expect(said(tester, 'weeks-title'), 'Food cost week after week');
      expect(said(tester, 'weeks-whose'), allDishes);
      expect(
        [for (final row in rows(tester)) row.first],
        [
          'Nov 9 to Nov 15',
          'Nov 2 to Nov 8',
          'Oct 26 to Nov 1',
          'Oct 19 to Oct 25',
          'Oct 12 to Oct 18',
          'Oct 5 to Oct 11',
          'Sep 28 to Oct 4',
          'Sep 21 to Sep 27',
        ],
      );
      expect((d.t.hub.weeksAsks, d.t.hub.weeksAuth), (1, 'Bearer tok-admin'));
      expect(d.t.hub.weeksDishes, [null]); // of no one dish
      // and Dishes sold was not read again for it
      expect(d.t.hub.dishesAsks.length, asked);
      expect(said(tester, 'weeks-note'), contains('The first row ends yesterday'));
      expect(said(tester, 'weeks-note'), contains('every dish that has a cost'));
      expect(said(tester, 'weeks-note'), isNot(contains('how many of the dish sold')));
      await stop(tester);
    });

    testWidgets('a row says the food cost, the categories over, what it is of, and the week before', (tester) async {
      await pumpWeeks(tester);
      await sold.tapKey(tester, 'dishes-weeks');
      final up = together('up from 31.9%'), same = together('the same as before'), down = together('down from 33.0%');
      expect(rows(tester), [
        [
          'Nov 9 to Nov 15',
          '32.6%',
          '2 categories over their number · sold for \$2,740.90 · cost \$893.20 · a cost for 348 of 499 · $up',
        ],
        [
          'Nov 2 to Nov 8',
          '31.9%',
          '3 categories over their number · sold for \$2,734.00 · cost \$872.20 · a cost for 342 of 480 · $same',
        ],
        [
          'Oct 26 to Nov 1',
          '31.9%',
          '2 categories over their number · sold for \$2,700.00 · cost \$861.30 · a cost for 330 of 470 · $down',
        ],
        // (nothing with a cost the week before: nothing to hold it beside)
        [
          'Oct 19 to Oct 25',
          '33.0%',
          '1 category over its number · sold for \$2,700.00 · cost \$891.00 · a cost for 320 of 455',
        ],
        ['Oct 12 to Oct 18', '–', 'no cost typed'],
        ['Oct 5 to Oct 11', '–', 'none sold'],
        ['Sep 28 to Oct 4', '–', 'none sold'],
        ['Sep 21 to Sep 27', '–', 'none sold'],
      ]);
      await stop(tester);
    });

    testWidgets('what is over is in amber, a food cost that rose in red and one that fell in green', (tester) async {
      for (final dark in [false, true]) {
        await pumpWeeks(tester, dark: dark);
        await sold.tapKey(tester, 'dishes-weeks');
        final context = tester.element(key('weeks-row:0'));
        final amber = markedInk(context), red = Theme.of(context).colorScheme.error;
        final green = dark ? PosColors.of(context).firedBorder : PosColors.of(context).firedText;
        final rose = parts(tester, 0), stayed = parts(tester, 1), fell = parts(tester, 2);
        expect((rose.first.words, rose.first.color), ('2 categories over their number', amber));
        expect((rose.last.words, rose.last.color, rose.last.weight), (together('up from 31.9%'), red, FontWeight.w600));
        expect((stayed.last.words, stayed.last.color), (together('the same as before'), null));
        expect((fell.last.words, fell.last.color), (together('down from 33.0%'), green));
        // what the food cost is of is in the quiet grey of the line
        expect(rose[1].words, startsWith('sold for'));
        expect(rose[1].color, isNull);
        // a week that says no food cost marks nothing
        expect([for (final part in parts(tester, 4)) part.color], [isNull]);
        await stop(tester);
      }
    });

    testWidgets('your number is named where the whole menu goes by one, and not where a category has its own', (
      tester,
    ) async {
      await pumpWeeks(tester, weeks: eightWeeks(bar: false), week: held.namedWeek(bar: false));
      await sold.tapKey(tester, 'dishes-weeks');
      final up = together('up from 31.9%');
      expect(
        rows(tester).first.last,
        'you aim for 30% · 1 category over its number · sold for \$2,740.90 · cost \$893.20 · a cost for 348 of 499 · $up',
      );
      // a week with no food cost names no number either
      expect(rows(tester)[4], ['Oct 12 to Oct 18', '–', 'no cost typed']);
      await stop(tester);
      // Beer has its own: no one number is true of every dish
      await pumpWeeks(tester);
      await sold.tapKey(tester, 'dishes-weeks');
      expect(rows(tester).first.last, isNot(contains('you aim for')));
      await stop(tester);
      // and with no number anywhere, the food cost and what it is of
      await pumpWeeks(tester, weeks: eightWeeks(rest: null, bar: false));
      await sold.tapKey(tester, 'dishes-weeks');
      expect(rows(tester).first, [
        'Nov 9 to Nov 15',
        '32.6%',
        'sold for \$2,740.90 · cost \$893.20 · a cost for 348 of 499 · $up',
      ]);
      await stop(tester);
    });
  });

  group('the weeks of one category', () {
    testWidgets('with a category shown, the weeks are that category\'s', (tester) async {
      final d = await pumpWeeks(tester);
      await show(tester, 'dinner:sides');
      await sold.tapKey(tester, 'dishes-weeks');
      // (two menus here, so the category says which it is of)
      expect(said(tester, 'weeks-whose'), 'Dinner · Appetizers · each row is seven days, the newest first');
      final same = together('the same as before');
      expect(rows(tester), [
        [
          'Nov 9 to Nov 15',
          '40.2%',
          'over your 30% by \$142.55 · sold for \$1,391.50 · cost \$560.00 · a cost for 200 of 240 · '
              '${together('up from 37.5%')}',
        ],
        [
          'Nov 2 to Nov 8',
          '37.5%',
          'over your 30% by \$102.00 · sold for \$1,360.00 · cost \$510.00 · a cost for 190 of 230 · '
              '${together('up from 36.0%')}',
        ],
        [
          'Oct 26 to Nov 1',
          '36.0%',
          'over your 30% by \$81.00 · sold for \$1,350.00 · cost \$486.00 · a cost for 180 of 220 · $same',
        ],
        [
          'Oct 19 to Oct 25',
          '36.0%',
          'over your 30% by \$81.00 · sold for \$1,350.00 · cost \$486.00 · a cost for 180 of 210',
        ],
        ['Oct 12 to Oct 18', '–', 'no cost typed'],
        // (the menu listed no such category in that week)
        ['Oct 5 to Oct 11', '–', 'none sold'],
        ['Sep 28 to Oct 4', '–', 'none sold'],
        ['Sep 21 to Sep 27', '–', 'none sold'],
      ]);
      final context = tester.element(key('weeks-row:0'));
      expect(
        (parts(tester, 0).first.words, parts(tester, 0).first.color),
        ('over your 30% by \$142.55', markedInk(context)),
      );
      expect(d.t.hub.weeksAsks, 1);
      await stop(tester);
    });

    testWidgets('a category within its number says the number, one with its own says its own', (tester) async {
      await pumpWeeks(tester);
      await show(tester, 'dinner:chefs');
      await sold.tapKey(tester, 'dishes-weeks');
      expect(rows(tester)[0], [
        'Nov 9 to Nov 15',
        '29.4%',
        'you aim for 30% · sold for \$725.40 · cost \$213.20 · a cost for 52 of 102 · ${together('down from 31.0%')}',
      ]);
      // the week before it was over
      expect(rows(tester)[1].last, startsWith('over your 30% by \$7.00 · sold for \$700.00'));
      expect(parts(tester, 0).first.color, isNull);
      // nothing sold in a week: no number is held against nothing
      expect(rows(tester)[3], ['Oct 19 to Oct 25', '–', 'none sold']);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(key('weeks-title'), findsNothing);
      await show(tester, 'drinks:beer');
      await sold.tapKey(tester, 'dishes-weeks');
      expect(said(tester, 'weeks-whose'), 'Drinks · Beer · each row is seven days, the newest first');
      expect(rows(tester)[0], [
        'Nov 9 to Nov 15',
        '19.2%',
        'over your 15% by \$26.40 · sold for \$624.00 · cost \$120.00 · ${together('the same as before')}',
      ]);
      expect(rows(tester)[1].last, endsWith(together('down from 21.0%')));
      expect(rows(tester)[3], ['Oct 19 to Oct 25', '–', 'no cost typed']);
      await stop(tester);
    });

    testWidgets('a category held to no number says so, where it has a food cost', (tester) async {
      await pumpWeeks(tester, weeks: eightWeeks(rest: null), week: held.namedWeek(rest: null));
      await show(tester, 'dinner:sides');
      await sold.tapKey(tester, 'dishes-weeks');
      expect(rows(tester)[0].last, startsWith('no number to aim for · sold for \$1,391.50'));
      expect(rows(tester)[4], ['Oct 12 to Oct 18', '–', 'no cost typed']);
      await stop(tester);
    });

    testWidgets('with one menu the category is called by its name alone', (tester) async {
      final week = held.namedWeek();
      for (final row in (week['categories'] as List).cast<Map<String, dynamic>>()) {
        if (row['menu'] == 'drinks') row.addAll({'menu': 'dinner', 'menu_name': 'Dinner'});
      }
      await pumpWeeks(tester, week: week);
      await show(tester, 'dinner:sides');
      await sold.tapKey(tester, 'dishes-weeks');
      expect(said(tester, 'weeks-whose'), 'Appetizers · each row is seven days, the newest first');
      await stop(tester);
    });

    testWidgets('all the dishes again once the category is put away', (tester) async {
      await pumpWeeks(tester);
      await show(tester, 'dinner:sides');
      await show(tester, 'all');
      await sold.tapKey(tester, 'dishes-weeks');
      expect(said(tester, 'weeks-whose'), allDishes);
      expect(rows(tester)[0][1], '32.6%');
      await stop(tester);
    });
  });

  group('one dish week after week', () {
    test('the app reads which dish the hub read the weeks for, and that dish\'s row of each week', () {
      final read = FoodCostWeeks.fromJson({'weeks': eggRollWeeks(), 'dish': 'EGGROLL', 'now_ms': 0});
      expect((read.dish, read.weeks.length), ('EGGROLL', 8));
      final newest = read.weeks.first.dishes.single;
      expect((newest.item, newest.count, newest.amount), ('EGGROLL', 140, '490.00'));
      expect((newest.cost?.percent, newest.beforeCost?.percent, newest.over), ('14.3', '15.0', null));
      expect(read.weeks[3].dishes.single.over?.each, '3.20');
      expect(read.weeks[7].dishes, isEmpty);
      // what one sold for in a week, where the hub says it: not of a week none sold, not from an older hub
      expect(
        [for (final week in read.weeks.take(7)) week.dishes.single.each],
        ['3.50', '3.50', '3.00', '3.00', '3.00', '3.00', null],
      );
      final older = FoodCostWeeks.fromJson({'weeks': eggRollWeeks(each: false), 'dish': 'EGGROLL'});
      expect([for (final week in older.weeks.take(7)) week.dishes.single.each], everyElement(isNull));
      expect(DishSold.fromJson({'name': 'Egg roll', 'each': 3.5}).each, isNull);
      // a hub that says no dish back read them for none
      for (final said in <Object?>[null, 7, <String>[]]) {
        expect(FoodCostWeeks.fromJson({'weeks': eightWeeks(), 'dish': said}).dish, isNull, reason: '$said');
      }
      expect(FoodCostWeeks.fromJson({'weeks': eightWeeks()}).dish, isNull);
    });

    testWidgets('a dish opens to a button for its weeks, and the hub is asked nothing until it is tapped', (
      tester,
    ) async {
      final d = await pumpWeeks(tester);
      expect(key('dish-weeks:EGGROLL'), findsNothing);
      await openDish(tester, 'EGGROLL', weeks: false);
      expect(find.descendant(of: key('dish-weeks:EGGROLL'), matching: find.text('Week after week')), findsOneWidget);
      // a dish with sizes and options has it under them
      await openDish(tester, 'GTC', weeks: false);
      expect(
        tester.getRect(key('dish-weeks:GTC')).top,
        greaterThanOrEqualTo(tester.getRect(key('dish-size:GTC:Quart')).bottom),
      );
      // (beside it, since a dish may be given its own food cost from here, and what it costs to make and
      // what it sells for typed: dish_aim_button_test.dart, dish_cost_button_test.dart,
      // dish_price_button_test.dart)
      final more = sold.row(tester, 'dish-more:GTC');
      expect(more.sublist(more.length - 4), ['Week after week', 'Its own food cost', 'Cost to make', 'Price']);
      expect(d.t.hub.weeksAsks, 0);
      expect(key('weeks-title'), findsNothing);
      await stop(tester);
    });

    testWidgets('a tap opens the dish\'s eight weeks, read once for that dish with the same PIN', (tester) async {
      final d = await pumpWeeks(tester);
      final asked = d.t.hub.dishesAsks.length;
      await openDish(tester, 'EGGROLL');
      expect(said(tester, 'weeks-title'), 'Week after week');
      expect(said(tester, 'weeks-whose'), eggRoll);
      expect((d.t.hub.weeksAsks, d.t.hub.weeksAuth), (1, 'Bearer tok-admin'));
      expect(d.t.hub.weeksDishes, ['EGGROLL']);
      expect(d.t.hub.dishesAsks.length, asked);
      expect(rows(tester), [
        // what one sold for first, on every row that sold any: 3.50 since the price went up, 3.00 before
        [
          'Nov 9 to Nov 15',
          '140×',
          r'$490.00',
          '\$3.50 each · food cost 14.3% · cost \$70.00 · ${together('down from 15.0%')}',
        ],
        [
          'Nov 2 to Nov 8',
          '150×',
          r'$525.00',
          '\$3.50 each · food cost 15.0% · cost \$78.75 · ${together('up from 12.0%')}',
        ],
        [
          'Oct 26 to Nov 1',
          '120×',
          r'$360.00',
          '\$3.00 each · food cost 12.0% · cost \$43.20 · ${together('the same as before')}',
        ],
        // over its number, and nothing with a cost the week before to hold it beside; "sold at $3.00" would
        // repeat what the row has just said, and is left out
        [
          'Oct 19 to Oct 25',
          '100×',
          r'$300.00',
          '\$3.00 each · food cost 32.0%, over your 30%: \$3.20 each would meet it · cost \$96.00',
        ],
        ['Oct 12 to Oct 18', '90×', r'$270.00', '\$3.00 each · food cost 10.0% · cost \$18.00 · a cost for 60 of 90'],
        ['Oct 5 to Oct 11', '80×', r'$240.00', '\$3.00 each · no cost typed'],
        ['Sep 28 to Oct 4', '–', 'none sold'],
        // (the list of that week had no such dish)
        ['Sep 21 to Sep 27', '–', 'none sold'],
      ]);
      expect(said(tester, 'weeks-note'), contains('how many of the dish sold and for how much'));
      expect(said(tester, 'weeks-note'), contains('what one sold for, its options and sizes in it'));
      expect(said(tester, 'weeks-note'), isNot(contains('every dish that has a cost')));
      await stop(tester);
    });

    testWidgets('a hub that does not say what one sold for: the rows are as they were', (tester) async {
      await pumpWeeks(tester, ofDish: {'EGGROLL': eggRollWeeks(each: false)});
      await openDish(tester, 'EGGROLL');
      expect(find.textContaining(' each ·'), findsNothing);
      expect(rows(tester).take(6), [
        ['Nov 9 to Nov 15', '140×', r'$490.00', 'food cost 14.3% · cost \$70.00 · ${together('down from 15.0%')}'],
        ['Nov 2 to Nov 8', '150×', r'$525.00', 'food cost 15.0% · cost \$78.75 · ${together('up from 12.0%')}'],
        ['Oct 26 to Nov 1', '120×', r'$360.00', 'food cost 12.0% · cost \$43.20 · ${together('the same as before')}'],
        // (with nothing said before it, the mark says what one sold for itself)
        [
          'Oct 19 to Oct 25',
          '100×',
          r'$300.00',
          'food cost 32.0%, over your 30%: \$3.20 each would meet it (sold at \$3.00) · cost \$96.00',
        ],
        ['Oct 12 to Oct 18', '90×', r'$270.00', 'food cost 10.0% · cost \$18.00 · a cost for 60 of 90'],
        ['Oct 5 to Oct 11', '80×', r'$240.00', 'no cost typed'],
      ]);
      await stop(tester);
    });

    testWidgets('over its number, "sold at" stays where it is another figure than what one sold for', (tester) async {
      // 100 sold for 3.10 each; the 90 of them with a cost sold at 3.00, and those are the ones the mark is of
      final weeks = eggRollWeeks();
      weeks[3] = dishWeek('2026-10-19', '2026-10-25', {
        ...sold.dish('EGGROLL', 'Egg roll', 'sides', 100, '310.00', 0, '0.00'),
        'each': '3.10',
        ...cost('86.40', 90, '270.00', '32.0'),
        ...over('3.20', '3.00'),
      });
      await pumpWeeks(tester, ofDish: {'EGGROLL': weeks});
      await openDish(tester, 'EGGROLL');
      expect(rows(tester)[3], [
        'Oct 19 to Oct 25',
        '100×',
        r'$310.00',
        '\$3.10 each · food cost 32.0%, over your 30%: \$3.20 each would meet it (sold at \$3.00) · '
            'cost \$86.40 · a cost for 90 of 100',
      ]);
      await stop(tester);
    });

    testWidgets('over its number is in amber, a food cost that rose in red and one that fell in green', (tester) async {
      for (final dark in [false, true]) {
        await pumpWeeks(tester, dark: dark);
        await openDish(tester, 'EGGROLL');
        final context = tester.element(key('weeks-row:0'));
        final amber = markedInk(context), red = Theme.of(context).colorScheme.error;
        final green = dark ? PosColors.of(context).firedBorder : PosColors.of(context).firedText;
        final fell = parts(tester, 0), rose = parts(tester, 1), stayed = parts(tester, 2), isOver = parts(tester, 3);
        expect((fell.first.words, fell.first.color), ('\$3.50 each · food cost 14.3%', null));
        expect((fell.last.words, fell.last.color), (together('down from 15.0%'), green));
        expect((rose.last.words, rose.last.color, rose.last.weight), (together('up from 12.0%'), red, FontWeight.w600));
        expect((stayed.last.words, stayed.last.color), (together('the same as before'), null));
        // what one sold for is in plain letters, and the mark after it in amber
        expect((isOver[0].words, isOver[0].color), ('\$3.00 each', null));
        expect(isOver[1].words, startsWith('food cost 32.0%, over your 30%: '));
        expect(isOver[1].color, amber);
        expect((isOver.last.words, isOver.last.color), ('cost \$96.00', null));
        await stop(tester);
      }
    });

    testWidgets('a dish held to its category\'s own number says that number, and none where none is aimed for', (
      tester,
    ) async {
      final beer = [
        dishWeek('2026-11-09', '2026-11-15', {
          ...sold.dish('TSINGTAO', 'Tsingtao', 'beer', 96, '624.00', 96, '624.00'),
          ...cost('120.00', 96, '624.00', '19.2'),
          ...was('115.20', 90, '600.00', '19.2'),
          ...over('8.33', '6.50', own: 15),
        }),
        for (final week in eggRollWeeks().skip(7)) week,
      ];
      await pumpWeeks(tester, ofDish: {'TSINGTAO': beer});
      await openDish(tester, 'TSINGTAO');
      expect(said(tester, 'weeks-whose'), 'Tsingtao · each row is seven days, the newest first');
      expect(rows(tester).first, [
        'Nov 9 to Nov 15',
        '96×',
        r'$624.00',
        'food cost 19.2%, over your 15%: \$8.33 each would meet it (sold at \$6.50) · cost \$120.00 · '
            '${together('the same as before')}',
      ]);
      await stop(tester);
      // with no number anywhere, the hub marks nothing and the row says the food cost
      await pumpWeeks(tester, ofDish: {'EGGROLL': eggRollWeeks(aim: null)});
      await openDish(tester, 'EGGROLL');
      expect(rows(tester)[3], ['Oct 19 to Oct 25', '100×', r'$300.00', '\$3.00 each · food cost 32.0% · cost \$96.00']);
      expect([for (final part in parts(tester, 3)) part.color], everyElement(isNull));
      await stop(tester);
    });

    testWidgets('a hub that reads the weeks and not yet a dish\'s own says so, and no week is shown as none sold', (
      tester,
    ) async {
      final d = await pumpWeeks(tester, noDish: true);
      await openDish(tester, 'EGGROLL');
      expect(said(tester, 'weeks-title'), 'Week after week');
      expect(
        said(tester, 'weeks-error'),
        'This hub is older than a dish week after week. Update the hub to see it here.',
      );
      expect(key('weeks-list'), findsNothing);
      expect(find.text('none sold'), findsNothing);
      // the hub is updated: the weeks come
      d.t.hub.dishWeeks = {'EGGROLL': eggRollWeeks()};
      await tester.tap(find.descendant(of: find.byType(SpanError), matching: find.text('Try again')));
      await tester.pumpAndSettle();
      expect(key('weeks-error'), findsNothing);
      expect(rows(tester), hasLength(8));
      expect(d.t.hub.weeksDishes, ['EGGROLL', 'EGGROLL']);
      await stop(tester);
    });

    testWidgets('a hub that read the weeks for another dish is not believed either', (tester) async {
      // (it says GTC back for the weeks asked of the egg roll)
      final d = await pumpWeeks(tester, before: (hub) => hub.weeksDishSaid = 'GTC');
      await openDish(tester, 'EGGROLL');
      expect(d.t.hub.weeksDishes, ['EGGROLL']);
      expect(said(tester, 'weeks-error'), startsWith('This hub is older than a dish week after week.'));
      expect(key('weeks-list'), findsNothing);
      // the dish it was asked for, said back: its weeks are shown
      d.t.hub.weeksDishSaid = null;
      await tester.tap(find.descendant(of: find.byType(SpanError), matching: find.text('Try again')));
      await tester.pumpAndSettle();
      expect(rows(tester), hasLength(8));
      await stop(tester);
    });

    testWidgets('a week that names other dishes too is read for this dish alone', (tester) async {
      final weeks = eggRollWeeks();
      final wings = sold.dish('WINGS', 'Chicken wings', 'sides', 60, '777.00', 50, '650.00');
      // the newest week names the wings before the egg roll, the next one the wings and no egg roll
      weeks[0] = {
        ...weeks[0],
        'dishes': [wings, ...weeks[0]['dishes'] as List],
      };
      weeks[1] = {
        ...weeks[1],
        'dishes': [wings],
      };
      await pumpWeeks(tester, ofDish: {'EGGROLL': weeks});
      await openDish(tester, 'EGGROLL');
      expect(rows(tester)[0].take(3), ['Nov 9 to Nov 15', '140×', r'$490.00']);
      expect(rows(tester)[1], ['Nov 2 to Nov 8', '–', 'none sold']);
      await stop(tester);
    });

    testWidgets('a dish the menu has dropped since, a hub from before any weeks, and a hub that is away', (
      tester,
    ) async {
      // the hub refuses a code its menu does not have, in its own words
      await pumpWeeks(tester, ofDish: {});
      await openDish(tester, 'EGGROLL');
      expect(said(tester, 'weeks-error'), 'The menu has no such dish now.');
      await stop(tester);
      await pumpWeeks(tester, older: true);
      await openDish(tester, 'EGGROLL');
      expect(said(tester, 'weeks-error'), startsWith('This hub is older than'));
      await stop(tester);
      final d = await pumpWeeks(tester);
      await openDish(tester, 'EGGROLL', weeks: false);
      d.t.hub.down = true;
      await sold.tapKey(tester, 'dish-weeks:EGGROLL');
      expect(said(tester, 'weeks-error'), 'The hub is not answering');
      d.t.hub.down = false;
      await tester.tap(find.descendant(of: find.byType(SpanError), matching: find.text('Try again')));
      await tester.pumpAndSettle();
      expect(rows(tester), hasLength(8));
      await stop(tester);
    });

    testWidgets('the sheet does not move when the dish\'s weeks come, and put away the dish is still open', (
      tester,
    ) async {
      final held_ = Completer<void>();
      final d = await pumpWeeks(tester, size: const Size(390, 844));
      await openDish(tester, 'EGGROLL', weeks: false);
      final asked = d.t.hub.dishesAsks.length;
      final button = tester.getRect(key('dish-weeks:EGGROLL'));
      d.t.hub.weeksHeld = held_;
      await tester.tap(key('dish-weeks:EGGROLL'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(key('weeks-reading'), findsOneWidget);
      final title = tester.getRect(key('weeks-title')), whose = tester.getRect(key('weeks-whose'));
      expect(said(tester, 'weeks-whose'), eggRoll);
      held_.complete();
      d.t.hub.weeksHeld = null;
      await tester.pumpAndSettle();
      expect(rows(tester), hasLength(8));
      expect((tester.getRect(key('weeks-title')), tester.getRect(key('weeks-whose'))), (title, whose));
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(key('weeks-title'), findsNothing);
      expect(tester.getRect(key('dish-weeks:EGGROLL')), button);
      expect(d.t.hub.dishesAsks.length, asked);
      // the weeks of all the dishes are still behind their own button (up the list), and ask for no dish
      await tester.scrollUntilVisible(key('dishes-weeks'), -150, scrollable: find.byType(Scrollable).first);
      await sold.tapKey(tester, 'dishes-weeks');
      expect(said(tester, 'weeks-whose'), allDishes);
      expect(d.t.hub.weeksDishes, ['EGGROLL', null]);
      await stop(tester);
    });
  });

  group('each size week after week', () {
    const overPint = r'food cost 28.7%, over your 27%: $14.82 each would meet it';
    const overQuart = r'food cost 28.1%, over your 27%: $25.93 each would meet it';
    const noneSold = ['–', 'none sold'];

    test('the app reads the sizes the hub names, and each size\'s row of every week', () {
      final read = FoodCostWeeks.fromJson({'weeks': chickenWeeks(), 'dish': 'GTC', 'sizes': chickenSizes});
      expect(read.sizes, [
        (variant: 'GTC:pint', name: 'Pint'),
        (variant: 'GTC:quart', name: 'Quart'),
        (variant: 'GTC:lunch', name: 'Lunch'),
      ]);
      expect(read.tellsSizes, isTrue);
      final newest = read.weeks.first.dishes.single;
      expect([for (final size in newest.sizes) size.variant], ['GTC:pint', 'GTC:quart', 'GTC:lunch']);
      // what one of a size sold for is the size's own, beside the dish's
      expect(newest.each, '17.45');
      expect([for (final size in newest.sizes) size.each], ['14.95', '24.95', null]);
      final quart = newest.sizes[1];
      expect((quart.count, quart.amount, quart.cost?.percent, quart.over?.each), (10, '249.50', '28.1', '25.93'));
      expect(SoldRow.fromJson({'name': 'Pint', 'variant': 7, 'each': 13.95}).variant, isNull);
      expect(SoldRow.fromJson({'name': 'Pint', 'variant': 7, 'each': 13.95}).each, isNull);
      // a hub from before it names none, and so does one that says something else there
      for (final said in <Object?>[null, 'Pint', 7, <Object>[]]) {
        final none = FoodCostWeeks.fromJson({'weeks': chickenWeeks(), 'dish': 'GTC', 'sizes': said});
        expect(none.sizes, isEmpty, reason: '$said');
        expect(none.tellsSizes, isFalse, reason: '$said');
      }
      expect(FoodCostWeeks.fromJson({'weeks': chickenWeeks(), 'dish': 'GTC'}).tellsSizes, isFalse);
      // what is no size is left out, a size with no name goes by its code, and one size is none to pick between
      final some = FoodCostWeeks.fromJson({
        'weeks': chickenWeeks(),
        'dish': 'GTC',
        'sizes': [
          7,
          {'name': 'Pint'},
          {'variant': '', 'name': 'Pint'},
          {'variant': 'GTC:quart'},
        ],
      });
      expect(some.sizes, [(variant: 'GTC:quart', name: 'GTC:quart')]);
      expect(some.tellsSizes, isFalse);
    });

    testWidgets('a dish with sizes has them to pick between over its weeks, all of them together at first', (
      tester,
    ) async {
      final d = await pumpWeeks(tester);
      await openDish(tester, 'GTC');
      expect((said(tester, 'weeks-title'), said(tester, 'weeks-whose')), ('Week after week', chicken));
      // in the hub's order, after all of them together, which is the one picked
      expect(sizeButtons(tester), [('All sizes', true), ('Pint', false), ('Quart', false), ('Lunch', false)]);
      // over the first week, within the list
      final buttons = tester.getRect(key('weeks-sizes'));
      expect(buttons.bottom, lessThanOrEqualTo(tester.getRect(key('weeks-row:0')).top));
      expect(buttons.top, greaterThanOrEqualTo(tester.getRect(key('weeks-list')).top));
      expect(find.descendant(of: key('weeks-list'), matching: key('weeks-sizes')), findsOneWidget);
      // the rows are the dish's own, as they were: what one sold for moved with the sizes, no price changed
      expect(rows(tester).take(3), [
        [
          'Nov 9 to Nov 15',
          '40×',
          r'$698.00',
          '\$17.45 each · food cost 27.2%, over your 27%: \$17.60 each would meet it · cost \$190.00 · '
              '${together('down from 28.3%')}',
        ],
        [
          'Nov 2 to Nov 8',
          '40×',
          r'$778.00',
          '\$19.45 each · food cost 28.3%, over your 27%: \$20.38 each would meet it · cost \$220.00 · '
              '${together('down from 28.7%')}',
        ],
        ['Oct 26 to Nov 1', '40×', r'$558.00', '\$13.95 each · $overPint · cost \$160.00'],
      ]);
      expect(d.t.hub.weeksAsks, 1);
      expect(d.t.hub.weeksDishes, ['GTC']);
      // the way the buttons of the days are made: the one picked is filled, and none has a check mark
      final chip = tester.element(key('weeks-size:all'));
      expect(ChipTheme.of(chip).showCheckmark, isFalse);
      expect(find.descendant(of: key('weeks-sizes'), matching: find.byIcon(Icons.check)), findsNothing);
      await stop(tester);
    });

    testWidgets('a size picked shows the eight weeks of that size alone, and the hub is not asked again', (
      tester,
    ) async {
      final d = await pumpWeeks(tester);
      await openDish(tester, 'GTC');
      await pickSize(tester, 'GTC:pint');
      expect(sizeButtons(tester), [('All sizes', false), ('Pint', true), ('Quart', false), ('Lunch', false)]);
      // the pint's price is the price: 14.95 in the newest week and 13.95 before, however many quarts sold
      expect(rows(tester), [
        [
          'Nov 9 to Nov 15',
          '30×',
          r'$448.50',
          '\$14.95 each · food cost 26.8% · cost \$120.00 · ${together('down from 28.7%')}',
        ],
        [
          'Nov 2 to Nov 8',
          '20×',
          r'$279.00',
          '\$13.95 each · $overPint · cost \$80.00 · ${together('the same as before')}',
        ],
        ['Oct 26 to Nov 1', '40×', r'$558.00', '\$13.95 each · $overPint · cost \$160.00'],
        ['Oct 19 to Oct 25', '10×', r'$139.50', '\$13.95 each · $overPint · cost \$40.00'],
        // none of this size in a week the dish sold; none of anything; a week that names no sizes; no dish
        ['Oct 12 to Oct 18', ...noneSold],
        ['Oct 5 to Oct 11', ...noneSold],
        ['Sep 28 to Oct 4', ...noneSold],
        ['Sep 21 to Sep 27', ...noneSold],
      ]);
      await pickSize(tester, 'GTC:quart');
      expect(sizeButtons(tester), [('All sizes', false), ('Pint', false), ('Quart', true), ('Lunch', false)]);
      expect(rows(tester).take(5), [
        [
          'Nov 9 to Nov 15',
          '10×',
          r'$249.50',
          '\$24.95 each · $overQuart · cost \$70.00 · ${together('the same as before')}',
        ],
        // (no cost known the week before: nothing to hold it beside)
        ['Nov 2 to Nov 8', '20×', r'$499.00', '\$24.95 each · $overQuart · cost \$140.00'],
        ['Oct 26 to Nov 1', ...noneSold],
        // the mark is of the two with a cost, which sold at another price than the four did: the row says both
        [
          'Oct 19 to Oct 25',
          '4×',
          r'$103.80',
          '\$25.95 each · $overQuart (sold at \$24.95) · cost \$14.00 · a cost for 2 of 4',
        ],
        ['Oct 12 to Oct 18', ...noneSold],
      ]);
      // a size with no cost typed says what one sold for all the same
      await pickSize(tester, 'GTC:lunch');
      expect(rows(tester)[4], ['Oct 12 to Oct 18', '5×', r'$47.50', r'$9.50 each · no cost typed']);
      expect([
        for (final (at, row) in rows(tester).indexed)
          if (at != 4) row.skip(1),
      ], everyElement(noneSold));
      // and all of them together again: the dish's own rows, the week that names no sizes among them
      await pickSize(tester, 'all');
      expect(sizeButtons(tester).first, ('All sizes', true));
      expect(rows(tester)[0].take(3), ['Nov 9 to Nov 15', '40×', r'$698.00']);
      expect(rows(tester)[4], ['Oct 12 to Oct 18', '5×', r'$47.50', r'$9.50 each · no cost typed']);
      expect(rows(tester)[6], ['Sep 28 to Oct 4', '3×', r'$41.85', r'$13.95 each · no cost typed']);
      // every one of them from the one answer
      expect(d.t.hub.weeksAsks, 1);
      expect(d.t.hub.weeksDishes, ['GTC']);
      await stop(tester);
    });

    testWidgets('a size over its number is said in amber, and with no number nothing is', (tester) async {
      await pumpWeeks(tester);
      await openDish(tester, 'GTC');
      await pickSize(tester, 'GTC:pint');
      final context = tester.element(key('weeks-row:1'));
      final amber = markedInk(context);
      expect(
        [for (final part in parts(tester, 1)) part.words],
        [r'$13.95 each', overPint, r'cost $80.00', together('the same as before')],
      );
      expect([for (final part in parts(tester, 1)) part.color == amber], [false, true, false, false]);
      // within its number in the newest week: nothing in amber
      expect([for (final part in parts(tester, 0)) part.color == amber], everyElement(isFalse));
      await stop(tester);
      await pumpWeeks(tester, ofDish: {'GTC': chickenWeeks(aim: null)});
      await openDish(tester, 'GTC');
      await pickSize(tester, 'GTC:pint');
      expect(rows(tester)[1].last, '\$13.95 each · food cost 28.7% · cost \$80.00 · ${together('the same as before')}');
      await stop(tester);
    });

    testWidgets('a dish of one size has nothing to pick, and neither has a hub from before it', (tester) async {
      // the egg roll: the hub names no sizes of it
      await pumpWeeks(tester);
      await openDish(tester, 'EGGROLL');
      expect(key('weeks-sizes'), findsNothing);
      expect(find.byType(ChoiceChip).hitTestable(), findsNothing);
      expect(rows(tester)[0].take(3), ['Nov 9 to Nov 15', '140×', r'$490.00']);
      expect(said(tester, 'weeks-note'), isNot(contains('With a size picked')));
      await stop(tester);
      // a hub that names none of the chicken's either (one from before it): the dish's weeks as they were
      await pumpWeeks(tester, sizes: {});
      await openDish(tester, 'GTC');
      expect(key('weeks-sizes'), findsNothing);
      expect(rows(tester)[0].take(3), ['Nov 9 to Nov 15', '40×', r'$698.00']);
      expect(rows(tester), hasLength(8));
      expect(said(tester, 'weeks-note'), isNot(contains('With a size picked')));
      await stop(tester);
      // and one size named is none to pick between
      await pumpWeeks(
        tester,
        sizes: {
          'GTC': [chickenSizes.first],
        },
      );
      await openDish(tester, 'GTC');
      expect(key('weeks-sizes'), findsNothing);
      await stop(tester);
      // the weeks of all the dishes have none either, whatever sizes a hub may name with no dish asked for
      await pumpWeeks(tester, sizes: {'': chickenSizes});
      await sold.tapKey(tester, 'dishes-weeks');
      expect(key('weeks-list'), findsOneWidget);
      expect(key('weeks-sizes'), findsNothing);
      expect(rows(tester), hasLength(8));
      await stop(tester);
    });

    testWidgets('the note says what a size picked reads, where there are sizes to pick', (tester) async {
      await pumpWeeks(tester);
      await openDish(tester, 'GTC');
      final note = said(tester, 'weeks-note');
      expect(note, contains('what one sold for, its options and sizes in it'));
      expect(
        note,
        endsWith(
          'With a size picked, the rows are of that size alone: what one sold for then moves with its price and '
          'its options, and not with how many of each size went out.',
        ),
      );
      // the same words whichever is picked: nothing more changes than the rows
      await pickSize(tester, 'GTC:quart');
      expect(said(tester, 'weeks-note'), note);
      await stop(tester);
    });

    testWidgets('the sizes come with the weeks and move nothing, and picking one leaves the buttons where they are', (
      tester,
    ) async {
      final held_ = Completer<void>();
      final d = await pumpWeeks(tester, size: const Size(390, 844));
      await openDish(tester, 'GTC', weeks: false);
      d.t.hub.weeksHeld = held_;
      await tester.tap(key('dish-weeks:GTC'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(key('weeks-reading'), findsOneWidget);
      expect(key('weeks-sizes'), findsNothing);
      final title = tester.getRect(key('weeks-title')), whose = tester.getRect(key('weeks-whose'));
      final reading = tester.getRect(find.ancestor(of: key('weeks-reading'), matching: find.byType(Expanded)).first);
      held_.complete();
      d.t.hub.weeksHeld = null;
      await tester.pumpAndSettle();
      // the heading is where it was, and the buttons and the rows are in the room the waiting stood in
      expect((tester.getRect(key('weeks-title')), tester.getRect(key('weeks-whose'))), (title, whose));
      expect(tester.getRect(find.ancestor(of: key('weeks-list'), matching: find.byType(Expanded)).first), reading);
      expect(tester.getRect(key('weeks-sizes')).top, greaterThanOrEqualTo(reading.top));
      // a size picked: the heading and every button stand where they stood
      Map<String, Rect> places() => {
        for (final id in ['all', 'GTC:pint', 'GTC:quart', 'GTC:lunch']) id: tester.getRect(key('weeks-size:$id')),
      };
      final before = places();
      await pickSize(tester, 'GTC:quart');
      expect(places(), before);
      expect((tester.getRect(key('weeks-title')), tester.getRect(key('weeks-whose'))), (title, whose));
      expect(said(tester, 'weeks-whose'), chicken);
      await pickSize(tester, 'GTC:quart'); // tapped again it stays picked
      expect(sizeButtons(tester)[2], ('Quart', true));
      // put away and opened again, it opens on all of them together, read fresh
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(key('weeks-title'), findsNothing);
      await sold.tapKey(tester, 'dish-weeks:GTC');
      expect(sizeButtons(tester).first, ('All sizes', true));
      expect(d.t.hub.weeksDishes, ['GTC', 'GTC']);
      await stop(tester);
    });
  });

  group('nothing moves', () {
    testWidgets('the sheet is as high, and its heading where it was, when the weeks come', (tester) async {
      final held_ = Completer<void>();
      final d = await pumpWeeks(tester, size: const Size(390, 844), before: (hub) => hub.weeksHeld = held_);
      await tester.tap(key('dishes-weeks'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600)); // the sheet is up, and the hub has not answered
      expect(key('weeks-reading'), findsOneWidget);
      expect(key('weeks-list'), findsNothing);
      final title = tester.getRect(key('weeks-title')), whose = tester.getRect(key('weeks-whose'));
      final reading = tester.getRect(find.ancestor(of: key('weeks-reading'), matching: find.byType(Expanded)).first);
      expect(said(tester, 'weeks-whose'), allDishes);
      held_.complete();
      d.t.hub.weeksHeld = null;
      await tester.pumpAndSettle();
      expect(key('weeks-reading'), findsNothing);
      expect(rows(tester), hasLength(8));
      expect(tester.getRect(key('weeks-title')), title);
      expect(tester.getRect(key('weeks-whose')), whose);
      // the weeks are laid out in the room the waiting stood in
      expect(tester.getRect(find.ancestor(of: key('weeks-list'), matching: find.byType(Expanded)).first), reading);
      await stop(tester);
    });

    testWidgets('put away before the hub answers, nothing breaks and Dishes sold is as it was', (tester) async {
      for (final fails in [false, true]) {
        final held_ = Completer<void>();
        final d = await pumpWeeks(tester, before: (hub) => hub.weeksHeld = held_);
        final shown = said(tester, 'dishes-shown');
        await tester.tap(key('dishes-weeks'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(key('weeks-reading'), findsOneWidget);
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        expect(key('weeks-title'), findsNothing);
        // and then the hub answers, or says it cannot
        if (fails) d.t.hub.weeks = null;
        held_.complete();
        d.t.hub.weeksHeld = null;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'fails: $fails');
        expect(d.t.hub.weeksAsks, 1);
        expect(said(tester, 'dishes-shown'), shown);
        expect(key('weeks-title'), findsNothing);
        await stop(tester);
      }
    });

    testWidgets('put away, Dishes sold is as it was', (tester) async {
      final d = await pumpWeeks(tester);
      await show(tester, 'dinner:sides');
      final asked = d.t.hub.dishesAsks.length;
      final shown = said(tester, 'dishes-shown'), at = tester.getRect(key('dishes-weeks'));
      await sold.tapKey(tester, 'dishes-weeks');
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(key('weeks-title'), findsNothing);
      expect((said(tester, 'dishes-shown'), tester.getRect(key('dishes-weeks'))), (shown, at));
      expect(d.t.hub.dishesAsks.length, asked);
      // opened again, the hub is asked again: the weeks are read fresh
      await sold.tapKey(tester, 'dishes-weeks');
      expect(d.t.hub.weeksAsks, 2);
      await stop(tester);
    });
  });

  group('a hub that does not say it', () {
    testWidgets('a hub from before it says so in the sheet, and the weeks come once it is updated', (tester) async {
      final d = await pumpWeeks(tester, older: true);
      // the button is there: the days have a food cost
      await sold.tapKey(tester, 'dishes-weeks');
      expect(said(tester, 'weeks-title'), 'Food cost week after week');
      expect(
        said(tester, 'weeks-error'),
        'This hub is older than the food cost week after week. Update the hub to see it here.',
      );
      expect(key('weeks-list'), findsNothing);
      d.t.hub.weeks = eightWeeks();
      await tester.tap(find.descendant(of: find.byType(SpanError), matching: find.text('Try again')));
      await tester.pumpAndSettle();
      expect(key('weeks-error'), findsNothing);
      expect(rows(tester), hasLength(8));
      await stop(tester);
    });

    testWidgets('with the hub away the sheet says so, and asks again when told to', (tester) async {
      final d = await pumpWeeks(tester);
      d.t.hub.down = true;
      await sold.tapKey(tester, 'dishes-weeks');
      expect(said(tester, 'weeks-error'), 'The hub is not answering');
      d.t.hub.down = false;
      await tester.tap(find.descendant(of: find.byType(SpanError), matching: find.text('Try again')));
      await tester.pumpAndSettle();
      expect(rows(tester), hasLength(8));
      expect(d.t.hub.weeksAsks, 1);
      await stop(tester);
    });

    testWidgets('a hub that says no weeks shows none, and the note', (tester) async {
      await pumpWeeks(tester, weeks: []);
      await sold.tapKey(tester, 'dishes-weeks');
      expect(rows(tester), isEmpty);
      expect(key('weeks-note'), findsOneWidget);
      await stop(tester);
    });
  });

  group('on every screen', () {
    for (final (name, size, scale) in [
      ('a desk', const Size(1100, 900), 1.0),
      ('a tablet upright', const Size(768, 1024), 1.0),
      ('a phone', const Size(390, 844), 1.0),
      ('a phone at large type', const Size(390, 844), 1.6),
      ('a small phone', const Size(320, 568), 1.0),
      ('a small phone at large type', const Size(320, 568), 1.6),
    ]) {
      testWidgets('every row is within the sheet and no figure is cut, on $name', (tester) async {
        for (final id in [null, 'dinner:sides', 'EGGROLL', 'GTC']) {
          await pumpWeeks(tester, size: size, scale: scale);
          if (id == 'EGGROLL') {
            await openDish(tester, 'EGGROLL');
          } else if (id == 'GTC') {
            // a dish with sizes, one of them picked: the buttons are within the sheet, each whole
            await openDish(tester, 'GTC');
            await pickSize(tester, 'GTC:quart');
            final sheet = tester.getRect(key('weeks-list'));
            for (final one in ['all', 'GTC:pint', 'GTC:quart', 'GTC:lunch']) {
              final button = tester.getRect(key('weeks-size:$one'));
              expect(button.left >= sheet.left && button.right <= sheet.right + 0.01, isTrue, reason: '$name, $one');
            }
          } else {
            if (id != null) await show(tester, id);
            await sold.tapKey(tester, 'dishes-weeks');
          }
          expect(tester.takeException(), isNull, reason: '$name, $id');
          final list = tester.getRect(key('weeks-list'));
          expect(list.width, lessThanOrEqualTo(size.width));
          for (var at = 0; at < 8; at++) {
            await tester.scrollUntilVisible(key('weeks-row:$at'), 60, scrollable: find.byType(Scrollable).last);
            final row = tester.getRect(key('weeks-row:$at'));
            expect(row.left >= list.left && row.right <= list.right + 0.01, isTrue, reason: '$name, row $at: $row');
            // every text of the row is within it, the figure at its end too
            for (final text in find.descendant(of: key('weeks-row:$at'), matching: find.byType(Text)).evaluate()) {
              final rect = tester.getRect(find.byWidget(text.widget));
              expect(rect.left >= row.left - 0.01 && rect.right <= row.right + 0.01, isTrue, reason: '$name: $rect');
            }
          }
          // the heading is over the list, not scrolled away with it, and no row runs under it
          expect(tester.getRect(key('weeks-title')).bottom, lessThanOrEqualTo(tester.getRect(key('weeks-whose')).top));
          expect(tester.getRect(key('weeks-whose')).bottom, lessThanOrEqualTo(list.top + 0.01));
          expect(tester.getRect(key('weeks-list')), list);
          expect(tester.takeException(), isNull, reason: '$name, $id');
          await stop(tester);
        }
      });
    }
  });
}
