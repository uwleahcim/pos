import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/food_cost_aim.dart';
import 'package:pos_app/screens/dish_aim_dialog.dart';

import 'category_aim_button_test.dart' as category;
import 'category_food_cost_test.dart' as held;
import 'dish_aim_button_test.dart' as dish;
import 'dish_apart_test.dart' as apart;
import 'dishes_advice_test.dart' as advice;
import 'dishes_report_test.dart' as sold;
import 'food_cost_aim_test.dart' show aimedWeek;
import 'food_cost_weeks_test.dart' as weeks;
import 'hub.dart';
import 'powers_test.dart' show typePin;

/// The restaurant's number from Dishes sold (docs/food-cost-aim.md, "The restaurant's number from Dishes
/// sold"): over the list of all the dishes stands a button, "Food cost to aim for", that types the
/// restaurant's food cost right there, behind a manager's PIN, in the box a dish's and a category's have. It
/// is there for the first number of all too. The hub is told the restaurant's number and nothing of the
/// categories or the dishes. These tests are about the button, the box it opens, who is asked for a PIN and
/// when, what is sent, what the screen does once the hub kept it, and that nothing moves while somebody
/// types.

Finder key(String name) => find.byKey(ValueKey(name));

/// The week of `category_aim_button_test.dart`: the restaurant aims for 30%, Beer for 15% of its own, and two
/// appetizers for their own.
Map<String, dynamic> week() => category.week();

/// What a hub keeps where nobody typed any number yet.
Map<String, dynamic> nothingKept() => {
  'aim_percent': null,
  'categories': <String, dynamic>{},
  'dishes': <String, dynamic>{},
};

/// Dishes sold on [week], as `dish_aim_button_test.dart` opens it.
Future<sold.Dishes> pumpAims(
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
  week: of ?? week(),
  size: size,
  scale: scale,
  dark: dark,
  before: before,
);

/// Dishes sold on a week whose dishes have costs while nothing at all is aimed for: where the first number
/// of all is typed.
Future<sold.Dishes> pumpFirst(WidgetTester tester, {bool edits = true, String token = 'tok-admin'}) => pumpAims(
  tester,
  edits: edits,
  token: token,
  of: advice.sortedWeek(),
  before: (hub) => hub
    ..foodCost = nothingKept()
    // once the hub keeps a number, the days read after it are held against it
    ..onFoodCost = (sent) {
      if (sent['aim_percent'] case final int percent) {
        hub.dishes = {sold.theWeek: aimedWeek(aim: percent), '': sold.today()};
      }
    },
);

/// Taps the button over all the dishes.
Future<void> restaurants(WidgetTester tester) => sold.tapKey(tester, 'restaurant-aim');

/// Once the hub keeps the restaurant's number, the days read after it say so, as the real hub's would.
void readsBack(Hub hub) => hub.onFoodCost = (sent) {
  final after = week();
  if (sent['aim_percent'] case final int percent) {
    after['aim_percent'] = percent;
  } else {
    after.remove('aim_percent');
  }
  hub.dishes = {sold.theWeek: after, '': sold.today()};
};

TextField box(WidgetTester tester) => tester.widget<TextField>(key('restaurant-aim-box'));

/// What the box holds, and what the line under it says is wrong (null while nothing is).
String holds(WidgetTester tester) => box(tester).controller!.text;
String? wrong(WidgetTester tester) => box(tester).decoration!.errorText;

Future<void> type(WidgetTester tester, String text) async {
  await tester.enterText(key('restaurant-aim-box'), text);
  await tester.pump();
}

Future<void> save(WidgetTester tester) async {
  await tester.tap(key('restaurant-aim-save'));
  await tester.pumpAndSettle();
}

/// What the bar at the foot of the screen says once a number is kept; null where there is none.
String? saved(WidgetTester tester) => key('restaurant-aim-saved').evaluate().isEmpty
    ? null
    : tester.widget<Text>(find.descendant(of: key('restaurant-aim-saved'), matching: find.bySubtype<Text>())).data;

