// A closed check that takes a dish opens again by itself, and the screen that sent the dish says so
// (docs/voids.md, "A closed check that takes a dish"; docs/outbox.md, "A check that opened again").
//
// The hub said it in its answer from the first day (`reopened`), and the app read past it: the check stood on
// the floor map again with money owed, and whoever had rung in the dish was told nothing (the shift test of
// 2026-12-25). A check that was closed on an earlier day stays closed (`stays_closed`): said the same way.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/not_added.dart';
import 'package:pos_app/outbox.dart';

import 'not_added_test.dart' show closed, desk, dish, mark, screen, voided;

const late = 'This check was already closed. It is open again, with what is owed.';

List<Map<String, dynamic>> opened(String orderId) => [
  {'order_id': orderId, 'op_id': '$orderId:hub-reopen-3', 'after': 'x', 'message': late},
];

const ofThursday =
    'This check was closed on Thursday, January 14, and stays closed. What was added is on it and in that day\'s '
    'report. Nothing went to the kitchen.';

List<Map<String, dynamic>> shut(String orderId) => [
  {'order_id': orderId, 'after': 'x', 'message': ofThursday},
];

/// What the line says of the news there is.
String line(Outbox outbox) => newsWords(outbox.takeNews());

void main() {
  test('it is said once, with the check\'s name and the hub\'s words', () async {
    final d = await desk();
    d.back.again['a1'] = opened('a1');
    final outbox = d.outbox();
    await d.api.order('a1');
    await outbox.add('a1', 'add_line', dish('Tiramisu'));
    await outbox.flush();
    expect(line(outbox), 'Table A1: this check was already closed. It is open again, with what is owed.');
    expect(outbox.takeNews(), isEmpty);
    // nothing was refused: the dish is on the check, and the card has no row for it
    expect(outbox.notAdded, isEmpty);
    outbox.dispose();
  });

  test('of a check this screen knows nothing of, in the hub\'s words alone', () async {
    final d = await desk();
    d.back.again['zz'] = opened('zz');
    final outbox = d.outbox();
    await outbox.add('zz', 'add_line', dish('Tiramisu'));
    await outbox.flush();
    expect(line(outbox), late);
    outbox.dispose();
  });

  test('several are one line that names them', () async {
    final d = await desk();
    d.back.again.addAll({'a1': opened('a1'), 'b4': opened('b4')});
    final outbox = d.outbox();
    await d.api.listOrders(status: 'open');
    await outbox.add('a1', 'add_line', dish('Tiramisu'));
    await outbox.add('b4', 'add_line', dish('Hot tea'));
    await outbox.flush();
    expect(line(outbox), '2 checks were closed and are open again, with what is owed: Table A1, Table B4');
    outbox.dispose();
  });

  test('and so are one that opened again and a step that was refused', () async {
    final d = await desk();
    d.back.noMore['b4'] = voided;
    d.back.again['a1'] = opened('a1');
    final outbox = d.outbox();
    await d.api.listOrders(status: 'open');
    await outbox.add('b4', 'add_line', dish('Hot tea'));
    await outbox.add('a1', 'add_line', dish('Tiramisu'));
    await outbox.flush();
    expect(
      line(outbox),
      'Not added to Table B4: This check was voided: nothing more goes on it. '
      'Table A1: this check was already closed. It is open again, with what is owed.',
    );
    outbox.dispose();
  });

  test('an answer that says it in a shape nobody can read says nothing, and stops nothing', () async {
    final d = await desk();
    for (final odd in <Object>[
      'yes',
      <Object>['a1', 7],
      <Object>[
        <String, dynamic>{'order_id': 7, 'message': late},
      ],
      <Object>[
        <String, dynamic>{'order_id': 'a1'},
      ],
    ]) {
      d.back.again['a1'] = odd;
      final outbox = d.outbox();
      await outbox.add('a1', 'add_line', dish('Tiramisu'));
      await outbox.flush();
      expect(outbox.pending, 0, reason: '$odd');
      expect(outbox.takeNews(), isEmpty, reason: '$odd');
      outbox.dispose();
    }
  });

  test('a check of an earlier day that stays closed is said by its name too', () async {
    final d = await desk();
    d.back.shut['a1'] = shut('a1');
    final outbox = d.outbox();
    await d.api.order('a1');
    await outbox.add('a1', 'add_line', dish('Tiramisu'));
    await outbox.flush();
    expect(
      line(outbox),
      'Table A1: this check was closed on Thursday, January 14, and stays closed. What was added is on it and in '
      'that day\'s report. Nothing went to the kitchen.',
    );
    expect(outbox.takeNews(), isEmpty);
    expect(outbox.notAdded, isEmpty, reason: 'nothing was refused: the dish is on that check');
    outbox.dispose();
  });

  test('several of them are one line, beside the ones that opened again', () async {
    final d = await desk();
    d.back.shut.addAll({'a1': shut('a1'), 'b4': shut('b4')});
    final outbox = d.outbox();
    await d.api.listOrders(status: 'open');
    await outbox.add('a1', 'add_line', dish('Tiramisu'));
    await outbox.add('b4', 'add_line', dish('Hot tea'));
    await outbox.flush();
    const both =
        '2 checks were closed on an earlier day and stay closed: Table A1, Table B4. What was added is on them, and '
        'nothing went to the kitchen';
    expect(line(outbox), both);
    d.back.shut.remove('a1');
    d.back.again['a1'] = opened('a1');
    await outbox.add('a1', 'add_line', dish('Tiramisu'));
    await outbox.add('b4', 'add_line', dish('Hot tea'));
    await outbox.flush();
    expect(
      line(outbox),
      'Table A1: this check was already closed. It is open again, with what is owed. Table B4: this check was closed '
      'on Thursday, January 14, and stays closed. What was added is on it and in that day\'s report. Nothing went '
      'to the kitchen.',
    );
    outbox.dispose();
  });

  testWidgets('that line stays until Dismiss is tapped as well', (tester) async {
    final d = await desk();
    d.back.shut['a1'] = shut('a1');
    final outbox = d.outbox();
    await d.api.order('a1');
    await tester.pumpWidget(MaterialApp(home: screen(d, outbox)));
    await outbox.add('a1', 'add_line', dish('Tiramisu'));
    await outbox.flush();
    await tester.pump();
    final said = find.textContaining('Table A1: this check was closed on Thursday, January 14, and stays closed.');
    expect(said, findsOneWidget);
    expect(mark, findsNothing);
    await tester.pump(const Duration(seconds: 30));
    expect(said, findsOneWidget);
    await tester.tap(find.widgetWithText(SnackBarAction, 'Dismiss'));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    outbox.dispose();
  });

  testWidgets('the line stays until Dismiss is tapped, and leaves no mark on the cloud', (tester) async {
    final d = await desk();
    d.back.again['a1'] = opened('a1');
    final outbox = d.outbox();
    await d.api.order('a1');
    await tester.pumpWidget(MaterialApp(home: screen(d, outbox)));
    await outbox.add('a1', 'add_line', dish('Tiramisu'));
    await outbox.flush();
    await tester.pump();
    final said = find.textContaining('Table A1: this check was already closed.');
    expect(said, findsOneWidget);
    expect(mark, findsNothing);
    await tester.pump(const Duration(seconds: 30));
    expect(said, findsOneWidget, reason: 'money is owed on that table: nobody is to miss it');
    await tester.tap(find.widgetWithText(SnackBarAction, 'Dismiss'));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    outbox.dispose();
  });

  testWidgets('with a refused step beside it, Show opens the card', (tester) async {
    final d = await desk();
    d.back.noMore['b4'] = closed;
    d.back.again['a1'] = opened('a1');
    final outbox = d.outbox();
    await d.api.listOrders(status: 'open');
    await tester.pumpWidget(MaterialApp(home: screen(d, outbox)));
    d.back.up = false;
    await outbox.add('b4', 'add_line', dish('Hot tea'));
    await outbox.add('a1', 'add_line', dish('Tiramisu'));
    d.back.up = true;
    await outbox.flush();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
    await tester.tap(find.widgetWithText(SnackBarAction, 'Show'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('not-added:b4')), findsOneWidget);
    outbox.dispose();
  });
}
