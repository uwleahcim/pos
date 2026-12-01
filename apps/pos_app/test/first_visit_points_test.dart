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

/// Points for a first visit (docs/points.md, "Points for a first visit"; the owner's pick of 2026-11-29 from
/// the Toast comparison): where the owner set a bonus, a number that is new earns it with its first paid
/// check, once. The hub decides who is new and counts the bonus; the app has the one box, under Location ›
/// Points beside the rate, empty until somebody types a number, and says the bonus on the visit that carried
/// it. These tests are about that box, its words, what is saved, and a hub from before it.

const change = PointsChange(
  perDollar: '1',
  dineIn: true,
  takeout: true,
  delivery: true,
  catering: true,
  alcohol: false,
  days: 365,
);

const offWords = 'Off: no bonus. Set 50 and a new number earns 50 points with its first paid check';
const noRateWords = 'Not given while the points a dollar are 0: a bonus goes with a check that can earn';

/// Linda read closely on a hub where a first visit earns 50: her pickup was the one.
Map<String, dynamic> lindaWelcomed() {
  final closely = lindaWithPoints();
  return {
    ...closely,
    'guest': {...closely['guest'] as Map, 'points': 149},
    'latest': [
      for (final visit in (closely['latest'] as List).cast<Map<String, dynamic>>())
        {...visit, 'points_first': visit['order_id'] == 'l5' ? 50 : 0},
    ],
  };
}

