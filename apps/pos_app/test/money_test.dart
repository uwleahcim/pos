import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/money.dart';
import 'package:pos_app/screens/pay_dialog.dart';

/// Money and rates read exactly (lib/money.dart). What an amount comes to is held to the hub's own worked
/// examples in golden_contract_test.dart; here is the rest of what a number is and does, and the screens
/// that take an amount somebody typed.
void main() {
  group('a sum as a person reads it', () {
    test('has a comma after its thousands, whatever stands around it', () {
      expect(grouped('58.60'), '58.60');
      expect(grouped('999.99'), '999.99');
      expect(grouped('1250.35'), '1,250.35');
      expect(grouped('12345.50'), '12,345.50');
      expect(grouped('1234567.89'), '1,234,567.89');
      expect(grouped('-1250.35'), '-1,250.35');
      expect(grouped('\u22121250.35'), '\u22121,250.35'); // what was paid, on a check
      expect(grouped('(1200.00)'), '(1,200.00)'); // what a comp took off
      expect(grouped('1000'), '1,000');
      expect(grouped(''), ''); // nothing said
      expect(grouped('1,250.35'), '1,250.35'); // written so already
    });

    test('and with its dollar sign both places of the cents', () {
      expect(dollars('58.60'), r'$58.60');
      expect(dollars('12345.5'), r'$12,345.50');
      expect(dollars('1000'), r'$1,000.00');
      expect(dollars('1234567.89'), r'$1,234,567.89');
      expect(dollars('-2.00'), r'-$2.00');
      expect(dollars('-1250.35'), r'-$1,250.35');
      expect(dollars('0'), r'$0.00');
      expect(dollars(''), r'$0.00');
      // a sum that is not known is a dash, not a dash with a dollar's sign and two noughts
      expect((dollars(notKnown), grouped(notKnown)), (notKnown, notKnown));
    });
  });

  group('a number as it is written', () {
    test('keeps every place: a rate is not cut to hundredths', () {
      expect(Dec.tryParse('6.875').toString(), '6.875');
      expect((Dec.tryParse('6.25')! + Dec.tryParse('0.75')!).toString(), '7.00');
      expect((Dec.tryParse('6.875')! + Dec.tryParse('2.5')!).toString(), '9.375');
      expect(Dec.tryParse('-0.5').toString(), '-0.5');
      expect(Dec.tryParse(' 12 ').toString(), '12');
    });

    test('is one number however it is written', () {
      expect(Dec.tryParse('50'), Dec.tryParse('50.0'));
      expect(Dec.tryParse('5e1'), Dec.tryParse('50'));
      expect(Dec.tryParse('50').hashCode, Dec.tryParse('50.000').hashCode);
      expect(Dec.tryParse('.5'), Dec.tryParse('0.50'));
      expect(Dec.tryParse('1.15')! < Dec.tryParse('1.2')!, isTrue);
      expect(Dec.tryParse('100')! >= Dec.whole(100), isTrue);
      expect(Dec.tryParse('-3')! < Dec.zero, isTrue);
    });

    test('is none where the hub reads none', () {
      for (final text in [
        null,
        '',
        ' ',
        '.',
        '-',
        'abc',
        'NaN',
        'Infinity',
        '-Infinity',
        '1,000',
        '0x10',
        '1.2.3',
        '1e',
      ]) {
        expect(Dec.tryParse(text), isNull, reason: '"$text"');
      }
      expect(Dec.tryParse('1e12'), isNotNull); // a million million is the widest
      expect(Dec.tryParse('1e13'), isNull);
      expect(Dec.tryParse('1e400'), isNull); // and nothing is worked out on digits without end
      expect(Dec.tryParse('1${'0' * 80}'), isNull);
    });

    test('rounds to the cent with a half going up, away from nothing below it', () {
      expect(Dec.tryParse('1.005')!.cents, 101); // 1.00 through a double, which holds 1.00499999999999989
      expect(Dec.tryParse('1.004')!.cents, 100);
      expect(Dec.tryParse('-1.005')!.cents, -101);
      expect(Dec.tryParse('0.285')!.cents, 29);
      expect(Dec.tryParse('17.9')!.cents, 1790);
      expect(Dec.tryParse('1.019')!.centsDown, 101);
      expect(Dec.tryParse('-1.011')!.centsDown, -102);
    });

    test('the whole of a number is what stands before the point, towards less', () {
      expect((Dec.tryParse('34.5')!.floor, Dec.tryParse('34.999')!.floor, Dec.whole(34).floor), (34, 34, 34));
      expect((Dec.tryParse('0.4')!.floor, Dec.tryParse('-0.4')!.floor, Dec.tryParse('-2')!.floor), (0, -1, -2));
    });

    test('a rate of a hundred dollars is read whole, to as many places as it is written', () {
      expect(percentOf(10000, '6.875'), 688); // 6.87 on a rate cut to hundredths
      expect(percentOf(10000, '6.25'), 625);
      expect(percentOf(1795, '6.25'), 112);
      expect(percentOf(1000, 'abc'), 0);
    });

    test('an amount typed is dollars and cents or it is refused', () {
      expect(typedCents('12.5'), 1250);
      expect(typedCents('12.50'), 1250);
      expect(typedCents('12.500'), 1250);
      expect(typedCents('12.505'), isNull);
      expect(typedCents('-1'), isNull);
      expect(typedCents('-1', signed: true), -100);
      expect(typedCents('1000000'), 100000000);
      expect(typedCents('1000000.01'), isNull);
      expect(typedCents('NaN'), isNull);
    });

    test('an amount is shared out to the nearest cent, however large the sum it is worked out on', () {
      expect((divided(7, 2), divided(-7, 2), divided(1, 3), divided(2, 3), divided(0, 5)), (4, -4, 0, 1, 0));
      // what one dish bears of a discount: the discount times what the dish is worth, over the check
      expect(divided(500, 3250, times: 250), 38); // 38.46
      expect(divided(-500, 3250, times: 250), -38);
      // on a check of tens of millions the product is past what a whole number of 64 bits holds
      expect(divided(9000000000, 9000000001, times: 9000000000), 8999999999);
      expect(divided(7500000000, 15000000000, times: 9000000000), 4500000000);
    });

    test('an amount goes to the nearest step of cents, a half going up', () {
      expect((nearest(2570, 25), nearest(2562, 25), nearest(2563, 25)), (2575, 2550, 2575));
      expect((nearest(1050, 100), nearest(1049, 100), nearest(1375, 100), nearest(0, 100)), (1100, 1000, 1400, 0));
      expect(nearest(2570, 1), 2570);
    });

    test('cents are written back as the hub writes an amount', () {
      expect(money(1795), '17.95');
      expect(money(5), '0.05');
      expect(money(-250), '-2.50');
      expect(money(cents('1.15') * 3), '3.45');
    });
  });

  group('cash on the pay dialog', () {
    Future<void> pumpPay(WidgetTester tester, {bool partial = false}) => tester.pumpWidget(
      MaterialApp(
        home: PayDialog(due: '10.71', channel: 'phone', partial: partial),
      ),
    );
    bool canPay(WidgetTester tester) =>
        tester.widget<FilledButton>(find.byKey(const ValueKey('pay-send'))).onPressed != null;

    testWidgets('what is handed over is read to the cent as typed', (tester) async {
      await pumpPay(tester);
      await tester.enterText(find.byKey(const ValueKey('tendered')), '20.5');
      await tester.pump();
      expect(find.text('Change \$9.79'), findsOneWidget);
      expect(canPay(tester), isTrue);
    });

    testWidgets('an amount finer than cents is no amount: it is not rounded one way or the other', (tester) async {
      await pumpPay(tester);
      await tester.enterText(find.byKey(const ValueKey('tendered')), '20.005');
      await tester.pump();
      expect(find.text('Not enough'), findsOneWidget);
      expect(canPay(tester), isFalse);
    });

    testWidgets('a part taken now is read the same way', (tester) async {
      await pumpPay(tester, partial: true);
      await tester.enterText(find.byKey(const ValueKey('pay-amount')), '5.005');
      await tester.pump();
      expect(find.text(r'From $0.01 to $10.71'), findsOneWidget);
      expect(canPay(tester), isFalse);
      await tester.enterText(find.byKey(const ValueKey('pay-amount')), '5.5');
      await tester.pump();
      expect(find.text('A deposit: \$5.21 stays due'), findsOneWidget);
      expect(canPay(tester), isTrue);
    });
  });
}
