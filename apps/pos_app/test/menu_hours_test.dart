import 'dart:ui' show Tristate;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/clock.dart' show hoursTo24;
import 'package:pos_app/menu_admin.dart';
import 'package:pos_app/menu_hours.dart';

import 'costs_page_test.dart' show CostsHub, costsCatalog, key, pumpCosts, said;
import 'menu_editor_test.dart' show row;

/// The hours of the menus and a dish's own price on one of them, typed in the menu editor (docs/menus.md).
/// The hub goes by both as it did; these tests are about what the editor shows of them, what it writes back
/// and that nothing moves while a day or a price is picked.

/// Lunch as a hub starts with it: Monday to Saturday, 11 to 3.
Map<String, dynamic> lunchHours() => {
  'weekly': [
    {
      'days': [1, 2, 3, 4, 5, 6],
      'from': '11:00',
      'to': '15:00',
    },
  ],
};

/// Food and Drinks, always open, and Lunch at [hours]. General Tso's (three sizes) is on Food and Lunch, its
/// pint at 9.95 there; the egg roll (one size) on Food and Drinks; the wings on Lunch alone, at their own
/// prices; the lobster, whose price is typed when it is rung, on Food and Lunch.
void Function(Map<String, dynamic>) threeMenus({
  Map<String, dynamic>? hours,
  bool drinksOff = false,
  List<String>? offered,
}) => (catalog) {
  catalog['menu'] = [
    row('dinner', {
      'code': 'dinner',
      'names': {'en': 'Food'},
      'channels': ['pos'],
      'schedule': <String, dynamic>{},
    }),
    row('lunch', {
      'code': 'lunch',
      'names': {'en': 'Lunch'},
      'channels': ['pos'],
      'priority': 10,
      'schedule': hours ?? lunchHours(),
    }),
    row('drinks', {
      'code': 'drinks',
      'names': {'en': 'Drinks'},
      'channels': ['pos'],
      'priority': -10,
      if (drinksOff) 'active': false,
    }),
  ];
  Map<String, dynamic> section(String id, String name) => row(id, {
    'id': id,
    'menu': id.split('/').first,
    'names': {'en': name},
    'sort': 0,
  });
  catalog['section'] = [
    section('dinner/all', 'All'),
    section('lunch/specials', 'Specials'),
    section('drinks/bar', 'Bar bites'),
  ];
  Map<String, dynamic> entry(String menu, String at, String item, {Map<String, String> own = const {}}) =>
      row('$menu:$item', {
        'id': '$menu:$item',
        'menu': menu,
        'section': '$menu/$at',
        'item': item,
        'number': null,
        'variants': menu == 'lunch' && item == 'GTC' ? offered : null,
        'price_overrides': <String, dynamic>{...own},
        'visible': true,
      });
  catalog['entry'] = [
    entry('dinner', 'all', 'GTC'),
    entry('lunch', 'specials', 'GTC', own: {'GTC:pint': '9.95'}),
    entry('dinner', 'all', 'EGGROLL'),
    entry('drinks', 'bar', 'EGGROLL'),
    entry('lunch', 'specials', 'WINGS'),
    entry('dinner', 'all', 'LOBSTER'),
    entry('lunch', 'specials', 'LOBSTER'),
  ];
};

/// The menu the page is drawn with: Lunch in the week, an hour later on a Saturday and two on a Sunday.
Map<String, dynamic> lunchByTheDay() {
  final json = costsCatalog();
  final hours = {
    'weekly': [
      opening([1, 2, 3, 4, 5], '11:00', '15:00'),
      opening([6], '12:00', '16:00'),
      opening([7], '13:00', '17:00'),
    ],
  };
  threeMenus(hours: hours)((json['catalog'] as Map).cast<String, dynamic>());
  return json;
}

MenuCatalog menuOf({Map<String, dynamic>? hours, bool drinksOff = false, List<String>? offered}) {
  final json = costsCatalog();
  threeMenus(hours: hours, drinksOff: drinksOff, offered: offered)((json['catalog'] as Map).cast<String, dynamic>());
  return MenuCatalog.fromJson(json);
}

Map<String, dynamic> opening(List<int>? days, String from, String to) => {'days': ?days, 'from': from, 'to': to};

/// The editor on [hub] with the page of the menus open.
Future<void> pumpMenus(
  WidgetTester tester,
  CostsHub hub, {
  Size size = const Size(1400, 1000),
  bool dark = false,
  double scale = 1,
}) async {
  await pumpCosts(tester, hub, size: size, page: false, dark: dark, scale: scale);
  await tester.tap(key('menus-tile'));
  await tester.pumpAndSettle();
}

