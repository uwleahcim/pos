import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/price_changes.dart';
import 'package:pos_app/prices_ahead.dart';
import 'package:pos_app/screens/price_changes_screen.dart';
import 'package:pos_app/screens/prices_ahead_last.dart';
import 'package:pos_app/screens/prices_ahead_screen.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'price_changes_test.dart' show saved, size;
import 'prices_ahead_change_test.dart' show nextWeek, press, pressOver;
import 'prices_ahead_test.dart'
    show counts, enabled, key, keptTimes, now, pickDay, pressKeep, pumpAhead, rows, said, theme, typed, waits;
import 'prices_page_test.dart' as prices show open;
import 'prices_waiting_test.dart' as page show pumpPage, waitsOf;

/// Prices that end by themselves (docs/prices-ahead.md): new prices are kept with a last day beside the day
/// they start, and after it the prices from before come back. The hub keeps the last day and, as such prices
/// start, the set that brings the prices from before back (`backend/tests/menu/test_prices_ahead_last_day.py`);
/// these tests are about the app: what it reads of the hub's list, the button of the last day in the box of
/// the new prices and under a set that waits, what the hub is asked for, what the list, the line beside a
/// price box and the log of saves say of a stretch of days and of the prices that come back, what is said of
/// a hub from before a last day, and that nothing on the screen moves by itself.

/// The prices of New Year's Eve, kept for two days: Thursday the 31st, and Friday the 1st its [last] day.
Map<String, dynamic> eve({String? last = '2027-01-01'}) => {
  ...waits(
    7,
    '2026-12-31',
    sizes: [
      {'id': 'WINGS:6pc', ...size('Appetizers', 'Chicken Wings', '6 pieces', '9.95', '12.95')},
      {'id': 'GTC:quart', ...size("Chef's Specials", "General Tso's Chicken", 'Quart', '24.95', '29.95')},
    ],
  ),
  'last': last,
  'back_from': null,
};

/// What the hub keeps by itself as those start: the prices from before, to come back on Saturday the 2nd.
Map<String, dynamic> eveBack() => {
  ...waits(
    8,
    '2027-01-02',
    sizes: [
      {'id': 'WINGS:6pc', ...size('Appetizers', 'Chicken Wings', '6 pieces', '12.95', '9.95')},
      {'id': 'GTC:quart', ...size("Chef's Specials", "General Tso's Chicken", 'Quart', '29.95', '24.95')},
    ],
  ),
  'last': null,
  'back_from': '2026-12-31',
};

const eveLast = 'Last day Friday, January 1, 2027: after it the prices from before come back';

/// What the button of the last day says, in the box of the new prices or ([id]) under a set that waits.
String lastSays(WidgetTester tester, [int? id]) {
  final name = id == null ? 'prices-ahead-last' : 'prices-ahead-last:$id';
  return tester.widget<Text>(find.descendant(of: key(name), matching: find.bySubtype<Text>())).data!;
}

/// Presses the button of the last day in the box of the new prices.
Future<void> pressLast(WidgetTester tester) async {
  await tester.ensureVisible(key('prices-ahead-last'));
  await tester.pump(); // (where the list had to move for it, the button is where it is drawn now)
  await tester.tap(key('prices-ahead-last'));
  await tester.pumpAndSettle();
}

