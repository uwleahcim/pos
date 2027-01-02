import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/points.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/points_dialog.dart';
import 'package:pos_app/setting_search.dart';

import 'dish_for_points_test.dart' show twoDishes;
import 'hub.dart';
import 'location_rows.dart';
import 'slow_days_test.dart' show afternoons, mondays, slowed;
import 'spend_points_test.dart' show key, said, tapKey;

/// Slow days on the bill (docs/points.md, "Slow days on the bill"; from the Toast comparison): where the
/// owner turned it on, a bill that says what its check earns also names the slow times, "Double points on
/// Mondays", so a guest hears of them on any day. The hub writes the bill; the app has the switch, with
/// the others of the bill under Location › Points, off until somebody turns it on. These tests are about
/// that switch, its words, what is saved, and a hub from before it.

const offWords = 'Off: no bill names the days that earn more';
const noneWords = 'No slow time is set above: the bill names none until one is';
// the same under Location, since the hub knows of dates that earn more (one_date_points_test.dart)
const noneSetWords = 'No slow time or later date is set above: the bill names none until one is';
const noBillWords = 'No bill says what a check earns yet: turn on Points on the bill, or Ask for a number on the bill';
const onWords =
    'Under what a check earns, the bill says "Double points on Mondays". Not on a bill of alcoholic drinks alone '
    'or of a catering order';

/// A hub where Mondays earn double and the bills say a guest's points.
Map<String, dynamic> mondaysOnTheBill({bool named = false}) => {
  ...slowed([mondays]),
  'on_bill': true,
  'slow_on_bill': named,
};

