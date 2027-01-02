import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/prices_ahead.dart';
import 'package:pos_app/screens/prices_ahead_again.dart';
import 'package:pos_app/screens/prices_ahead_last.dart';
import 'package:pos_app/screens/prices_ahead_screen.dart';
import 'package:pos_app/screens/span_report.dart' show ReportLine;
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'price_changes_test.dart' show option, size;
import 'prices_ahead_change_test.dart' show nextWeek, press, pressOver;
import 'prices_ahead_last_day_test.dart' show calendar, pickOn;
import 'prices_ahead_test.dart' show counts, enabled, key, keptTimes, now, pumpAhead, rows, said, theme, typed, waits;

/// Use holiday prices again (docs/prices-ahead.md): under the sets that wait, the screen lists the prices
/// that were kept with a last day and whose days are over, each to open to its prices, said against the
/// menu of now, and to keep again for new days. The hub lists them and keeps them
/// (`backend/tests/menu/test_prices_ran.py`); these tests are about the app: what it reads of the hub's
/// list, what the list and the box of the days say, what the hub is asked for (exactly the lines shown,
/// with the revision they were shown against), what is said of a refusal, and that nothing on the screen
/// moves by itself.
///
/// The clock stands at Friday, December 11, 2026 (`now`).

/// The prices of Thanksgiving, which ran two days: Thursday, November 26 and Friday the 27th. All three
/// would change the menu of today.
Map<String, dynamic> thanksgiving() => {
  ...waits(
    21,
    '2026-11-26',
    at: '2026-11-20T15:00:00',
    sizes: [
      {'id': 'WINGS:6pc', ...size('Appetizers', 'Chicken Wings', '6 pieces', '9.95', '12.95')},
      {'id': 'GTC:quart', ...size("Chef's Specials", "General Tso's Chicken", 'Quart', '24.95', '29.95')},
    ],
    options: [
      {'id': 'rice:brown', ...option('Choice of rice', 'Brown rice', '1.00', '1.50')},
    ],
  ),
  'last': '2026-11-27',
  'back_from': null,
  'of': 3,
};

/// Halloween, one night: Saturday, October 31, kept by the host. Of its two prices one is left: the beer
/// would go down.
Map<String, dynamic> halloween() => {
  ...waits(
    14,
    '2026-10-31',
    by: 'Holly',
    at: '2026-10-25T10:00:00',
    sizes: [
      {'id': 'TSINGTAO:regular', ...size('Drinks', 'Tsingtao', null, '6.50', '5.00')},
    ],
  ),
  'last': '2026-10-31',
  'back_from': null,
  'of': 2,
};

/// New Year's Eve of the year before, which ran into the first: of its four prices none is left.
Map<String, dynamic> lastEve() => {
  ...waits(2, '2025-12-31', at: '2025-12-20T12:00:00'),
  'last': '2026-01-01',
  'back_from': null,
  'of': 4,
};

/// A price tried for most of a year: 364 days, from Sunday, November 2, 2025 to Saturday, October 31, 2026.
Map<String, dynamic> mostOfAYear() => {
  ...waits(
    9,
    '2025-11-02',
    at: '2025-11-01T12:00:00',
    sizes: [
      {'id': 'WINGS:6pc', ...size('Appetizers', 'Chicken Wings', '6 pieces', '9.95', '10.95')},
    ],
  ),
  'last': '2026-10-31',
  'back_from': null,
  'of': 1,
};

const ranRow = 'prices-ran-row:21';
const again = 'prices-ran-again:21';

/// The screen on a hub that lists [ran] as over (the three above where none are named), at revision 12 of
/// its menu: another than the page behind read its prices at (7), so that what is sent says which was meant.
Future<Terminal> pumpRan(
  WidgetTester tester, {
  List<Map<String, dynamic>>? ran,
  List<Map<String, dynamic>> waiting = const [],
  List<PriceToKeep> fresh = const [],
  Size size = const Size(800, 1000),
  double scale = 1,
  void Function(Hub hub)? hub,
  bool settle = true,
  String Function()? token,
  Future<bool> Function()? signIn,
}) => pumpAhead(
  tester,
  waiting: waiting,
  fresh: fresh,
  size: size,
  scale: scale,
  settle: settle,
  token: token,
  signIn: signIn,
  hub: (one) {
    one
      ..pricesRan = [
        ...(ran ?? [thanksgiving(), halloween(), lastEve()]),
      ]
      ..pricesRevision = 12;
    hub?.call(one);
  },
);

/// Opens the set [id] of what ran, and its box of the days.
Future<void> openBox(WidgetTester tester, [int id = 21]) async {
  await press(tester, 'prices-ran-row:$id');
  await press(tester, 'prices-ran-again:$id');
}

/// Presses [name] in the box of the days: on a small phone what the box holds scrolls, and it is brought
/// up first.
Future<void> pressIn(WidgetTester tester, String name) async {
  await tester.ensureVisible(key(name));
  await tester.pump();
  await pressOver(tester, name);
}

/// Picks the day of December 2026 with the number [day] as the day the prices start, in the box.
Future<void> pickFirst(WidgetTester tester, int day) async {
  await pressIn(tester, 'prices-ran-day');
  await pickOn(tester, day);
}

/// What a button of the box says.
String says(WidgetTester tester, String name) =>
    tester.widget<Text>(find.descendant(of: key(name), matching: find.bySubtype<Text>())).data!;

bool turning(WidgetTester tester, String name) =>
    find.descendant(of: key(name), matching: find.byType(CircularProgressIndicator)).evaluate().isNotEmpty;

const keptForChristmas =
    '3 new prices wait for Thursday, December 24. Their last day is Friday, December 25: after it the prices '
    'from before come back.';

