import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/delivery_fee.dart';
import 'package:pos_app/local_order.dart';
import 'package:pos_app/order_fields.dart';
import 'package:pos_app/order_ops.dart';
import 'package:pos_app/screens/order_screen.dart';

import 'catering_test.dart' show tapKey;
import 'delivery_fee_test.dart' show carried, delivery;
import 'delivery_test.dart' show key;
import 'hub.dart';
import 'reading_nothing_failed_test.dart' show Slow, slowTerminal;

/// What a delivery costs, on a screen that reaches no hub (docs/delivery.md, "The delivery fee"). A screen says
/// which price was picked and the hub writes what it comes to, so an order taken in an outage showed a total
/// without its fee: the customer on the phone was told too little, and the driver asked for more at the door.
/// The device has the location's list from the last time it read it, and reckons its own total by that until
/// the hub has answered.

/// One duck on a delivery whose hub adds up [fee] for the way there, with the taxes a check says.
Map<String, dynamic> checkWith(String fee, {required String total}) => {
  'order_type': 'takeout',
  'lines': [
    {'line_id': 'L1', 'name': 'Duck', 'qty': 1, 'unit_price': '20.00', 'total': '20.00', 'tax_class': 'food'},
  ],
  'subtotal': '20.00',
  'charges': [
    {
      'charge_id': 'fee:delivery',
      'name': 'Delivery fee',
      'kind': 'amount',
      'value': fee,
      'amount': fee,
      'gratuity': false,
      'automatic': false,
      'taxed': false,
      'tax_class': null,
    },
  ],
  'charge_total': fee,
  'charge_table': <Object>[],
  'tax_rate_pct': '7.00',
  'tax': '1.40',
  'tax_lines': [
    {'component': 'state', 'name': 'Tax', 'jurisdiction': 'MA', 'rate_pct': '7.00', 'amount': '1.40'},
  ],
  'tax_table': {
    'rounding': 'total',
    'rates': [
      {'component': 'state', 'name': 'Tax', 'jurisdiction': 'MA', 'rate_pct': '7.00'},
    ],
    'classes': {
      'default': ['state'],
    },
  },
  'total': total,
  'due': total,
};

/// The order screen on [orderId], as somebody opens it.
Future<void> open(WidgetTester tester, Terminal t, String orderId) async {
  await tester.pumpWidget(
    MaterialApp(
      home: OrderScreen(
        key: UniqueKey(),
        api: t.api,
        outbox: t.outbox,
        photos: t.photos,
        orderId: orderId,
        session: t.session,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The test is over, and so is the outage: nothing waits to try the hub again in three seconds.
Future<void> over(WidgetTester tester, Terminal t) async {
  await stop(tester);
  t.outbox.dispose();
}

/// The fee's row of the check, as it reads; null where the check has none.
String? feeRow(WidgetTester tester) {
  final row = key('charge-fee:delivery');
  if (row.evaluate().isEmpty) return null;
  return [
    for (final text in tester.widgetList<Text>(find.descendant(of: row, matching: find.bySubtype<Text>()))) text.data,
  ].join(' ');
}

/// A terminal that read Linda's delivery, its check and the prices, and has lost the hub since.
Future<(Terminal, Slow)> cutOff(WidgetTester tester) async {
  final (t, slow) = await slowTerminal(tester, (_) => false);
  t.hub
    ..delivers = true
    ..deliveryFees = Hub.customFees
    ..check = checkWith('5.00', total: '26.40')
    ..orders.add(delivery(fee: carried('4.5', '5.00')));
  await open(tester, t, 'o1');
  expect((feeRow(tester), find.text('26.40').evaluate().length), ('Delivery fee 5.00', 1));
  slow.away = (_) => true;
  return (t, slow);
}

void main() {
  group('the price somebody picked, laid over the order by this device', () {
    final fees = DeliveryFees.fromJson(Hub.customFees);
    OrderFee? fee(Object? picked, [DeliveryFees? by]) =>
        withLocalOps(Order.fromJson(delivery(fee: carried('4.5', '5.00'))), [
          {
            'op_id': 'x',
            'kind': 'set_field',
            'data': {'delivery_fee': picked},
          },
        ], fees: by).deliveryFee;

    test('it is the price of the list this device read last', () {
      expect(fee(FeePick.field('8'), fees), OrderFee.of(carried('8', '8.50')));
      expect(fee(FeePick.field(FeePick.none), fees), const OrderFee());
      final typed = fee(FeePick.field(FeePick.typed('12.5')), fees);
      expect((typed?.custom, typed?.amount), (true, '12.50'));
      const measured = Measured(miles: '7.2', minutes: 15);
      expect(fee(FeePick.field('8', measured: measured), fees)?.measured, measured);
    });

    test('with no list, or a price that is not on it, nobody here knows what it costs', () {
      expect(fee(FeePick.field('8')), isNull);
      expect(fee(FeePick.field('11'), fees), isNull);
    });

    test('what the hub wrote stands as it wrote it', () {
      expect(fee(carried('8', '7.00'), fees), OrderFee.of(carried('8', '7.00')));
    });
  });

  testWidgets('another price picked is on the check at once, and in its total', (tester) async {
    final (t, _) = await cutOff(tester);
    await tapKey(tester, 'leaving-chip');
    await tapKey(tester, 'fee:8');
    expect(feeRow(tester), 'Delivery fee 8.50');
    expect(find.text('29.90'), findsOneWidget);
    // the hub is told which price was picked, and no amount
    expect(t.outbox.pendingOps.single['data'], containsPair('delivery_fee', {'up_to': '8'}));
    await over(tester, t);
  });

  testWidgets('no fee on purpose, and a customer who comes for it after all, are charged none', (tester) async {
    final (t, _) = await cutOff(tester);
    await tapKey(tester, 'leaving-chip');
    await tapKey(tester, 'fee:none');
    expect(feeRow(tester), isNull);
    expect(find.text('21.40'), findsOneWidget);
    await tapKey(tester, 'fee:2');
    expect(feeRow(tester), 'Delivery fee 3.00');
    await tapKey(tester, 'handover:pickup');
    expect(feeRow(tester), isNull);
    expect(find.text('21.40'), findsOneWidget);
    await over(tester, t);
  });

  testWidgets('a delivery taken in the outage has its fee, and has it still when it is opened again', (tester) async {
    final (t, slow) = await cutOff(tester);
    // (a device has the prices on its disk; these terminals have none, so the hub still tells them)
    slow.away = (url) => url.path != '/settings/delivery_fee';
    await t.outbox.addAll('o9', [
      createOp(
        Changed([
          Fields.orderType('takeout'),
          Fields.handover('delivery'),
          Fields.address('9 Oak Street, Winchester, MA 01890'),
          Fields.deliveryFee(FeePick.field('4.5')),
        ]),
      ),
      ('add_line', {'line_id': 'N1', 'item': 'Duck', 'qty': 1}),
    ]);
    for (final time in ['first', 'again']) {
      await open(tester, t, 'o9');
      expect(feeRow(tester), 'Delivery fee 5.00', reason: time);
    }
    await over(tester, t);
  });
}
