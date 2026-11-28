/// The deliveries on one screen (docs/delivery.md, "One screen with Shipday"): the POS's own open deliveries
/// and the ones Shipday has, put together so that every delivery is there once. A delivery is a check on the
/// POS, a delivery in Shipday, or both: the hub says which check a Shipday delivery is (docs/shipday.md,
/// "Which check a delivery is"), and the two are one row here.
///
/// Worked out from what the hub lists ([Deliveries], [ShipdayBoard]); nothing here is kept.
library;

import 'api.dart';
import 'deliveries.dart';
import 'shipday.dart';

/// Whether [board] is a picture of Shipday to show: the hub has a key and Shipday has answered.
bool shipdayListed(ShipdayBoard? board) => board != null && board.on && board.read;

/// One delivery, once: the open check it is on the POS, the delivery it is in Shipday, or both.
class DeliveryRow {
  const DeliveryRow({this.order, this.shipday, this.unsent}) : assert(order != null || shipday != null);

  /// The open check on the POS; null for a delivery Shipday has that is on no open check here.
  final Order? order;

  /// The delivery in Shipday, while it is not finished there; null where Shipday has none for the check, or
  /// is not read.
  final ShipdayOrder? shipday;

  /// What the hub says of sending the check to Shipday; only on one that is not there and could be.
  final ShipdayUnsent? unsent;

  /// What a list knows it by: the check's id, or Shipday's where there is no check.
  String get id => order?.orderId ?? 'shipday-${shipday!.id}';

  /// When it left, as far as either says (ms).
  int? get leftAt => order?.outAt ?? shipday?.pickedUpMs;
}

/// What one driver has out, the bag that left first at the top: one of the POS's own staff, or one of
/// Shipday's drivers ([driverId] is then `shipday:501`, as the hub writes it on a check Shipday took Out).
class DeliveryLoad {
  const DeliveryLoad({required this.driverId, required this.name, required this.rows});

  final String driverId;
  final String name;
  final List<DeliveryRow> rows;

  /// When the first of them left (ms), if any said so.
  int? get since =>
      rows.map((row) => row.leftAt).whereType<int>().fold<int?>(null, (a, b) => a == null || b < a ? b : a);
}

/// Every delivery once, by how far along it is: [waiting] for somebody to take it, [given] to one of
/// Shipday's drivers who has not picked it up, [out] by driver, and [other] for what Shipday lists in a state
/// this build has no heading for.
class DeliveryBoard {
  const DeliveryBoard({
    this.shipday,
    this.waiting = const [],
    this.given = const [],
    this.out = const [],
    this.other = const [],
  });

  /// Shipday's picture, where the hub reads Shipday and it has answered; null where it does not, and the
  /// lists are then the POS's alone.
  final ShipdayBoard? shipday;
  final List<DeliveryRow> waiting;
  final List<DeliveryRow> given;
  final List<DeliveryLoad> out;
  final List<DeliveryRow> other;

  /// How many bags are out, with all the drivers together.
  int get outCount => out.fold(0, (n, load) => n + load.rows.length);

  /// The loads with [staffId]'s own first: a driver looks for theirs.
  List<DeliveryLoad> mineFirst(String? staffId) => [
    for (final load in out)
      if (load.driverId == staffId) load,
    for (final load in out)
      if (load.driverId != staffId) load,
  ];

  /// A few words for the button that opens the screen, where Shipday is read: "2 need a driver", else
  /// "3 out"; null while there is nothing to say.
  static String? note(ShipdayBoard? shipday) => shipdayListed(shipday) ? shipday!.note : null;
}

/// The id a check carries for one of Shipday's drivers, as the hub writes it: `shipday:501`, or `shipday`
/// for one Shipday did not name.
String _shipdayDriverId(ShipdayCarrier? driver) => driver == null ? 'shipday' : 'shipday:${driver.id}';