void main() {
  group('the rules and their words', () {
    test('a hub from before it says nothing of it, and nothing is said for it', () {
      final older = PointsRules.fromJson(Hub.pointsBeforeFirstVisit);
      expect((older.namesDishes, older.welcomes, older.earning.firstVisit), (true, false, 0));
      expect(older.summary, isNot(contains('first visit')));
      // and the hubs from before the bill named dishes, and before spending
      expect(PointsRules.fromJson(Hub.pointsBeforeDishesOnBill).welcomes, isFalse);
      expect(PointsRules.fromJson(Hub.pointsOn).welcomes, isFalse);
    });

    test('none until somebody sets one; set, the one line says so beside the rate', () {
      final off = PointsRules.fromJson(Hub.pointsSpent);
      expect((off.welcomes, off.earning.firstVisit, off.firstVisitMost), (true, 0, 10000));
      expect(off.earning.firstVisitWords, isNull);
      expect(off.summary, isNot(contains('first visit')));
      final on = PointsRules.fromJson({...Hub.pointsSpent, 'first_visit': 50});
      expect(
        (on.welcomes, on.earning.firstVisit, on.earning.firstVisitWords),
        (true, 50, '50 points for a first visit'),
      );
      expect(
        on.summary,
        'The guest who pays earns 1 point a dollar · no points on alcoholic drinks · 50 points for a first visit · '
        'points last a year · 100 points take \$10.00 off',
      );
      expect(
        PointsRules.fromJson({...Hub.pointsSpent, 'first_visit': 1}).earning.firstVisitWords,
        '1 point for a first visit',
      );
      // kept while nobody earns, and not said: none is given then
      final stopped = PointsRules.fromJson({...Hub.pointsSpent, 'on': false, 'per_dollar': '0', 'first_visit': 50});
      expect((stopped.earning.firstVisit, stopped.earning.firstVisitWords), (50, null));
      expect(stopped.summary, isNot(contains('first visit')));
      // anything but a whole number is none, and says nothing of what the hub can do
      final odd = PointsRules.fromJson({...Hub.pointsSpent, 'first_visit': 'fifty'});
      expect((odd.welcomes, odd.earning.firstVisit), (false, 0));
    });

    test('the versions before today say the bonus they gave', () {
      final rules = PointsRules.fromJson({
        ...Hub.pointsSpent,
        'first_visit': 100,
        'earlier': [
          {...Hub.pointsOn, 'first_visit': 50, 'from': '2026-11-01', 'until': '2026-11-15'},
          {...Hub.pointsOn, 'from': '2026-10-01', 'until': '2026-10-31'},
        ],
      });
      expect(rules.earlier.map((was) => was.earning.firstVisit), [50, 0]);
      expect(rules.earlier.map((was) => was.earning.firstVisitWords), ['50 points for a first visit', null]);
    });

    test('a save says it only to a hub that knows of it', () {
      expect(change.toJson().keys, isNot(contains('first_visit')));
      PointsChange saving(int points) => PointsChange(
        perDollar: change.perDollar,
        dineIn: true,
        takeout: true,
        delivery: true,
        catering: true,
        alcohol: false,
        days: 365,
        firstVisit: points,
      );
      expect(saving(50).toJson()['first_visit'], 50);
      expect(saving(0).toJson()['first_visit'], 0); // none is said too: it takes a bonus off
      // each part of the rules is said on its own
      expect(saving(50).toJson().keys, isNot(contains('rewards_on_bill')));
      expect(saving(50).toJson().keys, isNot(contains('on_bill')));
    });

    test('Location finds the box by what an owner would type', () {
      for (final typed in ['points for a first visit', 'first visit', 'bonus', 'welcome', 'new guest', 'sign up']) {
        final found = findSettings(typed, locationSettings).map((entry) => entry.title);
        expect(found, contains('Points for a first visit'), reason: typed);
      }
    });

    test('the visit that carried the bonus says it, and no other does', () {
      final detail = GuestDetail.fromJson(lindaWelcomed());
      final pickup = detail.latest.firstWhere((visit) => visit.orderId == 'l5');
      expect((pickup.points, pickup.pointsFirst, pickup.firstSaid), (31, 50, '50 points for a first visit'));
      expect(
        detail.latest.where((visit) => visit.orderId != 'l5').map((visit) => visit.firstSaid),
        everyElement(isNull),
      );
      // a hub from before it
      final older = GuestDetail.fromJson(lindaWithPoints());
      expect(older.latest.map((visit) => (visit.pointsFirst, visit.firstSaid)), everyElement((0, null)));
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

    testWidgets('no first visit earns a bonus until a manager types one', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      expect(rowWords(tester), isNot(contains('first visit')));
      await tapKey(tester, 'points');
      // with what earns: under the kinds of order, above how long points last
      expect(top(tester, 'points-first-visit'), greaterThan(top(tester, 'points-alcohol')));
      expect(top(tester, 'points-first-visit'), lessThan(top(tester, 'points-days')));
      expect(box(tester, 'points-first-visit').controller!.text, isEmpty);
      expect(box(tester, 'points-first-visit').decoration!.labelText, 'Points for a first visit');
      expect(box(tester, 'points-first-visit').decoration!.helperText, offWords);
      // who is new is said once there is a bonus to give
      expect(said(tester, 'points-since'), isNot(contains('A number is new')));

      await type(tester, 'points-first-visit', '50');
      expect(said(tester, 'points-since'), contains('A number is new when it was on no check of an earlier day'));
      expect(
        said(tester, 'points-since'),
        contains('A check of alcoholic drinks alone carries no bonus unless you said drinks earn.'),
      );
      // what it gives and what that is worth, before anything is saved
      expect(
        box(tester, 'points-first-visit').decoration!.helperText,
        'A number that is new earns 50 points with its first paid check, once: worth \$5.00',
      );
      expect(t.hub.pointsSaves, isEmpty);
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsNothing);
      expect(t.hub.pointsAuth, 'Bearer tok-admin');
      final saved = t.hub.pointsSaves.single;
      expect(saved['first_visit'], 50);
      // the rate, what points are worth and the bill are saved as they stood
      expect((saved['per_dollar'], saved['worth'], saved['on_bill']), ('1', '10', false));
      expect(rowWords(tester), contains('· 50 points for a first visit ·'));
      expect(
        find.text('Points saved: a new number earns 50 points with its first paid check, from today'),
        findsOneWidget,
      );

      // opened again it says the bonus, and the rules before it stand in the list with what they gave
      await tapKey(tester, 'points');
      expect(box(tester, 'points-first-visit').controller!.text, '50');
      expect(find.textContaining('1 point a dollar'), findsWidgets);
      // a save that leaves it alone says who earns, as it always did
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['first_visit'], 50);
      expect(find.text('Points saved: they are earned from today'), findsOneWidget);

      // and none again: the box emptied
      await tapKey(tester, 'points');
      await type(tester, 'points-first-visit', '');
      expect(box(tester, 'points-first-visit').decoration!.helperText, offWords);
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['first_visit'], 0);
      expect(rowWords(tester), isNot(contains('first visit')));
      expect(find.text('Points saved: no bonus for a first visit'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('where points cannot be spent the box says the bonus and no money', (tester) async {
      await pumpLocation(tester, points: Hub.pointsUnspent);
      await tapKey(tester, 'points');
      await type(tester, 'points-first-visit', '1');
      expect(
        box(tester, 'points-first-visit').decoration!.helperText,
        'A number that is new earns 1 point with its first paid check, once',
      );
      await stop(tester);
    });

    testWidgets('a bonus with no rate is kept and gives nothing, and the box says so', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      await tapKey(tester, 'points');
      await type(tester, 'points-first-visit', '50');
      await type(tester, 'points-rate', '');
      expect(box(tester, 'points-first-visit').decoration!.helperText, noRateWords);
      expect(canSave(tester), isTrue);
      await tapKey(tester, 'points-save');
      expect((t.hub.pointsSaves.single['per_dollar'], t.hub.pointsSaves.single['first_visit']), ('0', 50));
      expect(rowWords(tester), isNot(contains('first visit')));
      expect(find.text('Points saved: nobody earns'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('what is no whole number of points cannot be saved, and says why', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      await tapKey(tester, 'points');
      await type(tester, 'points-first-visit', '10001');
      expect(box(tester, 'points-first-visit').decoration!.errorText, 'A whole number of points, from 0 to 10,000');
      expect(canSave(tester), isFalse);
      await type(tester, 'points-first-visit', '10000');
      expect(box(tester, 'points-first-visit').decoration!.errorText, isNull);
      expect(canSave(tester), isTrue);
      // letters and a decimal point never reach the box
      await type(tester, 'points-first-visit', '7.5 pts');
      expect(box(tester, 'points-first-visit').controller!.text, '75');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.pointsSaves, isEmpty); // and Cancel saves nothing
      expect(t.hub.points!['first_visit'], 0);
      await stop(tester);
    });

    testWidgets('a hub from before it: the dialog has no such box and a save says nothing of it', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsBeforeFirstVisit);
      await tapKey(tester, 'points');
      expect(key('points-first-visit'), findsNothing);
      expect(said(tester, 'points-since'), isNot(contains('A number is new')));
      // its bills name dishes as before
      expect(key('points-rewards-on-bill'), findsOneWidget);
      await tapKey(tester, 'points-on-bill');
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect(saved.keys, isNot(contains('first_visit')));
      expect(saved['on_bill'], isTrue);
      await stop(tester);
    });

    testWidgets('what the hub refuses is said, and the box stays as it was typed', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      t.hub.refusePoints = 'points for a first visit is a whole number from 0 to 10,000; 0 is none';
      await tapKey(tester, 'points');
      await type(tester, 'points-first-visit', '50');
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsOneWidget);
      expect(said(tester, 'points-problem'), 'points for a first visit is a whole number from 0 to 10,000; 0 is none');
      expect(box(tester, 'points-first-visit').controller!.text, '50');
      await stop(tester);
    });

    testWidgets('on a small phone with large type, light and dark, the box and its words are whole', (tester) async {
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
        await tester.ensureVisible(key('points-first-visit'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await type(tester, 'points-first-visit', '10000');
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await type(tester, 'points-first-visit', '99999');
        expect(box(tester, 'points-first-visit').decoration!.errorText, isNotNull);
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await type(tester, 'points-first-visit', '50');
        await tapKey(tester, 'points-save');
        expect(find.byType(PointsDialog), findsNothing);
        expect(t.hub.points!['first_visit'], 50);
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
        before: (hub) => hub.guestDetails = {linda: lindaWelcomed()},
      );
      await guests.tapKey(tester, 'guest-row:$linda');
      expect(
        row(tester, 'guest-visit:$linda:l5').join(' | '),
        contains("2 Egg roll, General Tso's Chicken · 31 points · 50 points for a first visit"),
      );
      expect(row(tester, 'guest-visit:$linda:l4').join(' | '), isNot(contains('first visit')));
      expect(row(tester, 'guest-visit:$linda:l3').join(' | '), isNot(contains('first visit')));
    });

    testWidgets('on a small phone the line is whole', (tester) async {
      await pumpGuests(
        tester,
        guests: yearOfPoints(),
        size: const Size(320, 3600),
        before: (hub) => hub.guestDetails = {linda: lindaWelcomed()},
      );
      await guests.tapKey(tester, 'guest-row:$linda');
      expect(row(tester, 'guest-visit:$linda:l5').join(' | '), contains('50 points for a first visit'));
      expect(tester.takeException(), isNull);
    });
  });
}
