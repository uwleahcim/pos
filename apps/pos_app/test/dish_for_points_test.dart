import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/moves.dart';
import 'package:pos_app/points.dart';
import 'package:pos_app/pricing.dart';
import 'package:pos_app/screens/discount_sheet.dart';
import 'package:pos_app/screens/dish_finder.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/points_dialog.dart';
import 'package:pos_app/screens/spend_points_dialog.dart';
import 'package:pos_app/setting_search.dart';

import 'check_history_test.dart' show words;
import 'hub.dart';
import 'location_rows.dart';
import 'spend_points_test.dart'
    show askToSpend, enabled, enterPin, key, openSheet, pumpLindas, said, sent, stripPoints, tapKey, type;

/// A free dish for points (docs/points.md, "A free dish for points"; the owner's pick of 2026-11-29 from the
/// Toast comparison): the owner lists dishes and what one of each costs in points, and a guest whose number
/// is on a check trades that many for one of the dish. The hub judges the trade and puts a discount called
/// Points on the dish; these tests are about the list under Location › Points, the way to a trade from the
/// Discount sheet, the box that offers the dishes, the manager's PIN, and the screens saying what the hub
/// said. Until a dish is listed nobody trades, and nothing on a check says anybody can.

const change = PointsChange(
  perDollar: '1',
  dineIn: true,
  takeout: true,
  delivery: true,
  catering: true,
  alcohol: false,
  days: 365,
);

/// A hub that lists egg rolls for 60 points and a quart of General Tso's for 90.
Map<String, dynamic> get twoDishes => {
  ...Hub.pointsSpent,
  'rewards': [Hub.reward('EGGROLL', 60), Hub.reward('GTC', 90, variant: 'GTC:quart')],
};

/// Finds a dish in the box that asks which, by what is typed, and taps it.
Future<void> pickDish(WidgetTester tester, String typed, String variantId) async {
  expect(find.byType(DishFinderDialog), findsOneWidget);
  await tester.enterText(key('dish-finder-typed'), typed);
  await tester.pumpAndSettle();
  await tester.tap(key('dish-found:$variantId'));
  await tester.pumpAndSettle();
}

