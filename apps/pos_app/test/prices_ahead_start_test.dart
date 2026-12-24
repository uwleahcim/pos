import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/price_changes.dart';
import 'package:pos_app/prices_ahead.dart';
import 'package:pos_app/screens/prices_ahead_end.dart';
import 'package:pos_app/screens/prices_ahead_screen.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'price_changes_test.dart' show option, saved, size;
import 'prices_ahead_again_test.dart' show turning;
import 'prices_ahead_change_test.dart' show nextWeek, press, pressOver;
import 'prices_ahead_end_test.dart' as ending show endedTimes;
import 'prices_ahead_end_test.dart' show answered, boxLines, pumpRunning, refused, weekBack;
import 'prices_ahead_name_test.dart' show bring, heading;
import 'prices_ahead_test.dart' show enabled, key, now, pumpEditor, said, theme, waits;
import 'prices_page_test.dart' as page;

/// Starting prices early (docs/prices-ahead.md, "Start prices early"): prices that wait for their first
/// day start on it by themselves, and "Start now" under such a set has the hub put them on the menu at
/// once. The hub does it and refuses what it must (`backend/tests/menu/test_prices_ahead_start.py`); these
/// tests are about the app: where the button stands, that the box lists every price before anything is
/// asked of the hub, that the hub is told exactly what the box listed, by the call that starts and never
/// the one that ends, what the screen says of each answer, that nothing is started while the editor
/// behind holds changes nobody saved, what the log of saves says, and that nothing on the screen moves by
/// itself. (The box and the press are the ones of "End now", with other words: `prices_ahead_end_test.dart`
/// holds them as they end a stretch.)
///
/// The clock stands at Friday, December 11, 2026 (`now`): New Year's Eve waits for Thursday the 31st.

const eveName = "New Year's Eve";

/// New Year's Eve as it waits: three prices for Thursday, December 31 and, kept with a [last] day, Friday,
/// January 1. [wings] is what the wings go to.
Map<String, dynamic> eveWaits({String? name = eveName, String? last = '2027-01-01', String wings = '12.95'}) => {
  ...waits(
    7,
    '2026-12-31',
    at: '2026-12-01T15:00:00',
    sizes: [
      {'id': 'WINGS:6pc', ...size('Appetizers', 'Chicken Wings', '6 pieces', '9.95', wings)},
      {'id': 'GTC:quart', ...size("Chef's Specials", "General Tso's Chicken", 'Quart', '24.95', '29.95')},
    ],
    options: [
      {'id': 'rice:brown', ...option('Choice of rice', 'Brown rice', '1.00', '1.50')},
    ],
  ),
  'last': last,
  'back_from': null,
  'name': name,
};

/// What the hub keeps by itself as they are started today: the three prices from before, to come back
/// after the last day, on Saturday the 2nd. Their stretch began today.
Map<String, dynamic> eveEnds() => {
  ...waits(
    8,
    '2027-01-02',
    at: '2026-12-01T15:00:00',
    sizes: [
      {'id': 'WINGS:6pc', ...size('Appetizers', 'Chicken Wings', '6 pieces', '12.95', '9.95')},
      {'id': 'GTC:quart', ...size("Chef's Specials", "General Tso's Chicken", 'Quart', '29.95', '24.95')},
    ],
    options: [
      {'id': 'rice:brown', ...option('Choice of rice', 'Brown rice', '1.50', '1.00')},
    ],
  ),
  'last': null,
  'back_from': '2026-12-11',
  'name': eveName,
};

/// Prices for a day that change [count] dishes.
Map<String, dynamic> longWaits(int count) => {
  ...waits(
    7,
    '2026-12-31',
    sizes: [
      for (var n = 0; n < count; n++)
        {'id': 'DISH$n:regular', ...size('Dinner', 'Dish number $n of the dinner menu', null, '10.00', '12.00')},
    ],
  ),
  'last': '2027-01-01',
  'back_from': null,
  'name': eveName,
};

/// The words of the three prices as the box and the list say them.
const eveLines = [
  ('Chicken Wings, 6 pieces', r'$9.95 to $12.95'),
  ("General Tso's Chicken, Quart", r'$24.95 to $29.95'),
  ('Brown rice', r'$1.00 to $1.50'),
];

/// What the hub is told of them.
const eveShown = [
  {'kind': 'size', 'id': 'WINGS:6pc', 'price': '12.95'},
  {'kind': 'size', 'id': 'GTC:quart', 'price': '29.95'},
  {'kind': 'option', 'id': 'rice:brown', 'price': '1.50'},
];

const eveSays =
    "New Year's Eve starts now. The 3 prices below are on the menu at once, not on Thursday, December 31. "
    'Their last day stays Friday, January 1, 2027: the prices from before come back the day after. '
    'What is rung already keeps its price.';
const startedWords = 'Started: the 3 prices are on the menu now.';
const byTheDayWords =
    'Those prices started already: they are on the menu now. To change one, type it in its box and press Save.';

