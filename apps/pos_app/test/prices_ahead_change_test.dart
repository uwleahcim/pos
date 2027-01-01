import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/price_changes.dart';
import 'package:pos_app/prices_ahead.dart';
import 'package:pos_app/screens/price_changes_screen.dart';
import 'package:pos_app/screens/prices_ahead_screen.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'price_changes_test.dart' show option, saved, size;
import 'prices_ahead_test.dart' as kept show newYear;
import 'prices_ahead_test.dart' show counts, enabled, key, keptTimes, now, pumpAhead, rows, said, theme, waits;

/// A set that waits, changed (docs/prices-ahead.md, "Changing what waits"): one of its prices typed over,
/// a price taken out, or the day it all starts. The hub decides what a change may be and keeps who made it
/// (`backend/tests/menu/test_prices_ahead_api.py`); these tests are about the app: what it reads of a set
/// that was changed, the row to press and the box of one price, what the hub is asked for, what the screen
/// says of the hub's answers, and that nothing moves while a price is typed or the hub is asked.

/// The raise kept for the new year as a hub that can change it lists it: every price with the hub's name
/// for what it is the price of.
Map<String, dynamic> newYear() => waits(
  3,
  '2027-01-01',
  sizes: [
    {'id': 'EGGROLL:regular', ...size('Appetizers', 'Egg Roll (2)', null, '4.95', '5.25')},
    {'id': 'WINGS:6pc', ...size('Appetizers', 'Chicken Wings', '6 pieces', '9.95', '10.95')},
    {'id': 'WONTON:pint', ...size('Soup', 'Wonton Soup', 'Pint', '4.50', '4.25')},
  ],
  options: [
    {'id': 'addons:shrimp', ...option('Add ons', 'Extra shrimp', '3.00', '3.50')},
  ],
);

/// The lines of [newYear] open: its headings count too.
const eggRoll = 'prices-ahead-line:3:1', wings = 'prices-ahead-line:3:2', wonton = 'prices-ahead-line:3:4';
const shrimp = 'prices-ahead-line:3:6';

/// One price the host kept yesterday for next week, and its line.
Map<String, dynamic> nextWeek() => waits(
  5,
  '2026-12-18',
  by: 'Holly',
  at: '2026-12-10T21:40:00',
  sizes: [
    {'id': 'TSINGTAO:regular', ...size('Drinks', 'Tsingtao', null, '6.50', '7.00')},
  ],
);
const tsingtao = 'prices-ahead-line:5:1';

/// Brings [name] of the list on the screen, however far down it stands, and presses it.
Future<void> press(WidgetTester tester, String name) async {
  await tester.scrollUntilVisible(
    key(name),
    120,
    scrollable: find.descendant(of: key('prices-ahead-list'), matching: find.byType(Scrollable)).first,
  );
  await tester.ensureVisible(key(name));
  await tester.pump(); // (where the list had to move for it, it is where it is drawn now)
  await tester.tap(key(name));
  await tester.pumpAndSettle();
}

/// Types [text] in the box of a price.
Future<void> typePrice(WidgetTester tester, String text) async {
  await tester.enterText(key('prices-ahead-price-box'), text);
  await tester.pump();
}

/// Presses a button of the box of a price, or of anything else that lies over the list.
Future<void> pressOver(WidgetTester tester, String name) async {
  await tester.tap(key(name));
  await tester.pumpAndSettle();
}

/// Opens the box of the price on [line], types [text] and presses Change.
Future<void> change(WidgetTester tester, String line, String text) async {
  await press(tester, line);
  await typePrice(tester, text);
  await pressOver(tester, 'prices-ahead-price-change');
}

/// Whether the box of a price says that it holds none: the line under it, and with it the frame in the
/// colour of a mistake.
bool red(WidgetTester tester) {
  final says = tester.widget<TextField>(key('prices-ahead-price-box')).decoration!;
  expect(says.helperText, ' ', reason: 'the line under the box is there from the start');
  expect(says.errorText, anyOf(isNull, pricesAheadNoPrice));
  return says.errorText != null;
}

