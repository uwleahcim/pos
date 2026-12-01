import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/points.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/points_dialog.dart';
import 'package:pos_app/setting_search.dart';

import 'dish_for_points_test.dart' show pickDish, twoDishes;
import 'hub.dart';
import 'location_rows.dart';
import 'spend_points_test.dart' show key, said, tapKey, type;

/// Free dishes on the bill (docs/points.md, "Free dishes on the bill"; the owner's pick of 2026-11-29 from
/// the Toast comparison): where the owner turned it on, the guest's bill names the dishes of the owner's list
/// their points already get, or says how many more the nearest one takes. The hub writes the lines and prints
/// the bill; the app has the one switch, under Location › Points › On the bill, off until somebody turns it
/// on. These tests are about that switch, its words, what is saved, and a hub from before it.

const change = PointsChange(
  perDollar: '1',
  dineIn: true,
  takeout: true,
  delivery: true,
  catering: true,
  alcohol: false,
  days: 365,
);

const namesWords =
    "The bill names the dishes of your list the guest's points already get, three at most, or how many more "
    'points the nearest one takes. Never an alcoholic drink';
const noneWords = 'No dish is listed above: the bill names none until one is';
const offWords = 'Off: the bill names no dish to be had for points';

void main() {
  group('the rules and their words', () {
    test('a hub from before it says nothing of it, and nothing is said for it', () {
      final older = PointsRules.fromJson({...Hub.pointsBeforeDishesOnBill, 'rewards': twoDishes['rewards']});
      expect((older.trades, older.namesDishes, older.rewardsOnBill), (true, false, false));
      expect(older.summary, endsWith('2 dishes for points'));
      // and the hubs from before dishes for points, before the bill said points, and before spending
      expect(PointsRules.fromJson(Hub.pointsBeforeRewards).namesDishes, isFalse);
      expect(PointsRules.fromJson(Hub.pointsBeforeBill).namesDishes, isFalse);
      expect(PointsRules.fromJson(Hub.pointsOn).namesDishes, isFalse);
    });

    test('off until somebody turns it on; on, the one line says so where a dish is listed', () {
      final off = PointsRules.fromJson(twoDishes);
      expect((off.namesDishes, off.rewardsOnBill), (true, false));
      expect(off.summary, endsWith('100 points take \$10.00 off · 2 dishes for points'));
      final on = PointsRules.fromJson({...twoDishes, 'rewards_on_bill': true});
      expect((on.namesDishes, on.rewardsOnBill, on.onBill), (true, true, false));
      expect(on.summary, endsWith('2 dishes for points · free dishes on the bill'));
      // beside the other words of the bill, each switch says its own
      final all = PointsRules.fromJson({...twoDishes, 'on_bill': true, 'rewards_on_bill': true, 'ask_number': true});
      expect(
        all.summary,
        endsWith('2 dishes for points · on the bill · free dishes on the bill · bills ask for a number'),
      );
      // no dish listed: there is nothing for a bill to name, and the line does not say it names any
      final none = PointsRules.fromJson({...Hub.pointsSpent, 'rewards_on_bill': true});
      expect(none.rewardsOnBill, isTrue);
      expect(none.summary, endsWith('100 points take \$10.00 off'));
      // earning turned off: points earned before still get a dish, so the line still says it
      final stopped = PointsRules.fromJson({...twoDishes, 'on': false, 'per_dollar': '0', 'rewards_on_bill': true});
      expect(stopped.summary, endsWith('2 dishes for points · free dishes on the bill'));
      final never = PointsRules.fromJson({...Hub.pointsOff, 'rewards_on_bill': true});
      expect(never.summary, 'Off: nobody earns points until you set how many a dollar earns');
      // anything but a plain yes is off
      expect(PointsRules.fromJson({...twoDishes, 'rewards_on_bill': 'yes'}).rewardsOnBill, isFalse);
    });

    test('a save says it only to a hub that can name dishes', () {
      expect(change.toJson().keys, isNot(contains('rewards_on_bill')));
      final on = PointsChange(
        perDollar: change.perDollar,
        dineIn: true,
        takeout: true,
        delivery: true,
        catering: true,
        alcohol: false,
        days: 365,
        rewardsOnBill: true,
      );
      expect(on.toJson()['rewards_on_bill'], isTrue);
      // each part of the rules is said on its own
      expect(on.toJson().keys, isNot(contains('on_bill')));
      expect(on.toJson().keys, isNot(contains('ask_number')));
      expect(on.toJson().keys, isNot(contains('rewards')));
      final off = PointsChange(
        perDollar: change.perDollar,
        dineIn: true,
        takeout: true,
        delivery: true,
        catering: true,
        alcohol: false,
        days: 365,
        rewardsOnBill: false,
      );
      expect(off.toJson()['rewards_on_bill'], isFalse);
    });

    test('Location finds the switch by what an owner would type', () {
      for (final typed in ['free dishes on the bill', 'free dish', 'receipt', 'how many more', 'reward']) {
        final found = findSettings(typed, locationSettings).map((entry) => entry.title);
        expect(found, contains('Free dishes on the bill'), reason: typed);
      }
    });
  });

  group('under Location', () {
    Future<Terminal> pumpLocation(WidgetTester tester, {Map<String, dynamic>? points}) async {
      final t = await terminal(tester);
      t.hub.points = points;
      await tester.pumpWidget(
        MaterialApp(
          home: LocationSettingsScreen(api: t.api, token: 'tok-admin', device: 't1'),
        ),
      );
      await tester.pumpAndSettle();
      await bringUp(tester, 'points');
      return t;
    }

    String rowWords(WidgetTester tester) => ((tester.widget<ListTile>(key('points')).subtitle!) as Text).data!;
    bool on(WidgetTester tester, String name) => tester.widget<SwitchListTile>(key(name)).value;
    double top(WidgetTester tester, String name) => tester.getTopLeft(key(name)).dy;

    testWidgets('no bill names a dish until a manager turns it on', (tester) async {
      final t = await pumpLocation(tester, points: twoDishes);
      expect(rowWords(tester), isNot(contains('free dishes')));
      await tapKey(tester, 'points');
      // under "On the bill": below the guest's points, above asking for a number
      expect(said(tester, 'points-bill'), 'On the bill');
      expect(top(tester, 'points-rewards-on-bill'), greaterThan(top(tester, 'points-on-bill')));
      expect(top(tester, 'points-rewards-on-bill'), lessThan(top(tester, 'points-ask-number')));
      expect(on(tester, 'points-rewards-on-bill'), isFalse);
      expect(find.text(offWords), findsOneWidget);

      await tapKey(tester, 'points-rewards-on-bill');
      expect(on(tester, 'points-rewards-on-bill'), isTrue);
      expect(find.text(namesWords), findsOneWidget);
      // the other switches of the bill are their own
      expect(on(tester, 'points-on-bill'), isFalse);
      expect(on(tester, 'points-ask-number'), isFalse);
      expect(t.hub.pointsSaves, isEmpty); // nothing is saved before Save
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsNothing);
      expect(t.hub.pointsAuth, 'Bearer tok-admin');
      final saved = t.hub.pointsSaves.single;
      expect(saved['rewards_on_bill'], isTrue);
      expect(saved['on_bill'], isFalse);
      expect(saved['ask_number'], isFalse);
      // earning and spending are saved as they stood, and the list is not sent again
      expect(saved['per_dollar'], '1');
      expect(saved['worth'], '10');
      expect(saved.keys, isNot(contains('rewards')));
      expect(rowWords(tester), endsWith('2 dishes for points · free dishes on the bill'));
      expect(find.text('Points saved: the next bill printed names the dishes to be had for points'), findsOneWidget);

      // a save that leaves the switch alone says who earns, as it always did
      await tapKey(tester, 'points');
      expect(on(tester, 'points-rewards-on-bill'), isTrue);
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['rewards_on_bill'], isTrue);
      expect(find.text('Points saved: they are earned from today'), findsOneWidget);

      // and off again
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-rewards-on-bill');
      expect(find.text(offWords), findsOneWidget);
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['rewards_on_bill'], isFalse);
      expect(rowWords(tester), isNot(contains('free dishes')));
      expect(find.text('Points saved: bills name no dish to be had for points'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('turned on with no dish listed, the switch says the bill names none until one is', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-rewards-on-bill');
      expect(find.text(noneWords), findsOneWidget);
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['rewards_on_bill'], isTrue);
      expect(find.text('Points saved: bills name the dishes to be had for points once one is listed'), findsOneWidget);
      // the one line says nothing of it while there is nothing to name
      expect(rowWords(tester), endsWith('100 points take \$10.00 off'));

      // a dish listed in the box: the switch's words follow before anything is saved
      await tapKey(tester, 'points');
      expect(find.text(noneWords), findsOneWidget);
      await tapKey(tester, 'points-reward-add');
      await pickDish(tester, 'egg', 'EGGROLL:regular');
      await type(tester, 'points-reward-cost:EGGROLL:regular', '60');
      expect(find.text(namesWords), findsOneWidget);
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['rewards_on_bill'], isTrue);
      expect(rowWords(tester), endsWith('1 dish for points · free dishes on the bill'));
      expect(find.text('Points saved: 1 dish for points'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a dish and the switch in one save, and every switch of the bill together', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-reward-add');
      await pickDish(tester, 'egg', 'EGGROLL:regular');
      await type(tester, 'points-reward-cost:EGGROLL:regular', '60');
      await tapKey(tester, 'points-rewards-on-bill');
      await tapKey(tester, 'points-save');
      final first = t.hub.pointsSaves.single;
      expect(first['rewards_on_bill'], isTrue);
      expect(first['rewards'], hasLength(1));
      expect(find.text('Points saved: the next bill printed names the dishes to be had for points'), findsOneWidget);

      await tapKey(tester, 'points');
      await tapKey(tester, 'points-on-bill');
      await tapKey(tester, 'points-rewards-on-bill');
      await tapKey(tester, 'points-ask-number');
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.last;
      expect(saved['on_bill'], isTrue);
      expect(saved['rewards_on_bill'], isFalse);
      expect(saved['ask_number'], isTrue);
      expect(find.text('Points saved: the next bill printed goes by them'), findsOneWidget);
      expect(rowWords(tester), endsWith('1 dish for points · on the bill · bills ask for a number'));
      await stop(tester);
    });

    testWidgets('Cancel saves nothing', (tester) async {
      final t = await pumpLocation(tester, points: twoDishes);
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-rewards-on-bill');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.pointsSaves, isEmpty);
      expect(t.hub.points!['rewards_on_bill'], isFalse);
      await stop(tester);
    });

    testWidgets('a hub from before it: the box has no such switch and a save says nothing of it', (tester) async {
      final t = await pumpLocation(tester, points: {...Hub.pointsBeforeDishesOnBill, 'rewards': twoDishes['rewards']});
      await tapKey(tester, 'points');
      expect(key('points-rewards-on-bill'), findsNothing);
      // its bills say a guest's points and ask for a number as before, and its dishes are listed
      expect(key('points-on-bill'), findsOneWidget);
      expect(key('points-ask-number'), findsOneWidget);
      expect(key('points-reward:EGGROLL'), findsOneWidget);
      await tapKey(tester, 'points-on-bill');
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect(saved.keys, isNot(contains('rewards_on_bill')));
      expect(saved['on_bill'], isTrue);
      expect(find.text('Points saved: the next bill printed says them'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('what the hub refuses is said, and the switch stays as it was tapped', (tester) async {
      final t = await pumpLocation(tester, points: twoDishes);
      t.hub.refusePoints = 'rewards_on_bill is true or false';
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-rewards-on-bill');
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsOneWidget);
      expect(said(tester, 'points-problem'), 'rewards_on_bill is true or false');
      expect(on(tester, 'points-rewards-on-bill'), isTrue);
      await stop(tester);
    });

    testWidgets('on a small phone with large type, light and dark, the switch and its words are whole', (tester) async {
      for (final dark in [false, true]) {
        final t = await terminal(tester);
        t.hub.points = twoDishes;
        tester.view.physicalSize = const Size(320, 640);
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? ThemeData.dark() : ThemeData.light(),
            home: LocationSettingsScreen(api: t.api, token: 'tok-admin', device: 't1'),
          ),
        );
        await tester.pumpAndSettle();
        await bringUp(tester, 'points');
        await tapKey(tester, 'points');
        await tapKey(tester, 'points-on-bill');
        await tapKey(tester, 'points-rewards-on-bill');
        await tapKey(tester, 'points-ask-number');
        expect(find.text(namesWords), findsOneWidget);
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await tapKey(tester, 'points-save');
        expect(find.byType(PointsDialog), findsNothing);
        expect(t.hub.points!['rewards_on_bill'], isTrue);
        expect(t.hub.points!['on_bill'], isTrue);
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await stop(tester);
      }
    });
  });
}
