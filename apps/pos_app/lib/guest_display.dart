/// The guest display (docs/guest-display.md): a screen turned to the customer that shows the order being rung
/// up on the screen it is linked to. Two halves are here. What the hub answers for a display
/// (`GET /guest-display?of=`): the order as a guest reads it, which is its bill, worked out on the hub and
/// only drawn here. And [Showing]: what a screen where orders are taken tells the hub it has open, so that a
/// display linked to it has something to show.
library;

import 'dart:async';

import 'api.dart';
import 'live.dart';
import 'money.dart' show grouped;
import 'session.dart';

/// A line of words with an amount beside it: a sum under the dishes ("Sales tax 7%", "2.80"), a payment
/// ("Paid cash", "-40.00"). A row with no amount is words only ("40.00 handed over, 3.73 change").
class GuestRow {
  const GuestRow(this.label, [this.amount = '']);

  factory GuestRow.fromJson(Map<String, dynamic> json) =>
      GuestRow(json['label'] as String? ?? '', json['amount'] as String? ?? '');

  final String label;
  final String amount;
}

/// One dish as the bill lists it: how many, its name, what it comes to with its choices, and under it its
/// choices and a comp on it, each with how far in it stands (a choice of a choice is one step in).
class GuestLine {
  const GuestLine({required this.qty, required this.name, required this.amount, this.notes = const []});

  factory GuestLine.fromJson(Map<String, dynamic> json) => GuestLine(
    qty: (json['qty'] as num?)?.toInt() ?? 1,
    name: json['name'] as String? ?? '',
    amount: json['amount'] as String? ?? '',
    notes: [
      for (final note in json['notes'] as List? ?? const [])
        (text: (note as Map)['text']?.toString() ?? '', depth: (note['depth'] as num?)?.toInt() ?? 0),
    ],
  );

  final int qty;
  final String name;
  final String amount;
  final List<({String text, int depth})> notes;
}

/// The tips a display suggests under the total, as the hub worked them out: each a percentage with what it
/// comes to. [base] says what they are percentages of (`before_tax`: the food and drink less discounts;
/// `after_tax`: the check's total) and [of] is that amount. On a check so small that a percentage of it is
/// cents, the rows are dollar amounts instead, each with no percentage. After them may come round-ups: each
/// a tip that takes the check's total up to the next whole dollar, $5 or $10 ([roundUp] the step, [to] the
/// total it comes to).
class GuestTips {
  const GuestTips({required this.base, required this.of, required this.rows, this.tap = false, this.noTip = false});

  static GuestTips? fromJson(Object? json) {
    if (json is! Map) return null;
    final rows = [
      for (final row in json['rows'] as List? ?? const [])
        if (row is Map)
          (
            percent: (row['percent'] as num?)?.toInt(),
            roundUp: (row['round_up'] as num?)?.toInt(),
            to: row['to']?.toString(),
            amount: row['amount']?.toString() ?? '',
          ),
    ];
    if (rows.isEmpty) return null;
    final tap = json['tap'] == true;
    return GuestTips(
      base: json['base']?.toString() ?? 'before_tax',
      of: json['of']?.toString() ?? '',
      rows: rows,
      tap: tap,
      noTip: tap && json['no_tip'] == true,
    );
  }

  final String base;
  final String of;

  /// Each suggestion: a percentage with what it comes to, a dollar amount alone ([percent] null), or a
  /// round-up ([roundUp] 1, 5 or 10, with the total [to] it comes to).
  final List<GuestTipRow> rows;

  /// The guest taps a suggestion and it goes on the check; false where they are amounts to read.
  final bool tap;

  /// A "No tip" button goes with the suggestions.
  final bool noTip;

  /// Dollar amounts and round-ups, no percentage: there is nothing they are "of".
  bool get dollars => rows.every((row) => row.percent == null);

  /// What the percentages are of, in a guest's words; empty for dollar amounts.
  String get basis =>
      dollars ? '' : (base == 'after_tax' ? 'On the total of \$${grouped(of)}' : 'On \$${grouped(of)} before tax');

  /// A dollar amount as a button says it: "$2", "$2.50".
  static String dollar(String amount) =>
      '\$${amount.endsWith('.00') ? amount.substring(0, amount.length - 3) : amount}';
}

/// One tip a display suggests: a percentage with what it comes to, a dollar amount alone, or a round-up of
/// the total ([roundUp] the step, [to] the total with the tip).
typedef GuestTipRow = ({int? percent, int? roundUp, String? to, String amount});

