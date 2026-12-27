import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/floor.dart';
import 'package:pos_app/local_order.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/moves.dart';
import 'package:pos_app/order_ops.dart';

import 'check_history_test.dart' show words;
import 'discount_test.dart' show check, pump;
import 'hub.dart';
import 'table_moves_test.dart' show byAmy, checkAt, sentTo;
import 'table_servers_test.dart' show amy, holly, pumpFloor, sentOne;
import 'tabs_test.dart' show pumpSeating;
import 'waitlist_test.dart' show pumpFloorWith, seatFromList;

/// A table that is opened with a tap counts as many guests as it has seats, and nobody counted them
/// (docs/order-details.md, "A table"). The app says so beside the number (`guests_guessed`), and the hub puts
/// no charge on the check that goes by the size of the party until somebody has: the 18% gratuity for six or
/// more went on every check of a table for six from the first tap, two guests or six. Until then the check
/// offers it in the place where it would stand (docs/discounts.md).

const gratuity = 'Gratuity 18% (party of 6 or more)';
const waits = ValueKey('charge-waits-auto_gratuity');
const row = ValueKey('charge-auto_gratuity');

/// The check of the pretend hub with the gratuity waiting for a word, or with it on.
Map<String, dynamic> gratuityThat({required bool waits}) => {
  ...check,
  'charges': [
    if (!waits) {...(check['charges'] as List).single as Map<String, dynamic>, 'name': gratuity},
  ],
  'charge_total': waits ? '0.00' : '0.45',
  'total': waits ? '2.68' : '3.13',
  if (waits)
    'charges_waiting': [
      {'charge_id': 'auto_gratuity', 'name': gratuity, 'min_party': 6},
    ],
};

Order at(String id, {int? guests, int? guessed}) => Order(
  orderId: id,
  status: 'open',
  fields: {'table': id, 'guests': ?guests, 'guests_guessed': ?guessed},
  lines: const [],
  fired: const {},
);

/// What putting [from] and [onto] together says of the guests of the check that stays.
Map<String, dynamic>? counted(Order from, Order onto) => mergeOps(from: from, onto: onto, newId: () => 'n')
    .where((entry) => entry.$1 == onto.orderId)
    .expand((entry) => entry.$2)
    .where((op) => op.$1 == 'set_field')
    .firstOrNull
    ?.$2;

