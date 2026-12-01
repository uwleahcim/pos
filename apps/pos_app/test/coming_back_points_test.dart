import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/guests_report.dart';
import 'package:pos_app/points.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/points_dialog.dart';
import 'package:pos_app/setting_search.dart';

import 'guests_report_test.dart' as guests show tapKey;
import 'guests_report_test.dart' show linda, pumpGuests, row;
import 'hub.dart';
import 'location_rows.dart';
import 'points_test.dart' show lindaWithPoints, yearOfPoints;
import 'spend_points_test.dart' show key, said, tapKey, type;

/// Points for coming back (docs/points.md, "Points for coming back"; from the Toast comparison): where the
/// owner set a bonus, a guest who was on no check for the days they set earns it the day they come back. The
/// hub decides who was away and counts the bonus; the app has two boxes under Location › Points, the bonus
/// (empty until somebody types a number) and, beside a bonus, the days away (60 until somebody types
/// another), and says the bonus on the visit that carried it. These tests are about those boxes, their
/// words, what is saved, and a hub from before them.

const change = PointsChange(
  perDollar: '1',
  dineIn: true,
  takeout: true,
  delivery: true,
  catering: true,
  alcohol: false,
  days: 365,
);

const offWords = 'Off: no bonus. Set 50 and a guest who was away 60 days earns 50 points the day they come back';
const noRateWords = 'Not given while the points a dollar are 0: a bonus goes with a check that can earn';
const daysWords = 'How many days on no check, typed or seated, before a visit is a coming back';

/// Linda read closely on a hub where coming back earns 50: her pickup was the day she did.
Map<String, dynamic> lindaBack() {
  final closely = lindaWithPoints();
  return {
    ...closely,
    'guest': {...closely['guest'] as Map, 'points': 149},
    'latest': [
      for (final visit in (closely['latest'] as List).cast<Map<String, dynamic>>())
        {...visit, 'points_back': visit['order_id'] == 'l5' ? 50 : 0},
    ],
  };
}

