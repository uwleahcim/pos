import 'dart:convert';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/menu_admin.dart';
import 'package:pos_app/screens/menu_costs.dart';
import 'package:pos_app/screens/menu_editor.dart';
import 'package:pos_app/settings.dart';

import 'menu_editor_test.dart' show barSays, catalogJson, row;

/// All the costs on one page (docs/cost-per-dish.md): the menu editor lists every dish and size with a box
/// for its cost, so the whole menu is costed in one sitting. The hub keeps and checks the costs as it did;
/// these tests are about the page: what it lists, what a box keeps, that one Save sends them all, and that
/// nothing on it moves while a cost is typed.

/// The costs the small menu below begins with: three of its eleven sizes have one.
const costsAtFirst = <String, String?>{'EGGROLL:regular': '0.70', 'GTC:quart': '4.10', 'TSINGTAO:bottle': '1.25'};

Map<String, dynamic> _category(String code, String name, int sort) => row(code, {
  'code': code,
  'names': {'en': name},
  'parent': null,
  'station': 'wok1',
  'sort': sort,
});

Map<String, dynamic> _dish(
  String code,
  String category,
  String name,
  int sort, {
  bool active = true,
  bool asks = false,
}) => row(code, {
  'code': code,
  'category': category,
  'names': {'en': name},
  'station': null,
  'active': active,
  'attrs': {if (asks) 'asks_price': true},
  'sort': sort,
});

Map<String, dynamic> _size(
  String item,
  String code,
  String name,
  String price,
  int sort,
  Map<String, String?> costs, {
  bool active = true,
}) => row('$item:$code', {
  'id': '$item:$code',
  'item': item,
  'code': code,
  'names': {'en': name},
  'base_price': price,
  'sort': sort,
  'active': active,
  'cost': costs['$item:$code'],
});

/// A menu of four categories as a hub that keeps costs sends it: Appetizers (an egg roll, wings in two
/// sizes), Chef's Specials (General Tso's in three sizes, a lobster whose price is typed when it is rung, a
/// dish off sale), Drinks (a beer in two sizes, one of them off sale, and a Mai Tai) and Catering, which has
/// no dish. Eleven sizes, each with the cost [costs] says.
Map<String, dynamic> costsCatalog({int revision = 7, Map<String, String?> costs = costsAtFirst}) {
  final json = catalogJson(revision: revision);
  json['catalog'] = <String, dynamic>{
    ...(json['catalog'] as Map).cast<String, dynamic>(),
    'category': [
      _category('apps', 'Appetizers', 0),
      _category('mains', "Chef's Specials", 1),
      _category('drinks', 'Drinks', 2),
      _category('catering', 'Catering', 3),
    ],
    'item': [
      _dish('EGGROLL', 'apps', 'Egg Roll (2)', 0),
      _dish('WINGS', 'apps', 'Chicken Wings', 1),
      _dish('GTC', 'mains', "General Tso's Chicken", 0),
      _dish('LOBSTER', 'mains', 'Lobster with Ginger and Scallion', 1, asks: true),
      _dish('OLD', 'mains', 'Pineapple Duck', 2, active: false),
      _dish('TSINGTAO', 'drinks', 'Tsingtao', 0),
      _dish('MAITAI', 'drinks', 'Mai Tai', 1),
    ],
    'variant': [
      _size('EGGROLL', 'regular', 'Regular', '4.95', 0, costs),
      _size('WINGS', '6pc', '6 pieces', '9.95', 0, costs),
      _size('WINGS', '12pc', '12 pieces', '17.95', 1, costs),
      _size('GTC', 'lunch', 'Lunch', '11.95', 0, costs),
      _size('GTC', 'pint', 'Pint', '13.95', 1, costs),
      _size('GTC', 'quart', 'Quart', '24.95', 2, costs),
      _size('LOBSTER', 'regular', 'Regular', '0.00', 0, costs),
      _size('OLD', 'regular', 'Regular', '21.95', 0, costs),
      _size('TSINGTAO', 'bottle', 'Bottle', '6.50', 0, costs),
      _size('TSINGTAO', 'pitcher', 'Pitcher', '18.00', 1, costs, active: false),
      _size('MAITAI', 'regular', 'Regular', '12.00', 0, costs),
    ],
  };
  return json;
}

/// A hub for the editor that keeps what is saved: every save is in [sent], and the menu read after it says
/// the costs that were saved, a revision later. [refuse] answers a save with that status and saves nothing.
class CostsHub {
  CostsHub({
    Map<String, String?> costs = costsAtFirst,
    this.older = false,
    this.aim,
    this.knowsAim = true,
    this.aims,
    this.dishAims,
    this.above = const {},
  }) : costs = {...costs};

  final Map<String, String?> costs;

  /// A hub from before it kept costs: no size it sends says one.
  final bool older;

  /// The food cost the location aims for (docs/food-cost-aim.md), whole percent; null is none. A hub from
  /// before there was one ([knowsAim] false) answers 404, and [aimDown] answers as a hub in trouble. Each
  /// read is counted in [aimAsks], with the token it carried in [aimAuth].
  int? aim;
  final bool knowsAim;

  /// The categories that aim for a food cost of their own, by code; null is a hub from before it kept one
  /// for a category, which says the location's alone.
  Map<String, int>? aims;

  /// The dishes that aim for a food cost of their own, by code; null is a hub from before it kept one for a
  /// dish.
  Map<String, int>? dishAims;

  /// The category each of these stands under, by code: the small menu has none under another otherwise.
  final Map<String, String> above;
  bool aimDown = false;
  int aimAsks = 0;
  String? aimAuth;
  final sent = <Map<String, dynamic>>[];
  int revision = 7;
  int reads = 0;
  int? refuse;

  /// The prices saved since the hub began, by size: the menu read after a save says them.
  final prices = <String, String>{};

  /// What a test puts into the menu the hub sends beyond the small menu (menus with prices of their own).
  void Function(Map<String, dynamic> catalog)? also;

  Map<String, dynamic> catalog() {
    final json = costsCatalog(revision: revision, costs: costs);
    for (final category in ((json['catalog'] as Map)['category'] as List).cast<Map<String, dynamic>>()) {
      if (above[category['code']] case final parent?) category['parent'] = parent;
    }
    for (final size in ((json['catalog'] as Map)['variant'] as List).cast<Map<String, dynamic>>()) {
      if (prices[size['id']] case final price?) size['base_price'] = price;
    }
    also?.call((json['catalog'] as Map).cast<String, dynamic>());
    if (older) {
      for (final size in ((json['catalog'] as Map)['variant'] as List).cast<Map<String, dynamic>>()) {
        size.remove('cost');
      }
    }
    return json;
  }

