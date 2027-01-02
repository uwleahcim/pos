import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/prices_ahead.dart';
import 'package:pos_app/screens/dish_cost_dialog.dart';
import 'package:pos_app/screens/dish_price_dialog.dart';

import 'dish_cost_button_test.dart' as cost;
import 'dish_price_button_test.dart' as box;
import 'dishes_report_test.dart' as sold;
import 'food_cost_weeks_test.dart' as weeks;
import 'hub.dart';
import 'menu_editor_look_test.dart' show pick, showList;
import 'powers_test.dart' show typePin;
import 'price_changes_test.dart' show size;
import 'prices_ahead_test.dart' show key, said, waits;
import 'prices_waiting_test.dart' show back, newYear, openAhead, pumpPage, spring, whole, wingsWaits;

/// What waits, where a price is typed (docs/prices-ahead.md): besides the page of every price
/// (`prices_waiting_test.dart`), a price that waits for its day says so on the dish's own page of the menu
/// editor, at the price box of its size; what an option adds says it on its group's page, in the option's own
/// row; and the box of a dish's prices in Dishes sold says it over what the price leaves. These tests are about each
/// of the three: what is said and where, that what has nothing waiting is exactly as it was, that the line
/// is in its place when the page or the box is first drawn and nothing comes later, and what an older hub
/// or none leaves.

const phone = Size(390, 844);
const smallPhone = Size(320, 568);
const tablet = Size(820, 1180);

const quartWaits = r'$27.45 waits for Thu, Jan 1, 2099';
const shrimpWaits = r'$3.50 waits for Thu, Jan 1, 2099';

/// What the line of a size on a dish's own page, or of an option on its group's, says of what waits for it;
/// null where there is none.
String? lineOf(WidgetTester tester, String id) =>
    key('$id/waits').evaluate().isEmpty ? null : said(tester, '$id/waits');

/// Every such line on the screen.
Finder get anyLine => find.byWidgetPredicate(
  (widget) => switch (widget.key) {
    ValueKey<String>(:final value) => value.endsWith('/waits'),
    _ => false,
  },
);

/// Where everything with a name of its own stands on the page that is up: the boxes, the switches and the
/// lines of a dish or of an option group, by key.
Map<String, Rect> stands(WidgetTester tester, String of) => {
  for (final element in find.byWidgetPredicate((widget) {
    final name = widget.key;
    return name is ValueKey<String> && name.value.contains(of);
  }).evaluate())
    (element.widget.key! as ValueKey<String>).value: tester.getRect(find.byWidget(element.widget)),
};

/// Whether [later] comes after [first] as a page is read: on its line and right of it, or on a line under it.
bool reads(Rect first, Rect later) =>
    later.top >= first.bottom || (later.left >= first.right && later.top < first.bottom && later.bottom > first.top);

/// Where the thing of that name stands.
Rect at(WidgetTester tester, String name) => tester.getRect(key(name));

/// Where "On sale" stands in the row of a size on a dish's own page.
Rect saleOf(WidgetTester tester, String size) => tester.getRect(
  find.descendant(
    of: find.ancestor(of: key('money/$size/price'), matching: find.byType(Wrap)).first,
    matching: find.text('On sale'),
  ),
);

/// Brings a box of the page that is up on to the screen.
Future<void> see(WidgetTester tester, String name) async {
  await tester.ensureVisible(key(name));
  await tester.pumpAndSettle();
}

/// The raise of the Dishes sold tests' menu (`dish_cost_button_test.dart`) kept for the first day of 2099:
/// a quart of the General Tso's and the egg roll.
Map<String, dynamic> soldRaise() => waits(
  3,
  '2099-01-01',
  sizes: [
    {'id': 'GTC:quart', ...size("Chef's Specials", "General Tso's Chicken", 'Quart', '15.95', '17.45')},
    {'id': 'EGGROLL:regular', ...size('Sides', 'Egg roll', null, '3.50', '3.95')},
  ],
);

const soldQuartWaits = r'$17.45 waits for Thu, Jan 1, 2099';

/// What the line of a size in the price box of Dishes sold says of what waits; null where there is none.
String? boxLineOf(WidgetTester tester, String size) =>
    key('dish-price-waits/$size').evaluate().isEmpty ? null : said(tester, 'dish-price-waits/$size');