/// The screen on a hub where [waiting] waits (New Year's Eve alone, when left out), as [pumpRunning] pumps
/// it: the list says the menu's revision is 12, and [startedTimes] counts how often the editor behind was
/// told that the menu has other prices.
Future<Terminal> pumpWaiting(
  WidgetTester tester, {
  List<Map<String, dynamic>>? waiting,
  List<Map<String, dynamic>>? ran = const [],
  Size size = const Size(800, 1000),
  double scale = 1,
  void Function(Hub hub)? hub,
  String Function()? token,
  Future<bool> Function()? signIn,
  bool Function()? unsaved,
}) => pumpRunning(
  tester,
  waiting: waiting ?? [eveWaits()],
  ran: ran,
  size: size,
  scale: scale,
  hub: hub,
  token: token,
  signIn: signIn,
  unsaved: unsaved,
);

int get startedTimes => ending.endedTimes;

/// Opens the box of "Start now" under the set [id].
Future<void> openStart(WidgetTester tester, [int id = 7]) => press(tester, 'prices-ahead-start:$id');

/// Starts the set [id]: the box opened, "Start now" pressed in it.
Future<void> start(WidgetTester tester, [int id = 7]) async {
  await openStart(tester, id);
  await pressOver(tester, 'prices-end-yes');
}

/// What [hub] was asked to start, in order: the number of each set and the body that came with it.
List<List<Object?>> starts(Hub hub) => [
  for (final (id, body) in hub.pricesBegun) [id, body],
];

