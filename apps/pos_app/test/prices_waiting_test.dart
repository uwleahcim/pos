import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/prices_ahead.dart';
import 'package:pos_app/screens/menu_editor.dart';
import 'package:pos_app/screens/prices_ahead_screen.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'option_cost_test.dart' show optionsCatalog;
import 'price_changes_test.dart' show option, size;
import 'prices_ahead_change_test.dart' show change;
import 'prices_ahead_test.dart' as kept show newYear;
import 'prices_ahead_test.dart' show key, pressKeep, said, theme, waits;
import 'prices_page_test.dart' as page;

/// What waits, beside each box (docs/prices-ahead.md): on the page of every price, a price that waits for its
/// day says so in a line beside the box of what it is the price of, with the amount and the day, and a
/// heading says how many of its prices wait. The hub lists what waits (`GET /admin/menu/prices-ahead`,
/// `backend/tests/menu/test_prices_ahead_api.py`); these tests are about the app: what it reads of that
/// list for a box, what the page says and where, that the editor reads the list with the menu so no line
/// comes to a row that is on the screen, that the page says what was done on "Start on a day" once it is
/// back in front, and that nothing moves by itself or while a price is typed.

/// The raise kept for the first day of 2099, as a hub that names each price lists it: two of the three
/// sizes of Appetizers, a quart of the Chef's Specials, and what the shrimp adds. No clock a test runs by is
/// in that year, so the day is said with its year whenever this runs.
Map<String, dynamic> newYear() => waits(
  3,
  '2099-01-01',
  sizes: [
    {'id': 'EGGROLL:regular', ...size('Appetizers', 'Egg Roll (2)', null, '4.95', '5.25')},
    {'id': 'WINGS:6pc', ...size('Appetizers', 'Chicken Wings', '6 pieces', '9.95', '10.95')},
    {'id': 'GTC:quart', ...size("Chef's Specials", "General Tso's Chicken", 'Quart', '24.95', '27.45')},
  ],
  options: [
    {'id': 'addons:shrimp', ...option('Add-ons', 'Add shrimp', '3.00', '3.50')},
  ],
);

/// One price the host kept for the spring of that year.
Map<String, dynamic> spring() => waits(
  5,
  '2099-04-01',
  by: 'Holly',
  at: '2026-12-10T21:40:00',
  sizes: [
    {'id': 'TSINGTAO:bottle', ...size('Drinks', 'Tsingtao', 'Bottle', '6.50', '7.00')},
  ],
);

const wingsWaits = r'$10.95 waits for Thu, Jan 1, 2099';

/// The menu editor on a hub that lists [waiting] (null: a hub older than prices kept for a day), on a
/// screen of [size] with type [scale] times as large, with the page of every price opened unless [open]
/// says not to.
Future<Terminal> pumpPage(
  WidgetTester tester, {
  List<Map<String, dynamic>>? waiting = const [],
  Size size = const Size(1400, 1000),
  double scale = 1,
  void Function(Hub hub)? hub,
  bool open = true,
  bool settle = true,
}) async {
  final t = await terminal(tester);
  t.hub
    ..adminMenu = optionsCatalog()
    ..pricesAhead = waiting == null ? null : [...waiting];
  hub?.call(t.hub);
  tester.view.physicalSize = size;
  await tester.pumpWidget(editor(t.api, t.settings, scale: scale));
  if (!settle) return t;
  await tester.pumpAndSettle();
  if (open) await openPrices(tester);
  return t;
}

Widget editor(PosApi api, Settings settings, {double scale = 1}) => MaterialApp(
  theme: theme,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: MenuEditorScreen(api: api, settings: settings, token: 'tok-admin'),
);

Future<void> openPrices(WidgetTester tester) async {
  await tester.ensureVisible(key('prices-tile'));
  await tester.tap(key('prices-tile'));
  await tester.pumpAndSettle();
}

/// Opens an option group of the page, or closes one that is open.
Future<void> openGroup(WidgetTester tester, String group) async {
  await page.bring(tester, 'prices-group:$group');
  await tester.tap(key('prices-group:$group'));
  await tester.pumpAndSettle();
}

/// Opens "Start on a day" from the page, and comes back from it.
Future<void> openAhead(WidgetTester tester) async {
  await page.bring(tester, 'prices-ahead');
  await tester.tap(key('prices-ahead'));
  await tester.pumpAndSettle();
  expect(find.byType(PricesAheadScreen), findsOneWidget);
}

Future<void> back(WidgetTester tester) async {
  await tester.pageBack();
  await tester.pumpAndSettle();
  expect(find.byType(PricesAheadScreen), findsNothing);
}

