/// Counter mode and takeout (architecture section 12): the quote times a manager sets per channel, what the
/// to-go dialog collects, and what the pay-first dialog hands back.
library;

import 'delivery_fee.dart';
import 'order_fields.dart';
import 'voids.dart' show VoidReason;

/// The kitchen is behind tonight: [minutes] more on every quote made until [until] (the end of the night, as
/// the hub works it out), set by the manager [by]. Orders already promised keep their time.
class Rush {
  const Rush({required this.minutes, required this.until, this.by = ''});

  static Rush? fromJson(Object? json) => json is Map && (json['minutes'] as num? ?? 0) > 0
      ? Rush(
          minutes: (json['minutes'] as num).toInt(),
          until: (json['until'] as num? ?? 0).toInt(),
          by: json['by']?.toString() ?? '',
        )
      : null;

  final int minutes;
  final int until; // wall-clock ms
  final String by;

  /// Whether it still adds its minutes at [at]: a rush left on is over when its night is.
  bool runsAt(DateTime at) => minutes > 0 && at.millisecondsSinceEpoch < until;
}

/// How many minutes each channel promises a takeout order, and which channels may pay at pickup instead of
/// before the kitchen sees the order (`GET /settings/quotes`). On top of the channel's minutes come the
/// [rush] a manager set for tonight, and [bigMinutes] for an order of [bigDishes] dishes or more.
class Quotes {
  const Quotes({
    this.minutes = const {'counter': 15, 'phone': 20, 'online': 25, 'delivery': 45, 'catering': cateringLead},
    this.payAtPickup = const ['phone'],
    this.rush,
    this.bigDishes = 0,
    this.bigMinutes = 0,
    this.takesRush = false,
    this.takesBigOrders = false,
    this.delivers = false,
    this.emails = false,
    this.presets = standardPresets,
    this.takesPresets = false,
  });

  factory Quotes.fromJson(Map<String, dynamic> json) {
    final big = json['big_orders'] as Map? ?? const {};
    return Quotes(
      minutes: {
        for (final e in (json['minutes'] as Map? ?? const {}).entries) e.key as String: (e.value as num).toInt(),
      },
      payAtPickup: List<String>.from(json['pay_at_pickup'] as List? ?? const []),
      rush: Rush.fromJson(json['rush']),
      bigDishes: (big['dishes'] as num? ?? 0).toInt(),
      bigMinutes: (big['minutes'] as num? ?? 0).toInt(),
      takesRush: json.containsKey('rush'),
      takesBigOrders: json.containsKey('big_orders'),
      delivers: json['delivers'] == true,
      emails: json['emails'] == true,
      presets: json['presets'] is List
          ? [
              for (final minutes in json['presets'] as List)
                if (minutes is num && minutes > 0) minutes.toInt(),
            ]
          : standardPresets,
      takesPresets: json['presets'] is List,
    );
  }

  /// The time buttons a to-go order offers until a manager sets them: 15 minutes, 30 minutes, an hour.
  static const standardPresets = [15, 30, 60];

  /// The most of them a location keeps: a phone's row holds no more.
  static const presetsMax = 4;

  final Map<String, int> minutes;
  final List<String> payAtPickup;

  /// The rush as the hub last gave it; it may have run out since (see [rushAt]).
  final Rush? rush;

  /// An order of this many dishes or more is promised [bigMinutes] later. 0 for either: no such rule.
  final int bigDishes;
  final int bigMinutes;

  /// Whether the hub that answered knows of the rush, and of big orders: one older than them is offered
  /// neither.
  final bool takesRush;
  final bool takesBigOrders;

  /// Whether the hub that answered marks an order brought to the customer on its tickets and its bill
  /// (docs/delivery.md). One older than that prints a delivery like an order that is picked up, so a form
  /// offers Delivery on a catering order alone, as before.
  final bool delivers;

  /// Whether the hub that answered keeps the email address typed on a to-go order (docs/order-details.md).
  /// One older than that would drop it without a word, so the order's details ask for none.
  final bool emails;

