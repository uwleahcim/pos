import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/screens/aim_from_sold.dart';
import 'package:pos_app/screens/dish_cost_dialog.dart';
import 'package:pos_app/screens/menu_costs.dart' show notAnAmountWords;
import 'package:pos_app/screens/menu_editor.dart' show leavesOfAPriceTyped;
import 'package:pos_app/screens/not_read.dart';
import 'package:pos_app/settings.dart';

import 'dish_aim_button_test.dart' as dish;
import 'dish_apart_test.dart' as apart;
import 'dishes_report_test.dart' as sold;
import 'food_cost_weeks_test.dart' as weeks;
import 'hub.dart';
import 'menu_editor_test.dart' show row;
import 'powers_test.dart' show typePin;
import 'restaurant_aim_button_test.dart' show nothingKept;

/// A dish's cost from Dishes sold (docs/cost-per-dish.md, "A dish's cost from Dishes sold"): a dish the menu
/// shows opens to a button, "Cost to make", that types what one of it costs right there, behind a manager's
/// PIN, a line for each size the menu has of it, in the box the page of every cost has. It is the menu
/// editor's own save of those sizes and nothing else. These tests are about the button, the box it opens,
/// who is asked for a PIN and when, what is read and what is sent, what the screen does once the hub kept
/// it, and that nothing moves while somebody types.

Finder key(String name) => find.byKey(ValueKey(name));

Map<String, dynamic> item(String code, String name, String category, {bool asksPrice = false}) => row(code, {
  'code': code,
  'category': category,
  'names': {'en': name},
  'station': null,
  'active': true,
  'sort': 0,
  if (asksPrice) 'attrs': {'asks_price': true},
});

Map<String, dynamic> size(
  String item,
  String code,
  String name,
  String price, {
  String? cost,
  int sort = 0,
  bool active = true,
}) => row('$item:$code', {
  'id': '$item:$code',
  'item': item,
  'code': code,
  'names': {'en': name},
  'base_price': price,
  'cost': cost,
  'sort': sort,
  'active': active,
});

/// The menu of the week of `dish_apart_test.dart` as the hub says it to whoever may edit it: the dishes of
/// these tests, each with the sizes it has and what a manager typed that one of each costs.
Map<String, dynamic> menu({int revision = 7}) => {
  'revision': revision,
  'errors': <Object>[],
  'warnings': <Object>[],
  'catalog': {
    'item': [
      item('EGGROLL', 'Egg roll', 'sides'),
      item('GTC', "General Tso's Chicken", 'chefs'),
      item('DRAGON', 'Dragon roll', 'rolls'),
      item('WINGS', 'Chicken wings', 'sides'),
      item('OPEN', 'Open Food', 'chefs', asksPrice: true),
      item('MAITAI', 'Mai Tai', 'cocktails'),
    ],
    'variant': [
      size('EGGROLL', 'regular', 'Regular', '3.50', cost: '0.50'),
      size('GTC', 'pint', 'Pint', '13.95'),
      size('GTC', 'quart', 'Quart', '15.95', cost: '5.00', sort: 1),
      size('DRAGON', 'regular', 'Regular', '15.95'),
      size('WINGS', 'regular', 'Regular', '12.95', cost: '6.50'),
      size('OPEN', 'regular', 'Regular', '0.00'),
      size('MAITAI', 'regular', 'Regular', '12.00'),
    ],
  },
};

/// The sizes of [menu] in a hub's answer.
List<Map<String, dynamic>> sizesOf(Map<String, dynamic> menu) =>
    ((menu['catalog'] as Map)['variant'] as List).cast<Map<String, dynamic>>();

/// Dishes sold on the week of `dish_apart_test.dart` (the restaurant aims for 30%, the wings for their own
/// 45%), on a hub whose menu is [menu]. With [edits] the screen was opened with a manager's session.
Future<sold.Dishes> pumpCosts(
  WidgetTester tester, {
  bool edits = true,
  String token = 'tok-admin',
  Map<String, dynamic>? of,
  Size size = const Size(1100, 3600),
  double scale = 1,
  bool dark = false,
  void Function(Hub hub)? before,
}) => dish.pumpAims(
  tester,
  edits: edits,
  token: token,
  week: of ?? apart.apartWeek(),
  size: size,
  scale: scale,
  dark: dark,
  before: (hub) {
    hub.adminMenu = menu();
    before?.call(hub);
  },
);

/// Opens a dish where it is closed, and taps the button for what it costs to make.
Future<void> costOf(WidgetTester tester, String id) async {
  if (key('dish-cost:$id').evaluate().isEmpty) await weeks.openDish(tester, id, weeks: false);
  await sold.tapKey(tester, 'dish-cost:$id');
}

TextField boxOf(WidgetTester tester, String size) => tester.widget<TextField>(key('dish-cost-box/$size'));

/// What the box of a size holds.
String holds(WidgetTester tester, String size) => boxOf(tester, size).controller!.text;

/// What a line of words says, whether it is one piece or two.
String wordsOf(WidgetTester tester, String name) {
  final text = tester.widget<Text>(key(name));
  return text.data ?? text.textSpan!.toPlainText();
}

/// What the line beside the box of a size says: what it leaves, or that the box holds no amount.
String leaves(WidgetTester tester, String size) => wordsOf(tester, 'dish-cost-leaves/$size');

/// What the line under the boxes says, and whether in the colour of a mistake.
(String, bool) said(WidgetTester tester) {
  final text = tester.widget<Text>(key('dish-cost-said'));
  final context = tester.element(key('dish-cost-said'));
  return (text.data ?? '', text.style?.color == Theme.of(context).colorScheme.error);
}

Future<void> type(WidgetTester tester, String size, String text) async {
  await tester.enterText(key('dish-cost-box/$size'), text);
  await tester.pump();
}

Future<void> save(WidgetTester tester) async {
  await tester.tap(key('dish-cost-save'));
  await tester.pumpAndSettle();
}

Future<void> cancel(WidgetTester tester) async {
  await tester.tap(find.text('Cancel'));
  await tester.pumpAndSettle();
}

bool canSave(WidgetTester tester) => tester.widget<FilledButton>(key('dish-cost-save')).onPressed != null;

/// What the box says of a menu that could not be read, and its Try again.
String notReadWords(WidgetTester tester) => tester.widget<NotRead>(find.byType(NotRead)).words;
Future<void> askAgain(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(OutlinedButton, 'Try again'));
  await tester.pumpAndSettle();
}

/// What the bar at the foot of the screen says once a cost is kept; null where there is none.
String? saved(WidgetTester tester) => key('dish-cost-saved').evaluate().isEmpty
    ? null
    : tester.widget<Text>(find.descendant(of: key('dish-cost-saved'), matching: find.bySubtype<Text>())).data;

/// Where the box of a size and the buttons stand, and how big the whole box is: what must not move while
/// somebody types, whatever the lines beside the boxes and under them come to say.
(Rect, Rect, Size) stands(WidgetTester tester, String size) => (
  tester.getRect(key('dish-cost-box/$size')),
  tester.getRect(key('dish-cost-save')),
  tester.getSize(find.byType(AlertDialog)),
);

/// The sizes a save put, each with the cost it was sent with.
List<(String, String?)> put(Map<String, dynamic> sent) => [
  for (final change in (sent['changes'] as List).cast<Map<String, dynamic>>())
    ((change['data'] as Map)['id'] as String, (change['data'] as Map)['cost'] as String?),
];

