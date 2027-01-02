import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/prices_ahead.dart';
import 'package:pos_app/screens/prices_ahead_add.dart';
import 'package:pos_app/screens/prices_ahead_screen.dart';

import 'hub.dart';
import 'price_changes_test.dart' show size;
import 'prices_ahead_change_test.dart' show pressOver;
import 'prices_ahead_end_test.dart' show answered, refused, weekBack;
import 'prices_ahead_last_day_test.dart' show lastSays, pickOn, pressLast;
import 'prices_ahead_name_test.dart' show bring, heading, typeName;
import 'prices_ahead_start_test.dart' show eveName, eveWaits;
import 'prices_ahead_test.dart';
import 'prices_page_test.dart' as page;

/// Adding to prices that wait (docs/prices-ahead.md, "Add to prices that wait"): new prices kept for a day
/// on which prices wait already may join those, in place of waiting as prices of their own for the same
/// day. The hub adds them and refuses what it must (`backend/tests/menu/test_prices_ahead_add.py`); these
/// tests are about the app: that the box comes at the press of "Keep for that day" and only where
/// something waits for the day picked, what it says, that nothing is asked of the hub before an answer in
/// it, that the hub is told the prices as the box said them (their day and their last day), what the
/// screen says of each answer, and that nothing on the screen moves by itself.
///
/// The clock stands at Friday, December 11, 2026 (`now`): New Year's Eve waits for Thursday the 31st, with
/// Friday, January 1 as its last day.

/// The dish and the option that were forgotten, as they stand in the boxes of the page.
const forgotten = [PriceToKeep.size('EGGROLL:regular', '5.45'), PriceToKeep.option('addons:shrimp', '3.50')];

/// What the hub is told of them.
const forgottenSent = [
  {'kind': 'size', 'id': 'EGGROLL:regular', 'price': '5.45'},
  {'kind': 'option', 'id': 'addons:shrimp', 'price': '3.50'},
];

/// A beer the host kept yesterday for the same Thursday, with no last day and no name.
Map<String, dynamic> beerWaits() => {
  ...waits(
    9,
    '2026-12-31',
    by: 'Holly',
    at: '2026-12-10T21:40:00',
    sizes: [
      {'id': 'TSINGTAO:bottle', ...size('Drinks', 'Tsingtao', null, '6.50', '7.00')},
    ],
  ),
  'last': null,
  'back_from': null,
  'name': null,
};

const eveAsks =
    "New Year's Eve already waits for Thursday, December 31: 3 prices, last day Friday, January 1, 2027. "
    'Added, the 2 new prices start and end with them: the prices from before come back Saturday, January 2, '
    '2027. Kept apart, they wait on their own for the same day.';
const eveAdded =
    "Added: 2 new prices wait with New Year's Eve for Thursday, December 31. Their last day is Friday, "
    'January 1, 2027: after it the prices from before come back.';
const changedWords =
    'The days of those prices were changed since this list was read, here or at another terminal. Nothing '
    'was added: look at the list, then keep the new prices again.';

/// The screen with the forgotten prices in the boxes, on a hub where [waiting] waits (New Year's Eve
/// alone, when left out), and Thursday the 31st picked for them.
Future<Terminal> pumpForgotten(
  WidgetTester tester, {
  List<Map<String, dynamic>>? waiting,
  List<PriceToKeep> fresh = forgotten,
  Size size = const Size(800, 1000),
  double scale = 1,
  void Function(Hub hub)? hub,
  String Function()? token,
  Future<bool> Function()? signIn,
}) async {
  final t = await pumpAhead(
    tester,
    waiting: waiting ?? [eveWaits()],
    fresh: fresh,
    size: size,
    scale: scale,
    hub: hub,
    token: token,
    signIn: signIn,
  );
  await pickDay(tester, 31);
  return t;
}

/// What [hub] was asked to add, in order: the number of each set and the body that came with it.
List<List<Object?>> addings(Hub hub) => [
  for (final (id, body) in hub.pricesAdded) [id, body],
];

/// That [hub] was asked for nothing: no add and no keep, and the page was told of none.
void expectNothingAsked(Hub hub) {
  expect(addings(hub), isEmpty);
  expect(hub.pricesKept, isEmpty);
  expect(keptTimes, 0);
}

/// Brings the line of the list that says [words] on the screen, however far down it stands.
Future<void> bringWords(WidgetTester tester, String words) async {
  await tester.scrollUntilVisible(
    find.text(words),
    120,
    scrollable: find.descendant(of: key('prices-ahead-list'), matching: find.byType(Scrollable)).first,
  );
  await tester.pump();
}

/// What the box of the new prices says and holds: how many, the day, and whether Keep can be pressed.
(String, String, bool) boxSays(WidgetTester tester) => (
  said(tester, 'prices-ahead-fresh'),
  tester.widget<Text>(find.descendant(of: key('prices-ahead-day'), matching: find.bySubtype<Text>())).data!,
  enabled(tester, 'prices-ahead-keep'),
);

