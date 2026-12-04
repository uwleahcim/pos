// How much fits (docs/how-much-fits.md). The owner, 2026-10-29: "device screen space is a premium".
//
// The lists of things to tap (checks, the waitlist, reservations) have rows of one measure, and the checks
// stand two side by side on a wide screen.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/reservations_screen.dart';
import 'package:pos_app/screens/row_card.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/screens/waitlist_screen.dart';

import 'counter_test.dart' show takeout;
import 'hub.dart';
import 'reservations_test.dart' show five, week;
import 'table_moves_test.dart' show checkAt;
import 'tabs_test.dart' show listed;
import 'waitlist_test.dart' show seven, three;

const phone = Size(390, 844);
const smallPhone = Size(320, 568);
const tablet = Size(1180, 820);

/// The edge of a list of rows.
const edge = 16.0;

Finder key(String name) => find.byKey(ValueKey(name));

/// The rows on screen as they come in their list.
List<Rect> rows(WidgetTester tester) => [
  for (final row in find.byType(RowCard).evaluate()) tester.getRect(find.byWidget(row.widget)),
];

void largeType(WidgetTester tester, double type) {
  tester.platformDispatcher.textScaleFactorTestValue = type;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// The list of checks in the app's own look, on a screen of [size], with [orders] open.
Future<Terminal> pumpChecks(
  WidgetTester tester,
  List<Map<String, dynamic>> orders, {
  required Size size,
  double? type,
}) async {
  final t = await terminal(tester);
  tester.view.physicalSize = size;
  t.hub.orders.addAll(orders);
  if (type != null) largeType(tester, type);
  await pumpOrdersOn(tester, t, theme: PosTheme.light());
  return t;
}

/// A table's check with nothing rung yet: its name and the line under it fit on one line each.
Map<String, dynamic> table(int n) => checkAt('o$n', 'A$n', {});

/// A to-go order the kitchen has: its row ends in Ready, and says more than fits on one line of a phone.
Map<String, dynamic> cooking(String id) => takeout(id, fired: true);

/// A screen by itself in the app's own look.
Future<Terminal> pumpScreen(
  WidgetTester tester,
  Widget Function(Terminal t) screen, {
  required Size size,
  double? type,
  void Function(Hub hub)? hub,
}) async {
  final t = await terminal(tester);
  tester.view.physicalSize = size;
  hub?.call(t.hub);
  if (type != null) largeType(tester, type);
  await tester.pumpWidget(MaterialApp(theme: PosTheme.light(), home: screen(t)));
  await tester.pumpAndSettle();
  return t;
}

Future<Terminal> pumpWaitlist(WidgetTester tester, {required Size size, double? type}) => pumpScreen(
  tester,
  (t) => WaitlistScreen(api: t.api, staffId: 's4', nowMs: () => seven),
  size: size,
  type: type,
  hub: (hub) => hub
    ..clockNow = seven
    ..parties = three(seven),
);

Future<Terminal> pumpBook(
  WidgetTester tester, {
  required Size size,
  double? type,
  List<Map<String, dynamic>>? bookings,
}) => pumpScreen(
  tester,
  (t) => ReservationsScreen(api: t.api, staffId: 's4', nowMs: () => five),
  size: size,
  type: type,
  hub: (hub) => hub
    ..clockNow = five
    ..bookings = bookings ?? week(),
);

void main() {
  group('a row of a list', () {
    testWidgets('is 60 high and 6 from the next where its words fit on a line', (tester) async {
      await pumpChecks(tester, [for (var n = 1; n <= 4; n++) table(n)], size: phone);
      final cards = rows(tester);
      expect(cards, hasLength(4));
      for (final card in cards) {
        expect((card.left, card.right, card.height), (edge, phone.width - edge, RowCard.minHeight));
      }
      for (var i = 1; i < cards.length; i++) {
        expect(cards[i].top - cards[i - 1].bottom, RowCard.gap);
      }
      await stop(tester);
    });

    testWidgets('what stands at its end is a whole thing to touch, in the middle of the row', (tester) async {
      await pumpChecks(tester, [cooking('o9')], size: tablet);
      final card = rows(tester).single;
      final ready = tester.getRect(key('ready-o9'));
      expect(ready.height, greaterThanOrEqualTo(48));
      expect(ready.center.dy, closeTo(card.center.dy, 0.01));
      expect(ready.right, card.right - 8);
      await stop(tester);
    });

    testWidgets('grows with words that take more lines, and cuts none', (tester) async {
      await pumpChecks(tester, [cooking('o9'), table(1)], size: phone);
      final long = find.ancestor(of: key('ready-o9'), matching: find.byType(RowCard));
      final card = tester.getRect(long);
      expect(card.height, greaterThan(RowCard.minHeight));
      final words = find.descendant(of: long, matching: find.byType(Text));
      for (final text in tester.widgetList<Text>(words)) {
        expect((text.maxLines, text.overflow), (null, null), reason: '${text.data}');
      }
      for (final each in words.evaluate()) {
        final at = tester.getRect(find.byWidget(each.widget));
        expect(at.top >= card.top && at.bottom <= card.bottom, isTrue, reason: '$at in $card');
      }
      // the step still stands beside the words, in the middle of the taller row
      final ready = tester.getRect(key('ready-o9'));
      expect(ready.center.dy, closeTo(card.center.dy, 0.01));
      // and the row after it is as far from it as from a short one
      final next = tester.getRect(find.byType(RowCard).last);
      expect(next.top - card.bottom, RowCard.gap);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('on a small phone with large type the step goes under the words, at the row\'s end', (tester) async {
      await pumpChecks(tester, [cooking('o9')], size: smallPhone, type: 1.3);
      expect(tester.takeException(), isNull);
      final row = tester.widget<RowCard>(find.byType(RowCard));
      final card = rows(tester).single;
      final name = tester.getRect(find.byWidget(row.title));
      final under = tester.getRect(find.byWidget(row.subtitle!));
      final ready = tester.getRect(key('ready-o9'));
      expect(ready.top, greaterThanOrEqualTo(under.bottom));
      expect(ready.right, card.right - 8);
      expect(ready.height, greaterThanOrEqualTo(48));
      expect(ready.bottom, lessThanOrEqualTo(card.bottom));
      // the words have the row's whole width after its badge
      expect(name.right, card.right - 8);
      // and the same order on a phone of the usual size has it beside them
      await stop(tester);
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await pumpChecks(tester, [cooking('o9')], size: phone);
      final beside = tester.getRect(key('ready-o9'));
      final wide = rows(tester).single;
      expect(beside.center.dy, closeTo(wide.center.dy, 0.01));
      expect(
        beside.left,
        greaterThan(tester.getRect(find.byWidget(tester.widget<RowCard>(find.byType(RowCard)).title)).right),
      );
      await stop(tester);
    });

    testWidgets('is the row of a party that waits', (tester) async {
      await pumpWaitlist(tester, size: tablet);
      final cards = rows(tester);
      expect(cards, hasLength(3));
      for (final card in cards) {
        expect(card.height, RowCard.minHeight);
      }
      for (var i = 1; i < cards.length; i++) {
        expect(cards[i].top - cards[i - 1].bottom, RowCard.gap);
      }
      expect(tester.getSize(key('party-seat:p1')).height, greaterThanOrEqualTo(48));
      await stop(tester);
    });

    testWidgets('is the row of a booked table', (tester) async {
      await pumpBook(
        tester,
        size: tablet,
        bookings: [
          Hub.booking('b1', 'Okafor', 6, time: '17:30', table: 'B5'),
          Hub.booking('b2', 'Chen', 4, time: '18:30', table: 'A7'),
          Hub.booking('b3', 'Silva', 2, time: '19:00'),
        ],
      );
      final cards = rows(tester);
      expect(cards, hasLength(3));
      for (final card in cards) {
        expect(card.height, RowCard.minHeight);
      }
      for (var i = 1; i < cards.length; i++) {
        expect(cards[i].top - cards[i - 1].bottom, RowCard.gap);
      }
      expect(tester.getSize(key('booking-seat:b1')).height, greaterThanOrEqualTo(48));
      await stop(tester);

      // two parties booked for one table are each told so on a line of its own: those rows are taller
      await pumpBook(tester, size: tablet);
      final told = find.ancestor(of: find.textContaining('is also held for').first, matching: find.byType(RowCard));
      expect(tester.getSize(told).height, greaterThan(RowCard.minHeight));
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('fits a small phone with large type on all three lists', (tester) async {
      await pumpChecks(tester, [cooking('o9'), table(1)], size: smallPhone, type: 1.4);
      expect(tester.takeException(), isNull);
      await stop(tester);
      await pumpWaitlist(tester, size: smallPhone, type: 1.4);
      expect(find.byType(RowCard), findsWidgets);
      expect(tester.takeException(), isNull);
      await stop(tester);
      await pumpBook(tester, size: smallPhone, type: 1.4);
      expect(find.byType(RowCard), findsWidgets);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });
  });

  group('the list of checks', () {
    final five = [for (var n = 1; n <= 5; n++) table(n)];

    testWidgets('is one column on a screen under 840 wide', (tester) async {
      await pumpChecks(tester, five, size: const Size(839, 800));
      final cards = rows(tester);
      expect(cards, hasLength(5));
      for (final card in cards) {
        expect((card.left, card.right), (edge, 839 - edge));
      }
      await stop(tester);
    });

    testWidgets('is two columns from 840, read across and then down', (tester) async {
      await pumpChecks(tester, five, size: const Size(839, 800));
      final inOne = listed(tester);
      await stop(tester);

      await pumpChecks(tester, five, size: const Size(840, 800));
      expect(listed(tester), inOne, reason: 'the same checks in the same order');
      final cards = rows(tester);
      const wide = (840 - 2 * edge - RowCard.gap) / 2;
      for (var i = 0; i < cards.length; i++) {
        final first = i.isEven;
        expect(cards[i].width, wide, reason: 'row $i');
        expect(cards[i].left, first ? edge : edge + wide + RowCard.gap, reason: 'row $i');
        expect(cards[i].top, cards[i - i % 2].top, reason: 'row $i stands level with the one beside it');
        if (i >= 2) expect(cards[i].top - cards[i - 2].bottom, RowCard.gap, reason: 'row $i');
      }
      // (the fifth has nothing beside it and is no wider for that)
      await stop(tester);
    });

    testWidgets('two rows side by side are one height, the taller one\'s', (tester) async {
      await pumpChecks(tester, [cooking('o9'), table(1), table(2)], size: const Size(840, 800));
      final long = tester.getRect(find.ancestor(of: key('ready-o9'), matching: find.byType(RowCard)));
      expect(long.height, greaterThan(RowCard.minHeight), reason: 'its words take two lines at this width');
      final cards = rows(tester);
      final beside = cards.firstWhere((card) => card.top == long.top && card.left != long.left);
      expect(beside.height, long.height);
      // a row with nothing beside it is as tall as its own words ask
      final alone = cards.firstWhere((card) => card.top != long.top);
      expect(alone.height, RowCard.minHeight);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('a tap on a row of either column opens that check', (tester) async {
      for (final at in [0, 1]) {
        await pumpChecks(tester, five, size: tablet);
        final name = listed(tester)[at]!;
        await tester.tapAt(rows(tester)[at].center);
        await tester.pumpAndSettle();
        final opened = tester.widget<OrderScreen>(find.byType(OrderScreen));
        expect('Table ${opened.orderId.replaceFirst('o', 'A')}', name);
        await stop(tester);
      }
    });
  });
}