  PosApi api() => PosApi(
    Settings(device: 'mac1', endpoints: ['http://hub:8000']),
    client: MockClient((request) async {
      switch (request.url.path) {
        case '/settings/food_cost':
          if (!knowsAim) break;
          aimAsks++;
          aimAuth = request.headers['authorization'];
          if (aimDown) return http.Response('{"detail": "Internal Server Error"}', 500);
          return http.Response(
            jsonEncode({
              'aim_percent': aim,
              if (aims != null) 'categories': aims,
              if (dishAims != null) 'dishes': dishAims,
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        case '/admin/menu':
          reads++;
          return http.Response.bytes(
            utf8.encode(jsonEncode(catalog())),
            200,
            headers: {'content-type': 'application/json'},
          );
        case '/admin/menu/changes':
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          sent.add(body);
          if (refuse case final status?) {
            return http.Response(
              jsonEncode({
                'detail': {'error': 'bad_change', 'message': 'Variant.cost: not an amount'},
              }),
              status,
            );
          }
          for (final change in (body['changes'] as List).cast<Map<String, dynamic>>()) {
            if (change['kind'] == 'variant' && change['op'] == 'put') {
              final data = change['data'] as Map<String, dynamic>;
              costs['${data['id']}'] = data['cost'] as String?;
              prices['${data['id']}'] = '${data['base_price']}';
            }
          }
          revision++;
          return http.Response(jsonEncode({'revision': revision, 'updated': 1, 'errors': [], 'warnings': []}), 200);
      }
      return http.Response('{}', 404);
    }),
  );
}

Finder key(String name) => find.byKey(ValueKey(name));

String said(WidgetTester tester, String name) => tester.widget<Text>(key(name)).data ?? '';

/// What the box of a size holds.
String boxOf(WidgetTester tester, String size) => tester.widget<TextField>(key('costs/$size')).controller!.text;

/// The menu editor on [hub], opened from another page as the home screen opens it, on a screen of [size],
/// with the page of every cost opened unless [page] is false.
Future<void> pumpCosts(
  WidgetTester tester,
  CostsHub hub, {
  Size size = const Size(1400, 1000),
  bool page = true,
  bool dark = false,
  double scale = 1,
}) async {
  final api = hub.api();
  final nav = GlobalKey<NavigatorState>();
  // (the view itself, not only the surface drawn on: the editor asks how wide the screen is)
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: nav,
      theme: dark ? ThemeData.dark() : ThemeData.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: const Scaffold(body: Text('the home screen')),
    ),
  );
  nav.currentState!.push(
    MaterialPageRoute<void>(
      builder: (_) => MenuEditorScreen(api: api, settings: api.settings, token: 'tok'),
    ),
  );
  await tester.pumpAndSettle();
  if (page) {
    await tester.tap(key('costs-tile'));
    await tester.pumpAndSettle();
  }
}

/// Where the line of a size and the line under it stand: what must not move while a cost is typed.
List<Rect> stand(WidgetTester tester, List<String> names) => [for (final name in names) tester.getRect(key(name))];

/// The changes of a save as (size, cost), in the order they were sent.
List<(String, String?)> costsSent(Map<String, dynamic> body) => [
  for (final change in (body['changes'] as List).cast<Map<String, dynamic>>())
    ('${change['data']['id']}', change['data']['cost'] as String?),
];

bool focused(WidgetTester tester, String size) => tester
    .widget<EditableText>(find.descendant(of: key('costs/$size'), matching: find.byType(EditableText)))
    .focusNode
    .hasFocus;

/// Brings a line of the page on to the screen. The list builds only the lines near what it shows, so one
/// that is not built is looked for from the top down.
Future<void> bring(WidgetTester tester, String name) async {
  if (key(name).evaluate().isEmpty) {
    final list = find.descendant(of: key('costs-list'), matching: find.byType(Scrollable)).first;
    tester.state<ScrollableState>(list).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(key(name), 300, scrollable: list, maxScrolls: 300);
  }
  await tester.ensureVisible(key(name));
  await tester.pumpAndSettle();
}

/// Opens a category of the page, or closes one that is open.
Future<void> open(WidgetTester tester, String category) async {
  await bring(tester, 'costs-category:$category');
  await tester.tap(key('costs-category:$category'));
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String size, String text) async {
  await bring(tester, 'costs/$size');
  await tester.enterText(key('costs/$size'), text);
  await tester.pumpAndSettle();
}

/// Types [text] into the box [box] a key at a time, as a hand does, so the box holds every text there is on
/// the way to it.
Future<void> typeByKey(WidgetTester tester, String box, String text) async {
  await bring(tester, box);
  for (var n = 1; n <= text.length; n++) {
    await tester.enterText(key(box), text.substring(0, n));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// That the line beside the box of [size] says [said], and all of it: none of its lines is cut off.
void saidWhole(WidgetTester tester, String size, String said) {
  final words = tester.renderObject<RenderParagraph>(key('costs-leaves/$size'));
  expect(tester.widget<Text>(key('costs-leaves/$size')).data, said);
  expect(words.getMaxIntrinsicHeight(words.size.width), lessThanOrEqualTo(words.size.height), reason: size);
}

void main() {
  group('what the page reckons', () {
    test('what was typed in a box, as the menu keeps it', () {
      expect(costTyped(''), isNull);
      expect(costTyped('   '), isNull);
      expect(costTyped('4'), '4.00');
      expect(costTyped('4.1'), '4.10');
      expect(costTyped(' 4.10 '), '4.10');
      expect(costTyped('0'), '0.00'); // nothing at all is a cost, and is not "nobody said"
      expect(costTyped('.35'), '0.35');
      expect(costTyped('007'), '7.00');
      expect(costTyped('12.'), '12.00');
      for (final text in ['.', '4.123', '1.2.3', '4,10', r'$4', '-1', 'four']) {
        expect(costTyped(text), same(notAnAmount), reason: text);
      }
    });

    test('the categories that have a dish, with their dishes, sizes and how many say a cost', () {
      final catalog = MenuCatalog.fromJson(costsCatalog());
      final listed = costCategories(catalog);
      expect([for (final c in listed) c.code], ['apps', 'mains', 'drinks']); // Catering has no dish
      expect([for (final c in listed) (c.sizes, c.costed)], [(3, 1), (5, 1), (3, 1)]);
      expect([for (final dish in listed[1].dishes) dish.item['code']], ['GTC', 'LOBSTER', 'OLD']);
      expect([for (final size in listed[1].dishes.first.sizes) size['id']], ['GTC:lunch', 'GTC:pint', 'GTC:quart']);
      expect(costsLine(listed), 'Cost typed for 3 of 11 sizes');
      // the total is the categories added up, and both are every size of the menu
      expect(listed.fold(0, (n, c) => n + c.sizes), catalog.all('variant').length);
      // 0.00 is a cost; an emptied box is none
      catalog.get('variant', 'WINGS:6pc')!['cost'] = '0.00';
      catalog.get('variant', 'GTC:quart')!['cost'] = null;
      expect([for (final c in costCategories(catalog)) c.costed], [2, 0, 1]);
      expect(costsLine(const []), 'Cost typed for 0 of 0 sizes');
      expect(costsLine([listed.first]), 'Cost typed for 2 of 3 sizes');
      final one = MenuCatalog.fromJson(catalogJson());
      expect(costsLine(costCategories(one)), 'Cost typed for 0 of 1 size');
    });

    test('every dish\'s sizes in one pass are the sizes asked for dish by dish', () {
      final catalog = MenuCatalog.fromJson(costsCatalog());
      final all = catalog.variantsByItem();
      expect(all.keys.toSet(), {for (final item in catalog.all('item')) item['code']});
      for (final item in catalog.all('item')) {
        expect(all[item['code']], catalog.variantsOf(item['code'] as String), reason: '${item['code']}');
      }
    });
  });

  group('the tile in the menu editor', () {
    testWidgets('the dishes begin with it, it says how far the costs are, and it opens the page', (tester) async {
      final hub = CostsHub();
      await pumpCosts(tester, hub, page: false);
      expect(said(tester, 'costs-tile-count'), 'Cost typed for 3 of 11 sizes');
      expect(find.text('All the costs on one page'), findsOneWidget);
      expect(find.text('New dish'), findsOneWidget);
      expect(barSays(tester), ('Menu editor', 'revision 7'));
      // it stands above the first category
      expect(tester.getTopLeft(key('costs-tile')).dy, lessThan(tester.getTopLeft(find.text('APPETIZERS')).dy));

      await tester.tap(key('costs-tile'));
      await tester.pumpAndSettle();
      expect(said(tester, 'costs-count'), 'Cost typed for 3 of 11 sizes');
      expect(barSays(tester), ('All the costs', 'revision 7'));
      expect(key('costs-page-note'), findsOneWidget);
      // the page has the whole width: the lists, the editors and New dish make room
      expect(find.text('Option groups'), findsNothing);
      expect(find.text('New dish'), findsNothing);
      expect(tester.getSize(key('costs-list')).width, 1400);
      // and the editor's own buttons are the page's
      expect(find.text('Saved'), findsOneWidget);
      expect(find.text('Check'), findsOneWidget);
      expect(find.byTooltip('History'), findsOneWidget);
      expect(hub.reads, 1); // nothing was read again to open it
    });

    testWidgets('back from the page is back to the dishes, by its own button and by the bar\'s', (tester) async {
      await pumpCosts(tester, CostsHub());
      await tester.tap(key('costs-back'));
      await tester.pumpAndSettle();
      expect(key('costs-list'), findsNothing);
      expect(key('costs-tile'), findsOneWidget);
      expect(find.text('New dish'), findsOneWidget);

      await tester.tap(key('costs-tile'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(key('costs-list'), findsNothing);
      expect(key('costs-tile'), findsOneWidget); // the editor is still there
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(MenuEditorScreen), findsNothing);
      expect(find.text('the home screen'), findsOneWidget);
    });

    testWidgets('a search of the dishes leaves the tile out, and gives it back', (tester) async {
      await pumpCosts(tester, CostsHub(), page: false);
      await tester.enterText(find.byType(TextField), 'wing');
      await tester.pumpAndSettle();
      expect(key('costs-tile'), findsNothing);
      expect(find.text('Chicken Wings'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      expect(key('costs-tile'), findsOneWidget);
    });

    testWidgets('the tile counts a cost typed on a dish\'s own page before it is saved', (tester) async {
      await pumpCosts(tester, CostsHub(), page: false);
      await tester.tap(find.text('Chicken Wings'));
      await tester.pumpAndSettle();
      await tester.enterText(key('WINGS:6pc/cost'), '2.5');
      await tester.pumpAndSettle();
      expect(said(tester, 'costs-tile-count'), 'Cost typed for 4 of 11 sizes');
    });

    testWidgets('a hub from before it kept costs: no tile, and the editor as it was', (tester) async {
      await pumpCosts(tester, CostsHub(older: true), page: false);
      expect(key('costs-tile'), findsNothing);
      expect(find.text('All the costs on one page'), findsNothing);
      expect(find.text('APPETIZERS'), findsOneWidget);
      expect(find.text('New dish'), findsOneWidget);
    });
  });

  group('the page', () {
    testWidgets('begins with the categories alone, each saying how many of its sizes have a cost', (tester) async {
      await pumpCosts(tester, CostsHub());
      for (final (code, name, count) in [
        ('apps', 'APPETIZERS', 'cost for 1 of 3'),
        ('mains', "CHEF'S SPECIALS", 'cost for 1 of 5'),
        ('drinks', 'DRINKS', 'cost for 1 of 3'),
      ]) {
        expect(find.descendant(of: key('costs-category:$code'), matching: find.text(name)), findsOneWidget);
        expect(said(tester, 'costs-category-count:$code'), count);
      }
      expect(key('costs-category:catering'), findsNothing); // no dish, nothing to cost
      expect(find.text('CATERING'), findsNothing);
      // no dish and no box until a category is opened: the search is the only place to type
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text("General Tso's Chicken"), findsNothing);
    });

    testWidgets('a category opens in place and closes again', (tester) async {
      await pumpCosts(tester, CostsHub());
      await open(tester, 'mains');
      for (final size in ['GTC:lunch', 'GTC:pint', 'GTC:quart', 'LOBSTER:regular', 'OLD:regular']) {
        expect(key('costs/$size'), findsOneWidget, reason: size);
      }
      expect(key('costs/WINGS:6pc'), findsNothing); // the others stay shut
      expect(key('costs/TSINGTAO:bottle'), findsNothing);
      // in place: under its own heading and over the next
      final top = tester.getTopLeft(key('costs-category:mains')).dy;
      final next = tester.getTopLeft(key('costs-category:drinks')).dy;
      for (final size in ['GTC:lunch', 'OLD:regular']) {
        expect(tester.getTopLeft(key('costs/$size')).dy, inExclusiveRange(top, next));
      }
      await open(tester, 'mains');
      expect(key('costs/GTC:lunch'), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('each size says its name and price, has the cost the hub keeps in its box, and what it leaves', (
      tester,
    ) async {
      await pumpCosts(tester, CostsHub());
      await open(tester, 'mains');
      // a dish is named once, on the line of its first size
      expect(find.text("General Tso's Chicken"), findsOneWidget);
      expect(
        tester.getCenter(find.text("General Tso's Chicken")).dy,
        closeTo(tester.getCenter(key('costs/GTC:lunch')).dy, 1),
      );
      for (final (size, name, price, cost, leaves) in [
        ('GTC:lunch', 'Lunch', r'$11.95', '', ''),
        ('GTC:pint', 'Pint', r'$13.95', '', ''),
        ('GTC:quart', 'Quart', r'$24.95', '4.10', r'Leaves $20.85 · food cost 16.4%'),
      ]) {
        final line = find.ancestor(of: key('costs/$size'), matching: find.byType(Row)).first;
        expect(
          find.descendant(of: line, matching: find.text(name)),
          findsOneWidget,
          reason: size,
        );
        expect(
          find.descendant(of: line, matching: find.text(price)),
          findsOneWidget,
          reason: size,
        );
        expect(boxOf(tester, size), cost, reason: size);
        expect(said(tester, 'costs-leaves/$size'), leaves, reason: size);
        // (the box of a cost: an empty one says so, and what stands in one is entered as the device does it)
        final box = tester.widget<TextField>(key('costs/$size'));
        expect((box.decoration?.hintText, box.selectAllOnFocus), ('Cost', null), reason: size);
      }
      // a dish whose price is typed when it is rung has no price to say or to reckon from
      expect(find.text('price typed when rung'), findsOneWidget);
      expect(find.text(r'$0.00'), findsNothing);
      await type(tester, 'LOBSTER:regular', '18');
      expect(said(tester, 'costs-leaves/LOBSTER:regular'), contains('the price typed when it is rung'));
      // a dish off sale is listed, struck through, and a size off sale says so
      final old = tester.widget<Text>(find.text('Pineapple Duck'));
      expect(old.style?.decoration, TextDecoration.lineThrough);
      await open(tester, 'drinks');
      expect(find.text('Pitcher (off sale)'), findsOneWidget);
      expect(find.text('Bottle'), findsOneWidget);
    });

    testWidgets('a cost typed is kept in dollars and cents, counted, and said what it leaves', (tester) async {
      await pumpCosts(tester, CostsHub());
      await open(tester, 'mains');
      await type(tester, 'GTC:lunch', '3.2');
      expect(said(tester, 'costs-leaves/GTC:lunch'), r'Leaves $8.75 · food cost 26.8%');
      expect(said(tester, 'costs-category-count:mains'), 'cost for 2 of 5');
      expect(said(tester, 'costs-count'), 'Cost typed for 4 of 11 sizes');
      expect(find.text('Save 1'), findsOneWidget);
      // over its price is said, as on the dish's own page
      await type(tester, 'GTC:pint', '30');
      expect(said(tester, 'costs-leaves/GTC:pint'), r'Costs $16.05 more than its price · food cost 215.1%');
      expect(find.text('Save 2'), findsOneWidget);
      // nothing at all is a cost, and counts
      await type(tester, 'OLD:regular', '0');
      expect(said(tester, 'costs-leaves/OLD:regular'), r'Leaves $21.95 · food cost 0.0%');
      expect(said(tester, 'costs-category-count:mains'), 'cost for 4 of 5');
      // a box emptied is nobody having said: not counted, and nothing is said of what it leaves
      await type(tester, 'GTC:quart', '');
      expect(said(tester, 'costs-leaves/GTC:quart'), '');
      expect(said(tester, 'costs-category-count:mains'), 'cost for 3 of 5');
      expect(said(tester, 'costs-count'), 'Cost typed for 5 of 11 sizes');
      expect(find.text('Save 4'), findsOneWidget);
      // put back as it was, a size is no change
      await type(tester, 'GTC:quart', '4.10');
      await type(tester, 'OLD:regular', '');
      expect(find.text('Save 2'), findsOneWidget);
      // a box takes digits and a point, and no more of them than an amount has
      await type(tester, 'GTC:quart', r'$4.x1o');
      expect(boxOf(tester, 'GTC:quart'), '4.1');
      await type(tester, 'GTC:quart', '123456789012');
      expect(boxOf(tester, 'GTC:quart'), '12345678');
    });

    testWidgets('one Save sends every cost typed, and the page stays as it was', (tester) async {
      final hub = CostsHub();
      await pumpCosts(tester, hub);
      await open(tester, 'apps');
      await open(tester, 'mains');
      await type(tester, 'WINGS:6pc', '2.5');
      await type(tester, 'WINGS:12pc', '4.75');
      await type(tester, 'GTC:lunch', '3.2');
      await type(tester, 'GTC:quart', '');
      await type(tester, 'EGGROLL:regular', '.7'); // what it was: no change
      expect(find.text('Save 4'), findsOneWidget);
      final where = stand(tester, ['costs/WINGS:6pc', 'costs/GTC:lunch', 'costs-category:drinks']);

      await tester.tap(find.text('Save 4'));
      await tester.pumpAndSettle();
      expect(hub.sent, hasLength(1));
      expect(hub.sent.single['revision'], 7);
      expect(costsSent(hub.sent.single), [
        ('WINGS:6pc', '2.50'),
        ('WINGS:12pc', '4.75'),
        ('GTC:lunch', '3.20'),
        ('GTC:quart', null),
      ]);
      for (final change in (hub.sent.single['changes'] as List).cast<Map<String, dynamic>>()) {
        expect((change['kind'], change['op']), ('variant', 'put'));
        expect((change['data'] as Map).containsKey('cost'), isTrue); // an emptied box says so, not nothing
      }
      expect(
        (hub.sent.single['changes'] as List).first['data']['base_price'],
        '9.95',
      ); // the rest of a size goes as it is

      // read back from the hub: the page is still open, on the categories that were open, where it was
      expect(barSays(tester), ('All the costs', 'revision 8'));
      expect(find.text('Saved'), findsOneWidget);
      expect(stand(tester, ['costs/WINGS:6pc', 'costs/GTC:lunch', 'costs-category:drinks']), where);
      expect(boxOf(tester, 'WINGS:6pc'), '2.50'); // as the hub keeps it
      expect(boxOf(tester, 'GTC:lunch'), '3.20');
      expect(boxOf(tester, 'GTC:quart'), '');
      expect(said(tester, 'costs-count'), 'Cost typed for 5 of 11 sizes');
      expect(said(tester, 'costs-category-count:apps'), 'cost for 3 of 3');

      // and what is typed next is sent alone
      await type(tester, 'GTC:pint', '4');
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(costsSent(hub.sent.last), [('GTC:pint', '4.00')]);
      expect(hub.sent.last['revision'], 8);
    });

    // (the phone is as wide as one and taller, so every line asked about is on it and built)
    for (final (name, size) in [('a desk screen', const Size(1400, 1000)), ('a phone', const Size(390, 1800))]) {
      testWidgets('nothing moves while a cost is typed, on $name', (tester) async {
        await pumpCosts(tester, CostsHub(), size: size);
        await open(tester, 'mains');
        const lines = [
          'costs-row/GTC:lunch',
          'costs/GTC:lunch',
          'costs-row/GTC:pint',
          'costs/GTC:pint',
          'costs-row/GTC:quart',
          'costs-row/LOBSTER:regular',
          'costs-category:drinks',
          'costs-search',
          'costs-missing',
          'costs-back',
        ];
        final where = stand(tester, lines);
        // the line that says what a size leaves has its room before there is anything to say
        expect(said(tester, 'costs-leaves/GTC:lunch'), '');
        for (final text in ['3', '3.2', '3.25', '3.255', '300', '', '.', '.5', '11.95', '99999.99']) {
          await tester.enterText(key('costs/GTC:lunch'), text);
          await tester.pumpAndSettle();
          expect(stand(tester, lines), where, reason: 'after "$text"');
        }
        await tester.enterText(key('costs/GTC:pint'), '30'); // the longest thing a line says
        await tester.enterText(key('costs/LOBSTER:regular'), '18');
        await tester.pumpAndSettle();
        expect(said(tester, 'costs-leaves/GTC:pint'), contains('more than its price'));
        expect(stand(tester, lines), where);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('what is no amount is said beside its box and is not kept', (tester) async {
      final hub = CostsHub();
      await pumpCosts(tester, hub);
      await open(tester, 'mains');
      await type(tester, 'GTC:quart', '4.123');
      expect(said(tester, 'costs-leaves/GTC:quart'), 'Not an amount, so it is not kept');
      expect(find.text('Saved'), findsOneWidget); // the 4.10 it had is still what the menu says
      expect(said(tester, 'costs-category-count:mains'), 'cost for 1 of 5');
      await type(tester, 'GTC:lunch', '1.2.3');
      expect(said(tester, 'costs-leaves/GTC:lunch'), 'Not an amount, so it is not kept');
      expect(said(tester, 'costs-category-count:mains'), 'cost for 1 of 5'); // and none is made up for it
      expect(find.text('Saved'), findsOneWidget);
      // mended, it is kept and the line says what it leaves again
      await type(tester, 'GTC:quart', '4.12');
      expect(said(tester, 'costs-leaves/GTC:quart'), r'Leaves $20.83 · food cost 16.5%');
      await type(tester, 'GTC:lunch', '');
      expect(said(tester, 'costs-leaves/GTC:lunch'), '');
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(costsSent(hub.sent.single), [('GTC:quart', '4.12')]);
    });

    testWidgets('what is typed on the way to what is no amount is not kept either', (tester) async {
      final hub = CostsHub();
      await pumpCosts(tester, hub);
      await open(tester, 'mains');
      // a hand that types "4.123" has typed "4.12" on the way, which is an amount: the size keeps the 4.10
      // the menu has, as the line beside the box says, and not that
      await typeByKey(tester, 'costs/GTC:quart', '4.12');
      expect(find.text('Save 1'), findsOneWidget);
      await typeByKey(tester, 'costs/GTC:quart', '4.123');
      expect(said(tester, 'costs-leaves/GTC:quart'), 'Not an amount, so it is not kept');
      expect(find.text('Saved'), findsOneWidget);
      // and a size that had no cost has none: "1.2" of "1.2.3" is not made its cost
      await typeByKey(tester, 'costs/GTC:lunch', '1.2.3');
      expect(said(tester, 'costs-leaves/GTC:lunch'), 'Not an amount, so it is not kept');
      expect(said(tester, 'costs-category-count:mains'), 'cost for 1 of 5');
      expect(said(tester, 'costs-count'), 'Cost typed for 3 of 11 sizes');
      expect(find.text('Saved'), findsOneWidget);
      // a line built anew (its category closed and opened) with a cost typed still goes back to what the menu
      // has, and not to what its box held as it was built
      await type(tester, 'GTC:quart', '4.12');
      expect(find.text('Save 1'), findsOneWidget);
      await open(tester, 'mains');
      await open(tester, 'mains');
      await typeByKey(tester, 'costs/GTC:quart', '4.123');
      expect(find.text('Saved'), findsOneWidget);
      expect(hub.sent, isEmpty);
    });

    testWidgets('the row of an amount, by itself: it tells of a change only when its row changed, and goes by '
        'the row it is given', (tester) async {
      var changes = 0;
      Widget line(Map<String, dynamic> row) => MaterialApp(
        home: Scaffold(
          body: CostRow(
            row: row,
            boxKey: const ValueKey('box'),
            saidKey: const ValueKey('said'),
            name: 'A dish',
            struck: false,
            what: 'Regular',
            price: r'$9.00',
            leaves: (row) => 'costs ${row['cost']}',
            longest: notAnAmountWords,
            wide: true,
            onChanged: () => changes++,
          ),
        ),
      );
      final first = <String, dynamic>{'id': 'A:regular', 'base_price': '9.00', 'cost': '2.00'};
      await tester.pumpWidget(line(first));
      await tester.enterText(key('box'), '2.5');
      await tester.pump();
      expect((first['cost'], changes), ('2.50', 1));
      // the same amount written another way is no change, and nobody is told of one
      await tester.enterText(key('box'), '2.50');
      await tester.pump();
      expect((first['cost'], changes), ('2.50', 1));
      // what is no amount puts back what the row had as its line was built, where nobody said what the menu has
      await tester.enterText(key('box'), '2.505');
      await tester.pump();
      expect((first['cost'], changes, said(tester, 'said')), ('2.00', 2, notAnAmountWords));
      await tester.enterText(key('box'), '2.5055');
      await tester.pump();
      expect((first['cost'], changes), ('2.00', 2));
      // given another row (the menu read again), it goes by what that one has
      final second = <String, dynamic>{'id': 'A:regular', 'base_price': '9.00', 'cost': '3.00'};
      await tester.pumpWidget(line(second));
      expect(tester.widget<TextField>(key('box')).controller!.text, '3.00');
      await tester.enterText(key('box'), '3.5');
      await tester.pump();
      await tester.enterText(key('box'), '3.5.');
      await tester.pump();
      expect((second['cost'], first['cost'], changes), ('3.00', '2.00', 4));
    });

    testWidgets('the row of an amount, by itself: its box follows an amount put into its row by another, and is '
        'left as it is by any other rebuild', (tester) async {
      Widget line(Map<String, dynamic> row, {String name = 'A dish'}) => MaterialApp(
        home: Scaffold(
          body: CostRow(
            row: row,
            boxKey: const ValueKey('box'),
            saidKey: const ValueKey('said'),
            name: name,
            struck: false,
            what: 'Regular',
            price: r'$9.00',
            leaves: (row) => 'costs ${row['cost']}',
            longest: notAnAmountWords,
            wide: true,
            onChanged: () {},
          ),
        ),
      );
      String box() => tester.widget<TextField>(key('box')).controller!.text;
      Future<void> typed(String text) async {
        await tester.enterText(key('box'), text);
        await tester.pump();
      }

      final first = <String, dynamic>{'id': 'A:regular', 'base_price': '9.00', 'cost': '2.00'};
      await tester.pumpWidget(line(first));
      // what is no amount, typed before the line was ever built again: built again, the box still holds it
      await typed('2.5.');
      await tester.pumpWidget(line(first, name: 'Another name'));
      expect((box(), said(tester, 'said'), first['cost']), ('2.5.', notAnAmountWords, '2.00'));
      // an amount stays as it was typed, too: "2.5", not "2.50"
      await typed('2.5');
      await tester.pumpWidget(line(first));
      expect((box(), first['cost']), ('2.5', '2.50'));
      // another amount put into the row from outside the box: the box says it
      first['cost'] = '4.00';
      await tester.pumpWidget(line(first, name: 'Another name'));
      expect((box(), said(tester, 'said')), ('4.00', 'costs 4.00'));
      // what is no amount then goes back to that one, where nobody said what the menu has
      await typed('4.0.0');
      expect((first['cost'], said(tester, 'said')), ('4.00', notAnAmountWords));
      // and an amount put in over what was no amount is said as well, with nothing wrong left to say
      first['cost'] = '5.00';
      await tester.pumpWidget(line(first));
      expect((box(), said(tester, 'said')), ('5.00', 'costs 5.00'));
      // given another row, then what is no amount, then built again: the box still holds it
      final second = <String, dynamic>{'id': 'A:regular', 'base_price': '9.00', 'cost': '3.00'};
      await tester.pumpWidget(line(second));
      expect(box(), '3.00');
      await typed('3.0.0');
      await tester.pumpWidget(line(second, name: 'Another name'));
      expect((box(), said(tester, 'said'), second['cost']), ('3.0.0', notAnAmountWords, '3.00'));
    });

    testWidgets('a search shows the dishes it finds with their category open, and gives the page back', (tester) async {
      await pumpCosts(tester, CostsHub());
      await open(tester, 'drinks');
      await tester.enterText(key('costs-search'), 'wing');
      await tester.pumpAndSettle();
      expect(key('costs/WINGS:6pc'), findsOneWidget);
      expect(key('costs/WINGS:12pc'), findsOneWidget);
      expect(key('costs/EGGROLL:regular'), findsNothing); // of its category, only what was found
      expect(key('costs-category:mains'), findsNothing);
      expect(key('costs-category:drinks'), findsNothing);
      expect(said(tester, 'costs-category-count:apps'), 'cost for 1 of 3'); // the heading still counts its category
      expect(said(tester, 'costs-count'), 'Cost typed for 3 of 11 sizes');
      // a cost typed among what was found is kept like any other
      await type(tester, 'WINGS:6pc', '2.5');
      expect(find.text('Save 1'), findsOneWidget);
      expect(said(tester, 'costs-category-count:apps'), 'cost for 2 of 3');
      // by its code too, whatever the capitals
      await tester.enterText(key('costs-search'), 'GtC');
      await tester.pumpAndSettle();
      expect(key('costs/GTC:pint'), findsOneWidget);
      expect(key('costs/LOBSTER:regular'), findsNothing);
      await tester.enterText(key('costs-search'), 'pizza');
      await tester.pumpAndSettle();
      expect(said(tester, 'costs-none'), 'No dish matches "pizza".');
      // the search emptied: the categories as they were left, Drinks open and the rest shut
      await tester.enterText(key('costs-search'), '');
      await tester.pumpAndSettle();
      expect(key('costs/TSINGTAO:bottle'), findsOneWidget);
      expect(key('costs/WINGS:6pc'), findsNothing);
      expect(key('costs/GTC:pint'), findsNothing);
      expect(find.text('Save 1'), findsOneWidget);
    });

    testWidgets('what was found stands at the top, with no words over it', (tester) async {
      await pumpCosts(tester, CostsHub(), size: const Size(390, 844));
      expect(key('costs-page-note'), findsOneWidget);
      await tester.enterText(key('costs-search'), 'wing');
      await tester.pumpAndSettle();
      expect(key('costs-page-note'), findsNothing);
      expect(tester.getRect(key('costs-category:apps')).top, tester.getRect(key('costs-list')).top);
      // (the sizes with no cost are what those words are about)
      await tester.enterText(key('costs-search'), '');
      await tester.tap(key('costs-missing'));
      await tester.pumpAndSettle();
      expect(key('costs-page-note'), findsOneWidget);
    });

    testWidgets('"No cost yet" lists the sizes with none, and a size stays while its cost is typed', (tester) async {
      await pumpCosts(tester, CostsHub(costs: {...costsAtFirst, 'TSINGTAO:pitcher': '3.00', 'MAITAI:regular': '2.10'}));
      await tester.tap(key('costs-missing'));
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(key('costs-missing')).selected, isTrue);
      // Drinks has a cost for every size: it is not listed. The other headings count their whole category.
      expect(key('costs-category:drinks'), findsNothing);
      expect(said(tester, 'costs-category-count:apps'), 'cost for 1 of 3');
      expect(said(tester, 'costs-category-count:mains'), 'cost for 1 of 5');
      await open(tester, 'apps');
      await open(tester, 'mains');
      expect(key('costs/EGGROLL:regular'), findsNothing);
      expect(key('costs/GTC:quart'), findsNothing);
      expect(find.text('Egg Roll (2)'), findsNothing);
      for (final size in ['WINGS:6pc', 'WINGS:12pc', 'GTC:lunch', 'GTC:pint', 'LOBSTER:regular', 'OLD:regular']) {
        expect(key('costs/$size'), findsOneWidget, reason: size);
      }
      expect(find.text("General Tso's Chicken"), findsOneWidget); // named on the first of its sizes listed

      // its cost typed, a size stays where it is: no line leaves from under the hand that types
      const lines = ['costs-row/WINGS:6pc', 'costs-row/WINGS:12pc', 'costs-category:mains', 'costs-row/GTC:lunch'];
      final where = stand(tester, lines);
      await type(tester, 'WINGS:6pc', '2.5');
      await type(tester, 'GTC:lunch', '3.2');
      expect(stand(tester, lines), where);
      expect(said(tester, 'costs-category-count:apps'), 'cost for 2 of 3');
      // nor when it is saved
      await tester.tap(find.text('Save 2'));
      await tester.pumpAndSettle();
      expect(stand(tester, lines), where);
      expect(boxOf(tester, 'WINGS:6pc'), '2.50');

      // the filter turned off shows everything again, and turned on reads anew
      await tester.tap(key('costs-missing'));
      await tester.pumpAndSettle();
      expect(key('costs/EGGROLL:regular'), findsOneWidget);
      expect(key('costs-category:drinks'), findsOneWidget);
      await tester.tap(key('costs-missing'));
      await tester.pumpAndSettle();
      expect(key('costs/WINGS:6pc'), findsNothing);
      expect(key('costs/GTC:lunch'), findsNothing);
      expect(key('costs/WINGS:12pc'), findsOneWidget);
      expect(key('costs/GTC:pint'), findsOneWidget);
      expect(find.text("General Tso's Chicken"), findsOneWidget);
      // with a search inside it
      await tester.enterText(key('costs-search'), 'egg');
      await tester.pumpAndSettle();
      expect(said(tester, 'costs-none'), 'No dish matches "egg" among the sizes with no cost.');
    });

    testWidgets('"No cost yet" on a menu that is costed says every size has a cost', (tester) async {
      final all = {
        for (final size in ((costsCatalog()['catalog'] as Map)['variant'] as List)) '${(size as Map)['id']}': '1.00',
      };
      await pumpCosts(tester, CostsHub(costs: all));
      expect(said(tester, 'costs-count'), 'Cost typed for 11 of 11 sizes');
      await tester.tap(key('costs-missing'));
      await tester.pumpAndSettle();
      expect(said(tester, 'costs-none'), 'Every size has a cost.');
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('Enter in a box goes on to the next box', (tester) async {
      await pumpCosts(tester, CostsHub());
      await open(tester, 'mains');
      await tester.tap(key('costs/GTC:lunch'));
      await tester.pumpAndSettle();
      expect(focused(tester, 'GTC:lunch'), isTrue);
      await tester.enterText(key('costs/GTC:lunch'), '3.2');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect((focused(tester, 'GTC:lunch'), focused(tester, 'GTC:pint')), (false, true));
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(focused(tester, 'GTC:quart'), isTrue);
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(focused(tester, 'LOBSTER:regular'), isTrue); // on to the next dish
      expect(boxOf(tester, 'GTC:lunch'), '3.2'); // and what was typed stays as typed
      expect(find.text('Save 1'), findsOneWidget);
    });

    testWidgets('a cost typed on the page is the cost on the dish\'s own page, and the other way round', (
      tester,
    ) async {
      final hub = CostsHub();
      await pumpCosts(tester, hub);
      await open(tester, 'mains');
      await type(tester, 'GTC:lunch', '3.2');
      await tester.tap(key('costs-back'));
      await tester.pumpAndSettle();
      expect(said(tester, 'costs-tile-count'), 'Cost typed for 4 of 11 sizes');
      await tester.tap(find.text("General Tso's Chicken"));
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(key('GTC:lunch/cost')).initialValue, '3.20');
      expect(said(tester, 'GTC:lunch/leaves'), r'Leaves $8.75 · food cost 26.8%');
      await tester.enterText(key('GTC:pint/cost'), '5');
      await tester.pumpAndSettle();
      expect(find.text('Save 2'), findsOneWidget);

      await tester.tap(key('costs-tile'));
      await tester.pumpAndSettle();
      await open(tester, 'mains');
      expect((boxOf(tester, 'GTC:lunch'), boxOf(tester, 'GTC:pint')), ('3.20', '5.00'));
      expect(said(tester, 'costs-category-count:mains'), 'cost for 3 of 5');
      await tester.tap(find.text('Save 2'));
      await tester.pumpAndSettle();
      expect(costsSent(hub.sent.single), [('GTC:lunch', '3.20'), ('GTC:pint', '5.00')]);
    });

    testWidgets('Reload puts back what the hub keeps', (tester) async {
      final hub = CostsHub();
      await pumpCosts(tester, hub);
      await open(tester, 'mains');
      await type(tester, 'GTC:quart', '9');
      await type(tester, 'GTC:lunch', '1.2.3');
      expect(find.text('Save 1'), findsOneWidget);
      await tester.tap(find.byTooltip('Reload'));
      await tester.pumpAndSettle();
      expect((boxOf(tester, 'GTC:quart'), boxOf(tester, 'GTC:lunch')), ('9', '1.2.3'), reason: 'it asks first');
      await tester.tap(find.text('Discard changes'));
      await tester.pumpAndSettle();
      expect((boxOf(tester, 'GTC:quart'), boxOf(tester, 'GTC:lunch')), ('4.10', ''));
      expect(said(tester, 'costs-leaves/GTC:quart'), r'Leaves $20.85 · food cost 16.4%');
      expect(said(tester, 'costs-leaves/GTC:lunch'), '');
      expect(find.text('Saved'), findsOneWidget);
      expect(hub.sent, isEmpty);
    });

    testWidgets('a save the hub refuses saves nothing and keeps what was typed', (tester) async {
      final hub = CostsHub()..refuse = 422;
      await pumpCosts(tester, hub);
      await open(tester, 'mains');
      await type(tester, 'GTC:lunch', '3.2');
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(find.text('Not saved'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(boxOf(tester, 'GTC:lunch'), '3.2');
      expect(find.text('Save 1'), findsOneWidget);
      expect(barSays(tester), ('All the costs', 'revision 7'));
      // and it goes once the hub takes it
      hub.refuse = null;
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(costsSent(hub.sent.last), [('GTC:lunch', '3.20')]);
      expect(find.text('Saved'), findsOneWidget);
    });

    testWidgets('leaving the editor with costs typed asks first, from the page too', (tester) async {
      await pumpCosts(tester, CostsHub());
      await open(tester, 'mains');
      await type(tester, 'GTC:lunch', '3.2');
      await tester.pageBack(); // to the dishes
      await tester.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsNothing);
      await tester.pageBack(); // out of the editor
      await tester.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('Save 1'), findsOneWidget);
    });

    testWidgets('a long menu builds only the lines near the screen', (tester) async {
      final json = costsCatalog();
      final catalog = json['catalog'] as Map<String, dynamic>;
      catalog['item'] = [for (var n = 0; n < 120; n++) _dish('D$n', 'mains', 'Dish number $n', n)];
      catalog['variant'] = [
        for (var n = 0; n < 120; n++)
          for (final (i, size) in ['Small', 'Medium', 'Large', 'Tray', 'Half tray'].indexed)
            _size('D$n', 's$i', size, '${10 + i}.00', i, const {}),
      ];
      final hub = _LongHub(json);
      await pumpCosts(tester, hub);
      expect(said(tester, 'costs-count'), 'Cost typed for 0 of 600 sizes');
      await open(tester, 'mains');
      expect(find.byType(TextField).evaluate().length, lessThan(60)); // 600 boxes, and a screenful of them built
      // the last of them is there to type in, and counts
      await type(tester, 'D119:s4', '7');
      expect(said(tester, 'costs-count'), 'Cost typed for 1 of 600 sizes');
      expect(find.text('Save 1'), findsOneWidget);
      // and a cost typed far up the list is still kept when its line is no longer built
      await type(tester, 'D0:s0', '1.5');
      await bring(tester, 'costs/D119:s4');
      expect(key('costs/D0:s0'), findsNothing);
      expect(boxOf(tester, 'D119:s4'), '7.00'); // (built anew, it says what the menu keeps)
      await tester.tap(find.text('Save 2'));
      await tester.pumpAndSettle();
      expect(costsSent(hub.sent.single), [('D0:s0', '1.50'), ('D119:s4', '7.00')]);
    });
  });

  group('on a phone', () {
    for (final (name, size, dark, scale) in [
      ('a phone', const Size(390, 844), false, 1.0),
      ('a phone in the dark', const Size(390, 844), true, 1.0),
      ('a small phone', const Size(320, 568), false, 1.0),
      ('a small phone with large type', const Size(320, 568), false, 1.6),
    ]) {
      testWidgets('the tile is reached and the page fits on $name', (tester) async {
        final hub = CostsHub();
        await pumpCosts(tester, hub, size: size, dark: dark, scale: scale, page: false);
        // the bar keeps only icons, and there is nothing to save yet
        expect(find.text('Check'), findsNothing);
        expect(find.byTooltip('Check'), findsOneWidget);
        expect(find.byTooltip('Saved'), findsOneWidget);
        expect(tester.widget<Badge>(key('menu-save-count')).isLabelVisible, isFalse);
        expect(tester.takeException(), isNull);
        await tester.tap(key('costs-tile'));
        await tester.pumpAndSettle();
        expect(tester.getSize(key('costs-list')).width, size.width);
        for (final category in ['apps', 'mains', 'drinks']) {
          await open(tester, category);
        }
        await type(tester, 'WINGS:6pc', '2.5');
        await type(tester, 'GTC:pint', '30');
        // the two sentences a line is known to say are said whole, however narrow the phone and large the type
        await type(tester, 'LOBSTER:regular', '18');
        saidWhole(tester, 'LOBSTER:regular', leavesOfAPriceTyped);
        await type(tester, 'OLD:regular', '4.123');
        saidWhole(tester, 'OLD:regular', notAnAmountWords);
        await type(tester, 'MAITAI:regular', '99999.99');
        expect(tester.takeException(), isNull);
        // under its name, what a size leaves; beside them, its box
        await bring(tester, 'costs/GTC:pint');
        final box = tester.getRect(key('costs/GTC:pint')), leaves = tester.getRect(key('costs-leaves/GTC:pint'));
        expect(leaves.right, lessThanOrEqualTo(box.left));
        expect(leaves.top, greaterThan(tester.getRect(find.textContaining('Pint · ')).top));
        expect(box.right, lessThanOrEqualTo(size.width));
        // (a line keeps the room it always had at the edges of the page, left and right)
        final line = tester.getRect(key('costs-row/GTC:pint'));
        expect((tester.getRect(find.textContaining('Pint · ')).left - line.left, line.right - box.right), (16, 16));
        // how many changes wait is a mark on Save
        final mark = tester.widget<Badge>(key('menu-save-count'));
        expect((mark.isLabelVisible, (mark.label as Text).data), (true, '4'));
        await tester.tap(key('menu-save'));
        await tester.pumpAndSettle();
        expect(costsSent(hub.sent.single), [
          ('WINGS:6pc', '2.50'),
          ('GTC:pint', '30.00'),
          ('LOBSTER:regular', '18.00'),
          ('MAITAI:regular', '99999.99'),
        ]);
        expect(tester.widget<Badge>(key('menu-save-count')).isLabelVisible, isFalse);
        await tester.tap(key('costs-missing'));
        await tester.pumpAndSettle();
        await tester.enterText(key('costs-search'), 'pineapple');
        await tester.pumpAndSettle();
        expect(key('costs/OLD:regular'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('on a tablet the bar says Check and Save in words, and each size is one line', (tester) async {
      await pumpCosts(tester, CostsHub(), size: const Size(768, 1024));
      expect(find.text('Check'), findsOneWidget);
      expect(find.text('Saved'), findsOneWidget);
      expect(key('menu-save'), findsNothing);
      await open(tester, 'mains');
      await type(tester, 'GTC:pint', '30');
      final box = tester.getRect(key('costs/GTC:pint')), leaves = tester.getRect(key('costs-leaves/GTC:pint'));
      expect(leaves.left, greaterThanOrEqualTo(box.right)); // what it leaves is beside its box
      // (the line keeps the room it always had at the edges of the page: its name 16 in, its words 16 from the end)
      final line = tester.getRect(key('costs-row/GTC:pint'));
      expect(
        (tester.getRect(find.text("General Tso's Chicken")).left - line.left, line.right - leaves.right),
        (16, 16),
      );
      expect(tester.takeException(), isNull);
    });
  });
}

/// A hub that sends one menu, whatever is saved.
class _LongHub extends CostsHub {
  _LongHub(this.json);

  final Map<String, dynamic> json;

  @override
  Map<String, dynamic> catalog() => json;
}
