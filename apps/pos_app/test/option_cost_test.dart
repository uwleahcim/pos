import 'dart:convert';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/menu_admin.dart';
import 'package:pos_app/screens/menu_costs.dart';
import 'package:pos_app/settings.dart';

import 'cost_per_dish_test.dart' show costedDishes;
import 'costs_page_test.dart' show CostsHub, bring, costsAtFirst, costsCatalog, costsSent, key, open, pumpCosts, said;
import 'costs_page_test.dart' as sizes show type, typeByKey;
import 'dishes_report_test.dart' as dishes;
import 'menu_editor_test.dart' show row;

/// What an option costs (docs/cost-per-dish.md, "What an option costs"): the owner types beside an option
/// what one portion of it adds to what a dish costs, on the option group's own page or on the page of every
/// cost, after the dishes. The hub keeps the cost and does every sum; these tests are about the two places
/// it is typed: what they list, what a box keeps, that one Save sends it, that nothing moves while it is
/// typed, and that a hub from before it is shown what it was.

/// The costs the options below begin with: one of them has one.
const optionsAtFirst = <String, String?>{'addons:shrimp': '1.20'};

Map<String, dynamic> _group(String code, String name, int sort) => row(code, {
  'code': code,
  'names': {'en': name},
  'min_select': 0,
  'max_select': null,
  'free_count': 0,
  'sort': sort,
});

Map<String, dynamic> _option(
  String group,
  String code,
  String? name,
  String price,
  int sort,
  Map<String, String?> costs, {
  bool active = true,
  bool comesWith = false,
  String? dish,
  bool keeps = true,
}) => row('$group:$code', {
  'id': '$group:$code',
  'group': group,
  'code': code,
  'names': {'en': ?name},
  'kitchen_label': null,
  'price_mode': 'delta',
  'price': price,
  'is_default': comesWith,
  'max_qty': null,
  'effects': <dynamic>[],
  'linked_variant': dish,
  'child_groups': <String>[],
  'station': null,
  'routes_to': null,
  'sort': sort,
  'active': active,
  if (keeps) 'cost': costs['$group:$code'],
});

/// The menu of `costs_page_test.dart` with a category that is called like a group ("rice": Fried Rice, one
/// size) and four option groups, as a hub that keeps what an option costs sends them: Add-ons (shrimp at
/// 3.00, sauce at 0.50, No MSG at nothing, scallops off sale), Rice (white, which dishes come with; brown at
/// 1.00; none, which takes 1.00 off), Choice of side (the egg roll, a dish of the menu) and one with no
/// option. Nine options. [keeps] false is a hub that keeps what a dish costs and not what an option costs.
Map<String, dynamic> optionsCatalog({
  int revision = 7,
  Map<String, String?> costs = costsAtFirst,
  Map<String, String?> options = optionsAtFirst,
  bool keeps = true,
}) {
  final json = costsCatalog(revision: revision, costs: costs);
  final catalog = (json['catalog'] as Map).cast<String, dynamic>();
  Map<String, dynamic> option(
    String group,
    String code,
    String? name,
    String price,
    int sort, {
    bool active = true,
    bool comesWith = false,
    String? dish,
  }) =>
      _option(group, code, name, price, sort, options, active: active, comesWith: comesWith, dish: dish, keeps: keeps);
  json['catalog'] = <String, dynamic>{
    ...catalog,
    'category': [
      ...(catalog['category'] as List),
      row('rice', {
        'code': 'rice',
        'names': {'en': 'Rice dishes'},
        'parent': null,
        'station': 'wok1',
        'sort': 9,
      }),
    ],
    'item': [
      ...(catalog['item'] as List),
      row('PFR', {
        'code': 'PFR',
        'category': 'rice',
        'names': {'en': 'Pork Fried Rice'},
        'station': null,
        'active': true,
        'attrs': <String, dynamic>{},
        'sort': 0,
      }),
    ],
    'variant': [
      ...(catalog['variant'] as List),
      row('PFR:regular', {
        'id': 'PFR:regular',
        'item': 'PFR',
        'code': 'regular',
        'names': {'en': 'Regular'},
        'base_price': '9.95',
        'sort': 0,
        'active': true,
        'cost': costs['PFR:regular'],
      }),
    ],
    'group': [
      _group('addons', 'Add-ons', 0),
      _group('rice', 'Rice', 1),
      _group('side', 'Choice of side', 2),
      _group('later', 'Nothing yet', 3),
    ],
    'option': [
      option('addons', 'shrimp', 'Add shrimp', '3.00', 0),
      option('addons', 'sauce', 'Extra sauce', '0.50', 1),
      option('addons', 'nomsg', 'No MSG', '0.00', 2),
      option('addons', 'scallops', 'Add scallops', '5.00', 3, active: false),
      option('rice', 'white', 'White rice', '0.00', 0, comesWith: true),
      option('rice', 'brown', 'Brown rice', '1.00', 1),
      option('rice', 'none', 'No rice', '-1.00', 2),
      option('side', 'EGGROLL', null, '0.00', 0, dish: 'EGGROLL:regular'),
      option('side', 'soup', 'Hot and sour soup', '0.00', 1),
    ],
    'attachment': <dynamic>[],
  };
  return json;
}

/// A hub for the editor that keeps what is saved of the sizes and of the options: every save is in [sent],
/// and the menu read after it says the costs that were saved, a revision later.
class OptionsHub extends CostsHub {
  OptionsHub({Map<String, String?> options = optionsAtFirst, this.keeps = true}) : options = {...options};

  final Map<String, String?> options;

  /// False: a hub that keeps what a dish costs and not what an option costs.
  final bool keeps;

  @override
  Map<String, dynamic> catalog() => optionsCatalog(revision: revision, costs: costs, options: options, keeps: keeps);

  @override
  PosApi api() => PosApi(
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
          for (final change in (body['changes'] as List).cast<Map<String, dynamic>>()) {
            final data = change['data'] as Map<String, dynamic>?;
            if (change['op'] != 'put' || data == null) continue;
            if (change['kind'] == 'variant') costs['${data['id']}'] = data['cost'] as String?;
            if (change['kind'] == 'option') options['${data['id']}'] = data['cost'] as String?;
          }
          revision++;
          return http.Response(jsonEncode({'revision': revision, 'updated': 1, 'errors': [], 'warnings': []}), 200);
      }
      return http.Response('{}', 404);
    }),
  );
}

