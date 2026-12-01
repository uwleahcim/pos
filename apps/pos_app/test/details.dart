import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/order_details.dart';

/// The details of a to-go order or a bar tab on the order itself (docs/order-details.md), as the tests
/// drive them: nothing is asked before an order opens, so a test that once filled in a form and tapped
/// Start opens the order, says its details there, and leaves it or rings a dish in.

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

/// Whether the rest of an order's details is open under its arrow.
bool detailsOpen(WidgetTester tester) => find.byKey(const ValueKey('order-details-more')).evaluate().isNotEmpty;

/// Opens the rest of an order's details by its arrow: the channel, how it leaves, when it is for, the
/// customer. Nothing happens to details that are open.
Future<void> openDetails(WidgetTester tester) async {
  if (!detailsOpen(tester)) await _tap(tester, 'details-more');
}

/// Closes them by the arrow, which keeps what was typed in them. A phone's buttons of when it is for lie
/// over the top of the menu while they are out: the word on the line that brought them out puts them back.
Future<void> closeDetails(WidgetTester tester) async {
  if (detailsOpen(tester)) await _tap(tester, 'details-more');
  if (find.byKey(const ValueKey('order-details-when')).evaluate().isNotEmpty) await _tap(tester, 'takeout-when-line');
}

/// Says when the order is for by one of its buttons on the line: `asap`, the minutes of a time button
/// (`30`), or `later`. On a phone the buttons come out from under the slim line first.
Future<void> pickWhen(WidgetTester tester, String id) async {
  if (find.byKey(ValueKey('when:$id')).evaluate().isEmpty) await _tap(tester, 'takeout-when-line');
  await _tap(tester, 'when:$id');
}

/// Which of those buttons is lit: `asap`, a time button's minutes, or `later`; null where there are none
/// on the screen (a phone's slim line, a catering order, a bar tab).
String? whenLit(WidgetTester tester) {
  for (final chip in tester.widgetList<ChoiceChip>(find.byType(ChoiceChip))) {
    final key = chip.key;
    if (key is ValueKey<String> && key.value.startsWith('when:') && chip.selected) return key.value.substring(5);
  }
  return null;
}

/// A new to-go order with its details open: **To go** on the list of checks, then the arrow on the order.
Future<void> newToGo(WidgetTester tester) async {
  await _tap(tester, 'to-go');
  await openDetails(tester);
}

/// Leaves the order by the back arrow. What its details say is kept as it goes, and a new order somebody
/// said something of (a name, a number, where it goes, when it is for) is opened by it.
Future<void> leaveOrder(WidgetTester tester) async {
  await tester.pageBack();
  await tester.pumpAndSettle();
}

/// Rings an egg roll in from the menu's appetizers: the first thing put on a new order opens it.
Future<void> ringDish(WidgetTester tester) async {
  await closeDetails(tester); // the details lie over the top of the menu while they are open
  if (find.byKey(const ValueKey('e:dinner:1:EGGROLL')).evaluate().isEmpty) await _tap(tester, 's:dinner/apps');
  await _tap(tester, 'e:dinner:1:EGGROLL');
}

/// What the order still misses before the kitchen can have it, as Send would say it; null when nothing.
String? missing(WidgetTester tester) => tester.state<OrderDetailsState>(find.byType(OrderDetails)).unfinished;

/// The fields written on an order since it was opened, each as it was last set. The details write as
/// they are said, so one change on the screen may be several operations.
Map<String, dynamic> written(Iterable<Map<String, dynamic>> ops) => {
  for (final op in ops)
    if (op['kind'] == 'set_field') ...(op['data'] as Map).cast<String, dynamic>(),
};
