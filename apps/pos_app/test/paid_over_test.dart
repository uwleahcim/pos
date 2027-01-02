import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/session.dart';

import 'hub.dart';

/// A check more was paid on than it comes to (docs/voids.md, "A check that is paid already"): a dish came off
/// after the guest had paid, or two people took the money for it while no hub answered. Its foot read "Due
/// 0.00", like that of any paid check, and nobody was told that there is money to give back.

Finder key(String key) => find.byKey(ValueKey(key));

Map<String, dynamic> bill({required String total, required String paid, String due = '0.00'}) => {
  'lines': [
    {'line_id': 'L1', 'name': 'Egg roll', 'qty': 1, 'total': total},
  ],
  'subtotal': total,
  'tax_rate_pct': '7.00',
  'tax': '0.00',
  'total': total,
  'payments': [
    {'payment_id': 'P1', 'method': 'cash', 'amount': paid, 'by': 'Amy'},
  ],
  'paid': paid,
  'due': due,
};

Future<Terminal> pumpCheck(WidgetTester tester, Map<String, dynamic> check, {Size size = const Size(1100, 800)}) async {
  final t = await terminal(tester);
  t.session.staff = const Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');
  t.hub.check = check;
  t.hub.orders.add({
    ...table('o1', {'L1': line('Egg roll', fired: true)}),
    'payments': {
      'P1': {'method': 'cash', 'amount': check['paid'], 'by': 'Amy'},
    },
  });
  tester.view.physicalSize = size;
  await tester.pumpWidget(
    MaterialApp(
      theme: PosTheme.light(),
      home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

List<String> words(WidgetTester tester, String row) => [
  for (final text in tester.widgetList<Text>(find.descendant(of: key(row), matching: find.byType(Text))))
    text.data ?? '',
];

void main() {
  test('how much more was paid than a check comes to, and nothing where it is not more', () {
    String? over(String total, String paid) => Check.fromJson(bill(total: total, paid: paid)).over;
    expect(over('6.96', '13.92'), '6.96');
    expect(over('0.00', '5.00'), '5.00'); // every dish came off after it was paid
    expect(over('6.96', '6.96'), isNull);
    expect(over('45.01', '20.00'), isNull);
  });

  testWidgets('the foot of a check paid over says by how much, in red, where what is due stands', (tester) async {
    await pumpCheck(tester, bill(total: '6.96', paid: '13.92'));
    expect(words(tester, 'due'), ['Paid over', '6.96']);
    final amount = tester.widget<Text>(find.descendant(of: key('due'), matching: find.text('6.96')));
    expect(amount.style?.color, PosTheme.light().colorScheme.error);
    await stop(tester);
  });

  testWidgets('one that is paid says so as it did, and the row is as high either way', (tester) async {
    await pumpCheck(tester, bill(total: '6.96', paid: '6.96'));
    expect(words(tester, 'due'), ['Due', '0.00']);
    final paid = tester.getRect(key('due'));
    await stop(tester);
    await pumpCheck(tester, bill(total: '6.96', paid: '13.92'));
    expect(tester.getRect(key('due')), paid);
    await stop(tester);
  });
}