void main() {
  group('what a screen says of the guests', () {
    testWidgets('a table opened with a tap: as many as it has seats, and that nobody counted them', (tester) async {
      final t = await pumpFloor(tester, amy);
      await tester.tap(find.text('A8'));
      await tester.pumpAndSettle();
      final (_, data) = sentOne(t.hub, 'create');
      expect((data['guests'], data['guests_guessed']), (4, 4));
      await stop(tester);
    });

    testWidgets('a number a host seats a party with was counted', (tester) async {
      final t = await pumpFloor(tester, holly);
      await tester.tap(find.text('A8'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('server:s2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('seat')));
      await tester.pumpAndSettle();
      final (_, data) = sentOne(t.hub, 'create');
      expect(data['guests'], 4);
      expect(data.containsKey('guests_guessed'), isFalse);
      await stop(tester);
    });

    testWidgets('a party off the waitlist is as large as the list has it', (tester) async {
      final t = await pumpFloorWith(tester, amy);
      await seatFromList(tester, 'p2');
      await tester.tap(find.text('A8'));
      await tester.pumpAndSettle();
      final (_, data) = sentOne(t.hub, 'create');
      expect(data['guests'], 4);
      expect(data.containsKey('guests_guessed'), isFalse);
      await stop(tester);
    });

    testWidgets('a tab that sits down at a free table: its seats, and nobody counted', (tester) async {
      final t = await pumpSeating(tester, amy);
      await tester.tap(find.text('A8'));
      await tester.pumpAndSettle();
      final data = sentTo(t.hub).single[2]! as Map;
      expect((data['table'], data['guests'], data['guests_guessed']), ('A8', 4, 4));
      await stop(tester);
    });

    testWidgets('a party of two that joins a table nobody counted: only the two were', (tester) async {
      final t = await pumpFloorWith(
        tester,
        amy,
        hub: (hub) {
          hub.orders.add(checkAt('o1', 'A7', {'M1': line('Egg roll', rank: 1)}, guests: 4));
          final status = hub.floor!['status'] as Map;
          (status['A7'] as List).cast<Map<String, dynamic>>().first['guests_guessed'] = 4;
        },
      );
      await seatFromList(tester, 'p1');
      await tester.tap(find.text('A7'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('party-join')));
      await tester.pumpAndSettle();
      expect(sentTo(t.hub), [
        [
          'o1',
          'set_field',
          {'guests': 6, 'guests_guessed': 4, ...byAmy},
        ],
      ]);
      await stop(tester);
    });

    test('two tables put together: what nobody counted at either is counted at neither', () {
      final four = at('A4', guests: 4, guessed: 4), six = at('B5', guests: 6);
      expect(counted(four, at('A5', guests: 4, guessed: 4)), {'guests': 8, 'guests_guessed': 8});
      expect(counted(four, six), {'guests': 10, 'guests_guessed': 4});
      expect(counted(six, four), {'guests': 10, 'guests_guessed': 4});
      expect(counted(six, at('A5', guests: 2)), {'guests': 8});
      expect(counted(six, at('A5')), {'guests': 6}); // a check of a location that counted none before
      // a log can hold anything: more guessed than there are guests, or something that is no number
      expect(counted(at('A4', guests: 4, guessed: 9), six), {'guests': 10, 'guests_guessed': 4});
      final odd = Order(
        orderId: 'A4',
        status: 'open',
        fields: const {'guests': 4, 'guests_guessed': 'x'},
        lines: const [],
        fired: const {},
      );
      expect(counted(odd, six), {'guests': 10});
    });

    test('a number somebody says is counted, and ends the guess on the screen before the hub answers', () {
      expect(guestsOp(6).$2, {'guests': 6});
      expect(guestsOp(8, guessed: 4).$2, {'guests': 8, 'guests_guessed': 4});
      Map<String, dynamic> op(Map<String, dynamic> data) => {'op_id': 'x', 'kind': 'set_field', 'data': data};
      final said = withLocalOps(at('B5', guests: 6, guessed: 6), [
        op({'guests': 6}),
      ]);
      expect(said.fields['guests_guessed'], isNull);
      expect(counted(said, at('A5', guests: 2)), {'guests': 8});
      // a step that says nothing of the guests ends nothing
      expect(
        withLocalOps(at('B5', guests: 6, guessed: 6), [
          op({'table': 'B6'}),
        ]).fields['guests_guessed'],
        6,
      );
    });
  });

  group('on the check', () {
    testWidgets('the gratuity that waits is offered where it would stand; one tap counts the guests', (tester) async {
      final serves = gratuityThat(waits: true);
      final (sent, pins) = await pump(tester, serves: serves);
      expect(find.byKey(waits), findsOneWidget);
      expect(find.descendant(of: find.byKey(waits), matching: find.text(gratuity)), findsOneWidget);
      expect(find.descendant(of: find.byKey(waits), matching: find.text('Add')), findsOneWidget);
      expect(find.text('2.68'), findsOneWidget); // and nothing of it is in the total
      final offered = tester.getRect(find.byKey(waits));

      serves
        ..remove('charges_waiting')
        ..addAll(gratuityThat(waits: false));
      await tester.tap(find.byKey(waits));
      await tester.pumpAndSettle();
      expect(sent.single['kind'], 'set_field');
      expect(sent.single['data'], {'guests': 6});
      expect(pins, isEmpty); // whoever serves the table knows how many sit there
      expect(find.byKey(waits), findsNothing);
      expect(find.descendant(of: find.byKey(row), matching: find.text('0.45')), findsOneWidget);
      expect(tester.getRect(find.byKey(row)), offered); // it stands where it was offered: nothing moved
    });

    testWidgets('a check with none waiting offers none, nor one from a hub that says nothing of it', (tester) async {
      await pump(tester, serves: gratuityThat(waits: false));
      expect(find.byKey(waits), findsNothing);
      expect(find.text('Add'), findsNothing);
    });

    test('it is kept while a change is on its way, and an odd answer offers nothing', () {
      final read = Check.fromJson(gratuityThat(waits: true));
      expect([for (final c in read.waiting) (c.chargeId, c.name)], [('auto_gratuity', gratuity)]);
      expect(Check.fromJson(check).waiting, isEmpty);
      for (final odd in [
        null,
        'x',
        [1],
        [<String, dynamic>{}],
        [
          {'charge_id': 7, 'name': gratuity},
        ],
      ]) {
        expect(Check.fromJson({...check, 'charges_waiting': odd}).waiting, isEmpty, reason: '$odd');
      }
      final order = at('B5', guests: 6, guessed: 6);
      expect(estimateCheck(read, order, const {}).waiting, hasLength(1));
    });
  });

  test('a table says how many of its guests nobody counted', () {
    TableCheck table(Map<String, dynamic> more) => TableCheck.fromJson({'order_id': 'o1', 'guests': 6, ...more});
    expect(table({}).guessed, 0);
    expect(table({'guests_guessed': 6}).guessed, 6);
    expect(table({'guests_guessed': 'x'}).guessed, 0);
  });

  test('the history says who counted them', () {
    expect(words('guests_counted', {'now': 6}), ['Counted 6 guests']);
    expect(words('guests_counted', {'now': 1}), ['Counted 1 guest']);
  });
}