/// What the box of an option holds, on the page of every cost.
String boxOf(WidgetTester tester, String option) =>
    tester.widget<TextField>(key('costs-option/$option')).controller!.text;

/// Opens an option group of the page of every cost, or closes one that is open.
Future<void> openGroup(WidgetTester tester, String group) async {
  await bring(tester, 'costs-group:$group');
  await tester.tap(key('costs-group:$group'));
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String option, String text) async {
  await bring(tester, 'costs-option/$option');
  await tester.enterText(key('costs-option/$option'), text);
  await tester.pumpAndSettle();
}

/// The group's own page in the menu editor, from the list of dishes the editor opens on.
Future<void> openGroupPage(WidgetTester tester, String name) async {
  await tester.tap(find.text('Option groups'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(name));
  await tester.pumpAndSettle();
}

/// The words in the label of a box on the group's own page, and whether the box is drawn as wrong (the way
/// of the editor's money boxes: `SaysInLabel` of lib/screens/under_a_box.dart).
(String?, bool) label(WidgetTester tester, String box) {
  final field = tester.widget<TextField>(find.descendant(of: key(box), matching: find.byType(TextField)));
  return (field.decoration!.labelText, field.decoration!.error != null);
}

String typedIn(WidgetTester tester, String box) =>
    tester.widget<TextField>(find.descendant(of: key(box), matching: find.byType(TextField))).controller!.text;

List<Rect> stand(WidgetTester tester, List<Finder> what) => [for (final one in what) tester.getRect(one)];

/// Whether the room a line of words was given is as tall as the words take at its width.
bool wordsFit(RenderParagraph line) => line.getMaxIntrinsicHeight(line.size.width) <= line.size.height;

void main() {
  group('what the page reckons', () {
    test('the option groups that have an option, in the editor\'s order, and how many say a cost', () {
      final catalog = MenuCatalog.fromJson(optionsCatalog());
      expect(catalog.keepsOptionCosts, isTrue);
      final groups = costGroups(catalog);
      expect(
        [for (final group in groups) (group.code, group.options.length, group.costed)],
        [
          ('addons', 4, 1),
          ('rice', 3, 0),
          ('side', 2, 0), // "Nothing yet" has no option: nothing to cost
        ],
      );
      expect(
        [for (final option in groups.first.options) option['id']],
        ['addons:shrimp', 'addons:sauce', 'addons:nomsg', 'addons:scallops'],
      );
      // every group's options in one pass are the options asked for group by group
      final by = catalog.optionsByGroup();
      for (final group in catalog.groups()) {
        expect(by[group['code']] ?? const [], catalog.optionsOf(group['code'] as String), reason: '${group['code']}');
      }
      // a cost of nothing is a cost, as for a size
      catalog.get('option', 'rice:white')!['cost'] = '0.00';
      expect(costGroups(catalog)[1].costed, 1);
    });

    test('a hub that keeps no cost for an option: no group is listed, and the dishes are as they were', () {
      final catalog = MenuCatalog.fromJson(optionsCatalog(keeps: false));
      expect((catalog.keepsCosts, catalog.keepsOptionCosts), (true, false));
      expect(costGroups(catalog), isEmpty);
      expect(costCategories(catalog).length, 4);
      expect(costsLine(costCategories(catalog), costGroups(catalog)), 'Cost typed for 3 of 12 sizes');
    });

    test('how far along the costs are says the options that have one, and never of how many', () {
      final catalog = MenuCatalog.fromJson(optionsCatalog());
      String line() => costsLine(costCategories(catalog), costGroups(catalog));
      expect(line(), 'Cost typed for 3 of 12 sizes and 1 option');
      catalog.get('option', 'rice:brown')!['cost'] = '0.30';
      expect(line(), 'Cost typed for 3 of 12 sizes and 2 options');
      catalog.get('option', 'rice:brown')!['cost'] = null;
      catalog.get('option', 'addons:shrimp')!['cost'] = null;
      expect(line(), 'Cost typed for 3 of 12 sizes');
      expect(costsLine(costCategories(catalog)), 'Cost typed for 3 of 12 sizes');
    });

    test('the longest the line can become: every size and every option with a cost, in the widest digit', () {
      final catalog = MenuCatalog.fromJson(optionsCatalog());
      expect(
        longestCostsLine(costCategories(catalog), costGroups(catalog)),
        'Cost typed for 00 of 00 sizes and 0 options',
      );
      expect(longestCostsLine(costCategories(catalog)), 'Cost typed for 00 of 00 sizes');
      // a hub that keeps no cost for an option: the line never says one
      final older = MenuCatalog.fromJson(optionsCatalog(keeps: false));
      expect(longestCostsLine(costCategories(older), costGroups(older)), 'Cost typed for 00 of 00 sizes');
      // it is never shorter than the line itself, whatever is typed
      for (final option in catalog.all('option')) {
        option['cost'] = '0.10';
      }
      for (final size in catalog.all('variant')) {
        size['cost'] = '1.00';
      }
      final line = costsLine(costCategories(catalog), costGroups(catalog));
      expect(line, 'Cost typed for 12 of 12 sizes and 9 options');
      expect(longestCostsLine(costCategories(catalog), costGroups(catalog)).length, line.length);
    });

    test('what an option adds to the price, and what a portion leaves of it', () {
      Map<String, dynamic> option(String price, String? cost) => {'price': price, 'cost': cost};
      expect(optionAddsWords(option('3.00', null)), r'adds $3.00');
      expect(optionAddsWords(option('0.00', null)), 'no charge');
      expect(optionAddsWords(option('0', null)), 'no charge');
      expect(optionAddsWords(option('-1.00', null)), r'takes $1.00 off');
      expect(optionAddsWords({'cost': null}), 'no charge');
      // nothing until a cost is typed
      expect(optionLeavesWords(option('3.00', null)), '');
      expect(optionLeavesWords({'price': '3.00'}), '');
      expect(optionLeavesWords(option('3.00', '1.20')), r'Leaves $1.80 of the $3.00 it adds');
      expect(optionLeavesWords(option('3.00', '0.00')), r'Leaves $3.00 of the $3.00 it adds');
      expect(optionLeavesWords(option('3.00', '3.00')), r'Leaves $0.00 of the $3.00 it adds');
      expect(optionLeavesWords(option('0.50', '0.80')), r'Costs $0.30 more than the $0.50 it adds');
      // nobody is charged for it: what it costs comes off what the dish leaves
      expect(optionLeavesWords(option('0.00', '0.30')), optionNotCharged);
      expect(optionLeavesWords(option('-1.00', '0.30')), optionNotCharged);
      expect(optionLeavesWords(option('0.00', '0.00')), 'Costs you nothing');
      // to the cent, however large: never through a double
      expect(optionLeavesWords(option('99999.99', '0.01')), r'Leaves $99999.98 of the $99999.99 it adds');
    });
  });

  group('the option group\'s own page', () {
    testWidgets('each option has a box for what it costs you, with the cost the hub keeps', (tester) async {
      await pumpCosts(tester, OptionsHub(), page: false);
      await openGroupPage(tester, 'Add-ons');
      expect(typedIn(tester, 'addons:shrimp/cost'), '1.20');
      for (final option in ['addons:sauce', 'addons:nomsg', 'addons:scallops']) {
        expect(typedIn(tester, '$option/cost'), '', reason: option);
        expect(label(tester, '$option/cost'), ('Costs you', false), reason: option);
      }
      // beside what it adds to the price, in the option's own row
      final adds = tester.getRect(key('addons:shrimp/price')), costs = tester.getRect(key('addons:shrimp/cost'));
      expect(find.descendant(of: key('addons:shrimp/row'), matching: key('addons:shrimp/cost')), findsOneWidget);
      expect(costs.left, greaterThan(adds.right));
      expect(costs.center.dy, closeTo(adds.center.dy, 1));
      expect(said(tester, 'option-costs-note'), contains('twice for Extra and not for No'));
      expect(said(tester, 'option-costs-note'), contains('Only this editor and a manager\'s reports show it'));
    });

    testWidgets('a cost typed is kept in dollars and cents, and Save sends the option with it', (tester) async {
      final hub = OptionsHub();
      await pumpCosts(tester, hub, page: false);
      await openGroupPage(tester, 'Add-ons');
      await tester.enterText(key('addons:sauce/cost'), '.15');
      await tester.enterText(key('addons:nomsg/cost'), '0');
      await tester.enterText(key('addons:shrimp/cost'), '');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save 3'));
      await tester.pumpAndSettle();
      expect(costsSent(hub.sent.single), [('addons:shrimp', null), ('addons:sauce', '0.15'), ('addons:nomsg', '0.00')]);
      // every change is the option whole, as the hub wants a definition: its price went with it, unchanged
      final changes = (hub.sent.single['changes'] as List).cast<Map<String, dynamic>>();
      expect([for (final change in changes) (change['kind'], change['op'])], List.filled(3, ('option', 'put')));
      expect(changes[1]['data']['price'], '0.50');
      // read again after the save, the page says what the hub keeps
      expect(find.text('Saved'), findsOneWidget);
      expect(
        [
          for (final option in ['shrimp', 'sauce', 'nomsg']) typedIn(tester, 'addons:$option/cost'),
        ],
        ['', '0.15', '0.00'],
      );
    });

    testWidgets('what is no amount is said in the box\'s own label and is not kept, and nothing moves', (tester) async {
      final hub = OptionsHub();
      await pumpCosts(tester, hub, page: false);
      await openGroupPage(tester, 'Add-ons');
      final still = [
        key('addons:shrimp/row'),
        key('addons:shrimp/price'),
        key('addons:shrimp/cost'),
        key('addons:shrimp/routes'),
        key('addons:sauce/row'),
        key('addons:sauce/cost'),
        key('addons:scallops/row'),
        key('option-costs-note'),
        find.text('Add an option'),
      ];
      final where = stand(tester, still);
      for (final (text, wrong) in [
        ('2', false),
        ('2.', false),
        ('2.5', false),
        ('2.555', true),
        ('two', true),
        ('', false),
        ('.', true),
        ('.5', false),
        ('1.2.3', true),
        ('99999.99', false),
      ]) {
        await tester.enterText(key('addons:shrimp/cost'), text);
        await tester.pumpAndSettle();
        expect(label(tester, 'addons:shrimp/cost'), (wrong ? 'Not an amount' : 'Costs you', wrong), reason: '"$text"');
        expect(stand(tester, still), where, reason: 'after "$text"');
      }
      expect(tester.takeException(), isNull);
      // what was no amount was never kept, and neither is the amount typed on the way to it: the option has
      // the cost the menu has, and nothing waits to be saved
      await tester.enterText(key('addons:shrimp/cost'), '1.5');
      await tester.enterText(key('addons:shrimp/cost'), '1.5x');
      await tester.pumpAndSettle();
      expect(find.text('Saved'), findsOneWidget);
      // put right, it is kept
      await tester.enterText(key('addons:shrimp/cost'), '1.5');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(costsSent(hub.sent.single), [('addons:shrimp', '1.50')]);
    });

    testWidgets('a new option is sent with no cost until one is typed, and a dish option has a box too', (
      tester,
    ) async {
      final hub = OptionsHub();
      await pumpCosts(tester, hub, page: false);
      await openGroupPage(tester, 'Choice of side');
      expect(find.byKey(const ValueKey('side:EGGROLL/dish')), findsOneWidget);
      expect(typedIn(tester, 'side:EGGROLL/cost'), '');
      await tester.enterText(key('side:EGGROLL/cost'), '0.7');
      await tester.ensureVisible(find.text('Add an option'));
      await tester.tap(find.text('Add an option'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save 2'));
      await tester.pumpAndSettle();
      final sent = costsSent(hub.sent.single);
      expect(sent.first, ('side:EGGROLL', '0.70'));
      expect(sent.last.$2, isNull);
      final added = (hub.sent.single['changes'] as List).last['data'] as Map<String, dynamic>;
      expect(added.containsKey('cost'), isTrue); // said as not known, not left out
    });

    testWidgets('a hub that keeps no cost for an option: no box, no words, and nothing sent of one', (tester) async {
      final hub = OptionsHub(keeps: false);
      await pumpCosts(tester, hub, page: false);
      await openGroupPage(tester, 'Add-ons');
      expect(key('addons:shrimp/cost'), findsNothing);
      expect(key('option-costs-note'), findsNothing);
      expect(find.text('Costs you'), findsNothing);
      expect(key('addons:shrimp/price'), findsOneWidget); // the row is the row it was
      await tester.ensureVisible(find.text('Add an option'));
      await tester.tap(find.text('Add an option'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      final added = (hub.sent.single['changes'] as List).single['data'] as Map<String, dynamic>;
      expect(added.containsKey('cost'), isFalse); // such a hub refuses a field it does not know
    });

    for (final (name, size) in [
      ('a tablet', const Size(1024, 768)),
      ('a tablet held upright', const Size(768, 1024)),
      ('a small desk screen', const Size(1280, 800)),
      ('a desk screen', const Size(1440, 900)),
      ('a wide desk screen', const Size(1920, 1080)),
    ]) {
      testWidgets('an option\'s row runs on under itself where the page is narrow, and off no edge: $name', (
        tester,
      ) async {
        await pumpCosts(tester, OptionsHub(), page: false, size: size);
        await openGroupPage(tester, 'Add-ons');
        expect(tester.takeException(), isNull);
        for (final option in ['addons:shrimp', 'addons:scallops']) {
          final line = tester.getRect(key('$option/row'));
          for (final part in [key('$option/en'), key('$option/price'), key('$option/cost'), key('$option/routes')]) {
            final at = tester.getRect(part);
            expect(at.left, greaterThanOrEqualTo(line.left), reason: '$option $part');
            expect(at.right, lessThanOrEqualTo(size.width - 24), reason: '$option $part');
          }
        }
        // on one line where there is room for it
        final first = tester.getRect(key('addons:shrimp/en')), last = tester.getRect(key('addons:shrimp/routes'));
        expect(last.center.dy == first.center.dy, size.width >= 1920, reason: 'one line');
      });
    }

    testWidgets('the same in the dark, where what is wrong is still said in red', (tester) async {
      await pumpCosts(tester, OptionsHub(), page: false, dark: true);
      await openGroupPage(tester, 'Add-ons');
      await tester.enterText(key('addons:shrimp/cost'), 'x');
      await tester.pumpAndSettle();
      expect(label(tester, 'addons:shrimp/cost'), ('Not an amount', true));
      final red = Theme.of(tester.element(key('addons:shrimp/cost'))).colorScheme.error;
      final words = find.descendant(of: key('addons:shrimp/cost'), matching: find.text('Not an amount'));
      expect(tester.renderObject<RenderParagraph>(words).text.style!.color, red);
      expect(tester.takeException(), isNull);
    });
  });

  group('the page of every cost', () {
    testWidgets('after the dishes come the option groups, shut, each saying how many of its options have a cost', (
      tester,
    ) async {
      await pumpCosts(tester, OptionsHub());
      expect(said(tester, 'costs-count'), 'Cost typed for 3 of 12 sizes and 1 option');
      await bring(tester, 'costs-options');
      expect(find.text('What the options cost'), findsOneWidget);
      expect(said(tester, 'costs-options-note'), contains('twice for Extra and not for No'));
      expect(said(tester, 'costs-options-note'), contains('empty adds nothing'));
      for (final (code, name, count) in [
        ('addons', 'ADD-ONS', '1 with a cost'),
        ('rice', 'RICE', 'none with a cost'),
        ('side', 'CHOICE OF SIDE', 'none with a cost'),
      ]) {
        await bring(tester, 'costs-group:$code');
        expect(find.descendant(of: key('costs-group:$code'), matching: find.text(name)), findsOneWidget);
        expect(said(tester, 'costs-group-count:$code'), count);
      }
      expect(key('costs-group:later'), findsNothing); // no option, nothing to cost
      // under the last of the dishes
      final rice = tester.getTopLeft(key('costs-category:rice')).dy;
      expect(tester.getTopLeft(key('costs-options')).dy, greaterThan(rice));
      expect(tester.getTopLeft(key('costs-group:addons')).dy, greaterThan(tester.getTopLeft(key('costs-options')).dy));
      // no option and no box until a group is opened
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Add shrimp'), findsNothing);
    });

    testWidgets('a group opens in place: each option says what it adds, its cost and what a portion leaves', (
      tester,
    ) async {
      await pumpCosts(tester, OptionsHub());
      await openGroup(tester, 'addons');
      for (final (option, name, adds, cost, leaves) in [
        ('addons:shrimp', 'Add shrimp', r'adds $3.00', '1.20', r'Leaves $1.80 of the $3.00 it adds'),
        ('addons:sauce', 'Extra sauce', r'adds $0.50', '', ''),
        ('addons:nomsg', 'No MSG', 'no charge', '', ''),
        ('addons:scallops', 'Add scallops', r'adds $5.00', '', ''),
      ]) {
        await bring(tester, 'costs-option/$option');
        final line = key('costs-option-row/$option');
        expect(
          find.descendant(of: line, matching: find.text(name)),
          findsOneWidget,
          reason: option,
        );
        expect(
          find.descendant(of: line, matching: find.text(adds)),
          findsOneWidget,
          reason: option,
        );
        expect(boxOf(tester, option), cost, reason: option);
        expect(said(tester, 'costs-option-leaves/$option'), leaves, reason: option);
      }
      // an option off sale is listed, struck through
      expect(tester.widget<Text>(find.text('Add scallops')).style?.decoration, TextDecoration.lineThrough);
      expect(tester.widget<Text>(find.text('Add shrimp')).style?.decoration, isNot(TextDecoration.lineThrough));
      expect(key('costs-option/rice:brown'), findsNothing); // the others stay shut
      // a choice that is a dish is called what the dish is called
      await openGroup(tester, 'side');
      await bring(tester, 'costs-option/side:EGGROLL');
      expect(
        find.descendant(of: key('costs-option-row/side:EGGROLL'), matching: find.text('Egg Roll (2)')),
        findsOneWidget,
      );
      // shut again, its boxes go
      await openGroup(tester, 'addons');
      expect(key('costs-option/addons:shrimp'), findsNothing);
    });

    testWidgets('a category and a group of one name open one at a time', (tester) async {
      await pumpCosts(tester, OptionsHub());
      await open(tester, 'rice');
      expect(key('costs/PFR:regular'), findsOneWidget);
      await bring(tester, 'costs-group:rice');
      expect(key('costs-option/rice:brown'), findsNothing);
      await openGroup(tester, 'rice');
      expect(key('costs-option/rice:brown'), findsOneWidget);
      await open(tester, 'rice');
      await bring(tester, 'costs-option/rice:brown');
      expect(key('costs-option/rice:brown'), findsOneWidget);
      expect(key('costs/PFR:regular'), findsNothing);
    });

    testWidgets('a cost typed is kept, counted, and one Save sends the options with the sizes', (tester) async {
      final hub = OptionsHub();
      await pumpCosts(tester, hub);
      await open(tester, 'mains');
      await sizes.type(tester, 'GTC:lunch', '3.2');
      await openGroup(tester, 'rice');
      await type(tester, 'rice:brown', '.3');
      expect(said(tester, 'costs-option-leaves/rice:brown'), r'Leaves $0.70 of the $1.00 it adds');
      expect(said(tester, 'costs-group-count:rice'), '1 with a cost');
      expect(said(tester, 'costs-count'), 'Cost typed for 4 of 12 sizes and 2 options');
      // an option nobody is charged for, one that takes money off, and one that costs more than it adds
      await type(tester, 'rice:white', '0.2');
      expect(said(tester, 'costs-option-leaves/rice:white'), optionNotCharged);
      await type(tester, 'rice:none', '0');
      expect(said(tester, 'costs-option-leaves/rice:none'), 'Costs you nothing');
      await openGroup(tester, 'addons');
      await type(tester, 'addons:sauce', '0.8');
      expect(said(tester, 'costs-option-leaves/addons:sauce'), r'Costs $0.30 more than the $0.50 it adds');
      await type(tester, 'addons:shrimp', '');
      expect(said(tester, 'costs-option-leaves/addons:shrimp'), '');
      expect(said(tester, 'costs-group-count:addons'), '1 with a cost');
      await tester.tap(find.text('Save 6'));
      await tester.pumpAndSettle();
      expect(costsSent(hub.sent.single), [
        ('GTC:lunch', '3.20'),
        ('addons:shrimp', null),
        ('addons:sauce', '0.80'),
        ('rice:white', '0.20'),
        ('rice:brown', '0.30'),
        ('rice:none', '0.00'),
      ]);
      // the page is where it was, and says what the hub keeps
      expect(find.text('Saved'), findsOneWidget);
      expect(said(tester, 'costs-count'), 'Cost typed for 4 of 12 sizes and 4 options');
      await bring(tester, 'costs-option/rice:brown');
      expect((boxOf(tester, 'rice:brown'), boxOf(tester, 'rice:none')), ('0.30', '0.00'));
      await bring(tester, 'costs-option/addons:shrimp');
      expect(boxOf(tester, 'addons:shrimp'), '');
    });

    testWidgets('what is typed on the way to what is no amount is not kept for an option either', (tester) async {
      final hub = OptionsHub();
      await pumpCosts(tester, hub);
      await openGroup(tester, 'addons');
      final had = boxOf(tester, 'addons:shrimp');
      expect(had, isNotEmpty);
      // "1.23" of "1.234" is an amount: the option keeps the cost the menu has, and not that
      await sizes.typeByKey(tester, 'costs-option/addons:shrimp', '1.234');
      expect(said(tester, 'costs-option-leaves/addons:shrimp'), notAnAmountWords);
      expect(find.text('Saved'), findsOneWidget);
      // and an option that had no cost has none
      expect(boxOf(tester, 'addons:sauce'), '');
      await sizes.typeByKey(tester, 'costs-option/addons:sauce', '0.8.');
      expect(said(tester, 'costs-group-count:addons'), '1 with a cost');
      expect(find.text('Saved'), findsOneWidget);
      // a line built anew (its group closed and opened) with a cost typed goes back to what the menu has too
      await type(tester, 'addons:shrimp', '1.23');
      expect(find.text('Save 1'), findsOneWidget);
      await openGroup(tester, 'addons');
      await openGroup(tester, 'addons');
      await sizes.typeByKey(tester, 'costs-option/addons:shrimp', '1.234');
      expect(find.text('Saved'), findsOneWidget);
      expect(hub.sent, isEmpty);
    });

    // (the phone is as wide as one and taller, so every line asked about is on it and built)
    for (final (name, size) in [('a desk screen', const Size(1400, 1400)), ('a phone', const Size(390, 2400))]) {
      testWidgets('nothing moves while an option\'s cost is typed, on $name', (tester) async {
        await pumpCosts(tester, OptionsHub(), size: size);
        await openGroup(tester, 'addons');
        await openGroup(tester, 'rice');
        final still = [
          for (final name in [
            'costs-options',
            'costs-group:addons',
            'costs-option-row/addons:shrimp',
            'costs-option/addons:shrimp',
            'costs-option-row/addons:sauce',
            'costs-option/addons:sauce',
            'costs-option-row/addons:scallops',
            'costs-group:rice',
            'costs-option-row/rice:white',
            'costs-option-row/rice:none',
            'costs-group:side',
            'costs-search',
            'costs-missing',
          ])
            key(name),
        ];
        final where = stand(tester, still);
        // the line that says what a portion leaves has its room before there is anything to say
        expect(said(tester, 'costs-option-leaves/addons:sauce'), '');
        for (final text in ['1', '1.', '1.2', '1.234', '', '.', '.4', '0.80', '99999.99']) {
          await tester.enterText(key('costs-option/addons:sauce'), text);
          await tester.pumpAndSettle();
          expect(stand(tester, still), where, reason: 'after "$text"');
        }
        await tester.enterText(key('costs-option/rice:white'), '0.2'); // the longest thing a line says
        await tester.enterText(key('costs-option/addons:shrimp'), '1.2.3');
        await tester.pumpAndSettle();
        expect(said(tester, 'costs-option-leaves/rice:white'), optionNotCharged);
        expect(said(tester, 'costs-option-leaves/addons:shrimp'), notAnAmountWords);
        expect(stand(tester, still), where);
        expect(tester.takeException(), isNull);
      });
    }

    // The line at the top grows as costs are typed: "and 1 option" with the first cost of an option. Where
    // that takes it on to another line, the room is there from the start, and the line is said whole.
    // (The sizes are tall so that every line asked about is built, and several so that in the type of the
    // tests and in the type of the app the line breaks on some of them. The type of the tests is twice as
    // wide as the app's: on a phone with large type the three lines kept do not hold the line in it, and
    // there the line is cut. In the app's type they do, which the pictures show.)
    for (final (name, size, scale, whole) in [
      ('a desk screen', const Size(1400, 1400), 1.0, true),
      ('a narrow window with large type', const Size(900, 3600), 1.6, true),
      ('a tablet held upright', const Size(768, 2400), 1.0, true),
      ('a wide phone', const Size(600, 2400), 1.0, true),
      ('a wide phone with larger type', const Size(600, 3600), 1.3, true),
      ('a phone', const Size(390, 2400), 1.0, true),
      ('a phone with large type', const Size(390, 7000), 1.6, false),
      ('a small phone with large type', const Size(320, 9000), 1.6, false),
    ]) {
      testWidgets('nothing moves as the line at the top grows with the options that get a cost, on $name', (
        tester,
      ) async {
        await pumpCosts(
          tester,
          OptionsHub(options: const {}),
          size: size,
          scale: scale,
        );
        for (final group in ['addons', 'rice', 'side']) {
          await openGroup(tester, group);
        }
        final still = [
          for (final name in [
            'costs-back',
            'costs-search',
            'costs-missing',
            'costs-options',
            'costs-group:addons',
            'costs-option-row/addons:shrimp',
            'costs-option/addons:shrimp',
            'costs-group:rice',
            'costs-option/rice:none',
            'costs-group:side',
            'costs-option/side:soup',
          ])
            key(name),
        ];
        final where = stand(tester, still);
        expect(said(tester, 'costs-count'), 'Cost typed for 3 of 12 sizes');
        final heights = <double>{tester.getSize(key('costs-count')).height};
        var options = 0;
        for (final option in [
          'addons:shrimp',
          'addons:sauce',
          'addons:nomsg',
          'addons:scallops',
          'rice:white',
          'rice:brown',
          'rice:none',
          'side:EGGROLL',
          'side:soup',
        ]) {
          await tester.enterText(key('costs-option/$option'), '0.10');
          await tester.pumpAndSettle();
          options++;
          expect(
            said(tester, 'costs-count'),
            'Cost typed for 3 of 12 sizes and $options ${options == 1 ? 'option' : 'options'}',
          );
          expect(stand(tester, still), where, reason: 'after $option');
          // said whole: no line of it is cut, and it runs into nothing under it
          final line = tester.renderObject<RenderParagraph>(key('costs-count'));
          if (whole) {
            expect(line.didExceedMaxLines, isFalse, reason: 'after $option');
            // (its room is as tall as its words: none is clipped where the room ends)
            expect(wordsFit(line), isTrue, reason: 'after $option');
          }
          expect(tester.getRect(key('costs-count')).bottom, lessThanOrEqualTo(tester.getRect(key('costs-search')).top));
          expect(tester.getRect(key('costs-count')).right, lessThanOrEqualTo(size.width));
          heights.add(tester.getSize(key('costs-count')).height);
        }
        // (where the line did run on to another line, this test asked something)
        printOnFailure('$name: the line was ${heights.toList()} high');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the line at the top does run on to another line somewhere, so the room is asked about', (
      tester,
    ) async {
      // in the type of the tests the first option's cost takes the line from one line to two on this screen
      await pumpCosts(tester, OptionsHub(options: const {}), size: const Size(900, 3600), scale: 1.6);
      await openGroup(tester, 'addons');
      final before = tester.getSize(key('costs-count')).height;
      await tester.enterText(key('costs-option/addons:shrimp'), '0.10');
      await tester.pumpAndSettle();
      expect(tester.getSize(key('costs-count')).height, greaterThan(before));
    });

    testWidgets('what is no amount is said beside its box and is not kept', (tester) async {
      final hub = OptionsHub();
      await pumpCosts(tester, hub);
      await openGroup(tester, 'addons');
      await type(tester, 'addons:shrimp', '1.234');
      expect(said(tester, 'costs-option-leaves/addons:shrimp'), notAnAmountWords);
      expect(find.text('Saved'), findsOneWidget); // the 1.20 it had is still what the menu says
      expect(said(tester, 'costs-group-count:addons'), '1 with a cost');
      await type(tester, 'addons:sauce', 'x');
      expect(boxOf(tester, 'addons:sauce'), ''); // a box takes digits and a point
      await type(tester, 'addons:sauce', '..');
      expect(said(tester, 'costs-option-leaves/addons:sauce'), notAnAmountWords);
      expect(said(tester, 'costs-group-count:addons'), '1 with a cost'); // and none is made up for it
      await type(tester, 'addons:shrimp', '1.23');
      expect(said(tester, 'costs-option-leaves/addons:shrimp'), r'Leaves $1.77 of the $3.00 it adds');
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(costsSent(hub.sent.single), [('addons:shrimp', '1.23')]);
    });

    testWidgets('a search finds an option by its name and a group by its own, beside the dishes it finds', (
      tester,
    ) async {
      await pumpCosts(tester, OptionsHub());
      final hint = tester.widget<TextField>(key('costs-search')).decoration!.hintText;
      expect(hint, 'Search dishes and options');
      await tester.enterText(key('costs-search'), 'rice');
      await tester.pumpAndSettle();
      // the dish called so, and every option of the group called so, each under its heading, open
      expect(key('costs/PFR:regular'), findsOneWidget);
      for (final option in ['rice:white', 'rice:brown', 'rice:none']) {
        await bring(tester, 'costs-option/$option');
        expect(key('costs-option/$option'), findsOneWidget, reason: option);
      }
      expect(key('costs-group:addons'), findsNothing);
      expect(key('costs-options-note'), findsNothing, reason: 'what was found has that room');
      final line = find.descendant(of: key('costs-options'), matching: find.byType(Divider));
      expect(line, findsOneWidget, reason: 'between the dishes and them');
      await tester.enterText(key('costs-search'), 'SHRIMP');
      await tester.pumpAndSettle();
      expect(line, findsNothing, reason: 'they are the first of the list');
      expect(key('costs-option/addons:shrimp'), findsOneWidget);
      expect(key('costs-option/addons:sauce'), findsNothing); // of its group, the one that was asked for
      expect(key('costs-options'), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(2));
      // a dish option is found by the dish's name
      await tester.enterText(key('costs-search'), 'egg roll');
      await tester.pumpAndSettle();
      expect(key('costs/EGGROLL:regular'), findsOneWidget);
      expect(key('costs-option/side:EGGROLL'), findsOneWidget);
      // a group found by its own name shows all its options, though none of them is called so
      await tester.enterText(key('costs-search'), 'choice of');
      await tester.pumpAndSettle();
      expect(key('costs-group:side'), findsOneWidget);
      expect(key('costs-option/side:EGGROLL'), findsOneWidget);
      expect(key('costs-option/side:soup'), findsOneWidget);
      expect(key('costs-group:rice'), findsNothing);
      // and by its code
      await tester.enterText(key('costs-search'), 'addons');
      await tester.pumpAndSettle();
      expect(key('costs-option/addons:shrimp'), findsOneWidget);
      expect(key('costs-option/addons:nomsg'), findsOneWidget);
      // only dishes found: the options and their words stay out of the way
      await tester.enterText(key('costs-search'), 'tsingtao');
      await tester.pumpAndSettle();
      expect(key('costs-options'), findsNothing);
      await tester.enterText(key('costs-search'), 'zzz');
      await tester.pumpAndSettle();
      expect(said(tester, 'costs-none'), 'No dish or option matches "zzz".');
      // the search emptied gives the page back, every group shut as it was
      await tester.enterText(key('costs-search'), '');
      await tester.pumpAndSettle();
      await bring(tester, 'costs-group:addons');
      expect(key('costs-option/addons:shrimp'), findsNothing);
    });

    testWidgets('"No cost yet" is about the sizes: no option is listed as missing one', (tester) async {
      await pumpCosts(tester, OptionsHub());
      await openGroup(tester, 'addons');
      await bring(tester, 'costs-missing');
      await tester.tap(key('costs-missing'));
      await tester.pumpAndSettle();
      expect(key('costs-options'), findsNothing);
      expect(key('costs-group:addons'), findsNothing);
      expect(key('costs-option/addons:sauce'), findsNothing);
      expect(key('costs-category:mains'), findsOneWidget);
      await tester.enterText(key('costs-search'), 'shrimp');
      await tester.pumpAndSettle();
      expect(said(tester, 'costs-none'), 'No dish matches "shrimp" among the sizes with no cost.');
      await tester.enterText(key('costs-search'), '');
      await tester.tap(key('costs-missing'));
      await tester.pumpAndSettle();
      // turned off, the options are back, and the group that was open is still open
      await bring(tester, 'costs-option/addons:sauce');
      expect(key('costs-option/addons:sauce'), findsOneWidget);
    });

    testWidgets('Enter in an option\'s box goes on to the next box', (tester) async {
      await pumpCosts(tester, OptionsHub());
      await openGroup(tester, 'addons');
      bool focused(String option) => tester
          .widget<EditableText>(find.descendant(of: key('costs-option/$option'), matching: find.byType(EditableText)))
          .focusNode
          .hasFocus;
      await tester.tap(key('costs-option/addons:shrimp'));
      await tester.pumpAndSettle();
      expect(focused('addons:shrimp'), isTrue);
      await tester.enterText(key('costs-option/addons:shrimp'), '1.5');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect((focused('addons:shrimp'), focused('addons:sauce')), (false, true));
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(focused('addons:nomsg'), isTrue);
      expect(boxOf(tester, 'addons:shrimp'), '1.5'); // and what was typed stays as typed
      expect(find.text('Save 1'), findsOneWidget);
    });

    testWidgets('a cost typed on the page is the cost on the group\'s own page, and the other way round', (
      tester,
    ) async {
      final hub = OptionsHub();
      await pumpCosts(tester, hub);
      await openGroup(tester, 'addons');
      await type(tester, 'addons:sauce', '0.15');
      await tester.tap(key('costs-back'));
      await tester.pumpAndSettle();
      expect(said(tester, 'costs-tile-count'), 'Cost typed for 3 of 12 sizes and 2 options');
      await openGroupPage(tester, 'Add-ons');
      expect(typedIn(tester, 'addons:sauce/cost'), '0.15');
      await tester.enterText(key('addons:nomsg/cost'), '0.05');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dishes'));
      await tester.pumpAndSettle();
      expect(said(tester, 'costs-tile-count'), 'Cost typed for 3 of 12 sizes and 3 options');
      await tester.tap(key('costs-tile'));
      await tester.pumpAndSettle();
      await openGroup(tester, 'addons');
      await bring(tester, 'costs-option/addons:nomsg');
      expect((boxOf(tester, 'addons:sauce'), boxOf(tester, 'addons:nomsg')), ('0.15', '0.05'));
      expect(said(tester, 'costs-group-count:addons'), '3 with a cost');
      await tester.tap(find.text('Save 2'));
      await tester.pumpAndSettle();
      expect(costsSent(hub.sent.single), [('addons:sauce', '0.15'), ('addons:nomsg', '0.05')]);
    });

    testWidgets('a hub that keeps no cost for an option: the page is the dishes alone, as it was', (tester) async {
      await pumpCosts(tester, OptionsHub(keeps: false));
      expect(said(tester, 'costs-count'), 'Cost typed for 3 of 12 sizes');
      expect(tester.widget<TextField>(key('costs-search')).decoration!.hintText, 'Search dishes');
      await tester.dragUntilVisible(
        key('costs-category:rice'),
        key('costs-list'),
        const Offset(0, -200),
        maxIteration: 20,
      );
      expect(key('costs-options'), findsNothing);
      expect(key('costs-group:addons'), findsNothing);
      expect(find.text('What the options cost'), findsNothing);
      await tester.enterText(key('costs-search'), 'shrimp');
      await tester.pumpAndSettle();
      expect(said(tester, 'costs-none'), 'No dish matches "shrimp".');
    });
  });

  group('on a phone', () {
    for (final (name, size, dark, scale) in [
      ('a phone', const Size(390, 844), false, 1.0),
      ('a phone in the dark', const Size(390, 844), true, 1.0),
      ('a small phone', const Size(320, 568), false, 1.0),
      ('a small phone with large type', const Size(320, 568), false, 1.6),
    ]) {
      testWidgets('the options are reached, typed and saved on $name', (tester) async {
        final hub = OptionsHub();
        await pumpCosts(tester, hub, size: size, dark: dark, scale: scale);
        expect(tester.widget<TextField>(key('costs-search')).decoration!.hintText, 'Search');
        for (final group in ['addons', 'rice', 'side']) {
          await openGroup(tester, group);
        }
        expect(tester.takeException(), isNull);
        // each sentence a line is known to say is said whole, however narrow the phone and large the type
        void saidWhole(String option, String words) {
          final line = tester.renderObject<RenderParagraph>(key('costs-option-leaves/$option'));
          expect(said(tester, 'costs-option-leaves/$option'), words);
          expect(line.getMaxIntrinsicHeight(line.size.width), lessThanOrEqualTo(line.size.height), reason: option);
        }

        await type(tester, 'rice:white', '0.2');
        saidWhole('rice:white', optionNotCharged);
        await type(tester, 'addons:scallops', '1.234');
        saidWhole('addons:scallops', notAnAmountWords);
        await type(tester, 'addons:sauce', '99999.99');
        saidWhole('addons:sauce', r'Costs $99999.49 more than the $0.50 it adds');
        await type(tester, 'side:EGGROLL', '0.7');
        saidWhole('side:EGGROLL', optionNotCharged);
        expect(tester.takeException(), isNull);
        // under its name, what it adds and what it leaves; beside them, its box, on the screen
        await bring(tester, 'costs-option/addons:sauce');
        final box = tester.getRect(key('costs-option/addons:sauce'));
        final leaves = tester.getRect(key('costs-option-leaves/addons:sauce'));
        final adds = find.descendant(of: key('costs-option-row/addons:sauce'), matching: find.text(r'adds $0.50'));
        expect(leaves.right, lessThanOrEqualTo(box.left));
        expect(leaves.top, greaterThan(tester.getRect(adds).top));
        expect(tester.getRect(adds).top, greaterThan(tester.getRect(find.text('Extra sauce')).top));
        expect(box.right, lessThanOrEqualTo(size.width));
        // how many changes wait is a mark on Save
        final mark = tester.widget<Badge>(key('menu-save-count'));
        expect((mark.isLabelVisible, (mark.label as Text).data), (true, '3'));
        await tester.tap(key('menu-save'));
        await tester.pumpAndSettle();
        expect(costsSent(hub.sent.single), [
          ('addons:sauce', '99999.99'),
          ('rice:white', '0.20'),
          ('side:EGGROLL', '0.70'),
        ]);
        expect(tester.takeException(), isNull);
      });
    }

    for (final (name, size) in [
      ('a desk screen', const Size(1440, 900)),
      ('a tablet held upright', const Size(768, 1024)),
    ]) {
      testWidgets(
        'what an option adds is one line, also "takes \$1.00 off", and its box is under the sizes\' on $name',
        (tester) async {
          await pumpCosts(tester, OptionsHub(), size: size);
          await open(tester, 'rice');
          await openGroup(tester, 'rice');
          Finder words(String option, String text) =>
              find.descendant(of: key('costs-option-row/$option'), matching: find.text(text));
          final adds = tester.getRect(words('rice:brown', r'adds $1.00'));
          final takes = tester.getRect(words('rice:none', r'takes $1.00 off'));
          for (final one in [words('rice:brown', r'adds $1.00'), words('rice:none', r'takes $1.00 off')]) {
            final line = tester.renderObject<RenderParagraph>(one);
            expect(line.didExceedMaxLines, isFalse);
            expect(line.size.height, line.getMaxIntrinsicHeight(double.infinity), reason: 'one line');
          }
          expect(takes.height, adds.height);
          expect(takes.right, adds.right);
          // the options' boxes are one column with the boxes of the sizes
          expect(tester.getRect(key('costs-option/rice:none')).left, tester.getRect(key('costs/PFR:regular')).left);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('on a tablet what a portion leaves is beside its box, on the option\'s one line', (tester) async {
      await pumpCosts(tester, OptionsHub(), size: const Size(768, 1024));
      await openGroup(tester, 'addons');
      await type(tester, 'addons:sauce', '0.8');
      final box = tester.getRect(key('costs-option/addons:sauce'));
      final leaves = tester.getRect(key('costs-option-leaves/addons:sauce'));
      final name = tester.getRect(find.text('Extra sauce'));
      expect(leaves.left, greaterThanOrEqualTo(box.right));
      expect(name.center.dy, closeTo(box.center.dy, 1));
      expect(tester.takeException(), isNull);
    });
  });

  group('Dishes sold', () {
    testWidgets('says that what a dish leaves has its options in it where a cost is typed for one', (tester) async {
      await dishes.pumpDishes(tester, dishes: {dishes.theWeek: costedDishes()});
      final note = tester.widget<Text>(find.byKey(const ValueKey('dishes-note'))).data!;
      expect(note, contains('for each option it went out with where a cost is typed for the option'));
      expect(note, isNot(contains('an option\'s own cost is not in it')));
      expect(note, contains('A dish with no cost typed is left out of those figures'));
    });
  });
}
