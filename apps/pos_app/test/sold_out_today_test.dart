import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/screens/menu_panel.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/settings.dart';

import 'counts_test.dart' show dish, size;
import 'hub.dart';
import 'pin_no_hub_test.dart' show deviceLetters;

/// Out today, and back on sale by itself tomorrow; and a choice that ran out, like brown rice, marked where it is
/// picked (docs/eighty-six.md). What a screen does with something that was picked and ran out afterwards is in
/// ran_out_since_test.dart.

/// A size as a hub says it that can mark for today: `until` is always there.
Map<String, dynamic> today(String id, {bool out = false, String? until}) => {...size(id, out: out), 'until': until};

/// The sample menu from a hub older than the choices: none are listed, and no size says until when.
Map<String, dynamic> olderMenu() {
  Object? older(Object? said) => switch (said) {
    final List<dynamic> list => [for (final one in list) older(one)],
    final Map<String, dynamic> map => {
      for (final MapEntry(:key, :value) in map.entries)
        if (key != 'until' && key != 'choices') key: older(value),
    },
    _ => said,
  };
  return older(fixture('menu'))! as Map<String, dynamic>;
}

/// The menu of a check on a terminal of its own, with [open] tapped through to.
Future<Terminal> pumpMenu(
  WidgetTester tester, {
  Map<String, dynamic>? menu,
  List<ChosenLine>? chosen,
  List<String> open = const ["Chef's Specials"],
}) async {
  final t = await terminal(tester);
  t.hub.menu = menu;
  await tester.pumpWidget(
    MaterialApp(
      theme: PosTheme.light(),
      home: Scaffold(
        body: MenuPanel(api: t.api, onChosen: (chosen ?? []).add, by: 'Amy'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  for (final name in open) {
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
  }
  return t;
}

/// The same with the sheet of the dish [name] up, as a hold on its tile opens it.
Future<Terminal> pumpSheet(
  WidgetTester tester, {
  String name = "General Tso's Chicken",
  Map<String, dynamic>? menu,
  List<ChosenLine>? chosen,
  List<String> open = const ["Chef's Specials"],
}) async {
  final t = await pumpMenu(tester, menu: menu, chosen: chosen, open: open);
  await tester.longPress(find.text(name));
  await settled(tester);
  expect(find.byType(ItemSheet), findsOneWidget);
  return t;
}

/// The price of a sheet is asked a moment after the last tap.
Future<void> settled(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
}

Finder keyed(String key) => find.byKey(ValueKey(key));

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(keyed(key));
  await tester.pumpAndSettle();
  await tester.tap(keyed(key));
  await settled(tester);
}

Future<void> hold(WidgetTester tester, String key) async {
  await tester.ensureVisible(keyed(key));
  await tester.pumpAndSettle();
  await tester.longPress(keyed(key));
  await settled(tester);
}

Future<void> done(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(TextButton, 'Done'));
  await settled(tester);
}

ChoiceTile tile(WidgetTester tester, String key) => tester.widget<ChoiceTile>(keyed(key));

/// Which buttons of the 86 box are lit, by their keys.
List<String> allLit(WidgetTester tester) => [
  for (final chip in tester.widgetList<ChoiceChip>(
    find.descendant(of: find.byType(EightySixDialog), matching: find.byType(ChoiceChip)),
  ))
    if (chip.selected) (chip.key! as ValueKey<String>).value,
];

void main() {
  final tomorrow = DateTime.parse('2026-11-16T09:00:00Z');

  group('how a size or a choice stands', () {
    test('on sale, out until the night is over, or out until somebody brings it back', () {
      expect(Standing.of('available', null), Standing.onSale);
      expect(Standing.of('sold_out', tomorrow), Standing.today);
      expect(Standing.of('sold_out', null), Standing.stays);
      expect(Standing.of('hidden', null), Standing.stays);
      expect([for (final standing in Standing.values) standing.label], ['On sale', 'Out today', 'Stays out']);
    });

    test('a size says until when, and whether its hub can say it at all', () {
      final out = VariantOffer.fromJson(today('DUCK:whole', out: true, until: '2026-11-16T09:00:00Z'));
      expect((out.until, out.timed, out.available), (tomorrow, true, false));
      final plain = VariantOffer.fromJson(today('DUCK:whole'));
      expect((plain.until, plain.timed), (null, true));
      final older = VariantOffer.fromJson(size('DUCK:whole'));
      expect((older.until, older.timed), (null, false));
    });

    test('a row of the board says it as the button that marked it, and for a choice where it is out', () {
      String said(Map<String, dynamic> more) =>
          BoardRow.fromJson({'target_id': 'X:1', 'name': 'Brown rice', 'status': 'sold_out', ...more}).said;
      const night = '2026-11-16T09:00:00Z';
      expect(said({}), 'Sold out'); // a hub that never said when
      expect(said({'until': night}), 'Out today');
      expect(said({'until': null}), 'Stays out');
      expect(said({'until': night, 'left': 0, 'total': 12}), 'Out today · all 12 sold');
      expect(
        said({
          'until': null,
          'groups': ['Rice', 'Lunch Rice'],
          'also': ['lunch_rice:brown'],
        }),
        'Stays out · in Rice, Lunch Rice',
      );
      // a number left is a number left, whatever the night does to it
      expect(said({'status': 'available', 'left': 3, 'total': 12, 'until': night}), '3 of 12 left');
    });
  });

  group('the choices beside the dishes', () {
    final menus = Menus.fromJson(fixture('menu'));
    final gtc = ItemDetail.fromJson(fixture('item_gtc'));
    final plate = ItemDetail.fromJson(fixture('item_c5'));
    OptionDetail on(ItemDetail dish, String id) =>
        [for (final group in dish.groups) ...group.options].firstWhere((option) => option.optionId == id);

    test('the same choice is found wherever it stands, the one that was asked for first', () {
      expect([for (final place in menus.places('rice:brown')) place.optionId], ['rice:brown', 'roll_style:brown_rice']);
      expect(
        [for (final place in menus.places('roll_style:brown_rice')) place.optionId],
        ['roll_style:brown_rice', 'rice:brown'],
      );
      expect([for (final place in menus.places('rice:white')) place.group], ['Choice of rice']);
      expect(menus.places('no:such'), isEmpty);
    });

    test('it is the same choice however it is written', () {
      final written = Menus(
        const [],
        choices: const [
          MenuChoice(optionId: 'a', name: 'Brown Rice', group: 'Rice'),
          MenuChoice(optionId: 'b', name: 'White Rice', group: 'Rice'),
          MenuChoice(optionId: 'c', name: 'Brown rice', group: 'Sushi options'),
        ],
      );
      expect([for (final place in written.places('c')) place.optionId], ['c', 'a']);
      expect([for (final same in written.choicesByName) same.length], [2, 1]);
    });

    test('what can be marked: a choice the menu lists, and a dish that is on a menu open now', () {
      expect(menus.marks(on(gtc, 'rice:brown')), isTrue);
      expect(menus.dishOf(on(gtc, 'rice:brown')), isNull);
      expect(menus.marks(on(plate, 'side_slot:springroll')), isTrue);
      expect(menus.dishOf(on(plate, 'side_slot:springroll'))!.item, 'SPRINGROLL');
      expect(menus.marks(on(plate, 'rice_slot:white')), isFalse); // a dish no menu has a tile of
      // nor a size its dish's tile has not (the chicken of a combination): the pint and the quart are not it
      expect((menus.marks(on(plate, 'entree_slot:gtc')), menus.dishOf(on(plate, 'entree_slot:gtc'))), (false, null));
      final older = Menus.fromJson(olderMenu());
      expect(older.marks(on(gtc, 'rice:brown')), isFalse);
      expect(older.marks(on(plate, 'side_slot:springroll')), isTrue); // a dish could always be marked
    });

    test('a tile that was held is found as the menus have it since', () {
      final held = menus.dishOf(on(plate, 'side_slot:springroll'))!;
      final json = fixture('menu');
      void sellOut(List<dynamic> sections) {
        for (final section in sections.cast<Map<String, dynamic>>()) {
          for (final entry in section['entries'] as List) {
            for (final size in (entry as Map)['variants'] as List) {
              (size as Map)['status'] = 'sold_out';
            }
          }
          sellOut(section['sections'] as List);
        }
      }

      for (final menu in json['menus'] as List) {
        sellOut((menu as Map)['sections'] as List);
      }
      final now = Menus.fromJson(json).standing(held);
      expect((now.item, now.available, held.available), ('SPRINGROLL', false, true));
      expect(Menus(const []).standing(held), same(held)); // a menu that closed meanwhile has it no more
    });

    test('whether each can be sold, by its id', () {
      final json = fixture('menu');
      for (final choice in json['choices'] as List) {
        if (choice['option_id'] == 'rice:brown') choice['status'] = 'sold_out';
      }
      final sold = Menus.fromJson(json).onSale;
      expect((sold['rice:brown'], sold['rice:white'], sold['GTC:pint']), (false, true, true));
      expect(sold.containsKey('entree_slot:gtc'), isFalse);
    });
  });

  group('a dish read before something was marked', () {
    final plate = ItemDetail.fromJson(fixture('item_c5'));
    String status(ItemDetail dish, String group, String id) =>
        dish.groups.firstWhere((g) => g.groupId == group).options.firstWhere((o) => o.optionId == id).status;

    test('has it as it was marked, down through the dishes that are choices on it', () {
      final now = markedDish(plate, {'GTC:lunch': false, 'rice:brown': false, 'EGGROLL:regular': true});
      expect(status(now, 'entree_slot', 'entree_slot:gtc'), 'sold_out'); // by the dish it is
      expect(status(now, 'entree_slot', 'entree_slot:bb'), 'available');
      expect(status(now, 'side_slot', 'side_slot:eggroll'), 'available');
      final beef = now.groups.first.options.last;
      expect([for (final rice in beef.groups[1].options) rice.status], ['available', 'sold_out', 'available']);
    });

    test('its sizes too, with the number and the time they had', () {
      final gtc = ItemDetail.fromJson(fixture('item_gtc'));
      final now = markedDish(gtc, {'GTC:pint': false});
      expect([for (final size in now.variants) size.available], [false, true]);
      final counted = VariantOffer.fromJson({...today('DUCK:whole', until: '2026-11-16T09:00:00Z'), 'left': 3});
      final back = markedSize(counted, {'DUCK:whole': true});
      expect((back.left, back.counts, back.until, back.timed), (3, true, tomorrow, true));
    });

    test('what is not on the menu at all stays that way, until it is said to be on sale', () {
      VariantOffer hidden() => VariantOffer.fromJson({...size('DUCK:whole'), 'status': 'hidden'});
      expect(markedSize(hidden(), {'DUCK:whole': false}).status, 'hidden');
      expect(markedSize(hidden(), {'DUCK:whole': true}).status, 'available');
      expect(markedSize(hidden(), const {}).status, 'hidden');
    });
  });

  group('what the device saved, once the night is over', () {
    final before = tomorrow.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch;
    final after = tomorrow.millisecondsSinceEpoch;
    Map<String, dynamic> saved() => {
      'revision': 4,
      'choices': [
        {'option_id': 'rice:brown', 'status': 'sold_out', 'until': '2026-11-16T09:00:00Z'},
        {'option_id': 'rice:none', 'status': 'sold_out', 'until': null},
      ],
      'menus': [
        {
          'sections': [
            {
              'variants': [
                {'variant_id': 'DUCK:whole', 'status': 'sold_out', 'left': 0, 'until': '2026-11-16T09:00:00Z'},
                {'variant_id': 'FISH:whole', 'status': 'available', 'left': 3, 'until': '2026-11-16T09:00:00Z'},
                {'variant_id': 'EGGROLL:regular', 'status': 'available', 'left': null, 'until': null},
              ],
            },
          ],
        },
      ],
    };

    test('what was out until then is on sale, and a number that was left is gone', () {
      final now = asOf(saved(), after);
      expect(now['choices'], [
        {'option_id': 'rice:brown', 'status': 'available', 'until': null}, // a choice has no number to lose
        {'option_id': 'rice:none', 'status': 'sold_out', 'until': null},
      ]);
      final sizes = (((now['menus'] as List).single as Map)['sections'] as List).single as Map;
      expect(sizes['variants'], [
        {'variant_id': 'DUCK:whole', 'status': 'available', 'left': null, 'until': null},
        {'variant_id': 'FISH:whole', 'status': 'available', 'left': null, 'until': null},
        {'variant_id': 'EGGROLL:regular', 'status': 'available', 'left': null, 'until': null},
      ]);
      expect(now['revision'], 4);
    });

    test('a minute before, nothing has changed', () {
      expect(asOf(saved(), before), saved());
    });
  });

  test('a number left goes with what is on sale, and with nothing that is out', () async {
    final asked = <Map<String, dynamic>>[];
    final api = PosApi(
      Settings(device: 't1', endpoints: ['http://hub:8000']),
      client: MockClient((request) async {
        asked.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response('{"items": []}', 200);
      }),
    );
    for (final standing in Standing.values) {
      await api.set86('DUCK:whole', standing, left: 3);
    }
    expect(asked, [
      {'target_id': 'DUCK:whole', 'status': 'available', 'remaining': 3},
      {'target_id': 'DUCK:whole', 'status': 'sold_out', 'until': 'tonight'},
      {'target_id': 'DUCK:whole', 'status': 'sold_out'},
    ]);
  });

  group('the same dish made the same way', () {
    LineRequest made(List<Map<String, dynamic>> picks, {String size = 'GTC:pint', String? notes}) =>
        LineRequest.fromJson({'variant_id': size, 'entry_id': 'dinner:87', 'selections': picks, 'notes': notes});
    const brown = {'group_id': 'rice', 'option_id': 'rice:brown'};
    const shrimp = {'group_id': 'addons', 'option_id': 'addons:shrimp'};
    const sauce = {'group_id': 'addons', 'option_id': 'addons:sauce'};

    test('whatever the order its choices were tapped in', () {
      expect(sameDish(made([brown, shrimp, sauce]), made([sauce, brown, shrimp])), isTrue);
      const roll = {'group_id': 'roll', 'option_id': 'roll:K01'};
      Map<String, dynamic> rolled(List<Map<String, dynamic>> inside) => {...roll, 'children': inside};
      expect(
        sameDish(
          made([
            rolled([shrimp, sauce]),
          ]),
          made([
            rolled([sauce, shrimp]),
          ]),
        ),
        isTrue,
      );
    });

    test('another size, another choice, a word, one more of it or a note makes it another', () {
      final dish = made([brown, shrimp]);
      expect(sameDish(dish, made([brown, shrimp], size: 'GTC:quart')), isFalse);
      expect(sameDish(dish, made([brown])), isFalse);
      expect(sameDish(dish, made([brown, sauce])), isFalse);
      expect(
        sameDish(
          dish,
          made([
            brown,
            {...shrimp, 'prefix': 'extra'},
          ]),
        ),
        isFalse,
      );
      expect(
        sameDish(
          dish,
          made([
            brown,
            {...shrimp, 'qty': 2},
          ]),
        ),
        isFalse,
      );
      expect(sameDish(dish, made([brown, shrimp], notes: 'no sesame')), isFalse);
    });
  });

  group('the 86 box of a dish', () {
    Future<(Terminal, List<Map<String, bool>>)> open(WidgetTester tester, MenuEntry entry) async {
      final t = await terminal(tester);
      final told = <Map<String, bool>>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: Scaffold(
            body: EightySixDialog(api: t.api, entry: entry, by: 'Amy', onMarked: told.add),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (t, told);
    }

    testWidgets('a size is out today, or stays out, or is on sale: one tap each, and the hub is told at once', (
      tester,
    ) async {
      final (t, told) = await open(tester, dish('DUCK', [today('DUCK:whole')]));
      expect(allLit(tester), ['onSale:DUCK:whole']);
      expect(find.text('All sizes'), findsNothing); // there is one size

      await tapKey(tester, 'today:DUCK:whole');
      expect(t.hub.boardChanges.last, {
        'target_id': 'DUCK:whole',
        'status': 'sold_out',
        'until': 'tonight',
        'by': 'Amy',
      });
      expect(allLit(tester), ['today:DUCK:whole']);

      await tapKey(tester, 'stays:DUCK:whole');
      expect(t.hub.boardChanges.last, {'target_id': 'DUCK:whole', 'status': 'sold_out', 'by': 'Amy'});
      expect(allLit(tester), ['stays:DUCK:whole']);

      await tapKey(tester, 'onSale:DUCK:whole');
      expect(t.hub.boardChanges.last, {'target_id': 'DUCK:whole', 'status': 'available', 'by': 'Amy'});
      expect(allLit(tester), ['onSale:DUCK:whole']);
      expect(t.hub.boardChanges, hasLength(3));
      expect(told, [
        {'DUCK:whole': false},
        {'DUCK:whole': false},
        {'DUCK:whole': true},
      ]);

      // the one that is lit asks for nothing
      await tapKey(tester, 'onSale:DUCK:whole');
      expect(t.hub.boardChanges, hasLength(3));
      expect(allLit(tester), ['onSale:DUCK:whole']);
    });

    testWidgets('it opens on how the dish stands, and says what the two kinds of out are', (tester) async {
      await open(
        tester,
        dish('GTC', [today('GTC:pint', out: true, until: '2026-11-16T09:00:00Z'), today('GTC:quart', out: true)]),
      );
      expect(allLit(tester), ['today:GTC:pint', 'stays:GTC:quart']); // all of them stand one way: none of the three
      expect(
        find.textContaining(
          'Out today is back on sale by itself tomorrow. Stays out is back when somebody brings it back.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('of several sizes the first row marks them all, in one go', (tester) async {
      final (t, told) = await open(
        tester,
        dish('SAUCE', [today('SAUCE:small'), today('SAUCE:pint'), today('SAUCE:quart')]),
      );
      expect(find.text('All sizes'), findsOneWidget);
      expect(allLit(tester), ['onSale:all', 'onSale:SAUCE:small', 'onSale:SAUCE:pint', 'onSale:SAUCE:quart']);

      await tapKey(tester, 'today:all');
      expect(t.hub.boardChanges.single, {
        'target_id': 'SAUCE:small',
        'also': ['SAUCE:pint', 'SAUCE:quart'],
        'status': 'sold_out',
        'until': 'tonight',
        'by': 'Amy',
      });
      expect(allLit(tester), ['today:all', 'today:SAUCE:small', 'today:SAUCE:pint', 'today:SAUCE:quart']);
      expect(told.single, {'SAUCE:small': false, 'SAUCE:pint': false, 'SAUCE:quart': false});

      // one of them by itself: then not all of them stand the same way
      await tapKey(tester, 'onSale:SAUCE:pint');
      expect(t.hub.boardChanges.last, {'target_id': 'SAUCE:pint', 'status': 'available', 'by': 'Amy'});
      expect(allLit(tester), ['today:SAUCE:small', 'onSale:SAUCE:pint', 'today:SAUCE:quart']);
    });

    testWidgets('a number that was typed goes with any of the three', (tester) async {
      final (t, _) = await open(
        tester,
        dish('GTC', [
          {...today('GTC:pint'), 'left': 4},
          {...today('GTC:quart'), 'left': 2},
        ]),
      );
      String typed(String id) => tester.widget<TextField>(keyed('left:$id')).controller!.text;
      expect((typed('GTC:pint'), typed('GTC:quart')), ('4', '2'));
      await tapKey(tester, 'today:all');
      expect(t.hub.boardChanges.single.containsKey('remaining'), isFalse);
      expect((typed('GTC:pint'), typed('GTC:quart')), ('', ''));
      expect(find.text('No number'), findsNothing);
    });

    testWidgets('what was marked stays so when the app behind the box is drawn anew', (tester) async {
      final t = await terminal(tester);
      final duck = dish('DUCK', [today('DUCK:whole')]);
      Widget app(ThemeData look) => MaterialApp(
        theme: look,
        home: Scaffold(
          body: EightySixDialog(api: t.api, entry: duck),
        ),
      );
      await tester.pumpWidget(app(PosTheme.light()));
      await tester.pumpAndSettle();
      await tapKey(tester, 'today:DUCK:whole');
      await tester.pumpWidget(app(PosTheme.dark())); // the box is made again, of the menu it was opened with
      await tester.pumpAndSettle();
      expect(allLit(tester), ['today:DUCK:whole']);
    });

    testWidgets('a hub older than this is offered what it has: no Out today, and a size at a time', (tester) async {
      final (t, _) = await open(tester, dish('GTC', [size('GTC:pint'), size('GTC:quart')]));
      expect(find.text('Out today'), findsNothing);
      expect(find.text('All sizes'), findsNothing);
      expect(find.textContaining('tomorrow'), findsNothing);
      expect(find.textContaining('Stays out is back when somebody brings it back.'), findsOneWidget);
      await tapKey(tester, 'stays:GTC:quart');
      expect(t.hub.boardChanges.single, {'target_id': 'GTC:quart', 'status': 'sold_out', 'by': 'Amy'});
    });

    testWidgets('what the hub refuses is said in its words, and nothing looks marked', (tester) async {
      tester.view
        ..physicalSize = const Size(1100, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final told = <Map<String, bool>>[];
      var words = true;
      final api = PosApi(
        Settings(device: 't1', endpoints: ['http://hub:8000']),
        client: MockClient(
          (_) async => words
              ? http.Response(
                  jsonEncode({
                    'detail': {
                      'error': 'unknown_id',
                      'id': 'DUCK:whole',
                      'message': 'That is not on the menu any more.',
                    },
                  }),
                  404,
                )
              : throw http.ClientException('refused'),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EightySixDialog(api: api, entry: dish('DUCK', [today('DUCK:whole')]), onMarked: told.add),
          ),
        ),
      );
      await tapKey(tester, 'today:DUCK:whole');
      expect(find.text('That is not on the menu any more.'), findsOneWidget);
      expect(allLit(tester), ['onSale:DUCK:whole']);
      words = false;
      await tapKey(tester, 'today:DUCK:whole');
      expect(find.text('That is not on the menu any more.'), findsNothing);
      expect(find.text('$hubAway: it is as it was.'), findsOneWidget);
      expect(allLit(tester), ['onSale:DUCK:whole']);
      expect(told, isEmpty);
    });

    testWidgets('what went wrong is in sight, however small the phone and large its letters', (tester) async {
      final t = await terminal(tester);
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final sizes = [
        for (final id in ['pint', 'quart', 'gallon']) today('GTC:$id')..['left'] = null,
      ];
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: Scaffold(
            body: EightySixDialog(api: t.api, entry: dish('GTC', sizes)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(keyed('left:GTC:pint'), '0');
      await tapKey(tester, 'left-set:GTC:pint');
      final said = tester.getRect(find.text('Type how many are left, from 1 to 999.'));
      final words = tester.getRect(find.textContaining('Out today is back on sale by itself tomorrow.'));
      expect(words.top, greaterThan(568)); // the box is longer than the phone: its last words are to be scrolled to
      expect(said.top, greaterThan(0));
      expect(said.bottom, lessThan(tester.getRect(find.text('Done')).top));
      expect(tester.takeException(), isNull);
    });

    group('in the letters of a device', () {
      setUpAll(deviceLetters);

      for (final (width, dark) in const [(390.0, false), (360.0, true)]) {
        testWidgets('the three buttons stand beside each other on a phone $width wide', (tester) async {
          final t = await terminal(tester);
          tester.view.physicalSize = Size(width, 700);
          await tester.pumpWidget(
            MaterialApp(
              theme: dark ? PosTheme.dark() : PosTheme.light(),
              home: Scaffold(
                body: EightySixDialog(api: t.api, entry: dish('GTC', [today('GTC:pint'), today('GTC:quart')])),
              ),
            ),
          );
          await tester.pumpAndSettle();
          for (final row in ['all', 'GTC:pint', 'GTC:quart']) {
            final tops = {for (final standing in Standing.values) tester.getTopLeft(keyed('${standing.name}:$row')).dy};
            expect(tops, hasLength(1), reason: row);
          }
        });
      }
    });
  });

  group('a hold on a choice in the sheet of a dish', () {
    testWidgets('opens its 86 box, a row for every group it stands in, and marks it everywhere in one go', (
      tester,
    ) async {
      final t = await pumpSheet(tester);
      expect(
        find.text('To mark a choice, tap a word and then the choice. Hold a choice to 86 it, or a dish to open it.'),
        findsOneWidget,
      );
      await hold(tester, 'choice:rice:brown@0');
      expect(find.text('86 Brown rice'), findsOneWidget);
      final box = find.byType(EightySixDialog);
      for (final name in ['Everywhere', 'Choice of rice', 'Roll style']) {
        expect(
          find.descendant(of: box, matching: find.text(name)),
          findsOneWidget,
          reason: name,
        );
      }
      expect(find.byType(TextField).evaluate().length, 1); // the note of the sheet: no number is kept on a choice
      expect(allLit(tester), ['onSale:all', 'onSale:rice:brown', 'onSale:roll_style:brown_rice']);

      await tapKey(tester, 'today:all');
      expect(t.hub.boardChanges.single, {
        'target_id': 'rice:brown',
        'also': ['roll_style:brown_rice'],
        'status': 'sold_out',
        'until': 'tonight',
        'by': 'Amy',
      });
      await done(tester);
      // the sheet stands where it stood, with the choice sold out on it
      expect(find.byType(ItemSheet), findsOneWidget);
      expect(tile(tester, 'choice:rice:brown@0').available, isFalse);
      expect(tile(tester, 'choice:rice:white@0').selected, isTrue);
      expect(find.descendant(of: keyed('choice:rice:brown@0'), matching: find.text('86')), findsOneWidget);
      await tapKey(tester, 'choice:rice:brown@0');
      expect(tile(tester, 'choice:rice:white@0').selected, isTrue); // it cannot be picked now
    });

    testWidgets('held again it opens as it stands, and is brought back', (tester) async {
      final t = await pumpSheet(tester);
      t.hub.marks['rice:brown'] = Hub.nightOver; // another screen marked it meanwhile, with the dinner only
      await hold(tester, 'choice:rice:brown@0');
      expect(allLit(tester), ['today:rice:brown', 'onSale:roll_style:brown_rice']);
      await tapKey(tester, 'stays:rice:brown');
      await done(tester);
      expect(tile(tester, 'choice:rice:brown@0').available, isFalse);
      await hold(tester, 'choice:rice:brown@0'); // a choice that is sold out can be held as well
      expect(allLit(tester), ['stays:rice:brown', 'onSale:roll_style:brown_rice']);
      await tapKey(tester, 'onSale:all');
      expect(t.hub.boardChanges.last, {
        'target_id': 'rice:brown',
        'also': ['roll_style:brown_rice'],
        'status': 'available',
        'by': 'Amy',
      });
      await done(tester);
      expect(tile(tester, 'choice:rice:brown@0').available, isTrue);
      await tapKey(tester, 'choice:rice:brown@0');
      expect(tile(tester, 'choice:rice:brown@0').selected, isTrue);
    });

    testWidgets('does nothing where the hub lists no choices, and the sheet does not say it would', (tester) async {
      final t = await pumpSheet(tester, menu: olderMenu());
      expect(find.text('To mark a choice, tap a word and then the choice. Hold a dish to open it.'), findsOneWidget);
      expect(tile(tester, 'choice:rice:brown@0').onLongPress, isNull);
      await hold(tester, 'choice:rice:brown@0');
      expect(find.byType(EightySixDialog), findsNothing);
      expect(t.hub.boardChanges, isEmpty);
    });

    testWidgets('one that left the menu since the sheet was opened has no box', (tester) async {
      final t = await pumpSheet(tester);
      final menu = fixture('menu');
      (menu['choices'] as List).removeWhere((choice) => (choice as Map)['option_id'] == 'rice:brown');
      t.hub.menu = menu;
      await hold(tester, 'choice:rice:brown@0');
      expect(find.byType(EightySixDialog), findsNothing);
      await hold(tester, 'choice:rice:white@0');
      expect(find.text('86 White rice'), findsOneWidget);
      await done(tester);
    });

    testWidgets('the box and the sheets under it can be closed before the hub has answered', (tester) async {
      final t = await terminal(tester);
      final marks = <Completer<void>>[];
      final api = PosApi(
        t.settings,
        timeout: const Duration(hours: 1), // (the hub lags; it is not away)
        client: MockClient((request) async {
          if (request.url.path == '/menu/86') {
            marks.add(Completer<void>());
            await marks.last.future;
          }
          return t.hub.handle(request);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MenuPanel(api: api, onChosen: (_) {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Combination Plates'));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Combination Plate'));
      await settled(tester);
      final sheet = find.byType(DishChoicesSheet);
      final brown = find.descendant(of: sheet, matching: keyed('choice:rice:brown@0'));
      Future<void> mark(String how) async {
        if (sheet.evaluate().isEmpty) await hold(tester, 'choice:entree_slot:gtc@0');
        await tester.ensureVisible(brown);
        await tester.pumpAndSettle();
        await tester.longPress(brown);
        await settled(tester);
        await tapKey(tester, how);
        await done(tester);
        expect(find.byType(EightySixDialog), findsNothing);
      }

      Future<void> cancel(Finder within) async {
        await tester.tap(find.descendant(of: within, matching: find.widgetWithText(TextButton, 'Cancel')));
        await settled(tester);
      }

      // the sheet the box stood over hears of it
      await mark('today:all');
      expect(tester.widget<ChoiceTile>(brown).available, isTrue);
      marks.last.complete();
      await settled(tester);
      expect(tester.widget<ChoiceTile>(brown).available, isFalse);
      // and where that one is closed too, the one under it
      await mark('onSale:all');
      await cancel(sheet);
      marks.last.complete();
      await settled(tester);
      await hold(tester, 'choice:entree_slot:gtc@0');
      expect(tester.widget<ChoiceTile>(brown).available, isTrue);
      // and where all of them are, nobody
      await mark('stays:all');
      await cancel(sheet);
      await cancel(find.byType(ItemSheet));
      marks.last.complete();
      await settled(tester);
      expect([for (final change in t.hub.boardChanges) change['status']], ['sold_out', 'available', 'sold_out']);
      await stop(tester);
      t.outbox.dispose();
    });

    testWidgets('a box whose answer came late does not open over what was opened meanwhile', (tester) async {
      final t = await terminal(tester);
      final menus = <Completer<void>>[];
      var late = false;
      final api = PosApi(
        t.settings,
        timeout: const Duration(hours: 1), // (the hub lags; it is not away)
        client: MockClient((request) async {
          if (late && request.url.path == '/menu') {
            menus.add(Completer<void>());
            await menus.last.future;
          }
          return t.hub.handle(request);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MenuPanel(api: api, onChosen: (_) {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text("Chef's Specials"));
      await tester.pumpAndSettle();
      await tester.longPress(find.text("General Tso's Chicken"));
      await settled(tester);
      late = true;
      await hold(tester, 'choice:rice:brown@0');
      await hold(tester, 'choice:rice:white@0'); // nothing had opened: the next is held
      expect(menus, hasLength(2));
      menus.first.complete();
      await settled(tester);
      expect(find.text('86 Brown rice'), findsOneWidget);
      menus.last.complete();
      await settled(tester);
      expect(find.byType(EightySixDialog), findsOneWidget); // nothing came up over it
      await done(tester);
      expect(find.byType(EightySixDialog), findsNothing);

      // and where the sheet was left meanwhile, nothing opens over the menu
      await hold(tester, 'choice:rice:brown@0');
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      menus.last.complete();
      await settled(tester);
      expect(find.byType(EightySixDialog), findsNothing);
      await stop(tester);
      t.outbox.dispose();
    });
  });

  group('a choice that is a dish', () {
    /// The combination plate's sheet, with [marks] at the hub from before it was opened.
    Future<Terminal> plate(WidgetTester tester, {Map<String, String?> marks = const {}}) async {
      final t = await pumpMenu(tester, open: const ['Combination Plates']);
      t.hub.marks.addAll(marks);
      await tester.longPress(find.text('Combination Plate'));
      await settled(tester);
      return t;
    }

    testWidgets("opens its own sheet, whose 86 button opens the dish's box", (tester) async {
      final t = await plate(tester);
      await hold(tester, 'choice:side_slot:springroll@0');
      expect(find.byType(DishChoicesSheet), findsOneWidget);
      final eightySix = find.byTooltip('86 Spring roll');
      expect(eightySix, findsOneWidget);
      await tester.tap(eightySix);
      await settled(tester);
      expect(find.byType(DishChoicesSheet), findsNothing);
      expect(find.text('86 Spring roll'), findsOneWidget);
      await tapKey(tester, 'today:SPRINGROLL:regular'); // the dish, as its tile has it
      expect(t.hub.boardChanges.single, {
        'target_id': 'SPRINGROLL:regular',
        'status': 'sold_out',
        'until': 'tonight',
        'by': 'Amy',
      });
      await done(tester);
      expect(find.byType(ItemSheet), findsOneWidget);
      expect(tile(tester, 'choice:side_slot:springroll@0').available, isFalse);
    });

    testWidgets('a choice held inside that sheet is marked on both', (tester) async {
      final t = await plate(tester);
      await hold(tester, 'choice:entree_slot:gtc@0');
      final inside = find.descendant(of: find.byType(DishChoicesSheet), matching: keyed('choice:rice:brown@0'));
      await tester.ensureVisible(inside);
      await tester.pumpAndSettle();
      await tester.longPress(inside);
      await settled(tester);
      await tapKey(tester, 'today:all');
      expect(t.hub.boardChanges.single['by'], 'Amy');
      await tester.tap(
        find.descendant(of: find.byType(EightySixDialog), matching: find.widgetWithText(TextButton, 'Done')),
      );
      await settled(tester);
      expect(tester.widget<ChoiceTile>(inside).available, isFalse);
      await tester.tap(find.descendant(of: find.byType(DishChoicesSheet), matching: find.text('Cancel')));
      await settled(tester);
      // opened again from the plate, which was told too
      await hold(tester, 'choice:entree_slot:bb@0');
      expect(tester.widget<ChoiceTile>(inside).available, isFalse);
    });

    testWidgets("sold out, it opens its dish's box at once: there is nothing to choose on it", (tester) async {
      final t = await plate(tester);
      t.hub.marks['SPRINGROLL:regular'] = null;
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Combination Plate'));
      await settled(tester);
      expect(tile(tester, 'choice:side_slot:springroll@0').available, isFalse);
      await hold(tester, 'choice:side_slot:springroll@0');
      expect(find.byType(DishChoicesSheet), findsNothing);
      expect(find.text('86 Spring roll'), findsOneWidget);
      expect(allLit(tester), ['stays:SPRINGROLL:regular']);
      await tapKey(tester, 'onSale:SPRINGROLL:regular');
      await done(tester);
      expect(tile(tester, 'choice:side_slot:springroll@0').available, isTrue);
    });

    testWidgets('a dish, or a size of one, that no tile has is opened as before, with no 86 button', (tester) async {
      await plate(tester);
      for (final choice in ['rice_slot:white', 'entree_slot:gtc']) {
        await hold(tester, 'choice:$choice@0');
        final sheet = find.byType(DishChoicesSheet);
        expect(sheet, findsOneWidget, reason: choice);
        expect(
          find.descendant(of: sheet, matching: find.text('86')),
          findsNothing,
          reason: choice,
        );
        await tester.tap(find.descendant(of: sheet, matching: find.text('Cancel')));
        await settled(tester);
      }
    });
  });
}
