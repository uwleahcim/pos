import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/sales_report.dart';
import 'package:pos_app/screens/sales_screen.dart';

import 'hub.dart';
import 'sales_report_test.dart' show at, pumpSales, row, tapKey, theWeek, today, week;

/// Sales by server over any days (docs/sales-report.md, "By server"): a row for each person the checks of
/// the days name as their server, beside the same person in the days before. The hub does every sum; these
/// tests are about the screen saying what the hub said, finding each person among the days before, and
/// saying nothing where the hub said nothing.

/// One person as the hub says them. [voids], [voided] and [rang] are each how many and what they came to.
Map<String, dynamic> person(
  String? id,
  String name, {
  int checks = 0,
  int guests = 0,
  String gross = '0.00',
  String discounts = '0.00',
  int discountCount = 0,
  String? net,
  String? perCheck,
  String? perGuest,
  (int, String) voids = (0, '0.00'),
  (int, String) voided = (0, '0.00'),
  (int, String) rang = (0, '0.00'),
}) => {
  'staff_id': id,
  'name': name,
  'checks': checks,
  'guests': guests,
  'gross': gross,
  'discounts': discounts,
  'discount_count': discountCount,
  'net': net ?? gross,
  'per_check': perCheck,
  'per_guest': perGuest,
  'voids': {'count': voids.$1, 'amount': voids.$2},
  'voided_checks': {'count': voided.$1, 'amount': voided.$2},
  'rang': {'count': rang.$1, 'amount': rang.$2},
};

/// The week of `sales_report_test.dart` on a hub that says whose checks they were. The rows add up to the
/// week: 412 checks, 903 guests, $14,210.50 of dishes, $310.25 off, $13,900.25 net. Holly is new this week,
/// Dana worked only the week before, Mike rang a few dishes in on other people's checks, and the website's
/// orders name nobody.
Map<String, dynamic> servedWeek() {
  final report = week();
  (report['span'] as Map<String, dynamic>)['servers'] = [
    person(
      's1',
      'Amy',
      checks: 150,
      guests: 340,
      gross: '5300.00',
      discounts: '120.25',
      discountCount: 14,
      net: '5179.75',
      perCheck: '34.53',
      perGuest: '15.23',
      voids: (3, '41.50'),
      voided: (1, '18.95'),
      rang: (560, '4900.50'),
    ),
    person(
      's2',
      'Ben',
      checks: 120,
      guests: 290,
      gross: '4400.50',
      discounts: '150.00',
      discountCount: 20,
      net: '4250.50',
      perCheck: '35.42',
      perGuest: '14.66',
      rang: (700, '5800.00'),
    ),
    person(
      's4',
      'Holly',
      checks: 100,
      guests: 273,
      gross: '3500.00',
      discounts: '40.00',
      discountCount: 4,
      net: '3460.00',
      perCheck: '34.60',
      perGuest: '12.67',
      voids: (1, '7.95'),
      rang: (300, '2400.00'),
    ),
    person('s3', 'Mike', rang: (12, '100.00')),
    person(null, '', checks: 42, gross: '1010.00', perCheck: '24.05', rang: (40, '1010.00')),
  ];
  (report['before'] as Map<String, dynamic>)['servers'] = [
    person(
      's2',
      'Ben',
      checks: 130,
      guests: 320,
      gross: '4800.00',
      discounts: '180.00',
      discountCount: 22,
      net: '4620.00',
      perCheck: '35.54',
      perGuest: '14.44',
      voids: (2, '20.00'),
      rang: (640, '5200.00'),
    ),
    person(
      's1',
      'Amy',
      checks: 140,
      guests: 330,
      gross: '4700.00',
      discounts: '110.00',
      discountCount: 10,
      net: '4590.00',
      perCheck: '32.79',
      perGuest: '13.91',
      voids: (1, '9.00'),
      rang: (500, '4300.00'),
    ),
    person('s5', 'Dana', checks: 88, guests: 271, gross: '2500.00', perCheck: '28.41', perGuest: '9.23'),
    person(null, '', checks: 40, gross: '700.00', perCheck: '17.50', rang: (36, '700.00')),
  ];
  return report;
}

