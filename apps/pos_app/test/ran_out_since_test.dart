import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/cache.dart';
import 'package:pos_app/local_order.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/rounds.dart';
import 'package:pos_app/screens/menu_panel.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/settings.dart';

import 'capture_only_test.dart' show removed;
import 'hub.dart';
import 'lot_test.dart' show dataOf;
import 'sold_out_today_test.dart' show allLit, done, hold, keyed, pumpMenu, pumpSheet, settled, tapKey, tile;

/// What a screen does with a size or a choice that was picked, or is on the check already, and ran out since
/// (docs/eighty-six.md, "Picked before it ran out"). How it is marked is in sold_out_today_test.dart.

const gtc = "General Tso's Chicken";

/// A choice as the menu lists it beside its dishes.
Map<String, dynamic> choice(String id, String name, String group) => {
  'option_id': id,
  'name': name,
  'group': group,
  'status': 'available',
  'until': null,
};

/// The sample menu with the sauces of [maki] among its choices.
Map<String, dynamic> makiMenu() {
  final menu = fixture('menu');
  (menu['choices'] as List).addAll([choice('sauce:soy', 'Soy', 'Sauce'), choice('sauce:spicy', 'Spicy mayo', 'Sauce')]);
  return menu;
}

/// The sample menu on a night with a number on the pints and the quarts of General Tso's: three of the one are left,
/// and the last of the other is sold.
Map<String, dynamic> lastQuartSold() {
  final menu = fixture('menu');
  for (final section in (menu['menus'] as List).expand((each) => (each as Map)['sections'] as List)) {
    for (final entry in (section as Map)['entries'] as List) {
      if ((entry as Map)['item'] != 'GTC') continue;
      final [pint, quart] = entry['variants'] as List;
      (pint as Map).addAll(<String, dynamic>{'left': 3, 'until': Hub.nightOver});
      (quart as Map).addAll(<String, dynamic>{'status': 'sold_out', 'left': 0, 'until': Hub.nightOver});
    }
  }
  return menu;
}

/// The combination plate as a maki combination: two rolls of the sushi bar, the same one twice if need be, and the
/// California roll asks for its sauce.
Map<String, dynamic> maki() => {
  'item': 'C5',
  'name': 'Combination Plate',
  'variants': [
    {'variant_id': 'C5:regular', 'name': 'Regular', 'price': '14.50', 'status': 'available', 'until': null},
  ],
  'groups': [
    {
      'group_id': 'roll',
      'name': 'Roll',
      'min_select': 2,
      'max_select': 2,
      'allow_quantity': true,
      'options': [
        for (final (id, name) in const [('CALROLL', 'California roll'), ('SPTUNA', 'Spicy tuna roll')])
          {
            'option_id': 'roll:$id',
            'name': name,
            'price': '0.00',
            'status': 'available',
            'linked_item': id,
            'linked_variant': '$id:roll',
            'groups': [
              if (id == 'CALROLL')
                {
                  'group_id': 'sauce',
                  'name': 'Sauce',
                  'min_select': 1,
                  'max_select': 1,
                  'options': [
                    {'option_id': 'sauce:soy', 'name': 'Soy', 'price': '0.00', 'status': 'available'},
                    {'option_id': 'sauce:spicy', 'name': 'Spicy mayo', 'price': '0.50', 'status': 'available'},
                  ],
                },
            ],
          },
      ],
    },
  ],
};

/// The General Tso's whose rice is asked: nothing on it comes by itself.
Map<String, dynamic> asksRice() {
  final dish = fixture('item_gtc');
  for (final group in dish['groups'] as List) {
    for (final option in (group as Map)['options'] as List) {
      (option as Map)['is_default'] = false;
    }
  }
  return dish;
}

/// The minus on a choice that can be had several times.
Future<void> oneFewer(WidgetTester tester, String key) async {
  await tester.ensureVisible(keyed(key));
  await tester.pumpAndSettle();
  await tester.tap(find.descendant(of: keyed(key), matching: find.byTooltip('One fewer')));
  await settled(tester);
}

/// Another screen marks [marks] at the hub, and this one hears of it: the menu is read again.
Future<void> elsewhere(WidgetTester tester, Terminal t, Map<String, String?> marks) async {
  t.hub
    ..marks.addAll(marks)
    ..revision += 1;
  await tester.pump(const Duration(seconds: 6));
  await tester.pumpAndSettle();
}

/// The keys of the tray's buttons start with these.
const sized = 'req-variant:', asked = 'req-option:';