void main() {
  group('what the hub lists of what ran, read', () {
    test('each set with its days, its prices against the menu of now, and how many it had', () {
      final list = PricesAhead.fromJson({
        'waiting': [nextWeek()],
        'ran': [thanksgiving(), halloween(), lastEve()],
        'revision': 12,
      });
      expect(list.revision, 12);
      expect(list.waiting.single.id, 5);
      final [feast, night, eve] = list.ran!;
      expect((feast.set.id, feast.set.day, feast.set.last), (21, DateTime(2026, 11, 26), DateTime(2026, 11, 27)));
      expect((feast.of, feast.gone, feast.days, feast.set.count, feast.set.up, feast.set.down), (3, 0, 2, 3, 3, 0));
      expect(
        [for (final one in feast.set.sizes) (one.id, one.was, one.now)],
        [('WINGS:6pc', '9.95', '12.95'), ('GTC:quart', '24.95', '29.95')],
      );
      expect((night.of, night.gone, night.days, night.set.by, night.set.down), (2, 1, 1, 'Holly', 1));
      expect((eve.of, eve.gone, eve.days, eve.set.count), (4, 4, 2, 0));
    });

    test('a hub from before they were listed, and one that names no revision with them: none', () {
      for (final json in <Map<String, dynamic>>[
        {
          'waiting': [nextWeek()],
        },
        {
          'waiting': [nextWeek()],
          'ran': [thanksgiving()],
        },
        {
          'waiting': [nextWeek()],
          'ran': [thanksgiving()],
          'revision': '12',
        },
        {
          'waiting': [nextWeek()],
          'ran': 'none',
          'revision': 12,
        },
        {
          'waiting': [nextWeek()],
          'ran': null,
          'revision': 12,
        },
      ]) {
        final list = PricesAhead.fromJson(json);
        expect((list.ran, list.revision), (null, null), reason: '$json');
        expect(list.waiting.single.id, 5, reason: 'what waits is read all the same');
      }
      // a hub that lists them and has none says so: an empty list, with its revision
      final none = PricesAhead.fromJson({'waiting': <Object>[], 'ran': <Object>[], 'revision': 3});
      expect(none.ran, isEmpty);
      expect(none.revision, 3);
      expect(const PricesAhead().ran, isNull);
    });

    test('the answer to keeping, changing or taking back a set keeps what the list said ran', () {
      final read = PricesAhead.fromJson({
        'waiting': [nextWeek()],
        'ran': [thanksgiving()],
        'revision': 12,
      });
      // (the hub's answer to the three names what waits alone)
      final answer = PricesAhead.fromJson({'waiting': <Object>[]});
      final after = answer.after(read);
      expect(after.waiting, isEmpty);
      expect(after.ran, same(read.ran));
      expect(after.revision, 12);
      // an answer that says what ran itself is taken as it is, and so is one with no list read before it
      final whole = PricesAhead.fromJson({'waiting': <Object>[], 'ran': <Object>[], 'revision': 13});
      expect(whole.after(read), same(whole));
      expect(answer.after(null), same(answer));
    });

    test('how many days a set ran: its first and its last among them, also where the clocks change', () {
      PricesThatRan from(String day, String? last) =>
          PricesThatRan.fromJson({...waits(1, day), 'last': last, 'back_from': null, 'of': 1});
      expect(from('2026-10-31', '2026-10-31').days, 1);
      expect(from('2026-11-26', '2026-11-27').days, 2);
      expect(from('2025-12-31', '2026-01-01').days, 2);
      expect(from('2027-02-26', '2027-03-01').days, 4);
      // (the nights the clocks go forward and back in the United States: a day is no 24 hours there)
      expect(from('2027-03-13', '2027-03-15').days, 3);
      expect(from('2027-11-06', '2027-11-08').days, 3);
      expect(from('2026-11-26', null).days, isNull);
      expect(from('2026-11-26', '2026-11-25').days, isNull, reason: 'a last day before the first is no stretch');
      expect(from('soon', '2026-11-27').days, isNull);
      expect(daysBetween(DateTime(2027, 3, 13), DateTime(2027, 3, 15)), 2);
      expect(daysBetween(DateTime(2027, 11, 6, 23), DateTime(2027, 11, 8, 1)), 2, reason: 'days, not hours');
      expect(daysBetween(DateTime(2027, 1, 1), DateTime(2027, 1, 1)), 0);
    });

    test('what is kept again is every line listed, at the price of those days', () {
      final feast = PricesThatRan.fromJson(thanksgiving());
      expect(
        [for (final price in feast.prices) price.toJson()],
        [
          {'kind': 'size', 'id': 'WINGS:6pc', 'price': '12.95'},
          {'kind': 'size', 'id': 'GTC:quart', 'price': '29.95'},
          {'kind': 'option', 'id': 'rice:brown', 'price': '1.50'},
        ],
      );
      expect(PricesThatRan.fromJson(lastEve()).prices, isEmpty);
      // a line the hub did not name cannot be asked for, and is none of them
      final unnamed = PricesThatRan.fromJson({
        ...waits(
          1,
          '2026-11-26',
          sizes: [
            size('Drinks', 'Tsingtao', null, '6.50', '5.00'),
            {'id': 'TEA:pot', ...size('Drinks', 'Tea', 'Pot', '2.00', '3.00')},
          ],
          options: [option('Add ons', 'Extra shrimp', '3.00', '3.50')],
        ),
        'last': '2026-11-27',
        'of': 3,
      });
      expect(
        [for (final price in unnamed.prices) price.toJson()],
        [
          {'kind': 'size', 'id': 'TEA:pot', 'price': '3.00'},
        ],
      );
      // (how many it had is never less than nothing gone)
      expect(PricesThatRan.fromJson({...thanksgiving(), 'of': 1}).gone, 0);
      expect(PricesThatRan.fromJson({...thanksgiving(), 'of': null}).of, 0);
    });
  });

  group('the words', () {
    PricesThatRan ran(Map<String, dynamic> json) => PricesThatRan.fromJson(json);

    test('the days a set ran, with the year of a day of another year', () {
      expect(ranWords(ran(thanksgiving()).set, now()), 'Ran Thursday, November 26 to Friday, November 27');
      expect(ranWords(ran(halloween()).set, now()), 'Ran Saturday, October 31');
      expect(ranWords(ran(lastEve()).set, now()), 'Ran Wednesday, December 31, 2025 to Thursday, January 1');
      expect(ranWords(ran({...thanksgiving(), 'last': null}).set, now()), 'Ran Thursday, November 26');
      expect(ranWords(ran({...thanksgiving(), 'day': 'soon'}).set, now()), 'Prices that ended');
    });

    test('what keeping one again would do to the menu of now', () {
      expect(againWords(ran(thanksgiving())), 'If kept again: 3 prices go up');
      expect(againWords(ran(halloween())), 'If kept again: 1 price goes down');
      expect(againWords(ran({...thanksgiving(), 'up': 2, 'down': 1})), 'If kept again: 2 prices go up, 1 goes down');
      expect(
        againWords(ran(lastEve())),
        'Nothing to keep again: the menu has these prices already, or what they were for is gone',
      );
    });

    test('the prices it had that are not listed, where some are', () {
      expect(goneWords(ran(thanksgiving())), '');
      expect(
        goneWords(ran(halloween())),
        '1 of its 2 prices is not listed: the menu has that price already, or what it was for is gone from the '
        'menu.',
      );
      expect(
        goneWords(ran({...thanksgiving(), 'of': 5})),
        '2 of its 5 prices are not listed: the menu has those prices already, or what they were for is gone '
        'from the menu.',
      );
      expect(goneWords(ran(lastEve())), '', reason: 'its heading says that nothing is left');
    });

    test('what the box says of what is kept and of the last day', () {
      expect(
        againBoxWords(ran(thanksgiving())),
        'The 3 prices listed are kept for the days you pick. They ran 2 days: the last day is set as many days '
        'on, and you can change it.',
      );
      expect(
        againBoxWords(ran(halloween())),
        'The 1 price listed is kept for the days you pick. They ran 1 day: the last day is set to the day they '
        'start, and you can change it.',
      );
      expect(
        againBoxWords(ran({...thanksgiving(), 'last': null})),
        'The 3 prices listed are kept for the days you pick.',
      );
      expect((forDaysWords(1), forDaysWords(2), forDaysWords(14)), ('For 1 day', 'For 2 days', 'For 14 days'));
    });
  });

  group('the list of what ran', () {
    testWidgets('stands under the sets that wait, the latest first, each closed and saying what it would do', (
      tester,
    ) async {
      await pumpRan(tester, waiting: [nextWeek()]);
      expect(said(tester, 'prices-ran-title'), pricesRanTitle);
      expect(said(tester, 'prices-ran-how'), pricesRanHow);
      expect(tester.getTopLeft(key('prices-ran')).dy, greaterThan(tester.getBottomLeft(key('prices-ahead-set:5')).dy));
      expect(said(tester, 'prices-ran-when:21'), 'Ran Thursday, November 26 to Friday, November 27');
      expect(said(tester, 'prices-ran-says:21'), 'Kept Nov 20 by Mike · If kept again: 3 prices go up');
      expect(said(tester, 'prices-ran-when:14'), 'Ran Saturday, October 31');
      expect(said(tester, 'prices-ran-says:14'), 'Kept Oct 25 by Holly · If kept again: 1 price goes down');
      expect(said(tester, 'prices-ran-when:2'), 'Ran Wednesday, December 31, 2025 to Thursday, January 1');
      expect(
        said(tester, 'prices-ran-says:2'),
        'Kept Dec 20, 2025 by Mike · Nothing to keep again: the menu has these prices already, or what they '
        'were for is gone',
      );
      final tops = [
        for (final id in [21, 14, 2]) tester.getTopLeft(key('prices-ran-row:$id')).dy,
      ];
      expect(tops, [...tops]..sort(), reason: 'in the order the hub lists them');
      // closed: no button of theirs and no price of theirs, and the set that waits is open as ever
      for (final id in [21, 14, 2]) {
        expect(key('prices-ran-again:$id'), findsNothing);
      }
      expect(rows(tester), [('Tsingtao', r'$6.50 to $7.00')]);
      expect(counts, [1], reason: 'the page behind is told what waits, as before');
    });

    testWidgets('a hub that lists none, and one from before they were listed, have no such part', (tester) async {
      await pumpRan(tester, ran: [], waiting: [nextWeek()]);
      expect(key('prices-ran'), findsNothing);
      expect(find.text(pricesRanTitle), findsNothing);
      final listed = tester.widget<ListView>(key('prices-ahead-list')).semanticChildCount;
      await pumpAhead(tester, waiting: [nextWeek()]); // (a hub that names neither)
      expect(key('prices-ran'), findsNothing);
      expect(tester.widget<ListView>(key('prices-ahead-list')).semanticChildCount, listed);
      expect(key('prices-ahead-set:5'), findsOneWidget);
    });

    testWidgets('with nothing waiting it stands under the words that say so', (tester) async {
      await pumpRan(tester);
      expect(said(tester, 'prices-ahead-none'), 'No prices wait for a day.');
      expect(tester.getTopLeft(key('prices-ran')).dy, greaterThan(tester.getBottomLeft(key('prices-ahead-none')).dy));
    });

    testWidgets('it comes with the list: the frame that first has the one has the other, where it stays', (
      tester,
    ) async {
      final held = Completer<void>();
      final t = await pumpRan(tester, waiting: [nextWeek()], settle: false, hub: (hub) => hub.pricesAheadHeld = held);
      await tester.pump();
      expect(key('prices-ahead-list'), findsNothing);
      expect(key('prices-ran'), findsNothing);
      t.hub.pricesAheadHeld = null;
      held.complete();
      // (the first frame after the hub's answer)
      await tester.pump();
      await tester.pump();
      expect(key('prices-ahead-list'), findsOneWidget);
      final names = ['prices-ahead-waiting', 'prices-ahead-set:5', 'prices-ran-title', ranRow, 'prices-ran-row:2'];
      final first = [for (final name in names) tester.getRect(key(name))];
      await tester.pumpAndSettle();
      expect([for (final name in names) tester.getRect(key(name))], first);
      expect(t.hub.pricesAheadAsks, 1);
    });

    testWidgets('a tap opens one to its button and its prices, read and not changed, and another closes it', (
      tester,
    ) async {
      await pumpRan(tester, waiting: [nextWeek()]);
      final above = [
        for (final name in [
          'prices-ahead-box',
          'prices-ahead-waiting',
          'prices-ahead-set:5',
          'prices-ran-title',
          ranRow,
        ])
          tester.getRect(key(name)),
      ];
      // (pressed where it stands: the list is not moved to bring it up)
      await pressOver(tester, ranRow);
      expect(rows(tester), [
        ('Tsingtao', r'$6.50 to $7.00'),
        ('Chicken Wings, 6 pieces', r'$9.95 to $12.95'),
        ("General Tso's Chicken, Quart", r'$24.95 to $29.95'),
        ('Brown rice', r'$1.00 to $1.50'),
      ]);
      for (final words in ['APPETIZERS', "CHEF'S SPECIALS", 'OPTIONS: CHOICE OF RICE']) {
        expect(find.descendant(of: key('prices-ran'), matching: find.text(words)), findsOneWidget);
      }
      expect(says(tester, again), 'Keep again');
      expect(enabled(tester, again), isTrue);
      expect(key('prices-ran-gone:21'), findsNothing, reason: 'every price it had is listed');
      // its prices are read: no pencil, nothing to press but to keep them again and to name them
      expect(find.descendant(of: key('prices-ran'), matching: find.byIcon(Icons.edit_outlined)), findsNothing);
      expect(
        find.descendant(of: key('prices-ran'), matching: find.byWidgetPredicate((one) => one is ButtonStyleButton)),
        findsNWidgets(2),
        reason: 'two buttons, and none to print, move or take back what is over',
      );
      // nothing over it moved for it
      expect([
        for (final name in [
          'prices-ahead-box',
          'prices-ahead-waiting',
          'prices-ahead-set:5',
          'prices-ran-title',
          ranRow,
        ])
          tester.getRect(key(name)),
      ], above);
      await pressOver(tester, ranRow);
      expect(key(again), findsNothing);
      expect(rows(tester), [('Tsingtao', r'$6.50 to $7.00')]);
    });

    testWidgets('one of which some prices are left says how many are not, and one with none has no Keep again', (
      tester,
    ) async {
      await pumpRan(tester);
      await press(tester, 'prices-ran-row:14');
      expect(
        said(tester, 'prices-ran-gone:14'),
        '1 of its 2 prices is not listed: the menu has that price already, or what it was for is gone from the '
        'menu.',
      );
      expect(enabled(tester, 'prices-ran-again:14'), isTrue);
      expect(rows(tester), [('Tsingtao', r'$6.50 to $5.00')]);
      await press(tester, 'prices-ran-row:2');
      expect(enabled(tester, 'prices-ran-again:2'), isFalse);
      expect(key('prices-ran-gone:2'), findsNothing);
      // pressed all the same, it opens nothing and asks nothing
      await tester.tap(key('prices-ran-again:2'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(key('prices-ran-box'), findsNothing);
    });

    testWidgets('a set that ran stays open while the list is scrolled away and back', (tester) async {
      await pumpRan(tester, waiting: [nextWeek()], size: const Size(360, 640));
      await press(tester, ranRow);
      expect(key(again), findsOneWidget);
      final list = find.descendant(of: key('prices-ahead-list'), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(key('prices-ahead-note'), -300, scrollable: list);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(key(again), 300, scrollable: list);
      await tester.pumpAndSettle();
      expect(key(again), findsOneWidget);
      expect(rows(tester), contains(('Chicken Wings, 6 pieces', r'$9.95 to $12.95')));
    });
  });

  group('Keep again', () {
    testWidgets('opens a box that says what is kept, with the day to pick and the last day set from it', (
      tester,
    ) async {
      final t = await pumpRan(tester);
      await openBox(tester);
      expect(find.descendant(of: key('prices-ran-box'), matching: find.text(pricesRanBoxTitle)), findsOneWidget);
      expect(said(tester, 'prices-ran-box-says'), againBoxWords(PricesThatRan.fromJson(thanksgiving())));
      expect(says(tester, 'prices-ran-day'), 'Pick the day');
      expect(says(tester, 'prices-ran-last'), 'For 2 days');
      expect(enabled(tester, 'prices-ran-day'), isTrue);
      expect(enabled(tester, 'prices-ran-last'), isFalse, reason: 'the last day is the first or one after it');
      expect(enabled(tester, 'prices-ran-keep'), isFalse);
      // the calendar offers tomorrow at the earliest and a year on at the latest
      await pressIn(tester, 'prices-ran-day');
      expect(
        (calendar(tester).firstDate, calendar(tester).lastDate, calendar(tester).initialDate),
        (DateTime(2026, 12, 12), DateTime(2027, 12, 11), DateTime(2026, 12, 12)),
      );
      expect(calendar(tester).helpText, 'These prices start on');
      await pickOn(tester, 24);
      expect(says(tester, 'prices-ran-day'), 'Thu, Dec 24');
      expect(says(tester, 'prices-ran-last'), 'Until Fri, Dec 25');
      expect(enabled(tester, 'prices-ran-last'), isTrue);
      expect(enabled(tester, 'prices-ran-keep'), isTrue);
      expect(t.hub.pricesKept, isEmpty, reason: 'nothing is kept before Keep');
    });

    testWidgets('keeps exactly the lines shown for the days picked, with the revision they were shown against', (
      tester,
    ) async {
      // (a screen tall enough that the box of the new prices, at the top, stays laid out under the box of
      // the days: what it and the heading under it do is read there)
      final t = await pumpRan(tester, waiting: [nextWeek()], fresh: typed, size: const Size(800, 1100));
      await openBox(tester);
      await pickFirst(tester, 24);
      final box = tester.getRect(key('prices-ahead-box')), title = tester.getRect(key('prices-ahead-waiting'));
      await pressOver(tester, 'prices-ran-keep');
      expect(t.hub.pricesKept, [
        {
          'day': '2026-12-24',
          'last': '2026-12-25',
          'prices': [
            {'kind': 'size', 'id': 'WINGS:6pc', 'price': '12.95'},
            {'kind': 'size', 'id': 'GTC:quart', 'price': '29.95'},
            {'kind': 'option', 'id': 'rice:brown', 'price': '1.50'},
          ],
          'revision': 12,
        },
      ]);
      expect(t.hub.pricesKeptAuths, ['Bearer tok-admin']);
      expect(key('prices-ran-box'), findsNothing);
      expect(find.text(keptForChristmas), findsOneWidget);
      // the page behind is told what waits now, and not that its boxes were kept: they were not
      expect(counts, [1, 2]);
      expect(keptTimes, 0);
      expect(said(tester, 'prices-ahead-fresh'), 'New price for 2 sizes and 1 option');
      expect(tester.getRect(key('prices-ahead-box')), box);
      expect(tester.getRect(key('prices-ahead-waiting')), title, reason: 'nothing over the new set moved for it');
      // the new set waits in the list, open: it is what was just done
      final list = find.descendant(of: key('prices-ahead-list'), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(key('prices-ahead-set-when:101'), -200, scrollable: list);
      expect(said(tester, 'prices-ahead-set-when:101'), 'Starts Thursday, December 24');
      expect(
        said(tester, 'prices-ahead-set-ends:101'),
        'Last day Friday, December 25: after it the prices from before come back',
      );
      expect(key('prices-ahead-back:101'), findsOneWidget);
      // and what ran is listed as it was, open as it was left
      await tester.scrollUntilVisible(key(again), 200, scrollable: list);
      expect(said(tester, 'prices-ran-when:21'), 'Ran Thursday, November 26 to Friday, November 27');
      expect(enabled(tester, again), isTrue);
      expect(turning(tester, again), isFalse);
      expect(key('prices-ran-row:14'), findsOneWidget);
      expect(t.hub.pricesAheadAsks, 1, reason: 'the list was not read again for it');
    });

    testWidgets('a set of one night is kept for one night: its last day is the day it starts', (tester) async {
      final t = await pumpRan(tester);
      await openBox(tester, 14);
      expect(says(tester, 'prices-ran-last'), 'For 1 day');
      await pickFirst(tester, 31);
      expect(says(tester, 'prices-ran-day'), 'Thu, Dec 31');
      expect(says(tester, 'prices-ran-last'), 'Until Thu, Dec 31');
      await pressOver(tester, 'prices-ran-keep');
      expect(t.hub.pricesKept.single, {
        'day': '2026-12-31',
        'last': '2026-12-31',
        'prices': [
          {'kind': 'size', 'id': 'TSINGTAO:regular', 'price': '5.00'},
        ],
        'revision': 12,
      });
      expect(
        find.text(
          '1 new price waits for Thursday, December 31. Its last day is Thursday, December 31: after it the '
          'price from before comes back.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the last day can be another, and it follows the first day when that is picked again', (tester) async {
      final t = await pumpRan(tester);
      await openBox(tester);
      await pickFirst(tester, 24);
      // the last day that is set is asked about first, as under a set that waits
      await pressIn(tester, 'prices-ran-last');
      expect(key('prices-ahead-last-ask'), findsOneWidget);
      expect(said(tester, 'prices-ahead-last-says'), lastDayIsWords(DateTime(2026, 12, 25), now()));
      await pressOver(tester, 'prices-ahead-last-another');
      expect(
        (calendar(tester).firstDate, calendar(tester).initialDate, calendar(tester).lastDate),
        (DateTime(2026, 12, 24), DateTime(2026, 12, 25), DateTime(2027, 12, 11)),
      );
      await pickOn(tester, 27);
      expect(says(tester, 'prices-ran-last'), 'Until Sun, Dec 27');
      // four days now: moved to start on the 20th, they end on the 23rd
      await pickFirst(tester, 20);
      expect(says(tester, 'prices-ran-day'), 'Sun, Dec 20');
      expect(says(tester, 'prices-ran-last'), 'Until Wed, Dec 23');
      await pressOver(tester, 'prices-ran-keep');
      expect((t.hub.pricesKept.single['day'], t.hub.pricesKept.single['last']), ('2026-12-20', '2026-12-23'));
    });

    testWidgets('a set too long to end among the days that can be picked ends on the last of them', (tester) async {
      final t = await pumpRan(tester, ran: [mostOfAYear()]);
      await openBox(tester, 9);
      expect(says(tester, 'prices-ran-last'), 'For 364 days');
      await pickFirst(tester, 24);
      // 364 days from the 24th run past the last day prices can be kept for, a year from today: the hub
      // would refuse the day, so the box does not offer it
      expect(says(tester, 'prices-ran-last'), 'Until Sat, Dec 11, 2027');
      await pressOver(tester, 'prices-ran-keep');
      expect((t.hub.pricesKept.single['day'], t.hub.pricesKept.single['last']), ('2026-12-24', '2027-12-11'));
    });

    testWidgets('a read of the list that was out while they were kept does not put the list back', (tester) async {
      final t = await pumpRan(tester);
      await openBox(tester);
      await pickFirst(tester, 24);
      // a read of the list is out, and the hub is slow to answer it (the button lies under the box: it is
      // pressed as it would have been just before the box came up)
      final held = t.hub.pricesAheadHeld = Completer<void>();
      tester.widget<IconButton>(key('prices-ahead-refresh')).onPressed!();
      await tester.pump();
      expect(tester.widget<IconButton>(key('prices-ahead-refresh')).onPressed, isNull, reason: 'it is being read');
      final asked = t.hub.pricesAheadAsks;
      await pressOver(tester, 'prices-ran-keep');
      expect(t.hub.pricesKept, hasLength(1));
      expect(t.hub.pricesAheadAsks, asked, reason: 'the read is still out');
      final kept = t.hub.pricesAhead!.single['id'] as int;
      expect(key('prices-ahead-set:$kept'), findsOneWidget);
      // the answer to the read says what was true when it was asked for: nothing waited
      t.hub
        ..pricesAhead = []
        ..pricesAheadHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(key('prices-ahead-set:$kept'), findsOneWidget, reason: 'what was kept since is what is true');
      expect(key('prices-ahead-none'), findsNothing);
      expect(tester.widget<IconButton>(key('prices-ahead-refresh')).onPressed, isNotNull);
    });

    testWidgets('with no last day the prices are kept to stay, and say so', (tester) async {
      final t = await pumpRan(tester);
      await openBox(tester);
      await pickFirst(tester, 24);
      await pressIn(tester, 'prices-ran-last');
      await pressOver(tester, 'prices-ahead-last-none');
      expect(says(tester, 'prices-ran-last'), pricesAheadNoLast);
      expect(find.byType(DatePickerDialog), findsNothing);
      // the first day picked again leaves it at none
      await pickFirst(tester, 22);
      expect(says(tester, 'prices-ran-last'), pricesAheadNoLast);
      // and a last day can be picked again, straight on the calendar
      await pressIn(tester, 'prices-ran-last');
      expect(key('prices-ahead-last-ask'), findsNothing);
      expect(calendar(tester).firstDate, DateTime(2026, 12, 22));
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      expect(says(tester, 'prices-ran-last'), pricesAheadNoLast);
      await pressOver(tester, 'prices-ran-keep');
      expect(t.hub.pricesKept.single.containsKey('last'), isFalse);
      expect(t.hub.pricesKept.single['day'], '2026-12-22');
      expect(
        find.text('3 new prices wait for Tuesday, December 22. Until then everything rings as it does now.'),
        findsOneWidget,
      );
    });

    testWidgets('a calendar or a box closed without a day changes nothing, and Cancel keeps nothing', (tester) async {
      final t = await pumpRan(tester);
      await openBox(tester);
      await pressIn(tester, 'prices-ran-day');
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      expect(says(tester, 'prices-ran-day'), 'Pick the day');
      expect(says(tester, 'prices-ran-last'), 'For 2 days');
      await pickFirst(tester, 24);
      await pressIn(tester, 'prices-ran-last');
      await tester.tap(find.descendant(of: key('prices-ahead-last-ask'), matching: find.text('Cancel')));
      await tester.pumpAndSettle();
      expect(says(tester, 'prices-ran-last'), 'Until Fri, Dec 25');
      await tester.tap(find.descendant(of: key('prices-ran-box'), matching: find.text('Cancel')));
      await tester.pumpAndSettle();
      expect(key('prices-ran-box'), findsNothing);
      expect(t.hub.pricesKept, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
      // opened again, the box starts over: no day of the time before is in it
      await press(tester, again);
      expect(says(tester, 'prices-ran-day'), 'Pick the day');
      expect(enabled(tester, 'prices-ran-keep'), isFalse);
    });

    for (final (size, scale) in const [(Size(800, 1000), 1.0), (Size(360, 740), 1.3), (Size(320, 568), 1.0)]) {
      testWidgets('picking the days moves nothing in the box on a screen of ${size.width.toInt()} at type $scale', (
        tester,
      ) async {
        await pumpRan(tester, size: size, scale: scale);
        await openBox(tester);
        expect(tester.takeException(), isNull);
        // What the box holds, each thing by where it stands under the words: on a small phone the words, the
        // two buttons and the name scroll inside the box, which itself stays where it is. (Taken from where
        // the words stand, a place is a difference of two numbers: it is read to the hundredth of a pixel.)
        const names = ['prices-ran-box-says', 'prices-ran-day', 'prices-ran-last', 'prices-ran-name'];
        double near(double one) => (one * 100).roundToDouble() / 100;
        List<Rect> where() {
          final from = tester.getTopLeft(key('prices-ran-box-says'));
          return [
            tester.getRect(key('prices-ran-box')),
            tester.getRect(key('prices-ran-keep')),
            for (final name in names)
              switch (tester.getRect(key(name)).shift(-from)) {
                final at => Rect.fromLTRB(near(at.left), near(at.top), near(at.right), near(at.bottom)),
              },
          ];
        }

        final before = where();
        // each button is as wide as the words over it, whatever day it says
        final words = tester.getRect(key('prices-ran-box-says'));
        for (final name in ['prices-ran-day', 'prices-ran-last']) {
          expect((tester.getRect(key(name)).left, tester.getRect(key(name)).right), (words.left, words.right));
          expect(tester.getRect(key(name)).left, greaterThanOrEqualTo(0), reason: name);
          expect(tester.getRect(key(name)).right, lessThanOrEqualTo(size.width), reason: name);
        }
        await pickFirst(tester, 24);
        expect(where(), before);
        await pressIn(tester, 'prices-ran-last');
        await pressOver(tester, 'prices-ahead-last-none');
        expect(where(), before);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('while the hub is asked the wheel turns on that button alone, and nothing moves', (tester) async {
      final held = Completer<void>();
      final t = await pumpRan(tester, fresh: typed);
      await press(tester, 'prices-ran-row:14');
      await openBox(tester);
      await pickFirst(tester, 24);
      t.hub.pricesKeptHeld = held;
      await tester.tap(key('prices-ran-keep'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500)); // (the box is gone)
      expect(key('prices-ran-box'), findsNothing);
      expect(turning(tester, again), isTrue);
      expect(enabled(tester, again), isFalse);
      // no other is kept meanwhile, here or in the box of the new prices, and no wheel turns there
      expect(enabled(tester, 'prices-ran-again:14'), isFalse);
      expect(turning(tester, 'prices-ran-again:14'), isFalse);
      final list = find.descendant(of: key('prices-ahead-list'), matching: find.byType(Scrollable)).first;
      final rect = tester.getRect(key(again));
      await tester.scrollUntilVisible(key('prices-ahead-keep'), -200, scrollable: list);
      await tester.pump();
      expect(enabled(tester, 'prices-ahead-day'), isFalse);
      expect(enabled(tester, 'prices-ahead-keep'), isFalse);
      expect(turning(tester, 'prices-ahead-keep'), isFalse);
      expect(t.hub.pricesKept, isEmpty);
      await tester.scrollUntilVisible(key(again), 200, scrollable: list);
      await tester.pump();
      expect(tester.getRect(key(again)).size, rect.size, reason: 'the wheel turns where the sign was');
      t.hub.pricesKeptHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(t.hub.pricesKept, hasLength(1));
      expect(find.text(keptForChristmas), findsOneWidget);
      expect(keptTimes, 0);
    });

    testWidgets('prices typed in the boxes are still kept with their own revision and their own wheel', (tester) async {
      final held = Completer<void>();
      final t = await pumpRan(tester, fresh: typed);
      await tester.tap(key('prices-ahead-day'));
      await tester.pumpAndSettle();
      await pickOn(tester, 15);
      t.hub.pricesKeptHeld = held;
      await tester.tap(key('prices-ahead-keep'));
      await tester.pump();
      expect(turning(tester, 'prices-ahead-keep'), isTrue);
      t.hub.pricesKeptHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect((t.hub.pricesKept.single['day'], t.hub.pricesKept.single['revision']), ('2026-12-15', 7));
      expect(keptTimes, 1);
      // what ran is still listed under what waits now
      await press(tester, ranRow);
      expect(enabled(tester, again), isTrue);
    });
  });

  group('what the hub refuses', () {
    testWidgets('a menu saved since the list was read: nothing is kept, and the list is read again', (tester) async {
      final t = await pumpRan(tester, hub: (hub) => hub.pricesStaleChecked = true);
      await openBox(tester);
      await pickFirst(tester, 24);
      // the wings were saved at $10.95 at another terminal meanwhile: the menu is at another revision
      t.hub
        ..pricesRevision = 13
        ..pricesRan = [
          {
            ...thanksgiving(),
            'sizes': [
              {'id': 'WINGS:6pc', ...size('Appetizers', 'Chicken Wings', '6 pieces', '10.95', '12.95')},
              {'id': 'GTC:quart', ...size("Chef's Specials", "General Tso's Chicken", 'Quart', '24.95', '29.95')},
            ],
          },
        ];
      await pressOver(tester, 'prices-ran-keep');
      expect(find.descendant(of: key('prices-ahead-refused'), matching: find.text('Not kept')), findsOneWidget);
      expect(said(tester, 'prices-ahead-refused-words'), pricesRanStale);
      expect(t.hub.pricesKept, isEmpty);
      expect(t.hub.pricesAheadAsks, 2, reason: 'read again at once, as the words say');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      // the list says the menu's price of now, and kept again it goes with the revision of that list
      expect(rows(tester), contains(('Chicken Wings, 6 pieces', r'$10.95 to $12.95')));
      expect(enabled(tester, again), isTrue);
      expect(turning(tester, again), isFalse);
      await press(tester, again);
      await pickFirst(tester, 24);
      await pressOver(tester, 'prices-ran-keep');
      expect(t.hub.pricesKept.single['revision'], 13);
      expect(find.text(keptForChristmas), findsOneWidget);
    });

    testWidgets('prices that wait already are said in the hub\'s own words, and the list stays as it is', (
      tester,
    ) async {
      const words =
          'Chicken Wings, 6 pieces and 2 more already have a new price that waits for December 24. Take those '
          'prices back first, then keep these.';
      final t = await pumpRan(
        tester,
        hub: (hub) => hub.refusePricesKept = (409, {'error': 'already_waits', 'message': words}),
      );
      await openBox(tester);
      await pickFirst(tester, 24);
      await pressOver(tester, 'prices-ran-keep');
      expect(said(tester, 'prices-ahead-refused-words'), words);
      expect(t.hub.pricesAheadAsks, 1);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(enabled(tester, again), isTrue);
      expect(counts, [0]);
    });

    testWidgets('a day that will not do is said as the hub says it', (tester) async {
      await pumpRan(
        tester,
        hub: (hub) => hub.refusePricesKept = (422, {'error': 'bad_day', 'message': 'Pick a day after today.'}),
      );
      await openBox(tester);
      await pickFirst(tester, 24);
      await pressOver(tester, 'prices-ran-keep');
      expect(said(tester, 'prices-ahead-refused-words'), 'Pick a day after today.');
    });

    testWidgets('a hub that took them and did not answer is not asked twice blindly', (tester) async {
      final t = await pumpRan(tester, hub: (hub) => hub.pricesKeptDeaf = true);
      await openBox(tester);
      await pickFirst(tester, 24);
      await pressOver(tester, 'prices-ran-keep');
      expect(said(tester, 'prices-ahead-refused-words'), pricesAheadUnsure);
      expect(t.hub.pricesKept, hasLength(1), reason: 'sent once, not again to be sure');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      // the list is read again at once, and shows what the hub did keep
      expect(t.hub.pricesAheadAsks, 2);
      expect(counts.last, 1);
      expect(key('prices-ahead-set:101'), findsOneWidget);
    });

    testWidgets('a hub that does not answer keeps nothing, and says so', (tester) async {
      final t = await pumpRan(tester);
      await openBox(tester);
      await pickFirst(tester, 24);
      t.hub.down = true;
      await pressOver(tester, 'prices-ran-keep');
      expect(said(tester, 'prices-ahead-refused-words'), 'The hub is not answering: nothing was kept.');
      t.hub.down = false;
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(enabled(tester, again), isTrue);
      expect(turning(tester, again), isFalse);
    });

    testWidgets('where the hour is over the PIN is asked for once, and the same prices go with the new session', (
      tester,
    ) async {
      var session = 'tok-admin';
      var asked = 0;
      final t = await pumpRan(
        tester,
        token: () => session,
        signIn: () async {
          asked++;
          session = 'tok-admin';
          return true;
        },
      );
      await openBox(tester);
      await pickFirst(tester, 24);
      session = 'tok-old';
      t.hub.expiredTokens.add('tok-old');
      await pressOver(tester, 'prices-ran-keep');
      expect(asked, 1);
      expect(t.hub.pricesKeptAuths, ['Bearer tok-old', 'Bearer tok-admin']);
      expect((t.hub.pricesKept.single['day'], t.hub.pricesKept.single['revision']), ('2026-12-24', 12));
      expect(key('prices-ahead-refused'), findsNothing);
      expect(find.text(keptForChristmas), findsOneWidget);
    });

    testWidgets('where nobody signs in again the screen says the hour is over, and keeps nothing', (tester) async {
      final t = await pumpRan(tester, signIn: () async => false);
      await openBox(tester);
      await pickFirst(tester, 24);
      t.hub.expiredTokens.add('tok-admin');
      await pressOver(tester, 'prices-ran-keep');
      expect(said(tester, 'prices-ahead-refused-words'), pricesAheadHourOver);
      expect(t.hub.pricesKept, isEmpty);
    });
  });

  group('after something else was done to what waits', () {
    testWidgets('a set taken back or changed leaves what ran listed as it was', (tester) async {
      final t = await pumpRan(tester, waiting: [nextWeek()]);
      await press(tester, ranRow);
      final shown = rows(tester);
      // the day of the set that waits is moved: the hub's answer names what waits alone
      await press(tester, 'prices-ahead-move:5');
      await pickOn(tester, 21);
      expect(t.hub.pricesChanged, hasLength(1));
      await tester.scrollUntilVisible(
        key(again),
        200,
        scrollable: find.descendant(of: key('prices-ahead-list'), matching: find.byType(Scrollable)).first,
      );
      expect(rows(tester), shown);
      expect(enabled(tester, again), isTrue);
      // and it is taken back
      await press(tester, 'prices-ahead-back:5');
      await pressOver(tester, 'prices-ahead-back-yes');
      expect(t.hub.pricesTakenBack, [5]);
      expect(said(tester, 'prices-ahead-none'), 'No prices wait for a day.');
      expect(said(tester, 'prices-ran-when:21'), 'Ran Thursday, November 26 to Friday, November 27');
      expect(enabled(tester, again), isTrue);
      // kept again after the two, it still goes with the revision the list was read at
      await press(tester, again);
      await pickFirst(tester, 24);
      await pressOver(tester, 'prices-ran-keep');
      expect(t.hub.pricesKept.single['revision'], 12);
    });

    testWidgets('read again, the list says what the hub lists then: a stretch that ended since is there', (
      tester,
    ) async {
      final t = await pumpRan(tester, ran: [halloween()]);
      expect(key(ranRow), findsNothing);
      t.hub.pricesRan = [thanksgiving(), halloween()];
      await tester.tap(key('prices-ahead-refresh'));
      await tester.pumpAndSettle();
      expect(key(ranRow), findsOneWidget);
      // and a hub that lists none any more has no such part
      t.hub.pricesRan = [];
      await tester.tap(key('prices-ahead-refresh'));
      await tester.pumpAndSettle();
      expect(key('prices-ran'), findsNothing);
    });
  });

  group('what ran reads otherwise since, at another terminal', () {
    Future<(LiveHub, Terminal)> liveList(WidgetTester tester, List<Map<String, dynamic>> ran) async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(
        device: 't1',
        endpoints: ['http://hub:8000'],
        prefs: await SharedPreferences.getInstance(),
      );
      final hub = Hub()
        ..pricesAhead = []
        ..pricesRan = [...ran];
      final live = LiveHub(hub);
      final api = PosApi(settings, client: live.client);
      final t = await terminal(tester);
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
      return (live, Terminal(hub, api, t.outbox, t.photos, t.session, settings));
    }

    Future<void> told(WidgetTester tester, LiveHub live) async {
      live.changed(topics: ['menu']);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
    }

    Future<void> finish(WidgetTester tester, LiveHub live, Terminal t) async {
      await tester.pumpWidget(const SizedBox());
      live.close();
      t.api.dispose();
      await tester.pump();
    }

    bool marked(WidgetTester tester) => tester.widget<Badge>(key('prices-ahead-news')).isLabelVisible;

    testWidgets('a price saved by hand is a mark on Read again: the list moves only when that is pressed', (
      tester,
    ) async {
      final (live, t) = await liveList(tester, [thanksgiving()]);
      await press(tester, ranRow);
      expect(marked(tester), isFalse);
      final before = [
        for (final name in [ranRow, again]) tester.getRect(key(name)),
      ];
      // the quart was saved at the price of those days: it is not listed any more
      t.hub.pricesRan = [
        {
          ...thanksgiving(),
          'up': 2,
          'sizes': [
            {'id': 'WINGS:6pc', ...size('Appetizers', 'Chicken Wings', '6 pieces', '9.95', '12.95')},
          ],
        },
      ];
      await told(tester, live);
      expect(marked(tester), isTrue);
      expect(rows(tester), hasLength(3), reason: 'the list is as it was');
      expect([
        for (final name in [ranRow, again]) tester.getRect(key(name)),
      ], before);
      await tester.tap(key('prices-ahead-refresh'));
      await tester.pumpAndSettle();
      expect(marked(tester), isFalse);
      expect(rows(tester), [('Chicken Wings, 6 pieces', r'$9.95 to $12.95'), ('Brown rice', r'$1.00 to $1.50')]);
      expect(said(tester, 'prices-ran-says:21'), 'Kept Nov 20 by Mike · If kept again: 2 prices go up');
      expect(
        said(tester, 'prices-ran-gone:21'),
        '1 of its 3 prices is not listed: the menu has that price already, or what it was for is gone from the '
        'menu.',
      );
      await finish(tester, live, t);
    });

    testWidgets('another stretch that is over is news too, and a change that changed nothing of them is none', (
      tester,
    ) async {
      final (live, t) = await liveList(tester, [halloween()]);
      await told(tester, live);
      expect(marked(tester), isFalse);
      t.hub.pricesRan = [thanksgiving(), halloween()];
      await told(tester, live);
      expect(marked(tester), isTrue);
      expect(key(ranRow), findsNothing, reason: 'the list is as it was until it is read again');
      // back to what the screen shows: the mark goes, as nothing is news any more
      t.hub.pricesRan = [halloween()];
      await told(tester, live);
      expect(marked(tester), isFalse);
      // how many prices one had is part of what it says
      t.hub.pricesRan = [
        {...halloween(), 'of': 5},
      ];
      await told(tester, live);
      expect(marked(tester), isTrue);
      await finish(tester, live, t);
    });
  });

  group('small screens', () {
    for (final (size, scale) in const [
      (Size(320, 568), 1.0),
      (Size(360, 740), 1.0),
      (Size(360, 740), 1.3),
      (Size(768, 1024), 1.0),
      (Size(1400, 1000), 1.0),
    ]) {
      testWidgets('nothing runs off a screen of ${size.width.toInt()} at type $scale', (tester) async {
        await pumpRan(tester, waiting: [nextWeek()], size: size, scale: scale);
        expect(tester.takeException(), isNull);
        final list = find.descendant(of: key('prices-ahead-list'), matching: find.byType(Scrollable)).first;
        for (final id in [21, 14, 2]) {
          await tester.scrollUntilVisible(key('prices-ran-row:$id'), 120, scrollable: list);
          await press(tester, 'prices-ran-row:$id');
          expect(tester.takeException(), isNull);
          await tester.scrollUntilVisible(key('prices-ran-again:$id'), 120, scrollable: list);
          for (final name in [
            'prices-ran-row:$id',
            'prices-ran-when:$id',
            'prices-ran-says:$id',
            'prices-ran-again:$id',
          ]) {
            final rect = tester.getRect(key(name));
            expect(rect.left, greaterThanOrEqualTo(0), reason: name);
            expect(rect.right, lessThanOrEqualTo(size.width), reason: name);
          }
          // the words of a set are whole, under one another
          expect(
            tester.getRect(key('prices-ran-says:$id')).top,
            greaterThanOrEqualTo(tester.getRect(key('prices-ran-when:$id')).bottom),
          );
        }
        for (final line in tester.widgetList<ReportLine>(find.byType(ReportLine))) {
          final rect = tester.getRect(find.byWidget(line));
          expect(rect.right, lessThanOrEqualTo(size.width), reason: line.words);
        }
        // the box of the days fits, and so does the calendar over it
        await press(tester, again);
        expect(tester.takeException(), isNull);
        final box = tester.getRect(key('prices-ran-box'));
        expect(box.left, greaterThanOrEqualTo(0));
        expect(box.right, lessThanOrEqualTo(size.width));
        expect(box.bottom, lessThanOrEqualTo(size.height));
        expect(tester.getRect(key('prices-ran-keep')).bottom, lessThanOrEqualTo(size.height));
        await pressIn(tester, 'prices-ran-day');
        expect(tester.takeException(), isNull);
        expect(find.byType(DatePickerDialog), findsOneWidget);
      });
    }
  });
}
