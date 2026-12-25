/// A customer per phone number: who is calling, what they ordered before, and one line to remember them by
/// (`GET /customers/lookup`, `PUT /customers/{phone}`, `GET /orders/{id}/again` on the hub). Nothing here is
/// typed in for its own sake: the name, the count and the past orders are read from the orders the number
/// placed; only the note is kept on its own.
library;

import 'dart:math' as math;

import 'menu.dart';
import 'points.dart';

/// How long the note about a customer may be; the hub cuts a longer one.
const customerNoteMax = 120;

/// A number with fewer digits is no customer's: an extension, a blocked caller ID, a number half typed.
const customerDigits = 7;

/// A phone number as the hub matches it: its digits, without the 1 in front of a ten-digit number.
String phoneDigits(String? raw) {
  final digits = (raw ?? '').replaceAll(RegExp(r'\D'), '');
  return digits.length == 11 && digits.startsWith('1') ? digits.substring(1) : digits;
}

/// One dish of a past order, as a line of the card reads it.
class PastItem {
  const PastItem({required this.qty, required this.item});

  factory PastItem.fromJson(Map<String, dynamic> json) =>
      PastItem(qty: (json['qty'] as num?)?.toInt() ?? 1, item: json['item'] as String? ?? '');

  final int qty;
  final String item;
}

/// An order the customer placed before: when, what it came to, and its dishes.
class PastOrder {
  const PastOrder({
    required this.orderId,
    this.openedMs,
    this.orderNo,
    this.channel = '',
    this.total = '',
    this.items = const [],
  });

  factory PastOrder.fromJson(Map<String, dynamic> json) => PastOrder(
    orderId: json['order_id'] as String,
    openedMs: (json['opened_ms'] as num?)?.toInt(),
    orderNo: (json['order_no'] as num?)?.toInt(),
    channel: json['channel'] as String? ?? '',
    total: json['total'] as String? ?? '',
    items: [for (final i in json['items'] as List? ?? const []) PastItem.fromJson(i as Map<String, dynamic>)],
  );

  final String orderId;
  final int? openedMs;
  final int? orderNo;
  final String channel;
  final String total;
  final List<PastItem> items;

  /// The dishes on one line: `2 General Tso's Chicken, California roll`. The same dish rung twice is counted
  /// together, in the order the dishes were first rung.
  String get dishes {
    final counts = <String, int>{};
    for (final i in items) {
      counts[i.item] = (counts[i.item] ?? 0) + i.qty;
    }
    return [for (final e in counts.entries) e.value > 1 ? '${e.value} ${e.key}' : e.key].join(', ');
  }
}

/// What the restaurant knew of the customer before this POS: the orders they placed in the POS before it and
/// on the website, from the list loaded into the hub (docs/customer-list.md).
class CustomerBefore {
  const CustomerBefore({this.orders = 0, this.firstMs, this.lastMs});

  factory CustomerBefore.fromJson(Map<String, dynamic> json) => CustomerBefore(
    orders: json['orders'] is num ? (json['orders'] as num).toInt() : 0,
    firstMs: json['first_ms'] is num ? (json['first_ms'] as num).toInt() : null,
    lastMs: json['last_ms'] is num ? (json['last_ms'] as num).toInt() : null,
  );

  /// How many orders the list counts for them; 0 where it counts none.
  final int orders;

  /// The first and the last day the list has them on, each null where the list does not say.
  final int? firstMs;
  final int? lastMs;
}

/// What the hub knows of the customer at a number.
class CustomerCard {
  const CustomerCard({
    required this.phone,
    this.known = false,
    this.name = '',
    this.note = '',
    this.tags = const [],
    this.orders = 0,
    this.firstMs,
    this.lastMs,
    this.before,
    this.recent = const [],
    this.address = '',
    this.addressNote = '',
    this.email = '',
    this.points,
    this.backDue = 0,
    this.backAway,
    this.firstDue = 0,
  });

  factory CustomerCard.fromJson(Map<String, dynamic> json) => CustomerCard(
    phone: json['phone'] as String? ?? '',
    known: json['known'] as bool? ?? false,
    name: json['name'] as String? ?? '',
    note: json['note'] as String? ?? '',
    tags: [
      if (json['tags'] case final List tags)
        for (final tag in tags)
          if (tag is String && tag.trim().isNotEmpty) tag,
    ],
    orders: (json['orders'] as num?)?.toInt() ?? 0,
    firstMs: (json['first_ms'] as num?)?.toInt(),
    lastMs: (json['last_ms'] as num?)?.toInt(),
    before: json['before'] is Map ? CustomerBefore.fromJson((json['before'] as Map).cast<String, dynamic>()) : null,
    recent: [for (final o in json['recent'] as List? ?? const []) PastOrder.fromJson(o as Map<String, dynamic>)],
    address: json['address'] as String? ?? '',
    addressNote: json['address_note'] as String? ?? '',
    email: json['email'] as String? ?? '',
    points: json['points'] is num ? (json['points'] as num).toInt() : null,
    backDue: json['back_due'] is num ? (json['back_due'] as num).toInt() : 0,
    backAway: json['back_away'] is num ? (json['back_away'] as num).toInt() : null,
    firstDue: json['first_due'] is num ? (json['first_due'] as num).toInt() : 0,
  );

