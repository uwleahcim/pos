import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/menu_admin.dart';
import 'package:pos_app/price_changes.dart';
import 'package:pos_app/prices_ahead.dart';
import 'package:pos_app/screens/menu_editor.dart';
import 'package:pos_app/screens/menu_prices.dart';
import 'package:pos_app/screens/price_changes_screen.dart';
import 'package:pos_app/screens/prices_ahead_screen.dart';
import 'package:pos_app/screens/span_report.dart' show ReportLine;
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'option_cost_test.dart' show optionsCatalog;
import 'price_changes_test.dart' show option, saved, size;
import 'prices_page_test.dart' as page;
import 'raise_prices_test.dart' show openRaise, raise;

/// New prices that start on a day (docs/prices-ahead.md): the prices that stand in the boxes of the page of
/// every price are kept for a day, the hub puts them on the menu by itself on that day, and until then a
/// screen lists what waits, to read, print and take back. The hub keeps the sets and starts them
/// (`backend/tests/menu/test_prices_ahead_api.py`); these tests are about the app: what it reads of the
/// hub's list, what the screen says and asks the hub for, that the boxes go back to the menu's prices once
/// theirs are kept, that nothing moves by itself, and the mark on the page's button.

Finder key(String name) => find.byKey(ValueKey(name));

String said(WidgetTester tester, String name) => tester.widget<Text>(key(name)).data ?? '';

/// A set as the hub lists one: it counts what goes up and what goes down itself.
Map<String, dynamic> waits(
  int id,
  String day, {
  String by = 'Mike',
  String at = '2026-12-11T19:00:00',
  List<Map<String, dynamic>> sizes = const [],
  List<Map<String, dynamic>> options = const [],
}) {
  final counted = saved(id, at, by: by, sizes: sizes, options: options);
  return {
    'id': id,
    'day': day,
    'saved_at': at,
    'by': by,
    'up': counted['up'],
    'down': counted['down'],
    'sizes': sizes,
    'options': options,
  };
}

/// The raise kept for the new year: three prices up and one down, and an option.
Map<String, dynamic> newYear() => waits(
  3,
  '2027-01-01',
  sizes: [
    size('Appetizers', 'Egg Roll (2)', null, '4.95', '5.25'),
    size('Appetizers', 'Chicken Wings', '6 pieces', '9.95', '10.95'),
    size('Soup', 'Wonton Soup', 'Pint', '4.50', '4.25'),
  ],
  options: [option('Add ons', 'Extra shrimp', '3.00', '3.50')],
);

/// A price the host kept yesterday for next week.
Map<String, dynamic> nextWeek() => waits(
  5,
  '2026-12-18',
  by: 'Holly',
  at: '2026-12-10T21:40:00',
  sizes: [size('Drinks', 'Tsingtao', null, '6.50', '7.00')],
);

/// The new prices that stand in the boxes: two sizes and an option.
const typed = [
  PriceToKeep.size('GTC:quart', '27.45'),
  PriceToKeep.size('WINGS:6pc', '10.95'),
  PriceToKeep.option('rice:brown', '1.50'),
];

final theme = PosTheme.light();

/// Friday the 11th of December 2026, at seven in the evening.
DateTime now() => DateTime(2026, 12, 11, 19);

/// What the screen told the page: each count of the sets that wait, and how often prices were kept.
final counts = <int>[];
int keptTimes = 0;

/// The screen on a hub that lists [waiting] (null: a hub older than prices kept for a day), with [fresh]
/// in the boxes of the page behind it, on a screen of [size].
Future<Terminal> pumpAhead(
  WidgetTester tester, {
  List<Map<String, dynamic>>? waiting = const [],
  List<PriceToKeep> fresh = const [],
  Size size = const Size(800, 1000),
  double scale = 1,
  void Function(Hub hub)? hub,
  bool settle = true,
  String Function()? token,
  Future<bool> Function()? signIn,
}) async {
  final t = await terminal(tester);
  t.hub.pricesAhead = waiting == null ? null : [...waiting];
  hub?.call(t.hub);
  tester.view.physicalSize = size;
  counts.clear();
  keptTimes = 0;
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
        fresh: fresh,
        revision: 7,
        onKept: () => keptTimes++,
        onWaiting: (list) => counts.add(list.waiting.length),
        now: now,
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
  return t;
}

