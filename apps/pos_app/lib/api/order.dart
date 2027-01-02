part of '../api.dart';

/// One line of an order, exactly as the backend reports it.
class Line {
  const Line({
    required this.lineId,
    required this.item,
    required this.qty,
    required this.status,
    this.seat,
    this.course,
    this.note = '',
    this.rank = 0,
    this.modifiedAfterFire = false,
    this.fired = false,
    this.onHold = false,
    this.sentMs,
    this.request,
    this.itemId,
    this.entryId,
    this.unitPrice,
    this.taxClass,
    this.modifiers = const [],
    this.zhName,
    this.replaces,
    this.moreOf,
    this.by = '',
    this.byId,
    this.voidReason = '',
    this.allergy = const [],
    this.checks,
    this.kitchen,
    this.pending = false,
  });

  factory Line.fromJson(String lineId, Map<String, dynamic> json) => Line(
    lineId: lineId,
    item: json['item'] as String? ?? '',
    qty: json['qty'] as int? ?? 1,
    status: json['status'] as String? ?? 'active',
    seat: json['seat'] as int?,
    course: json['course'] as String?,
    note: json['note'] as String? ?? '',
    rank: (json['rank'] as num?)?.toDouble() ?? 0,
    modifiedAfterFire: json['modified_after_fire'] as bool? ?? false,
    fired: json['fired'] as bool? ?? false,
    onHold: json['on_hold'] == true,
    sentMs: (json['sent_ms'] as num?)?.toInt(),
    request: json['request'] == null ? null : LineRequest.fromJson(json['request'] as Map<String, dynamic>),
    itemId: (json['priced'] as Map?)?['item'] as String?,
    entryId: (json['priced'] as Map?)?['entry_id'] as String?,
    unitPrice: (json['priced'] as Map?)?['unit_price'] as String?,
    taxClass: (json['priced'] as Map?)?['tax_class'] as String?,
    modifiers: shownModifiers((json['priced'] as Map?)?['modifiers']),
    zhName: chineseLineName(json['priced']),
    replaces: json['replaces'] as String?,
    moreOf: json['more_of'] as String?,
    by: json['by'] as String? ?? '',
    byId: json['by_id'] as String?,
    voidReason: (json['voided'] as Map?)?['reason_name'] as String? ?? '',
    allergy: [
      for (final code in json['allergy'] as List? ?? const [])
        if (code is String) code,
    ],
    checks: checkNumbers(json['checks']),
    kitchen: KitchenWord.fromJson(json['kitchen']),
  );

  final String lineId;
  final String item;
  final int qty;
  final String status;
  final int? seat;
  final String? course;
  final String note;

  /// Its place on the check: lines show, print and are charged in rank order (the order they were added,
  /// until a drag on the check moves one).
  final double rank;
  final bool modifiedAfterFire;

  /// Sent to the kitchen. Until then a line can simply come off; after, taking it off is a void.
  final bool fired;

  /// Kept back by hand (docs/hold.md): a fire leaves it, even the fire of its own course, and once a fire
  /// sent other dishes the hold is over and the dish goes with the fire after. The hub says so, and only of
  /// a dish the kitchen was not sent; false from a hub that keeps no holds.
  final bool onHold;

  /// When the kitchen got it, on the clock of the screen that sent it; null until it is sent, and from a
  /// hub that does not say yet. A dish that came over from another table keeps the time it was sent there.
  final int? sentMs;

  /// What was chosen, so the options sheet can reopen with it; null on a phase 0 typed line.
  final LineRequest? request;
  final String? itemId;
  final String? entryId;

  /// What one of it costs as the hub priced it ("24.95"); null on a line the hub has not priced or answered
  /// for yet. A sent dish changed into one that comes to less is a void (docs/voids.md).
  final String? unitPrice;

  /// The class it was taxed as when it was sold, and the choices a check lists under it with the price of each: with
  /// [unitPrice] all that the hub says of it on a check, for a screen that has the order and not its check
  /// (docs/through-an-outage.md). Null, and none, on a line the hub has not priced.
  final String? taxClass;
  final List<CheckModifier> modifiers;

  /// What the dish is called in Chinese, for a person who reads its names that way (docs/dish-names.md);
  /// null where the menu names it in English only. [item] stays what the line is recorded as.
  final String? zhName;

  /// The line this one took the place of: an edit (other choices, a kitchen note) voids a line and adds the
  /// changed dish as a new one. A comp on the old line is on this one, here and on the hub.
  final String? replaces;

