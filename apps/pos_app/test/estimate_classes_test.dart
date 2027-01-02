import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/session.dart';

import 'hub.dart';
import 'typed_dish_test.dart' show extras, fish, menuWithExtras, priceBox, type;

/// A dish this screen rings in is taxed, until the hub has priced it, as the class the menu gives it and
/// by the rates the hub's last check said fall on that class (its `tax_table`): a drink where drinks pay a
/// tax of their own, a gift card that pays none. Before, every rate fell on everything.

/// A check where food pays 6.875% and an alcoholic drink 2.5% more, and a gift card nothing.
const barTown = <String, dynamic>{
  'lines': <Object>[],
  'subtotal': '0.00',
  'tax_lines': [
    {'component': 'state', 'name': 'State sales tax', 'rate_pct': '6.875', 'amount': '0.00'},
  ],
  'tax': '0.00',
  'tax_rate_pct': '6.875',
  'total': '0.00',
  'tax_table': {
    'rounding': 'check',
    'rates': [
      {'component': 'state', 'name': 'State sales tax', 'jurisdiction': 'State', 'rate_pct': '6.875'},
      {'component': 'liquor', 'name': 'Liquor tax', 'jurisdiction': 'State', 'rate_pct': '2.5'},
    ],
    'classes': {
      'default': ['state'],
      'alcohol': ['state', 'liquor'],
      'gift_card': <String>[],
    },
  },
};

