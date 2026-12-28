import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/screens/hand_over.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/session.dart';

import 'hub.dart';

/// The change to hand back, and what it says when the hub did not write the money down (docs/voids.md, "A
/// check that is paid already"). The box comes at the tap, before the hub has answered: cash waits for
/// nobody. Where somebody else was paid for the same check a moment before, the hub refuses the second
/// payment, and "Change $4.99" would send the guest off having paid twice: all of it goes back.

const paidToBen = 'This check is paid already: \$45.01 in cash, taken by Ben.';

Finder key(String key) => find.byKey(ValueKey(key));

Future<void> tap(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what);
  await tester.pumpAndSettle();
  await tester.tap(what);
  await tester.pumpAndSettle();
}

const bill = {
  'lines': [
    {'line_id': 'L1', 'name': 'Egg roll', 'qty': 1, 'total': '42.07'},
  ],
  'subtotal': '42.07',
  'tax_rate_pct': '7.00',
  'tax': '2.94',
  'total': '45.01',
  'payments': <Object>[],
  'paid': '0.00',
  'due': '45.01',
};

/// Amy at a table that owes 45.01, with 50 in cash in her hand and Close tapped.
Future<Terminal> paysInCash(WidgetTester tester, {String? refused, Completer<void>? answers, Size? size}) async {
  final t = await terminal(tester);
  t.session.staff = const Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');
  t.hub.voids = {
    'approval': 'manager',
    'reasons': [
      {'id': 'rung-in-wrong', 'name': 'Rung in wrong'},
    ],
    'unpaid_reasons': [
      {'id': 'left', 'name': 'Left without paying'},
    ],
  };
  t.hub.check = bill;
  t.hub.orders.add(table('o1', {'L1': line('Egg roll', fired: true)}));
  if (size != null) tester.view.physicalSize = size;
  await tester.pumpWidget(
    MaterialApp(
      home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
    ),
  );
  await tester.pumpAndSettle();
  t.hub.paidAlready = refused;
  t.hub.stepsHeld = answers;
  await tap(tester, find.text('Close').evaluate().isEmpty ? find.byTooltip('Close') : find.text('Close'));
  await tap(tester, key('pay:cash'));
  await tap(tester, key('tender:50.00'));
  await tap(tester, key('pay-send'));
  return t;
}

void main() {
  testWidgets('the change is said with what was handed over', (tester) async {
    await paysInCash(tester);
    expect(find.text('Change \$4.99'), findsOneWidget);
    expect(find.text('\$50.00 handed over for \$45.01'), findsOneWidget);
    await tap(tester, find.text('Done'));
    expect(key('change-due'), findsNothing);
    await stop(tester);
  });

  for (final (name, size) in [('a tablet', const Size(1100, 800)), ('a phone', const Size(390, 844))]) {
    testWidgets('on $name, money the hub did not write down goes back whole, and the box stands still', (tester) async {
      final answers = Completer<void>();
      final t = await paysInCash(tester, refused: paidToBen, answers: answers, size: size);
      expect(find.text('Change \$4.99'), findsOneWidget); // at the tap: nobody waits for the hub with cash in hand
      final done = tester.getRect(find.text('Done'));
      final box = tester.getRect(find.byType(AlertDialog));

      answers.complete();
      await tester.pumpAndSettle();
      expect(find.text('Change \$4.99'), findsNothing);
      expect(find.text('Give back \$50.00'), findsOneWidget);
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.text(paidToBen)), findsOneWidget);
      expect((tester.getRect(find.text('Done')), tester.getRect(find.byType(AlertDialog))), (done, box));

      // whoever taps Done has read it: no line is left to dismiss over the foot of the check, and no red mark
      expect(t.outbox.notAdded, hasLength(1));
      await tap(tester, find.text('Done'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(t.outbox.notAdded, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
      await stop(tester);
    });
  }

  testWidgets('a tap beside the box leaves the line: nobody has said that they read it', (tester) async {
    final t = await paysInCash(tester, refused: paidToBen);
    expect(find.text('Give back \$50.00'), findsOneWidget);
    await tester.tapAt(const Offset(8, 400));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.descendant(of: find.byType(SnackBar), matching: find.textContaining(paidToBen)), findsOneWidget);
    expect(t.outbox.notAdded, hasLength(1));
    await stop(tester);
  });

  testWidgets('an order handed over from a list says the same', (tester) async {
    final t = await terminal(tester);
    t.hub.paidAlready = paidToBen;
    final order = Order.fromJson({
      ...table('o2', {'L1': line('Egg roll', fired: true)}),
      'fields': {'order_type': 'takeout', 'stage': 'ready'},
      'due': '45.01',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => unawaited(setToGoStage(context, outbox: t.outbox, order: order, stage: 'picked_up')),
            child: const Text('Picked up'),
          ),
        ),
      ),
    );
    await tap(tester, find.text('Picked up'));
    await tap(tester, key('pay:cash'));
    await tap(tester, key('tender:50.00'));
    await tap(tester, key('pay-send'));
    expect(find.text('Give back \$50.00'), findsOneWidget);
    await stop(tester);
  });
}