  /// The number's digits, as the hub keeps them.
  final String phone;

  /// False for a number that never ordered and has no note.
  final bool known;

  /// The name on their latest order that has one.
  final String name;
  final String note;

  /// The tags a manager put on them in the guest list ("VIP"), for whoever takes their call or their order
  /// (docs/guest-list.md, "Tags and the note"). None from a hub older than tags.
  final List<String> tags;

  /// How many orders the number placed in this POS; voided ones do not count.
  final int orders;
  final int? firstMs;
  final int? lastMs;

  /// What the list of the customers from before this POS has of them (docs/customer-list.md). Null for a
  /// number that is not in it, where no list was loaded, and from a hub older than the list.
  final CustomerBefore? before;

  /// Their latest orders that have dishes on them, newest first.
  final List<PastOrder> recent;

  /// Where their latest delivery went, and what was said for the driver then (docs/delivery.md): what the
  /// form starts a new delivery with. Empty for a customer nothing was brought to, and from a hub older
  /// than deliveries.
  final String address;
  final String addressNote;

  /// The email address on their latest order that has one (docs/order-details.md): what a new order of
  /// theirs starts with. Empty for a customer who gave none, and from a hub older than emails.
  final String email;

  /// The points they have now (docs/points.md): earned on the checks they paid. Null where no rate was
  /// ever set, and from a hub older than points: nothing is said then.
  final int? points;

  /// The bonus for coming back that a check of today would earn them (docs/points.md, "The bonus on the
  /// order"): they were on no check for the days the owner set. 0 where none is due, and from a hub older
  /// than this.
  final int backDue;

  /// How many days they were on no check before today, where a bonus is due; null where none is.
  final int? backAway;

  /// What whoever takes their order can tell them: "Away 88 days: 50 points for coming back, on the next
  /// check they pay". Null where no bonus is due.
  String? get backSaid {
    if (backDue <= 0) return null;
    final bonus = '${pointsWords(backDue)} for coming back, on the next check they pay';
    final away = backAway;
    return away == null || away <= 0 ? bonus : 'Away ${daysAwayWords(away)}: $bonus';
  }

  /// The bonus for a first visit that a check of today would earn this number (docs/points.md, "The
  /// first-visit bonus on the order"): it was on no check of an earlier day. 0 where none is due, and
  /// from a hub older than this. Never beside [backDue]: a number that is new was not away.
  final int firstDue;

  /// What whoever takes a new guest's order can tell them: "50 points for a first visit, on the first
  /// check they pay". Null where no bonus is due.
  String? get firstSaid =>
      firstDue <= 0 ? null : '${pointsWords(firstDue)} for a first visit, on the first check they pay';

  /// One line on how well the restaurant knows them: `12 orders since Mar 2025, the last on 3 Nov`. The
  /// orders the list from before this POS counts for them are counted in, and said: `40 orders since
  /// Mar 2012, the last on 3 Nov, 38 of them before this POS`. "Since" is said only where it is known for
  /// every order counted (the website's part of the list says when somebody ordered last, never first).
  String summary(DateTime now) {
    final here = firstMs != null && lastMs != null && orders > 0 ? orders : 0;
    final list = before;
    final then = list != null && list.orders > 0 ? list.orders : 0;
    final all = here + then;
    if (all <= 0) return list == null ? 'No orders from this number yet' : 'On the customer list, no orders yet';
    final firsts = [if (here > 0) firstMs, if (then > 0) list?.firstMs];
    final lasts = [if (here > 0) ?lastMs, if (then > 0) ?list?.lastMs];
    final since = firsts.contains(null) ? null : firsts.nonNulls.reduce(math.min);
    final last = lasts.isEmpty ? null : lasts.reduce(math.max);
    final on = last == null ? null : _on(dayLabel(last, now));
    if (all == 1) return ['1 order${then > 0 ? ' before this POS' : ''}', ?on].join(', ');
    return [
      since == null ? '$all orders' : '$all orders since ${monthLabel(since)}',
      if (on != null) 'the last $on',
      if (then > 0) here > 0 ? '$then of them before this POS' : 'all before this POS',
    ].join(', ');
  }