/// Somebody with a long name and a very good week: figures as wide as they come.
const longest = <String, dynamic>{
  'name': 'Maria-Alexandra Konstantinopoulos',
  'checks': 12345,
  'guests': 98765,
  'gross': '1234567.89',
  'discounts': '123456.78',
  'discount_count': 4321,
  'net': '1111111.11',
  'per_check': '12345.67',
  'per_guest': '1234.56',
  'voids': {'count': 987, 'amount': '98765.43'},
  'voided_checks': {'count': 123, 'amount': '54321.00'},
  'rang': {'count': 123456, 'amount': '1234567.89'},
};

Future<void> pumpServed(WidgetTester tester, {Size size = const Size(1100, 4400)}) async {
  await pumpSales(tester, sales: {theWeek: servedWeek(), '': today()}, size: size);
}

/// The people listed under "By server", in the order they stand.
List<String> listed(WidgetTester tester) => [
  for (final element in find.byWidgetPredicate((w) => '${w.key}'.contains("'sales-server-row:")).evaluate())
    '${element.widget.key}'.split("'")[1].split(':')[1],
];

bool isOpen(String id) => find.byKey(ValueKey('sales-server-more:$id')).evaluate().isNotEmpty;

/// Opens the row of one person on a screen as short as a phone's: the row is brought on to the screen
/// first, then tapped.
Future<void> openOnPhone(WidgetTester tester, String id) async {
  final row = find.byKey(ValueKey('sales-server-row:$id'));
  await tester.scrollUntilVisible(row, 150, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
  expect(isOpen(id), isTrue);
}

void main() {
  group('what the report reads', () {
    test('each person of a span, as the hub says them', () {
      final report = SalesReport.fromJson(servedWeek());
      final amy = report.span.servers.first;
      expect((amy.staffId, amy.name, amy.id, amy.called, amy.nobody), ('s1', 'Amy', 's1', 'Amy', false));
      expect(
        (amy.checks, amy.guests, amy.gross, amy.discounts, amy.discountCount),
        (150, 340, '5300.00', '120.25', 14),
      );
      expect((amy.net, amy.perCheck, amy.perGuest), ('5179.75', '34.53', '15.23'));
      expect((amy.voidCount, amy.voids, amy.voidedCount, amy.voided), (3, '41.50', 1, '18.95'));
      expect((amy.rangCount, amy.rang), (560, '4900.50'));
      expect(report.span.servers.map((one) => one.called), ['Amy', 'Ben', 'Holly', 'Mike', 'No server']);
      final nobody = report.span.servers.last;
      expect((nobody.staffId, nobody.name, nobody.id, nobody.nobody, nobody.perGuest), (null, '', '', true, null));
    });

    test('a person is found among the days before by who they are, wherever they stand there', () {
      final report = SalesReport.fromJson(servedWeek());
      final [amy, ben, holly, mike, nobody] = report.span.servers;
      expect(report.before.serverLike(amy)?.net, '4590.00');
      expect(report.before.serverLike(ben)?.net, '4620.00');
      expect(report.before.serverLike(holly), isNull);
      expect(report.before.serverLike(mike), isNull);
      expect(report.before.serverLike(nobody)?.net, '700.00');
    });

    test('a check that kept a name and no id is told by the name', () {
      final one = ServerSales.fromJson(person(null, 'Wei', checks: 1, gross: '9.00'));
      expect((one.id, one.called, one.nobody), ('Wei', 'Wei', false));
      final span = SalesSpan.fromJson({
        'servers': [person(null, 'Wei', gross: '12.00')],
      });
      expect(span.serverLike(one)?.gross, '12.00');
    });

    test('a hub from before this list, and an answer with half a row, read as nothing and as zeroes', () {
      expect(SalesReport.fromJson(week()).span.servers, isEmpty);
      final one = ServerSales.fromJson({'staff_id': 's9', 'name': 'Lin', 'voids': 'none'});
      expect(
        (one.checks, one.gross, one.net, one.perCheck, one.voidCount, one.voids),
        (0, '0.00', '0.00', null, 0, '0.00'),
      );
      expect((one.voidedCount, one.rangCount, one.rang), (0, 0, '0.00'));
    });
  });

  group('By server', () {
    testWidgets('a row for each person in the hub\'s order, under the net sales they add up to', (tester) async {
      await pumpServed(tester);
      expect(row(tester, 'sales-servers'), ['By server', r'$13,900.25']);
      expect(listed(tester), ['s1', 's2', 's4', 's3', '']);
      expect(
        find.text(
          'Net sales by whose check it is: the person who opened it, or the one it was given to. '
          'A row opens to the rest of their figures.',
        ),
        findsOneWidget,
      );
      // between the kinds of order and the money taken
      final top = tester.getTopLeft(find.byKey(const ValueKey('sales-servers'))).dy;
      expect(top, greaterThan(tester.getTopLeft(find.byKey(const ValueKey('sales-kind:takeout'))).dy));
      expect(top, lessThan(tester.getTopLeft(find.byKey(const ValueKey('sales-taken'))).dy));
    });

    testWidgets('each says its sales, checks, guests and average guest beside the days before', (tester) async {
      await pumpServed(tester);
      expect(row(tester, 'sales-server:s1'), [
        'Amy',
        r'$5,179.75',
        r'150 checks · 340 guests · $15.23 a guest · $4,590.00 before · up 12.8%',
        r'$41.50 voided after sending (3×) · $120.25 comps and discounts (14×) · 1 check voided whole',
      ]);
      expect(row(tester, 'sales-server:s2'), [
        'Ben',
        r'$4,250.50',
        r'120 checks · 290 guests · $14.66 a guest · $4,620.00 before · down 8%',
        r'$150.00 comps and discounts (20×)',
      ]);
    });

    testWidgets('what was voided or taken off their checks is said only where anything was', (tester) async {
      await pumpServed(tester);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('sales-server-off:s4'))).data,
        r'$7.95 voided after sending (1×) · $40.00 comps and discounts (4×)',
      );
      expect(find.byKey(const ValueKey('sales-server-off:s3')), findsNothing);
      expect(find.byKey(const ValueKey('sales-server-off:')), findsNothing);
    });

    testWidgets('somebody new says nothing before; somebody who only rang dishes in says that', (tester) async {
      await pumpServed(tester);
      expect(row(tester, 'sales-server:s4').sublist(0, 3), [
        'Holly',
        r'$3,460.00',
        r'100 checks · 273 guests · $12.67 a guest · nothing before',
      ]);
      expect(row(tester, 'sales-server:s3'), [
        'Mike',
        r'$0.00',
        r'No check in these days · rang in $100.00 on other checks',
      ]);
      expect(find.text('Dana'), findsNothing); // only the people of the days shown are listed
    });

    testWidgets('the checks that name nobody are a row of their own, last', (tester) async {
      await pumpServed(tester);
      expect(row(tester, 'sales-server:'), [
        'No server',
        r'$1,010.00',
        r'42 checks · no server on them, as on an order from the website · $700.00 before · up 44.3%',
      ]);
    });

    testWidgets('a row opens to the rest of the figures, each beside the days before, and closes again', (
      tester,
    ) async {
      await pumpServed(tester);
      expect(isOpen('s1'), isFalse);
      await tapKey(tester, 'sales-server-row:s1');
      expect(isOpen('s1'), isTrue);
      expect(isOpen('s2'), isFalse);
      expect(row(tester, 'sales-server-gross:s1'), [
        'Dishes on their checks',
        r'$4,700.00 before · up 12.8%',
        r'$5,300.00',
      ]);
      expect(row(tester, 'sales-server-discounts:s1'), [
        'Comps and discounts',
        r'-$110.00 before · up 9.3%',
        '14×',
        r'-$120.25',
      ]);
      expect(row(tester, 'sales-server-per-check:s1'), ['Average check', r'$32.79 before · up 5.3%', r'$34.53']);
      expect(row(tester, 'sales-server-per-guest:s1'), ['Average per guest', r'$13.91 before · up 9.5%', r'$15.23']);
      expect(row(tester, 'sales-server-voids:s1'), [
        'Voided after sending',
        r'$9.00 before · up 361%',
        '3×',
        r'$41.50',
      ]);
      expect(row(tester, 'sales-server-voided:s1'), [
        'Checks voided whole',
        '1×',
        r'$18.95',
        'no sale: in no figure above · nothing before',
      ]);
      expect(row(tester, 'sales-server-rang:s1'), [
        'Rang in themselves',
        '560×',
        r'$4,900.50',
        r'dishes they rang in, on any check · $4,300.00 before · up 14%',
      ]);
      await tapKey(tester, 'sales-server-row:s1');
      expect(isOpen('s1'), isFalse);
    });

    testWidgets('opened, somebody with nothing before and the checks of nobody say what there is to say', (
      tester,
    ) async {
      await pumpServed(tester);
      await tapKey(tester, 'sales-server-row:s3');
      expect(row(tester, 'sales-server-gross:s3'), ['Dishes on their checks', r'$0.00']);
      expect(row(tester, 'sales-server-discounts:s3'), ['Comps and discounts', '0×', r'$0.00']);
      expect(row(tester, 'sales-server-per-check:s3'), ['Average check', '–']);
      expect(row(tester, 'sales-server-per-guest:s3'), ['Average per guest', '–']);
      expect(row(tester, 'sales-server-rang:s3'), [
        'Rang in themselves',
        '12×',
        r'$100.00',
        'dishes they rang in, on any check · nothing before',
      ]);
      await tapKey(tester, 'sales-server-row:');
      expect(row(tester, 'sales-server-gross:'), [
        'Dishes on these checks',
        r'$700.00 before · up 44.3%',
        r'$1,010.00',
      ]);
      expect(row(tester, 'sales-server-per-guest:'), ['Average per guest', '–']);
      expect(row(tester, 'sales-server-rang:'), [
        'Rung in with no name',
        '40×',
        r'$1,010.00',
        r'dishes nobody of the staff rang in · $700.00 before · up 44.3%',
      ]);
    });

    testWidgets('more sold is green and less is red; voids and comps are neither', (tester) async {
      await pumpServed(tester);
      await tapKey(tester, 'sales-server-row:s1');
      Color? moved(String key) {
        final text = tester
            .widgetList<Text>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.bySubtype<Text>()))
            .firstWhere((text) => text.textSpan != null);
        return (text.textSpan! as TextSpan).children!.last.style?.color;
      }

      final scheme = Theme.of(tester.element(find.byKey(const ValueKey('sales-list')))).colorScheme;
      expect(moved('sales-server-row:s1'), isNot(scheme.error));
      expect(moved('sales-server-row:s1'), isNotNull);
      expect(moved('sales-server-row:s2'), scheme.error);
      expect(moved('sales-server-voids:s1'), isNull);
      expect(moved('sales-server-discounts:s1'), isNull);
    });

    testWidgets('an open row stays open when the same days are read again, and other days begin closed', (
      tester,
    ) async {
      await pumpServed(tester);
      await tapKey(tester, 'sales-server-row:s2');
      await tester.tap(find.byKey(const ValueKey('sales-refresh')));
      await tester.pumpAndSettle();
      expect(isOpen('s2'), isTrue);
      await tapKey(tester, 'sales:today');
      await tapKey(tester, 'sales:week');
      expect(listed(tester), ['s1', 's2', 's4', 's3', '']);
      expect(isOpen('s2'), isFalse);
    });

    testWidgets('one day: the people of the day beside the same day a week before', (tester) async {
      final day = today();
      (day['span'] as Map<String, dynamic>)['servers'] = [
        person(
          's1',
          'Amy',
          checks: 3,
          guests: 6,
          gross: '38.40',
          discounts: '2.00',
          discountCount: 1,
          net: '36.40',
          perCheck: '12.13',
          perGuest: '6.07',
          voids: (1, '3.50'),
          rang: (5, '31.90'),
        ),
        person('s2', 'Ben', checks: 1, guests: 2, gross: '20.20', perCheck: '20.20', perGuest: '10.10'),
      ];
      (day['before'] as Map<String, dynamic>)['servers'] = [
        person('s1', 'Amy', checks: 2, guests: 3, gross: '41.35', perCheck: '20.68', perGuest: '8.13'),
      ];
      await pumpSales(tester, sales: {theWeek: servedWeek(), '': day}, size: const Size(1100, 4400));
      await tapKey(tester, 'sales:today');
      expect(row(tester, 'sales-servers'), ['By server', r'$56.60']);
      expect(listed(tester), ['s1', 's2']);
      expect(row(tester, 'sales-server:s1'), [
        'Amy',
        r'$36.40',
        r'3 checks · 6 guests · $6.07 a guest · $41.35 before · down 12%',
        r'$3.50 voided after sending (1×) · $2.00 comps and discounts (1×)',
      ]);
      expect(row(tester, 'sales-server:s2'), [
        'Ben',
        r'$20.20',
        r'1 check · 2 guests · $10.10 a guest · nothing before',
      ]);
    });

    testWidgets('a hub that says no server: the report is as it was', (tester) async {
      await pumpSales(tester); // the week as a hub from before this list answers
      expect(find.byKey(const ValueKey('sales-servers')), findsNothing);
      expect(find.text('By server'), findsNothing);
      expect(listed(tester), isEmpty);
      expect(row(tester, 'sales-taken'), ['Money taken', r'$15,098.27']);
      // and days nobody served on list nobody
      final none = servedWeek();
      (none['span'] as Map<String, dynamic>)['servers'] = <Map<String, dynamic>>[];
      await pumpSales(tester, sales: {theWeek: none});
      expect(find.byKey(const ValueKey('sales-servers')), findsNothing);
    });

    testWidgets('on a small phone every row fits, open too, with a long name and large figures, in the dark too', (
      tester,
    ) async {
      final big = servedWeek();
      final servers = ((big['span'] as Map<String, dynamic>)['servers'] as List).cast<Map<String, dynamic>>();
      servers[0].addAll(longest);
      for (final dark in [false, true]) {
        final t = await terminal(tester);
        t.hub.sales = {theWeek: big};
        tester.view.physicalSize = const Size(320, 568);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? ThemeData.dark() : null,
            home: SalesScreen(api: t.api, token: 'tok-admin', now: () => at(21)),
          ),
        );
        await tester.pumpAndSettle();
        for (final id in ['s1', 's3', '']) {
          await openOnPhone(tester, id);
          expect(tester.takeException(), isNull);
        }
        await tester.drag(find.byKey(const ValueKey('sales-list')), const Offset(0, 9000)); // back to the top
        await tester.pumpAndSettle();
        for (var i = 0; i < 14; i++) {
          await tester.drag(find.byKey(const ValueKey('sales-list')), const Offset(0, -400));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets('in large type on a small phone the rows fold onto more lines and nothing is cut', (tester) async {
      // one day, so that the headings of the rest of the report fit in the test's wide letters too
      final day = today();
      (day['span'] as Map<String, dynamic>)['servers'] = [
        {...person('s1', 'Amy'), ...longest},
        person('s2', 'Ben', checks: 1, guests: 2, gross: '20.20', perCheck: '20.20', perGuest: '10.10'),
        person(null, '', checks: 1, gross: '3.50', perCheck: '3.50', rang: (1, '3.50')),
      ];
      (day['before'] as Map<String, dynamic>)['servers'] = [
        person('s1', 'Amy', checks: 2, guests: 3, gross: '41.35', perCheck: '20.68', perGuest: '8.13'),
      ];
      final t = await terminal(tester);
      t.hub.sales = {theWeek: day};
      tester.view.physicalSize = const Size(320, 16000); // the whole report laid out at once
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: SalesScreen(api: t.api, token: 'tok-admin', now: () => at(21)),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final id in ['s1', 's2', '']) {
        await tapKey(tester, 'sales-server-row:$id');
        expect(tester.takeException(), isNull);
        expect(isOpen(id), isTrue);
      }
      // the name and every figure are there, on as many lines as they need
      expect(find.text('Maria-Alexandra Konstantinopoulos'), findsOneWidget);
      expect(find.text(r'$1,111,111.11'), findsOneWidget);
    });
  });
}