/// An order as a guest reads it.
class GuestOrder {
  const GuestOrder({
    required this.orderId,
    this.where = '',
    this.detail = '',
    this.lines = const [],
    this.sums = const [],
    this.total = '',
    this.paid = const [],
    this.due,
    this.paidInFull = false,
    this.tips,
    this.tip,
  });

  factory GuestOrder.fromJson(Map<String, dynamic> json) => GuestOrder(
    orderId: json['order_id'] as String? ?? '',
    where: json['where'] as String? ?? '',
    detail: json['detail'] as String? ?? '',
    lines: [for (final line in json['lines'] as List? ?? const []) GuestLine.fromJson(line as Map<String, dynamic>)],
    sums: [for (final row in json['sums'] as List? ?? const []) GuestRow.fromJson(row as Map<String, dynamic>)],
    total: json['total'] as String? ?? '',
    paid: [for (final row in json['paid'] as List? ?? const []) GuestRow.fromJson(row as Map<String, dynamic>)],
    due: json['due'] as String?,
    paidInFull: json['paid_in_full'] == true,
    tips: GuestTips.fromJson(json['tips']),
    tip: json['tip'] is Map ? (amount: (json['tip'] as Map)['amount']?.toString()) : null,
  );

  final String orderId;

  /// "Table 12", "Order #7", "Bar tab".
  final String where;

  /// The first name on a to-go order or a tab; empty for a table.
  final String detail;
  final List<GuestLine> lines;

  /// Between the dishes and the total: the subtotal, each discount and charge, sales tax as one line.
  final List<GuestRow> sums;
  final String total;

  /// Under the total: each payment, and the change of one paid in cash.
  final List<GuestRow> paid;

  /// What is still owed once something was paid; null while nothing was.
  final String? due;
  final bool paidInFull;

  /// The tips to suggest under the total; null where the location suggests none, the check carries a
  /// gratuity already, or it is paid in full.
  final GuestTips? tips;

  /// What the guest chose on a display where they tap, while they can still change it: the tip they tapped,
  /// which is on the check ([amount]), or "No tip" ([amount] null). Null before they chose.
  final ({String? amount})? tip;
}

/// What a guest display shows now, as the hub answers it.
class GuestDisplay {
  const GuestDisplay({this.head = const [], this.showing, this.order, this.guest, this.left, this.known = true});

  factory GuestDisplay.fromJson(Map<String, dynamic> json) {
    final left = json['left'], guest = json['guest'];
    return GuestDisplay(
      head: [for (final line in json['head'] as List? ?? const []) line.toString()],
      showing: json['showing'] as String?,
      order: json['order'] is Map<String, dynamic> ? GuestOrder.fromJson(json['order'] as Map<String, dynamic>) : null,
      guest: guest is Map ? (name: guest['name']?.toString() ?? '', back: guest['back'] == true) : null,
      left: left is Map && left['order_id'] is String
          ? (
              orderId: left['order_id'] as String,
              paidInFull: left['paid_in_full'] == true,
              name: left['name']?.toString() ?? '',
            )
          : null,
      known: json['known'] != false,
    );
  }

  /// The restaurant's own lines, as on its bills; the first is its name.
  final List<String> head;

  /// The order the linked screen has open, whether or not there is anything to show of it yet; null when
  /// it has none open.
  final String? showing;

  /// That order as a guest reads it; null while there is nothing to show.
  final GuestOrder? order;

  /// How to greet the guest of the order the linked screen has open: what to call them (may be empty) and
  /// whether they have been here before. There before the first dish is; null when the order names nobody.
  final ({String name, bool back})? guest;

  /// The order the linked screen had open before this one (or before none), whether it is paid in full
  /// now, and what to call its guest: an order paid and left in one tap is thanked for, by name, although
  /// no read ever saw it paid.
  final ({String orderId, bool paidInFull, String name})? left;

  /// Whether the hub hears from the linked screen at all right now.
  final bool known;

  /// The restaurant's name, to greet with; empty when the location never gave one.
  String get name => head.isEmpty ? '' : head.first;
}

/// The words a display greets a guest with: "Welcome back, Linda", "Welcome, Linda", "Welcome back"; empty
/// when there is nobody to name and nothing to say of them.
String guestGreeting(({String name, bool back})? guest) {
  if (guest == null) return '';
  final hello = guest.back ? 'Welcome back' : 'Welcome';
  if (guest.name.isEmpty) return guest.back ? hello : '';
  return '$hello, ${guest.name}';
}