  /// The line of a dish the kitchen has that this one is more of (docs/voids.md, "More of a dish the kitchen
  /// has"); null for any other, and from a hub that does not say.
  final String? moreOf;

  /// Who added the line, by name and by staff id, when the screen that added it knew: with hands-free switching
  /// a check one server opened is added to by another, and each dish says whose it is.
  final String by;
  final String? byId;

  /// Why it was voided, as the location names the reason; empty for a line that is not a void, and for a
  /// void made before reasons were asked.
  final String voidReason;

  /// What the menu says this dish has in it that its seat (or the whole table) told of an allergy to, by
  /// the menu's allergen codes, as the hub works it out. Empty says only that the menu lists nothing: the
  /// kitchen is told of the allergy either way.
  final List<String> allergy;

  /// The checks of a split table this dish was put on by hand, by number (several: shared between them);
  /// null while nobody did, and the split's own rule places it (its seat's check, or the first).
  final List<int>? checks;

  /// What the kitchen has said of the dish, as the hub reads the cooks' marks: ready, gone out, or one of
  /// its stations still working on it. Null while the kitchen has said nothing, which is every dish of a
  /// kitchen that works off paper, and from a hub older than these words.
  final KitchenWord? kitchen;

  bool get isActive => status == 'active';
  bool get isVoid => status == 'void';

  /// Taken off before it was fired: gone from the screen, kept only in the log.
  bool get isRemoved => status == 'removed';
  bool get canEdit => isActive && request != null && itemId != null;

  /// Made or changed by an operation of this device that is still waiting to be sent: no backend has it yet.
  final bool pending;

  /// The same line with some fields changed; [clearCourse] takes the course off, [clearSeat] the seat (a
  /// to-go order's dish out of its bag) and [clearChecks] puts the dish back where the split places it.
  /// [kitchen] is the kitchen's word as it stands now.
  Line copyWith({
    String? status,
    bool? fired,
    bool? onHold,
    int? sentMs,
    bool? pending,
    int? qty,
    String? note,
    int? seat,
    bool clearSeat = false,
    String? course,
    bool clearCourse = false,
    double? rank,
    List<int>? checks,
    bool clearChecks = false,
    KitchenWord? kitchen,
  }) => Line(
    lineId: lineId,
    item: item,
    qty: qty ?? this.qty,
    status: status ?? this.status,
    seat: clearSeat ? null : seat ?? this.seat,
    course: clearCourse ? null : course ?? this.course,
    note: note ?? this.note,
    rank: rank ?? this.rank,
    modifiedAfterFire: modifiedAfterFire,
    fired: fired ?? this.fired,
    onHold: onHold ?? this.onHold,
    sentMs: sentMs ?? this.sentMs,
    request: request,
    itemId: itemId,
    entryId: entryId,
    unitPrice: unitPrice,
    taxClass: taxClass,
    modifiers: modifiers,
    zhName: zhName,
    replaces: replaces,
    moreOf: moreOf,
    by: by,
    byId: byId,
    voidReason: voidReason,
    allergy: allergy,
    checks: clearChecks ? null : checks ?? this.checks,
    kitchen: kitchen ?? this.kitchen,
    pending: pending ?? this.pending,
  );
}

/// The checks a dish was put on, as the hub keeps them: numbers from 1 to [maxChecks], each once, lowest
/// first; one number alone counts as a list of one. Null for anything else, and for none at all.
List<int>? checkNumbers(Object? said) {
  final numbers = <int>{
    for (final n in said is List ? said : [said])
      if (n is int && n >= 1 && n <= maxChecks) n,
  }.toList()..sort();
  return numbers.isEmpty ? null : numbers;
}

/// An order as the backend replays it. A screen only lays its own unconfirmed operations over it
/// (see local_order.dart) so taps show at once; the backend's replay stays the authority.
class Order {
  const Order({
    required this.orderId,
    required this.status,
    required this.fields,
    required this.lines,
    required this.fired,
    this.payments = const [],
    this.allergies = const [],
    this.discounts = const [],
    this.traded = const [],
    this.openedMs,
    this.due,
    this.seated = const [],
  });

  /// A check the backend has not heard of yet (its create is still on the way).
  const Order.empty(this.orderId)
    : status = 'open',
      fields = const {},
      lines = const [],
      fired = const {},
      payments = const [],
      allergies = const [],
      discounts = const [],
      traded = const [],
      openedMs = null,
      due = null,
      seated = const [];

