import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/order_fields.dart';
import 'package:pos_app/order_ops.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/queue_store.dart';

import 'delivery_fee_no_hub_test.dart' show open, over;
import 'delivery_test.dart' show key;
import 'hub.dart';
import 'lot_test.dart' as lot show dropOn, pickUp;
import 'own_course_test.dart' show eggRoll, ring, tea;
import 'reading_nothing_failed_test.dart' show RatesKept, Slow, slowTerminal;
import 'table_moves_test.dart' show checkAt, floorThatMoves, seated;

/// A check taken while no hub answers, left and opened again (docs/through-an-outage.md). What a dish costs was
/// known to the screen it was rung in on and to nobody else until a hub had priced it. Opened again, the check
/// said "Total 0.00" with every dish on it: nobody could tell the table what it owed, and a check that owes
/// nothing closes at a tap. What the screen knew is kept beside the step that waits, so the check says the same
/// whoever opens it on this device, also after the app was closed.

/// The check these tests take in the outage.
const mine = 'o9';

/// What the device has kept of the last check it read, of a place that takes no tax: without that it says what the
/// dishes come to and no total.
const atWork = RatesKept({'tax_lines': <Map<String, dynamic>>[], 'tax_rate_pct': '0.00'});

/// The hub is gone. (A device has the menu and the floor on its disk. These terminals have none, so the hub
/// still tells those two.)
void cut(Slow slow) => slow.away = (url) => !url.path.startsWith('/menu') && url.path != '/floor';

/// A table's check that starts on this device.
Future<void> openedHere(Terminal t, String orderId, String table) => t.outbox.addAll(orderId, [
  createOp(Changed([Fields.table(table), Fields.orderType('dine_in')])),
]);

/// Everything the check on the screen says, its dishes and what is under them, in the order it stands there.
List<String> said(WidgetTester tester) => [
  for (final text in tester.widgetList<Text>(
    find.descendant(
      of: find.byWidgetPredicate((widget) => '${widget.runtimeType}' == '_TicketPanel'),
      matching: find.bySubtype<Text>(),
    ),
  ))
    if (text.data ?? text.textSpan?.toPlainText() case final words? when words.trim().isNotEmpty) words,
];

/// What it says the check comes to.
String total(WidgetTester tester) => said(tester).last;

void main() {
  testWidgets('it says the same total and the same prices when it is opened again', (tester) async {
    final (t, slow) = await slowTerminal(tester, (_) => false, cache: atWork);
    cut(slow);
    await openedHere(t, mine, 'B2');
    await open(tester, t, mine);
    await ring(tester, 'apps', eggRoll);
    await ring(tester, 'apps', eggRoll);
    await ring(tester, 'drinks', tea);
    final before = said(tester);
    expect(total(tester), '9.50');
    await open(tester, t, mine);
    expect(said(tester), before);
    await over(tester, t);
  });

  testWidgets('and when the app was closed meanwhile', (tester) async {
    final (t, slow) = await slowTerminal(tester, (_) => false, cache: atWork);
    cut(slow);
    await openedHere(t, mine, 'B2');
    await open(tester, t, mine);
    await ring(tester, 'apps', eggRoll);
    final before = said(tester);
    expect(total(tester), '3.50');
    // what waits is read back from the disk: words in a file, whatever the last run held
    final disk = MemoryStore()
      ..items.addAll((jsonDecode(jsonEncode(await t.outbox.store.load())) as List).cast<Map<String, dynamic>>());
    await over(tester, t);
    final outbox = Outbox(t.api, t.settings, store: disk);
    await outbox.restore();
    final again = Terminal(t.hub, t.api, outbox, t.photos, t.session, t.settings);
    await open(tester, again, mine);
    expect(said(tester), before);
    await over(tester, again);
  });

  testWidgets('dishes that go to another check are charged there', (tester) async {
    final (t, slow) = await slowTerminal(tester, (_) => false, cache: atWork);
    t.hub
      ..check = {
        'lines': [
          {'line_id': 'L1', 'name': 'Duck', 'qty': 1, 'unit_price': '20.00', 'total': '20.00'},
        ],
        'subtotal': '20.00',
        'tax': '0.00',
        'total': '20.00',
        'moves': true,
      }
      ..floor = floorThatMoves({
        'B5': [seated('o8', 'Ben', 's2')],
      })
      ..orders.add(checkAt('o1', 'A7', {'L1': line('Duck', rank: 1)}));
    await open(tester, t, 'o1');
    cut(slow);
    await openedHere(t, 'o8', 'B5');
    await ring(tester, 'apps', eggRoll);
    expect(total(tester), '23.50');
    // one the hub had priced, and one only this device knows of
    final (gesture, from) = await lot.pickUp(tester, 'Duck', ['Egg roll']);
    await lot.dropOn(tester, gesture, from, 'move');
    await tester.tap(key('move-to:o8'));
    await tester.pumpAndSettle();
    await open(tester, t, 'o8');
    expect(said(tester), containsAll(['Duck', '20.00', 'Egg roll', '3.50']));
    expect(total(tester), '23.50');
    await over(tester, t);
  });
}