  static String _on(String day) => day == 'today' || day == 'yesterday' ? day : 'on $day';
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// A day as a person says it on the terminal's clock: `today`, `yesterday`, `3 Nov`, or `3 Nov 2025` for
/// a day of another year.
String dayLabel(int ms, DateTime now) {
  final at = DateTime.fromMillisecondsSinceEpoch(ms);
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(at.year, at.month, at.day)).inDays;
  if (days == 0) return 'today';
  if (days == 1) return 'yesterday';
  final day = '${at.day} ${_months[at.month - 1]}';
  return at.year == now.year ? day : '$day ${at.year}';
}

/// `Mar 2025`.
String monthLabel(int ms) {
  final at = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${_months[at.month - 1]} ${at.year}';
}

/// A dish of a past order as the menu sells it today, ready to go on a new order.
class AgainLine {
  const AgainLine({
    required this.item,
    required this.qty,
    required this.request,
    this.note = '',
    this.unitPrice,
    this.was,
    this.course,
  });

  factory AgainLine.fromJson(Map<String, dynamic> json) => AgainLine(
    item: json['item'] as String? ?? '',
    qty: (json['qty'] as num?)?.toInt() ?? 1,
    request: (json['request'] as Map).cast<String, dynamic>(),
    note: json['note'] as String? ?? '',
    unitPrice: json['unit_price'] as String?,
    was: json['was'] as String?,
    course: json['course'] is String && (json['course'] as String).isNotEmpty ? json['course'] as String : null,
  );

  final String item;
  final int qty;

  /// The dish and its choices as they were picked then, as the hub prices a line.
  final Map<String, dynamic> request;
  final String note;

  /// What one costs today, and what one cost on the past order.
  final String? unitPrice;
  final String? was;

  /// The course the menu serves the dish in today (docs/own-course.md), where it names one: what a table's
  /// check with no course picked sends it to. Never the course it was in on the past order.
  final String? course;

  bool get priceMoved {
    final now = double.tryParse(unitPrice ?? ''), then = double.tryParse(was ?? '');
    return now != null && then != null && now != then;
  }

  /// Whether this app reads the dish's choices as they were kept. An order from long ago may hold them in
  /// a shape the order screen cannot draw; such a dish is left off and named, not put on a check it breaks.
  bool get readable {
    try {
      LineRequest.fromJson(request);
      return true;
    } on TypeError {
      return false;
    }
  }
}

/// A dish of a past order that cannot be had again as it was, and why.
class AgainMissing {
  const AgainMissing({required this.item, required this.qty, required this.why});

  factory AgainMissing.fromJson(Map<String, dynamic> json) => AgainMissing(
    item: json['item'] as String? ?? '',
    qty: (json['qty'] as num?)?.toInt() ?? 1,
    why: json['why'] as String? ?? '',
  );

  final String item;
  final int qty;
  final String why;
}

/// "Same again": a past order's dishes at today's menu, and the ones that are not added.
class Again {
  const Again({this.lines = const [], this.missing = const []});

  factory Again.fromJson(Map<String, dynamic> json) {
    final all = [for (final l in json['lines'] as List? ?? const []) AgainLine.fromJson(l as Map<String, dynamic>)];
    return Again(
      lines: [
        for (final l in all)
          if (l.readable) l,
      ],
      missing: [
        for (final m in json['missing'] as List? ?? const []) AgainMissing.fromJson(m as Map<String, dynamic>),
        for (final l in all)
          if (!l.readable)
            AgainMissing(item: l.item, qty: l.qty, why: 'Its choices could not be read. Ring it in by hand.'),
      ],
    );
  }

  final List<AgainLine> lines;
  final List<AgainMissing> missing;

  /// What the operator is told once the dishes are on the new order: how many went on, which prices are
  /// not what they were, and which dishes were left off and why, so the customer hears it on the call.
  String get said {
    final dishes = lines.fold<int>(0, (n, l) => n + l.qty);
    final parts = <String>[
      if (lines.isEmpty) 'Nothing was added.' else 'Same again: $dishes ${dishes == 1 ? 'dish' : 'dishes'} added.',
      for (final l in lines)
        if (l.priceMoved) '${l.item} is \$${l.unitPrice} now, was \$${l.was}.',
      for (final m in missing) 'NOT added: ${m.qty > 1 ? '${m.qty} ' : ''}${m.item}. ${m.why}',
    ];
    return parts.join(' ');
  }

  /// Whether [said] tells of anything but dishes added: a price that moved or a dish left off.
  bool get needsTelling => missing.isNotEmpty || lines.any((l) => l.priceMoved);
}
