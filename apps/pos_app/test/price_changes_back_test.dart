import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/price_changes.dart';
import 'package:pos_app/screens/menu_editor.dart';
import 'package:pos_app/screens/price_changes_back.dart';
import 'package:pos_app/screens/price_changes_screen.dart';
import 'package:pos_app/screens/span_report.dart' show ReportLine;
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'costs_page_test.dart' show costsCatalog;
import 'hub.dart';
import 'price_changes_test.dart' show earlier, key, now, option, said, saved, size, theme;
import 'prices_page_test.dart' as page;

/// Putting the old prices of a save back (docs/price-changes.md, "Put the old prices back"): "Put prices
/// back" under an open save of "Prices that changed" has the hub put what each of its prices was back on
/// the menu, as one save by whoever pressed. The hub decides which prices go back (a price goes back only
/// where the menu still has what that save left) and puts exactly what the screen showed on the menu, or
/// nothing (backend/tests/menu/test_put_back.py). These tests are about the page: that a box lists every
/// price before anything is asked of the hub, and what stays with why; that the hub is told the revision
/// and the prices as the box listed them; that its answer is the list from then on; what is said of each
/// way it does not go; and that nothing on the page moves while it is asked.

/// A size as the hub lists it in a save since old prices can be put back: with what the menu engine calls
/// it, what the menu has for it now ([has]; the save's new price where none is given), and what it would
/// go back to, which is its old price where the menu still has the new one.
Map<String, dynamic> sized(
  String id,
  String category,
  String dish,
  String? name,
  String was,
  String now, {
  String? has,
}) => {...size(category, dish, name, was, now), 'id': id, 'has': has ?? now, 'back': (has ?? now) == now ? was : null};

/// An option the same way.
Map<String, dynamic> optioned(String id, String group, String name, String was, String now, {String? has}) => {
  ...option(group, name, was, now),
  'id': id,
  'has': has ?? now,
  'back': (has ?? now) == now ? was : null,
};

/// A line of something that is gone from the menu: the hub names nothing to put back.
Map<String, dynamic> gone(Map<String, dynamic> line) => {...line, 'id': null, 'has': null, 'back': null};

/// This morning's raise: four of its prices are still on the menu as it left them, the wings by the dozen
/// were priced again since, and a dish and an option are gone from the menu.
Map<String, dynamic> raised() => saved(
  17,
  '2026-12-08T09:05:00',
  sizes: [
    sized('EGGROLL:regular', 'Appetizers', 'Egg Roll (2)', null, '4.95', '5.25'),
    sized('WINGS:6pc', 'Appetizers', 'Chicken Wings', '6 pieces', '9.95', '10.95'),
    sized('WINGS:12pc', 'Appetizers', 'Chicken Wings', '12 pieces', '17.95', '18.95', has: '19.95'),
    sized('WONTON:pint', 'Soup', 'Wonton Soup', 'Pint', '4.50', '4.25'),
    gone(size(null, null, 'Large', '12.00', '13.00')),
  ],
  options: [
    optioned('addons:shrimp', 'Add ons', 'Extra shrimp', '3.00', '3.50'),
    gone(option(null, 'Brown rice', '1.00', '1.50')),
  ],
);

/// What the hub is told goes back of [raised]: the four lines that say so, each at its old price.
const fourBack = [
  {'kind': 'size', 'id': 'EGGROLL:regular', 'price': '4.95'},
  {'kind': 'size', 'id': 'WINGS:6pc', 'price': '9.95'},
  {'kind': 'size', 'id': 'WONTON:pint', 'price': '4.50'},
  {'kind': 'option', 'id': 'addons:shrimp', 'price': '3.00'},
];

/// The week before's save, as a hub that can put prices back lists it: its one price is as it left it.
Map<String, dynamic> weekBefore() => saved(
  9,
  '2026-12-01T16:30:00',
  by: 'Holly',
  sizes: [sized('HOTSOUR:quart', 'Soup', 'Hot and Sour Soup', 'Quart', '7.50', '7.95')],
);

/// A raise of every price of a long menu, each still as the raise left it.
Map<String, dynamic> everyPriceRaised(int dishes) => saved(
  30,
  '2026-12-08T11:00:00',
  sizes: [
    for (var n = 0; n < dishes; n++)
      sized('DISH$n:regular', 'Category ${n ~/ 20}', 'Dish $n', null, '${10 + n}.00', '${10 + n}.50'),
  ],
);