/// The letters a restaurant's name is known by, for the mark over its welcome: the first letter of its first
/// two words ("China Sky" is "CS", "Bamboo" is "B"). A word that starts with neither a letter nor a figure
/// ("&") is passed over. Empty where the name has no such word: the mark is then drawn without letters.
String monogram(String name) {
  final starts = RegExp(r'^[\p{L}\p{N}]', unicode: true);
  return [
    for (final word in name.trim().split(RegExp(r'\s+')))
      if (starts.hasMatch(word)) String.fromCharCode(word.runes.first).toUpperCase(),
  ].take(2).join();
}

/// The tip rules of the guest displays (Location > Guest display): whether a tip is suggested under the
/// total, the percentages and what they are percentages of, the dollar amounts a small check suggests
/// instead, and whether the guest taps one. [devices] are the displays with rules of their own, by name: a
/// display not among them follows these.
class GuestDisplayRules {
  const GuestDisplayRules({
    this.tips = false,
    this.percents = const [18, 20, 25],
    this.roundUps = const [],
    this.base = 'before_tax',
    this.tap = false,
    this.noTip = false,
    this.smallUnder = '10.00',
    this.smallAmounts = const ['1.00', '2.00', '3.00'],
    this.devices = const {},
  });

  factory GuestDisplayRules.fromJson(Map<String, dynamic> json) => GuestDisplayRules(
    tips: json['tips'] == true,
    percents: [
      for (final percent in json['tip_percents'] as List? ?? const [18, 20, 25]) (percent as num).toInt(),
    ],
    roundUps: [for (final step in json['tip_round_ups'] as List? ?? const []) (step as num).toInt()],
    base: json['tip_base'] == 'after_tax' ? 'after_tax' : 'before_tax',
    tap: json['tip_tap'] == true,
    noTip: json['no_tip'] == true,
    smallUnder: json['small_under']?.toString() ?? '10.00',
    smallAmounts: [
      for (final amount in json['small_amounts'] as List? ?? const ['1.00', '2.00', '3.00']) '$amount',
    ],
    devices: {
      for (final MapEntry(:key, :value) in (json['devices'] as Map? ?? const {}).entries)
        if (value is Map<String, dynamic>) '$key': GuestDisplayRules.fromJson(value),
    },
  );

  final bool tips;

  /// One to six whole percentages, lowest first.
  final List<int> percents;

  /// The round-ups suggested after them: 1, 5 or 10, each a tip that takes the total with tax up to the next
  /// whole dollar, $5 or $10; smallest first, none to start. With the percentages (or the small amounts),
  /// six suggestions at most.
  final List<int> roundUps;

  /// `before_tax` (the food and drink, less discounts) or `after_tax` (the check's total).
  final String base;

  /// The guest taps a suggestion and it goes on the check; false where they are amounts to read.
  final bool tap;

  /// A "No tip" button beside the suggestions, where the guest taps.
  final bool noTip;

  /// A check under this is a small one ("10.00"); "0.00" for never.
  final String smallUnder;

  /// One to six dollar amounts a small check suggests instead of percentages, lowest first.
  final List<String> smallAmounts;

  /// The displays with rules of their own, by device name in small letters. Empty in a display's own.
  final Map<String, GuestDisplayRules> devices;

  static const most = 6;

  /// Whether small checks are told apart at all.
  bool get small => (double.tryParse(smallUnder) ?? 0) > 0;

  /// The rules [device] follows: its own, or these.
  GuestDisplayRules of(String device) => devices[device.trim().toLowerCase()] ?? this;

  /// These rules with the displays' own set to [devices].
  GuestDisplayRules withDevices(Map<String, GuestDisplayRules> devices) => GuestDisplayRules(
    tips: tips,
    percents: percents,
    roundUps: roundUps,
    base: base,
    tap: tap,
    noTip: noTip,
    smallUnder: smallUnder,
    smallAmounts: smallAmounts,
    devices: devices,
  );

  Map<String, dynamic> _own() => {
    'tips': tips,
    'tip_percents': percents,
    'tip_round_ups': roundUps,
    'tip_base': base,
    'tip_tap': tap,
    'no_tip': noTip,
    'small_under': smallUnder,
    'small_amounts': smallAmounts,
  };