void main() {
  group('what the hub lists of a set that can be changed, read', () {
    test('every price has the hub\'s name for it, and a set who changed it last and when', () {
      final set = PricesAheadSet.fromJson({...newYear(), 'changed_at': '2026-12-11T18:30:00', 'changed_by': 'Holly'});
      expect([for (final size in set.sizes) size.id], ['EGGROLL:regular', 'WINGS:6pc', 'WONTON:pint']);
      expect([for (final option in set.options) option.id], ['addons:shrimp']);
      expect((set.changedAt, set.changedBy), (DateTime(2026, 12, 11, 18, 30), 'Holly'));
    });

    test('a set nobody changed, and any set of a hub from before, has neither', () {
      for (final plain in [
        kept.newYear(),
        {...kept.newYear(), 'changed_at': null, 'changed_by': null},
      ]) {
        final set = PricesAheadSet.fromJson(plain);
        expect((set.changedAt, set.changedBy), (null, ''));
        expect([for (final size in set.sizes) size.id], ['', '', '']);
        expect(set.options.single.id, '');
      }
    });

    test('a price is sent as the hub takes a change: the price that is to wait, or none to take it out', () {
      expect(const WaitingPrice.size('WINGS:6pc', '12.50').toJson(), {
        'kind': 'size',
        'id': 'WINGS:6pc',
        'price': '12.50',
      });
      expect(const WaitingPrice.option('addons:shrimp', null).toJson(), {
        'kind': 'option',
        'id': 'addons:shrimp',
        'price': null,
      });
    });

    test('who changed a set last and when, beside today', () {
      expect(changedWords('Holly', DateTime(2026, 12, 11, 18, 30), now()), 'Changed today by Holly');
      expect(changedWords('Mike', DateTime(2026, 12, 10, 9), now()), 'Changed yesterday by Mike');
      expect(changedWords('Mike', DateTime(2026, 12, 1, 9), now()), 'Changed Dec 1 by Mike');
      expect(changedWords('', DateTime(2025, 12, 30), now()), 'Changed Dec 30, 2025');
    });

    test('what is said once a change is made', () {
      expect(
        priceChangedSaid('Chicken Wings, 6 pieces', '12.50', 'Friday, January 1, 2027'),
        r'Chicken Wings, 6 pieces: $12.50 from Friday, January 1, 2027.',
      );
      expect(
        priceOutSaid('Wonton Soup, Pint', '4.50'),
        r'Wonton Soup, Pint is out of these prices and stays at $4.50.',
      );
      expect(dayChangedSaid('Monday, January 4, 2027'), 'These prices now start Monday, January 4, 2027.');
    });

    test('a save that was the start of changed prices reads who changed them last and when', () {
      final start = PriceSave.fromJson({
        ...saved(21, '2027-01-01T04:00:10'),
        'ahead': '2026-12-11T19:00:00',
        'ahead_changed': '2026-12-20T16:30:00',
        'ahead_changed_by': 'Holly',
      });
      expect((start.aheadChanged, start.aheadChangedBy), (DateTime(2026, 12, 20, 16, 30), 'Holly'));
      expect(
        savedByWords(start, DateTime(2027, 1, 1, 9)),
        'Kept for this day by Mike on Dec 11, 2026, changed by Holly on Dec 20, 2026',
      );
      expect(
        savedByWords(start, DateTime(2026, 12, 21, 9)),
        'Kept for this day by Mike on Dec 11, changed by Holly yesterday',
      );
      // whoever it was is gone from the staff list: when it was changed is still said
      final nobody = PriceSave.fromJson({
        ...saved(21, '2027-01-01T04:00:10'),
        'ahead': '2026-12-11T19:00:00',
        'ahead_changed': '2026-12-20T16:30:00',
      });
      expect(savedByWords(nobody, DateTime(2026, 12, 22, 9)), 'Kept for this day by Mike on Dec 11, changed on Dec 20');
      // prices nobody changed while they waited, and a save somebody pressed Save for
      final plain = PriceSave.fromJson({...saved(21, '2027-01-01T04:00:10'), 'ahead': '2026-12-11T19:00:00'});
      expect((plain.aheadChanged, plain.aheadChangedBy), (null, ''));
      expect(savedByWords(plain, DateTime(2026, 12, 22, 9)), 'Kept for this day by Mike on Dec 11');
      final pressed = PriceSave.fromJson({...saved(17, '2026-12-08T09:05:00'), 'ahead_changed': '2026-12-20T16:30:00'});
      expect(savedByWords(pressed, now()), 'Saved by Mike', reason: 'no start: nothing waited');
    });
  });

  group('a price of a set that waits', () {
    testWidgets('is a row to press with a pencil, tall enough for a finger', (tester) async {
      await pumpAhead(tester, waiting: [newYear()]);
      for (final line in [eggRoll, wings, wonton, shrimp]) {
        expect(find.descendant(of: key(line), matching: find.byIcon(Icons.edit_outlined)), findsOneWidget);
        expect(tester.widget<InkWell>(key(line)).onTap, isNotNull);
        expect(tester.getSize(key(line)).height, greaterThanOrEqualTo(40));
      }
      // the names the prices stand under are not: there is nothing of them to change
      expect(tester.widget(key('prices-ahead-line:3:0')), isNot(isA<InkWell>()));
      expect(rows(tester), [
        ('Egg Roll (2)', r'$4.95 to $5.25'),
        ('Chicken Wings, 6 pieces', r'$9.95 to $10.95'),
        ('Wonton Soup, Pint', r'$4.50 to $4.25'),
        ('Extra shrimp', r'$3.00 to $3.50'),
      ]);
    });

    testWidgets('pressed, a box says what the menu has now and holds the price that waits', (tester) async {
      final t = await pumpAhead(tester, waiting: [newYear()]);
      await press(tester, wings);
      expect(key('prices-ahead-price'), findsOneWidget);
      expect(find.descendant(of: key('prices-ahead-price'), matching: find.text('Chicken Wings, 6 pieces')), findsOne);
      expect(said(tester, 'prices-ahead-price-says'), r'The menu has $9.95 now. From Friday, January 1, 2027:');
      final box = tester.widget<TextField>(key('prices-ahead-price-box'));
      expect(box.controller!.text, '10.95');
      expect(box.controller!.selection, const TextSelection(baseOffset: 0, extentOffset: 5), reason: 'to type over');
      expect(box.decoration!.prefixText, r'$');
      // nothing is another yet: there is nothing to change, and the price can be taken out
      expect(enabled(tester, 'prices-ahead-price-change'), isFalse);
      expect(enabled(tester, 'prices-ahead-price-out'), isTrue);
      expect(key('prices-ahead-price-only'), findsNothing);
      expect(red(tester), isFalse);
      expect(t.hub.pricesChanged, isEmpty);
    });

    testWidgets('typed over, the new price goes to the hub and the list says it, with who changed the set', (
      tester,
    ) async {
      final t = await pumpAhead(tester, waiting: [newYear()]);
      await change(tester, wings, '12.5');
      expect(key('prices-ahead-price'), findsNothing);
      expect(t.hub.pricesChanged.single.$1, 3);
      expect(t.hub.pricesChanged.single.$2, {
        'prices': [
          {'kind': 'size', 'id': 'WINGS:6pc', 'price': '12.50'},
        ],
      }, reason: 'the day is not sent: it stays');
      expect(t.hub.pricesChangedAuths, ['Bearer tok-admin']);
      expect(rows(tester)[1], ('Chicken Wings, 6 pieces', r'$9.95 to $12.50'));
      expect(find.text(r'Chicken Wings, 6 pieces: $12.50 from Friday, January 1, 2027.'), findsOneWidget);
      expect(
        said(tester, 'prices-ahead-set-says:3'),
        'Kept today by Mike · Changed today by Holly · 3 prices go up, 1 goes down',
      );
      // the same set waits: the page's button counts what it did, and nothing was kept anew
      expect(counts, [1, 1]);
      expect(keptTimes, 0);
      expect(t.hub.pricesKept, isEmpty);
      expect(t.hub.menuSaves, isEmpty, reason: 'the menu is not changed by it');
    });

    testWidgets('the price of an option is changed the same way', (tester) async {
      final t = await pumpAhead(tester, waiting: [newYear()]);
      await press(tester, shrimp);
      expect(said(tester, 'prices-ahead-price-says'), r'The menu has $3.00 now. From Friday, January 1, 2027:');
      await typePrice(tester, '4');
      await pressOver(tester, 'prices-ahead-price-change');
      expect(t.hub.pricesChanged.single.$2, {
        'prices': [
          {'kind': 'option', 'id': 'addons:shrimp', 'price': '4.00'},
        ],
      });
      expect(rows(tester).last, ('Extra shrimp', r'$3.00 to $4.00'));
      expect(find.text(r'Extra shrimp: $4.00 from Friday, January 1, 2027.'), findsOneWidget);
    });

    testWidgets('Enter on the keyboard changes it as the button does', (tester) async {
      final t = await pumpAhead(tester, waiting: [newYear()]);
      await press(tester, eggRoll);
      await typePrice(tester, '5.5');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(t.hub.pricesChanged.single.$2['prices'], [
        {'kind': 'size', 'id': 'EGGROLL:regular', 'price': '5.50'},
      ]);
      // and with what is no price, or the price that waits already, Enter does nothing
      await press(tester, eggRoll);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await typePrice(tester, '5.5.5');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(key('prices-ahead-price'), findsOneWidget);
      expect(t.hub.pricesChanged, hasLength(1));
    });

    testWidgets('Take out sends the price as none, and the line leaves the set', (tester) async {
      final t = await pumpAhead(tester, waiting: [newYear()]);
      await press(tester, wonton);
      await pressOver(tester, 'prices-ahead-price-out');
      expect(t.hub.pricesChanged.single.$1, 3);
      expect(t.hub.pricesChanged.single.$2, {
        'prices': [
          {'kind': 'size', 'id': 'WONTON:pint', 'price': null},
        ],
      });
      expect([for (final (what, _) in rows(tester)) what], ['Egg Roll (2)', 'Chicken Wings, 6 pieces', 'Extra shrimp']);
      expect(find.text('SOUP'), findsNothing);
      expect(find.text(r'Wonton Soup, Pint is out of these prices and stays at $4.50.'), findsOneWidget);
      expect(said(tester, 'prices-ahead-set-says:3'), 'Kept today by Mike · Changed today by Holly · 3 prices go up');
      expect(counts, [1, 1]);
    });

    testWidgets('typed back to what the menu has, the hub takes it out, and the screen says that', (tester) async {
      final t = await pumpAhead(tester, waiting: [newYear()]);
      await change(tester, wings, '9.95');
      expect(t.hub.pricesChanged.single.$2['prices'], [
        {'kind': 'size', 'id': 'WINGS:6pc', 'price': '9.95'},
      ]);
      expect([for (final (what, _) in rows(tester)) what], isNot(contains('Chicken Wings, 6 pieces')));
      expect(find.text(r'Chicken Wings, 6 pieces is out of these prices and stays at $9.95.'), findsOneWidget);
    });

    testWidgets('what is no price leaves Change off and is said under the box, in room that was there', (tester) async {
      final t = await pumpAhead(tester, waiting: [newYear()]);
      await press(tester, wings);
      List<Rect> where() => [
        for (final name in [
          'prices-ahead-price',
          'prices-ahead-price-says',
          'prices-ahead-price-box',
          'prices-ahead-price-out',
          'prices-ahead-price-change',
        ])
          tester.getRect(key(name)),
      ];
      final before = where();
      final box = tester.getSize(key('prices-ahead-price-box'));
      for (final (text, bad) in const [
        ('1.2.3', true),
        ('12.345', true), // (no price has a third place)
        ('.', true),
        ('100000', true), // (more than the hub takes for a price)
        ('', false), // (nothing typed is not trouble: there is just nothing to change yet)
        ('10.95', false), // (the price that waits already)
        ('10.950', false), // (the same price, written with a place more)
        ('11', false),
      ]) {
        await typePrice(tester, text);
        expect(red(tester), bad, reason: text);
        expect(enabled(tester, 'prices-ahead-price-change'), text == '11', reason: text);
        expect(where(), before, reason: 'nothing moves for "$text"');
        expect(tester.getSize(key('prices-ahead-price-box')), box, reason: 'the box with its line, for "$text"');
        expect(find.text(pricesAheadNoPrice), bad ? findsOneWidget : findsNothing, reason: text);
      }
      expect(t.hub.pricesChanged, isEmpty);
    });

    testWidgets('the box takes digits and a point, and no more than a price is long', (tester) async {
      await pumpAhead(tester, waiting: [newYear()]);
      await press(tester, wings);
      await typePrice(tester, r'$1x2,5 0-');
      expect(tester.widget<TextField>(key('prices-ahead-price-box')).controller!.text, '1250');
      await typePrice(tester, '123456789.25');
      expect(tester.widget<TextField>(key('prices-ahead-price-box')).controller!.text, hasLength(8));
    });

    testWidgets('Cancel, and a tap beside the box, change nothing', (tester) async {
      final t = await pumpAhead(tester, waiting: [newYear()]);
      await press(tester, wings);
      await typePrice(tester, '12.50');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(key('prices-ahead-price'), findsNothing);
      await press(tester, wings);
      expect(tester.widget<TextField>(key('prices-ahead-price-box')).controller!.text, '10.95', reason: 'not kept');
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(key('prices-ahead-price'), findsNothing);
      expect(t.hub.pricesChanged, isEmpty);
      expect(rows(tester)[1], ('Chicken Wings, 6 pieces', r'$9.95 to $10.95'));
      expect(key('prices-ahead-said'), findsNothing);
    });

    testWidgets('the only price of a set cannot be taken out: the box says why, from the start', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek()]);
      await press(tester, tsingtao);
      expect(said(tester, 'prices-ahead-price-says'), r'The menu has $6.50 now. From Friday, December 18:');
      expect(said(tester, 'prices-ahead-price-only'), pricesAheadOnlyPrice);
      expect(enabled(tester, 'prices-ahead-price-out'), isFalse);
      // typed back to the menu's price it would be out as well: the hub says so in its own words
      await typePrice(tester, '6.50');
      await pressOver(tester, 'prices-ahead-price-change');
      expect(find.text('Not changed'), findsOneWidget);
      expect(
        said(tester, 'prices-ahead-refused-words'),
        'That would leave no new price in this set. Take the set back instead.',
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(rows(tester), [('Tsingtao', r'$6.50 to $7.00')]);
      expect(t.hub.pricesAhead!.single['changed_by'], isNull, reason: 'nothing was changed');
      // another price for it is a change like any other
      await change(tester, tsingtao, '7.25');
      expect(rows(tester), [('Tsingtao', r'$6.50 to $7.25')]);
      expect(
        said(tester, 'prices-ahead-set-says:5'),
        'Kept yesterday by Holly · Changed today by Holly · 1 price goes up',
      );
    });

    testWidgets('a set of a hub from before has no names for its prices: its lines are read, as they were', (
      tester,
    ) async {
      final t = await pumpAhead(tester, waiting: [kept.newYear()]);
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
      expect(tester.widget(key(wings)), isNot(isA<InkWell>()));
      await tester.tap(key(wings));
      await tester.pumpAndSettle();
      expect(key('prices-ahead-price'), findsNothing);
      expect(t.hub.pricesChanged, isEmpty);
      expect(rows(tester)[1], ('Chicken Wings, 6 pieces', r'$9.95 to $10.95'));
    });
  });

  group('what the hub answers to a change', () {
    testWidgets('a refusal is said in the hub\'s own words, in a box, and the list stays as it was', (tester) async {
      for (final (status, word, words) in const [
        (422, 'bad_price', "Chicken Wings, 6 pieces: '0.00' is not a price."),
        (422, 'bad_price', "These prices have none for size 'WINGS:6pc'. Read the list again."),
        (422, 'nothing_new', 'That would leave no new price in this set. Take the set back instead.'),
      ]) {
        final t = await pumpAhead(
          tester,
          waiting: [newYear()],
          hub: (hub) => hub.refusePricesChange = (status, {'error': word, 'message': words}),
        );
        final asks = t.hub.pricesAheadAsks;
        await change(tester, wings, '12.50');
        expect(key('prices-ahead-refused'), findsOneWidget);
        expect(find.text('Not changed'), findsOneWidget);
        expect(said(tester, 'prices-ahead-refused-words'), words);
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(rows(tester)[1], ('Chicken Wings, 6 pieces', r'$9.95 to $10.95'));
        expect(t.hub.pricesAheadAsks, asks, reason: 'the set is the one shown: nothing to read again');
        expect(key('prices-ahead-said'), findsNothing);
        expect(counts, [1]);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a set whose day came meanwhile is said so, and the list is read again', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek(), newYear()], hub: (hub) => hub.pricesStarted.add(5));
      final asks = t.hub.pricesAheadAsks;
      await change(tester, tsingtao, '7.25');
      expect(
        said(tester, 'prices-ahead-refused-words'),
        'Those prices started already: they are on the menu now. To change one, type it in its box and press Save.',
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesAheadAsks, asks + 1);
      expect(key('prices-ahead-set:5'), findsNothing);
      expect(key('prices-ahead-set:3'), findsOneWidget);
      expect(counts.last, 1);
    });

    testWidgets('a set somebody took back meanwhile is said so, and the list is read again', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek(), newYear()]);
      t.hub.pricesAhead!.removeWhere((set) => set['id'] == 5); // taken back at another terminal
      await change(tester, tsingtao, '7.25');
      expect(said(tester, 'prices-ahead-refused-words'), 'Those prices do not wait any more.');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(key('prices-ahead-set:5'), findsNothing);
      expect(counts.last, 1);
    });

    testWidgets('a hub from before sets could be changed is said to need an update', (tester) async {
      final t = await pumpAhead(tester, waiting: [newYear()], hub: (hub) => hub.pricesChangeOld = true);
      await change(tester, wings, '12.50');
      expect(said(tester, 'prices-ahead-refused-words'), pricesAheadOldHubChange);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesChanged, isEmpty);
      expect(rows(tester)[1], ('Chicken Wings, 6 pieces', r'$9.95 to $10.95'));
      // and it cannot move the day either
      await press(tester, 'prices-ahead-move:3');
      await tester.tap(find.text('15'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-ahead-refused-words'), pricesAheadOldHubChange);
    });

    testWidgets('a hub that does not answer changes nothing, and the screen says so', (tester) async {
      final t = await pumpAhead(tester, waiting: [newYear()]);
      await press(tester, wings);
      await typePrice(tester, '12.50');
      t.hub.down = true;
      await pressOver(tester, 'prices-ahead-price-change');
      expect(said(tester, 'prices-ahead-refused-words'), 'The hub is not answering: nothing was changed.');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(rows(tester)[1], ('Chicken Wings, 6 pieces', r'$9.95 to $10.95'));
      expect(tester.widget<InkWell>(key(wings)).onTap, isNotNull, reason: 'it can be tried again');
    });

    testWidgets('a hub that took the change and did not answer is not said to have changed nothing', (tester) async {
      final t = await pumpAhead(tester, waiting: [newYear()], hub: (hub) => hub.pricesChangeDeaf = true);
      final asks = t.hub.pricesAheadAsks;
      await change(tester, wings, '12.50');
      expect(said(tester, 'prices-ahead-refused-words'), pricesAheadChangeUnsure);
      expect(t.hub.pricesChanged, hasLength(1), reason: 'sent once, not again to be sure');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      // the list was read again at once, and says what the hub did
      expect(t.hub.pricesAheadAsks, asks + 1);
      expect(rows(tester)[1], ('Chicken Wings, 6 pieces', r'$9.95 to $12.50'));
      // asked again by hand all the same, the hub answers what changes nothing as done
      t.hub.pricesChangeDeaf = false;
      await press(tester, wings);
      expect(tester.widget<TextField>(key('prices-ahead-price-box')).controller!.text, '12.50');
    });

    testWidgets('nor is one whose answer this app cannot read', (tester) async {
      final t = await pumpAhead(tester, waiting: [newYear()]);
      t.hub.garbled = true;
      await change(tester, wings, '12.50');
      expect(said(tester, 'prices-ahead-refused-words'), pricesAheadChangeUnsure);
      expect(t.hub.pricesChanged, hasLength(1), reason: 'sent once, not again to be sure');
      t.hub.garbled = false;
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    });

    testWidgets('where the hour is over the PIN is asked for once, and the same change goes with the new session', (
      tester,
    ) async {
      var session = 'tok-admin';
      var asked = 0;
      final t = await pumpAhead(
        tester,
        waiting: [newYear()],
        token: () => session,
        hub: (hub) => hub.expiredTokens.add('tok-old'),
        signIn: () async {
          asked++;
          session = 'tok-admin';
          return true;
        },
      );
      session = 'tok-old';
      await change(tester, wings, '12.50');
      expect(asked, 1);
      expect(t.hub.pricesChangedAuths, ['Bearer tok-old', 'Bearer tok-admin']);
      expect(t.hub.pricesChanged.single.$2['prices'], [
        {'kind': 'size', 'id': 'WINGS:6pc', 'price': '12.50'},
      ]);
      expect(key('prices-ahead-refused'), findsNothing);
      expect(rows(tester)[1], ('Chicken Wings, 6 pieces', r'$9.95 to $12.50'));
    });

    testWidgets('where nobody signs in again the screen says the hour is over, and nothing is changed', (tester) async {
      final t = await pumpAhead(tester, waiting: [newYear()], signIn: () async => false);
      t.hub.expiredTokens.add('tok-admin');
      await change(tester, wings, '12.50');
      expect(said(tester, 'prices-ahead-refused-words'), pricesAheadHourOver);
      expect(t.hub.pricesChanged, isEmpty);
    });

    testWidgets('while the hub is asked a wheel turns where the pencil was, and nothing on the screen moves', (
      tester,
    ) async {
      final held = Completer<void>();
      final t = await pumpAhead(tester, waiting: [newYear()], hub: (hub) => hub.pricesChangeHeld = held);
      List<Rect> where() => [
        for (final name in [
          'prices-ahead-set:3',
          'prices-ahead-print:3',
          'prices-ahead-move:3',
          'prices-ahead-back:3',
          eggRoll,
          wings,
          wonton,
          shrimp,
        ])
          tester.getRect(key(name)),
      ];
      // (pressing a line brings it into sight first, and that is no move of the screen's own)
      await tester.ensureVisible(key(wings));
      await tester.pump();
      final before = where();
      final amount = tester.getRect(find.descendant(of: key(wings), matching: find.text(r'$9.95 to $10.95')));
      await press(tester, wings);
      await typePrice(tester, '12.50');
      await tester.tap(key('prices-ahead-price-change'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // (the box is gone; the wheel never settles)
      expect(find.descendant(of: key(wings), matching: find.byType(CircularProgressIndicator)), findsOneWidget);
      expect(find.descendant(of: key(wings), matching: find.byIcon(Icons.edit_outlined)), findsNothing);
      expect(find.descendant(of: key(eggRoll), matching: find.byIcon(Icons.edit_outlined)), findsOneWidget);
      // nothing else of the set can be asked for meanwhile, but it can be printed
      for (final line in [eggRoll, wings, wonton, shrimp]) {
        expect(tester.widget<InkWell>(key(line)).onTap, isNull, reason: line);
      }
      expect(enabled(tester, 'prices-ahead-move:3'), isFalse);
      expect(enabled(tester, 'prices-ahead-back:3'), isFalse);
      expect(enabled(tester, 'prices-ahead-print:3'), isTrue);
      expect(where(), before);
      expect(tester.getRect(find.descendant(of: key(wings), matching: find.text(r'$9.95 to $10.95'))), amount);
      t.hub.pricesChangeHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(where(), before, reason: 'a price changed is the same line with another price');
      expect(rows(tester)[1], ('Chicken Wings, 6 pieces', r'$9.95 to $12.50'));
      expect(tester.widget<InkWell>(key(eggRoll)).onTap, isNotNull);
      expect(enabled(tester, 'prices-ahead-move:3'), isTrue);
      expect(enabled(tester, 'prices-ahead-back:3'), isTrue);
    });

    testWidgets('while a set is being taken back, none of its prices can be pressed', (tester) async {
      final held = Completer<void>();
      final t = await pumpAhead(tester, waiting: [newYear()], hub: (hub) => hub.pricesBackHeld = held);
      await press(tester, 'prices-ahead-back:3');
      await tester.tap(key('prices-ahead-back-yes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.widget<InkWell>(key(wings)).onTap, isNull);
      expect(enabled(tester, 'prices-ahead-move:3'), isFalse);
      t.hub.pricesBackHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(key('prices-ahead-set:3'), findsNothing);
    });
  });

  group('Change the day', () {
    testWidgets('stands between Print and Take back', (tester) async {
      await pumpAhead(tester, waiting: [newYear()]);
      final print = tester.getRect(key('prices-ahead-print:3')), move = tester.getRect(key('prices-ahead-move:3'));
      final back = tester.getRect(key('prices-ahead-back:3'));
      expect(find.descendant(of: key('prices-ahead-move:3'), matching: find.text('Change the day')), findsOneWidget);
      // in the order they are read: beside the one before where there is room, under it where there is none
      bool after(Rect one, Rect other) =>
          other.top >= one.bottom || (other.center.dy == one.center.dy && other.left > one.right);
      expect(after(print, move), isTrue);
      expect(after(move, back), isTrue);
      expect(move.left, greaterThanOrEqualTo(print.left));
    });

    testWidgets('opens the calendar on the day the set has, and the day picked goes to the hub', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek(), newYear()]);
      await press(tester, 'prices-ahead-move:5');
      expect(find.text('These prices start on'), findsOneWidget);
      final picker = tester.widget<DatePickerDialog>(find.byType(DatePickerDialog));
      expect((picker.initialDate, picker.firstDate), (DateTime(2026, 12, 18), DateTime(2026, 12, 12)));
      expect(picker.lastDate, DateTime(2027, 12, 11));
      await tester.tap(find.text('30'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesChanged.single.$1, 5);
      expect(t.hub.pricesChanged.single.$2, {'day': '2026-12-30', 'prices': <Object>[]});
      expect(t.hub.pricesChangedAuths, ['Bearer tok-admin']);
      expect(said(tester, 'prices-ahead-set-when:5'), 'Starts Wednesday, December 30');
      expect(
        said(tester, 'prices-ahead-set-says:5'),
        'Kept yesterday by Holly · Changed today by Holly · 1 price goes up',
      );
      expect(find.text('These prices now start Wednesday, December 30.'), findsOneWidget);
      expect(rows(tester), [('Tsingtao', r'$6.50 to $7.00')], reason: 'its prices wait as they did');
      expect(counts, [2, 2]);
      expect(keptTimes, 0);
    });

    testWidgets('moved past another set, it stands after that one, as the hub lists them', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek(), newYear()]);
      await press(tester, 'prices-ahead-move:5');
      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('15'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesChanged.single.$2['day'], '2027-01-15');
      expect(said(tester, 'prices-ahead-set-when:5'), 'Starts Friday, January 15, 2027');
      expect(find.text('These prices now start Friday, January 15, 2027.'), findsOneWidget);
      expect(
        tester.getTopLeft(key('prices-ahead-set:3')).dy,
        lessThan(tester.getTopLeft(key('prices-ahead-set:5')).dy),
      );
      expect(key('prices-ahead-move:5'), findsOneWidget, reason: 'the set that was changed stays open');
    });

    testWidgets('the day it has picked again, or the calendar left, asks the hub for nothing', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek()]);
      await press(tester, 'prices-ahead-move:5');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await press(tester, 'prices-ahead-move:5');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesChanged, isEmpty);
      expect(key('prices-ahead-said'), findsNothing);
      expect(said(tester, 'prices-ahead-set-says:5'), 'Kept yesterday by Holly · 1 price goes up');
    });

    testWidgets('a day the hub will not take is said in its words, and the set keeps its day', (tester) async {
      const words = 'Pick a day after today. Prices that start today are saved with Save.';
      final t = await pumpAhead(
        tester,
        waiting: [nextWeek()],
        hub: (hub) => hub.refusePricesChange = (422, {'error': 'bad_day', 'message': words}),
      );
      await press(tester, 'prices-ahead-move:5');
      await tester.tap(find.text('30'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Not changed'), findsOneWidget);
      expect(said(tester, 'prices-ahead-refused-words'), words);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-ahead-set-when:5'), 'Starts Friday, December 18');
      expect(t.hub.pricesAhead!.single['day'], '2026-12-18');
    });

    testWidgets('while the hub is asked the three buttons stand where they were, and the wheel turns on this one', (
      tester,
    ) async {
      final held = Completer<void>();
      final t = await pumpAhead(tester, waiting: [nextWeek()], hub: (hub) => hub.pricesChangeHeld = held);
      List<Rect> where() => [
        for (final name in ['prices-ahead-print:5', 'prices-ahead-move:5', 'prices-ahead-back:5', tsingtao])
          tester.getRect(key(name)),
      ];
      final before = where();
      await press(tester, 'prices-ahead-move:5');
      await tester.tap(find.text('30'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.descendant(of: key('prices-ahead-move:5'), matching: find.byType(CircularProgressIndicator)),
        findsOneWidget,
      );
      expect(enabled(tester, 'prices-ahead-move:5'), isFalse);
      expect(enabled(tester, 'prices-ahead-back:5'), isFalse);
      expect(tester.widget<InkWell>(key(tsingtao)).onTap, isNull);
      expect(find.descendant(of: key(tsingtao), matching: find.byIcon(Icons.edit_outlined)), findsOneWidget);
      expect(where(), before);
      t.hub.pricesChangeHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-ahead-set-when:5'), 'Starts Wednesday, December 30');
      expect(enabled(tester, 'prices-ahead-move:5'), isTrue);
      expect(enabled(tester, 'prices-ahead-back:5'), isTrue);
    });
  });

  group('small screens', () {
    for (final (size, scale) in const [
      (Size(320, 568), 1.0),
      (Size(360, 740), 1.3),
      (Size(390, 844), 1.6),
      (Size(768, 1024), 1.0),
    ]) {
      testWidgets('nothing of a change runs off a screen of ${size.width.toInt()} at type $scale', (tester) async {
        final t = await pumpAhead(tester, waiting: [newYear()], size: size, scale: scale);
        expect(tester.takeException(), isNull);
        final list = find.descendant(of: key('prices-ahead-list'), matching: find.byType(Scrollable)).first;
        for (final name in ['prices-ahead-print:3', 'prices-ahead-move:3', 'prices-ahead-back:3', eggRoll, wings]) {
          await tester.scrollUntilVisible(key(name), 120, scrollable: list);
          final rect = tester.getRect(key(name));
          expect(rect.left, greaterThanOrEqualTo(0), reason: name);
          expect(rect.right, lessThanOrEqualTo(size.width), reason: name);
        }
        final pencil = tester.getRect(find.descendant(of: key(wings), matching: find.byIcon(Icons.edit_outlined)));
        expect(pencil.right, lessThanOrEqualTo(size.width - 16));
        expect(tester.getSize(key(wings)).height, greaterThanOrEqualTo(40));
        expect(tester.takeException(), isNull);

        // the box of a price: all of it on the screen, and typing moves nothing in it
        await press(tester, wings);
        expect(tester.takeException(), isNull);
        List<Rect> where() => [
          for (final name in [
            'prices-ahead-price',
            'prices-ahead-price-box',
            'prices-ahead-price-out',
            'prices-ahead-price-change',
          ])
            tester.getRect(key(name)),
        ];
        final before = where();
        for (final rect in before) {
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(size.width));
          expect(rect.bottom, lessThanOrEqualTo(size.height));
        }
        await typePrice(tester, '1.2.3');
        expect(where(), before);
        await typePrice(tester, '12.50');
        expect(where(), before);
        expect(tester.takeException(), isNull);
        await pressOver(tester, 'prices-ahead-price-change');
        expect(tester.takeException(), isNull);
        expect(t.hub.pricesChanged, hasLength(1));

        // and the calendar of the day opens on it
        await press(tester, 'prices-ahead-move:3');
        expect(tester.takeException(), isNull);
        expect(find.byType(DatePickerDialog), findsOneWidget);
      });
    }

    testWidgets('with the keyboard up the box of a price is still all there', (tester) async {
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await pumpAhead(tester, waiting: [nextWeek()], size: const Size(320, 568));
      await press(tester, tsingtao);
      expect(tester.takeException(), isNull);
      expect(tester.getRect(key('prices-ahead-price-change')).bottom, lessThanOrEqualTo(568 - 300));
      expect(key('prices-ahead-price-box'), findsOneWidget);
    });
  });

  group('what waits, changed at another terminal', () {
    /// The list up on a terminal that follows the hub's feed, as the app does.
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

    /// The hub says on its feed that these changed, and the screen has had the time to look.
    Future<void> told(WidgetTester tester, LiveHub live, List<String> topics) async {
      live.changed(topics: topics);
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

    testWidgets('is a mark on Read again: the list says the change only when that is pressed', (tester) async {
      final (hub, live, api) = await liveList(tester, [newYear()]);
      expect(marked(tester), isFalse);
      // the host moved a price at the office: the same set, and who changed it. The hub says what waits
      // changed, not that the menu did
      hub.pricesAhead = [
        {...newYear(), 'changed_at': '2026-12-11T18:30:00', 'changed_by': 'Holly'},
      ];
      await told(tester, live, ['prices_ahead']);
      expect(marked(tester), isTrue);
      expect(said(tester, 'prices-ahead-set-says:3'), 'Kept today by Mike · 3 prices go up, 1 goes down');
      await tester.tap(key('prices-ahead-refresh'));
      await tester.pumpAndSettle();
      expect(marked(tester), isFalse);
      expect(
        said(tester, 'prices-ahead-set-says:3'),
        'Kept today by Mike · Changed today by Holly · 3 prices go up, 1 goes down',
      );
      await finish(tester, live, api);
    });

    testWidgets('a set kept or taken back there is a mark too, and the list stays as it was', (tester) async {
      final (hub, live, api) = await liveList(tester, [newYear()]);
      final before = tester.getRect(key('prices-ahead-set:3'));
      hub.pricesAhead = [nextWeek(), newYear()]; // kept at the office, for a sooner day
      await told(tester, live, ['prices_ahead']);
      expect(marked(tester), isTrue);
      expect(key('prices-ahead-set:5'), findsNothing, reason: 'the list is as it was');
      expect(tester.getRect(key('prices-ahead-set:3')), before);
      await tester.tap(key('prices-ahead-refresh'));
      await tester.pumpAndSettle();
      expect(marked(tester), isFalse);
      expect(key('prices-ahead-set:5'), findsOneWidget);
      hub.pricesAhead = [newYear()]; // and taken back again
      await told(tester, live, ['prices_ahead']);
      expect(marked(tester), isTrue);
      expect(key('prices-ahead-set:5'), findsOneWidget, reason: 'the list is as it was');
      await finish(tester, live, api);
    });

    testWidgets('a change made here is told to this screen too, and marks nothing', (tester) async {
      final (hub, live, api) = await liveList(tester, [newYear()]);
      await change(tester, wings, '12.50');
      final asks = hub.pricesAheadAsks;
      await told(tester, live, ['prices_ahead']); // the hub tells every screen, the one that asked as well
      expect(hub.pricesAheadAsks, asks + 1, reason: 'it looked');
      expect(marked(tester), isFalse);
      expect(rows(tester)[1], ('Chicken Wings, 6 pieces', r'$9.95 to $12.50'));
      await finish(tester, live, api);
    });

    testWidgets('what the hub says of something else is not read for', (tester) async {
      final (hub, live, api) = await liveList(tester, [newYear()]);
      final asks = hub.pricesAheadAsks;
      hub.pricesAhead = [nextWeek(), newYear()];
      await told(tester, live, ['settings', 'notes', 'floor', 'prints']);
      expect(hub.pricesAheadAsks, asks);
      expect(marked(tester), isFalse);
      await finish(tester, live, api);
    });
  });

  group('the prices that changed', () {
    testWidgets('say of a start whose prices were changed while they waited who changed them last', (tester) async {
      final t = await terminal(tester);
      t.hub.priceChanges = [
        {
          ...saved(21, '2026-12-08T04:00:10', sizes: [size('Drinks', 'Tsingtao', null, '6.50', '7.25')]),
          'ahead': '2026-12-01T19:00:00',
          'ahead_changed': '2026-12-05T16:30:00',
          'ahead_changed_by': 'Holly',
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
        said(tester, 'price-save-says:21'),
        'Kept for this day by Mike on Dec 1, changed by Holly on Dec 5 · 1 price went up',
      );
    });
  });
}
