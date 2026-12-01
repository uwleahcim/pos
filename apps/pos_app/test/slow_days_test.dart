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

/// Double points on slow days (docs/points.md, "Double points on slow days"; from the Toast comparison):
/// where the owner added a slow time, a check opened on its days, in its hours, earns so many times the
/// points a dollar. The hub decides which checks those are and counts them; the app has the section under
/// Location › Points, empty until somebody adds a slow time, and says the rate on the visit that earned at
/// it. These tests are about that section, its words, what is saved, and a hub from before it.

const mondays = {
  'days': [0],
  'times': '2',
};
const afternoons = {
  'days': [0, 1],
  'times': '1.5',
  'from': '14:00',
  'until': '17:00',
};

// the last sentence is there since the hub knows of dates that earn more (one_date_points_test.dart)
const noneWords =
    'Every day earns alike. Add a slow time and a check opened then earns more points a dollar, such as double on '
    'Mondays, so guests come when it is quiet. Or add one date, such as a snow day.';
const noDayWords = 'Pick at least one day, or take this slow time off';
const hoursWords = 'The hours end after they start, on the same day';

Map<String, dynamic> slowed(List<Map<String, dynamic>> slow) => {...Hub.pointsSpent, 'slow': slow};

/// Linda read closely on a hub where Mondays earn double: her pickup was on one.
Map<String, dynamic> lindaOnASlowDay([String times = '2']) {
  final closely = lindaWithPoints();
  return {
    ...closely,
    'latest': [
      for (final visit in (closely['latest'] as List).cast<Map<String, dynamic>>())
        {...visit, 'points_times': visit['order_id'] == 'l5' ? times : null},
    ],
  };
}