/// Picks the day with the number [day] of the month the calendar that is up shows.
Future<void> pickOn(WidgetTester tester, int day) async {
  await tester.tap(find.text('$day'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

DatePickerDialog calendar(WidgetTester tester) => tester.widget<DatePickerDialog>(find.byType(DatePickerDialog));

/// The new prices with the 15th picked to start on and the 20th as their last day.
Future<Terminal> pumpStretch(
  WidgetTester tester, {
  Size size = const Size(800, 1000),
  double scale = 1,
  void Function(Hub hub)? hub,
  List<Map<String, dynamic>> waiting = const [],
}) async {
  final t = await pumpAhead(tester, waiting: waiting, fresh: typed, size: size, scale: scale, hub: hub);
  await pickDay(tester, 15);
  await pressLast(tester);
  await pickOn(tester, 20);
  return t;
}

void main() {
  group('what the hub lists of a last day, read', () {
    test('prices kept for days have their last day, and the set that ends them the day those began', () {
      final [stretch, back] = PricesAhead.fromJson({
        'waiting': [eve(), eveBack()],
      }).waiting;
      expect(
        (stretch.day, stretch.last, stretch.backFrom, stretch.comesBack),
        (DateTime(2026, 12, 31), DateTime(2027, 1, 1), null, false),
      );
      expect(
        (back.day, back.last, back.backFrom, back.comesBack),
        (DateTime(2027, 1, 2), null, DateTime(2026, 12, 31), true),
      );
      expect((stretch.count, back.count, back.up, back.down), (2, 2, 0, 2));
    });

    test('a set whose prices stay, a hub from before a last day, and what is no day: none', () {
      for (final json in [
        nextWeek(),
        {...nextWeek(), 'last': null, 'back_from': null},
        {...nextWeek(), 'last': '2027-13-01', 'back_from': 'soon'},
        {...nextWeek(), 'last': 20270101, 'back_from': true},
      ]) {
        final set = PricesAheadSet.fromJson(json);
        expect((set.last, set.backFrom, set.comesBack), (null, null, false), reason: '$json');
        expect(set.day, DateTime(2026, 12, 18));
      }
    });

    test('the day after a last day, over the end of a month, of a year, and where the clocks change', () {
      expect(dayAfter(DateTime(2027, 1, 1)), DateTime(2027, 1, 2));
      expect(dayAfter(DateTime(2026, 12, 31)), DateTime(2027, 1, 1));
      expect(dayAfter(DateTime(2027, 2, 28)), DateTime(2027, 3, 1));
      expect(dayAfter(DateTime(2028, 2, 28)), DateTime(2028, 2, 29));
      expect(dayAfter(DateTime(2027, 3, 13)), DateTime(2027, 3, 14));
      expect(dayAfter(DateTime(2027, 3, 14)), DateTime(2027, 3, 15));
      expect(dayAfter(DateTime(2027, 11, 6)), DateTime(2027, 11, 7));
      expect(dayAfter(DateTime(2027, 11, 7)), DateTime(2027, 11, 8));
      // (a time of day is not carried over: it is a day)
      expect(dayAfter(DateTime(2027, 1, 1, 23, 59)), DateTime(2027, 1, 2));
    });

    test('what the hub is told in place of a day, to drop a last day', () => expect(noLastDay, 'none'));

    test('a price that waits has the last day of its set, and one that comes back says so', () {
      final stretch = waitingByName(
        PricesAhead.fromJson({
          'waiting': [eve()],
        }),
      ).sizes['WINGS:6pc']!;
      expect(
        (stretch.price, stretch.day, stretch.last, stretch.back),
        ('12.95', DateTime(2026, 12, 31), DateTime(2027, 1, 1), false),
      );
      final back = waitingByName(
        PricesAhead.fromJson({
          'waiting': [eveBack()],
        }),
      ).sizes['GTC:quart']!;
      expect((back.price, back.day, back.last, back.back), ('24.95', DateTime(2027, 1, 2), null, true));
      // the two never wait for one size at once at a real hub; if a list says both, the soonest is said
      final both = waitingByName(
        PricesAhead.fromJson({
          'waiting': [eve(), eveBack()],
        }),
      ).sizes['WINGS:6pc']!;
      expect((both.price, both.back), ('12.95', false));
      final plain = waitingByName(
        PricesAhead.fromJson({
          'waiting': [nextWeek()],
        }),
      ).sizes['TSINGTAO:regular']!;
      expect((plain.last, plain.back), (null, false));
    });

    test('what the line beside a price box says of each', () {
      expect(waitsWords(WaitingFor('10.95', DateTime(2027, 1, 1)), now()), r'$10.95 waits for Fri, Jan 1, 2027');
      expect(
        waitsWords(WaitingFor('12.95', DateTime(2026, 12, 31), last: DateTime(2027, 1, 1)), now()),
        r'$12.95 waits for Thu, Dec 31, until Fri, Jan 1, 2027',
      );
      expect(
        waitsWords(WaitingFor('12.95', DateTime(2026, 12, 15), last: DateTime(2026, 12, 15)), now()),
        r'$12.95 waits for Tue, Dec 15, until Tue, Dec 15',
        reason: 'one day only',
      );
      expect(
        waitsWords(WaitingFor('9.95', DateTime(2027, 1, 2), back: true), now()),
        r'$9.95 comes back Sat, Jan 2, 2027',
      );
      // (a last day is not said of a price that comes back: it has none of its own)
      expect(
        waitsWords(WaitingFor('9.95', DateTime(2026, 12, 21), last: DateTime(2026, 12, 25), back: true), now()),
        r'$9.95 comes back Mon, Dec 21',
      );
      // where the hub's word for the day reads as no day
      expect(
        waitsWords(WaitingFor('12.95', null, last: DateTime(2026, 12, 20)), now()),
        r'$12.95 waits for its day, until Sun, Dec 20',
      );
      expect(waitsWords(const WaitingFor('9.95', null, back: true), now()), r'$9.95 comes back on its day');
    });

    test('what the screen says of a last day', () {
      expect(pricesAheadNoLast, 'No last day');
      expect(pricesAheadLastTitle, 'Last day of these prices');
      expect(lastDayButtonWords(DateTime(2026, 12, 20), now()), 'Until Sun, Dec 20');
      expect(lastDayButtonWords(DateTime(2027, 1, 1), now()), 'Until Fri, Jan 1, 2027');
      expect(lastDayWords(DateTime(2027, 1, 1), now()), eveLast);
      expect(
        lastDayWords(DateTime(2026, 12, 20), now()),
        'Last day Sunday, December 20: after it the prices from before come back',
      );
      expect(endsWords(DateTime(2026, 12, 31), now()), 'They end the prices that started Thursday, December 31');
      expect(
        lastDayIsWords(DateTime(2026, 12, 31), now()),
        'Thursday, December 31. The prices from before come back Friday, January 1, 2027, as that day\'s service '
        'begins.',
      );
      expect(
        lastDaySetSaid(DateTime(2027, 1, 1), now()),
        'The last day of these prices is now Friday, January 1, 2027: the prices from before come back Saturday, '
        'January 2, 2027.',
      );
      expect(lastDayDroppedSaid, 'These prices have no last day now: they stay until you change them.');
      expect(comesBackDaySaid('Monday, January 4, 2027'), 'These prices now come back Monday, January 4, 2027.');
    });

    test('what is said once prices are kept with a last day, of one price and of several', () {
      expect(
        keptUntilSaid(3, 'Thursday, December 31', 'Friday, January 1, 2027'),
        '3 new prices wait for Thursday, December 31. Their last day is Friday, January 1, 2027: after it the '
        'prices from before come back.',
      );
      expect(
        keptUntilSaid(1, 'Thursday, December 31', 'Thursday, December 31'),
        '1 new price waits for Thursday, December 31. Its last day is Thursday, December 31: after it the price '
        'from before comes back.',
      );
      expect(
        keptNoLastSaid(3, 'Thursday, December 31'),
        '3 new prices wait for Thursday, December 31, with no last day: this hub cannot end prices by itself '
        'yet, so they stay until you change them. Update the hub, then give them a last day here.',
      );
      expect(keptNoLastSaid(1, 'Thursday, December 31'), startsWith('1 new price waits for Thursday, December 31, '));
    });

    test('a save that put prices back reads the day the prices it ended had started', () {
      final back = PriceSave.fromJson({
        ...saved(22, '2027-01-02T04:00:10'),
        'ahead': '2026-12-11T19:00:00',
        'ahead_back_from': '2026-12-31',
      });
      expect(back.aheadBackFrom, DateTime(2026, 12, 31));
      expect(
        savedByWords(back, DateTime(2027, 1, 2, 9)),
        'Back after the prices that started on Dec 31, 2026: kept by Mike on Dec 11, 2026',
      );
      // the days of a weekend special, looked at the day after: both in this year, and one of them yesterday
      final weekend = PriceSave.fromJson({
        ...saved(23, '2026-12-21T04:00:10'),
        'ahead': '2026-12-11T19:00:00',
        'ahead_changed': '2026-12-19T12:00:00',
        'ahead_changed_by': 'Holly',
        'ahead_back_from': '2026-12-19',
      });
      expect(
        savedByWords(weekend, DateTime(2026, 12, 21, 9)),
        'Back after the prices that started on Dec 19: kept by Mike on Dec 11, changed by Holly on Dec 19',
      );
      expect(
        savedByWords(weekend, DateTime(2026, 12, 20, 9)),
        'Back after the prices that started yesterday: kept by Mike on Dec 11, changed by Holly yesterday',
      );
      // the start of the stretch itself, a start of prices that stay, and a hub from before: as they were
      for (final json in [
        {...saved(21, '2026-12-31T04:00:10'), 'ahead': '2026-12-11T19:00:00', 'ahead_back_from': null},
        {...saved(21, '2026-12-31T04:00:10'), 'ahead': '2026-12-11T19:00:00'},
        {...saved(21, '2026-12-31T04:00:10'), 'ahead': '2026-12-11T19:00:00', 'ahead_back_from': 'soon'},
      ]) {
        final start = PriceSave.fromJson(json);
        expect(start.aheadBackFrom, isNull);
        expect(savedByWords(start, DateTime(2027, 1, 2, 9)), 'Kept for this day by Mike on Dec 11, 2026');
      }
      // a save somebody pressed Save for was no start: it is nobody's prices coming back, whatever a hub says
      final pressed = PriceSave.fromJson({...saved(17, '2026-12-08T09:05:00'), 'ahead_back_from': '2026-12-01'});
      expect(savedByWords(pressed, now()), 'Saved by Mike');
    });
  });

  group('the last day of new prices', () {
    testWidgets('says "No last day", and is off until the day they start is picked', (tester) async {
      await pumpAhead(tester, fresh: typed);
      expect(lastSays(tester), 'No last day');
      expect(enabled(tester, 'prices-ahead-last'), isFalse);
      expect(
        find.descendant(of: key('prices-ahead-last'), matching: find.byIcon(Icons.event_repeat_outlined)),
        findsOneWidget,
      );
      await pickDay(tester, 15);
      expect(enabled(tester, 'prices-ahead-last'), isTrue);
      expect(lastSays(tester), 'No last day');
      expect(
        said(tester, 'prices-ahead-fresh-how'),
        contains('For a few days only, like a holiday, pick a last day too.'),
      );
      expect(said(tester, 'prices-ahead-note'), contains('Kept with a last day, they end by themselves'));
    });

    testWidgets('with no new price in the boxes it is off, like the day', (tester) async {
      await pumpAhead(tester);
      expect(lastSays(tester), 'No last day');
      expect(enabled(tester, 'prices-ahead-last'), isFalse);
      expect(enabled(tester, 'prices-ahead-day'), isFalse);
    });

    testWidgets('pressed, the calendar runs from the day they start to a year from now', (tester) async {
      await pumpAhead(tester, fresh: typed);
      await pickDay(tester, 15);
      await pressLast(tester);
      expect(find.text('Last day of these prices'), findsOneWidget);
      final picker = calendar(tester);
      expect(
        (picker.initialDate, picker.firstDate, picker.lastDate, picker.currentDate),
        (DateTime(2026, 12, 15), DateTime(2026, 12, 15), DateTime(2027, 12, 11), DateTime(2026, 12, 11)),
      );
      // a way out of the calendar picks nothing
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(lastSays(tester), 'No last day');
      await pressLast(tester);
      await pickOn(tester, 20);
      expect(lastSays(tester), 'Until Sun, Dec 20');
      expect(find.descendant(of: key('prices-ahead-day'), matching: find.text('Tue, Dec 15')), findsOneWidget);
      expect(enabled(tester, 'prices-ahead-keep'), isTrue);
    });

    testWidgets('kept, the last day goes to the hub with the first, and the set says it', (tester) async {
      final t = await pumpStretch(tester);
      final where = [
        for (final name in ['prices-ahead-waiting', 'prices-ahead-box', 'prices-ahead-day', 'prices-ahead-last'])
          tester.getRect(key(name)),
        tester.getRect(key('prices-ahead-keep')),
      ];
      await pressKeep(tester);
      expect(t.hub.pricesKept, [
        {
          'day': '2026-12-15',
          'last': '2026-12-20',
          'prices': [
            {'kind': 'size', 'id': 'GTC:quart', 'price': '27.45'},
            {'kind': 'size', 'id': 'WINGS:6pc', 'price': '10.95'},
            {'kind': 'option', 'id': 'rice:brown', 'price': '1.50'},
          ],
          'revision': 7,
        },
      ]);
      expect(
        find.text(
          '3 new prices wait for Tuesday, December 15. Their last day is Sunday, December 20: after it the prices '
          'from before come back.',
        ),
        findsOneWidget,
      );
      expect(key('prices-ahead-refused'), findsNothing);
      expect(said(tester, 'prices-ahead-set-when:101'), 'Starts Tuesday, December 15');
      expect(
        said(tester, 'prices-ahead-set-ends:101'),
        'Last day Sunday, December 20: after it the prices from before come back',
      );
      expect(keptTimes, 1);
      expect(counts, [0, 1]);
      // nothing is left to keep: the two days are as they were before any was picked, where they stood
      expect(lastSays(tester), 'No last day');
      expect(enabled(tester, 'prices-ahead-last'), isFalse);
      expect(find.descendant(of: key('prices-ahead-day'), matching: find.text('Pick the day')), findsOneWidget);
      expect([
        for (final name in ['prices-ahead-waiting', 'prices-ahead-box', 'prices-ahead-day', 'prices-ahead-last'])
          tester.getRect(key(name)),
        tester.getRect(key('prices-ahead-keep')),
      ], where);
    });

    testWidgets('kept without one, the hub is told of none, and the set has no line for it', (tester) async {
      final t = await pumpAhead(tester, fresh: typed);
      await pickDay(tester, 15);
      await pressKeep(tester);
      expect(t.hub.pricesKept.single.containsKey('last'), isFalse);
      expect(
        find.text('3 new prices wait for Tuesday, December 15. Until then everything rings as it does now.'),
        findsOneWidget,
      );
      expect(key('prices-ahead-set-ends:101'), findsNothing);
      expect(key('prices-ahead-refused'), findsNothing);
    });

    testWidgets('the day they start can be the last: prices for one day', (tester) async {
      final t = await pumpAhead(tester, fresh: typed);
      await pickDay(tester, 15);
      await pressLast(tester);
      await tester.tap(find.text('OK')); // (the calendar opens on the day they start)
      await tester.pumpAndSettle();
      expect(lastSays(tester), 'Until Tue, Dec 15');
      await pressKeep(tester);
      expect((t.hub.pricesKept.single['day'], t.hub.pricesKept.single['last']), ('2026-12-15', '2026-12-15'));
      expect(
        said(tester, 'prices-ahead-set-ends:101'),
        'Last day Tuesday, December 15: after it the prices from before come back',
      );
    });

    testWidgets('with one picked, the button asks: none, another, or as it is', (tester) async {
      await pumpStretch(tester);
      await pressLast(tester);
      expect(key('prices-ahead-last-ask'), findsOneWidget);
      expect(find.byType(DatePickerDialog), findsNothing);
      expect(
        said(tester, 'prices-ahead-last-says'),
        'Sunday, December 20. The prices from before come back Monday, December 21, as that day\'s service begins.',
      );
      // Cancel, and a tap beside the box, leave it
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(lastSays(tester), 'Until Sun, Dec 20');
      await pressLast(tester);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(key('prices-ahead-last-ask'), findsNothing);
      expect(lastSays(tester), 'Until Sun, Dec 20');
      // another day: the calendar opens on the one there is
      await pressLast(tester);
      await pressOver(tester, 'prices-ahead-last-another');
      expect(
        (calendar(tester).initialDate, calendar(tester).firstDate),
        (DateTime(2026, 12, 20), DateTime(2026, 12, 15)),
      );
      await pickOn(tester, 24);
      expect(lastSays(tester), 'Until Thu, Dec 24');
      // and left there, the day stays
      await pressLast(tester);
      await pressOver(tester, 'prices-ahead-last-another');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(lastSays(tester), 'Until Thu, Dec 24');
      // none: the prices stay
      await pressLast(tester);
      await pressOver(tester, 'prices-ahead-last-none');
      expect(find.byType(DatePickerDialog), findsNothing);
      expect(lastSays(tester), 'No last day');
      expect(enabled(tester, 'prices-ahead-last'), isTrue);
    });

    testWidgets('dropped again, nothing of it is kept', (tester) async {
      final t = await pumpStretch(tester);
      await pressLast(tester);
      await pressOver(tester, 'prices-ahead-last-none');
      await pressKeep(tester);
      expect(t.hub.pricesKept.single.containsKey('last'), isFalse);
      expect(key('prices-ahead-set-ends:101'), findsNothing);
    });

    testWidgets('with one picked, the day they start is picked up to it', (tester) async {
      await pumpStretch(tester);
      await tester.tap(key('prices-ahead-day'));
      await tester.pumpAndSettle();
      expect(
        (calendar(tester).firstDate, calendar(tester).initialDate, calendar(tester).lastDate),
        (DateTime(2026, 12, 12), DateTime(2026, 12, 15), DateTime(2026, 12, 20)),
      );
      await pickOn(tester, 20);
      expect(find.descendant(of: key('prices-ahead-day'), matching: find.text('Sun, Dec 20')), findsOneWidget);
      expect(lastSays(tester), 'Until Sun, Dec 20');
    });

    for (final (size, scale) in const [(Size(800, 1000), 1.0), (Size(360, 740), 1.0), (Size(360, 740), 1.3)]) {
      testWidgets('picking one moves nothing on a screen of ${size.width.toInt()} at type $scale', (tester) async {
        await pumpAhead(tester, waiting: [eve()], fresh: typed, size: size, scale: scale);
        const names = [
          'prices-ahead-box',
          'prices-ahead-fresh-how',
          'prices-ahead-day',
          'prices-ahead-last',
          'prices-ahead-keep',
        ];
        // (as it stands with the button of the last day brought on to the screen)
        Future<List<Rect>> where() async {
          await tester.ensureVisible(key('prices-ahead-last'));
          await tester.pump();
          return [for (final name in names) tester.getRect(key(name))];
        }

        final before = await where();
        await pickDay(tester, 15);
        expect(await where(), before);
        await pressLast(tester);
        await pickOn(tester, 20);
        expect(await where(), before);
        // the longest a day can say, of another year
        await pressLast(tester);
        await pressOver(tester, 'prices-ahead-last-another');
        await tester.tap(find.byTooltip('Next month'));
        await tester.pumpAndSettle();
        await pickOn(tester, 27);
        expect(lastSays(tester), 'Until Wed, Jan 27, 2027');
        expect(await where(), before);
        await pressLast(tester);
        await pressOver(tester, 'prices-ahead-last-none');
        expect(await where(), before);
        expect(tester.takeException(), isNull);
        for (final rect in before) {
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(size.width));
        }
      });
    }

    testWidgets('while the hub is asked to keep them, neither day can be pressed', (tester) async {
      final held = Completer<void>();
      final t = await pumpStretch(tester, hub: (hub) => hub.pricesKeptHeld = held);
      final before = [
        for (final name in ['prices-ahead-day', 'prices-ahead-last']) tester.getRect(key(name)),
      ];
      await tester.ensureVisible(key('prices-ahead-keep'));
      await tester.tap(key('prices-ahead-keep'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(enabled(tester, 'prices-ahead-last'), isFalse);
      expect(enabled(tester, 'prices-ahead-day'), isFalse);
      expect(lastSays(tester), 'Until Sun, Dec 20');
      expect([
        for (final name in ['prices-ahead-day', 'prices-ahead-last']) tester.getRect(key(name)),
      ], before);
      t.hub.pricesKeptHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(t.hub.pricesKept.single['last'], '2026-12-20');
    });

    testWidgets('what the hub refuses of a last day is said in its words, and both days stay picked', (tester) async {
      const words = 'Pick a last day within a year from now.';
      final t = await pumpStretch(
        tester,
        hub: (hub) => hub.refusePricesKept = (422, {'error': 'bad_day', 'message': words}),
      );
      await pressKeep(tester);
      expect(find.text('Not kept'), findsOneWidget);
      expect(said(tester, 'prices-ahead-refused-words'), words);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(lastSays(tester), 'Until Sun, Dec 20');
      expect(find.descendant(of: key('prices-ahead-day'), matching: find.text('Tue, Dec 15')), findsOneWidget);
      expect(said(tester, 'prices-ahead-fresh'), 'New price for 2 sizes and 1 option');
      expect(t.hub.pricesKept, isEmpty);
      expect(keptTimes, 0);
    });

    testWidgets('a hub from before a last day keeps them without one, and a box says so', (tester) async {
      final t = await pumpStretch(tester, hub: (hub) => hub.pricesNoLast = true);
      await pressKeep(tester);
      expect(t.hub.pricesKept.single['last'], '2026-12-20', reason: 'it was asked for');
      expect(key('prices-ahead-refused'), findsOneWidget);
      expect(find.text('No last day was kept'), findsOneWidget);
      expect(
        said(tester, 'prices-ahead-refused-words'),
        '3 new prices wait for Tuesday, December 15, with no last day: this hub cannot end prices by itself yet, '
        'so they stay until you change them. Update the hub, then give them a last day here.',
      );
      expect(find.textContaining('Their last day is'), findsNothing);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      // they are kept all the same, as the hub lists them
      expect(said(tester, 'prices-ahead-set-when:101'), 'Starts Tuesday, December 15');
      expect(key('prices-ahead-set-ends:101'), findsNothing);
      expect(keptTimes, 1);
    });
  });

  group('prices for a stretch of days, in the list', () {
    testWidgets('say their last day under the day they start', (tester) async {
      await pumpAhead(tester, waiting: [eve(), eveBack()]);
      expect(said(tester, 'prices-ahead-set-when:7'), 'Starts Thursday, December 31');
      expect(said(tester, 'prices-ahead-set-ends:7'), eveLast);
      expect(said(tester, 'prices-ahead-set-says:7'), 'Kept today by Mike · 2 prices go up');
      // in the order they are read: the day, the last day, who kept them
      final when = tester.getRect(key('prices-ahead-set-when:7')),
          ends = tester.getRect(key('prices-ahead-set-ends:7'));
      final says = tester.getRect(key('prices-ahead-set-says:7'));
      expect(ends.top, greaterThanOrEqualTo(when.bottom));
      expect(says.top, greaterThanOrEqualTo(ends.bottom));
      expect((ends.left, says.left), (when.left, when.left));
    });

    testWidgets('the prices that come back are headed for what they are, and say which prices they end', (
      tester,
    ) async {
      await pumpAhead(tester, waiting: [eve(), eveBack()]);
      expect(said(tester, 'prices-ahead-set-when:8'), 'Prices come back Saturday, January 2, 2027');
      expect(said(tester, 'prices-ahead-set-ends:8'), 'They end the prices that started Thursday, December 31');
      expect(said(tester, 'prices-ahead-set-says:8'), 'Kept today by Mike · 2 prices go down');
      await press(tester, 'prices-ahead-set-row:8');
      // (its prices stand under the screen: the list builds them as they come near)
      await tester.scrollUntilVisible(
        key('prices-ahead-line:8:3'),
        120,
        scrollable: find.descendant(of: key('prices-ahead-list'), matching: find.byType(Scrollable)).first,
      );
      expect(
        rows(tester),
        containsAllInOrder([
          ('Chicken Wings, 6 pieces', r'$12.95 to $9.95'),
          ("General Tso's Chicken, Quart", r'$29.95 to $24.95'),
        ]),
      );
    });

    testWidgets('a set whose prices stay has no such line, and is as tall as it was', (tester) async {
      await pumpAhead(tester, waiting: [nextWeek(), eve()]);
      expect(key('prices-ahead-set-ends:5'), findsNothing);
      expect(said(tester, 'prices-ahead-set-when:5'), 'Starts Friday, December 18');
      expect(tester.getSize(key('prices-ahead-set-row:5')).height, 56);
      expect(
        tester.getSize(key('prices-ahead-set-row:7')).height,
        greaterThan(56),
        reason: 'room for the line of the last day',
      );
    });

    testWidgets('"Last day" stands between "Change the day" and "Take back", and the prices that come back have none', (
      tester,
    ) async {
      await pumpAhead(tester, waiting: [eve(), eveBack()]);
      expect(lastSays(tester, 7), 'Last day');
      final move = tester.getRect(key('prices-ahead-move:7')), last = tester.getRect(key('prices-ahead-last:7'));
      final back = tester.getRect(key('prices-ahead-back:7'));
      bool after(Rect one, Rect other) =>
          other.top >= one.bottom || (other.center.dy == one.center.dy && other.left > one.right);
      expect(after(move, last), isTrue);
      expect(after(last, back), isTrue);
      await press(tester, 'prices-ahead-set-row:8');
      expect(key('prices-ahead-last:8'), findsNothing);
      for (final name in ['prices-ahead-print:8', 'prices-ahead-move:8', 'prices-ahead-back:8']) {
        expect(key(name), findsOneWidget);
      }
    });

    testWidgets('a set with no last day has the button too: one can be given while it waits', (tester) async {
      await pumpAhead(tester, waiting: [nextWeek()]);
      expect(lastSays(tester, 5), 'Last day');
      expect(enabled(tester, 'prices-ahead-last:5'), isTrue);
    });
  });

  group('the last day of a set that waits', () {
    testWidgets('given to a set with none: the calendar runs from its day, and the hub is asked', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek()]);
      await press(tester, 'prices-ahead-last:5');
      expect(key('prices-ahead-last-ask'), findsNothing, reason: 'there is none to ask about');
      expect(find.text('Last day of these prices'), findsOneWidget);
      expect(
        (calendar(tester).initialDate, calendar(tester).firstDate, calendar(tester).lastDate),
        (DateTime(2026, 12, 18), DateTime(2026, 12, 18), DateTime(2027, 12, 11)),
      );
      await pickOn(tester, 20);
      expect(t.hub.pricesChanged.single.$1, 5);
      expect(t.hub.pricesChanged.single.$2, {'last': '2026-12-20', 'prices': <Object>[]});
      expect(t.hub.pricesChangedAuths, ['Bearer tok-admin']);
      expect(
        said(tester, 'prices-ahead-set-ends:5'),
        'Last day Sunday, December 20: after it the prices from before come back',
      );
      expect(
        find.text(
          'The last day of these prices is now Sunday, December 20: the prices from before come back Monday, '
          'December 21.',
        ),
        findsOneWidget,
      );
      expect(
        said(tester, 'prices-ahead-set-says:5'),
        'Kept yesterday by Holly · Changed today by Holly · 1 price goes up',
      );
      expect(said(tester, 'prices-ahead-set-when:5'), 'Starts Friday, December 18', reason: 'its day stays');
      expect(rows(tester), [('Tsingtao', r'$6.50 to $7.00')], reason: 'its prices wait as they did');
      expect(counts, [1, 1]);
      expect(keptTimes, 0);
    });

    testWidgets('the calendar left, the hub is asked for nothing', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek()]);
      await press(tester, 'prices-ahead-last:5');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesChanged, isEmpty);
      expect(key('prices-ahead-said'), findsNothing);
      expect(key('prices-ahead-set-ends:5'), findsNothing);
    });

    testWidgets('what is said afterwards is the last day the hub kept, not the one picked', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek()]);
      t.hub.pricesLastAs = '2026-12-21';
      await press(tester, 'prices-ahead-last:5');
      await pickOn(tester, 20);
      expect(t.hub.pricesChanged.single.$2, {'last': '2026-12-20', 'prices': <Object>[]});
      expect(
        find.text(
          'The last day of these prices is now Monday, December 21: the prices from before come back Tuesday, '
          'December 22.',
        ),
        findsOneWidget,
      );
      expect(
        said(tester, 'prices-ahead-set-ends:5'),
        'Last day Monday, December 21: after it the prices from before come back',
      );
    });

    testWidgets('the line of a last day is set between the heading of its set and the small line', (tester) async {
      await pumpAhead(tester, waiting: [eve(), eveBack()]);
      for (final id in [7, 8]) {
        double size(String name) => tester.widget<Text>(key('$name:$id')).style!.fontSize!;
        expect(size('prices-ahead-set-ends'), lessThan(size('prices-ahead-set-when')));
        expect(size('prices-ahead-set-ends'), greaterThan(size('prices-ahead-set-says')));
      }
    });

    testWidgets('of a set that has one, a box says it and when the prices come back', (tester) async {
      final t = await pumpAhead(tester, waiting: [eve()]);
      await press(tester, 'prices-ahead-last:7');
      expect(key('prices-ahead-last-ask'), findsOneWidget);
      expect(find.byType(DatePickerDialog), findsNothing);
      expect(
        said(tester, 'prices-ahead-last-says'),
        'Friday, January 1, 2027. The prices from before come back Saturday, January 2, 2027, as that day\'s '
        'service begins.',
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesChanged, isEmpty);
      expect(said(tester, 'prices-ahead-set-ends:7'), eveLast);
    });

    testWidgets('"No last day" drops it: the hub is told none, and the prices stay', (tester) async {
      final t = await pumpAhead(tester, waiting: [eve()]);
      await press(tester, 'prices-ahead-last:7');
      await pressOver(tester, 'prices-ahead-last-none');
      expect(t.hub.pricesChanged.single.$1, 7);
      expect(t.hub.pricesChanged.single.$2, {'last': 'none', 'prices': <Object>[]});
      expect(find.byType(DatePickerDialog), findsNothing, reason: 'no day is asked for after that');
      expect(key('prices-ahead-set-ends:7'), findsNothing);
      expect(find.text('These prices have no last day now: they stay until you change them.'), findsOneWidget);
      expect(said(tester, 'prices-ahead-set-says:7'), 'Kept today by Mike · Changed today by Holly · 2 prices go up');
      expect(t.hub.pricesAhead!.single['last'], isNull);
    });

    testWidgets('"Another day" opens the calendar on the one it has, from the day the set starts', (tester) async {
      final t = await pumpAhead(tester, waiting: [eve()]);
      await press(tester, 'prices-ahead-last:7');
      await pressOver(tester, 'prices-ahead-last-another');
      expect(
        (calendar(tester).initialDate, calendar(tester).firstDate, calendar(tester).lastDate),
        (DateTime(2027, 1, 1), DateTime(2026, 12, 31), DateTime(2027, 12, 11)),
      );
      await pickOn(tester, 3);
      expect(t.hub.pricesChanged.single.$2, {'last': '2027-01-03', 'prices': <Object>[]});
      expect(
        said(tester, 'prices-ahead-set-ends:7'),
        'Last day Sunday, January 3, 2027: after it the prices from before come back',
      );
      expect(
        find.text(
          'The last day of these prices is now Sunday, January 3, 2027: the prices from before come back Monday, '
          'January 4, 2027.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the day it has picked again asks the hub for nothing', (tester) async {
      final t = await pumpAhead(tester, waiting: [eve()]);
      await press(tester, 'prices-ahead-last:7');
      await pressOver(tester, 'prices-ahead-last-another');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesChanged, isEmpty);
      expect(key('prices-ahead-said'), findsNothing);
      expect(said(tester, 'prices-ahead-set-says:7'), 'Kept today by Mike · 2 prices go up');
    });

    testWidgets('what the hub says is what the screen says: the last day of its answer', (tester) async {
      // (a hub that keeps another day than was asked for, as none does: the list's word stands)
      final t = await pumpAhead(tester, waiting: [nextWeek()]);
      await press(tester, 'prices-ahead-last:5');
      await pickOn(tester, 20);
      expect(t.hub.pricesAhead!.single['last'], '2026-12-20');
      expect(said(tester, 'prices-ahead-set-ends:5'), lastDayWords(DateTime(2026, 12, 20), now()));
    });

    testWidgets('a last day the hub will not take is said in its words, and the set is as it was', (tester) async {
      const words = 'Pick a last day that is not before the day the prices start.';
      final t = await pumpAhead(
        tester,
        waiting: [eve()],
        hub: (hub) => hub.refusePricesChange = (422, {'error': 'bad_day', 'message': words}),
      );
      await press(tester, 'prices-ahead-last:7');
      await pressOver(tester, 'prices-ahead-last-another');
      await pickOn(tester, 3);
      expect(find.text('Not changed'), findsOneWidget);
      expect(said(tester, 'prices-ahead-refused-words'), words);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-ahead-set-ends:7'), eveLast);
      expect(t.hub.pricesAhead!.single['last'], '2027-01-01');
      expect(key('prices-ahead-said'), findsNothing);
    });

    testWidgets('a set whose day came meanwhile is said so, and the list is read again', (tester) async {
      final t = await pumpAhead(tester, waiting: [eve()], hub: (hub) => hub.pricesStarted.add(7));
      await press(tester, 'prices-ahead-last:7');
      await pressOver(tester, 'prices-ahead-last-none');
      expect(said(tester, 'prices-ahead-refused-words'), startsWith('Those prices started already'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(key('prices-ahead-set:7'), findsNothing);
      expect(t.hub.pricesAheadAsks, 2);
    });

    testWidgets('while the hub is asked the wheel turns on the button, and nothing on the screen moves', (
      tester,
    ) async {
      final held = Completer<void>();
      final t = await pumpAhead(tester, waiting: [eve()], hub: (hub) => hub.pricesChangeHeld = held);
      const names = [
        'prices-ahead-set-row:7',
        'prices-ahead-print:7',
        'prices-ahead-move:7',
        'prices-ahead-last:7',
        'prices-ahead-back:7',
        'prices-ahead-line:7:1',
      ];
      List<Rect> where() => [for (final name in names) tester.getRect(key(name))];
      final before = where();
      await press(tester, 'prices-ahead-last:7');
      await tester.tap(key('prices-ahead-last-none'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.descendant(of: key('prices-ahead-last:7'), matching: find.byType(CircularProgressIndicator)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: key('prices-ahead-move:7'), matching: find.byType(CircularProgressIndicator)),
        findsNothing,
      );
      for (final name in ['prices-ahead-move:7', 'prices-ahead-last:7', 'prices-ahead-back:7']) {
        expect(enabled(tester, name), isFalse, reason: name);
      }
      expect(tester.widget<InkWell>(key('prices-ahead-line:7:1')).onTap, isNull);
      expect(said(tester, 'prices-ahead-set-ends:7'), eveLast, reason: 'until the hub answers, as it was');
      expect(where(), before);
      t.hub.pricesChangeHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(key('prices-ahead-set-ends:7'), findsNothing);
      for (final name in ['prices-ahead-move:7', 'prices-ahead-last:7', 'prices-ahead-back:7']) {
        expect(enabled(tester, name), isTrue, reason: name);
      }
    });

    testWidgets('while its day is being changed, or it is being taken back, the button is off', (tester) async {
      final held = Completer<void>();
      final t = await pumpAhead(tester, waiting: [eve()], hub: (hub) => hub.pricesBackHeld = held);
      await press(tester, 'prices-ahead-back:7');
      await tester.tap(key('prices-ahead-back-yes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(enabled(tester, 'prices-ahead-last:7'), isFalse);
      t.hub.pricesBackHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(t.hub.pricesTakenBack, [7]);
    });

    testWidgets('a hub from before a last day gives it none, and a box says so', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek()], hub: (hub) => hub.pricesNoLast = true);
      await press(tester, 'prices-ahead-last:5');
      await pickOn(tester, 20);
      expect(t.hub.pricesChanged.single.$2['last'], '2026-12-20', reason: 'it was asked for');
      expect(find.text('No last day was kept'), findsOneWidget);
      expect(said(tester, 'prices-ahead-refused-words'), pricesAheadOldHubLast);
      expect(key('prices-ahead-said'), findsNothing, reason: 'nothing says the day was set');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(key('prices-ahead-set-ends:5'), findsNothing);
      expect(said(tester, 'prices-ahead-set-says:5'), 'Kept yesterday by Holly · 1 price goes up');
    });

    testWidgets('where the hour is over the PIN is asked for once, and the same goes with the new session', (
      tester,
    ) async {
      var session = 'tok-admin';
      var asked = 0;
      final t = await pumpAhead(
        tester,
        waiting: [eve()],
        token: () => session,
        hub: (hub) => hub.expiredTokens.add('tok-old'),
        signIn: () async {
          asked++;
          session = 'tok-admin';
          return true;
        },
      );
      session = 'tok-old'; // the hour of the session the editor has is over
      await press(tester, 'prices-ahead-last:7');
      await pressOver(tester, 'prices-ahead-last-none');
      expect(asked, 1);
      expect(t.hub.pricesChangedAuths, ['Bearer tok-old', 'Bearer tok-admin']);
      expect(t.hub.pricesChanged.single.$2, {'last': 'none', 'prices': <Object>[]});
      expect(key('prices-ahead-set-ends:7'), findsNothing);
    });
  });

  group('the day of a set, beside its last day', () {
    testWidgets('"Change the day" of prices with a last day picks up to that day', (tester) async {
      final t = await pumpAhead(tester, waiting: [eve()]);
      await press(tester, 'prices-ahead-move:7');
      expect(
        (calendar(tester).firstDate, calendar(tester).initialDate, calendar(tester).lastDate),
        (DateTime(2026, 12, 12), DateTime(2026, 12, 31), DateTime(2027, 1, 1)),
      );
      await pickOn(tester, 30);
      expect(t.hub.pricesChanged.single.$2, {'day': '2026-12-30', 'prices': <Object>[]});
      expect(said(tester, 'prices-ahead-set-when:7'), 'Starts Wednesday, December 30');
      expect(said(tester, 'prices-ahead-set-ends:7'), eveLast, reason: 'its last day stays');
      expect(find.text('These prices now start Wednesday, December 30.'), findsOneWidget);
    });

    testWidgets('of prices with none, up to a year from now, as it was', (tester) async {
      await pumpAhead(tester, waiting: [nextWeek()]);
      await press(tester, 'prices-ahead-move:5');
      expect(calendar(tester).lastDate, DateTime(2027, 12, 11));
    });

    testWidgets('the day prices come back can be moved, and the screen says it of them', (tester) async {
      final t = await pumpAhead(tester, waiting: [eveBack()]);
      await press(tester, 'prices-ahead-move:8');
      expect(
        (calendar(tester).firstDate, calendar(tester).initialDate, calendar(tester).lastDate),
        (DateTime(2026, 12, 12), DateTime(2027, 1, 2), DateTime(2027, 12, 11)),
      );
      await pickOn(tester, 4);
      expect(t.hub.pricesChanged.single.$2, {'day': '2027-01-04', 'prices': <Object>[]});
      expect(said(tester, 'prices-ahead-set-when:8'), 'Prices come back Monday, January 4, 2027');
      expect(said(tester, 'prices-ahead-set-ends:8'), 'They end the prices that started Thursday, December 31');
      expect(find.text('These prices now come back Monday, January 4, 2027.'), findsOneWidget);
      expect(find.textContaining('now start'), findsNothing);
    });
  });

  group('a calendar of days that cannot be', () {
    // The hub lists what it keeps; a device whose clock is another day, or a set kept long ago, can say a
    // day the calendar has no room for. The calendar opens all the same, on the days there are.
    testWidgets('a last day that is over, or past a year, does not limit "Change the day"', (tester) async {
      await pumpAhead(tester, waiting: [eve(last: '2026-12-11')]);
      await press(tester, 'prices-ahead-move:7');
      expect((calendar(tester).firstDate, calendar(tester).lastDate), (DateTime(2026, 12, 12), DateTime(2027, 12, 11)));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await pumpAhead(tester, waiting: [eve(last: '2028-06-01')]);
      await press(tester, 'prices-ahead-move:7');
      expect(calendar(tester).lastDate, DateTime(2027, 12, 11));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a set that starts after the last day there is has that one day to end on', (tester) async {
      final late = {...nextWeek(), 'day': '2027-12-20'};
      await pumpAhead(tester, waiting: [late]);
      await press(tester, 'prices-ahead-last:5');
      expect(tester.takeException(), isNull);
      expect(
        (calendar(tester).firstDate, calendar(tester).initialDate, calendar(tester).lastDate),
        (DateTime(2027, 12, 20), DateTime(2027, 12, 20), DateTime(2027, 12, 20)),
      );
    });

    testWidgets('a set whose day is over and still waits is given a last day from tomorrow on', (tester) async {
      final due = {...nextWeek(), 'day': '2026-12-10'};
      await pumpAhead(tester, waiting: [due]);
      await press(tester, 'prices-ahead-last:5');
      expect(
        (calendar(tester).firstDate, calendar(tester).initialDate),
        (DateTime(2026, 12, 12), DateTime(2026, 12, 12)),
      );
    });

    testWidgets('a last day there is that is before the days offered opens the calendar on the first of them', (
      tester,
    ) async {
      await pumpAhead(tester, waiting: [eve(last: '2026-12-30')]); // (as no hub keeps it: before its day)
      await press(tester, 'prices-ahead-last:7');
      await pressOver(tester, 'prices-ahead-last-another');
      expect(
        (calendar(tester).firstDate, calendar(tester).initialDate),
        (DateTime(2026, 12, 31), DateTime(2026, 12, 31)),
      );
    });
  });

  group('the prices that come back, taken back', () {
    testWidgets('the box says they will not come back, and what the menu keeps', (tester) async {
      final t = await pumpAhead(tester, waiting: [eveBack()]);
      await press(tester, 'prices-ahead-back:8');
      expect(find.text('Take these prices back?'), findsOneWidget);
      expect(
        find.text(
          'The 2 prices from before will not come back on Saturday, January 2, 2027. The menu keeps the prices it '
          'has now.',
        ),
        findsOneWidget,
      );
      // the way out says what it leaves
      await tester.tap(find.text('Let them come back'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesTakenBack, isEmpty);
      expect(key('prices-ahead-set:8'), findsOneWidget);
      await press(tester, 'prices-ahead-back:8');
      await pressOver(tester, 'prices-ahead-back-yes');
      expect(t.hub.pricesTakenBack, [8]);
      expect(key('prices-ahead-set:8'), findsNothing);
      expect(
        find.text(
          'Taken back: nothing comes back on Saturday, January 2, 2027, and the menu keeps the prices it has now.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('of one price it says one', (tester) async {
      final one = eveBack();
      one['sizes'] = [(one['sizes'] as List).first];
      await pumpAhead(tester, waiting: [one]);
      await press(tester, 'prices-ahead-back:8');
      expect(find.textContaining('The 1 price from before will not come back on'), findsOneWidget);
    });

    testWidgets('prices that start are asked about as they were', (tester) async {
      await pumpAhead(tester, waiting: [eve()]);
      await press(tester, 'prices-ahead-back:7');
      expect(
        find.text('The 2 prices kept for Thursday, December 31 will not start. The menu keeps the prices it has now.'),
        findsOneWidget,
      );
      expect(find.text('Leave them'), findsOneWidget);
      await pressOver(tester, 'prices-ahead-back-yes');
      expect(find.text('Taken back: nothing starts on Thursday, December 31 from those prices.'), findsOneWidget);
    });
  });

  group('a last day, on small screens', () {
    for (final (size, scale) in const [
      (Size(320, 568), 1.0),
      (Size(360, 740), 1.3),
      (Size(390, 844), 1.6),
      (Size(768, 1024), 1.0),
      (Size(1400, 900), 1.0),
    ]) {
      testWidgets('nothing of it runs off a screen of ${size.width.toInt()} at type $scale', (tester) async {
        await pumpAhead(tester, waiting: [eve(), eveBack()], fresh: typed, size: size, scale: scale);
        expect(tester.takeException(), isNull);
        final list = find.descendant(of: key('prices-ahead-list'), matching: find.byType(Scrollable)).first;
        Future<Rect> inside(String name) async {
          await tester.scrollUntilVisible(key(name), 120, scrollable: list);
          final rect = tester.getRect(key(name));
          expect(rect.left, greaterThanOrEqualTo(0), reason: name);
          expect(rect.right, lessThanOrEqualTo(size.width), reason: name);
          return rect;
        }

        await inside('prices-ahead-last');
        for (final name in ['prices-ahead-set-when:7', 'prices-ahead-set-ends:7', 'prices-ahead-last:7']) {
          await inside(name);
        }
        // the line of the last day is whole: it takes the lines it needs
        final ends = tester.renderObject<RenderParagraph>(key('prices-ahead-set-ends:7'));
        expect(ends.didExceedMaxLines, isFalse);
        expect(tester.getSize(key('prices-ahead-last:7')).height, greaterThanOrEqualTo(40));
        expect(tester.takeException(), isNull);

        // the box of a last day that is set: all of it on the screen
        await press(tester, 'prices-ahead-last:7');
        expect(tester.takeException(), isNull);
        for (final name in [
          'prices-ahead-last-ask',
          'prices-ahead-last-says',
          'prices-ahead-last-none',
          'prices-ahead-last-another',
        ]) {
          final rect = tester.getRect(key(name));
          expect(rect.left, greaterThanOrEqualTo(0), reason: name);
          expect(rect.right, lessThanOrEqualTo(size.width), reason: name);
          expect(rect.top, greaterThanOrEqualTo(0), reason: name);
          expect(rect.bottom, lessThanOrEqualTo(size.height), reason: name);
        }
        final says = tester.renderObject<RenderParagraph>(key('prices-ahead-last-says'));
        expect(says.didExceedMaxLines, isFalse);
        // and the calendar opens over it
        await pressOver(tester, 'prices-ahead-last-another');
        expect(tester.takeException(), isNull);
        expect(find.byType(DatePickerDialog), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // the prices that come back, further down
        await press(tester, 'prices-ahead-set-row:8');
        for (final name in ['prices-ahead-set-when:8', 'prices-ahead-set-ends:8', 'prices-ahead-back:8']) {
          await inside(name);
        }
        final back = tester.renderObject<RenderParagraph>(key('prices-ahead-set-ends:8'));
        expect(back.didExceedMaxLines, isFalse);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('a last day changed at another terminal', () {
    Future<(Hub, LiveHub, PosApi)> liveList(WidgetTester tester, List<Map<String, dynamic>> waiting) async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(
        device: 't1',
        endpoints: ['http://hub:8000'],
        prefs: await SharedPreferences.getInstance(),
      );
      final hub = Hub()..pricesAhead = waiting;
      final live = LiveHub(hub);
      final api = PosApi(settings, client: live.client);
      await terminal(tester);
      tester.view.physicalSize = const Size(800, 1000);
      api.live.start(); // as the app does when it starts
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: PricesAheadScreen(api: api, token: () => 'tok-admin', now: now),
        ),
      );
      await tester.pumpAndSettle();
      live.hello();
      live.beats();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      return (hub, live, api);
    }

    Future<void> told(WidgetTester tester, LiveHub live) async {
      live.changed(topics: ['prices_ahead']);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
    }

    Future<void> finish(WidgetTester tester, LiveHub live, PosApi api) async {
      await tester.pumpWidget(const SizedBox());
      live.close();
      api.dispose();
      await tester.pump();
    }

    bool marked(WidgetTester tester) => tester.widget<Badge>(key('prices-ahead-news')).isLabelVisible;

    testWidgets('is a mark on Read again: the set says it only when that is pressed', (tester) async {
      final (hub, live, api) = await liveList(tester, [eve(last: null)]);
      expect(key('prices-ahead-set-ends:7'), findsNothing);
      final before = [
        for (final name in ['prices-ahead-set-row:7', 'prices-ahead-acts:7']) tester.getRect(key(name)),
      ];
      // given a last day at the office: the same set, the same prices, nobody else's name on it
      hub.pricesAhead = [eve()];
      await told(tester, live);
      expect(marked(tester), isTrue);
      expect(key('prices-ahead-set-ends:7'), findsNothing, reason: 'the list is as it was');
      expect([
        for (final name in ['prices-ahead-set-row:7', 'prices-ahead-acts:7']) tester.getRect(key(name)),
      ], before);
      await tester.tap(key('prices-ahead-refresh'));
      await tester.pumpAndSettle();
      expect(marked(tester), isFalse);
      expect(said(tester, 'prices-ahead-set-ends:7'), eveLast);
      // and dropped again there
      hub.pricesAhead = [eve(last: null)];
      await told(tester, live);
      expect(marked(tester), isTrue);
      expect(said(tester, 'prices-ahead-set-ends:7'), eveLast, reason: 'the list is as it was');
      await finish(tester, live, api);
    });

    testWidgets('prices that started there, with the set that ends them kept in their place, are a mark too', (
      tester,
    ) async {
      final (hub, live, api) = await liveList(tester, [eve()]);
      hub.pricesAhead = [eveBack()];
      await told(tester, live);
      expect(marked(tester), isTrue);
      expect(key('prices-ahead-set:8'), findsNothing);
      await tester.tap(key('prices-ahead-refresh'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-ahead-set-when:8'), 'Prices come back Saturday, January 2, 2027');
      // the same list said again marks nothing
      await told(tester, live);
      expect(marked(tester), isFalse);
      await finish(tester, live, api);
    });

    testWidgets('a set that is one of prices coming back where it was none is a mark too', (tester) async {
      // (the same number, day and prices: a hub with no database, started again, numbers its sets anew)
      final (hub, live, api) = await liveList(tester, [
        {...eveBack(), 'back_from': null},
      ]);
      expect(said(tester, 'prices-ahead-set-when:8'), 'Starts Saturday, January 2, 2027');
      hub.pricesAhead = [eveBack()];
      await told(tester, live);
      expect(marked(tester), isTrue);
      expect(said(tester, 'prices-ahead-set-when:8'), 'Starts Saturday, January 2, 2027', reason: 'as it was');
      await tester.tap(key('prices-ahead-refresh'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-ahead-set-when:8'), 'Prices come back Saturday, January 2, 2027');
      expect(marked(tester), isFalse);
      await finish(tester, live, api);
    });

    testWidgets('a last day given here is told to this screen too, and marks nothing', (tester) async {
      final (hub, live, api) = await liveList(tester, [nextWeek()]);
      await press(tester, 'prices-ahead-last:5');
      await pickOn(tester, 20);
      final asks = hub.pricesAheadAsks;
      await told(tester, live);
      expect(hub.pricesAheadAsks, asks + 1, reason: 'it looked');
      expect(marked(tester), isFalse);
      await finish(tester, live, api);
    });
  });

  group('beside a price box, on the page of every price', () {
    /// The same two sets in a year no clock a test runs by is in, so the day is said with its year.
    Map<String, dynamic> stretch() => {...eve(), 'day': '2099-01-01', 'last': '2099-01-03'};
    Map<String, dynamic> back() => {...eveBack(), 'day': '2099-01-04', 'back_from': '2099-01-01'};

    for (final (size, scale) in const [(Size(1400, 1000), 1.0), (Size(360, 740), 1.0), (Size(320, 568), 1.3)]) {
      testWidgets(
        'a price for a stretch of days says until when, on a screen of ${size.width.toInt()} at type $scale',
        (tester) async {
          await page.pumpPage(tester, waiting: [stretch()], size: size, scale: scale);
          await prices.open(tester, 'apps');
          expect(await page.waitsOf(tester, 'WINGS:6pc'), r'$12.95 waits for Thu, Jan 1, 2099, until Sat, Jan 3, 2099');
          // whole, however narrow the page: it takes the lines it needs
          final line = tester.renderObject<RenderParagraph>(key('prices-waits/WINGS:6pc'));
          expect(line.didExceedMaxLines, isFalse);
          final rect = tester.getRect(key('prices-waits/WINGS:6pc'));
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(size.width));
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('a price that comes back says so, on a screen of ${size.width.toInt()} at type $scale', (
        tester,
      ) async {
        await page.pumpPage(tester, waiting: [back()], size: size, scale: scale);
        await prices.open(tester, 'apps');
        expect(await page.waitsOf(tester, 'WINGS:6pc'), r'$9.95 comes back Sun, Jan 4, 2099');
        await prices.open(tester, 'mains');
        expect(await page.waitsOf(tester, 'GTC:quart'), r'$24.95 comes back Sun, Jan 4, 2099');
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the prices that changed', () {
    testWidgets('say of a save that put prices back which prices it ended', (tester) async {
      final t = await terminal(tester);
      t.hub.priceChanges = [
        {
          ...saved(22, '2026-12-08T04:00:10', sizes: [size('Drinks', 'Tsingtao', null, '7.25', '6.50')]),
          'ahead': '2026-12-01T19:00:00',
          'ahead_back_from': '2026-12-05',
        },
        {
          ...saved(21, '2026-12-05T04:00:10', sizes: [size('Drinks', 'Tsingtao', null, '6.50', '7.25')]),
          'ahead': '2026-12-01T19:00:00',
          'ahead_back_from': null,
        },
      ];
      tester.view.physicalSize = const Size(800, 1000);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: PriceChangesScreen(api: t.api, token: 'tok-admin', now: () => DateTime(2026, 12, 8, 14)),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        said(tester, 'price-save-says:22'),
        'Back after the prices that started on Dec 5: kept by Mike on Dec 1 · 1 price went down',
      );
      expect(said(tester, 'price-save-says:21'), 'Kept for this day by Mike on Dec 1 · 1 price went up');
    });
  });
}