void main() {
  group('what the app says of an early start', () {
    test('the words of a press are those of its set: an end of prices that come back, a start of the others', () {
      expect(NowWords.of(PricesAheadSet.fromJson(weekBack())), same(NowWords.end));
      expect(NowWords.of(PricesAheadSet.fromJson(eveWaits())), same(NowWords.start));
      expect(NowWords.of(PricesAheadSet.fromJson(eveWaits(last: null))), same(NowWords.start));
      expect(
        [NowWords.start.button, NowWords.start.title, NowWords.start.refused],
        ['Start now', 'Start these prices now?', 'Not started'],
      );
      expect(
        [NowWords.end.button, NowWords.end.title, NowWords.end.refused],
        ['End now', 'End these prices now?', 'Not ended'],
      );
      expect(NowWords.start.unsaved, pricesStartUnsaved);
      expect(NowWords.end.unsaved, pricesEndUnsaved);
    });

    test('what a set that waits showed is every size and option it lists, at the price each will have', () {
      final set = PricesAheadSet.fromJson(eveWaits());
      expect([for (final price in set.shown) price.toJson()], eveShown);
      expect(set.comesBack, isFalse);
    });

    test('the box says what starts, how many prices, on what day they would have, and that a last day stays', () {
      final at = now();
      expect(startNowWords(PricesAheadSet.fromJson(eveWaits()), at), eveSays);
      expect(NowWords.start.says(PricesAheadSet.fromJson(eveWaits()), at), eveSays);
      // prices that stay say nothing of a last day
      expect(
        startNowWords(PricesAheadSet.fromJson(eveWaits(last: null)), at),
        "New Year's Eve starts now. The 3 prices below are on the menu at once, not on Thursday, December 31. "
        'What is rung already keeps its price.',
      );
      expect(
        startNowWords(PricesAheadSet.fromJson(eveWaits(name: null, last: null)), at),
        'These prices start now. The 3 prices below are on the menu at once, not on Thursday, December 31. '
        'What is rung already keeps its price.',
      );
      final one = PricesAheadSet.fromJson({
        ...eveWaits(name: null, last: '2026-12-31'),
        'day': '2026-12-24',
        'options': <Object>[],
        'sizes': [
          {'id': 'WINGS:6pc', ...size('Appetizers', 'Chicken Wings', '6 pieces', '9.95', '12.95')},
        ],
      });
      expect(
        startNowWords(one, at),
        'These prices start now. The 1 price below is on the menu at once, not on Thursday, December 24. '
        'Their last day stays Thursday, December 31: the prices from before come back the day after. '
        'What is rung already keeps its price.',
      );
      // (and an end says what it said)
      expect(NowWords.end.says(PricesAheadSet.fromJson(weekBack()), at), startsWith('Restaurant Week ends now.'));
    });

    test('what is said once they are started counts the prices', () {
      expect(startedSaid(3), startedWords);
      expect(startedSaid(1), 'Started: the 1 price is on the menu now.');
      expect(NowWords.start.said(3), startedWords);
      expect(NowWords.end.said(3), 'Ended: the 3 prices from before are back on the menu.');
    });

    test('the answer to a start is the list from then on, with what ran and the revision it says', () {
      final read = PricesAhead.fromJson({
        'waiting': [eveWaits()],
        'ran': <Object>[],
        'revision': 12,
      });
      final answer = PricesAhead.fromJson({
        'started': 7,
        'waiting': [eveEnds()],
        'ran': <Object>[],
        'revision': 13,
      });
      final after = answer.after(read);
      expect([for (final set in after.waiting) (set.id, set.comesBack)], [(8, true)]);
      expect(after.ran, isEmpty);
      expect(after.revision, 13);
    });

    test('each refusal of the hub has its words, and they are of a start', () {
      String words(ApiException err) => notEnded(err, hourOver: 'the hour is over', words: NowWords.start);
      const gone = {'error': 'no_such_set', 'message': 'Those prices do not wait any more.'};
      const back = {'error': 'comes_back', 'message': 'Those prices come back after a stretch of days.'};
      expect(words(answered(401)), 'the hour is over');
      expect(words(answered(403)), 'the hour is over');
      expect(words(answered(404, detail: 'Not Found')), pricesStartOldHub);
      expect(words(answered(404, detail: gone)), 'Those prices do not wait any more.');
      expect(words(answered(405, detail: 'Method Not Allowed')), pricesStartOldHub);
      expect(words(answered(409, detail: {'error': 'stale', 'revision': 13})), pricesStartStale);
      expect(words(answered(409, detail: {'error': 'started', 'message': byTheDayWords})), byTheDayWords);
      expect(words(answered(409, detail: back)), 'Those prices come back after a stretch of days.');
      expect(
        words(answered(422, detail: {'error': 'nothing_new', 'message': 'Nothing to start.'})),
        'Nothing to start.',
      );
      expect(words(answered(null, unsure: true)), pricesStartUnsure);
      expect(words(answered(null)), 'The hub is not answering: nothing was started.');
      expect(words(answered(500)), 'The prices could not be started: failed');
      // no word of a start says anything was ended, and an end says what it said
      for (final said in [pricesStartStale, pricesStartOldHub, pricesStartUnsure, pricesStartUnsaved]) {
        expect(said, isNot(contains('end')), reason: said);
      }
      expect(notEnded(answered(null), hourOver: ''), 'The hub is not answering: nothing was ended.');
    });

    test('a save that started prices at a press says who pressed and when they were kept, the name first', () {
      final at = DateTime(2026, 12, 11, 19);
      Map<String, dynamic> one({bool? early, String? name, String by = 'Holly', String kept = '2026-12-01T15:00:00'}) =>
          {
            ...saved(31, '2026-12-11T18:30:00', by: by, sizes: [size('Drinks', 'Tsingtao', null, '6.50', '7.25')]),
            'ahead': kept,
            'ahead_changed': early == true ? '2026-12-11T18:30:00' : null,
            'ahead_changed_by': early == true ? by : null,
            'ahead_back_from': null,
            'ahead_early': ?early,
            'ahead_name': name,
          };
      String words(Map<String, dynamic> json) => savedByWords(PriceSave.fromJson(json), at);

      expect(words(one(early: true)), 'Started early by Holly: kept on Dec 1 for a later day');
      expect(
        words(one(early: true, name: eveName)),
        "New Year's Eve · Started early by Holly: kept on Dec 1 for a later day",
      );
      expect(
        words(one(early: true, kept: '2026-12-10T15:00:00')),
        'Started early by Holly: kept yesterday for a later day',
      );
      expect(
        words(one(early: true, kept: '2026-12-11T09:00:00')),
        'Started early by Holly: kept today for a later day',
      );
      // prices that started on their day are the hub's own doing, in the name of whoever kept them
      expect(words(one(early: false, by: 'Mike')), 'Kept for this day by Mike on Dec 1');
      expect(words(one(by: 'Mike')), 'Kept for this day by Mike on Dec 1');
    });
  });

  group('"Start now", in the list of what waits', () {
    testWidgets('stands after "Last day" under prices that wait for their first day, and not under prices that '
        'come back', (tester) async {
      await pumpWaiting(tester, waiting: [eveWaits(), weekBack()]);
      // where a button stands as the row of buttons is read: the line it is on, then how far in
      bool before(String one, String other) {
        final a = tester.getRect(key(one)), b = tester.getRect(key(other));
        return a.top < b.top || (a.top == b.top && a.left < b.left);
      }

      expect(heading(tester, 7), "New Year's Eve · Starts Thursday, December 31");
      await bring(tester, 'prices-ahead-back:7');
      expect(
        tester.widget<Text>(find.descendant(of: key('prices-ahead-start:7'), matching: find.byType(Text))).data,
        'Start now',
      );
      expect(
        find.descendant(of: key('prices-ahead-start:7'), matching: find.byIcon(Icons.play_circle_outline)),
        findsOneWidget,
      );
      expect(enabled(tester, 'prices-ahead-start:7'), isTrue);
      expect(key('prices-ahead-now:7'), findsNothing);
      expect(before('prices-ahead-move:7', 'prices-ahead-last:7'), isTrue);
      expect(before('prices-ahead-last:7', 'prices-ahead-start:7'), isTrue);
      expect(before('prices-ahead-start:7', 'prices-ahead-name:7'), isTrue);
      expect(before('prices-ahead-name:7', 'prices-ahead-back:7'), isTrue);
      // prices that come back start nothing: they end a stretch, and have "End now"
      await press(tester, 'prices-ahead-set-row:9');
      await bring(tester, 'prices-ahead-back:9');
      expect(key('prices-ahead-now:9'), findsOneWidget);
      expect(key('prices-ahead-start:9'), findsNothing);
    });

    testWidgets('stands under prices that were kept to stay as well', (tester) async {
      await pumpWaiting(tester, waiting: [eveWaits(last: null)]);
      await bring(tester, 'prices-ahead-back:7');
      expect(enabled(tester, 'prices-ahead-start:7'), isTrue);
    });

    testWidgets('is off under a set of which no price would be another: there is nothing to start', (tester) async {
      await pumpWaiting(
        tester,
        waiting: [
          {...eveWaits(), 'sizes': <Object>[], 'options': <Object>[], 'up': 0, 'down': 0},
        ],
      );
      expect(enabled(tester, 'prices-ahead-start:7'), isFalse);
      expect(enabled(tester, 'prices-ahead-back:7'), isTrue);
    });

    testWidgets('is off while the set is taken back', (tester) async {
      final held = Completer<void>();
      final t = await pumpWaiting(tester, hub: (hub) => hub.pricesBackHeld = held);
      await press(tester, 'prices-ahead-back:7');
      await tester.tap(key('prices-ahead-back-yes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(enabled(tester, 'prices-ahead-start:7'), isFalse);
      t.hub.pricesBackHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(t.hub.pricesTakenBack, [7]);
      expect(t.hub.pricesBegunAuths, isEmpty);
    });

    for (final (size, scale) in const [(Size(800, 1000), 1.0), (Size(360, 740), 1.3), (Size(320, 568), 1.0)]) {
      testWidgets('the row of buttons with it runs off no screen of ${size.width.toInt()} at type $scale', (
        tester,
      ) async {
        await pumpWaiting(tester, size: size, scale: scale);
        expect(tester.takeException(), isNull);
        for (final name in ['print', 'move', 'last', 'start', 'name', 'back']) {
          await bring(tester, 'prices-ahead-$name:7');
          final at = tester.getRect(key('prices-ahead-$name:7'));
          expect(at.left, greaterThanOrEqualTo(0), reason: name);
          expect(at.right, lessThanOrEqualTo(size.width), reason: name);
        }
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the box of "Start now"', () {
    testWidgets('lists every price that starts under its heading, before the hub is asked for anything', (
      tester,
    ) async {
      final t = await pumpWaiting(tester);
      final asks = t.hub.pricesAheadAsks;
      await openStart(tester);
      expect(
        find.descendant(of: key('prices-end-box'), matching: find.text('Start these prices now?')),
        findsOneWidget,
      );
      expect(find.text('End these prices now?'), findsNothing);
      expect(said(tester, 'prices-end-says'), eveSays);
      expect(boxLines(tester), eveLines);
      for (final under in ['APPETIZERS', "CHEF'S SPECIALS", 'OPTIONS: CHOICE OF RICE']) {
        expect(
          find.descendant(of: key('prices-end-box'), matching: find.text(under)),
          findsOneWidget,
          reason: under,
        );
      }
      expect(find.descendant(of: key('prices-end-no'), matching: find.text('Cancel')), findsOneWidget);
      expect(find.descendant(of: key('prices-end-yes'), matching: find.text('Start now')), findsOneWidget);
      expect(t.hub.pricesBegunAuths, isEmpty);
      expect(t.hub.pricesEndedAuths, isEmpty);
      expect(t.hub.pricesAheadAsks, asks);
    });

    testWidgets('Cancel, or a tap beside the box, starts nothing: the hub is asked for nothing', (tester) async {
      final t = await pumpWaiting(tester);
      await openStart(tester);
      await pressOver(tester, 'prices-end-no');
      expect(key('prices-end-box'), findsNothing);
      await openStart(tester);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(key('prices-end-box'), findsNothing);
      expect(t.hub.pricesBegunAuths, isEmpty);
      expect(key('prices-ahead-set:7'), findsOneWidget);
      expect(key('prices-ahead-said'), findsNothing);
      expect(startedTimes, 0);
      expect(enabled(tester, 'prices-ahead-start:7'), isTrue);
    });

    for (final (size, scale) in const [(Size(800, 1000), 1.0), (Size(360, 740), 1.3), (Size(320, 568), 1.0)]) {
      testWidgets('with forty prices they scroll between its words and its buttons, which run off no screen of '
          '${size.width.toInt()} at type $scale', (tester) async {
        final t = await pumpWaiting(tester, waiting: [longWaits(40)], size: size, scale: scale);
        expect(tester.takeException(), isNull);
        await openStart(tester);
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
        expect((t.hub.pricesBegun.single.$2['prices'] as List).length, 40);
      });
    }
  });

  group('started', () {
    testWidgets('the hub is told the revision the list said and every price as the box listed it, by the call that '
        'starts; the set waits no longer, its end waits in its place, and the screen says so', (tester) async {
      final t = await pumpWaiting(tester, hub: (hub) => hub.pricesBegunBack = eveEnds());
      await start(tester);
      expect(starts(t.hub), [
        [
          7,
          {'revision': 12, 'prices': eveShown},
        ],
      ]);
      expect(t.hub.pricesBegunAuths, ['Bearer tok-admin']);
      expect(t.hub.pricesEndedAuths, isEmpty, reason: 'nothing was asked to end');
      expect(key('prices-end-box'), findsNothing);
      expect(key('prices-ahead-refused'), findsNothing);
      expect(key('prices-ahead-set:7'), findsNothing);
      expect(find.descendant(of: key('prices-ahead-said'), matching: find.text(startedWords)), findsOneWidget);
      expect(startedTimes, 1);
      // what the hub keeps to come back after the last day is listed, as the hub answered it
      expect(heading(tester, 8), "New Year's Eve · Prices come back Saturday, January 2, 2027");
    });

    testWidgets('prices that stay leave nothing waiting', (tester) async {
      final t = await pumpWaiting(tester, waiting: [eveWaits(last: null)]);
      await openStart(tester);
      expect(said(tester, 'prices-end-says'), isNot(contains('last day')));
      await pressOver(tester, 'prices-end-yes');
      expect(t.hub.pricesBegun, hasLength(1));
      expect(t.hub.pricesAhead, isEmpty);
      expect(find.text(startedWords), findsOneWidget);
    });

    testWidgets('a start is sent once, and the list that comes back is not read a second time', (tester) async {
      final t = await pumpWaiting(tester);
      final asks = t.hub.pricesAheadAsks;
      await start(tester);
      expect(t.hub.pricesBegun, hasLength(1));
      expect(t.hub.pricesAheadAsks, asks);
    });

    testWidgets('a stretch that was started at a press is ended at one: the next press goes to the call that ends, '
        'with the revision the hub answered', (tester) async {
      final t = await pumpWaiting(tester, hub: (hub) => hub.pricesBegunBack = eveEnds());
      await start(tester);
      await press(tester, 'prices-ahead-set-row:8');
      await press(tester, 'prices-ahead-now:8');
      expect(find.descendant(of: key('prices-end-box'), matching: find.text('End these prices now?')), findsOneWidget);
      expect(said(tester, 'prices-end-says'), startsWith("New Year's Eve ends now."));
      await pressOver(tester, 'prices-end-yes');
      expect([for (final (id, body) in t.hub.pricesBegun) (id, body['revision'])], [(7, 12)]);
      expect([for (final (id, body) in t.hub.pricesEnded) (id, body['revision'])], [(8, 13)]);
      expect(key('prices-ahead-refused'), findsNothing);
      expect(find.text('Ended: the 3 prices from before are back on the menu.'), findsOneWidget);
      expect(startedTimes, 2);
    });

    testWidgets('the next start goes with the revision the hub answered: the menu was saved by this one', (
      tester,
    ) async {
      final t = await pumpWaiting(tester, waiting: [eveWaits(), nextWeek()]);
      await start(tester);
      await press(tester, 'prices-ahead-set-row:5');
      await start(tester, 5);
      expect([for (final (id, body) in t.hub.pricesBegun) (id, body['revision'])], [(7, 12), (5, 13)]);
      expect(key('prices-ahead-refused'), findsNothing);
      expect(startedTimes, 2);
    });

    testWidgets('while the hub is asked the wheel turns on the button, and nothing on the screen moves', (
      tester,
    ) async {
      final held = Completer<void>();
      final t = await pumpWaiting(tester, waiting: [eveWaits(), nextWeek()], hub: (hub) => hub.pricesStartHeld = held);
      const names = [
        'prices-ahead-set-row:7',
        'prices-ahead-print:7',
        'prices-ahead-move:7',
        'prices-ahead-last:7',
        'prices-ahead-start:7',
        'prices-ahead-name:7',
        'prices-ahead-back:7',
        'prices-ahead-line:7:1',
        'prices-ahead-set-row:5',
      ];
      List<Rect> where() => [for (final name in names) tester.getRect(key(name))];
      await openStart(tester);
      final before = where(); // (under the box, where the list stands once the button was brought up)
      await tester.tap(key('prices-end-yes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // (the box is gone; the wheel never settles)
      expect(key('prices-end-box'), findsNothing);
      expect(turning(tester, 'prices-ahead-start:7'), isTrue);
      for (final other in [
        'prices-ahead-move:7',
        'prices-ahead-last:7',
        'prices-ahead-name:7',
        'prices-ahead-back:7',
      ]) {
        expect(turning(tester, other), isFalse, reason: other);
      }
      for (final off in [
        'prices-ahead-move:7',
        'prices-ahead-last:7',
        'prices-ahead-start:7',
        'prices-ahead-name:7',
        'prices-ahead-back:7',
      ]) {
        expect(enabled(tester, off), isFalse, reason: off);
      }
      expect(enabled(tester, 'prices-ahead-print:7'), isTrue);
      expect(tester.widget<InkWell>(key('prices-ahead-line:7:1')).onTap, isNull);
      expect(key('prices-ahead-said'), findsNothing, reason: 'nothing is said before the hub answers');
      expect(startedTimes, 0);
      expect(where(), before);
      t.hub.pricesStartHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(key('prices-ahead-set:7'), findsNothing);
      expect(find.text(startedWords), findsOneWidget);
      expect(startedTimes, 1);
    });

    testWidgets('while another change of the set is asked, the button is off', (tester) async {
      final held = Completer<void>();
      final t = await pumpWaiting(tester, hub: (hub) => hub.pricesNameHeld = held);
      await press(tester, 'prices-ahead-name:7');
      await tester.enterText(key('prices-name-field'), 'New Year');
      await tester.pump();
      await tester.tap(key('prices-name-save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(turning(tester, 'prices-ahead-name:7'), isTrue);
      expect(enabled(tester, 'prices-ahead-start:7'), isFalse);
      expect(turning(tester, 'prices-ahead-start:7'), isFalse);
      t.hub.pricesNameHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(enabled(tester, 'prices-ahead-start:7'), isTrue);
      expect(t.hub.pricesBegunAuths, isEmpty);
    });

    testWidgets('a read of the list that was out while they were started does not put them back', (tester) async {
      final t = await pumpWaiting(tester);
      await openStart(tester);
      // a read of the list is out, and the hub is slow to answer it (the button lies under the box: it is
      // pressed as it would have been just before the box came up)
      final held = t.hub.pricesAheadHeld = Completer<void>();
      tester.widget<IconButton>(key('prices-ahead-refresh')).onPressed!();
      await tester.pump();
      await pressOver(tester, 'prices-end-yes');
      expect(t.hub.pricesBegun, hasLength(1));
      expect(key('prices-ahead-set:7'), findsNothing);
      // the answer to the read says what was true when it was asked for: the prices still waited
      t.hub
        ..pricesAhead = [eveWaits()]
        ..pricesAheadHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(key('prices-ahead-set:7'), findsNothing, reason: 'the start since is what is true');
      expect(tester.widget<IconButton>(key('prices-ahead-refresh')).onPressed, isNotNull);
    });

    testWidgets('prices nobody named are started the same', (tester) async {
      final t = await pumpWaiting(tester, waiting: [eveWaits(name: null)]);
      await openStart(tester);
      expect(said(tester, 'prices-end-says'), startsWith('These prices start now.'));
      await pressOver(tester, 'prices-end-yes');
      expect(t.hub.pricesBegun, hasLength(1));
      expect(find.text(startedWords), findsOneWidget);
    });
  });

  group('not started', () {
    testWidgets('a menu saved since the list was read: the hub starts nothing, a box says so, and the list is read '
        'again to start them from', (tester) async {
      final t = await pumpWaiting(tester);
      t.hub.pricesRevision = 13; // somebody saved the menu at the office
      final asks = t.hub.pricesAheadAsks;
      await start(tester);
      expect(await refused(tester), ('Not started', pricesStartStale));
      expect(key('prices-ahead-said'), findsNothing, reason: 'nothing says they were started');
      expect(startedTimes, 0);
      expect(t.hub.pricesAheadAsks, asks + 1);
      expect(key('prices-ahead-set:7'), findsOneWidget);
      // read again, the list says the menu as it is: now the same press starts them
      await start(tester);
      expect([for (final (_, body) in t.hub.pricesBegun) body['revision']], [12, 13]);
      expect(key('prices-ahead-set:7'), findsNothing);
      expect(startedTimes, 1);
    });

    testWidgets('a price of them changed at another terminal since: the hub puts nothing on the menu that this '
        'screen did not show, and the box lists the new price after the read', (tester) async {
      final t = await pumpWaiting(tester);
      t.hub.pricesAhead = [eveWaits(wings: '13.95')]; // the wings are to be dearer still, said at the office
      await openStart(tester);
      expect(boxLines(tester).first, eveLines.first, reason: 'the box lists what this screen read');
      await pressOver(tester, 'prices-end-yes');
      expect(await refused(tester), ('Not started', pricesStartStale));
      expect(t.hub.pricesAhead, hasLength(1), reason: 'nothing was started');
      expect(startedTimes, 0);
      await openStart(tester);
      expect(boxLines(tester).first, ('Chicken Wings, 6 pieces', r'$9.95 to $13.95'));
      await pressOver(tester, 'prices-end-yes');
      expect((t.hub.pricesBegun.last.$2['prices'] as List).first, {
        'kind': 'size',
        'id': 'WINGS:6pc',
        'price': '13.95',
      });
      expect(key('prices-ahead-set:7'), findsNothing);
    });

    testWidgets('prices that started by themselves meanwhile are said in the hub\'s words, and read away', (
      tester,
    ) async {
      final t = await pumpWaiting(tester);
      t.hub.pricesStarted.add(7);
      final asks = t.hub.pricesAheadAsks;
      await start(tester);
      expect(await refused(tester), ('Not started', byTheDayWords));
      expect(t.hub.pricesAheadAsks, asks + 1);
      expect(key('prices-ahead-set:7'), findsNothing);
      expect(startedTimes, 0);
    });

    testWidgets('prices somebody took back meanwhile are said so, and read away', (tester) async {
      final t = await pumpWaiting(tester);
      await openStart(tester);
      t.hub.pricesAhead = []; // taken back at the office: the menu keeps its prices
      final asks = t.hub.pricesAheadAsks;
      await pressOver(tester, 'prices-end-yes');
      expect(await refused(tester), ('Not started', 'Those prices do not wait any more.'));
      expect(t.hub.pricesAheadAsks, asks + 1);
      expect(key('prices-ahead-set:7'), findsNothing);
      expect(key('prices-ahead-said'), findsNothing);
    });

    for (final (status, word, message) in const [
      (422, 'nothing_new', 'Starting these prices now would change nothing: the menu has them already.'),
      (409, 'cannot_start', 'The hub could not put those prices on the menu, so nothing was changed.'),
      (409, 'comes_back', 'Those prices come back after a stretch of days. To have them back now, end that stretch.'),
      (422, 'bad_price', "size 'GTC:quart': None is not a price."),
    ]) {
      testWidgets('what the hub refuses as $word is said in its words', (tester) async {
        final t = await pumpWaiting(
          tester,
          hub: (hub) => hub.refusePricesStart = (status, {'error': word, 'message': message}),
        );
        final asks = t.hub.pricesAheadAsks;
        await start(tester);
        expect(await refused(tester), ('Not started', message));
        expect(key('prices-ahead-said'), findsNothing);
        expect(startedTimes, 0);
        expect(t.hub.pricesAheadAsks, asks + 1, reason: 'the list is read again where it may say otherwise');
        expect(key('prices-ahead-set:7'), findsOneWidget);
        expect(enabled(tester, 'prices-ahead-start:7'), isTrue);
      });
    }

    testWidgets('a hub from before this is said to need an update, and nothing is read again for it', (tester) async {
      final t = await pumpWaiting(tester, hub: (hub) => hub.pricesNoStart = true);
      final asks = t.hub.pricesAheadAsks;
      await start(tester);
      expect(await refused(tester), ('Not started', 'This hub cannot start prices early yet. Update the hub.'));
      expect(key('prices-ahead-said'), findsNothing, reason: 'nothing says they were started');
      expect(t.hub.pricesAheadAsks, asks);
      expect(key('prices-ahead-set:7'), findsOneWidget);
      expect(startedTimes, 0);
    });

    testWidgets('such a hub that answers the call is not for it (405) is said the same', (tester) async {
      await pumpWaiting(tester, hub: (hub) => hub.refusePricesStart = (405, 'Method Not Allowed'));
      await start(tester);
      expect(await refused(tester), ('Not started', pricesStartOldHub));
    });

    testWidgets('a hub that lists no revision is older still: it is said the same, without the box or a call', (
      tester,
    ) async {
      final t = await pumpWaiting(tester, ran: null);
      await openStart(tester);
      expect(key('prices-end-box'), findsNothing);
      expect(await refused(tester), ('Not started', pricesStartOldHub));
      expect(t.hub.pricesBegunAuths, isEmpty);
    });

    testWidgets('a hub that does not answer is said so', (tester) async {
      final t = await pumpWaiting(tester);
      await openStart(tester);
      t.hub.down = true;
      final asks = t.hub.pricesAheadAsks;
      await pressOver(tester, 'prices-end-yes');
      expect(await refused(tester), ('Not started', 'The hub is not answering: nothing was started.'));
      expect(t.hub.pricesBegunAuths, isEmpty, reason: 'it was never reached');
      expect(t.hub.pricesAheadAsks, asks);
      expect(key('prices-ahead-set:7'), findsOneWidget);
      expect(startedTimes, 0);
    });

    testWidgets('a hub that is the standby took nothing: with no other to ask, it is said as one that does not '
        'answer', (tester) async {
      final t = await pumpWaiting(
        tester,
        hub: (hub) => hub.refusePricesStart = (
          503,
          {'error': 'read_only', 'message': 'This hub is the standby: it changes nothing until it takes over.'},
        ),
      );
      await start(tester);
      expect(await refused(tester), ('Not started', 'The hub is not answering: nothing was started.'));
      expect(t.hub.pricesAhead, hasLength(1));
      expect(startedTimes, 0);
    });

    testWidgets('a hub that took the press and let no answer back: the screen does not say nothing was started, '
        'asks no second time, and reads the list, which says they are', (tester) async {
      final t = await pumpWaiting(
        tester,
        hub: (hub) => hub
          ..pricesStartDeaf = true
          ..pricesBegunBack = eveEnds(),
      );
      await start(tester);
      expect(await refused(tester), ('Not started', pricesStartUnsure));
      expect(t.hub.pricesBegun, hasLength(1), reason: 'sent once');
      expect(key('prices-ahead-set:7'), findsNothing, reason: 'the list read again says they are on the menu');
      expect(key('prices-ahead-set:8'), findsOneWidget);
      expect(startedTimes, 0, reason: 'nobody was told they were started: the list says it');
    });

    testWidgets('where the hour is over the PIN is asked for once, and the same goes with the new session', (
      tester,
    ) async {
      var session = 'tok-admin';
      var asked = 0;
      final t = await pumpWaiting(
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
      await start(tester);
      expect(asked, 1);
      expect(t.hub.pricesBegunAuths, ['Bearer tok-old', 'Bearer tok-admin']);
      expect(starts(t.hub), [
        [
          7,
          {'revision': 12, 'prices': eveShown},
        ],
      ]);
      expect(key('prices-ahead-set:7'), findsNothing);
      expect(startedTimes, 1);
    });

    testWidgets('with no PIN given then, the hour is said to be over and nothing is started', (tester) async {
      var session = 'tok-admin';
      final t = await pumpWaiting(
        tester,
        token: () => session,
        hub: (hub) => hub.expiredTokens.add('tok-old'),
        signIn: () async => false,
      );
      session = 'tok-old';
      await start(tester);
      expect(await refused(tester), ('Not started', pricesAheadHourOver));
      expect(t.hub.pricesBegun, isEmpty);
      expect(key('prices-ahead-set:7'), findsOneWidget);
    });
  });

  group('while the menu editor behind holds changes nobody saved', () {
    testWidgets('nothing is started: a box says to save first, and neither the box of prices nor the hub is asked', (
      tester,
    ) async {
      var dirty = true;
      final t = await pumpWaiting(tester, unsaved: () => dirty);
      await openStart(tester);
      expect(key('prices-end-box'), findsNothing);
      expect(await refused(tester), ('Save your changes first', pricesStartUnsaved));
      expect(t.hub.pricesBegunAuths, isEmpty);
      expect(key('prices-ahead-set:7'), findsOneWidget);
      // asked at each press: once they are saved, or kept for a day here, the same press opens the box
      dirty = false;
      await start(tester);
      expect(t.hub.pricesBegun, hasLength(1));
      expect(startedTimes, 1);
    });

    testWidgets('from the page of every price with a price typed: the box says so, and the price stays typed', (
      tester,
    ) async {
      final t = await pumpEditor(tester, waiting: [eveWaits()]);
      t.hub.pricesRan = [];
      await page.open(tester, 'mains');
      await page.type(tester, 'GTC:quart', '27.45');
      await page.bring(tester, 'prices-ahead');
      await tester.tap(key('prices-ahead'));
      await tester.pumpAndSettle();
      final reads = t.hub.adminMenuAsks;
      await openStart(tester);
      expect(key('prices-end-box'), findsNothing);
      expect(await refused(tester), ('Save your changes first', pricesStartUnsaved));
      expect(t.hub.pricesBegunAuths, isEmpty);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(t.hub.adminMenuAsks, reads, reason: 'the menu is not read again under what was typed');
      await page.bring(tester, 'prices/GTC:quart');
      expect(page.boxOf(tester, 'GTC:quart'), '27.45');
      expect(find.text('Save 1'), findsOneWidget);
    });

    testWidgets('from the page with nothing typed: they are started, and the editor reads the menu again, so its '
        'boxes hold the prices that started', (tester) async {
      final t = await pumpEditor(tester, waiting: [eveWaits(last: null)]);
      t.hub.pricesRan = [];
      t.hub.pricesRevision = t.hub.adminMenu!['revision'] as int;
      await page.bring(tester, 'prices-ahead');
      await tester.tap(key('prices-ahead'));
      await tester.pumpAndSettle();
      final reads = t.hub.adminMenuAsks;
      await start(tester);
      expect(t.hub.pricesBegun, hasLength(1));
      expect(find.text(startedWords), findsOneWidget);
      expect(t.hub.adminMenuAsks, reads + 1);
      expect(find.byType(PricesAheadScreen), findsOneWidget, reason: 'the screen in front stays where it is');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(tester.widget<Badge>(key('prices-ahead-mark')).isLabelVisible, isFalse, reason: 'nothing waits now');
    });
  });

  group('a start, told by the hub', () {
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
      final (hub, live, api) = await liveList(tester, [eveWaits(), nextWeek()]);
      hub.pricesBegunBack = eveEnds();
      await start(tester);
      final asks = hub.pricesAheadAsks;
      await told(tester, live);
      expect(hub.pricesAheadAsks, asks + 1, reason: 'it looked');
      expect(marked(tester), isFalse);
      await finish(tester, live, api);
    });

    testWidgets('one made at another terminal is a mark on Read again: the list moves only when that is pressed', (
      tester,
    ) async {
      final (hub, live, api) = await liveList(tester, [eveWaits(), nextWeek()]);
      const names = ['prices-ahead-acts:7', 'prices-ahead-start:7', 'prices-ahead-set-row:5'];
      await bring(tester, 'prices-ahead-set-row:5'); // (the set after it, under its prices and its buttons)
      final before = [for (final name in names) tester.getRect(key(name))];
      hub
        ..pricesAhead = [nextWeek(), eveEnds()]
        ..pricesRevision = 13;
      await told(tester, live);
      expect(marked(tester), isTrue);
      expect([for (final name in names) tester.getRect(key(name))], before, reason: 'the list is as it was');
      // pressed here all the same before reading: the hub says they wait no longer, and the list is read
      await start(tester);
      expect(await refused(tester), ('Not started', 'Those prices do not wait any more.'));
      expect(key('prices-ahead-set:7'), findsNothing);
      expect(key('prices-ahead-set:8'), findsOneWidget);
      expect(marked(tester), isFalse);
      await finish(tester, live, api);
    });
  });
}