/// The box alone, opened from a button, on a screen of [size]: what it pops is kept in the list.
Future<List<Object?>> pumpBox(
  WidgetTester tester,
  Map<String, dynamic> offer, {
  Size size = const Size(390, 844),
  double textScale = 1,
  bool dark = false,
}) async {
  final popped = <Object?>[];
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? ThemeData.dark() : null,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => popped.add(
              await showDialog<Object>(
                context: context,
                builder: (_) => SpendPointsDialog(offer: SpendOffer.fromJson(offer), guest: 'Linda Chen'),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return popped;
}

void main() {
  group('the rules and their words', () {
    test('a hub from before it says nothing of it, and nothing is said for it', () {
      final older = PointsRules.fromJson(Hub.pointsBeforeRewards);
      expect((older.asks, older.trades), (true, false));
      expect(older.rewards, isEmpty);
      expect(older.summary, isNot(contains('dish')));
      expect(PointsRules.fromJson(Hub.pointsBeforeAsk).trades, isFalse);
      expect(PointsRules.fromJson(Hub.pointsOn).trades, isFalse);
      // nor does such a hub say anything of dishes on a check
      final offer = SpendOffer.fromJson(Hub.spendable());
      expect((offer.rewards.on, offer.rewards.whyWords, offer.any), (false, null, true));
      expect(offer.rewards.lines, isEmpty);
    });

    test('none until somebody lists one; listed, the one line says how many', () {
      final none = PointsRules.fromJson(Hub.pointsSpent);
      expect((none.trades, none.rewardsWords), (true, null));
      expect(none.rewards, isEmpty);
      expect((none.rewardsMost, none.rewardPointsMost), (30, 100000));
      expect(none.summary, endsWith('100 points take \$10.00 off'));
      final two = PointsRules.fromJson(twoDishes);
      expect(two.rewards.map((one) => (one.id, one.words, one.points)), [
        ('EGGROLL', 'Egg roll', 60),
        ('GTC:quart', "General Tso's Chicken (Quart)", 90),
      ]);
      expect(two.summary, endsWith('100 points take \$10.00 off · 2 dishes for points'));
      final one = PointsRules.fromJson({
        ...Hub.pointsUnspent,
        'rewards': [Hub.reward('EGGROLL', 60)],
        'on_bill': true,
      });
      expect(one.summary, endsWith('points cannot be spent yet · 1 dish for points · on the bill'));
      // earning stopped: what was earned can still be traded, and the line says so; never earned, it does not
      final stopped = PointsRules.fromJson({...twoDishes, 'on': false, 'per_dollar': '0'});
      expect(stopped.summary, endsWith('100 points take \$10.00 off · 2 dishes for points'));
      final never = PointsRules.fromJson({...Hub.pointsOff, 'rewards': twoDishes['rewards']});
      expect(never.summary, 'Off: nobody earns points until you set how many a dollar earns');
    });

    test('a dish of the list is read with care, and sent as the dish, the size and the points alone', () {
      final quart = PointsReward.of(Hub.reward('GTC', 90, variant: 'GTC:quart'))!;
      expect(
        (quart.item, quart.variant, quart.id, quart.gone, quart.barred),
        ('GTC', 'GTC:quart', 'GTC:quart', false, false),
      );
      expect(quart.toJson(), {'item': 'GTC', 'variant': 'GTC:quart', 'points': 90});
      final any = PointsReward.of(Hub.reward('EGGROLL', 60))!;
      expect((any.id, any.words), ('EGGROLL', 'Egg roll'));
      expect(any.toJson(), {'item': 'EGGROLL', 'points': 60});
      expect(any.costing(75).toJson(), {'item': 'EGGROLL', 'points': 75});
      final old = PointsReward.of(Hub.reward('MOOSHU', 120, gone: true, name: "Last year's special"))!;
      expect((old.gone, old.words), (true, "Last year's special"));
      expect(PointsReward.of(Hub.reward('TSINGTAO', 80, barred: true))!.barred, isTrue);
      for (final none in [
        null,
        'EGGROLL',
        <String, dynamic>{},
        {'item': ''},
        {'item': 7},
      ]) {
        expect(PointsReward.of(none), isNull, reason: '$none');
      }
      final rules = PointsRules.fromJson({
        ...Hub.pointsSpent,
        'rewards': [
          Hub.reward('EGGROLL', 60),
          'x',
          null,
          {'points': 5},
        ],
      });
      expect(rules.rewards.map((one) => one.id), ['EGGROLL']);
    });

    test('a save says the list only where it is given', () {
      expect(change.toJson().keys, isNot(contains('rewards')));
      final listed = PointsChange(
        perDollar: '1',
        dineIn: true,
        takeout: true,
        delivery: true,
        catering: true,
        alcohol: false,
        days: 365,
        rewards: [PointsReward.of(Hub.reward('GTC', 90, variant: 'GTC:quart'))!],
      );
      expect(listed.toJson()['rewards'], [
        {'item': 'GTC', 'variant': 'GTC:quart', 'points': 90},
      ]);
      const emptied = PointsChange(
        perDollar: '1',
        dineIn: true,
        takeout: true,
        delivery: true,
        catering: true,
        alcohol: false,
        days: 365,
        rewards: [],
      );
      expect(emptied.toJson()['rewards'], isEmpty);
      expect(listed.toJson().keys, isNot(contains('ask_number')));
    });

    test('what the hub says of dishes on a check: the ones to trade, the ones had, and why none', () {
      final offer = SpendOffer.fromJson(
        Hub.spendable(
          rewards: Hub.rewardsOffer(
            lines: [
              Hub.rewardLine(),
              Hub.rewardLine(
                reward: 'GTC:quart',
                lineId: 'M2',
                name: "General Tso's Chicken (Quart)",
                points: 300,
                short: 60,
              ),
            ],
            had: [
              {'discount_id': 'D7', ...Hub.rewardLine(lineId: 'M3')}..remove('short'),
            ],
          ),
        ),
      );
      final dishes = offer.rewards;
      expect((dishes.on, dishes.pin, dishes.points, dishes.why, dishes.whyWords), (true, true, 240, '', null));
      expect(dishes.lines.map((d) => (d.reward, d.lineId, d.name, d.points, d.amount, d.short, d.can)), [
        ('EGGROLL', 'M1', 'Egg roll', 60, '2.50', 0, true),
        ('GTC:quart', 'M2', "General Tso's Chicken (Quart)", 300, '2.50', 60, false),
      ]);
      expect(dishes.had.map((d) => (d.lineId, d.points)), [('M3', 60)]);
      expect(dishes.listedWords(), "Egg roll 60 points · General Tso's Chicken (Quart) 90 points");

      RewardOffers why(String code, {List<Map<String, dynamic>>? had}) =>
          RewardOffers.fromJson(Hub.rewardsOffer(why: code, lines: const [], had: had ?? const []));
      expect(why('closed').whyWords, 'This check is closed. Reopen it to trade points for a dish.');
      expect(why('no_guest').whyWords, "No guest's number is on this check. Type it first, then trade their points.");
      expect(why('').whyWords, 'No dish on this check can be had for points.');
      expect(why('', had: [Hub.rewardLine()]).whyWords, 'No dish on this check can be had for points any more.');
      // a long list is cut short
      final many = RewardOffers.fromJson(
        Hub.rewardsOffer(
          listed: [
            for (var n = 1; n <= 7; n++) {'id': 'D$n', 'name': 'Dish $n', 'size': '', 'points': n * 10},
          ],
        ),
      );
      expect(
        many.listedWords(),
        'Dish 1 10 points · Dish 2 20 points · Dish 3 30 points · Dish 4 40 points · and 3 more',
      );
      // off: nothing is said, whatever else the answer holds
      final off = RewardOffers.fromJson(Hub.rewardsOffer(on: false));
      expect((off.on, off.whyWords, off.why), (false, null, 'no_rewards'));
      expect(off.lines, isEmpty);
      expect(RewardOffers.fromJson(null).on, isFalse);
      // points worth no money and a dish listed: there is something to do with points on a check
      final only = SpendOffer.fromJson(Hub.spendable(on: false, why: 'off', most: 0, rewards: Hub.rewardsOffer()));
      expect((only.spend.on, only.can, only.any), (false, false, true));
      expect(SpendOffer.fromJson(Hub.spendable(on: false, why: 'off', most: 0)).any, isFalse);
    });

    test('Location finds the list by what an owner would type', () {
      for (final typed in ['free dish', 'reward', 'redeem', 'spring rolls', 'trade']) {
        final found = findSettings(typed, locationSettings).map((entry) => entry.title);
        expect(found, contains('A free dish for points'), reason: typed);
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

    testWidgets('no dish is had for points until a manager lists one', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      expect(rowWords(tester), isNot(contains('dish')));
      await tapKey(tester, 'points');
      // under spending, whose two switches count for a trade, and above what the bill says
      expect(said(tester, 'points-rewards'), 'A free dish for points');
      expect(tester.getTopLeft(key('points-rewards')).dy, greaterThan(tester.getTopLeft(key('points-spend-pin')).dy));
      expect(tester.getTopLeft(key('points-rewards')).dy, lessThan(tester.getTopLeft(key('points-bill')).dy));
      expect(said(tester, 'points-rewards-says'), contains('Nobody trades until you list a dish.'));
      expect(said(tester, 'points-rewards-none'), 'No dish is listed: nobody trades points for one.');

      await tapKey(tester, 'points-reward-add');
      expect(find.text('Which dish for points?'), findsOneWidget);
      await pickDish(tester, 'egg', 'EGGROLL:regular');
      // a dish with one size asks nothing more; its cost is waited for, and nothing saves without it
      expect(find.byType(SimpleDialog), findsNothing);
      expect(find.descendant(of: key('points-reward:EGGROLL:regular'), matching: find.text('Egg roll')), findsOne);
      expect(key('points-rewards-none'), findsNothing);
      expect(
        said(tester, 'points-reward-bad'),
        'Say what each dish costs: a whole number of points, from 1 to 100,000.',
      );
      expect(enabled(tester, 'points-save'), isFalse);
      await type(tester, 'points-reward-cost:EGGROLL:regular', '0');
      expect(enabled(tester, 'points-save'), isFalse);
      await type(tester, 'points-reward-cost:EGGROLL:regular', '60');
      expect(key('points-reward-bad'), findsNothing);
      expect(t.hub.pointsSaves, isEmpty); // nothing is saved before Save
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsNothing);
      expect(t.hub.pointsAuth, 'Bearer tok-admin');
      final saved = t.hub.pointsSaves.single;
      expect(saved['rewards'], [
        {'item': 'EGGROLL', 'variant': 'EGGROLL:regular', 'points': 60},
      ]);
      // earning and spending are saved as they stood
      expect((saved['per_dollar'], saved['worth'], saved['spend_pin'], saved['ask_number']), ('1', '10', true, false));
      expect(rowWords(tester), endsWith('100 points take \$10.00 off · 1 dish for points'));
      expect(find.text('Points saved: 1 dish for points'), findsOneWidget);

      // opened again it is there, as the hub listed it: for any size, since it has one
      await tapKey(tester, 'points');
      expect(find.descendant(of: key('points-reward:EGGROLL'), matching: find.text('Egg roll')), findsOne);
      expect(tester.widget<TextField>(key('points-reward-cost:EGGROLL')).controller!.text, '60');
      // a save that leaves the list alone does not send it, and says who earns as it always did
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last.keys, isNot(contains('rewards')));
      expect(find.text('Points saved: they are earned from today'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a dish with several sizes is listed for one of them or for any, and never twice', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-reward-add');
      await pickDish(tester, 'tso', 'GTC:pint');
      expect(find.text('Any size, for the same points'), findsOneWidget);
      expect(find.text('Pint · \$13.95'), findsOneWidget);
      await tester.tap(key('reward-size:GTC:quart'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: key('points-reward:GTC:quart'), matching: find.text("General Tso's Chicken (Quart)")),
        findsOne,
      );
      await type(tester, 'points-reward-cost:GTC:quart', '90');

      // the same dish for any size as well: one of the two
      await tapKey(tester, 'points-reward-add');
      await pickDish(tester, 'tso', 'GTC:pint');
      await tester.tap(key('reward-size:any'));
      await tester.pumpAndSettle();
      expect(said(tester, 'points-reward-problem'), "General Tso's Chicken (Quart) is on the list already.");
      expect(find.byKey(const ValueKey('points-reward:GTC')), findsNothing);
      // another size of it is another dish of the list
      await tapKey(tester, 'points-reward-add');
      expect(key('points-reward-problem'), findsNothing);
      await pickDish(tester, 'tso', 'GTC:pint');
      await tester.tap(key('reward-size:GTC:pint'));
      await tester.pumpAndSettle();
      await type(tester, 'points-reward-cost:GTC:pint', '55');
      // walking away from the size picks nothing
      await tapKey(tester, 'points-reward-add');
      await pickDish(tester, 'tso', 'GTC:pint');
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.byType(SimpleDialog), findsNothing);

      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['rewards'], [
        {'item': 'GTC', 'variant': 'GTC:quart', 'points': 90},
        {'item': 'GTC', 'variant': 'GTC:pint', 'points': 55},
      ]);
      expect(rowWords(tester), endsWith('· 2 dishes for points'));
      expect(find.text('Points saved: 2 dishes for points'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('what a dish costs is changed, a dish comes off, and an empty list is no list', (tester) async {
      final t = await pumpLocation(tester, points: twoDishes);
      expect(rowWords(tester), endsWith('· 2 dishes for points'));
      await tapKey(tester, 'points');
      expect(key('points-rewards-none'), findsNothing);
      await type(tester, 'points-reward-cost:EGGROLL', '45');
      await tapKey(tester, 'points-reward-remove:GTC:quart');
      expect(key('points-reward:GTC:quart'), findsNothing);
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['rewards'], [
        {'item': 'EGGROLL', 'points': 45},
      ]);
      expect(find.text('Points saved: 1 dish for points'), findsOneWidget);

      await tapKey(tester, 'points');
      await tapKey(tester, 'points-reward-remove:EGGROLL');
      expect(said(tester, 'points-rewards-none'), 'No dish is listed: nobody trades points for one.');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['rewards'], isEmpty);
      expect(rowWords(tester), isNot(contains('dish')));
      expect(find.text('Points saved: no dish can be had for points'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('Cancel saves nothing', (tester) async {
      final t = await pumpLocation(tester, points: twoDishes);
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-reward-remove:EGGROLL');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.pointsSaves, isEmpty);
      expect((t.hub.points!['rewards'] as List).length, 2);
      await stop(tester);
    });

    testWidgets('an alcoholic drink is the hub\'s to refuse, in its words, until points pay for those', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      await tapKey(tester, 'points');
      expect(said(tester, 'points-rewards-how'), contains('no alcoholic drink unless points pay for those'));
      await tapKey(tester, 'points-reward-add');
      await pickDish(tester, 'tsing', 'TSINGTAO:bottle');
      await type(tester, 'points-reward-cost:TSINGTAO:bottle', '80');
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsOneWidget);
      expect(said(tester, 'points-problem'), startsWith('Tsingtao is an alcoholic drink, and points pay for none.'));
      expect(t.hub.points!['rewards'], isEmpty);
      // the switch above, and the same list goes through
      await tapKey(tester, 'points-spend-alcohol');
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsNothing);
      final saved = t.hub.pointsSaves.last;
      expect(saved['spend_alcohol'], isTrue);
      expect(saved['rewards'], [
        {'item': 'TSINGTAO', 'variant': 'TSINGTAO:bottle', 'points': 80},
      ]);
      await stop(tester);
    });

    testWidgets('a dish that left the menu, and a drink points do not pay for, are marked on the list', (tester) async {
      await pumpLocation(
        tester,
        points: {
          ...Hub.pointsSpent,
          'rewards': [
            Hub.reward('EGGROLL', 60),
            Hub.reward('MOOSHU', 120, gone: true, name: "Last year's special"),
            Hub.reward('TSINGTAO', 80, barred: true),
          ],
        },
      );
      await tapKey(tester, 'points');
      expect(
        find.descendant(
          of: key('points-reward:MOOSHU'),
          matching: find.text('Not on the menu any more: nobody can trade for it'),
        ),
        findsOne,
      );
      expect(
        find.descendant(
          of: key('points-reward:TSINGTAO'),
          matching: find.text('An alcoholic drink: not while points pay for none'),
        ),
        findsOne,
      );
      expect(find.descendant(of: key('points-reward:EGGROLL'), matching: find.bySubtype<Text>()), findsNWidgets(2));
      // with the switch turned on in the box, the drink's mark goes
      await tapKey(tester, 'points-spend-alcohol');
      expect(find.text('An alcoholic drink: not while points pay for none'), findsNothing);
      await stop(tester);
    });

    testWidgets('a hub from before it: the box has no such list and a save says nothing of dishes', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsBeforeRewards);
      await tapKey(tester, 'points');
      expect(key('points-rewards'), findsNothing);
      expect(key('points-reward-add'), findsNothing);
      expect(key('points-ask-number'), findsOneWidget); // its bills ask for a number as before
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single.keys, isNot(contains('rewards')));
      await stop(tester);
    });

    testWidgets('on a small phone with large type, light and dark, the list is whole', (tester) async {
      for (final dark in [false, true]) {
        final t = await terminal(tester);
        t.hub.points = {
          ...twoDishes,
          'rewards': [...twoDishes['rewards'] as List, Hub.reward('MOOSHU', 100000, gone: true, name: 'Moo shu pork')],
        };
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
        await tester.ensureVisible(key('points-reward-add'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await tapKey(tester, 'points-reward-add');
        await pickDish(tester, 'tso', 'GTC:pint');
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await tester.tap(key('reward-size:GTC:pint'));
        await tester.pumpAndSettle();
        await type(tester, 'points-reward-cost:GTC:pint', '55');
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await tapKey(tester, 'points-save');
        expect(find.byType(PointsDialog), findsNothing);
        expect((t.hub.points!['rewards'] as List).length, 4);
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await stop(tester);
      }
    });
  });

  group('the way in, from the Discount sheet', () {
    testWidgets('nothing says points where no dish is listed and points are worth no money', (tester) async {
      await pumpLindas(
        tester,
        offer: Hub.spendable(on: false, why: 'off', most: 0, rewards: Hub.rewardsOffer(on: false)),
      );
      await openSheet(tester);
      expect(key('spend-points-chip'), findsNothing);
      await stop(tester);
    });

    testWidgets('a dish listed is enough: the sheet offers the points, worth money or not', (tester) async {
      await pumpLindas(
        tester,
        offer: Hub.spendable(on: false, why: 'off', most: 0, rewards: Hub.rewardsOffer()),
      );
      await openSheet(tester);
      expect(key('spend-points-chip'), findsOneWidget);
      await tapKey(tester, 'spend-points-chip');
      expect(find.byType(SpendPointsDialog), findsOneWidget);
      // the box says the dishes, and nothing of money the points are not worth
      expect(said(tester, 'spend-has'), 'Linda Chen has 240 points.');
      expect(said(tester, 'spend-dishes'), 'A free dish');
      expect(key('spend-why'), findsNothing);
      expect(key('spend-money'), findsNothing);
      expect(key('spend-points'), findsNothing);
      await stop(tester);
    });
  });

  group('trading', () {
    testWidgets('a manager puts in their PIN, and the dish gets a row called Points', (tester) async {
      final t = await pumpLindas(tester, offer: Hub.spendable(rewards: Hub.rewardsOffer()));
      expect(stripPoints(tester), '240 pts');
      await askToSpend(tester);
      // the dish of the check that is on the list, above the money of the points
      expect(find.descendant(of: key('spend-dish:M1'), matching: find.text('Egg roll')), findsOne);
      expect(find.descendant(of: key('spend-dish:M1'), matching: find.text('60 points · \$2.50 off')), findsOne);
      expect(said(tester, 'spend-dish-says'), endsWith('A manager puts in their PIN next.'));
      expect(tester.getTopLeft(key('spend-money')).dy, greaterThan(tester.getTopLeft(key('spend-dish:M1')).dy));
      expect(key('spend-points'), findsOneWidget); // and the money of the points is still to be had
      expect(key('spend-dish-listed'), findsNothing);

      await tapKey(tester, 'spend-dish-go:M1');
      expect(find.byType(SpendPointsDialog), findsNothing);
      expect(find.text('Trading points for a dish needs a manager.'), findsOneWidget);
      expect(sent(t.hub), isEmpty);
      await enterPin(tester, '9999');
      expect(t.hub.purposes, ['adjust']); // whoever may approve a discount

      // the screen says which reward and which dish; what it takes off and costs is the hub's to say
      final (kind, data) = sent(t.hub).single;
      expect(kind, 'discount');
      expect(data['discount_id'], isNotEmpty);
      expect({...data}..remove('discount_id'), {
        'reason': 'points',
        'reward': 'EGGROLL',
        'line_id': 'M1',
        'applied_by': 'Amy',
        'approval': 'tok-o1',
      });
      final id = data['discount_id'] as String;
      expect(
        find.descendant(
          of: key('discount-$id'),
          // (who approved it has no room in a test's letters, twice as wide as a device's)
          matching: find.text('Points · on Egg roll · 60 points'),
        ),
        findsOne,
      );
      expect(find.descendant(of: key('discount-$id'), matching: find.text('(2.50)')), findsOne);
      expect(find.textContaining('16.00'), findsWidgets); // $14.95 and its tax
      expect(stripPoints(tester), '180 pts');

      // asked again, the dish is had, and the box says how to take it back
      await askToSpend(tester);
      expect(key('spend-dish:M1'), findsNothing);
      expect(
        said(tester, 'spend-dish-had:M1'),
        'Egg roll: had for 60 points. To take it back, tap its Points row on the check.',
      );
      expect(said(tester, 'spend-dish-why'), 'No dish on this check can be had for points any more.');
      await tapKey(tester, 'spend-cancel');

      // a tap on the row takes the trade off, and the points are the guest's again
      await tapKey(tester, 'discount-$id');
      expect(sent(t.hub).last.$1, 'remove_discount');
      expect(sent(t.hub).last.$2, {'discount_id': id});
      expect(key('discount-$id'), findsNothing);
      expect(stripPoints(tester), '240 pts');
      await stop(tester);
    });

    testWidgets('where the owner asks for no PIN the trade goes on at once', (tester) async {
      final t = await pumpLindas(tester, offer: Hub.spendable(pin: false, rewards: Hub.rewardsOffer(pin: false)));
      await askToSpend(tester);
      expect(said(tester, 'spend-dish-says'), isNot(contains('PIN')));
      await tapKey(tester, 'spend-dish-go:M1');
      final (kind, data) = sent(t.hub).single;
      expect((kind, data['reward'], data['line_id'], data['applied_by']), ('discount', 'EGGROLL', 'M1', 'Amy'));
      expect(data.containsKey('approval'), isFalse);
      expect(t.hub.pins, isEmpty);
      expect(find.text('Points · on Egg roll · 60 points'), findsOneWidget);
      expect(stripPoints(tester), '180 pts');
      await stop(tester);
    });

    testWidgets('a manager who walks away trades nothing', (tester) async {
      final t = await pumpLindas(tester, offer: Hub.spendable(rewards: Hub.rewardsOffer()));
      await askToSpend(tester);
      await tapKey(tester, 'spend-dish-go:M1');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(sent(t.hub), isEmpty);
      expect(stripPoints(tester), '240 pts');
      await stop(tester);
    });

    testWidgets('what the hub refuses is said in its words, and nothing comes off', (tester) async {
      final t = await pumpLindas(tester, offer: Hub.spendable(pin: false, rewards: Hub.rewardsOffer(pin: false)));
      t.hub.refuseSpend = ('not_enough', 'This guest has 40 points. Egg roll takes 60.');
      await askToSpend(tester);
      await tapKey(tester, 'spend-dish-go:M1');
      expect(sent(t.hub).single.$1, 'discount');
      expect(t.outbox.lastRefusal, 'This guest has 40 points. Egg roll takes 60.');
      expect(find.textContaining('This guest has 40 points. Egg roll takes 60.'), findsOneWidget);
      expect(find.textContaining('Points ·'), findsNothing);
      expect(stripPoints(tester), '240 pts');
      await stop(tester);
    });

    testWidgets('the money of the points is spent from the same box as before', (tester) async {
      final t = await pumpLindas(tester, offer: Hub.spendable(pin: false, rewards: Hub.rewardsOffer(pin: false)));
      await askToSpend(tester);
      await tester.enterText(key('spend-points'), '50');
      await tester.pumpAndSettle();
      await tapKey(tester, 'spend-go');
      final (kind, data) = sent(t.hub).single;
      expect((kind, data['reason'], data['points']), ('discount', 'points', 50));
      expect(data.containsKey('reward'), isFalse);
      expect(find.text('Points · 50 points'), findsOneWidget);
      await stop(tester);
    });
  });

  group('the box, where it offers and where it cannot', () {
    testWidgets('a dish the guest is short of says by how many, and cannot be tapped', (tester) async {
      final popped = await pumpBox(
        tester,
        Hub.spendable(
          points: 70,
          most: 70,
          amount: '7.00',
          rewards: Hub.rewardsOffer(
            points: 70,
            lines: [
              Hub.rewardLine(),
              Hub.rewardLine(
                reward: 'GTC:quart',
                lineId: 'M2',
                name: "General Tso's Chicken (Quart)",
                points: 90,
                short: 20,
              ),
            ],
          ),
        ),
      );
      expect(find.descendant(of: key('spend-dish:M2'), matching: find.text('90 points · 20 points short')), findsOne);
      expect(enabled(tester, 'spend-dish-go:M2'), isFalse);
      expect(enabled(tester, 'spend-dish-go:M1'), isTrue);
      await tapKey(tester, 'spend-dish-go:M1');
      final dish = popped.single! as RewardLine;
      expect((dish.reward, dish.lineId, dish.points), ('EGGROLL', 'M1', 60));
    });

    testWidgets('where the check has no dish of the list the box says what is to be had', (tester) async {
      await pumpBox(tester, Hub.spendable(rewards: Hub.rewardsOffer(lines: const [])));
      expect(said(tester, 'spend-dish-why'), 'No dish on this check can be had for points.');
      expect(
        said(tester, 'spend-dish-listed'),
        "To be had: Egg roll 60 points · General Tso's Chicken (Quart) 90 points.",
      );
      expect(key('spend-dish-says'), findsNothing);
      // the money of the points is offered as it was
      expect(key('spend-points'), findsOneWidget);
      expect(find.descendant(of: key('spend-cancel'), matching: find.text('Cancel')), findsOne);
    });

    testWidgets('no number on the check, or a closed check: said once, and nothing to tap but Close', (tester) async {
      await pumpBox(
        tester,
        Hub.spendable(
          guest: false,
          points: null,
          most: 0,
          amount: '0.00',
          why: 'no_guest',
          rewards: Hub.rewardsOffer(points: null, why: 'no_guest'),
        ),
      );
      expect(key('spend-has'), findsNothing);
      expect(said(tester, 'spend-why'), "No guest's number is on this check. Type it first, then spend their points.");
      expect(key('spend-dish-why'), findsNothing); // the same reason is not said twice
      expect(said(tester, 'spend-dish-listed'), startsWith('To be had: Egg roll 60 points'));
      expect(key('spend-go'), findsNothing);
      expect(find.descendant(of: key('spend-cancel'), matching: find.text('Close')), findsOne);
      await tapKey(tester, 'spend-cancel');

      // points worth no money: the dishes' own reason is the one that is said
      await pumpBox(
        tester,
        Hub.spendable(
          on: false,
          why: 'off',
          most: 0,
          rewards: Hub.rewardsOffer(why: 'closed'),
        ),
      );
      expect(key('spend-why'), findsNothing);
      expect(said(tester, 'spend-dish-why'), 'This check is closed. Reopen it to trade points for a dish.');
      expect(find.descendant(of: key('spend-cancel'), matching: find.text('Close')), findsOne);
    });

    testWidgets('on a small phone with large type, light and dark, the box is whole', (tester) async {
      for (final dark in [false, true]) {
        await pumpBox(
          tester,
          Hub.spendable(
            rewards: Hub.rewardsOffer(
              lines: [
                Hub.rewardLine(),
                Hub.rewardLine(
                  reward: 'GTC:quart',
                  lineId: 'M2',
                  name: "General Tso's Chicken (Quart)",
                  points: 100000,
                  short: 99760,
                ),
              ],
              had: [
                {'discount_id': 'D7', ...Hub.rewardLine(lineId: 'M3', name: 'Spring roll')}..remove('short'),
              ],
            ),
          ),
          size: const Size(320, 568),
          textScale: 1.3,
          dark: dark,
        );
        expect(find.byType(SpendPointsDialog), findsOneWidget);
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await tester.ensureVisible(key('spend-go'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await tapKey(tester, 'spend-cancel');
      }
    });
  });

  group('a dish that changes checks', () {
    Order traded() => readOrder({
      'order_id': 'o1',
      'status': 'open',
      'fields': {'table': 'A7'},
      'lines': {
        'M1': {'item': 'Egg roll', 'qty': 1, 'status': 'active', 'rank': 1},
        'M2': {'item': "General Tso's Chicken", 'qty': 1, 'status': 'active', 'rank': 2},
      },
      'fired': <String, dynamic>{},
      'discounts': {
        'R1': {
          'reason': 'points',
          'kind': 'amount',
          'value': '2.50',
          'line_id': 'M1',
          'active': true,
          'points': 60,
          'reward': 'EGGROLL',
        },
        'D1': {'reason': 'loyalty', 'kind': 'percent', 'value': '10', 'line_id': 'M2', 'active': true},
        'R0': {
          'reason': 'points',
          'kind': 'amount',
          'value': '2.50',
          'line_id': 'M2',
          'active': false,
          'points': 60,
          'reward': 'GTC',
        },
      },
    });

    test('the trade stays behind: no discount is sent along for it, and any other goes as it did', () {
      final order = traded();
      expect(order.traded, ['M1']);
      expect(order.discounts, [(discountId: 'D1', lineId: 'M2')]);
      var n = 0;
      final ops = moveLinesOps(from: order, onto: 'o2', lines: order.activeLines, newId: () => 'N${++n}');
      final taking = ops.first.$2;
      expect(taking.map((op) => op.$1), ['add_line', 'add_line', 'discount']);
      expect(taking.last.$2['from'], {'order_id': 'o1', 'discount_id': 'D1'});
    });

    test('and the screens say so before the dishes go', () {
      final order = traded();
      final egg = order.activeLines.where((line) => line.lineId == 'M1');
      final chicken = order.activeLines.where((line) => line.lineId == 'M2');
      expect((hasTrade(order), hasTrade(order, egg), hasTrade(order, chicken)), (true, true, false));
      expect(
        staysBehind([order], whose: "A7's whole check", to: 'B5'),
        "Points traded for a dish stay behind too: they are the guest's again.",
      );
      final plain = readOrder({
        'order_id': 'o3',
        'status': 'open',
        'fields': {'table': 'A8'},
        'lines': <String, dynamic>{},
        'fired': <String, dynamic>{},
        'discounts': {
          'D9': {'reason': 'loyalty', 'kind': 'percent', 'value': '10', 'line_id': null, 'active': true},
        },
      });
      expect((hasTrade(plain), staysBehind([Order.empty('o4')], whose: 'x', to: 'B5')), (false, null));
      expect(
        staysBehind([plain, order], whose: "A7's whole check", to: 'B5'),
        "The discount on A7's whole check stays behind. Put it on B5's check again if it should count. "
        "Points traded for a dish stay behind too: they are the guest's again.",
      );
    });
  });

  group("in the check's history", () {
    test('points traded for a dish, and taken back off, in words of their own', () {
      expect(
        words('discount', {'name': 'Points', 'kind': 'amount', 'value': '3.25', 'points': 60, 'dish': 'Spring roll'}),
        ['Traded 60 points for Spring roll: \$3.25 off'],
      );
      expect(words('discount_removed', {'name': 'Points', 'points': 60, 'dish': 'Spring roll'}), [
        "Took the points back off Spring roll: 60 points are the guest's again",
      ]);
      // the money of points on the whole check reads as it did
      expect(words('discount', {'name': 'Points', 'kind': 'amount', 'value': '5.00', 'points': 50, 'dish': ''}), [
        'Spent 50 points: \$5.00 off the check',
      ]);
    });
  });

  testWidgets('the sheet the check opens hands points back as points, with whether a PIN is asked', (tester) async {
    // what the tests above lean on: the chip says points were chosen, in a type the screen cannot misread
    for (final pin in [true, false]) {
      Adjustment? popped;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => popped = await showDialog<Adjustment>(
                context: context,
                builder: (_) =>
                    DiscountSheet(rules: const PricingRules(), lines: const [], points: true, pointsPin: pin),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(key('spend-points-chip'));
      await tester.pumpAndSettle();
      expect(popped, isA<PointsChosen>().having((c) => c.needsManager, 'needs a manager', pin));
    }
  });
}
