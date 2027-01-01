import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/points.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/points_dialog.dart';
import 'package:pos_app/setting_search.dart';

import 'hub.dart';
import 'location_rows.dart';
import 'one_date_points_test.dart' show christmasEve, newYear, pickDay;
import 'slow_days_test.dart' show mondays;
import 'spend_points_test.dart' show key, said, tapKey;

/// A date that comes back every year (docs/points.md, "A date that comes back every year"; from the Toast
/// comparison): a date that earns more can be ticked "Every year", such as the day the restaurant opened or
/// Christmas Eve, and then it counts on that day of every year and never goes off the list. The hub keeps
/// them as a list of their own (`yearly`: a month and a day each), decides which checks they hold for, and
/// names one on the bill in the 30 days before it; the app has the tick on each date under Location ›
/// Points › Slow days. These tests are about that tick, its words, what is saved, and a hub from before
/// it. The hub's today is Monday, November 16, 2026.

const everyEve = {'month': 12, 'day': 24, 'times': '2'};
const openingDay = {'month': 3, 'day': 17, 'times': '1.5', 'from': '14:00', 'until': '17:00'};
const everyTenth = {'month': 11, 'day': 10, 'times': '3'};
const leapDay = {'month': 2, 'day': 29, 'times': '2'};

const notOn = 'Not on a bill of alcoholic drinks alone or of a catering order';
const tickWords = 'Tap Every year on one and it stays, and counts on that day of every year.';
const tickedWords =
    'One with Every year lit stays, and counts on that day of every year; it shows the day it next falls on.';
const farWords = 'No bill names a date yet: one that comes back every year is named in the 30 days before it';

Map<String, dynamic> every(
  List<Map<String, dynamic>> yearly, {
  List<Map<String, dynamic>> dates = const [],
  List<Map<String, dynamic>> slow = const [],
}) => {...Hub.pointsSpent, 'yearly': yearly, 'dates': dates, 'slow': slow};

