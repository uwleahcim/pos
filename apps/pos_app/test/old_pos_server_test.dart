import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/order_fields.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/orders_screen.dart';

import 'hub.dart';

/// A table's check as the hub makes it from the old POS's order ([oldPos]) or as a screen here opens it,
/// with one dish sent.
Map<String, dynamic> check(String id, String table, {String? server, bool oldPos = true}) => {
  'order_id': id,
  'status': 'open',
  'fields': {
    'table': table,
    'order_type': 'dine_in',
    'server': ?server,
    if (oldPos) 'old_pos': {'number': '15', 'day': '2026-12-13'},
  },
  'lines': {'$id-1': line('Fried Dumplings', fired: true)},
  'fired': {'*': '1'},
};

void main() {
  test('only a check from the old POS that names a server says one', () {
    expect(
      oldPosServer({
        'server': 'MGR',
        'old_pos': {'number': '15'},
      }),
      'MGR',
    );
    expect(
      oldPosServer({
        'server': ' ',
        'old_pos': {'number': '15'},
      }),
      isNull,
    );
    expect(
      oldPosServer({
        'old_pos': {'number': '15'},
      }),
      isNull,
    );
    expect(oldPosServer({'server': 'Amy', 'server_id': 's1'}), isNull); // a check opened here
  });

  testWidgets('the list of checks marks an old POS check and says whose table it is', (tester) async {
    final t = await terminal(tester, role: 'manager');
    t.hub.orders.addAll([check('o1', 'A1', server: 'MGR'), check('o2', 'A2', server: 'Amy', oldPos: false)]);
    await tester.pumpWidget(
      MaterialApp(
        home: OrdersScreen(
          api: t.api,
          outbox: t.outbox,
          settings: t.settings,
          session: t.session,
          camera: NoCamera(),
          photos: t.photos,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('List of checks'));
    await tester.pumpAndSettle();
    expect(find.text('1 items · open · fired · MGR'), findsOneWidget);
    expect(find.text('1 items · open · fired'), findsOneWidget); // a check opened here says it as before
    // and the row of the old POS's check is marked "DOS"; no other is
    expect(find.descendant(of: find.byKey(const ValueKey('old-pos-o1')), matching: find.text('DOS')), findsOne);
    expect(find.byKey(const ValueKey('old-pos-o2')), findsNothing);
    expect(find.text('DOS'), findsOne);
    await stop(tester);
  });

  testWidgets('an old POS check names its server in its title', (tester) async {
    final t = await terminal(tester);
    // a counter's screen: the bar has room for the whole title beside its buttons
    tester.view.physicalSize = Size(1600 * tester.view.devicePixelRatio, 900 * tester.view.devicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    t.hub.orders.add(check('o1', 'A1', server: 'MGR'));
    await tester.pumpWidget(
      MaterialApp(
        home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Table A1 · MGR · open'), findsOneWidget);
    await stop(tester);
  });
}