void main() {
  testWidgets('a button looks picked while it is on the dish, sold out or not, and else it looks sold out', (
    tester,
  ) async {
    final colors = PosTheme.light().colorScheme;
    Future<(Color?, Color)> look({required bool available, required bool selected}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: Center(
            child: SizedBox(
              width: 160,
              height: 90,
              child: ChoiceTile(
                groupLabel: 'Rice',
                name: 'Brown rice',
                available: available,
                selected: selected,
                onTap: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final drawn = tester.widget<AnimatedContainer>(find.byType(AnimatedContainer));
      expect(find.text('86'), available ? findsNothing : findsOneWidget);
      final (box, edge) = (drawn.decoration! as BoxDecoration, drawn.foregroundDecoration! as BoxDecoration);
      return (box.color, (edge.border! as Border).top.color);
    }

    final lit = (colors.primaryContainer, colors.primary);
    expect(await look(available: true, selected: true), lit);
    expect(await look(available: false, selected: true), lit);
    expect(await look(available: true, selected: false), (colors.surfaceContainerLowest, colors.outlineVariant));
    final (grey, edge) = await look(available: false, selected: false);
    expect(grey, colors.surfaceContainerHighest);
    expect(edge, isNot(colors.primary));
  });

  group('in the sheet of a dish', () {
    Finder button(String label) => find.widgetWithText(FilledButton, label);
    bool adds(WidgetTester tester) => tester.widget<FilledButton>(button('Add')).onPressed != null;
    Finder out(String key) => find.descendant(of: keyed(key), matching: find.text('86'));

    /// Marks the choice [id] out for today with a hold, as it stands in the sheet.
    Future<void> runsOut(WidgetTester tester, String id) async {
      await hold(tester, 'choice:$id@0');
      await tapKey(tester, 'today:$id');
      await done(tester);
    }

    testWidgets('what is picked stays lit with its 86, keeps the dish from being added, and a tap takes it off', (
      tester,
    ) async {
      final chosen = <ChosenLine>[];
      await pumpSheet(tester, chosen: chosen);
      await tapKey(tester, 'choice:addons:shrimp@0');
      await tapKey(tester, 'choice:addons:shrimp@0');
      expect(tile(tester, 'choice:addons:shrimp@0').name, '2x Add shrimp');
      expect(adds(tester), isTrue);

      await runsOut(tester, 'addons:shrimp');
      expect(tile(tester, 'choice:addons:shrimp@0').selected, isTrue);
      expect(out('choice:addons:shrimp@0'), findsOneWidget);
      expect(find.text('Add shrimp is sold out'), findsOneWidget);
      expect(adds(tester), isFalse);

      // its minus takes one off, as before; there is no other of it to add
      await oneFewer(tester, 'choice:addons:shrimp@0');
      expect(tile(tester, 'choice:addons:shrimp@0').name, 'Add shrimp');
      expect(adds(tester), isFalse);
      await tapKey(tester, 'choice:addons:shrimp@0');
      expect(tile(tester, 'choice:addons:shrimp@0').selected, isFalse);
      expect(find.text('Add shrimp is sold out'), findsNothing);
      await tapKey(tester, 'choice:addons:shrimp@0');
      expect(tile(tester, 'choice:addons:shrimp@0').selected, isFalse); // off, it cannot be had again

      await tester.tap(button('Add'));
      await tester.pumpAndSettle();
      expect(chosen.single.request.selections['addons'] ?? const [], isEmpty);
    });

    testWidgets('of a question that has to be answered another is picked', (tester) async {
      final chosen = <ChosenLine>[];
      await pumpSheet(tester, chosen: chosen);
      await tapKey(tester, 'choice:rice:brown@0');
      await runsOut(tester, 'rice:brown');
      expect(find.text('Brown rice is sold out'), findsOneWidget);
      await tapKey(tester, 'choice:rice:brown@0');
      expect(tile(tester, 'choice:rice:brown@0').selected, isTrue); // one of them has to be on it
      await tapKey(tester, 'choice:rice:white@0');
      expect(tile(tester, 'choice:rice:brown@0').selected, isFalse);
      expect(adds(tester), isTrue);
      await tester.tap(button('Add'));
      await tester.pumpAndSettle();
      expect(chosen.single.request.selections['rice'], ['rice:white']);
    });

    testWidgets('"No" goes on a choice that is sold out, and without it the choice is off again', (tester) async {
      final chosen = <ChosenLine>[];
      await pumpSheet(tester, chosen: chosen);
      await runsOut(tester, 'addons:sauce');
      await tapKey(tester, 'instruction:extra');
      await tapKey(tester, 'choice:addons:sauce@0');
      expect(tile(tester, 'choice:addons:sauce@0').selected, isFalse); // no extra of what there is none of
      await tapKey(tester, 'instruction:extra'); // (the word waited all the while)
      await tapKey(tester, 'instruction:no');
      await tapKey(tester, 'choice:addons:sauce@0');
      expect(tile(tester, 'choice:addons:sauce@0').name, 'No Extra sauce');
      expect(tile(tester, 'choice:addons:sauce@0').selected, isTrue);
      expect(out('choice:addons:sauce@0'), findsNothing); // what is left off need not be there
      expect(find.text('Extra sauce is sold out'), findsNothing);
      expect(adds(tester), isTrue);

      await tapKey(tester, 'instruction:no');
      await tapKey(tester, 'choice:addons:sauce@0');
      expect(tile(tester, 'choice:addons:sauce@0').selected, isFalse);
      expect(out('choice:addons:sauce@0'), findsOneWidget);

      await tapKey(tester, 'instruction:no');
      await tapKey(tester, 'choice:addons:sauce@0');
      await tester.tap(button('Add'));
      await tester.pumpAndSettle();
      expect(chosen.single.request.prefixes, {'addons:sauce': 'no'});
    });

    testWidgets('a word taken off one that is there leaves it there, as it always did', (tester) async {
      await pumpSheet(tester);
      for (var n = 0; n < 2; n++) {
        await tapKey(tester, 'instruction:no');
        await tapKey(tester, 'choice:addons:sauce@0');
      }
      expect(tile(tester, 'choice:addons:sauce@0').name, 'Extra sauce');
      expect(tile(tester, 'choice:addons:sauce@0').selected, isTrue);
    });

    testWidgets('the default of a question is no default while it is sold out', (tester) async {
      final t = await pumpMenu(tester);
      t.hub.marks.addAll({'spice:medium': Hub.nightOver, 'rice:white': null});
      await tester.longPress(find.text(gtc));
      await settled(tester);
      expect([
        for (final key in ['spice:medium', 'spice:mild', 'rice:white', 'rice:brown'])
          tile(tester, 'choice:$key@0').selected,
      ], everyElement(isFalse));
      expect(find.text('Choice of rice (required)'), findsOneWidget);
    });
  });

  group('in a sheet that is up while another screen marks something', () {
    late Terminal t;
    late LiveHub live;
    late PosApi api;
    late List<ChosenLine> chosen;
    late Map<String, Completer<void>> onItsWay; // by its path, what the hub answers and has not come yet
    Finder out(String key) => find.descendant(of: keyed(key), matching: find.text('86'));
    VoidCallback? add(WidgetTester tester) =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add')).onPressed;

    /// The menu on a terminal whose hub says what changes as it changes, with [open] tapped through to.
    Future<void> menuTold(WidgetTester tester, String open) async {
      t = await terminal(tester);
      live = LiveHub(t.hub);
      onItsWay = {};
      final client = MockClient.streaming((request, body) async {
        final answer = await live.handle(request, body);
        await onItsWay[request.url.path]?.future;
        return answer;
      });
      api = PosApi(t.settings, client: client, timeout: const Duration(hours: 1))..live.start();
      chosen = [];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MenuPanel(api: api, onChosen: chosen.add, by: 'Amy'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      live
        ..hello()
        ..beats();
      await tester.pumpAndSettle();
      await tester.tap(find.text(open));
      await tester.pumpAndSettle();
    }

    /// Another screen leaves the 86 board as [marks] say it, and this one is told.
    Future<void> told(WidgetTester tester, Map<String, String?> marks) async {
      t.hub.marks
        ..clear()
        ..addAll(marks);
      live.changed(topics: ['menu']);
      await settled(tester);
    }

    Future<void> finish(WidgetTester tester) async {
      await stop(tester);
      live.close();
      api.dispose();
      await tester.pump();
    }

    testWidgets('a size and a choice show it at once, and are back at once', (tester) async {
      await menuTold(tester, "Chef's Specials");
      await tester.longPress(find.text(gtc));
      await settled(tester);
      await tapKey(tester, 'choice:rice:brown@0');
      await told(tester, {'rice:brown': Hub.nightOver, 'GTC:quart': null});
      expect(tile(tester, 'choice:rice:brown@0').selected, isTrue); // lit, with its 86: it was picked
      expect(out('choice:rice:brown@0'), findsOneWidget);
      expect(out('size:GTC:quart'), findsOneWidget);
      expect(out('size:GTC:pint'), findsNothing);
      expect(find.text('Brown rice is sold out'), findsOneWidget);
      expect(add(tester), isNull);

      await told(tester, {});
      expect(out('choice:rice:brown@0'), findsNothing);
      expect(out('size:GTC:quart'), findsNothing);
      expect(find.text('Brown rice is sold out'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await settled(tester);
      expect(chosen.single.request.selections['rice'], ['rice:brown']);
      await finish(tester);
    });

    /// What stands under the total: what is wrong with the dish, a line for each.
    List<String> waits() {
      final words = keyed('price-waits-for').evaluate();
      return words.isEmpty ? const [] : (words.single.widget as Text).data!.split('\n');
    }

    /// A tap on [key], and what stands under the total before the hub has answered and after.
    Future<List<List<String>>> around(WidgetTester tester, String key) async {
      final price = onItsWay['/menu/price'] = Completer();
      await tapKey(tester, key);
      final before = waits();
      price.complete();
      onItsWay.remove('/menu/price');
      await settled(tester);
      return [before, waits()];
    }

    testWidgets('what is wrong with a dish reads the same before the hub says it and after, line for line', (
      tester,
    ) async {
      await menuTold(tester, "Chef's Specials");
      t.hub.items['GTC'] = asksRice();
      await tester.longPress(find.text(gtc));
      await settled(tester);
      for (final key in ['size:GTC:quart', 'choice:addons:sauce@0']) {
        await tapKey(tester, key);
      }
      await told(tester, {'GTC:quart': null, 'addons:sauce': null});
      // of the rice, of which nothing is picked, the hub is told nothing
      const quart = '$gtc (Quart) is sold out', sauce = 'Extra sauce is sold out', rice = 'Choose rice';
      t.hub.wrong = [quart, sauce];
      expect(await around(tester, 'choice:spice:mild@0'), [
        [quart, rice, sauce],
        [quart, rice, sauce],
      ]);
      // what it alone can know is said after that
      t.hub.wrong = [quart, sauce, 'No MSG is no longer offered with this dish'];
      expect(await around(tester, 'choice:addons:nomsg@0'), [
        [quart, rice, sauce],
        [quart, rice, sauce, 'No MSG is no longer offered with this dish'],
      ]);
      await finish(tester);
    });

    testWidgets('once the hub has answered, what is sold out is what it says is', (tester) async {
      await menuTold(tester, "Chef's Specials");
      t.hub.items['GTC'] = asksRice();
      await tester.longPress(find.text(gtc));
      await settled(tester);
      await tapKey(tester, 'choice:addons:sauce@0');
      await told(tester, {'addons:sauce': null});
      t.hub.wrong = const []; // brought back this very moment, and this screen has not heard of it yet
      const sauce = 'Extra sauce is sold out', rice = 'Choose rice';
      expect(await around(tester, 'choice:spice:mild@0'), [
        [rice, sauce],
        [rice],
      ]);
      await finish(tester);
    });

    // The hub's price says nothing of a number that is at zero: it may be asked for the line that has the last one.
    testWidgets('that the last one is sold stays there once the hub has answered, until there is one again', (
      tester,
    ) async {
      await menuTold(tester, "Chef's Specials");
      await tester.longPress(find.text(gtc));
      await settled(tester);
      await tapKey(tester, 'size:GTC:quart');
      t.hub.allSold.add('GTC:quart');
      await told(tester, {});
      const none = 'No $gtc (Quart) left';
      expect(await around(tester, 'choice:spice:mild@0'), [
        [none],
        [none],
      ]);
      expect(add(tester), isNull);
      // beside what the hub does say
      t.hub.marks['addons:sauce'] = null;
      t.hub.wrong = ['Extra sauce is sold out'];
      await tapKey(tester, 'choice:addons:sauce@0');
      await told(tester, {'addons:sauce': null});
      expect(waits(), [none, 'Extra sauce is sold out']);
      t.hub.wrong = null;
      t.hub.allSold.clear();
      await told(tester, {});
      expect(waits(), isEmpty);
      expect(add(tester), isNotNull);
      await finish(tester);
    });

    testWidgets('and so it does of a dish that was chosen on it', (tester) async {
      await menuTold(tester, 'Combination Plates');
      t.hub
        ..menu = makiMenu()
        ..items['C5'] = maki();
      await tester.longPress(find.text('Combination Plate'));
      await settled(tester);
      await tapKey(tester, 'choice:roll:SPTUNA@0');
      await tapKey(tester, 'choice:roll:SPTUNA@0');
      expect(waits(), isEmpty);
      t.hub.allSold.add('SPTUNA:roll');
      await told(tester, {});
      expect(waits(), ['No Spicy tuna roll left']);
      expect(add(tester), isNull);
      // marked by hand it is the hub's to say
      t.hub.allSold.clear();
      await told(tester, {'SPTUNA:roll': null});
      expect(waits(), isEmpty);
      await finish(tester);
    });

    testWidgets('so does the sheet of a dish that is a choice on another', (tester) async {
      await menuTold(tester, 'Combination Plates');
      await tester.longPress(find.text('Combination Plate'));
      await settled(tester);
      await hold(tester, 'choice:entree_slot:gtc@0');
      final sheet = find.byType(DishChoicesSheet);
      Finder inside(String key) => find.descendant(of: sheet, matching: keyed('choice:$key@0'));
      Future<void> tapOn(Finder button) async {
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await settled(tester);
      }

      final done = find.descendant(of: sheet, matching: find.widgetWithText(FilledButton, 'Done'));
      bool goes() => tester.widget<FilledButton>(done).onPressed != null;
      await tapOn(inside('rice:brown'));
      expect((tester.widget<ChoiceTile>(inside('rice:brown')).available, goes()), (true, true));
      await told(tester, {'rice:brown': Hub.nightOver, 'addons:sauce': null, 'SPRINGROLL:regular': null});
      expect((tester.widget<ChoiceTile>(inside('rice:brown')).available, goes()), (false, false));
      await tapOn(inside('rice:white'));
      expect(goes(), isTrue);
      await tapOn(find.descendant(of: sheet, matching: keyed('instruction:no')));
      await tapOn(inside('addons:sauce')); // what is left off need not be there
      expect(tester.widget<ChoiceTile>(inside('addons:sauce')).name, 'No Extra sauce');
      expect(goes(), isTrue);
      await tester.tap(find.descendant(of: sheet, matching: find.text('Cancel')));
      await settled(tester);
      expect(tile(tester, 'choice:side_slot:springroll@0').available, isFalse); // and the one behind it
      await finish(tester);
    });

    testWidgets('its 86 button opens on how the dish stands by then', (tester) async {
      await menuTold(tester, "Chef's Specials");
      await tester.longPress(find.text(gtc));
      await settled(tester);
      await told(tester, {'GTC:pint': Hub.nightOver});
      await tester.tap(find.byTooltip('86 $gtc'));
      await settled(tester);
      expect(allLit(tester), ['today:GTC:pint', 'onSale:GTC:quart']);
      await done(tester);
      await finish(tester);
    });

    testWidgets('a size that runs out while the dish is still on its way shows it too', (tester) async {
      await menuTold(tester, "Chef's Specials");
      final dish = onItsWay['/menu/items/GTC'] = Completer();
      Future<void> moment() async {
        for (var n = 0; n < 10; n++) {
          await tester.pump(const Duration(milliseconds: 50)); // (the sheet turns its wheel, and never settles)
        }
      }

      await tester.longPress(find.text(gtc));
      await moment();
      expect(keyed('choice:rice:brown@0'), findsNothing);
      t.hub.marks['GTC:pint'] = Hub.nightOver;
      live.changed(topics: ['menu']);
      await moment();
      dish.complete();
      await settled(tester);
      expect(keyed('choice:rice:brown@0'), findsOneWidget);
      expect(out('size:GTC:pint'), findsOneWidget);
      expect(out('size:GTC:quart'), findsNothing);
      await finish(tester);
    });

    testWidgets('once it is closed it hears nothing, and what was on its way to it is nothing to it', (tester) async {
      await menuTold(tester, "Chef's Specials");
      await tester.longPress(find.text(gtc));
      await settled(tester);
      final menu = onItsWay['/menu'] = Completer();
      await told(tester, {'GTC:pint': Hub.nightOver});
      await tester.tap(find.text('Cancel'));
      await settled(tester);
      expect(find.byType(ItemSheet), findsNothing);
      menu.complete();
      await settled(tester);
      expect(tester.takeException(), isNull);
      t.hub.requests.clear();
      await told(tester, {});
      expect(t.hub.requests, ['GET /menu?channel=pos&locale=en']); // the menu behind it, and no more
      await finish(tester);
    });

    testWidgets('an order that changed is nothing to it, and a hub that is away leaves it as it is', (tester) async {
      await menuTold(tester, "Chef's Specials");
      await tester.longPress(find.text(gtc));
      await settled(tester);
      t.hub.requests.clear();
      live.changed(orders: ['o1']);
      await settled(tester);
      expect(t.hub.requests, isEmpty);
      live
        ..changed(topics: ['menu'])
        ..down = true;
      await settled(tester);
      expect(tester.takeException(), isNull);
      expect(tile(tester, 'choice:rice:white@0').selected, isTrue);
      await finish(tester);
    });
  });

  group('in the tray under the dishes', () {
    Finder inTray(String key) => keyed(key);

    /// The tray of the maki combination, with the plate tapped.
    Future<Terminal> plate(WidgetTester tester, List<ChosenLine> chosen) async {
      final t = await pumpMenu(tester, menu: makiMenu(), chosen: chosen, open: const ['Combination Plates']);
      t.hub.items['C5'] = maki();
      await tester.tap(find.text('Combination Plate'));
      await tester.pumpAndSettle();
      expect(inTray('${asked}roll:roll:CALROLL'), findsOneWidget);
      return t;
    }

    testWidgets('a choice that is held is marked, and the tray stays with it sold out on it', (tester) async {
      final chosen = <ChosenLine>[];
      final t = await plate(tester, chosen);
      await tapKey(tester, '${asked}roll:roll:CALROLL');
      const soy = '${asked}roll:CALROLL/sauce:sauce:soy', mayo = '${asked}roll:CALROLL/sauce:sauce:spicy';
      await hold(tester, soy);
      expect(find.text('86 Soy'), findsOneWidget);
      expect(allLit(tester), ['onSale:sauce:soy']); // it stands in one group: no row for all of them
      await tapKey(tester, 'today:sauce:soy');
      expect(t.hub.boardChanges.single, {
        'target_id': 'sauce:soy',
        'status': 'sold_out',
        'until': 'tonight',
        'by': 'Amy',
      });
      await done(tester);
      expect((tile(tester, soy).available, tile(tester, mayo).available), (false, true));
      expect(tile(tester, '${asked}roll:roll:CALROLL').selected, isTrue);
      await tapKey(tester, soy);
      expect(tile(tester, soy).selected, isFalse);
      await hold(tester, soy); // held again it is brought back
      expect(allLit(tester), ['today:sauce:soy']);
      await tapKey(tester, 'onSale:sauce:soy');
      await done(tester);
      await tapKey(tester, soy);
      expect(tile(tester, soy).selected, isTrue);
      await tapKey(tester, '${asked}roll:roll:SPTUNA');
      expect(chosen.single.request.selections['roll'], ['roll:CALROLL', 'roll:SPTUNA']);
      await stop(tester);
    });

    testWidgets('a dish picked as a choice, and sold out from its own sheet, is asked again', (tester) async {
      final chosen = <ChosenLine>[];
      final t = await plate(tester, chosen);
      const tuna = '${asked}roll:roll:SPTUNA', roll = '${asked}roll:roll:CALROLL';
      await tapKey(tester, tuna);
      expect(tile(tester, tuna).groupLabel, 'Roll (1/2)');
      await hold(tester, tuna);
      await tester.tap(find.byTooltip('86 Spicy tuna roll'));
      await settled(tester);
      await tapKey(tester, 'today:SPTUNA:roll');
      await done(tester);
      expect(t.hub.boardChanges.single['target_id'], 'SPTUNA:roll');
      // lit with its 86, and it does not count: there is none
      expect((tile(tester, tuna).selected, tile(tester, tuna).available), (true, false));
      expect(tile(tester, tuna).groupLabel, 'Roll (0/2)');
      await tapKey(tester, tuna); // a tap takes it off, and adds none
      expect(tile(tester, tuna).selected, isFalse);
      await tapKey(tester, roll);
      await tapKey(tester, roll);
      expect(tile(tester, roll).name, '2x California roll');
      await tapKey(tester, '${asked}roll:CALROLL/sauce:sauce:soy');
      expect(chosen.single.request.quantities, {'roll:CALROLL': 2});
      await stop(tester);
    });

    testWidgets('a choice held in the sheet of a dish picked on it is sold out on the tray too', (tester) async {
      final t = await plate(tester, []);
      const roll = '${asked}roll:roll:CALROLL', soy = '${asked}roll:CALROLL/sauce:sauce:soy';
      await tapKey(tester, roll);
      expect(tile(tester, soy).available, isTrue);
      await hold(tester, roll);
      await hold(tester, 'choice:sauce:soy@0');
      await tapKey(tester, 'stays:sauce:soy');
      await done(tester);
      expect(t.hub.boardChanges.single, {'target_id': 'sauce:soy', 'status': 'sold_out', 'by': 'Amy'});
      await tester.tap(find.descendant(of: find.byType(DishChoicesSheet), matching: find.text('Cancel')));
      await settled(tester);
      expect((tile(tester, soy).available, tile(tester, roll).selected), (false, true));
      await stop(tester);
    });

    testWidgets('a dish on it that is sold out opens its 86 at once, and is brought back there', (tester) async {
      final t = await plate(tester, []);
      const tuna = '${asked}roll:roll:SPTUNA';
      await elsewhere(tester, t, {'SPTUNA:roll': Hub.nightOver});
      expect(tile(tester, tuna).available, isFalse);
      await hold(tester, tuna);
      expect(find.byType(DishChoicesSheet), findsNothing); // nothing can be chosen on it
      expect(allLit(tester), ['today:SPTUNA:roll']);
      await tapKey(tester, 'onSale:SPTUNA:roll');
      await done(tester);
      expect(tile(tester, tuna).available, isTrue);
      await stop(tester);
    });

    testWidgets('a size sold out at another screen is no longer the one that was picked', (tester) async {
      final chosen = <ChosenLine>[];
      final t = await pumpMenu(tester, chosen: chosen);
      t.hub.items['GTC'] = asksRice();
      await tester.tap(find.text(gtc));
      await tester.pumpAndSettle();
      await tapKey(tester, '${sized}GTC:pint');
      expect(tile(tester, '${sized}GTC:pint').selected, isTrue);
      await elsewhere(tester, t, {'GTC:pint': Hub.nightOver});
      expect((tile(tester, '${sized}GTC:pint').selected, tile(tester, '${sized}GTC:pint').available), (false, false));
      await tapKey(tester, '${asked}rice:rice:white');
      expect(chosen, isEmpty); // the size is asked again
      await tapKey(tester, '${sized}GTC:quart');
      expect(chosen.single.request.variantId, 'GTC:quart');
      expect(chosen.single.request.selections['rice'], ['rice:white']);
      await stop(tester);
    });

    testWidgets('the size that was picked stays picked while another one is sold out', (tester) async {
      final chosen = <ChosenLine>[];
      final t = await pumpMenu(tester, chosen: chosen);
      t.hub.items['GTC'] = asksRice();
      await tester.tap(find.text(gtc));
      await tester.pumpAndSettle();
      await tapKey(tester, '${sized}GTC:pint');
      await elsewhere(tester, t, {'GTC:quart': null, 'rice:brown': null});
      expect(tile(tester, '${sized}GTC:pint').selected, isTrue);
      expect(tile(tester, '${sized}GTC:quart').available, isFalse);
      expect(tile(tester, '${asked}rice:rice:brown').available, isFalse);
      await tapKey(tester, '${asked}rice:rice:white');
      expect(chosen.single.request.variantId, 'GTC:pint');
      await stop(tester);
    });

    testWidgets('a question that was answered stays, with its answer, while another is asked', (tester) async {
      final chosen = <ChosenLine>[];
      final t = await pumpMenu(tester, chosen: chosen);
      t.hub.items['GTC'] = asksRice();
      await tester.tap(find.text(gtc));
      await tester.pumpAndSettle();
      await tapKey(tester, '${asked}rice:rice:white');
      await elsewhere(tester, t, {'rice:brown': null});
      expect(tile(tester, '${asked}rice:rice:white').selected, isTrue);
      expect(tile(tester, '${asked}rice:rice:brown').available, isFalse);
      await tapKey(tester, '${sized}GTC:pint');
      expect(chosen.single.request.selections['rice'], ['rice:white']);
      await stop(tester);
    });

    testWidgets('a question whose default ran out at another screen is asked', (tester) async {
      final chosen = <ChosenLine>[];
      final t = await pumpMenu(tester, chosen: chosen);
      await tester.tap(find.text(gtc));
      await tester.pumpAndSettle();
      expect(keyed('${asked}rice:rice:brown'), findsNothing); // the white rice comes by itself
      await elsewhere(tester, t, {'rice:white': Hub.nightOver});
      expect(tile(tester, '${asked}rice:rice:white').available, isFalse);
      await tapKey(tester, '${sized}GTC:pint');
      expect(chosen, isEmpty);
      await tapKey(tester, '${asked}rice:rice:brown');
      expect(chosen.single.request.selections['rice'], ['rice:brown']);
      await stop(tester);
    });
  });

  group('on a line of the check', () {
    Map<String, dynamic> line({int qty = 2}) => {
      'item': '$gtc (Quart)',
      'qty': qty,
      'seat': 1,
      'course': '2',
      'status': 'active',
      'fired': false,
      'note': '',
      'request': {
        'variant_id': 'GTC:quart',
        'entry_id': 'dinner:87',
        'selections': [
          {'group_id': 'addons', 'option_id': 'addons:shrimp'},
          {'group_id': 'rice', 'option_id': 'rice:brown'},
        ],
      },
      'priced': {
        'item': 'GTC',
        'entry_id': 'dinner:87',
        'variant_id': 'GTC:quart',
        'name': '$gtc (Quart)',
        'unit_price': '23.45',
      },
    };

    /// The check of a table with [line] on it ([sold] instead, if given), the brown rice out since ([marks]), and
    /// the line opened.
    Future<Terminal> pumpLine(
      WidgetTester tester, {
      int qty = 2,
      Map<String, String?>? marks,
      Map<String, dynamic>? sold,
      void Function(Hub hub)? hub,
    }) async {
      final t = await terminal(tester);
      tester.view.physicalSize = const Size(1100, 1400);
      final it = sold ?? line(qty: qty);
      hub?.call(t.hub);
      t.hub
        ..marks.addAll(marks ?? {'rice:brown': Hub.nightOver})
        ..orders.add({
          'order_id': 'o1',
          'status': 'open',
          'fields': {'table': '12', 'guests': 2, 'order_type': 'dine_in'},
          'lines': {'L1': it},
          'fired': <String, dynamic>{},
        });
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(it['item'] as String));
      await settled(tester);
      expect(find.byType(ItemSheet), findsOneWidget);
      return t;
    }

    Finder inSheet(String words) => find.descendant(of: find.byType(ItemSheet), matching: find.textContaining(words));
    Finder update() => find.widgetWithText(FilledButton, 'Update');
    bool updates(WidgetTester tester) => tester.widget<FilledButton>(update()).onPressed != null;
    Future<void> more(WidgetTester tester, IconData sign) async {
      await tester.ensureVisible(find.byIcon(sign).last);
      await tester.tap(find.byIcon(sign).last);
      await settled(tester);
    }

    testWidgets('its note can change, and it stands at the price it was sold at', (tester) async {
      final t = await pumpLine(tester);
      expect(tile(tester, 'choice:rice:brown@0').selected, isTrue);
      expect(tile(tester, 'choice:rice:brown@0').available, isFalse);
      expect(find.text('Brown rice is sold out'), findsNothing);
      expect(inSheet('46.90'), findsOneWidget); // two at 23.45, and not at the 26.95 of today
      expect(updates(tester), isTrue);
      await tester.enterText(keyed('line-note'), 'well done');
      await settled(tester);
      await tester.tap(update());
      await tester.pumpAndSettle();
      final ops = t.hub.opsFor('o1');
      expect([for (final op in ops) op['kind']], ['void_line', 'add_line']);
      final again = dataOf(ops.last);
      expect((again['replaces'], again['qty'], again['note']), ('L1', 2, 'well done'));
      expect(again['request'], line()['request']); // word for word as it was: the hub goes by that
      await stop(tester);
    });

    testWidgets('a dish chosen on it that was sold as it comes is sent as it was', (tester) async {
      final plate = fixture('item_c5');
      (plate['groups'] as List).addAll(maki()['groups'] as List);
      final request = {
        'variant_id': 'C5:regular',
        'selections': [
          {'group_id': 'entree_slot', 'option_id': 'entree_slot:gtc'}, // and no word of the rice it comes with
          {'group_id': 'side_slot', 'option_id': 'side_slot:eggroll'},
          {'group_id': 'rice_slot', 'option_id': 'rice_slot:pfr'},
          {
            'group_id': 'roll',
            'option_id': 'roll:CALROLL',
            'children': [
              {'group_id': 'sauce', 'option_id': 'sauce:soy'},
            ],
          },
          {'group_id': 'roll', 'option_id': 'roll:SPTUNA'},
        ],
      };
      final t = await pumpLine(
        tester,
        marks: {'sauce:soy': null},
        sold: {
          ...line(qty: 1),
          'item': 'Combination Plate',
          'request': request,
          'priced': {'item': 'C5', 'variant_id': 'C5:regular', 'name': 'Combination Plate', 'unit_price': '14.50'},
        },
        hub: (hub) => hub
          ..menu = makiMenu()
          ..items['C5'] = plate,
      );
      expect(t.hub.priced.last['selections'], isNot(request['selections'])); // the sheet shows it with its rice
      await tester.enterText(keyed('line-note'), 'no MSG');
      await settled(tester);
      await tester.tap(update());
      await tester.pumpAndSettle();
      expect(dataOf(t.hub.opsFor('o1').last)['request'], request);
      await stop(tester);
    });

    testWidgets('a choice held in its sheet is marked, by whoever is at the check', (tester) async {
      final t = await pumpLine(tester, marks: const {});
      await hold(tester, 'choice:rice:white@0');
      await tapKey(tester, 'today:rice:white');
      expect(t.hub.boardChanges.single['by'], 'Mike');
      await done(tester);
      expect(tile(tester, 'choice:rice:white@0').available, isFalse);
      await stop(tester);
    });

    testWidgets('fewer of it is fine, and one more is not', (tester) async {
      final t = await pumpLine(tester);
      await more(tester, Icons.add);
      expect(find.text('Brown rice is sold out'), findsOneWidget);
      expect(updates(tester), isFalse);
      await more(tester, Icons.remove);
      expect(find.text('Brown rice is sold out'), findsNothing);
      await more(tester, Icons.remove);
      expect(updates(tester), isTrue);
      await tester.tap(update());
      await tester.pumpAndSettle();
      expect(dataOf(t.hub.opsFor('o1').last)['qty'], 1);
      await stop(tester);
    });

    testWidgets('made another way it is a new dish, and there is no brown rice for it', (tester) async {
      await pumpLine(tester);
      await tapKey(tester, 'choice:addons:sauce@0');
      expect(find.text('Brown rice is sold out'), findsOneWidget);
      expect(updates(tester), isFalse);
      await oneFewer(tester, 'choice:addons:sauce@0'); // taken off again: as it was
      expect(find.text('Brown rice is sold out'), findsNothing);
      expect(updates(tester), isTrue);
      // off and on again, the shrimp is the same shrimp, though it was tapped last
      await oneFewer(tester, 'choice:addons:shrimp@0');
      expect(updates(tester), isFalse);
      await tapKey(tester, 'choice:addons:shrimp@0');
      expect(updates(tester), isTrue);
      // and with the white rice it is a dish the kitchen can make
      await tapKey(tester, 'choice:addons:sauce@0');
      await tapKey(tester, 'choice:rice:white@0');
      expect(updates(tester), isTrue);
      await stop(tester);
    });

    // The last one of a dish is on this very check. Changed, it gives itself back first, and the hub takes it; its tile
    // says 86 all the same.
    group('that has the last one of a dish', () {
      /// What stands under the total: what is wrong with the line, or nothing.
      List<String> waits() => [
        for (final words in keyed('price-waits-for').evaluate()) ...(words.widget as Text).data!.split('\n'),
      ];

      /// Another rice: nothing is wrong with the line, neither in the first frame nor once the hub has answered, or has
      /// not; and then it goes.
      Future<Map<String, dynamic>> changed(WidgetTester tester, Terminal t) async {
        expect([...waits(), updates(tester)], [true]);
        await tester.ensureVisible(keyed('choice:rice:white@0'));
        await tester.pumpAndSettle();
        await tester.tap(keyed('choice:rice:white@0'));
        await tester.pump();
        expect([...waits(), updates(tester)], [true]);
        await settled(tester);
        expect([...waits(), updates(tester)], [true]);
        await tester.tap(update());
        await tester.pumpAndSettle();
        final ops = [...t.hub.opsFor('o1'), ...t.outbox.pendingOps];
        expect([for (final op in ops) op['kind']], ['void_line', 'add_line']);
        return dataOf(ops.last);
      }

      List<Object?> picked(Map<String, dynamic> line) => [
        for (final pick in (line['request'] as Map)['selections'] as List) (pick as Map)['option_id'],
      ];

      testWidgets('it can be made another way', (tester) async {
        final t = await pumpLine(tester, marks: const {}, hub: (hub) => hub.allSold.add('GTC:quart'));
        expect(tile(tester, 'size:GTC:quart').available, isFalse);
        final again = await changed(tester, t);
        expect([again['replaces'], ...picked(again)], ['L1', 'addons:shrimp', 'rice:white', 'spice:medium']);
        await stop(tester);
      });

      /// The dish with its quart out, by the [left] it says: null as a device saved it before there was a number.
      Map<String, dynamic> dish(int? left) {
        final dish = fixture('item_gtc');
        ((dish['variants'] as List)[1] as Map)
          ..['status'] = 'sold_out'
          ..['left'] = left;
        return dish;
      }

      for (final (how, menu, left) in [
        ('', lastQuartSold, 0),
        (', where the dish was saved before there was a number', lastQuartSold, null),
        (', where the menus were read before it was sold', () => fixture('menu'), 0),
      ]) {
        testWidgets('and so it can with no hub in reach$how', (tester) async {
          final t = await pumpLine(
            tester,
            marks: const {},
            hub: (hub) => hub
              ..menu = menu()
              ..items['GTC'] = dish(left),
          );
          t.hub.down = true;
          final again = await changed(tester, t);
          expect([again['replaces'], ...picked(again)], ['L1', 'addons:shrimp', 'rice:white', 'spice:medium']);
          await stop(tester);
          t.outbox.dispose();
        });
      }

      testWidgets('of a dish that was chosen on it too', (tester) async {
        final asked = [...maki()['groups'] as List, (fixture('item_gtc')['groups'] as List)[1]]; // and a rice with it
        final t = await pumpLine(
          tester,
          marks: const {},
          sold: {
            ...line(qty: 1),
            'item': 'Combination Plate',
            'request': {
              'variant_id': 'C5:regular',
              'selections': [
                {'group_id': 'roll', 'option_id': 'roll:SPTUNA', 'qty': 2},
                {'group_id': 'rice', 'option_id': 'rice:brown'},
              ],
            },
            'priced': {'item': 'C5', 'variant_id': 'C5:regular', 'name': 'Combination Plate', 'unit_price': '14.50'},
          },
          hub: (hub) => hub
            ..menu = makiMenu()
            ..items['C5'] = {...maki(), 'groups': asked}
            ..allSold.add('SPTUNA:roll'),
        );
        expect(tile(tester, 'choice:roll:SPTUNA@0').available, isFalse);
        t.hub.down = true;
        expect(picked(await changed(tester, t)), ['roll:SPTUNA', 'rice:white']);
        await stop(tester);
        t.outbox.dispose();
      });

      testWidgets('but not one that somebody marked', (tester) async {
        final t = await pumpLine(tester, marks: {'GTC:quart': Hub.nightOver});
        t.hub.down = true;
        await tapKey(tester, 'choice:rice:white@0');
        expect([...waits(), updates(tester)], ['$gtc (Quart) is sold out', false]);
        await stop(tester);
        t.outbox.dispose();
      });
    });

    testWidgets('a line whose choices are all there goes at the price of today, as it did', (tester) async {
      final t = await pumpLine(tester, marks: const {});
      expect(inSheet('53.90'), findsOneWidget);
      await tester.tap(update());
      await tester.pumpAndSettle();
      expect(dataOf(t.hub.opsFor('o1').last)['replaces'], 'L1');
      await stop(tester);
    });
  });

  group('a drink had again', () {
    LineRequest drink(List<Map<String, dynamic>> picks) =>
        LineRequest.fromJson({'variant_id': 'GIN:glass', 'selections': picks});

    test(
      'needs its size and every choice on it, down through the dishes chosen on it, but not what it goes without',
      () {
        expect(
          needsOf(
            drink([
              {'group_id': 'mix', 'option_id': 'mix:tonic'},
              {'group_id': 'fruit', 'option_id': 'fruit:lime', 'prefix': 'no'},
              {
                'group_id': 'side',
                'option_id': 'side:nuts',
                'prefix': 'extra',
                'children': [
                  {'group_id': 'salt', 'option_id': 'salt:plain'},
                  {'group_id': 'salt', 'option_id': 'salt:chili', 'prefix': 'no'},
                ],
              },
            ]),
          ),
          ['GIN:glass', 'mix:tonic', 'side:nuts', 'salt:plain'],
        );
        expect(needsOf(drink(const [])), ['GIN:glass']);
      },
    );

    test('goes by what the menus have sold out, sizes and choices', () {
      final menu = fixture('menu');
      for (final option in menu['choices'] as List) {
        if (option['option_id'] == 'rice:none') option['status'] = 'sold_out';
      }
      expect(soldOutOf(Menus.fromJson(menu)), {'rice:none'});
    });
  });

  group('with no hub in reach', () {
    final gtcNow = ItemDetail.fromJson(fixture('item_gtc'));

    test('this screen prices a dish itself, and says what is sold out on it as the hub would', () {
      final detail = markedDish(gtcNow, {'rice:brown': false, 'addons:sauce': false, 'addons:shrimp': false});
      List<String> problems(Map<String, String> words) => localPrice(
        gtc,
        detail.variants,
        detail,
        LineRequest(
          variantId: 'GTC:pint',
          selections: {
            'rice': ['rice:brown'],
            'addons': ['addons:sauce', 'addons:shrimp'],
          },
          prefixes: words,
        ),
      ).problems;
      // the sauce was picked first, so it is said first
      expect(problems({}), ['Brown rice is sold out', 'Extra sauce is sold out', 'Add shrimp is sold out']);
      expect(problems({'addons:sauce': 'no', 'addons:shrimp': 'extra'}), [
        'Brown rice is sold out',
        'Add shrimp is sold out',
      ]);
    });

    test('a size is said by its own name, and nothing is said of one this screen does not have', () {
      final detail = markedDish(gtcNow, {'GTC:pint': false, 'GTC:lunch': false});
      List<String> problems(String size) => localPrice(
        gtc,
        detail.variants,
        detail,
        LineRequest(
          variantId: size,
          selections: {
            'rice': ['rice:white'],
          },
        ),
      ).problems;
      expect(detail.variants.first.available, isFalse);
      expect(problems(detail.variants.first.variantId), ['$gtc is sold out']);
      expect(problems('GTC:family'), isEmpty); // not the first size's word for it: the hub knows
    });

    test('a dish laid over with what ran out keeps everything else it was read with', () {
      // A dish is copied to be marked, field by field. The picks a group gives free came to the one class while the
      // copy was written beside it, and three extras with two of them free cost all three on every dish copied.
      final read = File('lib/menu.dart').readAsStringSync(), copied = File('lib/eighty_six.dart').readAsStringSync();
      for (final name in const ['VariantOffer', 'OptionDetail', 'GroupDetail', 'ItemDetail']) {
        final takes = RegExp('  const $name\\(\\{(.*?)\\}\\);', dotAll: true).firstMatch(read)!.group(1)!;
        final fields = {for (final field in RegExp(r'this\.(\w+)').allMatches(takes)) field.group(1)!};
        expect(fields.length, greaterThan(5), reason: name);
        final at = copied.indexOf(RegExp('(=> |  )$name\\('));
        expect(at, isNonNegative, reason: name);
        // up to where the call ends, and without what stands inside another one
        var depth = 1;
        final call = StringBuffer();
        for (final letter in copied.substring(copied.indexOf('(', at) + 1).split('')) {
          if (')]}'.contains(letter)) depth -= 1;
          if (depth == 0) break;
          if (depth == 1) call.write(letter);
          if ('([{'.contains(letter)) depth += 1;
        }
        final given = {for (final field in RegExp(r'(\w+):').allMatches('$call')) field.group(1)!};
        expect(given, fields, reason: '$name, as lib/eighty_six.dart copies it');
      }
    });

    test('the picks a group gives free stay free on it', () {
      final dish = fixture('item_gtc');
      ((dish['groups'] as List)[2] as Map)['free_count'] = 1;
      final detail = ItemDetail.fromJson(dish);
      final request = LineRequest(
        variantId: 'GTC:quart',
        selections: {
          'rice': ['rice:white'],
          'addons': ['addons:shrimp', 'addons:sauce'],
        },
      );
      for (final one in [
        detail,
        markedDish(detail, const {}),
        markedDish(detail, {'rice:brown': false}),
      ]) {
        expect(localPrice(gtc, one.variants, one, request).unitPrice, '25.45'); // the sauce alone is charged
      }
    });

    test('one inside a dish that was chosen is said too', () {
      final plate = markedDish(ItemDetail.fromJson(fixture('item_c5')), {'rice:white': false});
      final request = LineRequest(variantId: 'C5:regular');
      fillDefaults(plate.groups, request);
      request.nested['entree_slot:gtc']!.selections['rice'] = ['rice:white'];
      expect(localPrice('Plate', plate.variants, plate, request).problems, ['White rice is sold out']);
      // it is no question that waits for an answer, and the plate cannot go on the check with it
      expect(choicesMissing(plate.groups, request), isEmpty);
      expect(choicesWrong(plate.groups, request), ['White rice is sold out']);
      request.nested['entree_slot:gtc']!.selections['rice'] = [];
      expect(choicesMissing(plate.groups, request), ["Choose rice for $gtc"]);
      expect(choicesWrong(plate.groups, request), ["Choose rice for $gtc"]);
    });

    test('and of the last one sold, however deep it was chosen, as a new dish has it and a line that has that one', () {
      final soup = {...(maki()['groups'] as List).single as Map<String, dynamic>, 'min_select': 1, 'name': 'Side'};
      final inside = {
        'item': 'PUPU',
        'name': 'Pu pu platter',
        'variants': maki()['variants'],
        'groups': [
          {
            'group_id': 'part',
            'name': 'Part',
            'min_select': 1,
            'options': [
              {
                'option_id': 'part:c5',
                'name': 'Combination Plate',
                'linked_item': 'C5',
                'linked_variant': 'C5:regular',
                'groups': [soup],
              },
            ],
          },
        ],
      };
      final platter = markedDish(ItemDetail.fromJson(inside), {'SPTUNA:roll': false});
      final request = LineRequest(
        variantId: 'C5:regular',
        selections: {
          'part': ['part:c5'],
        },
        nested: {
          'part:c5': Choices(
            selections: {
              'roll': ['roll:SPTUNA'],
            },
          ),
        },
      );
      List<String> said(Set<String> allSold, {required bool rung}) =>
          localPrice('Platter', platter.variants, platter, request, allSold: allSold, rung: rung).problems;
      expect(said({'SPTUNA:roll'}, rung: false), ['No Spicy tuna roll left']);
      expect(said({'SPTUNA:roll'}, rung: true), isEmpty);
      for (final rung in [false, true]) {
        expect(said({'CALROLL:roll'}, rung: rung), ['Spicy tuna roll is sold out']);
      }
    });

    /// A device with its own copies, whose hub answers until [down]: [clock] is the hub's.
    Future<(PosApi, void Function(DateTime clock, {bool down}))> device(Map<String, dynamic> Function() menu) async {
      final folder = await Directory.systemTemp.createTemp('pos_read_cache');
      addTearDown(() => removed(folder));
      var away = false;
      final cache = await ReadCache.open(folder);
      final api = _Clocked(
        Settings(device: 't1', endpoints: ['http://hub:8000']),
        cache: cache,
        timeout: const Duration(milliseconds: 200),
        client: MockClient((request) async {
          if (away) throw http.ClientException('connection refused', request.url);
          final body = switch (request.url.path) {
            '/menu' => {...menu(), 'revision': 3},
            '/menu/items/GTC' => fixture('item_gtc'),
            _ => null,
          };
          if (body == null) return http.Response('{}', 404);
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
        }),
      );
      addTearDown(cache.settled);
      return (
        api,
        (DateTime clock, {bool down = false}) {
          away = down;
          api.clock = clock.millisecondsSinceEpoch;
        },
      );
    }

    /// The sample menu with the brown rice out for the night, the white until somebody brings it back.
    Map<String, dynamic> tonight() {
      final menu = fixture('menu');
      for (final option in menu['choices'] as List) {
        if (option['option_id'] == 'rice:brown') option.addAll({'status': 'sold_out', 'until': Hub.nightOver});
        if (option['option_id'] == 'rice:white') option.addAll({'status': 'sold_out'});
      }
      return menu;
    }

    test('what was out for the night is back on sale in the morning, though no hub says so', () async {
      final over = DateTime.parse(Hub.nightOver);
      final (api, at) = await device(tonight);
      at(over.subtract(const Duration(hours: 5)));
      expect((await api.menus()).$2.onSale['rice:brown'], isFalse);

      at(over.subtract(const Duration(minutes: 1)), down: true);
      expect((await api.menus()).$2.onSale['rice:brown'], isFalse);
      at(over, down: true);
      final morning = (await api.menus()).$2;
      expect((morning.onSale['rice:brown'], morning.onSale['rice:white']), (true, false));
      expect(morning.places('rice:brown').first.until, isNull);
    });

    test('a dish saved before something ran out has it sold out, and back when that is over', () async {
      final over = DateTime.parse(Hub.nightOver);
      final (api, at) = await device(tonight);
      at(over.subtract(const Duration(hours: 5)));
      bool brown(ItemDetail dish) =>
          dish.groups[1].options.firstWhere((option) => option.optionId == 'rice:brown').available;
      // (the pretend hub's dish never says it is out: on the device the menus do)
      expect(brown(await api.item('GTC', entryId: 'dinner:87')), isTrue);
      await api.menus();
      at(over.subtract(const Duration(hours: 1)), down: true);
      expect(brown(await api.item('GTC', entryId: 'dinner:87')), isFalse);
      // an entry of it that was never read is read from the one that was
      expect(brown(await api.item('GTC', entryId: 'lunch:87')), isFalse);
      at(over, down: true);
      await api.menus();
      expect(brown(await api.item('GTC', entryId: 'dinner:87')), isTrue);
      expect(brown(await api.item('GTC', entryId: 'lunch:87')), isTrue);
    });

    test('of what the last one is sold it knows from the menus too, until the night is over', () async {
      final over = DateTime.parse(Hub.nightOver);
      final (api, at) = await device(lastQuartSold);
      at(over.subtract(const Duration(hours: 5)));
      expect(api.allSold, isEmpty);
      await api.item('GTC', entryId: 'dinner:87');
      await api.menus();
      expect(api.allSold, {'GTC:quart'});

      at(over.subtract(const Duration(hours: 1)), down: true);
      await api.menus();
      expect(api.allSold, {'GTC:quart'});
      // the dish as it was saved says nothing of a number
      final dish = await api.item('GTC', entryId: 'dinner:87');
      expect((dish.variants[1].available, dish.variants[1].left), (false, null));
      final quart = LineRequest(
        variantId: 'GTC:quart',
        selections: {
          'rice': ['rice:white'],
        },
      );
      String said({required bool rung}) =>
          localPrice(gtc, dish.variants, dish, quart, allSold: api.allSold, rung: rung).problems.join();
      expect((said(rung: false), said(rung: true)), ('No $gtc left', ''));

      at(over, down: true);
      await api.menus();
      expect(api.allSold, isEmpty);
    });
  });
}

/// A terminal whose hub's clock a test sets.
class _Clocked extends PosApi {
  _Clocked(super.settings, {super.client, super.cache, super.timeout});

  int clock = 0;

  @override
  int nowMs() => clock;
}