/// The page on a hub that lists [saves], on a screen of [size].
Future<Terminal> pumpList(
  WidgetTester tester, {
  required List<Map<String, dynamic>> saves,
  Size size = const Size(800, 1000),
  double scale = 1,
  void Function(Hub hub)? hub,
  bool Function()? unsaved,
  VoidCallback? onPutBack,
}) async {
  final t = await terminal(tester);
  t.hub.priceChanges = saves;
  hub?.call(t.hub);
  tester.view.physicalSize = size;
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: PriceChangesScreen(api: t.api, token: 'tok-admin', now: now, unsaved: unsaved, onPutBack: onPutBack),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

/// Presses "Put prices back" under [save].
Future<void> press(WidgetTester tester, [int save = 17]) async {
  await tester.ensureVisible(key('price-save-back:$save'));
  await tester.pumpAndSettle();
  await tester.tap(key('price-save-back:$save'));
  await tester.pumpAndSettle();
}

/// Presses the box's "Put back".
Future<void> yes(WidgetTester tester) async {
  await tester.tap(key('prices-back-yes'));
  await tester.pumpAndSettle();
}

/// The lines of the box that are built, top to bottom: the words, what stands at the end, and why.
List<(String, String, String)> boxed(WidgetTester tester) => [
  for (final line in tester.widgetList<ReportLine>(
    find.descendant(of: key('prices-back-box'), matching: find.byType(ReportLine)),
  ))
    (line.words, line.amount, line.under),
];

/// The box that says what was not done: its heading and its words; then it is closed.
Future<(String, String)> refused(WidgetTester tester) async {
  expect(key('price-changes-refused'), findsOneWidget);
  final box = tester.widget<AlertDialog>(key('price-changes-refused'));
  final told = ((box.title! as Text).data!, said(tester, 'price-changes-refused-words'));
  await tester.tap(find.descendant(of: key('price-changes-refused'), matching: find.text('OK')));
  await tester.pumpAndSettle();
  return told;
}

bool enabled(WidgetTester tester, String name) => tester.widget<FilledButton>(key(name)).onPressed != null;

void main() {
  group('what the hub lists, read', () {
    test('a save says what the menu has for each price and what it would go back to', () {
      final list = PriceChanges.fromJson({
        'saves': [raised(), weekBefore()],
        'revision': 41,
      });
      expect(list.revision, 41);
      final save = list.saves.first;
      expect(
        [for (final size in save.sizes) (size.id, size.has, size.back)],
        [
          ('EGGROLL:regular', '5.25', '4.95'),
          ('WINGS:6pc', '10.95', '9.95'),
          ('WINGS:12pc', '19.95', null),
          ('WONTON:pint', '4.25', '4.50'),
          ('', null, null),
        ],
      );
      expect(
        [for (final option in save.options) (option.id, option.has, option.back)],
        [('addons:shrimp', '3.50', '3.00'), ('', null, null)],
      );
      expect([for (final price in save.backs) price.toJson()], fourBack);
      expect(save.ends, isNull);
    });

    test('the start of a stretch of days whose end still waits says the day its prices come back', () {
      final save = PriceSave.fromJson({...raised(), 'ends': '2027-01-02'});
      expect(save.ends, DateTime(2027, 1, 2));
    });

    test('a hub from before this says no revision, and none of its lines goes back', () {
      final list = PriceChanges.fromJson({
        'saves': [earlier()],
      });
      expect(list.revision, isNull);
      expect(list.saves.single.backs, isEmpty);
      expect(list.saves.single.sizes.single.has, isNull);
    });

    test('a line the hub gave no name is not sent, whatever it says of going back', () {
      final save = PriceSave.fromJson(
        saved(
          3,
          '2026-12-08T09:05:00',
          sizes: [
            {...size('Soup', 'Wonton Soup', 'Pint', '4.50', '4.25'), 'has': '4.25', 'back': '4.50'},
          ],
          options: [
            {...option('Add-ons', 'Shrimp', '3.00', '3.50'), 'has': '3.50', 'back': '3.00'},
          ],
        ),
      );
      expect(save.backs, isEmpty);
      final lines = backLines(save);
      expect(lines.goes, isEmpty);
      // (both stand with what stays, under the price the menu has)
      expect(
        [for (final line in lines.stays) (line.what, line.amount)],
        [('Wonton Soup, Pint', r'$4.25'), ('Add-ons: Shrimp', r'$3.50')],
      );
    });

    test('what the hub answers to the press is the list from then on and how many went back', () {
      final done = PutBack.fromJson({
        'put_back': 17,
        'prices': 4,
        'saves': [weekBefore()],
        'revision': 42,
      });
      expect((done.prices, done.list.revision, done.list.saves.single.save), (4, 42, 9));
    });
  });

  group('what the box lists', () {
    test('the prices that go back under their names, then the ones that stay with why', () {
      final lines = backLines(PriceSave.fromJson(raised()));
      expect([for (final (name, _) in lines.goes) name], ['Appetizers', 'Soup', 'Options: Add ons']);
      expect(
        [
          for (final (_, under) in lines.goes) [for (final line in under) (line.what, line.amount, line.why)],
        ],
        [
          [('Egg Roll (2)', r'$5.25 to $4.95', ''), ('Chicken Wings, 6 pieces', r'$10.95 to $9.95', '')],
          [('Wonton Soup, Pint', r'$4.25 to $4.50', '')],
          [('Extra shrimp', r'$3.50 to $3.00', '')],
        ],
      );
      expect(
        [for (final line in lines.stays) (line.what, line.amount, line.why)],
        [
          ('Chicken Wings, 12 pieces', r'$19.95', 'Changed again since'),
          ('Large', '', 'No longer on the menu'),
          ('Brown rice', '', 'No longer on the menu'),
        ],
      );
    });

    test('a line that goes back starts from the price the hub says the menu has', () {
      // (the hub puts back only where the menu has what the save left, so the two are one price: a line
      // that says otherwise is said by what the menu has, which is what the press changes)
      final save = PriceSave.fromJson(
        saved(
          3,
          '2026-12-08T09:05:00',
          sizes: [
            {...sized('WINGS:6pc', 'Appetizers', 'Chicken Wings', '6 pieces', '9.95', '10.95'), 'has': '10.99'},
          ],
          options: [
            {...optioned('addons:shrimp', 'Add ons', 'Extra shrimp', '3.00', '3.50'), 'has': '3.75'},
          ],
        ),
      );
      expect(
        [
          for (final (_, under) in backLines(save).goes)
            for (final line in under) (line.what, line.amount),
        ],
        [('Chicken Wings, 6 pieces', r'$10.99 to $9.95'), ('Extra shrimp', r'$3.75 to $3.00')],
      );
    });

    test('why a price stays: it has its old price already, or is priced another way, or cannot be typed', () {
      final save = PriceSave.fromJson(
        saved(
          3,
          '2026-12-08T09:05:00',
          sizes: [sized('WINGS:6pc', 'Appetizers', 'Chicken Wings', '6 pieces', '9.95', '10.95', has: '9.95')],
          options: [
            // (it added to the price then and sets it now: the hub names it, and says no price of it)
            {...option('Add ons', 'Extra shrimp', '3.00', '3.50'), 'id': null, 'has': null, 'back': null},
            // (the menu has what the save left, and what it was is no price the hub puts on a menu)
            {...option('Add ons', 'Lobster', '100000.00', '90.00'), 'id': 'addons:lobster', 'has': '90.00'},
          ],
        ),
      );
      expect(save.backs, isEmpty);
      expect(
        [for (final line in backLines(save).stays) (line.what, line.amount, line.why)],
        [
          ('Chicken Wings, 6 pieces', r'$9.95', 'Has its old price already'),
          ('Add ons: Extra shrimp', '', 'Priced another way now'),
          ('Add ons: Lobster', r'$90.00', 'Its old price cannot be put back'),
        ],
      );
    });

    test('the words over the prices count what goes back and what stays', () {
      expect(
        putBackWords(back: 4, stay: 3),
        'The 4 prices below go back to what they were before this change, as one save of yours. What is rung '
        'already keeps its price. 3 prices stay as they are: they are the last lines.',
      );
      expect(
        putBackWords(back: 1, stay: 1),
        'The 1 price below goes back to what it was before this change, as one save of yours. What is rung '
        'already keeps its price. 1 price stays as it is: it is the last line.',
      );
      expect(putBackWords(back: 2, stay: 0), endsWith('What is rung already keeps its price.'));
      expect(putBackSaid(1), 'Put back: the 1 old price is on the menu again.');
      expect(putBackSaid(12), 'Put back: the 12 old prices are on the menu again.');
    });
  });

  group('what a press the hub did not take is said as', () {
    ApiException refusal(int? status, [Map<String, dynamic>? detail, bool unsure = false]) => ApiException(
      detail?['error'] as String? ?? (status == null ? hubAway : 'x'),
      status: status,
      detail: detail,
      unsure: unsure,
    );
    String words(ApiException err) => notPutBack(err, hourOver: priceChangesHourOver);

    test('in the hub\'s own words where it has some', () {
      final ends = refusal(409, {'error': 'ends_by_itself', 'message': 'These prices end by themselves.'});
      expect(words(ends), 'These prices end by themselves.');
      expect(
        words(refusal(422, {'error': 'nothing_new', 'message': 'There is nothing to put back.'})),
        contains('nothing'),
      );
      final gone = refusal(404, {'error': 'no_such_save', 'message': 'That save is not in the list any more.'});
      expect(words(gone), 'That save is not in the list any more.');
      expect([backReadsAgain(ends), backReadsAgain(gone)], [true, true]);
    });

    test('and in the page\'s where it has none', () {
      expect(words(refusal(409, {'error': 'stale', 'revision': 8})), pricesBackStale);
      expect(words(refusal(401)), priceChangesHourOver);
      expect(words(refusal(403)), priceChangesHourOver);
      expect(words(refusal(404)), pricesBackOldHub);
      expect(words(refusal(405)), pricesBackOldHub);
      expect(words(refusal(null)), 'The hub is not answering: nothing was put back.');
      expect(words(refusal(null, null, true)), pricesBackUnsure);
      expect(words(refusal(200, null, true)), pricesBackUnsure); // it said yes, in words this app cannot read
      expect(words(refusal(503, {'error': 'read_only'})), 'The hub refused (read_only).');
      // an older hub's list is as it was; a hub nobody heard from, or one that says another list, is read
      expect(
        [backReadsAgain(refusal(404)), backReadsAgain(refusal(405)), backReadsAgain(refusal(401))],
        [false, false, false],
      );
      expect(
        [backReadsAgain(refusal(null, null, true)), backReadsAgain(refusal(409)), backReadsAgain(refusal(422))],
        [true, true, true],
      );
      expect(backReadsAgain(refusal(null)), isFalse);
    });

    test('the start of a stretch says the day its prices come back and where they are ended', () {
      expect(
        endsByItselfWords(DateTime(2027, 1, 2), now()),
        'These prices end by themselves: the prices from before come back on Saturday, January 2, 2027. To '
        'have them back now, press End now under "Prices come back" on "Start on a day".',
      );
    });
  });

  group('Put prices back', () {
    testWidgets('stands beside Print under every open save', (tester) async {
      await pumpList(tester, saves: [raised(), weekBefore()]);
      final print = tester.getRect(key('price-save-print:17')), back = tester.getRect(key('price-save-back:17'));
      expect(find.descendant(of: key('price-save-back:17'), matching: find.text('Put prices back')), findsOneWidget);
      expect(back.center.dy, print.center.dy);
      expect(back.left, greaterThan(print.right));
      expect(key('price-save-back:9'), findsNothing, reason: 'a closed save shows no button');
      await tester.tap(key('price-save-row:9'));
      await tester.pumpAndSettle();
      expect(key('price-save-back:9'), findsOneWidget);
    });

    testWidgets('lists every price that would go back before anything is asked of the hub', (tester) async {
      final t = await pumpList(tester, saves: [raised(), weekBefore()]);
      await press(tester);
      expect(find.descendant(of: key('prices-back-box'), matching: find.text(pricesBackTitle)), findsOneWidget);
      expect(said(tester, 'prices-back-says'), putBackWords(back: 4, stay: 3));
      expect(boxed(tester), [
        ('Egg Roll (2)', r'$5.25 to $4.95', ''),
        ('Chicken Wings, 6 pieces', r'$10.95 to $9.95', ''),
        ('Wonton Soup, Pint', r'$4.25 to $4.50', ''),
        ('Extra shrimp', r'$3.50 to $3.00', ''),
        ('Chicken Wings, 12 pieces', r'$19.95', 'Changed again since'),
        ('Large', '', 'No longer on the menu'),
        ('Brown rice', '', 'No longer on the menu'),
      ]);
      for (final heading in ['APPETIZERS', 'SOUP', 'OPTIONS: ADD ONS', 'STAY AS THEY ARE']) {
        expect(find.descendant(of: key('prices-back-box'), matching: find.text(heading)), findsOneWidget);
      }
      expect(t.hub.putBacks, isEmpty);

      // Cancel, and a tap beside the box, put nothing back
      await tester.tap(key('prices-back-no'));
      await tester.pumpAndSettle();
      await press(tester);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(key('prices-back-box'), findsNothing);
      expect(t.hub.putBacks, isEmpty);
      expect(t.hub.priceChangeAsks, hasLength(1), reason: 'nothing was read again either');
    });

    testWidgets('tells the hub the revision and the prices as the box listed them, and its answer is the list', (
      tester,
    ) async {
      var told = 0;
      final t = await pumpList(tester, saves: [raised(), weekBefore()], onPutBack: () => told++);
      await press(tester);
      await yes(tester);
      expect(t.hub.putBacks, hasLength(1));
      expect(t.hub.putBacks.single.$1, 17);
      expect(t.hub.putBacks.single.$2, {'revision': 7, 'prices': fourBack});
      expect(t.hub.putBackAuths, ['Bearer tok-admin']);
      expect(find.text('Put back: the 4 old prices are on the menu again.'), findsOneWidget);
      expect(told, 1, reason: 'the editor behind is told that the menu has other prices');
      expect(t.hub.priceChangeAsks, hasLength(1), reason: 'the hub\'s answer is the list: it is not read again');

      // the new save is the first of the list and open, in the name of whoever pressed
      expect(tester.getTopLeft(key('price-save:18')).dy, lessThan(tester.getTopLeft(key('price-save:17')).dy));
      expect(said(tester, 'price-save-says:18'), 'Saved by Mike · 1 price went up, 3 went down');
      expect(find.text('Egg Roll (2)'), findsNWidgets(2));
      expect(key('price-save-back:18'), findsOneWidget);
      expect(key('price-save-back:17'), findsOneWidget, reason: 'the save put back stays open under it');

      // the save put back goes back no further: its button says so, and asks the hub nothing
      await press(tester);
      expect(await refused(tester), (pricesBackRefused, pricesBackNothing));
      expect(t.hub.putBacks, hasLength(1));

      // what went back can itself be put back, against the revision the answer gave
      await press(tester, 18);
      expect(boxed(tester).first, ('Egg Roll (2)', r'$4.95 to $5.25', ''));
      await yes(tester);
      expect(t.hub.putBacks.last.$2['revision'], 8);
      expect(told, 2);
    });

    testWidgets('one price that goes back is one price, in the words too', (tester) async {
      final t = await pumpList(tester, saves: [weekBefore()]);
      await press(tester, 9);
      expect(said(tester, 'prices-back-says'), putBackWords(back: 1, stay: 0));
      expect(find.text('STAYS AS IT IS'), findsNothing);
      expect(find.text('STAY AS THEY ARE'), findsNothing);
      await yes(tester);
      expect(find.text('Put back: the 1 old price is on the menu again.'), findsOneWidget);
      expect(t.hub.putBacks.single.$2['prices'], [
        {'kind': 'size', 'id': 'HOTSOUR:quart', 'price': '7.50'},
      ]);
    });
  });

  group('nothing is asked of the hub', () {
    testWidgets('while the menu editor behind holds changes nobody saved', (tester) async {
      var dirty = true;
      final t = await pumpList(tester, saves: [raised()], unsaved: () => dirty);
      await press(tester);
      expect(key('prices-back-box'), findsNothing);
      expect(await refused(tester), (pricesBackUnsavedTitle, pricesBackUnsaved));
      expect(t.hub.putBacks, isEmpty);
      // once they are saved, the same press asks
      dirty = false;
      await press(tester);
      expect(key('prices-back-box'), findsOneWidget);
    });

    testWidgets('of a hub from before this, which the page knows by its list saying no revision', (tester) async {
      final t = await pumpList(tester, saves: [raised()], hub: (hub) => hub.priceRevision = null);
      await press(tester);
      expect(await refused(tester), (pricesBackRefused, pricesBackOldHub));
      expect(t.hub.putBackAuths, isEmpty);
    });

    testWidgets('of the start of a stretch of days whose end still waits', (tester) async {
      final t = await pumpList(
        tester,
        saves: [
          {...raised(), 'ends': '2026-12-12'},
        ],
      );
      await press(tester);
      expect(key('prices-back-box'), findsNothing);
      expect(await refused(tester), (pricesBackRefused, endsByItselfWords(DateTime(2026, 12, 12), now())));
      expect(t.hub.putBackAuths, isEmpty);
    });

    testWidgets('where no price of the save would go back', (tester) async {
      final t = await pumpList(
        tester,
        saves: [
          saved(
            3,
            '2026-12-08T09:05:00',
            sizes: [sized('WINGS:6pc', 'Appetizers', 'Chicken Wings', '6 pieces', '9.95', '10.95', has: '11.95')],
          ),
        ],
      );
      await press(tester, 3);
      expect(await refused(tester), (pricesBackRefused, pricesBackNothing));
      expect(t.hub.putBackAuths, isEmpty);
    });
  });

  group('a press the hub does not take', () {
    testWidgets('the menu was saved since: nothing is put back, and the list is read again', (tester) async {
      var told = 0;
      final t = await pumpList(tester, saves: [raised(), weekBefore()], onPutBack: () => told++);
      // another terminal saves the wings again, behind the list that is up
      t.hub
        ..priceRevision = 8
        ..priceChanges = [
          saved(
            17,
            '2026-12-08T09:05:00',
            sizes: [sized('WINGS:6pc', 'Appetizers', 'Chicken Wings', '6 pieces', '9.95', '10.95', has: '11.95')],
          ),
        ];
      await press(tester);
      await yes(tester);
      expect(t.hub.putBacks.single.$2['revision'], 7);
      expect(await refused(tester), (pricesBackRefused, pricesBackStale));
      expect(told, 0);
      expect(t.hub.priceChangeAsks, hasLength(2), reason: 'the list is read again, as the words say');
      expect(key('price-save:9'), findsNothing, reason: 'and is the hub\'s list now');
      // the next press goes by what the list says now: nothing would go back
      await press(tester);
      expect(await refused(tester), (pricesBackRefused, pricesBackNothing));
    });

    testWidgets('the hub says why in its own words, and the list is read again', (tester) async {
      final t = await pumpList(tester, saves: [raised()]);
      for (final (status, word, message) in [
        (409, 'ends_by_itself', 'These prices end by themselves: the prices from before come back on their day.'),
        (
          422,
          'nothing_new',
          'There is nothing to put back: the menu has none of these prices as that change left them.',
        ),
        (404, 'no_such_save', 'That save is not in the list any more.'),
      ]) {
        final asks = t.hub.priceChangeAsks.length;
        t.hub.refusePutBack = (status, {'error': word, 'message': message});
        await press(tester);
        await yes(tester);
        expect(await refused(tester), (pricesBackRefused, message));
        expect(t.hub.priceChangeAsks, hasLength(asks + 1), reason: word);
      }
    });

    testWidgets('a hub that took the press and let no answer back: the page does not say nothing was put back, '
        'asks no second time, and reads the list, which says they are', (tester) async {
      var told = 0;
      final t = await pumpList(
        tester,
        saves: [raised()],
        hub: (hub) => hub.putBackDeaf = true,
        onPutBack: () => told++,
      );
      await press(tester);
      await yes(tester);
      expect(await refused(tester), (pricesBackRefused, pricesBackUnsure));
      expect(t.hub.putBacks, hasLength(1), reason: 'sent once');
      expect(key('price-save:18'), findsOneWidget, reason: 'the list read again says they are back');
      expect(told, 0, reason: 'nobody was told they were put back: the list says it');
    });

    testWidgets('a hub that does not answer, a session whose hour is over, and a hub from before the call', (
      tester,
    ) async {
      final t = await pumpList(tester, saves: [raised()]);
      Future<(String, String)> pressed() async {
        await press(tester);
        await yes(tester);
        return refused(tester);
      }

      t.hub.noPutBack = true; // (its list says a revision, and it does not know the call)
      expect(await pressed(), (pricesBackRefused, pricesBackOldHub));
      expect(t.hub.priceChangeAsks, hasLength(1), reason: 'an older hub\'s list is as it was');

      t.hub
        ..noPutBack = false
        ..expiredTokens.add('tok-admin');
      expect(await pressed(), (pricesBackRefused, priceChangesHourOver));

      t.hub
        ..expiredTokens.clear()
        ..down = true; // the cable pulled
      expect(await pressed(), (pricesBackRefused, 'The hub is not answering: nothing was put back.'));
      expect(t.hub.putBacks, isEmpty, reason: 'none of the three reached the rules');
      expect(key('price-save:17'), findsOneWidget, reason: 'the list stands as it was');
      expect(enabled(tester, 'price-save-back:17'), isTrue, reason: 'it can be tried');
    });
  });

  group('while the hub is asked', () {
    testWidgets('the button waits, no other save is put back meanwhile, and nothing on the page moves', (tester) async {
      final held = Completer<void>();
      final t = await pumpList(tester, saves: [raised(), weekBefore()]);
      await tester.tap(key('price-save-row:9'));
      await tester.pumpAndSettle();
      final names = [
        'price-save-print:17',
        'price-save-back:17',
        'price-save-line:17:1',
        'price-save:9',
        'price-save-back:9',
      ];
      final before = [for (final name in names) tester.getRect(key(name))];
      t.hub.putBackHeld = held;
      await press(tester);
      await tester.tap(key('prices-back-yes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(key('prices-back-box'), findsNothing);
      expect(enabled(tester, 'price-save-back:17'), isFalse);
      expect(enabled(tester, 'price-save-back:9'), isFalse, reason: 'one at a time: the second would be stale');
      expect(enabled(tester, 'price-save-print:17'), isTrue, reason: 'printing changes nothing');
      expect(
        find.descendant(of: key('price-save-back:17'), matching: find.byType(CircularProgressIndicator)),
        findsOneWidget,
      );
      expect([for (final name in names) tester.getRect(key(name))], before);
      t.hub.putBackHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(enabled(tester, 'price-save-back:17'), isTrue);
      expect(key('price-save:18'), findsOneWidget);
    });
  });

  group('a long save and a small screen', () {
    testWidgets('the box of a raise of every price is built a screenful at a time, and its buttons stay', (
      tester,
    ) async {
      final t = await pumpList(tester, saves: [everyPriceRaised(600)]);
      await press(tester, 30);
      expect(said(tester, 'prices-back-says'), putBackWords(back: 600, stay: 0));
      final built = find
          .descendant(of: key('prices-back-box'), matching: find.byType(ReportLine, skipOffstage: false))
          .evaluate()
          .length;
      expect(built, inInclusiveRange(boxed(tester).length, 80), reason: 'six hundred prices are not laid out at once');
      expect(boxed(tester).first, ('Dish 0', r'$10.50 to $10.00', ''));
      final screen = tester.getRect(find.byType(Scaffold).first);
      expect(tester.getRect(key('prices-back-yes')).bottom, lessThan(screen.bottom));
      // the last of them is reached by scrolling, and the buttons are where they were
      final buttons = tester.getRect(key('prices-back-yes'));
      final list = find.descendant(of: key('prices-back-list'), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.text('Dish 599'), 2000, scrollable: list, maxScrolls: 200);
      expect(tester.getRect(key('prices-back-yes')), buttons);
      expect(tester.takeException(), isNull);
      await yes(tester);
      expect(t.hub.putBacks.single.$2['prices'], hasLength(600), reason: 'every line is sent, built or not');
    });

    for (final (size, scale) in [
      (const Size(320, 568), 1.3),
      (const Size(360, 740), 1.0),
      (const Size(1400, 900), 1.0),
    ]) {
      testWidgets('nothing runs off a screen of ${size.width.toInt()} at type $scale', (tester) async {
        await pumpList(
          tester,
          size: size,
          scale: scale,
          saves: [
            saved(
              3,
              '2026-12-08T09:05:00',
              sizes: [
                sized(
                  'CALAMARI:large',
                  'Appetizers and small plates to share',
                  'Crispy Salt and Pepper Calamari with Jalapeno',
                  'Large',
                  '1099.95',
                  '1110.95',
                ),
                sized(
                  'WINGS:12pc',
                  'Appetizers and small plates to share',
                  'Wings',
                  '12',
                  '17.95',
                  '18.95',
                  has: '19.95',
                ),
              ],
              options: [optioned('addons:shrimp', 'Add ons', 'Extra shrimp', '3.00', '3.50')],
            ),
          ],
        );
        expect(tester.takeException(), isNull);
        final screen = tester.getRect(find.byType(Scaffold));
        for (final name in ['price-save-print:3', 'price-save-back:3']) {
          expect(tester.getRect(key(name)).left, greaterThanOrEqualTo(screen.left));
          expect(tester.getRect(key(name)).right, lessThanOrEqualTo(screen.right), reason: name);
        }
        // (a finger needs 44 by 44 whatever is drawn in the button)
        expect(tester.getSize(key('price-save-back:3')).height, greaterThanOrEqualTo(40));

        await press(tester, 3);
        expect(tester.takeException(), isNull);
        final box = tester.getRect(find.descendant(of: key('prices-back-box'), matching: find.byType(Material)).first);
        // (a phone keeps its width: the box stands 16 in from each edge, and is no wider than it reads well)
        expect(box.width, size.width < 500 ? size.width - 32 : lessThanOrEqualTo(560));
        expect(box.left, greaterThanOrEqualTo(screen.left));
        expect(box.right, lessThanOrEqualTo(screen.right));
        expect(box.bottom, lessThanOrEqualTo(screen.bottom));
        for (final line in find.descendant(of: key('prices-back-box'), matching: find.byType(ReportLine)).evaluate()) {
          final rect = tester.getRect(find.byWidget(line.widget));
          expect(rect.left, greaterThanOrEqualTo(box.left));
          expect(rect.right, lessThanOrEqualTo(box.right));
        }
        for (final name in ['prices-back-no', 'prices-back-yes']) {
          expect(tester.getRect(key(name)).bottom, lessThanOrEqualTo(box.bottom), reason: name);
        }
      });

      testWidgets('the box that says why nothing is put back fits a screen of ${size.width.toInt()} at type $scale', (
        tester,
      ) async {
        await pumpList(tester, size: size, scale: scale, saves: [raised()], unsaved: () => true);
        await press(tester);
        expect(tester.takeException(), isNull);
        final screen = tester.getRect(find.byType(Scaffold));
        final refusal = find.descendant(of: key('price-changes-refused'), matching: find.byType(Material)).first;
        final box = tester.getRect(refusal);
        // (as wide as the app's boxes: a phone keeps its width, and on a desk the words do not run its length)
        expect(box.width, size.width < 500 ? size.width - 32 : lessThanOrEqualTo(560));
        expect(box.top, greaterThanOrEqualTo(screen.top));
        expect(box.bottom, lessThanOrEqualTo(screen.bottom));
        final words = tester.getRect(key('price-changes-refused-words'));
        expect(words.left, greaterThanOrEqualTo(box.left));
        expect(words.right, lessThanOrEqualTo(box.right));
        final ok = tester.getRect(find.descendant(of: key('price-changes-refused'), matching: find.text('OK')));
        expect(ok.bottom, lessThanOrEqualTo(box.bottom));
        expect(ok.right, lessThanOrEqualTo(box.right));
      });
    }
  });

  testWidgets('while the list is read again the button waits, and the list stays up', (tester) async {
    final t = await pumpList(tester, saves: [raised(), weekBefore()]);
    final held = Completer<void>();
    t.hub.priceChangesHeld = held;
    await tester.tap(key('price-changes-refresh'));
    await tester.pump();
    expect(key('price-save-back:17'), findsOneWidget);
    expect(enabled(tester, 'price-save-back:17'), isFalse, reason: 'no box is opened on a list that is being read');
    t.hub.priceChangesHeld = null;
    held.complete();
    await tester.pumpAndSettle();
    expect(enabled(tester, 'price-save-back:17'), isTrue);
  });

  group('a menu saved at another terminal, and this terminal\'s own press', () {
    Future<(LiveHub, Terminal)> liveList(WidgetTester tester, List<Map<String, dynamic>> saves) async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(
        device: 't1',
        endpoints: ['http://hub:8000'],
        prefs: await SharedPreferences.getInstance(),
      );
      final hub = Hub()..priceChanges = saves;
      final live = LiveHub(hub);
      final api = PosApi(settings, client: live.client);
      final t = await terminal(tester);
      tester.view.physicalSize = const Size(800, 1000);
      api.live.start(); // as the app does when it starts
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: PriceChangesScreen(api: api, token: 'tok-admin', now: now),
        ),
      );
      await tester.pumpAndSettle();
      live.hello();
      live.beats();
      await tester.pumpAndSettle();
      // (connected, the page reads once behind what it shows: nothing changed, so nothing is marked)
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      return (live, Terminal(hub, api, t.outbox, t.photos, t.session, settings));
    }

    Future<void> finish(WidgetTester tester, LiveHub live, Terminal t) async {
      await stop(tester);
      live.close();
      t.api.dispose();
      await tester.pump();
    }

    /// The hub says the menu changed, and the page has read behind its list.
    Future<void> menuChanged(WidgetTester tester, LiveHub live, {String topic = 'menu'}) async {
      live.changed(topics: [topic]);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
    }

    bool marked(WidgetTester tester) => tester.widget<Badge>(key('price-changes-news')).isLabelVisible;

    testWidgets('a price changed again elsewhere marks Read again, and a press on the old list puts nothing back', (
      tester,
    ) async {
      final (live, t) = await liveList(tester, [raised(), weekBefore()]);
      expect(marked(tester), isFalse);
      // the wings are priced again at another terminal: the same saves, and one line goes back no longer
      final since = raised();
      (since['sizes'] as List)[1] = sized(
        'WINGS:6pc',
        'Appetizers',
        'Chicken Wings',
        '6 pieces',
        '9.95',
        '10.95',
        has: '11.95',
      );
      t.hub
        ..priceChanges = [since, weekBefore()]
        ..priceRevision = 8;
      await menuChanged(tester, live);
      expect(marked(tester), isTrue, reason: 'what would go back is another than the page says');

      // the list is the one read before, and so is the box: the hub holds the press against the menu
      await press(tester);
      expect(boxed(tester)[1], ('Chicken Wings, 6 pieces', r'$10.95 to $9.95', ''));
      await yes(tester);
      expect(await refused(tester), (pricesBackRefused, pricesBackStale));
      expect(marked(tester), isFalse, reason: 'the list was read again');
      await press(tester);
      expect(boxed(tester), hasLength(7));
      expect(boxed(tester)[3], ('Chicken Wings, 6 pieces', r'$11.95', 'Changed again since'));
      await finish(tester, live, t);
    });

    testWidgets('a stretch whose end is taken back at another terminal marks Read again', (tester) async {
      final (live, t) = await liveList(tester, [
        {...raised(), 'ends': '2026-12-12'},
        weekBefore(),
      ]);
      expect(marked(tester), isFalse);
      // "Prices come back" is taken back elsewhere: no price of the menu changes, so the hub says only that
      // the prices that wait did, and that save ends by itself no longer
      t.hub.priceChanges = [raised(), weekBefore()];
      live.changed(topics: ['prices_ahead']);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(marked(tester), isTrue);
      // the list is the one read before, and a press says what that list says
      await press(tester);
      expect((await refused(tester)).$1, pricesBackRefused);
      expect(t.hub.putBacks, isEmpty);
      await tester.tap(key('price-changes-refresh'));
      await tester.pumpAndSettle();
      expect(marked(tester), isFalse);
      await press(tester);
      expect(boxed(tester), isNotEmpty, reason: 'read again, it is put back like any save');
      await tester.tap(key('prices-back-no'));
      await tester.pumpAndSettle();
      await finish(tester, live, t);
    });

    testWidgets('this terminal\'s own press marks nothing, nor does a read that was out when its answer came', (
      tester,
    ) async {
      final (live, t) = await liveList(tester, [
        raised(),
        {...weekBefore(), 'ends': '2026-12-12'},
      ]);
      // the end of last week's stretch is taken back elsewhere: the page reads behind its list, and the hub
      // is slow with that answer, which says something else than the list that is up
      final held = Completer<void>();
      t.hub
        ..priceChanges = [raised(), weekBefore()]
        ..priceChangesHeld = held;
      await menuChanged(tester, live, topic: 'prices_ahead');
      final asks = t.hub.priceChangeAsks.length;
      // (pressed within the two seconds the page waits for that answer: a read given up says nothing anyway)
      await tester.ensureVisible(key('price-save-back:17'));
      await tester.pump();
      await tester.tap(key('price-save-back:17'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(key('prices-back-yes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(key('price-save:18'), findsOneWidget);
      // the slow answer comes now. It is of before the press, and the list that is up is the hub's answer
      // to the press, which is newer: it is held against nothing, and marks nothing
      t.hub.priceChangesHeld = null;
      held.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(marked(tester), isFalse);
      await tester.pumpAndSettle();
      expect(marked(tester), isFalse);
      // the hub tells every screen that the menu changed, this one too: its list says that already
      await menuChanged(tester, live);
      expect(t.hub.priceChangeAsks.length, greaterThan(asks));
      expect(marked(tester), isFalse);
      expect(key('price-save:18'), findsOneWidget);
      await finish(tester, live, t);
    });
  });

  group('from the menu editor', () {
    Future<Terminal> pumpEditor(WidgetTester tester) async {
      final t = await terminal(tester);
      t.hub
        ..adminMenu = costsCatalog()
        ..priceChanges = [raised()];
      tester.view.physicalSize = const Size(1400, 1000);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: MenuEditorScreen(api: t.api, settings: t.settings, token: 'tok-admin'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(key('prices-tile'));
      await tester.pumpAndSettle();
      return t;
    }

    testWidgets('once prices are put back, the editor behind reads the menu again', (tester) async {
      final t = await pumpEditor(tester);
      await tester.tap(key('prices-changed'));
      await tester.pumpAndSettle();
      final read = t.hub.adminMenuAsks;
      await press(tester);
      await yes(tester);
      expect(t.hub.putBacks, hasLength(1));
      expect(t.hub.adminMenuAsks, read + 1, reason: 'the menu has other prices than the editor read');
      expect(find.byType(PriceChangesScreen), findsOneWidget, reason: 'the list stays in front');
    });

    testWidgets('with a price typed in the editor and not saved, nothing is put back', (tester) async {
      final t = await pumpEditor(tester);
      // a new price typed into a box of the page of every price, and not saved
      await page.open(tester, 'mains');
      await page.type(tester, 'GTC:quart', '26.95');
      await page.bring(tester, 'prices-changed');
      await tester.tap(key('prices-changed'));
      await tester.pumpAndSettle();
      final read = t.hub.adminMenuAsks;
      await press(tester);
      expect(await refused(tester), (pricesBackUnsavedTitle, pricesBackUnsaved));
      expect(t.hub.putBackAuths, isEmpty);
      expect(t.hub.adminMenuAsks, read);
    });
  });
}