/// What the line beside the box of a size says of the price that waits for it; null where the row has no
/// such line. The row is brought on to the screen first.
Future<String?> waitsOf(WidgetTester tester, String size) async {
  await page.bring(tester, 'prices/$size');
  return key('prices-waits/$size').evaluate().isEmpty ? null : said(tester, 'prices-waits/$size');
}

/// What the heading of a category says under its count of the prices that wait under it; null where it has
/// no such line. And the same of an option group's.
String? under(WidgetTester tester, String category) =>
    key('prices-category-under:$category').evaluate().isEmpty ? null : said(tester, 'prices-category-under:$category');
String? underGroup(WidgetTester tester, String group) =>
    key('prices-group-under:$group').evaluate().isEmpty ? null : said(tester, 'prices-group-under:$group');

/// Every line on the screen that says a price waits, whatever it is the line of.
Finder get anyWaits => find.byWidgetPredicate(
  (widget) => switch (widget.key) {
    ValueKey<String>(:final value) => value.startsWith('prices-waits/') || value.startsWith('prices-option-waits/'),
    _ => false,
  },
);

/// Every line of a heading that says how many wait under it.
Finder get anyUnder => find.byWidgetPredicate(
  (widget) => switch (widget.key) {
    ValueKey<String>(:final value) =>
      value.startsWith('prices-category-under:') || value.startsWith('prices-group-under:'),
    _ => false,
  },
);

/// That every word of [name] is on the screen: no line of it is cut off.
void whole(WidgetTester tester, String name) {
  final words = tester.renderObject<RenderParagraph>(key(name));
  expect(words.didExceedMaxLines, isFalse, reason: name);
  expect(words.getMaxIntrinsicHeight(words.size.width), lessThanOrEqualTo(words.size.height), reason: name);
}

