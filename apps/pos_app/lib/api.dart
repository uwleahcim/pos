import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform, SocketException;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'address_list.dart';
import 'address_parts.dart';
import 'allergies.dart';
import 'bag.dart';
import 'cache.dart';
import 'calls.dart';
import 'check_history.dart';
import 'contests.dart';
import 'coursing.dart';
import 'customers.dart';
import 'day_report.dart';
import 'delivery_fee.dart';
import 'drive_lookups.dart';
import 'dishes_report.dart';
import 'desk_phone.dart';
import 'dish_names.dart';
import 'faces.dart';
import 'floor.dart';
import 'food_cost_aim.dart';
import 'guest_display.dart';
import 'guests_report.dart';
import 'hub_keys.dart';
import 'kitchen_notes.dart';
import 'kitchen_screen.dart';
import 'kitchen_times.dart';
import 'kitchen_word.dart';
import 'live.dart';
import 'local_network.dart';
import 'menu.dart';
import 'online_orders.dart';
import 'orders_ahead.dart';
import 'paid_checks.dart';
import 'prep_list.dart';
import 'print_log.dart';
import 'phone.dart';
import 'points.dart';
import 'powers.dart';
import 'pricing.dart';
import 'printers.dart';
import 'roster.dart';
import 'runs.dart';
import 'sales_report.dart';
import 'seated.dart';
import 'settings.dart';
import 'shift_notes.dart';
import 'shipday.dart';
import 'staff_list.dart';
import 'suggestions_report.dart';
import 'takeout.dart';
import 'text_files.dart';
import 'texts.dart';
import 'timeclock.dart';
import 'today.dart';
import 'voids.dart';
import 'reservations.dart';
import 'waitlist.dart';
import 'waste.dart';

/// Worker: the `/menu/items` answer split into one JSON text per dish, under the name [PosApi.item] reads
/// it back by, with the menu revision the answer carries. Decoding ten megabytes and encoding each dish
/// again takes long enough to be felt, so it runs off the UI thread (`compute`).
(int, Map<String, String>) splitItems((String, String) bodyAndLocale) {
  final (body, locale) = bodyAndLocale;
  final json = jsonDecode(body) as Map<String, dynamic>;
  final items = (json['items'] as List).cast<Map<String, dynamic>>();
  return (
    json['revision'] as int? ?? 0,
    {for (final d in items) PosApi._itemName(d['item'] as String, d['entry_id'] as String?, locale): jsonEncode(d)},
  );
}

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
    this.zhName,
    this.replaces,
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
    zhName: chineseLineName(json['priced']),
    replaces: json['replaces'] as String?,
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

  /// What the dish is called in Chinese, for a person who reads its names that way (docs/dish-names.md);
  /// null where the menu names it in English only. [item] stays what the line is recorded as.
  final String? zhName;

  /// The line this one took the place of: an edit (other choices, a kitchen note) voids a line and adds the
  /// changed dish as a new one. A comp on the old line is on this one, here and on the hub.
  final String? replaces;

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
    zhName: zhName,
    replaces: replaces,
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
    final lines = (json['lines'] as Map<String, dynamic>? ?? const {}).entries
        .map((e) => Line.fromJson(e.key, e.value as Map<String, dynamic>))
        .toList();
    return Order(
      orderId: json['order_id'] as String,
      status: json['status'] as String? ?? 'open',
      fields: Map<String, dynamic>.from(json['fields'] as Map? ?? const {}),
      lines: lines,
      fired: Map<String, String>.from(json['fired'] as Map? ?? const {}),
      payments: (json['payments'] as Map<String, dynamic>? ?? const {}).entries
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
    this.pending = false,
  });

  factory Payment.fromJson(String paymentId, Map<String, dynamic> json) => Payment(
    paymentId: paymentId,
    method: json['method'] as String? ?? 'cash',
    amount: json['amount']?.toString() ?? '0',
    tendered: json['tendered']?.toString(),
    note: json['note'] as String? ?? '',
    by: json['by'] as String? ?? '',
  );

  final String paymentId;
  final String method; // cash | elsewhere | card
  final String amount;
  final String? tendered;
  final String note;
  final String by;
  final bool pending;
}

class AppendResult {
  const AppendResult({required this.accepted, this.refused = const {}});
  final List<String> accepted;
  final Map<String, String> refused; // op id -> why
}

/// How a screen stands with its backends: green on the usual one, amber on a backup, red when nothing
/// answers. Red splits in two: capturing only (ADR 6: a menu is saved here, so orders can still be taken and
/// queued) and lost (no menu saved: nothing can be done until a backend answers).
enum ConnectionLevel { usual, backup, capturing, lost }

/// What the status icon shows: which address answers, whether it is the usual one, or none, and since when.
class Connection {
  const Connection({this.endpoint, this.error, this.capturing = false, this.since});
  final String? endpoint;
  final String? error;

  /// No backend answers, but the menu saved on this device still lets it take orders (ADR 6).
  final bool capturing;

  /// When this state began.
  final DateTime? since;

  bool get isOnline => endpoint != null;

  /// Which backend answers: `usual` is the first on the list, anything else is a backup.
  ConnectionLevel levelWith(List<String> endpoints) {
    if (endpoint == null) return capturing ? ConnectionLevel.capturing : ConnectionLevel.lost;
    return endpoint == endpoints.firstOrNull ? ConnectionLevel.usual : ConnectionLevel.backup;
  }

  Connection _since(DateTime? at) => Connection(endpoint: endpoint, error: error, capturing: capturing, since: at);
}

class ApiException implements Exception {
  ApiException(this.message, {this.status, this.detail, this.said, this.unsure = false});
  final String message;
  final int? status;

  /// A call that is sent once (a print, a text) reached a backend and no answer came back: it may have been
  /// done all the same, so the screen must not say that nothing happened ([tookTooLong]).
  final bool unsure;

  /// The backend's `detail` object, when it sent one: the menu editor lists its `errors`.
  final Map<String, dynamic>? detail;

  /// The `detail` of the answer whatever its shape (an object, the list of what the API could not read, a
  /// line of text), or null when the answer had none: then it was not written by the backend's API (a
  /// proxy's page, another server at the address), whatever its status.
  final Object? said;
  @override
  String toString() => status == null ? message : '$message ($status)';
}

/// What a screen says of a call that is sent once and got no answer ([ApiException.unsure]): [may] is what
/// may have happened all the same ("The bill may still have printed"), [again] what not to do blindly
/// ("printing"). Null for any other failure, which has words of its own.
String? tookTooLong(ApiException err, {required String may, required String again}) =>
    err.unsure ? 'The hub took too long to answer. $may: look before $again again.' : null;

/// What a PIN pad says when the hub locked it (423 `locked`): for how long, as the hub says it (`seconds`).
/// A device's own lock is a minute; the lock on everything from one address, or on every pad at once,
/// doubles each time, up to a quarter of an hour (docs/staff.md, "Wrong PINs").
String tooManyTries(ApiException err) {
  final seconds = err.detail?['seconds'];
  final minutes = seconds is num ? (seconds / 60).ceil() : 1;
  return minutes <= 1 ? 'Too many tries. Wait a minute.' : 'Too many tries. Wait $minutes minutes.';
}

/// What the hub said of a PIN from the guide, typed on a hub that takes none of those (401 `demo_pin`,
/// docs/staff.md, "The demo PINs"): its own words on what to do. Null for any other answer, and for a hub
/// that gave no words.
String? guidePinWords(ApiException err) {
  final words = err.detail?['message'];
  return err.status == 401 && err.detail?['error'] == 'demo_pin' && words is String && words.isNotEmpty ? words : null;
}

/// Sends who is at the screen with every call (docs/security.md, "Who is acting"): the token the hub gave
/// at sign-in, on each request that carries no token of its own (the back office's calls carry the
/// manager's session). When the hub answers such a call that the sign-in holds no more (401 with
/// `x-pos-signed-out`), [_refused] is told which token the call went out with, before the caller reads the
/// answer: null when it went out with none, as from a screen that signed in while the hub was older than
/// the token and stayed signed in through the hub's update.
class _SignedIn extends http.BaseClient {
  _SignedIn(this._inner, this._token, this._refused);

  final http.Client _inner;
  final String? Function() _token;
  final void Function(String? token) _refused;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    // Nothing goes out in the clear to an address that is not on the restaurant's own network: not the call,
    // and not who is signed in (local_network.dart).
    if (!plainHttpAllowed(request.url)) throw NotLocalException(request.url);
    // And it goes to the address it was sent to, no further. An answer that says "go there instead" is not
    // the hub's (it sends nobody anywhere): a guest network's sign-in page or a proxy stands at the address,
    // and followed, the call would leave for an address nobody typed and nothing above looked at.
    request.followRedirects = false;
    final token = _token();
    // A call that brought a token of its own is not about who is at the screen, whatever the hub says of it.
    final explicitAuth = request.headers.keys.any((name) => name.toLowerCase() == 'authorization');
    if (!explicitAuth && token != null) request.headers['authorization'] = 'Bearer $token';
    final response = await _inner.send(request);
    final signedOut = response.statusCode == 401 && response.headers.containsKey('x-pos-signed-out');
    if (!explicitAuth && signedOut) _refused(token);
    return response;
  }

  @override
  void close() => _inner.close();
}

/// The backend's three order log calls plus the list, with failover between addresses.
///
/// Every call tries the address the terminal is on, then the others in the configured order. A call that
/// reaches a backend but is refused (4xx) is not retried elsewhere: the answer would be the same. With a
/// [ReadCache], the reads a screen needs to take an order (menu, dishes, floor, tax rates) are saved as they
/// come and served from disk when nothing answers at all (ADR 6).
///
/// Which address the terminal is on ([connection]) changes for a reason, not with every answer:
///
/// - It leaves a backend when a call to it fails and that backend has answered nothing since the call was
///   sent. One read it is slow with, while it answers the others, moves nothing (and with a single hub is
///   not shown as an outage); an answer that comes late from a backend already left does not pull it back.
/// - On a backup, the addresses ahead of it in the list are asked for their health aside from the calls,
///   every [probeEvery] at most, and the terminal goes back to one that answered [failbackAfter] times in
///   a row and takes orders (not a hub that came back as the standby).
/// - What puts paper out, sends a text or dispatches a driver is sent once: when a backend takes such a
///   call and does not answer in time, no other backend is asked, since the first may well have done it.
///
/// The reads a screen repeats (the open orders, the floor, the open check, the menu) say which answer they
/// already have, and a backend with nothing new says so in a few bytes: the call then returns the very same
/// object as last time, so a screen can tell with [identical] that there is nothing to redraw.
class PosApi {
  /// [clock] is the time the asking of the backends ahead is paced by ([probeEvery]); a test moves it.
  /// [random] spreads the change feed's waits ([LiveFeed]); a test fixes it.
  PosApi(
    this.settings, {
    http.Client? client,
    this.timeout = const Duration(seconds: 2),
    this.cache,
    DateTime Function()? clock,
    this.random,
  }) : _plain = client ?? http.Client(),
       _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  /// What spreads the change feed's waits; the device's own luck when not given.
  final Random? random;

  final Settings settings;
  final http.Client _plain;

  /// Every call goes out through this: the client the app was given, with who is at the screen added.
  late final http.Client _client = _SignedIn(_plain, () => signedInToken, (token) => onSignedOut?.call(token));

  /// The token the hub gave when the person at this screen signed in (PIN, tag, face, the time clock), sent
  /// with every call that has no token of its own: the hub takes who is acting from it, not from the id a
  /// call carries. Null while nobody is signed in, and on a hub older than the token. [Session] keeps it.
  String? signedInToken;

  /// The hub turned a call away because the sign-in sent with it holds no more: the token ran out, the hub
  /// restarted with another key, the person was taken off the staff, or the call went out with no token at
  /// all (null: the screen signed in before the hub was updated). Told which token it was, since by then
  /// somebody else may have signed in. [Session] locks the screen on it.
  void Function(String? token)? onSignedOut;
  final Duration timeout;
  final ReadCache? cache;
  final ValueNotifier<Connection> connection = ValueNotifier(const Connection());

  /// The hub's change feed: what tells the screens that an order, the menu or a setting changed, so they
  /// need not ask every two seconds. Not live until `start`ed (the app does, a test need not), and a screen
  /// under a feed that is not live polls as it always did.
  LiveFeed get live => _live ??= LiveFeed(this, random: random);
  LiveFeed? _live;

  Future<Map<String, dynamic>> health() => _get('/health');

  /// Opens the change feed of the backend at [base] (`GET /live`, server-sent events) and hands back the
  /// answer with its body still arriving; [LiveFeed] reads it. Not a call with failover: the feed follows
  /// the backend the other calls found. Asked for uncompressed, since a compressed stream holds a line back
  /// until the next ones fill its block.
  Future<http.StreamedResponse> openLive(String base) {
    final request = http.Request('GET', Uri.parse('$base/live').replace(queryParameters: {'device': settings.device}))
      ..headers['accept'] = 'text/event-stream'
      ..headers['accept-encoding'] = 'identity'
      ..headers['cache-control'] = 'no-store';
    final sent = _client.send(request);
    return sent.timeout(
      timeout,
      onTimeout: () {
        // Whatever still answers later is closed, not left open with nobody reading it.
        unawaited(
          sent.then((late) => late.stream.listen(null, onError: (Object _) {}).cancel(), onError: (Object _) {}),
        );
        throw TimeoutException('no answer from $base');
      },
    );
  }

  /// The orders for a list, newest activity first: those at [status], or all of them. With [within], only
  /// the ones that changed that recently and the ones still open, so a list of every order is a day long,
  /// not the restaurant's whole history. Each line comes without its choices and price (`brief`): a list
  /// shows neither, and they are nine tenths of the answer; [order] reads one order whole.
  ///
  /// With [day], the checks opened during that day's service instead (four in the morning to four the
  /// next, the location's time), open or not: what a manager looks through for an older check. [within]
  /// still goes along, though the day says it all: a hub from before days would otherwise answer with
  /// every order it ever took. Such a hub's orders carry no [Order.openedMs], which is how a screen tells.
  Future<List<Order>> listOrders({String? status, Duration? within, DateTime? day}) => _repeated(
    '/orders',
    query: {
      'status': ?status,
      if (day != null) 'day': isoDay(day),
      if (within != null) 'hours': (within.inMinutes / 60).toString(),
      'brief': 'true',
    },
    (json) => (json['orders'] as List).map((o) => Order.fromJson(o as Map<String, dynamic>)).toList(),
  );

  Future<Order> order(String orderId) => _repeated('/orders/$orderId', Order.fromJson);

