import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/price_changes.dart';
import 'package:pos_app/prices_ahead.dart';
import 'package:pos_app/screens/price_changes_screen.dart';
import 'package:pos_app/screens/prices_ahead_end.dart';
import 'package:pos_app/screens/prices_ahead_screen.dart';
import 'package:pos_app/screens/span_report.dart' show ReportLine;
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'price_changes_test.dart' show option, saved, size;
import 'prices_ahead_again_test.dart' show turning;
import 'prices_ahead_change_test.dart' show nextWeek, press, pressOver;
import 'prices_ahead_last_day_test.dart' show eve;
import 'prices_ahead_name_test.dart' show bring, heading;
import 'prices_ahead_test.dart' show enabled, key, now, pumpEditor, said, theme, waits;
import 'prices_page_test.dart' as page;

/// Ending holiday prices early (docs/prices-ahead.md, "End holiday prices early"): while a stretch of days
/// runs, the prices from before wait as a set to come back after its last day, and "End now" under that
/// set has the hub put them on the menu at once. The hub does it and refuses what it must
/// (`backend/tests/menu/test_prices_ahead_now.py`); these tests are about the app: where the button
/// stands, that a box lists every price before anything is asked of the hub, that the hub is told exactly
/// what the box listed, what the screen says of each answer, that nothing is ended while the editor behind
/// holds changes nobody saved, what the log of saves says, and that nothing on the screen moves by itself.
///
/// The clock stands at Friday, December 11, 2026 (`now`): Restaurant Week began yesterday and would run to
/// Sunday the 13th.

const week = 'Restaurant Week';

/// What the hub kept by itself as Restaurant Week began: the three prices from before, to come back on
/// Monday the 14th. [wings] is what the wings come back to.
Map<String, dynamic> weekBack({String? name = week, String wings = '9.95'}) => {
  ...waits(
    9,
    '2026-12-14',
    at: '2026-12-01T15:00:00',
    sizes: [
      {'id': 'WINGS:6pc', ...size('Appetizers', 'Chicken Wings', '6 pieces', '7.95', wings)},
      {'id': 'GTC:quart', ...size("Chef's Specials", "General Tso's Chicken", 'Quart', '19.95', '24.95')},
    ],
    options: [
      {'id': 'rice:brown', ...option('Choice of rice', 'Brown rice', '0.50', '1.00')},
    ],
  ),
  'last': null,
  'back_from': '2026-12-10',
  'name': name,
};

/// Restaurant Week itself as the hub lists it among what ran once it is ended today: its last day is
/// today, and its prices are held against the menu that has the prices from before again.
Map<String, dynamic> weekRan() => {
  ...waits(
    4,
    '2026-12-10',
    at: '2026-12-01T15:00:00',
    sizes: [
      {'id': 'WINGS:6pc', ...size('Appetizers', 'Chicken Wings', '6 pieces', '9.95', '7.95')},
      {'id': 'GTC:quart', ...size("Chef's Specials", "General Tso's Chicken", 'Quart', '24.95', '19.95')},
    ],
    options: [
      {'id': 'rice:brown', ...option('Choice of rice', 'Brown rice', '1.00', '0.50')},
    ],
  ),
  'last': '2026-12-11',
  'back_from': null,
  'name': week,
  'of': 3,
};

/// The prices that come back after a stretch that changed [count] dishes.
Map<String, dynamic> longBack(int count) => {
  ...waits(
    9,
    '2026-12-14',
    sizes: [
      for (var n = 0; n < count; n++)
        {'id': 'DISH$n:regular', ...size('Dinner', 'Dish number $n of the dinner menu', null, '10.00', '12.00')},
    ],
  ),
  'last': null,
  'back_from': '2026-12-10',
  'name': week,
};

/// The words of the three prices as the box and the list say them.
const weekLines = [
  ('Chicken Wings, 6 pieces', r'$7.95 to $9.95'),
  ("General Tso's Chicken, Quart", r'$19.95 to $24.95'),
  ('Brown rice', r'$0.50 to $1.00'),
];

/// What the hub is told of them.
const weekShown = [
  {'kind': 'size', 'id': 'WINGS:6pc', 'price': '9.95'},
  {'kind': 'size', 'id': 'GTC:quart', 'price': '24.95'},
  {'kind': 'option', 'id': 'rice:brown', 'price': '1.00'},
];

const endedWords = 'Ended: the 3 prices from before are back on the menu.';
const startedWords =
    'Those prices started already: they are on the menu now. To change one, type it in its box and press Save.';

/// How often the screen said that a stretch was ended, since it was pumped.
int endedTimes = 0;