  /// The times from now, in minutes, a to-go order offers as buttons between **ASAP** and **Later**
  /// (docs/order-details.md, "When it is for"), the soonest first. A manager sets them with the quote times.
  final List<int> presets;

  /// Whether the hub that answered keeps those buttons. One older than them is shown the standard ones,
  /// which work on any hub (a button names the order's time, as a time picked by hand does), and a manager
  /// is offered none to change.
  final bool takesPresets;

  /// The channel's own minutes, as a manager set them. For catering they are how long before its time the
  /// kitchen gets the ticket; a hub from before catering had a lead of its own says nothing, and the hour
  /// stands. An order taken by hand that is brought to the customer ([delivery], docs/delivery.md) takes the
  /// minutes set for Delivery, whoever took it: they are for the cooking and the drive. (A catering order
  /// keeps its lead: its time is the customer's.)
  int baseFor(String channel, {bool delivery = false}) => delivery && channel != 'catering'
      ? minutes['delivery'] ?? deliveryMinutes
      : minutes[channel] ?? (channel == 'catering' ? cateringLead : 15);

  /// The minutes the rush adds to a quote made at [at]. An order the customer named a time for ([promised])
  /// takes them only when that time is still within the rush's night: tonight's rush says nothing about
  /// tomorrow's lunch.
  int rushAt(DateTime at, {DateTime? promised}) {
    final rush = this.rush;
    if (rush == null || !rush.runsAt(at)) return 0;
    if (promised != null && !rush.runsAt(promised)) return 0;
    return rush.minutes;
  }

  /// What a new order on [channel] is quoted at [at] (now, unless a test says otherwise): the channel's
  /// minutes, or Delivery's for one that is brought to the customer, and the rush.
  ///
  /// Where live traffic is on and the hub said how long the drive is at this minute ([drive],
  /// docs/delivery.md, "Live traffic"), a delivery for now is promised the minutes the kitchen needs and
  /// that drive, in place of Delivery's minutes. One the customer named a time for ([promised]) is not,
  /// and no catering order: the roads at this minute say nothing of then.
  int minutesFor(String channel, {DateTime? at, DateTime? promised, bool delivery = false, DriveNow? drive}) {
    final live = delivery && channel != 'catering' && promised == null ? drive : null;
    return (live?.promise ?? baseFor(channel, delivery: delivery)) + rushAt(at ?? DateTime.now(), promised: promised);
  }

  /// The minutes an order of [dishes] dishes takes on top of its quote.
  int extraFor(int dishes) => bigDishes > 0 && bigMinutes > 0 && dishes >= bigDishes ? bigMinutes : 0;

  /// Whether an order on [channel] may go to the kitchen with money still to collect. A catering order
  /// always may: it is taken days ahead on a deposit, or on none, and the rest is paid when it is handed
  /// over.
  bool mayPayAtPickup(String channel) => channel == 'catering' || payAtPickup.contains(channel);

  /// What a manager's save sends: the rush is set by itself (`PUT /settings/rush`).
  Map<String, dynamic> toJson() => {
    'minutes': minutes,
    'pay_at_pickup': payAtPickup,
    if (takesBigOrders) 'big_orders': {'dishes': bigDishes, 'minutes': bigMinutes},
    if (takesPresets) 'presets': presets,
  };
}

/// A time button of a to-go order in words: "15 min", "1 hr", "1 hr 30", "2 hr".
String presetLabel(int minutes) {
  if (minutes < 60) return '$minutes min';
  final rest = minutes % 60;
  return rest == 0 ? '${minutes ~/ 60} hr' : '${minutes ~/ 60} hr $rest';
}

/// How long before it must start cooking an order for later is marked on the list of checks.
const startsSoon = Duration(minutes: 15);

/// Where a to-go order for later stands against the clock, for the list of checks.
enum LaterStage {
  /// Not for later, already with the kitchen or done: nothing to mark.
  none,

  /// Its time to start cooking is more than [startsSoon] away.
  waiting,

