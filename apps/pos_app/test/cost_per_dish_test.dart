import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/dishes_report.dart';
import 'package:pos_app/menu_admin.dart';
import 'package:pos_app/sales_report.dart';
import 'package:pos_app/screens/dishes_screen.dart';
import 'package:pos_app/screens/menu_editor.dart';
import 'package:pos_app/screens/sales_screen.dart';
import 'package:pos_app/settings.dart';

import 'dishes_report_test.dart' as dishes;
import 'hub.dart';
import 'menu_editor_test.dart' show catalogJson;
import 'sales_report_test.dart' as sales;

/// What a dish costs to make (docs/cost-per-dish.md): the owner types a cost for a size in the menu editor,
/// and Sales and Dishes sold say what the dishes cost and leave. The hub does every sum; these tests are
/// about the screens saying what the hub said, saying nothing where it said nothing, and the editor's box.

/// What the hub says of the cost of some dishes, or of the days before with [prefix] `before_`.
Map<String, dynamic> costs(String cost, int count, String amount, String left, String? percent, {String prefix = ''}) =>
    {
      '${prefix}cost': cost,
      '${prefix}costed_count': count,
      '${prefix}costed_amount': amount,
      '${prefix}left': left,
      '${prefix}cost_percent': percent,
    };

/// The week of `dishes_report_test.dart` on a hub where a cost is typed for the egg roll, the beer, the pint
/// of General Tso's (not its quart) and the Mai Tai, which sold none this week; the dragon roll and the rest
/// have none.
Map<String, dynamic> costedDishes() {
  final report = dishes.week();
  final rows = (report['dishes'] as List).cast<Map<String, dynamic>>();
  Map<String, dynamic> named(String item) => rows.firstWhere((row) => row['item'] == item);
  final pint = {
    ...costs('213.20', 52, '725.40', '512.20', '29.4'),
    ...costs('196.80', 48, '669.60', '472.80', '29.4', prefix: 'before_'),
  };
  named('EGGROLL').addAll({
    ...costs('70.00', 140, '490.00', '420.00', '14.3'),
    ...costs('75.00', 150, '525.00', '450.00', '14.3', prefix: 'before_'),
  });
  named('TSINGTAO').addAll({
    ...costs('120.00', 96, '624.00', '504.00', '19.2'),
    ...costs('120.00', 96, '624.00', '504.00', '19.2', prefix: 'before_'),
  });
  named('GTC').addAll(pint);
  ((named('GTC')['sizes'] as List).first as Map<String, dynamic>).addAll(pint);
  named('MAITAI').addAll({
    ...costs('0.00', 0, '0.00', '0.00', null),
    ...costs('7.50', 3, '36.00', '28.50', '20.8', prefix: 'before_'),
  });
  report['span'] = {...report['span'] as Map<String, dynamic>, ...costs('403.20', 288, '1839.40', '1436.20', '21.9')};
  report['before'] = {
    ...report['before'] as Map<String, dynamic>,
    ...costs('399.30', 297, '1854.60', '1455.30', '21.5'),
  };
  return report;
}

/// The week of `sales_report_test.dart` on that hub: a cost is known for dishes that sold for 13,000.00 of
/// the 14,210.50, on two of its days for all that sold and on one for nothing that did.
Map<String, dynamic> costedSales() {
  final report = sales.week();
  final span = report['span'] as Map<String, dynamic>;
  span['food_cost'] = costs('4100.00', 1650, '13000.00', '8900.00', '31.5');
  final days = (span['days'] as List).cast<Map<String, dynamic>>();
  days[0]['food_cost'] = costs('360.00', 150, '1150.00', '790.00', '31.3');
  days[2]['food_cost'] = costs('400.00', 170, '1390.25', '990.25', '28.8');
  for (final i in [3, 4, 5, 6]) {
    days[i]['food_cost'] = costs('835.00', 300, '2614.94', '1779.94', '31.9');
  }
  (report['before'] as Map<String, dynamic>)['food_cost'] = costs('3900.00', 1600, '12000.00', '8100.00', '32.5');
  return report;
}