/// The screen on a hub where Restaurant Week runs: [waiting] waits (the prices that come back alone, when
/// left out), [ran] ran (null: a hub from before it listed that, and the menu's revision), and the list
/// says the menu's revision is 12. The editor behind read the menu at 7.
Future<Terminal> pumpRunning(
  WidgetTester tester, {
  List<Map<String, dynamic>>? waiting,
  List<Map<String, dynamic>>? ran = const [],
  Size size = const Size(800, 1000),
  double scale = 1,
  void Function(Hub hub)? hub,
  String Function()? token,
  Future<bool> Function()? signIn,
  bool Function()? unsaved,
}) async {
  final t = await terminal(tester);
  t.hub
    ..pricesAhead = [
      ...(waiting ?? [weekBack()]),
    ]
    ..pricesRan = ran == null ? null : [...ran]
    ..pricesRevision = 12;
  hub?.call(t.hub);
  tester.view.physicalSize = size;
  endedTimes = 0;
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: PricesAheadScreen(
        api: t.api,
        token: token ?? () => 'tok-admin',
        signIn: signIn,
        revision: 7,
        unsaved: unsaved,
        onEnded: () => endedTimes++,
        now: now,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

/// Opens the box of "End now" under the set [id].
Future<void> openEnd(WidgetTester tester, [int id = 9]) => press(tester, 'prices-ahead-now:$id');

/// Ends the set [id]: the box opened, "End now" pressed in it.
Future<void> end(WidgetTester tester, [int id = 9]) async {
  await openEnd(tester, id);
  await pressOver(tester, 'prices-end-yes');
}

/// What [hub] was asked to end, in order: the number of each set and the body that came with it.
List<List<Object?>> endings(Hub hub) => [
  for (final (id, body) in hub.pricesEnded) [id, body],
];

/// Every price the box lists, top to bottom: what it is of, and from what to what.
List<(String, String)> boxLines(WidgetTester tester) => [
  for (final line in tester.widgetList<ReportLine>(
    find.descendant(of: key('prices-end-box'), matching: find.byType(ReportLine)),
  ))
    (line.words, line.amount),
];

/// What a box that says something was not done is headed with and says, then closed.
Future<(String, String)> refused(WidgetTester tester) async {
  final title = tester.widget<Text>(
    find.descendant(of: key('prices-ahead-refused'), matching: find.bySubtype<Text>()).first,
  );
  final words = said(tester, 'prices-ahead-refused-words');
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
  return (title.data!, words);
}

ApiException answered(int? status, {Object? detail, bool unsure = false}) => ApiException(
  status == null ? hubAway : 'failed',
  status: status,
  detail: detail is Map<String, dynamic> ? detail : null,
  said: detail,
  unsure: unsure,
);

void main() {
  group('what the app reads and says of an early end', () {
    test('what a set showed is every size and option it lists, at the price each will have', () {
      final set = PricesAheadSet.fromJson(weekBack());
      expect([for (final price in set.shown) price.toJson()], weekShown);
      expect(set.count, 3);
    });

    test('a line the hub did not name is none of what was shown, and a set kept again sends the same', () {
      final set = PricesAheadSet.fromJson({
        ...weekBack(),
        'sizes': [
          size('Appetizers', 'Chicken Wings', '6 pieces', '7.95', '9.95'),
          {'id': 'GTC:quart', ...size("Chef's Specials", "General Tso's Chicken", 'Quart', '19.95', '24.95')},
        ],
        'options': [option('Choice of rice', 'Brown rice', '0.50', '1.00')],
      });
      expect([for (final price in set.shown) price.toJson()], [weekShown[1]]);
      final ran = PricesThatRan(PricesAheadSet.fromJson(weekRan()), of: 3);
      expect(
        [for (final price in ran.prices) price.toJson()],
        [
          {'kind': 'size', 'id': 'WINGS:6pc', 'price': '7.95'},
          {'kind': 'size', 'id': 'GTC:quart', 'price': '19.95'},
          {'kind': 'option', 'id': 'rice:brown', 'price': '0.50'},
        ],
      );
    });

    test('the box says what ends, how many prices are back and on what day they would have been', () {
      final at = now();
      expect(
        endNowWords(PricesAheadSet.fromJson(weekBack()), at),
        'Restaurant Week ends now. The 3 prices below are back on the menu at once, not on Monday, December 14. '
        'What is rung already keeps its price.',
      );
      expect(
        endNowWords(PricesAheadSet.fromJson(weekBack(name: null)), at),
        'The prices that started Thursday, December 10 end now. The 3 prices below are back on the menu at once, '
        'not on Monday, December 14. What is rung already keeps its price.',
      );
      final one = PricesAheadSet.fromJson({
        ...weekBack(),
        'day': '2027-01-02',
        'options': <Object>[],
        'sizes': [
          {'id': 'WINGS:6pc', ...size('Appetizers', 'Chicken Wings', '6 pieces', '7.95', '9.95')},
        ],
      });
      expect(
        endNowWords(one, at),
        'Restaurant Week ends now. The 1 price below is back on the menu at once, not on Saturday, January 2, 2027. '
        'What is rung already keeps its price.',
      );
    });

    test('what is said once they are ended counts the prices', () {
      expect(endedSaid(3), endedWords);
      expect(endedSaid(1), 'Ended: the 1 price from before is back on the menu.');
    });

    test('the answer to an end is the list from then on, with what ran and the revision it says', () {
      final read = PricesAhead.fromJson({
        'waiting': [weekBack()],
        'ran': <Object>[],
        'revision': 12,
      });
      final answer = PricesAhead.fromJson({
        'ended': 9,
        'waiting': <Object>[],
        'ran': [weekRan()],
        'revision': 13,
      });
      final after = answer.after(read);
      expect(after.waiting, isEmpty);
      expect([for (final ran in after.ran!) ran.set.id], [4]);
      expect(after.revision, 13);
    });

    test('each refusal of the hub has its words', () {
      String words(ApiException err) => notEnded(err, hourOver: 'the hour is over');
      const gone = {'error': 'no_such_set', 'message': 'Those prices do not wait any more.'};
      expect(words(answered(401)), 'the hour is over');
      expect(words(answered(403)), 'the hour is over');
      expect(words(answered(404, detail: 'Not Found')), pricesEndOldHub);
      expect(words(answered(404, detail: gone)), 'Those prices do not wait any more.');
      expect(words(answered(405, detail: 'Method Not Allowed')), pricesEndOldHub);
      expect(words(answered(409, detail: {'error': 'stale', 'revision': 13})), pricesEndStale);
      expect(words(answered(409, detail: {'error': 'started', 'message': startedWords})), startedWords);
      expect(words(answered(422, detail: {'error': 'nothing_new', 'message': 'Nothing to end.'})), 'Nothing to end.');
      expect(words(answered(null, unsure: true)), pricesEndUnsure);
      expect(words(answered(200, unsure: true)), pricesEndUnsure); // it said yes, in words this app cannot read
      expect(words(answered(null)), 'The hub is not answering: nothing was ended.');
      expect(words(answered(500)), 'The hub refused.');
    });

    test('the list is read again where the hub says something else, and not of an older hub', () {
      const gone = {'error': 'no_such_set', 'message': 'Those prices do not wait any more.'};
      expect(endReadsAgain(answered(409, detail: {'error': 'stale'})), isTrue);
      expect(endReadsAgain(answered(422, detail: {'error': 'nothing_new', 'message': 'x'})), isTrue);
      expect(endReadsAgain(answered(404, detail: gone)), isTrue);
      expect(endReadsAgain(answered(null, unsure: true)), isTrue);
      expect(endReadsAgain(answered(404, detail: 'Not Found')), isFalse);
      expect(endReadsAgain(answered(405)), isFalse);
      expect(endReadsAgain(answered(401)), isFalse);
      expect(endReadsAgain(answered(null)), isFalse);
    });

    test('a save that ended a stretch at a press says who pressed, and the name first', () {
      final at = DateTime(2026, 12, 11, 19);
      Map<String, dynamic> one({bool? early, String? backFrom = '2026-12-10', String? name, String by = 'Holly'}) => {
        ...saved(31, '2026-12-11T18:30:00', by: by, sizes: [size('Drinks', 'Tsingtao', null, '6.50', '7.25')]),
        'ahead': '2026-12-01T15:00:00',
        'ahead_back_from': backFrom,
        'ahead_early': ?early,
        'ahead_name': name,
      };
      String words(Map<String, dynamic> json) => savedByWords(PriceSave.fromJson(json), at);

      expect(PriceSave.fromJson(one(early: true)).aheadEarly, isTrue);
      expect(PriceSave.fromJson(one(early: false)).aheadEarly, isFalse);
      expect(PriceSave.fromJson(one()).aheadEarly, isFalse, reason: 'a hub from before says nothing of it');
      expect(words(one(early: true)), 'Ended early by Holly: back after the prices that started yesterday');
      expect(
        words(one(early: true, name: week)),
        'Restaurant Week · Ended early by Holly: back after the prices that started yesterday',
      );
      expect(
        words(one(early: true, backFrom: '2026-12-05')),
        'Ended early by Holly: back after the prices that started on Dec 5',
      );
      // a stretch that ended on its last day is the hub's own doing, in the name of whoever kept it
      expect(
        words(one(early: false, by: 'Mike')),
        'Back after the prices that started yesterday: kept by Mike on Dec 1',
      );
      expect(words(one(by: 'Mike')), 'Back after the prices that started yesterday: kept by Mike on Dec 1');
      // (and a start that says it was early ended nothing: it is said as prices started at a press)
      expect(
        words(one(early: true, backFrom: null, by: 'Mike')),
        'Started early by Mike: kept on Dec 1 for a later day',
      );
    });
  });

  group('"End now", in the list of what waits', () {
    testWidgets('stands under the prices that come back where "Last day" stands under other sets', (tester) async {
      await pumpRunning(tester, waiting: [weekBack(), eve()]);
      // where a button stands as the row of buttons is read: the line it is on, then how far in
      bool before(String one, String other) {
        final a = tester.getRect(key(one)), b = tester.getRect(key(other));
        return a.top < b.top || (a.top == b.top && a.left < b.left);
      }

      expect(heading(tester, 9), 'Restaurant Week · Prices come back Monday, December 14');
      expect(
        tester.widget<Text>(find.descendant(of: key('prices-ahead-now:9'), matching: find.bySubtype<Text>())).data,
        'End now',
      );
      expect(enabled(tester, 'prices-ahead-now:9'), isTrue);
      expect(key('prices-ahead-last:9'), findsNothing);
      expect(before('prices-ahead-move:9', 'prices-ahead-now:9'), isTrue);
      expect(before('prices-ahead-now:9', 'prices-ahead-name:9'), isTrue);
      expect(before('prices-ahead-name:9', 'prices-ahead-back:9'), isTrue);
      // prices that wait for their first day end nothing: they have a last day, and no "End now"
      await press(tester, 'prices-ahead-set-row:7');
      await bring(tester, 'prices-ahead-back:7');
      expect(key('prices-ahead-last:7'), findsOneWidget);
      expect(key('prices-ahead-now:7'), findsNothing);
    });

    testWidgets('is off under a set of which no price would be another: there is nothing to end', (tester) async {
      await pumpRunning(
        tester,
        waiting: [
          {...weekBack(), 'sizes': <Object>[], 'options': <Object>[], 'up': 0, 'down': 0},
        ],
      );
      expect(enabled(tester, 'prices-ahead-now:9'), isFalse);
      expect(enabled(tester, 'prices-ahead-back:9'), isTrue);
    });

    testWidgets('is off while the set is taken back', (tester) async {
      final held = Completer<void>();
      final t = await pumpRunning(tester, hub: (hub) => hub.pricesBackHeld = held);
      await press(tester, 'prices-ahead-back:9');
      await tester.tap(key('prices-ahead-back-yes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(enabled(tester, 'prices-ahead-now:9'), isFalse);
      t.hub.pricesBackHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(t.hub.pricesTakenBack, [9]);
      expect(t.hub.pricesEndedAuths, isEmpty);
    });
  });

  group('the box of "End now"', () {
    testWidgets('lists every price that comes back under its heading, before the hub is asked for anything', (
      tester,
    ) async {
      final t = await pumpRunning(tester);
      final asks = t.hub.pricesAheadAsks;
      await openEnd(tester);
      expect(find.descendant(of: key('prices-end-box'), matching: find.text('End these prices now?')), findsOneWidget);
      expect(
        said(tester, 'prices-end-says'),
        'Restaurant Week ends now. The 3 prices below are back on the menu at once, not on Monday, December 14. '
        'What is rung already keeps its price.',
      );
      expect(boxLines(tester), weekLines);
      for (final under in ['APPETIZERS', "CHEF'S SPECIALS", 'OPTIONS: CHOICE OF RICE']) {
        expect(
          find.descendant(of: key('prices-end-box'), matching: find.text(under)),
          findsOneWidget,
          reason: under,
        );
      }
      expect(find.descendant(of: key('prices-end-no'), matching: find.text('Cancel')), findsOneWidget);
      expect(find.descendant(of: key('prices-end-yes'), matching: find.text('End now')), findsOneWidget);
      expect(t.hub.pricesEndedAuths, isEmpty);
      expect(t.hub.pricesAheadAsks, asks);
    });

    testWidgets('Cancel, or a tap beside the box, ends nothing: the hub is asked for nothing', (tester) async {
      final t = await pumpRunning(tester);
      await openEnd(tester);
      await pressOver(tester, 'prices-end-no');
      expect(key('prices-end-box'), findsNothing);
      await openEnd(tester);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(key('prices-end-box'), findsNothing);
      expect(t.hub.pricesEndedAuths, isEmpty);
      expect(key('prices-ahead-set:9'), findsOneWidget);
      expect(key('prices-ahead-said'), findsNothing);
      expect(endedTimes, 0);
      expect(enabled(tester, 'prices-ahead-now:9'), isTrue);
    });

    for (final (size, scale) in const [(Size(800, 1000), 1.0), (Size(360, 740), 1.3), (Size(320, 568), 1.0)]) {
      testWidgets('with forty prices they scroll between its words and its buttons, which run off no screen of '
          '${size.width.toInt()} at type $scale', (tester) async {
        final t = await pumpRunning(tester, waiting: [longBack(40)], size: size, scale: scale);
        expect(tester.takeException(), isNull);
        await bring(tester, 'prices-ahead-now:9');
        final button = tester.getRect(key('prices-ahead-now:9'));
        expect(button.left, greaterThanOrEqualTo(0));
        expect(button.right, lessThanOrEqualTo(size.width));
        await openEnd(tester);
        expect(tester.takeException(), isNull);
        List<Rect> where() => [
          for (final name in ['prices-end-box', 'prices-end-no', 'prices-end-yes']) tester.getRect(key(name)),
        ];
        final before = where();
        for (final at in before) {
          expect(at.left, greaterThanOrEqualTo(0));
          expect(at.right, lessThanOrEqualTo(size.width));
          expect(at.top, greaterThanOrEqualTo(0));
          expect(at.bottom, lessThanOrEqualTo(size.height));
        }
        // the last of the forty is brought up inside the box, and the buttons are where they were
        await tester.scrollUntilVisible(
          key('prices-end-line:39'),
          200,
          scrollable: find.descendant(of: key('prices-end-list'), matching: find.byType(Scrollable)).first,
        );
        await tester.pumpAndSettle();
        final last = tester.getRect(key('prices-end-line:39'));
        expect(last.left, greaterThanOrEqualTo(0));
        expect(last.right, lessThanOrEqualTo(size.width));
        expect(last.bottom, lessThanOrEqualTo(before[2].top), reason: 'over the buttons, not under them');
        expect(where(), before);
        expect(tester.takeException(), isNull);
        await pressOver(tester, 'prices-end-yes');
        expect(tester.takeException(), isNull);
        expect((t.hub.pricesEnded.single.$2['prices'] as List).length, 40);
      });
    }
  });

  group('ended', () {
    testWidgets('the hub is told the revision the list said and every price as the box listed it, the set waits '
        'no longer, the stretch is among what ended, and the screen says so', (tester) async {
      final t = await pumpRunning(tester, hub: (hub) => hub.pricesEndRan = weekRan());
      await end(tester);
      expect(endings(t.hub), [
        [
          9,
          {'revision': 12, 'prices': weekShown},
        ],
      ]);
      expect(t.hub.pricesEndedAuths, ['Bearer tok-admin']);
      expect(key('prices-end-box'), findsNothing);
      expect(key('prices-ahead-refused'), findsNothing);
      expect(key('prices-ahead-set:9'), findsNothing);
      expect(find.descendant(of: key('prices-ahead-said'), matching: find.text(endedWords)), findsOneWidget);
      expect(endedTimes, 1);
      await bring(tester, 'prices-ran-row:4');
      expect(heading(tester, 4, ran: true), 'Restaurant Week · Ran Thursday, December 10 to Friday, December 11');
    });

    testWidgets('an end is sent once, and the list that comes back is not read a second time', (tester) async {
      final t = await pumpRunning(tester);
      final asks = t.hub.pricesAheadAsks;
      await end(tester);
      expect(t.hub.pricesEnded, hasLength(1));
      expect(t.hub.pricesAheadAsks, asks);
    });

    testWidgets('the next end goes with the revision the hub answered: the menu was saved by this one', (tester) async {
      final second = {...weekBack(name: 'Lunch special'), 'id': 10, 'day': '2026-12-20', 'back_from': '2026-12-08'};
      final t = await pumpRunning(tester, waiting: [weekBack(), second]);
      await end(tester);
      await press(tester, 'prices-ahead-set-row:10');
      await end(tester, 10);
      expect([for (final (id, body) in t.hub.pricesEnded) (id, body['revision'])], [(9, 12), (10, 13)]);
      expect(key('prices-ahead-refused'), findsNothing);
      expect(endedTimes, 2);
    });

    testWidgets('while the hub is asked the wheel turns on the button, and nothing on the screen moves', (
      tester,
    ) async {
      final held = Completer<void>();
      final t = await pumpRunning(tester, waiting: [weekBack(), eve()], hub: (hub) => hub.pricesEndHeld = held);
      const names = [
        'prices-ahead-set-row:9',
        'prices-ahead-print:9',
        'prices-ahead-move:9',
        'prices-ahead-now:9',
        'prices-ahead-name:9',
        'prices-ahead-back:9',
        'prices-ahead-line:9:1',
        'prices-ahead-set-row:7',
      ];
      List<Rect> where() => [for (final name in names) tester.getRect(key(name))];
      await openEnd(tester);
      final before = where(); // (under the box, where the list stands once the button was brought up)
      await tester.tap(key('prices-end-yes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // (the box is gone; the wheel never settles)
      expect(key('prices-end-box'), findsNothing);
      expect(turning(tester, 'prices-ahead-now:9'), isTrue);
      for (final other in ['prices-ahead-move:9', 'prices-ahead-name:9', 'prices-ahead-back:9']) {
        expect(turning(tester, other), isFalse, reason: other);
      }
      for (final off in ['prices-ahead-move:9', 'prices-ahead-now:9', 'prices-ahead-name:9', 'prices-ahead-back:9']) {
        expect(enabled(tester, off), isFalse, reason: off);
      }
      expect(enabled(tester, 'prices-ahead-print:9'), isTrue);
      expect(tester.widget<InkWell>(key('prices-ahead-line:9:1')).onTap, isNull);
      expect(key('prices-ahead-said'), findsNothing, reason: 'nothing is said before the hub answers');
      expect(endedTimes, 0);
      expect(where(), before);
      t.hub.pricesEndHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(key('prices-ahead-set:9'), findsNothing);
      expect(find.text(endedWords), findsOneWidget);
      expect(endedTimes, 1);
    });

    testWidgets('a read of the list that was out while they were ended does not put them back', (tester) async {
      final t = await pumpRunning(tester);
      await openEnd(tester);
      // a read of the list is out, and the hub is slow to answer it (the button lies under the box: it is
      // pressed as it would have been just before the box came up)
      final held = t.hub.pricesAheadHeld = Completer<void>();
      tester.widget<IconButton>(key('prices-ahead-refresh')).onPressed!();
      await tester.pump();
      await pressOver(tester, 'prices-end-yes');
      expect(t.hub.pricesEnded, hasLength(1));
      expect(key('prices-ahead-set:9'), findsNothing);
      // the answer to the read says what was true when it was asked for: the prices still waited
      t.hub
        ..pricesAhead = [weekBack()]
        ..pricesAheadHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(key('prices-ahead-set:9'), findsNothing, reason: 'the end since is what is true');
      expect(tester.widget<IconButton>(key('prices-ahead-refresh')).onPressed, isNotNull);
    });

    testWidgets('prices nobody named are ended the same', (tester) async {
      final t = await pumpRunning(tester, waiting: [weekBack(name: null)]);
      await openEnd(tester);
      expect(said(tester, 'prices-end-says'), startsWith('The prices that started Thursday, December 10 end now.'));
      await pressOver(tester, 'prices-end-yes');
      expect(t.hub.pricesEnded, hasLength(1));
      expect(find.text(endedWords), findsOneWidget);
    });
  });

  group('not ended', () {
    testWidgets('a menu saved since the list was read: the hub ends nothing, a box says so, and the list is read '
        'again to end them from', (tester) async {
      final t = await pumpRunning(tester);
      t.hub.pricesRevision = 13; // somebody saved the menu at the office
      final asks = t.hub.pricesAheadAsks;
      await end(tester);
      expect(await refused(tester), ('Not ended', pricesEndStale));
      expect(key('prices-ahead-said'), findsNothing, reason: 'nothing says they were ended');
      expect(endedTimes, 0);
      expect(t.hub.pricesAheadAsks, asks + 1);
      expect(key('prices-ahead-set:9'), findsOneWidget);
      // read again, the list says the menu as it is: now the same press ends them
      await end(tester);
      expect([for (final (_, body) in t.hub.pricesEnded) body['revision']], [12, 13]);
      expect(key('prices-ahead-set:9'), findsNothing);
      expect(endedTimes, 1);
    });

    testWidgets('a price of them changed at another terminal since: the hub puts nothing on the menu that this '
        'screen did not show, and the box lists the new price after the read', (tester) async {
      final t = await pumpRunning(tester);
      t.hub.pricesAhead = [weekBack(wings: '10.95')]; // the wings are to come back dearer, said at the office
      await openEnd(tester);
      expect(boxLines(tester).first, weekLines.first, reason: 'the box lists what this screen read');
      await pressOver(tester, 'prices-end-yes');
      expect(await refused(tester), ('Not ended', pricesEndStale));
      expect(t.hub.pricesAhead, hasLength(1), reason: 'nothing was ended');
      expect(endedTimes, 0);
      await openEnd(tester);
      expect(boxLines(tester).first, ('Chicken Wings, 6 pieces', r'$7.95 to $10.95'));
      await pressOver(tester, 'prices-end-yes');
      expect((t.hub.pricesEnded.last.$2['prices'] as List).first, {
        'kind': 'size',
        'id': 'WINGS:6pc',
        'price': '10.95',
      });
      expect(key('prices-ahead-set:9'), findsNothing);
    });

    testWidgets('prices that came back by themselves meanwhile are said in the hub\'s words, and read away', (
      tester,
    ) async {
      final t = await pumpRunning(tester);
      t.hub.pricesStarted.add(9);
      final asks = t.hub.pricesAheadAsks;
      await end(tester);
      expect(await refused(tester), ('Not ended', startedWords));
      expect(t.hub.pricesAheadAsks, asks + 1);
      expect(key('prices-ahead-set:9'), findsNothing);
      expect(endedTimes, 0);
    });

    testWidgets('prices somebody took back meanwhile are said so, and read away', (tester) async {
      final t = await pumpRunning(tester);
      await openEnd(tester);
      t.hub.pricesAhead = []; // taken back at the office: the menu keeps the prices of the week
      final asks = t.hub.pricesAheadAsks;
      await pressOver(tester, 'prices-end-yes');
      expect(await refused(tester), ('Not ended', 'Those prices do not wait any more.'));
      expect(t.hub.pricesAheadAsks, asks + 1);
      expect(key('prices-ahead-set:9'), findsNothing);
      expect(key('prices-ahead-said'), findsNothing);
    });

    for (final (status, word, message, again) in const [
      (
        422,
        'nothing_new',
        'Ending these prices now would change nothing: the menu has the prices from before already.',
        1,
      ),
      (409, 'cannot_start', 'The hub could not put those prices on the menu, so nothing was changed.', 1),
      (409, 'not_running', 'Those prices have not started, so there is nothing to end.', 1),
      (422, 'bad_price', "size 'GTC:quart': None is not a price.", 1),
    ]) {
      testWidgets('what the hub refuses as $word is said in its words', (tester) async {
        final t = await pumpRunning(
          tester,
          hub: (hub) => hub.refusePricesEnd = (status, {'error': word, 'message': message}),
        );
        final asks = t.hub.pricesAheadAsks;
        await end(tester);
        expect(await refused(tester), ('Not ended', message));
        expect(key('prices-ahead-said'), findsNothing);
        expect(endedTimes, 0);
        expect(t.hub.pricesAheadAsks, asks + again, reason: 'the list is read again where it may say otherwise');
        expect(key('prices-ahead-set:9'), findsOneWidget);
        expect(enabled(tester, 'prices-ahead-now:9'), isTrue);
      });
    }

    testWidgets('a hub from before this is said to need an update, and nothing is read again for it', (tester) async {
      final t = await pumpRunning(tester, hub: (hub) => hub.pricesNoEnd = true);
      final asks = t.hub.pricesAheadAsks;
      await end(tester);
      expect(await refused(tester), ('Not ended', 'This hub cannot end prices early yet. Update the hub.'));
      expect(key('prices-ahead-said'), findsNothing, reason: 'nothing says they were ended');
      expect(t.hub.pricesAheadAsks, asks);
      expect(key('prices-ahead-set:9'), findsOneWidget);
      expect(endedTimes, 0);
    });

    testWidgets('such a hub that answers the call is not for it (405) is said the same', (tester) async {
      await pumpRunning(tester, hub: (hub) => hub.refusePricesEnd = (405, 'Method Not Allowed'));
      await end(tester);
      expect(await refused(tester), ('Not ended', pricesEndOldHub));
    });

    testWidgets('a hub that lists no revision is older still: it is said the same, without the box or a call', (
      tester,
    ) async {
      final t = await pumpRunning(tester, ran: null);
      await openEnd(tester);
      expect(key('prices-end-box'), findsNothing);
      expect(await refused(tester), ('Not ended', pricesEndOldHub));
      expect(t.hub.pricesEndedAuths, isEmpty);
    });

    testWidgets('a hub that does not answer is said so', (tester) async {
      final t = await pumpRunning(tester);
      await openEnd(tester);
      t.hub.down = true;
      final asks = t.hub.pricesAheadAsks;
      await pressOver(tester, 'prices-end-yes');
      expect(await refused(tester), ('Not ended', 'The hub is not answering: nothing was ended.'));
      expect(t.hub.pricesEndedAuths, isEmpty, reason: 'it was never reached');
      expect(t.hub.pricesAheadAsks, asks);
      expect(key('prices-ahead-set:9'), findsOneWidget);
      expect(endedTimes, 0);
    });

    testWidgets('a hub that is the standby took nothing: with no other to ask, it is said as one that does not '
        'answer', (tester) async {
      final t = await pumpRunning(
        tester,
        hub: (hub) => hub.refusePricesEnd = (
          503,
          {'error': 'read_only', 'message': 'This hub is the standby: it changes nothing until it takes over.'},
        ),
      );
      await end(tester);
      expect(await refused(tester), ('Not ended', 'The hub is not answering: nothing was ended.'));
      expect(t.hub.pricesAhead, hasLength(1));
      expect(endedTimes, 0);
    });

    testWidgets('a hub that took the press and let no answer back: the screen does not say nothing was ended, '
        'asks no second time, and reads the list, which says they are', (tester) async {
      final t = await pumpRunning(
        tester,
        hub: (hub) => hub
          ..pricesEndDeaf = true
          ..pricesEndRan = weekRan(),
      );
      await end(tester);
      expect(await refused(tester), ('Not ended', pricesEndUnsure));
      expect(t.hub.pricesEnded, hasLength(1), reason: 'sent once');
      expect(key('prices-ahead-set:9'), findsNothing, reason: 'the list read again says they are on the menu');
      await bring(tester, 'prices-ran-row:4');
      expect(endedTimes, 0, reason: 'nobody was told they were ended: the list says it');
    });

    testWidgets('where the hour is over the PIN is asked for once, and the same goes with the new session', (
      tester,
    ) async {
      var session = 'tok-admin';
      var asked = 0;
      final t = await pumpRunning(
        tester,
        token: () => session,
        hub: (hub) => hub.expiredTokens.add('tok-old'),
        signIn: () async {
          asked++;
          session = 'tok-admin';
          return true;
        },
      );
      session = 'tok-old'; // the hour of the session the editor has is over
      await end(tester);
      expect(asked, 1);
      expect(t.hub.pricesEndedAuths, ['Bearer tok-old', 'Bearer tok-admin']);
      expect(endings(t.hub), [
        [
          9,
          {'revision': 12, 'prices': weekShown},
        ],
      ]);
      expect(key('prices-ahead-set:9'), findsNothing);
      expect(endedTimes, 1);
    });

    testWidgets('with no PIN given then, the hour is said to be over and nothing is ended', (tester) async {
      var session = 'tok-admin';
      final t = await pumpRunning(
        tester,
        token: () => session,
        hub: (hub) => hub.expiredTokens.add('tok-old'),
        signIn: () async => false,
      );
      session = 'tok-old';
      await end(tester);
      expect(await refused(tester), ('Not ended', pricesAheadHourOver));
      expect(t.hub.pricesEnded, isEmpty);
      expect(key('prices-ahead-set:9'), findsOneWidget);
    });
  });

  group('while the menu editor behind holds changes nobody saved', () {
    testWidgets('nothing is ended: a box says to save first, and neither the box of prices nor the hub is asked', (
      tester,
    ) async {
      var dirty = true;
      final t = await pumpRunning(tester, unsaved: () => dirty);
      await openEnd(tester);
      expect(key('prices-end-box'), findsNothing);
      expect(await refused(tester), ('Save your changes first', pricesEndUnsaved));
      expect(t.hub.pricesEndedAuths, isEmpty);
      expect(key('prices-ahead-set:9'), findsOneWidget);
      // asked at each press: once they are saved, or kept for a day here, the same press opens the box
      dirty = false;
      await end(tester);
      expect(t.hub.pricesEnded, hasLength(1));
      expect(endedTimes, 1);
    });

    testWidgets('from the page of every price with a price typed: the box says so, and the price stays typed', (
      tester,
    ) async {
      final t = await pumpEditor(tester, waiting: [weekBack()]);
      t.hub.pricesRan = [];
      await page.open(tester, 'mains');
      await page.type(tester, 'GTC:quart', '27.45');
      await page.bring(tester, 'prices-ahead');
      await tester.tap(key('prices-ahead'));
      await tester.pumpAndSettle();
      final reads = t.hub.adminMenuAsks;
      await openEnd(tester);
      expect(key('prices-end-box'), findsNothing);
      expect(await refused(tester), ('Save your changes first', pricesEndUnsaved));
      expect(t.hub.pricesEndedAuths, isEmpty);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(t.hub.adminMenuAsks, reads, reason: 'the menu is not read again under what was typed');
      await page.bring(tester, 'prices/GTC:quart');
      expect(page.boxOf(tester, 'GTC:quart'), '27.45');
      expect(find.text('Save 1'), findsOneWidget);
    });

    testWidgets('from the page with nothing typed: they are ended, and the editor reads the menu again, so its '
        'boxes hold the prices that came back', (tester) async {
      final t = await pumpEditor(tester, waiting: [weekBack()]);
      t.hub.pricesRan = [];
      t.hub.pricesRevision = t.hub.adminMenu!['revision'] as int;
      await page.bring(tester, 'prices-ahead');
      await tester.tap(key('prices-ahead'));
      await tester.pumpAndSettle();
      final reads = t.hub.adminMenuAsks;
      await end(tester);
      expect(t.hub.pricesEnded, hasLength(1));
      expect(find.text(endedWords), findsOneWidget);
      expect(t.hub.adminMenuAsks, reads + 1);
      expect(find.byType(PricesAheadScreen), findsOneWidget, reason: 'the screen in front stays where it is');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(tester.widget<Badge>(key('prices-ahead-mark')).isLabelVisible, isFalse, reason: 'nothing waits now');
    });
  });

  group('an end, told by the hub', () {
    Future<(Hub, LiveHub, PosApi)> liveList(WidgetTester tester, List<Map<String, dynamic>> waiting) async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(
        device: 't1',
        endpoints: ['http://hub:8000'],
        prefs: await SharedPreferences.getInstance(),
      );
      final hub = Hub()
        ..pricesAhead = waiting
        ..pricesRan = []
        ..pricesRevision = 12;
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
      live.changed(topics: ['menu', 'prices_ahead']);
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

    testWidgets('one made here is told to this screen too, and marks nothing', (tester) async {
      final (hub, live, api) = await liveList(tester, [weekBack(), nextWeek()]);
      hub.pricesEndRan = weekRan();
      await end(tester);
      final asks = hub.pricesAheadAsks;
      await told(tester, live);
      expect(hub.pricesAheadAsks, asks + 1, reason: 'it looked');
      expect(marked(tester), isFalse);
      await finish(tester, live, api);
    });

    testWidgets('one made at another terminal is a mark on Read again: the list moves only when that is pressed', (
      tester,
    ) async {
      final (hub, live, api) = await liveList(tester, [weekBack(), nextWeek()]);
      const names = ['prices-ahead-set-row:9', 'prices-ahead-acts:9', 'prices-ahead-set-row:5'];
      final before = [for (final name in names) tester.getRect(key(name))];
      hub
        ..pricesAhead = [nextWeek()]
        ..pricesRan = [weekRan()]
        ..pricesRevision = 13;
      await told(tester, live);
      expect(marked(tester), isTrue);
      expect([for (final name in names) tester.getRect(key(name))], before, reason: 'the list is as it was');
      // pressed here all the same before reading: the hub says they wait no longer, and the list is read
      await end(tester);
      expect(await refused(tester), ('Not ended', 'Those prices do not wait any more.'));
      expect(key('prices-ahead-set:9'), findsNothing);
      expect(marked(tester), isFalse);
      await finish(tester, live, api);
    });
  });

  group('the prices that changed', () {
    testWidgets('say who ended a stretch early, where the hub put prices back at a press', (tester) async {
      final t = await terminal(tester);
      t.hub.priceChanges = [
        {
          ...saved(31, '2026-12-11T18:30:00', by: 'Holly', sizes: [size('Drinks', 'Tsingtao', null, '6.50', '7.25')]),
          'ahead': '2026-12-01T15:00:00',
          'ahead_back_from': '2026-12-10',
          'ahead_early': true,
          'ahead_name': week,
        },
        {
          ...saved(30, '2026-12-10T04:00:10', sizes: [size('Drinks', 'Tsingtao', null, '7.25', '6.50')]),
          'ahead': '2026-12-01T15:00:00',
          'ahead_back_from': null,
          'ahead_early': false,
          'ahead_name': week,
        },
        {
          ...saved(22, '2026-12-08T04:00:10', sizes: [size('Drinks', 'Tsingtao', null, '7.25', '6.50')]),
          'ahead': '2026-12-01T19:00:00',
          'ahead_back_from': '2026-12-05',
          'ahead_early': false,
          'ahead_name': null,
        },
      ];
      tester.view.physicalSize = const Size(800, 1000);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: PriceChangesScreen(api: t.api, token: 'tok-admin', now: now),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        said(tester, 'price-save-says:31'),
        'Restaurant Week · Ended early by Holly: back after the prices that started yesterday · 1 price went up',
      );
      expect(
        said(tester, 'price-save-says:30'),
        'Restaurant Week · Kept for this day by Mike on Dec 1 · 1 price went down',
      );
      expect(
        said(tester, 'price-save-says:22'),
        'Back after the prices that started on Dec 5: kept by Mike on Dec 1 · 1 price went down',
      );
    });
  });
}