  factory Order.fromJson(Map<String, dynamic> json) {
    final lines = (json['lines'] as Map<String, dynamic>).entries
        .map((e) => Line.fromJson(e.key, e.value as Map<String, dynamic>))
        .toList();
    return Order(
      orderId: json['order_id'] as String,
      status: json['status'] as String? ?? 'open',
      fields: Map<String, dynamic>.from(json['fields'] as Map),
      lines: lines,
      fired: Map<String, String>.from(json['fired'] as Map? ?? const {}),
      payments: (json['payments'] as Map<String, dynamic>).entries
          .map((e) => Payment.fromJson(e.key, e.value as Map<String, dynamic>))
          .toList(),
      allergies: [
        for (final told in json['allergies'] as List? ?? const [])
          if (told is Map<String, dynamic>) Allergy.fromJson(told),
      ],
      discounts: [
        for (final MapEntry(:key, :value) in (json['discounts'] as Map<String, dynamic>? ?? const {}).entries)
          // points traded for a dish stay behind when it moves (below): they are no discount that goes along
          if (value is Map<String, dynamic> && value['active'] != false && !_trade(value))
            (discountId: key, lineId: value['line_id'] as String?),
      ],
      traded: [
        for (final value in (json['discounts'] as Map<String, dynamic>? ?? const {}).values)
          if (value is Map<String, dynamic> && value['active'] != false && _trade(value))
            if (value['line_id'] case final String lineId) lineId,
      ],
      openedMs: (json['opened_ms'] as num?)?.toInt(),
      due: json['due'] as String?,
      seated: [
        if (json['seated'] case final List names)
          for (final name in names)
            if (name is String && name.trim().isNotEmpty) name.trim(),
      ],
    );
  }

  /// When the check was opened (wall-clock ms), as a list of checks says it; null on a read of one order,
  /// and from a hub older than the search of the checks.
  final int? openedMs;

  /// What is still to pay on a to-go order that took money, as a list of checks says it ("45.01", or "0.00"
  /// once it is paid up): a deposit is not the whole of it. Null on an order nothing was paid on, on a
  /// table's check, on a read of one order (its check says it) and from a hub older than deposits.
  final String? due;

  /// Whose check it is, as a list of checks says it: the names of the parties the host seated on it, from
  /// their reservation or the waitlist, the first to sit first (docs/finding-checks.md). The hub reads them
  /// from the book and the waitlist; none of it is on the check. Nobody for a check no party was seated on
  /// (a walk-in's, a to-go order), on a read of one order (its screen asks who sits there) and from a hub
  /// older than this.
  final List<String> seated;

  final String orderId;
  final String status;
  final Map<String, dynamic> fields;
  final List<Line> lines;
  final Map<String, String> fired;
  final List<Payment> payments;

  /// The allergies told at the table: the whole table's first (its seat is null), then each seat's.
  final List<Allergy> allergies;

  /// The discounts that stand on the order: each one's id and the dish it is on (null: the whole check).
  /// What they take off is the hub's to say (the check); this is for a dish that changes checks, whose
  /// discounts go with it.
  final List<({String discountId, String? lineId})> discounts;

  /// The dishes a guest's points were traded for (docs/points.md, "A free dish for points"): the line each
  /// trade was put on. Such a trade does not go with its dish to another check: the points are the guest's
  /// again, so it is none of [discounts].
  final List<String> traded;

  /// Whether a discount of the order's is points traded for a dish.
  static bool _trade(Map<String, dynamic> discount) => discount['reward'] is String && discount['reward'] != '';

  String get table => fields['table']?.toString() ?? '';

  /// A bar tab that has not sat down: a check opened with a name and no table. It is rung in and sent like
  /// a table's check, and is on no floor map; given a table, it is that table's check from then on.
  bool get isTab => table.isEmpty && fields['tab'] == true && (fields['order_type'] ?? 'dine_in') == 'dine_in';

  /// At a table: with seats to ring a dish in for, and on the floor map.
  bool get hasTable => table.isNotEmpty;

  /// Whether the check is coursed at all: a table's, and no other (the owner, 2026-12-01: "no coursing for
  /// to go orders and tab orders. Only for dinning in"). A to-go order leaves whole and a bar tab is a round
  /// at a time: a dish of theirs goes to no course, nothing on their screen offers one, and a fire sends
  /// everything. A tab that sat down is its table's check, and coursed from then on. It is the hub's rule
  /// (`pos.orders.coursed`), which keeps no course on what such a check is sent; this is the same rule
  /// for a screen, which has to know before the hub answers. Whether the location courses its tables is
  /// another matter (`Coursing.enabled`).
  bool get isCoursed => hasTable && orderType == 'dine_in';

