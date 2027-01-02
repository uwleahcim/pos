import 'dart:collection' show MapView;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/menu_admin.dart';
import 'package:pos_app/screens/fold_away.dart' show FoldArrow;
import 'package:pos_app/screens/menu_costs.dart' show CostRow;
import 'package:pos_app/screens/menu_editor.dart' show optionName;

import 'costs_page_test.dart' as costs_page;
import 'menu_editor_look_test.dart' show LookHub, key, listScroll, pick, showEditor;
import 'menu_editor_test.dart' show row;
import 'menu_frames_test.dart' show Builds;
import 'option_cost_test.dart' show optionsCatalog;
import 'own_prices_test.dart' as own_prices;
import 'prices_page_test.dart' as prices_page;

/// What the menu editor builds for one letter: the work of a frame (docs/menu-editor-look.md, "As a letter is
/// typed").
///
/// Every letter used to build the whole editor again, the rows of the list and the boxes of the page alike, and
/// to look through every size of the menu once for each dish: 50 milliseconds a letter on the restaurant's menu
/// of 539 dishes, three frames of the screen (measured 2026-12-28 in the app as it is delivered).
void main() {
  group('the menu is gone through once, however many dishes and groups are asked about', () {
    test('for the sizes of every dish, the options of every group and what each option is called', () {
      final menu = _Counted(optionsCatalog());
      for (final item in menu.all('item').toList()) {
        menu.variantsOf(item['code'] as String);
      }
      expect(menu.passes, {'item': 1, 'variant': 1});
      menu.passes.clear();
      for (final group in menu.groups()) {
        menu.optionsOf(group['code'] as String).map((option) => optionName(menu, option)).toList();
      }
      expect(menu.passes, {'group': 1, 'option': 1});
    });

    test('and again once a size came or went; what is put in another order in its place is in that order', () {
      final menu = _Counted(optionsCatalog());
      List<Object?> sizes() => [for (final size in menu.variantsOf('GTC')) size['id']];
      final had = sizes();
      expect(had, isNotEmpty);
      menu.put('variant', row('', {'id': 'GTC:tray', 'item': 'GTC', 'code': 'tray', 'sort': 99})..remove('key'));
      expect(sizes(), [...had, 'GTC:tray']);
      menu.get('variant', 'GTC:tray')!['sort'] = -1;
      expect(sizes(), ['GTC:tray', ...had]);
      menu.delete('variant', 'GTC:tray');
      expect(sizes(), had);
    });
  });

  group('what differs from the menu that was read', () {
    MenuCatalog menu() => MenuCatalog.fromJson({
      'revision': 1,
      'catalog': {
        'item': [
          row('soup', {
            'code': 'soup',
            'names': {'en': 'Hot & Sour Soup', 'zh': '酸辣湯'},
            'sort': 2,
            'note': null,
            'allergens': ['egg', 'soy'],
          }),
        ],
        'menu': [
          row('lunch', {
            'code': 'lunch',
            'hours': [
              {'from': 660, 'to': 900},
            ],
          }),
        ],
      },
    });

    // each line: what is done to the dish (or to the menu Lunch), and whether that is a change
    final done = <String, (void Function(Map<String, dynamic> soup, Map<String, dynamic> lunch), bool)>{
      'nothing at all': ((soup, lunch) {}, false),
      'another name': ((soup, lunch) => soup['names']['en'] = 'Hot and Sour Soup', true),
      'the same name typed again': ((soup, lunch) => soup['names']['en'] = 'Hot & Sour Soups'.substring(0, 15), false),
      'its names in another order': ((soup, lunch) => soup['names'] = {'zh': '酸辣湯', 'en': 'Hot & Sour Soup'}, false),
      'its fields in another order': ((soup, lunch) => soup['sort'] = soup.remove('sort'), false),
      'a field gone that said nothing': ((soup, lunch) => soup.remove('note'), true),
      'a field that says nothing in the place of another': (
        (soup, lunch) => soup
          ..remove('note')
          ..['hint'] = null,
        true,
      ),
      'a number in the place of another field': (
        (soup, lunch) => soup
          ..remove('sort')
          ..['rank'] = 2,
        true,
      ),
      'a field more': ((soup, lunch) => soup['hint'] = null, true),
      'the allergens in another order': ((soup, lunch) => soup['allergens'] = ['soy', 'egg'], true),
      'an allergen more': ((soup, lunch) => (soup['allergens'] as List).add('nuts'), true),
      'the hours of a menu': ((soup, lunch) => lunch['hours'][0]['to'] = 930, true),
      'the hours as they were': ((soup, lunch) => lunch['hours'][0]['to'] = 900, false),
    };
    for (final MapEntry(key: name, value: (act, changed)) in done.entries) {
      test('$name: ${changed ? 'a change' : 'none'}', () {
        final it = menu();
        act(it.get('item', 'soup')!, it.get('menu', 'lunch')!);
        expect(it.changes(), hasLength(changed ? 1 : 0));
        expect(it.isChanged('item', 'soup') || it.isChanged('menu', 'lunch'), changed);
        // and what was read is what it was, whatever was done to the copy
        expect(it.saved('item', 'soup')!['names'], {'en': 'Hot & Sour Soup', 'zh': '酸辣湯'});
        expect(it.saved('item', 'soup')!['allergens'], ['egg', 'soy']);
        expect((it.saved('menu', 'lunch')!['hours'] as List).single, {'from': 660, 'to': 900});
      });
    }
  });

  test('the dishes are put in order once, and only looked over for the next letter', () {
    final it = MenuCatalog(revision: 1, rows: const {});
    final dishes = [for (var i = 0; i < 300; i++) _Read(_dish(i))];
    for (final dish in dishes) {
      it.put('item', dish);
    }
    List<Object?> names() => [for (final dish in it.itemsByCategory()['soups']!) dish['code']];
    final inOrder = names();
    expect(inOrder.take(3), ['D0', 'D101', 'D202']); // (their places are 0, 1 and 2)
    for (final dish in dishes) {
      dish.lookedUp = 0;
    }
    expect(names(), inOrder);
    // its place and its code beside those of the one before and the one after it, its category, and its code here
    expect(dishes.map((dish) => dish.lookedUp).reduce((a, b) => a > b ? a : b), lessThanOrEqualTo(6));
    // one that is given another place in its place, one that comes and one that goes are in order at once
    it.get('item', 'D202')!['sort'] = -1;
    expect(names().take(3), ['D202', 'D0', 'D101']);
    it.put('item', {..._dish(0), 'code': 'first', 'sort': -2});
    expect(names().take(3), ['first', 'D202', 'D0']);
    it.delete('item', 'D202');
    expect(names().take(3), ['first', 'D0', 'D101']);
  });

  late Builds builds;

  /// The editor beside a list longer than the screen, with a dish of it open.
  Future<void> open(WidgetTester tester) async {
    builds = Builds();
    await showEditor(tester, hub: LookHub(more: 60));
    await pick(tester, 'item:M3');
  }

  /// Has [text] in the box called [box], as the last letter of it was typed: [builds] holds that letter alone.
  Future<void> type(WidgetTester tester, String box, String text) async {
    await tester.ensureVisible(key(box));
    await tester.showKeyboard(key(box));
    await tester.pumpAndSettle();
    tester.testTextInput.enterText(text.substring(0, text.length - 1));
    await tester.pumpAndSettle();
    builds.reset();
    tester.testTextInput.enterText(text);
    await tester.pump();
  }

  testWidgets('a letter of a name builds its own row of the list again, and no other', (tester) async {
    await open(tester);
    await type(tester, 'M3/en', 'Dish number three');
    expect(find.descendant(of: key('editor-row:item:M3'), matching: find.text('Dish number three')), findsOneWidget);
    expect((builds.again('_ListRow'), builds.fresh('_ListRow')), (1, 0));
    expect((builds.again('_CategoryRow'), builds.fresh('_CategoryRow')), (0, 0));
  });

  testWidgets('and the one box it was typed in: every other box of the page stays as it is', (tester) async {
    await open(tester);
    expect(find.byType(InputDecorator).evaluate().length, greaterThan(8));
    await type(tester, 'M3/en', 'Dish number three');
    expect((builds.again('InputDecorator'), builds.fresh('InputDecorator')), (1, 0));
    expect(builds.again('DropdownButton<String>') + builds.again('DropdownButton<String?>'), 0);
  });

  testWidgets('a price builds its row and what the page says of it, and no box beside it', (tester) async {
    await open(tester);
    await type(tester, 'M3:regular/price', '12.75');
    expect(find.descendant(of: key('editor-row:item:M3'), matching: find.text(r'$12.75')), findsOneWidget);
    expect(builds.again('_ListRow'), 1);
    expect(builds.again('InputDecorator'), 1);
  });

  testWidgets('the mark of a change comes for what its row does not say too, and goes once it is saved', (
    tester,
  ) async {
    await open(tester);
    final mark = find.descendant(of: key('editor-row:item:M3'), matching: find.byIcon(Icons.edit));
    expect(mark, findsNothing);
    await type(tester, 'M3:regular/cost', '3.25');
    expect(mark, findsOneWidget);
    await tester.tap(find.text('Save 1'));
    await tester.pumpAndSettle();
    expect((find.text('Saved').evaluate().length, mark.evaluate().length), (1, 0));
  });

  testWidgets('a dish that is changed already and is taken off sale is struck through at once', (tester) async {
    await open(tester);
    await type(tester, 'M3:regular/cost', '3.25');
    final onSale = find.byType(Switch).first; // (in the page's title, ahead of those of its sizes)
    await tester.ensureVisible(onSale);
    await tester.pumpAndSettle();
    for (final line in [TextDecoration.lineThrough, TextDecoration.none]) {
      await tester.tap(onSale);
      await tester.pumpAndSettle();
      final name = find.descendant(of: key('editor-row:item:M3'), matching: find.text('Dish number 3'));
      expect(tester.widget<Text>(name).style!.decoration, line);
    }
  });

  testWidgets('what is typed and picked in the same boxes after a save goes into the menu that was read again', (
    tester,
  ) async {
    await open(tester);
    await type(tester, 'M3/en', 'Dish number three');
    await tester.tap(find.text('Save 1'));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
    await type(tester, 'M3/en', 'Dish number 33');
    expect(find.text('Save 1'), findsOneWidget);
    expect(find.descendant(of: key('editor-row:item:M3'), matching: find.text('Dish number 33')), findsOneWidget);
    await tester.tap(find.text('Save 1'));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
    await tester.tap(find.text("Category's station (Wok 1)"));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wok 2').last);
    await tester.pumpAndSettle();
    expect(find.text('Save 1'), findsOneWidget);
  });

  testWidgets('a letter looked for in the list builds nothing of the page beside it', (tester) async {
    await open(tester);
    tester.state<ScrollableState>(listScroll).position.jumpTo(0);
    await type(tester, 'editor-find', 'number');
    expect(find.descendant(of: find.byType(ListView), matching: find.text('Dish number 3')), findsOneWidget);
    expect((builds.again('ItemEditor'), builds.again('ReportCard')), (0, 0));
  });

  testWidgets('another dish picked: the two rows whose light changes are built again', (tester) async {
    await open(tester);
    builds.reset();
    await tester.tap(key('editor-row:item:M4'));
    await tester.pump();
    expect((builds.again('_ListRow'), builds.fresh('_ListRow')), (2, 0));
  });

  group('a figure typed on the page of', () {
    // (every line in view, a category open above the one typed in)
    Future<void> type(WidgetTester tester, String page, String size, String text) async {
      builds = Builds();
      final pump = page == 'costs' ? costs_page.pumpCosts : prices_page.pumpPrices;
      await pump(tester, costs_page.CostsHub(costs: prices_page.costs, aim: 30));
      for (final category in ['mains', 'apps']) {
        await tester.tap(key('$page-category:$category'));
        await tester.pumpAndSettle();
      }
      await tester.showKeyboard(key('$page/$size'));
      await tester.pumpAndSettle();
      builds.reset();
      tester.testTextInput.enterText(text);
      await tester.pump();
    }

    for (final (page, size, text, says) in [
      ('costs', 'GTC:pint', '5.25', r'Leaves $8.70 · food cost 37.6%'),
      ('prices', 'GTC:quart', '10.00', r'Leaves $5.90 · food cost 41.0%'),
    ]) {
      testWidgets('all the $page builds its own line and the heading over it, and no other', (tester) async {
        await type(tester, page, size, text);
        final line = tester.widget<Text>(key('$page-leaves/$size'));
        expect(line.data ?? line.textSpan!.toPlainText(), startsWith(says));
        expect((builds.again('CostRow'), builds.fresh('CostRow')), (1, 0));
        expect((builds.again('_HeadRow'), builds.fresh('_HeadRow')), (1, 0));
        expect((builds.again('InputDecorator'), builds.fresh('InputDecorator')), (1, 0));
      });
    }
  });

  // (the lines of a menu's own prices stand under the size's: three of them for the two sizes)
  for (final (what, box, text) in [
    ("a price a menu has of its own", 'prices-own/${own_prices.lateQuart}', '12.00'),
    ("a size's price over those that menus have of their own", 'prices/GTC:quart', '25.00'),
  ]) {
    testWidgets('$what builds its own line and the heading', (tester) async {
      builds = Builds();
      await prices_page.pumpPrices(tester, own_prices.ownHub(aim: 30));
      await tester.tap(key('prices-category:mains'));
      await tester.pumpAndSettle();
      expect(find.byType(CostRow).evaluate().length, greaterThan(5));
      await tester.showKeyboard(key(box));
      await tester.pumpAndSettle();
      builds.reset();
      tester.testTextInput.enterText(text);
      await tester.pump();
      expect((builds.again('CostRow'), builds.fresh('CostRow')), (1, 0));
      expect((builds.again('_HeadRow'), builds.fresh('_HeadRow')), (1, 0));
    });
  }

  testWidgets('a heading on them that is kept still turns its arrow as its lines come and go', (tester) async {
    await costs_page.pumpCosts(tester, costs_page.CostsHub());
    final heading = key('costs-category:mains');
    for (final open in [true, false]) {
      await tester.tap(heading);
      await tester.pumpAndSettle();
      final arrow = tester.widget<FoldArrow>(find.descendant(of: heading, matching: find.byType(FoldArrow)));
      expect((arrow.out, key('costs/GTC:quart').evaluate().length), (open, open ? 1 : 0));
    }
    // one that is open is no button while something is looked for: what is found shows whether it is open or not
    await tester.tap(heading);
    await tester.enterText(key('costs-search'), 'general');
    await tester.pumpAndSettle();
    expect(tester.widget<InkWell>(find.descendant(of: heading, matching: find.byType(InkWell))).onTap, isNull);
  });
}

/// Dish number [i] of a menu that lists them in another order than theirs.
Map<String, dynamic> _dish(int i) => {
  'code': 'D$i',
  'names': {'en': 'Dish number $i'},
  'category': 'soups',
  'sort': i * 101 % 300,
};

/// A row that counts how often something is looked up in it.
class _Read extends MapView<String, dynamic> {
  _Read(super.map);

  int lookedUp = 0;

  @override
  dynamic operator [](Object? key) {
    lookedUp++;
    return super[key];
  }
}

/// A menu that counts how often each kind of it is gone through.
class _Counted extends MenuCatalog {
  _Counted(Map<String, dynamic> json)
    : super(
        revision: 1,
        rows: {
          for (final MapEntry(key: kind, value: list) in (json['catalog'] as Map).cast<String, List<dynamic>>().entries)
            kind: {
              for (final raw in list) (raw as Map)['key'] as String: Map<String, dynamic>.from(raw)..remove('key'),
            },
        },
      );

  final passes = <String, int>{};

  @override
  Iterable<Map<String, dynamic>> all(String kind) {
    passes[kind] = (passes[kind] ?? 0) + 1;
    return super.all(kind);
  }
}
