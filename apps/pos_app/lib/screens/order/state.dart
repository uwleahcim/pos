part of '../order_screen.dart';

/// What the order screen holds that more than one of its parts reads: the order and its check as the hub
/// last gave them and as they stand on this screen ([_order]), who is at the screen, what kind of check it
/// is (a table's, coursed, with seats), the fields of a new order, and the seat and the course picked for
/// the next dish. What one part keeps is in that part's file, though the screen draws it.
abstract class _OrderCore extends State<OrderScreen> {
  Order? _read; // what the backend last returned
  Check? _readCheck;

  /// While no backend gives the check: when one last gave what [_read] is, and why none does now. The bar says
  /// it, since the check may have moved on at another screen meanwhile (docs/through-an-outage.md). Null while a
  /// backend answers, and where nobody can tell when (a hub that names no answers).
  ({DateTime at, String why})? _asRead;

  /// Whether [_read] is this device's copy from before the outage, taken as the screen opened: nothing
  /// that hangs on the check was asked for yet (the customer, the calls, the texts, the table).
  bool _fromCopy = false;

  /// Set while no backend answers and this device has no copy of the check, which a hub has: what the place
  /// of the check says while nothing was added to it here. Once something was, that stands there alone and
  /// the bar says so. Null for a check started on this device, which is all here.
  Unread? _notRead;

  /// Line id -> what this screen knew when it added the line: what a dish costs here until a hub has priced it.
  /// It is kept with the step too, so a check that was left, or an app that was closed, while no hub answered
  /// opens with its prices (docs/through-an-outage.md).
  late final _local = {
    for (final MapEntry(key: id, value: known) in widget.outbox.known(widget.orderId).entries) id: LocalLine.of(known),
  };
  String? _lastAdded; // the dish added last on this screen: the check scrolls to it

  /// Why no hub said what the check comes to when it was asked last, and null once one did ([_checkOf]).
  ApiException? _sumsLost;

  /// What asks the hub something before its box comes up, or before the screen goes: once at a time.
  final _oneTap = OneTap();

  /// Who is at the screen now.
  String? get _staffName => widget.session?.staff?.name ?? widget.staffName;
  String? get _staffId => widget.session?.staff?.staffId;

  int? _seat; // null: for the table, shared

  // The fields a new order opens with, until something is put on it (OrderScreen.opening); null from then on.
  late Changed? _opening = widget.opening;
  // and those fields as nobody at this screen said them: what it was opened with, and what the hub filled in
  late Changed _openingAsCame = widget.opening ?? const Changed.nothing();
  DriveNow? _openingDrive; // the drive as the roads are, where a new delivery for now is promised by it
  int _quotedAt = DateTime.now().minute; // the minute the title of such an order was last worked out in
  final _details = GlobalKey<OrderDetailsState>(); // the name, the number and the rest, on the order
  // for a to-go order: a big order is promised later, settled as it is sent
  late Quotes? _quotes = widget.quotes ?? widget.api.quotesHeld;
  DeliveryFees? _fees; // what a delivery costs here, read once for a to-go order; null where none is charged

  /// Some of what the location says once a check (`_readTerms`) came from this device's copies: as old as the device's
  /// last use. It is asked for again once a hub is there.
  bool _termsCopied = false;

  /// Notes for [_termsCopied] who gave what was just read under [name]. False where a hub was to, and its answer was
  /// lost.
  bool _fromHub(String name) {
    final copied = widget.api.whyCopied(name);
    if (copied == null) return true;
    _termsCopied = true;
    return !copied.away;
  }

  bool _sentHere = false; // dishes were sent to the kitchen from this screen since it opened
  final _changes = _Changes(); // tells the split screen, which stands over this one, of a new read

  /// The course picked for the dishes rung in next: the starred one as the check opens, and from then on
  /// the one tapped on the bar or on the check. Null where no dish is coursed, and where each dish goes to
  /// its own course until one is picked ("Auto" on the bar: `Coursing.byDish`, docs/own-course.md).
  late String? _course = widget.coursing.picked;