  /// Whether the check has seats at all: the same checks, a table's and no other (the owner, the same
  /// evening: "This also applies to seats (i.e. no seats for to go and bar tab)"). A dish of a bar tab is on
  /// no seat and says none, and nothing on a tab's screen offers one; a to-go order has bags where a table
  /// has seats (bags.dart: a to-go dish's `seat` is its bag). The hub keeps the rule for what a tab is sent
  /// (`pos.orders.seated`). Whether the location's tables have seats is another matter (**Guests and
  /// seats**, `OrderScreen.seats`).
  bool get hasSeats => isCoursed;

  /// Whose table it is, for a list of checks: the name the check itself carries (a bar tab that sat down
  /// keeps the name it was opened with), then the parties the host seated on it ([seated]), each name once
  /// whatever its capitals. Nobody for a walk-in's check.
  List<String> get tableNames {
    final names = <String>[];
    for (final name in [customerName.trim(), ...seated]) {
      if (name.isNotEmpty && !names.any((had) => had.toLowerCase() == name.toLowerCase())) names.add(name);
    }
    return names;
  }

  /// "Linda's tab", or "A tab" when nobody named it.
  String get tabLabel => customerName.trim().isEmpty ? 'A tab' : "${customerName.trim()}'s tab";

  /// The kind of order it is as the hub's check reads it: dine-in where it names none.
  String get orderType => switch (fields['order_type']) {
    final String kind when kind.isNotEmpty => kind,
    _ => 'dine_in',
  };

  // Counter mode and takeout (architecture section 12): numbered by the hub, named by the operator.
  bool get isTakeout => table.isEmpty && !isTab;
  int? get orderNo => fields['order_no'] as int?;
  String get customerName => fields['customer_name']?.toString() ?? '';
  String get phone => fields['phone']?.toString() ?? '';

  /// The customer's email address, where they gave one (docs/order-details.md).
  String get email => fields['email']?.toString() ?? '';
  String get channel => fields['channel']?.toString() ?? '';
  String get stage => fields['stage']?.toString() ?? 'new';
  int? get promisedAt => fields['promised_at'] as int?;
  int get quotedMinutes => (fields['quoted_minutes'] as num? ?? 0).toInt();

  /// The customer named the time ("for 18:30"), so it is theirs: a big order starts sooner, never later.
  bool get forLater => fields['for_later'] == true;

  /// What goes in the bag besides the food, as the to-go question was answered: nothing in the list when
  /// the customer wants nothing, null while nobody was asked.
  List<BagItem>? get bag => bagAnswer(fields);

  /// How many dishes are on the order: what a kitchen counts when it says an order is big.
  int get dishes => activeLines.fold(0, (n, l) => n + l.qty);
  bool get hasPaid => payments.isNotEmpty;

  /// What the hub keeps on an order it took from the restaurant's website (docs/online-orders.md); null for
  /// an order rung in on a screen, whatever its channel says.
  OnlineOrder? get online => OnlineOrder.of(fields);

  /// What the customer wrote for the whole order, on one line: an online order's instructions. It heads
  /// every station's ticket, on paper and on a kitchen screen.
  String get note => oneLine(fields['note']);

  /// How a to-go order leaves, where to, and the note that goes with it; on a catering order what its
  /// event needs: the guests too.
  EventDetails get event => EventDetails.of(fields);
  bool get isCatering => isTakeout && channel == 'catering';

  /// Brought to the customer by the restaurant's own driver (docs/delivery.md). A table's check never is.
  bool get isDelivery => isTakeout && fields['handover'] == 'delivery';

  /// What the delivery costs the customer, as it was picked (docs/delivery.md, "The delivery fee"): the
  /// band and what it cost then. Null while nobody said. The check charges it only while [isDelivery].
  OrderFee? get deliveryFee => OrderFee.of(fields['delivery_fee']);

  /// A delivery that left with a driver and is on its way: who has it ([driver], by name, and
  /// [driverId]) and when it left ([outAt], ms). Deliveries handed over in one go left at the same moment.
  bool get isOut => isDelivery && stage == 'out';
  String get driver => fields['driver']?.toString() ?? '';
  String get driverId => fields['driver_id']?.toString() ?? '';
  int? get outAt => (fields['out_at'] as num?)?.toInt();

