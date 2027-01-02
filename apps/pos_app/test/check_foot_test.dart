import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_look.dart' show Look, checkOf, fullFoot, longCheck, phone, smallPhone, tabletSide, tabletUp;
import 'hub.dart';
import 'look_leftovers_test.dart' show device, key, phoneLarge, phoneSide, smallSide, smallUsual;
import 'move_lines_test.dart' show holdRow, settleRows;
import 'pin_no_hub_test.dart' show deviceLetters;
import 'words_whole_test.dart' show notWhole;

const phoneSideLarge = (name: 'phone on its side with large type', size: Size(844, 390), type: 1.3);
const smallSideUsual = (name: 'small phone on its side', size: Size(568, 320), type: 1.0);

/// What stands under the dishes of a check: what came off it, what went on, the tax, the total, what was paid and what
/// is due (docs/how-much-fits.md, "Under the dishes of a check"). On a phone on its side all of that took the room
/// there is: no dish was in sight, and the total, Split, Bill and what is due stood under the edge of the screen.
void main() {
  setUpAll(deviceLetters);

  /// A check with every kind of row there is, on [look]: a table's, or one [toGo], which says what goes in its bag and
  /// has the button Labels too. [more] people paid a part of it than two. [also] is done to it before it is opened.
  Future<Terminal> pumpCheck(
    WidgetTester tester,
    Look look, {
    int more = 0,
    bool toGo = false,
    void Function(Hub hub, Map<String, dynamic> order)? also,
  }) async {
    final t = await terminal(tester);
    fullFoot(t.hub, toGo: toGo);
    final id = toGo ? 't2' : 'o1';
    final order = t.hub.orders.firstWhere((order) => order['order_id'] == id);
    for (var n = 0; n < more; n++) {
      (order['payments'] as Map<String, dynamic>)['Q$n'] = <String, dynamic>{
        'method': 'visa',
        'amount': '10.00',
        'by': 'Amy',
      };
    }
    also?.call(t.hub, order);
    device(tester, look);
    await tester.pumpWidget(MaterialApp(theme: PosTheme.light(), home: checkOf(t, id)));
    await tester.pumpAndSettle();
    if (find.byType(Tab).evaluate().isNotEmpty) {
      await tester.tap(theCheckTab);
      await tester.pumpAndSettle();
    }
    return t;
  }

  final dishes = key('check-list');
  final rows = {
    for (final row in ['discount-D1', 'discount-D2', 'charge-auto_gratuity', 'tax-exempt-row', 'paid-P1', 'paid-P2'])
      row: key(row),
  };

  for (final look in const <Look>[
    phone,
    phoneLarge,
    smallUsual,
    smallPhone,
    phoneSide,
    phoneSideLarge,
    smallSideUsual,
    smallSide,
    tabletUp,
    tabletSide,
  ]) {
    testWidgets('the total, its buttons, what is due and the dishes are all in view: ${look.name}', (tester) async {
      await pumpCheck(tester, look);
      expect(tester.takeException(), isNull);
      for (final part in ['split', 'bill', 'due']) {
        expect(key(part).hitTestable(), findsOneWidget, reason: part);
      }
      expect(tester.getSize(dishes).height, greaterThanOrEqualTo(110), reason: 'the dishes');
      expect(notWhole(tester, inside: key('check-foot')), isEmpty);
      await stop(tester);
    });
  }

  for (final look in const <Look>[phoneSide, phoneSideLarge, smallSideUsual, smallSide, smallPhone]) {
    testWidgets('without room for all of it, what came off and what was paid stand at the end of the dishes: '
        '${look.name}', (tester) async {
      await pumpCheck(tester, look);
      for (final MapEntry(key: name, value: row) in rows.entries) {
        await tester.ensureVisible(row);
        await tester.pump();
        expect(row.hitTestable(), findsOneWidget, reason: name);
        expect(
          find.descendant(of: dishes, matching: row),
          findsOneWidget,
          reason: name,
        );
      }
      expect(notWhole(tester, inside: dishes), isEmpty);
      // each does there what it did
      await tester.ensureVisible(rows['tax-exempt-row']!);
      await tester.pump();
      await tester.tap(rows['tax-exempt-row']!);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await stop(tester);
    });
  }

  for (final look in const <Look>[phone, tabletUp, tabletSide]) {
    testWidgets('with room it stands under them, all of it in view: ${look.name}', (tester) async {
      await pumpCheck(tester, look);
      final end = tester.getRect(dishes).bottom;
      for (final MapEntry(key: name, value: row) in rows.entries) {
        expect(row.hitTestable(), findsOneWidget, reason: name);
        expect(tester.getRect(row).top, greaterThanOrEqualTo(end), reason: name);
      }
      // and what was paid stays clear of the buttons over it
      expect(tester.getRect(key('paid-P1')).top, greaterThanOrEqualTo(tester.getRect(key('bill')).bottom + 4));
      expect(tester.getRect(key('due')).top, greaterThan(tester.getRect(key('paid-P2')).top));
      await stop(tester);
    });
  }

  for (final toGo in [false, true]) {
    for (final look in const <Look>[phone, phoneLarge, smallPhone]) {
      testWidgets('it goes under them the moment that leaves them 150: '
          '${toGo ? 'an order to go' : 'a table'}, ${look.name}', (tester) async {
        await pumpCheck(tester, look, toGo: toGo);
        Future<void> high(double high) async {
          tester.view.physicalSize = Size(look.size.width, high) * tester.view.devicePixelRatio;
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        final atTheEnd = find.descendant(of: dishes, matching: rows['tax-exempt-row']!);
        await high(1600);
        expect(atTheEnd, findsNothing);
        final rest = tester.getRect(dishes).top + tester.getSize(key('check-foot')).height;
        await high(rest + 151);
        expect(atTheEnd, findsNothing);
        await high(rest + 149);
        expect(atTheEnd, findsOneWidget);
        expect(tester.getSize(dishes).height, greaterThan(300), reason: 'they have the room of what went to their end');
        await stop(tester);
      });
    }
  }

  testWidgets('under one dish they stand right over the total, and stay there while the dish is in hand', (
    tester,
  ) async {
    await pumpCheck(
      tester,
      (name: 'a low window', size: const Size(844, 490), type: 1),
      toGo: true,
      also: (hub, order) {
        hub.check = {
          ...longCheck(),
          'lines': [
            {'line_id': 'L2', 'name': 'Egg roll', 'qty': 1, 'total': '4.00'},
          ],
          'subtotal': '4.00',
          'tax_lines': [
            {'name': 'Sales tax', 'rate_pct': '7.00', 'amount': '0.28'},
          ],
          'tax': '0.28',
          'total': '4.28',
        };
        (order['fields'] as Map<String, dynamic>).remove('bag');
        (order['lines'] as Map<String, dynamic>).remove('L1');
      },
    );
    final dish = key('check-row:line:L2'), end = key('check-end');
    final stood = tester.getRect(end);
    expect(stood.bottom, tester.getRect(key('check-foot')).top);
    expect(stood.top, greaterThan(tester.getRect(dish).bottom + 8));

    final hold = await holdRow(tester, find.descendant(of: dish, matching: find.bySubtype<Text>()).at(1));
    await settleRows(tester);
    expect(key('check-stack'), findsOneWidget);
    expect(tester.getRect(end), stood);
    // the last of it can still be brought over the places to drop the dish on
    await tester.drag(dishes, const Offset(0, -200), pointer: 7);
    await settleRows(tester);
    expect(tester.getRect(key('paid-P2')).bottom, lessThanOrEqualTo(tester.getRect(key('lot-targets')).top));
    await hold.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(end), stood);
    await stop(tester);
  });

  testWidgets('a foot that a keyboard leaves too little room shows its last rows, and nothing runs over the edge', (
    tester,
  ) async {
    await pumpCheck(tester, phone);
    final top = tester.getRect(dishes).top;
    tester.view.physicalSize = Size(phone.size.width, top + 40) * tester.view.devicePixelRatio;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(key('due').hitTestable(), findsOneWidget);
    expect(tester.getRect(key('check-foot')).bottom, top + 40);
    await stop(tester);
  });

  testWidgets('nor do fifteen who each paid a part of it take the dishes from the screen', (tester) async {
    await pumpCheck(tester, phone, more: 13);
    expect(tester.takeException(), isNull);
    expect(key('due').hitTestable(), findsOneWidget);
    expect(tester.getSize(dishes).height, greaterThanOrEqualTo(140));
    await tester.ensureVisible(key('paid-Q12'));
    await tester.pump();
    expect(key('paid-Q12').hitTestable(), findsOneWidget);
    await stop(tester);
  });

  for (final look in const <Look>[phone, phoneLarge, phoneSide, smallSide, tabletSide]) {
    testWidgets('"updating" under the total touches neither a button nor the row under it: ${look.name}', (
      tester,
    ) async {
      await pumpCheck(tester, look, toGo: true); // (no hub has priced this one: the total is the device's own)
      final word = tester.getRect(find.text('updating'));
      expect(word.right, lessThanOrEqualTo(tester.getRect(key('split')).left));
      final next = [key('paid-P1'), key('due')].firstWhere((row) => row.hitTestable().evaluate().isNotEmpty);
      expect(word.bottom, lessThanOrEqualTo(tester.getRect(next).top));
      await stop(tester);
    });
  }

  for (final (look, words) in const <(Look, String)>[
    (phone, 'Manager comp · on Peking Duck (Whole, carved at the table) · Mike approved'),
    (
      (name: 'a narrower phone', size: Size(360, 780), type: 1.0),
      'Manager comp · on Peking Duck (Whole, carved at the table)',
    ),
    (phoneLarge, 'Manager comp'),
  ]) {
    testWidgets('what came off says as much of itself as two lines hold: ${look.name}', (tester) async {
      await pumpCheck(tester, look);
      expect(find.descendant(of: rows['discount-D1']!, matching: find.text(words)), findsOneWidget);
      await stop(tester);
    });
  }

  testWidgets('one with a name of three lines says that alone, whole', (tester) async {
    const name = 'Winchester Chamber of Commerce members, every first Tuesday of the month';
    await pumpCheck(
      tester,
      phoneLarge,
      also: (hub, _) => ((hub.check!['discounts'] as List).first as Map<String, dynamic>)['name'] = name,
    );
    expect(find.descendant(of: rows['discount-D1']!, matching: find.text(name)), findsOneWidget);
    expect(notWhole(tester, inside: rows['discount-D1']), isEmpty);
    await stop(tester);
  });

  // (docs/discounts.md, "A big party's gratuity": nobody counted this table's guests, so the check asks)
  for (final look in const <Look>[phone, phoneLarge, smallPhone]) {
    testWidgets('a charge the check only offers is one of its rows, as tall as it says: ${look.name}', (tester) async {
      await pumpCheck(
        tester,
        look,
        also: (hub, order) {
          final check = hub.check!, gratuity = (check['charges'] as List).single as Map<String, dynamic>;
          hub.check = {
            ...check,
            'charges': <Map<String, dynamic>>[],
            'charge_table': [
              {...gratuity, 'min_party': 6, 'stands': 'waits'},
            ],
          };
          (order['fields'] as Map<String, dynamic>).addAll({'guests': 6, 'guests_guessed': 6});
        },
      );
      Future<void> high(double high) async {
        tester.view.physicalSize = Size(look.size.width, high) * tester.view.devicePixelRatio;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      final offered = key('charge-waits-auto_gratuity'), atTheEnd = find.descendant(of: dishes, matching: offered);
      await high(1600);
      expect((offered.hitTestable().evaluate().length, atTheEnd.evaluate().length), (1, 0));
      expect(notWhole(tester, inside: offered), isEmpty);
      final rest = tester.getRect(dishes).top + tester.getSize(key('check-foot')).height;
      await high(rest + 151);
      expect(atTheEnd, findsNothing);
      await high(rest + 149);
      expect(atTheEnd, findsOneWidget);
      await tester.ensureVisible(offered);
      await tester.pump();
      expect(notWhole(tester, inside: offered), isEmpty);
      await stop(tester);
    });
  }

  testWidgets('what was handed over has its comma, like every sum', (tester) async {
    await pumpCheck(tester, phone);
    expect(find.text('Paid cash (tendered 1,200.00)'), findsOneWidget);
    await stop(tester);
  });
}