/// Where the box, the line under it and the buttons stand: what must not move while somebody types.
(Rect, Rect, Size) stands(WidgetTester tester) => (
  tester.getRect(key('restaurant-aim-box')),
  tester.getRect(key('restaurant-aim-save')),
  tester.getSize(find.byType(AlertDialog)),
);

/// What the box says the number does.
const about =
    'The percent of its price a dish may cost you to make, like 30. Every dish goes by it, unless the dish or '
    'its category has a number of its own. With the box empty those are the only ones held against anything. '
    'It changes no price by itself.';

/// What the line under the box says: the words of the box under Location.
const says = 'A whole number, 1 to 99. Empty is none';

/// What the note at the foot says of the button.
const noted =
    ' Over the list of all the dishes, "Food cost to aim for" is the restaurant\'s number: with a manager\'s PIN '
    'it is typed right here, the first one too.';

const aims28 = {'aim_percent': 28};

void main() {
  group('the call', () {
    testWidgets('sends the restaurant\'s number alone, and the categories and the dishes keep theirs', (tester) async {
      final t = await terminal(tester);
      t.hub.foodCost = dish.kept();
      final after = await t.api.saveFoodCostAim('tok-admin', const FoodCostAim(28));
      expect(t.hub.foodCostSaves, [aims28]);
      expect(t.hub.foodCostSaveAuths, ['Bearer tok-admin']);
      expect(after.percent, 28);
      expect(after.categories, {'beer': 15});
      expect(after.dishes, {'SPRING': 85, 'WINGS': 45});
      // no number is sent as none: the restaurant aims for nothing, and the others still have theirs
      final without = await t.api.saveFoodCostAim('tok-admin', const FoodCostAim());
      expect(t.hub.foodCostSaves.last, {'aim_percent': null});
      expect(without.percent, isNull);
      expect(without.categories, {'beer': 15});
      expect(without.dishes, {'SPRING': 85, 'WINGS': 45});
      // neither a dish's call nor a category's is used for it
      expect(t.hub.dishFoodCostAuths, isEmpty);
      expect(t.hub.categoryFoodCostAuths, isEmpty);
    });

    testWidgets('says what the hub answered where the hub does not take it', (tester) async {
      final t = await terminal(tester);
      t.hub.foodCost = dish.kept();
      Future<int?> status(String token) async {
        try {
          await t.api.saveFoodCostAim(token, const FoodCostAim(28));
          return 200;
        } on ApiException catch (err) {
          return err.status;
        }
      }

      expect(await status('tok-s1'), 403); // a server's session
      expect(await status('tok-nobody'), 401); // one the hub never gave
      expect(t.hub.foodCostSaves, isEmpty);
      expect(t.hub.foodCost, dish.kept());
      t.hub.foodCost = null; // a hub from before any food cost to aim for
      expect(await status('tok-admin'), 404);
    });
  });

  group('the button', () {
    testWidgets('stands beside the weeks over all the dishes, called what the row under Location is', (tester) async {
      final d = await pumpAims(tester);
      expect(category.shown(tester), 'All dishes');
      expect(find.descendant(of: key('restaurant-aim'), matching: find.text('Food cost to aim for')), findsOneWidget);
      expect(
        category.besideOrUnder(tester.getRect(key('dishes-weeks')), tester.getRect(key('restaurant-aim'))),
        isTrue,
      );
      expect(key('category-aim'), findsNothing);
      // a category picked has its own button there, and the restaurant's is gone
      for (final id in ['drinks:beer', 'dinner:sides']) {
        await category.show(tester, id);
        expect(key('restaurant-aim'), findsNothing, reason: id);
        expect(key('category-aim'), findsOneWidget, reason: id);
      }
      // back to all the dishes, and it is there again
      await category.show(tester, 'all');
      expect(key('restaurant-aim'), findsOneWidget);
      expect(key('category-aim'), findsNothing);
      // nothing was asked of the hub for it: the days were read once, no PIN, no number
      expect(d.t.hub.dishesAsks, [sold.theWeek]);
      expect(d.t.hub.pins, isEmpty);
      expect(d.t.hub.foodCostSaveAuths, isEmpty);
      expect(d.t.hub.foodCostAsks, 0);
      await stop(tester);
    });

    testWidgets('is not there for what the menu has no more', (tester) async {
      await pumpAims(tester);
      await category.show(tester, ':');
      expect(category.shown(tester), 'Off the menu now');
      expect(key('restaurant-aim'), findsNothing);
      expect(key('category-aim'), findsNothing);
      await stop(tester);
    });

    testWidgets('the note at the foot says where it is', (tester) async {
      await pumpAims(tester);
      expect(weeks.said(tester, 'dishes-note'), contains(noted));
      await stop(tester);
    });

    testWidgets('is not there where the days know no cost and nothing is aimed for', (tester) async {
      await pumpAims(tester, of: sold.week(), before: (hub) => hub.foodCost = nothingKept());
      expect(key('restaurant-aim'), findsNothing);
      expect(key('dishes-weeks'), findsNothing);
      expect(weeks.said(tester, 'dishes-note'), isNot(contains('Food cost to aim for')));
      await stop(tester);
    });

    testWidgets('is there alone where the days know no cost and something is aimed for', (tester) async {
      // (the restaurant aims for 30%, and no cost is typed for anything that sold)
      await pumpAims(tester, of: {...sold.week(), 'aim_percent': 30});
      expect(key('dishes-weeks'), findsNothing);
      await restaurants(tester);
      expect((weeks.said(tester, 'restaurant-aim-name'), holds(tester)), ('The restaurant', '30'));
      await stop(tester);
    });

    testWidgets('is there where a category alone has a number, and the box is empty', (tester) async {
      // (the restaurant aims for nothing; Beer for its 15%)
      final only = held.namedWeek(rest: null);
      apart.of(only, 'beer')['aim_own'] = 15;
      final d = await pumpAims(tester, of: only, before: (hub) => hub.foodCost = {...dish.kept(), 'aim_percent': null});
      await restaurants(tester);
      expect(holds(tester), '');
      await type(tester, '28');
      await save(tester);
      expect(d.t.hub.foodCostSaves, [aims28]);
      expect(d.t.hub.foodCost, {...dish.kept(), 'aim_percent': 28});
      await stop(tester);
    });
  });

  group('the first number of all', () {
    testWidgets('has its button where the dishes have costs, and nothing else about an aim is there', (tester) async {
      final d = await pumpFirst(tester);
      expect(find.descendant(of: key('restaurant-aim'), matching: find.text('Food cost to aim for')), findsOneWidget);
      expect(key('dishes-over-aim'), findsNothing);
      // the note says where the first number is typed, and nothing of a dish's button or a category's
      expect(weeks.said(tester, 'dishes-note'), contains(noted));
      expect(weeks.said(tester, 'dishes-note'), isNot(contains('Its own food cost')));
      // a dish opens to no button for a number of its own yet, and a category has none over the list
      await weeks.openDish(tester, 'EGGROLL', weeks: false);
      expect(key('dish-aim:EGGROLL'), findsNothing);
      await category.show(tester, 'dinner:sides');
      expect(key('category-aim'), findsNothing);
      expect(key('restaurant-aim'), findsNothing);
      expect(d.t.hub.foodCostSaveAuths, isEmpty);
      await stop(tester);
    });

    testWidgets('typed there, the days are read again and everything about the aim comes with them', (tester) async {
      final d = await pumpFirst(tester);
      await restaurants(tester);
      expect(find.text('Manager PIN'), findsNothing);
      expect((weeks.said(tester, 'restaurant-aim-name'), holds(tester)), ('The restaurant', ''));
      await type(tester, '30');
      await save(tester);
      expect(d.t.hub.foodCostSaves, [
        {'aim_percent': 30},
      ]);
      expect(d.t.hub.foodCost, {...nothingKept(), 'aim_percent': 30});
      expect(saved(tester), 'The restaurant aims for 30% now');
      expect(d.t.hub.dishesAsks, [sold.theWeek, sold.theWeek]);
      // what is over the number is marked now, and a dish and a category have their own buttons
      expect(find.descendant(of: key('dishes-over-aim'), matching: find.text('Over 30%')), findsOneWidget);
      expect(key('restaurant-aim'), findsOneWidget);
      await restaurants(tester);
      expect(holds(tester), '30');
      await dish.cancel(tester);
      await category.show(tester, 'dinner:sides');
      expect(key('category-aim'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('somebody who is no manager is asked for the PIN first', (tester) async {
      final d = await pumpFirst(tester, edits: false, token: 'tok-s1');
      await restaurants(tester);
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(key('restaurant-aim-box'), findsNothing);
      await typePin(tester, '9999');
      await type(tester, '30');
      await save(tester);
      expect(d.t.hub.foodCostSaveAuths, ['Bearer tok-admin']);
      expect(saved(tester), 'The restaurant aims for 30% now');
      await stop(tester);
    });
  });

  group('a manager\'s session', () {
    testWidgets('opens the box at once, with no PIN: whose number it is, what it does, and the number', (tester) async {
      final d = await pumpAims(tester);
      await restaurants(tester);
      expect(find.text('Manager PIN'), findsNothing);
      // (the title is the name of the row under Location, as the button is)
      expect(
        find.descendant(of: find.byType(AlertDialog), matching: find.text('Food cost to aim for')),
        findsOneWidget,
      );
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('Its own food cost')), findsNothing);
      expect(weeks.said(tester, 'restaurant-aim-name'), 'The restaurant');
      expect(weeks.said(tester, 'restaurant-aim-about'), about);
      expect(holds(tester), '30');
      final look = box(tester).decoration!;
      expect((look.labelText, look.suffixText, look.helperText), ('Percent of the price', '%', says));
      expect(wrong(tester), isNull);
      await dish.cancel(tester);
      expect(key('restaurant-aim-box'), findsNothing);
      // put away: no PIN was asked, nothing was sent, and the days were not read again
      expect(d.t.hub.pins, isEmpty);
      expect(d.t.hub.foodCostSaveAuths, isEmpty);
      expect(d.t.hub.dishesAsks, [sold.theWeek]);
      expect(saved(tester), isNull);
      await stop(tester);
    });

    testWidgets('Save sends the restaurant\'s number alone with the screen\'s session, and the days are read again', (
      tester,
    ) async {
      final d = await pumpAims(tester, before: readsBack);
      await restaurants(tester);
      final head = tester.getRect(key('dishes-category'));
      await type(tester, '28');
      await save(tester);
      // the number and nothing of a category or a dish, with the session the reports were opened with
      expect(d.t.hub.foodCostSaves, [aims28]);
      expect(d.t.hub.foodCostSaveAuths, ['Bearer tok-admin']);
      expect(d.t.hub.pins, isEmpty);
      // so every other number is what it was, and neither other call was used
      expect(d.t.hub.foodCost, {...dish.kept(), 'aim_percent': 28});
      expect(d.t.hub.dishFoodCostAuths, isEmpty);
      expect(d.t.hub.categoryFoodCostAuths, isEmpty);
      expect(d.t.hub.foodCostAsks, 0);
      // the box is gone, the screen says what was kept, and the same days were read again
      expect(key('restaurant-aim-box'), findsNothing);
      expect(saved(tester), 'The restaurant aims for 28% now');
      expect(d.t.hub.dishesAsks, [sold.theWeek, sold.theWeek]);
      // the list still shows all the dishes, the head stands where it stood, and the box now holds what the
      // hub read back
      expect(category.shown(tester), 'All dishes');
      expect(tester.getRect(key('dishes-category')), head);
      await restaurants(tester);
      expect(holds(tester), '28');
      await stop(tester);
    });

    testWidgets('an emptied box takes the restaurant\'s number away, and the others keep theirs', (tester) async {
      final d = await pumpAims(tester, before: readsBack);
      await restaurants(tester);
      expect(holds(tester), '30');
      await type(tester, '');
      await save(tester);
      expect(d.t.hub.foodCostSaves, [
        {'aim_percent': null},
      ]);
      expect(d.t.hub.foodCost, {...dish.kept(), 'aim_percent': null});
      expect(saved(tester), 'The restaurant has no food cost to aim for now');
      expect(d.t.hub.dishesAsks, [sold.theWeek, sold.theWeek]);
      // the button is still there (Beer aims for its own), and the box is empty now
      await restaurants(tester);
      expect(holds(tester), '');
      await stop(tester);
    });

    testWidgets('Enter saves as the button does', (tester) async {
      final d = await pumpAims(tester);
      await restaurants(tester);
      await type(tester, '28');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(d.t.hub.foodCostSaves, [aims28]);
      expect(saved(tester), 'The restaurant aims for 28% now');
      await stop(tester);
    });

    testWidgets('the box takes two digits and nothing else', (tester) async {
      await pumpAims(tester);
      await restaurants(tester);
      await type(tester, ''); // (it opened holding the 30)
      for (final (typed, held) in [('22.5', '22'), ('abc', ''), ('-7', '7'), ('250', '25'), (' 9 ', '9')]) {
        await type(tester, typed);
        expect(holds(tester), held, reason: typed);
      }
      await stop(tester);
    });

    testWidgets('a number that is none sends nothing, and nothing moves', (tester) async {
      final d = await pumpAims(tester);
      await restaurants(tester);
      final before = stands(tester);
      await type(tester, '0');
      expect(stands(tester), before);
      await save(tester);
      // the same words under the box, now as what is wrong
      expect(wrong(tester), says);
      expect(stands(tester), before);
      expect(d.t.hub.foodCostSaveAuths, isEmpty);
      expect((d.t.hub.dishesAsks.length, saved(tester)), (1, null));
      // typed over, the line says the same words as before, and still nothing moves
      await type(tester, '2');
      expect(wrong(tester), isNull);
      expect(stands(tester), before);
      await type(tester, '00');
      await save(tester);
      expect(wrong(tester), RestaurantAimDialog.says);
      expect(d.t.hub.foodCostSaveAuths, isEmpty);
      await type(tester, '28');
      await save(tester);
      expect(d.t.hub.foodCostSaves, [aims28]);
      await stop(tester);
    });

    testWidgets('what the hub refuses is said under the box, and stays while somebody types', (tester) async {
      final d = await pumpAims(tester);
      d.t.hub.refuseFoodCost = 'a food cost to aim for is a whole percent from 1 to 99';
      await restaurants(tester);
      await type(tester, '28');
      await save(tester);
      expect(wrong(tester), 'a food cost to aim for is a whole percent from 1 to 99');
      expect(key('restaurant-aim-box'), findsOneWidget);
      expect((saved(tester), d.t.hub.dishesAsks.length), (null, 1));
      expect(d.t.hub.foodCost, dish.kept());
      // taken away while somebody types, a longer line would move what is under it: it stays until Save
      final after = stands(tester);
      await type(tester, '29');
      expect(wrong(tester), 'a food cost to aim for is a whole percent from 1 to 99');
      expect(stands(tester), after);
      // and Save can be pressed again
      d.t.hub.refuseFoodCost = null;
      await save(tester);
      expect(d.t.hub.foodCostSaves.last, {'aim_percent': 29});
      expect(saved(tester), 'The restaurant aims for 29% now');
      await stop(tester);
    });

    testWidgets('with no hub nothing is saved, and the box says so and stays', (tester) async {
      final d = await pumpAims(tester);
      d.t.hub.foodCostDown = true;
      await restaurants(tester);
      await type(tester, '28');
      await save(tester);
      expect(wrong(tester), 'The hub is not answering: nothing was saved.');
      expect((holds(tester), saved(tester), d.t.hub.dishesAsks.length), ('28', null, 1));
      // the hub is back: the same box saves
      d.t.hub.foodCostDown = false;
      await save(tester);
      expect(d.t.hub.foodCostSaves, [aims28]);
      expect(saved(tester), 'The restaurant aims for 28% now');
      await stop(tester);
    });

    testWidgets('a hub older than any food cost to aim for says to update it', (tester) async {
      final d = await pumpFirst(tester);
      d.t.hub.foodCost = null;
      await restaurants(tester);
      await type(tester, '30');
      await save(tester);
      expect(wrong(tester), 'This hub is older than this button. Update it first.');
      // (no PIN is asked for it: the hub did not say the session was nobody's)
      expect(find.text('Manager PIN'), findsNothing);
      expect(d.t.hub.pins, isEmpty);
      // and nothing went by a dish's call or a category's instead
      expect(d.t.hub.dishFoodCostAuths, isEmpty);
      expect(d.t.hub.categoryFoodCostAuths, isEmpty);
      await dish.cancel(tester);
      expect((saved(tester), d.t.hub.dishesAsks.length), (null, 1));
      await stop(tester);
    });

    testWidgets('while the hub is asked, neither Save nor Enter sends it a second time', (tester) async {
      final d = await pumpAims(tester);
      final waits = d.t.hub.foodCostHeld = Completer<void>();
      await restaurants(tester);
      await type(tester, '28');
      await tester.tap(key('restaurant-aim-save'));
      await tester.pump();
      expect(tester.widget<FilledButton>(key('restaurant-aim-save')).onPressed, isNull);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(d.t.hub.foodCostSaveAuths, hasLength(1));
      d.t.hub.foodCostHeld = null;
      waits.complete();
      await tester.pumpAndSettle();
      expect(d.t.hub.foodCostSaves, [aims28]);
      expect(d.t.hub.foodCostSaveAuths, hasLength(1));
      await stop(tester);
    });

    testWidgets('a category and a dish keep their own buttons and their own calls', (tester) async {
      final d = await pumpAims(tester);
      await restaurants(tester);
      await type(tester, '28');
      await save(tester);
      // a dish's box, over all the dishes still, sends the dish
      await dish.ownOf(tester, 'EGGROLL');
      expect((weeks.said(tester, 'dish-aim-name'), key('restaurant-aim-box').evaluate().length), ('Egg roll', 0));
      await dish.type(tester, '22');
      await dish.save(tester);
      expect(d.t.hub.dishFoodCostSaves, [dish.eggRoll22]);
      expect((dish.saved(tester), saved(tester)), ('Egg roll aims for 22% now', null));
      // and a category's, once it is picked, sends the category
      await category.ownOf(tester, 'dinner:sides');
      expect(weeks.said(tester, 'category-aim-name'), 'Dinner · Appetizers');
      await category.type(tester, '31');
      await category.save(tester);
      expect(d.t.hub.categoryFoodCostSaves, [
        {'category': 'sides', 'aim_percent': 31},
      ]);
      expect(d.t.hub.foodCostSaves, [aims28]);
      expect(d.t.hub.foodCost, {
        'aim_percent': 28,
        'categories': {'beer': 15, 'sides': 31},
        'dishes': {'SPRING': 85, 'WINGS': 45, 'EGGROLL': 22},
      });
      await stop(tester);
    });
  });

  group('somebody else\'s session', () {
    testWidgets('is asked for a manager\'s PIN first, and that session carries the number', (tester) async {
      final d = await pumpAims(tester, edits: false, token: 'tok-s1');
      await restaurants(tester);
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(key('restaurant-aim-box'), findsNothing);
      await typePin(tester, '9999');
      // the hub was asked for a session over the settings, by this device
      expect(d.t.hub.pins, ['9999']);
      expect(d.t.hub.sessionsFor, ['settings']);
      expect(find.text('Manager PIN'), findsNothing);
      expect((weeks.said(tester, 'restaurant-aim-name'), holds(tester)), ('The restaurant', '30'));
      await type(tester, '28');
      await save(tester);
      // the manager's session carried the number; the days are read again with the screen's own
      expect(d.t.hub.foodCostSaveAuths, ['Bearer tok-admin']);
      expect(d.t.hub.foodCostSaves, [aims28]);
      expect(d.t.hub.dishesAsks, [sold.theWeek, sold.theWeek]);
      expect(d.t.hub.dishesAuth, 'Bearer tok-s1');
      expect(saved(tester), 'The restaurant aims for 28% now');
      await stop(tester);
    });

    testWidgets('a PIN that is no manager\'s opens no box', (tester) async {
      final d = await pumpAims(tester, edits: false, token: 'tok-s1');
      await restaurants(tester);
      await typePin(tester, '1111'); // Amy, a server
      expect(find.text('Only a manager can say what food cost the restaurant aims for'), findsOneWidget);
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(key('restaurant-aim-box'), findsNothing);
      expect(d.t.hub.foodCostSaveAuths, isEmpty);
      // the manager's, typed into the same box, opens it
      await typePin(tester, '9999');
      expect(key('restaurant-aim-box'), findsOneWidget);
      expect(d.t.hub.pins, ['1111', '9999']);
      await stop(tester);
    });

    testWidgets('the PIN is asked once while Dishes sold stays open, for all three buttons alike', (tester) async {
      final d = await pumpAims(tester, edits: false, token: 'tok-s1');
      await restaurants(tester);
      await typePin(tester, '9999');
      await type(tester, '28');
      await save(tester);
      // the restaurant's again: the box at once
      await restaurants(tester);
      expect(find.text('Manager PIN'), findsNothing);
      await type(tester, '29');
      await save(tester);
      expect(d.t.hub.foodCostSaveAuths, ['Bearer tok-admin', 'Bearer tok-admin']);
      // a dish's box and a category's open at once too: the one PIN is for all of them
      await dish.ownOf(tester, 'EGGROLL');
      expect(find.text('Manager PIN'), findsNothing);
      expect(key('dish-aim-box'), findsOneWidget);
      await dish.cancel(tester);
      await category.ownOf(tester, 'drinks:beer');
      expect(find.text('Manager PIN'), findsNothing);
      expect(key('category-aim-box'), findsOneWidget);
      await dish.cancel(tester);
      // a box put away after the PIN keeps the session too
      await category.show(tester, 'all');
      await restaurants(tester);
      expect(key('restaurant-aim-box'), findsOneWidget);
      expect(d.t.hub.pins, ['9999']);
      await stop(tester);
    });

    testWidgets('the PIN a category\'s number asked for opens the restaurant\'s box at once', (tester) async {
      final d = await pumpAims(tester, edits: false, token: 'tok-s1');
      await category.ownOf(tester, 'drinks:beer');
      await typePin(tester, '9999');
      await dish.cancel(tester);
      await category.show(tester, 'all');
      await restaurants(tester);
      expect(find.text('Manager PIN'), findsNothing);
      expect(holds(tester), '30');
      expect(d.t.hub.pins, ['9999']);
      await stop(tester);
    });

    testWidgets('the PIN box put away opens nothing and sends nothing, and the button asks again', (tester) async {
      final d = await pumpAims(tester, edits: false, token: 'tok-s1');
      await restaurants(tester);
      await dish.cancel(tester);
      expect(find.text('Manager PIN'), findsNothing);
      expect(key('restaurant-aim-box'), findsNothing);
      expect(d.t.hub.pins, isEmpty);
      expect(d.t.hub.foodCostSaveAuths, isEmpty);
      expect(d.t.hub.dishesAsks, hasLength(1));
      await restaurants(tester);
      expect(find.text('Manager PIN'), findsOneWidget);
      await stop(tester);
    });
  });

  group('a session whose hour is over', () {
    testWidgets('the screen\'s own: the PIN is asked, and the box comes again with what was typed', (tester) async {
      // (a session the hub no longer knows, as a manager's is an hour after the PIN)
      final d = await pumpAims(tester, token: 'tok-old');
      await restaurants(tester);
      expect(holds(tester), '30');
      await type(tester, '28');
      await save(tester);
      // nothing was kept: the hub wants a manager's PIN
      expect(d.t.hub.foodCostSaveAuths, ['Bearer tok-old']);
      expect(d.t.hub.foodCostSaves, isEmpty);
      expect(saved(tester), isNull);
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(key('restaurant-aim-box'), findsNothing);
      await typePin(tester, '9999');
      // the box again, holding what was typed and not the number the restaurant has
      expect((weeks.said(tester, 'restaurant-aim-name'), holds(tester)), ('The restaurant', '28'));
      await save(tester);
      expect(d.t.hub.foodCostSaveAuths, ['Bearer tok-old', 'Bearer tok-admin']);
      expect(d.t.hub.foodCostSaves, [aims28]);
      expect(saved(tester), 'The restaurant aims for 28% now');
      // and the session the PIN bought is the one used from then on
      await restaurants(tester);
      expect(find.text('Manager PIN'), findsNothing);
      await type(tester, '29');
      await save(tester);
      expect(d.t.hub.foodCostSaveAuths.last, 'Bearer tok-admin');
      expect(d.t.hub.pins, ['9999']);
      await stop(tester);
    });

    testWidgets('one a PIN bought here: the PIN is asked again', (tester) async {
      final d = await pumpAims(tester, edits: false, token: 'tok-s1');
      await restaurants(tester);
      await typePin(tester, '9999');
      d.t.hub.expiredTokens.add('tok-admin'); // its hour runs out with the box open
      await type(tester, '28');
      await save(tester);
      expect(d.t.hub.foodCostSaves, isEmpty);
      expect(find.text('Manager PIN'), findsOneWidget);
      d.t.hub.expiredTokens.clear();
      await typePin(tester, '9999');
      expect(holds(tester), '28');
      await save(tester);
      expect(d.t.hub.pins, ['9999', '9999']);
      expect(d.t.hub.foodCostSaves, [aims28]);
      await stop(tester);
    });

    testWidgets('the PIN box put away then leaves everything as it was', (tester) async {
      final d = await pumpAims(tester, token: 'tok-old');
      await restaurants(tester);
      await type(tester, '28');
      await save(tester);
      expect(find.text('Manager PIN'), findsOneWidget);
      await dish.cancel(tester);
      expect(key('restaurant-aim-box'), findsNothing);
      expect(d.t.hub.foodCostSaves, isEmpty);
      expect((d.t.hub.dishesAsks.length, saved(tester)), (1, null));
      expect(d.t.hub.foodCost, dish.kept());
      expect(category.shown(tester), 'All dishes');
      await stop(tester);
    });

    testWidgets('a session the hub says is no manager\'s is asked for the PIN as well', (tester) async {
      // (a server's session handed to the screen as if it were a manager's: the hub is the one that knows)
      final d = await pumpAims(tester, token: 'tok-s1');
      await restaurants(tester);
      await type(tester, '28');
      await save(tester);
      expect(d.t.hub.foodCostSaves, isEmpty);
      expect(d.t.hub.foodCost, dish.kept());
      expect(find.text('Manager PIN'), findsOneWidget);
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
        final week = tester.getRect(key('dishes-weeks')), own = tester.getRect(key('restaurant-aim'));
        // side by side where there is room, the second under the first where there is not: neither is cut
        expect(category.besideOrUnder(week, own), isTrue);
        expect(
          (week.left >= 0, own.left >= 0, week.right <= size.width, own.right <= size.width),
          (true, true, true, true),
        );
        // and the button is as high as a finger needs
        expect(own.height >= 40, isTrue);
        await restaurants(tester);
        await typePin(tester, '9999');
        // The box and its buttons are on the screen. So is whose number it is, except on the small phone at
        // large type, where the words over the box are longer than the screen and scroll under its title.
        final screen = Offset.zero & size;
        for (final part in [if (scale == 1.0) 'restaurant-aim-name', 'restaurant-aim-box', 'restaurant-aim-save']) {
          final at = tester.getRect(key(part));
          expect(screen.contains(at.topLeft) && screen.contains(at.bottomRight), isTrue, reason: part);
        }
        final before = stands(tester);
        await type(tester, '0');
        await save(tester);
        expect(wrong(tester), says);
        expect(stands(tester), before);
        await type(tester, '28');
        expect(stands(tester), before);
        await save(tester);
        expect(d.t.hub.foodCostSaves, [aims28]);
        expect(saved(tester), 'The restaurant aims for 28% now');
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }
  });
}
