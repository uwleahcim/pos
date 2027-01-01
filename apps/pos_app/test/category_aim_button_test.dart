import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/dishes_report.dart';
import 'package:pos_app/screens/dish_aim_dialog.dart';

import 'category_food_cost_test.dart' as held;
import 'dish_aim_button_test.dart' as dish;
import 'dish_apart_test.dart' as apart;
import 'dishes_report_test.dart' as sold;
import 'food_cost_weeks_test.dart' as weeks;
import 'hub.dart';
import 'powers_test.dart' show typePin;

/// A category's number from Dishes sold (docs/food-cost-aim.md, "A category's number from Dishes sold"): the
/// category the list is showing has a button over the list, "Its own food cost", the same as a dish has
/// under its line, that gives the category a percent of its own to aim for right there, behind a manager's
/// PIN. The hub keeps the number and is told the one category and nothing else. These tests are about the
/// button, the box it opens, who is asked for a PIN and when, what is sent, what the screen does once the
/// hub kept it, and that nothing moves while somebody types.

Finder key(String name) => find.byKey(ValueKey(name));

/// The week of `dish_aim_button_test.dart` as a hub with this button says it: the restaurant aims for 30%,
/// and Beer's 15% is said to be Beer's own. No category stands under another.
Map<String, dynamic> week() {
  final report = apart.apartWeek();
  apart.of(report, 'beer')['aim_own'] = 15;
  return report;
}

/// [week] on a menu whose drinks stand under one category that aims for 22%: the cocktails go by it, having
/// none of their own, and Beer has its own 15% before it.
Map<String, dynamic> underWeek() {
  final report = week();
  apart.of(report, 'beer')['aim_above'] = 22;
  apart.of(report, 'cocktails').addAll({'aim_percent': 22, 'aim_above': 22});
  return report;
}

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

/// Picks a category of Dishes sold from the list of categories, which on a small screen is longer than the
/// sheet it is on.
Future<void> show(WidgetTester tester, String id) async {
  await sold.tapKey(tester, 'dishes-category');
  final row = key('dishes-category:$id');
  if (row.evaluate().isEmpty) await tester.scrollUntilVisible(row, 80, scrollable: find.byType(Scrollable).last);
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
}

/// Picks a category where [id] is one, and taps the button for its own food cost.
Future<void> ownOf(WidgetTester tester, [String? id]) async {
  if (id != null) await show(tester, id);
  await sold.tapKey(tester, 'category-aim');
}

/// Whether the button stands beside the weeks, or under them where there is no room beside: never over them
/// and never on top of them.
bool besideOrUnder(Rect week, Rect own) =>
    own.top == week.top ? own.left >= week.right : own.top >= week.bottom && own.left == week.left;

/// Once the hub keeps a category's number, the days read after it say so, as the real hub's would.
void readsBack(Hub hub) => hub.onDishFoodCost = (sent) {
  final after = week();
  final row = apart.of(after, sent['category'] as String);
  if (sent['aim_percent'] case final int percent) {
    row.addAll({'aim_percent': percent, 'aim_own': percent});
  } else {
    row
      ..remove('aim_percent')
      ..remove('aim_own');
  }
  hub.dishes = {sold.theWeek: after, '': sold.today()};
};

TextField box(WidgetTester tester) => tester.widget<TextField>(key('category-aim-box'));

/// What the box holds, and what the line under it says is wrong (null while nothing is).
String holds(WidgetTester tester) => box(tester).controller!.text;
String? wrong(WidgetTester tester) => box(tester).decoration!.errorText;

Future<void> type(WidgetTester tester, String text) async {
  await tester.enterText(key('category-aim-box'), text);
  await tester.pump();
}

Future<void> save(WidgetTester tester) async {
  await tester.tap(key('category-aim-save'));
  await tester.pumpAndSettle();
}

/// What the bar at the foot of the screen says once a number is kept; null where there is none.
String? saved(WidgetTester tester) => key('category-aim-saved').evaluate().isEmpty
    ? null
    : tester.widget<Text>(find.descendant(of: key('category-aim-saved'), matching: find.bySubtype<Text>())).data;

/// Where the box, the line under it and the buttons stand: what must not move while somebody types.
(Rect, Rect, Size) stands(WidgetTester tester) => (
  tester.getRect(key('category-aim-box')),
  tester.getRect(key('category-aim-save')),
  tester.getSize(find.byType(AlertDialog)),
);

