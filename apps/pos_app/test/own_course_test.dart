import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/coursing.dart';
import 'package:pos_app/customers.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/menu_admin.dart';
import 'package:pos_app/screens/menu_editor.dart';
import 'package:pos_app/screens/order_screen.dart';

import 'goes_with_test.dart' show entriesOf;
import 'hub.dart';
import 'menu_editor_test.dart' show catalogJson, row;
import 'move_lines_test.dart' show header, inCheck;
import 'pick_heading_test.dart' show allMarked, chip, key, lastSent, picked, tap;
import 'tabs_test.dart' show tab;

/// A dish that goes to its own course (the Square comparison, row 1; docs/own-course.md). The menu says
/// which course a category's dishes are served in, and a dish may say its own; a manager sets both in the
/// menu editor. Where the menu says so for any dish, a table's check opens with "Auto" lit in the row of
/// courses, and a dish rung in goes to its own course with nobody picking one. A course tapped, on the bar
/// or by its heading on the check, takes every next dish, as it always did, until Auto is tapped again.
/// Where the menu names no course, nothing on the order screen is different.

const auto = ValueKey('course-auto');

/// The test menu as the hub says it once the menu names courses: the tea is a drink, General Tso's an
/// entree, the wings (for the test's sake) a dessert, the spring roll in a course the location serves no
/// more, and the egg roll in none.
Map<String, dynamic> coursedMenu() {
  final menu = fixture('menu');
  final entries = entriesOf(menu);
  entries['TEA']!['course'] = 'drinks';
  entries['GTC']!['course'] = '2';
  entries['WINGS']!['course'] = '3';
  entries['SPRINGROLL']!['course'] = 'gone';
  return menu;
}

/// The coursing as a hub says it while its menu names courses.
const byDish = Coursing(byDish: true);