  /// The orders ahead (docs/catering.md): every to-go order a customer named a time for that has not been
  /// handed over, by the day it is for, with the money on each. Null from a hub older than the list.
  Future<OrdersAhead?> ordersAhead() async {
    try {
      return await _repeated('/orders/ahead', OrdersAhead.fromJson);
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// The screen of these stations, by their codes (docs/kitchen-screens.md): the tickets they still have to
  /// make and the last ones they finished. With [pass], the pass instead: the dishes of these stations (of
  /// every station when none is named) whole on one ticket, with what each station has made. Null from a hub
  /// older than the screens, or than the pass.
  Future<KitchenBoard?> kitchenScreen(List<String> stations, {bool pass = false}) async {
    try {
      return await _repeated(
        pass ? '/kitchen/pass' : '/kitchen/screen',
        KitchenBoard.fromJson,
        query: stations.isEmpty ? null : {'stations': stations.join(',')},
      );
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// What every guest display of the location shows besides the order (docs/guest-display.md): the tips
  /// it suggests. Null from a hub older than that.
  Future<GuestDisplayRules?> guestDisplayRules() async {
    try {
      return GuestDisplayRules.fromJson(await _get('/settings/guest_display'));
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// The guest displays the hub knows of, by name: the ones it heard from since it started and the ones
  /// with tip rules of their own. Empty from a hub older than that.
  Future<List<GuestDisplaySeen>> guestDisplays() async {
    try {
      final json = await _get('/guest-display/displays');
      return [
        for (final row in json['displays'] as List? ?? const [])
          if (row is Map && '${row['device'] ?? ''}'.isNotEmpty)
            (device: '${row['device']}', of: '${row['of'] ?? ''}', own: row['own'] == true),
      ];
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return const [];
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) sets them: the location's, and each display's own.
  Future<GuestDisplayRules> saveGuestDisplayRules(String token, GuestDisplayRules rules) async =>
      GuestDisplayRules.fromJson(
        await _withFailover(
          (base) => _client.put(
            Uri.parse('$base/settings/guest_display'),
            headers: {'content-type': 'application/json', ..._bearer(token)},
            body: jsonEncode(rules.toJson()),
          ),
        ),
      );

  /// After how many minutes in the kitchen a ticket on a station's screen turns amber and red. Null from a
  /// hub older than the screens.
  Future<KitchenMinutes?> kitchenMinutes() async {
    try {
      return KitchenMinutes.fromJson(await _get('/settings/kitchen_screens'));
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) sets those minutes for every station's screen.
  Future<KitchenMinutes> saveKitchenMinutes(String token, KitchenMinutes minutes) async => KitchenMinutes.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/kitchen_screens'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(minutes.toJson()),
      ),
    ),
  );

  /// The prep list of [day] (a day of service, `2026-11-21`; docs/catering.md): what its orders ahead need
  /// made, added up for each station. Null from a hub older than the list.
  Future<PrepList?> prepList(String day) async {
    try {
      return await _repeated('/orders/ahead/prep', PrepList.fromJson, query: {'day': day});
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// The runs of [day] (`2026-11-16`), of the day of service that is running without one
  /// (docs/delivery.md): every driver who took a delivery out, their runs and what became of each bag. No
  /// money is in it. Null from a hub older than the runs.
  Future<RunsReport?> runs({String? day}) async {
    try {
      return await _repeated('/deliveries/runs', RunsReport.fromJson, query: day == null ? null : {'day': day});
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// Prints the prep list of [day] at [printer] (the one this screen keeps for its bills, by id) or, without
  /// one, where the location's bills print. Returns the name of the printer it was sent to. 409 with a
  /// `message` when the day has no dish or the location has no printer.
  Future<String> printPrep(String day, {String? printer}) async => _printedAt(
    await _post(
      '/orders/ahead/prep/print',
      {'day': day, 'printer': ?printer},
      timeout: const Duration(seconds: 6),
      once: true,
    ),
  );

  /// Prints the pack sheet of [orderId] as the order stands at this moment (docs/catering.md), where pack
  /// sheets print: the takeout station's printer, else where the location's bills print. Returns the name
  /// of the printer it was sent to. 409 with a `message` when the order has no dish or the location has no
  /// printer.
  Future<String> printPackSheet(String orderId) async => _printedAt(
    await _post(
      '/orders/$orderId/pack-sheet',
      const <String, dynamic>{},
      timeout: const Duration(seconds: 6),
      once: true,
    ),
  );

  /// The most bags one asking prints labels for: the hub's own most (`BAGS_MOST`).
  static const bagsMost = 24;

  /// Prints a label for each of the [bags] the to-go order [orderId] went into (docs/bag-labels.md), in one
  /// job, where pack sheets print: the takeout station's printer, else where the location's bills print.
  /// Returns the name of the printer it was sent to. 409 with a `message` when the order is a table's, has
  /// no dish or the location has no printer. The hub keeps nothing of it: asked again, it prints what it is
  /// asked for.
  Future<String> printBagLabels(String orderId, int bags) async => _printedAt(
    await _post('/orders/$orderId/bag-labels', {'bags': bags}, timeout: const Duration(seconds: 6), once: true),
  );

  /// The order this number opened last today, as the hub finds it (the digits match, the location's day,
  /// a voided order does not count), or null when the number opened none today.
  Future<Order?> lastOrder({required String phone}) async {
    final json = await _get('/orders/last', query: {'phone': phone});
    final order = json['order'];
    return order == null ? null : Order.fromJson(order as Map<String, dynamic>);
  }

  /// What the hub knows of the customer at this number: the name on their orders, how many they placed,
  /// the note kept about them and their latest orders. Null when nothing answers, from a hub older than
  /// customers, and for a number too short to be a customer's: a screen then works as it did before.
  ///
  /// Two parts of one screen that ask about the same number at the same moment share one asking and its
  /// answer (the strip over a to-go order's check and the order's details both show the customer).
  Future<CustomerCard?> customer(String? phone) {
    final digits = phoneDigits(phone);
    if (digits.length < customerDigits) return Future.value();
    return _customersAsked[digits] ??= _askCustomer(digits).whenComplete(() {
      _customersAsked.remove(digits);
    });
  }

  final _customersAsked = <String, Future<CustomerCard?>>{};

  Future<CustomerCard?> _askCustomer(String digits) async {
    try {
      final json = await _get('/customers/lookup', query: {'phone': digits});
      return json['known'] is bool ? CustomerCard.fromJson(json) : null;
    } on ApiException {
      return null;
    }
  }

  /// The tags a manager put on this number in the guest list, and nothing else about it: what the banner
  /// of a call that still rings shows (docs/guest-list.md, "Where the tags show"). None when nothing
  /// answers, from a hub older than this, and for a number too short to be a customer's: the banner is
  /// then the number alone, as it was.
  Future<List<String>> customerTags(String? phone) async {
    final digits = phoneDigits(phone);
    if (digits.length < customerDigits) return const [];
    try {
      final json = await _get('/customers/tags', query: {'phone': digits});
      return [
        if (json['tags'] case final List tags)
          for (final tag in tags)
            if (tag is String && tag.trim().isNotEmpty) tag,
      ];
    } on ApiException {
      return const [];
    }
  }

  /// The tags of the guests who were seated on this check, and nothing else about them: what the check of
  /// a table shows whoever serves it (docs/guest-list.md, "At the table"). The hub finds them through the
  /// reservation or the waitlist party the host sat down on the check; nothing of the guest is put on the
  /// check. None for a check nobody was seated on and from a hub older than this; null when nothing
  /// answers, so a screen keeps the ones it has.
  Future<List<String>?> tableTags(String orderId) async {
    try {
      final json = await _get('/orders/$orderId/tags');
      return [
        if (json['tags'] case final List tags)
          for (final tag in tags)
            if (tag is String && tag.trim().isNotEmpty) tag,
      ];
    } on ApiException catch (err) {
      final status = err.status;
      return status == null || status >= 500 ? null : const [];
    }
  }

  /// Who was seated on this check, for whoever serves the table: each party the host sat down on it from
  /// its reservation or the waitlist, with its name, its note and the tags its number carries
  /// (docs/guest-list.md, "At the table"). From a hub that says the tags and not yet who, the tags alone.
  /// Nobody from a hub older than both and for a check nobody was seated on; null when nothing answers, so
  /// a screen keeps what it has.
  Future<TableGuests?> tableGuests(String orderId) async {
    try {
      return TableGuests.fromJson(await _get('/orders/$orderId/seated'));
    } on ApiException catch (err) {
      final status = err.status;
      if (status == null || status >= 500) return null;
    }
    final tags = await tableTags(orderId);
    return tags == null ? null : TableGuests(tags: tags);
  }

  /// Says which guest of this check pays it ([pays] false takes the word back): the check's money counts
  /// for that guest in the guest list, and for no other (docs/guest-list.md, "Who pays"). [party] is the
  /// [SeatedParty.key] the hub gave. It says who the money counts for and takes none: nothing is written on
  /// the check, and no bill, ticket or sale changes. Hands back the check's guests as they stand now.
  Future<TableGuests> sayPayer(String staffId, String orderId, String party, {required bool pays}) async =>
      TableGuests.fromJson(await _post('/orders/$orderId/payer', {'staff_id': staffId, 'party': party, 'pays': pays}));

  /// Keeps the one line about the customer at this number (an empty one takes it off), with who wrote it.
  /// Hands back the note as the hub keeps it: on one line, cut to its length.
  Future<String> saveCustomerNote(String phone, String note, {String? by}) async {
    final json = await _put('/customers/${phoneDigits(phone)}', {'note': note, 'by': ?by});
    return json['note'] as String? ?? '';
  }

  /// "Same again": a past order's dishes as the menu sells them today, and the ones it no longer sells
  /// that way, each with why. Nothing is added by asking.
  Future<Again> again(String orderId) async => Again.fromJson(await _get('/orders/$orderId/again'));

  /// The floor plan with every table's open checks; the last one read when nothing answers.
  Future<FloorPlan> floor() => _repeated('/floor', FloorPlan.fromJson, remember: 'floor');

  /// The staff by name and role: who a table can be given to and who may give one. The last answer read
  /// when nothing answers, so a host can still seat a party for a server (ADR 6).
  Future<Roster> staff() => _repeated('/staff', Roster.fromJson, remember: 'staff');

  /// A host's word on tonight's turn for a table (docs/table-servers.md): [serverId] is in it ([on]) or out
  /// of it, says [staffId]. Answers with the turn as it stands: the staff ids of the people in it, whose
  /// turn it is first. The hub keeps the turn, so with no backend answering nothing is changed.
  Future<List<String>> sayTurn(String staffId, String serverId, {required bool on}) async {
    final json = await _post('/floor/turn', {'staff_id': staffId, 'server_id': serverId, 'on': on});
    return [for (final id in json['turn'] as List? ?? const []) '$id'];
  }

  /// The location's table timers: whether the floor map draws a countdown ring on each table, and the
  /// minutes each stage is given.
  Future<TableTimers> tableTimers() async => TableTimers.fromJson(await _get('/settings/table_timers'));

  /// A manager (token from [adminSession]) sets the table timers for every floor map.
  Future<TableTimers> saveTableTimers(String token, TableTimers timers) async => TableTimers.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/table_timers'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(timers.toJson()),
      ),
    ),
  );

  /// The floor plan as the floor editor reads it: the rooms and tables, whether a manager drew it, and the
  /// tables in use just now.
  Future<FloorPlanEdit> floorPlan() async => FloorPlanEdit.fromJson(await _get('/settings/floor_plan'));

  /// A manager (token from [adminSession]) saves the floor as the floor editor drew it ([FloorEditor.toJson]).
  /// Every floor map redraws at once. Refused with the reason for a plan that cannot be (422), and while a
  /// table that is in use would go (409).
  Future<FloorPlanEdit> saveFloorPlan(String token, Map<String, dynamic> plan) async => FloorPlanEdit.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/floor_plan'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(plan),
      ),
    ),
  );

  /// A manager puts the floor back to the plan the hub came with.
  Future<FloorPlanEdit> resetFloorPlan(String token) async => FloorPlanEdit.fromJson(
    await _withFailover((base) => _client.delete(Uri.parse('$base/settings/floor_plan'), headers: _bearer(token))),
  );

  /// The time now, in wall-clock ms, by the hub's clock as near as its answers tell it: what the countdowns
  /// on the floor map are measured with, so two screens whose own clocks disagree draw the same ring. Every
  /// answer says when the backend sent it, to the second; a device within two seconds of that is taken to be
  /// right, and one further off is corrected by the difference.
  int nowMs() => DateTime.now().millisecondsSinceEpoch + _hubAheadMs;
  int _hubAheadMs = 0;

  void _hearClock(String? date) {
    final hub = httpDateMs(date);
    if (hub == null) return;
    // The header drops the fraction of the second: half a second on average.
    final ahead = hub + 500 - DateTime.now().millisecondsSinceEpoch;
    if (ahead.abs() < 2000) {
      _hubAheadMs = 0;
    } else if ((ahead - _hubAheadMs).abs() > 1500) {
      _hubAheadMs = ahead; // not moved by the second the header rounds to, so a countdown does not jitter
    }
  }

  /// 86 a size or option (`sold_out`), or bring it back (`available`). With [left], a size that is on sale
  /// gets that number left instead: every one sold takes it down, one taken off a check gives it back, the
  /// hub marks it sold out at zero and the number clears overnight. Without it a number already there is
  /// taken off.
  Future<void> set86(String targetId, {required bool soldOut, int? left, String? by}) => _post('/menu/86', {
    'target_id': targetId,
    'status': soldOut ? 'sold_out' : 'available',
    'remaining': ?(soldOut ? null : left),
    'by': ?by,
  });

  /// The 86 board: what is sold out, then every dish with a number left, the fewest first.
  Future<List<BoardRow>> board() async => [
    for (final row in (await _get('/menu/86'))['items'] as List? ?? const [])
      BoardRow.fromJson(row as Map<String, dynamic>),
  ];

  /// What the table owes. The tax rates on every new answer are kept for [savedTaxesFor].
  Future<Check> check(String orderId) => _repeated('/orders/$orderId/check', Check.fromJson, fresh: _saveTaxes);

  /// Keeps the rates a check came with, for a check opened while no backend answers: as the last ones read,
  /// and under the kind of order the check is of (`order_type`), because the hub's table is the one for
  /// that kind (food to take out can be taxed otherwise than food at a table).
  Future<void> _saveTaxes(Map<String, dynamic> json) async {
    final saved = cache;
    if (saved == null) return;
    final rates = {
      'tax_lines': [
        for (final t in json['tax_lines'] as List? ?? const []) {...t as Map<String, dynamic>, 'amount': '0.00'},
      ],
      'tax_rate_pct': json['tax_rate_pct'] ?? '',
      // which rates fall on which class of dish
      'tax_table': ?json['tax_table'],
    };
    final kind = json['order_type'];
    final before = saved.peek('taxes')?['by_type'];
    final kinds = {
      ...?(before is Map ? before.cast<String, dynamic>() : null),
      if (kind is String && kind != '') kind: rates,
    };
    await saved.put('taxes', {...rates, if (kinds.isNotEmpty) 'by_type': kinds});
  }

  /// Whether a table's dishes are rung in on seats (`GET /settings/seats`, docs/location-settings.md); the
  /// last answer read when nothing answers, so a check taken with no hub looks the way the location set
  /// it (ADR 6). A hub older than the setting has seats, as every table had before a location could say.
  Future<bool> seats() async => await seatsSetting() ?? true;

  /// The same as the hub keeps it, for the screen that sets it: null from a hub older than the setting.
  Future<bool?> seatsSetting() async {
    try {
      return await _repeated('/settings/seats', (json) => json['enabled'] as bool? ?? true, remember: 'seats');
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) turns the seats of a table's order on or off for every terminal.
  Future<bool> saveSeats(String token, {required bool enabled}) async {
    final kept = await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/seats'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'enabled': enabled}),
      ),
    );
    return kept['enabled'] as bool? ?? enabled;
  }

  /// Whether a PIN is sent the moment its last digit is typed, with nothing more to press (auto-confirm,
  /// docs/location-settings.md), as this app last read it ([readPinAuto]). On until a hub says otherwise: the
  /// sign-in pad always did, and so does a hub older than the setting. The sign-in pad and every box that
  /// asks for a PIN follow it.
  final ValueNotifier<bool> pinAuto = ValueNotifier(true);

  /// Reads the location's word on auto-confirm into [pinAuto] (`GET /settings/pin_entry`, which any screen
  /// may read: nobody is signed in at the pad). With no backend answering it is the last answer read, so a
  /// location that turned it off stays off through an outage; with none ever read it stays as it stands.
  Future<bool> readPinAuto() async {
    try {
      pinAuto.value = await pinAutoSetting() ?? true;
    } on ApiException {
      // keeps what it has
    }
    return pinAuto.value;
  }

  /// The same as the hub keeps it, for the screen that sets it: null from a hub older than the setting.
  Future<bool?> pinAutoSetting() async {
    try {
      return await _repeated(
        '/settings/pin_entry',
        (json) => json['auto_confirm'] as bool? ?? true,
        remember: 'pin_entry',
      );
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) turns auto-confirm on or off for every terminal. [pinAuto]
  /// follows on this one at once.
  Future<bool> savePinAuto(String token, {required bool on}) async {
    final kept = await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/pin_entry'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'auto_confirm': on}),
      ),
    );
    return pinAuto.value = kept['auto_confirm'] as bool? ?? on;
  }

  /// Minutes each channel promises a takeout order, which channels may pay at pickup, the rush a manager
  /// set for tonight and the minutes a big order adds; the last answer read when nothing answers, so an
  /// order taken with no hub is still quoted the location's way (ADR 6).
  Future<Quotes> quotes() => _repeated('/settings/quotes', Quotes.fromJson, remember: 'quotes');

  /// Whether dishes are coursed, the courses by name and where a new dish goes; the last answer read when
  /// nothing answers, so a check can still be coursed the usual way (ADR 6).
  Future<Coursing> coursing() => _repeated('/settings/coursing', Coursing.fromJson, remember: 'coursing');

  /// A manager (token from [adminSession]) sets the coursing for every terminal. A course without an id is
  /// new; the answer carries the id the hub gave it.
  Future<Coursing> saveCoursing(String token, Coursing coursing) async => Coursing.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/coursing'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(coursing.toJson()),
      ),
    ),
  );

  /// A manager (token from [adminSession]) sets the quote times for every terminal.
  Future<Quotes> saveQuotes(String token, Quotes quotes) async => Quotes.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/quotes'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(quotes.toJson()),
      ),
    ),
  );

  /// A manager (token from [adminSession]) says the kitchen is behind: [minutes] more on every quote made
  /// from now on, on every terminal, until the night is over; 0 takes it off. Answers with the quotes as
  /// they stand now.
  Future<Quotes> saveRush(String token, int minutes) async => Quotes.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/rush'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'minutes': minutes}),
      ),
    ),
  );

  /// Which screen each desk phone is linked to, as the hub keeps it.
  Future<DeskPhoneLinks> deskPhones() async => DeskPhoneLinks.fromJson(await _get('/settings/desk_phones'));

  /// A manager (token from [adminSession]) links the desk phones to screens for the whole location.
  Future<DeskPhoneLinks> saveDeskPhones(String token, DeskPhoneLinks links) async => DeskPhoneLinks.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/desk_phones'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(links.toJson()),
      ),
    ),
  );

  /// The kitchen printers as the hub keeps them, with where they came from (the setting, or the hub's
  /// POS_PRINTERS until a manager saves).
  Future<PrinterSettings> printerSettings() async => PrinterSettings.fromJson(await _get('/settings/printers'));

  /// A manager (token from [adminSession]) sets the printers for the whole location. A printer without an id
  /// is new and gets one from the hub; the rest keep theirs, since fallbacks name them.
  Future<PrinterSettings> savePrinterSettings(String token, PrinterSettings printers) async => PrinterSettings.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/printers'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(printers.toJson()),
      ),
    ),
  );

  /// What the kitchen tickets of one send say about each other at this location ("Ticket 2 of 3", "Also at"),
  /// and whether a to-go order's takeout ticket says PAID or NOT PAID.
  Future<TicketWords> ticketWords() async => TicketWords.fromJson(await _get('/settings/tickets'));

  /// A manager (token from [adminSession]) turns any of the lines on or off; the next ticket prints by it.
  Future<TicketWords> saveTicketWords(String token, TicketWords words) async => TicketWords.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/tickets'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(words.toJson()),
      ),
    ),
  );

  /// The stations each screen prints no ticket at, as the hub keeps them. Null from a hub older than that,
  /// where every screen prints everywhere.
  Future<TicketSkips?> ticketSkips() async {
    try {
      return TicketSkips.fromJson(await _get('/settings/ticket_skips'));
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) says which stations each screen prints no ticket at, the whole
  /// list at once. The next send prints by it.
  Future<TicketSkips> saveTicketSkips(String token, TicketSkips skips) async => TicketSkips.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/ticket_skips'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(skips.toJson()),
      ),
    ),
  );

  /// The guest's bill at this location: where it prints, what stands at its top and foot, and the printers
  /// by name. Null from a hub older than the bill, which prints none.
  Future<BillSettings?> billSettings() async {
    try {
      return BillSettings.fromJson(await _get('/settings/bill'));
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) sets where the location's bills print ([printer], a printer's id;
  /// null for the usual one) and the lines at their top and foot. The next bill prints by it.
  Future<BillSettings> saveBillSettings(
    String token, {
    required String? printer,
    required List<String> header,
    required List<String> footer,
  }) async => BillSettings.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/bill'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'printer': printer, 'header': header, 'footer': footer}),
      ),
    ),
  );

  /// Prints the guest's bill for [orderId] as the hub reckons its check at this moment: at [printer] (the one
  /// this screen keeps for its bills, by id) or, without one, where the location's bills print. Returns the
  /// name of the printer it was sent to and how many bills went: a table that pays on several checks gets
  /// one for each, or the one of [check] alone. 409 with a `message` when the check is empty, the table has
  /// no such check or the location has no printer.
  Future<({String at, int bills})> printBill(String orderId, {String? printer, int? check}) async {
    final answer = await _post(
      '/orders/$orderId/bill',
      {'printer': ?printer, 'check': ?check},
      timeout: const Duration(seconds: 6),
      once: true,
    );
    return (at: _printedAt(answer), bills: (answer['bills'] as num?)?.toInt() ?? 1);
  }

  /// A made-up bill under the lines being tried, at the printer being tried (null for the usual one), before
  /// any of it is saved (manager token). Returns the name of the printer it was sent to.
  Future<String> printBillSample(
    String token, {
    required String? printer,
    required List<String> header,
    required List<String> footer,
  }) async => _printedAt(
    await _post(
      '/print/bill-sample',
      {'printer': printer, 'header': header, 'footer': footer},
      headers: _bearer(token),
      timeout: const Duration(seconds: 6),
      once: true,
    ),
  );

  static String _printedAt(Map<String, dynamic> answer) {
    final at = answer['printed_at'];
    return at is Map ? (at['name'] ?? at['id'] ?? '').toString() : '';
  }

  /// The stations the menu prints at, with the printer serving each and the ones that have none yet.
  Future<StationList> printStations() async => StationList.fromJson(await _get('/print/stations'));

  /// The hub looks for printers (port 9100) on the subnets of [addresses] (this terminal's own and the hub's),
  /// of its printers and of itself, and says which language each one speaks. A few seconds (manager token).
  Future<List<FoundPrinter>> discoverPrinters(String token, {List<String> addresses = const []}) async {
    final json = await _post(
      '/print/discover',
      {'addresses': addresses},
      headers: _bearer(token),
      timeout: const Duration(seconds: 40),
    );
    return [
      for (final f in json['found'] as List? ?? const []) FoundPrinter.fromJson((f as Map).cast<String, dynamic>()),
    ];
  }

  /// Whether the printer at [address] answers and which language it speaks, without printing (manager token).
  Future<FoundPrinter> identifyPrinter(String token, String address) async => FoundPrinter.fromJson(
    await _post('/print/identify', {'address': address}, headers: _bearer(token), timeout: const Duration(seconds: 15)),
  );

  /// The calls answered in the last two minutes on the desk phones linked to [device], each with when it was
  /// picked up on [clock], whether any phone is linked to the device at all, and the hub's cursor. With
  /// [hold], the hub keeps the request until a call newer than [after] (the last cursor) is there, or that
  /// long: a pick-up comes back the moment it happens.
  Future<AnsweredCalls> answeredCalls({
    required String device,
    int after = 0,
    Duration hold = Duration.zero,
    DateTime Function() clock = DateTime.now,
  }) async {
    final json = await _get(
      '/phones/answered',
      query: {'device': device, 'after': '$after', if (hold > Duration.zero) 'wait': '${hold.inSeconds}'},
      timeout: hold > Duration.zero ? hold + const Duration(seconds: 5) : null,
    );
    final now = clock();
    return AnsweredCalls(
      linked: json['linked'] as bool? ?? false,
      calls: [
        for (final call in json['calls'] as List? ?? const [])
          DeskPhoneCall.fromJson(call as Map<String, dynamic>, now: now),
      ],
      cursor: (json['cursor'] as num?)?.toInt() ?? 0,
    );
  }

  /// How the hub stands with the PBX: whether a PBX is configured and reached, and what it has seen.
  Future<Map<String, dynamic>> pbxStatus() => _get('/phones/status');

  /// Where a call stands on the hub, by the id a push carried: ringing, answered (and where), ended, unknown.
  Future<CallOnHub> callState(String callId) async => CallOnHub.fromJson(await _get('/phones/calls/$callId'));

  /// Registers one of this screen's push tokens with the hub: `voip` (iOS, for calls, with the extension the
  /// phone registers as) or `alert` (for a desk-phone pick-up). The answer says whether the hub has a key to
  /// push with (`configured`).
  Future<Map<String, dynamic>> registerPush({
    required String device,
    required String platform,
    required String kind,
    required String token,
    String extension = '',
  }) => _put('/push/devices', {
    'device': device,
    'platform': platform,
    'kind': kind,
    'token': token,
    'extension': extension,
  });

  /// No more pushes to this token (the phone was switched off here).
  Future<void> unregisterPush(String token) => _delete('/push/devices/$token');

  /// The hub's push relay: its key, the tokens registered, the extensions marked on the PBX, what went out.
  Future<Map<String, dynamic>> pushStatus() => _get('/push/status');

  /// A notification to this screen by hand, to see that the hub reaches it.
  Future<Map<String, dynamic>> testPush(String device) => _post('/push/test', {'device': device});

  /// The PBX's extensions as the hub sees them, lowest first, each with whether a phone is on it; empty while
  /// the hub is not watching a PBX. A manager picks a desk phone from them.
  Future<List<PbxExtension>> extensions() async {
    final json = await _get('/phones/extensions');
    return [
      for (final ext in json['extensions'] as List? ?? const [])
        if (PbxExtension.fromJson(ext as Map<String, dynamic>) case final found when found.extension.isNotEmpty) found,
    ];
  }

  /// What this screen has open, told to the hub for a guest display linked to it (docs/guest-display.md).
  /// Nothing is said until it is started: the app does, a test need not.
  Showing get showing => _showing ??= Showing(this);
  Showing? _showing;

  /// Tells the hub which order this screen has open, or with null that it has none (`POST
  /// /guest-display/showing`). Whether the hub took it: false when nothing answered or the hub is older
  /// than guest displays, which is never a reason to say the hub is away.
  Future<bool> sayShowing(String? orderId) async {
    final (status, _) = await _aside('/guest-display/showing', {'device': settings.device, 'order_id': orderId});
    return status == 200;
  }

  /// What the guest display linked to the screen [of] shows now (docs/guest-display.md): the order that
  /// screen has open, as a guest reads it. This device says its own name with it: a display may have tip
  /// rules of its own. Null from a hub older than guest displays.
  Future<GuestDisplay?> guestDisplay(String of) async {
    try {
      return await _repeated('/guest-display', GuestDisplay.fromJson, query: {'of': of, 'by': settings.device});
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// A guest tapped the tip suggestions of the display linked to [of], which shows [orderId] (`POST
  /// /guest-display/tip`): one of a suggested [percent], a suggested dollar [amount], [none] for "No tip",
  /// or [change] to choose again. Whether the hub took it: false when nothing answered or the hub would not
  /// (the check was paid meanwhile, the suggestions changed), after which the display reads again.
  Future<bool> guestTip(
    String of,
    String orderId, {
    int? percent,
    String? amount,
    bool none = false,
    bool change = false,
  }) async {
    final (status, _) = await _aside('/guest-display/tip', {
      'of': of,
      'by': settings.device,
      'order_id': orderId,
      'percent': ?percent,
      'amount': ?amount,
      if (none) 'none': true,
      if (change) 'change': true,
    });
    return status == 200;
  }

  /// The device names of the screens the hub has heard from, by name. A manager picks a desk phone's screen
  /// from them.
  Future<List<String>> devicesSeen() async {
    final json = await _get('/devices');
    return [
      for (final seen in json['devices'] as List? ?? const [])
        if ((seen as Map<String, dynamic>)['device'] case final String name when name.isNotEmpty) name,
    ];
  }

  /// The discount reasons and service charges this location allows, with who may apply them.
  Future<PricingRules> pricingRules() async => PricingRules.fromJson(await _get('/pricing/rules'));

  /// A manager's PIN for a discount or a charge on one order (`adjust`), or for the void of a dish the
  /// kitchen already has (`void`): the answer's `approval` goes on the operation. 401 is a wrong PIN, 403 not
  /// a manager, 423 locked after too many tries.
  Future<Map<String, dynamic>> approve({
    required String device,
    required String pin,
    required String orderId,
    String purpose = 'adjust',
  }) => _post('/approvals', {'device': device, 'pin': pin, 'order_id': orderId, 'purpose': purpose});

  /// What voiding a dish the kitchen already has takes at this location: a manager's PIN or not, and the
  /// reasons to pick from. The last answer read when nothing answers, so the reasons still show (ADR 6).
  /// Null from a hub older than the rule, which asks for nothing.
  Future<VoidRules?> voidRules() async {
    try {
      final rules = await _repeated('/settings/voids', VoidRules.fromJson, remember: 'voids');
      return rules.reasons.isEmpty ? null : rules;
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// The one question asked before a to-go order is sent (docs/to-go-question.md), as the location set it:
  /// whether it is asked, its words and what it offers. The last answer read when nothing answers, so an
  /// order taken in an outage is still asked about (ADR 6). Null from a hub older than the question, which
  /// keeps no answer: the screen then asks nothing.
  Future<BagQuestion?> bagQuestion() async {
    try {
      return await _repeated('/settings/bag', BagQuestion.fromJson, remember: 'bag');
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) sets the to-go question for every terminal. A choice without an
  /// id is new; the answer carries the id the hub gave it.
  Future<BagQuestion> saveBagQuestion(String token, BagQuestion question) async => BagQuestion.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/bag'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(question.toJson()),
      ),
    ),
  );

  /// What a delivery costs the customer here (docs/delivery.md, "The delivery fee"): whether a fee is
  /// charged, by miles or minutes, and the prices. The last list read when nothing answers, so a delivery
  /// taken in an outage is still asked what it costs (ADR 6). Null from a hub older than the fee, which
  /// charges none: the form then asks nothing.
  Future<DeliveryFees?> deliveryFees() async {
    try {
      return await _repeated('/settings/delivery_fee', DeliveryFees.fromJson, remember: 'delivery_fee');
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) sets what a delivery costs for every terminal. The answer is the
  /// list as the hub keeps it: in order of how far the bands reach.
  Future<DeliveryFees> saveDeliveryFees(String token, DeliveryFees fees) async => DeliveryFees.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/delivery_fee'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(fees.toJson()),
      ),
    ),
  );

  /// How far a delivery's address is from the restaurant, and the band of the fee it falls in (docs/
  /// delivery.md, "Looking the distance up"): the hub asks its map service, which is sent the two addresses
  /// and nothing else. It may take a few seconds. Throws [ApiException] when there is no distance: 409 where
  /// the hub looks nothing up, 424 with the words for the form in its detail when the service gave none.
  ///
  /// With the customer's [phone] the hub first looks at their own earlier deliveries: one to this address
  /// says how far it is, and nobody is asked ("Customers who order again"). The number goes no further than
  /// the hub. [fresh] asks the map service all the same.
  ///
  /// [now] says the delivery is for now. Where live traffic is turned on ("Live traffic") the hub then
  /// also asks how long the drive is at this minute, beside the distance, and the answer carries it
  /// ([FeeLookup.driveNow]).
  Future<FeeLookup> deliveryDistance(String address, {String phone = '', bool fresh = false, bool now = false}) async {
    final digits = phoneDigits(phone);
    final answer = await _post('/delivery/distance', {
      'address': address,
      if (digits.isNotEmpty) 'phone': digits,
      if (fresh) 'fresh': true,
      if (now) 'now': true,
    }, timeout: const Duration(seconds: 9));
    try {
      return FeeLookup.fromJson(answer);
    } on FormatException catch (err) {
      throw ApiException(err.message);
    }
  }

  /// Live traffic for deliveries as the location has it (docs/delivery.md, "Live traffic"): whether a
  /// delivery for now is promised by the roads as they are, the minutes the kitchen needs before the
  /// drive, and what the hub has for it. Null from a hub older than live traffic.
  Future<LiveDrive?> liveDrive() async {
    try {
      return LiveDrive.fromJson(await _get('/settings/live_drive'));
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) turns live traffic on or off and says how long the kitchen
  /// needs before the drive. Orders already taken keep the time they were promised.
  Future<LiveDrive> saveLiveDrive(String token, LiveDrive setting) async => LiveDrive.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/live_drive'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(setting.toJson()),
      ),
    ),
  );

  /// Which map services are asked how far a delivery goes and how long the drive is right now, in the order
  /// they are asked, and how each stands today (docs/delivery.md, "Which service is asked first"). Null from
  /// a hub older than the order, which asks Geocodio and then Google as it always did.
  Future<DriveLookups?> driveLookups() async {
    try {
      return DriveLookups.fromJson(await _get('/settings/drive_lookups'));
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) puts the map services in the order they are asked and turns each
  /// on or off: for how far a delivery goes ([distance]), for the drive right now ([traffic]), or both. The
  /// one that is left out stays as it is.
  Future<DriveLookups> saveDriveLookups(String token, {DriveOrder? distance, DriveOrder? traffic}) async =>
      DriveLookups.fromJson(
        await _withFailover(
          (base) => _client.put(
            Uri.parse('$base/settings/drive_lookups'),
            headers: {'content-type': 'application/json', ..._bearer(token)},
            body: jsonEncode({'distance': ?distance?.toJson(), 'traffic': ?traffic?.toJson()}),
          ),
        ),
      );

  /// Until when the list of addresses is not asked for: a hub older than the list said it has none.
  DateTime? _noAddressListUntil;

  /// What the letters typed in an address box could become (docs/delivery.md, "A list of addresses while
  /// typing"): the restaurant's own earlier deliveries first, with the ones of the customer at [phone] at
  /// the head, and a map service's answers where a manager turned that on. The number goes no further than
  /// the hub. With [own] false (the restaurant's own address) no delivery is listed.
  ///
  /// A list is a help and no more: null when the hub gave none, whatever the reason, and never a reason
  /// to turn away from a hub. A hub older than the list is left alone for ten minutes.
  Future<AddressSuggestions?> suggestAddresses(String typed, {String phone = '', bool own = true}) async {
    final until = _noAddressListUntil;
    if (until != null && DateTime.now().isBefore(until)) return null;
    final digits = phoneDigits(phone);
    final (status, answer) = await _aside('/addresses/suggest', {
      'typed': typed,
      if (digits.isNotEmpty) 'phone': digits,
      if (!own) 'own': false,
    });
    if (status == 404 || status == 405) _noAddressListUntil = DateTime.now().add(const Duration(minutes: 10));
    return answer == null ? null : AddressSuggestions.fromJson(answer);
  }

  /// The parts of an address a map service listed without all of them (docs/delivery.md, "The address in
  /// its parts"): Google's list names the street, the town and the state and no ZIP, and the hub asks it
  /// once more about the one line somebody tapped ([AddressSuggestion.ref]). Null for a line with nothing
  /// more to ask, and when the hub gave none, whatever the reason: a help, like the list itself.
  Future<AddressParts?> wholeAddress(AddressSuggestion picked) async {
    final ref = picked.ref;
    if (ref == null || picked.own) return null;
    final (_, answer) = await _aside('/addresses/whole', {
      'service': picked.from,
      'ref': ref,
    }, timeout: const Duration(seconds: 3));
    return AddressParts.of(answer?['parts']);
  }

  /// Which map services the list of addresses asks as well as the restaurant's own deliveries, as the
  /// location has it, and how each stands. Null from a hub older than the list.
  Future<AddressListSetting?> addressList() async {
    try {
      return AddressListSetting.fromJson(await _get('/settings/address_list'));
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) turns map services on or off for the list of addresses.
  Future<AddressListSetting> saveAddressList(String token, AddressListSetting setting) async =>
      AddressListSetting.fromJson(
        await _withFailover(
          (base) => _client.put(
            Uri.parse('$base/settings/address_list'),
            headers: {'content-type': 'application/json', ..._bearer(token)},
            body: jsonEncode(setting.toJson()),
          ),
        ),
      );

  /// Has the hub ask one map service once (`google`, `mapbox`, `azure`), about the restaurant's own address,
  /// and says how it went: how a manager finds out whether the hub's key for it lists addresses. Throws
  /// [ApiException] 409 on a hub with no key for it. A hub from before there were several asks Google.
  Future<AddressListTry> tryAddressList(String token, {String service = 'google'}) async => AddressListTry.fromJson(
    await _post('/settings/address_list/try', <String, dynamic>{'service': service}, headers: _bearer(token)),
  );

  /// The rules of the points as the location has them (docs/points.md): how many points a dollar earns,
  /// what earns and how long points last. Nobody earns until somebody sets a rate. Null from a hub older
  /// than points.
  Future<PointsRules?> pointsRules() async {
    try {
      return PointsRules.fromJson(await _get('/settings/points'));
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) sets the rules of the points. What earns counts from today: a
  /// check of an earlier day keeps what it earned. It writes the setting and nothing else. Throws
  /// [ApiException] 422 `bad_value` with the hub's words for a rate or a number of days it does not take.
  Future<PointsRules> savePoints(String token, PointsChange change) async => PointsRules.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/points'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(change.toJson()),
      ),
    ),
  );

  /// What the hub says can be spent of a guest's points on this check (docs/points.md, "Spending points";
  /// `GET /orders/{id}/points`): whether spending is on, the points of the guest whose number is on the
  /// check, the most that fits the check now, and why nothing can be spent where nothing can. Null from a
  /// hub older than spending, or one that does not know the check yet.
  Future<SpendOffer?> spendable(String orderId) async {
    try {
      return SpendOffer.fromJson(await _get('/orders/$orderId/points'));
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// The one-tap notes as this terminal last read them, for a dish's sheet opened before the hub answers
  /// again: the buttons are there at once.
  List<String> kitchenNotesKnown = const [];

  /// The location's one-tap notes to the kitchen (docs/kitchen-notes.md), in the order the buttons show. The
  /// last list read when nothing answers, so the buttons are there in an outage (ADR 6). Null from a hub
  /// older than the notes: the note is typed then, as before.
  Future<KitchenNotes?> kitchenNotes() async {
    try {
      final read = await _repeated('/settings/kitchen_notes', KitchenNotes.fromJson, remember: 'kitchen_notes');
      kitchenNotesKnown = read.notes;
      return read;
    } on ApiException catch (err) {
      if (err.status != 404) rethrow;
      kitchenNotesKnown = const [];
      return null;
    }
  }

  /// A manager (token from [adminSession]) lists the one-tap notes for every terminal.
  Future<KitchenNotes> saveKitchenNotes(String token, KitchenNotes notes) async {
    final saved = KitchenNotes.fromJson(
      await _withFailover(
        (base) => _client.put(
          Uri.parse('$base/settings/kitchen_notes'),
          headers: {'content-type': 'application/json', ..._bearer(token)},
          body: jsonEncode(notes.toJson()),
        ),
      ),
    );
    kitchenNotesKnown = saved.notes;
    return saved;
  }

  /// The allergens the menu names, in its order: what a server picks from when a guest tells of an allergy.
  /// The last list read when nothing answers, so an allergy can still be noted (ADR 6). Null from a hub
  /// older than allergies on the order, which would refuse the operation: the screen then offers none.
  Future<List<Allergen>?> allergens() async {
    try {
      return await _repeated('/menu/allergens', remember: 'allergens', (json) {
        final listed = json['allergens'];
        if (listed is! List) throw ApiException('no allergens in the answer', status: 404);
        return [for (final a in listed) Allergen.fromJson(a as Map<String, dynamic>)];
      });
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) sets the void rules for every terminal. A reason without an id is
  /// new; the answer carries the id the hub gave it.
  Future<VoidRules> saveVoidRules(String token, VoidRules rules) async => VoidRules.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/voids'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(rules.toJson()),
      ),
    ),
  );

  /// What came off the register since [sinceMs] (wall-clock ms) and why: voids of sent dishes, discounts
  /// and comps, with totals by reason, by who did it and by who approved it. Read with the session of
  /// whoever holds `reports` ([token]): the hub answers nobody else.
  Future<AdjustmentsReport> adjustmentsReport(String token, {required int sinceMs}) async => AdjustmentsReport.fromJson(
    await _get('/reports/adjustments', query: {'since': '$sinceMs'}, headers: _bearer(token)),
  );

  // The food cost to aim for (docs/food-cost-aim.md). ------------------------------------------------------

  /// The percent of its price a dish may cost to make, read with the session of whoever may edit the menu
  /// or read the reports ([token]): the hub answers nobody else, and no ordering screen asks. Null from a
  /// hub older than it, where nothing is held against anything and no box is shown.
  Future<FoodCostAim?> foodCostAim(String token) async {
    try {
      return FoodCostAim.fromJson(await _get('/settings/food_cost', headers: _bearer(token)));
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) types the percent, or empties the box for none. The hub keeps
  /// what the categories have of their own; [withCategories] sends those of [aim] too, all of them, and
  /// the hub then keeps exactly those.
  Future<FoodCostAim> saveFoodCostAim(String token, FoodCostAim aim, {bool withCategories = false}) async =>
      FoodCostAim.fromJson(
        await _withFailover(
          (base) => _client.put(
            Uri.parse('$base/settings/food_cost'),
            headers: {'content-type': 'application/json', ..._bearer(token)},
            body: jsonEncode(aim.toJson(withCategories: withCategories)),
          ),
        ),
      );

  // The time clock (docs/time-clock.md). --------------------------------------------------------------------

  /// Whether the location uses the time clock and how it counts the hours. The last answer read when
  /// nothing answers, so the pad keeps its Time clock button. Null from a hub older than the clock.
  Future<ClockSetting?> clockSetting() async {
    try {
      return await _repeated('/settings/time_clock', ClockSetting.fromJson, remember: 'time_clock');
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) turns the clock on or off, or changes how it counts.
  Future<ClockSetting> saveClockSetting(String token, ClockSetting setting) async => ClockSetting.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/time_clock'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(setting.toJson()),
      ),
    ),
  );

  /// A person at the clock, known by their own [pin] exactly as at sign-in. [action] is `state` (only look),
  /// `in`, `out`, `break_start` or `break_end`; the hub stamps the time. [punchId] names the punch, so one
  /// sent again after no answer counts once. 401 for a wrong PIN, 423 after too many, 409 when the punch
  /// does not fit where they stand (`already_in`, `not_in`, `on_break`, `not_on_break`) or the clock is `off`.
  Future<ClockStand> clockPunch({
    required String device,
    required String pin,
    String action = 'state',
    String? punchId,
  }) async => ClockStand.fromJson(
    await _post('/timeclock/punch', {'device': device, 'pin': pin, 'action': action, 'punch_id': ?punchId}),
  );

  /// The hours of the shifts that began from [sinceMs] up to [untilMs] (manager token): who is on the clock
  /// now, what each person worked, and each shift with its log.
  Future<ClockReport> clockReport(String token, {required int sinceMs, required int untilMs}) async =>
      ClockReport.fromJson(
        await _get('/timeclock/report', query: {'since': '$sinceMs', 'until': '$untilMs'}, headers: _bearer(token)),
      );

  /// A manager writes a shift in for somebody who never clocked in. With no [outMs] they are on the clock
  /// from [inMs]. The hub wants the [reason] and keeps it in the log.
  Future<ClockShift> addShift(
    String token, {
    required String staffId,
    required int inMs,
    int? outMs,
    List<ClockBreak> breaks = const [],
    required String reason,
    String? device,
  }) async => ClockShift.fromJson(
    await _post('/timeclock/shifts', {
      'staff_id': staffId,
      'in_ms': inMs,
      'out_ms': outMs,
      'breaks': [for (final b in breaks) b.toJson()],
      'reason': reason,
      'device': device ?? '',
    }, headers: _bearer(token)),
  );

  /// A manager's correction: the whole of the shift's times as they should be, and why. The log keeps what
  /// they were.
  Future<ClockShift> editShift(
    String token,
    String shiftId, {
    required int inMs,
    int? outMs,
    List<ClockBreak> breaks = const [],
    required String reason,
    String? device,
  }) async => ClockShift.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/timeclock/shifts/$shiftId'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({
          'in_ms': inMs,
          'out_ms': outMs,
          'breaks': [for (final b in breaks) b.toJson()],
          'reason': reason,
          'device': device ?? '',
        }),
      ),
    ),
  );

  /// A manager takes a shift off (a punch made by mistake): it stays in the report, marked, and counts for
  /// nothing.
  Future<ClockShift> removeShift(String token, String shiftId, {required String reason, String? device}) async =>
      ClockShift.fromJson(
        await _withFailover(
          (base) => _client.delete(
            Uri.parse('$base/timeclock/shifts/$shiftId')
                .replace(queryParameters: {'reason': reason, 'device': device ?? ''}),
            headers: _bearer(token),
          ),
        ),
      );

  // Notes for the shift and the manager's log (docs/shift-notes.md). -----------------------------------------

  /// The notes that are up, the newest first, each with whether [staffId] has seen it. Null from a hub
  /// older than the notes.
  Future<MyNotes?> shiftNotes(String staffId) async {
    try {
      return MyNotes.fromJson(await _get('/notes', query: {'staff_id': staffId}));
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// [staffId] has seen these notes: the hub does not show them to that person again. Answers their notes
  /// as they stand now.
  Future<MyNotes> notesSeen(String staffId, Iterable<String> noteIds) async => MyNotes.fromJson(
    await _post('/notes/seen', {
      'staff_id': staffId,
      'note_ids': [...noteIds],
    }),
  );

  /// A manager's list of the notes (token from [adminSession]): the ones that are up, each with who has
  /// seen it and who has not yet, and the ones that came down lately.
  Future<NotesBoard> notesBoard(String token) async =>
      NotesBoard.fromJson(await _get('/notes/board', headers: _bearer(token)));

  /// A manager puts a note up. [lasts] is `tonight` (it comes down when the night is over) or `stays`.
  /// 409 `too_many` when as many are up as the hub allows.
  Future<ShiftNote> writeNote(String token, {required String text, required String lasts}) async =>
      ShiftNote.fromJson(await _post('/notes', {'text': text, 'lasts': lasts}, headers: _bearer(token)));

  /// A manager changes a note that is up. New words show it to everybody again. 409 `ended` for one that
  /// has come down meanwhile.
  Future<ShiftNote> changeNote(String token, String noteId, {required String text, required String lasts}) async =>
      ShiftNote.fromJson(
        await _withFailover(
          (base) => _client.put(
            Uri.parse('$base/notes/$noteId'),
            headers: {'content-type': 'application/json', ..._bearer(token)},
            body: jsonEncode({'text': text, 'lasts': lasts}),
          ),
        ),
      );

  /// A manager takes a note down. The hub keeps it; nobody is shown it any more.
  Future<void> takeNoteDown(String token, String noteId) =>
      _withFailover((base) => _client.delete(Uri.parse('$base/notes/$noteId'), headers: _bearer(token)));

  /// The manager's log, the newest entry first (manager token): of one [subject] or of all, holding every
  /// word of [find], from before the entry named [before] (the last one of the page read before).
  Future<Logbook> logbook(String token, {String? subject, String find = '', String? before}) async => Logbook.fromJson(
    await _get(
      '/logbook',
      query: {'subject': ?subject, if (find.trim().isNotEmpty) 'q': find.trim(), 'before': ?before},
      headers: _bearer(token),
    ),
  );

  /// A manager writes an entry in the log, under one of the hub's subjects.
  Future<LogEntry> writeLogEntry(String token, {required String subject, required String text, String? device}) async =>
      LogEntry.fromJson(
        await _post('/logbook', {'subject': subject, 'text': text, 'device': device ?? ''}, headers: _bearer(token)),
      );

  /// A manager strikes an entry out. It stays in the log, readable, with who struck it and when.
  Future<LogEntry> strikeLogEntry(String token, String entryId) async =>
      LogEntry.fromJson(await _post('/logbook/$entryId/strike', const <String, dynamic>{}, headers: _bearer(token)));

  // The waste log (docs/waste-log.md). -----------------------------------------------------------------------

  /// One day of the waste log, the newest entry first, with the location's reasons: the day that is running,
  /// or [day] ("2026-11-16"). 404 from a hub older than the log.
  Future<WasteDay> wasteDay({String? day}) async => WasteDay.fromJson(await _get('/waste', query: {'day': ?day}));

  /// Somebody writes down food that was wasted: a dish of the menu ([variantId], which the hub names and
  /// prices itself) or something typed ([name]), how many, and a reason of the location's list.
  Future<WasteEntry> logWaste({
    required String staffId,
    String? variantId,
    String? entryId,
    String name = '',
    required int qty,
    required String reason,
    String note = '',
    String? device,
  }) async => WasteEntry.fromJson(
    await _post('/waste', {
      'staff_id': staffId,
      'variant_id': ?variantId,
      'entry_id': ?entryId,
      'name': name,
      'qty': qty,
      'reason': reason,
      'note': note,
      'device': device ?? '',
    }),
  );

  /// Strikes an entry out: the person who wrote it, the day they wrote it ([staffId]), or a manager any day
  /// ([token]). It stays in the log, readable, and counts in no total.
  Future<WasteEntry> strikeWaste(String entryId, {String staffId = '', String? token}) async => WasteEntry.fromJson(
    await _post('/waste/$entryId/strike', {'staff_id': staffId}, headers: token == null ? null : _bearer(token)),
  );

  /// The waste of a span of days added up by day, by reason and by dish (manager token). The days are asked
  /// as [salesReport] asks them. 404 from a hub older than the log.
  Future<WasteReport> wasteReport(String token, {String? from, String? to}) async =>
      WasteReport.fromJson(await _get('/reports/waste', query: {'from': ?from, 'to': ?to}, headers: _bearer(token)));

  /// The location's reasons for the waste log, in the order the buttons show. Null from a hub older than
  /// the log.
  Future<WasteReasons?> wasteReasons() async {
    try {
      return WasteReasons.fromJson(await _get('/settings/waste'));
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) lists the reasons for every terminal.
  Future<WasteReasons> saveWasteReasons(String token, List<String> reasons) async => WasteReasons.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/waste'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'reasons': reasons}),
      ),
    ),
  );

  // Contests for the staff (docs/contests.md). ---------------------------------------------------------------

  /// The contests the location keeps, each with where it stands in time and whether the staff's screens show
  /// it, and what a form needs to set one up. No number is in it. The very same object as last time while
  /// nothing changed, and the last list read when nothing answers. Null from a hub older than contests.
  Future<ContestList?> contestList() async {
    try {
      return await _repeated('/settings/contests', ContestList.fromJson, remember: 'contests');
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) sets the contests: the whole list, a new one without an id.
  Future<ContestList> saveContests(String token, List<Contest> contests) async => ContestList.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/contests'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({
          'contests': [for (final contest in contests) contest.toJson()],
        }),
      ),
    ),
  );

  /// The contests on the staff's screens as [staffId] may see each: their own number and place, who is in
  /// front, and the whole board only where the manager said everybody sees it. The hub adds a board up from
  /// the checks of all its days, and the first reading of a long contest takes it some seconds, so this
  /// waits as long as the sales report does.
  Future<MyContests> myContests(String staffId) async =>
      MyContests.fromJson(await _get('/contests', query: {'staff_id': staffId}, timeout: const Duration(seconds: 90)));

  /// One contest with its whole board (a token whose holder may read the reports). It waits as long as
  /// [myContests], for the same reason.
  Future<Contest> contestBoard(String token, String contestId) async => Contest.fromJson(
    await _get('/reports/contests/$contestId', headers: _bearer(token), timeout: const Duration(seconds: 90)),
  );

  // Online orders (docs/online-orders.md). -------------------------------------------------------------------

  /// How the online orders are doing: how they arrive, today's by what became of them, the ones to look at
  /// and what is wrong right now. The very same object as last time while nothing changed. Null from a hub
  /// older than online orders.
  Future<OnlineStatus?> onlineStatus() async {
    try {
      return await _repeated('/online/status', OnlineStatus.fromJson);
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// Somebody ([by], by name) looked at the online orders to look at: they stay listed, and no screen says
  /// they are new any more. Answers how the online orders stand after it. 404 from a hub older than that.
  Future<OnlineStatus> onlineSeen(String by) async =>
      OnlineStatus.fromJson(await _post('/online/seen', {'by': by.length > 80 ? by.substring(0, 80) : by}));

  /// Asks the website for orders now, out of the hub's own turn: the button "Ask now". Answers with what
  /// came of it and how the online orders stand after. The hub waits for the website, so this waits longer
  /// than most calls. 409 from a hub with no key for asking.
  Future<OnlineAsked> onlineFetch() async => OnlineAsked.fromJson(
    await _post('/online/fetch', const <String, dynamic>{}, timeout: const Duration(seconds: 30)),
  );

  // Shipday (docs/shipday.md). -------------------------------------------------------------------------------

  /// Shipday's deliveries and drivers as the hub last heard of them, each delivery with the check it is on
  /// the POS. The very same object as last time while nothing changed. With [looking] the hub takes it
  /// that a screen shows the answer, and asks Shipday oftener for the next two minutes. Null from a hub
  /// older than reading Shipday.
  Future<ShipdayBoard?> shipday({bool looking = false}) async {
    try {
      return await _repeated('/shipday', ShipdayBoard.fromJson, query: looking ? const {'looking': 'true'} : null);
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// Asks Shipday now, out of the hub's own turn: the screen's button. Answers what came of it and the
  /// picture after it. The hub waits for Shipday, so this waits longer than most calls. 409 from a hub
  /// with no key for Shipday.
  Future<ShipdayAsked> shipdayAsk() async => ShipdayAsked.fromJson(
    await _post('/shipday/ask', const <String, dynamic>{}, timeout: const Duration(seconds: 30)),
  );

  /// Gives a delivery nobody has to a driver, by Shipday's own ids of both ([staffId] asks). Shipday tells
  /// the driver. The hub reads Shipday's list first and sends nothing where the delivery no longer stands
  /// as the screen showed it, then reads it again: this waits for all three. 409 from a hub with no key,
  /// 404 or 405 from one that only reads Shipday.
  Future<ShipdayChanged> shipdayGive(int orderId, int driverId, {required String staffId}) async =>
      ShipdayChanged.fromJson(
        await _post('/shipday/orders/$orderId/driver', {
          'staff_id': staffId,
          'driver_id': driverId,
        }, timeout: const Duration(seconds: 60)),
      );

  /// Takes a delivery back from the driver this screen shows it with ([driverId]), so that nobody has it.
  /// Like [shipdayGive] otherwise.
  Future<ShipdayChanged> shipdayTakeBack(int orderId, int driverId, {required String staffId}) async =>
      ShipdayChanged.fromJson(
        await _post('/shipday/orders/$orderId/driver/back', {
          'staff_id': staffId,
          'driver_id': driverId,
        }, timeout: const Duration(seconds: 60)),
      );

  /// Marks a delivery as it goes: [status] is one of Shipday's own words, among the steps the hub lists for
  /// it, and [was] where this screen showed it standing. Like [shipdayGive] otherwise.
  Future<ShipdayChanged> shipdayMark(
    int orderId,
    String status, {
    required String was,
    required String staffId,
  }) async => ShipdayChanged.fromJson(
    await _post('/shipday/orders/$orderId/status', {
      'staff_id': staffId,
      'status': status,
      'was': was,
    }, timeout: const Duration(seconds: 60)),
  );

  /// Tells Shipday that a delivery is ready for pickup: the food is made and waits for its driver. Shipday's
  /// list never shows it, so the answer's `done` is Shipday's own word and its `shown` is always false.
  /// Like [shipdayGive] otherwise.
  Future<ShipdayChanged> shipdayReady(int orderId, {required String staffId}) async => ShipdayChanged.fromJson(
    await _post('/shipday/orders/$orderId/ready', {'staff_id': staffId}, timeout: const Duration(seconds: 60)),
  );

  /// Makes a delivery in Shipday of a check taken at the POS ([staffId] asks): a real one, which Shipday's
  /// drivers can be given. The hub reads Shipday's list first and sends nothing where Shipday has the check
  /// already, or where the check is not one to send. Answers what came of it and the picture after it. 409
  /// from a hub with no key for Shipday, 404 or 405 from one older than sending.
  Future<ShipdaySent> shipdaySend(String orderId, {required String staffId}) async => ShipdaySent.fromJson(
    await _post(
      '/shipday/send',
      {'staff_id': staffId, 'order_id': orderId},
      timeout: const Duration(seconds: 60),
      once: true,
    ),
  );

  /// Whether what Shipday says of a delivery moves its check on the POS (`GET /settings/shipday`,
  /// docs/shipday.md, "Shipday moves the check"), for the screen that sets it: null from a hub older than
  /// that, which follows nothing.
  /// And whether a delivery's check marked Ready on the POS tells Shipday it is ready for pickup
  /// ([ShipdaySetting.tellsReady], docs/shipday.md, "Saying it is ready for pickup"): null there from a hub
  /// older than that.
  Future<ShipdaySetting?> shipdaySetting() async {
    try {
      return await _repeated('/settings/shipday', ShipdaySetting.fromJson);
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) says what the location wants of Shipday: whether it moves the
  /// checks, whether a check marked Ready tells it, and what Shipday is told of the restaurant with a
  /// delivery the POS sends it ([pickupName], [pickupAddress]; empty for what the hub knows anyway). Only
  /// what is named is sent, and the hub keeps the rest as it stands: a hub from before one of them is never
  /// sent it.
  Future<ShipdaySetting> saveShipdaySetting(
    String token, {
    bool? movesChecks,
    bool? tellsReady,
    String? pickupName,
    String? pickupAddress,
  }) async {
    final kept = await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/shipday'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({
          'moves_checks': ?movesChecks,
          'tells_ready': ?tellsReady,
          'pickup_name': ?pickupName,
          'pickup_address': ?pickupAddress,
        }),
      ),
    );
    return ShipdaySetting.fromJson(kept);
  }

  /// A manager's try of the hub's key for Shipday: Shipday is asked once, for its deliveries and its
  /// drivers, and nothing is changed there. Answers how the keys stand, with what the try came to in
  /// [HubKeys.shipdayTried]. 409 on a hub without the key, 404 from one older than reading Shipday.
  Future<HubKeys> tryShipday(String token) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.post(Uri.parse('$base/hub/shipday/try'), headers: _bearer(token)),
      timeout: const Duration(seconds: 45),
    ),
  );

  // The hub's keys (docs/hub-keys.md). ----------------------------------------------------------------------

  /// The hub's keys for the services outside the restaurant, as a manager (token from [adminSession]) may
  /// see them: which are in force, where each came from, its last characters. Never a key. Null from a hub
  /// older than keys typed in the app.
  Future<HubKeys?> hubKeys(String token) async {
    try {
      return HubKeys.fromJson(await _get('/hub/keys', headers: _bearer(token)));
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// A manager typed the key [name]: `key`, and for Apple's the text of the .p8 file with `key_id`,
  /// `team_id` and `bundle_id`; for the Twilio account (`texts`) the Auth Token with `account`, `sender` and
  /// `key_sid`. The hub checks it, seals it and uses it at once. Answers how every key
  /// stands after it. 422 with words for the dialog in its detail when the hub does not take it for a key.
  Future<HubKeys> saveHubKey(String token, String name, Map<String, String> typed) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/hub/keys/$name'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(typed),
      ),
      timeout: const Duration(seconds: 15),
    ),
  );

  /// Another account of the restaurant's with GloriaFood (docs/online-orders.md, "Several accounts"): what
  /// the restaurant calls it, its key for asking, and whether it is the one it only tests with. Answers
  /// with how the keys stand; an [ApiException] with the hub's words for a name or a key it does not take.
  Future<HubKeys> addOnlineAccount(
    String token, {
    required String name,
    required String key,
    bool test = false,
  }) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.post(
        Uri.parse('$base/hub/online/accounts'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'name': name, 'key': key, 'test': test}),
      ),
      timeout: const Duration(seconds: 15),
    ),
  );

  /// An account's name, or whether it is the one for testing; what is left out stays. Its key is not touched.
  Future<HubKeys> changeOnlineAccount(String token, String id, {String? name, bool? test}) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/hub/online/accounts/$id'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'name': ?name, 'test': ?test}),
      ),
      timeout: const Duration(seconds: 15),
    ),
  );

  /// The name on the internet GloriaFood sends its pushes to ("orders.example.com", with or without
  /// https:// and the path), remembered on the hub for trying the way in; empty forgets it. Answers with
  /// how the keys stand; an [ApiException] with the hub's words for what is no such name.
  Future<HubKeys> savePushAddress(String token, String address) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/hub/online/push/address'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'address': address}),
      ),
      timeout: const Duration(seconds: 15),
    ),
  );

  /// The hub tries its own way in for GloriaFood's pushes: it knocks at its push door, and, where an
  /// address is known, from outside at that address ([HubKeys.tried]). No key is sent anywhere. The hub
  /// waits for the outside, so this waits longer than most calls. 409 from a hub with no key for pushes.
  Future<HubKeys> tryWayIn(String token) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.post(
        Uri.parse('$base/hub/online/push/try'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: '{}',
      ),
      timeout: const Duration(seconds: 45),
    ),
  );

  /// One text to [to] now, through the Twilio account the hub holds (docs/texts.md): a manager's try of it.
  /// Answers how the keys stand, with what the try came to in [HubKeys.textTried]. The hub waits a few
  /// seconds to hear from the phone company. 409 on a hub without a Twilio account, 404 from one older
  /// than texts that really go out. The number is used for that one text and kept nowhere.
  Future<HubKeys> tryTexts(String token, String to) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.post(
        Uri.parse('$base/hub/texts/try'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'to': to}),
      ),
      timeout: const Duration(seconds: 45),
      once: true,
    ),
  );

  /// Twilio's way in is turned on (docs/text-inbox.md, "Instant delivery and pictures"): the hub makes its
  /// address for Twilio's calls, unless it has one; with [again] a new one, after which the one Twilio has
  /// is dead. Answers how the keys stand, the address in [HubKeys.textsWay]. 409 `no_service` on a hub
  /// without a Twilio account, 404 from one older than this.
  Future<HubKeys> turnOnTextsWay(String token, {bool again = false}) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.post(
        Uri.parse('$base/hub/texts/way'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'again': again}),
      ),
      timeout: const Duration(seconds: 15),
    ),
  );

  /// Twilio's way in is turned off: its address is forgotten and the hub's door lets no call of Twilio's in.
  Future<HubKeys> turnOffTextsWay(String token) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.delete(Uri.parse('$base/hub/texts/way'), headers: _bearer(token)),
      timeout: const Duration(seconds: 15),
    ),
  );

  /// The hub tries Twilio's way in: it calls its own address for Twilio at its push door, and, where it has
  /// a name on the internet, from outside ([HubKeys.textsWayTried]). Nothing is asked of Twilio. The hub
  /// waits for the outside, so this waits longer than most calls. 409 while it is not turned on.
  Future<HubKeys> tryTextsWay(String token) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.post(
        Uri.parse('$base/hub/texts/way/try'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: '{}',
      ),
      timeout: const Duration(seconds: 45),
    ),
  );

  /// An account is gone, and its key with it: the hub stops asking it. Not the first account.
  Future<HubKeys> removeOnlineAccount(String token, String id) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.delete(Uri.parse('$base/hub/online/accounts/$id'), headers: _bearer(token)),
      timeout: const Duration(seconds: 15),
    ),
  );

  /// A manager removed the key [name]: none is in force from now on. Answers how every key stands after it.
  Future<HubKeys> removeHubKey(String token, String name) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.delete(Uri.parse('$base/hub/keys/$name'), headers: _bearer(token)),
      timeout: const Duration(seconds: 15),
    ),
  );

  // The staff list (docs/staff.md). ---------------------------------------------------------------------------

  /// Everybody on the staff, as a manager (token from [adminSession]) may see them: name, role, where each
  /// PIN is from, and what this manager may do to each. Never a PIN. Null from a hub older than the staff
  /// kept in the app.
  Future<StaffList?> staffList(String token) async {
    try {
      return StaffList.fromJson(await _get('/hub/staff', headers: _bearer(token)));
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// Somebody new on the staff, who signs in with [pin] at once. Answers with the list after it
  /// ([StaffList.added] is the new person's id); an [ApiException] with the hub's words for a name, a role
  /// or a PIN it does not take.
  Future<StaffList> addStaff(String token, {required String name, required String role, required String pin}) async =>
      StaffList.fromJson(
        await _withFailover(
          (base) => _client.post(
            Uri.parse('$base/hub/staff'),
            headers: {'content-type': 'application/json', ..._bearer(token)},
            body: jsonEncode({'name': name, 'role': role, 'pin': pin}),
          ),
          timeout: const Duration(seconds: 15),
        ),
      );

  /// A person's name, role or PIN changed; what is left out stays as it is. In force at once.
  Future<StaffList> changeStaff(String token, String staffId, {String? name, String? role, String? pin}) async =>
      StaffList.fromJson(
        await _withFailover(
          (base) => _client.put(
            Uri.parse('$base/hub/staff/${Uri.encodeComponent(staffId)}'),
            headers: {'content-type': 'application/json', ..._bearer(token)},
            body: jsonEncode({'name': ?name, 'role': ?role, 'pin': ?pin}),
          ),
          timeout: const Duration(seconds: 15),
        ),
      );

  /// Somebody is taken off the staff: they sign in no more, and the hub forgets their tag and their face.
  Future<StaffList> removeStaff(String token, String staffId) async => StaffList.fromJson(
    await _withFailover(
      (base) => _client.delete(Uri.parse('$base/hub/staff/${Uri.encodeComponent(staffId)}'), headers: _bearer(token)),
      timeout: const Duration(seconds: 15),
    ),
  );

  /// Asks the one map service [via] (`geocodio`, `google`) how far [address] is from the restaurant, to try
  /// its key out: nothing remembered answers, and nothing is kept. Throws [ApiException] like
  /// [deliveryDistance].
  Future<Measured> tryMaps(String address, String via) async {
    final answer = await _post('/delivery/distance', {
      'address': address,
      'via': via,
    }, timeout: const Duration(seconds: 12));
    final measured = Measured.of(answer);
    if (measured == null) throw ApiException('no distance in the answer');
    return measured;
  }

  // The waitlist (docs/waitlist.md). ------------------------------------------------------------------------

  /// What a read of the host's book or the waitlist adds to its address to be told the bonus that is due
  /// each party (docs/points.md, "The bonus in the host's book"); [_bonus] is the same on a change, whose
  /// answer is the book or the list the host's screen then shows. A hub from before it takes no notice.
  static const _withBonus = {'bonus': 'true'};
  static const _bonus = '?bonus=true';

  /// Tonight's waitlist: who is waiting, in the order they came, and who went off the list earlier. The very
  /// same object as last time while nobody changed it. With no backend answering it is the list as it was
  /// last read. Null from a hub older than the waitlist.
  ///
  /// With [bonus], the hub also says the bonus that is due each party still waiting
  /// ([WaitParty.backDue], [WaitParty.firstDue]; docs/points.md, "The bonus in the host's book"). It
  /// looks each number up for that, so only the screen that shows it asks: the waitlist itself, and not
  /// the button that counts who waits.
  Future<Waitlist?> waitlist({bool bonus = false}) async {
    try {
      return await _repeated('/waitlist', Waitlist.fromJson, query: bonus ? _withBonus : null, remember: 'waitlist');
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// The wait the hub suggests telling a party that comes now, by how many they are, from how tonight's
  /// parties waited (docs/waitlist.md, "A suggested wait"). It is a help and never in the way: nothing from
  /// a hub older than it, and nothing where no hub answers soon.
  Future<WaitSuggestions> waitSuggestions() async {
    try {
      return WaitSuggestions.fromJson(await _get('/waitlist/suggest'));
    } on ApiException {
      return WaitSuggestions.none;
    }
  }

  static Map<String, dynamic> _party(String staffId, String name, int size, String phone, int? quoted, String note) => {
    'staff_id': staffId,
    'name': name,
    'size': size,
    'phone': phone,
    'quoted_minutes': quoted,
    'note': note,
  };

  /// [staffId] puts a party on the list, behind the ones already waiting. [quotedMinutes] is the wait they
  /// were told; null when no time was given. Answers the list as it stands, with the new [Waitlist.party].
  /// 422 with the hub's reason for what it does not take; 409 `too_many` with the list full.
  Future<Waitlist> addParty(
    String staffId, {
    required String name,
    required int size,
    String phone = '',
    int? quotedMinutes,
    String note = '',
  }) async =>
      Waitlist.fromJson(await _post('/waitlist$_bonus', _party(staffId, name, size, phone, quotedMinutes, note)));

  /// Puts right what a waiting party told the host. Its place on the list stays. 409 `not_waiting` for a
  /// party that went off the list meanwhile.
  Future<Waitlist> changeParty(
    String staffId,
    String partyId, {
    required String name,
    required int size,
    String phone = '',
    int? quotedMinutes,
    String note = '',
  }) async => Waitlist.fromJson(
    await _put('/waitlist/$partyId$_bonus', _party(staffId, name, size, phone, quotedMinutes, note)),
  );

  /// The party was told its table is ready; with [on] false, it was not after all.
  Future<Waitlist> partyCalled(String staffId, String partyId, {bool on = true}) async =>
      Waitlist.fromJson(await _post('/waitlist/$partyId/called$_bonus', {'staff_id': staffId, 'on': on}));

  /// The party sat down at [table]; [orderId] is the check opened for it. A party another screen sat first
  /// stays where that screen put it: [Waitlist.party] says where.
  Future<Waitlist> seatParty(String staffId, String partyId, {required String table, String orderId = ''}) async =>
      Waitlist.fromJson(
        await _post('/waitlist/$partyId/seat$_bonus', {'staff_id': staffId, 'table': table, 'order_id': orderId}),
      );

  /// The party went off the list without a table: [why] is `left` or `no_show`.
  Future<Waitlist> partyLeft(String staffId, String partyId, {String why = 'left'}) async =>
      Waitlist.fromJson(await _post('/waitlist/$partyId/left$_bonus', {'staff_id': staffId, 'why': why}));

  /// A party that went off the list tonight is put back where it stood.
  Future<Waitlist> partyBack(String staffId, String partyId) async =>
      Waitlist.fromJson(await _post('/waitlist/$partyId/back$_bonus', {'staff_id': staffId}));

  // The reservation book (docs/reservations.md). -------------------------------------------------------------

  /// A day's reservations ([day] as `2026-11-21`; the hub's today when null): the tables still booked, in
  /// the order of their times, the reservations that ended, and the days ahead that have any. The very same
  /// object as last time while nobody changed it. With no backend answering, today's book is the one last
  /// read. Null from a hub older than the book.
  ///
  /// With [bonus], the hub also says the bonus that is due each standing reservation of today
  /// ([Booking.backDue], [Booking.firstDue]; docs/points.md, "The bonus in the host's book"). It looks
  /// each number up for that, so only the book itself asks, and not the screens that count what is booked.
  Future<Book?> reservations({String? day, bool bonus = false}) async {
    try {
      return await _repeated(
        '/reservations',
        Book.fromJson,
        query: day == null && !bonus ? null : {'day': ?day, if (bonus) ..._withBonus},
        remember: day == null ? 'reservations' : null,
      );
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// The tables the customer at [phone] has booked, today and ahead, the soonest first: for a call about
  /// a reservation. Null when the number is too short to be a customer's, when nothing answers, and from a
  /// hub older than this: a screen then works as it did before.
  Future<CallerTables?> callerTables(String? phone) async {
    final digits = phoneDigits(phone);
    if (digits.length < customerDigits) return null;
    try {
      final json = await _get('/reservations/caller', query: {'phone': digits});
      final booked = json['booked'];
      if (booked is! List) return null;
      return (
        today: json['today'] as String? ?? '',
        booked: [
          for (final row in booked)
            if (row is Map) Booking.fromJson(row.cast<String, dynamic>()),
        ],
      );
    } on ApiException {
      return null;
    }
  }

  static Map<String, dynamic> _booking(
    String staffId,
    String name,
    int size,
    String day,
    String time,
    String phone,
    String note,
    String table,
  ) => {
    'staff_id': staffId,
    'name': name,
    'size': size,
    'day': day,
    'time': time,
    'phone': phone,
    'note': note,
    'table': table,
  };

  /// [staffId] books a table for [day] (`2026-11-21`, a day of service) at [time] (`18:30` on the
  /// restaurant's clock), holding [table] when one is named. Answers that day's book as it stands, with the
  /// new [Book.booking]. 422 with the hub's reason for what it does not take.
  Future<Book> addBooking(
    String staffId, {
    required String name,
    required int size,
    required String day,
    required String time,
    String phone = '',
    String note = '',
    String table = '',
  }) async =>
      Book.fromJson(await _post('/reservations$_bonus', _booking(staffId, name, size, day, time, phone, note, table)));

  /// Puts a standing reservation right. Answers the book of the day it is for now. 409 `not_booked` for
  /// one that sat down or was taken out of the book meanwhile.
  Future<Book> changeBooking(
    String staffId,
    String bookingId, {
    required String name,
    required int size,
    required String day,
    required String time,
    String phone = '',
    String note = '',
    String table = '',
  }) async => Book.fromJson(
    await _put('/reservations/$bookingId$_bonus', _booking(staffId, name, size, day, time, phone, note, table)),
  );

  /// The party of a reservation of today is here and waits for its table; with [on] false, it is not.
  Future<Book> bookingArrived(String staffId, String bookingId, {bool on = true}) async =>
      Book.fromJson(await _post('/reservations/$bookingId/arrived$_bonus', {'staff_id': staffId, 'on': on}));

  /// The party sat down at [table]; [orderId] is the check opened for it. A party another screen sat first
  /// stays where that screen put it: [Book.booking] says where.
  Future<Book> seatBooking(String staffId, String bookingId, {required String table, String orderId = ''}) async =>
      Book.fromJson(
        await _post('/reservations/$bookingId/seat$_bonus', {'staff_id': staffId, 'table': table, 'order_id': orderId}),
      );

  /// The reservation ended without a table: [why] is `cancelled` or `no_show`.
  Future<Book> cancelBooking(String staffId, String bookingId, {String why = 'cancelled'}) async =>
      Book.fromJson(await _post('/reservations/$bookingId/cancel$_bonus', {'staff_id': staffId, 'why': why}));

  /// A reservation that ended stands in the book again, for the time it had.
  Future<Book> bookingBack(String staffId, String bookingId) async =>
      Book.fromJson(await _post('/reservations/$bookingId/back$_bonus', {'staff_id': staffId}));

  // A check's history (docs/check-history.md). ---------------------------------------------------------------

  /// Everything that happened to one check, oldest first (manager token): who did what, at which screen and
  /// when. 404 with `unknown_id` for a check the hub has never heard of, and a plain 404 from a hub older
  /// than the history.
  Future<CheckHistory> checkHistory(String token, String orderId) async =>
      CheckHistory.fromJson(await _get('/orders/$orderId/history', headers: _bearer(token)));

  /// The picture taken with a step (a JPEG), as long as the hub keeps it; null once it is gone, or while no
  /// hub answers. Read with the session the history itself was read with ([token]).
  Future<Uint8List?> eventPhoto(String token, String photoId) async {
    try {
      final response = await _send(
        (base) => _client.get(Uri.parse('$base/events/photos/$photoId'), headers: _bearer(token)),
      );
      return response.statusCode == 200 && response.bodyBytes.isNotEmpty ? response.bodyBytes : null;
    } on ApiException {
      return null;
    }
  }

  // Conversations by text with customers (docs/text-inbox.md). ------------------------------------------------

  /// How many conversations hold a text nobody has opened, for a button's badge, and whether the hub has a
  /// Twilio account at all. Null where there is nothing to show: a hub older than the conversations, a
  /// person who may not read them, or no hub answering.
  Future<TextsUnread?> textsUnread(String staffId) async {
    try {
      return TextsUnread.fromJson(await _get('/texts/unread', query: {'staff_id': staffId}));
    } on ApiException {
      return null;
    }
  }

  /// The conversations, the one with the newest text first; [q] narrows them to the ones that hold every
  /// word of it in the name, the number or a text. 403 `not_allowed` for somebody who may not read them,
  /// 404 from a hub older than the conversations.
  Future<TextInbox> texts(String staffId, {String q = ''}) async =>
      TextInbox.fromJson(await _get('/texts', query: {'staff_id': staffId, if (q.trim().isNotEmpty) 'q': q.trim()}));

  /// One conversation: its newest hundred texts the oldest first, or the hundred before [beforeMs]; with
  /// [limit], no more than that many (an order's Text button wants the newest one alone).
  Future<TextPage> textsWith(String staffId, String phone, {int? beforeMs, int? limit}) async => TextPage.fromJson(
    await _get(
      '/texts/with/${Uri.encodeComponent(phone)}',
      query: {
        'staff_id': staffId,
        if (beforeMs != null) 'before_ms': '$beforeMs',
        if (limit != null) 'limit': '$limit',
      },
    ),
  );

  /// Sends a text to a customer. [id] is this screen's own name for it, so a tap sent twice is one text;
  /// [name] is what the screen knows the customer by. [pictures] go with it (JPEG, PNG or GIF, as many and
  /// as heavy as the hub's `send` says); with a picture the words may be empty. The answer is the text,
  /// `waiting`: what becomes of it is told on the change feed. 409 `no_service` without a Twilio account,
  /// 409 `stopped` for a customer who answered STOP, 409 `no_way` for a picture on a hub Twilio cannot
  /// fetch it from, 422 `no_number`, `no_text`, `too_long`, `too_many`, `too_big`, `bad_picture`.
  Future<TextMessage> sendText(
    String staffId,
    String phone, {
    required String body,
    required String id,
    String name = '',
    String device = '',
    List<Uint8List> pictures = const [],
  }) async => TextMessage.fromJson(
    await _post(
      '/texts/with/${Uri.encodeComponent(phone)}',
      {
        'staff_id': staffId,
        'body': body,
        'device': device,
        'id': id,
        'name': name,
        if (pictures.isNotEmpty) 'pictures': [for (final picture in pictures) base64Encode(picture)],
      },
      // pictures are a few megabytes over the restaurant's own network
      timeout: Duration(seconds: pictures.isEmpty ? 6 : 30),
      // [id] makes a second tap one text on the hub that has the first; another hub would send it again
      once: true,
    ),
  );

  /// The conversation was opened: what the customer wrote in it is read, for everybody.
  Future<void> textsRead(String staffId, String phone) =>
      _post('/texts/with/${Uri.encodeComponent(phone)}/read', {'staff_id': staffId});

  /// A picture a text carries. The hub fetches it from Twilio the first time somebody looks, which can take
  /// a few seconds. Null when it cannot be had.
  Future<Uint8List?> textPicture(String staffId, String textId, int n) async {
    try {
      final response = await _send(
        (base) => _client.get(
          Uri.parse('$base/texts/picture/${Uri.encodeComponent(textId)}/$n')
              .replace(queryParameters: {'staff_id': staffId}),
        ),
        timeout: const Duration(seconds: 20),
      );
      return response.statusCode == 200 && response.bodyBytes.isNotEmpty ? response.bodyBytes : null;
    } on ApiException {
      return null;
    }
  }

  /// A file of a text as the hub makes it for a screen (docs/text-inbox.md, "What a text can carry"): [as]
  /// is `sound` (an MP3), `video` (an MP4), `still` (a JPEG of a video), `page` (a JPEG of a PDF's [page],
  /// the first is 1) or `map` (the small map of a place that came as a contact card). The hub makes it the
  /// first time somebody asks, which takes seconds for a voice clip and longer for a video, and keeps it.
  /// Null when it cannot be had: a file the hub cannot read, a hub without the program for it or from
  /// before all this, or no hub answering. Asked of one hub and no other: a second would make it again.
  Future<Uint8List?> textFile(String staffId, String textId, int n, {required String as, int page = 1}) async {
    try {
      final response = await _send(
        (base) => _client.get(
          Uri.parse('$base/texts/picture/${Uri.encodeComponent(textId)}/$n')
              .replace(queryParameters: {'staff_id': staffId, 'as': as, if (as == 'page') 'page': '$page'}),
        ),
        // a video is made playable before it is handed over
        timeout: Duration(seconds: as == 'video' ? 120 : 60),
        once: true,
      );
      final type = response.headers['content-type'] ?? '';
      // a hub from before all this hands the file over as it came, whatever was asked: that is not it
      final made = type.startsWith(as == 'sound' ? 'audio/mpeg' : (as == 'video' ? 'video/mp4' : 'image/jpeg'));
      return response.statusCode == 200 && made && response.bodyBytes.isNotEmpty ? response.bodyBytes : null;
    } on ApiException {
      return null;
    }
  }

  /// What a file of a text that is no picture is, read by the hub: a sound or a video and how long, a
  /// contact, a place, an invitation, words, a PDF's pages. A [TextCard.unread] for one the hub cannot read
  /// (with the hub's words where it said why: no program for it), and from a hub from before the cards;
  /// one marked [TextCard.again] where the hub was only busy. Null while no hub answers: whoever asks may
  /// ask again.
  Future<TextCard?> textCard(String staffId, String textId, int n) async {
    try {
      final response = await _send(
        (base) => _client.get(
          Uri.parse('$base/texts/card/${Uri.encodeComponent(textId)}/$n')
              .replace(queryParameters: {'staff_id': staffId}),
        ),
        timeout: const Duration(seconds: 30), // the hub fetches the file from Twilio first
        once: true,
      );
      if (response.statusCode >= 400) {
        final refused = _refused(response);
        // busy with other files: that passes, so whoever asks may ask again
        final busy = refused.detail?['error'] == 'busy';
        return TextCard.unread(refused.detail?['message'] as String? ?? '', busy);
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return decoded is Map ? TextCard.fromJson(decoded.cast<String, dynamic>()) : const TextCard.unread();
    } on ApiException {
      return null;
    } on FormatException {
      return const TextCard.unread();
    }
  }

  /// What the link number [n] of a text leads to, as the hub found it: a video, a place or a page.
  /// [LinkPreview.none] for a link the hub can show nothing of, where the location turned previews off, and
  /// from a hub from before previews. Null while no hub answers. The hub looks the first time somebody
  /// asks, on the internet, which takes seconds; asked of one hub and no other.
  Future<LinkPreview?> textLink(String staffId, String textId, int n) async {
    try {
      final response = await _send(
        (base) => _client.get(
          Uri.parse('$base/texts/link/${Uri.encodeComponent(textId)}/$n')
              .replace(queryParameters: {'staff_id': staffId}),
        ),
        timeout: const Duration(seconds: 30),
        once: true,
      );
      if (response.statusCode >= 400) return LinkPreview.none;
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return decoded is Map ? LinkPreview.fromJson(decoded.cast<String, dynamic>()) : LinkPreview.none;
    } on ApiException {
      return null;
    } on FormatException {
      return LinkPreview.none;
    }
  }

  /// The picture that goes with a link (a JPEG): a video's still, a page's picture, a place's small map.
  /// Null when there is none.
  Future<Uint8List?> textLinkImage(String staffId, String textId, int n) async {
    try {
      final response = await _send(
        (base) => _client.get(
          Uri.parse('$base/texts/link/${Uri.encodeComponent(textId)}/$n/image')
              .replace(queryParameters: {'staff_id': staffId}),
        ),
        timeout: const Duration(seconds: 30),
        once: true,
      );
      final type = response.headers['content-type'] ?? '';
      return response.statusCode == 200 && type.startsWith('image/') && response.bodyBytes.isNotEmpty
          ? response.bodyBytes
          : null;
    } on ApiException {
      return null;
    }
  }

  /// Whether the hub looks at the links in a text for a preview, and whether it draws a place's small map
  /// (docs/text-inbox.md, "Links in a text"), for the screen that sets them: null from a hub older than
  /// the setting.
  Future<TextPreviews?> textPreviewsSetting() async {
    try {
      return TextPreviews.fromJson(await _get('/settings/text_previews'));
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) says whether the hub looks at links and draws maps.
  Future<TextPreviews> saveTextPreviews(String token, TextPreviews previews) async => TextPreviews.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/text_previews'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'links': previews.links, 'maps': previews.maps}),
      ),
    ),
  );

  // An order's recorded calls (docs/call-recordings.md). -----------------------------------------------------

  /// Whether the hub reads a phone server's recordings, as it last said with an order's calls; false until
  /// it has said. An order's screen keeps a place for its calls from its first frame by it, so that the
  /// first recording moves nothing when it comes (docs/nothing-shifts.md).
  bool recordsCalls = false;

  /// The recorded calls that go with an order, oldest first. None from a hub older than call recordings.
  /// Null while it cannot be said: no hub answers, or none has heard of the order yet (it was only just
  /// rung in), so whoever asks may ask again.
  Future<OrderCalls?> orderCalls(String orderId) async {
    try {
      final calls = OrderCalls.fromJson(await _get('/orders/$orderId/calls'));
      recordsCalls = calls.linked;
      return calls;
    } on ApiException catch (err) {
      if (err.status == 404 && err.detail?['error'] != 'unknown_id') return OrderCalls.none;
      return null;
    }
  }

  /// One of the order's calls as an MP3, with the session of somebody who may listen ([token]). 401 for a
  /// session whose hour is over, 403 for one that may not listen, 404 `gone` for a recording the phone
  /// server no longer has, 424 while the phone server does not answer the hub.
  Future<Uint8List> callAudio(String token, String orderId, String callId) async {
    final response = await _send(
      (base) => _client.get(Uri.parse('$base/orders/$orderId/calls/$callId/audio'), headers: _bearer(token)),
      timeout: const Duration(seconds: 60), // a long call is fetched from the phone server first
    );
    if (response.statusCode >= 400) throw _refused(response);
    return response.bodyBytes;
  }

  // The day's report (docs/day-report.md). ------------------------------------------------------------------

  /// The day's report (manager token) for [day], named as the hub names a day ("2026-11-16"); without one,
  /// the day of service that is running. 404 from a hub older than the report.
  Future<DayReport> dayReport(String token, {String? day}) async =>
      DayReport.fromJson(await _get('/reports/day', query: {'day': ?day}, headers: _bearer(token)));

  /// Today so far beside the same weekday a week ago (docs/today.md), with the token of somebody who may
  /// see the reports. 404 from a hub older than it.
  Future<TodayReport> today(String token) async =>
      TodayReport.fromJson(await _get('/reports/today', headers: _bearer(token)));

  /// The sales of the days [from] to [to] (manager token), each named as the hub names a day
  /// ("2026-11-16"), and of as many days whole weeks earlier to hold beside them (docs/sales-report.md);
  /// without either, the day of service that is running. The first reading of many days takes the hub some
  /// seconds, so this waits far longer than other calls. 404 from a hub older than the report, 422 with a
  /// `message` for a span the hub will not add up.
  Future<SalesReport> salesReport(String token, {String? from, String? to}) async => SalesReport.fromJson(
    await _get(
      '/reports/sales',
      query: {'from': ?from, 'to': ?to},
      headers: _bearer(token),
      timeout: const Duration(seconds: 90),
    ),
  );

  /// The days [from] to [to] as a table for a spreadsheet (manager token): a line a day and a line of totals
  /// (docs/sales-report.md, "For the accountant"). The days are asked as [salesReport] asks them, and it
  /// waits as long: the same checks are read. 404 from a hub older than the table.
  Future<SalesSheet> salesSheet(String token, {String? from, String? to}) async => SalesSheet.fromJson(
    await _get(
      '/reports/sales/sheet',
      query: {'from': ?from, 'to': ?to},
      headers: _bearer(token),
      timeout: const Duration(seconds: 90),
    ),
  );

  /// The dishes sold in a span of days and in as many days whole weeks earlier (manager token), each with its
  /// sizes and options (docs/dishes-sold.md). The days are asked as [salesReport] asks them, and it waits as
  /// long: the same checks are read. 404 from a hub older than the list.
  Future<DishesReport> dishesReport(String token, {String? from, String? to}) async => DishesReport.fromJson(
    await _get(
      '/reports/dishes',
      query: {'from': ?from, 'to': ?to},
      headers: _bearer(token),
      timeout: const Duration(seconds: 90),
    ),
  );

  /// How long the kitchen took in a span of days, and in as many days whole weeks earlier (manager token):
  /// its tickets as the kitchen screens marked them, by station, hour, day and dish (docs/kitchen-times.md).
  /// The days are asked as [salesReport] asks them, and it waits as long. 404 from a hub older than it.
  Future<KitchenTimes> kitchenTimes(String token, {String? from, String? to}) async => KitchenTimes.fromJson(
    await _get(
      '/reports/kitchen',
      query: {'from': ?from, 'to': ?to},
      headers: _bearer(token),
      timeout: const Duration(seconds: 90),
    ),
  );

  /// The suggestions taken in a span of days (manager token): the dishes added from the tray "Goes with ..."
  /// under the dish each went with, and who rang them in (docs/goes-with.md). The days are asked as
  /// [salesReport] asks them, and it waits as long: the same checks are read. 404 from a hub older than it.
  Future<SuggestionsReport> suggestionsReport(String token, {String? from, String? to}) async =>
      SuggestionsReport.fromJson(
        await _get(
          '/reports/suggestions',
          query: {'from': ?from, 'to': ?to},
          headers: _bearer(token),
          timeout: const Duration(seconds: 90),
        ),
      );

  /// The guest list (manager token): every customer who ordered with a phone number in the last year, with
  /// how often they came, what they spent and what they order most (docs/guest-list.md). A year of orders
  /// is read, so it waits as long as [salesReport]. 404 from a hub older than the list.
  Future<GuestsReport> guestsReport(String token) async => GuestsReport.fromJson(
    await _get('/reports/guests', headers: _bearer(token), timeout: const Duration(seconds: 90)),
  );

  /// One guest of the list read closely (manager token): more of their favourite dishes and their latest
  /// visits. 404 `no_guest` for a number with no visit in the year that carries no tag.
  Future<GuestDetail> guestDetail(String token, String phone) async => GuestDetail.fromJson(
    await _get('/reports/guests/${phoneDigits(phone)}', headers: _bearer(token), timeout: const Duration(seconds: 30)),
  );

  /// A manager gives the guest at this number points ([points] more than nothing) or takes some away
  /// (less), by hand, with why (docs/points.md, "By hand"). [pin] is the manager's, typed for this one
  /// change at this [device]: no session stands in for it, and the hub keeps the change under their name.
  /// [id] is this screen's name for the change, so one the hub was sent twice is made once. The answer is
  /// the guest read closely, as the list has them now. 401 for a PIN nobody has, 403 for one that is no
  /// manager's, 423 after too many tries, and for what cannot be done the hub's own sentence.
  Future<GuestDetail> changePoints(
    String phone, {
    required int points,
    required String reason,
    required String pin,
    required String device,
    required String id,
  }) async => GuestDetail.fromJson(
    await _post('/reports/guests/${phoneDigits(phone)}/points', {
      'points': points,
      'reason': reason,
      'pin': pin,
      'device': device,
      'id': id,
    }, timeout: const Duration(seconds: 30)),
  );

  /// Every change the managers made to a guest's points by hand in the year the guest list reads, the
  /// newest first (token of whoever may read the guest list). Null from a hub that takes none.
  Future<HandChanges?> pointsByHand(String token) async {
    try {
      return HandChanges.fromJson(
        await _get('/reports/guests/points', headers: _bearer(token), timeout: const Duration(seconds: 30)),
      );
    } on ApiException catch (err) {
      // an older hub takes "points" for a guest's number, and has no such guest
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// The checks of the year that wait for who paid (token of whoever may read the guest list): several
  /// guests sat on them and nobody said which of them pays, so their money counts for no guest. The newest
  /// first, each with its guests (docs/guest-list.md, "Who paid, said afterwards").
  Future<List<PaidCheck>> waitingChecks(String token) async {
    final json = await _get('/reports/guests/payers', headers: _bearer(token), timeout: const Duration(seconds: 90));
    return [
      if (json['checks'] is List)
        for (final row in json['checks'] as List)
          if (row is Map) PaidCheck.fromJson(row.cast<String, dynamic>()),
    ];
  }

  /// One check with every guest of it and which of them its money counts for, whether it waits or not
  /// (same token). 404 `no_check` for a check that is no visit of the year or has no guest the hub noted.
  Future<PaidCheck> paidCheck(String token, String orderId) async => PaidCheck.fromJson(
    await _get('/reports/guests/payers/$orderId', headers: _bearer(token), timeout: const Duration(seconds: 30)),
  );

  /// Says, afterwards, which guest paid this check ([pays] false takes the word back): its money counts
  /// for that guest in the guest list and for no other. [guest] is the [PaidGuest.key] the hub gave. It is
  /// the word a tap on the check says, said by whoever may read the guest list (the name behind the
  /// token is kept with it). It takes no money and nothing is written on the check. Hands back the check
  /// as it stands now.
  Future<PaidCheck> sayPaid(String token, String orderId, String guest, {required bool pays}) async =>
      PaidCheck.fromJson(
        await _post('/reports/guests/payers/$orderId', {'guest': guest, 'pays': pays}, headers: _bearer(token)),
      );

  /// What the box that tags a guest needs where the guest list was not read, at a reservation or a party on
  /// the waitlist (token of whoever may read the guest list): the tags on offer, what they are held to, and
  /// the tags this number carries now. The number need not have ordered. Null from a hub older than this.
  Future<TagBox?> tagBox(String token, String phone) async {
    try {
      return TagBox.fromJson(
        await _get('/reports/guests/tags', query: {'phone': phoneDigits(phone)}, headers: _bearer(token)),
      );
    } on ApiException catch (err) {
      // an older hub takes "tags" for a guest's number and knows none (404)
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// Whoever may read the guest list (token) keeps the [note] and the [tags] of the guest at this number:
  /// either or both; one left out stays as it is, an empty one is taken off. Hands back both as the hub
  /// keeps them now, each with who wrote it and when. 422 with a `message` for tags the hub will not keep;
  /// 404 or 405 from a hub older than tags. [name] is what the guest is called where they are tagged (their
  /// reservation, their party): the hub keeps it with the tags, so the guest list can call a number that
  /// never ordered something. A hub older than that takes no notice of it.
  Future<GuestKept> keepGuest(String token, String phone, {String? note, List<String>? tags, String? name}) async =>
      GuestKept.fromJson(
        await _withFailover(
          (base) => _client.put(
            Uri.parse('$base/reports/guests/${phoneDigits(phone)}'),
            headers: {'content-type': 'application/json', ..._bearer(token)},
            body: jsonEncode({'note': ?note, 'tags': ?tags, 'name': ?name}),
          ),
        ),
      );

  /// Prints the day's report (manager token) at [printer] (the one this screen keeps for its bills, by id)
  /// or, without one, where the location's bills print. Returns the name of the printer it was sent to.
  /// 409 with a `message` when the location has no printer.
  Future<String> printDay(String token, {String? day, String? printer}) async => _printedAt(
    await _post(
      '/reports/day/print',
      {'day': ?day, 'printer': ?printer},
      headers: _bearer(token),
      timeout: const Duration(seconds: 6),
      once: true,
    ),
  );

  /// The tax rates from the last check any backend priced, as an empty estimated check: what a screen with
  /// no backend works a new check's tax from. Null until a check has been read on this device.
  Check? get savedTaxes => savedTaxesFor(null);

  /// The same for an order of one kind ([Order.orderType]): the rates of the last check of that kind read on
  /// this device, and those of the last check read, whatever its kind, where none of that kind was.
  Check? savedTaxesFor(String? orderType) {
    final last = cache?.peek('taxes');
    if (last == null) return null;
    final kinds = last['by_type'];
    final ofKind = kinds is Map ? kinds[orderType] : null;
    final json = ofKind is Map ? ofKind.cast<String, dynamic>() : last;
    return Check(
      lines: const [],
      subtotal: '0.00',
      taxLines: (json['tax_lines'] as List? ?? const [])
          .map((t) => TaxLine.fromJson(t as Map<String, dynamic>))
          .toList(),
      tax: '0.00',
      taxRatePct: json['tax_rate_pct'] as String? ?? '',
      total: '0.00',
      estimated: true,
      taxTable: TaxTable.of(json['tax_table']),
    );
  }

  /// The menus open now on this channel, in the given language, and the revision they were read at; the
  /// last ones read when nothing answers.
  Future<(int, List<Menu>)> menus({String channel = 'pos', String locale = 'en'}) => _repeated(
    '/menu',
    query: {'channel': channel, 'locale': locale},
    remember: 'menu:$channel:$locale',
    (json) => (
      json['revision'] as int? ?? 0,
      (json['menus'] as List).map((m) => Menu.fromJson(m as Map<String, dynamic>)).toList(),
    ),
  );

  /// Moves whenever a manager saves the menu: a screen showing the menu reloads when it does.
  Future<int> menuRevision() async => (await _get('/menu/revision'))['revision'] as int? ?? 0;

  /// A dish's sizes and choices; the saved ones when nothing answers (any size of the dish, if this entry
  /// was never read: the backend prices the line for real once it is back).
  Future<ItemDetail> item(String itemId, {String? entryId, String locale = 'en'}) async {
    final name = _itemName(itemId, entryId, locale);
    try {
      return await _repeated(
        '/menu/items/$itemId',
        ItemDetail.fromJson,
        query: {'entry': ?entryId, 'locale': locale},
        remember: name,
      );
    } on ApiException catch (err) {
      if (err.status != null || cache == null) rethrow;
      final any = cache!.names('item:$itemId|').firstOrNull;
      final saved = any == null ? null : await cache!.get(any);
      if (saved == null) rethrow;
      return ItemDetail.fromJson(saved);
    }
  }

  /// Saves every dish's sizes and choices, in one read, so a dish can still be configured when no backend
  /// answers: once per menu [revision] per device, since the cache keeps the revision whose dishes it has,
  /// however many screens ask (one read at a time; a second screen asking meanwhile gets the same read).
  /// With this menu that is 559 dishes and over ten megabytes, so the answer is split and encoded off the
  /// UI thread, and nothing is downloaded at all when the dishes of this revision are already here. Returns
  /// how many were saved; nothing without a cache.
  Future<int> prefetchItems({required int revision, String channel = 'pos', String locale = 'en'}) {
    final cache = this.cache;
    if (cache == null || cache.itemsRevision(channel: channel, locale: locale) == revision) return Future.value(0);
    return _prefetching ??= _prefetchItems(cache, channel, locale).whenComplete(() => _prefetching = null);
  }

  Future<int>? _prefetching;

  Future<int> _prefetchItems(ReadCache cache, String channel, String locale) async {
    final body = await _getText(
      '/menu/items',
      query: {'channel': channel, 'locale': locale},
      timeout: const Duration(seconds: 15),
    );
    final (int, Map<String, String>) split;
    try {
      split = await compute(splitItems, (body, locale));
    } on FormatException catch (err) {
      throw ApiException('unreadable answer: $err');
    }
    final (revision, items) = split;
    // A disk that takes no write: none kept, and the next load asks again.
    final kept = await cache.saveItems(items, revision: revision, channel: channel, locale: locale);
    return kept ? items.length : 0;
  }

  static String _itemName(String itemId, String? entryId, String locale) => 'item:$itemId|${entryId ?? ''}:$locale';

  /// The last answer of each read a screen repeats: the name the backend gave it (its `ETag`) and what it
  /// was parsed into. The most recently used [_keep] are kept (each open check is two of them).
  final _answers = <String, (String, Object)>{};
  static const _keep = 64;

  /// The answer to the repeated read of [path] as this device last had it, without asking anybody: null
  /// until it was read since the app started, and from a backend that names no answers.
  T? _held<T extends Object>(String path) => switch (_answers[path]) {
    (_, final T value) => value,
    _ => null,
  };

  // What the home screen starts from when somebody signs in: the answers the last person at this screen
  // had, so that the buttons and marks that follow from them are there from its first frame and do not pop
  // in, moving their neighbours, when the hub answers a moment later (docs/nothing-shifts.md). Each is read
  // again at once as before; none of them is anything only the last person was allowed to see.

  /// The staff as last read ([staff]).
  Roster? get staffHeld => _held('/staff');

  /// The quote times and the rush as last read ([quotes]).
  Quotes? get quotesHeld => _held('/settings/quotes');

  /// The waitlist as last read ([waitlist]).
  Waitlist? get waitlistHeld => _held('/waitlist');

  /// Today's reservation book as last read ([reservations]).
  Book? get reservationsHeld => _held('/reservations');

  /// How the online orders were doing when last read ([onlineStatus]).
  OnlineStatus? get onlineStatusHeld => _held('/online/status');

  /// Shipday's picture as last read ([shipday]).
  ShipdayBoard? get shipdayHeld => _held('/shipday');

  /// A read a screen repeats, parsed by [parse]. The request names the answer this device already has
  /// (`If-None-Match`); a backend with nothing newer answers 304 with no body, and the object parsed last
  /// time comes back as it is: nothing is downloaded, decoded, parsed or saved, and the caller can tell by
  /// [identical] that nothing changed. A backend that names nothing (one older than 2026-11-12) is simply
  /// read in full every time, as before.
  ///
  /// A new answer goes to [fresh] first. With [remember], it is also saved under that name in the
  /// [ReadCache], as the text it came as, and read back from there when no backend answers (a backend that
  /// answers and refuses is not papered over: the saved answer would be wrong).
  Future<T> _repeated<T extends Object>(
    String path,
    T Function(Map<String, dynamic> json) parse, {
    Map<String, String>? query,
    String? remember,
    Future<void> Function(Map<String, dynamic> json)? fresh,
  }) async {
    final key = query == null || query.isEmpty ? path : '$path?${Uri(queryParameters: query).query}';
    final had = _answers[key];
    final http.Response response;
    try {
      response = await _send(
        (base) => _client.get(
          Uri.parse('$base$path').replace(queryParameters: query),
          headers: had == null ? null : {'if-none-match': had.$1},
        ),
      );
    } on ApiException {
      final saved = remember == null ? null : await cache?.get(remember);
      if (saved == null) rethrow;
      return parse(saved);
    }
    if (response.statusCode == 304 && had != null && had.$2 is T) {
      _answers
        ..remove(key)
        ..[key] = had; // used last: the last to go
      if (remember != null) await cache?.touch(remember); // still what a backend says: the saved copy is as new
      return had.$2 as T;
    }
    if (response.statusCode >= 400) throw _refused(response);
    final Map<String, dynamic> json;
    try {
      json = jsonDecode(response.body) as Map<String, dynamic>;
    } on FormatException catch (err) {
      throw ApiException('unreadable answer: $err');
    }
    await fresh?.call(json);
    if (remember != null) await cache?.putText(remember, response.body);
    final value = parse(json);
    final etag = response.headers['etag'];
    _answers.remove(key);
    if (etag != null) {
      _answers[key] = (etag, value);
      if (_answers.length > _keep) _answers.remove(_answers.keys.first);
    }
    return value;
  }

  /// The backend's price for a configured line, before it is added.
  Future<Priced> price(LineRequest request) async => Priced.fromJson(await _post('/menu/price', request.toJson()));

  /// Who this PIN belongs to; 401 for a wrong PIN, 423 while the device is locked out.
  Future<Map<String, dynamic>> signIn({required String device, String? pin, String? tagUid}) =>
      _post('/signin', {'device': device, 'pin': ?pin, 'tag_uid': ?tagUid});

  /// Stores an event photo; sending the same photo twice is harmless.
  Future<Map<String, dynamic>> putPhoto(Map<String, dynamic> photo) => _post('/events/photos', photo);

  // Face sign-in: frames off the camera go to the hub, which knows the faces. ---------------------------

  /// Whether this location signs staff in by face, whether the hub has its models and how many are enrolled.
  Future<FaceStatus> faceStatus() async => FaceStatus.fromJson(await _get('/faces/status'));

  /// One frame off this screen's camera: whether a face is in it and, once the hub is sure of the person, who
  /// it is, in the shape a PIN sign-in answers. With [current] (who is signed in here) the hub says `same`
  /// while that person is the one at the screen and names only someone else.
  Future<FaceFrame> faceFrame({required String device, required Uint8List jpeg, String? current}) async =>
      FaceFrame.fromJson(
        await _post('/signin/face', {'device': device, 'jpeg_b64': base64Encode(jpeg), 'current': ?current}),
      );

  /// The location's hands-free switching (faces and tags alike).
  Future<HandsFree> handsFree() async => HandsFree.fromJson(await _get('/settings/presence'));

  /// A manager (token from [adminSession]) sets the hands-free switching for every terminal.
  Future<HandsFree> saveHandsFree(String token, HandsFree setting) async => HandsFree.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/presence'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(setting.toJson()),
      ),
    ),
  );

  /// Makes a tag, as the reader typed it, a staff member's (manager token): the last characters of its id as
  /// the hub keeps it. 409 when it is someone else's, with their name in `detail.name`.
  Future<String> setTag(String token, String staffId, {required String tagUid, String? device}) async {
    final json = await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/admin/staff/$staffId/tag'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'tag_uid': tagUid, 'device': ?device}),
      ),
    );
    return (json['tag'] as Map<String, dynamic>?)?['ends'] as String? ?? '';
  }

  /// Forgets a staff member's tag (manager token).
  Future<int> forgetTag(String token, String staffId) async =>
      ((await _withFailover(
                (base) => _client.delete(Uri.parse('$base/admin/staff/$staffId/tag'), headers: _bearer(token)),
              ))['removed']
              as num?)
          ?.toInt() ??
      0;

  /// Whether the location signs staff in by face (the manager's switch).
  Future<bool> faceSetting() async => (await _get('/settings/faces'))['enabled'] as bool? ?? false;

  /// A manager (token from [adminSession]) switches face sign-in on or off for every terminal.
  Future<bool> saveFaceSetting(String token, {required bool enabled}) async =>
      (await _withFailover(
            (base) => _client.put(
              Uri.parse('$base/settings/faces'),
              headers: {'content-type': 'application/json', ..._bearer(token)},
              body: jsonEncode({'enabled': enabled}),
            ),
          ))['enabled']
          as bool? ??
      false;

  /// The staff by name, each with their face enrollment (manager token).
  Future<List<StaffEntry>> adminStaff(String token) async => [
    for (final entry in (await _get('/admin/staff', headers: _bearer(token)))['staff'] as List? ?? const [])
      StaffEntry.fromJson(entry as Map<String, dynamic>),
  ];

  /// One view of a staff member for their enrollment (manager token); [replace] on the first view of a fresh
  /// enrollment drops the views kept before.
  Future<EnrollStep> enrollFace(
    String token,
    String staffId, {
    required String device,
    required Uint8List jpeg,
    bool replace = false,
  }) async => EnrollStep.fromJson(
    await _post(
      '/admin/staff/$staffId/face/samples',
      {'device': device, 'jpeg_b64': base64Encode(jpeg), 'replace': replace},
      headers: _bearer(token),
      timeout: const Duration(seconds: 10),
    ),
  );

  /// Forgets a staff member's face (manager token); they sign in by PIN until enrolled again.
  Future<int> forgetFace(String token, String staffId) async =>
      ((await _withFailover(
                (base) => _client.delete(Uri.parse('$base/admin/staff/$staffId/face'), headers: _bearer(token)),
              ))['removed']
              as num?)
          ?.toInt() ??
      0;

  /// Saves what a staff member set for themselves (text size, contrast, language), for every device.
  Future<Map<String, dynamic>> putPreferences(String staffId, Map<String, dynamic> prefs) =>
      _put('/staff/$staffId/preferences', prefs);

  /// Appends operations; returns the op ids the backend had not seen before and the ones it refused
  /// (a line the menu would not sell), each with the reason.
  Future<AppendResult> appendOps(String orderId, List<Map<String, dynamic>> ops) async {
    final json = await _post('/orders/$orderId/ops', ops);
    return AppendResult(
      accepted: List<String>.from(json['accepted'] as List),
      refused: {
        for (final r in json['refused'] as List? ?? const [])
          (r as Map<String, dynamic>)['op_id'] as String: [
            for (final p in r['problems'] as List? ?? const []) (p as Map<String, dynamic>)['message'] as String? ?? '',
          ].join('; '),
      },
    );
  }

  /// The printers the backend knows: name, address, dialect.
  Future<List<Map<String, dynamic>>> printers() async =>
      ((await _get('/print/printers'))['printers'] as List).cast<Map<String, dynamic>>();

  /// One queued print job for a printer in `printers`, with its bytes, or null when there is none.
  Future<Map<String, dynamic>?> claimPrintJob({required String relay, required List<String> printers}) async =>
      (await _post('/print/jobs/claim', {'relay': relay, 'printers': printers}))['job'] as Map<String, dynamic>?;

  Future<void> printJobDone(String jobId, {required String by}) => _post('/print/jobs/$jobId/done', {'by': by});

  Future<void> printJobFailed(String jobId, {required String by, required String error}) =>
      _post('/print/jobs/$jobId/failed', {'by': by, 'error': error});

  Future<Map<String, dynamic>> testPrint(String printer) => _post('/print/test', {'printer': printer}, once: true);

  /// A page of the print log, newest first (manager token): every paper the hub made, where it went and
  /// how that ended. [printer] keeps the prints made for one printer (its id), [trouble] the ones to look
  /// at (not printed, a try failed, printed at another printer), [type] the ones of one type (one of the
  /// page's [PrintLogPage.types]) and [q] the ones that have these words, in their line of the log or on
  /// their paper; [before] is the page before's [PrintLogPage.next]. Null from a hub older than the log; a
  /// hub older than the types answers with no [PrintLogPage.types] and reads neither [type] nor [q].
  Future<PrintLogPage?> printLog(
    String token, {
    String? printer,
    bool trouble = false,
    String? type,
    String? q,
    String? before,
    int limit = 50,
  }) async {
    try {
      return PrintLogPage.fromJson(
        await _get(
          '/print/log',
          query: {
            'printer': ?printer,
            if (trouble) 'only': 'trouble',
            'type': ?type,
            if (q != null && q.isNotEmpty) 'q': q,
            'before': ?before,
            'limit': '$limit',
          },
          headers: _bearer(token),
          timeout: const Duration(seconds: 6),
        ),
      );
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// One print of the log with its paper as it came out, for the screen to draw (manager token). 404 for a
  /// print the log no longer has.
  Future<PrintPaper> printPaper(String token, String job) async => PrintPaper.fromJson(
    await _get('/print/log/paper', query: {'job': job}, headers: _bearer(token), timeout: const Duration(seconds: 6)),
  );

  /// Prints a paper of the log again, headed REPRINT, at the printer it was made for or at [printer] (an
  /// id); the hub writes down who asked (manager token). Returns the new print. 404 for a print the log no
  /// longer has; 409 `no_printer` when there is no printer to print it at, with the hub's words for it.
  Future<PrintEntry> reprint(String token, String job, {String? printer}) async {
    final answer = await _post(
      '/print/log/reprint',
      {'job': job, 'printer': ?printer},
      headers: _bearer(token),
      timeout: const Duration(seconds: 6),
      once: true,
    );
    return PrintEntry.fromJson(((answer['print'] as Map?) ?? const <String, dynamic>{}).cast<String, dynamic>());
  }

  // Menu editor: a manager's PIN buys a token for an hour; every other call carries it. -----------------

  /// A token for the back office; 403 when the PIN's owner may not open it. With [power], when they may not
  /// do that one thing (docs/roles.md): a manager and an owner always may, and so may a role the location
  /// handed the power to. The answer says which `powers` its owner holds (a hub older than the table says
  /// nothing: there only a manager gets a token).
  Future<Map<String, dynamic>> adminSession({required String device, required String pin, String? power}) =>
      _post('/admin/session', {'device': device, 'pin': pin, 'power': ?power});

  /// Who may do what at this location, as this app last read it ([readPowers]); until then, and with a hub
  /// older than the table, the standard one: what the hub did before the table could be changed.
  final ValueNotifier<Powers> powers = ValueNotifier(Powers.standard);

  /// The location's table of who may do what, as the hub has it now; null from a hub older than the table.
  /// [powers] follows.
  Future<Powers?> powersTable() async {
    try {
      return powers.value = Powers.fromJson(await _get('/settings/powers'));
    } on ApiException catch (err) {
      if (err.status != 404) rethrow;
      powers.value = Powers.standard; // a hub older than the table does what the standard one says
      return null;
    }
  }

  /// Reads the location's table of who may do what into [powers]. With no backend answering it stays as it
  /// was last read: the hub weighs every step itself, so a table that is behind only shows an entry too
  /// many or too few.
  Future<Powers> readPowers() async {
    try {
      await powersTable();
    } on ApiException {
      // keeps what it has
    }
    return powers.value;
  }

  /// A manager or an owner (token from [adminSession]) hands powers out, or takes them back.
  Future<Powers> savePowers(String token, Powers next) async {
    final saved = Powers.fromJson(
      await _withFailover(
        (base) => _client.put(
          Uri.parse('$base/settings/powers'),
          headers: {'content-type': 'application/json', ..._bearer(token)},
          body: jsonEncode(next.toJson()),
        ),
      ),
    );
    return powers.value = saved;
  }

  /// The whole menu by kind, its revision, and what the backend's checks find.
  Future<Map<String, dynamic>> adminMenu(String token) =>
      _get('/admin/menu', headers: _bearer(token), timeout: const Duration(seconds: 15));

  /// Saves changes made from `revision`; 409 when someone saved since, 422 with `errors` when the menu
  /// would break. `dryRun` only checks.
  Future<Map<String, dynamic>> saveMenu(
    String token,
    List<Map<String, dynamic>> changes, {
    required int revision,
    bool dryRun = false,
  }) => _post(
    '/admin/menu/changes',
    {'changes': changes, 'revision': revision, 'dry_run': dryRun},
    headers: _bearer(token),
    timeout: const Duration(seconds: 15),
  );

  /// Who changed what, newest first.
  Future<List<Map<String, dynamic>>> menuAudit(String token, {int limit = 100}) async =>
      ((await _get('/admin/menu/audit', query: {'limit': '$limit'}, headers: _bearer(token)))['changes'] as List)
          .cast<Map<String, dynamic>>();

  static Map<String, String> _bearer(String token) => {'authorization': 'Bearer $token'};

  Future<Map<String, dynamic>> _get(
    String path, {
    Map<String, String>? query,
    Map<String, String>? headers,
    Duration? timeout,
  }) => _withFailover(
    (base) => _client.get(Uri.parse('$base$path').replace(queryParameters: query), headers: headers),
    timeout: timeout,
  );

  /// A read whose body is handed over as it came, undecoded, for an answer too big to decode on the UI
  /// thread (every dish's choices at once).
  Future<String> _getText(String path, {Map<String, String>? query, Duration? timeout}) async {
    final response = await _send(
      (base) => _client.get(Uri.parse('$base$path').replace(queryParameters: query)),
      timeout: timeout,
    );
    if (response.statusCode >= 400) throw _refused(response);
    return response.body;
  }

  /// [once]: what the call does cannot be taken back or told apart from a second time (a print, a text):
  /// see [_send].
  Future<Map<String, dynamic>> _post(
    String path,
    Object body, {
    Map<String, String>? headers,
    Duration? timeout,
    bool once = false,
  }) => _withFailover(
    (base) => _client.post(
      Uri.parse('$base$path'),
      headers: {'content-type': 'application/json', ...?headers},
      body: jsonEncode(body),
    ),
    timeout: timeout,
    once: once,
  );

  /// A request that is a help and no more (the list of addresses while typing): asked of the hub this
  /// terminal talks to, waited for briefly, and never a reason to turn away from a hub or to say that none
  /// answers. The status the hub answered with, and what it said when that was an answer; (null, null)
  /// when nothing came.
  Future<(int?, Map<String, dynamic>?)> _aside(
    String path,
    Object body, {
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final endpoints = settings.endpoints;
    final base = connection.value.endpoint ?? (endpoints.isEmpty ? null : endpoints.first);
    if (base == null) return (null, null);
    try {
      final response = await _client
          .post(Uri.parse('$base$path'), headers: {'content-type': 'application/json'}, body: jsonEncode(body))
          .timeout(timeout);
      if (response.statusCode >= 400 || response.body.isEmpty) return (response.statusCode, null);
      final decoded = jsonDecode(response.body);
      return (response.statusCode, decoded is Map<String, dynamic> ? decoded : null);
    } on Object {
      return (null, null);
    }
  }

  Future<Map<String, dynamic>> _put(String path, Object body) => _withFailover(
    (base) =>
        _client.put(Uri.parse('$base$path'), headers: {'content-type': 'application/json'}, body: jsonEncode(body)),
  );

  Future<Map<String, dynamic>> _delete(String path) => _withFailover((base) => _client.delete(Uri.parse('$base$path')));

  List<String> _candidates() {
    final configured = settings.endpoints;
    final current = connection.value.endpoint;
    if (current == null || !configured.contains(current)) return configured;
    return [current, ...configured.where((e) => e != current)];
  }

  Future<Map<String, dynamic>> _withFailover(
    Future<http.Response> Function(String base) send, {
    Duration? timeout,
    bool once = false,
  }) async {
    final response = await _send(send, timeout: timeout, once: once);
    if (response.statusCode >= 400) throw _refused(response);
    if (response.body.isEmpty) return <String, dynamic>{};
    try {
      return jsonDecode(response.body) as Map<String, dynamic>;
    } on FormatException catch (err) {
      throw ApiException('unreadable answer: $err');
    }
  }

  /// How often, on a backup, the backends ahead of it in the list are asked whether they are back.
  static const probeEvery = Duration(seconds: 10);

  /// How many times in a row a backend ahead must answer before the terminal goes back to it: a hub that
  /// is starting, or comes and goes, does not pull every screen over and drop it again.
  static const failbackAfter = 2;

  final Map<String, int> _answered = {}; // address -> how many calls it has answered
  final Map<String, int> _back = {}; // address ahead of the one in use -> answers in a row to being asked
  DateTime? _askedAhead; // when the backends ahead were last asked, or the terminal last moved
  bool _askingAhead = false;
  bool _disposed = false;

  /// The answer of the first backend that answers at all (a refusal is an answer): the one the terminal is
  /// on first, then the others in the configured order.
  ///
  /// [once]: the call must not be done twice. A backend that took it and did not answer (in time, or because
  /// the connection was cut, or by the word of the door in front of it: 502, 504) may have done it, so no
  /// other is asked and the caller is told so ([ApiException.unsure]). A backend that could not be reached
  /// at all, or that answered with a failure of its own (500, 503), did not: the next is asked. Nor did one
  /// at whose address something sent the call on elsewhere (a redirect, which is never followed).
  Future<http.Response> _send(
    Future<http.Response> Function(String base) send, {
    Duration? timeout,
    bool once = false,
  }) async {
    Object? lastError;
    final failed = <String, int>{}; // each backend that failed this call -> what it had answered when asked
    final standby = <String>{}; // each backend that said it only reads now
    for (final base in _candidates()) {
      final had = _answered[base] ?? 0;
      final http.Response response;
      try {
        response = await send(base).timeout(timeout ?? this.timeout);
      } catch (err) {
        if (once && !neverReached(err)) {
          // It has the call (it ran out of time, or the connection was cut after it left): done or not,
          // nobody here can tell, and another backend would do it a second time.
          throw ApiException('no answer from $base: it may still have gone through', unsure: true);
        }
        lastError = err;
        failed[base] = had;
        _back.remove(base);
        continue;
      }
      final status = response.statusCode;
      if (_sentElsewhere.contains(status)) {
        // Not the hub's word: it sends no call elsewhere, and none is followed ([_SignedIn]). Whatever
        // stands at the address did not pass the call on either, so the hub never had it and the next is
        // asked, even with a call that is sent once.
        final there = response.headers['location'] ?? 'another address';
        lastError = ApiException('$base is not the hub: it sent the call on to $there', status: status);
        failed[base] = had;
        _back.remove(base);
        continue;
      }
      if (status >= 500) {
        if (once && (status == 502 || status == 504)) {
          // Not the hub's word but its door's: the door passed the call on and the hub behind it said
          // nothing back, in time or at all. The hub may be doing it all the same.
          throw ApiException('no answer from $base: it may still have gone through', status: status, unsure: true);
        }
        if (_readsOnly(response)) standby.add(base);
        lastError = ApiException('server error at $base', status: status);
        failed[base] = had;
        _back.remove(base);
        continue;
      }
      _answered[base] = (_answered[base] ?? 0) + 1;
      _answeredBy(base, failed, standby);
      _hearClock(response.headers['date']);
      _askAhead();
      return response;
    }
    final message = settings.endpoints.isEmpty ? 'no backend address configured' : 'no backend answers: $lastError';
    // One call nothing answered is an outage unless the backend in use answered another call meanwhile.
    final current = _on;
    if (current == null || !_aliveSince(current, failed)) {
      _become(Connection(error: message, capturing: cache?.hasMenu ?? false));
    }
    throw ApiException(message);
  }

  /// The answers that send a call to another address. (304 is not one: it is the hub's "nothing new".)
  static const _sentElsewhere = {301, 302, 303, 307, 308};

  /// Whether a backend's 503 is its own word that it takes nothing but reads just now (`read_only`): a hub
  /// that was made the standby.
  static bool _readsOnly(http.Response response) {
    if (response.statusCode != 503) return false;
    try {
      final said = jsonDecode(response.body);
      final detail = said is Map ? said['detail'] : null;
      return detail is Map && detail['error'] == 'read_only';
    } on FormatException {
      return false; // a page that is not the hub's
    }
  }

  /// The backend the terminal is on, as far as the calls go: none once its address is off the list in
  /// Settings, since no call is sent there any more and nothing it once answered counts.
  String? get _on {
    final current = connection.value.endpoint;
    return current != null && settings.endpoints.contains(current) ? current : null;
  }

  /// The system's numbers for "nothing was reached": the network is down, the network or the host cannot be
  /// reached, the host is down (switched off: what a Mac or an iPad says of a hub on its own network that
  /// does not answer), the connection was refused. Apple's systems and Linux (Android) number them apart.
  static const _unreachedApple = {50, 51, 61, 64, 65};
  static const _unreachedLinux = {100, 101, 111, 112, 113};

  /// Whether a call failed before it could reach the backend at all: nothing listens at the address, or
  /// there is no way to it. Anything else (no answer in time, a connection cut) may have come after the
  /// backend read the call. Told by the error's words, and by the system's number for it where the error
  /// carries one ([apple]: whose numbers, this device's when not said).
  @visibleForTesting
  static bool neverReached(Object err, {bool? apple}) {
    final text = err.toString().toLowerCase();
    const words = [
      'refused',
      'unreachable',
      'no route to host',
      'host is down',
      'failed host lookup',
      'network is down',
    ];
    if (words.any(text.contains)) return true;
    final number = err is SocketException ? err.osError?.errorCode : null;
    if (number == null) return false;
    return (apple ?? (Platform.isMacOS || Platform.isIOS) ? _unreachedApple : _unreachedLinux).contains(number);
  }

  /// Whether [base], which failed a call, has answered another one since that call was sent to it (or was
  /// not asked by it at all): it is there, and slow with that one.
  bool _aliveSince(String base, Map<String, int> failed) {
    final had = failed[base];
    return had == null || (_answered[base] ?? 0) != had;
  }

  /// [base] answered a call that the backends in [failed] did not. The terminal moves to it when it is on
  /// none, or when the one it is on failed this call and has answered nothing since, or said of this call
  /// that it only reads now ([standby]): a hub made the standby goes on answering what the screens read,
  /// and would be stayed on, with every step sent to it first and refused.
  void _answeredBy(String base, Map<String, int> failed, Set<String> standby) {
    final current = _on;
    if (current == base) return;
    if (current != null && !standby.contains(current)) {
      if (!failed.containsKey(current) || _aliveSince(current, failed)) return;
    }
    _become(Connection(endpoint: base));
  }

  /// On a backup: asks the backends ahead of it for their health, aside from the call that just came back
  /// (which waits for none of it), once in [probeEvery] at most and not before the terminal has been where
  /// it is for that long.
  void _askAhead() {
    final endpoints = settings.endpoints;
    final at = endpoints.indexOf(connection.value.endpoint ?? '');
    if (at <= 0) {
      _back.clear();
      _askedAhead = null;
      return;
    }
    final now = _clock();
    final last = _askedAhead ??= now;
    if (_askingAhead || now.difference(last).abs() < probeEvery) return;
    _askedAhead = now;
    _askingAhead = true;
    unawaited(_goBack(endpoints.sublist(0, at)).whenComplete(() => _askingAhead = false));
  }

  Future<void> _goBack(List<String> ahead) async {
    for (final base in ahead) {
      var takesOrders = false;
      try {
        final response = await _client.get(Uri.parse('$base/health')).timeout(timeout);
        // A hub that came back as the standby answers too, and refuses every step: not one to go back to.
        // Nor is whatever stands at the address and sends the call on ([_sentElsewhere]): that is no hub.
        if (response.statusCode < 400 && !_sentElsewhere.contains(response.statusCode)) {
          final said = jsonDecode(response.body);
          takesOrders = said is! Map || said['role'] != 'replica';
        }
      } on Object {
        takesOrders = false;
      }
      if (_disposed) return;
      if (!takesOrders) {
        _back.remove(base);
        continue;
      }
      final times = (_back[base] ?? 0) + 1;
      _back[base] = times;
      if (times < failbackAfter) continue;
      final endpoints = settings.endpoints;
      final now = endpoints.indexOf(connection.value.endpoint ?? '');
      final then = endpoints.indexOf(base);
      if (then < 0 || (now >= 0 && now <= then)) return; // the list changed, or the terminal is ahead already
      _back.clear();
      _askedAhead = null;
      _become(Connection(endpoint: base));
      return;
    }
  }

  /// What a backend that read a request and refused it (4xx) said.
  static ApiException _refused(http.Response response) {
    Object? decoded;
    try {
      decoded = response.body.isEmpty ? null : jsonDecode(response.body);
    } on FormatException {
      decoded = null;
    }
    final detail = decoded is Map ? decoded['detail'] : null;
    return ApiException(
      _detail(decoded),
      status: response.statusCode,
      detail: detail is Map ? detail.cast<String, dynamic>() : null,
      said: detail,
    );
  }

  /// Moves to `next`, keeping `since` while the state is the same one (another failed poll, say).
  void _become(Connection next) {
    final was = connection.value;
    final endpoints = settings.endpoints;
    final same = was.endpoint == next.endpoint && was.levelWith(endpoints) == next.levelWith(endpoints);
    connection.value = next._since(same ? was.since : DateTime.now());
  }

  static String _detail(Object? decoded) {
    if (decoded is Map && decoded['detail'] != null) {
      final detail = decoded['detail'];
      if (detail is Map && detail['error'] != null) return detail['error'].toString();
      return detail.toString();
    }
    return 'refused';
  }

  void dispose() {
    _disposed = true;
    _showing?.dispose();
    _live?.dispose();
    _client.close(); // closes the client the app was given
    connection.dispose();
    powers.dispose();
  }
}

/// A day as the hub takes one: `2026-11-14`.
String isoDay(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
final _httpDate = RegExp(r'^\w{3}, (\d{2}) (\w{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2}) GMT$');

/// An HTTP `Date` header ("Fri, 13 Nov 2026 11:32:36 GMT") as wall-clock ms, or null when it is not one.
int? httpDateMs(String? header) {
  final found = header == null ? null : _httpDate.firstMatch(header.trim());
  if (found == null) return null;
  final month = _months.indexOf(found[2]!) + 1;
  if (month == 0) return null;
  int part(int i) => int.parse(found[i]!);
  return DateTime.utc(part(3), month, part(1), part(4), part(5), part(6)).millisecondsSinceEpoch;
}