/// The editor on [hub] with the page of the dish [item] open.
Future<void> pumpDish(
  WidgetTester tester,
  CostsHub hub,
  String item, {
  Size size = const Size(1400, 1600),
  bool dark = false,
  double scale = 1,
}) async {
  await pumpCosts(tester, hub, size: size, page: false, dark: dark, scale: scale);
  final dish = key('editor-row:item:$item');
  if (dish.evaluate().isEmpty) await tester.scrollUntilVisible(dish, 120, scrollable: find.byType(Scrollable).last);
  await tester.ensureVisible(dish);
  await tester.pumpAndSettle();
  await tester.tap(dish);
  await tester.pumpAndSettle();
}

Future<void> tapOn(WidgetTester tester, String name) async {
  await tester.ensureVisible(key(name));
  await tester.pumpAndSettle();
  await tester.tap(key(name));
  await tester.pumpAndSettle();
}

/// Picks a time behind a button, typed on the device's clock.
Future<void> pickTime(WidgetTester tester, String button, String hour, String minute, String half) async {
  await tapOn(tester, button);
  await tester.tap(find.byTooltip('Switch to text input mode'));
  await tester.pumpAndSettle();
  final fields = find.descendant(of: find.byType(Dialog).last, matching: find.byType(TextField));
  await tester.enterText(fields.at(0), hour);
  await tester.enterText(fields.at(1), minute);
  await tester.tap(find.text(half));
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

/// Saves what is changed, [count] definitions of the menu, and gives what the hub was sent.
Future<List<Map<String, dynamic>>> save(WidgetTester tester, CostsHub hub, int count) async {
  await tester.tap(find.text('Save $count'));
  await tester.pumpAndSettle();
  return (hub.sent.last['changes'] as List).cast<Map<String, dynamic>>();
}

String words(WidgetTester tester, String name) =>
    tester.widget<Text>(find.descendant(of: key(name), matching: find.bySubtype<Text>())).data!;

Color? inkOf(WidgetTester tester, String name) => tester
    .renderObject<RenderParagraph>(find.descendant(of: key(name), matching: find.byType(RichText)))
    .text
    .style
    ?.color;

bool lit(WidgetTester tester, String name) =>
    tester.widget<RawChip>(find.descendant(of: key(name), matching: find.byType(RawChip))).selected;

TextField box(WidgetTester tester, String name) =>
    tester.widget<TextField>(find.descendant(of: key(name), matching: find.byType(TextField)));

void main() {
  group('the hours and their words', () {
    test('times are read as the hub writes them and sent as it reads them', () {
      expect([opensAt(opening(null, '11:00', '15:00')), closesAt(opening(null, '11:00', '15:00'))], [660, 900]);
      expect([opensAt(opening(null, '11:30:00', '15:00')), opensAt(opening(null, '00:00', '01:00'))], [690, 0]);
      expect([timeSent(0), timeSent(545), timeSent(660), timeSent(1439)], ['00:00', '09:05', '11:00', '23:59']);
      // the end of the day is its last second: "00:00" would be its start, and all day would open nothing
      expect(timeSent(midnight), '23:59:59.999999');
      for (final from in ['00:00', '17:00']) {
        expect(closesAt(opening(null, from, timeSent(midnight))), midnight);
      }
      expect(closesAt(opening(null, '17:00', '23:59')), 1439);
      // hours typed on the hub that end at "00:00" run until midnight, unless they started then too
      expect(closesAt(opening(null, '22:00', '00:00')), midnight);
      expect(closesAt(opening(null, '00:00', '00:00')), 0);
    });

    test('a time in a sentence', () {
      expect(
        [
          for (final at in [0, 30, 540, 720, 750, 870, 1439, midnight]) menuHour(at),
        ],
        ['midnight', '12:30 AM', '9 AM', '12 PM', '12:30 PM', '2:30 PM', '11:59 PM', 'midnight'],
      );
    });

    // (docs/one-look.md, "One clock, one way to write a day")
    test('a device that writes its hours to 24 writes these so too', () {
      final was = hoursTo24;
      hoursTo24 = () => true;
      addTearDown(() => hoursTo24 = was);
      expect(menusLine(menuOf()), 'Lunch: Mon to Sat, 11:00 to 15:00. Food and Drinks: always.');
      expect(
        openingSays(opening([5], '22:00', '02:30')),
        'Ends before it starts, so open twice: midnight to 02:30 and 22:00 to midnight.',
      );
    });

    test('the days, three or more in a row by their first and last', () {
      expect(daysWords({1, 2, 3, 4, 5, 6}), 'Mon to Sat');
      expect(daysWords({7, 6, 5}), 'Fri to Sun'); // in whatever order they were tapped
      expect(daysWords({6, 7}), 'Sat and Sun');
      expect(daysWords({1, 3, 5}), 'Mon, Wed and Fri');
      expect(daysWords({1, 2, 3, 5}), 'Mon, Tue, Wed and Fri');
      expect(daysWords({4}), 'Thu');
      expect(daysWords({1, 2, 3, 4, 5, 6, 7}), 'every day');
      expect(daysWords({}), 'no day');
    });

    test('an opening time that names no days holds on all of them, and one with none picked on none', () {
      expect(daysOf(opening(null, '11:00', '15:00')), {1, 2, 3, 4, 5, 6, 7});
      expect(daysOf(opening([], '11:00', '15:00')), isEmpty);
      expect(daysOf(opening([6, 7], '11:00', '15:00')), {6, 7});
    });

    // (the hub's side of these is backend/tests/menu/test_hours_typed.py)
    test('what the page says of an opening time is what the hub does by it', () {
      final end = timeSent(midnight);
      String says(List<int>? days, String from, String to) => openingSays(opening(days, from, to));
      expect(says([1, 2, 3, 4, 5], '11:00', '15:00'), 'On the order screen Mon to Fri, 11 AM to 3 PM.');
      expect(says([1, 2, 3, 4, 5], '11:30', '14:30'), 'On the order screen Mon to Fri, 11:30 AM to 2:30 PM.');
      expect(says(null, '17:00', end), 'On the order screen every day, 5 PM to midnight.');
      expect(says([7], '00:00', end), 'On the order screen Sun, all day.');
      expect(says([], '11:00', '15:00'), 'Pick a day: with none, these hours open nothing.');
      expect(says([5], '11:00', '11:00'), 'Starts and ends at the same time, so these hours open nothing.');
      expect(says([5], '00:00', '00:00'), 'Starts and ends at the same time, so these hours open nothing.');
      expect(
        says([5], '22:00', '02:00'),
        'Ends before it starts, so open twice: midnight to 2 AM and 10 PM to midnight.',
      );
    });

    test('the row of the menus says those with hours first, each with them', () {
      expect(menusLine(menuOf()), 'Lunch: Mon to Sat, 11 AM to 3 PM. Food and Drinks: always.');
      expect(menusLine(menuOf(hours: {})), 'Lunch, Food and Drinks: always.');
      final twice = {
        'weekly': [
          opening([1, 2], '11:00', '15:00'),
          opening([6, 7], '12:00', '16:00'),
        ],
      };
      expect(
        menusLine(menuOf(hours: twice)),
        'Lunch: Mon and Tue, 11 AM to 3 PM; Sat and Sun, 12 PM to 4 PM. Food and Drinks: always.',
      );
      // hours that open nothing are not said as if they did
      final never = {
        'weekly': [opening([], '11:00', '15:00')],
      };
      expect(menusLine(menuOf(hours: never)), 'Lunch: never. Food and Drinks: always.');
      final one = {
        'weekly': [
          opening([], '11:00', '15:00'),
          opening([7], '12:00', '12:00'),
          opening([6], '12:00', '16:00'),
        ],
      };
      expect(menusLine(menuOf(hours: one)), 'Lunch: Sat, 12 PM to 4 PM. Food and Drinks: always.');
      // a menu turned off on the hub is no tab at any hour, and nothing is said of it
      expect(menusLine(menuOf(drinksOff: true)), 'Lunch: Mon to Sat, 11 AM to 3 PM. Food: always.');
      expect([for (final menu in tabs(menuOf(drinksOff: true))) menu['code']], ['lunch', 'dinner']);
    });

    test('opening times change one at a time, and what else the schedule says stays', () {
      final catalog = menuOf(hours: {'from': '2026-11-21', 'to': '2026-12-31', ...lunchHours()});
      final lunch = catalog.get('menu', 'lunch')!;
      expect(catalog.changes(), isEmpty);
      setOpenings(lunch, [...openings(lunch), newOpening()]);
      changeOpening(lunch, 1, {
        'days': [7],
      });
      expect(openings(lunch), [
        opening([1, 2, 3, 4, 5, 6], '11:00', '15:00'),
        opening([7], '11:00', '15:00'),
      ]);
      setOpenings(lunch, []);
      expect(lunch['schedule'], {'from': '2026-11-21', 'to': '2026-12-31'});
      expect(hasHours(lunch), isFalse);
      setOpenings(lunch, openings(catalog.saved('menu', 'lunch')!));
      expect(catalog.changes(), isEmpty); // back as it was: nothing to save
    });

    test('new hours start on the days that have none yet, or on every day', () {
      List<Object?> days(List<Map<String, dynamic>> others) => newOpening(others)['days'] as List;
      final everyDay = [1, 2, 3, 4, 5, 6, 7];
      expect(newOpening(), opening(everyDay, '11:00', '15:00'));
      expect(
        days([
          opening([1, 2, 3, 4, 5], '11:00', '15:00'),
        ]),
        [6, 7],
      );
      expect(
        days([
          opening([1, 2, 3], '11:00', '15:00'),
          opening([5], '12:00', '15:00'),
        ]),
        [4, 6, 7],
      );
      expect(days([opening(null, '11:00', '15:00')]), everyDay);
    });

    test('the first and the last day of a menu are said', () {
      String? dates(Map<String, dynamic> schedule) => datesWords({'schedule': schedule});
      expect(dates({}), isNull);
      expect(dates(lunchHours()), isNull);
      expect(dates({'from': '', 'to': null}), isNull);
      expect(dates({'from': '2026-11-21'}), 'Only from Nov 21, 2026: that is set on the hub.');
      expect(dates({'to': '2026-12-31'}), 'Only until Dec 31, 2026: that is set on the hub.');
      expect(
        dates({'from': '2026-11-21', 'to': '2027-01-05'}),
        'Only from Nov 21, 2026 until Jan 5, 2027: that is set on the hub.',
      );
      expect(dates({'to': 'the new year'}), 'Only until the new year: that is set on the hub.');
    });
  });

  group('a price of its own on a menu', () {
    List<Object?> boxes(MenuCatalog catalog, String entry) => [
      for (final size in ownPriceSizes(catalog, catalog.get('entry', entry)!)) size['id'],
    ];

    test('a dish has one usual menu, and a box for each size it offers on any other', () {
      final catalog = menuOf();
      expect(usualMenu(catalog, 'GTC'), 'dinner'); // Lunch comes first among the tabs, but has hours
      expect(boxes(catalog, 'dinner:GTC'), isEmpty);
      expect(boxes(catalog, 'lunch:GTC'), ['GTC:lunch', 'GTC:pint', 'GTC:quart']);
      expect(usualMenu(catalog, 'EGGROLL'), 'dinner');
      expect(boxes(catalog, 'drinks:EGGROLL'), ['EGGROLL:regular']);
      // on one menu alone, at whatever hours: its sizes' own prices are the prices there
      expect(usualMenu(catalog, 'WINGS'), 'lunch');
      expect(boxes(catalog, 'lunch:WINGS'), isEmpty);
      expect(boxes(menuOf(offered: ['GTC:lunch', 'GTC:pint']), 'lunch:GTC'), ['GTC:lunch', 'GTC:pint']);
    });

    test('a price the spreadsheet gave on the usual menu keeps its box, also once it is taken off', () {
      final json = costsCatalog();
      final definitions = (json['catalog'] as Map).cast<String, dynamic>();
      threeMenus()(definitions);
      ((definitions['entry'] as List).first as Map)['price_overrides'] = {'GTC:quart': '26.95'};
      final catalog = MenuCatalog.fromJson(json);
      expect(boxes(catalog, 'dinner:GTC'), ['GTC:quart']);
      setOwnPrice(catalog.get('entry', 'dinner:GTC')!, 'GTC:quart', null);
      expect(boxes(catalog, 'dinner:GTC'), ['GTC:quart']);
    });

    test('no price of its own leaves no trace of one: the hub reads no empty price', () {
      final catalog = menuOf();
      final entry = catalog.get('entry', 'lunch:GTC')!;
      setOwnPrice(entry, 'GTC:quart', '18.95');
      expect(entry['price_overrides'], {'GTC:pint': '9.95', 'GTC:quart': '18.95'});
      setOwnPrice(entry, 'GTC:quart', null);
      expect(catalog.changes(), isEmpty);
      setOwnPrice(entry, 'GTC:pint', null);
      expect(entry['price_overrides'], isEmpty);
    });
  });

  group('the page of the menus', () {
    CostsHub hubOf({Map<String, dynamic>? hours, bool drinksOff = false}) =>
        CostsHub()..also = threeMenus(hours: hours, drinksOff: drinksOff);

    testWidgets('its row says the hours, stands ahead of the dishes and gives way to a search', (tester) async {
      await pumpCosts(tester, hubOf(), page: false);
      expect(said(tester, 'menus-tile-line'), 'Lunch: Mon to Sat, 11 AM to 3 PM. Food and Drinks: always.');
      expect(
        tester.getRect(key('menus-tile')).bottom,
        lessThanOrEqualTo(tester.getRect(key('editor-row:category:apps')).top),
      );
      await tester.enterText(key('editor-find'), 'wings');
      await tester.pumpAndSettle();
      expect(key('menus-tile'), findsNothing);
    });

    testWidgets('each menu says when it is there, in the order of the tabs', (tester) async {
      await pumpMenus(tester, hubOf());
      final tops = [
        for (final menu in ['lunch', 'dinner', 'drinks']) tester.getRect(key('part:menu:$menu')).top,
      ];
      expect(tops, [...tops]..sort());
      for (final menu in ['dinner', 'drinks']) {
        expect((lit(tester, 'menu-hours:$menu:always'), lit(tester, 'menu-hours:$menu:set')), (true, false));
        expect(said(tester, 'menu-says:$menu'), 'On the order screen all the time.');
        expect(key('menu-from:$menu:0'), findsNothing);
      }
      expect((lit(tester, 'menu-hours:lunch:always'), lit(tester, 'menu-hours:lunch:set')), (false, true));
      expect([for (final day in menuDays.keys) lit(tester, 'menu-day:lunch:0:$day')], [...List.filled(6, true), false]);
      expect(words(tester, 'menu-from:lunch:0'), 'From 11 AM');
      expect(words(tester, 'menu-until:lunch:0'), 'Until 3 PM');
      expect(words(tester, 'menu-says:lunch:0'), 'On the order screen Mon to Sat, 11 AM to 3 PM.');
      expect(key('menu-hours-remove:lunch:0'), findsNothing); // the only hours go by "Always"
      // a picked button is highlighted, and none has a tick
      expect(find.byIcon(Icons.check), findsNothing);
      expect(tester.widgetList<RawChip>(find.byType(RawChip)).every((chip) => chip.showCheckmark == false), isTrue);
      expect(find.text('Save'), findsNothing);
    });

    testWidgets('a day and a time are picked, shown, and sent only with Save', (tester) async {
      final hub = hubOf();
      await pumpMenus(tester, hub);
      await tapOn(tester, 'menu-day:lunch:0:6');
      await tapOn(tester, 'menu-day:lunch:0:7');
      expect(words(tester, 'menu-says:lunch:0'), 'On the order screen Mon, Tue, Wed, Thu, Fri and Sun, 11 AM to 3 PM.');
      await tapOn(tester, 'menu-day:lunch:0:7');
      await tapOn(tester, 'menu-day:lunch:0:1');
      await tapOn(tester, 'menu-day:lunch:0:1'); // off and on again: the days are sent in the week's order
      await pickTime(tester, 'menu-from:lunch:0', '11', '30', 'AM');
      await pickTime(tester, 'menu-until:lunch:0', '2', '30', 'PM');
      expect(words(tester, 'menu-from:lunch:0'), 'From 11:30 AM');
      expect(words(tester, 'menu-until:lunch:0'), 'Until 2:30 PM');
      expect(words(tester, 'menu-says:lunch:0'), 'On the order screen Mon to Fri, 11:30 AM to 2:30 PM.');
      expect(said(tester, 'menus-tile-line'), 'Lunch: Mon to Fri, 11:30 AM to 2:30 PM. Food and Drinks: always.');
      expect(hub.sent, isEmpty);

      final changes = await save(tester, hub, 1);
      expect([for (final c in changes) (c['kind'], c['op'], c['data']['code'])], [('menu', 'put', 'lunch')]);
      expect(changes.single['data']['schedule'], {
        'weekly': [
          opening([1, 2, 3, 4, 5], '11:30', '14:30'),
        ],
      });
      expect(changes.single['data']['priority'], 10); // the rest of the menu goes back as it came
      expect(key('part:menu:lunch'), findsOneWidget); // and the page is still open after it
    });

    testWidgets('midnight ends a day and starts one', (tester) async {
      final hub = hubOf();
      await pumpMenus(tester, hub);
      await pickTime(tester, 'menu-until:lunch:0', '12', '00', 'AM');
      expect(words(tester, 'menu-says:lunch:0'), 'On the order screen Mon to Sat, 11 AM to midnight.');
      await pickTime(tester, 'menu-from:lunch:0', '12', '00', 'AM');
      expect(words(tester, 'menu-says:lunch:0'), 'On the order screen Mon to Sat, all day.');
      final changes = await save(tester, hub, 1);
      expect(changes.single['data']['schedule']['weekly'], [
        opening([1, 2, 3, 4, 5, 6], '00:00', '23:59:59.999999'),
      ]);
    });

    testWidgets('the clock opens at the time there is, says whose it is, and left alone it changes nothing', (
      tester,
    ) async {
      final hub = hubOf();
      await pumpMenus(tester, hub);
      for (final (button, help, at) in [
        ('menu-from:lunch:0', 'Lunch opens at', const TimeOfDay(hour: 11, minute: 0)),
        ('menu-until:lunch:0', 'Lunch closes at', const TimeOfDay(hour: 15, minute: 0)),
      ]) {
        await tapOn(tester, button);
        final clock = tester.widget<TimePickerDialog>(find.byType(TimePickerDialog));
        expect((clock.helpText, clock.initialTime), (help, at));
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      }
      expect(words(tester, 'menu-says:lunch:0'), 'On the order screen Mon to Sat, 11 AM to 3 PM.');
      expect(find.text('Save 1'), findsNothing);
    });

    testWidgets('Always and back again leaves the hours the menu had', (tester) async {
      final hub = hubOf();
      await pumpMenus(tester, hub);
      await tapOn(tester, 'menu-day:lunch:0:1');
      await tapOn(tester, 'menu-hours:lunch:always');
      expect(said(tester, 'menu-says:lunch'), 'On the order screen all the time.');
      expect(key('menu-from:lunch:0'), findsNothing);
      expect(key('menu-hours-add:lunch'), findsNothing);
      expect(find.text('Save 1'), findsOneWidget);
      await tapOn(tester, 'menu-hours:lunch:set');
      expect(words(tester, 'menu-says:lunch:0'), 'On the order screen Mon to Sat, 11 AM to 3 PM.');
      expect(find.text('Save 1'), findsNothing);
      await tapOn(tester, 'menu-hours:lunch:always');
      expect((await save(tester, hub, 1)).single['data']['schedule'], isEmpty);
    });

    testWidgets('a menu that had no hours starts with lunch, every day', (tester) async {
      final hub = hubOf();
      await pumpMenus(tester, hub);
      await tapOn(tester, 'menu-hours:drinks:set');
      expect(words(tester, 'menu-says:drinks:0'), 'On the order screen every day, 11 AM to 3 PM.');
      await tapOn(tester, 'menu-hours:drinks:set'); // picked already: nothing starts over
      await pickTime(tester, 'menu-from:drinks:0', '5', '00', 'PM');
      await pickTime(tester, 'menu-until:drinks:0', '10', '00', 'PM');
      await tapOn(tester, 'menu-hours:drinks:set');
      final changes = await save(tester, hub, 1);
      expect(changes.single['data']['code'], 'drinks');
      expect(changes.single['data']['schedule'], {
        'weekly': [
          opening([1, 2, 3, 4, 5, 6, 7], '17:00', '22:00'),
        ],
      });
    });

    testWidgets('other hours for other days are added beside the first, and taken away', (tester) async {
      final hub = hubOf();
      await pumpMenus(tester, hub);
      await tapOn(tester, 'menu-hours-add:lunch');
      expect(words(tester, 'menu-says:lunch:1'), 'On the order screen Sun, 11 AM to 3 PM.'); // the day left
      await pickTime(tester, 'menu-from:lunch:1', '12', '00', 'PM');
      expect(words(tester, 'menu-says:lunch:0'), 'On the order screen Mon to Sat, 11 AM to 3 PM.');
      expect(words(tester, 'menu-says:lunch:1'), 'On the order screen Sun, 12 PM to 3 PM.');
      expect(
        said(tester, 'menus-tile-line'),
        'Lunch: Mon to Sat, 11 AM to 3 PM; Sun, 12 PM to 3 PM. Food and Drinks: always.',
      );
      final both = await save(tester, hub, 1);
      expect(both.single['data']['schedule']['weekly'], [
        opening([1, 2, 3, 4, 5, 6], '11:00', '15:00'),
        opening([7], '12:00', '15:00'),
      ]);
    });

    for (final (gone, left, says) in [
      (0, opening([6, 7], '12:00', '16:00'), 'On the order screen Sat and Sun, 12 PM to 4 PM.'),
      (1, opening([1, 2], '11:00', '15:00'), 'On the order screen Mon and Tue, 11 AM to 3 PM.'),
    ]) {
      testWidgets('of two hours number ${gone + 1} can go, and the other stays as it is', (tester) async {
        final hub = hubOf(
          hours: {
            'weekly': [
              opening([1, 2], '11:00', '15:00'),
              opening([6, 7], '12:00', '16:00'),
            ],
          },
        );
        await pumpMenus(tester, hub);
        await tapOn(tester, 'menu-hours-remove:lunch:$gone');
        expect(words(tester, 'menu-says:lunch:0'), says);
        expect(key('menu-says:lunch:1'), findsNothing);
        expect(key('menu-hours-remove:lunch:0'), findsNothing);
        expect((await save(tester, hub, 1)).single['data']['schedule'], {
          'weekly': [left],
        });
      });
    }

    for (final (size, scale) in [
      (const Size(1400, 1000), 1.0),
      (const Size(700, 1000), 1.0),
      (const Size(360, 740), 1.0),
      (const Size(360, 740), 1.3),
    ]) {
      testWidgets('no day and no time picked moves a thing under it, at ${size.width.toInt()} times $scale', (
        tester,
      ) async {
        await pumpMenus(tester, hubOf(), size: size, scale: scale);
        await tester.ensureVisible(key('part:menu:lunch')); // the whole card, from its top
        await tester.pumpAndSettle();
        final add = tester.getRect(key('menu-hours-add:lunch'));
        final line = tester.getRect(key('menu-says:lunch:0'));
        // (a time is picked in a dialog, over the page as it stands: nothing scrolls it to its button)
        Future<void> until(String hour, String minute) async {
          await tester.tap(key('menu-until:lunch:0'));
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Switch to text input mode'));
          await tester.pumpAndSettle();
          final fields = find.descendant(of: find.byType(Dialog).last, matching: find.byType(TextField));
          await tester.enterText(fields.at(0), hour);
          await tester.enterText(fields.at(1), minute);
          await tester.tap(find.text('AM'));
          await tester.tap(find.text('OK'));
        }

        Future<void> stays(String after) async {
          await tester.pumpAndSettle();
          expect(tester.getRect(key('menu-hours-add:lunch')), add, reason: after);
          expect(tester.getRect(key('menu-says:lunch:0')), line, reason: after);
          final drawn = tester.renderObject<RenderParagraph>(
            find.descendant(of: key('menu-says:lunch:0'), matching: find.byType(RichText)),
          );
          expect(drawn.didExceedMaxLines, isFalse);
          expect(drawn.size.height, lessThanOrEqualTo(line.height + 0.01), reason: after);
        }

        final error = Theme.of(tester.element(key('menu-says:lunch:0'))).colorScheme.error;
        expect(inkOf(tester, 'menu-says:lunch:0'), isNot(error));
        for (final day in [7, 3, 6, 1, 2, 4, 5, 7]) {
          await tester.tap(key('menu-day:lunch:0:$day'));
          await stays('day $day');
        }
        expect(words(tester, 'menu-says:lunch:0'), 'Pick a day: with none, these hours open nothing.');
        expect(inkOf(tester, 'menu-says:lunch:0'), error);
        await tester.tap(key('menu-day:lunch:0:5'));
        await stays('Friday');
        expect(inkOf(tester, 'menu-says:lunch:0'), isNot(error));
        await until('10', '45');
        await stays('an end before the start');
        expect(
          words(tester, 'menu-says:lunch:0'),
          'Ends before it starts, so open twice: midnight to 10:45 AM and 11 AM to midnight.',
        );
        expect(inkOf(tester, 'menu-says:lunch:0'), error);
        await until('11', '00');
        await stays('an end at the start');
        expect(inkOf(tester, 'menu-says:lunch:0'), error);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a menu that is off is not listed, and the first and last day of one are said', (tester) async {
      await pumpMenus(tester, hubOf(drinksOff: true, hours: {'to': '2026-12-31', ...lunchHours()}));
      expect(key('part:menu:drinks'), findsNothing);
      expect(said(tester, 'menu-dates:lunch'), 'Only until Dec 31, 2026: that is set on the hub.');
      expect(key('menu-dates:dinner'), findsNothing);
    });

    testWidgets('its row is lit while it is open and marked while it is changed', (tester) async {
      final hub = hubOf();
      await pumpMenus(tester, hub);
      final scheme = Theme.of(tester.element(key('menus-tile'))).colorScheme;
      Card card() => tester.widget<Card>(find.descendant(of: key('menus-tile'), matching: find.byType(Card)));
      expect(card().color, scheme.secondaryContainer);
      final mark = find.descendant(of: key('menus-tile'), matching: find.byIcon(Icons.edit));
      expect(mark, findsNothing);
      await tapOn(tester, 'menu-day:lunch:0:7');
      expect(mark, findsOneWidget);
      // saved, it says the same and the mark is gone
      final line = said(tester, 'menus-tile-line');
      final saved = {
        'weekly': [
          opening([1, 2, 3, 4, 5, 6, 7], '11:00', '15:00'),
        ],
      };
      hub.also = threeMenus(hours: saved);
      expect((await save(tester, hub, 1)).single['data']['schedule'], saved);
      expect((said(tester, 'menus-tile-line'), mark.evaluate().length), (line, 0));
    });

    testWidgets('a screen reader hears which day is picked', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpMenus(tester, hubOf());
      final flags = tester.getSemantics(find.text('Sun')).flagsCollection;
      expect(flags.isSelected, isNot(Tristate.isTrue));
      expect(tester.getSemantics(find.text('Sat')).flagsCollection.isSelected, Tristate.isTrue);
      handle.dispose();
    });
  });

  group("a dish's own price on a menu, on its page", () {
    CostsHub hubOf({List<String>? offered}) => CostsHub()..also = threeMenus(offered: offered);
    const pint = 'money/lunch:GTC/GTC:pint/own';
    const quart = 'money/lunch:GTC/GTC:quart/own';

    testWidgets('a box for each size on Lunch, none on Food: empty says the usual price', (tester) async {
      await pumpDish(tester, hubOf(), 'GTC');
      expect(box(tester, pint).controller!.text, '9.95');
      expect(box(tester, pint).decoration!.labelText, 'Pint on Lunch');
      expect(box(tester, quart).controller!.text, isEmpty);
      expect(box(tester, quart).decoration!.hintText, '24.95 as usual');
      // (an empty box shows its hint only while its label stands on the edge)
      expect(box(tester, quart).decoration!.floatingLabelBehavior, FloatingLabelBehavior.always);
      expect(key('money/dinner:GTC/GTC:quart/own'), findsNothing);
      expect(
        said(tester, 'own-price-note'),
        "Leave a price here empty for the usual one. What you type rings only from that menu's tab.",
      );
    });

    testWidgets('says the usual price and the name of the size as they are typed over it', (tester) async {
      await pumpDish(tester, hubOf(), 'GTC');
      await tester.enterText(key('GTC:quart/price'), '26.5');
      await tester.pumpAndSettle();
      expect(box(tester, quart).decoration!.hintText, '26.50 as usual');
      await tester.enterText(key('GTC:quart/name'), 'Large');
      await tester.pumpAndSettle();
      expect(box(tester, quart).decoration!.labelText, 'Large on Lunch');
    });

    testWidgets('a price is typed, sent with Save, and the size keeps its own', (tester) async {
      final hub = hubOf();
      await pumpDish(tester, hub, 'GTC');
      await tester.enterText(key(quart), '18.5');
      await tester.pumpAndSettle();
      final changes = await save(tester, hub, 1);
      expect([for (final c in changes) (c['kind'], c['op'], c['data']['id'])], [('entry', 'put', 'lunch:GTC')]);
      expect(changes.single['data']['price_overrides'], {'GTC:pint': '9.95', 'GTC:quart': '18.50'});
    });

    testWidgets('a price emptied is the usual one again', (tester) async {
      final hub = hubOf();
      await pumpDish(tester, hub, 'GTC');
      await tester.enterText(key(pint), '');
      await tester.pumpAndSettle();
      expect(box(tester, pint).decoration!.hintText, '13.95 as usual');
      expect((await save(tester, hub, 1)).single['data']['price_overrides'], isEmpty);
    });

    testWidgets('what is no price is said in the box, moves nothing and is not kept', (tester) async {
      final hub = hubOf();
      await pumpDish(tester, hub, 'GTC');
      final note = tester.getRect(key('own-price-note'));
      await tester.enterText(key(pint), '8');
      await tester.pumpAndSettle();
      expect(find.text('Save 1'), findsOneWidget);
      await tester.enterText(key(pint), '8.x');
      await tester.pumpAndSettle();
      expect(box(tester, pint).decoration!.labelText, 'Not a price');
      expect(find.text('Save 1'), findsNothing); // the price the menu had
      expect(tester.getRect(key('own-price-note')), note);
      await tester.enterText(key(pint), '-3');
      await tester.pumpAndSettle();
      expect(box(tester, pint).decoration!.labelText, 'Not a price');
      expect(hub.sent, isEmpty);
    });

    testWidgets('a dish of one size says only the menu, and a size not offered there has no box', (tester) async {
      await pumpDish(tester, hubOf(offered: ['GTC:lunch', 'GTC:pint']), 'EGGROLL');
      expect(box(tester, 'money/drinks:EGGROLL/EGGROLL:regular/own').decoration!.labelText, 'Price on Drinks');
      await tester.tap(key('editor-row:item:GTC'));
      await tester.pumpAndSettle();
      expect(key(pint), findsOneWidget);
      expect(key(quart), findsNothing);
    });

    testWidgets('a dish on one menu has none, and one whose price is typed when it is rung has none', (tester) async {
      await pumpDish(tester, hubOf(), 'WINGS');
      expect(find.textContaining('on Lunch'), findsNothing);
      expect(said(tester, 'own-price-note'), 'On a second menu, such as Lunch, a dish can have another price.');
      await tester.tap(key('editor-row:item:LOBSTER'));
      await tester.pumpAndSettle();
      expect(key('part:on-the-menu'), findsOneWidget);
      expect(find.textContaining('Price on'), findsNothing);
      expect(key('own-price-note'), findsNothing);
    });

    testWidgets('put on Lunch, a dish gets its box there at once', (tester) async {
      final hub = hubOf();
      await pumpDish(tester, hub, 'MAITAI');
      for (final section in ['Food › All', 'Lunch › Specials']) {
        await tester.ensureVisible(find.text('Put on a menu'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Put on a menu'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(section).last);
        await tester.pumpAndSettle();
      }
      final lunch = find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == 'Price on Lunch');
      expect(lunch, findsOneWidget);
      await tester.enterText(lunch, '10');
      await tester.pumpAndSettle();
      final changes = await save(tester, hub, 2);
      expect(
        {for (final c in changes) c['data']['menu']: c['data']['price_overrides']},
        {
          'dinner': <String, dynamic>{},
          'lunch': {'MAITAI:regular': '10.00'},
        },
      );
    });

    for (final (size, scale) in [
      (const Size(360, 740), 1.0),
      (const Size(360, 740), 1.3),
      (const Size(700, 1000), 1.0),
    ]) {
      testWidgets('the boxes fit at ${size.width.toInt()} times $scale', (tester) async {
        await pumpDish(tester, hubOf(), 'GTC', size: size, scale: scale);
        await tester.ensureVisible(key('own-price-note'));
        await tester.pumpAndSettle();
        final card = tester.getRect(key('part:on-the-menu'));
        for (final name in [pint, quart]) {
          expect(card.contains(tester.getRect(key(name)).centerRight), isTrue, reason: name);
        }
        expect(tester.takeException(), isNull);
      });
    }
  });
}