void main() {
  group('the rules and their words', () {
    test('a hub from before it says nothing of it, and nothing is said for it', () {
      final older = PointsRules.fromJson(Hub.pointsBeforeSlowOnBill);
      expect((older.slows, older.namesSlow, older.slowOnBill), (true, false, false));
      expect(older.summary, isNot(contains('slow days')));
      // and the hubs from before slow times, and before spending
      expect(PointsRules.fromJson(Hub.pointsBeforeSlow).namesSlow, isFalse);
      expect(PointsRules.fromJson(Hub.pointsOn).namesSlow, isFalse);
    });

    test('off until somebody turns it on; on, the one line says so where a bill can name one', () {
      final off = PointsRules.fromJson(mondaysOnTheBill());
      expect((off.namesSlow, off.slowOnBill), (true, false));
      expect(off.summary, endsWith('100 points take \$10.00 off · on the bill'));
      final on = PointsRules.fromJson(mondaysOnTheBill(named: true));
      expect((on.namesSlow, on.slowOnBill), (true, true));
      expect(on.summary, endsWith('100 points take \$10.00 off · on the bill with slow days'));
      // where the bills ask for a number, they say what a check would earn too
      final asks = PointsRules.fromJson({...mondaysOnTheBill(named: true), 'on_bill': false, 'ask_number': true});
      expect(asks.summary, endsWith('100 points take \$10.00 off · slow days on the bill · bills ask for a number'));
      // beside the free dishes that a bill can name: one part of the line, not two that each say "on the bill"
      final both = {...mondaysOnTheBill(named: true), 'rewards': twoDishes['rewards'], 'rewards_on_bill': true};
      expect(
        PointsRules.fromJson(both).summary,
        endsWith('2 dishes for points · on the bill with free dishes and slow days'),
      );
      expect(
        PointsRules.fromJson({...both, 'on_bill': false, 'ask_number': true}).summary,
        endsWith('2 dishes for points · free dishes and slow days on the bill · bills ask for a number'),
      );
      // not where no bill says what a check earns, nor where no slow time is set: nothing names one
      final silent = PointsRules.fromJson({...mondaysOnTheBill(named: true), 'on_bill': false});
      expect((silent.slowOnBill, silent.summary.contains('slow days')), (true, false));
      final none = PointsRules.fromJson({...Hub.pointsSpent, 'on_bill': true, 'slow_on_bill': true});
      expect((none.slowOnBill, none.summary.contains('slow days')), (true, false));
      // nor while nobody earns
      final stopped = PointsRules.fromJson({...mondaysOnTheBill(named: true), 'on': false, 'per_dollar': '0'});
      expect(stopped.summary, isNot(contains('slow days')));
      // only a plain true is on
      expect(PointsRules.fromJson({...mondaysOnTheBill(), 'slow_on_bill': 'yes'}).slowOnBill, isFalse);
    });

    test('a slow time as the bill names it', () {
      SlowTime of(Map<String, dynamic> json) => SlowTime.of(json)!;
      expect(of(mondays).billWords, 'Double points on Mondays');
      expect(of(afternoons).billWords, '1.5 times the points on Mondays and Tuesdays, 2 PM to 5 PM');
      expect(
        of({
          'days': [0, 1, 2, 3, 4, 5, 6],
          'times': '3',
        }).billWords,
        'Triple points every day',
      );
    });

    test('what stands under the switch', () {
      final monday = SlowTime.of(mondays)!, afternoon = SlowTime.of(afternoons)!;
      expect(slowOnBillWords(on: false, slow: [monday], earnsSaid: true), offWords);
      expect(slowOnBillWords(on: true, slow: const [], earnsSaid: true), noneWords);
      expect(slowOnBillWords(on: true, slow: [monday], earnsSaid: false), noBillWords);
      expect(slowOnBillWords(on: true, slow: [monday], earnsSaid: true), onWords);
      expect(
        slowOnBillWords(on: true, slow: [monday, afternoon], earnsSaid: true),
        startsWith('Under what a check earns, the bill says "Double points on Mondays", and the other slow time. '),
      );
      expect(
        slowOnBillWords(on: true, slow: [afternoon, monday, monday, monday], earnsSaid: true),
        startsWith(
          'Under what a check earns, the bill says "1.5 times the points on Mondays and Tuesdays, 2 PM to 5 PM", '
          'and the 3 other slow times. ',
        ),
      );
      // off says off whatever else is so
      expect(slowOnBillWords(on: false, slow: const [], earnsSaid: false), offWords);
    });

    test('a save says it only to a hub that can name them', () {
      PointsChange saving(bool? slowOnBill) => PointsChange(
        perDollar: '1',
        dineIn: true,
        takeout: true,
        delivery: true,
        catering: true,
        alcohol: false,
        days: 365,
        slowOnBill: slowOnBill,
      );
      expect(saving(null).toJson().keys, isNot(contains('slow_on_bill')));
      expect(saving(true).toJson()['slow_on_bill'], isTrue);
      expect(saving(false).toJson()['slow_on_bill'], isFalse);
      // each part of the rules is said on its own
      expect(saving(true).toJson().keys, isNot(contains('slow')));
      expect(saving(true).toJson().keys, isNot(contains('on_bill')));
    });

    test('Location finds the switch by what an owner would type', () {
      for (final typed in ['slow days on the bill', 'receipt', 'which days', 'tell guests', 'double points']) {
        final found = findSettings(typed, locationSettings).map((entry) => entry.title);
        expect(found, contains('Slow days on the bill'), reason: typed);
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
    String under(WidgetTester tester) =>
        (tester.widget<SwitchListTile>(key('points-slow-on-bill')).subtitle! as Text).data!;

    testWidgets('no bill names a slow day until a manager turns it on', (tester) async {
      final t = await pumpLocation(tester, points: mondaysOnTheBill());
      expect(rowWords(tester), isNot(contains('slow days')));
      await tapKey(tester, 'points');
      // with the other switches of the bill, the last of them
      expect(said(tester, 'points-bill'), 'On the bill');
      expect(
        tester.getTopLeft(key('points-slow-on-bill')).dy,
        greaterThan(tester.getTopLeft(key('points-ask-number')).dy),
      );
      expect((tester.widget<SwitchListTile>(key('points-slow-on-bill')).title! as Text).data, 'Slow days on the bill');
      expect((on(tester, 'points-slow-on-bill'), under(tester)), (false, offWords));

      await tapKey(tester, 'points-slow-on-bill');
      expect((on(tester, 'points-slow-on-bill'), under(tester)), (true, onWords));
      expect(t.hub.pointsSaves, isEmpty); // nothing is saved before Save
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsNothing);
      expect(t.hub.pointsAuth, 'Bearer tok-admin');
      final saved = t.hub.pointsSaves.single;
      expect(saved['slow_on_bill'], isTrue);
      // earning, the slow times and the other switches are saved as they stood
      expect((saved['per_dollar'], saved['on_bill'], saved['ask_number']), ('1', true, false));
      expect(saved['slow'], [mondays]);
      expect(rowWords(tester), endsWith('· on the bill with slow days'));
      expect(find.text('Points saved: the next bill printed names the slow days'), findsOneWidget);

      // a save that leaves the switch alone says who earns, as it always did
      await tapKey(tester, 'points');
      expect(on(tester, 'points-slow-on-bill'), isTrue);
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['slow_on_bill'], isTrue);
      expect(find.text('Points saved: they are earned from today'), findsOneWidget);

      // and off again
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-slow-on-bill');
      expect(under(tester), offWords);
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['slow_on_bill'], isFalse);
      expect(rowWords(tester), isNot(contains('slow days')));
      expect(find.text('Points saved: bills name no slow day'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('turned on with no slow time, it says so, and goes by the slow time set above', (tester) async {
      final t = await pumpLocation(tester, points: {...Hub.pointsSpent, 'on_bill': true});
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-slow-on-bill');
      expect(under(tester), noneSetWords);
      // a slow time added above with no day yet is none, and one with a day is named as the bill will
      await tapKey(tester, 'points-slow-add');
      expect(under(tester), noneSetWords);
      await tapKey(tester, 'points-slow-day:0:0');
      expect(under(tester), onWords);
      await tapKey(tester, 'points-slow-times:0:3');
      expect(under(tester), startsWith('Under what a check earns, the bill says "Triple points on Mondays". '));
      await tapKey(tester, 'points-slow-add');
      await tapKey(tester, 'points-slow-day:1:1');
      expect(under(tester), contains('"Triple points on Mondays", and the other slow time. '));
      await tapKey(tester, 'points-slow-remove:1');
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect((saved['slow_on_bill'], (saved['slow'] as List).length), (true, 1));
      // the slow time is what changed about earning: the save says that
      expect(find.text('Points saved: triple points on Mondays, from today'), findsOneWidget);
      expect(rowWords(tester), endsWith('· on the bill with slow days'));
      await stop(tester);
    });

    testWidgets('saved before a slow time is set, the save says the bills wait for one', (tester) async {
      final t = await pumpLocation(tester, points: {...Hub.pointsSpent, 'on_bill': true});
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-slow-on-bill');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['slow_on_bill'], isTrue);
      expect(find.text('Points saved: bills name the slow days once one is set'), findsOneWidget);
      expect(rowWords(tester), isNot(contains('slow days')));
      await stop(tester);
    });

    testWidgets('where no bill says what a check earns, it says which switches do', (tester) async {
      final t = await pumpLocation(tester, points: slowed([mondays]));
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-slow-on-bill');
      expect(under(tester), noBillWords);
      // either of the two is enough
      await tapKey(tester, 'points-ask-number');
      expect(under(tester), onWords);
      await tapKey(tester, 'points-ask-number');
      expect(under(tester), noBillWords);
      await tapKey(tester, 'points-on-bill');
      expect(under(tester), onWords);
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect((saved['slow_on_bill'], saved['on_bill'], saved['ask_number']), (true, true, false));
      // two things about the bill changed: the save says the bill goes by them
      expect(find.text('Points saved: the next bill printed goes by them'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a hub from before it: the dialog has no such switch and a save says nothing of it', (tester) async {
      final t = await pumpLocation(
        tester,
        points: {
          ...Hub.pointsBeforeSlowOnBill,
          'slow': [mondays],
        },
      );
      await tapKey(tester, 'points');
      expect(key('points-slow-on-bill'), findsNothing);
      // it has the slow times and the other switches of the bill as before
      expect(key('points-slow:0'), findsOneWidget);
      expect(key('points-ask-number'), findsOneWidget);
      await tapKey(tester, 'points-on-bill');
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect(saved.keys, isNot(contains('slow_on_bill')));
      expect(saved['on_bill'], isTrue);
      expect(saved['slow'], [mondays]);
      await stop(tester);
    });

    testWidgets('on a small phone with large type, light and dark, the switch is whole', (tester) async {
      for (final dark in [false, true]) {
        final t = await terminal(tester);
        t.hub.points = {
          ...slowed([afternoons, mondays]),
          'on_bill': true,
        };
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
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
        await tapKey(tester, 'points-slow-on-bill');
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        expect(
          under(tester),
          startsWith(
            'Under what a check earns, the bill says "1.5 times the points on Mondays and Tuesdays, 2 PM to 5 PM", '
            'and the other slow time. ',
          ),
        );
        // the whole of the switch is on the screen, its words under it
        final tile = tester.getRect(key('points-slow-on-bill'));
        expect(tile.left, greaterThanOrEqualTo(0));
        expect(tile.right, lessThanOrEqualTo(320));
        await tapKey(tester, 'points-save');
        expect(find.byType(PointsDialog), findsNothing);
        expect(t.hub.points!['slow_on_bill'], isTrue);
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await stop(tester);
      }
    });
  });
}