void main() {
  group('the rules and their words', () {
    test('a hub from before it says nothing of it, and nothing is said for it', () {
      final older = PointsRules.fromJson(Hub.pointsBeforeComingBack);
      expect((older.namesSlow, older.returns, older.earning.back, older.earning.backDays), (true, false, 0, 60));
      expect(older.summary, isNot(contains('coming back')));
      // and the hubs from before the bills named slow days, and before spending
      expect(PointsRules.fromJson(Hub.pointsBeforeSlowOnBill).returns, isFalse);
      expect(PointsRules.fromJson(Hub.pointsOn).returns, isFalse);
    });

    test('none until somebody sets one; set, the one line says it and its days beside the rate', () {
      final off = PointsRules.fromJson(Hub.pointsSpent);
      expect((off.returns, off.earning.back, off.earning.backDays), (true, 0, 60));
      expect((off.backMost, off.backDaysLeast, off.backDaysMost), (10000, 7, 365));
      expect(off.earning.backWords, isNull);
      expect(off.summary, isNot(contains('coming back')));
      final on = PointsRules.fromJson({...Hub.pointsSpent, 'back': 50});
      expect((on.earning.back, on.earning.backWords), (50, '50 points for coming back after 60 days'));
      expect(
        on.summary,
        'The guest who pays earns 1 point a dollar · no points on alcoholic drinks · '
        '50 points for coming back after 60 days · points last a year · 100 points take \$10.00 off',
      );
      // after the bonus for a first visit, where both are set
      final both = PointsRules.fromJson({...Hub.pointsSpent, 'first_visit': 30, 'back': 50, 'back_days': 90});
      expect(
        both.summary,
        contains('· 30 points for a first visit · 50 points for coming back after 90 days · points last'),
      );
      expect(
        PointsRules.fromJson({...Hub.pointsSpent, 'back': 1, 'back_days': 7}).earning.backWords,
        '1 point for coming back after 7 days',
      );
      // kept while nobody earns, and not said: none is given then
      final stopped = PointsRules.fromJson({...Hub.pointsSpent, 'on': false, 'per_dollar': '0', 'back': 50});
      expect((stopped.earning.back, stopped.earning.backWords), (50, null));
      expect(stopped.summary, isNot(contains('coming back')));
      // anything but a whole number is none, and says nothing of what the hub can do
      final odd = PointsRules.fromJson({...Hub.pointsSpent, 'back': 'fifty', 'back_days': 'sixty'});
      expect((odd.returns, odd.earning.back, odd.earning.backDays), (false, 0, 60));
    });

    test('the versions before today say the bonus they gave', () {
      final rules = PointsRules.fromJson({
        ...Hub.pointsSpent,
        'back': 100,
        'earlier': [
          {...Hub.pointsOn, 'back': 50, 'back_days': 30, 'from': '2026-11-01', 'until': '2026-11-15'},
          {...Hub.pointsOn, 'from': '2026-10-01', 'until': '2026-10-31'},
        ],
      });
      expect(rules.earlier.map((was) => (was.earning.back, was.earning.backDays)), [(50, 30), (0, 60)]);
      expect(rules.earlier.map((was) => was.earning.backWords), ['50 points for coming back after 30 days', null]);
    });

    test('a save says it only to a hub that knows of it', () {
      expect(change.toJson().keys, isNot(contains('back')));
      expect(change.toJson().keys, isNot(contains('back_days')));
      PointsChange saving(int points, [int? days]) => PointsChange(
        perDollar: change.perDollar,
        dineIn: true,
        takeout: true,
        delivery: true,
        catering: true,
        alcohol: false,
        days: 365,
        back: points,
        backDays: days,
      );
      expect((saving(50, 90).toJson()['back'], saving(50, 90).toJson()['back_days']), (50, 90));
      // none is said too: it takes a bonus off, and leaves the days as the hub holds them
      expect(saving(0).toJson()['back'], 0);
      expect(saving(0).toJson().keys, isNot(contains('back_days')));
      // each part of the rules is said on its own
      expect(saving(50, 60).toJson().keys, isNot(contains('first_visit')));
      expect(saving(50, 60).toJson().keys, isNot(contains('slow_on_bill')));
    });

    test('Location finds the box by what an owner would type', () {
      for (final typed in ['points for coming back', 'coming back', 'win back', 'stopped coming', 'away', 'return']) {
        final found = findSettings(typed, locationSettings).map((entry) => entry.title);
        expect(found, contains('Points for coming back'), reason: typed);
      }
    });

    test('the visit that carried the bonus says it, and no other does', () {
      final detail = GuestDetail.fromJson(lindaBack());
      final pickup = detail.latest.firstWhere((visit) => visit.orderId == 'l5');
      expect((pickup.points, pickup.pointsBack, pickup.backSaid), (31, 50, '50 points for coming back'));
      expect(pickup.firstSaid, isNull);
      expect(
        detail.latest.where((visit) => visit.orderId != 'l5').map((visit) => visit.backSaid),
        everyElement(isNull),
      );
      // a hub from before it
      final older = GuestDetail.fromJson(lindaWithPoints());
      expect(older.latest.map((visit) => (visit.pointsBack, visit.backSaid)), everyElement((0, null)));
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
    TextField box(WidgetTester tester, String name) => tester.widget<TextField>(key(name));
    bool canSave(WidgetTester tester) => tester.widget<FilledButton>(key('points-save')).onPressed != null;
    double top(WidgetTester tester, String name) => tester.getTopLeft(key(name)).dy;

    testWidgets('coming back earns no bonus until a manager types one', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      expect(rowWords(tester), isNot(contains('coming back')));
      await tapKey(tester, 'points');
      // with what earns: under the bonus for a first visit, above the slow days and how long points last
      expect(top(tester, 'points-back'), greaterThan(top(tester, 'points-first-visit')));
      expect(top(tester, 'points-back'), lessThan(top(tester, 'points-slow')));
      expect(top(tester, 'points-back'), lessThan(top(tester, 'points-days')));
      expect(box(tester, 'points-back').controller!.text, isEmpty);
      expect(box(tester, 'points-back').decoration!.labelText, 'Points for coming back');
      expect(box(tester, 'points-back').decoration!.helperText, offWords);
      // the days away are asked for beside a bonus, and who was away is said once there is one to give
      expect(key('points-back-days'), findsNothing);
      expect(said(tester, 'points-since'), isNot(contains('A guest was away')));

      await type(tester, 'points-back', '50');
      expect(top(tester, 'points-back-days'), greaterThan(top(tester, 'points-back')));
      expect(top(tester, 'points-back-days'), lessThan(top(tester, 'points-slow')));
      expect(box(tester, 'points-back-days').controller!.text, '60');
      expect(box(tester, 'points-back-days').decoration!.labelText, 'Days away');
      expect(box(tester, 'points-back-days').decoration!.helperText, daysWords);
      expect(
        said(tester, 'points-since'),
        contains('A guest was away when their number was on no check for those days and on one before'),
      );
      expect(said(tester, 'points-since'), contains('a new number is not back.'));
      expect(
        said(tester, 'points-since'),
        contains('not with a check of alcoholic drinks alone unless you said drinks earn.'),
      );
      // what it gives and what that is worth, before anything is saved
      expect(
        box(tester, 'points-back').decoration!.helperText,
        'A guest who was away 60 days earns 50 points with the check they pay the day they come back: worth \$5.00',
      );
      await type(tester, 'points-back-days', '90');
      expect(
        box(tester, 'points-back').decoration!.helperText,
        contains('A guest who was away 90 days earns 50 points'),
      );
      expect(t.hub.pointsSaves, isEmpty);
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsNothing);
      expect(t.hub.pointsAuth, 'Bearer tok-admin');
      final saved = t.hub.pointsSaves.single;
      expect((saved['back'], saved['back_days']), (50, 90));
      // the rate, the bonus for a first visit, what points are worth and the bill are saved as they stood
      expect((saved['per_dollar'], saved['first_visit'], saved['worth'], saved['on_bill']), ('1', 0, '10', false));
      expect(rowWords(tester), contains('· 50 points for coming back after 90 days ·'));
      expect(
        find.text('Points saved: a guest who was away 90 days earns 50 points the day they come back, from today'),
        findsOneWidget,
      );

      // opened again it says the bonus and its days
      await tapKey(tester, 'points');
      expect(box(tester, 'points-back').controller!.text, '50');
      expect(box(tester, 'points-back-days').controller!.text, '90');
      // a save that leaves them alone says who earns, as it always did
      await tapKey(tester, 'points-save');
      expect((t.hub.pointsSaves.last['back'], t.hub.pointsSaves.last['back_days']), (50, 90));
      expect(find.text('Points saved: they are earned from today'), findsOneWidget);

      // other days alone are a change of their own
      await tapKey(tester, 'points');
      await type(tester, 'points-back-days', '30');
      await tapKey(tester, 'points-save');
      expect(
        find.text('Points saved: a guest who was away 30 days earns 50 points the day they come back, from today'),
        findsOneWidget,
      );

      // and none again: the box emptied, the days gone with it and kept as they were on the hub
      await tapKey(tester, 'points');
      await type(tester, 'points-back', '');
      expect(key('points-back-days'), findsNothing);
      expect(box(tester, 'points-back').decoration!.helperText, offWords.replaceFirst('60 days', '30 days'));
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['back'], 0);
      expect(t.hub.pointsSaves.last.keys, isNot(contains('back_days')));
      expect(t.hub.points!['back_days'], 30);
      expect(rowWords(tester), isNot(contains('coming back')));
      expect(find.text('Points saved: no bonus for coming back'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('where points cannot be spent the box says the bonus and no money', (tester) async {
      await pumpLocation(tester, points: Hub.pointsUnspent);
      await tapKey(tester, 'points');
      await type(tester, 'points-back', '1');
      expect(
        box(tester, 'points-back').decoration!.helperText,
        'A guest who was away 60 days earns 1 point with the check they pay the day they come back',
      );
      await stop(tester);
    });

    testWidgets('a bonus with no rate is kept and gives nothing, and the box says so', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      await tapKey(tester, 'points');
      await type(tester, 'points-back', '50');
      await type(tester, 'points-rate', '');
      expect(box(tester, 'points-back').decoration!.helperText, noRateWords);
      expect(canSave(tester), isTrue);
      await tapKey(tester, 'points-save');
      expect((t.hub.pointsSaves.single['per_dollar'], t.hub.pointsSaves.single['back']), ('0', 50));
      expect(rowWords(tester), isNot(contains('coming back')));
      expect(find.text('Points saved: nobody earns'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('what is no whole number of points, or no days from 7 to 365, cannot be saved', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      await tapKey(tester, 'points');
      await type(tester, 'points-back', '10001');
      expect(box(tester, 'points-back').decoration!.errorText, 'A whole number of points, from 0 to 10,000');
      expect(canSave(tester), isFalse);
      await type(tester, 'points-back', '10000');
      expect(box(tester, 'points-back').decoration!.errorText, isNull);
      expect(canSave(tester), isTrue);
      // letters and a decimal point never reach the box
      await type(tester, 'points-back', '7.5 pts');
      expect(box(tester, 'points-back').controller!.text, '75');
      // the days: a week at least, a year at most
      for (final bad in ['6', '366', '0', '']) {
        await type(tester, 'points-back-days', bad);
        expect(box(tester, 'points-back-days').decoration!.errorText, 'From 7 to 365 days', reason: bad);
        expect(canSave(tester), isFalse, reason: bad);
        // the bonus box says who earns it without days nobody can read
        expect(box(tester, 'points-back').decoration!.helperText, contains('A guest who was away that long earns'));
      }
      for (final good in ['7', '365']) {
        await type(tester, 'points-back-days', good);
        expect(box(tester, 'points-back-days').decoration!.errorText, isNull, reason: good);
        expect(canSave(tester), isTrue, reason: good);
      }
      // days nobody can read stand in nobody's way once the bonus is taken out again
      await type(tester, 'points-back-days', '5');
      await type(tester, 'points-back', '');
      expect(canSave(tester), isTrue);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.pointsSaves, isEmpty); // and Cancel saves nothing
      expect((t.hub.points!['back'], t.hub.points!['back_days']), (0, 60));
      await stop(tester);
    });

    testWidgets('a hub from before it: the dialog has no such boxes and a save says nothing of them', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsBeforeComingBack);
      await tapKey(tester, 'points');
      expect(key('points-back'), findsNothing);
      expect(key('points-back-days'), findsNothing);
      expect(said(tester, 'points-since'), isNot(contains('A guest was away')));
      // its bonus for a first visit and its slow days are there as before
      expect(key('points-first-visit'), findsOneWidget);
      expect(key('points-slow-on-bill'), findsOneWidget);
      await tapKey(tester, 'points-on-bill');
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect(saved.keys, isNot(contains('back')));
      expect(saved.keys, isNot(contains('back_days')));
      expect(saved['on_bill'], isTrue);
      await stop(tester);
    });

    testWidgets('what the hub refuses is said, and the boxes stay as they were typed', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      t.hub.refusePoints = 'days away is a whole number of days, from 7 to 365';
      await tapKey(tester, 'points');
      await type(tester, 'points-back', '50');
      await type(tester, 'points-back-days', '45');
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsOneWidget);
      expect(said(tester, 'points-problem'), 'days away is a whole number of days, from 7 to 365');
      expect(box(tester, 'points-back').controller!.text, '50');
      expect(box(tester, 'points-back-days').controller!.text, '45');
      await stop(tester);
    });

    testWidgets('on a small phone with large type, light and dark, the boxes and their words are whole', (
      tester,
    ) async {
      for (final dark in [false, true]) {
        final t = await terminal(tester);
        t.hub.points = Hub.pointsSpent;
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
        await tester.ensureVisible(key('points-back'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await type(tester, 'points-back', '10000');
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await type(tester, 'points-back', '99999');
        expect(box(tester, 'points-back').decoration!.errorText, isNotNull);
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await type(tester, 'points-back', '50');
        await tester.ensureVisible(key('points-back-days'));
        await tester.pumpAndSettle();
        await type(tester, 'points-back-days', '400');
        expect(box(tester, 'points-back-days').decoration!.errorText, isNotNull);
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await type(tester, 'points-back-days', '365');
        await tapKey(tester, 'points-save');
        expect(find.byType(PointsDialog), findsNothing);
        expect((t.hub.points!['back'], t.hub.points!['back_days']), (50, 365));
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await stop(tester);
      }
    });
  });

  group('in the guest list', () {
    testWidgets('the visit that carried the bonus says so under its dishes', (tester) async {
      await pumpGuests(
        tester,
        guests: yearOfPoints(),
        size: const Size(1100, 3600),
        before: (hub) => hub.guestDetails = {linda: lindaBack()},
      );
      await guests.tapKey(tester, 'guest-row:$linda');
      expect(
        row(tester, 'guest-visit:$linda:l5').join(' | '),
        contains("2 Egg roll, General Tso's Chicken · 31 points · 50 points for coming back"),
      );
      expect(row(tester, 'guest-visit:$linda:l4').join(' | '), isNot(contains('coming back')));
      expect(row(tester, 'guest-visit:$linda:l3').join(' | '), isNot(contains('coming back')));
    });

    testWidgets('on a small phone the line is whole', (tester) async {
      await pumpGuests(
        tester,
        guests: yearOfPoints(),
        size: const Size(320, 3600),
        before: (hub) => hub.guestDetails = {linda: lindaBack()},
      );
      await guests.tapKey(tester, 'guest-row:$linda');
      expect(row(tester, 'guest-visit:$linda:l5').join(' | '), contains('50 points for coming back'));
      expect(tester.takeException(), isNull);
    });
  });
}
