// The reading of the app's operations finds what it is there to find (test/operations.dart;
// docs/operations.md, "The app's side").
//
// What it reads against is `test/operations.json`, the hub's declarations as the hub's tests write them
// out. Here: an operation that fits is let through, one that does not is said with where it is and what is
// there, the pretend hub hands over every batch it is sent, and a test that says so sends what it likes.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'hub.dart';
import 'operations.dart';

/// What is left to say of the operations read so far in this test, taken off: the test goes on to pass.
List<String> said() => takeMisfits();

Map<String, dynamic> op(String id, String kind, Map<String, dynamic> data) => {
  'op_id': id,
  'order_id': 'o1',
  'hlc': '1800000000000-0000-t1',
  'device': 't1',
  'kind': kind,
  'v': 1,
  'data': data,
};

void main() {
  const tea = {'line_id': 'L1', 'item': 'Tea'};

  test('the hub declares seventeen kinds, and the file names each', () {
    expect(declaredKinds, hasLength(17));
    expect(declaredKinds, containsAll(['create', 'add_line', 'set_line', 'void_line', 'pay', 'done']));
    expect(misfits('refund', {}), ['no kind of operation is called "refund"']);
  });

  test('an operation that fits its kind is let through', () {
    expect(
      misfits('create', {'table': 'A1', 'guests': 2, 'order_type': 'dine_in', 'by': 'Amy', 'by_id': null}),
      isEmpty,
    );
    // a table's id is a string from the app; a number is a screen's word of old, and is kept as it came
    expect(misfits('create', {'table': 12}), isEmpty);
    expect(
      misfits('add_line', {
        ...tea,
        'qty': 2,
        'seat': null,
        'rank': 1.5,
        'offline': true,
        'request': {
          'variant_id': 'TEA:pot',
          'selections': [
            {'group_id': 'milk', 'option_id': 'milk:oat'},
          ],
        },
      }),
      isEmpty,
    );
    // a key that is not always there may be left out, down to the one the replay cannot do without
    expect(misfits('set_line', {'line_id': 'L1'}), isEmpty);
    expect(misfits('close', {}), isEmpty);
    // a screen sends the token a manager's PIN gave it; the hub swaps it for who that was
    expect(misfits('reopen', {'approval': 'a-token'}), isEmpty);
    expect(misfits('pay', {'payment_id': 'P1', 'method': 'cash', 'amount': '10.00', 'tendered': null}), isEmpty);
  });

  test('what a screen says in its own words is declared as a screen says it', () {
    // the fee of a delivery: the band that was picked, or an amount that was typed, and what the map said
    expect(
      misfits('create', {
        'delivery_fee': {'up_to': '3'},
      }),
      isEmpty,
    );
    expect(
      misfits('set_field', {
        'delivery_fee': {'up_to': null},
      }),
      isEmpty,
    );
    expect(misfits('set_field', {'delivery_fee': null}), isEmpty);
    expect(
      misfits('create', {
        'delivery_fee': {
          'custom': '15.00',
          'measured': {'miles': '9.3', 'minutes': 21, 'service': 'geocodio', 'from': '3fa9c2d1'},
        },
      }),
      isEmpty,
    );
    // what that costs is the hub's to say: a screen that names an amount has made one up
    expect(
      misfits('set_field', {
        'delivery_fee': {'up_to': '3', 'amount': '4.00'},
      }).single,
      startsWith('delivery_fee.amount: the declaration names no such key'),
    );
    // a check that owes no tax: for whom, under which certificate, and the token of the manager's PIN
    const pta = {'organisation': 'Winchester PTA', 'certificate': 'E-123-456-789'};
    expect(misfits('set_field', {'tax_exempt': pta, 'approval': 'a-token'}), isEmpty);
    expect(misfits('set_field', {'tax_exempt': null}), isEmpty);
    expect(
      misfits('set_field', {
        'tax_exempt': {'organisation': 'Winchester PTA'},
      }).single,
      'tax_exempt.certificate: is always there, and is not',
    );
    // who approved is the hub's word too
    expect(
      misfits('set_field', {
        'tax_exempt': {
          ...pta,
          'approved_by': {'staff_id': 's3', 'name': 'Mike'},
        },
      }).single,
      startsWith('tax_exempt.approved_by: the declaration names no such key'),
    );
  });

  test('one that does not fit is said, with where it is and what is there', () {
    String only(String kind, Map<String, dynamic> data) => misfits(kind, data).single;
    // a key the declaration does not name, at any depth
    expect(only('create', {'colour': 'red'}), 'colour: the declaration names no such key (it is "red")');
    expect(
      only('add_line', {
        ...tea,
        'request': {'variant_id': 'TEA:pot', 'hot': true},
      }),
      startsWith('request.hot: the declaration names no such key'),
    );
    expect(
      only('set_field', {
        'split': {'by': 'seat', 'ways': 2, 'evenly': true},
      }),
      startsWith('split.evenly: '),
    );
    // a key that is always there, and is not
    expect(only('add_line', {'item': 'Tea'}), 'line_id: is always there, and is not');
    expect(only('pay', {'amount': '10.00'}), 'payment_id: is always there, and is not');
    // a value of another kind
    expect(only('set_line', {'line_id': 'L1', 'qty': '2'}), 'qty: should be a whole number (it is "2")');
    expect(only('set_line', {'line_id': 'L1', 'qty': 2.5}), startsWith('qty: should be a whole number'));
    expect(only('pay', {'payment_id': 'P1', 'amount': 10}), 'amount: should be a string (it is 10)');
    expect(only('void_line', {'line_id': null}), 'line_id: should be a string (it is null)');
    expect(only('done', {'station': 'wok', 'line_ids': 'L1'}), 'line_ids: should be a list (it is "L1")');
    expect(
      only('done', {
        'line_ids': ['L1', 2],
      }),
      'line_ids.1: should be a string (it is 2)',
    );
    expect(only('fire', {'course': null}), 'course: should be a string (it is null)');
    // where a value may be one of several things, what the nearest of them said
    expect(only('set_line', {'line_id': 'L1', 'seat': '2'}), startsWith('seat: should be '));
    expect(
      misfits('add_line', {
        ...tea,
        'checks': [1, 2],
      }),
      isEmpty,
    );
    expect(
      only('add_line', {
        ...tea,
        'checks': [1, 'two'],
      }),
      startsWith('checks.1: should be a whole number'),
    );
    // and not the thing at all
    expect(misfits('close', 'now').single, startsWith('(the data): should be an object'));
  });

  test('the pretend hub hands over every operation it is sent', () async {
    final hub = Hub();
    Future<http.Response> send(List<Map<String, dynamic>> ops) =>
        hub.handle(http.Request('POST', Uri.parse('http://hub:8000/orders/o1/ops'))..body = jsonEncode(ops));

    final before = Map.of(operationsRead);
    expect(
      (await send([
        op('a', 'create', {'table': 'A1'}),
        op('b', 'add_line', tea),
      ])).statusCode,
      202,
    );
    expect(said(), isEmpty);
    expect(operationsRead['create'], (before['create'] ?? 0) + 1);
    expect(operationsRead['add_line'], (before['add_line'] ?? 0) + 1);

    // one that does not fit is answered as a hub answers, so the test that sent it goes on as it would,
    // and is kept for when the test ends
    final answer = await send([
      op('c', 'set_line', {'line_id': 'L1', 'qty': '2'}),
      op('d', 'fire', {'course': '*'}),
    ]);
    expect(answer.statusCode, 202);
    expect(hub.sent.map((s) => s.$2['op_id']), ['a', 'b', 'c', 'd']);
    expect(said(), ['set_line c: qty: should be a whole number (it is "2")']);
    expect(said(), isEmpty); // said once
  });

  test('a test that says so sends what it likes', () async {
    anyOperation();
    final hub = Hub();
    final before = Map.of(operationsRead);
    await hub.handle(
      http.Request('POST', Uri.parse('http://hub:8000/orders/o1/ops'))
        ..body = jsonEncode([
          op('a', 'create', {'colour': 'red'}),
          op('b', 'refund', {}),
        ]),
    );
    expect(said(), isEmpty);
    expect(operationsRead, before);
  });
}