/// Picks the day of December 2026 with the number [day] on the calendar that "Pick the day" opens.
Future<void> pickDay(WidgetTester tester, int day) async {
  await tester.ensureVisible(key('prices-ahead-day'));
  await tester.pump(); // (where the list had to move for it, the button is where it is drawn now)
  await tester.tap(key('prices-ahead-day'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('$day'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

Future<void> pressKeep(WidgetTester tester) async {
  await tester.ensureVisible(key('prices-ahead-keep'));
  await tester.pump();
  await tester.tap(key('prices-ahead-keep'));
  await tester.pumpAndSettle();
}

bool enabled(WidgetTester tester, String name) => tester.widget<ButtonStyleButton>(key(name)).onPressed != null;

/// The words and the prices of every price row that is built, top to bottom.
List<(String, String)> rows(WidgetTester tester) => [
  for (final line in tester.widgetList<ReportLine>(find.byType(ReportLine))) (line.words, line.amount),
];

/// The menu editor on a hub with the small menu and its options, the page of every price opened.
Future<Terminal> pumpEditor(
  WidgetTester tester, {
  List<Map<String, dynamic>>? waiting = const [],
  Size size = const Size(1400, 1000),
}) async {
  final t = await terminal(tester);
  t.hub
    ..adminMenu = optionsCatalog()
    ..pricesAhead = waiting == null ? null : [...waiting];
  tester.view.physicalSize = size;
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: MenuEditorScreen(api: t.api, settings: t.settings, token: 'tok-admin'),
    ),
  );
  await tester.pumpAndSettle();
  await tester.ensureVisible(key('prices-tile'));
  await tester.tap(key('prices-tile'));
  await tester.pumpAndSettle();
  return t;
}

void main() {
  group('what the hub lists, read', () {
    test('a set is read with its day, who kept it and every price now and from the day', () {
      final list = PricesAhead.fromJson({
        'waiting': [nextWeek(), newYear()],
      });
      expect([for (final set in list.waiting) set.id], [5, 3]);
      final set = list.waiting.last;
      expect((set.by, set.up, set.down, set.count), ('Mike', 3, 1, 4));
      expect((set.day, set.savedAt), (DateTime(2027), DateTime(2026, 12, 11, 19)));
      expect(
        [for (final size in set.sizes) (size.what, size.prices)],
        [
          ('Egg Roll (2)', r'$4.95 to $5.25'),
          ('Chicken Wings, 6 pieces', r'$9.95 to $10.95'),
          ('Wonton Soup, Pint', r'$4.50 to $4.25'),
        ],
      );
      expect(
        [for (final (category, sizes) in set.byCategory) (category, sizes.length)],
        [('Appetizers', 2), ('Soup', 1)],
      );
      expect(
        [for (final (group, options) in set.byGroup) (group, options.single.option, options.single.prices)],
        [('Add ons', 'Extra shrimp', r'$3.00 to $3.50')],
      );
    });

    test('no price that waits is a list with nothing in it, and a set with no day has its number', () {
      expect(PricesAhead.fromJson(const {'waiting': <dynamic>[]}).waiting, isEmpty);
      final set = PricesAheadSet.fromJson(const {'id': 4, 'day': 'x', 'saved_at': 'y'});
      expect((set.id, set.day, set.savedAt, set.count), (4, null, null, 0));
    });

    test('a day is read as the hub writes it, and what is no day of the calendar is none', () {
      expect(dayOf('2027-01-01'), DateTime(2027));
      expect(dayOf('2028-02-29'), DateTime(2028, 2, 29));
      for (final wrong in ['2027-02-30', '2027-13-01', '2027-1-1', 'tomorrow', '', null, 20270101]) {
        expect(dayOf(wrong), isNull, reason: '$wrong');
      }
      expect(dayText(DateTime(2027, 1, 1, 13, 30)), '2027-01-01');
      expect(dayText(DateTime(2026, 12, 9)), '2026-12-09');
    });

    test('a new price is sent as the hub takes one', () {
      expect(const PriceToKeep.size('WINGS:6pc', '10.95').toJson(), {
        'kind': 'size',
        'id': 'WINGS:6pc',
        'price': '10.95',
      });
      expect(const PriceToKeep.option('rice:brown', '1.50').toJson(), {
        'kind': 'option',
        'id': 'rice:brown',
        'price': '1.50',
      });
    });

    test('how many go up and how many down, as the paper says it', () {
      expect(willWords(12, 1), '12 prices go up, 1 goes down');
      expect(willWords(1, 0), '1 price goes up');
      expect(willWords(0, 3), '3 prices go down');
      expect(willWords(0, 1), '1 price goes down');
      expect(willWords(1, 12), '1 price goes up, 12 go down');
      expect(willWords(2, 2), '2 prices go up, 2 go down');
      expect(willWords(0, 0), 'No price changes: the menu has these prices already');
    });

    test('how many new prices stand in the boxes', () {
      // (those of a menu's own among them are in `own_prices_ahead_test.dart`)
      String of(int sizes, int options) => newPricesWords([
        for (var n = 0; n < sizes; n++) PriceToKeep.size('GTC:$n', '9.95'),
        for (var n = 0; n < options; n++) PriceToKeep.option('rice:$n', '1.50'),
      ]);
      expect(of(3, 2), 'New price for 3 sizes and 2 options');
      expect(of(1, 1), 'New price for 1 size and 1 option');
      expect(of(1, 0), 'New price for 1 size');
      expect(of(0, 4), 'New price for 4 options');
    });

    test('the day prices start is said in full, with its year where that is another', () {
      expect(startDayWords(DateTime(2026, 12, 15), now()), 'Tuesday, December 15');
      expect(startDayWords(DateTime(2027), now()), 'Friday, January 1, 2027');
      expect(startDayWords(DateTime(2027, 9, 29), DateTime(2027, 3)), 'Wednesday, September 29');
    });

    test('a button says the day short', () {
      expect(startDayShort(DateTime(2026, 12, 15), now()), 'Tue, Dec 15');
      expect(startDayShort(DateTime(2027), now()), 'Fri, Jan 1, 2027');
      expect(startDayShort(DateTime(2027, 9, 29), DateTime(2027, 3)), 'Wed, Sep 29');
    });

    test('the first day to pick is the day after the one whose service is running', () {
      expect(firstStartDay(now()), DateTime(2026, 12, 12));
      // (at one at night it is still yesterday's service: today can be picked, and starts at four)
      expect(firstStartDay(DateTime(2026, 12, 12, 1)), DateTime(2026, 12, 12));
      expect(firstStartDay(DateTime(2026, 12, 12, 3, 59)), DateTime(2026, 12, 12));
      expect(firstStartDay(DateTime(2026, 12, 12, 4)), DateTime(2026, 12, 13));
      expect(firstStartDay(DateTime(2026, 12, 31, 23)), DateTime(2027));
      // and the last is a year after that service's day, which the hub takes (366 days on at the most)
      expect(lastStartDay(now()), DateTime(2027, 12, 11));
      expect(lastStartDay(now()).difference(DateTime(2026, 12, 11)).inDays, 365);
    });

    test('who kept a set and when, beside today', () {
      expect(keptWords('Mike', DateTime(2026, 12, 11, 9), now()), 'Kept today by Mike');
      expect(keptWords('Holly', DateTime(2026, 12, 10, 21, 40), now()), 'Kept yesterday by Holly');
      expect(keptWords('Mike', DateTime(2026, 12, 1, 9), now()), 'Kept Dec 1 by Mike');
      expect(keptWords('Mike', DateTime(2025, 12, 30), now()), 'Kept Dec 30, 2025 by Mike');
      expect(keptWords('', null, now()), 'Kept');
    });

    test('a save reads when its prices were kept, where it was the start of prices kept for a day', () {
      final start = PriceSave.fromJson({...saved(21, '2027-01-01T04:00:10'), 'ahead': '2026-12-11T19:00:00'});
      expect(start.ahead, DateTime(2026, 12, 11, 19));
      expect(savedByWords(start, DateTime(2027, 1, 1, 9)), 'Kept for this day by Mike on Dec 11, 2026');
      expect(savedByWords(start, DateTime(2026, 12, 12, 9)), 'Kept for this day by Mike yesterday');
      expect(savedByWords(start, DateTime(2026, 12, 20, 9)), 'Kept for this day by Mike on Dec 11');
      // a save somebody pressed Save for, and any save of a hub from before prices were kept for a day
      for (final plain in [
        saved(17, '2026-12-08T09:05:00'),
        {...saved(17, '2026-12-08T09:05:00'), 'ahead': null},
      ]) {
        final save = PriceSave.fromJson(plain);
        expect((save.ahead, savedByWords(save, now())), (null, 'Saved by Mike'));
      }
    });
  });

  group('the new prices of the page', () {
    MenuCatalog menu() => MenuCatalog.fromJson(optionsCatalog());

    test('are every size and option whose price is another than the menu has, in the order of the menu', () {
      final catalog = menu();
      expect(pricesToKeep(catalog), isEmpty);
      catalog.get('option', 'rice:brown')!['price'] = '1.50';
      catalog.get('variant', 'GTC:quart')!['base_price'] = '27.45';
      catalog.get('variant', 'WINGS:6pc')!['base_price'] = '10.95';
      catalog.get('variant', 'GTC:pint')!['cost'] = '2.00'; // (a cost typed is no new price)
      expect(
        [for (final price in pricesToKeep(catalog)) price.toJson().values.join(' ')],
        ['size WINGS:6pc 10.95', 'size GTC:quart 27.45', 'option rice:brown 1.50'],
      );
      // a price typed back to what the menu has is no new price
      catalog.get('variant', 'WINGS:6pc')!['base_price'] = '9.95';
      expect([for (final price in pricesToKeep(catalog)) price.id], ['GTC:quart', 'rice:brown']);
    });

    test('a dish whose price is typed when it is rung, and an option that takes money off, have none', () {
      final catalog = menu();
      catalog.get('variant', 'LOBSTER:regular')!['base_price'] = '45.00';
      catalog.get('option', 'rice:none')!['price'] = '-2.00';
      expect(pricesToKeep(catalog), isEmpty);
    });

    test('once kept, their boxes hold the menu\'s prices again and nothing else typed is touched', () {
      final catalog = menu();
      catalog.get('variant', 'GTC:quart')!['base_price'] = '27.45';
      catalog.get('option', 'rice:brown')!['price'] = '1.50';
      catalog.get('variant', 'GTC:pint')!['cost'] = '2.00';
      final kept = pricesToKeep(catalog);
      // (typed after the prices were read for the screen: not one of those that were kept)
      catalog.get('variant', 'WINGS:6pc')!['base_price'] = '10.95';
      pricesPutBack(catalog, kept);
      expect(catalog.get('variant', 'GTC:quart')!['base_price'], '24.95');
      expect(catalog.get('option', 'rice:brown')!['price'], '1.00');
      expect(catalog.get('variant', 'GTC:pint')!['cost'], '2.00');
      expect([for (final price in pricesToKeep(catalog)) price.id], ['WINGS:6pc']);
      // and one that is gone from the menu meanwhile is passed over
      pricesPutBack(catalog, const [PriceToKeep.size('NOPE:regular', '1.00'), PriceToKeep.option('no:such', '1.00')]);
    });
  });

  group('the screen', () {
    testWidgets('lists the sets the soonest first, the soonest open to its prices', (tester) async {
      await pumpAhead(tester, waiting: [nextWeek(), newYear()]);
      expect(find.widgetWithText(AppBar, 'Start on a day'), findsOneWidget);
      expect(said(tester, 'prices-ahead-note'), pricesAheadNote);
      expect(said(tester, 'prices-ahead-set-when:5'), 'Starts Friday, December 18');
      expect(said(tester, 'prices-ahead-set-says:5'), 'Kept yesterday by Holly · 1 price goes up');
      expect(said(tester, 'prices-ahead-set-when:3'), 'Starts Friday, January 1, 2027');
      expect(said(tester, 'prices-ahead-set-says:3'), 'Kept today by Mike · 3 prices go up, 1 goes down');
      expect(
        tester.getTopLeft(key('prices-ahead-set:5')).dy,
        lessThan(tester.getTopLeft(key('prices-ahead-set:3')).dy),
      );
      // the soonest is open: its buttons and its price, what the menu has now and what it has from the day
      expect(key('prices-ahead-print:5'), findsOneWidget);
      expect(key('prices-ahead-back:5'), findsOneWidget);
      expect(key('prices-ahead-print:3'), findsNothing);
      expect(rows(tester), [('Tsingtao', r'$6.50 to $7.00')]);
      expect(find.text('DRINKS'), findsOneWidget);
      expect(counts, [2]);
    });

    testWidgets('a tap opens a set and another closes it, and the set tapped stays where it is', (tester) async {
      await pumpAhead(tester, waiting: [nextWeek(), newYear()]);
      await tester.tap(key('prices-ahead-set-row:5'));
      await tester.pumpAndSettle();
      expect(rows(tester), isEmpty);
      final before = tester.getTopLeft(key('prices-ahead-set-row:3'));
      await tester.tap(key('prices-ahead-set-row:3'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(key('prices-ahead-set-row:3')), before);
      expect(rows(tester), [
        ('Egg Roll (2)', r'$4.95 to $5.25'),
        ('Chicken Wings, 6 pieces', r'$9.95 to $10.95'),
        ('Wonton Soup, Pint', r'$4.50 to $4.25'),
        ('Extra shrimp', r'$3.00 to $3.50'),
      ]);
      expect(find.text('APPETIZERS'), findsOneWidget);
      expect(find.text('OPTIONS: ADD ONS'), findsOneWidget);
    });

    testWidgets('with nothing waiting it says so, under the box of the new prices', (tester) async {
      await pumpAhead(tester);
      expect(said(tester, 'prices-ahead-none'), 'No prices wait for a day.');
      expect(
        tester.getTopLeft(key('prices-ahead-none')).dy,
        greaterThan(tester.getBottomLeft(key('prices-ahead-box')).dy),
      );
      expect(counts, [0]);
    });

    testWidgets('with no new price in the boxes there is nothing to keep, and it says how to get there', (
      tester,
    ) async {
      await pumpAhead(tester, waiting: [newYear()]);
      expect(said(tester, 'prices-ahead-fresh'), 'No box holds a new price');
      expect(said(tester, 'prices-ahead-fresh-how'), pricesAheadNoneFreshHow);
      expect(enabled(tester, 'prices-ahead-day'), isFalse);
      expect(enabled(tester, 'prices-ahead-keep'), isFalse);
    });

    testWidgets('a set of which the menu has every price already says so', (tester) async {
      await pumpAhead(tester, waiting: [waits(8, '2026-12-20')]);
      expect(
        said(tester, 'prices-ahead-set-says:8'),
        'Kept today by Mike · No price changes: the menu has these prices already',
      );
      expect(key('prices-ahead-back:8'), findsOneWidget);
    });

    testWidgets('a hub older than prices kept for a day is said to need an update', (tester) async {
      await pumpAhead(tester, waiting: null, fresh: typed);
      expect(key('prices-ahead-old'), findsOneWidget);
      expect(find.text(pricesAheadOldHub), findsOneWidget);
      expect(key('prices-ahead-keep'), findsNothing);
      expect(counts, isEmpty);
    });

    testWidgets('a hub that does not answer is asked again with Try again', (tester) async {
      final t = await pumpAhead(tester, waiting: [newYear()], hub: (hub) => hub.pricesAheadDown = true);
      expect(key('prices-ahead-stopped'), findsOneWidget);
      expect(find.text('The prices that wait could not be read. The hub is not answering.'), findsOneWidget);
      t.hub.pricesAheadDown = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(key('prices-ahead-stopped'), findsNothing);
      expect(said(tester, 'prices-ahead-set-when:3'), 'Starts Friday, January 1, 2027');
      expect(key('prices-ahead-print:3'), findsOneWidget, reason: 'the soonest is open the first time the list is up');
    });

    testWidgets('a session whose hour is over is sent back to the editor', (tester) async {
      await pumpAhead(tester, waiting: [newYear()], hub: (hub) => hub.expiredTokens.add('tok-admin'));
      expect(find.text(pricesAheadHourOver), findsOneWidget);
      expect(key('prices-ahead-set:3'), findsNothing);
    });

    testWidgets('while the hub has not answered, the screen waits and says nothing of what waits', (tester) async {
      final held = Completer<void>();
      final t = await pumpAhead(tester, waiting: [newYear()], hub: (hub) => hub.pricesAheadHeld = held, settle: false);
      await tester.pump();
      expect(key('prices-ahead-list'), findsNothing);
      expect(key('prices-ahead-none'), findsNothing, reason: 'not "nothing waits" before the hub said so');
      expect(tester.widget<IconButton>(key('prices-ahead-refresh')).onPressed, isNull, reason: 'it is being read');
      t.hub.pricesAheadHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(key('prices-ahead-set:3'), findsOneWidget);
      expect(tester.widget<IconButton>(key('prices-ahead-refresh')).onPressed, isNotNull);
    });

    testWidgets('read again, the list stays up while the hub is asked, and the button waits', (tester) async {
      final t = await pumpAhead(tester, waiting: [newYear()]);
      final before = tester.getRect(key('prices-ahead-set:3'));
      final held = Completer<void>();
      t.hub
        ..pricesAheadHeld = held
        ..pricesAhead = [nextWeek(), newYear()];
      await tester.tap(key('prices-ahead-refresh'));
      await tester.pump();
      expect(tester.widget<IconButton>(key('prices-ahead-refresh')).onPressed, isNull);
      expect(tester.getRect(key('prices-ahead-set:3')), before, reason: 'the list is up as it was');
      expect(key('prices-ahead-set:5'), findsNothing);
      t.hub.pricesAheadHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(key('prices-ahead-set:5'), findsOneWidget);
      expect(tester.widget<IconButton>(key('prices-ahead-refresh')).onPressed, isNotNull);
      expect(t.hub.pricesAheadAsks, 2);
    });
  });

  group('Keep for that day', () {
    testWidgets('says how many new prices stand in the boxes, and waits for a day to be picked', (tester) async {
      final t = await pumpAhead(tester, fresh: typed);
      expect(said(tester, 'prices-ahead-fresh'), 'New price for 2 sizes and 1 option');
      expect(said(tester, 'prices-ahead-fresh-how'), pricesAheadFreshHow);
      expect(enabled(tester, 'prices-ahead-day'), isTrue);
      expect(enabled(tester, 'prices-ahead-keep'), isFalse, reason: 'no day is picked yet');
      expect(find.descendant(of: key('prices-ahead-day'), matching: find.text('Pick the day')), findsOneWidget);
      expect(t.hub.pricesKept, isEmpty);
    });

    testWidgets('the calendar offers tomorrow at the earliest, and a day picked stands on its button', (tester) async {
      await pumpAhead(tester, fresh: typed);
      await tester.tap(key('prices-ahead-day'));
      await tester.pumpAndSettle();
      expect(find.text('New prices start on'), findsOneWidget);
      final picker = tester.widget<DatePickerDialog>(find.byType(DatePickerDialog));
      expect((picker.firstDate, picker.initialDate), (DateTime(2026, 12, 12), DateTime(2026, 12, 12)));
      expect(picker.lastDate, DateTime(2027, 12, 11));
      // a way out of the calendar picks nothing
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(enabled(tester, 'prices-ahead-keep'), isFalse);

      await pickDay(tester, 15);
      expect(find.descendant(of: key('prices-ahead-day'), matching: find.text('Tue, Dec 15')), findsOneWidget);
      expect(enabled(tester, 'prices-ahead-keep'), isTrue);
      // asked again, the calendar opens on the day that was picked
      await tester.tap(key('prices-ahead-day'));
      await tester.pumpAndSettle();
      expect(tester.widget<DatePickerDialog>(find.byType(DatePickerDialog)).initialDate, DateTime(2026, 12, 15));
    });

    testWidgets('keeps the prices of the boxes for the day, lists the set and tells the page', (tester) async {
      final t = await pumpAhead(tester, waiting: [newYear()], fresh: typed);
      await pickDay(tester, 15);
      final title = tester.getRect(key('prices-ahead-waiting')), box = tester.getRect(key('prices-ahead-box'));
      final dayButton = tester.getRect(key('prices-ahead-day')), keep = tester.getRect(key('prices-ahead-keep'));
      await pressKeep(tester);
      expect(t.hub.pricesKept, [
        {
          'day': '2026-12-15',
          'prices': [
            {'kind': 'size', 'id': 'GTC:quart', 'price': '27.45'},
            {'kind': 'size', 'id': 'WINGS:6pc', 'price': '10.95'},
            {'kind': 'option', 'id': 'rice:brown', 'price': '1.50'},
          ],
          'revision': 7,
        },
      ]);
      expect(t.hub.pricesKeptAuths, ['Bearer tok-admin']);
      expect(keptTimes, 1);
      expect(counts, [1, 2]);
      expect(
        find.text('3 new prices wait for Tuesday, December 15. Until then everything rings as it does now.'),
        findsOneWidget,
      );
      // the set is in the list, before the one of the new year, and open: it is what was just done
      expect(said(tester, 'prices-ahead-set-when:101'), 'Starts Tuesday, December 15');
      expect(key('prices-ahead-back:101'), findsOneWidget);
      expect(
        tester.getTopLeft(key('prices-ahead-set:101')).dy,
        lessThan(tester.getTopLeft(key('prices-ahead-set:3')).dy),
      );
      // nothing is left to keep, and nothing over the list moved for it
      expect(said(tester, 'prices-ahead-fresh'), 'No box holds a new price');
      expect(said(tester, 'prices-ahead-fresh-how'), pricesAheadNoneFreshHow);
      expect(enabled(tester, 'prices-ahead-day'), isFalse);
      expect(enabled(tester, 'prices-ahead-keep'), isFalse);
      expect(find.descendant(of: key('prices-ahead-day'), matching: find.text('Pick the day')), findsOneWidget);
      expect(tester.getRect(key('prices-ahead-waiting')), title);
      expect(tester.getRect(key('prices-ahead-box')), box);
      expect(tester.getRect(key('prices-ahead-day')), dayButton);
      expect(tester.getRect(key('prices-ahead-keep')), keep);
      // pressed again, nothing more is sent
      await tester.tap(key('prices-ahead-keep'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(t.hub.pricesKept, hasLength(1));
    });

    testWidgets('once they are kept the box is as tall as it was, whatever lines its words then take', (tester) async {
      // (on a narrow screen "New price for 2 sizes and 1 option" takes a line more than "No box holds a new
      // price": the box has the room of both from the start)
      for (final (size, scale) in const [(Size(320, 700), 1.0), (Size(360, 740), 1.3), (Size(390, 844), 1.6)]) {
        await pumpAhead(tester, waiting: [newYear()], fresh: typed, size: size, scale: scale);
        await pickDay(tester, 15);
        final box = tester.getSize(key('prices-ahead-box'));
        await pressKeep(tester);
        expect(said(tester, 'prices-ahead-fresh'), 'No box holds a new price');
        expect(tester.getSize(key('prices-ahead-box')), box, reason: '$size at $scale');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a day of another month and year is sent as that day', (tester) async {
      final t = await pumpAhead(tester, fresh: const [PriceToKeep.size('GTC:quart', '27.45')]);
      await tester.tap(key('prices-ahead-day'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: key('prices-ahead-day'), matching: find.text('Fri, Jan 1, 2027')), findsOneWidget);
      await pressKeep(tester);
      expect(t.hub.pricesKept.single['day'], '2027-01-01');
      expect(
        find.text('1 new price waits for Friday, January 1, 2027. Until then everything rings as it does now.'),
        findsOneWidget,
      );
    });

    testWidgets('picking the day moves nothing: its button has the room of the longest day', (tester) async {
      for (final size in const [Size(800, 1000), Size(360, 740)]) {
        await pumpAhead(tester, waiting: [newYear()], fresh: typed, size: size);
        await tester.ensureVisible(key('prices-ahead-day'));
        await tester.pumpAndSettle();
        final dayButton = tester.getRect(key('prices-ahead-day')), keep = tester.getRect(key('prices-ahead-keep'));
        final title = tester.getRect(key('prices-ahead-waiting'));
        await pickDay(tester, 30);
        expect(find.descendant(of: key('prices-ahead-day'), matching: find.text('Wed, Dec 30')), findsOneWidget);
        expect(tester.getRect(key('prices-ahead-day')), dayButton, reason: '$size');
        expect(tester.getRect(key('prices-ahead-keep')), keep, reason: '$size');
        expect(tester.getRect(key('prices-ahead-waiting')), title, reason: '$size');
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('what the hub refuses is said in its own words, and nothing is put back on the page', (tester) async {
      const words =
          'Chicken Wings, 6 pieces already has a new price that waits for January 1. Take those prices back '
          'first, then keep these.';
      final t = await pumpAhead(
        tester,
        waiting: [newYear()],
        fresh: typed,
        hub: (hub) => hub.refusePricesKept = (409, {'error': 'already_waits', 'message': words}),
      );
      await pickDay(tester, 15);
      await pressKeep(tester);
      expect(key('prices-ahead-refused'), findsOneWidget);
      expect(find.text('Not kept'), findsOneWidget);
      expect(said(tester, 'prices-ahead-refused-words'), words);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(keptTimes, 0);
      expect(counts, [1]);
      // the prices and the day stand as they were: taken back below, they can be kept at once
      expect(said(tester, 'prices-ahead-fresh'), 'New price for 2 sizes and 1 option');
      expect(find.descendant(of: key('prices-ahead-day'), matching: find.text('Tue, Dec 15')), findsOneWidget);
      t.hub.refusePricesKept = null;
      await pressKeep(tester);
      expect(t.hub.pricesKept.single['day'], '2026-12-15');
      expect(keptTimes, 1);
    });

    testWidgets('a price that is none and a day that is over are said as the hub says them', (tester) async {
      for (final (status, word, words) in const [
        (422, 'bad_price', "General Tso's Chicken, Quart: 'abc' is not a price."),
        (422, 'bad_day', 'Pick a day after today. Prices that start today are saved with Save.'),
        (422, 'nothing_new', 'None of these is another price than the menu has now.'),
      ]) {
        await pumpAhead(
          tester,
          fresh: typed,
          hub: (hub) => hub.refusePricesKept = (status, {'error': word, 'message': words}),
        );
        await pickDay(tester, 15);
        await pressKeep(tester);
        expect(said(tester, 'prices-ahead-refused-words'), words);
        expect(keptTimes, 0);
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
      }
    });

    testWidgets('a menu saved since the editor read it is said so, with what to do', (tester) async {
      await pumpAhead(
        tester,
        fresh: typed,
        hub: (hub) => hub.refusePricesKept = (409, {'error': 'stale', 'revision': 9}),
      );
      await pickDay(tester, 15);
      await pressKeep(tester);
      expect(said(tester, 'prices-ahead-refused-words'), pricesAheadStale);
      expect(keptTimes, 0);
    });

    testWidgets('a hub that took the prices and did not answer is not asked twice blindly', (tester) async {
      final t = await pumpAhead(tester, fresh: typed, hub: (hub) => hub.pricesKeptDeaf = true);
      await pickDay(tester, 15);
      await pressKeep(tester);
      expect(said(tester, 'prices-ahead-refused-words'), pricesAheadUnsure);
      expect(t.hub.pricesKept, hasLength(1), reason: 'sent once, not again to be sure');
      expect(keptTimes, 0, reason: 'the page keeps its prices: nobody knows that they were kept');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      // the list is read again at once, and shows what the hub did keep
      expect(key('prices-ahead-set:101'), findsOneWidget);
      expect(counts.last, 1);
      expect(said(tester, 'prices-ahead-fresh'), 'New price for 2 sizes and 1 option');
    });

    testWidgets('nor is one whose answer cannot be read', (tester) async {
      final t = await pumpAhead(tester, fresh: typed);
      await pickDay(tester, 15);
      t.hub.garbled = true;
      await pressKeep(tester);
      expect(said(tester, 'prices-ahead-refused-words'), pricesAheadUnsure);
      expect(t.hub.pricesKept, hasLength(1));
      expect(keptTimes, 0);
    });

    testWidgets('a hub that does not answer keeps nothing, and says so', (tester) async {
      final t = await pumpAhead(tester, fresh: typed);
      await pickDay(tester, 15);
      t.hub.down = true;
      await pressKeep(tester);
      expect(said(tester, 'prices-ahead-refused-words'), 'The hub is not answering: nothing was kept.');
      expect(keptTimes, 0);
    });

    testWidgets('where the hour is over the PIN is asked for once, and the same prices go with the new session', (
      tester,
    ) async {
      var session = 'tok-old';
      var asked = 0;
      final t = await pumpAhead(
        tester,
        fresh: typed,
        token: () => session,
        hub: (hub) => hub.expiredTokens.add('tok-old'),
        signIn: () async {
          asked++;
          session = 'tok-admin';
          return true;
        },
        settle: false,
      );
      // (the list was asked for with the old session too: it says the hour is over until it is read again)
      await tester.pumpAndSettle();
      expect(find.text(pricesAheadHourOver), findsOneWidget);
      session = 'tok-admin';
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      session = 'tok-old';
      await pickDay(tester, 15);
      await pressKeep(tester);
      expect(asked, 1);
      expect(t.hub.pricesKeptAuths, ['Bearer tok-old', 'Bearer tok-admin']);
      expect(t.hub.pricesKept.single['day'], '2026-12-15');
      expect(keptTimes, 1);
      expect(key('prices-ahead-refused'), findsNothing);
    });

    testWidgets('where nobody signs in again the screen says the hour is over, and keeps nothing', (tester) async {
      final t = await pumpAhead(tester, fresh: typed, signIn: () async => false);
      await pickDay(tester, 15);
      t.hub.expiredTokens.add('tok-admin');
      await pressKeep(tester);
      expect(said(tester, 'prices-ahead-refused-words'), pricesAheadHourOver);
      expect(t.hub.pricesKept, isEmpty);
      expect(keptTimes, 0);
    });

    testWidgets('while the hub is asked the button waits, and nothing on the screen moves', (tester) async {
      final held = Completer<void>();
      final t = await pumpAhead(tester, waiting: [newYear()], fresh: typed);
      await pickDay(tester, 15);
      t.hub.pricesKeptHeld = held;
      final keep = tester.getRect(key('prices-ahead-keep')), title = tester.getRect(key('prices-ahead-waiting'));
      await tester.tap(key('prices-ahead-keep'));
      await tester.pump();
      expect(enabled(tester, 'prices-ahead-keep'), isFalse);
      expect(enabled(tester, 'prices-ahead-day'), isFalse);
      expect(tester.getRect(key('prices-ahead-keep')), keep);
      expect(tester.getRect(key('prices-ahead-waiting')), title);
      expect(keptTimes, 0);
      t.hub.pricesKeptHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(keptTimes, 1);
      expect(t.hub.pricesKept, hasLength(1));
    });
  });

  group('Take back', () {
    testWidgets('asks first, and left alone the set still waits', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek(), newYear()]);
      await tester.tap(key('prices-ahead-back:5'));
      await tester.pumpAndSettle();
      expect(key('prices-ahead-back-ask'), findsOneWidget);
      expect(find.text('Take these prices back?'), findsOneWidget);
      expect(
        find.text('The 1 price kept for Friday, December 18 will not start. The menu keeps the prices it has now.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Leave them'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesTakenBack, isEmpty);
      expect(key('prices-ahead-set:5'), findsOneWidget);
    });

    testWidgets('takes the set back at the hub, and it leaves the list', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek(), newYear()]);
      await tester.tap(key('prices-ahead-set-row:3'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(key('prices-ahead-back:3'));
      await tester.pump(); // (where the list had to move for it, the button is where it is drawn now)
      await tester.tap(key('prices-ahead-back:3'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'The 4 prices kept for Friday, January 1, 2027 will not start. The menu keeps the prices it has now.',
        ),
        findsOneWidget,
      );
      await tester.tap(key('prices-ahead-back-yes'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesTakenBack, [3]);
      expect(key('prices-ahead-set:3'), findsNothing);
      expect(key('prices-ahead-set:5'), findsOneWidget);
      expect(find.text('Taken back: nothing starts on Friday, January 1, 2027 from those prices.'), findsOneWidget);
      expect(counts, [2, 1]);
      expect(keptTimes, 0);
      // the last one taken back, the list says that nothing waits
      await tester.tap(key('prices-ahead-back:5'));
      await tester.pumpAndSettle();
      await tester.tap(key('prices-ahead-back-yes'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-ahead-none'), 'No prices wait for a day.');
      expect(counts, [2, 1, 0]);
    });

    testWidgets('a set that started meanwhile is said so in the hub\'s words, and the list is read again', (
      tester,
    ) async {
      final t = await pumpAhead(tester, waiting: [nextWeek(), newYear()], hub: (hub) => hub.pricesStarted.add(5));
      final asks = t.hub.pricesAheadAsks;
      await tester.tap(key('prices-ahead-back:5'));
      await tester.pumpAndSettle();
      await tester.tap(key('prices-ahead-back-yes'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Those prices started already: they are on the menu now. To change one, type it in its box and press '
          'Save.',
        ),
        findsOneWidget,
      );
      expect(t.hub.pricesAheadAsks, asks + 1);
      expect(key('prices-ahead-set:5'), findsNothing);
      expect(key('prices-ahead-set:3'), findsOneWidget);
      expect(counts.last, 1);
    });

    testWidgets('a hub that does not answer takes nothing back, and says so', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek()]);
      await tester.tap(key('prices-ahead-back:5'));
      await tester.pumpAndSettle();
      t.hub.down = true;
      await tester.tap(key('prices-ahead-back-yes'));
      await tester.pumpAndSettle();
      expect(find.text('The hub is not answering: nothing was taken back.'), findsOneWidget);
      expect(key('prices-ahead-set:5'), findsOneWidget);
      expect(enabled(tester, 'prices-ahead-back:5'), isTrue);
    });

    testWidgets('one whose answer cannot be read may have taken them back', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek()]);
      await tester.tap(key('prices-ahead-back:5'));
      await tester.pumpAndSettle();
      t.hub.garbled = true;
      await tester.tap(key('prices-ahead-back-yes'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesAhead, isEmpty);
      expect(
        find.text(
          "The hub's answer could not be read. The prices may have been taken back: look before taking them back "
          'again.',
        ),
        findsOneWidget,
      );
    });
  });

  group('Print', () {
    testWidgets('asks the hub for that set, where the bills print, and says where it is printing', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek(), newYear()]);
      await tester.tap(key('prices-ahead-print:5'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesAheadPrints, [
        {'id': 5},
      ]);
      expect(find.text('The prices are printing at Takeout'), findsOneWidget);
    });

    testWidgets('goes to the printer this screen keeps for its bills', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek()]);
      t.settings.billPrinter = 'bar';
      await tester.tap(key('prices-ahead-print:5'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesAheadPrints.single, {'id': 5, 'printer': 'bar'});
    });

    testWidgets('says what the hub says when it cannot print', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek()], hub: (hub) => hub.pricePrinter = null);
      await tester.tap(key('prices-ahead-print:5'));
      await tester.pumpAndSettle();
      expect(find.text('No printer is set up for this location.'), findsOneWidget);
      // a set that waits no longer
      t.hub
        ..pricePrinter = 'Takeout'
        ..pricesAhead = [];
      await tester.tap(key('prices-ahead-print:5'));
      await tester.pumpAndSettle();
      expect(find.text('Those prices do not wait any more.'), findsOneWidget);
      // and a hub that does not answer
      t.hub.down = true;
      await tester.tap(key('prices-ahead-print:5'));
      await tester.pumpAndSettle();
      expect(find.text('The hub is not answering: nothing was printed.'), findsOneWidget);
      // of one whose answer cannot be read nobody says that nothing printed
      t.hub
        ..down = false
        ..garbled = true;
      await tester.tap(key('prices-ahead-print:5'));
      await tester.pumpAndSettle();
      expect(
        find.text("The hub's answer could not be read. The prices may still have printed: look before printing again."),
        findsOneWidget,
      );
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
        await pumpAhead(tester, waiting: [newYear(), nextWeek()], fresh: typed, size: size, scale: scale);
        expect(tester.takeException(), isNull);
        for (final name in ['prices-ahead-box', 'prices-ahead-day', 'prices-ahead-last', 'prices-ahead-keep']) {
          final rect = tester.getRect(key(name));
          expect(rect.left, greaterThanOrEqualTo(0), reason: name);
          expect(rect.right, lessThanOrEqualTo(size.width), reason: name);
        }
        await tester.scrollUntilVisible(
          key('prices-ahead-back:3'),
          200,
          scrollable: find.descendant(of: key('prices-ahead-list'), matching: find.byType(Scrollable)).first,
        );
        await tester.pumpAndSettle();
        expect(tester.getRect(key('prices-ahead-back:3')).right, lessThanOrEqualTo(size.width));
        expect(tester.getRect(key('prices-ahead-print:3')).left, greaterThanOrEqualTo(0));
        expect(tester.takeException(), isNull);
        // on a phone the last day stands under the day and Keep under both, each the whole width of the box;
        // where there is room the two days share a row, and Keep is as wide as the two under them
        await tester.scrollUntilVisible(
          key('prices-ahead-day'),
          -200,
          scrollable: find.descendant(of: key('prices-ahead-list'), matching: find.byType(Scrollable)).first,
        );
        await tester.pumpAndSettle();
        final dayButton = tester.getRect(key('prices-ahead-day')), keep = tester.getRect(key('prices-ahead-keep'));
        final lastButton = tester.getRect(key('prices-ahead-last'));
        if (size.width < 500) {
          expect(lastButton.top, greaterThan(dayButton.bottom));
          expect(keep.top, greaterThan(lastButton.bottom));
          expect((lastButton.left, lastButton.right), (dayButton.left, dayButton.right));
          expect((keep.left, keep.right), (dayButton.left, dayButton.right));
        } else {
          expect(lastButton.center.dy, dayButton.center.dy);
          expect(lastButton.left, greaterThan(dayButton.right));
          expect(lastButton.width, dayButton.width);
          expect(keep.top, greaterThan(dayButton.bottom));
          expect((keep.left, keep.right), (dayButton.left, lastButton.right));
        }
        // and the calendar opens on it
        await tester.ensureVisible(key('prices-ahead-day'));
        await tester.tap(key('prices-ahead-day'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(DatePickerDialog), findsOneWidget);
      });
    }
  });

  group('a set kept or started at another terminal', () {
    Future<(LiveHub, Terminal)> liveList(WidgetTester tester, List<Map<String, dynamic>> waiting) async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(
        device: 't1',
        endpoints: ['http://hub:8000'],
        prefs: await SharedPreferences.getInstance(),
      );
      final hub = Hub()..pricesAhead = [...waiting];
      final live = LiveHub(hub);
      final api = PosApi(settings, client: live.client);
      final t = await terminal(tester);
      tester.view.physicalSize = const Size(800, 1000);
      counts.clear();
      api.live.start(); // as the app does when it starts
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: PricesAheadScreen(
            api: api,
            token: () => 'tok-admin',
            onWaiting: (list) => counts.add(list.waiting.length),
            now: now,
          ),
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

    Future<void> finish(WidgetTester tester, LiveHub live, Terminal t) async {
      await tester.pumpWidget(const SizedBox());
      live.close();
      t.api.dispose();
      await tester.pump();
    }

    bool marked(WidgetTester tester) => tester.widget<Badge>(key('prices-ahead-news')).isLabelVisible;

    testWidgets('is a mark on Read again: the list moves only when that is pressed', (tester) async {
      final (live, t) = await liveList(tester, [nextWeek(), newYear()]);
      expect(marked(tester), isFalse);
      final before = tester.getRect(key('prices-ahead-set:3'));
      // the day of the first came: its prices are on the menu, and it waits no longer
      t.hub.pricesAhead = [newYear()];
      live.changed(topics: ['menu']);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(marked(tester), isTrue);
      expect(key('prices-ahead-set:5'), findsOneWidget, reason: 'the list is as it was');
      expect(tester.getRect(key('prices-ahead-set:3')), before);
      expect(tester.widget<IconButton>(key('prices-ahead-refresh')).tooltip, 'The list changed since: read again');
      await tester.tap(key('prices-ahead-refresh'));
      await tester.pumpAndSettle();
      expect(marked(tester), isFalse);
      expect(key('prices-ahead-set:5'), findsNothing);
      expect(counts.last, 1);
      await finish(tester, live, t);
    });

    testWidgets('a price saved by hand elsewhere, of something that waits, is news too', (tester) async {
      final (live, t) = await liveList(tester, [nextWeek()]);
      expect(rows(tester), contains(('Tsingtao', r'$6.50 to $7.00')));
      // the Tsingtao was saved at $6.75 at another terminal: the same set waits, and its line says another price
      t.hub.pricesAhead = [
        waits(
          5,
          '2026-12-18',
          by: 'Holly',
          at: '2026-12-10T21:40:00',
          sizes: [size('Drinks', 'Tsingtao', null, '6.75', '7.00')],
        ),
      ];
      live.changed(topics: ['menu']);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(marked(tester), isTrue);
      expect(rows(tester), contains(('Tsingtao', r'$6.50 to $7.00')), reason: 'the list is as it was');
      await tester.tap(key('prices-ahead-refresh'));
      await tester.pumpAndSettle();
      expect(marked(tester), isFalse);
      expect(rows(tester), contains(('Tsingtao', r'$6.75 to $7.00')));
      await finish(tester, live, t);
    });

    testWidgets('a change of the menu that changed nothing that waits marks nothing', (tester) async {
      final (live, t) = await liveList(tester, [nextWeek()]);
      live.changed(topics: ['menu']);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(marked(tester), isFalse);
      // and a hub that stops answering behind the list says nothing until it is asked
      t.hub.pricesAheadDown = true;
      live.changed(topics: ['menu']);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(key('prices-ahead-set:5'), findsOneWidget);
      expect(key('prices-ahead-stopped'), findsNothing);
      await finish(tester, live, t);
    });
  });

  group('from the page of every price', () {
    testWidgets('the button stands between the raise and the list of what changed', (tester) async {
      await pumpEditor(tester);
      final raise = tester.getRect(key('prices-raise')), ahead = tester.getRect(key('prices-ahead'));
      final changed = tester.getRect(key('prices-changed'));
      expect(find.descendant(of: key('prices-ahead'), matching: find.text('Start on a day')), findsOneWidget);
      expect((ahead.center.dy, changed.center.dy), (raise.center.dy, raise.center.dy));
      expect(ahead.left, greaterThan(raise.right));
      expect(changed.left, greaterThan(ahead.right));
      expect(tester.widget<Badge>(key('prices-ahead-mark')).isLabelVisible, isFalse);
    });

    testWidgets('on a phone the three buttons stand one under the other', (tester) async {
      await pumpEditor(tester, size: const Size(360, 740));
      expect(tester.takeException(), isNull);
      final raise = tester.getRect(key('prices-raise')), ahead = tester.getRect(key('prices-ahead'));
      final changed = tester.getRect(key('prices-changed'));
      expect(ahead.top, greaterThanOrEqualTo(raise.bottom));
      expect(changed.top, greaterThanOrEqualTo(ahead.bottom));
      expect((ahead.left, changed.left), (raise.left, raise.left));
      expect(ahead.right, lessThanOrEqualTo(360));
    });

    testWidgets('while sets wait the button is marked with how many, and the mark moves nothing', (tester) async {
      final plain = await pumpEditor(tester);
      final without = [
        for (final name in ['prices-raise', 'prices-ahead', 'prices-changed']) tester.getRect(key(name)),
      ];
      expect(plain.hub.pricesAheadAsks, 1);
      await tester.pumpWidget(const SizedBox());

      await pumpEditor(tester, waiting: [nextWeek(), newYear()]);
      final mark = tester.widget<Badge>(key('prices-ahead-mark'));
      expect(mark.isLabelVisible, isTrue);
      expect((mark.label! as Text).data, '2');
      expect([
        for (final name in ['prices-raise', 'prices-ahead', 'prices-changed']) tester.getRect(key(name)),
      ], without);
    });

    testWidgets('a hub older than prices kept for a day has the button and no mark, and the screen says why', (
      tester,
    ) async {
      await pumpEditor(tester, waiting: null);
      expect(tester.widget<Badge>(key('prices-ahead-mark')).isLabelVisible, isFalse);
      await tester.tap(key('prices-ahead'));
      await tester.pumpAndSettle();
      expect(find.text(pricesAheadOldHub), findsOneWidget);
    });

    testWidgets('prices typed are kept for a day, and their boxes hold the menu\'s prices again', (tester) async {
      final t = await pumpEditor(tester);
      await page.open(tester, 'mains');
      await page.type(tester, 'GTC:quart', '27.45');
      await page.bring(tester, 'prices-group:rice');
      await tester.tap(key('prices-group:rice'));
      await tester.pumpAndSettle();
      await page.bring(tester, 'prices-option/rice:brown');
      await tester.enterText(key('prices-option/rice:brown'), '1.50');
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-count'), startsWith('New price for 1 of '));
      expect(said(tester, 'prices-count'), contains('and 1 option'));
      expect(find.text('Save 2'), findsOneWidget);

      final first = firstStartDay(DateTime.now());
      await page.bring(tester, 'prices-ahead');
      await tester.tap(key('prices-ahead'));
      await tester.pumpAndSettle();
      expect(find.byType(PricesAheadScreen), findsOneWidget);
      expect(said(tester, 'prices-ahead-fresh'), 'New price for 1 size and 1 option');
      // the calendar opens on the first day there is: tomorrow
      await tester.tap(key('prices-ahead-day'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await pressKeep(tester);
      expect(t.hub.pricesKept, [
        {
          'day': dayText(first),
          'prices': [
            {'kind': 'size', 'id': 'GTC:quart', 'price': '27.45'},
            {'kind': 'option', 'id': 'rice:brown', 'price': '1.50'},
          ],
          'revision': 7,
        },
      ]);
      expect(t.hub.pricesKeptAuths, ['Bearer tok-admin']);
      expect(key('prices-ahead-set:101'), findsOneWidget);

      // back on the page: the boxes hold what the menu has, nothing waits for Save, and the button is marked
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(PricesAheadScreen), findsNothing);
      expect(said(tester, 'prices-count'), startsWith('New price for 0 of '));
      expect(said(tester, 'prices-count'), isNot(contains('option')));
      expect(find.text('Saved'), findsOneWidget);
      expect(t.hub.menuSaves, isEmpty, reason: 'nothing was saved for today');
      final mark = tester.widget<Badge>(key('prices-ahead-mark'));
      expect((mark.isLabelVisible, (mark.label! as Text).data), (true, '1'));
      await page.bring(tester, 'prices/GTC:quart');
      expect(page.boxOf(tester, 'GTC:quart'), '24.95');
      await page.bring(tester, 'prices-option/rice:brown');
      expect(tester.widget<TextField>(key('prices-option/rice:brown')).controller!.text, '1.00');
      // opened again, there is nothing new to keep and the set waits
      await page.bring(tester, 'prices-ahead');
      await tester.tap(key('prices-ahead'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-ahead-fresh'), 'No box holds a new price');
      expect(key('prices-ahead-set:101'), findsOneWidget);
    });

    testWidgets('prices the hub refused stay in their boxes, to be saved or kept another way', (tester) async {
      final t = await pumpEditor(tester);
      t.hub.refusePricesKept = (422, {'error': 'bad_day', 'message': 'Pick a day within a year from now.'});
      await page.open(tester, 'mains');
      await page.type(tester, 'GTC:quart', '27.45');
      await page.bring(tester, 'prices-ahead');
      await tester.tap(key('prices-ahead'));
      await tester.pumpAndSettle();
      await tester.tap(key('prices-ahead-day'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await pressKeep(tester);
      expect(said(tester, 'prices-ahead-refused-words'), 'Pick a day within a year from now.');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await page.bring(tester, 'prices/GTC:quart');
      expect(page.boxOf(tester, 'GTC:quart'), '27.45');
      expect(find.text('Save 1'), findsOneWidget);
      expect(tester.widget<Badge>(key('prices-ahead-mark')).isLabelVisible, isFalse);
    });

    testWidgets('a menu read again asks how many wait again: a set that started is off the mark', (tester) async {
      final t = await pumpEditor(tester, waiting: [nextWeek()]);
      expect(tester.widget<Badge>(key('prices-ahead-mark')).isLabelVisible, isTrue);
      expect(t.hub.pricesAheadAsks, 1);
      // its day came: the hub put its prices on the menu, and nothing waits
      t.hub.pricesAhead = [];
      await tester.tap(find.byTooltip('Reload'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesAheadAsks, 2);
      expect(tester.widget<Badge>(key('prices-ahead-mark')).isLabelVisible, isFalse);
    });

    testWidgets('a raise kept for a day stands in the boxes no longer: there is none to take back', (tester) async {
      final t = await pumpEditor(tester);
      await raise(tester, '10');
      expect(said(tester, 'prices-count'), isNot(startsWith('New price for 0 of ')));
      await openRaise(tester);
      expect(key('raise-back'), findsOneWidget);
      await tester.tap(key('raise-cancel'));
      await tester.pumpAndSettle();

      await page.bring(tester, 'prices-ahead');
      await tester.tap(key('prices-ahead'));
      await tester.pumpAndSettle();
      await tester.tap(key('prices-ahead-day'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await pressKeep(tester);
      expect(t.hub.pricesKept, hasLength(1));
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-count'), startsWith('New price for 0 of '));
      await openRaise(tester);
      expect(key('raise-back'), findsNothing);
    });

    testWidgets('a set taken back on the screen takes the mark off the button', (tester) async {
      await pumpEditor(tester, waiting: [nextWeek()]);
      expect(tester.widget<Badge>(key('prices-ahead-mark')).isLabelVisible, isTrue);
      await tester.tap(key('prices-ahead'));
      await tester.pumpAndSettle();
      await tester.tap(key('prices-ahead-back:5'));
      await tester.pumpAndSettle();
      await tester.tap(key('prices-ahead-back-yes'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(tester.widget<Badge>(key('prices-ahead-mark')).isLabelVisible, isFalse);
    });
  });

  group('the prices that changed', () {
    testWidgets('say of a save that was the start of prices kept for a day who kept them and when', (tester) async {
      final t = await terminal(tester);
      t.hub.priceChanges = [
        {
          ...saved(21, '2026-12-08T04:00:10', sizes: [size('Drinks', 'Tsingtao', null, '6.50', '7.00')]),
          'ahead': '2026-12-01T19:00:00',
        },
        saved(17, '2026-12-07T09:05:00', by: 'Holly', sizes: [size('Soup', 'Wonton Soup', 'Pint', '4.50', '4.25')]),
      ];
      tester.view.physicalSize = const Size(800, 1000);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: PriceChangesScreen(api: t.api, token: 'tok-admin', now: () => DateTime(2026, 12, 8, 14)),
        ),
      );
      await tester.pumpAndSettle();
      expect(said(tester, 'price-save-when:21'), 'Today at 4:00 AM');
      expect(said(tester, 'price-save-says:21'), 'Kept for this day by Mike on Dec 1 · 1 price went up');
      expect(said(tester, 'price-save-says:17'), 'Saved by Holly · 1 price went down');
    });
  });
}