void main() {
  PricesAheadSet set(Map<String, dynamic> json) => PricesAheadSet.fromJson(json);

  group('what new prices could join', () {
    test('is everything that waits for the day picked as its first, in the order of the list', () {
      final list = PricesAhead.fromJson({
        'waiting': [
          nextWeek(), // (the 18th)
          eveWaits(),
          {...weekBack(), 'day': '2026-12-31'}, // (prices that come back on the 31st: the hub's own)
          beerWaits(),
          {...beerWaits(), 'id': 11, 'day': 'x'}, // (a day the hub wrote as none)
        ],
      });
      expect([for (final set in waitingFor(list, DateTime(2026, 12, 31))) set.id], [7, 9]);
      expect([for (final set in waitingFor(list, DateTime(2026, 12, 18))) set.id], [5]);
      expect(waitingFor(list, DateTime(2026, 12, 30)), isEmpty);
      expect(waitingFor(list, DateTime(2027, 1, 1)), isEmpty, reason: 'a last day is not the day they start');
      expect(waitingFor(null, DateTime(2026, 12, 31)), isEmpty);
      expect(waitingFor(const PricesAhead(), DateTime(2026, 12, 31)), isEmpty);
    });
  });

  group('what the box says', () {
    final day = DateTime(2026, 12, 31);
    String asks(Map<String, dynamic> waiting, {int count = 2, DateTime? last, String name = ''}) =>
        addAskWords([set(waiting)], count: count, day: day, last: last, name: name, now: now());

    test('of prices with a name and a last day: what waits, that the new ones end with them, and the other way', () {
      expect(asks(eveWaits()), eveAsks);
    });

    test('of one new price, and of one price that waits', () {
      expect(
        asks(eveWaits(), count: 1),
        "New Year's Eve already waits for Thursday, December 31: 3 prices, last day Friday, January 1, 2027. "
        'Added, the 1 new price starts and ends with them: the price from before comes back Saturday, '
        'January 2, 2027. Kept apart, it waits on its own for the same day.',
      );
      expect(
        asks(beerWaits(), count: 1),
        '1 price already waits for Thursday, December 31, with no last day. Added, the 1 new price starts with '
        'it and stays until you change it. Kept apart, it waits on its own for the same day.',
      );
      // one price that waits under a name is one price there too
      expect(
        asks({...beerWaits(), 'name': 'Beer night'}, count: 1),
        'Beer night already waits for Thursday, December 31: 1 price, with no last day. Added, the 1 new price '
        'starts with it and stays until you change it. Kept apart, it waits on its own for the same day.',
      );
    });

    test('of prices nobody named and with no last day: the new ones stay as they do', () {
      expect(
        asks(beerWaits()),
        '1 price already waits for Thursday, December 31, with no last day. Added, the 2 new prices start with '
        'it and stay until you change them. Kept apart, they wait on their own for the same day.',
      );
      expect(
        asks(eveWaits(name: null, last: null)),
        '3 prices already wait for Thursday, December 31, with no last day. Added, the 2 new prices start with '
        'them and stay until you change them. Kept apart, they wait on their own for the same day.',
      );
      expect(
        asks(eveWaits(last: null)),
        "New Year's Eve already waits for Thursday, December 31: 3 prices, with no last day. Added, the 2 new "
        'prices start with them and stay until you change them. Kept apart, they wait on their own for the '
        'same day.',
      );
      expect(
        asks(eveWaits(name: null)),
        '3 prices already wait for Thursday, December 31, last day Friday, January 1, 2027. Added, the 2 new '
        'prices start and end with them: the prices from before come back Saturday, January 2, 2027. Kept '
        'apart, they wait on their own for the same day.',
      );
    });

    test('a last day picked for the new prices that is not theirs is said to go unused, and a name typed', () {
      const head =
          "New Year's Eve already waits for Thursday, December 31: 3 prices, last day Friday, January 1, 2027.";
      const added =
          'Added, the 2 new prices start and end with them: the prices from before come back Saturday, '
          'January 2, 2027.';
      const apart = 'Kept apart, they wait on their own for the same day.';
      expect(
        asks(eveWaits(), last: DateTime(2027, 1, 3)),
        '$head $added The last day picked here (Sunday, January 3, 2027) is not used for them. $apart',
      );
      expect(asks(eveWaits(), name: 'Eve'), '$head $added The name typed here is not used for them. $apart');
      expect(
        asks(eveWaits(), last: DateTime(2026, 12, 31), name: 'Eve'),
        '$head $added The last day picked here (Thursday, December 31) and the name typed here are not used for '
        'them. $apart',
      );
      // the last day they have, and the name they have, are theirs: nothing goes unused
      expect(asks(eveWaits(), last: DateTime(2027), name: eveName), eveAsks);
      // prices with no last day take none: one picked goes unused, of one new price as of several
      expect(
        asks(beerWaits(), count: 1, last: DateTime(2027)),
        '1 price already waits for Thursday, December 31, with no last day. Added, the 1 new price starts with '
        'it and stays until you change it. The last day picked here (Friday, January 1, 2027) is not used for '
        'it. Kept apart, it waits on its own for the same day.',
      );
    });

    test('where prices were kept for the day more than once, that each stands by itself', () {
      final sets = [set(eveWaits()), set(beerWaits())];
      String several({int count = 2, DateTime? last, String name = ''}) =>
          addAskWords(sets, count: count, day: day, last: last, name: name, now: now());
      expect(
        several(),
        'Prices already wait for Thursday, December 31: they were kept 2 times, and each stands by itself in '
        'the list. Added to one, the 2 new prices start and end with it. Kept apart, they wait on their own '
        'for the same day.',
      );
      expect(
        several(count: 1, last: DateTime(2027), name: 'Eve'),
        'Prices already wait for Thursday, December 31: they were kept 2 times, and each stands by itself in '
        'the list. Added to one, the 1 new price starts and ends with it. The last day picked here and the '
        'name typed here are not used for it. Kept apart, it waits on its own for the same day.',
      );
      expect(several(last: DateTime(2027)), contains(' The last day picked here is not used for them. '));
      expect(several(name: 'Eve'), contains(' The name typed here is not used for them. '));
    });

    test('of each of several: its name or who kept it, how many prices, and its last day', () {
      expect(addToWords(set(eveWaits()), now()), "New Year's Eve · 3 prices · last day Fri, Jan 1, 2027");
      expect(addToWords(set(beerWaits()), now()), '1 price · no last day · kept yesterday by Holly');
      expect(addToWords(set(eveWaits(name: null)), now()), '3 prices · last day Fri, Jan 1, 2027 · kept Dec 1 by Mike');
      expect(addToWords(const PricesAheadSet(id: 4), now()), '0 prices · no last day · kept');
    });

    test('once they are added: with what they wait, for what day, and when they end', () {
      expect(addedSaid(2, set(eveWaits()), day, now()), eveAdded);
      expect(
        addedSaid(1, set(eveWaits()), day, now()),
        "Added: 1 new price waits with New Year's Eve for Thursday, December 31. Its last day is Friday, "
        'January 1, 2027: after it the price from before comes back.',
      );
      expect(
        addedSaid(2, set(beerWaits()), day, now()),
        'Added: 2 new prices wait with the others for Thursday, December 31. Until then everything rings as '
        'it does now.',
      );
      expect(
        addedSaid(1, set(eveWaits(last: null)), day, now()),
        "Added: 1 new price waits with New Year's Eve for Thursday, December 31. Until then everything rings "
        'as it does now.',
      );
    });
  });

  group('an add the hub did not take', () {
    const hourOver = 'the hour is over';
    String says(ApiException err) => notAdded(err, hourOver: hourOver);

    test('is said in the hub\'s own words where it has some', () {
      for (final (status, word) in const [
        (409, 'changed'),
        (409, 'already_waits'),
        (409, 'comes_back'),
        (409, 'started'),
        (404, 'no_such_set'),
        (422, 'nothing_new'),
        (422, 'bad_price'),
        (503, 'read_only'),
      ]) {
        final err = answered(status, detail: {'error': word, 'message': 'The hub says $word.'});
        expect(says(err), 'The hub says $word.', reason: word);
      }
    });

    test('and in the app\'s where it has none', () {
      expect(says(answered(409, detail: {'error': 'stale', 'revision': 9})), pricesAddStale);
      expect(says(answered(401)), hourOver);
      expect(says(answered(403, detail: {'error': 'not_allowed'})), hourOver);
      // a hub that does not know the call is from before it: with the hub's word, the prices are gone
      expect(says(answered(404, detail: 'Not Found')), pricesAddOldHub);
      expect(says(answered(404)), pricesAddOldHub);
      expect(says(answered(405, detail: 'Method Not Allowed')), pricesAddOldHub);
      expect(says(answered(404, detail: {'error': 'no_such_set'})), 'The hub refused (no_such_set).');
      expect(says(answered(null, unsure: true)), pricesAddUnsure);
      expect(says(answered(200, unsure: true)), pricesAddUnsure); // it said yes, in words this app cannot read
      expect(says(answered(null)), 'The hub is not answering: nothing was added.');
      expect(says(answered(500)), 'The hub refused.');
      expect(says(answered(422, detail: {'error': 'bad_price'})), 'The hub refused (bad_price).');
    });

    test('has the list read again where the hub\'s list says something else, or nobody knows', () {
      expect(addReadsAgain(answered(409, detail: {'error': 'changed', 'message': 'x'})), isTrue);
      expect(addReadsAgain(answered(409, detail: {'error': 'stale', 'revision': 9})), isTrue);
      expect(addReadsAgain(answered(404, detail: {'error': 'no_such_set', 'message': 'x'})), isTrue);
      expect(addReadsAgain(answered(null, unsure: true)), isTrue);
      // an older hub's list is as it was, as is the list of one that could not read a price or was not reached
      expect(addReadsAgain(answered(404, detail: 'Not Found')), isFalse);
      expect(addReadsAgain(answered(405)), isFalse);
      expect(addReadsAgain(answered(422, detail: {'error': 'bad_price', 'message': 'x'})), isFalse);
      expect(addReadsAgain(answered(401)), isFalse);
      expect(addReadsAgain(answered(null)), isFalse);
    });
  });

  group('Keep for a day on which prices wait', () {
    testWidgets('asks first: the box says what waits, and nothing is asked of the hub before an answer', (
      tester,
    ) async {
      final t = await pumpForgotten(tester);
      expect(key('prices-add-box'), findsNothing);
      await pressKeep(tester);
      expect(key('prices-add-box'), findsOneWidget);
      expect(find.text(pricesAddTitle), findsOneWidget);
      expect(said(tester, 'prices-add-says'), eveAsks);
      // the three answers, in the order the app's boxes have them: the other way, Cancel, and the press
      final buttons = [
        for (final name in ['prices-add-apart', 'prices-add-no', 'prices-add-yes'])
          tester.widget<Text>(find.descendant(of: key(name), matching: find.bySubtype<Text>())).data,
      ];
      expect(buttons, ['Keep apart', 'Cancel', 'Add']);
      expect(tester.widget(key('prices-add-yes')), isA<FilledButton>());
      expect(tester.widget(key('prices-add-apart')), isA<TextButton>());
      expectNothingAsked(t.hub);
      expect(t.hub.pricesAheadAsks, 1);
    });

    testWidgets('Cancel keeps nothing: the prices, the day and the name stand as they were', (tester) async {
      final t = await pumpForgotten(tester);
      await typeName(tester, 'Forgotten');
      final was = boxSays(tester);
      final box = tester.getRect(key('prices-ahead-box')), title = tester.getRect(key('prices-ahead-waiting'));
      await pressKeep(tester);
      await pressOver(tester, 'prices-add-no');
      expect(key('prices-add-box'), findsNothing);
      expectNothingAsked(t.hub);
      expect(counts, [1]);
      expect(boxSays(tester), was);
      expect(was, ('New price for 1 size and 1 option', 'Thu, Dec 31', true));
      expect(
        tester
            .widget<TextField>(find.descendant(of: key('prices-ahead-name'), matching: find.byType(TextField)))
            .controller!
            .text,
        'Forgotten',
      );
      expect((tester.getRect(key('prices-ahead-box')), tester.getRect(key('prices-ahead-waiting'))), (box, title));
      // and so does a tap beside the box
      await pressKeep(tester);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(key('prices-add-box'), findsNothing);
      expectNothingAsked(t.hub);
      expect(boxSays(tester), was);
    });

    testWidgets('Add has the hub add them to those prices as the box said them, and they are listed with them', (
      tester,
    ) async {
      // (next week's price is the soonest, so it is the one that is open as the list comes up)
      final t = await pumpForgotten(tester, waiting: [nextWeek(), eveWaits()]);
      expect(key('prices-ahead-back:7'), findsNothing);
      final title = tester.getRect(key('prices-ahead-waiting')), box = tester.getRect(key('prices-ahead-box'));
      final dayButton = tester.getRect(key('prices-ahead-day')), keep = tester.getRect(key('prices-ahead-keep'));
      await pressKeep(tester);
      await pressOver(tester, 'prices-add-yes');
      expect(addings(t.hub), [
        [
          7,
          {'revision': 7, 'day': '2026-12-31', 'last': '2027-01-01', 'prices': forgottenSent},
        ],
      ]);
      expect(t.hub.pricesAddedAuths, ['Bearer tok-admin']);
      expect(t.hub.pricesKept, isEmpty, reason: 'they are not kept a second time, as prices of their own');
      expect(key('prices-ahead-refused'), findsNothing);
      expect(find.text(eveAdded), findsOneWidget);
      // the page is told as after a keep, and as many wait as did: two, not three
      expect(keptTimes, 1);
      expect(counts, [2, 2]);
      expect(t.hub.pricesAhead, hasLength(2));
      // nothing is left to keep, and nothing over the list moved for it
      expect(boxSays(tester), ('No box holds a new price', 'Pick the day', false));
      expect(tester.getRect(key('prices-ahead-waiting')), title);
      expect(tester.getRect(key('prices-ahead-box')), box);
      expect(tester.getRect(key('prices-ahead-day')), dayButton);
      expect(tester.getRect(key('prices-ahead-keep')), keep);
      // pressed again, nothing more is sent
      await tester.tap(key('prices-ahead-keep'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(addings(t.hub), hasLength(1));
      // New Year's Eve is open, as it is what was just done, and lists the two after its own
      await bring(tester, 'prices-ahead-back:7');
      expect(heading(tester, 7), "New Year's Eve · Starts Thursday, December 31");
      await bringWords(tester, 'addons:shrimp');
      expect(rows(tester).where((row) => row.$2.endsWith(r'to $5.45') || row.$2.endsWith(r'to $3.50')), [
        ('EGGROLL:regular', r'$1.00 to $5.45'),
        ('addons:shrimp', r'$1.00 to $3.50'),
      ]);
      final eve = t.hub.pricesAhead!.last;
      expect(((eve['sizes'] as List).length, (eve['options'] as List).length), (3, 2));
    });

    testWidgets('a read of the list that was out while they were added does not put the old list back', (tester) async {
      final t = await pumpForgotten(tester);
      await pressKeep(tester);
      // a read of the list is out, and the hub is slow to answer it (the button lies under the box: it is
      // pressed as it would have been just before the box came up)
      final held = t.hub.pricesAheadHeld = Completer<void>();
      tester.widget<IconButton>(key('prices-ahead-refresh')).onPressed!();
      await tester.pump();
      await pressOver(tester, 'prices-add-yes');
      expect(addings(t.hub), hasLength(1));
      expect(find.text(eveAdded), findsOneWidget);
      final added = [...t.hub.pricesAhead!];
      // the answer to the read says what was true when it was asked for: three prices waited
      t.hub
        ..pricesAhead = [eveWaits()]
        ..pricesAheadHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      t.hub.pricesAhead = added;
      await bringWords(tester, 'addons:shrimp');
      expect(
        rows(tester).map((row) => row.$1),
        containsAll(['EGGROLL:regular', 'addons:shrimp']),
        reason: 'the add since is what is true',
      );
      expect(tester.widget<IconButton>(key('prices-ahead-refresh')).onPressed, isNotNull);
    });

    testWidgets('Keep apart keeps them as always: for the day, with the last day and the name picked', (tester) async {
      final t = await pumpForgotten(tester);
      await pressLast(tester);
      await pickOn(tester, 31);
      await typeName(tester, 'Forgotten');
      await pressKeep(tester);
      expect(
        said(tester, 'prices-add-says'),
        contains(' The last day picked here (Thursday, December 31) and the name typed here are not used for them. '),
      );
      await pressOver(tester, 'prices-add-apart');
      expect(addings(t.hub), isEmpty);
      expect(t.hub.pricesKept, [
        {'day': '2026-12-31', 'last': '2026-12-31', 'name': 'Forgotten', 'prices': forgottenSent, 'revision': 7},
      ]);
      expect(keptTimes, 1);
      expect(counts, [1, 2]);
      expect(key('prices-ahead-set:101'), findsOneWidget);
      expect(
        find.text(
          '2 new prices wait for Thursday, December 31. Their last day is Thursday, December 31: after it the '
          'prices from before come back.',
        ),
        findsOneWidget,
      );
      expect(boxSays(tester), ('No box holds a new price', 'Pick the day', false));
    });

    testWidgets('added, a last day picked and a name typed go nowhere, and the boxes are empty again', (tester) async {
      final t = await pumpForgotten(tester);
      await pressLast(tester);
      await pickOn(tester, 31);
      await typeName(tester, 'Forgotten');
      await pressKeep(tester);
      await pressOver(tester, 'prices-add-yes');
      expect(addings(t.hub).single, [
        7,
        {'revision': 7, 'day': '2026-12-31', 'last': '2027-01-01', 'prices': forgottenSent},
      ]);
      expect(find.text(eveAdded), findsOneWidget);
      // the prices went, and what was picked for them went with them, as after a keep
      expect(boxSays(tester), ('No box holds a new price', 'Pick the day', false));
      expect(lastSays(tester), 'No last day');
      expect(
        tester
            .widget<TextField>(find.descendant(of: key('prices-ahead-name'), matching: find.byType(TextField)))
            .controller!
            .text,
        '',
      );
      // and New Year's Eve has its name and its last day still
      expect(heading(tester, 7), "New Year's Eve · Starts Thursday, December 31");
      expect((t.hub.pricesAhead!.single['name'], t.hub.pricesAhead!.single['last']), (eveName, '2027-01-01'));
    });

    testWidgets('prices with no last day are added to as that: the hub is told they have none', (tester) async {
      final t = await pumpForgotten(tester, waiting: [beerWaits()]);
      await pressKeep(tester);
      expect(said(tester, 'prices-add-says'), startsWith('1 price already waits for Thursday, December 31, with no'));
      await pressOver(tester, 'prices-add-yes');
      final [id, body] = addings(t.hub).single;
      expect(id, 9);
      expect(body, {'revision': 7, 'day': '2026-12-31', 'last': null, 'prices': forgottenSent});
      expect((body! as Map).containsKey('last'), isTrue, reason: 'said, not left out');
      expect(
        find.text(
          'Added: 2 new prices wait with the others for Thursday, December 31. Until then everything rings as '
          'it does now.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('with nothing waiting for the day picked no box comes: they are kept as always', (tester) async {
      // (next week's price waits for the 18th, and on the 31st prices come back, which are the hub's own)
      final back = {...weekBack(), 'day': '2026-12-31'};
      final t = await pumpForgotten(tester, waiting: [nextWeek(), back]);
      await pressKeep(tester);
      expect(key('prices-add-box'), findsNothing);
      expect(addings(t.hub), isEmpty);
      expect(t.hub.pricesKept.single, {'day': '2026-12-31', 'prices': forgottenSent, 'revision': 7});
      expect(keptTimes, 1);
    });

    testWidgets('where prices were kept for the day more than once, Add asks which they join', (tester) async {
      final t = await pumpForgotten(tester, waiting: [eveWaits(), beerWaits()]);
      await pressKeep(tester);
      expect(said(tester, 'prices-add-says'), startsWith('Prices already wait for Thursday, December 31: they were'));
      await pressOver(tester, 'prices-add-yes');
      expect(key('prices-add-box'), findsNothing);
      expect(key('prices-add-which'), findsOneWidget);
      expect(find.text(pricesAddWhichTitle), findsOneWidget);
      expect(
        [
          for (final id in [7, 9])
            tester.widget<Text>(find.descendant(of: key('prices-add-to:$id'), matching: find.bySubtype<Text>())).data,
        ],
        ["New Year's Eve · 3 prices · last day Fri, Jan 1, 2027", '1 price · no last day · kept yesterday by Holly'],
      );
      expect(addings(t.hub), isEmpty, reason: 'nothing is asked of the hub before one is picked');
      await pressOver(tester, 'prices-add-to:9');
      expect(addings(t.hub), [
        [
          9,
          {'revision': 7, 'day': '2026-12-31', 'last': null, 'prices': forgottenSent},
        ],
      ]);
      expect(t.hub.pricesKept, isEmpty);
      expect(find.textContaining('Added: 2 new prices wait with the others'), findsOneWidget);
      expect(keptTimes, 1);
      expect(counts, [2, 2]);
    });

    testWidgets('and the box that asks which, closed, adds nothing', (tester) async {
      final t = await pumpForgotten(tester, waiting: [eveWaits(), beerWaits()]);
      final was = boxSays(tester);
      await pressKeep(tester);
      await pressOver(tester, 'prices-add-yes');
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(key('prices-add-which'), findsNothing);
      expectNothingAsked(t.hub);
      expect(boxSays(tester), was);
      // the other one, picked the second time
      await pressKeep(tester);
      await pressOver(tester, 'prices-add-yes');
      await pressOver(tester, 'prices-add-to:7');
      expect(addings(t.hub).single.first, 7);
      expect(find.text(eveAdded), findsOneWidget);
    });

    testWidgets('while the hub is asked the button waits, and nothing on the screen moves', (tester) async {
      final held = Completer<void>();
      final t = await pumpForgotten(tester);
      t.hub.pricesAddHeld = held;
      final keep = tester.getRect(key('prices-ahead-keep')), title = tester.getRect(key('prices-ahead-waiting'));
      await pressKeep(tester);
      await tester.tap(key('prices-add-yes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // (the box is gone)
      expect(key('prices-add-box'), findsNothing);
      expect(enabled(tester, 'prices-ahead-keep'), isFalse);
      expect(enabled(tester, 'prices-ahead-day'), isFalse);
      expect(
        find.descendant(of: key('prices-ahead-keep'), matching: find.byType(CircularProgressIndicator)),
        findsOneWidget,
      );
      expect(tester.getRect(key('prices-ahead-keep')), keep);
      expect(tester.getRect(key('prices-ahead-waiting')), title);
      expect(keptTimes, 0);
      t.hub.pricesAddHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(keptTimes, 1);
      expect(addings(t.hub), hasLength(1));
      expect(find.text(eveAdded), findsOneWidget);
    });
  });

  group('what the hub refuses of an add', () {
    /// Presses Keep and then Add in the box, and reads the box that says it was not done.
    Future<(String, String)> addRefused(WidgetTester tester) async {
      await pressKeep(tester);
      await pressOver(tester, 'prices-add-yes');
      return refused(tester);
    }

    const stay = ('New price for 1 size and 1 option', 'Thu, Dec 31', true);

    testWidgets('prices whose last day was changed at another terminal are not added to: the list is read again', (
      tester,
    ) async {
      final t = await pumpForgotten(tester);
      // (at another terminal, after this screen read its list: they now end a day later)
      t.hub.pricesAhead![0] = {...t.hub.pricesAhead![0], 'last': '2027-01-02'};
      expect(await addRefused(tester), ('Not added', changedWords));
      expect(addings(t.hub).single.last, containsPair('last', '2027-01-01'));
      expect((t.hub.pricesAhead!.single['sizes'] as List).length, 2, reason: 'nothing was added');
      expect((keptTimes, t.hub.pricesAheadAsks), (0, 2));
      // the new prices and their day stand as they were, and the list says the days those prices have now
      expect(boxSays(tester), stay);
      await pressKeep(tester);
      expect(said(tester, 'prices-add-says'), contains('last day Saturday, January 2, 2027.'));
      await pressOver(tester, 'prices-add-yes');
      expect(addings(t.hub).last.last, containsPair('last', '2027-01-02'));
      expect(keptTimes, 1);
      expect(key('prices-ahead-refused'), findsNothing);
    });

    testWidgets('prices that were moved to another day are not added to either', (tester) async {
      final t = await pumpForgotten(tester);
      t.hub.pricesAhead![0] = {...t.hub.pricesAhead![0], 'day': '2026-12-30'};
      expect(await addRefused(tester), ('Not added', changedWords));
      expect((keptTimes, t.hub.pricesAheadAsks), (0, 2));
      expect(boxSays(tester), stay);
      // read again, nothing waits for the 31st: Keep keeps them for it, with no box
      await pressKeep(tester);
      expect(key('prices-add-box'), findsNothing);
      expect(t.hub.pricesKept.single['day'], '2026-12-31');
    });

    testWidgets('a price that waits among them already is said in the hub\'s words', (tester) async {
      final t = await pumpForgotten(
        tester,
        fresh: const [PriceToKeep.size('WINGS:6pc', '13.95'), PriceToKeep.size('EGGROLL:regular', '5.45')],
      );
      expect(await addRefused(tester), (
        'Not added',
        'WINGS:6pc already has a new price among these prices. To change one, press it in the list.',
      ));
      expect((keptTimes, t.hub.pricesAheadAsks), (0, 2));
      expect(boxSays(tester), ('New price for 2 sizes', 'Thu, Dec 31', true));
    });

    testWidgets('prices that started meanwhile, and ones somebody took back, are read away', (tester) async {
      for (final (gone, words) in [
        (
          (Hub hub) => hub.pricesStarted.add(7),
          'Those prices started already: they are on the menu now. To change one, type it in its box and press Save.',
        ),
        ((Hub hub) => hub.pricesAhead!.clear(), 'Those prices do not wait any more.'),
      ]) {
        final t = await pumpForgotten(tester);
        gone(t.hub);
        expect(await addRefused(tester), ('Not added', words));
        expect((keptTimes, t.hub.pricesAheadAsks), (0, 2));
        expect(key('prices-ahead-set:7'), findsNothing);
        expect(boxSays(tester), stay);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a menu saved since the editor read it is said so, with what to do', (tester) async {
      final t = await pumpForgotten(
        tester,
        hub: (hub) => hub
          ..pricesStaleChecked = true
          ..pricesRevision = 9,
      );
      expect(await addRefused(tester), ('Not added', pricesAddStale));
      expect((t.hub.pricesAhead!.single['sizes'] as List).length, 2);
      expect((keptTimes, boxSays(tester)), (0, stay));
    });

    testWidgets('the menu the new prices were typed against is what the hub is told, not the one its list says', (
      tester,
    ) async {
      // somebody saved the menu since the editor behind read it at 7: the hub's list says the menu at 9
      final t = await pumpForgotten(
        tester,
        hub: (hub) => hub
          ..pricesRan = []
          ..pricesStaleChecked = true
          ..pricesRevision = 9,
      );
      expect(await addRefused(tester), ('Not added', pricesAddStale));
      expect(addings(t.hub).single.last, containsPair('revision', 7));
      expect((t.hub.pricesAhead!.single['sizes'] as List).length, 2);
    });

    testWidgets('words the hub has for anything else are said as they are', (tester) async {
      for (final (status, word, words) in const [
        (409, 'comes_back', 'Those prices come back after a stretch of days: no new price is added to them.'),
        (422, 'nothing_new', 'None of these is another price than the menu has now.'),
        (422, 'bad_price', "Egg Roll (2): 'abc' is not a price."),
      ]) {
        final t = await pumpForgotten(
          tester,
          hub: (hub) => hub.refusePricesAdd = (status, {'error': word, 'message': words}),
        );
        expect(await addRefused(tester), ('Not added', words));
        // (a price the hub could not read changes nothing of its list: that is not read again)
        expect((keptTimes, t.hub.pricesAheadAsks), (0, status == 409 ? 2 : 1), reason: word);
        expect(boxSays(tester), stay);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a hub from before this says so, and the prices can still be kept apart', (tester) async {
      final t = await pumpForgotten(tester, hub: (hub) => hub.pricesNoAdd = true);
      expect(await addRefused(tester), ('Not added', pricesAddOldHub));
      expect((keptTimes, t.hub.pricesAheadAsks), (0, 1), reason: 'its list is as it was: not read again');
      expect(boxSays(tester), stay);
      await pressKeep(tester);
      await pressOver(tester, 'prices-add-apart');
      expect(t.hub.pricesKept.single, {'day': '2026-12-31', 'prices': forgottenSent, 'revision': 7});
      expect(keptTimes, 1);
    });

    testWidgets('a hub that took the prices and did not answer is not asked twice blindly', (tester) async {
      final t = await pumpForgotten(tester, hub: (hub) => hub.pricesAddDeaf = true);
      expect(await addRefused(tester), ('Not added', pricesAddUnsure));
      expect(addings(t.hub), hasLength(1), reason: 'sent once, not again to be sure');
      expect(keptTimes, 0, reason: 'the page keeps its prices: nobody knows that they were added');
      // the list is read again at once, and shows what the hub did add
      expect(t.hub.pricesAheadAsks, 2);
      expect(boxSays(tester), stay);
      await bringWords(tester, 'addons:shrimp');
      expect(rows(tester), contains(('EGGROLL:regular', r'$1.00 to $5.45')));
    });

    testWidgets('a hub that does not answer adds nothing, and says so', (tester) async {
      final t = await pumpForgotten(tester);
      t.hub.down = true;
      expect(await addRefused(tester), ('Not added', 'The hub is not answering: nothing was added.'));
      expectNothingAsked(t.hub);
      expect(boxSays(tester), stay);
    });

    testWidgets('where the hour is over the PIN is asked for once, and the same goes with the new session', (
      tester,
    ) async {
      var session = 'tok-admin';
      var asked = 0;
      final t = await pumpForgotten(
        tester,
        token: () => session,
        hub: (hub) => hub.expiredTokens.add('tok-old'),
        signIn: () async {
          asked++;
          session = 'tok-admin';
          return true;
        },
      );
      session = 'tok-old';
      await pressKeep(tester);
      await pressOver(tester, 'prices-add-yes');
      expect(asked, 1);
      expect(t.hub.pricesAddedAuths, ['Bearer tok-old', 'Bearer tok-admin']);
      expect(addings(t.hub).single, [
        7,
        {'revision': 7, 'day': '2026-12-31', 'last': '2027-01-01', 'prices': forgottenSent},
      ]);
      expect(keptTimes, 1);
      expect(key('prices-ahead-refused'), findsNothing);
      expect(find.text(eveAdded), findsOneWidget);
    });

    testWidgets('where nobody signs in again the screen says the hour is over, and adds nothing', (tester) async {
      final t = await pumpForgotten(tester, signIn: () async => false);
      t.hub.expiredTokens.add('tok-admin');
      expect(await addRefused(tester), ('Not added', pricesAheadHourOver));
      expectNothingAsked(t.hub);
    });
  });

  group('small screens', () {
    for (final (size, scale) in const [
      (Size(320, 568), 1.0),
      (Size(360, 740), 1.3),
      (Size(390, 844), 1.6),
      (Size(768, 1024), 1.0),
    ]) {
      testWidgets('the box stands on a screen of ${size.width.toInt()} at type $scale, its buttons in reach', (
        tester,
      ) async {
        // (the longest it says: a last day picked and a name typed that both go unused)
        final t = await pumpForgotten(tester, size: size, scale: scale);
        await pressLast(tester);
        await pickOn(tester, 31);
        await typeName(tester, 'The dishes that were forgotten for it');
        await pressKeep(tester);
        expect(tester.takeException(), isNull);
        expect(said(tester, 'prices-add-says'), contains('are not used for them.'));
        // every word can be read: where the screen has no room for all of them, they scroll in the box
        final words = tester.renderObject<RenderBox>(key('prices-add-says'));
        expect(words.size.height, greaterThanOrEqualTo(words.getMaxIntrinsicHeight(words.size.width) - 0.5));
        final box = tester.getRect(key('prices-add-box'));
        expect(
          (box.left >= 0, box.right <= size.width, box.top >= 0, box.bottom <= size.height),
          (true, true, true, true),
        );
        for (final name in ['prices-add-apart', 'prices-add-no', 'prices-add-yes']) {
          final rect = tester.getRect(key(name));
          expect(box.contains(rect.topLeft) && box.contains(rect.bottomRight), isTrue, reason: name);
          expect(rect.height, greaterThanOrEqualTo(40), reason: name);
        }
        await pressOver(tester, 'prices-add-yes');
        expect(tester.takeException(), isNull);
        expect(addings(t.hub), hasLength(1));
      });
    }

    testWidgets('the box that asks which stands on a phone too', (tester) async {
      final t = await pumpForgotten(tester, waiting: [eveWaits(), beerWaits()], size: const Size(360, 740), scale: 1.3);
      await pressKeep(tester);
      await pressOver(tester, 'prices-add-yes');
      expect(tester.takeException(), isNull);
      final box = tester.getRect(key('prices-add-which'));
      expect((box.left >= 0, box.right <= 360, box.bottom <= 740), (true, true, true));
      await pressOver(tester, 'prices-add-to:7');
      expect(tester.takeException(), isNull);
      expect(addings(t.hub).single.first, 7);
    });
  });

  group('from the page of every price', () {
    testWidgets('a price typed is added to what waits for the day, and its box holds the menu\'s price again', (
      tester,
    ) async {
      final first = firstStartDay(DateTime.now());
      final t = await pumpEditor(
        tester,
        waiting: [
          {...beerWaits(), 'day': dayText(first)},
        ],
      );
      await page.open(tester, 'mains');
      await page.type(tester, 'GTC:quart', '27.45');
      expect(find.text('Save 1'), findsOneWidget);
      await page.bring(tester, 'prices-ahead');
      await tester.tap(key('prices-ahead'));
      await tester.pumpAndSettle();
      expect(find.byType(PricesAheadScreen), findsOneWidget);
      // the calendar opens on the first day there is: tomorrow, for which the beer's price waits here
      await tester.tap(key('prices-ahead-day'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await pressKeep(tester);
      expect(said(tester, 'prices-add-says'), startsWith('1 price already waits for '));
      await pressOver(tester, 'prices-add-yes');
      expect(addings(t.hub), [
        [
          9,
          {
            'revision': 7,
            'day': dayText(first),
            'last': null,
            'prices': [
              {'kind': 'size', 'id': 'GTC:quart', 'price': '27.45'},
            ],
          },
        ],
      ]);
      expect(t.hub.pricesKept, isEmpty);

      // back on the page: the box holds what the menu has, nothing waits for Save, and one set is marked
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(PricesAheadScreen), findsNothing);
      expect(find.text('Saved'), findsOneWidget);
      expect(t.hub.menuSaves, isEmpty, reason: 'nothing was saved for today');
      final mark = tester.widget<Badge>(key('prices-ahead-mark'));
      expect((mark.isLabelVisible, (mark.label! as Text).data), (true, '1'));
      await page.bring(tester, 'prices/GTC:quart');
      expect(page.boxOf(tester, 'GTC:quart'), '24.95');
    });
  });
}
