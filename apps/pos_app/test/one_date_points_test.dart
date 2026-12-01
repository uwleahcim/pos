import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/points.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/points_dialog.dart';
import 'package:pos_app/setting_search.dart';

import 'hub.dart';
import 'location_rows.dart';
import 'slow_days_test.dart' show afternoons, mondays, pickHour;
import 'spend_points_test.dart' show key, said, tapKey, type;

/// More points on one date (docs/points.md, "More points on one date"; from the Toast comparison): where
/// the owner added a date, such as a snow day or a quiet holiday, a check opened on that day, in its hours,
/// earns so many times the points a dollar, as on a slow day of the week. The hub decides which checks
/// those are, counts them, and drops a date once it is past; the app has the button and the rows under
/// Location › Points › Slow days, none until somebody adds a date. These tests are about those rows, their
/// words, what is saved, and a hub from before them. The hub's today is Monday, November 16, 2026.

const christmasEve = {'date': '2026-12-24', 'times': '2'};
const newYear = {'date': '2027-01-01', 'times': '1.5', 'from': '14:00', 'until': '17:00'};
const todays = {'date': '2026-11-16', 'times': '2'};

const noneWords =
    'Every day earns alike. Add a slow time and a check opened then earns more points a dollar, such as double on '
    'Mondays, so guests come when it is quiet. Or add one date, such as a snow day.';
const hoursWords = 'The hours end after they start, on the same day';
const notOn = 'Not on a bill of alcoholic drinks alone or of a catering order';

Map<String, dynamic> dated(List<Map<String, dynamic>> dates, {List<Map<String, dynamic>> slow = const []}) => {
  ...Hub.pointsSpent,
  'dates': dates,
  'slow': slow,
};

/// Picks a day on the calendar that a date's button opens, typed as this device writes one.
Future<void> pickDay(WidgetTester tester, String button, String typed) async {
  await tapKey(tester, button);
  await typeDay(tester, typed);
}

