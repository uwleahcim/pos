import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/check_order.dart' show sentWords;
import 'package:pos_app/clock.dart';
import 'package:pos_app/contests.dart' show contestDay;
import 'package:pos_app/day_report.dart' show hourLabel;
import 'package:pos_app/deliveries.dart' show outFor;
import 'package:pos_app/enrolled_screens.dart' show EnrolledScreen;
import 'package:pos_app/floor.dart' show TableHold;
import 'package:pos_app/kitchen_times.dart' show tookChange, tookWords;
import 'package:pos_app/local_network.dart' show deviceClockWords;
import 'package:pos_app/points.dart' show SlowTime, clockWords, dateWords;
import 'package:pos_app/price_changes.dart' show saveDayWords;
import 'package:pos_app/prices_ahead.dart' show startDayShort;
import 'package:pos_app/reservations.dart' show bookDayWords;
import 'package:pos_app/runs.dart' show RunBag, runsDayWords;
import 'package:pos_app/screens/booked_table_dialog.dart' show holdWhenWords;
import 'package:pos_app/shift_notes.dart' show dayWords, whenWords;
import 'package:pos_app/takeout.dart' show dayAhead, dayName, whenFor, whenShort;
import 'package:pos_app/timeclock.dart' show hoursMinutes;
import 'package:pos_app/today.dart' show sinceWords;
import 'package:pos_app/voids.dart' show TakenOffRow;
import 'package:pos_app/waitlist.dart' show WaitSuggestion;
import 'package:pos_app/words.dart' show capital;