void main() {
  group('the sizes of one dish a price waits for', () {
    final list = PricesAhead.fromJson({
      'waiting': [newYear(), spring()],
    });

    test('are the ones the hub names by that dish, each with its amount and its day', () {
      expect([for (final waits in waitingOfDish(list, 'WINGS')) (waits.price, waits.day)], [('10.95', DateTime(2099))]);
      expect(
        [for (final waits in waitingOfDish(list, 'TSINGTAO')) (waits.price, waits.day)],
        [('7.00', DateTime(2099, 4))],
      );
    });

    test('are none for a dish nothing waits for, a dish whose name only begins the same, and no list', () {
      expect(waitingOfDish(list, 'MAITAI'), isEmpty);
      expect(waitingOfDish(list, 'WING'), isEmpty);
      expect(waitingOfDish(list, 'GTC:quart'), isEmpty);
      expect(waitingOfDish(null, 'WINGS'), isEmpty);
      expect(waitingOfDish(const PricesAhead(), 'WINGS'), isEmpty);
    });
  });

  group('on a dish\'s own page', () {
    testWidgets('a size whose price waits says so with its amount and its day, and no other size does', (tester) async {
      final t = await pumpPage(tester, waiting: [newYear(), spring()], open: false);
      await pick(tester, 'item:WINGS');
      expect(lineOf(tester, 'WINGS:6pc'), wingsWaits);
      expect(lineOf(tester, 'WINGS:12pc'), isNull);
      expect(anyLine, findsOneWidget);
      await pick(tester, 'item:GTC');
      expect(lineOf(tester, 'GTC:quart'), quartWaits);
      expect(anyLine, findsOneWidget);
      await pick(tester, 'item:TSINGTAO');
      expect(lineOf(tester, 'TSINGTAO:bottle'), r'$7.00 waits for Wed, Apr 1, 2099');
      expect(lineOf(tester, 'TSINGTAO:pitcher'), isNull);
      await pick(tester, 'item:MAITAI');
      expect(anyLine, findsNothing);
      // the list was read once, with the menu: no page asks for it again
      expect(t.hub.pricesAheadAsks, 1);
    });

    testWidgets('beside the list it stands under the price box of its size, over what the size costs', (tester) async {
      await pumpPage(tester, waiting: [newYear()], open: false);
      await pick(tester, 'item:WINGS');
      final line = tester.getRect(key('WINGS:6pc/waits'));
      final price = tester.getRect(key('money/WINGS:6pc/price'));
      final costs = tester.getRect(key('money/WINGS:6pc/cost'));
      expect(line.left, price.left);
      expect(line.top, greaterThanOrEqualTo(price.bottom));
      expect(line.bottom, lessThanOrEqualTo(costs.top));
      // close under it: nearer its own box than what stands under the line
      expect(line.top - price.bottom, lessThan(costs.top - line.bottom));
      // and over the next size
      expect(line.bottom, lessThan(tester.getRect(key('money/WINGS:12pc/price')).top));
      whole(tester, 'WINGS:6pc/waits');
      // the switch of the size stays on the line of its boxes, as on a size nothing waits for
      final onSale = saleOf(tester, 'WINGS:6pc');
      expect(onSale.center.dy, closeTo(price.center.dy, 0.01));
      expect(onSale.left, greaterThan(price.right));
    });

    for (final (name, screen) in [('a phone', phone), ('a small phone', smallPhone)]) {
      testWidgets('on $name it has its place in the row of its size: after the price box, before the switch', (
        tester,
      ) async {
        await pumpPage(tester, waiting: [newYear()], size: screen, open: false);
        await pick(tester, 'item:WINGS');
        await see(tester, 'WINGS:6pc/waits');
        final line = at(tester, 'WINGS:6pc/waits');
        final price = at(tester, 'money/WINGS:6pc/price');
        expect(reads(price, line), isTrue);
        expect(line.top, greaterThanOrEqualTo(price.bottom));
        final onSale = saleOf(tester, 'WINGS:6pc');
        expect(reads(line, onSale), isTrue);
        expect(onSale.bottom, lessThanOrEqualTo(at(tester, 'money/WINGS:6pc/cost').top));
        // and the row of the size nothing waits for has its switch where a row always had it: the line took
        // room in its own row only
        final next = at(tester, 'money/WINGS:12pc/price');
        final nextSale = saleOf(tester, 'WINGS:12pc');
        expect(reads(next, nextSale), isTrue);
        expect(nextSale.top - next.bottom, lessThan(onSale.top - price.bottom));
      });
    }

    for (final (name, screen, scale) in [
      ('a phone', phone, 1.0),
      ('a small phone', smallPhone, 1.0),
      ('a phone at the largest type', phone, 2.0),
      ('a small phone at large type', smallPhone, 1.6),
      ('a tablet held upright', tablet, 1.3),
    ]) {
      testWidgets('on $name it is whole, under its size and over the next', (tester) async {
        await pumpPage(tester, waiting: [newYear()], size: screen, scale: scale, open: false);
        await pick(tester, 'item:WINGS');
        await see(tester, 'WINGS:6pc/waits');
        expect(lineOf(tester, 'WINGS:6pc'), wingsWaits);
        whole(tester, 'WINGS:6pc/waits');
        final line = tester.getRect(key('WINGS:6pc/waits'));
        expect(line.top, greaterThanOrEqualTo(tester.getRect(key('money/WINGS:6pc/price')).bottom));
        expect(line.bottom, lessThanOrEqualTo(tester.getRect(key('money/WINGS:6pc/cost')).top));
        expect(line.bottom, lessThan(tester.getRect(key('money/WINGS:12pc/price')).top));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('it is small, in the colour of what is counted and a little heavier', (tester) async {
      await pumpPage(tester, waiting: [newYear()], open: false);
      await pick(tester, 'item:WINGS');
      final words = tester.widget<Text>(key('WINGS:6pc/waits'));
      final theme = Theme.of(tester.element(key('WINGS:6pc/waits')));
      expect(words.style!.color, theme.colorScheme.primary);
      expect(words.style!.fontWeight, FontWeight.w600);
      expect(words.style!.fontSize, theme.textTheme.bodySmall!.fontSize);
      expect(words.maxLines, isNull);
    });

    testWidgets('a dish nothing waits for is exactly as it was, and so are the sizes over the one that waits', (
      tester,
    ) async {
      await pumpPage(tester, waiting: const [], open: false);
      await pick(tester, 'item:MAITAI');
      final maiTai = stands(tester, 'MAITAI:');
      await pick(tester, 'item:GTC');
      final general = stands(tester, 'GTC:');
      expect(maiTai, isNotEmpty);
      expect(general.keys, containsAll(['money/GTC:lunch/price', 'money/GTC:quart/price', 'money/GTC:quart/cost']));

      await stop(tester); // the editor before is gone: this one reads its own hub
      await pumpPage(tester, waiting: [newYear(), spring()], open: false);
      await pick(tester, 'item:MAITAI');
      expect(stands(tester, 'MAITAI:'), maiTai);
      await pick(tester, 'item:GTC');
      final now = stands(tester, 'GTC:');
      final line = now.remove('GTC:quart/waits')!;
      for (final name in general.keys) {
        // (a quart's price waits: what stands under its box is lower by the line and the room it stands in, and
        // the row that holds it all is that much higher)
        final more = line.height + 8;
        final was = general[name]!;
        final lower = name.endsWith('GTC:quart/cost') || name == 'GTC:quart/leaves';
        final row = name == 'GTC:quart/row';
        final at = row ? Rect.fromLTRB(was.left, was.top, was.right, was.bottom + more) : was;
        expect(now[name], lower ? was.shift(Offset(0, more)) : at, reason: name);
      }
    });

    testWidgets('typing a price moves nothing: the line says what it said, where it stood', (tester) async {
      final t = await pumpPage(tester, waiting: [newYear()], open: false);
      await pick(tester, 'item:WINGS');
      final before = stands(tester, 'WINGS:');
      for (final typed in ['1', '11', '11.', '11.5', '11.50', '', 'x']) {
        await tester.enterText(
          find.descendant(of: key('money/WINGS:6pc/price'), matching: find.byType(TextField)),
          typed,
        );
        await tester.pump();
        expect(lineOf(tester, 'WINGS:6pc'), wingsWaits, reason: typed);
        final now = stands(tester, 'WINGS:');
        // (what the price leaves is said beside the cost, in its own room: the line of what waits is not it)
        for (final name in ['WINGS:6pc/waits', 'money/WINGS:6pc/cost', 'money/WINGS:12pc/price']) {
          expect(now[name], before[name], reason: '$name after "$typed"');
        }
      }
      expect(t.hub.pricesAheadAsks, 1);
    });

    testWidgets('nothing comes by itself: what another terminal keeps is said after Reload', (tester) async {
      final t = await pumpPage(tester, waiting: const [], open: false);
      await pick(tester, 'item:WINGS');
      expect(anyLine, findsNothing);
      final before = stands(tester, 'WINGS:');
      t.hub.pricesAhead = [newYear()];
      await tester.pump(const Duration(minutes: 2));
      await tester.pumpAndSettle();
      expect(anyLine, findsNothing);
      expect(stands(tester, 'WINGS:'), before);
      expect(t.hub.pricesAheadAsks, 1);
      await tester.tap(find.byTooltip('Reload'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesAheadAsks, 2);
      expect(lineOf(tester, 'WINGS:6pc'), wingsWaits);
    });

    testWidgets('after a save the page says what waits then', (tester) async {
      final t = await pumpPage(tester, waiting: [newYear()], open: false);
      await pick(tester, 'item:WINGS');
      // (a price saved by hand takes nothing out of what waits; another terminal took the set back meanwhile)
      t.hub.pricesAhead = [spring()];
      await tester.enterText(
        find.descendant(of: key('money/WINGS:6pc/price'), matching: find.byType(TextField)),
        '10.25',
      );
      await tester.pump();
      expect(lineOf(tester, 'WINGS:6pc'), wingsWaits);
      await tester.tap(key('menu-save-words'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesAheadAsks, 2);
      expect(anyLine, findsNothing);
      await pick(tester, 'item:TSINGTAO');
      expect(lineOf(tester, 'TSINGTAO:bottle'), r'$7.00 waits for Wed, Apr 1, 2099');
    });

    testWidgets('on a phone the page that comes over the list has the line from the start', (tester) async {
      await pumpPage(tester, waiting: [newYear()], size: phone, open: false);
      await tester.ensureVisible(key('editor-row:item:WINGS'));
      await tester.pump();
      await tester.tap(key('editor-row:item:WINGS'));
      await tester.pump(); // the first frame of the page as it comes over
      expect(lineOf(tester, 'WINGS:6pc'), wingsWaits);
      final first = tester.getSize(key('WINGS:6pc/waits'));
      await tester.pumpAndSettle();
      expect(lineOf(tester, 'WINGS:6pc'), wingsWaits);
      expect(tester.getSize(key('WINGS:6pc/waits')), first);
    });

    testWidgets('a set taken back on "Start on a day" is under no box of the dish afterwards', (tester) async {
      await pumpPage(tester, waiting: [newYear(), spring()]);
      await openAhead(tester);
      await tester.tap(key('prices-ahead-back:3'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Take back'));
      await tester.pumpAndSettle();
      await back(tester);
      await tester.tap(key('prices-back'));
      await tester.pumpAndSettle();
      await pick(tester, 'item:WINGS');
      expect(anyLine, findsNothing);
      await pick(tester, 'item:TSINGTAO');
      expect(lineOf(tester, 'TSINGTAO:bottle'), r'$7.00 waits for Wed, Apr 1, 2099');
    });

    testWidgets('a hub that names no price, an older hub and one that does not say leave the page as it was', (
      tester,
    ) async {
      await pumpPage(tester, waiting: const [], open: false);
      await pick(tester, 'item:WINGS');
      final plain = stands(tester, 'WINGS:');

      // a hub from before a set could be changed lists what waits without the names the menu has
      final unnamed = newYear();
      for (final row in (unnamed['sizes'] as List).cast<Map<String, dynamic>>()) {
        row.remove('id');
      }
      await stop(tester); // the editor before is gone: this one reads its own hub
      await pumpPage(tester, waiting: [unnamed], open: false);
      await pick(tester, 'item:WINGS');
      expect(anyLine, findsNothing);
      expect(stands(tester, 'WINGS:'), plain);

      await stop(tester); // the editor before is gone: this one reads its own hub
      await pumpPage(tester, waiting: null, open: false);
      await pick(tester, 'item:WINGS');
      expect(anyLine, findsNothing);
      expect(stands(tester, 'WINGS:'), plain);

      await stop(tester); // the editor before is gone: this one reads its own hub
      await pumpPage(tester, waiting: [newYear()], hub: (hub) => hub.pricesAheadDown = true, open: false);
      await pick(tester, 'item:WINGS');
      expect(anyLine, findsNothing);
      expect(stands(tester, 'WINGS:'), plain);
    });
  });

  group('on an option group\'s page', () {
    Future<void> group(WidgetTester tester, String code) async {
      await showList(tester, 'Option groups');
      await pick(tester, 'group:$code');
    }

    /// The line of the shrimp stands in the shrimp's own row: after what it adds and what it costs, before
    /// the button of what a dish comes with, and over the next option.
    void inItsRow(WidgetTester tester) {
      final line = at(tester, 'addons:shrimp/waits');
      final row = at(tester, 'addons:shrimp/row');
      expect(row.expandToInclude(line), row);
      expect(reads(at(tester, 'money/addons:shrimp/price'), line), isTrue);
      expect(reads(at(tester, 'money/addons:shrimp/cost'), line), isTrue);
      expect(reads(line, at(tester, 'addons:shrimp/default')), isTrue);
      expect(line.bottom, lessThan(at(tester, 'addons:sauce/row').top));
      whole(tester, 'addons:shrimp/waits');
    }

    testWidgets('an option of which a new amount waits says so in its own row, and no other does', (tester) async {
      final t = await pumpPage(tester, waiting: [newYear(), spring()], open: false);
      await group(tester, 'addons');
      expect(lineOf(tester, 'addons:shrimp'), shrimpWaits);
      expect(anyLine, findsOneWidget);
      inItsRow(tester);
      await pick(tester, 'group:rice');
      expect(anyLine, findsNothing);
      expect(t.hub.pricesAheadAsks, 1);
    });

    testWidgets('it is drawn as a size\'s is', (tester) async {
      await pumpPage(tester, waiting: [newYear()], open: false);
      await group(tester, 'addons');
      final words = tester.widget<Text>(key('addons:shrimp/waits'));
      final theme = Theme.of(tester.element(key('addons:shrimp/waits')));
      expect(words.style!.color, theme.colorScheme.primary);
      expect(words.style!.fontWeight, FontWeight.w600);
      expect(words.style!.fontSize, theme.textTheme.bodySmall!.fontSize);
    });

    for (final (name, screen, scale) in [
      ('a phone', phone, 1.0),
      ('a small phone at large type', smallPhone, 1.6),
      ('a tablet held upright', tablet, 1.0),
    ]) {
      testWidgets('on $name it is whole, in the row of its option and over the next', (tester) async {
        await pumpPage(tester, waiting: [newYear()], size: screen, scale: scale, open: false);
        await group(tester, 'addons');
        await see(tester, 'addons:shrimp/waits');
        expect(lineOf(tester, 'addons:shrimp'), shrimpWaits);
        inItsRow(tester);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a group nothing waits for is exactly as it was, and the rows under the option that waits are '
        'lower by what its row grew', (tester) async {
      await pumpPage(tester, waiting: const [], open: false);
      await group(tester, 'rice');
      final rice = stands(tester, 'rice:');
      await pick(tester, 'group:addons');
      final plain = stands(tester, 'addons:');
      expect(rice, isNotEmpty);

      await stop(tester); // the editor before is gone: this one reads its own hub
      await pumpPage(tester, waiting: [newYear(), spring()], open: false);
      await group(tester, 'rice');
      expect(stands(tester, 'rice:'), rice);
      await pick(tester, 'group:addons');
      final now = stands(tester, 'addons:');
      expect(now.remove('addons:shrimp/waits'), isNotNull);
      // the shrimp's row begins where it began, with its boxes where they were; it grew by what the line
      // needed, and every row under it is lower by just that
      final row = now['addons:shrimp/row']!;
      final was = plain['addons:shrimp/row']!;
      expect(row.topLeft, was.topLeft);
      final lower = row.height - was.height;
      expect(lower, greaterThanOrEqualTo(0));
      for (final name in plain.keys) {
        final ofShrimp = name.startsWith('addons:shrimp') || name.startsWith('money/addons:shrimp');
        if (!ofShrimp) {
          expect(now[name], plain[name]!.shift(Offset(0, lower)), reason: name);
        } else if (name.startsWith('money/') || name.endsWith('/en') || name.endsWith('/zh')) {
          // (what stands before the line in the row)
          expect(now[name], plain[name], reason: name);
        }
      }
    });

    testWidgets('typing what an option adds moves nothing', (tester) async {
      await pumpPage(tester, waiting: [newYear()], open: false);
      await group(tester, 'addons');
      final before = stands(tester, 'addons:');
      for (final typed in ['4', '4.2', '4.25', '']) {
        await tester.enterText(
          find.descendant(of: key('money/addons:shrimp/price'), matching: find.byType(TextField)),
          typed,
        );
        await tester.pump();
        expect(lineOf(tester, 'addons:shrimp'), shrimpWaits, reason: typed);
        final now = stands(tester, 'addons:');
        for (final name in ['addons:shrimp/waits', 'addons:shrimp/row', 'addons:sauce/row', 'addons:nomsg/row']) {
          expect(now[name], before[name], reason: '$name after "$typed"');
        }
      }
    });
  });

  group('in the price box of Dishes sold', () {
    Future<sold.Dishes> pump(
      WidgetTester tester, {
      List<Map<String, dynamic>>? waiting,
      Size size = const Size(1100, 3600),
      double scale = 1,
      bool edits = true,
      String token = 'tok-admin',
      void Function(Hub hub)? hub,
    }) => box.pumpPrices(
      tester,
      size: size,
      scale: scale,
      edits: edits,
      token: token,
      before: (h) {
        h.pricesAhead = waiting;
        hub?.call(h);
      },
    );

    /// Every line of the box that says a price waits.
    final anyBoxLine = find.byWidgetPredicate(
      (widget) => switch (widget.key) {
        ValueKey<String>(:final value) => value.startsWith('dish-price-waits/') || value.startsWith('dish-cost-waits/'),
        _ => false,
      },
    );

    /// Taps the button of a dish's price and lets one moment pass: the box, where it is there, is reading.
    Future<void> press(WidgetTester tester, String id) async {
      await weeks.openDish(tester, id, weeks: false);
      await tester.ensureVisible(key('dish-price:$id'));
      await tester.pump();
      await tester.tap(key('dish-price:$id'));
      // (the hub says what waits, the box comes up, and it has asked for the menu)
      for (var frame = 0; frame < 3; frame++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    testWidgets('a size whose price waits says so over what its price leaves, and no other size does', (tester) async {
      final d = await pump(tester, waiting: [soldRaise()]);
      await box.priceOf(tester, 'GTC');
      expect(boxLineOf(tester, 'GTC:quart'), soldQuartWaits);
      expect(boxLineOf(tester, 'GTC:pint'), isNull);
      expect(anyBoxLine, findsOneWidget);
      final line = tester.getRect(key('dish-price-waits/GTC:quart'));
      // under the size and the price the menu has, over what the price in the box leaves, left of the box
      expect(line.top, greaterThanOrEqualTo(tester.getRect(find.text(r'Quart · $15.95')).bottom));
      expect(line.bottom, lessThanOrEqualTo(tester.getRect(key('dish-price-leaves/GTC:quart')).top));
      expect(line.left, tester.getRect(find.text(r'Quart · $15.95')).left);
      expect(line.right, lessThanOrEqualTo(tester.getRect(key('dish-price-box/GTC:quart')).left));
      whole(tester, 'dish-price-waits/GTC:quart');
      // the box still holds the menu's price: nothing is filled in
      expect(box.holds(tester, 'GTC:quart'), '15.95');
      expect(d.t.hub.pricesAheadAsks, 1);
      expect(d.t.hub.pricesAheadAuths, ['Bearer tok-admin']);
      await box.cancel(tester);

      // asked again at each press: the box of another dish says what waits then
      d.t.hub.pricesAhead = [
        waits(
          4,
          '2099-02-01',
          sizes: [
            {'id': 'EGGROLL:regular', ...size('Sides', 'Egg roll', null, '3.50', '3.75')},
          ],
        ),
      ];
      await box.priceOf(tester, 'EGGROLL');
      expect(boxLineOf(tester, 'EGGROLL:regular'), r'$3.75 waits for Sun, Feb 1, 2099');
      expect(d.t.hub.pricesAheadAsks, 2);
      await box.cancel(tester);
      await box.priceOf(tester, 'GTC');
      expect(anyBoxLine, findsNothing);
      await stop(tester);
    });

    testWidgets('it says so though the answer was lost on its way: the hub is asked once more', (tester) async {
      final d = await pump(tester, waiting: [soldRaise()]);
      d.t.hub.cut.add('/admin/menu/prices-ahead');
      await box.priceOf(tester, 'GTC');
      expect(d.t.hub.cut, isEmpty);
      expect(boxLineOf(tester, 'GTC:quart'), soldQuartWaits);
      expect(d.t.hub.pricesAheadAsks, 1, reason: 'the other one never reached it');
      await stop(tester);
    });

    testWidgets('it is drawn as on the page of every price', (tester) async {
      await pump(tester, waiting: [soldRaise()]);
      await box.priceOf(tester, 'GTC');
      final words = tester.widget<Text>(key('dish-price-waits/GTC:quart'));
      final theme = Theme.of(tester.element(key('dish-price-waits/GTC:quart')));
      expect(words.style!.color, theme.colorScheme.primary);
      expect(words.style!.fontWeight, FontWeight.w600);
      expect(words.style!.fontSize, theme.textTheme.bodySmall!.fontSize);
      await stop(tester);
    });

    testWidgets('what waits is asked for at the press, before the box is there and before the menu', (tester) async {
      final d = await pump(tester, waiting: [soldRaise()]);
      final held = d.t.hub.pricesAheadHeld = Completer<void>();
      await press(tester, 'GTC');
      expect(d.t.hub.pricesAheadAsks, 1);
      expect(find.byType(DishPriceDialog), findsNothing);
      expect(d.t.hub.adminMenuAsks, 0);
      d.t.hub.pricesAheadHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(find.byType(DishPriceDialog), findsOneWidget);
      expect(boxLineOf(tester, 'GTC:quart'), soldQuartWaits);
      expect((d.t.hub.pricesAheadAsks, d.t.hub.adminMenuAsks), (1, 1));
      await stop(tester);
    });

    // The room of the lines is kept while the menu is read, the line of what waits among them: the dish's
    // name over them and the buttons under them are where they were once the lines are there. A dish
    // nothing waits for keeps the room of no such line, whatever waits for the others.
    for (final (name, id, screen, scale, lines) in [
      ('a dish of two sizes, one of which waits', 'GTC', const Size(1100, 3600), 1.0, 1),
      ('a dish of one size', 'EGGROLL', const Size(1100, 3600), 1.0, 1),
      ('a dish of two sizes on a phone', 'GTC', phone, 1.0, 1),
      ('a dish of two sizes on a small phone', 'GTC', smallPhone, 1.0, 1),
      ('a dish of one size on a small phone at large type', 'EGGROLL', smallPhone, 1.6, 1),
      ('a dish of two sizes on a tablet at larger type', 'GTC', const Size(1180, 820), 1.3, 1),
      ('a dish nothing waits for, while prices of others wait', 'DRAGON', const Size(1100, 3600), 1.0, 0),
      ('a dish nothing waits for on a small phone', 'DRAGON', smallPhone, 1.0, 0),
    ]) {
      testWidgets('$name: the box stands as it stood once the menu is read', (tester) async {
        final d = await pump(tester, waiting: [soldRaise()], size: screen, scale: scale);
        final menu = d.t.hub.adminMenuHeld = Completer<void>();
        await press(tester, id);
        // (the first of its name: every box of a price says "Price" too)
        final title = find.descendant(of: find.byType(AlertDialog), matching: find.text(DishPriceDialog.title)).first;
        List<Rect> stood() => [
          tester.getRect(title),
          if (scale == 1.0) tester.getRect(key('dish-price-name')),
          tester.getRect(key('dish-price-save')),
        ];
        expect(key('dish-price-reading'), findsOneWidget);
        // (the line whose room is kept is none anybody reads or finds by its name yet)
        expect(anyBoxLine, findsNothing);
        final before = stood();
        d.t.hub.adminMenuHeld = null;
        menu.complete();
        await tester.pumpAndSettle();
        expect(key('dish-price-reading'), findsNothing);
        expect(anyBoxLine, findsNWidgets(lines));
        expect(stood(), before);
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }

    for (final (name, screen, scale) in [
      ('a phone', phone, 1.0),
      ('a small phone', smallPhone, 1.0),
      ('a phone at large type', phone, 1.6),
    ]) {
      testWidgets('on $name the line is whole and nothing runs over', (tester) async {
        await pump(tester, waiting: [soldRaise()], size: screen, scale: scale);
        await box.priceOf(tester, 'GTC');
        expect(boxLineOf(tester, 'GTC:quart'), soldQuartWaits);
        whole(tester, 'dish-price-waits/GTC:quart');
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }

    testWidgets('typing a price moves nothing: the line says what it said, where it stood', (tester) async {
      final d = await pump(tester, waiting: [soldRaise()]);
      await box.priceOf(tester, 'GTC');
      final before = (box.stands(tester, 'GTC:quart'), tester.getRect(key('dish-price-waits/GTC:quart')));
      for (final typed in ['1', '18', '18.', '18.5', '18.50', '', 'x']) {
        await box.type(tester, 'GTC:quart', typed);
        expect(boxLineOf(tester, 'GTC:quart'), soldQuartWaits, reason: typed);
        expect((box.stands(tester, 'GTC:quart'), tester.getRect(key('dish-price-waits/GTC:quart'))), before);
      }
      expect(d.t.hub.pricesAheadAsks, 1);
      await stop(tester);
    });

    testWidgets('behind the PIN it is asked for with the session the PIN bought, and not before', (tester) async {
      final d = await pump(tester, waiting: [soldRaise()], edits: false, token: 'tok-s1');
      await box.priceOf(tester, 'GTC');
      expect(find.text('Manager PIN'), findsOneWidget);
      expect(d.t.hub.pricesAheadAsks, 0);
      await typePin(tester, '9999');
      expect(d.t.hub.pricesAheadAuths, ['Bearer tok-admin']);
      expect(boxLineOf(tester, 'GTC:quart'), soldQuartWaits);
      await stop(tester);
    });

    testWidgets('the box that comes again after the PIN was asked once more says it again', (tester) async {
      final d = await pump(tester, waiting: [soldRaise()], edits: false, token: 'tok-s1');
      await box.priceOf(tester, 'GTC');
      await typePin(tester, '9999');
      d.t.hub.expiredTokens.add('tok-admin'); // its hour runs out with the box open
      await box.type(tester, 'GTC:pint', '14.50');
      await box.save(tester);
      expect(find.text('Manager PIN'), findsOneWidget);
      d.t.hub.expiredTokens.clear();
      await typePin(tester, '9999');
      expect(d.t.hub.pricesAheadAsks, 2);
      expect(boxLineOf(tester, 'GTC:quart'), soldQuartWaits);
      expect((box.holds(tester, 'GTC:pint'), box.holds(tester, 'GTC:quart')), ('14.50', '15.95'));
      await stop(tester);
    });

    testWidgets('a dish nothing waits for, a hub that names no price, an older hub and one that does not say: '
        'the box is as it was', (tester) async {
      await pump(tester, waiting: const []);
      await box.priceOf(tester, 'GTC');
      final plain = (box.stands(tester, 'GTC:pint'), box.stands(tester, 'GTC:quart'));
      await box.cancel(tester);
      await box.priceOf(tester, 'DRAGON');
      final dragon = box.stands(tester, 'DRAGON:regular');
      await stop(tester);

      // (the dragon roll is in no set: its box where others wait)
      await pump(tester, waiting: [soldRaise()]);
      await box.priceOf(tester, 'DRAGON');
      expect(anyBoxLine, findsNothing);
      expect(box.stands(tester, 'DRAGON:regular'), dragon);
      await stop(tester);

      final unnamed = soldRaise();
      for (final row in (unnamed['sizes'] as List).cast<Map<String, dynamic>>()) {
        row.remove('id');
      }
      for (final (waiting, down) in [
        ([unnamed], false),
        (null, false),
        ([soldRaise()], true),
      ]) {
        final d = await pump(tester, waiting: waiting, hub: (hub) => hub.pricesAheadDown = down);
        await box.priceOf(tester, 'GTC');
        expect(anyBoxLine, findsNothing);
        expect((box.stands(tester, 'GTC:pint'), box.stands(tester, 'GTC:quart')), plain);
        // the menu is read all the same, and a price typed is kept
        await box.type(tester, 'GTC:pint', '14.50');
        await box.save(tester);
        expect(box.put(d.t.hub.menuSaves.single), [('GTC:pint', '14.50', null)]);
        await stop(tester);
      }
    });

    testWidgets('the box of what a dish costs says nothing of it and asks nothing', (tester) async {
      final d = await pump(tester, waiting: [soldRaise()]);
      await cost.costOf(tester, 'GTC');
      expect(find.byType(DishCostDialog), findsOneWidget);
      expect(anyBoxLine, findsNothing);
      expect(find.text(soldQuartWaits), findsNothing);
      expect(d.t.hub.pricesAheadAsks, 0);
      await stop(tester);
    });
  });
}