void main() {
  group('the rules and their words', () {
    test('a hub from before it says nothing of it, and nothing is said for it', () {
      final older = PointsRules.fromJson(Hub.pointsBeforeYearly);
      expect((older.dated, older.yearly, older.earning.yearly.length), (true, false, 0));
      expect(older.summary, isNot(contains('every')));
      // and the hubs from before any date earned more
      expect(PointsRules.fromJson(Hub.pointsBeforeDates).yearly, isFalse);
      expect(PointsRules.fromJson(Hub.pointsOn).yearly, isFalse);
    });

    test('none until somebody ticks one; ticked, the one line says so beside the rate', () {
      final off = PointsRules.fromJson(Hub.pointsSpent);
      expect((off.yearly, off.earning.yearly.length, off.yearlyMost, off.yearlyBillDays), (true, 0, 12, 30));
      expect((off.earning.multiplies, off.earning.slowWords), (false, null));
      final on = PointsRules.fromJson(every([everyEve]));
      expect(on.earning.yearly.single.said, '12-24|2|');
      expect((on.earning.multiplies, on.earning.slowWords), (true, 'double points every Dec 24'));
      expect(
        on.summary,
        'The guest who pays earns 1 point a dollar · no points on alcoholic drinks · double points every Dec 24 · '
        'points last a year · 100 points take \$10.00 off',
      );
      // hours, and a rate that has no name of its own
      final hours = PointsRules.fromJson(every([openingDay])).earning;
      expect((hours.yearly.single.from, hours.yearly.single.until, hours.yearly.single.allDay), (840, 1020, false));
      expect(hours.slowWords, '1.5 times the points every Mar 17, 2 PM to 5 PM');
      // several are counted with the dates of one year, not listed: the line stays one line
      expect(PointsRules.fromJson(every([everyEve, openingDay])).earning.slowWords, 'more points on 2 dates');
      expect(PointsRules.fromJson(every([everyEve], dates: [newYear])).earning.slowWords, 'more points on 2 dates');
      expect(
        PointsRules.fromJson(every([everyEve], slow: [mondays])).earning.slowWords,
        'more points at 1 slow time and on 1 date',
      );
      // kept while nobody earns, and not said: nothing is multiplied then
      final stopped = PointsRules.fromJson({
        ...every([everyEve]),
        'on': false,
        'per_dollar': '0',
      });
      expect((stopped.earning.yearly.length, stopped.earning.slowWords), (1, null));
      expect(stopped.summary, isNot(contains('Dec 24')));
    });

    test('what is no day of the calendar is left out, and what is no list says nothing of what the hub can do', () {
      final odd = PointsRules.fromJson(
        every([
          {'times': '2'},
          {'month': 13, 'day': 1, 'times': '2'},
          {'month': 0, 'day': 1, 'times': '2'},
          {'month': 2, 'day': 30, 'times': '2'},
          {'month': 4, 'day': 31, 'times': '2'},
          {'month': '12', 'day': '24', 'times': '2'},
          {'month': 12, 'day': 24, 'times': '1'},
          {'month': 12, 'day': 24},
          {'date': '2026-12-24', 'times': '2'},
          leapDay,
          {'month': 12, 'day': 31, 'times': '3', 'from': '17:00', 'until': '14:00'},
        ]),
      );
      // February 29 is a day of the calendar; the last has a day and a rate, and its hours, which are none,
      // are all day
      expect(odd.earning.yearly.map((one) => one.said), ['2-29|2|', '12-31|3|']);
      final none = PointsRules.fromJson({...Hub.pointsSpent, 'yearly': 'christmas'});
      expect((none.yearly, none.earning.yearly.length), (false, 0));
    });

    test('the day it next falls on, with February 29 on the 28th in a year that has none', () {
      final today = DateTime(2026, 11, 16);
      final eve = YearlyDate.of(everyEve)!, opened = YearlyDate.of(openingDay)!;
      final tenth = YearlyDate.of(everyTenth)!, leap = YearlyDate.of(leapDay)!;
      expect([eve, opened, tenth, leap].map((one) => one.next(today)), [
        DateTime(2026, 12, 24),
        DateTime(2027, 3, 17),
        DateTime(2027, 11, 10),
        DateTime(2027, 2, 28),
      ]);
      // today's own is today, and the day after it is next year's
      const sixteenth = YearlyDate(month: 11, day: 16);
      expect(
        (sixteenth.next(today), sixteenth.next(DateTime(2026, 11, 17))),
        (DateTime(2026, 11, 16), DateTime(2027, 11, 16)),
      );
      expect((leap.fallsIn(2027), leap.fallsIn(2028)), (DateTime(2027, 2, 28), DateTime(2028, 2, 29)));
      expect(leap.next(DateTime(2027, 3, 1)), DateTime(2028, 2, 29));
      // as the single day a bill names, with its rate and its hours
      final named = opened.dated(today);
      expect(
        (named.date, named.times, named.from, named.until, named.billWords),
        (DateTime(2027, 3, 17), '1.5', 840, 1020, '1.5 times the points on Wed, Mar 17, 2 PM to 5 PM'),
      );
    });

    test('one of every year in words, as the hub is told it, and made of a single date', () {
      final eve = YearlyDate.of(everyEve)!, opened = YearlyDate.of(openingDay)!;
      expect((eve.dayWords, eve.when, eve.words), ('Dec 24', 'every Dec 24', 'double points every Dec 24'));
      expect(opened.words, '1.5 times the points every Mar 17, 2 PM to 5 PM');
      expect(eve.toJson(), everyEve);
      expect(opened.toJson(), openingDay);
      expect(YearlyDate.from(SlowDate.of(christmasEve)!).toJson(), everyEve);
      expect(YearlyDate.from(SlowDate.of(newYear)!).toJson(), {
        'month': 1,
        'day': 1,
        'times': '1.5',
        'from': '14:00',
        'until': '17:00',
      });
      // by the calendar, January first, and two parts of one day by their hours
      const dinner = YearlyDate(month: 12, day: 24, times: '3', from: 17 * 60, until: 21 * 60);
      const lunch = YearlyDate(month: 12, day: 24, from: 11 * 60, until: 14 * 60);
      final sorted = [dinner, YearlyDate.of(everyTenth)!, lunch, opened]..sort(YearlyDate.byCalendar);
      expect(sorted.map((one) => one.when), [
        'every Mar 17, 2 PM to 5 PM',
        'every Nov 10',
        'every Dec 24, 11 AM to 2 PM',
        'every Dec 24, 5 PM to 9 PM',
      ]);
    });

    test('which of them a bill of today names: the ones that fall after today within the days', () {
      final earning = PointsRules.fromJson(
        every([
          everyEve, // 38 days off
          {'month': 12, 'day': 16, 'times': '3'}, // the 30th day
          {'month': 12, 'day': 17, 'times': '2'}, // the 31st
          {'month': 11, 'day': 17, 'times': '2'}, // tomorrow
          {'month': 11, 'day': 16, 'times': '2'}, // today: its next is a year off
        ]),
      ).earning;
      final named = earning.yearlyNamed(DateTime(2026, 11, 16), 30);
      expect(named.map((one) => one.billWords), ['Triple points on Wed, Dec 16', 'Double points on Tue, Nov 17']);
      expect(earning.yearlyNamed(DateTime(2026, 11, 16), 40).length, 4);
    });

    test('the versions before today say the dates of every year they had', () {
      final rules = PointsRules.fromJson({
        ...every([everyEve, openingDay]),
        'earlier': [
          {
            ...Hub.pointsOn,
            'yearly': [everyTenth],
            'from': '2026-11-01',
            'until': '2026-11-15',
          },
          {...Hub.pointsOn, 'from': '2026-10-01', 'until': '2026-10-31'},
        ],
      });
      expect(rules.earlier.map((was) => was.earning.slowWords), ['triple points every Nov 10', null]);
    });

    test('a save says them only to a hub that knows of them, and always the whole list', () {
      PointsChange saving(List<YearlyDate>? yearly, {List<SlowDate>? dates}) => PointsChange(
        perDollar: '1',
        dineIn: true,
        takeout: true,
        delivery: true,
        catering: true,
        alcohol: false,
        days: 365,
        dates: dates,
        yearly: yearly,
      );
      expect(saving(null).toJson().keys, isNot(contains('yearly')));
      expect(saving(const []).toJson()['yearly'], isEmpty); // none is said too: it takes them off
      expect(
        saving(const [
          YearlyDate(month: 12, day: 24),
          YearlyDate(month: 3, day: 17, times: '1.5', from: 840, until: 1440),
        ]).toJson()['yearly'],
        [
          everyEve,
          {'month': 3, 'day': 17, 'times': '1.5', 'from': '14:00', 'until': '24:00'},
        ],
      );
      // each list is said on its own: one is no part of the other
      expect(saving(const []).toJson().keys, isNot(contains('dates')));
      expect(saving(null, dates: const []).toJson().keys, isNot(contains('yearly')));
    });

    test('the switch of the bill says so where the one date is still too far off for any bill', () {
      final eve = SlowDate.of(christmasEve)!;
      String words(List<SlowDate> dates, {int far = 0, int days = 30, List<SlowTime> slow = const []}) =>
          slowOnBillWords(
            on: true,
            slow: slow,
            dates: dates,
            dated: true,
            earnsSaid: true,
            yearlyFar: far,
            yearlyBillDays: days,
          );
      expect(words(const []), 'No slow time or later date is set above: the bill names none until one is');
      expect(words(const [], far: 1), farWords);
      expect(words(const [], far: 3, days: 14), contains('is named in the 14 days before it'));
      // where the bill names something, it is said as it always was
      expect(words([eve], far: 1), 'Under what a check earns, the bill says "Double points on Thu, Dec 24". $notOn');
      expect(
        words(
          const [],
          far: 1,
          slow: const [
            SlowTime(days: [0]),
          ],
        ),
        'Under what a check earns, the bill says "Double points on Mondays". $notOn',
      );
      expect(
        slowOnBillWords(on: false, slow: const [], dates: const [], dated: true, earnsSaid: true, yearlyFar: 1),
        'Off: no bill names the days that earn more',
      );
    });

    test('Location finds the button by what an owner would type', () {
      for (final typed in ['every year', 'yearly', 'anniversary', 'comes back', 'opened']) {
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
    bool canAdd(WidgetTester tester) => tester.widget<ButtonStyleButton>(key('points-date-add')).onPressed != null;
    bool ticked(WidgetTester tester, int i) => tester.widget<FilterChip>(key('points-date-yearly:$i')).selected;
    bool canTick(WidgetTester tester, int i) =>
        tester.widget<FilterChip>(key('points-date-yearly:$i')).onSelected != null;
    String under(WidgetTester tester) =>
        (tester.widget<SwitchListTile>(key('points-slow-on-bill')).subtitle! as Text).data!;

    /// The day a date's button says.
    String dayOn(WidgetTester tester, int i) =>
        tester.widget<Text>(find.descendant(of: key('points-date-day:$i'), matching: find.bySubtype<Text>())).data!;

    testWidgets('a date comes back every year once a manager ticks it, and not before', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      await tapKey(tester, 'points');
      expect(key('points-date-yearly:0'), findsNothing); // no date, no tick
      await pickDay(tester, 'points-date-add', '12/24/2026');
      // off until it is ticked: a date added is a date of one year, as it always was
      expect((ticked(tester, 0), canTick(tester, 0)), (false, true));
      expect(find.descendant(of: key('points-date-yearly:0'), matching: find.text('Every year')), findsOneWidget);
      expect(said(tester, 'points-date-words:0'), 'Thu, Dec 24: a \$20.00 check earns 40 points');
      expect(said(tester, 'points-slow-how'), endsWith('It goes off this list by itself once it is past. $tickWords'));

      await tapKey(tester, 'points-date-yearly:0');
      expect(ticked(tester, 0), isTrue);
      // its row says the day of every year, and its button the day it next falls on
      expect(said(tester, 'points-date-words:0'), 'Every Dec 24: a \$20.00 check earns 40 points');
      expect(dayOn(tester, 0), 'Thu, Dec 24');
      expect(said(tester, 'points-slow-how'), endsWith('once it is past. $tickedWords'));

      expect(t.hub.pointsSaves, isEmpty);
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsNothing);
      final saved = t.hub.pointsSaves.single;
      // in the list of its own, and no longer among the dates of one year
      expect(saved['yearly'], [everyEve]);
      expect(saved['dates'], isEmpty);
      expect(saved['slow'], isEmpty);
      expect((saved['per_dollar'], saved['first_visit'], saved['on_bill']), ('1', 0, false));
      expect(rowWords(tester), contains('· double points every Dec 24 ·'));
      expect(find.text('Points saved: double points every Dec 24, from today'), findsOneWidget);

      // opened again it stands ticked, as it was saved
      await tapKey(tester, 'points');
      expect(ticked(tester, 0), isTrue);
      expect(said(tester, 'points-date-words:0'), 'Every Dec 24: a \$20.00 check earns 40 points');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['yearly'], [everyEve]);
      expect(find.text('Points saved: they are earned from today'), findsOneWidget);

      // the tick taken off: it is a date of this one year again, the day it next falls on
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-date-yearly:0');
      expect(ticked(tester, 0), isFalse);
      expect(said(tester, 'points-date-words:0'), 'Thu, Dec 24: a \$20.00 check earns 40 points');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['yearly'], isEmpty);
      expect(t.hub.pointsSaves.last['dates'], [christmasEve]);
      expect(rowWords(tester), contains('· double points on Thu, Dec 24 ·'));
      expect(find.text('Points saved: double points on Thu, Dec 24, from today'), findsOneWidget);

      // and taken off the list like any date
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-date-yearly:0');
      await tapKey(tester, 'points-save');
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-date-remove:0');
      expect(key('points-date:0'), findsNothing);
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['yearly'], isEmpty);
      expect(t.hub.pointsSaves.last['dates'], isEmpty);
      expect(find.text('Points saved: every day earns alike again'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('the ones the hub holds stand among the dates by the day they next fall on', (tester) async {
      final t = await pumpLocation(tester, points: every([openingDay, everyTenth], dates: [christmasEve]));
      expect(rowWords(tester), contains('· more points on 3 dates ·'));
      await tapKey(tester, 'points');
      // November 10 was last week: it stands as next year's, after the others
      expect([for (var i = 0; i < 3; i++) dayOn(tester, i)], ['Thu, Dec 24', 'Wed, Mar 17, 2027', 'Wed, Nov 10, 2027']);
      expect([for (var i = 0; i < 3; i++) ticked(tester, i)], [false, true, true]);
      expect(said(tester, 'points-date-words:0'), 'Thu, Dec 24: a \$20.00 check earns 40 points');
      expect(said(tester, 'points-date-words:1'), 'Every Mar 17, 2 PM to 5 PM: a \$20.00 check earns 30 points');
      expect(said(tester, 'points-date-words:2'), 'Every Nov 10: a \$20.00 check earns 60 points');
      expect(said(tester, 'points-slow-how'), endsWith(tickedWords));

      // a rate and hours are changed on one as on any date
      await tapKey(tester, 'points-date-times:2:2');
      await tapKey(tester, 'points-date-all-day:1');
      expect(said(tester, 'points-date-words:1'), 'Every Mar 17: a \$20.00 check earns 30 points');
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect(saved['dates'], [christmasEve]);
      expect(saved['yearly'], [
        {'month': 3, 'day': 17, 'times': '1.5'},
        {'month': 11, 'day': 10, 'times': '2'},
      ]);
      expect(find.text('Points saved: more points on 3 dates, from today'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('its day is changed behind its button, and it is the month and the day that are kept', (tester) async {
      final t = await pumpLocation(tester, points: every([everyEve]));
      await tapKey(tester, 'points');
      await pickDay(tester, 'points-date-day:0', '01/01/2027');
      expect(dayOn(tester, 0), 'Fri, Jan 1, 2027');
      expect(said(tester, 'points-date-words:0'), 'Every Jan 1: a \$20.00 check earns 40 points');
      // today is a day to pick: it counts from the first check of the day
      await pickDay(tester, 'points-date-day:0', '11/16/2026');
      expect(said(tester, 'points-date-words:0'), 'Every Nov 16: a \$20.00 check earns 40 points');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['yearly'], [
        {'month': 11, 'day': 16, 'times': '2'},
      ]);
      expect(rowWords(tester), contains('· double points every Nov 16 ·'));
      await stop(tester);
    });

    testWidgets('February 29 stays the 29th while nobody picks it another day', (tester) async {
      final t = await pumpLocation(tester, points: every([leapDay]));
      expect(rowWords(tester), contains('· double points every Feb 29 ·'));
      await tapKey(tester, 'points');
      // 2027 has none: it next falls on the 28th, and its row says both
      expect(dayOn(tester, 0), 'Sun, Feb 28, 2027');
      expect(
        said(tester, 'points-date-words:0'),
        'Every Feb 29 (Feb 28 in a year with none): a \$20.00 check earns 40 points',
      );
      await tapKey(tester, 'points-date-times:0:3');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['yearly'], [
        {'month': 2, 'day': 29, 'times': '3'},
      ]);
      // the 28th picked on the calendar is the 28th of every year
      await tapKey(tester, 'points');
      await pickDay(tester, 'points-date-day:0', '02/28/2027');
      expect(said(tester, 'points-date-words:0'), 'Every Feb 28: a \$20.00 check earns 60 points');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['yearly'], [
        {'month': 2, 'day': 28, 'times': '3'},
      ]);
      await stop(tester);
    });

    testWidgets('twelve that come back at the most, beside the twelve of one year', (tester) async {
      final t = await pumpLocation(
        tester,
        points: every(
          [
            for (var month = 1; month <= 12; month++) {'month': month, 'day': 14, 'times': '2'},
          ],
          dates: [
            for (var day = 1; day <= 11; day++) {'date': '2026-12-${day.toString().padLeft(2, '0')}', 'times': '2'},
          ],
        ),
      );
      expect(rowWords(tester), contains('· more points on 23 dates ·'));
      await tapKey(tester, 'points');
      // the list of every year is full: a date of one year cannot be ticked, and one can still be added
      expect(canAdd(tester), isTrue);
      expect(dayOn(tester, 0), 'Tue, Dec 1');
      expect((ticked(tester, 0), canTick(tester, 0)), (false, false));
      expect(
        said(tester, 'points-slow-how'),
        startsWith('12 dates that come back every year at the most. The day is the day of service'),
      );
      // one of every year can be unticked while the dates of one year have room: December 14, after the
      // eleven of one year
      expect(dayOn(tester, 11), 'Mon, Dec 14');
      expect((ticked(tester, 11), canTick(tester, 11)), (true, true));
      await pickDay(tester, 'points-date-add', '12/24/2026');
      // both lists full: nothing more is added, and no tick moves a date from one to the other
      expect(canAdd(tester), isFalse);
      expect((ticked(tester, 11), canTick(tester, 11)), (true, false));
      expect((ticked(tester, 12), canTick(tester, 12)), (false, false)); // the one just added
      expect(
        said(tester, 'points-slow-how'),
        startsWith(
          '12 dates of one year at the most. 12 dates that come back every year at the most. The day is the day',
        ),
      );
      // one of one year taken off, and there is room again
      await tapKey(tester, 'points-date-remove:0');
      expect(canAdd(tester), isTrue);
      expect(canTick(tester, 10), isTrue); // December 14, one row up
      await tapKey(tester, 'points-date-yearly:10');
      expect(said(tester, 'points-date-words:10'), 'Mon, Dec 14: a \$20.00 check earns 40 points');
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect(((saved['dates'] as List).length, (saved['yearly'] as List).length), (12, 11));
      expect(saved['dates'], contains(equals({'date': '2026-12-14', 'times': '2'})));
      expect(saved['yearly'], isNot(contains(equals({'month': 12, 'day': 14, 'times': '2'}))));
      expect(saved['yearly'], contains(equals({'month': 1, 'day': 14, 'times': '2'})));
      await stop(tester);
    });

    testWidgets('the switch of the bill names one of every year in the 30 days before it', (tester) async {
      final t = await pumpLocation(
        tester,
        points: {
          ...every([everyEve]),
          'on_bill': true,
        },
      );
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-slow-on-bill');
      // Christmas Eve is 38 days off: no bill names it yet, and the switch says when one will
      expect(under(tester), farWords);
      // one 24 days off is named, as the day it falls on
      await pickDay(tester, 'points-date-add', '12/10/2026');
      await tapKey(tester, 'points-date-yearly:0');
      expect(under(tester), 'Under what a check earns, the bill says "Double points on Thu, Dec 10". $notOn');
      // one of today is not: its next day is a year off
      await pickDay(tester, 'points-date-day:0', '11/16/2026');
      expect(under(tester), farWords);
      // tomorrow's is, and a date of one year stands with it by the calendar
      await pickDay(tester, 'points-date-day:0', '11/17/2026');
      await tapKey(tester, 'points-date-times:0:3');
      await pickDay(tester, 'points-date-add', '11/20/2026');
      expect(under(tester), contains('"Triple points on Tue, Nov 17", and the date after it. '));
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect(saved['slow_on_bill'], isTrue);
      expect(saved['yearly'], [
        {'month': 11, 'day': 17, 'times': '3'},
        everyEve,
      ]);
      expect(saved['dates'], [
        {'date': '2026-11-20', 'times': '2'},
      ]);
      await stop(tester);
    });

    testWidgets('turned on with one still far off, the save says when a bill will name it', (tester) async {
      final t = await pumpLocation(
        tester,
        points: {
          ...every([everyEve]),
          'on_bill': true,
        },
      );
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-slow-on-bill');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['slow_on_bill'], isTrue);
      expect(
        find.text('Points saved: bills name a date that comes back every year in the 30 days before it'),
        findsOneWidget,
      );
      await stop(tester);
    });

    testWidgets('a hub from before it: no date has the tick, and a save says nothing of it', (tester) async {
      final t = await pumpLocation(
        tester,
        points: {
          ...Hub.pointsBeforeYearly,
          'dates': [christmasEve],
        },
      );
      await tapKey(tester, 'points');
      expect(said(tester, 'points-date-words:0'), 'Thu, Dec 24: a \$20.00 check earns 40 points');
      expect(key('points-date-yearly:0'), findsNothing);
      // its words are the ones it had
      expect(said(tester, 'points-slow-how'), endsWith('It goes off this list by itself once it is past.'));
      expect(said(tester, 'points-slow-how'), isNot(contains('Every year')));
      await tapKey(tester, 'points-date-times:0:3');
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect(saved.keys, isNot(contains('yearly')));
      expect(saved['dates'], [
        {'date': '2026-12-24', 'times': '3'},
      ]);
      await stop(tester);
    });

    testWidgets('what the hub refuses is said, and the tick stays as it was set', (tester) async {
      final t = await pumpLocation(tester, points: every([], dates: [christmasEve]));
      t.hub.refusePoints = 'dates that come back every year are a list of 12 at most';
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-date-yearly:0');
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsOneWidget);
      expect(said(tester, 'points-problem'), 'dates that come back every year are a list of 12 at most');
      expect(ticked(tester, 0), isTrue);
      // and Cancel saves nothing more
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.pointsSaves.length, 1);
      expect(t.hub.points!['yearly'], isEmpty);
      expect(t.hub.points!['dates'], [christmasEve]);
      await stop(tester);
    });

    testWidgets('on a small phone with large type, light and dark, the day and its tick are whole', (tester) async {
      for (final dark in [false, true]) {
        final t = await terminal(tester);
        t.hub.points = every([openingDay], dates: [newYear]);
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
        // the date of one year with its year, and the one of every year with its hours
        expect(said(tester, 'points-date-words:0'), 'Fri, Jan 1, 2027, 2 PM to 5 PM: a \$20.00 check earns 30 points');
        expect(said(tester, 'points-date-words:1'), 'Every Mar 17, 2 PM to 5 PM: a \$20.00 check earns 30 points');
        expect([ticked(tester, 0), ticked(tester, 1)], [false, true]);
        // the tick is under or beside the day, inside the dialog
        final box = tester.getRect(find.byType(Dialog));
        for (final name in ['points-date-day:1', 'points-date-yearly:1']) {
          await tester.ensureVisible(key(name));
          await tester.pumpAndSettle();
          final rect = tester.getRect(key(name));
          expect(rect.left >= box.left && rect.right <= box.right, isTrue, reason: '$name ${dark ? 'dark' : 'light'}');
        }
        await tapKey(tester, 'points-date-yearly:0');
        expect(said(tester, 'points-date-words:0'), 'Every Jan 1, 2 PM to 5 PM: a \$20.00 check earns 30 points');
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await tester.ensureVisible(key('points-slow-how'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await pickDay(tester, 'points-date-day:1', '03/18/2027');
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await tapKey(tester, 'points-save');
        expect(find.byType(PointsDialog), findsNothing);
        expect(t.hub.points!['dates'], isEmpty);
        expect(t.hub.points!['yearly'], [
          {'month': 1, 'day': 1, 'times': '1.5', 'from': '14:00', 'until': '17:00'},
          {'month': 3, 'day': 18, 'times': '1.5', 'from': '14:00', 'until': '17:00'},
        ]);
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await stop(tester);
      }
    });
  });
}
