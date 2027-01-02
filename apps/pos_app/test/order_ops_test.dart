// The operations a screen says one at a time, put together in one place (lib/order_ops.dart; audit of
// 2026-12-08, item 19).
//
// The screens spelled these by hand, a kind and a map of keys at each place one was said: a payment in two
// files, who did it in a dozen. Each is a function now, named for what it is for. Here: every one of them
// makes what the screens spelled, key for key, and fits what the hub declares for its kind
// (test/operations.json, read by test/operations.dart). That no screen has gone back to spelling one is
// held by screens_build_no_operation_test.dart.

import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/allergies.dart';
import 'package:pos_app/bag.dart';
import 'package:pos_app/order_fields.dart';
import 'package:pos_app/order_ops.dart';
import 'package:pos_app/pricing.dart';
import 'package:pos_app/takeout.dart';
import 'package:pos_app/voids.dart';

import 'operations.dart';

/// An operation is its kind and what it carries, and what it carries fits the kind.
void makes(Op op, String kind, Map<String, dynamic> data) {
  expect(op.$1, kind);
  expect(op.$2, data);
  expect(misfits(op.$1, op.$2), isEmpty, reason: '${op.$1} ${op.$2}');
}

void main() {
  group('the order itself', () {
    test('a new order carries what it opens with, whose it is, and who opened it for somebody else', () {
      final a1 = Changed([Fields.table('A1')]);
      makes(createOp(Changed([Fields.table('A1'), Fields.guests(2)])), 'create', {'table': 'A1', 'guests': 2});
      makes(createOp(a1, server: 'Amy', serverId: 's1'), 'create', {'table': 'A1', 'server': 'Amy', 'server_id': 's1'});
      makes(createOp(a1, server: 'Amy', serverId: 's1', by: 'Hana', byId: 's9'), 'create', {
        'table': 'A1',
        'server': 'Amy',
        'server_id': 's1',
        'by': 'Hana',
        'by_id': 's9',
      });
    });

    test('a check opened by a tap on a table the map showed free says so, and no other says anything of it', () {
      final a1 = Changed([Fields.table('A1')]);
      makes(createOp(a1, server: 'Amy', serverId: 's1', free: true), 'create', {
        'table': 'A1',
        'server': 'Amy',
        'server_id': 's1',
        'free': true,
      });
      expect(createOp(a1, server: 'Amy', serverId: 's1').$2.containsKey('free'), isFalse);
    });

    test('closing says nothing more, and opening again says who and with whose approval', () {
      makes(closeOp(), 'close', {});
      makes(reopenOp(), 'reopen', {});
      makes(reopenOp(by: 'Amy', byId: 's1', approval: 'tok'), 'reopen', {
        'by': 'Amy',
        'by_id': 's1',
        'approval': 'tok',
      });
    });
  });

  group('its fields', () {
    test('fields that changed go with who changed them, and nobody is named where nobody is known', () {
      final ready = Changed([Fields.stage('ready')]);
      makes(fieldsOp(ready, by: 'Amy', byId: 's1'), 'set_field', {'stage': 'ready', 'by': 'Amy', 'by_id': 's1'});
      makes(fieldsOp(ready, by: 'Amy'), 'set_field', {'stage': 'ready', 'by': 'Amy'});
      makes(fieldsOp(ready), 'set_field', {'stage': 'ready'});
    });

    test('a field taken off the order goes as nothing under its key', () {
      makes(fieldsOp(Changed([Fields.stage('ready'), Fields.driver.off, Fields.driverId.off])), 'set_field', {
        'stage': 'ready',
        'driver': null,
        'driver_id': null,
      });
    });

    test('what an order\'s details changed: a number typed, a name taken off, how it came', () {
      makes(fieldsOp(Changed([Fields.phone('5551234'), Fields.customerName.off])), 'set_field', {
        'phone': '5551234',
        'customer_name': null,
      });
      makes(fieldsOp(Changed([Fields.channel('phone')]), by: 'Amy', byId: 's1'), 'set_field', {
        'channel': 'phone',
        'by': 'Amy',
        'by_id': 's1',
      });
    });

    test('the guests of a table, the server of a check and a tab sitting down', () {
      makes(guestsOp(4), 'set_field', {'guests': 4});
      makes(guestsOp(4, by: 'Amy', byId: 's1'), 'set_field', {'guests': 4, 'by': 'Amy', 'by_id': 's1'});
      makes(serverOp(server: 'Bo', serverId: 's2', by: 'Amy', byId: 's1'), 'set_field', {
        'server': 'Bo',
        'server_id': 's2',
        'by': 'Amy',
        'by_id': 's1',
      });
      makes(seatOp(table: 'A1', guests: 3, server: 'Bo', serverId: 's2', by: 'Amy', byId: 's1'), 'set_field', {
        'table': 'A1',
        'guests': 3,
        'server': 'Bo',
        'server_id': 's2',
        'by': 'Amy',
        'by_id': 's1',
      });
      // a table whose check names a server the hub has no person for: the tab keeps the server it has
      makes(seatOp(table: 'A1', server: 'Bo'), 'set_field', {'table': 'A1'});
    });

    test('what goes in the bag, and what the bags are called', () {
      const answer = [BagItem(id: 'chopsticks', name: 'Chopsticks', qty: 2)];
      makes(bagOp(answer, by: 'Amy', byId: 's1'), 'set_field', {
        'bag': {
          'items': [
            {'id': 'chopsticks', 'name': 'Chopsticks', 'qty': 2},
          ],
        },
        'by': 'Amy',
        'by_id': 's1',
      });
      makes(bagNamesOp({2: 'Office', 1: 'Mom'}), 'set_field', {
        'bag_names': {'1': 'Mom', '2': 'Office'},
      });
      makes(bagNamesOp({}), 'set_field', {'bag_names': null});
    });

    test('a big order\'s time: the promised time moves unless the customer named it', () {
      makes(quoteOp(quotedMinutes: 45, promisedAt: 1800000000000), 'set_field', {
        'quoted_minutes': 45,
        'promised_at': 1800000000000,
      });
      makes(quoteOp(quotedMinutes: 45), 'set_field', {'quoted_minutes': 45});
    });

    test('a check exempt from sales tax, and taxed again', () {
      makes(
        taxExemptOp(organisation: 'St. Mary', certificate: 'E-123', approval: 'tok', by: 'Amy', byId: 's1'),
        'set_field',
        {
          'tax_exempt': {'organisation': 'St. Mary', 'certificate': 'E-123'},
          'approval': 'tok',
          'by': 'Amy',
          'by_id': 's1',
        },
      );
      makes(taxedAgainOp(by: 'Amy', byId: 's1'), 'set_field', {'tax_exempt': null, 'by': 'Amy', 'by_id': 's1'});
    });
  });

  group('its dishes', () {
    test('a dish rung in says what it is, where it goes and who rang it in, and nothing it has no word for', () {
      const request = {'entry_id': 'TEA', 'variant_id': 'TEA:pot'};
      makes(addLineOp(lineId: 'L1', item: 'Tea', qty: 2, request: request), 'add_line', {
        'line_id': 'L1',
        'item': 'Tea',
        'qty': 2,
        'request': request,
      });
      makes(
        addLineOp(
          lineId: 'L2',
          item: 'Tea',
          qty: 1,
          request: request,
          seat: 3,
          course: 'mains',
          replaces: 'L1',
          by: 'Amy',
          byId: 's1',
          note: 'no ice',
          wentWith: 'DUMPLINGS',
          checks: [1, 2],
        ),
        'add_line',
        {
          'line_id': 'L2',
          'item': 'Tea',
          'qty': 1,
          'seat': 3,
          'course': 'mains',
          'replaces': 'L1',
          'by': 'Amy',
          'by_id': 's1',
          'note': 'no ice',
          'request': request,
          'went_with': 'DUMPLINGS',
          'checks': [1, 2],
        },
      );
    });

    test('a course fired, or everything that has not gone', () {
      makes(fireOp('*'), 'fire', {'course': '*'});
      makes(fireOp('mains'), 'fire', {'course': 'mains'});
    });

    test('a dish kept back and let go, and a dish put in a bag and taken out of every one', () {
      makes(holdOp('L1', on: true, by: 'Amy', byId: 's1'), 'set_line', {
        'line_id': 'L1',
        'on_hold': true,
        'by': 'Amy',
        'by_id': 's1',
      });
      makes(holdOp('L1', on: false), 'set_line', {'line_id': 'L1', 'on_hold': false});
      makes(lineBagOp('L1', 2), 'set_line', {'line_id': 'L1', 'seat': 2});
      makes(lineBagOp('L1', null), 'set_line', {'line_id': 'L1', 'seat': null});
    });

    test('a dish put on another seat, or on the table for everyone, by whom', () {
      makes(lineSeatOp('L1', 2, by: 'Amy', byId: 's1'), 'set_line', {
        'line_id': 'L1',
        'seat': 2,
        'by': 'Amy',
        'by_id': 's1',
      });
      makes(lineSeatOp('L1', null), 'set_line', {'line_id': 'L1', 'seat': null});
    });

    test('a dish whose choices changed comes off as changed, with the word its void carries', () {
      makes(voidChangedOp('L1'), 'void_line', {'line_id': 'L1', 'reason': 'changed'});
      // (the reason the operator picked is the void's reason: it is asked for a dish the kitchen has)
      const word = VoidWord(reason: 'guest-changed-mind', by: 'Amy', byId: 's1', approval: 'tok');
      makes(voidChangedOp('L1', word), 'void_line', {
        'line_id': 'L1',
        'reason': 'guest-changed-mind',
        'by': 'Amy',
        'by_id': 's1',
        'approval': 'tok',
      });
      makes(voidChangedOp('L1', const VoidWord.none()), 'void_line', {'line_id': 'L1', 'reason': 'changed'});
    });

    test('dishes that went out are the word of the pass, and taking it back says so', () {
      makes(wentOutOp(['L1', 'L2'], by: 'Amy', byId: 's1'), 'done', {
        'station': '*pass',
        'line_ids': ['L1', 'L2'],
        'by': 'Amy',
        'by_id': 's1',
      });
      makes(wentOutOp(['L1'], back: true), 'done', {
        'station': '*pass',
        'line_ids': ['L1'],
        'done': false,
      });
    });

    test('an allergy told for a seat, or for the table', () {
      makes(
        allergyOp(
          const Allergy(seat: 2, allergens: ['peanut'], note: 'severe'),
          by: 'Amy',
          byId: 's1',
        ),
        'allergy',
        {
          'seat': 2,
          'allergens': ['peanut'],
          'note': 'severe',
          'by': 'Amy',
          'by_id': 's1',
        },
      );
      makes(allergyOp(const Allergy()), 'allergy', {'allergens': <String>[], 'note': ''});
    });
  });

  group('its money', () {
    test('a payment is of what the choice says was taken, or of all that is due', () {
      makes(
        payOp(
          const PayChoice(method: 'cash'),
          paymentId: 'p1',
          due: '12.50',
          by: 'Amy',
        ),
        'pay',
        {'payment_id': 'p1', 'method': 'cash', 'amount': '12.50', 'by': 'Amy'},
      );
      makes(
        payOp(
          const PayChoice(method: 'cash', amount: '5.00', tendered: '20.00', note: 'deposit'),
          paymentId: 'p1',
          due: '12.50',
        ),
        'pay',
        {'payment_id': 'p1', 'method': 'cash', 'amount': '5.00', 'tendered': '20.00', 'note': 'deposit'},
      );
    });

    test('a choice that takes no money makes no payment', () {
      expect(() => payOp(const PayChoice(), paymentId: 'p1', due: '12.50'), throwsAssertionError);
    });

    test('a discount and a charge from the sheet carry their own id, who put them on and the approval', () {
      makes(
        discountOp(
          const DiscountSaid(reason: 'staff', kind: 'percent', value: '10', lineId: 'L1'),
          id: 'd1',
          appliedBy: 'Amy',
          approval: 'tok',
        ),
        'discount',
        {
          'discount_id': 'd1',
          'reason': 'staff',
          'kind': 'percent',
          'value': '10',
          'line_id': 'L1',
          'applied_by': 'Amy',
          'approval': 'tok',
        },
      );
      makes(chargeOp('corkage', id: 'c1', appliedBy: 'Amy'), 'charge', {
        'charge_id': 'c1',
        'code': 'corkage',
        'applied_by': 'Amy',
      });
    });

    test('a discount says no more than was chosen: a comp no value, the whole check no dish', () {
      makes(
        discountOp(
          const DiscountSaid(reason: 'comp', kind: 'comp', value: '100', lineId: 'L1'),
          id: 'd1',
        ),
        'discount',
        {'discount_id': 'd1', 'reason': 'comp', 'kind': 'comp', 'line_id': 'L1'},
      );
      makes(
        discountOp(
          const DiscountSaid(reason: 'staff', kind: 'amount', value: '2.00', note: 'regular'),
          id: 'd2',
        ),
        'discount',
        {'discount_id': 'd2', 'reason': 'staff', 'kind': 'amount', 'value': '2.00', 'note': 'regular'},
      );
    });

    test('points spent, and points traded for a dish', () {
      makes(pointsOp(discountId: 'd1', points: 200, appliedBy: 'Amy', approval: 'tok'), 'discount', {
        'discount_id': 'd1',
        'reason': 'points',
        'points': 200,
        'applied_by': 'Amy',
        'approval': 'tok',
      });
      makes(rewardOp(discountId: 'd1', reward: 'spring-rolls', lineId: 'L1', appliedBy: 'Amy'), 'discount', {
        'discount_id': 'd1',
        'reason': 'points',
        'reward': 'spring-rolls',
        'line_id': 'L1',
        'applied_by': 'Amy',
      });
    });

    test('a discount and a charge taken off', () {
      makes(removeDiscountOp('d1'), 'remove_discount', {'discount_id': 'd1'});
      makes(removeChargeOp('c1'), 'remove_charge', {'charge_id': 'c1'});
      makes(removeChargeOp('c1', approval: 'tok'), 'remove_charge', {'charge_id': 'c1', 'approval': 'tok'});
    });
  });
}