  /// It starts cooking within [startsSoon].
  soon,

  /// Its time to start has come and it was never sent, so no ticket will print for it.
  unsent,
}

/// When an order for [promisedAt], quoted [quotedMinutes], must start cooking: the hub prints its ticket
/// then, if it was sent.
DateTime startsAt(int promisedAt, int quotedMinutes) =>
    DateTime.fromMillisecondsSinceEpoch(promisedAt).subtract(Duration(minutes: quotedMinutes));

/// Where an open to-go order stands at [now]. Only an order the customer named a time for ([forLater]) is
/// marked, and only until the kitchen has it: one sent in time prints by itself when it must start.
LaterStage laterStage({
  required bool forLater,
  required int? promisedAt,
  required int quotedMinutes,
  required bool sent,
  required DateTime now,
}) {
  if (!forLater || promisedAt == null) return LaterStage.none;
  final start = startsAt(promisedAt, quotedMinutes);
  if (!now.isBefore(start)) return sent ? LaterStage.none : LaterStage.unsent;
  return now.isBefore(start.subtract(startsSoon)) ? LaterStage.waiting : LaterStage.soon;
}

/// The next moment after [now] at which [laterStage] of such an order changes, or null when it will not.
DateTime? laterStageChanges({required int promisedAt, required int quotedMinutes, required DateTime now}) {
  final start = startsAt(promisedAt, quotedMinutes);
  final soon = start.subtract(startsSoon);
  if (now.isBefore(soon)) return soon;
  return now.isBefore(start) ? start : null;
}

/// The channels an operator takes orders on by hand; online and delivery orders come in on their own.
const handChannels = ['counter', 'phone', 'catering'];

/// How long before its time the kitchen gets a catering order's ticket, until a manager sets it.
const cateringLead = 60;

/// How long a delivery is quoted, until a manager sets it (the quote times' "Delivery").
const deliveryMinutes = 45;

/// How a to-go order leaves: the customer comes for it, or it is brought to an address (docs/delivery.md).
const handovers = ['pickup', 'delivery'];

String handoverLabel(String handover) => handover == 'delivery' ? 'Delivery' : 'Pickup';

/// The longest an address or a note for the event or the driver is kept.
const eventTextMax = 200;

/// What an event needs beyond a name and a time (docs/catering.md): how many it feeds, how it leaves, where
/// to, and whatever else the kitchen or the driver must know. Any to-go order says how it leaves, and one
/// that is delivered where to, with a note for the driver (docs/delivery.md); only a catering order counts
/// guests.
class EventDetails {
  const EventDetails({this.guests, this.handover = 'pickup', this.address = '', this.note = ''});

  /// As an order carries them: `event_guests`, `handover`, `address`, `event_note`. (The head count is not a
  /// table's `guests`, which the reports count as covers.)
  factory EventDetails.of(Map<String, dynamic> fields) => EventDetails(
    guests: switch (fields['event_guests']) {
      final int n when n > 0 => n,
      _ => null,
    },
    handover: fields['handover'] == 'delivery' ? 'delivery' : 'pickup',
    address: oneLine(fields['address']),
    note: oneLine(fields['event_note']),
  );

  final int? guests;
  final String handover;
  final String address;
  final String note;

  bool get delivered => handover == 'delivery';

  /// What goes on the order. An address is kept only for a delivery; a field left empty is written empty,
  /// so one taken off an order is gone from it.
  Changed toFields() => Changed([
    Fields.eventGuests.orOff(guests),
    Fields.handover(handover),
    Fields.address(delivered ? address : ''),
    Fields.eventNote(note),
  ]);

  /// "30 guests · Delivery · 12 Main St, Winchester · Set up by 11:30, side door".
  String get words => [
    if (guests != null) guests == 1 ? '1 guest' : '$guests guests',
    handoverLabel(handover),
    if (delivered && address.isNotEmpty) address,
    if (note.isNotEmpty) note,
  ].join(' · ');

  @override
  bool operator ==(Object other) =>
      other is EventDetails &&
      other.guests == guests &&
      other.handover == handover &&
      (delivered ? other.address == address : true) &&
      other.note == note;