  Map<String, dynamic> toJson() => {
    ..._own(),
    'devices': {for (final MapEntry(:key, :value) in devices.entries) key: value._own()},
  };

  /// "18%, 20% and 25%".
  static String listed(List<int> percents) {
    final words = [for (final percent in percents) '$percent%'];
    if (words.length < 2) return words.join();
    return '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}';
  }

  /// "rounding up to the next $1 and $5".
  static String roundingUp(List<int> steps) {
    final words = [for (final step in steps) '\$$step'];
    if (words.isEmpty) return '';
    final listed = words.length < 2
        ? words.join()
        : '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}';
    return 'rounding up to the next $listed';
  }

  /// One line for the Location screen.
  String get summary {
    final own = devices.isEmpty
        ? ''
        : devices.length == 1
        ? '; 1 display has its own'
        : '; ${devices.length} displays have their own';
    if (!tips) return 'No tip is suggested$own';
    final tapped = tap ? ', tapped by the guest' : '';
    final ups = roundUps.isEmpty ? '' : ', or ${roundingUp(roundUps)}';
    return 'Suggests a tip of ${listed(percents)} ${base == 'after_tax' ? 'of the total' : 'before tax'}'
        '$ups$tapped$own';
  }
}

/// A guest display the hub knows of: its device name, the screen it is linked to (empty for one the hub
/// has not heard from since it started) and whether it has tip rules of its own.
typedef GuestDisplaySeen = ({String device, String of, bool own});

/// Tells the hub which order this screen has open, for a guest display linked to it.
///
/// The order screen says when it comes up ([open]) and when it goes ([close]); this passes it on, one call
/// at a time, the latest word last. It is a help and no more: a hub that does not answer, or one older than
/// guest displays, costs nothing and is never a reason to say the hub is away. With nobody signed in (a
/// sign-out, a screen that locked itself for standing idle) the screen has nothing open as far as a guest
/// goes, whatever lies under the sign-in pad; signed in again, the order is back.
///
/// Nothing is said until [start]: the app starts it, a test need not. The hub is told again whenever it is
/// found again (it keeps this in memory and may have restarted), and told "nothing" when the app comes up,
/// so an order that was open when the app was closed does not stay on the guest's screen. A word nothing
/// answered is said again every [retryAfter] until a hub takes it: the hub may have been slow with that one
/// call and never lost, and the guest's screen would stay empty until the order screen changed.
class Showing {
  Showing(this._api);

  static const retryAfter = Duration(seconds: 3);
  Timer? _retry;

  final PosApi _api;
  Session? _session;
  StreamSubscription<LiveChange>? _live;
  bool _started = false;
  String? _open; // the order the order screen has up
  bool _busy = false;
  bool _again = false;
  bool _told = false; // the hub has this screen's word since it was last found
  String? _said; // what it was told

  /// What this screen would have a guest see now: the open order, unless nobody is signed in.
  String? get now => (_session?.signedIn ?? true) ? _open : null;

  void start({Session? session}) {
    if (_started) return;
    _started = true;
    _session = session?..addListener(_tell);
    // found again: the hub may have forgotten, so the word is said afresh
    _live = _api.live.changes.listen((change) {
      if (!change.everything) return;
      _told = false;
      _tell();
    });
    _tell();
  }

  /// The order screen of [orderId] came up.
  void open(String orderId) {
    _open = orderId;
    _tell();
  }

  /// The order screen of [orderId] went. (Another may have come up before this one went: that one stays.)
  void close(String orderId) {
    if (_open != orderId) return;
    _open = null;
    _tell();
  }

  void _tell() {
    if (!_started) return;
    if (_busy) {
      _again = true;
      return;
    }
    unawaited(_send());
  }

  Future<void> _send() async {
    _busy = true;
    try {
      do {
        _again = false;
        final word = now;
        if (_told && word == _said) continue;
        if (!_api.settings.isConfigured) break;
        final took = await _api.sayShowing(word);
        if (took == null) {
          // nothing answered: said again shortly, and when the hub is found again
          _retry?.cancel();
          _retry = Timer(retryAfter, _tell);
          break;
        }
        if (!took) break; // a hub older than guest displays: never minded
        _retry?.cancel();
        _told = true;
        _said = word;
      } while (_again);
    } finally {
      _busy = false;
    }
  }

  void dispose() {
    _started = false;
    _retry?.cancel();
    _session?.removeListener(_tell);
    unawaited(_live?.cancel());
  }
}
