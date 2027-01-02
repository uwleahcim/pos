// The box a dish was held open in, once the menu under it is gone: the check was closed at another screen
// meanwhile, and where the menu stood it says "This check is closed" (docs/outbox.md, "A check that opened
// again"; docs/eighty-six.md).
//
// Found by tapping at random beside a dinner that was running (the shift test of 2026-12-25): 86 in that box
// did nothing, and neither did Add. The dish somebody had just picked the choices of was on no check, and
// nobody was told.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/menu_panel.dart';

import 'delivery_fee_test.dart' show pumpOrder;
import 'hub.dart';

const gone = 'This check is closed. Reopen it to add items.';

/// Table A1 at the screen, General Tso's held open in its box, and the check closed at another screen then.
Future<Terminal> closedUnderTheBox(WidgetTester tester) async {
  final order = table('o1', {'L1': line('Egg Roll', course: '1', fired: true)});
  final t = await pumpOrder(tester, order);
  await tester.tap(find.text("Chef's Specials"));
  await tester.pumpAndSettle();
  await tester.longPress(find.text("General Tso's Chicken"));
  await tester.pumpAndSettle();
  await tester.pump(const Duration(milliseconds: 200)); // the price asked for
  await tester.pumpAndSettle();
  expect(find.byType(ItemSheet), findsOneWidget);
  order['status'] = 'closed';
  await tester.pump(const Duration(seconds: 3)); // the check is read again
  await tester.pumpAndSettle();
  expect(find.text(gone), findsOneWidget, reason: 'the menu went from under the box');
  expect(find.byType(MenuPanel), findsNothing);
  expect(find.byType(ItemSheet), findsOneWidget, reason: 'nothing closes by itself under a finger');
  return t;
}

void main() {
  testWidgets('Add puts the dish on the check, as it did a moment before', (tester) async {
    final t = await closedUnderTheBox(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(find.byType(ItemSheet), findsNothing);
    final (order, op) = t.hub.sent.single;
    expect((order, op['kind']), ('o1', 'add_line')); // (the hub opens the check again, and the screen says so)
    expect((op['data'] as Map)['item_id'] ?? (op['data'] as Map)['item'], isNotNull);
    await stop(tester);
  });

  testWidgets('86 opens the board of the dish', (tester) async {
    final t = await closedUnderTheBox(tester);
    await tester.tap(find.byTooltip("86 General Tso's Chicken"));
    await tester.pumpAndSettle();
    expect(find.byType(EightySixDialog), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('out:GTC:pint')));
    await tester.pumpAndSettle();
    expect(t.hub.boardChanges.single, {'target_id': 'GTC:pint', 'status': 'sold_out', 'by': 'Amy'});
    await stop(tester);
  });

  testWidgets('a voided check says that it was voided, and not that it can be opened again', (tester) async {
    final order = table('o1', {'L1': line('Egg Roll', course: '1', fired: true)})..['status'] = 'void';
    await pumpOrder(tester, order);
    expect(find.text('This check was voided. Nothing more goes on it.'), findsOneWidget);
    expect(find.textContaining('Reopen'), findsNothing);
    await stop(tester);
  });

  testWidgets('Cancel leaves the check closed, with nothing sent', (tester) async {
    final t = await closedUnderTheBox(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(ItemSheet), findsNothing);
    expect(find.text(gone), findsOneWidget);
    expect(t.hub.sent, isEmpty);
    await stop(tester);
  });
}