Future<Terminal> pumpCheck(
  WidgetTester tester,
  Map<String, dynamic> order, {
  Coursing coursing = byDish,
  Size size = const Size(1100, 800),
}) async {
  final t = await terminal(tester);
  tester.view.physicalSize = size;
  t.hub.menu = coursedMenu();
  t.hub.orders.add(order);
  await tester.pumpWidget(
    MaterialApp(
      home: OrderScreen(
        api: t.api,
        outbox: t.outbox,
        photos: t.photos,
        orderId: order['order_id'] as String,
        coursing: coursing,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

/// A dish rung in from its category, by the keys of the two tiles.
Future<void> ring(WidgetTester tester, String section, String tile) async {
  if (key(tile).evaluate().isEmpty) await tap(tester, key('s:dinner/$section'));
  await tap(tester, key(tile));
}

const eggRoll = 'e:dinner:1:EGGROLL', springRoll = 'e:dinner:2:SPRINGROLL', tea = 'e:dinner:D1:TEA';

/// The courses of the dishes rung in, in the order they were.
List<Object?> courses(Terminal t, String orderId) => [
  for (final op in t.hub.opsFor(orderId))
    if (op['kind'] == 'add_line') (op['data'] as Map)['course'],
];

Map<String, dynamic> aTable() => table('o1', {'L1': line('Pot stickers', course: '1', rank: 1)});

void main() {
  group('what the hub says', () {
    test('the coursing says whether the menu serves dishes in courses of their own', () {
      Map<String, dynamic> said({Object? byDish, bool enabled = true}) => {
        'enabled': enabled,
        'default': '1',
        'courses': standard,
        'by_dish': ?byDish,
      };
      expect(Coursing.fromJson(said(byDish: true)).byDish, isTrue);
      expect(Coursing.fromJson(said(byDish: false)).byDish, isFalse);
      expect(Coursing.fromJson(said()).byDish, isFalse); // a hub from before a dish had a course
      // with coursing off no dish goes to a course, whatever the menu names
      expect(Coursing.fromJson(said(byDish: true, enabled: false)).byDish, isFalse);
      expect(Coursing.defaults.byDish, isFalse);
      // it is the hub's to say, from the menu: a save of the courses does not send it
      expect(Coursing.fromJson(said(byDish: true)).toJson().containsKey('by_dish'), isFalse);
    });

    test('a check opens with the starred course picked, or with none where each dish has its own', () {
      expect((Coursing.defaults.picked, byDish.picked), ('1', null));
      expect(const Coursing(enabled: false, byDish: true).picked, isNull);
    });

    test('a dish goes to the course picked, else to its own, else to the starred one', () {
      expect(byDish.goesTo(picked: '3', own: '2'), '3');
      expect(byDish.goesTo(own: '2'), '2');
      expect(byDish.goesTo(), '1');
      expect(byDish.goesTo(own: 'gone'), '1'); // a course the location serves no more
      expect(Coursing.defaults.goesTo(picked: '1', own: '2'), '1');
      // and to none where the check is not coursed
      expect(Coursing.none.goesTo(picked: '3', own: '2'), isNull);
      expect(const Coursing(enabled: false).goesTo(own: '2'), isNull);
    });

    test('a tile, a dish\'s page and a dish of an earlier order say the course', () {
      final entries = entriesOf(coursedMenu());
      expect(MenuEntry.fromJson(entries['GTC']!).course, '2');
      expect(MenuEntry.fromJson(entries['EGGROLL']!).course, isNull);
      final detail = ItemDetail.fromJson({...fixture('item_gtc'), 'course': '2'});
      expect((detail.course, MenuEntry.fromDetail(detail, entryId: 'dinner:87').course), ('2', '2'));
      expect(ItemDetail.fromJson(fixture('item_gtc')).course, isNull);
      final again = Again.fromJson({
        'order_id': 'p1',
        'lines': [
          {
            'item': 'Egg roll',
            'qty': 1,
            'request': {'variant_id': 'EGGROLL:regular', 'selections': <Object>[]},
            'course': '1',
          },
          {
            'item': 'Hot tea',
            'qty': 1,
            'request': {'variant_id': 'TEA:pot', 'selections': <Object>[]},
          },
        ],
        'missing': <Object>[],
      });
      expect(again.lines.map((l) => l.course), ['1', null]);
    });

    test('the pretend hub says it as the real one does: on while a tile names a listed course', () {
      final hub = Hub();
      expect(hub.coursesDishes, isFalse);
      hub.menu = coursedMenu();
      expect(hub.coursesDishes, isTrue);
      hub.coursing = {...hub.coursing, 'enabled': false};
      expect(hub.coursesDishes, isFalse);
      hub.coursing = {
        'enabled': true,
        'default': 'mains',
        'courses': [
          {'id': 'mains', 'name': 'Mains'},
        ],
      };
      expect(hub.coursesDishes, isFalse); // none of the courses the menu names is listed
    });
  });

  group('on a table\'s check', () {
    testWidgets('Auto leads the courses and is lit: each dish goes to its own course', (tester) async {
      final t = await pumpCheck(tester, aTable());
      expect(find.byKey(auto), findsOneWidget);
      expect(tester.widget<ChoiceChip>(find.byKey(auto)).selected, isTrue);
      // it stands before the first course, as "Table" stands before the first seat
      expect(tester.getTopLeft(find.byKey(auto)).dx, lessThan(tester.getTopLeft(chip('Drinks')).dx));
      expect(tester.getTopLeft(find.byKey(auto)).dy, tester.getTopLeft(chip('Drinks')).dy);
      // no course is picked, on the bar or among the headings of the check
      for (final name in const ['Drinks', 'Appetizers', 'Entrees', 'Dessert']) {
        expect(picked(tester, name), isFalse, reason: name);
      }
      expect(allMarked(tester), isEmpty);

      await ring(tester, 'drinks', tea);
      expect(courses(t, 'o1'), ['drinks']);
      // the tea shows under Drinks, which nobody tapped
      expect(tester.getTopLeft(header('drinks')).dy, lessThan(tester.getTopLeft(inCheck('Hot tea')).dy));
      expect(tester.getTopLeft(inCheck('Hot tea')).dy, lessThan(tester.getTopLeft(header('1')).dy));
      // Auto is still the one lit: the next dish goes to its own as well
      expect(tester.widget<ChoiceChip>(find.byKey(auto)).selected, isTrue);
      expect(allMarked(tester), isEmpty);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('a dish the menu gives no course, or one no longer served, goes to the starred course', (tester) async {
      final t = await pumpCheck(tester, aTable());
      await ring(tester, 'apps', eggRoll); // no course on the menu
      await ring(tester, 'apps', springRoll); // a course the location took off its list
      expect(courses(t, 'o1'), ['1', '1']);

      // and to the one the location starred, whichever that is
      final other = await pumpCheck(
        tester,
        table('o2', {'L1': line('Pot stickers', course: '1', rank: 1)}),
        coursing: const Coursing(defaultCourse: '2', byDish: true),
      );
      await ring(tester, 'apps', eggRoll);
      await ring(tester, 'drinks', tea);
      expect(courses(other, 'o2'), ['2', 'drinks']);
      await stop(tester);
    });

    testWidgets('a dish that asks for its size and choices goes to its own course too', (tester) async {
      final t = await pumpCheck(tester, aTable());
      await tap(tester, key('s:dinner/chefs'));
      await tap(tester, key('e:dinner:87:GTC'));
      await tap(tester, key('req-variant:GTC:pint'));
      // (whatever else the dish asks is answered with the first choice offered)
      for (var asked = 0; asked < 6 && courses(t, 'o1').isEmpty; asked++) {
        final choice = find.byWidgetPredicate((w) => '${w.key}'.startsWith("[<'req-option:")).hitTestable();
        if (choice.evaluate().isEmpty) break;
        await tap(tester, choice.first);
      }
      expect(courses(t, 'o1'), ['2']);
      expect(lastSent(t, 'o1')['item'], contains('General Tso'));
      await stop(tester);
    });

    testWidgets('a dish rung in from its sheet, held for a note or how many, goes to its own course too', (
      tester,
    ) async {
      final t = await pumpCheck(tester, aTable());
      await tap(tester, key('s:dinner/chefs'));
      await tester.longPress(key('e:dinner:87:GTC'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 200)); // the price asked for
      await tester.pumpAndSettle();
      await tap(tester, find.widgetWithText(FilledButton, 'Add'));
      expect(courses(t, 'o1'), ['2']);
      await stop(tester);
    });

    testWidgets('a course tapped takes every next dish, until Auto is tapped again', (tester) async {
      final t = await pumpCheck(tester, aTable());
      await tap(tester, chip('Dessert'));
      expect(t.hub.opsFor('o1'), isEmpty); // picking a course changes nothing on the check
      expect((tester.widget<ChoiceChip>(find.byKey(auto)).selected, picked(tester, 'Dessert')), (false, true));
      expect(allMarked(tester), '3');
      await ring(tester, 'drinks', tea);
      await ring(tester, 'apps', eggRoll);
      expect(courses(t, 'o1'), ['3', '3']); // the tea too: what the hand picked stands over the menu

      await tap(tester, find.byKey(auto));
      expect((tester.widget<ChoiceChip>(find.byKey(auto)).selected, picked(tester, 'Dessert')), (true, false));
      expect(allMarked(tester), isEmpty);
      await ring(tester, 'drinks', tea);
      expect(courses(t, 'o1').last, 'drinks');
      await stop(tester);
    });

    testWidgets('a heading tapped on the check picks its course the same way, and Auto goes dark', (tester) async {
      final t = await pumpCheck(tester, aTable());
      await tap(tester, header('2'));
      expect((tester.widget<ChoiceChip>(find.byKey(auto)).selected, picked(tester, 'Entrees')), (false, true));
      expect(allMarked(tester), '2');
      await ring(tester, 'drinks', tea);
      expect(courses(t, 'o1'), ['2']);
      await stop(tester);
    });

    testWidgets('on a phone Auto is on the Menu tab with the courses', (tester) async {
      final t = await pumpCheck(tester, aTable(), size: const Size(390, 844));
      if (find.byKey(auto).hitTestable().evaluate().isEmpty) await tap(tester, find.text('Menu'));
      expect(tester.widget<ChoiceChip>(find.byKey(auto)).selected, isTrue);
      await ring(tester, 'drinks', tea);
      expect(courses(t, 'o1'), ['drinks']);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('where the menu names no course the check is as it always was', (tester) async {
      // (the tiles of this menu name courses all the same: a terminal that read the coursing before the menu
      // was saved goes by the coursing, and rings as it did)
      final t = await pumpCheck(tester, aTable(), coursing: Coursing.defaults);
      expect(find.byKey(auto), findsNothing);
      expect((picked(tester, 'Appetizers'), allMarked(tester)), (true, '1'));
      await ring(tester, 'drinks', tea);
      expect(courses(t, 'o1'), ['1']);
      await stop(tester);
    });

    testWidgets('with coursing off there is no Auto and no course', (tester) async {
      final t = await pumpCheck(tester, aTable(), coursing: const Coursing(enabled: false, byDish: true));
      expect(find.byKey(auto), findsNothing);
      expect(find.text('Course  '), findsNothing);
      await ring(tester, 'drinks', tea);
      expect(lastSent(t, 'o1').containsKey('course'), isFalse);
      await stop(tester);
    });
  });

  group('opened from the list of checks', () {
    Future<Terminal> pumpList(WidgetTester tester, {required bool courses}) async {
      final t = await terminal(tester);
      if (courses) t.hub.menu = coursedMenu();
      t.hub.orders.add(aTable());
      tester.view
        ..physicalSize = const Size(1100, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpOrdersOn(tester, t);
      return t;
    }

    testWidgets('where the menu names courses the check has Auto with its courses from their first frame', (
      tester,
    ) async {
      final t = await pumpList(tester, courses: true);
      await tester.tap(find.text('Table A1'));
      // frame by frame while the check opens: the courses never stand there without Auto before them, and
      // none of them is lit a moment before Auto is (docs/nothing-shifts.md)
      final seen = <(bool, bool)>{};
      void look() {
        if (find.text('Course  ').evaluate().isEmpty) return;
        final chips = tester.widgetList<ChoiceChip>(find.byKey(auto));
        seen.add((chips.isNotEmpty && chips.single.selected, picked(tester, 'Appetizers')));
      }

      for (var frame = 0; frame < 60; frame++) {
        await tester.pump(const Duration(milliseconds: 20));
        look();
      }
      await tester.pumpAndSettle();
      look();
      expect(seen, {(true, false)});
      await ring(tester, 'drinks', tea);
      expect(courses(t, 'o1'), ['drinks']);
      await stop(tester);
    });

    testWidgets('where it names none, the check opens as it always did', (tester) async {
      final t = await pumpList(tester, courses: false);
      await tester.tap(find.text('Table A1'));
      await tester.pumpAndSettle();
      expect(find.byKey(auto), findsNothing);
      expect(picked(tester, 'Appetizers'), isTrue);
      await ring(tester, 'drinks', tea);
      expect(courses(t, 'o1'), ['1']);
      await stop(tester);
    });
  });

  // The owner, 2026-12-01: "no coursing for to go orders and tab orders. Only for dinning in".
  group('on a check that is not coursed', () {
    testWidgets('a bar tab has no Auto, and its dishes carry no course', (tester) async {
      final t = await pumpCheck(tester, tab('b1', 'Linda'));
      expect(find.byKey(auto), findsNothing);
      expect(find.text('Course  '), findsNothing);
      await ring(tester, 'drinks', tea);
      expect(lastSent(t, 'b1').containsKey('course'), isFalse);
      await stop(tester);
    });

    testWidgets('a to-go order has none either', (tester) async {
      final t = await pumpCheck(tester, {
        'order_id': 'o1',
        'status': 'open',
        'fields': {'order_type': 'takeout', 'order_no': 14, 'customer_name': 'Linda', 'channel': 'phone'},
        'lines': <String, dynamic>{},
        'fired': <String, dynamic>{},
      });
      expect(find.byKey(auto), findsNothing);
      await ring(tester, 'drinks', tea);
      expect(lastSent(t, 'o1').containsKey('course'), isFalse);
      await stop(tester);
    });
  });

  group('in the menu editor', () {
    /// The editor's small menu as a hub that keeps courses sends it: Mains under Food, each with the course
    /// its dishes go to ([food], [mains]), and General Tso's with its own ([dish]).
    Map<String, dynamic> kept({String? food, String? mains, String? dish}) {
      final json = catalogJson();
      final catalog = (json['catalog'] as Map).cast<String, dynamic>();
      final categories = (catalog['category'] as List).cast<Map<String, dynamic>>();
      categories.single
        ..['parent'] = 'food'
        ..['course'] = mains;
      categories.add(
        row('food', {
          'code': 'food',
          'names': {'en': 'Food'},
          'parent': null,
          'station': null,
          'sort': 0,
          'course': food,
        }),
      );
      (catalog['item'] as List).cast<Map<String, dynamic>>().single['course'] = dish;
      return json;
    }

    Future<Terminal> pumpEditor(
      WidgetTester tester, {
      Map<String, dynamic>? menu,
      void Function(Hub hub)? hub,
      bool settle = true,
    }) async {
      final t = await terminal(tester);
      t.hub.adminMenu = menu ?? kept();
      hub?.call(t.hub);
      await tester.binding.setSurfaceSize(const Size(1400, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: MenuEditorScreen(api: t.api, settings: t.settings, token: 'tok-admin'),
        ),
      );
      if (settle) await tester.pumpAndSettle();
      return t;
    }

    /// The box of a course on the page that is open, and what it says: the one of its choices that is picked.
    Finder box(String code) => find.byKey(ValueKey('$code/course'));
    String says(WidgetTester tester, String code) {
      final button = tester.widget<DropdownButton<String?>>(
        find.descendant(of: box(code), matching: find.byType(DropdownButton<String?>)),
      );
      return (button.items!.firstWhere((item) => item.value == button.value).child as Text).data!;
    }

    /// A category's page and a dish's, opened from the list.
    Future<void> open(WidgetTester tester, String kind, String code) =>
        tap(tester, find.byKey(ValueKey('editor-row:$kind:$code')));

    Future<void> pick(WidgetTester tester, String code, String course) async {
      await tap(tester, box(code));
      await tap(tester, find.text(course).last);
    }

    testWidgets('a category names the course its dishes go to, and the save carries it', (tester) async {
      final t = await pumpEditor(tester);
      await open(tester, 'category', 'mains');
      expect(find.text('Its dishes go to course'), findsOneWidget);
      // none is named anywhere yet: its dishes go where a new dish goes, to the starred course
      expect(says(tester, 'mains'), 'The starred course (Appetizers)');
      // the box stands in the line of the station's, in the room that was empty beside it
      final station = find.ancestor(
        of: find.text('Its dishes cook at'),
        matching: find.byType(DropdownButtonFormField<String?>),
      );
      expect(tester.getTopLeft(box('mains')).dy, tester.getTopLeft(station).dy);
      expect(tester.getTopLeft(box('mains')).dx, greaterThan(tester.getTopLeft(station).dx));

      await pick(tester, 'mains', 'Entrees');
      expect(says(tester, 'mains'), 'Entrees');
      await tap(tester, find.text('Save 1'));
      final change = (t.hub.menuSaves.single['changes'] as List).cast<Map<String, dynamic>>().single;
      expect(
        (change['kind'], (change['data'] as Map)['code'], (change['data'] as Map)['course']),
        ('category', 'mains', '2'),
      );
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('a dish goes with its category unless it names its own', (tester) async {
      final t = await pumpEditor(tester, menu: kept(mains: '2'));
      await open(tester, 'item', 'GTC');
      expect(find.text('Course'), findsOneWidget);
      expect(says(tester, 'GTC'), "Category's course (Entrees)");
      // beside its category, in the room that was empty there
      final category = find.ancestor(of: find.text('Category'), matching: find.byType(DropdownButtonFormField<String>));
      expect(tester.getTopLeft(box('GTC')).dy, tester.getTopLeft(category).dy);

      await pick(tester, 'GTC', 'Dessert');
      await tap(tester, find.text('Save 1'));
      final change = (t.hub.menuSaves.single['changes'] as List).cast<Map<String, dynamic>>().single;
      expect((change['kind'], (change['data'] as Map)['course']), ('item', '3'));

      // and back to its category's
      await open(tester, 'item', 'GTC');
      await pick(tester, 'GTC', "Category's course (Entrees)");
      await tap(tester, find.text('Save 1'));
      expect(((t.hub.menuSaves.last['changes'] as List).single as Map)['data']['course'], isNull);
      await stop(tester);
    });

    testWidgets('a category under another goes with the one above it', (tester) async {
      await pumpEditor(tester, menu: kept(food: '3'));
      await open(tester, 'category', 'mains');
      expect(says(tester, 'mains'), 'As the category above (Dessert)');
      await open(tester, 'item', 'GTC');
      expect(says(tester, 'GTC'), "Category's course (Dessert)"); // from Food, through Mains
      await open(tester, 'category', 'food');
      expect(says(tester, 'food'), 'Dessert');
      await stop(tester);
    });

    testWidgets('the courses offered are the ones the location named, with its star', (tester) async {
      await pumpEditor(
        tester,
        hub: (hub) => hub.coursing = {
          'enabled': true,
          'default': 'mains',
          'courses': [
            {'id': 'soup', 'name': 'Soup'},
            {'id': 'mains', 'name': 'Main dishes'},
          ],
        },
      );
      await open(tester, 'category', 'mains');
      expect(says(tester, 'mains'), 'The starred course (Main dishes)');
      await tap(tester, box('mains'));
      expect(find.text('Soup'), findsOneWidget);
      expect(find.text('Entrees'), findsNothing);
      await stop(tester);
    });

    testWidgets('a course the location took off its list is said so, and can be changed', (tester) async {
      final t = await pumpEditor(tester, menu: kept(mains: 'gone'));
      await open(tester, 'category', 'mains');
      expect(says(tester, 'mains'), 'A course no longer served');
      expect(tester.takeException(), isNull);
      // its dish goes where a dish with no course goes
      await open(tester, 'item', 'GTC');
      expect(says(tester, 'GTC'), 'The starred course (Appetizers)');
      await open(tester, 'category', 'mains');
      await pick(tester, 'mains', 'Entrees');
      await tap(tester, find.text('Save 1'));
      expect(((t.hub.menuSaves.single['changes'] as List).single as Map)['data']['course'], '2');
      await stop(tester);
    });

    testWidgets('no course is offered where the location serves in none, or the hub keeps none', (tester) async {
      // coursing is off
      await pumpEditor(tester, hub: (hub) => hub.coursing = {...hub.coursing, 'enabled': false});
      await open(tester, 'category', 'mains');
      expect(find.text('Its dishes cook at'), findsOneWidget);
      expect(box('mains'), findsNothing);
      expect(find.text('Its dishes go to course'), findsNothing);
      await open(tester, 'item', 'GTC');
      expect(box('GTC'), findsNothing);
      expect(find.text('Course'), findsNothing);

      // a hub from before a dish had a course: its rows name none, and it would refuse one sent
      final catalog = MenuCatalog.fromJson(catalogJson());
      expect((catalog.keepsCourses, MenuCatalog.fromJson(kept()).keepsCourses), (false, true));
      await tester.pumpWidget(const SizedBox());
      await pumpEditor(tester, menu: catalogJson());
      await open(tester, 'category', 'mains');
      expect(box('mains'), findsNothing);
      await open(tester, 'item', 'GTC');
      expect(box('GTC'), findsNothing);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('the courses are read before the menu shows: the box never comes to a page that is open', (
      tester,
    ) async {
      // the hub is slow to say its courses: the editor waits with its reading mark, and shows no menu yet
      final held = Completer<void>();
      final t = await pumpEditor(tester, hub: (hub) => hub.coursingHeld = held, settle: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(t.hub.adminMenuAsks, 1);
      expect(find.byKey(const ValueKey('editor-row:category:mains')), findsNothing);
      held.complete();
      await tester.pumpAndSettle();
      await open(tester, 'category', 'mains');
      expect(box('mains'), findsOneWidget);
      await stop(tester);
    });

    test('a category\'s course is its own, else that of the nearest category above', () {
      final catalog = MenuCatalog.fromJson(kept(food: '3'));
      expect((catalog.courseOf('mains'), catalog.courseOf('food'), catalog.courseOf('nowhere')), ('3', '3', null));
      catalog.get('category', 'mains')!['course'] = '2';
      expect((catalog.courseOf('mains'), catalog.courseOf('food')), ('2', '3'));
    });
  });
}