/// Picks an hour behind one of the two buttons of a slow time, typed on the device's clock.
Future<void> pickHour(WidgetTester tester, String button, String hour, String minute, String half) async {
  await tapKey(tester, button);
  await tester.tap(find.byTooltip('Switch to text input mode'));
  await tester.pumpAndSettle();
  final fields = find.descendant(of: find.byType(Dialog).last, matching: find.byType(TextField));
  await tester.enterText(fields.at(0), hour);
  await tester.enterText(fields.at(1), minute);
  await tester.tap(find.text(half));
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

void main() {
  group('the rules and their words', () {
    test('a hub from before it says nothing of it, and nothing is said for it', () {
      final older = PointsRules.fromJson(Hub.pointsBeforeSlow);
      expect((older.welcomes, older.slows, older.earning.slow.length), (true, false, 0));
      expect(older.summary, isNot(contains('slow')));
      // and the hubs from before a first visit earned a bonus, and before spending
      expect(PointsRules.fromJson(Hub.pointsBeforeFirstVisit).slows, isFalse);
      expect(PointsRules.fromJson(Hub.pointsOn).slows, isFalse);
    });

    test('none until somebody adds one; added, the one line says so beside the rate', () {
      final off = PointsRules.fromJson(Hub.pointsSpent);
      expect((off.slows, off.earning.slow.length, off.slowMost, off.earning.slowWords), (true, 0, 4, null));
      expect(off.summary, isNot(contains('double')));
      final on = PointsRules.fromJson(slowed([mondays]));
      expect((on.slows, on.earning.slow.single.said, on.earning.slowWords), (true, '0|2|', 'double points on Mondays'));
      expect(
        on.summary,
        'The guest who pays earns 1 point a dollar · no points on alcoholic drinks · double points on Mondays · '
        'points last a year · 100 points take \$10.00 off',
      );
      // hours, and a rate that has no name of its own
      final hours = PointsRules.fromJson(slowed([afternoons])).earning;
      expect((hours.slow.single.from, hours.slow.single.until, hours.slow.single.allDay), (840, 1020, false));
      expect(hours.slowWords, '1.5 times the points on Mondays and Tuesdays, 2 PM to 5 PM');
      // every day, to the end of the day
      final late = PointsRules.fromJson(
        slowed([
          {
            'days': [6, 5, 4, 3, 2, 1, 0],
            'times': '3',
            'from': '21:30',
            'until': '24:00',
          },
        ]),
      ).earning;
      expect(late.slowWords, 'triple points every day, 9:30 PM to midnight');
      // several are counted, not listed: the line stays one line
      expect(PointsRules.fromJson(slowed([mondays, afternoons])).earning.slowWords, 'more points at 2 slow times');
      // kept while nobody earns, and not said: nothing is multiplied then
      final stopped = PointsRules.fromJson({
        ...slowed([mondays]),
        'on': false,
        'per_dollar': '0',
      });
      expect((stopped.earning.slow.length, stopped.earning.slowWords), (1, null));
      expect(stopped.summary, isNot(contains('Mondays')));
    });

    test('what is no slow time is left out, and what is no list says nothing of what the hub can do', () {
      final odd = PointsRules.fromJson(
        slowed([
          {'days': <int>[], 'times': '2'},
          {
            'days': [0],
            'times': '1',
          },
          {
            'days': [7, -1, 'mon'],
            'times': '2',
          },
          {
            'days': [0],
          },
          {
            'days': [2, 2, 0],
            'times': '2',
            'from': '17:00',
            'until': '14:00',
          },
        ]),
      );
      // the last has days and a rate: its hours, which are none, are all day
      expect(odd.earning.slow.map((one) => one.said), ['0,2|2|']);
      final none = PointsRules.fromJson({...Hub.pointsSpent, 'slow': 'mondays'});
      expect((none.slows, none.earning.slow.length), (false, 0));
    });

    test('the days of a slow time in words', () {
      expect(slowDaysWords([0]), 'Mondays');
      expect(slowDaysWords([6, 5]), 'Saturdays and Sundays');
      expect(slowDaysWords([0, 1, 2, 3]), 'Mondays to Thursdays');
      expect(slowDaysWords([1, 2, 3]), 'Tuesdays to Thursdays');
      expect(slowDaysWords([0, 2, 4]), 'Mondays, Wednesdays and Fridays');
      expect(slowDaysWords([0, 1, 3]), 'Mondays, Tuesdays and Thursdays');
      expect(slowDaysWords([3, 0, 3]), 'Mondays and Thursdays');
      expect(slowDaysWords([0, 1, 2, 3, 4, 5, 6]), 'every day');
    });

    test('an hour in words, and as the hub is told it', () {
      expect([0, 9 * 60 + 5, 12 * 60, 14 * 60, 14 * 60 + 30, 23 * 60 + 59, 24 * 60].map(clockWords), [
        '12 AM',
        '9:05 AM',
        '12 PM',
        '2 PM',
        '2:30 PM',
        '11:59 PM',
        'midnight',
      ]);
      expect([0, 9 * 60 + 5, 14 * 60, 24 * 60].map(clockSent), ['00:00', '09:05', '14:00', '24:00']);
      expect(['2', '3', '1.5', '2.5', '10'].map(timesWords), [
        'double',
        'triple',
        '1.5 times the',
        '2.5 times the',
        '10 times the',
      ]);
    });

    test('the versions before today say the slow times they had', () {
      final rules = PointsRules.fromJson({
        ...slowed([mondays, afternoons]),
        'earlier': [
          {
            ...Hub.pointsOn,
            'slow': [mondays],
            'from': '2026-11-01',
            'until': '2026-11-15',
          },
          {...Hub.pointsOn, 'from': '2026-10-01', 'until': '2026-10-31'},
        ],
      });
      expect(rules.earlier.map((was) => was.earning.slowWords), ['double points on Mondays', null]);
    });

    test('a save says them only to a hub that knows of them, and always the whole list', () {
      PointsChange saving(List<SlowTime>? slow) => PointsChange(
        perDollar: '1',
        dineIn: true,
        takeout: true,
        delivery: true,
        catering: true,
        alcohol: false,
        days: 365,
        slow: slow,
      );
      expect(saving(null).toJson().keys, isNot(contains('slow')));
      expect(saving(const []).toJson()['slow'], isEmpty); // none is said too: it takes the slow times off
      expect(
        saving([
          const SlowTime(days: [0]),
          const SlowTime(days: [0, 1], times: '1.5', from: 840, until: 1440),
        ]).toJson()['slow'],
        [
          mondays,
          {
            'days': [0, 1],
            'times': '1.5',
            'from': '14:00',
            'until': '24:00',
          },
        ],
      );
      // each part of the rules is said on its own
      expect(saving(const []).toJson().keys, isNot(contains('first_visit')));
    });

    test('Location finds the section by what an owner would type', () {
      for (final typed in ['slow days', 'double points', 'happy hour', 'monday', 'quiet', 'triple']) {
        final found = findSettings(typed, locationSettings).map((entry) => entry.title);
        expect(found, contains('Slow days'), reason: typed);
      }
    });

    test('the visit that earned at a slow time says the rate, and no other does', () {
      final detail = GuestDetail.fromJson(lindaOnASlowDay());
      final pickup = detail.latest.firstWhere((visit) => visit.orderId == 'l5');
      expect((pickup.points, pickup.pointsTimes, pickup.timesSaid), (31, '2', 'double points'));
      expect(
        detail.latest.where((visit) => visit.orderId != 'l5').map((visit) => visit.timesSaid),
        everyElement(isNull),
      );
      final half = GuestDetail.fromJson(lindaOnASlowDay('1.5')).latest.firstWhere((visit) => visit.orderId == 'l5');
      expect(half.timesSaid, '1.5 times the points');
      // a hub from before it
      final older = GuestDetail.fromJson(lindaWithPoints());
      expect(older.latest.map((visit) => (visit.pointsTimes, visit.timesSaid)), everyElement(('', null)));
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
    bool canSave(WidgetTester tester) => tester.widget<FilledButton>(key('points-save')).onPressed != null;
    bool canAdd(WidgetTester tester) => tester.widget<ButtonStyleButton>(key('points-slow-add')).onPressed != null;
    double top(WidgetTester tester, String name) => tester.getTopLeft(key(name)).dy;
    bool picked(WidgetTester tester, String name) {
      final chip = tester.widget(key(name));
      return chip is FilterChip ? chip.selected : (chip as ChoiceChip).selected;
    }

    String button(WidgetTester tester, String name) => (tester.widget<OutlinedButton>(key(name)).child! as Text).data!;

    testWidgets('every day earns alike until a manager adds a slow time', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      expect(rowWords(tester), isNot(contains('Mondays')));
      await tapKey(tester, 'points');
      // with what earns: under the bonus for a first visit, above how long points last
      expect(top(tester, 'points-slow'), greaterThan(top(tester, 'points-first-visit')));
      expect(top(tester, 'points-slow'), lessThan(top(tester, 'points-days')));
      expect(said(tester, 'points-slow'), 'Slow days');
      expect(said(tester, 'points-slow-says'), noneWords);
      expect(key('points-slow:0'), findsNothing);
      expect(key('points-slow-how'), findsNothing); // the rules read no longer for who sets none

      // a slow time just added has no day yet, and cannot be saved without one
      await tapKey(tester, 'points-slow-add');
      expect(said(tester, 'points-slow-words:0'), noDayWords);
      expect(canSave(tester), isFalse);
      expect([for (var day = 0; day < 7; day++) picked(tester, 'points-slow-day:0:$day')], everyElement(isFalse));
      // double, all day, until somebody says otherwise
      expect((picked(tester, 'points-slow-times:0:2'), picked(tester, 'points-slow-all-day:0')), (true, true));
      expect(key('points-slow-from:0'), findsNothing);

      await tapKey(tester, 'points-slow-day:0:0');
      // what it gives on a check, before anything is saved
      expect(said(tester, 'points-slow-words:0'), 'Mondays: a \$20.00 check earns 40 points');
      expect(canSave(tester), isTrue);
      await tapKey(tester, 'points-slow-times:0:1.5');
      expect(said(tester, 'points-slow-words:0'), 'Mondays: a \$20.00 check earns 30 points');
      await tapKey(tester, 'points-slow-times:0:3');
      expect(said(tester, 'points-slow-words:0'), 'Mondays: a \$20.00 check earns 60 points');
      expect(
        said(tester, 'points-slow-says'),
        'A check opened on these days, in these hours, earns more points a dollar.',
      );
      expect(said(tester, 'points-slow-how'), contains('Where two slow times hold, the higher one counts.'));
      expect(said(tester, 'points-slow-how'), contains('Alcoholic drinks earn no more than on any other day.'));
      expect(
        said(tester, 'points-slow-how'),
        contains(
          'Catering orders, the bonuses for a first visit and for coming back and points given by hand stay as '
          'they are.',
        ),
      );

      expect(t.hub.pointsSaves, isEmpty);
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsNothing);
      expect(t.hub.pointsAuth, 'Bearer tok-admin');
      final saved = t.hub.pointsSaves.single;
      expect(saved['slow'], [
        {
          'days': [0],
          'times': '3',
        },
      ]);
      // the rate, the bonus and the bill are saved as they stood
      expect((saved['per_dollar'], saved['first_visit'], saved['on_bill']), ('1', 0, false));
      expect(rowWords(tester), contains('· triple points on Mondays ·'));
      expect(find.text('Points saved: triple points on Mondays, from today'), findsOneWidget);

      // opened again it stands as it was saved
      await tapKey(tester, 'points');
      expect(said(tester, 'points-slow-words:0'), 'Mondays: a \$20.00 check earns 60 points');
      expect((picked(tester, 'points-slow-day:0:0'), picked(tester, 'points-slow-day:0:1')), (true, false));
      expect(picked(tester, 'points-slow-times:0:3'), isTrue);
      // a save that leaves it alone says who earns, as it always did
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['slow'], saved['slow']);
      expect(find.text('Points saved: they are earned from today'), findsOneWidget);

      // and none again: the slow time taken off
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-slow-remove:0');
      expect(key('points-slow:0'), findsNothing);
      expect(said(tester, 'points-slow-says'), noneWords);
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['slow'], isEmpty);
      expect(rowWords(tester), isNot(contains('Mondays')));
      expect(find.text('Points saved: every day earns alike again'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('some hours of the day: from and until, picked on the clock', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-slow-add');
      await tapKey(tester, 'points-slow-day:0:0');
      await tapKey(tester, 'points-slow-day:0:1');
      await tapKey(tester, 'points-slow-hours:0');
      expect((picked(tester, 'points-slow-all-day:0'), picked(tester, 'points-slow-hours:0')), (false, true));
      // the afternoon to start with
      expect(
        (button(tester, 'points-slow-from:0'), button(tester, 'points-slow-until:0')),
        ('From 2:00 PM', 'Until 5:00 PM'),
      );
      expect(
        said(tester, 'points-slow-words:0'),
        'Mondays and Tuesdays, 2 PM to 5 PM: a \$20.00 check earns 40 points',
      );

      await pickHour(tester, 'points-slow-from:0', '11', '30', 'AM');
      expect(button(tester, 'points-slow-from:0'), 'From 11:30 AM');
      expect(said(tester, 'points-slow-words:0'), startsWith('Mondays and Tuesdays, 11:30 AM to 5 PM:'));

      // hours that end before they start are none, and say so
      await pickHour(tester, 'points-slow-until:0', '9', '00', 'AM');
      expect(said(tester, 'points-slow-words:0'), hoursWords);
      expect(canSave(tester), isFalse);
      // midnight as an end is the end of the day
      await pickHour(tester, 'points-slow-until:0', '12', '00', 'AM');
      expect(button(tester, 'points-slow-until:0'), 'Until midnight');
      expect(said(tester, 'points-slow-words:0'), startsWith('Mondays and Tuesdays, 11:30 AM to midnight:'));
      expect(canSave(tester), isTrue);

      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['slow'], [
        {
          'days': [0, 1],
          'times': '2',
          'from': '11:30',
          'until': '24:00',
        },
      ]);
      expect(rowWords(tester), contains('· double points on Mondays and Tuesdays, 11:30 AM to midnight ·'));

      // all day again: the hours are dropped
      await tapKey(tester, 'points');
      expect(button(tester, 'points-slow-until:0'), 'Until midnight');
      await tapKey(tester, 'points-slow-all-day:0');
      expect(key('points-slow-from:0'), findsNothing);
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['slow'], [
        {
          'days': [0, 1],
          'times': '2',
        },
      ]);
      await stop(tester);
    });

    testWidgets('four slow times at the most, and a second one is told apart', (tester) async {
      final t = await pumpLocation(tester, points: slowed([mondays]));
      expect(rowWords(tester), contains('· double points on Mondays ·'));
      await tapKey(tester, 'points');
      for (var i = 1; i < 4; i++) {
        expect(canAdd(tester), isTrue);
        await tapKey(tester, 'points-slow-add');
        await tapKey(tester, 'points-slow-day:$i:${i + 1}');
      }
      expect(canAdd(tester), isFalse);
      expect(said(tester, 'points-slow-how'), startsWith('4 slow times at the most.'));
      expect(said(tester, 'points-slow-words:3'), 'Fridays: a \$20.00 check earns 40 points');
      // one taken off, and there is room again
      await tapKey(tester, 'points-slow-remove:1');
      expect(canAdd(tester), isTrue);
      expect(said(tester, 'points-slow-words:1'), startsWith('Thursdays:'));
      await tapKey(tester, 'points-save');
      expect(
        [for (final one in t.hub.pointsSaves.single['slow'] as List) (one as Map)['days']],
        [
          [0],
          [3],
          [4],
        ],
      );
      expect(rowWords(tester), contains('· more points at 3 slow times ·'));
      expect(find.text('Points saved: more points at 3 slow times, from today'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a rate the app does not offer is kept as the hub holds it', (tester) async {
      final t = await pumpLocation(
        tester,
        points: slowed([
          {
            'days': [5, 6],
            'times': '2.5',
          },
        ]),
      );
      expect(rowWords(tester), contains('· 2.5 times the points on Saturdays and Sundays ·'));
      await tapKey(tester, 'points');
      expect(picked(tester, 'points-slow-times:0:2.5'), isTrue);
      expect(find.descendant(of: key('points-slow-times:0:2.5'), matching: find.text('2.5 times')), findsOneWidget);
      expect(said(tester, 'points-slow-words:0'), 'Saturdays and Sundays: a \$20.00 check earns 50 points');
      await tapKey(tester, 'points-save');
      expect((t.hub.pointsSaves.single['slow'] as List).single, {
        'days': [5, 6],
        'times': '2.5',
      });
      await stop(tester);
    });

    testWidgets('a slow time with no rate is kept and gives nothing, and says so', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-slow-add');
      await tapKey(tester, 'points-slow-day:0:0');
      await type(tester, 'points-rate', '');
      expect(said(tester, 'points-slow-words:0'), 'Mondays: double points, once a dollar earns points');
      expect(canSave(tester), isTrue);
      await tapKey(tester, 'points-save');
      expect((t.hub.pointsSaves.single['per_dollar'], (t.hub.pointsSaves.single['slow'] as List).length), ('0', 1));
      expect(rowWords(tester), isNot(contains('Mondays')));
      expect(find.text('Points saved: nobody earns'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a hub from before it: the dialog has no such section and a save says nothing of it', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsBeforeSlow);
      await tapKey(tester, 'points');
      expect(key('points-slow'), findsNothing);
      expect(key('points-slow-add'), findsNothing);
      // it gives a bonus for a first visit as before
      expect(key('points-first-visit'), findsOneWidget);
      await type(tester, 'points-first-visit', '50');
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect(saved.keys, isNot(contains('slow')));
      expect(saved['first_visit'], 50);
      await stop(tester);
    });

    testWidgets('what the hub refuses is said, and the slow time stays as it was set', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      t.hub.refusePoints = 'a slow time earns more than 1 and at most 10 times the points, to two decimals';
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-slow-add');
      await tapKey(tester, 'points-slow-day:0:2');
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsOneWidget);
      expect(
        said(tester, 'points-problem'),
        'a slow time earns more than 1 and at most 10 times the points, to two decimals',
      );
      expect(said(tester, 'points-slow-words:0'), startsWith('Wednesdays:'));
      // and Cancel saves nothing more
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.pointsSaves.length, 1);
      expect(t.hub.points!['slow'], isEmpty);
      await stop(tester);
    });

    testWidgets('on a small phone with large type, light and dark, the section is whole', (tester) async {
      for (final dark in [false, true]) {
        final t = await terminal(tester);
        t.hub.points = slowed([afternoons]);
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
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await tapKey(tester, 'points');
        await tester.ensureVisible(key('points-slow-add'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        // the hours of the one it holds, and a second with every day picked
        expect(button(tester, 'points-slow-from:0'), 'From 2:00 PM');
        await tapKey(tester, 'points-slow-add');
        for (var day = 0; day < 7; day++) {
          await tapKey(tester, 'points-slow-day:1:$day');
        }
        await tapKey(tester, 'points-slow-hours:1');
        expect(said(tester, 'points-slow-words:1'), 'Every day, 2 PM to 5 PM: a \$20.00 check earns 40 points');
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await tapKey(tester, 'points-slow-day:1:6');
        await tapKey(tester, 'points-slow-day:1:5');
        await tapKey(tester, 'points-slow-day:1:4');
        await tapKey(tester, 'points-slow-day:1:3');
        await tapKey(tester, 'points-slow-day:1:2');
        await tapKey(tester, 'points-slow-day:1:1');
        await tapKey(tester, 'points-slow-day:1:0');
        expect(said(tester, 'points-slow-words:1'), noDayWords);
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await tapKey(tester, 'points-slow-remove:1');
        await tapKey(tester, 'points-save');
        expect(find.byType(PointsDialog), findsNothing);
        expect((t.hub.points!['slow'] as List).single, afternoons);
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await stop(tester);
      }
    });
  });

  group('in the guest list', () {
    testWidgets('the visit that earned at a slow time says so beside its points', (tester) async {
      await pumpGuests(
        tester,
        guests: yearOfPoints(),
        size: const Size(1100, 3600),
        before: (hub) => hub.guestDetails = {linda: lindaOnASlowDay()},
      );
      await guests.tapKey(tester, 'guest-row:$linda');
      expect(
        row(tester, 'guest-visit:$linda:l5').join(' | '),
        contains("2 Egg roll, General Tso's Chicken · 31 points · double points"),
      );
      expect(row(tester, 'guest-visit:$linda:l4').join(' | '), isNot(contains('double')));
      expect(row(tester, 'guest-visit:$linda:l3').join(' | '), isNot(contains('double')));
    });

    testWidgets('on a small phone the line is whole', (tester) async {
      await pumpGuests(
        tester,
        guests: yearOfPoints(),
        size: const Size(320, 3600),
        before: (hub) => hub.guestDetails = {linda: lindaOnASlowDay('1.5')},
      );
      await guests.tapKey(tester, 'guest-row:$linda');
      expect(row(tester, 'guest-visit:$linda:l5').join(' | '), contains('1.5 times the points'));
      expect(tester.takeException(), isNull);
    });
  });
}