/// The small menu of `menu_editor_test.dart` as a hub that keeps costs sends it: each size says its cost.
Map<String, dynamic> costedCatalog({int revision = 7, String? cost}) {
  final json = catalogJson(revision: revision);
  for (final variant in ((json['catalog'] as Map)['variant'] as List).cast<Map<String, dynamic>>()) {
    variant['cost'] = cost;
  }
  return json;
}

/// The menu editor on a hub that answers [catalog] and keeps what is saved in [sent].
Future<void> pumpEditor(
  WidgetTester tester,
  Map<String, dynamic> Function() catalog,
  List<Map<String, dynamic>> sent, {
  void Function(Map<String, dynamic> saved)? onSave,
}) async {
  final api = PosApi(
    Settings(device: 'mac1', endpoints: ['http://hub:8000']),
    client: MockClient((request) async {
      switch (request.url.path) {
        case '/admin/menu':
          return http.Response.bytes(
            utf8.encode(jsonEncode(catalog())),
            200,
            headers: {'content-type': 'application/json'},
          );
        case '/admin/menu/changes':
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          sent.add(body);
          onSave?.call(body);
          return http.Response(jsonEncode({'revision': 8, 'updated': 1, 'errors': [], 'warnings': []}), 200);
      }
      return http.Response('{}', 404);
    }),
  );
  await tester.binding.setSurfaceSize(const Size(1400, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: MenuEditorScreen(api: api, settings: api.settings, token: 'tok'),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text("General Tso's Chicken"));
  await tester.pumpAndSettle();
}

String said(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(ValueKey(key))).data ?? '';

DishMeasure measure(WidgetTester tester) =>
    tester.widget<SegmentedButton<DishMeasure>>(find.byType(SegmentedButton<DishMeasure>)).selected.single;

void main() {
  group('what the reports read', () {
    test('a cost the hub said, and none where it said none', () {
      final cost = FoodCost.of(costs('403.20', 288, '1839.40', '1436.20', '21.9'))!;
      expect(
        (cost.cost, cost.count, cost.sales, cost.left, cost.percent),
        ('403.20', 288, '1839.40', '1436.20', '21.9'),
      );
      expect((cost.leftMoney, cost.percentWords), (1436.20, 'food cost 21.9%'));
      // sold for nothing: no percentage to say
      expect(FoodCost.of(costs('1.00', 2, '0.00', '-1.00', null))!.percentWords, '');
      // nothing said, a row from a hub before it, or a cost known for none of them: no cost
      expect(FoodCost.of(null), isNull);
      expect(FoodCost.of({'count': 3, 'amount': '9.00'}), isNull);
      expect(FoodCost.of(costs('0.00', 0, '0.00', '0.00', null)), isNull);
      expect(FoodCost.of('4.10'), isNull);
      // the days before are read by their own names
      final row = {
        ...costs('0.00', 0, '0.00', '0.00', null),
        ...costs('7.50', 3, '36.00', '28.50', '20.8', prefix: 'before_'),
      };
      expect(FoodCost.of(row), isNull);
      expect(FoodCost.of(row, 'before_')!.left, '28.50');
    });

    test('the sales of a span and of each of its days', () {
      final report = SalesReport.fromJson(costedSales());
      expect((report.span.foodCost!.left, report.before.foodCost!.left), ('8900.00', '8100.00'));
      expect(
        [for (final day in report.span.days) day.foodCost?.left],
        ['790.00', null, '990.25', '1779.94', '1779.94', '1779.94', '1779.94'],
      );
      final plain = SalesReport.fromJson(sales.week());
      expect(plain.span.foodCost, isNull);
      expect(plain.span.days.every((day) => day.foodCost == null), isTrue);
    });

    test('a dish, its sizes, and the span of the dishes', () {
      final report = DishesReport.fromJson(costedDishes());
      expect((report.span.cost!.left, report.before.cost!.left), ('1436.20', '1455.30'));
      final chicken = report.dishes.firstWhere((dish) => dish.id == 'GTC');
      expect(
        (chicken.cost!.count, chicken.count, chicken.cost!.left, chicken.beforeCost!.left),
        (52, 86, '512.20', '472.80'),
      );
      expect([for (final size in chicken.sizes) size.cost?.left], ['512.20', null]);
      expect(chicken.options.every((option) => option.cost == null), isTrue);
      final maiTai = report.dishes.firstWhere((dish) => dish.id == 'MAITAI');
      expect((maiTai.cost, maiTai.beforeCost!.left), (null, '28.50')); // none sold this week
      expect(report.dishes.firstWhere((dish) => dish.id == 'DRAGON').cost, isNull);
      expect(DishesReport.fromJson(dishes.week()).span.cost, isNull);
    });

    test('by what they leave: the dishes a cost is known for, and after them the ones it is not', () {
      final rows = DishesReport.fromJson(costedDishes()).dishes;
      List<String> names(DishSort sort) => [for (final dish in sortedDishes(rows, sort)) dish.name];
      expect(names(DishSort.mostLeft), [
        "General Tso's Chicken", // 512.20
        'Tsingtao', // 504.00
        'Egg roll', // 420.00
        'Dragon roll', // not known: by what they sold for
        'Combination Plate',
        'Open Food',
        'Mai Tai',
        'Salmon nigiri',
        'Scallion pancake',
      ]);
      // worst first is the least left, never a dish whose cost nobody typed
      expect(names(DishSort.leastLeft).take(4), ['Egg roll', 'Tsingtao', "General Tso's Chicken", 'Mai Tai']);
      expect(names(DishSort.leastLeft).last, 'Dragon roll');
      expect((DishSort.mostLeft.afterCost, DishSort.mostMoney.afterCost), (true, false));
    });
  });

  group('Dishes sold', () {
    testWidgets('says what the dishes cost and leave, of the ones a cost is known for', (tester) async {
      await dishes.pumpDishes(tester, dishes: {dishes.theWeek: costedDishes()});
      expect(dishes.row(tester, 'dishes-cost'), [
        'They cost to make',
        r'$403.20',
        r'288 of them have a cost: those sold for $1,839.40',
      ]);
      expect(dishes.row(tester, 'dishes-left'), [
        'That leaves',
        r'$1,436.20',
        'down 1.3%',
        r'food cost 21.9% · $1,455.30 before',
      ]);
      // the list is as it was until it is asked to stand by what each leaves
      expect(measure(tester), DishMeasure.count);
      expect(dishes.listed(tester).first, 'Egg roll');
      expect(dishes.row(tester, 'dish-row:EGGROLL').last, 'Appetizers · 150 before · down 6.7%');
      expect(said(tester, 'dishes-note'), contains('A dish with no cost typed is left out of those figures'));
    });

    testWidgets('After cost ranks by what each leaves and says what it sold for and cost', (tester) async {
      await dishes.pumpDishes(tester, dishes: {dishes.theWeek: costedDishes()});
      await dishes.tapKey(tester, 'dishes-by:left');
      expect(measure(tester), DishMeasure.left);
      expect(dishes.listed(tester), [
        "General Tso's Chicken",
        'Tsingtao',
        'Egg roll',
        'Dragon roll',
        'Combination Plate',
        'Open Food',
        'Mai Tai',
        'Salmon nigiri',
        'Scallion pancake',
      ]);
      // a cost for some of them only is said on the row
      expect(dishes.row(tester, 'dish-row:GTC'), [
        '1',
        "General Tso's Chicken",
        '86×',
        r'$512.20',
        "Chef's Specials · sold for \$725.40 · cost \$213.20 · food cost 29.4% · a cost for 52 of 86 · "
            r'$472.80 before · up 8.3%',
      ]);
      expect(dishes.row(tester, 'dish-row:TSINGTAO'), [
        '2',
        'Tsingtao',
        '96×',
        r'$504.00',
        r'Beer · sold for $624.00 · cost $120.00 · food cost 19.2% · $504.00 before · the same',
      ]);
      // not known is a dash, never nothing: and a dish that sold none says that
      expect(dishes.row(tester, 'dish-row:DRAGON'), ['4', 'Dragon roll', '61×', '–', 'Rolls · no cost typed']);
      expect(dishes.row(tester, 'dish-row:MAITAI'), ['7', 'Mai Tai', '0×', '–', 'Cocktails · none sold']);
      expect(dishes.row(tester, 'dish-row:SALNIG').last, 'Rolls · none sold');
      // each bar against the dish that leaves most; a dish with no cost has none
      expect(dishes.bar(tester, 'GTC'), 1.0);
      expect(dishes.bar(tester, 'EGGROLL'), closeTo(420.00 / 512.20, 0.0001));
      expect(dishes.bar(tester, 'DRAGON'), 0.0);
    });

    testWidgets('worst first begins with what leaves least, not with a dish nobody typed a cost for', (tester) async {
      await dishes.pumpDishes(tester, dishes: {dishes.theWeek: costedDishes()});
      await dishes.tapKey(tester, 'dishes-by:left');
      await dishes.tapKey(tester, 'dishes-worst');
      expect(dishes.listed(tester).take(3), ['Egg roll', 'Tsingtao', "General Tso's Chicken"]);
      expect(dishes.listed(tester).last, 'Dragon roll');
      await dishes.tapKey(tester, 'dishes-by:count');
      expect(dishes.listed(tester).first, 'Mai Tai'); // the other measures are as they were
    });

    testWidgets('a dish opened says what each size leaves, and a size with no cost says so', (tester) async {
      await dishes.pumpDishes(tester, dishes: {dishes.theWeek: costedDishes()});
      await dishes.tapKey(tester, 'dishes-by:left');
      await dishes.tapKey(tester, 'dish-row:GTC');
      expect(dishes.row(tester, 'dish-size:GTC:Pint'), [
        'Pint',
        r'sold for $725.40 · cost $213.20 · food cost 29.4% · $472.80 before · up 8.3%',
        '52×',
        r'$512.20',
      ]);
      expect(dishes.row(tester, 'dish-size:GTC:Quart'), ['Quart', 'no cost typed', '34×', '–']);
      // a choice has no cost of its own: it reads as it always did
      expect(dishes.row(tester, 'dish-option:GTC:Choice of rice:Brown rice'), [
        'Brown rice',
        '12 before · up 33.3%',
        '16×',
        r'$16.00',
      ]);
      // by how many, the dish stays open and its sizes are counted again
      await dishes.tapKey(tester, 'dishes-by:count');
      expect(dishes.row(tester, 'dish-size:GTC:Pint'), ['Pint', '48 before · up 8.3%', '52×', r'$725.40']);
    });

    testWidgets('a hub that says no cost: no figure of one, no After cost, and the way to type the first', (
      tester,
    ) async {
      await dishes.pumpDishes(tester);
      expect(find.byKey(const ValueKey('dishes-cost')), findsNothing);
      expect(find.byKey(const ValueKey('dishes-left')), findsNothing);
      expect(find.byKey(const ValueKey('dishes-by:left')), findsNothing);
      expect(find.byKey(const ValueKey('dishes-by:money')), findsOneWidget);
      // All the note says of a cost is where one is typed, and a price with it (dish_cost_button_test.dart,
      // dish_price_button_test.dart): there is none to explain yet.
      const button =
          ' A dish the menu shows opens to "Cost to make" and "Price": with a manager\'s PIN what one of it '
          'costs you, and what it sells for, is typed right here, for each of its sizes.';
      final note = said(tester, 'dishes-note');
      expect(note, endsWith(button));
      expect(note.replaceAll(button, ''), isNot(contains('cost')));
    });

    testWidgets('opened to stand by what each leaves on days that know no cost, it stands by how many', (tester) async {
      final t = await terminal(tester);
      t.hub.dishes = {dishes.theWeek: dishes.week()};
      tester.view.physicalSize = const Size(1100, 3600);
      await tester.pumpWidget(
        MaterialApp(
          home: DishesScreen(api: t.api, token: 'tok-admin', now: () => dishes.at(21), measure: DishMeasure.left),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(measure(tester), DishMeasure.count);
      expect(dishes.listed(tester).first, 'Egg roll');
      expect(dishes.row(tester, 'dish-row:EGGROLL')[3], r'$490.00');
    });

    testWidgets('on a small phone the rows by what they leave fit, a dish open, in the dark too', (tester) async {
      final big = costedDishes();
      big['dishes'] = [
        for (var i = 0; i < 30; i++)
          {
            ...dishes.dish(
              'D$i',
              'Chef\'s seasonal speciality number $i with three delights',
              'chefs',
              123456 - i,
              '1234567.89',
              120000,
              '1200000.00',
              sizes: [
                {
                  ...dishes.sold('Small for the table', 100000, '1000000.00', 90000, '900000.00'),
                  ...costs('345678.90', 100000, '1000000.00', '654321.10', '34.6'),
                  ...costs('300000.00', 90000, '900000.00', '600000.00', '33.3', prefix: 'before_'),
                },
                dishes.sold('Large for the whole party', 23456, '234567.89', 30000, '300000.00'),
              ],
            ),
            if (i.isEven) ...costs('345678.90', 100000, '1000000.00', '654321.10', '34.6'),
            if (i.isEven) ...costs('300000.00', 90000, '900000.00', '600000.00', '33.3', prefix: 'before_'),
          },
      ];
      for (final dark in [false, true]) {
        final t = await terminal(tester);
        t.hub.dishes = {dishes.theWeek: big};
        tester.view.physicalSize = const Size(320, 568);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? ThemeData.dark() : null,
            home: DishesScreen(api: t.api, token: 'tok-admin', now: () => dishes.at(21), measure: DishMeasure.left),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(measure(tester), DishMeasure.left);
        await dishes.tapKey(tester, 'dish-row:D0');
        await dishes.tapKey(tester, 'dish-row:D1');
        expect(tester.takeException(), isNull);
        for (var i = 0; i < 6; i++) {
          await tester.drag(find.byKey(const ValueKey('dishes-list')), const Offset(0, -500));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      }
    });
  });

  group('Sales', () {
    testWidgets('says what the dishes of the days leave, and how much of the sales has no cost', (tester) async {
      await sales.pumpSales(tester, sales: {sales.theWeek: costedSales()});
      expect(sales.row(tester, 'sales-cost'), ['After cost', r'$8,900.00']);
      expect(sales.row(tester, 'sales-costed'), [
        'Dishes sold that have a cost',
        r'$13,000.00',
        r'Dishes sold for $1,210.50 more have no cost typed: left out here.',
      ]);
      expect(sales.row(tester, 'sales-cost-made'), ['What they cost to make', 'food cost 31.5%', r'-$4,100.00']);
      expect(sales.row(tester, 'sales-left'), ['That leaves', r'$8,100.00 before · up 9.9%', r'$8,900.00']);
      expect(said(tester, 'sales-cost-note'), contains('wages, rent and every other cost are not in it'));
      // and no figure of the sales moved
      expect(sales.row(tester, 'sales-gross'), ['Dishes sold', r'$14,210.50']);
      expect(sales.row(tester, 'sales-total'), ['Total', r'$15,098.27']);
      expect(sales.row(tester, 'sales-net')[1], r'$13,900.25');
    });

    testWidgets('each day says what it leaves, and a day with no cost for what sold says that', (tester) async {
      await sales.pumpSales(tester, sales: {sales.theWeek: costedSales()});
      expect(find.text('What each day leaves'), findsOneWidget);
      expect(sales.row(tester, 'sales-left-day:2026-11-09'), ['Mon, Nov 9', 'food cost 31.3%', r'$790.00']);
      expect(sales.row(tester, 'sales-left-day:2026-11-10'), ['Tue, Nov 10', 'no cost typed for what sold', '–']);
      expect(sales.row(tester, 'sales-left-day:2026-11-11'), ['Wed, Nov 11', 'food cost 28.8%', r'$990.25']);
      expect(find.byKey(const ValueKey('sales-left-day:2026-11-16')), findsNothing);
      // the list by day of the sales is still there, with its own figures
      expect(sales.row(tester, 'sales-day:2026-11-09'), ['Mon, Nov 9', r'$1,210.00', r'$1,100.00']);
    });

    testWidgets('every dish sold has a cost: the line is the dishes sold, with nothing left out', (tester) async {
      final all = costedSales();
      (all['span'] as Map<String, dynamic>)['food_cost'] = costs('4400.00', 2000, '14210.50', '9810.50', '31.0');
      (all['before'] as Map<String, dynamic>).remove('food_cost'); // and the days before knew no cost
      await sales.pumpSales(tester, sales: {sales.theWeek: all});
      expect(sales.row(tester, 'sales-costed'), ['Dishes sold', r'$14,210.50']);
      expect(find.textContaining('have no cost typed'), findsNothing);
      expect(sales.row(tester, 'sales-left'), ['That leaves', r'$9,810.50']);
    });

    testWidgets('one day has no list of days', (tester) async {
      final one = sales.today();
      (one['span'] as Map<String, dynamic>)['food_cost'] = costs('8.75', 5, '39.40', '30.65', '22.2');
      ((one['span'] as Map<String, dynamic>)['days'] as List).cast<Map<String, dynamic>>().single['food_cost'] = costs(
        '8.75',
        5,
        '39.40',
        '30.65',
        '22.2',
      );
      (one['before'] as Map<String, dynamic>)['food_cost'] = costs('10.25', 4, '41.35', '31.10', '24.8');
      await sales.pumpSales(tester, sales: {sales.theWeek: costedSales(), '': one});
      await sales.tapKey(tester, 'sales:today');
      expect(sales.row(tester, 'sales-cost'), ['After cost', r'$30.65']);
      expect(sales.row(tester, 'sales-costed').first, 'Dishes sold that have a cost');
      expect(sales.row(tester, 'sales-left'), ['That leaves', r'$31.10 before · down 1.4%', r'$30.65']);
      expect(find.text('What each day leaves'), findsNothing);
      expect(find.byKey(const ValueKey('sales-left-day:2026-11-16')), findsNothing);
    });

    testWidgets('a hub that says no cost: the report is as it was', (tester) async {
      await sales.pumpSales(tester);
      for (final key in ['sales-cost', 'sales-costed', 'sales-cost-made', 'sales-left', 'sales-cost-dishes']) {
        expect(find.byKey(ValueKey(key)), findsNothing, reason: key);
      }
      expect(find.textContaining('cost'), findsNothing);
      expect(sales.row(tester, 'sales-total'), ['Total', r'$15,098.27']);
    });

    testWidgets('opens Dishes sold on the same days, standing by what each leaves', (tester) async {
      final t = await terminal(tester);
      t.hub.sales = {sales.theWeek: costedSales()};
      t.hub.dishes = {dishes.theWeek: costedDishes()};
      tester.view.physicalSize = const Size(1100, 3600);
      await tester.pumpWidget(
        MaterialApp(
          home: SalesScreen(api: t.api, token: 'tok-admin', now: () => sales.at(21)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Each dish by what it leaves'), findsOneWidget);
      await sales.tapKey(tester, 'sales-cost-dishes');
      expect(find.byType(DishesScreen), findsOneWidget);
      expect(t.hub.dishesAsks, [dishes.theWeek]);
      expect(t.hub.dishesAuth, 'Bearer tok-admin');
      expect(measure(tester), DishMeasure.left);
      expect(dishes.listed(tester).first, "General Tso's Chicken");
      // the other way into the list still opens it by how many
      await tester.pageBack();
      await tester.pumpAndSettle();
      await sales.tapKey(tester, 'sales-dishes');
      expect(measure(tester), DishMeasure.count);
    });

    testWidgets('on a small phone the lines fit, in the dark too', (tester) async {
      final big = costedSales();
      final span = big['span'] as Map<String, dynamic>;
      span['sales'] = {...span['sales'] as Map<String, dynamic>, 'gross': '1234567.89', 'net': '1234567.89'};
      span['food_cost'] = costs('345678.90', 123456, '1123456.78', '777777.88', '30.8');
      for (final day in (span['days'] as List).cast<Map<String, dynamic>>()) {
        if (day['food_cost'] != null) day['food_cost'] = costs('34567.89', 12345, '112345.67', '77777.78', '30.8');
      }
      for (final dark in [false, true]) {
        final t = await terminal(tester);
        t.hub.sales = {sales.theWeek: big};
        tester.view.physicalSize = const Size(320, 568);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? ThemeData.dark() : null,
            home: SalesScreen(api: t.api, token: 'tok-admin', now: () => sales.at(21)),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('sales-cost-dishes')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('sales-cost-dishes')), findsOneWidget);
      }
    });
  });

  group('the menu editor', () {
    test('what a size leaves, in words', () {
      Map<String, dynamic> size(String price, Object? cost) => {'base_price': price, 'cost': cost};
      expect(leavesWords(size('24.95', '4.10')), r'Leaves $20.85 · food cost 16.4%');
      expect(leavesWords(size('24.95', null)), '');
      expect(leavesWords({'base_price': '24.95'}), ''); // a hub from before it
      expect(leavesWords(size('8.00', '8.00')), r'Leaves $0.00 · food cost 100.0%');
      expect(leavesWords(size('24.95', '30')), r'Costs $5.05 more than its price · food cost 120.2%');
      expect(leavesWords(size('0.00', '1.25')), r'Costs $1.25 more than its price');
      expect(leavesWords(size('2.50', '0.00')), r'Leaves $2.50 · food cost 0.0%');
      // to a tenth, a half going up, as the hub says it: 1.00 of 16.00 is 6.25%
      expect(leavesWords(size('16.00', '1.00')), r'Leaves $15.00 · food cost 6.3%');
      expect(leavesWords(size('13.95', '4.1')), r'Leaves $9.85 · food cost 29.4%');
      // its price is typed when it is rung: nothing to take the cost from here
      expect(leavesWords(size('0.00', '4.10'), asks: true), contains('the price typed when it is rung'));
    });

    test('a hub keeps costs when the sizes it sent say one, and a new size then carries the field', () {
      final older = MenuCatalog.fromJson(catalogJson()), newer = MenuCatalog.fromJson(costedCatalog());
      expect((older.keepsCosts, newer.keepsCosts), (false, true));
      expect(newVariant('GTC', 'pint', 'Pint', '14.95', 1).containsKey('cost'), isFalse);
      final pint = newVariant('GTC', 'pint', 'Pint', '14.95', 1, costs: true);
      expect((pint.containsKey('cost'), pint['cost']), (true, null));
      // a cost that is there goes back untouched with any other change to its size
      final typed = MenuCatalog.fromJson(costedCatalog(cost: '4.10'));
      typed.get('variant', 'GTC:quart')!['base_price'] = '25.95';
      expect(typed.changes().single['data']['cost'], '4.10');
    });

    testWidgets('a manager types what a size costs, sees what it leaves, and saves it', (tester) async {
      final sent = <Map<String, dynamic>>[];
      String? cost;
      await pumpEditor(
        tester,
        () => costedCatalog(revision: 7 + sent.length, cost: cost),
        sent,
        onSave: (body) => cost = ((body['changes'] as List).single as Map)['data']['cost'] as String?,
      );
      expect(find.byKey(const ValueKey('GTC:quart/cost')), findsOneWidget);
      expect(find.text('Cost to make'), findsOneWidget);
      expect(said(tester, 'costs-note'), contains('Only this editor and a manager\'s reports show it'));
      expect(said(tester, 'GTC:quart/leaves'), '');
      expect(find.text('Saved'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('GTC:quart/cost')), '4.1');
      await tester.pumpAndSettle();
      expect(said(tester, 'GTC:quart/leaves'), r'Leaves $20.85 · food cost 16.4%');
      expect(find.text('Save 1'), findsOneWidget);
      // what is not an amount is said, and is not kept. The box says it on its own edge, in place of its
      // label: no line comes under it, and what stands under the row stays where it is
      // (docs/nothing-shifts.md, "Under a box")
      List<Rect> places() => [
        tester.getRect(find.byKey(const ValueKey('GTC:quart/cost'))),
        tester.getRect(find.byKey(const ValueKey('GTC:quart/leaves'))),
        tester.getRect(find.byKey(const ValueKey('costs-note'))),
      ];
      final before = places();
      await tester.enterText(find.byKey(const ValueKey('GTC:quart/cost')), '4.1x');
      await tester.pumpAndSettle();
      expect(find.text('Not an amount'), findsOneWidget);
      expect(find.text('Cost to make'), findsNothing);
      // the box and what is under the row stand where they stood. The size has the cost the menu has, which
      // is none, and not the 4.10 typed on the way: the line beside the box says nothing, and nothing waits
      expect([places().first, places().last], [before.first, before.last]);
      expect(said(tester, 'GTC:quart/leaves'), '');
      expect(find.text('Saved'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('GTC:quart/cost')), '4.10');
      await tester.pumpAndSettle();
      expect(find.text('Not an amount'), findsNothing);
      expect(find.text('Cost to make'), findsOneWidget);
      expect(places(), before);

      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      final change = (sent.single['changes'] as List).single as Map<String, dynamic>;
      expect(
        (change['kind'], change['op'], change['data']['cost'], change['data']['base_price']),
        ('variant', 'put', '4.10', '24.95'),
      );

      // read back from the hub, the box holds it; emptied, the size has no cost again
      await tester.tap(find.text("General Tso's Chicken").first);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, '4.10'), findsOneWidget);
      expect(find.text('Saved'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('GTC:quart/cost')), '');
      await tester.pumpAndSettle();
      expect(said(tester, 'GTC:quart/leaves'), '');
      expect(find.text('Not an amount'), findsNothing);
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      final emptied = (sent.last['changes'] as List).single as Map<String, dynamic>;
      expect((emptied['data'] as Map).containsKey('cost'), isTrue);
      expect(emptied['data']['cost'], isNull);
    });

    testWidgets('a cost over the price is said, and a new size has a box of its own', (tester) async {
      final sent = <Map<String, dynamic>>[];
      await pumpEditor(tester, costedCatalog, sent);
      await tester.enterText(find.byKey(const ValueKey('GTC:quart/cost')), '30');
      await tester.pumpAndSettle();
      expect(said(tester, 'GTC:quart/leaves'), r'Costs $5.05 more than its price · food cost 120.2%');
      // (the card of names over the sizes holds a box more since a ticket has a name in each language)
      await tester.ensureVisible(find.text('Add a size'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add a size'));
      await tester.pumpAndSettle();
      expect(find.text('Cost to make'), findsNWidgets(2));
      await tester.tap(find.text('Save 2'));
      await tester.pumpAndSettle();
      final sizes = [
        for (final change in (sent.single['changes'] as List).cast<Map<String, dynamic>>())
          change['data'] as Map<String, dynamic>,
      ];
      expect([for (final size in sizes) size['cost']], ['30.00', null]);
      expect(sizes.every((size) => size.containsKey('cost')), isTrue);
    });

    testWidgets('a hub from before it kept costs: no box, and nothing it does not know is sent', (tester) async {
      final sent = <Map<String, dynamic>>[];
      await pumpEditor(tester, catalogJson, sent);
      expect(find.byKey(const ValueKey('GTC:quart/cost')), findsNothing);
      expect(find.byKey(const ValueKey('costs-note')), findsNothing);
      expect(find.text('Cost to make'), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('GTC:quart/price')), '25.95');
      await tester.tap(find.text('Add a size'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save 2'));
      await tester.pumpAndSettle();
      for (final change in (sent.single['changes'] as List).cast<Map<String, dynamic>>()) {
        expect((change['data'] as Map).containsKey('cost'), isFalse, reason: '${change['data']['id']}');
      }
    });
  });
}