/// One clock and one way to write a day (docs/one-look.md). Until 2026-12-27 a pickup was "ready 18:05" in the list
/// of checks and the same evening's payment was "6:05 PM" in the history, and one Saturday was "Sat 21 Nov", "Sat
/// Nov 21", "Sat, Nov 21" and "21 Nov" by the screen it stood on.
void main() {
  final now = DateTime(2026, 11, 16, 21);
  int at(int hour, [int minute = 0, int day = 16, int month = 11, int year = 2026]) =>
      DateTime(year, month, day, hour, minute).millisecondsSinceEpoch;

  /// [of] on a device whose 24-hour time is on.
  T to24<T>(T Function() of) {
    final was = hoursTo24;
    hoursTo24 = () => true;
    try {
      return of();
    } finally {
      hoursTo24 = was;
    }
  }

  group('a time', () {
    test('is written as people say it here, with AM and PM', () {
      expect(
        [
          for (final (hour, minute) in [(0, 0), (0, 5), (9, 30), (11, 59), (12, 0), (12, 5), (18, 5), (23, 59)])
            hourWords(hour, minute),
        ],
        ['12:00 AM', '12:05 AM', '9:30 AM', '11:59 AM', '12:00 PM', '12:05 PM', '6:05 PM', '11:59 PM'],
      );
      expect(timeWords(DateTime(2026, 11, 16, 18, 5)), '6:05 PM');
      expect(timeWords(DateTime(2026, 11, 16, 18, 5, 9), seconds: true), '6:05:09 PM');
      expect(clockTime(at(18, 5)), '6:05 PM');
    });

    test('is written to 24 hours on a device whose 24-hour time is on', () {
      expect(to24(() => [hourWords(0, 5), hourWords(9, 30), hourWords(18, 5)]), ['00:05', '09:30', '18:05']);
      expect(to24(() => timeWords(DateTime(2026, 11, 16, 18, 5, 9), seconds: true)), '18:05:09');
      expect(to24(() => hubTimeWords('18:30')), '18:30');
      // (a device in a test has it off, as one bought here has)
      expect(hoursTo24(), isFalse);
    });

    test('an hour on its own is written without its minutes', () {
      expect(
        [
          for (final minutes in [0, 9 * 60, 12 * 60, 14 * 60 + 30, 17 * 60]) hourShort(minutes),
        ],
        ['12 AM', '9 AM', '12 PM', '2:30 PM', '5 PM'],
      );
      expect([hourLabel(17), hourLabel(0), hourLabel(null)], ['5 PM', '12 AM', 'No time kept']);
      expect([clockWords(17 * 60), clockWords(24 * 60)], ['5 PM', 'midnight']);
      expect(to24(() => [hourLabel(17), hourLabel(9), clockWords(14 * 60 + 30)]), ['17:00', '09:00', '14:30']);
    });

    test("what is shown of the hub's paper has AM and PM on every device, as the hub prints it", () {
      final mondays = SlowTime.of({
        'days': [0],
        'times': '2',
        'from': '14:00',
        'until': '17:00',
      })!;
      expect(mondays.billWords, 'Double points on Mondays, 2 PM to 5 PM');
      expect(to24(() => mondays.billWords), 'Double points on Mondays, 2 PM to 5 PM');
      expect(to24(() => mondays.words), 'double points on Mondays, 14:00 to 17:00');
      expect(to24(() => hourWords(18, 5, to24: false)), '6:05 PM');
    });

    test("the hub's own times, a booking's, are written so too; what is no time stays as it came", () {
      expect([hubTimeWords('18:30'), hubTimeWords('00:15'), hubTimeWords('9:05')], ['6:30 PM', '12:15 AM', '9:05 AM']);
      expect([hubTimeWords(''), hubTimeWords('soon'), hubTimeWords('25:00')], ['', 'soon', '25:00']);
      // a table on the map has the room for a few letters: booked for "6:30"
      expect([hubTimeWords('18:30', brief: true), hubTimeWords('soon', brief: true)], ['6:30', 'soon']);
      expect(to24(() => hubTimeWords('18:30', brief: true)), '18:30');
    });
  });

  group('a day', () {
    final saturday = DateTime(2026, 11, 21);

    test('is the month and its number, with its weekday where that helps and its year when it is another', () {
      expect([monthDay(saturday), weekdayDay(saturday), monthYear(saturday)], ['Nov 21', 'Sat, Nov 21', 'Nov 2026']);
      expect([monthDay(saturday, now: now), weekdayDay(saturday, now: now)], ['Nov 21', 'Sat, Nov 21']);
      final before = DateTime(2025, 11, 3);
      expect([monthDay(before, now: now), weekdayDay(before, now: now)], ['Nov 3, 2025', 'Mon, Nov 3, 2025']);
    });

    test('and is written that way wherever the app names one', () {
      expect([
        dayName(saturday), // an order for later, a booking, a run
        dayAhead(saturday, now),
        bookDayWords('2026-11-21', '2026-11-16'),
        runsDayWords('2026-11-21', '2026-11-16'),
        dayWords(saturday, now), // a note, the log, a text
        saveDayWords(saturday, now), // a price change
        startDayShort(saturday, now), // prices for later
        dateWords(saturday), // a date that earns more
      ], everyElement('Sat, Nov 21'));
      expect([contestDay(saturday, now), dayGone(saturday, now)], everyElement('Nov 21'));
      // a day gone by: when a key was set, a price changed, a guest last came
      expect(
        [
          for (final day in [DateTime(2026, 11, 16, 0, 5), DateTime(2026, 11, 15, 23, 55), DateTime(2025, 12, 31)])
            dayGone(day, now),
        ],
        ['today', 'yesterday', 'Dec 31, 2025'],
      );
    });

    test('a day gone by has its "on" after a name', () {
      final days = [now, DateTime(2026, 11, 15), DateTime(2026, 11, 3), DateTime(2025, 11, 3)];
      expect([for (final day in days) onDayGone(day, now)], ['today', 'yesterday', 'on Nov 3', 'on Nov 3, 2025']);
      // Until 2026-12-29 the list of screens read "Enrolled by Mike Nov 20"
      EnrolledScreen screen(int by) => EnrolledScreen(
        screenId: 's1',
        name: 'ipad1',
        enrolledBy: 'Mike',
        enrolledMs: by,
        revokedMs: by,
        revokedBy: 'Holly',
      );
      expect(screen(at(9, 0, 3)).line(now), 'Key taken back by Holly on Nov 3 · Enrolled by Mike on Nov 3');
      expect(screen(at(9, 0, 15)).line(now), 'Key taken back by Holly yesterday · Enrolled by Mike yesterday');
    });

    test('a day beside today is named, and a time after a date has a comma before it', () {
      expect(
        [whenFor(at(18, 5), now), whenFor(at(12, 0, 17), now), whenFor(at(12, 0, 21), now)],
        ['6:05 PM', 'tomorrow 12:00 PM', 'Sat, Nov 21, 12:00 PM'],
      );
      expect([whenShort(at(18, 5), now), whenShort(at(18, 5, 21), now)], ['6:05 PM', 'Sat 6:05 PM']);
      expect(
        [whenWords(at(16, 5), now), whenWords(at(22, 10, 15), now), whenWords(at(16, 5, 14), now)],
        ['today 4:05 PM', 'yesterday 10:10 PM', 'Sat, Nov 14, 4:05 PM'],
      );
      expect(
        [whenGone(at(16, 5), now), whenGone(at(22, 10, 15), now), whenGone(at(19, 42, 3), now)],
        ['4:05 PM', 'yesterday 10:10 PM', 'Nov 3, 7:42 PM'],
      );
      expect([capital(whenGone(at(22, 10, 15), now)), capital('')], ['Yesterday 10:10 PM', '']);
      expect(deviceClockWords(DateTime(2026, 12, 24, 18, 53)), 'Dec 24, 2026, 6:53 PM');
    });

    test('how far a day is from today is counted by the calendar, not by hours', () {
      expect(
        [
          daysAfter(DateTime(2026, 11, 16, 1), now),
          daysAfter(DateTime(2026, 11, 15, 23, 59), now),
          daysAfter(DateTime(2026, 11, 17), now),
        ],
        [0, -1, 1],
      );
      // The clocks go forward in the night of March 14, 2027, a day of 23 hours: on the Monday after it Sunday was
      // "today" to six of these words, and Saturday "yesterday" (seen where the clock is the restaurant's:
      // TZ=America/New_York flutter test test/clock_words_test.dart).
      final monday = DateTime(2027, 3, 15, 12);
      final sunday = DateTime(2027, 3, 14, 12), before = DateTime(2027, 3, 13, 12);
      expect(daysAfter(sunday, monday), -1);
      expect([
        dayWords(sunday, monday),
        dayGone(sunday, monday),
        saveDayWords(sunday, monday).toLowerCase(),
        bookDayWords('2027-03-14', '2027-03-15').toLowerCase(),
      ], everyElement('yesterday'));
      expect(dayWords(before, monday), 'Sat, Mar 13');
    });
  });

  group('a length of time', () {
    test('is in minutes up to an hour, and in hours and minutes past it', () {
      expect(
        [
          for (final minutes in [0, 8, 59, 60, 65, 130, 26 * 60]) lengthWords(minutes),
        ],
        ['0 min', '8 min', '59 min', '1 h', '1 h 5 min', '2 h 10 min', '26 h'],
      );
      expect(lengthWords(-5), '0 min'); // a clock that ran ahead says no nonsense
    });

    // Until 2026-12-29 a wait of 65 minutes was "1 h 05", an hour on a check that a dish was taken off "1 h 0 min", a
    // time button of a to-go order "1 hr" and one for an hour and a half "1 hr 30".
    test('and is written that way wherever the app names one', () {
      const minutes = 65;
      const long = minutes * Duration.millisecondsPerMinute;
      final hourAgo = now.subtract(const Duration(minutes: minutes));
      RunBag bag(String outcome) => RunBag(orderId: 'd1', leftMs: 0, outcome: outcome, minutes: minutes);
      WaitSuggestion wait({int about = minutes, bool byLongest = false}) => WaitSuggestion(
        from: 3,
        to: 4,
        minutes: minutes,
        aboutMinutes: about,
        ahead: 1,
        eachMinutes: minutes,
        longestMinutes: byLongest ? minutes : null,
        byLongest: byLongest,
        seated: 6,
      );
      TakenOffRow off(int ms) =>
          TakenOffRow(orderId: 'o1', item: 'Hot tea', qty: 1, amount: '2.50', atMs: 0, onCheckMs: ms);
      const hold = TableHold(
        id: 'b1',
        name: 'Chen',
        size: 4,
        atMs: long,
        heldMs: 0,
        soonMs: 0,
        lateMs: long,
        untilMs: long,
      );
      expect(
        [
          wait().words, // the wait a party is told
          wait().why(),
          wait(byLongest: true).why(),
          outFor(hourAgo.millisecondsSinceEpoch, now), // a delivery on the road
          bag('delivered').words,
          hoursMinutes(long), // a shift
          tookWords(long), // a ticket in the kitchen
          tookChange(2 * long, long).words,
          sinceWords(long, 0), // a check nobody closed
          off(long).onCheck, // a dish taken off a check
          holdWhenWords(hold, 0),
          agoWords(hourAgo, now),
        ],
        [
          '1 h 5 min',
          '1 party of 3 to 4 is ahead, at about 1 h 5 min a party tonight.',
          'A party of 3 to 4 ahead has waited 1 h 5 min already.',
          '1 h 5 min',
          'delivered · 1 h 5 min',
          '1 h 5 min',
          '1 h 5 min',
          '1 h 5 min slower',
          '1 h 5 min',
          '1 h 5 min on the check',
          'in 1 h 5 min',
          '1 h ago',
        ],
      );
      // a whole number of hours has no minutes
      expect(
        [wait(about: 120).words, off(2 * 3600000).onCheck, sentWords(at(18), nowMs: at(20))],
        ['1 h 5 min or more (about 2 h)', '2 h on the check', 'sent 6:00 PM, 2 h ago'],
      );
    });

    test('how long ago something was is said in one length of it, and from a day on by its day', () {
      expect(
        [
          for (final ago in const [
            Duration(seconds: 50),
            Duration(minutes: 4, seconds: 50),
            Duration(minutes: 59),
            Duration(hours: 3, minutes: 12),
            Duration(hours: 23, minutes: 59),
            Duration(hours: 24),
            Duration(days: 13),
            Duration(days: 400),
          ])
            agoWords(now.subtract(ago), now),
        ],
        ['just now', '4 min ago', '59 min ago', '3 h ago', '23 h ago', 'yesterday', 'Nov 3', 'Oct 12, 2025'],
      );
      expect(agoWords(now.add(const Duration(minutes: 2)), now), 'just now'); // a hub whose clock runs ahead
    });
  });

  group('no other file writes one of its own', () {
    Iterable<(String, String)> code() sync* {
      for (final entry in Directory('lib').listSync(recursive: true)) {
        if (entry is File && entry.path.endsWith('.dart')) {
          yield (entry.path.replaceAll(r'\', '/'), entry.readAsStringSync());
        }
      }
    }

    test('a time of day', () {
      // the toolkit's way asks the screen; the other joins an hour and a minute by hand
      final own = RegExp(
        r'formatTimeOfDay\(|TimeOfDay[^;\n]*\.format\(|time!?\.format\(|\.hour\)?\}:|two\(\w+\.hour\)',
      );
      expect([
        for (final (path, words) in code())
          if (path != 'lib/clock.dart' && own.hasMatch(words)) path,
      ], isEmpty);
    });

    test('a length of time in hours', () {
      final own = RegExp(r'(\$\w+ |\} ?)(h|hrs?)\b');
      expect([
        for (final (path, words) in code())
          if (path != 'lib/clock.dart')
            for (final line in words.split('\n'))
              if (own.hasMatch(line)) '$path: ${line.trim()}',
      ], isEmpty);
    });

    test("a booking's as the hub sends it", () {
      // "18:30" is what the hub is told and what it answers: a screen shows `clock`, never `time`
      expect(
        [
          for (final (path, words) in code())
            if (path.startsWith('lib/screens/'))
              for (final line in words.split('\n'))
                if (!line.contains('this.time') && RegExp(r'\w[?!]?\.time\b').hasMatch(line)) '$path: ${line.trim()}',
        ],
        [
          // which time is picked, and which tables another party holds near it
          'lib/screens/booking_dialog.dart: late String? _time = widget.booking?.time;',
          'lib/screens/booking_dialog.dart: '
              'if (((serviceMinute(other.time) ?? at) - at).abs() < widget.book.holdMinutes) other.table: other,',
        ],
      );
    });

    test('the names of the months and of the days, short', () {
      expect(
        [
          for (final (path, words) in code())
            if (words.contains("'Jan', 'Feb'") || words.contains("'Mon', 'Tue'")) path,
        ]..sort(),
        [
          'lib/api/transport.dart', // reads the date of an answer of the hub's
          'lib/clock.dart',
          'lib/points.dart', // the buttons of the days that earn more
        ],
      );
    });
  });
}