  /// The check as the list of checks has it; null for a check on no list this device holds.
  Order? get _inList =>
      widget.api.ordersHeld(status: 'open')?.where((order) => order.orderId == widget.orderId).firstOrNull ??
      widget.known;

  /// [_inList] for as long as the check was not read itself: whose it is, what kind, who sits there and which dishes
  /// are on it, without what they cost and how they were chosen. Null once it was read.
  Order? get _listed => _read != null ? null : _inList;

  /// What this screen knows of the check: until it was read what the list of checks has of it, with what this device
  /// added since; and from then on the check as it stands here ([_order]). The bar, the lines under it and the bar
  /// over the menu are drawn from this.
  Order? get _known {
    final listed = _listed;
    if (listed == null) return _order;
    return withLocalOps(
      listed,
      widget.outbox.localOps(widget.orderId),
      accepted: widget.outbox.accepted(widget.orderId),
    );
  }

  /// Whether what stands here is only a part of the check: what this device sent since it last read it, with
  /// dishes on it that the list of checks knows and this screen has not read yet. A check that was left with a
  /// dish just sent and is opened again would else show that dish alone, and its price for the sum. What is rung
  /// in on this screen meanwhile does show at the tap ([_lastAdded]).
  bool get _inPart {
    if (_lastAdded != null || _notRead != null) return false;
    final listed = _listed, order = _order;
    if (listed == null || order == null) return false;
    final here = {for (final line in order.lines) line.lineId};
    return listed.activeLines.any((line) => !here.contains(line.lineId));
  }

  /// Whether the check on this screen is a table's: the one kind that is coursed and has seats
  /// (`Order.isCoursed`, `Order.hasSeats`). Until it was read or opened here, the list of checks says so, and a
  /// check nobody knows is taken for a table's. (One this device holds only later operations of, left a moment
  /// ago with its read on its way, does not say it itself.)
  bool get _ofTable {
    final order = _order;
    if (order == null || (_read == null && !order.fields.containsKey('order_type'))) return _listed?.isCoursed ?? true;
    return order.isCoursed;
  }

  /// The location's coursing for this check, and none for a check that is not coursed: no chip, no heading
  /// and no fire of theirs is by course.
  Coursing get _coursing => _ofTable ? widget.coursing : Coursing.none;

  /// Whether a dish of this check can be on a seat: the location's tables have seats (**Guests and seats**)
  /// and the check is a table's. A to-go order and a bar tab have none, whatever the tables have: no seat
  /// is offered there, no dish says one, and nothing is split or told by seat.
  bool get _bySeat => widget.seats && _ofTable;

  /// The order as it stands on this screen: the last read plus this device's operations not yet in it. An
  /// order that opened with nothing asked and has nothing on it yet is what it would be opened with.
  Order? get _order {
    if (_opening case final opening?) {
      // quoted as it would be if it were opened this minute: the time in its title is the one to tell
      final quote = opening.of(Fields.orderType) == 'takeout' ? _quotedAfresh(opening, drive: _openingDrive) : null;
      return withLocalOps(Order.empty(widget.orderId), [
        {
          'kind': 'create',
          'data': {...opening.carried, ...?quote?.carried},
        },
      ], fees: _fees);
    }
    final local = widget.outbox.localOps(widget.orderId);
    final base = _read ?? (local.isEmpty ? null : (_named ??= _asListed));
    // a line is marked while what changed it waits to be sent: what a hub has taken is laid over, unmarked
    if (base == null) return null;
    return withLocalOps(base, local, accepted: widget.outbox.accepted(widget.orderId), fees: _fees);
  }

  /// Whether the check was started on this device, and no hub was seen to have it: all of it is here.
  bool get _startedHere => widget.outbox.localOps(widget.orderId).any((op) => op['kind'] == 'create');