void main() {
  group('what waits for a box, read of the hub\'s list', () {
    final list = PricesAhead.fromJson({
      'waiting': [newYear(), spring()],
    });

    test('each size and each option the hub named has its amount and the day of its set', () {
      final by = waitingByName(list);
      expect(
        {for (final MapEntry(key: id, value: waits) in by.sizes.entries) id: (waits.price, waits.day)},
        {
          'EGGROLL:regular': ('5.25', DateTime(2099)),
          'WINGS:6pc': ('10.95', DateTime(2099)),
          'GTC:quart': ('27.45', DateTime(2099)),
          'TSINGTAO:bottle': ('7.00', DateTime(2099, 4)),
        },
      );
      expect(
        {for (final MapEntry(key: id, value: waits) in by.options.entries) id: (waits.price, waits.day)},
        {'addons:shrimp': ('3.50', DateTime(2099))},
      );
    });

    test('a size and an option called alike are not taken for each other', () {
      final by = waitingByName(
        PricesAhead.fromJson({
          'waiting': [
            waits(
              7,
              '2099-01-01',
              sizes: [
                {'id': 'rice:brown', ...size('Rice dishes', 'Brown', null, '9.95', '10.95')},
              ],
              options: [
                {'id': 'rice:white', ...option('Rice', 'White rice', '0.00', '0.50')},
              ],
            ),
          ],
        }),
      );
      expect(by.sizes.keys, ['rice:brown']);
      expect(by.options.keys, ['rice:white']);
    });

    test('a price the hub did not name is nobody\'s, and no list has none', () {
      // (a hub from before a set could be changed names no price)
      final unnamed = waitingByName(
        PricesAhead.fromJson({
          'waiting': [kept.newYear()],
        }),
      );
      expect((unnamed.sizes.length, unnamed.options.length), (0, 0));
      final none = waitingByName(null);
      expect((none.sizes.length, none.options.length), (0, 0));
      final nothing = waitingByName(const PricesAhead());
      expect((nothing.sizes.length, nothing.options.length), (0, 0));
    });

    test('where a list names a price twice, the first is said: the soonest', () {
      final twice = waitingByName(
        PricesAhead.fromJson({
          'waiting': [
            spring(),
            waits(
              9,
              '2099-06-01',
              sizes: [
                {'id': 'TSINGTAO:bottle', ...size('Drinks', 'Tsingtao', 'Bottle', '6.50', '7.50')},
              ],
              options: [
                {'id': 'addons:shrimp', ...option('Add-ons', 'Add shrimp', '3.00', '3.25')},
              ],
            ),
            newYear(),
          ],
        }),
      );
      expect((twice.sizes['TSINGTAO:bottle']!.price, twice.sizes['TSINGTAO:bottle']!.day), ('7.00', DateTime(2099, 4)));
      expect((twice.options['addons:shrimp']!.price, twice.options['addons:shrimp']!.day), ('3.25', DateTime(2099, 6)));
    });

    test('the line says the amount and the day, with the year of a day of another year', () {
      final friday = DateTime(2026, 12, 11, 19);
      expect(waitsWords(WaitingFor('10.95', DateTime(2027)), friday), r'$10.95 waits for Fri, Jan 1, 2027');
      expect(waitsWords(WaitingFor('7', DateTime(2026, 12, 18)), friday), r'$7.00 waits for Fri, Dec 18');
      expect(waitsWords(WaitingFor('1250.5', DateTime(2026, 12, 14)), friday), r'$1,250.50 waits for Mon, Dec 14');
      // (a day the hub wrote in a way that reads as none)
      expect(waitsWords(const WaitingFor('7.00', null), friday), r'$7.00 waits for its day');
    });

    test('a heading says how many wait, and nothing where none does', () {
      expect(waitCountWords(0), '');
      expect(waitCountWords(1), '1 waits for a day');
      expect(waitCountWords(2), '2 wait for a day');
      expect(waitCountWords(12), '12 wait for a day');
    });
  });

  group('beside its box', () {
    testWidgets('a price that waits says so with its amount and its day, and no other row says anything', (
      tester,
    ) async {
      await pumpPage(tester, waiting: [newYear(), spring()]);
      await page.open(tester, 'apps');
      expect(await waitsOf(tester, 'EGGROLL:regular'), r'$5.25 waits for Thu, Jan 1, 2099');
      expect(await waitsOf(tester, 'WINGS:6pc'), wingsWaits);
      expect(await waitsOf(tester, 'WINGS:12pc'), isNull);
      await page.open(tester, 'mains');
      expect(await waitsOf(tester, 'GTC:lunch'), isNull);
      expect(await waitsOf(tester, 'GTC:quart'), r'$27.45 waits for Thu, Jan 1, 2099');
      await page.open(tester, 'drinks');
      expect(await waitsOf(tester, 'TSINGTAO:bottle'), r'$7.00 waits for Wed, Apr 1, 2099');
      expect(await waitsOf(tester, 'MAITAI:regular'), isNull);
      // the box holds what the menu has: nothing is typed for anybody
      expect(page.boxOf(tester, 'TSINGTAO:bottle'), '6.50');
      expect(said(tester, 'prices-count'), startsWith('New price for 0 of '));
      expect(find.text('Saved'), findsOneWidget);
    });

    testWidgets('what an option adds from its day is said beside its box', (tester) async {
      await pumpPage(tester, waiting: [newYear()]);
      await openGroup(tester, 'addons');
      await page.bring(tester, 'prices-option/addons:shrimp');
      expect(said(tester, 'prices-option-waits/addons:shrimp'), r'$3.50 waits for Thu, Jan 1, 2099');
      expect(key('prices-option-waits/addons:sauce'), findsNothing);
      expect(anyWaits, findsOneWidget);
      expect(tester.widget<TextField>(key('prices-option/addons:shrimp')).controller!.text, '3.00');
    });

    testWidgets('the line is in the colour of what is counted, heavier than the line under it', (tester) async {
      await pumpPage(tester, waiting: [newYear()]);
      await page.open(tester, 'apps');
      final style = tester.widget<Text>(key('prices-waits/WINGS:6pc')).style!;
      final scheme = theme.colorScheme;
      expect((style.color, style.fontWeight), (scheme.primary, FontWeight.w600));
      // (in the small type of the line under it)
      final small = Theme.of(tester.element(key('prices-waits/WINGS:6pc'))).textTheme.bodySmall!;
      expect(style.fontSize, small.fontSize);
      expect(style.color, isNot(scheme.error), reason: 'it is no trouble');
    });

    testWidgets('on a wide page it stands right of the box, over what the price leaves', (tester) async {
      await pumpPage(tester, waiting: [newYear()]);
      await page.open(tester, 'apps');
      final box = tester.getRect(key('prices/WINGS:6pc'));
      final waits = tester.getRect(key('prices-waits/WINGS:6pc'));
      final leaves = tester.getRect(key('prices-leaves/WINGS:6pc'));
      final row = tester.getRect(key('prices-row/WINGS:6pc'));
      expect(waits.left, greaterThan(box.right));
      expect(waits.bottom, lessThanOrEqualTo(leaves.top));
      expect(waits.top, greaterThanOrEqualTo(row.top));
      expect(leaves.bottom, lessThanOrEqualTo(row.bottom));
      whole(tester, 'prices-waits/WINGS:6pc');
      // and it begins where the lines of what a price leaves begin, down the page
      final other = tester.getRect(
        find.ancestor(of: key('prices-leaves/WINGS:12pc'), matching: find.byType(Stack)).first,
      );
      expect(waits.left, other.left);
    });

    for (final (name, scale) in [('', 1.0), (' with large type', 1.5), (' with the largest type', 2.0)]) {
      testWidgets('on a phone$name it stands under the size and its price, whole, left of the box', (tester) async {
        await pumpPage(tester, waiting: [newYear(), spring()], size: const Size(360, 740), scale: scale);
        expect(tester.takeException(), isNull);
        await page.open(tester, 'apps');
        expect(tester.takeException(), isNull);
        await page.bring(tester, 'prices/WINGS:6pc');
        final box = tester.getRect(key('prices/WINGS:6pc'));
        final waits = tester.getRect(key('prices-waits/WINGS:6pc'));
        final leaves = tester.getRect(key('prices-leaves/WINGS:6pc'));
        final price = tester.getRect(find.textContaining(r'6 pieces · $9.95'));
        expect(said(tester, 'prices-waits/WINGS:6pc'), wingsWaits);
        expect(waits.top, greaterThanOrEqualTo(price.bottom));
        expect(waits.bottom, lessThanOrEqualTo(leaves.top));
        expect(waits.left, price.left);
        expect(waits.right, lessThanOrEqualTo(box.left));
        whole(tester, 'prices-waits/WINGS:6pc');
        // an option's too
        await openGroup(tester, 'addons');
        await page.bring(tester, 'prices-option/addons:shrimp');
        expect(tester.takeException(), isNull);
        whole(tester, 'prices-option-waits/addons:shrimp');
        expect(
          tester.getRect(key('prices-option-waits/addons:shrimp')).right,
          lessThanOrEqualTo(tester.getRect(key('prices-option/addons:shrimp')).left),
        );
      });
    }

    for (final (name, size) in [('a wide page', Size(1400, 1000)), ('a phone', Size(360, 740))]) {
      testWidgets('on $name a row with no price that waits is as it is where nothing waits', (tester) async {
        Future<List<Rect>> rects(List<Map<String, dynamic>> waiting) async {
          await pumpPage(tester, waiting: waiting, size: size);
          await page.open(tester, 'apps');
          await page.bring(tester, 'prices/WINGS:12pc');
          final row = tester.getRect(key('prices-row/WINGS:12pc'));
          return [
            for (final name in ['prices-row/WINGS:12pc', 'prices/WINGS:12pc', 'prices-leaves/WINGS:12pc'])
              tester.getRect(key(name)).shift(-row.topLeft),
          ];
        }

        final plain = await rects(const []);
        await tester.pumpWidget(const SizedBox());
        expect(await rects([newYear()]), plain);
      });

      testWidgets('on $name a row with one is taller by that line and no more', (tester) async {
        Future<double> height(List<Map<String, dynamic>> waiting) async {
          await pumpPage(tester, waiting: waiting, size: size);
          await page.open(tester, 'apps');
          await page.bring(tester, 'prices/WINGS:6pc');
          return tester.getSize(key('prices-row/WINGS:6pc')).height;
        }

        final plain = await height(const []);
        await tester.pumpWidget(const SizedBox());
        final taller = await height([newYear()]);
        final line = tester.getSize(key('prices-waits/WINGS:6pc')).height;
        expect(taller, greaterThanOrEqualTo(plain));
        expect(taller - plain, lessThanOrEqualTo(line));
      });
    }

    testWidgets('a dish found by a search says what waits for it too', (tester) async {
      await pumpPage(tester, waiting: [newYear()]);
      await tester.enterText(key('prices-search'), 'wings');
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-waits/WINGS:6pc'), wingsWaits);
      expect(key('prices-waits/WINGS:12pc'), findsNothing);
    });

    testWidgets('the page of every cost says nothing of a price that waits', (tester) async {
      await pumpPage(tester, waiting: [newYear()], open: false);
      await tester.ensureVisible(key('costs-tile'));
      await tester.tap(key('costs-tile'));
      await tester.pumpAndSettle();
      await tester.tap(key('costs-category:apps'));
      await tester.pumpAndSettle();
      expect(key('costs/WINGS:6pc'), findsOneWidget);
      expect(find.textContaining('waits for'), findsNothing);
      expect(find.textContaining('for a day'), findsNothing);
    });
  });

  group('in the headings', () {
    testWidgets('a category says under its count how many of its prices wait', (tester) async {
      await pumpPage(tester, waiting: [newYear(), spring()]);
      expect(
        [
          for (final category in ['apps', 'mains', 'drinks', 'rice']) under(tester, category),
        ],
        ['2 wait for a day', '1 waits for a day', '1 waits for a day', null],
      );
      // its count says what it said, and a price typed is counted there as it was
      expect(said(tester, 'prices-category-count:apps'), 'new price for 0 of 3');
      await page.open(tester, 'apps');
      await page.type(tester, 'WINGS:12pc', '18.95');
      expect(said(tester, 'prices-category-count:apps'), 'new price for 1 of 3');
      expect(under(tester, 'apps'), '2 wait for a day');
      // (a dish whose price is typed when it is rung, and a dish off sale, are no part of the sum)
      expect(said(tester, 'prices-category-count:mains'), 'new price for 0 of 4');
    });

    testWidgets('an option group says how many of its options have one that waits', (tester) async {
      await pumpPage(tester, waiting: [newYear()]);
      await page.bring(tester, 'prices-group:addons');
      expect(said(tester, 'prices-group-count:addons'), 'new price for 0 of 4');
      expect((underGroup(tester, 'addons'), underGroup(tester, 'rice')), ('1 waits for a day', null));
    });

    testWidgets('the line is in the colour of what is counted, under the count and ending where it ends', (
      tester,
    ) async {
      await pumpPage(tester, waiting: [newYear()]);
      final style = tester.widget<Text>(key('prices-category-under:apps')).style!;
      expect((style.color, style.fontWeight), (theme.colorScheme.primary, FontWeight.w600));
      final count = tester.getRect(key('prices-category-count:apps'));
      final line = tester.getRect(key('prices-category-under:apps'));
      expect(line.top, greaterThanOrEqualTo(count.bottom));
      expect(line.right, count.right);
      final head = tester.getRect(key('prices-category:apps'));
      expect((line.bottom <= head.bottom, count.top >= head.top), (true, true));
    });

    testWidgets('a category that aims for a food cost of its own says that in its count, as it did', (tester) async {
      await pumpPage(
        tester,
        waiting: [newYear()],
        hub: (hub) => hub.foodCost = {
          'aim_percent': 30,
          'categories': {'apps': 25},
          'dishes': <String, dynamic>{},
        },
      );
      expect(said(tester, 'prices-category-count:apps'), 'new price for 0 of 3 · aims for 25%');
      expect(under(tester, 'apps'), '2 wait for a day');
    });

    for (final (name, size) in [('a wide page', Size(1400, 1000)), ('a phone', Size(360, 740))]) {
      testWidgets('on $name a heading under which nothing waits is as it is where nothing waits at all', (
        tester,
      ) async {
        Future<List<Rect>> rects(List<Map<String, dynamic>> waiting) async {
          await pumpPage(tester, waiting: waiting, size: size);
          await page.bring(tester, 'prices-category:rice');
          final head = tester.getRect(key('prices-category:rice'));
          return [
            for (final name in ['prices-category:rice', 'prices-category-count:rice'])
              tester.getRect(key(name)).shift(-head.topLeft),
          ];
        }

        final plain = await rects(const []);
        expect(anyUnder, findsNothing);
        await tester.pumpWidget(const SizedBox());
        expect(await rects([newYear()]), plain);
      });

      testWidgets('on $name a heading with the line leaves its name the room it had, and is taller by no more '
          'than the line', (tester) async {
        Future<(double, double)> head(List<Map<String, dynamic>> waiting) async {
          await pumpPage(tester, waiting: waiting, size: size);
          await page.bring(tester, 'prices-category:apps');
          // (the name has the room the count leaves it: the count must be no wider for the line under it)
          final name = find.descendant(of: key('prices-category:apps'), matching: find.text('APPETIZERS'));
          return (tester.getSize(key('prices-category:apps')).height, tester.getSize(name).width);
        }

        final (plain, name) = await head(const []);
        await tester.pumpWidget(const SizedBox());
        final (taller, nameNow) = await head([newYear()]);
        expect(nameNow, name);
        expect(taller - plain, inInclusiveRange(0, tester.getSize(key('prices-category-under:apps')).height));
        // where the count is one line, as on a wide page, the heading has the room already: nothing is taller
        if (size.width > 1000) expect(taller, plain);
      });
    }

    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('on a phone with type $scale times as large the line is whole, and a price typed moves no '
          'heading', (tester) async {
        await pumpPage(tester, waiting: [newYear(), spring()], size: const Size(360, 740), scale: scale);
        expect(tester.takeException(), isNull);
        await page.open(tester, 'apps');
        // (the heading is put at the top of the list: its first row is on the screen under it)
        final list = find.descendant(of: key('prices-list'), matching: find.byType(Scrollable)).first;
        final position = tester.state<ScrollableState>(list).position;
        position.jumpTo(
          position.pixels + tester.getRect(key('prices-category:apps')).top - tester.getRect(key('prices-list')).top,
        );
        await tester.pumpAndSettle();
        whole(tester, 'prices-category-under:apps');
        const names = [
          'prices-category:apps',
          'prices-category-count:apps',
          'prices-category-under:apps',
          'prices-row/EGGROLL:regular',
        ];
        List<Rect> heads() => [
          for (final name in names)
            if (key(name).evaluate().isNotEmpty) tester.getRect(key(name)),
        ];
        final before = heads();
        expect(before, hasLength(names.length));
        await tester.enterText(key('prices/EGGROLL:regular'), '5.45');
        await tester.pump();
        expect(said(tester, 'prices-category-count:apps'), 'new price for 1 of 3');
        expect(heads(), before);
        expect(under(tester, 'apps'), '2 wait for a day');
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('nothing moves', () {
    testWidgets('while a price is typed in a box that one waits for, and the line stays as it is', (tester) async {
      await pumpPage(tester, waiting: [newYear()], size: const Size(360, 740));
      await page.open(tester, 'apps');
      await page.bring(tester, 'prices/WINGS:6pc');
      const names = ['prices-row/WINGS:6pc', 'prices/WINGS:6pc', 'prices-waits/WINGS:6pc', 'prices-row/WINGS:12pc'];
      // (and the room of what the price leaves, under the line: its words change, its room does not)
      final room = find.ancestor(of: key('prices-leaves/WINGS:6pc'), matching: find.byType(Stack)).first;
      List<Rect> rects() => [
        for (final name in names)
          if (key(name).evaluate().isNotEmpty) tester.getRect(key(name)),
        tester.getRect(room),
      ];
      final before = rects();
      expect(before, hasLength(names.length + 1));
      expect(before.last.top, greaterThanOrEqualTo(tester.getRect(key('prices-waits/WINGS:6pc')).bottom));
      // a price, the very price that waits, what is no price, and nothing at all
      for (final text in ['1', '10.', '10.95', '10.95.', '99999.99', '']) {
        await tester.enterText(key('prices/WINGS:6pc'), text);
        await tester.pump();
        expect(rects(), before, reason: 'with "$text" in the box');
        expect(said(tester, 'prices-waits/WINGS:6pc'), wingsWaits, reason: 'with "$text" in the box');
      }
    });

    testWidgets('by itself: what another terminal keeps is not read behind the page', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(
        device: 't1',
        endpoints: ['http://hub:8000'],
        prefs: await SharedPreferences.getInstance(),
      );
      final hub = Hub()
        ..adminMenu = optionsCatalog()
        ..pricesAhead = [newYear()];
      final live = LiveHub(hub);
      final api = PosApi(settings, client: live.client);
      await terminal(tester);
      tester.view.physicalSize = const Size(1400, 1000);
      api.live.start(); // as the app does when it starts
      await tester.pumpWidget(editor(api, settings));
      await tester.pumpAndSettle();
      live.hello();
      live.beats();
      await tester.pumpAndSettle();
      await openPrices(tester);
      await page.open(tester, 'apps');
      await page.open(tester, 'drinks');
      await page.bring(tester, 'prices/WINGS:6pc');
      List<Rect> rects() => [
        for (final name in ['prices-row/WINGS:6pc', 'prices-row/WINGS:12pc', 'prices-category:drinks'])
          tester.getRect(key(name)),
      ];
      final before = rects();
      expect(hub.pricesAheadAsks, 1);

      // the host keeps a price for the beer, and takes the raise back
      hub.pricesAhead = [spring()];
      for (final topic in ['prices_ahead', 'menu']) {
        live.changed(topics: [topic]);
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump();
      }
      expect(hub.pricesAheadAsks, 1, reason: 'the page asks for nothing by itself');
      expect(rects(), before);
      expect(said(tester, 'prices-waits/WINGS:6pc'), wingsWaits);
      expect(under(tester, 'drinks'), isNull);

      // Reload reads the menu and what waits again
      await tester.tap(find.byTooltip('Reload'));
      await tester.pumpAndSettle();
      expect(hub.pricesAheadAsks, 2);
      expect(key('prices-waits/WINGS:6pc'), findsNothing);
      expect(under(tester, 'drinks'), '1 waits for a day');

      await tester.pumpWidget(const SizedBox());
      live.close();
      api.dispose();
      await tester.pump();
    });
  });

  group('read with the menu', () {
    testWidgets('the editor asks once as it opens, and the page asks for nothing more', (tester) async {
      final t = await pumpPage(tester, waiting: [newYear()], open: false);
      expect(t.hub.pricesAheadAsks, 1);
      // the first frame of the page says it already: no line comes to a row that is on the screen
      await tester.ensureVisible(key('prices-tile'));
      await tester.tap(key('prices-tile'));
      await tester.pump();
      expect(under(tester, 'apps'), '2 wait for a day');
      final mark = tester.widget<Badge>(key('prices-ahead-mark'));
      expect((mark.isLabelVisible, (mark.label! as Text).data), (true, '1'));
      await tester.pumpAndSettle();
      await tester.tap(key('prices-category:apps'));
      await tester.pump();
      expect(said(tester, 'prices-waits/WINGS:6pc'), wingsWaits);
      await tester.pumpAndSettle();
      expect(t.hub.pricesAheadAsks, 1);
      // closed and opened again, it says the same and has asked for nothing
      await tester.tap(key('prices-back'));
      await tester.pumpAndSettle();
      await openPrices(tester);
      expect(under(tester, 'apps'), '2 wait for a day');
      expect(t.hub.pricesAheadAsks, 1);
    });

    testWidgets('the menu is shown once the hub said what waits, and not before', (tester) async {
      final held = Completer<void>();
      final t = await pumpPage(
        tester,
        waiting: [newYear()],
        hub: (hub) => hub.pricesAheadHeld = held,
        open: false,
        settle: false,
      );
      for (var n = 0; n < 5; n++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(t.hub.pricesAheadAsks, 1);
      expect(key('prices-tile'), findsNothing, reason: 'no menu yet: a page opened now would learn later what waits');
      held.complete();
      await tester.pumpAndSettle();
      expect(key('prices-tile'), findsOneWidget);
      await openPrices(tester);
      expect(under(tester, 'apps'), '2 wait for a day');
    });

    testWidgets('it is asked for with the session of the editor', (tester) async {
      final t = await pumpPage(tester, waiting: [newYear()], hub: (hub) => hub.expiredTokens.add('tok-other'));
      // (a session the hub does not take would have been answered 401, and the page would say nothing)
      expect(under(tester, 'apps'), '2 wait for a day');
      expect(t.hub.pricesAheadAsks, 1);
    });

    testWidgets('a hub from before prices were kept for a day opens the menu all the same, and says nothing', (
      tester,
    ) async {
      await pumpPage(tester, waiting: null);
      expect(under(tester, 'apps'), isNull);
      await page.open(tester, 'apps');
      expect(anyWaits, findsNothing);
      expect(tester.widget<Badge>(key('prices-ahead-mark')).isLabelVisible, isFalse);
    });

    testWidgets('a hub that does not answer for what waits opens the menu all the same, and says nothing', (
      tester,
    ) async {
      final t = await pumpPage(tester, waiting: [newYear()], hub: (hub) => hub.pricesAheadDown = true);
      expect(under(tester, 'apps'), isNull);
      await page.open(tester, 'apps');
      expect(anyWaits, findsNothing);
      expect(tester.widget<Badge>(key('prices-ahead-mark')).isLabelVisible, isFalse);
      // Reload asks again, once the hub answers
      t.hub.pricesAheadDown = false;
      await tester.tap(find.byTooltip('Reload'));
      await tester.pumpAndSettle();
      expect(under(tester, 'apps'), '2 wait for a day');
      final mark = tester.widget<Badge>(key('prices-ahead-mark'));
      expect((mark.isLabelVisible, (mark.label! as Text).data), (true, '1'));
    });

    testWidgets('a hub that names no price has its sets counted on the button, and no line beside a box', (
      tester,
    ) async {
      // (a hub from before a set could be changed: its list says no name for a price)
      await pumpPage(tester, waiting: [kept.newYear()]);
      final mark = tester.widget<Badge>(key('prices-ahead-mark'));
      expect((mark.isLabelVisible, (mark.label! as Text).data), (true, '1'));
      expect(under(tester, 'apps'), isNull);
      await page.open(tester, 'apps');
      expect(anyWaits, findsNothing);
    });

    testWidgets('Reload reads what waits again: a set that started is beside no box any more', (tester) async {
      final t = await pumpPage(tester, waiting: [newYear(), spring()]);
      await page.open(tester, 'apps');
      await page.open(tester, 'drinks');
      expect(await waitsOf(tester, 'WINGS:6pc'), wingsWaits);
      // its day came: the hub put its prices on the menu, and the beer's still waits
      t.hub.pricesAhead = [spring()];
      await tester.tap(find.byTooltip('Reload'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesAheadAsks, 2);
      expect(await waitsOf(tester, 'WINGS:6pc'), isNull);
      expect(await waitsOf(tester, 'TSINGTAO:bottle'), r'$7.00 waits for Wed, Apr 1, 2099');
      expect(under(tester, 'apps'), isNull);
    });

    testWidgets('a Save reads what waits again with the menu it saved', (tester) async {
      final t = await pumpPage(tester, waiting: [newYear()]);
      await page.open(tester, 'drinks');
      await page.type(tester, 'MAITAI:regular', '12.50');
      expect(await waitsOf(tester, 'TSINGTAO:bottle'), isNull);
      // meanwhile the host kept a price for the beer at another terminal
      t.hub.pricesAhead = [newYear(), spring()];
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesAheadAsks, 2);
      expect(await waitsOf(tester, 'TSINGTAO:bottle'), r'$7.00 waits for Wed, Apr 1, 2099');
      expect(page.boxOf(tester, 'MAITAI:regular'), '12.50');
      expect(under(tester, 'drinks'), '1 waits for a day');
    });
  });

  group('back from "Start on a day"', () {
    testWidgets('prices kept there wait beside their boxes, which hold the menu\'s prices again', (tester) async {
      final t = await pumpPage(tester);
      await page.open(tester, 'mains');
      await page.type(tester, 'GTC:quart', '27.45');
      await openGroup(tester, 'rice');
      await page.bring(tester, 'prices-option/rice:brown');
      await tester.enterText(key('prices-option/rice:brown'), '1.50');
      await tester.pumpAndSettle();
      expect(anyWaits, findsNothing);

      await openAhead(tester);
      // the calendar opens on the first day there is: tomorrow
      await tester.tap(key('prices-ahead-day'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await pressKeep(tester);
      expect(t.hub.pricesKept, hasLength(1));
      await back(tester);

      expect(await waitsOf(tester, 'GTC:quart'), startsWith(r'$27.45 waits for '));
      expect(page.boxOf(tester, 'GTC:quart'), '24.95');
      expect(await waitsOf(tester, 'GTC:lunch'), isNull);
      expect(under(tester, 'mains'), '1 waits for a day');
      await page.bring(tester, 'prices-option/rice:brown');
      expect(said(tester, 'prices-option-waits/rice:brown'), startsWith(r'$1.50 waits for '));
      expect(tester.widget<TextField>(key('prices-option/rice:brown')).controller!.text, '1.00');
      expect(underGroup(tester, 'rice'), '1 waits for a day');
      expect(t.hub.menuSaves, isEmpty, reason: 'nothing was saved for today');
      // (the screen told the page what the hub answered: the editor asked for nothing again)
      expect(t.hub.pricesAheadAsks, 2, reason: 'once with the menu, once as the screen opened');
    });

    testWidgets('a price changed there says its new amount', (tester) async {
      final t = await pumpPage(tester, waiting: [spring()]);
      await page.open(tester, 'drinks');
      expect(await waitsOf(tester, 'TSINGTAO:bottle'), r'$7.00 waits for Wed, Apr 1, 2099');
      await openAhead(tester);
      await change(tester, 'prices-ahead-line:5:1', '7.25');
      expect(t.hub.pricesChanged, hasLength(1));
      await back(tester);
      expect(await waitsOf(tester, 'TSINGTAO:bottle'), r'$7.25 waits for Wed, Apr 1, 2099');
      expect(page.boxOf(tester, 'TSINGTAO:bottle'), '6.50');
    });

    testWidgets('a set taken back there waits beside no box, and its heading counts none', (tester) async {
      await pumpPage(tester, waiting: [newYear(), spring()]);
      await page.open(tester, 'drinks');
      expect(await waitsOf(tester, 'TSINGTAO:bottle'), isNotNull);
      await openAhead(tester);
      // (the soonest set is the one that is open: the beer's is opened first, brought up from under the
      // prices and the buttons of that one)
      await tester.scrollUntilVisible(
        key('prices-ahead-set:5'),
        120,
        scrollable: find.descendant(of: key('prices-ahead-list'), matching: find.byType(Scrollable)).first,
      );
      await tester.ensureVisible(key('prices-ahead-set:5'));
      await tester.pump();
      await tester.tap(key('prices-ahead-set:5'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(key('prices-ahead-back:5'));
      await tester.pump();
      await tester.tap(key('prices-ahead-back:5'));
      await tester.pumpAndSettle();
      await tester.tap(key('prices-ahead-back-yes'));
      await tester.pumpAndSettle();
      await back(tester);
      expect(await waitsOf(tester, 'TSINGTAO:bottle'), isNull);
      expect(under(tester, 'drinks'), isNull);
      // the other set still waits
      expect(under(tester, 'apps'), '2 wait for a day');
      final mark = tester.widget<Badge>(key('prices-ahead-mark'));
      expect((mark.isLabelVisible, (mark.label! as Text).data), (true, '1'));
    });

    testWidgets('what the screen read as it opened is said too: a set another terminal kept since', (tester) async {
      final t = await pumpPage(tester, waiting: [newYear()]);
      await page.open(tester, 'drinks');
      expect(await waitsOf(tester, 'TSINGTAO:bottle'), isNull);
      t.hub.pricesAhead = [newYear(), spring()];
      await openAhead(tester);
      await back(tester);
      expect(await waitsOf(tester, 'TSINGTAO:bottle'), r'$7.00 waits for Wed, Apr 1, 2099');
      final mark = tester.widget<Badge>(key('prices-ahead-mark'));
      expect((mark.isLabelVisible, (mark.label! as Text).data), (true, '2'));
    });

    testWidgets('a hub that stopped answering there leaves the page saying what it said', (tester) async {
      final t = await pumpPage(tester, waiting: [newYear()]);
      await page.open(tester, 'apps');
      t.hub.pricesAheadDown = true;
      await openAhead(tester);
      await back(tester);
      expect(await waitsOf(tester, 'WINGS:6pc'), wingsWaits);
      expect(under(tester, 'apps'), '2 wait for a day');
    });
  });
}