/// [items] by [compare], the ones that compare the same in the order they came.
List<T> _sorted<T>(Iterable<T> items, int Function(T a, T b) compare) {
  final placed = items.indexed.toList()
    ..sort((a, b) {
      final order = compare(a.$2, b.$2);
      return order != 0 ? order : a.$1.compareTo(b.$1);
    });
  return [for (final (_, item) in placed) item];
}

/// Puts the POS's own deliveries ([pos]) and Shipday's ([shipday], null or unread where the hub has none)
/// together. A check that is a delivery in Shipday is one row with both; a delivery Shipday has that is on
/// no open check here is a row of its own, and so is a second delivery of a check that has its row: nothing
/// Shipday lists is left out.
///
/// Where a row stands: a check that is Out is out with whoever the check names. One that has not left is
/// out all the same once Shipday says a driver picked it up, with that driver; it is [DeliveryBoard.given]
/// while one of Shipday's drivers was given it; else it waits.
DeliveryBoard deliveryBoardOf(Deliveries pos, ShipdayBoard? shipday) {
  final listed = shipdayListed(shipday);
  final theirs = <String, ShipdayOrder>{};
  final unsent = <String, ShipdayUnsent>{};
  if (listed) {
    for (final order in shipday!.orders) {
      final check = order.check;
      if (check != null) theirs.putIfAbsent(check.orderId, () => order);
    }
    if (shipday.sends) {
      for (final delivery in shipday.unsent) {
        unsent[delivery.orderId] = delivery;
      }
    }
  }
  final rowed = <int>{}; // Shipday's deliveries that are on a check's row
  final waiting = <DeliveryRow>[], given = <DeliveryRow>[], other = <DeliveryRow>[];
  final loads = <String, List<DeliveryRow>>{};
  final names = <String, String>{};
  void outWith(String driverId, String name, DeliveryRow row) {
    loads.putIfAbsent(driverId, () => []).add(row);
    if ((names[driverId] ?? '').isEmpty) names[driverId] = name;
  }

  for (final order in pos.waiting) {
    final delivery = theirs[order.orderId];
    if (delivery != null) rowed.add(delivery.id);
    final row = DeliveryRow(order: order, shipday: delivery, unsent: delivery == null ? unsent[order.orderId] : null);
    if (delivery != null && delivery.onItsWay) {
      outWith(_shipdayDriverId(delivery.driver), delivery.driver?.called ?? '', row);
    } else if (delivery != null && delivery.withDriver) {
      given.add(row);
    } else {
      waiting.add(row);
    }
  }
  for (final load in pos.out) {
    for (final order in load.orders) {
      final delivery = theirs[order.orderId];
      if (delivery != null) rowed.add(delivery.id);
      outWith(load.driverId, load.name, DeliveryRow(order: order, shipday: delivery));
    }
  }
  if (listed) {
    // what Shipday has that is on no check's row: on no open check here, or a second delivery of a check
    // that has its row. The one wanted soonest first.
    final alone = _sorted([
      for (final order in shipday!.orders)
        if (!rowed.contains(order.id)) order,
    ], (a, b) => (a.dueMs ?? a.placedMs ?? 0).compareTo(b.dueMs ?? b.placedMs ?? 0));
    for (final order in alone) {
      final row = DeliveryRow(shipday: order);
      if (order.needsDriver) {
        waiting.add(row);
      } else if (order.withDriver) {
        given.add(row);
      } else if (order.onItsWay) {
        outWith(_shipdayDriverId(order.driver), order.driver?.called ?? '', row);
      } else {
        other.add(row);
      }
    }
  }
  final out = _sorted([
    for (final MapEntry(key: id, value: rows) in loads.entries)
      DeliveryLoad(
        driverId: id,
        name: names[id] ?? '',
        rows: _sorted(rows, (a, b) => (a.leftAt ?? 0).compareTo(b.leftAt ?? 0)),
      ),
  ], (a, b) => (a.since ?? 0).compareTo(b.since ?? 0));
  return DeliveryBoard(shipday: listed ? shipday : null, waiting: waiting, given: given, out: out, other: other);
}