/// The order screen on a check of [barTown], with a dish that asks its price and is taxed as [taxClass].
Future<Terminal> pumpBar(WidgetTester tester, String taxClass) async {
  final t = await terminal(tester);
  t.session.staff = const Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');
  final variant = {
    'variant_id': 'FISH:regular',
    'name': 'Regular',
    'price': '0.00',
    'price_source': 'variant_base',
    'status': 'available',
  };
  t.hub
    ..menu = menuWithExtras()
    ..items['FISH'] = {
      'item': 'FISH',
      'name': 'Fish of the day',
      'kind': 'standard',
      'variants': [variant],
      'groups': <Map<String, dynamic>>[],
      'tax_class': taxClass,
      'station': 'wok',
      'second_name': null,
      'asks_price': true,
    }
    ..check = barTown
    ..orders.add(table('o1', {}));
  await tester.pumpWidget(
    MaterialApp(
      home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

/// Rings the dish in at [price].
Future<void> ring(WidgetTester tester, String price) async {
  await extras(tester);
  await tester.tap(find.byKey(fish));
  await tester.pumpAndSettle();
  await type(tester, priceBox, price);
  await tester.tap(find.text('Add'));
  await tester.pumpAndSettle();
}

const beer = ValueKey('e:dinner:BEER:BEER');
const gift = ValueKey('e:dinner:GIFT50:GIFT50');

/// The order screen on a check of [barTown], with two dishes that ask nothing, so one tap rings one and the
/// screen never reads the dish's detail: a bottle of beer and a gift certificate. Their tiles say what
/// each is taxed as, unless the hub is one from before tiles did ([tilesSay] false).
Future<Terminal> pumpOneTap(WidgetTester tester, {bool tilesSay = true}) async {
  final t = await terminal(tester);
  t.session.staff = const Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');
  Map<String, dynamic> tile(String item, String name, String price, String taxClass) => {
    'entry_id': 'dinner:$item',
    'item': item,
    'name': name,
    'variants': [
      {
        'variant_id': '$item:regular',
        'name': 'Regular',
        'price': price,
        'price_source': 'variant_base',
        'status': 'available',
      },
    ],
    'contains': <String>[],
    'tags': <String>[],
    'has_options': false,
    'needs_choice': false,
    if (tilesSay) 'tax_class': taxClass,
  };
  final menu = menuWithExtras();
  final sections = ((menu['menus'] as List).first as Map)['sections'] as List;
  ((sections.last as Map)['entries'] as List)
    ..add(tile('BEER', 'Bottle of beer', '8.00', 'alcohol'))
    ..add(tile('GIFT50', 'Gift certificate', '50.00', 'gift_card'));
  t.hub
    ..menu = menu
    ..check = barTown
    ..orders.add(table('o1', {}));
  await tester.pumpWidget(
    MaterialApp(
      home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

/// Rings a dish that asks nothing: one tap on its tile.
Future<void> tapOne(WidgetTester tester, Key tile) async {
  await extras(tester);
  await tester.tap(find.byKey(tile));
  await tester.pumpAndSettle();
}

void main() {
  test("the hub's table is read whatever kind of map its rates come as", () {
    // a decoded answer is maps of String to anything; one put together in code, or handed across, need not be
    final table = TaxTable.of(<Object?, Object?>{
      'rounding': 'line',
      'rates': [
        <Object?, Object?>{'component': 'state', 'name': 'State sales tax', 'rate_pct': '6.875'},
        'not a rate',
      ],
      'classes': <Object?, Object?>{
        'default': ['state'],
      },
    })!;
    expect([for (final rate in table.rates) (rate.component, rate.ratePct)], [('state', '6.875')]);
    expect(table.byLine, isTrue);
    expect(table.classes, {
      'default': ['state'],
    });
  });

  testWidgets('a drink rung with one tap pays the tax on drinks: its tile says what it is taxed as', (tester) async {
    await pumpOneTap(tester);
    await tapOne(tester, beer);
    expect(find.text('updating'), findsOneWidget); // under the word "Total"
    expect(find.text('Sales tax 9.375%'), findsOneWidget);
    expect(find.text('0.75'), findsOneWidget); // 0.55 at 6.875% and 0.20 at 2.5%
    expect(find.text('8.75'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('a gift certificate rung with one tap pays no tax', (tester) async {
    await pumpOneTap(tester);
    await tapOne(tester, gift);
    expect(find.text('Sales tax 0%'), findsOneWidget);
    expect(find.text('53.44'), findsNothing); // what it came to taxed as food
    await stop(tester);
  });

  testWidgets('one tap on a hub whose tiles do not say: taxed as food, as before', (tester) async {
    await pumpOneTap(tester, tilesSay: false);
    await tapOne(tester, beer);
    expect(find.text('Sales tax 6.875%'), findsOneWidget);
    expect(find.text('8.55'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('a drink rung in here pays the tax on drinks as well, before the hub has priced it', (tester) async {
    await pumpBar(tester, 'alcohol');
    await ring(tester, '40');
    expect(find.text('updating'), findsOneWidget); // under the word "Total"
    expect(find.text('Sales tax 9.375%'), findsOneWidget);
    expect(find.text('3.75'), findsOneWidget); // 2.75 at 6.875% and 1.00 at 2.5%
    expect(find.text('43.75'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('beside the buttons of a wide check the total says that it is being updated under itself, whole', (
    tester,
  ) async {
    // (it stood beside it before, and three buttons cut it to "Total (…")
    final t = await pumpBar(tester, 'alcohol');
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await ring(tester, '40');
    final foot = {
      for (final word in ['Total', 'updating', 'Bill']) word: tester.getRect(find.text(word)),
    };
    for (final word in ['Total', 'updating']) {
      expect(tester.renderObject<RenderParagraph>(find.text(word)).didExceedMaxLines, isFalse, reason: word);
    }
    expect(foot['updating']!.top, greaterThan(foot['Total']!.center.dy));
    expect(foot['updating']!.right, lessThan(foot['Bill']!.left));
    // the hub has priced it: the small word goes, and nothing else moves
    t.hub.check = {
      ...barTown,
      'lines': [
        {
          'line_id': t.hub.orders.single['lines'].keys.single,
          'item': 'FISH',
          'name': 'Fish of the day',
          'qty': 1,
          'total': '40.00',
        },
      ],
      'subtotal': '40.00',
      'total': '43.75',
    };
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('updating'), findsNothing);
    for (final word in ['Total', 'Bill']) {
      expect(tester.getRect(find.text(word)), foot[word], reason: word);
    }
    await stop(tester);
  });

  testWidgets('food rung in here pays the one rate on food', (tester) async {
    await pumpBar(tester, 'prepared_food');
    await ring(tester, '40');
    expect(find.text('Sales tax 6.875%'), findsOneWidget);
    expect(find.text('2.75'), findsOneWidget);
    expect(find.text('42.75'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('a gift card rung in here pays no tax', (tester) async {
    await pumpBar(tester, 'gift_card');
    await ring(tester, '50');
    expect(find.text('Sales tax 0%'), findsOneWidget);
    expect(find.text('50.00'), findsWidgets); // the card and the total: nothing was added to it
    expect(find.text('53.44'), findsNothing); // what every rate on everything made of it
    await stop(tester);
  });
}