  @override
  int get hashCode => Object.hash(guests, handover, delivered ? address : '', note);
}

/// How a to-go order leaves as its details were changed on the order: what its event needs (on any other
/// order, whether it is picked up or delivered, where to and the note for the driver), and the delivery fee
/// picked ([FeePick]) when that changed: null leaves the order's fee as it is. With a fee comes what the map
/// said of the address ([Measured]), when the hub was asked; and the drive as the roads are right now
/// ([DriveNow]), where the details asked for it.
typedef Leaving = ({EventDetails event, String? fee, Measured? measured, DriveNow? drive});

/// A text on one line, as the hub keeps it.
String oneLine(Object? text) => (text?.toString() ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');

/// One of a split table's checks that still owes something, as the box that takes the money lists it: its
/// number, what it is called ("Check 2", "Bag 2 · Office") and how much it owes (docs/split.md, "Paying").
typedef ToPay = ({int check, String name, String due});

/// What the pay-first dialog hands back: cash with what was tendered, paid elsewhere with a note, or
/// nothing taken yet (pay at pickup, where the location allows it for the channel). Of a check that is to
/// close it may say that nobody paid, and why ([unpaid]).
class PayChoice {
  const PayChoice({this.method, this.amount, this.tendered, this.note = '', this.check, this.unpaid});

  final String? method; // cash | elsewhere | null: pay at pickup, or not paid at all

  /// What is taken: the whole of what is due, or a part of it (a deposit). Null when nothing is.
  final String? amount;
  final String? tendered;
  final String note;

  /// The one of a split table's checks the money is for; null where it is the table's.
  final int? check;

  /// Why the check closes with the money owed, one of the location's reasons for it (docs/voids.md).
  final VoidReason? unpaid;

  bool get takesMoney => method != null;
}

String channelLabel(String channel) => switch (channel) {
  'counter' => 'Counter',
  'phone' => 'Phone',
  'online' => 'Online',
  'delivery' => 'Delivery',
  'catering' => 'Catering',
  _ => channel,
};

/// 18:05 for a promised time, on the terminal's clock.
String clockTime(int ms) {
  final at = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Sat 21 Nov": a day an order is for, with its weekday, since that is what a customer names.
String dayName(DateTime day) => '${_weekdays[day.weekday - 1]} ${day.day} ${_months[day.month - 1]}';

/// The day [day] is, as seen from [now]: "today", "tomorrow", or "Sat 21 Nov".
String dayAhead(DateTime day, DateTime now) {
  final days = DateTime(day.year, day.month, day.day).difference(DateTime(now.year, now.month, now.day)).inHours / 24;
  return switch (days.round()) {
    0 => 'today',
    1 => 'tomorrow',
    _ => dayName(day),
  };
}

/// When an order is for, as a list says it at [now]: "18:05" today, "tomorrow 12:00", "Sat 21 Nov 12:00".
String whenFor(int ms, DateTime now) {
  final day = dayAhead(DateTime.fromMillisecondsSinceEpoch(ms), now);
  return day == 'today' ? clockTime(ms) : '$day ${clockTime(ms)}';
}

/// The same in the fewest letters, for a line with little room: "18:05" today, "Sat 18:05" any other day.
String whenShort(int ms, DateTime now) {
  final at = DateTime.fromMillisecondsSinceEpoch(ms);
  final today = at.year == now.year && at.month == now.month && at.day == now.day;
  return today ? clockTime(ms) : '${_weekdays[at.weekday - 1]} ${clockTime(ms)}';
}

/// A to-go order's stage in words. One that was brought to the customer ([delivery]) was not picked up.
String stageLabel(String stage, {bool delivery = false}) => switch (stage) {
  'ready' => 'Ready',
  // a delivery that left with its driver; an order the customer comes for is never out
  'out' => delivery ? 'Out' : '',
  'picked_up' => delivery ? 'Delivered' : 'Picked up',
  _ => '',
};