/// Types a day into the calendar that is open, and says OK.
Future<void> typeDay(WidgetTester tester, String typed) async {
  if (find.byTooltip('Switch to input').evaluate().isNotEmpty) {
    await tester.tap(find.byTooltip('Switch to input'));
    await tester.pumpAndSettle();
  }
  await tester.enterText(find.descendant(of: find.byType(Dialog).last, matching: find.byType(TextField)), typed);
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

void main() {
  group('the rules and their words', () {
    test('a hub from before it says nothing of it, and nothing is said for it', () {
      final older = PointsRules.fromJson(Hub.pointsBeforeDates);
      expect((older.returns, older.dated, older.earning.dates.length), (true, false, 0));
      expect(older.summary, isNot(contains('date')));
      // and the hubs from before coming back earned a bonus, and before spending
      expect(PointsRules.fromJson(Hub.pointsBeforeComingBack).dated, isFalse);
      expect(PointsRules.fromJson(Hub.pointsOn).dated, isFalse);
    });

    test('none until somebody adds one; added, the one line says so beside the rate', () {
      final off = PointsRules.fromJson(Hub.pointsSpent);
      expect((off.dated, off.earning.dates.length, off.datesMost, off.datesAhead), (true, 0, 12, 365));
      expect((off.today, off.earning.slowWords), (DateTime(2026, 11, 16), null));
      final on = PointsRules.fromJson(dated([christmasEve]));
      expect(on.earning.dates.single.said, '2026-12-24|2|');
      expect(on.earning.slowWords, 'double points on Thu, Dec 24');
      expect(
        on.summary,
        'The guest who pays earns 1 point a dollar · no points on alcoholic drinks · double points on Thu, Dec 24 · '
        'points last a year · 100 points take \$10.00 off',
      );
      // hours, and a rate that has no name of its own
      final hours = PointsRules.fromJson(dated([newYear])).earning;
      expect((hours.dates.single.from, hours.dates.single.until, hours.dates.single.allDay), (840, 1020, false));
      expect(hours.slowWords, '1.5 times the points on Fri, Jan 1, 2 PM to 5 PM');
      // several are counted, not listed, and so are the slow times beside them: the line stays one line
      expect(PointsRules.fromJson(dated([christmasEve, newYear])).earning.slowWords, 'more points on 2 dates');
      expect(
        PointsRules.fromJson(dated([christmasEve], slow: [mondays])).earning.slowWords,
        'more points at 1 slow time and on 1 date',
      );
      expect(
        PointsRules.fromJson(dated([todays, christmasEve, newYear], slow: [mondays, afternoons])).earning.slowWords,
        'more points at 2 slow times and on 3 dates',
      );
      // kept while nobody earns, and not said: nothing is multiplied then
      final stopped = PointsRules.fromJson({
        ...dated([christmasEve]),
        'on': false,
        'per_dollar': '0',
      });
      expect((stopped.earning.dates.length, stopped.earning.slowWords), (1, null));
      expect(stopped.summary, isNot(contains('Dec 24')));
    });

    test('what is no date is left out, and what is no list says nothing of what the hub can do', () {
      final odd = PointsRules.fromJson(
        dated([
          {'times': '2'},
          {'date': 'christmas', 'times': '2'},
          {'date': '2026-12-24T18:00:00', 'times': '2'},
          {'date': '2026-12-24', 'times': '1'},
          {'date': '2026-12-24'},
          {'date': 20261224, 'times': '2'},
          {'date': '2026-12-31', 'times': '3', 'from': '17:00', 'until': '14:00'},
        ]),
      );
      // the last has a day and a rate: its hours, which are none, are all day
      expect(odd.earning.dates.map((one) => one.said), ['2026-12-31|3|']);
      final none = PointsRules.fromJson({...Hub.pointsSpent, 'dates': 'christmas'});
      expect((none.dated, none.earning.dates.length), (false, 0));
    });

    test('a date in words as the bill names it, and as the hub is told it', () {
      expect(
        [DateTime(2026, 12, 24), DateTime(2027, 1, 1), DateTime(2026, 11, 16), DateTime(2027, 2, 28)].map(dateWords),
        ['Thu, Dec 24', 'Fri, Jan 1', 'Mon, Nov 16', 'Sun, Feb 28'],
      );
      expect([DateTime(2026, 12, 24), DateTime(2027, 1, 1)].map(daySent), ['2026-12-24', '2027-01-01']);
      final eve = SlowDate.of(christmasEve)!, year = SlowDate.of(newYear)!;
      expect(
        (eve.when, eve.words, eve.billWords),
        ('Thu, Dec 24', 'double points on Thu, Dec 24', 'Double points on Thu, Dec 24'),
      );
      expect(year.billWords, '1.5 times the points on Fri, Jan 1, 2 PM to 5 PM');
      expect(eve.toJson(), christmasEve);
      expect(year.toJson(), newYear);
    });

    test('the soonest first, and two parts of one day by their hours', () {
      final dinner = SlowDate(date: DateTime(2026, 12, 24), times: '3', from: 17 * 60, until: 21 * 60);
      final lunch = SlowDate(date: DateTime(2026, 12, 24), from: 11 * 60, until: 14 * 60);
      final sorted = [SlowDate.of(newYear)!, dinner, SlowDate.of(todays)!, lunch]..sort(SlowDate.soonest);
      expect(sorted.map((one) => one.when), [
        'Mon, Nov 16',
        'Thu, Dec 24, 11 AM to 2 PM',
        'Thu, Dec 24, 5 PM to 9 PM',
        'Fri, Jan 1, 2 PM to 5 PM',
      ]);
    });

    test('the versions before today say the dates they had', () {
      final rules = PointsRules.fromJson({
        ...dated([christmasEve, newYear]),
        'earlier': [
          {
            ...Hub.pointsOn,
            'dates': [
              {'date': '2026-11-11', 'times': '3'},
            ],
            'from': '2026-11-01',
            'until': '2026-11-15',
          },
          {...Hub.pointsOn, 'from': '2026-10-01', 'until': '2026-10-31'},
        ],
      });
      expect(rules.earlier.map((was) => was.earning.slowWords), ['triple points on Wed, Nov 11', null]);
    });

    test('a save says them only to a hub that knows of them, and always the whole list', () {
      PointsChange saving(List<SlowDate>? dates) => PointsChange(
        perDollar: '1',
        dineIn: true,
        takeout: true,
        delivery: true,
        catering: true,
        alcohol: false,
        days: 365,
        dates: dates,
      );
      expect(saving(null).toJson().keys, isNot(contains('dates')));
      expect(saving(const []).toJson()['dates'], isEmpty); // none is said too: it takes the dates off
      expect(
        saving([
          SlowDate(date: DateTime(2026, 12, 24)),
          SlowDate(date: DateTime(2027, 1, 1), times: '1.5', from: 840, until: 1440),
        ]).toJson()['dates'],
        [
          christmasEve,
          {'date': '2027-01-01', 'times': '1.5', 'from': '14:00', 'until': '24:00'},
        ],
      );
      // each part of the rules is said on its own
      expect(saving(const []).toJson().keys, isNot(contains('slow')));
    });

    test('the switch of the bill says which dates a bill names: the ones to come, three at the most', () {
      final eve = SlowDate.of(christmasEve)!, year = SlowDate.of(newYear)!;
      final later = [
        for (final day in [5, 6, 7]) SlowDate(date: DateTime(2027, 2, day)),
      ];
      const monday = SlowTime(days: [0]), tuesday = SlowTime(days: [1], times: '3');
      String words(List<SlowTime> slow, List<SlowDate> dates, {bool earnsSaid = true}) =>
          slowOnBillWords(on: true, slow: slow, dates: dates, dated: true, earnsSaid: earnsSaid);
      expect(words(const [], const []), 'No slow time or later date is set above: the bill names none until one is');
      expect(words(const [], [eve]), 'Under what a check earns, the bill says "Double points on Thu, Dec 24". $notOn');
      expect(words(const [], [eve, year]), contains('"Double points on Thu, Dec 24", and the date after it. '));
      expect(words(const [], [eve, year, later[0]]), contains('", and the 2 dates after it. '));
      expect(words(const [], [eve, year, ...later]), contains('", and the 2 dates after it, 3 at the most. '));
      // after the slow times, as on the bill
      expect(words(const [monday], [eve]), contains('"Double points on Mondays", and the date to come. '));
      expect(
        words(const [monday, tuesday], [eve, year]),
        contains('"Double points on Mondays", and the other slow time and the 2 dates to come. '),
      );
      expect(
        words(const [monday], [eve, year, ...later]),
        contains('"Double points on Mondays", and the 3 soonest dates. '),
      );
      expect(words(const [], [eve], earnsSaid: false), startsWith('No bill says what a check earns yet'));
      expect(
        slowOnBillWords(on: false, slow: const [], dates: [eve], dated: true, earnsSaid: true),
        'Off: no bill names the days that earn more',
      );
    });

    test('Location finds the button by what an owner would type', () {
      for (final typed in ['more points on one date', 'one date', 'holiday', 'snow day', 'christmas', 'calendar']) {
        final found = findSettings(typed, locationSettings).map((entry) => entry.title);
        expect(found, contains('More points on one date'), reason: typed);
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
    bool canSave(WidgetTester tester) => tester.widget<FilledButton>(key('points-save')).onPressed != null;
    bool canAdd(WidgetTester tester) => tester.widget<ButtonStyleButton>(key('points-date-add')).onPressed != null;
    double top(WidgetTester tester, String name) => tester.getTopLeft(key(name)).dy;
    bool picked(WidgetTester tester, String name) => tester.widget<ChoiceChip>(key(name)).selected;
    String under(WidgetTester tester) =>
        (tester.widget<SwitchListTile>(key('points-slow-on-bill')).subtitle! as Text).data!;

    /// The day a date's button says.
    String dayOn(WidgetTester tester, int i) =>
        tester.widget<Text>(find.descendant(of: key('points-date-day:$i'), matching: find.byType(Text))).data!;
    String button(WidgetTester tester, String name) => (tester.widget<OutlinedButton>(key(name)).child! as Text).data!;

    testWidgets('no date earns more until a manager adds one', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      expect(rowWords(tester), isNot(contains('Dec 24')));
      await tapKey(tester, 'points');
      // with the slow times: under their head, above how long points last
      expect(top(tester, 'points-date-add'), greaterThan(top(tester, 'points-slow')));
      expect(top(tester, 'points-date-add'), lessThan(top(tester, 'points-days')));
      expect(said(tester, 'points-slow-says'), noneWords);
      expect(key('points-date:0'), findsNothing);
      expect(key('points-slow-how'), findsNothing); // the rules read no longer for who adds none

      // the button asks for the day first, and a day not picked adds nothing
      await tapKey(tester, 'points-date-add');
      expect(find.text('More points on'), findsOneWidget);
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      expect(key('points-date:0'), findsNothing);
      expect(find.byType(PointsDialog), findsOneWidget);

      await pickDay(tester, 'points-date-add', '12/24/2026');
      // double, all day, until somebody says otherwise; and what it gives on a check, before anything is saved
      expect(said(tester, 'points-date-words:0'), 'Thu, Dec 24: a \$20.00 check earns 40 points');
      expect(dayOn(tester, 0), 'Thu, Dec 24');
      expect((picked(tester, 'points-date-times:0:2'), picked(tester, 'points-date-all-day:0')), (true, true));
      expect(key('points-date-from:0'), findsNothing);
      expect(canSave(tester), isTrue);
      await tapKey(tester, 'points-date-times:0:1.5');
      expect(said(tester, 'points-date-words:0'), 'Thu, Dec 24: a \$20.00 check earns 30 points');
      await tapKey(tester, 'points-date-times:0:3');
      expect(said(tester, 'points-date-words:0'), 'Thu, Dec 24: a \$20.00 check earns 60 points');
      expect(
        said(tester, 'points-slow-says'),
        'A check opened on these days, in these hours, earns more points a dollar.',
      );
      expect(said(tester, 'points-slow-how'), contains('Alcoholic drinks earn no more than on any other day.'));
      // and, on a hub that knows of dates of every year, how one is made to come back
      // (yearly_date_points_test.dart)
      expect(
        said(tester, 'points-slow-how'),
        endsWith(
          'A date counts like a slow time, on that day alone: one of today from the first check of the day. It goes '
          'off this list by itself once it is past. Tick Every year on one and it stays, and counts on that day of '
          'every year.',
        ),
      );

      expect(t.hub.pointsSaves, isEmpty);
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsNothing);
      final saved = t.hub.pointsSaves.single;
      expect(saved['dates'], [
        {'date': '2026-12-24', 'times': '3'},
      ]);
      // the slow times, the rate, the bonus and the bill are saved as they stood
      expect(saved['slow'], isEmpty);
      expect((saved['per_dollar'], saved['first_visit'], saved['on_bill']), ('1', 0, false));
      expect(rowWords(tester), contains('· triple points on Thu, Dec 24 ·'));
      expect(find.text('Points saved: triple points on Thu, Dec 24, from today'), findsOneWidget);

      // opened again it stands as it was saved
      await tapKey(tester, 'points');
      expect(said(tester, 'points-date-words:0'), 'Thu, Dec 24: a \$20.00 check earns 60 points');
      expect(picked(tester, 'points-date-times:0:3'), isTrue);
      // a save that leaves it alone says who earns, as it always did
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['dates'], saved['dates']);
      expect(find.text('Points saved: they are earned from today'), findsOneWidget);

      // and none again: the date taken off
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-date-remove:0');
      expect(key('points-date:0'), findsNothing);
      expect(said(tester, 'points-slow-says'), noneWords);
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['dates'], isEmpty);
      expect(rowWords(tester), isNot(contains('Dec 24')));
      expect(find.text('Points saved: every day earns alike again'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a date has hours like a slow time, and a day of next year says its year', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      await tapKey(tester, 'points');
      await pickDay(tester, 'points-date-add', '01/01/2027');
      expect(dayOn(tester, 0), 'Fri, Jan 1, 2027');
      expect(said(tester, 'points-date-words:0'), 'Fri, Jan 1, 2027: a \$20.00 check earns 40 points');
      await tapKey(tester, 'points-date-hours:0');
      expect(
        (button(tester, 'points-date-from:0'), button(tester, 'points-date-until:0')),
        ('From 2:00 PM', 'Until 5:00 PM'),
      );
      expect(said(tester, 'points-date-words:0'), 'Fri, Jan 1, 2027, 2 PM to 5 PM: a \$20.00 check earns 40 points');

      await pickHour(tester, 'points-date-from:0', '11', '30', 'AM');
      expect(button(tester, 'points-date-from:0'), 'From 11:30 AM');
      // hours that end before they start are none, and say so
      await pickHour(tester, 'points-date-until:0', '9', '00', 'AM');
      expect(said(tester, 'points-date-words:0'), hoursWords);
      expect(canSave(tester), isFalse);
      // midnight as an end is the end of the day
      await pickHour(tester, 'points-date-until:0', '12', '00', 'AM');
      expect(button(tester, 'points-date-until:0'), 'Until midnight');
      expect(said(tester, 'points-date-words:0'), startsWith('Fri, Jan 1, 2027, 11:30 AM to midnight:'));
      expect(canSave(tester), isTrue);

      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['dates'], [
        {'date': '2027-01-01', 'times': '2', 'from': '11:30', 'until': '24:00'},
      ]);
      // the one line names it as the bill does, with no year: a date is within a year
      expect(rowWords(tester), contains('· double points on Fri, Jan 1, 11:30 AM to midnight ·'));

      // all day again: the hours are dropped
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-date-all-day:0');
      expect(key('points-date-from:0'), findsNothing);
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['dates'], [
        {'date': '2027-01-01', 'times': '2'},
      ]);
      await stop(tester);
    });

    testWidgets('a day is picked from today to a year ahead, and the dates stand by the calendar', (tester) async {
      final t = await pumpLocation(tester, points: dated([christmasEve]));
      expect(rowWords(tester), contains('· double points on Thu, Dec 24 ·'));
      await tapKey(tester, 'points');
      // yesterday is no day to pick, nor the day after a year from today
      await pickDay(tester, 'points-date-add', '11/15/2026');
      expect(find.text('Out of range.'), findsOneWidget);
      await typeDay(tester, '11/17/2027');
      expect(find.text('Out of range.'), findsOneWidget);
      // a year from today is, and it stands after the one the hub holds
      await typeDay(tester, '11/16/2027');
      expect([dayOn(tester, 0), dayOn(tester, 1)], ['Thu, Dec 24', 'Tue, Nov 16, 2027']);
      // one before it stands before it
      await pickDay(tester, 'points-date-add', '11/20/2026');
      expect([for (var i = 0; i < 3; i++) dayOn(tester, i)], ['Fri, Nov 20', 'Thu, Dec 24', 'Tue, Nov 16, 2027']);

      // its day is changed behind its button, which opens on the day it has: today is a day to pick
      await tapKey(tester, 'points-date-day:2');
      expect(find.text('Tue, Nov 16'), findsWidgets); // the head of the calendar
      await typeDay(tester, '11/16/2026');
      expect(dayOn(tester, 2), 'Mon, Nov 16');
      expect(said(tester, 'points-date-words:2'), 'Mon, Nov 16: a \$20.00 check earns 40 points');
      await tapKey(tester, 'points-date-times:2:3');

      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['dates'], [
        {'date': '2026-11-20', 'times': '2'},
        christmasEve,
        {'date': '2026-11-16', 'times': '3'},
      ]);
      expect(rowWords(tester), contains('· more points on 3 dates ·'));
      expect(find.text('Points saved: more points on 3 dates, from today'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('twelve dates at the most, beside the slow times', (tester) async {
      final t = await pumpLocation(
        tester,
        points: dated(
          [
            for (var day = 1; day <= 11; day++) {'date': '2026-12-${day.toString().padLeft(2, '0')}', 'times': '2'},
          ],
          slow: [mondays],
        ),
      );
      expect(rowWords(tester), contains('· more points at 1 slow time and on 11 dates ·'));
      await tapKey(tester, 'points');
      expect(canAdd(tester), isTrue);
      expect(said(tester, 'points-slow-how'), isNot(contains('dates at the most')));
      await pickDay(tester, 'points-date-add', '12/24/2026');
      expect(canAdd(tester), isFalse);
      // "of one year": the ones that come back every year have twelve of their own
      expect(
        said(tester, 'points-slow-how'),
        startsWith('12 dates of one year at the most. The day is the day of service'),
      );
      expect(said(tester, 'points-date-words:11'), 'Thu, Dec 24: a \$20.00 check earns 40 points');
      // one taken off, and there is room again
      await tapKey(tester, 'points-date-remove:0');
      expect(canAdd(tester), isTrue);
      expect(said(tester, 'points-date-words:0'), startsWith('Wed, Dec 2:'));
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect((saved['dates'] as List).length, 11);
      expect((saved['slow'] as List).single, mondays);
      expect(find.text('Points saved: more points at 1 slow time and on 11 dates, from today'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('the switch of the bill goes by the dates above that are to come', (tester) async {
      final t = await pumpLocation(
        tester,
        points: {
          ...dated([todays]),
          'on_bill': true,
        },
      );
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-slow-on-bill');
      // a date of today is named on no bill ahead of it
      expect(under(tester), 'No slow time or later date is set above: the bill names none until one is');
      await pickDay(tester, 'points-date-add', '12/24/2026');
      expect(under(tester), 'Under what a check earns, the bill says "Double points on Thu, Dec 24". $notOn');
      await tapKey(tester, 'points-date-times:1:3');
      await pickDay(tester, 'points-date-add', '01/01/2027');
      expect(under(tester), contains('"Triple points on Thu, Dec 24", and the date after it. '));
      // the slow times stand first, as on the bill
      await tapKey(tester, 'points-slow-add');
      await tapKey(tester, 'points-slow-day:0:0');
      expect(under(tester), contains('"Double points on Mondays", and the 2 dates to come. '));
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect((saved['slow_on_bill'], (saved['dates'] as List).length, (saved['slow'] as List).length), (true, 3, 1));
      expect(rowWords(tester), endsWith('on the bill · slow days on the bill'));
      await stop(tester);
    });

    testWidgets('a date with no rate is kept and gives nothing, and says so', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      await tapKey(tester, 'points');
      await pickDay(tester, 'points-date-add', '12/24/2026');
      await type(tester, 'points-rate', '');
      expect(said(tester, 'points-date-words:0'), 'Thu, Dec 24: double points, once a dollar earns points');
      expect(canSave(tester), isTrue);
      await tapKey(tester, 'points-save');
      expect((t.hub.pointsSaves.single['per_dollar'], (t.hub.pointsSaves.single['dates'] as List).length), ('0', 1));
      expect(rowWords(tester), isNot(contains('Dec 24')));
      expect(find.text('Points saved: nobody earns'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a rate the app does not offer is kept as the hub holds it', (tester) async {
      final t = await pumpLocation(
        tester,
        points: dated([
          {'date': '2026-12-24', 'times': '2.5'},
        ]),
      );
      expect(rowWords(tester), contains('· 2.5 times the points on Thu, Dec 24 ·'));
      await tapKey(tester, 'points');
      expect(picked(tester, 'points-date-times:0:2.5'), isTrue);
      expect(find.descendant(of: key('points-date-times:0:2.5'), matching: find.text('2.5 times')), findsOneWidget);
      expect(said(tester, 'points-date-words:0'), 'Thu, Dec 24: a \$20.00 check earns 50 points');
      await tapKey(tester, 'points-save');
      expect((t.hub.pointsSaves.single['dates'] as List).single, {'date': '2026-12-24', 'times': '2.5'});
      await stop(tester);
    });

    testWidgets('a hub from before it: the dialog has no such button and a save says nothing of it', (tester) async {
      final t = await pumpLocation(tester, points: {...Hub.pointsBeforeDates, 'on_bill': true});
      await tapKey(tester, 'points');
      expect(key('points-date-add'), findsNothing);
      // it has slow times as before, in the words it had
      expect(key('points-slow-add'), findsOneWidget);
      expect(said(tester, 'points-slow-says'), isNot(contains('date')));
      await tapKey(tester, 'points-slow-on-bill');
      expect(under(tester), 'No slow time is set above: the bill names none until one is');
      await tapKey(tester, 'points-slow-add');
      await tapKey(tester, 'points-slow-day:0:0');
      expect(said(tester, 'points-slow-how'), isNot(contains('date')));
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect(saved.keys, isNot(contains('dates')));
      expect(saved.keys, isNot(contains('yearly')));
      expect((saved['slow'] as List).single, mondays);
      await stop(tester);
    });

    testWidgets('what the hub refuses is said, and the date stays as it was set', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      t.hub.refusePoints = 'a date that earns more is within a year from today';
      await tapKey(tester, 'points');
      await pickDay(tester, 'points-date-add', '12/24/2026');
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsOneWidget);
      expect(said(tester, 'points-problem'), 'a date that earns more is within a year from today');
      expect(said(tester, 'points-date-words:0'), startsWith('Thu, Dec 24:'));
      // and Cancel saves nothing more
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.pointsSaves.length, 1);
      expect(t.hub.points!['dates'], isEmpty);
      await stop(tester);
    });

    testWidgets('on a small phone with large type, light and dark, the rows are whole', (tester) async {
      for (final dark in [false, true]) {
        final t = await terminal(tester);
        t.hub.points = dated([newYear], slow: [afternoons]);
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
        await tester.ensureVisible(key('points-date-add'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        // the one it holds, with its hours, and a second one added on the calendar
        expect(said(tester, 'points-date-words:0'), 'Fri, Jan 1, 2027, 2 PM to 5 PM: a \$20.00 check earns 30 points');
        expect(button(tester, 'points-date-from:0'), 'From 2:00 PM');
        await pickDay(tester, 'points-date-add', '12/24/2026');
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await tapKey(tester, 'points-date-hours:0');
        expect(said(tester, 'points-date-words:0'), 'Thu, Dec 24, 2 PM to 5 PM: a \$20.00 check earns 40 points');
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await tester.ensureVisible(key('points-slow-how'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await tapKey(tester, 'points-date-remove:0');
        await tapKey(tester, 'points-save');
        expect(find.byType(PointsDialog), findsNothing);
        expect((t.hub.points!['dates'] as List).single, newYear);
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await stop(tester);
      }
    });
  });
}