  /// What [order] comes to: as the hub last said, worked out anew for what this device changed since. For a check no
  /// hub priced yet the tax comes from the rates the last priced one carried, and its buttons are those of the last one
  /// a hub gave ([PosApi.checksDo]). And where a hub has the check and did not say what it comes to, its dishes stand
  /// at their prices and it has no sums ([Check.summed]).
  Check _checkOf(Order order) => estimateCheck(
    _readCheck ?? widget.api.savedTaxesFor(order.orderType),
    order,
    _local,
    whole: _readCheck != null || _opening != null || _startedHere,
    does: _readCheck?.does ?? widget.api.checksDo,
  );

  /// Whether money is still to collect on a to-go order: by what it comes to ([sums]), and where nobody can say that,
  /// as the list of checks tells it, unless more was rung in or paid since.
  bool _owing(Order order, Check? sums) {
    if (sums != null) return cents(sums.due) > 0;
    final listed = _inList;
    if (listed == null || listed.payments.length != order.payments.length) return owes(order);
    final there = {for (final line in listed.activeLines) line.lineId};
    return owes(listed) || order.activeLines.any((line) => !there.contains(line.lineId));
  }

  /// Reads the check again (`reading.dart`): done once a hub gave it, or could not.
  Future<void> _refresh();

  /// What something added on this device is laid on until the check is read ([_order]): empty, but called
  /// what the list of checks last called it (its table, or whose order it is). A table's check stood there
  /// as a to-go order with no number, and what was rung on it took no seat and no course. The list's own
  /// copy of its dishes is not taken for the check: it has no prices and none of the choices made.
  Order? _named;
  Order get _asListed {
    final listed = _listed;
    final empty = Order.empty(widget.orderId);
    if (listed == null) return empty;
    return withLocalOps(empty, [
      {'kind': 'create', 'data': listed.fields},
    ]);
  }

  /// What a to-go order with these fields is quoted when it is quoted afresh, at this minute: the channel's
  /// minutes, or Delivery's for one that is brought to the customer, and the rush; and for an order for now
  /// the time that makes. One the customer named a time for keeps it, and is told how long before it the
  /// kitchen starts.
  Changed _quoted({
    required String channel,
    required bool forLater,
    required int? promisedAt,
    required bool delivery,
    DriveNow? drive,
  }) {
    final quotes = _quotes ?? const Quotes();
    // by the hub's clock: the kitchen's screens count to the promised time by it, and it ends the rush
    final now = DateTime.fromMillisecondsSinceEpoch(widget.api.nowMs());
    final promised = forLater && promisedAt != null ? DateTime.fromMillisecondsSinceEpoch(promisedAt) : null;
    final minutes = quotes.minutesFor(
      channel,
      at: now,
      promised: promised,
      delivery: delivery, // brought to them: the cooking and the drive
      drive: drive,
    );
    return Changed([
      Fields.quotedMinutes(minutes),
      if (promised == null) Fields.promisedAt(now.add(Duration(minutes: minutes)).millisecondsSinceEpoch),
    ]);
  }

  /// [_quoted] for an order no hub has yet, by the fields it would open with.
  Changed _quotedAfresh(Changed opening, {DriveNow? drive}) => _quoted(
    channel: opening.of(Fields.channel) ?? 'counter',
    forLater: opening.of(Fields.forLater) ?? false,
    promisedAt: opening.of(Fields.promisedAt),
    delivery: opening.of(Fields.handover) == 'delivery',
    drive: drive,
  );

  /// Says something at the foot of the screen; nothing once the check was left, with the hub's answer to what
  /// was tapped on it still on its way.
  void _say(String message) {
    if (mounted) ScaffoldMessenger.of(context).say(SnackBar(content: Text(message)));
  }

  /// The party size, or more when a dish is on a higher seat.
  int _seats(Order? order) {
    var seats = (order?.fields['guests'] as int?) ?? 0;
    for (final line in order?.activeLines ?? const <Line>[]) {
      if ((line.seat ?? 0) > seats) seats = line.seat!;
    }
    for (final told in order?.allergies ?? const <Allergy>[]) {
      if ((told.seat ?? 0) > seats) seats = told.seat!; // a seat with an allergy never drops out of sight
    }
    return seats;
  }
}

/// Tells whoever listens that this screen read something new.
class _Changes extends ChangeNotifier {
  void tell() => notifyListeners();
}