/// What the note at the foot says of the button.
const noted =
    ' A dish the menu shows opens to "Cost to make" and "Price": with a manager\'s PIN what one of it costs '
    'you, and what it sells for, is typed right here, for each of its sizes.';

const about =
    'What one of it costs you to make, in dollars and cents: the food in it, and whatever else you count. It '
    'changes no price.';

const says = 'Empty is not known: left out of the cost figures, never counted as free.';

void main() {
  group('the words of the bar', () {
    test('a dish of one size says its cost, one of several how many of them have one', () {
      expect(costKeptWords('Egg roll', (sizes: 1, costed: 1, only: '0.55')), r'Egg roll costs $0.55 to make now');
      expect(costKeptWords('Egg roll', (sizes: 1, costed: 0, only: null)), 'Egg roll has no cost typed now');
      expect(
        costKeptWords('Lo mein', (sizes: 2, costed: 2, only: null)),
        'Lo mein: a cost for each of its 2 sizes now',
      );
      expect(costKeptWords('Lo mein', (sizes: 3, costed: 1, only: null)), 'Lo mein: a cost for 1 of its 3 sizes now');
      expect(costKeptWords('Lo mein', (sizes: 3, costed: 0, only: null)), 'Lo mein has no cost typed now');
    });
  });

  group('the button', () {
    testWidgets('stands after the other two under a dish the menu shows, with a cost or without', (tester) async {
      await pumpCosts(tester);
      for (final id in ['EGGROLL', 'DRAGON']) {
        await weeks.openDish(tester, id, weeks: false);
        final own = tester.getRect(key('dish-aim:$id')), cost = tester.getRect(key('dish-cost:$id'));
        // (beside it where there is room, under it where there is not)
        expect(cost.top == own.top ? cost.left >= own.right - 0.01 : cost.top >= own.bottom, isTrue, reason: id);
        expect(
          tester.widget<Text>(find.descendant(of: key('dish-cost:$id'), matching: find.bySubtype<Text>())).data,
          'Cost to make',
          reason: id,
        );
      }
      expect(weeks.said(tester, 'dishes-note'), contains(noted));
      await stop(tester);
    });

    testWidgets('is not there for a dish the menu shows no more', (tester) async {
      final week = apart.apartWeek();
      // (the Mai Tai is still known to the hub, and on no menu now)
      (week['dishes'] as List).cast<Map<String, dynamic>>().firstWhere((row) => row['item'] == 'MAITAI')['on_menu'] =
          false;
      await pumpCosts(tester, of: week);
      await weeks.openDish(tester, 'MAITAI', weeks: false);
      expect(key('dish-weeks:MAITAI'), findsOneWidget);
      expect(key('dish-cost:MAITAI'), findsNothing);
      // and one the hub knows by its name alone does not open at all
      expect(key('dish-row:gone:Scallion pancake'), findsOneWidget);
      expect(key('dish-cost:gone:Scallion pancake'), findsNothing);
      await stop(tester);
    });

    testWidgets('where the menu shows none of the dishes that sold, the note says nothing of it', (tester) async {
      final week = apart.apartWeek();
      for (final row in (week['dishes'] as List).cast<Map<String, dynamic>>()) {
        row['on_menu'] = false;
      }
      await pumpCosts(tester, of: week);
      expect(find.byWidgetPredicate((widget) => '${widget.key}'.contains('dish-cost:')), findsNothing);
      final note = weeks.said(tester, 'dishes-note');
      expect(note.contains('Cost to make'), isFalse);
      expect(note.contains(noted), isFalse);
      await stop(tester);
    });

    testWidgets('is there before any cost is typed and before anything is aimed for', (tester) async {
      await pumpCosts(tester, of: sold.week(), before: (hub) => hub.foodCost = nothingKept());
      await weeks.openDish(tester, 'DRAGON', weeks: false);
      expect(key('dish-cost:DRAGON'), findsOneWidget);
      // the button for a number of its own waits for something to be aimed for, as before
      expect(key('dish-aim:DRAGON'), findsNothing);
      expect(key('restaurant-aim'), findsNothing);
      final note = weeks.said(tester, 'dishes-note');
      expect(note, contains(noted));
      expect(note.contains('aim'), isFalse);
      await stop(tester);
    });
  });

  group('a manager\'s session', () {
    testWidgets('opens the box at once, with no PIN: the dish, a line for its size, and what it costs', (tester) async {
      final d = await pumpCosts(tester);
      await costOf(tester, 'EGGROLL');
      expect(find.text('Manager PIN'), findsNothing);
      expect(d.t.hub.pins, isEmpty);
      // the menu was read once, with the screen's own session
      expect(d.t.hub.adminMenuAuths, ['Bearer tok-admin']);
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('Cost to make')), findsOneWidget);
      expect((weeks.said(tester, 'dish-cost-name'), weeks.said(tester, 'dish-cost-about')), ('Egg roll', about));
      expect(find.text(r'Regular · $3.50'), findsOneWidget);
      expect(holds(tester, 'EGGROLL:regular'), '0.50');
      // (what stands in a cost's box is entered as the device does it: nothing is asked of it)
      expect(boxOf(tester, 'EGGROLL:regular').selectAllOnFocus, isNull);
      expect(boxOf(tester, 'EGGROLL:regular').controller!.selection.isCollapsed, isTrue);
      // (an empty box says what it is for)
      expect(boxOf(tester, 'EGGROLL:regular').decoration?.hintText, 'Cost');
      expect(leaves(tester, 'EGGROLL:regular'), r'Leaves $3.00 · food cost 14.3%');
      expect(said(tester), (says, false));
      expect(canSave(tester), isTrue);
      await stop(tester);
    });

    testWidgets('a dish with no cost opens with an empty box, which is typed in at once', (tester) async {
      await pumpCosts(tester);
      await costOf(tester, 'DRAGON');
      expect(holds(tester, 'DRAGON:regular'), '');
      expect(leaves(tester, 'DRAGON:regular'), '');
      expect(boxOf(tester, 'DRAGON:regular').autofocus, isTrue);
      await type(tester, 'DRAGON:regular', '4.00');
      expect(leaves(tester, 'DRAGON:regular'), r'Leaves $11.95 · food cost 25.1%');
      await stop(tester);
    });

    testWidgets('a dish with sizes has a line for each the menu has, in the menu\'s order', (tester) async {
      await pumpCosts(
        tester,
        // (a size nobody bought this week, and off sale: the report does not know it, the menu does)
        before: (hub) =>
            sizesOf(hub.adminMenu!)
                .add(size('GTC', 'tray', 'Party tray', '45.00', cost: '14.00', sort: 2, active: false)),
      );
      await costOf(tester, 'GTC');
      expect(weeks.said(tester, 'dish-cost-name'), "General Tso's Chicken");
      final lines = [
        for (final id in ['GTC:pint', 'GTC:quart', 'GTC:tray']) tester.getRect(key('dish-cost-box/$id')).top,
      ];
      expect(lines[0] < lines[1] && lines[1] < lines[2], isTrue);
      expect(find.text(r'Pint · $13.95'), findsOneWidget);
      expect(find.text(r'Quart · $15.95'), findsOneWidget);
      expect(find.text(r'Party tray (off sale) · $45.00'), findsOneWidget);
      expect((holds(tester, 'GTC:pint'), holds(tester, 'GTC:quart'), holds(tester, 'GTC:tray')), ('', '5.00', '14.00'));
      // only the first box is typed in as the box opens
      expect((boxOf(tester, 'GTC:pint').autofocus, boxOf(tester, 'GTC:quart').autofocus), (true, false));
      await stop(tester);
    });

    testWidgets('the lines stand at the edges of the box, each size over what it leaves with its box beside', (
      tester,
    ) async {
      await pumpCosts(tester);
      await costOf(tester, 'GTC');
      final name = tester.getRect(key('dish-cost-name'));
      for (final (id, words) in [('GTC:pint', r'Pint · $13.95'), ('GTC:quart', r'Quart · $15.95')]) {
        final row = tester.getRect(key('dish-cost-row/$id'));
        final size = tester.getRect(find.text(words)), box = tester.getRect(key('dish-cost-box/$id'));
        // as far left as the dish's name, and the box as far right as the line goes
        expect((size.left, box.right), (name.left, row.right), reason: id);
        expect(tester.getRect(key('dish-cost-leaves/$id')).top >= size.bottom, isTrue, reason: id);
        expect(box.left >= size.right, isTrue, reason: id);
      }
      await stop(tester);
    });

    // The room of all that may come to be said under a size is there from the start: six lines of a small phone with
    // large type. The box stood in the middle of them, by itself, and whose it was could not be told.
    for (final (screen, size, scale) in const [
      ('a phone', Size(390, 3600), 1.0),
      ('a small phone with large type', Size(320, 3600), 1.3),
    ]) {
      testWidgets('the box of an amount begins where the line of its size begins, on $screen', (tester) async {
        await pumpCosts(tester, size: size, scale: scale);
        await costOf(tester, 'GTC');
        for (final (id, words) in [('GTC:pint', r'Pint · $13.95'), ('GTC:quart', r'Quart · $15.95')]) {
          final box = tester.getRect(key('dish-cost-box/$id'));
          expect(box.top, closeTo(tester.getRect(find.text(words)).top, 1), reason: id);
        }
        await stop(tester);
      });
    }

    testWidgets('a cost over what the dish is held to says the price that would meet it', (tester) async {
      await pumpCosts(tester);
      // the dragon roll goes by the restaurant's 30%
      await costOf(tester, 'DRAGON');
      await type(tester, 'DRAGON:regular', '6.00');
      expect(leaves(tester, 'DRAGON:regular'), r'Leaves $9.95 · food cost 37.6% · $20.00 would meet your 30%');
      await cancel(tester);
      // the wings by their own 45%
      await costOf(tester, 'WINGS');
      expect(leaves(tester, 'WINGS:regular'), r'Leaves $6.45 · food cost 50.2% · $14.45 would meet your 45%');
      await stop(tester);
    });

    testWidgets('a dish with no number of its own is held to its category\'s, before the restaurant\'s', (
      tester,
    ) async {
      // the chef's specials aim for 35% of their own, the restaurant for 30%; the quart sells for 15.95
      final week = apart.apartWeek();
      apart.of(week, 'chefs').addAll({'aim_percent': 35, 'aim_own': 35});
      await pumpCosts(tester, of: week);
      await costOf(tester, 'GTC');
      // (31.3% is over the restaurant's 30 and within the category's 35: nothing is said to meet)
      expect(leaves(tester, 'GTC:quart'), r'Leaves $10.95 · food cost 31.3%');
      await type(tester, 'GTC:quart', '5.60');
      expect(leaves(tester, 'GTC:quart'), r'Leaves $10.35 · food cost 35.1% · $16.00 would meet your 35%');
      await stop(tester);
    });

    testWidgets('Save sends the one size as the menu editor would, and the days are read again', (tester) async {
      final d = await pumpCosts(tester);
      await costOf(tester, 'DRAGON');
      await type(tester, 'DRAGON:regular', '4.00');
      await save(tester);
      // the size as the menu has it, with its cost and nothing else changed, from the revision that was read
      expect(d.t.hub.menuSaves, [
        {
          'changes': [
            {
              'kind': 'variant',
              'op': 'put',
              'data': {
                'id': 'DRAGON:regular',
                'item': 'DRAGON',
                'code': 'regular',
                'names': {'en': 'Regular'},
                'base_price': '15.95',
                'cost': '4.00',
                'sort': 0,
                'active': true,
              },
            },
          ],
          'revision': 7,
          'dry_run': false,
        },
      ]);
      expect(d.t.hub.menuSaveAuths, ['Bearer tok-admin']);
      expect(key('dish-cost-box/DRAGON:regular'), findsNothing);
      expect(saved(tester), r'Dragon roll costs $4.00 to make now');
      expect(d.t.hub.dishesAsks, [sold.theWeek, sold.theWeek]);
      // neither the menu was read a second time, nor any number to aim for touched
      expect(d.t.hub.adminMenuAsks, 1);
      expect(d.t.hub.foodCostSaveAuths, isEmpty);
      expect(d.t.hub.dishFoodCostAuths, isEmpty);
      await stop(tester);
    });

    testWidgets('of a dish with sizes only the sizes typed in are sent', (tester) async {
      final d = await pumpCosts(tester);
      await costOf(tester, 'GTC');
      await type(tester, 'GTC:pint', '4.10');
      await save(tester);
      expect(put(d.t.hub.menuSaves.single), [('GTC:pint', '4.10')]);
      expect(saved(tester), "General Tso's Chicken: a cost for each of its 2 sizes now");
      // and with one of them emptied the bar counts what is left
      await costOf(tester, 'GTC');
      expect((holds(tester, 'GTC:pint'), holds(tester, 'GTC:quart')), ('4.10', '5.00'));
      await type(tester, 'GTC:quart', '');
      await save(tester);
      expect(put(d.t.hub.menuSaves.last), [('GTC:quart', null)]);
      expect(d.t.hub.menuSaves.last['revision'], 8);
      expect(saved(tester), "General Tso's Chicken: a cost for 1 of its 2 sizes now");
      await stop(tester);
    });

    testWidgets('an emptied box takes the cost away: not known again', (tester) async {
      final d = await pumpCosts(tester);
      await costOf(tester, 'EGGROLL');
      await type(tester, 'EGGROLL:regular', '');
      expect(leaves(tester, 'EGGROLL:regular'), '');
      await save(tester);
      expect(put(d.t.hub.menuSaves.single), [('EGGROLL:regular', null)]);
      expect(saved(tester), 'Egg roll has no cost typed now');
      await stop(tester);
    });

    testWidgets('nothing is a cost too, and ".5" is fifty cents', (tester) async {
      final d = await pumpCosts(tester);
      await costOf(tester, 'MAITAI');
      await type(tester, 'MAITAI:regular', '0');
      expect(leaves(tester, 'MAITAI:regular'), r'Leaves $12.00 · food cost 0.0%');
      await save(tester);
      expect(put(d.t.hub.menuSaves.single), [('MAITAI:regular', '0.00')]);
      expect(saved(tester), r'Mai Tai costs $0.00 to make now');
      await costOf(tester, 'MAITAI');
      await type(tester, 'MAITAI:regular', '.5');
      await save(tester);
      expect(put(d.t.hub.menuSaves.last), [('MAITAI:regular', '0.50')]);
      await stop(tester);
    });

    testWidgets('Save with nothing typed closes the box and sends nothing', (tester) async {
      final d = await pumpCosts(tester);
      await costOf(tester, 'EGGROLL');
      await save(tester);
      expect(key('dish-cost-box/EGGROLL:regular'), findsNothing);
      expect(d.t.hub.menuSaveAuths, isEmpty);
      expect((saved(tester), d.t.hub.dishesAsks.length), (null, 1));
      // and so does a cost typed over with the same cost
      await costOf(tester, 'EGGROLL');
      await type(tester, 'EGGROLL:regular', '0.5');
      await save(tester);
      expect(d.t.hub.menuSaveAuths, isEmpty);
      await stop(tester);
    });

    testWidgets('Cancel sends nothing, and the box opens again as the menu has it', (tester) async {
      final d = await pumpCosts(tester);
      await costOf(tester, 'EGGROLL');
      await type(tester, 'EGGROLL:regular', '9.99');
      await cancel(tester);
      expect(d.t.hub.menuSaveAuths, isEmpty);
      expect((saved(tester), d.t.hub.dishesAsks.length), (null, 1));
      await costOf(tester, 'EGGROLL');
      expect(holds(tester, 'EGGROLL:regular'), '0.50');
      expect(d.t.hub.adminMenuAsks, 2); // read anew each time the box opens
      await stop(tester);
    });

    testWidgets('the box takes digits and a dot and nothing else', (tester) async {
      await pumpCosts(tester);
      await costOf(tester, 'DRAGON');
      await type(tester, 'DRAGON:regular', r'a4.2x5$');
      expect(holds(tester, 'DRAGON:regular'), '4.25');
      await stop(tester);
    });

    testWidgets('what is no amount is not sent: the line says so, and nothing moves', (tester) async {
      final d = await pumpCosts(tester);
      await costOf(tester, 'GTC');
      final before = stands(tester, 'GTC:quart');
      await type(tester, 'GTC:pint', '4.1.0');
      // the line beside the box says it as it is typed, as on the page of every cost
      expect(leaves(tester, 'GTC:pint'), notAnAmountWords);
      expect(said(tester), (says, false));
      expect(stands(tester, 'GTC:quart'), before);
      await save(tester);
      expect(said(tester), (DishCostDialog.noAmount, true));
      expect(d.t.hub.menuSaveAuths, isEmpty);
      expect(key('dish-cost-box/GTC:pint'), findsOneWidget);
      expect(stands(tester, 'GTC:quart'), before);
      // typed right, the line under the boxes says what it said before, in the same room
      await type(tester, 'GTC:pint', '4.10');
      expect(said(tester), (says, false));
      expect(stands(tester, 'GTC:quart'), before);
      await save(tester);
      expect(put(d.t.hub.menuSaves.single), [('GTC:pint', '4.10')]);
      await stop(tester);
    });

    testWidgets('a mistake the hub finds in the menu is said under the boxes, and stays while somebody types', (
      tester,
    ) async {
      final d = await pumpCosts(tester, before: (hub) => hub.refuseMenuSave = 'Lunch has no dishes.');
      await costOf(tester, 'DRAGON');
      await type(tester, 'DRAGON:regular', '4.00');
      await save(tester);
      const refused = 'Not saved. The menu has a mistake: Lunch has no dishes.';
      expect(said(tester), (refused, true));
      expect(d.t.hub.menuSaves, isEmpty);
      expect((saved(tester), d.t.hub.dishesAsks.length), (null, 1));
      await type(tester, 'DRAGON:regular', '4.05');
      expect(said(tester), (refused, true));
      // once the menu is put right, Save keeps it
      d.t.hub.refuseMenuSave = null;
      await save(tester);
      expect(put(d.t.hub.menuSaves.single), [('DRAGON:regular', '4.05')]);
      expect(saved(tester), r'Dragon roll costs $4.05 to make now');
      await stop(tester);
    });

    testWidgets('with no hub nothing is saved, and the box says so and stays', (tester) async {
      final d = await pumpCosts(tester);
      await costOf(tester, 'DRAGON');
      d.t.hub.menuSaveDown = true;
      await type(tester, 'DRAGON:regular', '4.00');
      await save(tester);
      expect(said(tester), ('The hub is not answering: nothing was saved.', true));
      expect(holds(tester, 'DRAGON:regular'), '4.00');
      expect((saved(tester), d.t.hub.dishesAsks.length), (null, 1));
      d.t.hub.menuSaveDown = false;
      await save(tester);
      expect(put(d.t.hub.menuSaves.single), [('DRAGON:regular', '4.00')]);
      await stop(tester);
    });

    testWidgets('somebody saved the menu meanwhile: it is read again with what was typed, and Save keeps it', (
      tester,
    ) async {
      final d = await pumpCosts(tester);
      await costOf(tester, 'GTC');
      await type(tester, 'GTC:pint', '4.10');
      final before = stands(tester, 'GTC:quart');
      // in the menu editor somebody costs the quart anew and saves, while the box is open
      final theirs = menu(revision: 8);
      sizesOf(theirs).firstWhere((row) => row['id'] == 'GTC:quart')['cost'] = '5.50';
      d.t.hub.adminMenu = theirs;
      await save(tester);
      // nothing was kept, and the box says why: their quart, and the pint as it was typed here
      expect(d.t.hub.menuSaves, isEmpty);
      expect(d.t.hub.adminMenuAsks, 2);
      expect(said(tester), (DishCostDialog.stale, true));
      expect((holds(tester, 'GTC:pint'), holds(tester, 'GTC:quart')), ('4.10', '5.50'));
      expect(leaves(tester, 'GTC:quart'), r'Leaves $10.45 · food cost 34.5% · $18.34 would meet your 30%');
      expect(stands(tester, 'GTC:quart'), before);
      expect(saved(tester), isNull);
      await save(tester);
      // the pint alone, from the menu as it is now: their quart is not sent back as it was read first
      expect(put(d.t.hub.menuSaves.single), [('GTC:pint', '4.10')]);
      expect(d.t.hub.menuSaves.single['revision'], 8);
      expect(sizesOf(d.t.hub.adminMenu!).firstWhere((row) => row['id'] == 'GTC:quart')['cost'], '5.50');
      expect(saved(tester), "General Tso's Chicken: a cost for each of its 2 sizes now");
      await stop(tester);
    });

    testWidgets('while the menu is read that second time the boxes stay as they are, and Save waits', (tester) async {
      final d = await pumpCosts(tester);
      await costOf(tester, 'GTC');
      await type(tester, 'GTC:pint', '4.10');
      final before = stands(tester, 'GTC:quart');
      d.t.hub.adminMenu = menu(revision: 8);
      final waits = d.t.hub.adminMenuHeld = Completer<void>();
      await tester.tap(key('dish-cost-save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      // the hub turned the save away and the menu is asked for again: nothing in the box went meanwhile
      expect((d.t.hub.menuSaveAuths.length, d.t.hub.adminMenuAsks), (1, 2));
      expect(key('dish-cost-reading'), findsNothing);
      expect((holds(tester, 'GTC:pint'), holds(tester, 'GTC:quart')), ('4.10', '5.00'));
      expect(stands(tester, 'GTC:quart'), before);
      expect(canSave(tester), isFalse);
      d.t.hub.adminMenuHeld = null;
      waits.complete();
      await tester.pumpAndSettle();
      expect(said(tester), (DishCostDialog.stale, true));
      expect(stands(tester, 'GTC:quart'), before);
      expect(canSave(tester), isTrue);
      await stop(tester);
    });

    testWidgets('where the menu is not read again after that, what was typed comes back once it is', (tester) async {
      final d = await pumpCosts(tester);
      await costOf(tester, 'GTC');
      await type(tester, 'GTC:pint', '4.10');
      // somebody saved the menu meanwhile, and the hub is gone by the time the box asks for the menu again
      final waits = d.t.hub.menuSaveHeld = Completer<void>();
      d.t.hub.adminMenu = menu(revision: 8);
      await tester.tap(key('dish-cost-save'));
      await tester.pump();
      d.t.hub
        ..menuSaveHeld = null
        ..adminMenuDown = true;
      waits.complete();
      await tester.pumpAndSettle();
      expect(d.t.hub.menuSaves, isEmpty);
      expect(notReadWords(tester), 'The menu could not be read. The hub is not answering.');
      expect(said(tester), ('', false), reason: '"It is read again" stood under it');
      expect(key('dish-cost-box/GTC:pint'), findsNothing);
      expect(canSave(tester), isFalse);
      d.t.hub.adminMenuDown = false;
      await askAgain(tester);
      expect((holds(tester, 'GTC:pint'), holds(tester, 'GTC:quart')), ('4.10', '5.00'));
      // nobody would know else that what was typed is not saved: Save was pressed, and the box looks as it did
      expect(said(tester), (DishCostDialog.stale, true));
      await save(tester);
      expect(put(d.t.hub.menuSaves.single), [('GTC:pint', '4.10')]);
      expect(d.t.hub.menuSaves.single['revision'], 8);
      await stop(tester);
    });

    testWidgets('the same where it was that very save, whose answer was lost: once the menu is read the box is done', (
      tester,
    ) async {
      final d = await pumpCosts(tester);
      await costOf(tester, 'GTC');
      await type(tester, 'GTC:pint', '4.10');
      // the hub took it, and the hub is gone by the time the box asks for the menu again
      final waits = d.t.hub.menuSaveHeld = Completer<void>();
      final taken = menu(revision: 8);
      sizesOf(taken).firstWhere((row) => row['id'] == 'GTC:pint')['cost'] = '4.10';
      d.t.hub.adminMenu = taken;
      await tester.tap(key('dish-cost-save'));
      await tester.pump();
      d.t.hub
        ..menuSaveHeld = null
        ..adminMenuDown = true;
      waits.complete();
      await tester.pumpAndSettle();
      expect(notReadWords(tester), 'The menu could not be read. The hub is not answering.');
      d.t.hub.adminMenuDown = false;
      await askAgain(tester);
      expect(key('dish-cost-name'), findsNothing);
      expect(saved(tester), "General Tso's Chicken: a cost for each of its 2 sizes now");
      await stop(tester);
    });

    testWidgets('and where the dish left the menu with it, the box says that and nothing else', (tester) async {
      final d = await pumpCosts(tester);
      await costOf(tester, 'GTC');
      await type(tester, 'GTC:pint', '4.10');
      final theirs = menu(revision: 8);
      sizesOf(theirs).removeWhere((row) => row['item'] == 'GTC');
      d.t.hub.adminMenu = theirs;
      await save(tester);
      expect(tester.widget<Text>(key('dish-cost-trouble')).data, DishCostDialog.gone);
      expect(said(tester), ('', false), reason: '"look, then save once more" stood under it');
      expect(canSave(tester), isFalse);
      await stop(tester);
    });

    testWidgets('a box whose menu came at the second try says it too when the menu was saved meanwhile', (
      tester,
    ) async {
      final d = await pumpCosts(tester, before: (hub) => hub.adminMenuDown = true);
      await costOf(tester, 'GTC');
      d.t.hub.adminMenuDown = false;
      await askAgain(tester);
      await type(tester, 'GTC:pint', '4.10');
      d.t.hub.adminMenu = menu(revision: 8);
      await save(tester);
      expect(d.t.hub.menuSaves, isEmpty);
      expect(said(tester), (DishCostDialog.stale, true));
      expect(holds(tester, 'GTC:pint'), '4.10');
      await stop(tester);
    });

    testWidgets('while the hub is asked, Save does not send it a second time', (tester) async {
      final d = await pumpCosts(tester);
      await costOf(tester, 'DRAGON');
      final waits = d.t.hub.menuSaveHeld = Completer<void>();
      await type(tester, 'DRAGON:regular', '4.00');
      await tester.tap(key('dish-cost-save'));
      await tester.pump();
      expect(canSave(tester), isFalse);
      await tester.tap(key('dish-cost-save'), warnIfMissed: false);
      await tester.pump();
      expect(d.t.hub.menuSaveAuths, hasLength(1));
      d.t.hub.menuSaveHeld = null;
      waits.complete();
      await tester.pumpAndSettle();
      expect(d.t.hub.menuSaves, hasLength(1));
      expect(saved(tester), r'Dragon roll costs $4.00 to make now');
      await stop(tester);
    });

    testWidgets('while the menu is read the box says so, and Save waits', (tester) async {
      final d = await pumpCosts(tester);
      final waits = d.t.hub.adminMenuHeld = Completer<void>();
      await weeks.openDish(tester, 'DRAGON', weeks: false);
      await tester.tap(key('dish-cost:DRAGON'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(weeks.said(tester, 'dish-cost-name'), 'Dragon roll');
      expect(find.descendant(of: key('dish-cost-reading'), matching: find.text('Reading the menu')), findsOneWidget);
      expect(key('dish-cost-box/DRAGON:regular'), findsNothing);
      expect(said(tester), ('', false));
      expect(canSave(tester), isFalse);
      d.t.hub.adminMenuHeld = null;
      waits.complete();
      await tester.pumpAndSettle();
      expect(key('dish-cost-reading'), findsNothing);
      expect(key('dish-cost-box/DRAGON:regular'), findsOneWidget);
      expect(said(tester), (says, false));
      expect(canSave(tester), isTrue);
      await stop(tester);
    });

    // The room of the lines is kept while the menu is read, as many as the dish sold in, so its name over
    // them and the buttons under them are where they were once the lines are there.
    for (final (name, id, size, scale) in [
      ('a dish of one size', 'DRAGON', const Size(1100, 3600), 1.0),
      ('a dish that aims for its own number', 'WINGS', const Size(1100, 3600), 1.0),
      ('a dish of two sizes', 'GTC', const Size(1100, 3600), 1.0),
      ('a dish of two sizes on a phone', 'GTC', const Size(390, 844), 1.0),
      ('a dish of two sizes on a small phone', 'GTC', const Size(320, 568), 1.0),
      ('a dish of one size on a small phone at large type', 'DRAGON', const Size(320, 568), 1.6),
      ('a dish of two sizes on a tablet at larger type', 'GTC', const Size(1180, 820), 1.3),
    ]) {
      testWidgets('$name: the box stands as it stood once the menu is read', (tester) async {
        final d = await pumpCosts(tester, size: size, scale: scale);
        final waits = d.t.hub.adminMenuHeld = Completer<void>();
        await weeks.openDish(tester, id, weeks: false);
        await tester.ensureVisible(key('dish-cost:$id'));
        await tester.pump();
        await tester.tap(key('dish-cost:$id'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        // (At large type on the small phone the lines are longer than the screen and scroll under the title:
        // there the box that is typed in is brought into view, and the frame of the box is what stands still.)
        final title = find.descendant(of: find.byType(AlertDialog), matching: find.text(DishCostDialog.title));
        List<Rect> stood() => [
          tester.getRect(title),
          if (scale == 1.0) tester.getRect(key('dish-cost-name')),
          tester.getRect(key('dish-cost-save')),
        ];
        expect(key('dish-cost-reading'), findsOneWidget);
        // (nothing of the room that is kept is typed in, tapped or read out)
        expect(find.byType(TextField).hitTestable(), findsNothing);
        final before = stood();
        d.t.hub.adminMenuHeld = null;
        waits.complete();
        await tester.pumpAndSettle();
        expect(key('dish-cost-reading'), findsNothing);
        expect(find.byType(TextField).hitTestable(), findsWidgets);
        expect(stood(), before);
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }

    testWidgets('a menu that is not read says why, and Try again reads it', (tester) async {
      final d = await pumpCosts(tester, before: (hub) => hub.adminMenuDown = true);
      await costOf(tester, 'DRAGON');
      expect(notReadWords(tester), 'The menu could not be read. The hub is not answering.');
      expect(key('dish-cost-box/DRAGON:regular'), findsNothing);
      expect(canSave(tester), isFalse);
      // a hub that is there and fails on it is not said to be away
      d.t.hub
        ..adminMenuDown = false
        ..adminMenu = null;
      await askAgain(tester);
      expect(notReadWords(tester), 'The menu could not be read. Something went wrong on the hub.');
      expect(d.t.hub.adminMenuAsks, greaterThan(0));
      d.t.hub.adminMenu = menu();
      await askAgain(tester);
      expect(key('dish-cost-trouble'), findsNothing);
      expect(holds(tester, 'DRAGON:regular'), '');
      await type(tester, 'DRAGON:regular', '4.00');
      await save(tester);
      expect(put(d.t.hub.menuSaves.single), [('DRAGON:regular', '4.00')]);
      await stop(tester);
    });

    testWidgets('a dish the menu has no more says so and has no box', (tester) async {
      final d = await pumpCosts(
        tester,
        before: (hub) {
          final catalog = hub.adminMenu!['catalog'] as Map;
          (catalog['item'] as List).removeWhere((row) => (row as Map)['code'] == 'DRAGON');
          (catalog['variant'] as List).removeWhere((row) => (row as Map)['item'] == 'DRAGON');
        },
      );
      await costOf(tester, 'DRAGON');
      expect(weeks.said(tester, 'dish-cost-trouble'), DishCostDialog.gone);
      expect(find.text('Try again'), findsNothing);
      expect(canSave(tester), isFalse);
      await cancel(tester);
      expect(d.t.hub.menuSaveAuths, isEmpty);
      await stop(tester);
    });

    testWidgets('a hub that keeps no cost for a dish says to update it', (tester) async {
      await pumpCosts(
        tester,
        before: (hub) {
          for (final size in sizesOf(hub.adminMenu!)) {
            size.remove('cost');
          }
        },
      );
      await costOf(tester, 'DRAGON');
      expect(weeks.said(tester, 'dish-cost-trouble'), DishCostDialog.olderHub);
      expect(key('dish-cost-box/DRAGON:regular'), findsNothing);
      expect(canSave(tester), isFalse);
      await stop(tester);
    });

    testWidgets('a dish whose price is typed when it is rung says so, and takes a cost', (tester) async {
      final d = await pumpCosts(
        tester,
        // (the menu keeps a price for it all the same, which nobody is charged: it is held against nothing)
        before: (hub) =>
            sizesOf(hub.adminMenu!).firstWhere((row) => row['id'] == 'OPEN:regular')['base_price'] = '10.00',
      );
      await costOf(tester, 'OPEN');
      expect(find.text('Regular · price typed when rung'), findsOneWidget);
      await type(tester, 'OPEN:regular', '5.00');
      // half of that price, and the restaurant aims for 30%: no price is said that would meet it
      expect(leaves(tester, 'OPEN:regular'), leavesOfAPriceTyped);
      await save(tester);
      expect(put(d.t.hub.menuSaves.single), [('OPEN:regular', '5.00')]);
      await stop(tester);
    });

    testWidgets('the list stands where it stood, the dish still open', (tester) async {
      final d = await pumpCosts(tester, size: const Size(390, 700));
      await costOf(tester, 'MAITAI'); // far down the list
      final was = dish.scrolled(tester);
      expect(was > 0, isTrue);
      await type(tester, 'MAITAI:regular', '2.40');
      await save(tester);
      expect(put(d.t.hub.menuSaves.single), [('MAITAI:regular', '2.40')]);
      expect(d.t.hub.dishesAsks, [sold.theWeek, sold.theWeek]);
      expect(dish.scrolled(tester), was);
      expect(key('dish-cost:MAITAI'), findsOneWidget);
      expect(saved(tester), r'Mai Tai costs $2.40 to make now');
      await stop(tester);
    });

    testWidgets('the first cost of all: the days read after it say what the dishes cost', (tester) async {
      final d = await pumpCosts(
        tester,
        of: sold.week(),
        before: (hub) => hub
          ..foodCost = nothingKept()
          // once the hub keeps a cost, the days read after it are counted at it
          ..onMenuSave = (_) {
            final after = apart.apartWeek()..remove('aim_percent');
            hub.dishes = {sold.theWeek: after, '': sold.today()};
          },
      );
      expect(key('dishes-cost'), findsNothing);
      expect(key('restaurant-aim'), findsNothing);
      await costOf(tester, 'DRAGON');
      await type(tester, 'DRAGON:regular', '4.00');
      await save(tester);
      expect(put(d.t.hub.menuSaves.single), [('DRAGON:regular', '4.00')]);
      // the top of the list says what the dishes cost now, and the restaurant's first number can be typed
      expect(key('dishes-cost'), findsOneWidget);
      expect(key('restaurant-aim'), findsOneWidget);
      await stop(tester);
    });
  });

  group('somebody else\'s session', () {
    testWidgets('is asked for a manager\'s PIN first, and that session reads the menu and carries the cost', (
      tester,
    ) async {
      final d = await pumpCosts(tester, edits: false, token: 'tok-s1');
      await costOf(tester, 'DRAGON');
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(key('dish-cost-name'), findsNothing);
      expect(d.t.hub.adminMenuAsks, 0); // nothing of the menu is read before the PIN
      await typePin(tester, '9999');
      expect(d.t.hub.pins, ['9999']);
      expect(d.t.hub.sessionsFor, ['settings']);
      expect(find.text('Manager PIN'), findsNothing);
      expect(weeks.said(tester, 'dish-cost-name'), 'Dragon roll');
      expect(d.t.hub.adminMenuAuths, ['Bearer tok-admin']);
      await type(tester, 'DRAGON:regular', '4.00');
      await save(tester);
      // the manager's session carried the cost; the days are read again with the screen's own
      expect(d.t.hub.menuSaveAuths, ['Bearer tok-admin']);
      expect(put(d.t.hub.menuSaves.single), [('DRAGON:regular', '4.00')]);
      expect(d.t.hub.dishesAsks, [sold.theWeek, sold.theWeek]);
      expect(d.t.hub.dishesAuth, 'Bearer tok-s1');
      expect(saved(tester), r'Dragon roll costs $4.00 to make now');
      await stop(tester);
    });

    testWidgets('a PIN that is no manager\'s opens no box and reads no menu', (tester) async {
      final d = await pumpCosts(tester, edits: false, token: 'tok-s1');
      await costOf(tester, 'DRAGON');
      await typePin(tester, '1111'); // Amy, a server
      expect(find.text('Only a manager can type what a dish costs to make'), findsOneWidget);
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(key('dish-cost-name'), findsNothing);
      expect(d.t.hub.adminMenuAsks, 0);
      // the manager's, typed into the same box, opens it
      await typePin(tester, '9999');
      expect(key('dish-cost-box/DRAGON:regular'), findsOneWidget);
      expect(d.t.hub.pins, ['1111', '9999']);
      await stop(tester);
    });

    testWidgets('one PIN serves the cost and the numbers to aim for while Dishes sold stays open', (tester) async {
      final d = await pumpCosts(tester, edits: false, token: 'tok-s1');
      await costOf(tester, 'DRAGON');
      await typePin(tester, '9999');
      await type(tester, 'DRAGON:regular', '4.00');
      await save(tester);
      // another dish's cost, a dish's own number and the restaurant's: each box at once
      await costOf(tester, 'EGGROLL');
      expect(find.text('Manager PIN'), findsNothing);
      expect(key('dish-cost-box/EGGROLL:regular'), findsOneWidget);
      await cancel(tester);
      await dish.ownOf(tester, 'EGGROLL');
      expect(find.text('Manager PIN'), findsNothing);
      expect(key('dish-aim-box'), findsOneWidget);
      await cancel(tester);
      await sold.tapKey(tester, 'restaurant-aim');
      expect(find.text('Manager PIN'), findsNothing);
      expect(key('restaurant-aim-box'), findsOneWidget);
      await cancel(tester);
      expect(d.t.hub.pins, ['9999']);
      await stop(tester);
    });

    testWidgets('a PIN typed for a number to aim for serves the cost too', (tester) async {
      final d = await pumpCosts(tester, edits: false, token: 'tok-s1');
      await dish.ownOf(tester, 'EGGROLL');
      await typePin(tester, '9999');
      await cancel(tester);
      await costOf(tester, 'EGGROLL');
      expect(find.text('Manager PIN'), findsNothing);
      expect(holds(tester, 'EGGROLL:regular'), '0.50');
      expect(d.t.hub.pins, ['9999']);
      await stop(tester);
    });

    testWidgets('the PIN box put away opens nothing and reads nothing, and the button asks again', (tester) async {
      final d = await pumpCosts(tester, edits: false, token: 'tok-s1');
      await costOf(tester, 'DRAGON');
      await cancel(tester);
      expect(find.text('Manager PIN'), findsNothing);
      expect(key('dish-cost-name'), findsNothing);
      expect(d.t.hub.pins, isEmpty);
      expect(d.t.hub.adminMenuAsks, 0);
      expect(d.t.hub.menuSaveAuths, isEmpty);
      expect(d.t.hub.dishesAsks, hasLength(1));
      await costOf(tester, 'DRAGON');
      expect(find.text('Manager PIN'), findsOneWidget);
      await stop(tester);
    });
  });

  group('a session whose hour is over', () {
    testWidgets('the screen\'s own, found out as the menu is read: the PIN is asked, then the box comes', (
      tester,
    ) async {
      // (a session the hub no longer knows, as a manager's is an hour after the PIN)
      final d = await pumpCosts(tester, token: 'tok-old');
      await costOf(tester, 'DRAGON');
      expect(d.t.hub.adminMenuAuths, ['Bearer tok-old']);
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(key('dish-cost-name'), findsNothing);
      await typePin(tester, '9999');
      expect(weeks.said(tester, 'dish-cost-name'), 'Dragon roll');
      expect(d.t.hub.adminMenuAuths, ['Bearer tok-old', 'Bearer tok-admin']);
      await type(tester, 'DRAGON:regular', '4.00');
      await save(tester);
      expect(d.t.hub.menuSaveAuths, ['Bearer tok-admin']);
      expect(saved(tester), r'Dragon roll costs $4.00 to make now');
      // and the session the PIN bought is the one used from then on
      await costOf(tester, 'EGGROLL');
      expect(find.text('Manager PIN'), findsNothing);
      expect(d.t.hub.pins, ['9999']);
      await stop(tester);
    });

    testWidgets('one that runs out with the box open: the PIN is asked, and the box comes again as it was typed', (
      tester,
    ) async {
      final d = await pumpCosts(tester, edits: false, token: 'tok-s1');
      await costOf(tester, 'GTC');
      await typePin(tester, '9999');
      d.t.hub.expiredTokens.add('tok-admin'); // its hour runs out with the box open
      await type(tester, 'GTC:pint', '4.10');
      await type(tester, 'GTC:quart', '');
      await save(tester);
      // nothing was kept: the hub wants a manager's PIN
      expect(d.t.hub.menuSaves, isEmpty);
      expect(saved(tester), isNull);
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(key('dish-cost-name'), findsNothing);
      d.t.hub.expiredTokens.clear();
      await typePin(tester, '9999');
      // the box again, for the same dish: the pint as it was typed and the quart emptied, not what the menu says
      expect(weeks.said(tester, 'dish-cost-name'), "General Tso's Chicken");
      expect((holds(tester, 'GTC:pint'), holds(tester, 'GTC:quart')), ('4.10', ''));
      await save(tester);
      expect(d.t.hub.pins, ['9999', '9999']);
      expect(put(d.t.hub.menuSaves.single), [('GTC:pint', '4.10'), ('GTC:quart', null)]);
      expect(saved(tester), "General Tso's Chicken: a cost for 1 of its 2 sizes now");
      await stop(tester);
    });

    testWidgets('one that runs out as the menu is read a second time: the box comes again as it was typed', (
      tester,
    ) async {
      final d = await pumpCosts(tester, edits: false, token: 'tok-s1');
      await costOf(tester, 'GTC');
      await typePin(tester, '9999');
      await type(tester, 'GTC:pint', '4.10');
      // somebody saved the menu meanwhile, and the hour is over by the time the box has asked for it again
      d.t.hub.adminMenu = menu(revision: 8);
      final waits = d.t.hub.adminMenuHeld = Completer<void>();
      await tester.tap(key('dish-cost-save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect((d.t.hub.menuSaveAuths.length, d.t.hub.adminMenuAsks), (1, 2));
      d.t.hub
        ..adminMenuHeld = null
        ..expiredTokens.add('tok-admin');
      waits.complete();
      await tester.pump();
      // (the box is on its way out: it says nothing of a menu saved meanwhile as it goes)
      expect(find.text(DishCostDialog.stale), findsNothing);
      await tester.pumpAndSettle();
      expect(d.t.hub.menuSaves, isEmpty);
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(key('dish-cost-name'), findsNothing);
      d.t.hub.expiredTokens.clear();
      await typePin(tester, '9999');
      // the box again: the pint as it was typed, the quart as the menu says it
      expect((holds(tester, 'GTC:pint'), holds(tester, 'GTC:quart')), ('4.10', '5.00'));
      await save(tester);
      expect(put(d.t.hub.menuSaves.single), [('GTC:pint', '4.10')]);
      expect(d.t.hub.menuSaves.single['revision'], 8);
      await stop(tester);
    });

    testWidgets('the PIN box put away then leaves everything as it was', (tester) async {
      final d = await pumpCosts(tester, edits: false, token: 'tok-s1');
      await costOf(tester, 'DRAGON');
      await typePin(tester, '9999');
      d.t.hub.expiredTokens.add('tok-admin');
      await type(tester, 'DRAGON:regular', '4.00');
      await save(tester);
      expect(find.text('Manager PIN'), findsOneWidget);
      await cancel(tester);
      expect(key('dish-cost-name'), findsNothing);
      expect(d.t.hub.menuSaves, isEmpty);
      expect((d.t.hub.dishesAsks.length, saved(tester)), (1, null));
      expect(sizesOf(d.t.hub.adminMenu!).firstWhere((row) => row['id'] == 'DRAGON:regular')['cost'], isNull);
      await stop(tester);
    });

    testWidgets('a session the hub says is no manager\'s is asked for the PIN as well', (tester) async {
      // (a server's session handed to the screen as if it were a manager's: the hub is the one that knows)
      final d = await pumpCosts(tester, token: 'tok-s1');
      await costOf(tester, 'DRAGON');
      expect(d.t.hub.adminMenuAuths, ['Bearer tok-s1']);
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(key('dish-cost-name'), findsNothing);
      await stop(tester);
    });
  });

  group('the box by itself, at a hub that answers as it likes', () {
    /// The box of the dragon roll at a hub that answers a read of the menu with [read] and a save with [kept].
    Future<void> pumpBox(WidgetTester tester, http.Response Function() read, [http.Response Function()? kept]) async {
      final api = PosApi(
        Settings(device: 'mac1', endpoints: ['http://hub:8000']),
        client: MockClient(
          (request) async => request.url.path == '/admin/menu' ? read() : (kept ?? () => http.Response('{}', 404))(),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DishCostDialog(api: api, token: 'tok', dish: 'DRAGON', name: 'Dragon roll'),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    http.Response said(Object body, [int status = 200]) =>
        http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

    testWidgets('a hub that says something else than the menu: its words, and a way to ask again', (tester) async {
      await pumpBox(tester, () => said({'detail': 'Not Found'}, 404));
      expect(notReadWords(tester), 'The menu could not be read. The hub and this app may be of different versions.');
      expect(find.text('Try again'), findsOneWidget);
      expect(canSave(tester), isFalse);
    });

    for (final (whose, status, word) in [
      ('a session whose hour is over', 401, 'sign_in'),
      ("a session that is no manager's", 403, 'not_allowed'),
    ]) {
      testWidgets('a save the hub turns away as $whose closes the box with what was typed, for the PIN', (
        tester,
      ) async {
        final api = PosApi(
          Settings(device: 'mac1', endpoints: ['http://hub:8000']),
          client: MockClient(
            (request) async => request.url.path == '/admin/menu'
                ? said(menu())
                : said({
                    'detail': {'error': word, 'message': 'sign in with a manager PIN'},
                  }, status),
          ),
        );
        Object? closed;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () async => closed = await showDialog<Object>(
                  context: context,
                  builder: (_) => DishCostDialog(api: api, token: 'tok', dish: 'GTC', name: "General Tso's Chicken"),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        await type(tester, 'GTC:pint', '4.10');
        await type(tester, 'GTC:quart', '');
        await save(tester);
        expect(key('dish-cost-name'), findsNothing);
        // what was typed, the emptied box too, and nothing of a size that was left as it was
        expect(closed, isA<DishCostNoManager>());
        expect((closed! as DishCostNoManager).costs, {'GTC:pint': '4.10', 'GTC:quart': null});
      });
    }

    testWidgets('a save the hub turns away in words of its own: those words, and the box stays', (tester) async {
      await pumpBox(
        tester,
        () => said(menu()),
        () => said({
          'detail': {'error': 'bad_change', 'message': 'variant DRAGON:regular: cost is too large'},
        }, 422),
      );
      await type(tester, 'DRAGON:regular', '4.00');
      await save(tester);
      final line = tester.widget<Text>(key('dish-cost-said'));
      expect(line.data, 'Not saved: variant DRAGON:regular: cost is too large');
      expect(holds(tester, 'DRAGON:regular'), '4.00');
      expect(canSave(tester), isTrue);
    });
  });

  group('on every screen', () {
    for (final (name, size, scale, dark) in [
      ('a small phone', const Size(320, 568), 1.0, false),
      ('a small phone at large type, dark', const Size(320, 568), 1.6, true),
      ('a phone', const Size(390, 844), 1.0, false),
      ('a tablet on its side, dark', const Size(1180, 820), 1.3, true),
    ]) {
      testWidgets('$name: the three buttons and the box fit, and nothing moves under the boxes', (tester) async {
        final d = await pumpCosts(tester, edits: false, token: 'tok-s1', size: size, scale: scale, dark: dark);
        await weeks.openDish(tester, 'GTC', weeks: false);
        final buttons = [
          for (final part in ['dish-weeks:GTC', 'dish-aim:GTC', 'dish-cost:GTC']) tester.getRect(key(part)),
        ];
        // side by side where there is room, one under the other where there is not: none is cut, none overlaps
        for (final (index, button) in buttons.indexed) {
          expect((button.left >= 0, button.right <= size.width), (true, true), reason: '$index');
          if (index == 0) continue;
          final last = buttons[index - 1];
          expect(button.top == last.top ? button.left >= last.right : button.top >= last.bottom, isTrue);
        }
        await costOf(tester, 'GTC');
        await typePin(tester, '9999');
        // The buttons of the box are on the screen, and at type of the usual size its name and boxes are too:
        // at large type on the small phone the lines are longer than the screen and scroll under the title.
        final screen = Offset.zero & size;
        for (final part in [
          if (scale == 1.0) ...['dish-cost-name', 'dish-cost-box/GTC:pint', 'dish-cost-box/GTC:quart'],
          'dish-cost-save',
        ]) {
          final at = tester.getRect(key(part));
          expect(screen.contains(at.topLeft) && screen.contains(at.bottomRight), isTrue, reason: part);
        }
        final before = stands(tester, 'GTC:quart');
        await type(tester, 'GTC:pint', '4..1');
        expect(leaves(tester, 'GTC:pint'), notAnAmountWords);
        expect(stands(tester, 'GTC:quart'), before);
        await tester.ensureVisible(key('dish-cost-save'));
        await save(tester);
        expect(said(tester), (DishCostDialog.noAmount, true));
        expect(stands(tester, 'GTC:quart'), before);
        await type(tester, 'GTC:pint', '13.00');
        expect(leaves(tester, 'GTC:pint'), r'Leaves $0.95 · food cost 93.2% · $43.34 would meet your 30%');
        expect(stands(tester, 'GTC:quart'), before);
        await save(tester);
        expect(put(d.t.hub.menuSaves.single), [('GTC:pint', '13.00')]);
        expect(saved(tester), "General Tso's Chicken: a cost for each of its 2 sizes now");
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }
  });
}