  /// What Shipday last said of this delivery, where the hub wrote it on the check (docs/shipday.md), and
  /// what a screen says of it beside the check: null where that adds nothing to what the check says.
  ShipdaySaid? get shipdaySaid => ShipdaySaid.of(fields['shipday']);
  String? get shipdaySays => isDelivery ? shipdaySaysBeside(shipdaySaid, open: isOpen, stage: stage) : null;
  bool get isOpen => status == 'open';
  bool get isFired => fired.isNotEmpty;
  List<Line> get activeLines => lines.where((l) => l.isActive).toList();

  /// What the check panel lists: active lines and voids, not lines removed before they were fired.
  List<Line> get shownLines => lines.where((l) => !l.isRemoved).toList();

  /// Courses with a line not sent yet.
  Set<String> get heldCourses => {
    for (final l in activeLines)
      if (!l.fired) l.course ?? '',
  };

  /// The line that stands for [lineId] now: itself while it is active, else the line that replaced it (an
  /// edit voids a line and adds the changed dish as a new one), followed through further edits. A comp on
  /// a line is shown and estimated on this one, as the hub does.
  String currentLine(String lineId) {
    final replacedBy = <String, String>{};
    for (final line in lines) {
      final old = line.replaces;
      if (old != null && (!replacedBy.containsKey(old) || line.isActive)) replacedBy[old] = line.lineId;
    }
    final seen = <String>{};
    while (replacedBy.containsKey(lineId) && seen.add(lineId)) {
      if (lines.any((l) => l.lineId == lineId && l.isActive)) break;
      lineId = replacedBy[lineId]!;
    }
    return lineId;
  }
}

/// Money taken on an order: cash at the counter, or settled elsewhere (a phone order paid through another
/// system). `pending` until the hub has it.
class Payment {
  const Payment({
    required this.paymentId,
    required this.method,
    required this.amount,
    this.tendered,
    this.note = '',
    this.by = '',
    this.check,
    this.pending = false,
  });

  factory Payment.fromJson(String paymentId, Map<String, dynamic> json) => Payment(
    paymentId: paymentId,
    method: json['method'] as String? ?? 'cash',
    amount: json['amount']?.toString() ?? '0',
    tendered: json['tendered']?.toString(),
    note: json['note'] as String? ?? '',
    by: json['by'] as String? ?? '',
    check: json['check'] is int ? json['check'] as int : null,
  );

  final String paymentId;
  final String method; // cash | elsewhere | card
  final String amount;
  final String? tendered;
  final String note;
  final String by;

  /// The one of a split table's checks it was for (docs/split.md, "Paying"); null where it was the table's.
  final int? check;
  final bool pending;
}

class AppendResult {
  const AppendResult({
    required this.accepted,
    this.refused = const {},
    this.elsewhere = const {},
    this.reopened = const {},
    this.staysClosed = const {},
  });

  /// What the hub answers to a batch of operations (`POST /orders/{id}/ops`).
  factory AppendResult.fromJson(Map<String, dynamic> json) {
    final refused = [for (final r in json['refused'] as List? ?? const []) r as Map<String, dynamic>];
    Map<String, String> wordsOf(Object? checks) => {
      if (checks case final List<Object?> checks)
        for (final check in checks)
          if (check case {'order_id': final String id, 'message': final String words} when words.trim().isNotEmpty)
            id: words.trim(),
    };
    return AppendResult(
      accepted: List<String>.from(json['accepted'] as List),
      refused: {
        for (final r in refused)
          r['op_id'] as String: [
            for (final p in r['problems'] as List? ?? const []) (p as Map<String, dynamic>)['message'] as String? ?? '',
          ].join('; '),
      },
      elsewhere: {
        for (final r in refused)
          if (r['error'] == Refusal.tableTaken)
            if (r['order_id'] case final String theirs when theirs.isNotEmpty) r['op_id'] as String: theirs,
      },
      reopened: wordsOf(json['reopened']),
      staysClosed: wordsOf(json['stays_closed']),
    );
  }

  final List<String> accepted;
  final Map<String, String> refused; // op id -> why

  /// Of the refused ones, each check opened at a table that has one already (`table_taken`), with the id
  /// of the check the table has: the hub's word for which check to open in its place
  /// (docs/one-tap-one-check.md).
  final Map<String, String> elsewhere; // op id -> the order the table already has

  /// The checks that were closed when these operations reached the hub, and that it opened again for what
  /// they put on them, each with the hub's words for it (docs/voids.md, "A closed check that takes a dish").
  final Map<String, String> reopened; // order id -> what it says

  /// The checks that were closed on an earlier day and stay closed, with what these operations put on them:
  /// the hub's words for each, in the same place.
  final Map<String, String> staysClosed; // order id -> what it says
}
