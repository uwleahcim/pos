import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/deliveries.dart';
import 'package:pos_app/delivery_board.dart';
import 'package:pos_app/shipday.dart';

import 'delivery_test.dart' show soon;
import 'drivers_test.dart' show bag, read, tom, wei;
import 'hub.dart';

/// The deliveries on one screen (docs/delivery.md, "One screen with Shipday"): the POS's own open deliveries
/// and Shipday's are put together so that every delivery is there once, under the heading that says how far
/// along it is. These tests are about that putting together ([deliveryBoardOf]); what the screen makes of it
/// is in deliveries_shipday_test.dart.

final reyes = Hub.shipdayDriver(501, 'Tom Reyes', orders: 2);
final zhang = Hub.shipdayDriver(502, 'Wei Zhang');

int ms(int hour, [int minute = 0]) => DateTime(2026, 11, 16, hour, minute).millisecondsSinceEpoch;

/// The POS's own deliveries as the screen works them out from the open checks.
Deliveries pos(List<Map<String, dynamic>> orders) =>
    deliveriesOf([for (final each in orders) read(each)], soon.subtract(const Duration(minutes: 20)));

ShipdayBoard picture({
  List<Map<String, dynamic>> orders = const [],
  List<Map<String, dynamic>>? unsent,
  List<String>? can = const ['driver', 'status', 'ready'],
  bool on = true,
  bool answered = true,
}) => ShipdayBoard.fromJson(
  Hub.shipdayStands(on: on, read: answered, can: can, orders: orders, unsent: unsent, drivers: [reyes, zhang]),
);

/// A check of the POS that Shipday took Out: the hub wrote Shipday's driver on it.
Map<String, dynamic> takenOut(String id, int no, {int driver = 501, String name = 'Tom Reyes', int left = 30}) {
  final o = bag(id, no, driver: tom, left: left);
  (o['fields'] as Map<String, dynamic>)
    ..['driver'] = name
    ..['driver_id'] = 'shipday:$driver';
  return o;
}

/// What a list of rows is, in order: each row's id with Shipday's own id where it has a delivery there.
List<String> ids(List<DeliveryRow> rows) => [
  for (final row in rows) [row.order?.orderId ?? '-', row.shipday?.id ?? '-'].join('/'),
];

List<String> loads(DeliveryBoard board) => [
  for (final load in board.out) '${load.driverId} ${load.name}: ${ids(load.rows).join(' ')}',
];

