import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/screens/dish_aim_dialog.dart';
import 'package:pos_app/screens/dishes_screen.dart';
import 'package:pos_app/screens/reports_hub_screen.dart';
import 'package:pos_app/screens/sales_screen.dart';
import 'package:pos_app/screens/theme.dart';

import 'category_food_cost_test.dart' as held;
import 'cost_per_dish_test.dart' show costedSales;
import 'dish_apart_test.dart' as apart;
import 'dishes_report_test.dart' as sold;
import 'food_cost_weeks_test.dart' as weeks;
import 'hub.dart';
import 'location_rows.dart';
import 'powers_test.dart' show everything, pumpLocation, typePin;
import 'sales_report_test.dart' as sales;
import 'today_food_cost_test.dart' as cost;
import 'today_test.dart' show pumpToday;

/// A dish's number from Dishes sold (docs/food-cost-aim.md, "A dish's number from Dishes sold"): a dish the
/// menu shows opens to a button, "Its own food cost", that gives it a percent of its own to aim for right
/// there, behind a manager's PIN. The hub keeps the number and is told the one dish and nothing else. These
/// tests are about the button, the box it opens, who is asked for a PIN and when, what is sent, what the
/// screen does once the hub kept it, and that nothing moves while somebody types.

Finder key(String name) => find.byKey(ValueKey(name));

/// What the hub of these tests keeps (the week of `dish_apart_test.dart`): the restaurant aims for 30%, Beer
/// for 15% of its own, and two appetizers for their own.
Map<String, dynamic> kept() => {
  'aim_percent': 30,
  'categories': <String, dynamic>{'beer': 15},
  'dishes': <String, dynamic>{'SPRING': 85, 'WINGS': 45},
};

/// Dishes sold on that week. With [edits] the screen was opened with a manager's session, as the reports
/// open it for one; without, with somebody else's who may read the reports.
Future<sold.Dishes> pumpAims(
  WidgetTester tester, {
  bool edits = true,
  String token = 'tok-admin',
  Map<String, dynamic>? week,
  Size size = const Size(1100, 3600),
  double scale = 1,
  bool dark = false,
  void Function(Hub hub)? before,
}) async {
  final t = await terminal(tester);
  t.hub
    ..dishes = {sold.theWeek: week ?? apart.apartWeek(), '': sold.today()}
    ..foodCost = kept();
  before?.call(t.hub);
  tester.view.physicalSize = size;
  final d = sold.Dishes(t);
  await tester.pumpWidget(const SizedBox()); // a screen from earlier in the test is gone before this one opens
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? PosTheme.dark() : PosTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: DishesScreen(api: t.api, token: token, now: () => sold.at(21), pickSpan: d.pickSpan, edits: edits),
    ),
  );
  await tester.pumpAndSettle();
  return d;
}

/// Opens a dish where it is closed, and taps the button for its own food cost.
Future<void> ownOf(WidgetTester tester, String id) async {
  if (key('dish-aim:$id').evaluate().isEmpty) await weeks.openDish(tester, id, weeks: false);
  await sold.tapKey(tester, 'dish-aim:$id');
}

TextField box(WidgetTester tester) => tester.widget<TextField>(key('dish-aim-box'));

/// What the box holds, and what the line under it says is wrong (null while nothing is).
String holds(WidgetTester tester) => box(tester).controller!.text;
String? wrong(WidgetTester tester) => box(tester).decoration!.errorText;

Future<void> type(WidgetTester tester, String text) async {
  await tester.enterText(key('dish-aim-box'), text);
  await tester.pump();
}

Future<void> save(WidgetTester tester) async {
  await tester.tap(key('dish-aim-save'));
  await tester.pumpAndSettle();
}

Future<void> cancel(WidgetTester tester) async {
  await tester.tap(find.text('Cancel'));
  await tester.pumpAndSettle();
}

/// What the bar at the foot of the screen says once a number is kept; null where there is none.
String? saved(WidgetTester tester) => key('dish-aim-saved').evaluate().isEmpty
    ? null
    : tester.widget<Text>(find.descendant(of: key('dish-aim-saved'), matching: find.bySubtype<Text>())).data;

/// Where the box, the line under it and the buttons stand: what must not move while somebody types.
(Rect, Rect, Size) stands(WidgetTester tester) => (
  tester.getRect(key('dish-aim-box')),
  tester.getRect(key('dish-aim-save')),
  tester.getSize(find.byType(AlertDialog)),
);

/// How far down the list of dishes stands.
double scrolled(WidgetTester tester) => tester
    .state<ScrollableState>(find.descendant(of: key('dishes-list'), matching: find.byType(Scrollable)).first)
    .position
    .pixels;

