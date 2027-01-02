import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/expressive.dart';
import 'package:pos_app/screens/middle_words.dart';
import 'package:pos_app/screens/order_screen.dart';

import 'hub.dart';

/// A check that is asked of a hub that answers and does not give it (docs/through-an-outage.md): it does not
/// have it, or the app can make nothing of its answer. The check's place says so, with Try again. It stood on
/// a mark that turned for as long as somebody looked at it, without a word.
void main() {
  final notGiven = find.byKey(const ValueKey('check-away'));
  final reading = find.byType(ExpressiveLoadingIndicator);
  final again = find.descendant(of: notGiven, matching: find.widgetWithText(OutlinedButton, 'Try again'));

  Future<void> open(WidgetTester tester, Terminal t) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  String said(WidgetTester tester) =>
      tester.widget<MiddleWords>(find.descendant(of: notGiven, matching: find.byType(MiddleWords))).words;

  testWidgets('a check the hub does not have says so, and is there at Try again once the hub has it', (tester) async {
    final t = await terminal(tester);
    await open(tester, t);
    expect(said(tester), 'The hub has no such check.');
    expect(reading, findsNothing);

    t.hub.orders.add(table('o1', {'L1': line('Egg roll')}));
    await tester.tap(again);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(notGiven, findsNothing);
    expect(find.text('Egg roll'), findsWidgets);
    await stop(tester);
  });

  testWidgets('it comes by itself too: the check goes on being asked for', (tester) async {
    final t = await terminal(tester);
    await open(tester, t);
    expect(notGiven, findsOneWidget);
    t.hub.orders.add(table('o1', {'L1': line('Egg roll')}));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 500));
    expect(notGiven, findsNothing);
    expect(find.text('Egg roll'), findsWidgets);
    await stop(tester);
  });

  testWidgets('one whose answer this app cannot read says so, with Try again', (tester) async {
    final t = await terminal(tester);
    t.hub
      ..orders.add(table('o1', {'L1': line('Egg roll')}))
      ..check = {'lines': 'none'};
    await open(tester, t);
    expect(said(tester), 'This check could not be read. The hub and this app may be of different versions.');
    expect(reading, findsNothing);

    t.hub.check = null;
    await tester.tap(again);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(notGiven, findsNothing);
    expect(find.text('Egg roll'), findsWidgets);
    await stop(tester);
  });

  testWidgets('a check started here that the hub has not taken yet says nothing of the kind', (tester) async {
    final t = await terminal(tester);
    await t.outbox.add('o1', 'create', {'table': 'A1', 'guests': 2});
    await t.outbox.add('o1', 'add_line', {'line_id': 'L1', 'item': 'Hot tea', 'qty': 1});
    await open(tester, t);
    expect(notGiven, findsNothing);
    expect(find.byKey(const ValueKey('not-read-note')), findsNothing);
    expect(find.text('Hot tea'), findsWidgets);
    await stop(tester);
  });

  testWidgets('with a dish put on it here, the bar says that only that shows', (tester) async {
    final t = await terminal(tester);
    t.hub
      ..orders.add(table('o1', {'L1': line('Egg roll')}))
      ..check = {'lines': 'none'};
    await open(tester, t);
    await t.outbox.add('o1', 'add_line', {'line_id': 'L2', 'item': 'Hot tea', 'qty': 1});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Hot tea'), findsWidgets);
    expect(find.byKey(const ValueKey('not-read-note')), findsOneWidget);
    await stop(tester);
  });
}