void main() {
  group('without Shipday', () {
    test('the board is the POS\'s own deliveries, with nothing said of Shipday', () {
      final own = pos([bag('w1', 11), bag('w2', 12, stage: 'new'), bag('t1', 14, driver: tom)]);
      for (final shipday in [
        null, // an older hub
        picture(on: false), // no key
        picture(answered: false, orders: [Hub.shipdayOrder(7001, '1')]), // a key Shipday has not answered with
      ]) {
        final board = deliveryBoardOf(own, shipday);
        expect(board.shipday, isNull);
        expect(ids(board.waiting), ['w1/-', 'w2/-']);
        expect(board.waiting.every((row) => row.unsent == null), isTrue);
        expect(board.given, isEmpty);
        expect(board.other, isEmpty);
        expect(loads(board), ['d1 Tom: t1/-']);
        expect(board.outCount, 1);
        expect(DeliveryBoard.note(shipday), isNull);
      }
      expect(shipdayListed(picture()), isTrue);
      expect(
        (shipdayListed(null), shipdayListed(picture(on: false)), shipdayListed(picture(answered: false))),
        (false, false, false),
      );
    });

    test('with nothing anywhere the board is empty', () {
      final board = deliveryBoardOf(const Deliveries(), picture());
      for (final list in [board.waiting, board.given, board.out, board.other]) {
        expect(list, isEmpty);
      }
      expect(board.outCount, 0);
      expect(board.shipday, isNotNull);
    });
  });

  group('every delivery once', () {
    test('a check that is a delivery in Shipday is one row with both', () {
      final board = deliveryBoardOf(
        pos([bag('w1', 11), bag('w2', 12)]),
        picture(orders: [Hub.shipdayOrder(7001, '1270166229', check: Hub.shipdayCheck('w1', 11))]),
      );
      expect(ids(board.waiting), ['w1/7001', 'w2/-']);
      final row = board.waiting.first;
      expect((row.id, row.order!.orderNo, row.shipday!.number), ('w1', 11, '1270166229'));
      expect(board.waiting.last.shipday, isNull);
    });

    test('a delivery Shipday has that is on no open check here is a row of its own', () {
      final board = deliveryBoardOf(
        pos([bag('w1', 11)]),
        picture(
          orders: [
            Hub.shipdayOrder(7001, 'A-1'), // nothing on the POS matches
            Hub.shipdayOrder(7002, 'A-2', check: Hub.shipdayCheck('gone', 9, status: 'closed')), // its check closed
            Hub.shipdayOrder(7003, 'A-3', check: Hub.shipdayCheck('table', 31)), // open, but no delivery of the POS's
          ],
        ),
      );
      expect(ids(board.waiting), ['w1/-', '-/7001', '-/7002', '-/7003']);
      expect([for (final row in board.waiting.skip(1)) row.id], ['shipday-7001', 'shipday-7002', 'shipday-7003']);
      expect(board.waiting[2].shipday!.check!.orderId, 'gone');
    });

    test('a second delivery of a check that has its row is not left out', () {
      final board = deliveryBoardOf(
        pos([bag('w1', 11)]),
        picture(
          orders: [
            Hub.shipdayOrder(7001, 'A-1', check: Hub.shipdayCheck('w1', 11)),
            Hub.shipdayOrder(7002, 'A-2', check: Hub.shipdayCheck('w1', 11, by: 'phone')),
          ],
        ),
      );
      expect(ids(board.waiting), ['w1/7001', '-/7002']);
    });

    test('nothing is counted twice: as many rows as there are deliveries', () {
      final board = deliveryBoardOf(
        pos([bag('w1', 11), bag('w2', 12), bag('t1', 14, driver: tom), takenOut('s1', 15)]),
        picture(
          orders: [
            Hub.shipdayOrder(7001, 'A-1', check: Hub.shipdayCheck('w1', 11)),
            Hub.shipdayOrder(7002, 'A-2', state: 'STARTED', driver: zhang, check: Hub.shipdayCheck('w2', 12)),
            Hub.shipdayOrder(7003, 'A-3', state: 'PICKED_UP', driver: reyes, check: Hub.shipdayCheck('s1', 15)),
            Hub.shipdayOrder(7004, 'A-4', state: 'PICKED_UP', driver: reyes),
            Hub.shipdayOrder(7005, 'A-5'),
          ],
        ),
      );
      // four checks and five deliveries in Shipday, three of them the same: six deliveries in all
      final all = [...board.waiting, ...board.given, for (final load in board.out) ...load.rows, ...board.other];
      expect(all.length, 6);
      expect({for (final row in all) row.id}.length, 6);
      expect(board.outCount, 3);
    });
  });

  group('where a delivery stands', () {
    test('a check that has not left goes by what Shipday says of it', () {
      final board = deliveryBoardOf(
        pos([bag('w1', 11), bag('w2', 12), bag('w3', 13), bag('w4', 16), bag('w5', 17)]),
        picture(
          orders: [
            Hub.shipdayOrder(7001, 'A-1', check: Hub.shipdayCheck('w1', 11)), // nobody has it
            Hub.shipdayOrder(7002, 'A-2', state: 'NOT_ACCEPTED', driver: reyes, check: Hub.shipdayCheck('w2', 12)),
            Hub.shipdayOrder(7003, 'A-3', state: 'STARTED', driver: zhang, check: Hub.shipdayCheck('w3', 13)),
            Hub.shipdayOrder(
              7004,
              'A-4',
              state: 'PICKED_UP',
              driver: reyes,
              pickedUpMs: ms(18, 10),
              check: Hub.shipdayCheck('w4', 16),
            ),
          ],
        ),
      );
      expect(ids(board.waiting), ['w1/7001', 'w5/-']);
      expect(ids(board.given), ['w2/7002', 'w3/7003']);
      // picked up in Shipday while the POS never sent it out: out all the same, with Shipday's driver
      expect(loads(board), ['shipday:501 Tom Reyes: w4/7004']);
      expect(board.out.single.since, ms(18, 10));
    });

    test('a check that is Out is out with whoever the check names, whatever Shipday says', () {
      final board = deliveryBoardOf(
        pos([bag('t1', 14, driver: tom, left: 40), takenOut('s1', 15, left: 10)]),
        picture(
          orders: [
            // the POS's own driver took one that is in Shipday too, where nobody has it
            Hub.shipdayOrder(7001, 'A-1', check: Hub.shipdayCheck('t1', 14)),
            Hub.shipdayOrder(7002, 'A-2', state: 'PICKED_UP', driver: reyes, check: Hub.shipdayCheck('s1', 15)),
          ],
        ),
      );
      expect(board.waiting, isEmpty);
      expect(board.given, isEmpty);
      expect(loads(board), ['d1 Tom: t1/7001', 'shipday:501 Tom Reyes: s1/7002']);
    });

    test('a delivery on no open check here stands where Shipday says', () {
      final board = deliveryBoardOf(
        const Deliveries(),
        picture(
          orders: [
            Hub.shipdayOrder(7001, 'A-1'),
            Hub.shipdayOrder(7002, 'A-2', state: 'NOT_ACCEPTED', driver: reyes),
            Hub.shipdayOrder(7003, 'A-3', state: 'NOT_STARTED_YET', driver: reyes),
            Hub.shipdayOrder(7004, 'A-4', state: 'STARTED', driver: zhang),
            Hub.shipdayOrder(7005, 'A-5', state: 'PICKED_UP', driver: zhang, pickedUpMs: ms(18, 5)),
            Hub.shipdayOrder(7006, 'A-6', state: 'READY_TO_DELIVER', driver: zhang, pickedUpMs: ms(18)),
            Hub.shipdayOrder(7007, 'A-7', state: 'SOMETHING_NEW', driver: reyes),
            Hub.shipdayOrder(7008, 'A-8', state: 'PICKED_UP'), // on its way with nobody named
          ],
        ),
      );
      expect(ids(board.waiting), ['-/7001']);
      expect(ids(board.given), ['-/7002', '-/7003', '-/7004']);
      // a state this build has no heading for is listed all the same
      expect(ids(board.other), ['-/7007']);
      expect(loads(board), ['shipday : -/7008', 'shipday:502 Wei Zhang: -/7006 -/7005']);
    });

    test('one of Shipday\'s drivers has one load: the checks Shipday took Out and what else they picked up', () {
      final board = deliveryBoardOf(
        pos([takenOut('s1', 15, left: 30)]),
        picture(
          orders: [
            Hub.shipdayOrder(7002, 'A-2', state: 'PICKED_UP', driver: reyes, check: Hub.shipdayCheck('s1', 15)),
            Hub.shipdayOrder(7003, 'A-3', state: 'PICKED_UP', driver: reyes, pickedUpMs: ms(18, 10)),
          ],
        ),
      );
      expect(board.out.length, 1);
      expect(board.out.single.driverId, 'shipday:501');
      expect(board.out.single.name, 'Tom Reyes');
      expect(board.out.single.rows.length, 2);
    });
  });

  group('sending to Shipday', () {
    final unsent = [Hub.shipdayUnsent('w1', 11), Hub.shipdayUnsent('w2', 12, why: 'no_phone')];

    test('a check that is not in Shipday carries what the hub says of sending it', () {
      final board = deliveryBoardOf(
        pos([bag('w1', 11), bag('w2', 12), bag('w3', 13)]),
        picture(can: Hub.shipdayCanSend, unsent: unsent),
      );
      expect(
        [for (final row in board.waiting) (row.id, row.unsent?.canBeSent, row.unsent?.why)],
        [
          ('w1', true, null),
          ('w2', false, 'no_phone'),
          ('w3', null, null), // one the hub does not offer: a website order, say
        ],
      );
    });

    test('a hub that does not send says nothing of it', () {
      final board = deliveryBoardOf(pos([bag('w1', 11)]), picture(unsent: unsent));
      expect(board.waiting.single.unsent, isNull);
    });

    test('a check that is in Shipday already is not offered, nor one that is out', () {
      final board = deliveryBoardOf(
        pos([bag('w1', 11), bag('w2', 12, driver: tom)]),
        picture(
          can: Hub.shipdayCanSend,
          unsent: unsent, // the hub's list a moment behind Shipday's
          orders: [Hub.shipdayOrder(7001, '11-K7QD', check: Hub.shipdayCheck('w1', 11, by: 'sent'))],
        ),
      );
      expect(board.waiting.single.unsent, isNull);
      expect(board.out.single.rows.single.unsent, isNull);
    });
  });

  group('the order of things', () {
    test('the POS\'s checks as the POS lists them, then Shipday\'s own by when they are wanted', () {
      final board = deliveryBoardOf(
        pos([bag('w1', 11, stage: 'new'), bag('w2', 12)]),
        picture(
          orders: [
            Hub.shipdayOrder(7001, 'A-1', dueMs: ms(19)),
            Hub.shipdayOrder(7002, 'A-2', placedMs: ms(18)), // no time it is wanted for: when it was placed
            Hub.shipdayOrder(7003, 'A-3', dueMs: ms(18, 30)),
            Hub.shipdayOrder(7004, 'A-4', dueMs: ms(18, 30)), // the same time: as Shipday listed them
          ],
        ),
      );
      final own = [
        for (final order in pos([bag('w1', 11, stage: 'new'), bag('w2', 12)]).waiting) order.orderId,
      ];
      expect(ids(board.waiting), [for (final id in own) '$id/-', '-/7002', '-/7003', '-/7004', '-/7001']);
    });

    test('the driver whose first bag left first is on top, and their bags in the order they left', () {
      final board = deliveryBoardOf(
        pos([
          bag('t1', 14, driver: tom, left: 10),
          bag('t2', 15, driver: tom, left: 25),
          bag('x1', 16, driver: wei, left: 40),
        ]),
        picture(
          orders: [
            Hub.shipdayOrder(
              7005,
              'A-5',
              state: 'PICKED_UP',
              driver: zhang,
              pickedUpMs: soon.subtract(const Duration(minutes: 30)).millisecondsSinceEpoch,
            ),
          ],
        ),
      );
      expect(loads(board), ['d2 Wei: x1/-', 'shipday:502 Wei Zhang: -/7005', 'd1 Tom: t2/- t1/-']);
      expect(board.out.last.since, soon.subtract(const Duration(minutes: 25)).millisecondsSinceEpoch);
      // a driver looks for their own
      expect([for (final load in board.mineFirst('d1')) load.driverId], ['d1', 'd2', 'shipday:502']);
      expect([for (final load in board.mineFirst('s9')) load.driverId], ['d2', 'shipday:502', 'd1']);
      expect([for (final load in board.mineFirst(null)) load.driverId], ['d2', 'shipday:502', 'd1']);
    });
  });

  test('the button that opens the screen says what Shipday needs, where it is read', () {
    final board = picture(orders: [Hub.shipdayOrder(7001, 'A-1'), Hub.shipdayOrder(7002, 'A-2')]);
    expect(DeliveryBoard.note(board), board.note);
    expect(DeliveryBoard.note(board), isNotNull);
    expect(DeliveryBoard.note(picture(answered: false)), isNull);
  });
}