/// What the box says of a dish that goes by the restaurant's 30% without a number of its own.
const aboutByRestaurant =
    'The percent of its price this dish may cost you to make: for a dish you keep cheap on purpose, or one that '
    'must earn more. The dish is then held to it, and its category is held without the dish. With the box empty '
    'it goes by the restaurant\'s 30%. It changes no price by itself.';

const eggRoll22 = {'dish': 'EGGROLL', 'aim_percent': 22};

void main() {
  group('the call', () {
    testWidgets('sends the one dish and its number with the token, and reads all the hub keeps', (tester) async {
      final t = await terminal(tester);
      t.hub.foodCost = kept();
      final after = await t.api.saveDishFoodCost('tok-admin', 'EGGROLL', 22);
      expect(t.hub.dishFoodCostSaves, [eggRoll22]);
      expect(t.hub.dishFoodCostAuths, ['Bearer tok-admin']);
      expect(after.percent, 30);
      expect(after.categories, {'beer': 15});
      expect(after.dishes, {'SPRING': 85, 'WINGS': 45, 'EGGROLL': 22});
      // no number is sent as none: the dish loses its own
      final without = await t.api.saveDishFoodCost('tok-admin', 'SPRING', null);
      expect(t.hub.dishFoodCostSaves.last, {'dish': 'SPRING', 'aim_percent': null});
      expect(without.dishes, {'WINGS': 45, 'EGGROLL': 22});
      // and the call that sends every number at once is not used for it
      expect(t.hub.foodCostSaves, isEmpty);
    });

    testWidgets('says what the hub answered where the hub does not take it', (tester) async {
      final t = await terminal(tester);
      t.hub.foodCost = kept();
      Future<int?> status(String token) async {
        try {
          await t.api.saveDishFoodCost(token, 'EGGROLL', 22);
          return 200;
        } on ApiException catch (err) {
          return err.status;
        }
      }

      expect(await status('tok-s1'), 403); // a server's session
      expect(await status('tok-nobody'), 401); // one the hub never gave
      t.hub.noDishFoodCost = true; // a hub from before the call
      expect(await status('tok-admin'), 404);
      expect(t.hub.dishFoodCostSaves, isEmpty);
      expect(t.hub.foodCost, kept());
    });
  });

  group('the button', () {
    testWidgets('stands beside Week after week under a dish the menu shows, whatever its number', (tester) async {
      final d = await pumpAims(tester);
      // one with no number of its own, one that goes by its category's, and two with their own
      for (final id in ['EGGROLL', 'TSINGTAO', 'SPRING', 'WINGS']) {
        await weeks.openDish(tester, id, weeks: false);
        final more = sold.row(tester, 'dish-more:$id');
        // (and after it the buttons for what the dish costs to make and what it sells for:
        // dish_cost_button_test.dart, dish_price_button_test.dart)
        expect(more.sublist(more.length - 4), [
          'Week after week',
          'Its own food cost',
          'Cost to make',
          'Price',
        ], reason: id);
        final week = tester.getRect(key('dish-weeks:$id')), own = tester.getRect(key('dish-aim:$id'));
        expect((own.top, own.left >= week.right), (week.top, true), reason: id);
      }
      // nothing was asked of the hub for it: the days were read once, no PIN, no number
      expect(d.t.hub.dishesAsks, [sold.theWeek]);
      expect(d.t.hub.pins, isEmpty);
      expect(d.t.hub.dishFoodCostAuths, isEmpty);
      expect(d.t.hub.foodCostAsks, 0);
      await stop(tester);
    });

    testWidgets('is not there for a dish the menu shows no more', (tester) async {
      final week = apart.apartWeek();
      (week['dishes'] as List).cast<Map<String, dynamic>>().firstWhere((row) => row['item'] == 'MARKET')['on_menu'] =
          false;
      await pumpAims(tester, week: week);
      await weeks.openDish(tester, 'MARKET', weeks: false);
      // its weeks are still there to read: it only takes no number
      expect(key('dish-weeks:MARKET'), findsOneWidget);
      expect(key('dish-aim:MARKET'), findsNothing);
      expect(sold.row(tester, 'dish-more:MARKET').last, 'Week after week');
      await stop(tester);
    });

    testWidgets('is not there where nothing is aimed for, and the note says nothing of it', (tester) async {
      await pumpAims(tester, week: sold.week());
      await weeks.openDish(tester, 'EGGROLL', weeks: false);
      expect(key('dish-weeks:EGGROLL'), findsOneWidget);
      expect(key('dish-aim:EGGROLL'), findsNothing);
      expect(weeks.said(tester, 'dishes-note'), isNot(contains('Its own food cost')));
      await stop(tester);

      // where something is aimed for, the note at the foot says what the button does
      await pumpAims(tester);
      expect(
        weeks.said(tester, 'dishes-note'),
        contains(
          ' A dish the menu shows opens to "Its own food cost": with a manager\'s PIN the dish is given a percent '
          'of its own to aim for, right here.',
        ),
      );
      await stop(tester);
    });

    testWidgets('is there where a category alone has a number', (tester) async {
      // (the restaurant aims for nothing; Beer for its 15%)
      await pumpAims(tester, week: held.namedWeek(rest: null));
      await ownOf(tester, 'EGGROLL');
      expect(
        weeks.said(tester, 'dish-aim-about'),
        contains(
          'With the box empty it is held against nothing: neither the restaurant nor its category has a number.',
        ),
      );
      await cancel(tester);
      await ownOf(tester, 'TSINGTAO');
      expect(weeks.said(tester, 'dish-aim-about'), contains('With the box empty it goes by its category\'s 15%.'));
      await stop(tester);
    });
  });

  group('a manager\'s session', () {
    testWidgets('opens the box at once, with no PIN: the dish, what it goes by, and its number', (tester) async {
      final d = await pumpAims(tester);
      await ownOf(tester, 'EGGROLL');
      expect(find.text('Manager PIN'), findsNothing);
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('Its own food cost')), findsOneWidget);
      expect(weeks.said(tester, 'dish-aim-name'), 'Egg roll');
      expect(weeks.said(tester, 'dish-aim-about'), aboutByRestaurant);
      expect(holds(tester), '');
      final look = box(tester).decoration!;
      expect(
        (look.labelText, look.suffixText, look.helperText),
        ('Percent of the price', '%', 'A whole number, 1 to 99. Empty is none of its own'),
      );
      expect(wrong(tester), isNull);
      await cancel(tester);
      expect(key('dish-aim-box'), findsNothing);

      // a dish with its own number: the box holds it
      await ownOf(tester, 'SPRING');
      expect((weeks.said(tester, 'dish-aim-name'), holds(tester)), ('Spring roll', '85'));
      expect(weeks.said(tester, 'dish-aim-about'), aboutByRestaurant);
      await cancel(tester);

      // a dish of a category with its own number goes by that one otherwise
      await ownOf(tester, 'TSINGTAO');
      expect(holds(tester), '');
      expect(weeks.said(tester, 'dish-aim-about'), contains('With the box empty it goes by its category\'s 15%.'));
      await cancel(tester);

      // put away three times: no PIN was asked, nothing was sent, and the days were not read again
      expect(d.t.hub.pins, isEmpty);
      expect(d.t.hub.dishFoodCostAuths, isEmpty);
      expect(d.t.hub.dishesAsks, [sold.theWeek]);
      expect(saved(tester), isNull);
      await stop(tester);
    });

    testWidgets('Save sends the one dish with the screen\'s session, and the days are read again', (tester) async {
      final d = await pumpAims(tester);
      // (once the hub keeps the number, the days read after it say the egg roll aims for it)
      d.t.hub.onDishFoodCost = (sent) {
        final week = apart.apartWeek();
        (week['dishes'] as List).cast<Map<String, dynamic>>().firstWhere(
          (row) => row['item'] == sent['dish'],
        )['aim_own'] = sent['aim_percent'];
        d.t.hub.dishes = {sold.theWeek: week, '': sold.today()};
      };
      await ownOf(tester, 'EGGROLL');
      await type(tester, '22');
      await save(tester);
      // the one dish, with the session the reports were opened with, and no PIN
      expect(d.t.hub.dishFoodCostSaves, [eggRoll22]);
      expect(d.t.hub.dishFoodCostAuths, ['Bearer tok-admin']);
      expect(d.t.hub.pins, isEmpty);
      // every other number is what it was, and the call that sends them all was not used
      expect(d.t.hub.foodCost, {
        ...kept(),
        'dishes': {'SPRING': 85, 'WINGS': 45, 'EGGROLL': 22},
      });
      expect(d.t.hub.foodCostSaves, isEmpty);
      expect(d.t.hub.foodCostAsks, 0);
      // the box is gone, the screen says what was kept, and the same days were read again
      expect(key('dish-aim-box'), findsNothing);
      expect(saved(tester), 'Egg roll aims for 22% now');
      expect(d.t.hub.dishesAsks, [sold.theWeek, sold.theWeek]);
      // the dish is still open, and its box now holds what the hub read back
      expect(key('dish-aim:EGGROLL'), findsOneWidget);
      await ownOf(tester, 'EGGROLL');
      expect(holds(tester), '22');
      await stop(tester);
    });

    testWidgets('an emptied box takes the dish\'s own number away', (tester) async {
      final d = await pumpAims(tester);
      await ownOf(tester, 'SPRING');
      expect(holds(tester), '85');
      await type(tester, '');
      await save(tester);
      expect(d.t.hub.dishFoodCostSaves, [
        {'dish': 'SPRING', 'aim_percent': null},
      ]);
      expect(d.t.hub.foodCost, {
        ...kept(),
        'dishes': {'WINGS': 45},
      });
      expect(saved(tester), 'Spring roll has no food cost of its own now');
      expect(d.t.hub.dishesAsks, [sold.theWeek, sold.theWeek]);
      await stop(tester);
    });

    testWidgets('Enter saves as the button does', (tester) async {
      final d = await pumpAims(tester);
      await ownOf(tester, 'WINGS');
      await type(tester, '50');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(d.t.hub.dishFoodCostSaves, [
        {'dish': 'WINGS', 'aim_percent': 50},
      ]);
      expect(saved(tester), 'Chicken wings aims for 50% now');
      await stop(tester);
    });

    testWidgets('the box takes two digits and nothing else', (tester) async {
      await pumpAims(tester);
      await ownOf(tester, 'EGGROLL');
      for (final (typed, held) in [('22.5', '22'), ('abc', ''), ('-7', '7'), ('250', '25'), (' 9 ', '9')]) {
        await type(tester, typed);
        expect(holds(tester), held, reason: typed);
      }
      await stop(tester);
    });

    testWidgets('a number that is none sends nothing, and nothing moves', (tester) async {
      final d = await pumpAims(tester);
      await ownOf(tester, 'EGGROLL');
      final before = stands(tester);
      await type(tester, '0');
      expect(stands(tester), before);
      await save(tester);
      // the same words under the box, now as what is wrong
      expect(wrong(tester), 'A whole number, 1 to 99. Empty is none of its own');
      expect(wrong(tester), DishAimDialog.says);
      expect(stands(tester), before);
      expect(d.t.hub.dishFoodCostAuths, isEmpty);
      expect((d.t.hub.dishesAsks.length, saved(tester)), (1, null));
      // typed over, the line says the same words as before, and still nothing moves
      await type(tester, '2');
      expect(wrong(tester), isNull);
      expect(stands(tester), before);
      await type(tester, '00');
      await save(tester);
      expect(wrong(tester), DishAimDialog.says);
      expect(d.t.hub.dishFoodCostAuths, isEmpty);
      await type(tester, '22');
      await save(tester);
      expect(d.t.hub.dishFoodCostSaves, [eggRoll22]);
      await stop(tester);
    });

    testWidgets('what the hub refuses is said under the box, and stays while somebody types', (tester) async {
      final d = await pumpAims(tester);
      d.t.hub.refuseDishFoodCost = 'a food cost to aim for is a whole percent from 1 to 99';
      await ownOf(tester, 'EGGROLL');
      await type(tester, '22');
      await save(tester);
      expect(wrong(tester), 'a food cost to aim for is a whole percent from 1 to 99');
      expect(key('dish-aim-box'), findsOneWidget);
      expect((saved(tester), d.t.hub.dishesAsks.length), (null, 1));
      expect(d.t.hub.foodCost, kept());
      // taken away while somebody types, a longer line would move what is under it: it stays until Save
      final after = stands(tester);
      await type(tester, '23');
      expect(wrong(tester), 'a food cost to aim for is a whole percent from 1 to 99');
      expect(stands(tester), after);
      // and Save can be pressed again
      d.t.hub.refuseDishFoodCost = null;
      await save(tester);
      expect(d.t.hub.dishFoodCostSaves.last, {'dish': 'EGGROLL', 'aim_percent': 23});
      expect(saved(tester), 'Egg roll aims for 23% now');
      await stop(tester);
    });

    testWidgets('with no hub nothing is saved, and the box says so and stays', (tester) async {
      final d = await pumpAims(tester);
      d.t.hub.dishFoodCostDown = true;
      await ownOf(tester, 'EGGROLL');
      await type(tester, '22');
      await save(tester);
      expect(wrong(tester), 'The hub is not answering: nothing was saved.');
      expect((holds(tester), saved(tester), d.t.hub.dishesAsks.length), ('22', null, 1));
      // the hub is back: the same box saves
      d.t.hub.dishFoodCostDown = false;
      await save(tester);
      expect(d.t.hub.dishFoodCostSaves, [eggRoll22]);
      expect(saved(tester), 'Egg roll aims for 22% now');
      await stop(tester);
    });

    testWidgets('a hub older than the button says to update it, and nothing else changes', (tester) async {
      final d = await pumpAims(tester);
      d.t.hub.noDishFoodCost = true;
      await ownOf(tester, 'EGGROLL');
      await type(tester, '22');
      await save(tester);
      expect(wrong(tester), 'This hub is older than this button. Update it first.');
      // (no PIN is asked for it: the hub did not say the session was nobody's)
      expect(find.text('Manager PIN'), findsNothing);
      expect(d.t.hub.pins, isEmpty);
      expect(d.t.hub.foodCostSaves, isEmpty);
      expect(d.t.hub.foodCost, kept());
      await cancel(tester);
      expect((saved(tester), d.t.hub.dishesAsks.length), (null, 1));
      await stop(tester);
    });

    testWidgets('while the hub is asked, neither Save nor Enter sends it a second time', (tester) async {
      final d = await pumpAims(tester);
      final waits = d.t.hub.dishFoodCostHeld = Completer<void>();
      await ownOf(tester, 'EGGROLL');
      await type(tester, '22');
      await tester.tap(key('dish-aim-save'));
      await tester.pump();
      expect(tester.widget<FilledButton>(key('dish-aim-save')).onPressed, isNull);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(d.t.hub.dishFoodCostAuths, hasLength(1));
      d.t.hub.dishFoodCostHeld = null;
      waits.complete();
      await tester.pumpAndSettle();
      expect(d.t.hub.dishFoodCostSaves, [eggRoll22]);
      expect(d.t.hub.dishFoodCostAuths, hasLength(1));
      await stop(tester);
    });

    testWidgets('the list stands where it stood, the dish still open', (tester) async {
      final d = await pumpAims(tester, size: const Size(390, 700));
      await ownOf(tester, 'MAITAI'); // far down the list
      final was = scrolled(tester);
      expect(was > 0, isTrue);
      await type(tester, '18');
      await save(tester);
      expect(d.t.hub.dishFoodCostSaves, [
        {'dish': 'MAITAI', 'aim_percent': 18},
      ]);
      expect(d.t.hub.dishesAsks, [sold.theWeek, sold.theWeek]);
      expect(scrolled(tester), was);
      expect(key('dish-aim:MAITAI'), findsOneWidget);
      expect(saved(tester), 'Mai Tai aims for 18% now');
      await stop(tester);
    });
  });

  group('somebody else\'s session', () {
    testWidgets('is asked for a manager\'s PIN first, and that session carries the number', (tester) async {
      final d = await pumpAims(tester, edits: false, token: 'tok-s1');
      await ownOf(tester, 'EGGROLL');
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(key('dish-aim-box'), findsNothing);
      await typePin(tester, '9999');
      // the hub was asked for a session over the settings, by this device
      expect(d.t.hub.pins, ['9999']);
      expect(d.t.hub.sessionsFor, ['settings']);
      expect(find.text('Manager PIN'), findsNothing);
      expect(weeks.said(tester, 'dish-aim-name'), 'Egg roll');
      await type(tester, '22');
      await save(tester);
      // the manager's session carried the number; the days are read again with the screen's own
      expect(d.t.hub.dishFoodCostAuths, ['Bearer tok-admin']);
      expect(d.t.hub.dishFoodCostSaves, [eggRoll22]);
      expect(d.t.hub.dishesAsks, [sold.theWeek, sold.theWeek]);
      expect(d.t.hub.dishesAuth, 'Bearer tok-s1');
      expect(saved(tester), 'Egg roll aims for 22% now');
      await stop(tester);
    });

    testWidgets('a PIN that is no manager\'s opens no box', (tester) async {
      final d = await pumpAims(tester, edits: false, token: 'tok-s1');
      await ownOf(tester, 'EGGROLL');
      await typePin(tester, '1111'); // Amy, a server
      expect(find.text('Only a manager can give a dish its own food cost'), findsOneWidget);
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(key('dish-aim-box'), findsNothing);
      expect(d.t.hub.dishFoodCostAuths, isEmpty);
      // the manager's, typed into the same box, opens it
      await typePin(tester, '9999');
      expect(key('dish-aim-box'), findsOneWidget);
      expect(d.t.hub.pins, ['1111', '9999']);
      await stop(tester);
    });

    testWidgets('the PIN is asked once while Dishes sold stays open', (tester) async {
      final d = await pumpAims(tester, edits: false, token: 'tok-s1');
      await ownOf(tester, 'EGGROLL');
      await typePin(tester, '9999');
      await type(tester, '22');
      await save(tester);
      // another dish, and the first again: the box at once
      for (final id in ['RANGOON', 'EGGROLL']) {
        await ownOf(tester, id);
        expect(find.text('Manager PIN'), findsNothing, reason: id);
        expect(key('dish-aim-box'), findsOneWidget, reason: id);
        await type(tester, '31');
        await save(tester);
      }
      expect(d.t.hub.pins, ['9999']);
      expect(d.t.hub.dishFoodCostAuths, ['Bearer tok-admin', 'Bearer tok-admin', 'Bearer tok-admin']);
      // a box put away after the PIN keeps the session too
      await ownOf(tester, 'RANGOON');
      await cancel(tester);
      await ownOf(tester, 'RANGOON');
      expect(key('dish-aim-box'), findsOneWidget);
      expect(d.t.hub.pins, ['9999']);
      await stop(tester);
    });

    testWidgets('the PIN box put away opens nothing and sends nothing, and the button asks again', (tester) async {
      final d = await pumpAims(tester, edits: false, token: 'tok-s1');
      await ownOf(tester, 'EGGROLL');
      await cancel(tester);
      expect(find.text('Manager PIN'), findsNothing);
      expect(key('dish-aim-box'), findsNothing);
      expect(d.t.hub.pins, isEmpty);
      expect(d.t.hub.dishFoodCostAuths, isEmpty);
      expect(d.t.hub.dishesAsks, hasLength(1));
      await ownOf(tester, 'EGGROLL');
      expect(find.text('Manager PIN'), findsOneWidget);
      await stop(tester);
    });
  });

  group('a session whose hour is over', () {
    testWidgets('the screen\'s own: the PIN is asked, and the box comes again with what was typed', (tester) async {
      // (a session the hub no longer knows, as a manager's is an hour after the PIN)
      final d = await pumpAims(tester, token: 'tok-old');
      await ownOf(tester, 'SPRING');
      expect(holds(tester), '85');
      await type(tester, '70');
      await save(tester);
      // nothing was kept: the hub wants a manager's PIN
      expect(d.t.hub.dishFoodCostAuths, ['Bearer tok-old']);
      expect(d.t.hub.dishFoodCostSaves, isEmpty);
      expect(saved(tester), isNull);
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(key('dish-aim-box'), findsNothing);
      await typePin(tester, '9999');
      // the box again, for the same dish, holding what was typed and not the number the dish has
      expect((weeks.said(tester, 'dish-aim-name'), holds(tester)), ('Spring roll', '70'));
      await save(tester);
      expect(d.t.hub.dishFoodCostAuths, ['Bearer tok-old', 'Bearer tok-admin']);
      expect(d.t.hub.dishFoodCostSaves, [
        {'dish': 'SPRING', 'aim_percent': 70},
      ]);
      expect(saved(tester), 'Spring roll aims for 70% now');
      // and the session the PIN bought is the one used from then on
      await ownOf(tester, 'EGGROLL');
      expect(find.text('Manager PIN'), findsNothing);
      await type(tester, '22');
      await save(tester);
      expect(d.t.hub.dishFoodCostAuths.last, 'Bearer tok-admin');
      expect(d.t.hub.pins, ['9999']);
      await stop(tester);
    });

    testWidgets('one a PIN bought here: the PIN is asked again', (tester) async {
      final d = await pumpAims(tester, edits: false, token: 'tok-s1');
      await ownOf(tester, 'EGGROLL');
      await typePin(tester, '9999');
      d.t.hub.expiredTokens.add('tok-admin'); // its hour runs out with the box open
      await type(tester, '22');
      await save(tester);
      expect(d.t.hub.dishFoodCostSaves, isEmpty);
      expect(find.text('Manager PIN'), findsOneWidget);
      d.t.hub.expiredTokens.clear();
      await typePin(tester, '9999');
      expect(holds(tester), '22');
      await save(tester);
      expect(d.t.hub.pins, ['9999', '9999']);
      expect(d.t.hub.dishFoodCostSaves, [eggRoll22]);
      await stop(tester);
    });

    testWidgets('the PIN box put away then leaves everything as it was', (tester) async {
      final d = await pumpAims(tester, token: 'tok-old');
      await ownOf(tester, 'EGGROLL');
      await type(tester, '22');
      await save(tester);
      expect(find.text('Manager PIN'), findsOneWidget);
      await cancel(tester);
      expect(key('dish-aim-box'), findsNothing);
      expect(d.t.hub.dishFoodCostSaves, isEmpty);
      expect((d.t.hub.dishesAsks.length, saved(tester)), (1, null));
      expect(d.t.hub.foodCost, kept());
      await stop(tester);
    });

    testWidgets('a session the hub says is no manager\'s is asked for the PIN as well', (tester) async {
      // (a server's session handed to the screen as if it were a manager's: the hub is the one that knows)
      final d = await pumpAims(tester, token: 'tok-s1');
      await ownOf(tester, 'EGGROLL');
      await type(tester, '22');
      await save(tester);
      expect(d.t.hub.dishFoodCostSaves, isEmpty);
      expect(find.text('Manager PIN'), findsOneWidget);
      await stop(tester);
    });
  });

  group('whoever opens Dishes sold says whose session it is', () {
    // What a manager holds from a hub older than the table of powers (nothing said), what one holds by the
    // table, and what somebody holds who was handed the reports alone.
    const sessions = [
      (null, true),
      (everything, true),
      ({'reports'}, false),
    ];

    bool edits(WidgetTester tester) => tester.widget<DishesScreen>(find.byType(DishesScreen)).edits;

    testWidgets('the reports', (tester) async {
      for (final (holds, manager) in sessions) {
        final t = await terminal(tester);
        t.hub
          ..dishes = {sold.theWeek: apart.apartWeek()}
          ..sales = {sales.theWeek: sales.week(), '': sales.today()};
        tester.view.physicalSize = const Size(1100, 2800);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            home: ReportsHubScreen(api: t.api, token: 'tok-admin', device: 't1', holds: holds),
          ),
        );
        await tester.pumpAndSettle();
        await sold.tapKey(tester, 'reports-hub:dishes-report');
        expect(edits(tester), manager, reason: '$holds');
        await tester.pageBack();
        await tester.pumpAndSettle();
        // and Sales is told, to hand it on
        await sold.tapKey(tester, 'reports-hub:sales-report');
        expect(tester.widget<SalesScreen>(find.byType(SalesScreen)).edits, manager, reason: '$holds');
        await stop(tester);
      }
    });

    testWidgets('Sales hands on what it was told, by both its ways into the list', (tester) async {
      for (final manager in [true, false]) {
        // (the list of the days, and the list by what each dish leaves)
        for (final way in ['sales-dishes', 'sales-cost-dishes']) {
          final t = await terminal(tester);
          t.hub
            ..sales = {sales.theWeek: costedSales(), '': sales.today()}
            ..dishes = {sold.theWeek: apart.apartWeek()};
          tester.view.physicalSize = const Size(1100, 3600);
          final d = sold.Dishes(t);
          await tester.pumpWidget(const SizedBox());
          await tester.pumpWidget(
            MaterialApp(
              home: SalesScreen(
                api: t.api,
                token: 'tok-admin',
                now: () => sold.at(21),
                pickSpan: d.pickSpan,
                edits: manager,
              ),
            ),
          );
          await tester.pumpAndSettle();
          await sold.tapKey(tester, way);
          expect(edits(tester), manager, reason: '$way $manager');
          await stop(tester);
        }
      }
    });

    testWidgets('Sales opened by something that says nothing is taken for anybody\'s', (tester) async {
      final t = await terminal(tester);
      t.hub
        ..sales = {sales.theWeek: sales.week(), '': sales.today()}
        ..dishes = {sold.theWeek: apart.apartWeek()};
      tester.view.physicalSize = const Size(1100, 3600);
      final d = sold.Dishes(t);
      await tester.pumpWidget(
        MaterialApp(
          home: SalesScreen(api: t.api, token: 'tok-admin', now: () => sold.at(21), pickSpan: d.pickSpan),
        ),
      );
      await tester.pumpAndSettle();
      await sold.tapKey(tester, 'sales-dishes');
      // nothing said is not a manager's: the button asks for the PIN
      expect(edits(tester), isFalse);
      await ownOf(tester, 'EGGROLL');
      expect(find.text('Manager PIN'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('Dishes sold opened by something that says nothing is taken for anybody\'s too', (tester) async {
      final t = await terminal(tester);
      t.hub
        ..dishes = {sold.theWeek: apart.apartWeek(), '': sold.today()}
        ..foodCost = kept();
      tester.view.physicalSize = const Size(1100, 3600);
      final d = sold.Dishes(t);
      await tester.pumpWidget(
        MaterialApp(
          home: DishesScreen(api: t.api, token: 'tok-admin', now: () => sold.at(21), pickSpan: d.pickSpan),
        ),
      );
      await tester.pumpAndSettle();
      expect(edits(tester), isFalse);
      await ownOf(tester, 'EGGROLL');
      expect(find.text('Manager PIN'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('Today', (tester) async {
      for (final (holds, manager) in sessions) {
        await pumpToday(
          tester,
          today: cost.costed(),
          holds: holds,
          size: const Size(390, 844),
          before: (hub) => hub
            ..dishes = {sold.theWeek: apart.apartWeek()}
            ..sales = {sales.theWeek: sales.week(), '': sales.today()},
        );
        await sold.tapKey(tester, 'today-food-cost-list');
        expect(edits(tester), manager, reason: '$holds');
        await stop(tester);
      }
    });

    testWidgets('Today\'s way into Sales', (tester) async {
      for (final (holds, manager) in sessions) {
        await pumpToday(
          tester,
          today: cost.costed(),
          holds: holds,
          size: const Size(390, 844),
          before: (hub) => hub.sales = {sales.theWeek: sales.week(), '': sales.today()},
        );
        await sold.tapKey(tester, 'today-sales-full');
        expect(tester.widget<SalesScreen>(find.byType(SalesScreen)).edits, manager, reason: '$holds');
        await stop(tester);
      }
    });

    testWidgets('Location', (tester) async {
      for (final (holds, manager) in sessions) {
        await tester.pumpWidget(const SizedBox());
        await pumpLocation(
          tester,
          holds: holds,
          hub: (hub) => hub
            ..dishes = {sold.theWeek: apart.apartWeek()}
            ..sales = {sales.theWeek: sales.week(), '': sales.today()},
        );
        await bringUp(tester, 'dishes-report');
        await tester.tap(key('dishes-report'));
        await tester.pumpAndSettle();
        expect(edits(tester), manager, reason: '$holds');
        await tester.pageBack();
        await tester.pumpAndSettle();
        await bringUp(tester, 'sales-report');
        await tester.tap(key('sales-report'));
        await tester.pumpAndSettle();
        expect(tester.widget<SalesScreen>(find.byType(SalesScreen)).edits, manager, reason: '$holds');
        await stop(tester);
      }
    });

    testWidgets('a manager who came in by the reports types a number with no second PIN', (tester) async {
      final t = await terminal(tester);
      t.hub
        ..dishes = {sold.theWeek: apart.apartWeek()}
        ..foodCost = kept();
      tester.view.physicalSize = const Size(1100, 3600);
      await tester.pumpWidget(
        MaterialApp(
          home: ReportsHubScreen(api: t.api, token: 'tok-admin', device: 't1'),
        ),
      );
      await tester.pumpAndSettle();
      await sold.tapKey(tester, 'reports-hub:dishes-report');
      // (the reports open the list on the seven days before today by this device's clock: the pretend hub
      // answers for those)
      t.hub.dishes = {t.hub.dishesAsks.single: apart.apartWeek()};
      await tester.tap(key('dishes-refresh'));
      await tester.pumpAndSettle();
      await ownOf(tester, 'EGGROLL');
      await type(tester, '22');
      await save(tester);
      expect(t.hub.pins, isEmpty);
      expect(t.hub.dishFoodCostSaves, [eggRoll22]);
      expect(t.hub.dishFoodCostAuths, ['Bearer tok-admin']);
      await stop(tester);
    });
  });

  group('on every screen', () {
    for (final (name, size, scale, dark) in [
      ('a small phone', const Size(320, 568), 1.0, false),
      ('a small phone at large type, dark', const Size(320, 568), 1.6, true),
      ('a phone', const Size(390, 844), 1.0, false),
      ('a tablet on its side, dark', const Size(1180, 820), 1.3, true),
    ]) {
      testWidgets('$name: the two buttons and the box fit, and nothing moves under the box', (tester) async {
        final d = await pumpAims(tester, edits: false, token: 'tok-s1', size: size, scale: scale, dark: dark);
        await weeks.openDish(tester, 'EGGROLL', weeks: false);
        final week = tester.getRect(key('dish-weeks:EGGROLL')), own = tester.getRect(key('dish-aim:EGGROLL'));
        // side by side where there is room, the second under the first where there is not: neither is cut
        expect(own.top == week.top ? own.left >= week.right : own.top >= week.bottom, isTrue);
        expect(
          (week.left >= 0, own.left >= 0, week.right <= size.width, own.right <= size.width),
          (true, true, true, true),
        );
        await ownOf(tester, 'EGGROLL');
        await typePin(tester, '9999');
        // The box and its buttons are on the screen. So is the dish's name, except on the small phone at
        // large type, where the words over the box are longer than the screen and scroll under its title.
        final screen = Offset.zero & size;
        for (final part in [if (scale == 1.0) 'dish-aim-name', 'dish-aim-box', 'dish-aim-save']) {
          final at = tester.getRect(key(part));
          expect(screen.contains(at.topLeft) && screen.contains(at.bottomRight), isTrue, reason: part);
        }
        final before = stands(tester);
        await type(tester, '0');
        await save(tester);
        expect(wrong(tester), DishAimDialog.says);
        expect(stands(tester), before);
        await type(tester, '22');
        expect(stands(tester), before);
        await save(tester);
        expect(d.t.hub.dishFoodCostSaves, [eggRoll22]);
        expect(saved(tester), 'Egg roll aims for 22% now');
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }
  });
}