/// Which category the button of the categories names: the one the list is showing.
String shown(WidgetTester tester) =>
    tester.widget<Text>(find.descendant(of: key('dishes-category'), matching: find.bySubtype<Text>()).first).data!;

/// What the box says of a category, but for what it goes by with the box empty.
String about(String otherwise) =>
    'The percent of their price the dishes of this category may cost you to make: for a category that is not '
    'like the rest of the menu, such as the bar or the sushi. A category under this one goes by it too, and a '
    'dish with a number of its own keeps that. $otherwise It changes no price by itself.';

const byRestaurant = 'With the box empty they go by the restaurant\'s 30%.';
const byAbove = 'With the box empty they go by the 22% of the category above this one.';
const byNothing =
    'With the box empty they are held against nothing: neither the restaurant nor a category above this one has '
    'a number.';

const beer12 = {'category': 'beer', 'aim_percent': 12};
const sides28 = {'category': 'sides', 'aim_percent': 28};

void main() {
  group('the call', () {
    testWidgets('sends the one category and its number with the token, and reads all the hub keeps', (tester) async {
      final t = await terminal(tester);
      t.hub.foodCost = dish.kept();
      final after = await t.api.saveCategoryFoodCost('tok-admin', 'sides', 28);
      expect(t.hub.categoryFoodCostSaves, [sides28]);
      expect(t.hub.categoryFoodCostAuths, ['Bearer tok-admin']);
      expect(after.percent, 30);
      expect(after.categories, {'beer': 15, 'sides': 28});
      expect(after.dishes, {'SPRING': 85, 'WINGS': 45});
      // no number is sent as none: the category loses its own
      final without = await t.api.saveCategoryFoodCost('tok-admin', 'beer', null);
      expect(t.hub.categoryFoodCostSaves.last, {'category': 'beer', 'aim_percent': null});
      expect(without.categories, {'sides': 28});
      // neither the call that sends every number at once nor a dish's is used for it
      expect(t.hub.foodCostSaves, isEmpty);
      expect(t.hub.dishFoodCostAuths, isEmpty);
    });

    testWidgets('says what the hub answered where the hub does not take it', (tester) async {
      final t = await terminal(tester);
      t.hub.foodCost = dish.kept();
      Future<int?> status(String token) async {
        try {
          await t.api.saveCategoryFoodCost(token, 'sides', 28);
          return 200;
        } on ApiException catch (err) {
          return err.status;
        }
      }

      expect(await status('tok-s1'), 403); // a server's session
      expect(await status('tok-nobody'), 401); // one the hub never gave
      t.hub.noCategoryFoodCost = true; // a hub from before the call, which has a dish's
      expect(await status('tok-admin'), 404);
      expect(t.hub.categoryFoodCostSaves, isEmpty);
      expect(t.hub.foodCost, dish.kept());
      expect((await t.api.saveDishFoodCost('tok-admin', 'EGGROLL', 22)).dishes['EGGROLL'], 22);
    });
  });

  group('what the hub says of a category', () {
    DishCategory read(Map<String, dynamic> more) => DishCategory.fromJson({'name': 'Beer', 'code': 'beer', ...more});

    test('its own number and the one above it are read apart from the one its dishes go by', () {
      final both = read({'aim_percent': 15, 'aim_own': 15, 'aim_above': 22});
      expect((both.aimPercent, both.aimOwn, both.aimAbove), (15, 15, 22));
      final under = read({'aim_percent': 22, 'aim_above': 22});
      expect((under.aimPercent, under.aimOwn, under.aimAbove), (22, null, 22));
      final alone = read({'aim_percent': 15, 'aim_own': 15});
      expect((alone.aimPercent, alone.aimOwn, alone.aimAbove), (15, 15, null));
    });

    test('a number the hub does not say is none, never nought: a hub from before, and what is no number', () {
      for (final more in <Map<String, dynamic>>[
        {},
        {'aim_percent': 15},
        {'aim_own': null, 'aim_above': null},
        {'aim_own': '15', 'aim_above': '22'},
        {'aim_own': true, 'aim_above': <int>[]},
      ]) {
        final row = read(more);
        expect((row.aimOwn, row.aimAbove), (null, null), reason: '$more');
      }
    });

    test('what an empty box goes by: the category above first, else the restaurant, else nothing', () {
      expect(CategoryAimDialog.otherwiseWords(above: 22, restaurants: 30), byAbove);
      expect(CategoryAimDialog.otherwiseWords(above: 22), byAbove);
      expect(CategoryAimDialog.otherwiseWords(restaurants: 30), byRestaurant);
      expect(CategoryAimDialog.otherwiseWords(), byNothing);
    });
  });

  group('the button', () {
    testWidgets('reads as a dish\'s does, beside the weeks, once a category is picked', (tester) async {
      final d = await pumpAims(tester);
      // all the dishes are no category: the weeks are there, and no button
      expect(key('dishes-weeks'), findsOneWidget);
      expect(key('category-aim'), findsNothing);
      // one with its own number, one that goes by the restaurant's, one nothing sold of
      for (final id in ['drinks:beer', 'dinner:sides', 'drinks:cocktails']) {
        await show(tester, id);
        expect(
          find.descendant(of: key('category-aim'), matching: find.text('Its own food cost')),
          findsOneWidget,
          reason: id,
        );
        expect(besideOrUnder(tester.getRect(key('dishes-weeks')), tester.getRect(key('category-aim'))), isTrue);
      }
      // back to all the dishes, and it is gone again
      await show(tester, 'all');
      expect(key('category-aim'), findsNothing);
      expect(key('dishes-weeks'), findsOneWidget);
      // nothing was asked of the hub for it: the days were read once, no PIN, no number
      expect(d.t.hub.dishesAsks, [sold.theWeek]);
      expect(d.t.hub.pins, isEmpty);
      expect(d.t.hub.categoryFoodCostAuths, isEmpty);
      expect(d.t.hub.foodCostAsks, 0);
      await stop(tester);
    });

    testWidgets('is not there for what the menu has no more', (tester) async {
      await pumpAims(tester);
      await show(tester, ':'); // "Off the menu now": no category of the menu, so no code to keep a number by
      expect(shown(tester), 'Off the menu now');
      expect(key('category-aim'), findsNothing);
      expect(key('dishes-weeks'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('is not there where nothing is aimed for, and the note says nothing of it', (tester) async {
      await pumpAims(tester, of: sold.week());
      await show(tester, 'drinks:beer');
      expect(key('category-aim'), findsNothing);
      expect(weeks.said(tester, 'dishes-note'), isNot(contains('Its own food cost')));
      await stop(tester);

      // where something is aimed for, the note at the foot says where the button is
      await pumpAims(tester);
      expect(
        weeks.said(tester, 'dishes-note'),
        contains(
          ' A dish the menu shows opens to "Its own food cost": with a manager\'s PIN the dish is given a percent '
          'of its own to aim for, right here. A category has the same button over the list once it is picked.',
        ),
      );
      await stop(tester);
    });

    testWidgets('is there alone where the days know no cost and something is aimed for', (tester) async {
      // (the restaurant aims for 30%, and no cost is typed for anything that sold)
      await pumpAims(tester, of: {...sold.week(), 'aim_percent': 30});
      expect(key('dishes-weeks'), findsNothing);
      expect(key('category-aim'), findsNothing);
      await ownOf(tester, 'drinks:beer');
      expect(key('dishes-weeks'), findsNothing);
      expect((weeks.said(tester, 'category-aim-name'), holds(tester)), ('Drinks · Beer', ''));
      await stop(tester);
    });

    testWidgets('is there where a category alone has a number', (tester) async {
      // (the restaurant aims for nothing; Beer for its 15%)
      final only = held.namedWeek(rest: null);
      apart.of(only, 'beer')['aim_own'] = 15;
      await pumpAims(tester, of: only);
      await ownOf(tester, 'dinner:sides');
      expect(weeks.said(tester, 'category-aim-about'), about(byNothing));
      await dish.cancel(tester);
      await ownOf(tester, 'drinks:beer');
      expect((holds(tester), weeks.said(tester, 'category-aim-about')), ('15', about(byNothing)));
      await stop(tester);
    });
  });

  group('a manager\'s session', () {
    testWidgets('opens the box at once, with no PIN: the category, what it goes by, and its number', (tester) async {
      final d = await pumpAims(tester);
      await ownOf(tester, 'drinks:beer');
      expect(find.text('Manager PIN'), findsNothing);
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('Its own food cost')), findsOneWidget);
      // (two menus may each have a category of one name: the box says the menu too, as the weeks do)
      expect(weeks.said(tester, 'category-aim-name'), 'Drinks · Beer');
      expect(weeks.said(tester, 'category-aim-about'), about(byRestaurant));
      expect(holds(tester), '15');
      final look = box(tester).decoration!;
      expect(
        (look.labelText, look.suffixText, look.helperText),
        ('Percent of the price', '%', 'A whole number, 1 to 99. Empty is none of its own'),
      );
      expect(wrong(tester), isNull);
      await dish.cancel(tester);
      expect(key('category-aim-box'), findsNothing);

      // a category with no number of its own: the box is empty
      await ownOf(tester, 'dinner:sides');
      expect((weeks.said(tester, 'category-aim-name'), holds(tester)), ('Dinner · Appetizers', ''));
      expect(weeks.said(tester, 'category-aim-about'), about(byRestaurant));
      await dish.cancel(tester);

      // put away twice: no PIN was asked, nothing was sent, and the days were not read again
      expect(d.t.hub.pins, isEmpty);
      expect(d.t.hub.categoryFoodCostAuths, isEmpty);
      expect(d.t.hub.dishesAsks, [sold.theWeek]);
      expect(saved(tester), isNull);
      await stop(tester);
    });

    testWidgets('a category under another: the box holds its own, and says the one above', (tester) async {
      await pumpAims(tester, of: underWeek());
      // the cocktails go by the 22% of the drinks they stand under: that is not their own, so the box is empty
      await ownOf(tester, 'drinks:cocktails');
      expect((holds(tester), weeks.said(tester, 'category-aim-about')), ('', about(byAbove)));
      await dish.cancel(tester);
      // Beer has its own 15% before it, and would go by the 22% without
      await ownOf(tester, 'drinks:beer');
      expect((holds(tester), weeks.said(tester, 'category-aim-about')), ('15', about(byAbove)));
      await dish.cancel(tester);
      // the appetizers stand under nothing: the restaurant's
      await ownOf(tester, 'dinner:sides');
      expect((holds(tester), weeks.said(tester, 'category-aim-about')), ('', about(byRestaurant)));
      await stop(tester);
    });

    testWidgets('one menu alone: the category is called by its name', (tester) async {
      final one = week();
      (one['categories'] as List).cast<Map<String, dynamic>>().removeWhere((row) => row['menu'] != 'dinner');
      final d = await pumpAims(tester, of: one);
      await ownOf(tester, 'dinner:sides');
      expect(weeks.said(tester, 'category-aim-name'), 'Appetizers');
      await type(tester, '28');
      await save(tester);
      expect(d.t.hub.categoryFoodCostSaves, [sides28]);
      expect(saved(tester), 'Appetizers: its own food cost is 28% now');
      await stop(tester);
    });

    testWidgets('Save sends the one category with the screen\'s session, and the days are read again', (tester) async {
      final d = await pumpAims(tester, before: readsBack);
      await ownOf(tester, 'drinks:beer');
      final head = tester.getRect(key('dishes-category'));
      await type(tester, '12');
      await save(tester);
      // the one category by its code, with the session the reports were opened with, and no PIN
      expect(d.t.hub.categoryFoodCostSaves, [beer12]);
      expect(d.t.hub.categoryFoodCostAuths, ['Bearer tok-admin']);
      expect(d.t.hub.pins, isEmpty);
      // every other number is what it was, and neither other call was used
      expect(d.t.hub.foodCost, {
        ...dish.kept(),
        'categories': {'beer': 12},
      });
      expect(d.t.hub.foodCostSaves, isEmpty);
      expect(d.t.hub.dishFoodCostAuths, isEmpty);
      expect(d.t.hub.foodCostAsks, 0);
      // the box is gone, the screen says what was kept, and the same days were read again
      expect(key('category-aim-box'), findsNothing);
      expect(saved(tester), 'Drinks · Beer: its own food cost is 12% now');
      expect(d.t.hub.dishesAsks, [sold.theWeek, sold.theWeek]);
      // the list still shows the category, the head stands where it stood, and the box now holds what the
      // hub read back
      expect(shown(tester), 'Beer');
      expect(tester.getRect(key('dishes-category')), head);
      await ownOf(tester);
      expect(holds(tester), '12');
      await stop(tester);
    });

    testWidgets('an emptied box takes the category\'s own number away', (tester) async {
      final d = await pumpAims(tester, before: readsBack);
      await ownOf(tester, 'drinks:beer');
      expect(holds(tester), '15');
      await type(tester, '');
      await save(tester);
      expect(d.t.hub.categoryFoodCostSaves, [
        {'category': 'beer', 'aim_percent': null},
      ]);
      expect(d.t.hub.foodCost, {...dish.kept(), 'categories': <String, dynamic>{}});
      expect(saved(tester), 'Drinks · Beer: no food cost of its own now');
      expect(d.t.hub.dishesAsks, [sold.theWeek, sold.theWeek]);
      // the button is still there (the restaurant aims for its 30%), and the box is empty now
      await ownOf(tester);
      expect(holds(tester), '');
      await stop(tester);
    });

    testWidgets('Enter saves as the button does', (tester) async {
      final d = await pumpAims(tester);
      await ownOf(tester, 'dinner:sides');
      await type(tester, '28');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(d.t.hub.categoryFoodCostSaves, [sides28]);
      expect(saved(tester), 'Dinner · Appetizers: its own food cost is 28% now');
      await stop(tester);
    });

    testWidgets('the box takes two digits and nothing else', (tester) async {
      await pumpAims(tester);
      await ownOf(tester, 'dinner:sides');
      for (final (typed, held) in [('22.5', '22'), ('abc', ''), ('-7', '7'), ('250', '25'), (' 9 ', '9')]) {
        await type(tester, typed);
        expect(holds(tester), held, reason: typed);
      }
      await stop(tester);
    });

    testWidgets('a number that is none sends nothing, and nothing moves', (tester) async {
      final d = await pumpAims(tester);
      await ownOf(tester, 'dinner:sides');
      final before = stands(tester);
      await type(tester, '0');
      expect(stands(tester), before);
      await save(tester);
      // the same words under the box, now as what is wrong
      expect(wrong(tester), 'A whole number, 1 to 99. Empty is none of its own');
      expect(stands(tester), before);
      expect(d.t.hub.categoryFoodCostAuths, isEmpty);
      expect((d.t.hub.dishesAsks.length, saved(tester)), (1, null));
      // typed over, the line says the same words as before, and still nothing moves
      await type(tester, '2');
      expect(wrong(tester), isNull);
      expect(stands(tester), before);
      await type(tester, '00');
      await save(tester);
      expect(wrong(tester), DishAimDialog.says);
      expect(d.t.hub.categoryFoodCostAuths, isEmpty);
      await type(tester, '28');
      await save(tester);
      expect(d.t.hub.categoryFoodCostSaves, [sides28]);
      await stop(tester);
    });

    testWidgets('what the hub refuses is said under the box, and stays while somebody types', (tester) async {
      final d = await pumpAims(tester);
      d.t.hub.refuseDishFoodCost = 'a food cost to aim for is a whole percent from 1 to 99';
      await ownOf(tester, 'dinner:sides');
      await type(tester, '28');
      await save(tester);
      expect(wrong(tester), 'a food cost to aim for is a whole percent from 1 to 99');
      expect(key('category-aim-box'), findsOneWidget);
      expect((saved(tester), d.t.hub.dishesAsks.length), (null, 1));
      expect(d.t.hub.foodCost, dish.kept());
      // taken away while somebody types, a longer line would move what is under it: it stays until Save
      final after = stands(tester);
      await type(tester, '29');
      expect(wrong(tester), 'a food cost to aim for is a whole percent from 1 to 99');
      expect(stands(tester), after);
      // and Save can be pressed again
      d.t.hub.refuseDishFoodCost = null;
      await save(tester);
      expect(d.t.hub.categoryFoodCostSaves.last, {'category': 'sides', 'aim_percent': 29});
      expect(saved(tester), 'Dinner · Appetizers: its own food cost is 29% now');
      await stop(tester);
    });

    testWidgets('with no hub nothing is saved, and the box says so and stays', (tester) async {
      final d = await pumpAims(tester);
      d.t.hub.dishFoodCostDown = true;
      await ownOf(tester, 'dinner:sides');
      await type(tester, '28');
      await save(tester);
      expect(wrong(tester), 'The hub is not answering: nothing was saved.');
      expect((holds(tester), saved(tester), d.t.hub.dishesAsks.length), ('28', null, 1));
      // the hub is back: the same box saves
      d.t.hub.dishFoodCostDown = false;
      await save(tester);
      expect(d.t.hub.categoryFoodCostSaves, [sides28]);
      expect(saved(tester), 'Dinner · Appetizers: its own food cost is 28% now');
      await stop(tester);
    });

    testWidgets('a hub older than the button says to update it, and nothing else changes', (tester) async {
      // (a hub that has a dish's button and not yet a category's)
      final d = await pumpAims(tester);
      d.t.hub.noCategoryFoodCost = true;
      await ownOf(tester, 'dinner:sides');
      await type(tester, '28');
      await save(tester);
      expect(wrong(tester), 'This hub is older than this button. Update it first.');
      // (no PIN is asked for it: the hub did not say the session was nobody's)
      expect(find.text('Manager PIN'), findsNothing);
      expect(d.t.hub.pins, isEmpty);
      // nothing went by another call instead: not every number at once, and not as a dish of that code
      expect(d.t.hub.foodCostSaves, isEmpty);
      expect(d.t.hub.dishFoodCostAuths, isEmpty);
      expect(d.t.hub.foodCost, dish.kept());
      await dish.cancel(tester);
      expect((saved(tester), d.t.hub.dishesAsks.length), (null, 1));
      await stop(tester);
    });

    testWidgets('while the hub is asked, neither Save nor Enter sends it a second time', (tester) async {
      final d = await pumpAims(tester);
      final waits = d.t.hub.dishFoodCostHeld = Completer<void>();
      await ownOf(tester, 'dinner:sides');
      await type(tester, '28');
      await tester.tap(key('category-aim-save'));
      await tester.pump();
      expect(tester.widget<FilledButton>(key('category-aim-save')).onPressed, isNull);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(d.t.hub.categoryFoodCostAuths, hasLength(1));
      d.t.hub.dishFoodCostHeld = null;
      waits.complete();
      await tester.pumpAndSettle();
      expect(d.t.hub.categoryFoodCostSaves, [sides28]);
      expect(d.t.hub.categoryFoodCostAuths, hasLength(1));
      await stop(tester);
    });

    testWidgets('a dish of the category keeps its own button and its own call', (tester) async {
      final d = await pumpAims(tester);
      await show(tester, 'dinner:sides');
      await dish.ownOf(tester, 'EGGROLL');
      // the dish's box, which says the dish goes by the restaurant's, and sends the dish
      expect((weeks.said(tester, 'dish-aim-name'), key('category-aim-box').evaluate().length), ('Egg roll', 0));
      await dish.type(tester, '22');
      await dish.save(tester);
      expect(d.t.hub.dishFoodCostSaves, [dish.eggRoll22]);
      expect(d.t.hub.categoryFoodCostAuths, isEmpty);
      expect((dish.saved(tester), saved(tester)), ('Egg roll aims for 22% now', null));
      // and the category's, over the list, sends the category
      await ownOf(tester);
      expect(weeks.said(tester, 'category-aim-name'), 'Dinner · Appetizers');
      await type(tester, '28');
      await save(tester);
      expect(d.t.hub.categoryFoodCostSaves, [sides28]);
      expect(d.t.hub.dishFoodCostSaves, [dish.eggRoll22]);
      expect(d.t.hub.foodCost, {
        'aim_percent': 30,
        'categories': {'beer': 15, 'sides': 28},
        'dishes': {'SPRING': 85, 'WINGS': 45, 'EGGROLL': 22},
      });
      await stop(tester);
    });
  });

  group('somebody else\'s session', () {
    testWidgets('is asked for a manager\'s PIN first, and that session carries the number', (tester) async {
      final d = await pumpAims(tester, edits: false, token: 'tok-s1');
      await ownOf(tester, 'drinks:beer');
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(key('category-aim-box'), findsNothing);
      await typePin(tester, '9999');
      // the hub was asked for a session over the settings, by this device
      expect(d.t.hub.pins, ['9999']);
      expect(d.t.hub.sessionsFor, ['settings']);
      expect(find.text('Manager PIN'), findsNothing);
      expect((weeks.said(tester, 'category-aim-name'), holds(tester)), ('Drinks · Beer', '15'));
      await type(tester, '12');
      await save(tester);
      // the manager's session carried the number; the days are read again with the screen's own
      expect(d.t.hub.categoryFoodCostAuths, ['Bearer tok-admin']);
      expect(d.t.hub.categoryFoodCostSaves, [beer12]);
      expect(d.t.hub.dishesAsks, [sold.theWeek, sold.theWeek]);
      expect(d.t.hub.dishesAuth, 'Bearer tok-s1');
      expect(saved(tester), 'Drinks · Beer: its own food cost is 12% now');
      await stop(tester);
    });

    testWidgets('a PIN that is no manager\'s opens no box', (tester) async {
      final d = await pumpAims(tester, edits: false, token: 'tok-s1');
      await ownOf(tester, 'drinks:beer');
      await typePin(tester, '1111'); // Amy, a server
      expect(find.text('Only a manager can give a category its own food cost'), findsOneWidget);
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(key('category-aim-box'), findsNothing);
      expect(d.t.hub.categoryFoodCostAuths, isEmpty);
      // the manager's, typed into the same box, opens it
      await typePin(tester, '9999');
      expect(key('category-aim-box'), findsOneWidget);
      expect(d.t.hub.pins, ['1111', '9999']);
      await stop(tester);
    });

    testWidgets('the PIN is asked once while Dishes sold stays open, for a category and a dish alike', (tester) async {
      final d = await pumpAims(tester, edits: false, token: 'tok-s1');
      await ownOf(tester, 'dinner:sides');
      await typePin(tester, '9999');
      await type(tester, '28');
      await save(tester);
      // another category, and the first again: the box at once
      for (final id in ['drinks:beer', 'dinner:sides']) {
        await ownOf(tester, id);
        expect(find.text('Manager PIN'), findsNothing, reason: id);
        expect(key('category-aim-box'), findsOneWidget, reason: id);
        await type(tester, '31');
        await save(tester);
      }
      expect(d.t.hub.pins, ['9999']);
      expect(d.t.hub.categoryFoodCostAuths, ['Bearer tok-admin', 'Bearer tok-admin', 'Bearer tok-admin']);
      // a dish's box opens at once too: the one PIN is for both
      await dish.ownOf(tester, 'EGGROLL');
      expect(find.text('Manager PIN'), findsNothing);
      expect(key('dish-aim-box'), findsOneWidget);
      await dish.cancel(tester);
      // a box put away after the PIN keeps the session too
      await ownOf(tester);
      expect(key('category-aim-box'), findsOneWidget);
      expect(d.t.hub.pins, ['9999']);
      await stop(tester);
    });

    testWidgets('the PIN a dish\'s number asked for opens a category\'s box at once', (tester) async {
      final d = await pumpAims(tester, edits: false, token: 'tok-s1');
      await dish.ownOf(tester, 'EGGROLL');
      await typePin(tester, '9999');
      await dish.cancel(tester);
      await ownOf(tester, 'drinks:beer');
      expect(find.text('Manager PIN'), findsNothing);
      expect(holds(tester), '15');
      expect(d.t.hub.pins, ['9999']);
      await stop(tester);
    });

    testWidgets('the PIN box put away opens nothing and sends nothing, and the button asks again', (tester) async {
      final d = await pumpAims(tester, edits: false, token: 'tok-s1');
      await ownOf(tester, 'drinks:beer');
      await dish.cancel(tester);
      expect(find.text('Manager PIN'), findsNothing);
      expect(key('category-aim-box'), findsNothing);
      expect(d.t.hub.pins, isEmpty);
      expect(d.t.hub.categoryFoodCostAuths, isEmpty);
      expect(d.t.hub.dishesAsks, hasLength(1));
      await ownOf(tester);
      expect(find.text('Manager PIN'), findsOneWidget);
      await stop(tester);
    });
  });

  group('a session whose hour is over', () {
    testWidgets('the screen\'s own: the PIN is asked, and the box comes again with what was typed', (tester) async {
      // (a session the hub no longer knows, as a manager's is an hour after the PIN)
      final d = await pumpAims(tester, token: 'tok-old');
      await ownOf(tester, 'drinks:beer');
      expect(holds(tester), '15');
      await type(tester, '12');
      await save(tester);
      // nothing was kept: the hub wants a manager's PIN
      expect(d.t.hub.categoryFoodCostAuths, ['Bearer tok-old']);
      expect(d.t.hub.categoryFoodCostSaves, isEmpty);
      expect(saved(tester), isNull);
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(key('category-aim-box'), findsNothing);
      await typePin(tester, '9999');
      // the box again, for the same category, holding what was typed and not the number it has
      expect((weeks.said(tester, 'category-aim-name'), holds(tester)), ('Drinks · Beer', '12'));
      await save(tester);
      expect(d.t.hub.categoryFoodCostAuths, ['Bearer tok-old', 'Bearer tok-admin']);
      expect(d.t.hub.categoryFoodCostSaves, [beer12]);
      expect(saved(tester), 'Drinks · Beer: its own food cost is 12% now');
      // and the session the PIN bought is the one used from then on
      await ownOf(tester, 'dinner:sides');
      expect(find.text('Manager PIN'), findsNothing);
      await type(tester, '28');
      await save(tester);
      expect(d.t.hub.categoryFoodCostAuths.last, 'Bearer tok-admin');
      expect(d.t.hub.pins, ['9999']);
      await stop(tester);
    });

    testWidgets('one a PIN bought here: the PIN is asked again', (tester) async {
      final d = await pumpAims(tester, edits: false, token: 'tok-s1');
      await ownOf(tester, 'drinks:beer');
      await typePin(tester, '9999');
      d.t.hub.expiredTokens.add('tok-admin'); // its hour runs out with the box open
      await type(tester, '12');
      await save(tester);
      expect(d.t.hub.categoryFoodCostSaves, isEmpty);
      expect(find.text('Manager PIN'), findsOneWidget);
      d.t.hub.expiredTokens.clear();
      await typePin(tester, '9999');
      expect(holds(tester), '12');
      await save(tester);
      expect(d.t.hub.pins, ['9999', '9999']);
      expect(d.t.hub.categoryFoodCostSaves, [beer12]);
      await stop(tester);
    });

    testWidgets('the PIN box put away then leaves everything as it was', (tester) async {
      final d = await pumpAims(tester, token: 'tok-old');
      await ownOf(tester, 'drinks:beer');
      await type(tester, '12');
      await save(tester);
      expect(find.text('Manager PIN'), findsOneWidget);
      await dish.cancel(tester);
      expect(key('category-aim-box'), findsNothing);
      expect(d.t.hub.categoryFoodCostSaves, isEmpty);
      expect((d.t.hub.dishesAsks.length, saved(tester)), (1, null));
      expect(d.t.hub.foodCost, dish.kept());
      expect(shown(tester), 'Beer');
      await stop(tester);
    });

    testWidgets('a session the hub says is no manager\'s is asked for the PIN as well', (tester) async {
      // (a server's session handed to the screen as if it were a manager's: the hub is the one that knows)
      final d = await pumpAims(tester, token: 'tok-s1');
      await ownOf(tester, 'drinks:beer');
      await type(tester, '12');
      await save(tester);
      expect(d.t.hub.categoryFoodCostSaves, isEmpty);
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
        await show(tester, 'drinks:beer');
        final week = tester.getRect(key('dishes-weeks')), own = tester.getRect(key('category-aim'));
        // side by side where there is room, the second under the first where there is not: neither is cut
        expect(besideOrUnder(week, own), isTrue);
        expect(
          (week.left >= 0, own.left >= 0, week.right <= size.width, own.right <= size.width),
          (true, true, true, true),
        );
        // and the button is as high as a finger needs
        expect(own.height >= 40, isTrue);
        await ownOf(tester);
        await typePin(tester, '9999');
        // The box and its buttons are on the screen. So is the category's name, except on the small phone at
        // large type, where the words over the box are longer than the screen and scroll under its title.
        final screen = Offset.zero & size;
        for (final part in [if (scale == 1.0) 'category-aim-name', 'category-aim-box', 'category-aim-save']) {
          final at = tester.getRect(key(part));
          expect(screen.contains(at.topLeft) && screen.contains(at.bottomRight), isTrue, reason: part);
        }
        final before = stands(tester);
        await type(tester, '0');
        await save(tester);
        expect(wrong(tester), DishAimDialog.says);
        expect(stands(tester), before);
        await type(tester, '12');
        expect(stands(tester), before);
        await save(tester);
        expect(d.t.hub.categoryFoodCostSaves, [beer12]);
        expect(saved(tester), 'Drinks · Beer: its own food cost is 12% now');
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }
  });
}
