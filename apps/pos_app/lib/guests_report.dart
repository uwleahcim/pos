import 'customers.dart' show phoneDigits;
import 'phone.dart' show formatPhoneNumber;
import 'points.dart';

/// The guest list as the hub reckons it (`GET /reports/guests`, docs/guest-list.md): every customer who
/// ordered with a phone number in the last year, with how often they came, what they spent, when they were
/// last here and what they order most, and who is a regular, new, or stopped coming. The hub does every
/// sum; this is its answer read into names, the lists picked out of it ([guestsOf]), the order the screen
/// puts them in ([sortedGuests]) and the ones a name or number finds ([guestsNamed]). Amounts stay the
/// hub's own words ("109.65"). Beside each guest stand the note and the tags the restaurant keeps about
/// them; a manager writes both from the list ([GuestKept] is what the hub then keeps), and a tag is a list
/// of its own ([guestsTagged]). A number that carries a tag and has no order in the year is listed too
/// ([GuestsReport.tagged]): a guest tagged from their reservation or their line of the waitlist before
/// their first order. Its row has no visit and nothing spent, and it is counted in none of the hub's sums.
/// Where the owner set a rate, each guest has points too (docs/points.md): earned on the checks they paid,
/// reckoned by the hub like every other figure here ([GuestsReport.points] is the rules they were earned by).

String _s(Object? value, [String or = '']) => value is String ? value : or;
int _i(Object? value) => value is num ? value.toInt() : 0;
DateTime _day(Object? value) => DateTime.tryParse(_s(value)) ?? DateTime(2000);
List<Map<String, dynamic>> _rows(Object? value) => [
  if (value is List)
    for (final row in value)
      if (row is Map) row.cast<String, dynamic>(),
];
List<String> _words(Object? value) => [
  if (value is List)
    for (final word in value)
      if (word is String) word,
];

/// A dish with how many of it: one of a guest's favourites, or one dish of a visit.
class GuestDish {
  const GuestDish({required this.name, this.item, this.count = 0});

  factory GuestDish.fromJson(Map<String, dynamic> json) => GuestDish(
    name: _s(json['name']),
    item: json['item'] is String ? json['item'] as String : null,
    count: _i(json['count']),
  );

  final String name;

  /// The dish's code on the menu; null for one the menu no longer has, or one that was typed in.
  final String? item;
  final int count;
}

/// One guest: a phone number that ordered in the year the list reads, or one that carries a tag and did
/// not ([ordered] tells them apart).
class Guest {
  const Guest({
    required this.phone,
    this.name = '',
    this.note = '',
    this.tags = const [],
    this.visits = 0,
    this.paid,
    this.spent = '0.00',
    this.perVisit,
    required this.last,
    required this.first,
    this.sinceMs = 0,
    this.ordersEver = 0,
    this.lately = 0,
    this.regular = false,
    this.lapsed = false,
    this.isNew = false,
    this.favourites = const [],
    this.points = 0,
    this.pointsSpent = 0,
    this.backWaits = 0,
    this.backAway,
  });

  factory Guest.fromJson(Map<String, dynamic> json) => Guest(
    phone: _s(json['phone']),
    name: _s(json['name']),
    note: _s(json['note']),
    tags: _words(json['tags']),
    visits: _i(json['visits']),
    paid: json['paid'] is num ? _i(json['paid']) : null,
    spent: _s(json['spent'], '0.00'),
    perVisit: json['per_visit'] is String ? json['per_visit'] as String : null,
    last: _day(json['last']),
    first: _day(json['first']),
    sinceMs: _i(json['since_ms']),
    ordersEver: _i(json['orders_ever']),
    lately: _i(json['lately']),
    regular: json['regular'] == true,
    lapsed: json['lapsed'] == true,
    isNew: json['new'] == true,
    favourites: [for (final row in _rows(json['favourites'])) GuestDish.fromJson(row)],
    points: _i(json['points']),
    pointsSpent: _i(json['points_spent']),
    backWaits: _i(json['back_waits']),
    backAway: json['back_away'] is num ? _i(json['back_away']) : null,
  );

  /// The number's digits: what tells one guest from another.
  final String phone;

  /// The name on their latest order that has one; empty when none has. For a guest with no order in the
  /// year, the name they were tagged by (the one on their reservation or their party).
  final String name;

  /// The line the restaurant keeps about them, written on the to-go form or from the guest list.
  final String note;

  /// The tags a manager put on them ("VIP"), in the order of the alphabet.
  final List<String> tags;

  /// Their visits of the year: their orders that had a dish on them, and the tables they were seated at
  /// that did.
  final int visits;

  /// How many of those they paid: a table's check counts its money for one of its guests, the one who
  /// pays (docs/guest-list.md, "Who pays"). Null from a hub that does not say, where every visit was the
  /// guest's own check.
  final int? paid;

  /// What the visits they paid came to before tax, charges and tips, less comps and discounts, and what
  /// that is a visit they paid.
  final String spent;
  final String? perVisit;

  /// The days of their latest and of their first visit of the year. A guest with no visit in it has
  /// neither: both are then a day long before any list, so such a guest is last by "Latest".
  final DateTime last;
  final DateTime first;

  /// When the first order they ever placed was opened, and how many they ever placed: these two look past
  /// the year, and are what the to-go form says of a caller. 0 and 0 for a number that never ordered.
  final int sinceMs;
  final int ordersEver;

  /// Their visits in the days a regular is reckoned over.
  final int lately;
  final bool regular;

  /// Stopped coming.
  final bool lapsed;
  final bool isNew;

  /// The dishes they ordered most, the most ordered first.
  final List<GuestDish> favourites;

  /// The points they have now: earned on the checks they paid, by the rules of the day of each, less the
  /// ones older than points last (docs/points.md). 0 where no rate was set, and from a hub older than
  /// points.
  final int points;

  /// Of the points they earned in the year, how many they spent on checks since (docs/points.md,
  /// "Spending points"). They are off [points] already. 0 from a hub older than spending.
  final int pointsSpent;

  /// The bonus for coming back that waits for them today (docs/points.md, "The bonus that waits"): they
  /// were on a check before and on none for the days the owner set, so the next check they pay earns it.
  /// 0 where none waits: they are not away that long, no bonus is set, or the hub is older than this.
  final int backWaits;

  /// How many days they have been on no check, where a bonus waits for them; null where none does.
  final int? backAway;

  /// "50 points if they come back", beside a guest a bonus waits for; null beside every other.
  String? get backSaid => backWaits > 0 ? '${pointsWords(backWaits)} if they come back' : null;

  /// "On no check for 75 days: 50 points wait for them, on the next check they pay."; null where none
  /// waits. What whoever rings them up can tell them.
  String? get backWords {
    if (backWaits <= 0) return null;
    final away = backAway;
    final wait = backWaits == 1 ? '1 point waits' : '${pointsWords(backWaits)} wait';
    return '${away == null ? 'Away' : 'On no check for ${daysAwayWords(away)}'}: $wait for them, '
        'on the next check they pay.';
  }

  num get money => double.tryParse(spent) ?? 0;

  /// "paid 3 of 5": said only of a guest who was at a table somebody else paid, or nobody was said to.
  String? get paidWords => switch (paid) {
    final paid? when paid < visits => 'paid $paid of $visits',
    _ => null,
  };

  /// Whether they ordered in the year the list reads. A guest who did not is in the list for the tags
  /// they carry.
  bool get ordered => visits > 0;

  /// The number as people read it.
  String get number => formatPhoneNumber(phone);

  /// What the list calls them: their name, or their number when no order of theirs has a name.
  String get called => name.isEmpty ? number : name;

  /// Whether they carry [tag], whatever its capitals.
  bool carries(String tag) => tags.any((mine) => mine.toLowerCase() == tag.toLowerCase());

  /// The same guest with the note and the tags as the hub keeps them now.
  Guest kept({required String note, required List<String> tags}) => Guest(
    phone: phone,
    name: name,
    note: note,
    tags: tags,
    visits: visits,
    paid: paid,
    spent: spent,
    perVisit: perVisit,
    last: last,
    first: first,
    sinceMs: sinceMs,
    ordersEver: ordersEver,
    lately: lately,
    regular: regular,
    lapsed: lapsed,
    isNew: isNew,
    favourites: favourites,
    points: points,
    pointsSpent: pointsSpent,
    backWaits: backWaits,
    backAway: backAway,
  );
}

/// A tag there is to offer, with how many guests of the list carry it.
class GuestTag {
  const GuestTag(this.tag, [this.guests = 0]);

  factory GuestTag.fromJson(Map<String, dynamic> json) => GuestTag(_s(json['tag']), _i(json['guests']));

  final String tag;
  final int guests;
}

/// What the hub keeps about a guest after a manager wrote it from the list (`PUT /reports/guests/<digits>`):
/// the note and the tags, each with who wrote it last and when.
class GuestKept {
  const GuestKept({
    required this.phone,
    this.note = '',
    this.noteBy = '',
    this.noteMs,
    this.tags = const [],
    this.tagsBy = '',
    this.tagsMs,
  });

  factory GuestKept.fromJson(Map<String, dynamic> json) => GuestKept(
    phone: _s(json['phone']),
    note: _s(json['note']),
    noteBy: _s(json['note_by']),
    noteMs: json['note_ms'] is num ? _i(json['note_ms']) : null,
    tags: _words(json['tags']),
    tagsBy: _s(json['tags_by']),
    tagsMs: json['tags_ms'] is num ? _i(json['tags_ms']) : null,
  );

  final String phone;
  final String note;
  final String noteBy;
  final int? noteMs;
  final List<String> tags;
  final String tagsBy;
  final int? tagsMs;
}

/// What the box that tags a guest is handed where the guest list was not read, at a reservation or a party
/// on the waitlist (`GET /reports/guests/tags`): the [tags] on offer, what a guest's tags are held to, and
/// the tags the number [carried] when it was asked. The number need not have ordered.
class TagBox {
  const TagBox({
    this.tags = const [],
    this.tagMax = 24,
    this.tagsMost = 6,
    this.phone = '',
    this.carried = const [],
    this.tagsBy = '',
    this.tagsMs,
  });

  factory TagBox.fromJson(Map<String, dynamic> json) => TagBox(
    tags: [for (final row in _rows(json['tags'])) GuestTag.fromJson(row)],
    tagMax: json['tag_max'] is num ? _i(json['tag_max']) : 24,
    tagsMost: json['tags_most'] is num ? _i(json['tags_most']) : 6,
    phone: _s(json['phone']),
    carried: _words(json['carried']),
    tagsBy: _s(json['tags_by']),
    tagsMs: json['tags_ms'] is num ? _i(json['tags_ms']) : null,
  );

  /// Every tag there is to offer, the one most numbers carry first.
  final List<GuestTag> tags;
  final int tagMax;
  final int tagsMost;

  /// The number's digits, as the hub read them.
  final String phone;

  /// The tags the number carries now, and who put them on last and when.
  final List<String> carried;
  final String tagsBy;
  final int? tagsMs;
}

/// What the whole list comes to.
class GuestTotals {
  const GuestTotals({
    this.guests = 0,
    this.visits = 0,
    this.spent = '0.00',
    this.perVisit,
    this.regulars = 0,
    this.lapsed = 0,
    this.fresh = 0,
    this.points = 0,
    this.pointsSpent = 0,
    this.backWaiting,
  });

  factory GuestTotals.fromJson(Map<String, dynamic> json) => GuestTotals(
    guests: _i(json['guests']),
    visits: _i(json['visits']),
    spent: _s(json['spent'], '0.00'),
    perVisit: json['per_visit'] is String ? json['per_visit'] as String : null,
    regulars: _i(json['regulars']),
    lapsed: _i(json['lapsed']),
    fresh: _i(json['new']),
    points: _i(json['points']),
    pointsSpent: _i(json['points_spent']),
    backWaiting: json['back_waiting'] is num ? _i(json['back_waiting']) : null,
  );

  final int guests;
  final int visits;
  final String spent;
  final String? perVisit;
  final int regulars;
  final int lapsed;

  /// The new guests.
  final int fresh;

  /// The points all the guests have between them.
  final int points;

  /// And the points they spent on checks between them.
  final int pointsSpent;

  /// How many guests of the list a bonus for coming back waits for today, the tagged with no order among
  /// them. Null from a hub that does not say what waits.
  final int? backWaiting;
}

class GuestsReport {
  const GuestsReport({
    required this.first,
    required this.last,
    this.days = 365,
    this.regularVisits = 3,
    this.regularDays = 90,
    this.lapsedDays = 60,
    this.newDays = 30,
    this.nowMs = 0,
    this.guests = const [],
    this.tagged = const [],
    this.totals = const GuestTotals(),
    this.tags = const [],
    this.keeps = false,
    this.noteMax = 120,
    this.tagMax = 24,
    this.tagsMost = 6,
    this.saysPaid = false,
    this.waiting = 0,
    this.waitingNet = '0.00',
    this.points,
    this.byHand,
  });

  factory GuestsReport.fromJson(Map<String, dynamic> json) {
    final waits = json['waiting'];
    // a row with a visit belongs to the guests who ordered, whatever list it came in
    final tagged = [
      for (final row in _rows(json['tagged']))
        if (_i(row['visits']) == 0 && _words(row['tags']).isNotEmpty) Guest.fromJson(row),
    ];
    return GuestsReport(
      first: _day(json['first']),
      last: _day(json['last']),
      days: json['days'] is num ? _i(json['days']) : 365,
      regularVisits: json['regular_visits'] is num ? _i(json['regular_visits']) : 3,
      regularDays: json['regular_days'] is num ? _i(json['regular_days']) : 90,
      lapsedDays: json['lapsed_days'] is num ? _i(json['lapsed_days']) : 60,
      newDays: json['new_days'] is num ? _i(json['new_days']) : 30,
      nowMs: _i(json['now_ms']),
      guests: [for (final row in _rows(json['guests'])) Guest.fromJson(row)],
      tagged: tagged,
      totals: GuestTotals.fromJson((json['totals'] as Map?)?.cast<String, dynamic>() ?? const {}),
      tags: _mostFirst([
        for (final row in _rows(json['tags']))
          if (_s(row['tag']).isNotEmpty)
            // the hub counts the guests who ordered; the list shows the tagged ones with no order too
            GuestTag(_s(row['tag']), _i(row['guests']) + tagged.where((guest) => guest.carries(_s(row['tag']))).length),
      ]),
      keeps: json['tags'] is List,
      noteMax: json['note_max'] is num ? _i(json['note_max']) : 120,
      tagMax: json['tag_max'] is num ? _i(json['tag_max']) : 24,
      tagsMost: json['tags_most'] is num ? _i(json['tags_most']) : 6,
      saysPaid: waits is Map,
      waiting: waits is Map ? _i(waits['checks']) : 0,
      waitingNet: waits is Map ? _s(waits['net'], '0.00') : '0.00',
      points: json['points'] is Map ? PointsRules.fromJson((json['points'] as Map).cast<String, dynamic>()) : null,
      byHand: HandTotals.of(json['points_by_hand']),
    );
  }

  /// The tags with the one most guests carry first, then by the alphabet: the order the hub hands them in.
  static List<GuestTag> _mostFirst(List<GuestTag> tags) => tags
    ..sort((a, b) {
      final most = b.guests.compareTo(a.guests);
      return most != 0 ? most : a.tag.toLowerCase().compareTo(b.tag.toLowerCase());
    });

  /// The days the list reads, the running one the last of them.
  final DateTime first;
  final DateTime last;
  final int days;

  /// What the three lists mean: a regular came [regularVisits] times or more in the last [regularDays]
  /// days; a guest who stopped coming came that often in the year and not for [lapsedDays] days; a new
  /// guest placed their first order ever in the last [newDays] days.
  final int regularVisits;
  final int regularDays;
  final int lapsedDays;
  final int newDays;
  final int nowMs;

  /// The guests who ordered in the year, the one who spent most first.
  final List<Guest> guests;

  /// The numbers that carry a tag and have no order in the year, by name: a guest tagged from their
  /// reservation or their line of the waitlist before their first order, or one of long ago. Empty from a
  /// hub older than listing them.
  final List<Guest> tagged;

  /// What the guests who ordered come to. The [tagged] ones are in none of these sums.
  final GuestTotals totals;

  /// Every tag there is to offer: the ones some guest carries and the standard ones, the one most guests
  /// of the list carry first. A tag's count is of everybody the list shows: [guests] and [tagged].
  final List<GuestTag> tags;

  /// Everybody the list shows: the guests who ordered, then the tagged ones who did not.
  List<Guest> get everyone => tagged.isEmpty ? guests : [...guests, ...tagged];

  /// Whether this hub keeps tags, and takes a note written from the list. One older than that does not
  /// say [tags] at all: the list is then only read, as it was.
  final bool keeps;

  /// What the hub holds a note and the tags to: the letters of a note, the letters of a tag, and how many
  /// tags a guest carries at most.
  final int noteMax;
  final int tagMax;
  final int tagsMost;

  /// Whether this hub takes who paid a check from the guest list, afterwards (docs/guest-list.md, "Who
  /// paid, said afterwards"). One older than that does not say [waiting] at all.
  final bool saysPaid;

  /// How many checks of the year wait for who paid (several guests sat on them and nobody said which of
  /// them pays), and what they come to: money that counts for no guest until somebody says.
  final int waiting;
  final String waitingNet;

  /// The rules the guests' points were earned by, as they stand today (docs/points.md). Null from a hub
  /// older than points.
  final PointsRules? points;

  /// Whether the list says points at all: a rate was set at some time. Until then there is none to say.
  bool get hasPoints => points?.ever ?? false;

  /// Whether the guests a bonus for coming back waits for are a list of their own: the hub says who they
  /// are, and the owner set a bonus that is given today. Until then there is no word of it on the screen.
  bool get saysBackWaiting => totals.backWaiting != null && (points?.earning.backWords != null);

  /// What the managers gave and took by hand in the year (docs/points.md, "By hand"); null from a hub that
  /// takes no change by hand.
  final HandTotals? byHand;

  /// What one change by hand is held to, where a manager can make one here: the list says points and the
  /// hub takes changes. Null where there is no such thing to offer.
  HandRules? get handRules => hasPoints ? points?.byHand : null;

  /// The tags some guest of the list carries: each is a list of its own.
  List<GuestTag> get carried => [
    for (final tag in tags)
      if (tag.guests > 0) tag,
  ];

  /// The list after the hub kept [now] about one of its guests: that guest with the note and the tags as
  /// they are kept, and every tag counted again. A tag nobody of the list carries any more is still one to
  /// offer until the list is read again. A guest with no order who carries no tag any more has nothing to
  /// be in the list for, and is out of it.
  GuestsReport withKept(GuestKept now) {
    final changed = [
      for (final guest in guests) guest.phone == now.phone ? guest.kept(note: now.note, tags: now.tags) : guest,
    ];
    final others = [
      for (final guest in tagged)
        if (guest.phone != now.phone) guest else if (now.tags.isNotEmpty) guest.kept(note: now.note, tags: now.tags),
    ];
    final names = <String>[for (final tag in tags) tag.tag];
    for (final tag in now.tags) {
      if (names.every((known) => known.toLowerCase() != tag.toLowerCase())) names.add(tag);
    }
    final counted = _mostFirst([
      for (final name in names) GuestTag(name, [...changed, ...others].where((guest) => guest.carries(name)).length),
    ]);
    return GuestsReport(
      first: first,
      last: last,
      days: days,
      regularVisits: regularVisits,
      regularDays: regularDays,
      lapsedDays: lapsedDays,
      newDays: newDays,
      nowMs: nowMs,
      guests: changed,
      tagged: others,
      totals: totals,
      tags: counted,
      keeps: keeps,
      noteMax: noteMax,
      tagMax: tagMax,
      tagsMost: tagsMost,
      saysPaid: saysPaid,
      waiting: waiting,
      waitingNet: waitingNet,
      points: points,
      byHand: byHand,
    );
  }
}

/// One visit of a guest.
class GuestVisit {
  const GuestVisit({
    required this.orderId,
    required this.day,
    this.orderNo,
    this.openedMs = 0,
    this.kind = '',
    this.net = '0.00',
    this.dishes = const [],
    this.paid = true,
    this.waits = false,
    this.guests = 1,
    this.table = '',
    this.points = 0,
    this.pointsWhy = '',
    this.pointsSpent = 0,
    this.pointsFirst = 0,
    this.pointsTimes = '',
    this.pointsBack = 0,
  });

  factory GuestVisit.fromJson(Map<String, dynamic> json) => GuestVisit(
    orderId: _s(json['order_id']),
    day: _day(json['day']),
    orderNo: json['order_no'] is num ? _i(json['order_no']) : null,
    openedMs: _i(json['opened_ms']),
    kind: _s(json['kind']),
    net: _s(json['net'], '0.00'),
    dishes: [for (final row in _rows(json['dishes'])) GuestDish.fromJson(row)],
    paid: json['paid'] != false,
    waits: json['waits'] == true,
    guests: json['guests'] is num ? _i(json['guests']) : 1,
    table: _s(json['table']),
    points: _i(json['points']),
    pointsWhy: _s(json['points_why']),
    pointsSpent: _i(json['points_spent']),
    pointsFirst: _i(json['points_first']),
    pointsTimes: _s(json['points_times']),
    pointsBack: _i(json['points_back']),
  );

  final String orderId;
  final DateTime day;
  final int? orderNo;
  final int openedMs;

  /// The kind of order ("takeout", "delivery", "dine_in").
  final String kind;
  final String net;
  final List<GuestDish> dishes;

  /// The check's money counts for this guest: they paid it. False for a visit at a table whose check
  /// another guest paid, or whose payer nobody has said; [net] is then nothing. True from a hub that does
  /// not say, where every visit was the guest's own check.
  final bool paid;

  /// The check had several guests and nobody has said which of them pays: its money counts for none of
  /// them yet (docs/guest-list.md, "Who pays").
  final bool waits;

  /// How many guests the check of this visit has, this one among them: more than one, and its money
  /// counts for the one of them who paid. 1 from a hub that does not say.
  final int guests;

  /// The table the visit was at, as its name is written; empty for an order with none.
  final String table;

  /// The points this visit earned the guest and that still count; where it is 0, [pointsWhy] is the hub's
  /// word for why ("open", "gone", `whyNoPoints`). Both empty from a hub older than points.
  final int points;
  final String pointsWhy;

  /// The points the guest spent on this visit's check, as it stands (docs/points.md, "Spending points").
  final int pointsSpent;

  /// The points this visit earned the guest beside those for being their first, where the owner set a
  /// bonus (docs/points.md, "Points for a first visit"), while they still count. 0 for every other visit.
  final int pointsFirst;

  /// How many times the points a dollar this visit earned at, where its check fell in a slow time the owner
  /// set ("2", "1.5"; docs/points.md, "Double points on slow days"). Empty for every other visit.
  final String pointsTimes;

  /// What the visit says of points: "13 points", or why it has none; null where there is nothing to add.
  String? get pointsSaid => points > 0 ? pointsWords(points) : whyNoPoints(pointsWhy);

  /// "50 points for a first visit", on the visit that carried the bonus; null on every other.
  String? get firstSaid => pointsFirst > 0 ? '${pointsWords(pointsFirst)} for a first visit' : null;

  /// The points this visit earned the guest beside its own for coming back, where the owner set a bonus
  /// for that (docs/points.md, "Points for coming back"), while they still count. 0 for every other visit.
  final int pointsBack;

  /// "50 points for coming back", on a visit that carried that bonus; null on every other.
  String? get backSaid => pointsBack > 0 ? '${pointsWords(pointsBack)} for coming back' : null;

  /// "double points", on a visit whose check earned at a slow time's rate; null on every other.
  String? get timesSaid => rateOf(pointsTimes) > 1 ? '${timesWords(pointsTimes)} points' : null;

  /// "spent 50 points", where the guest spent points on it; null where they spent none.
  String? get spentSaid => pointsSpent > 0 ? 'spent ${pointsWords(pointsSpent)}' : null;

  /// Whether the check had other guests too, so that who paid it can be said (and said otherwise).
  bool get shared => guests > 1;

  /// What stands where the money of a visit stands when the guest did not pay it.
  String? get unpaidWords => paid
      ? null
      : waits
      ? 'nobody said who paid'
      : 'another guest paid';

  /// "2 Egg roll, General Tso's Chicken".
  String get dishWords =>
      [for (final dish in dishes) dish.count > 1 ? '${dish.count} ${dish.name}' : dish.name].join(', ');
}

/// One guest read closely (`GET /reports/guests/{phone}`).
class GuestDetail {
  const GuestDetail({
    required this.guest,
    this.noteBy = '',
    this.noteMs,
    this.tagsBy = '',
    this.tagsMs,
    this.latest = const [],
    this.pointsNext,
    this.pointsChanges = const [],
  });

  factory GuestDetail.fromJson(Map<String, dynamic> json) => GuestDetail(
    guest: Guest.fromJson((json['guest'] as Map?)?.cast<String, dynamic>() ?? const {}),
    noteBy: _s(json['note_by']),
    noteMs: json['note_ms'] is num ? _i(json['note_ms']) : null,
    tagsBy: _s(json['tags_by']),
    tagsMs: json['tags_ms'] is num ? _i(json['tags_ms']) : null,
    latest: [for (final row in _rows(json['latest'])) GuestVisit.fromJson(row)],
    pointsNext: PointsNext.of(json['points_next']),
    pointsChanges: [for (final row in _rows(json['points_changes'])) HandChange.fromJson(row)],
  );

  /// The row of the list, with more favourite dishes.
  final Guest guest;

  /// Who wrote the note and when; [noteMs] is null where there is no note.
  final String noteBy;
  final int? noteMs;

  /// Who last put the tags on and when; [tagsMs] is null where there is no tag.
  final String tagsBy;
  final int? tagsMs;

  /// Their latest visits, the newest first.
  final List<GuestVisit> latest;

  /// Of their points, the ones that stop counting first; null where they have none.
  final PointsNext? pointsNext;

  /// What managers gave them or took from them by hand in the year, the newest first.
  final List<HandChange> pointsChanges;

  /// The same reading with the note and the tags as the hub keeps them now.
  GuestDetail withKept(GuestKept now) => GuestDetail(
    guest: guest.kept(note: now.note, tags: now.tags),
    noteBy: now.noteBy,
    noteMs: now.noteMs,
    tagsBy: now.tagsBy,
    tagsMs: now.tagsMs,
    latest: latest,
    pointsNext: pointsNext,
    pointsChanges: pointsChanges,
  );
}

/// The lists the screen picks out of all the guests.
enum GuestList {
  all('All'),
  regulars('Regulars'),
  lapsed('Stopped coming'),
  fresh('New'),

  /// The guests a bonus for coming back waits for: offered only where the owner set one
  /// ([GuestsReport.saysBackWaiting]).
  backWaiting('Bonus waits');

  const GuestList(this.words);

  final String words;
}

/// The guests of one list.
List<Guest> guestsOf(Iterable<Guest> guests, GuestList list) => [
  for (final guest in guests)
    if (switch (list) {
      GuestList.all => true,
      GuestList.regulars => guest.regular,
      GuestList.lapsed => guest.lapsed,
      GuestList.fresh => guest.isNew,
      GuestList.backWaiting => guest.backWaits > 0,
    })
      guest,
];

/// The guests who carry [tag]; every guest with none asked for.
List<Guest> guestsTagged(Iterable<Guest> guests, String? tag) => [
  for (final guest in guests)
    if (tag == null || guest.carries(tag)) guest,
];

/// The tags as a manager picked and typed them, tidied the way the hub keeps them: each on one line, each
/// once whatever its capitals (one of [known] spelt as it is known), in the order of the alphabet.
List<String> tidyTags(Iterable<String> tags, [Iterable<String> known = const []]) {
  final spelt = <String, String>{};
  for (final tag in known) {
    spelt.putIfAbsent(tag.toLowerCase(), () => tag);
  }
  final kept = <String, String>{};
  for (final tag in tags) {
    final words = tag.trim().split(RegExp(r'\s+')).join(' ');
    if (words.isEmpty) continue;
    kept.putIfAbsent(words.toLowerCase(), () => spelt[words.toLowerCase()] ?? words);
  }
  return kept.values.toList()..sort((a, b) {
    final order = a.toLowerCase().compareTo(b.toLowerCase());
    return order != 0 ? order : a.compareTo(b);
  });
}

/// The orders the list can stand in.
enum GuestSort {
  spent('Spent'),
  visits('Visits'),
  latest('Latest'),

  /// By the points they have: offered only where the list says points ([GuestsReport.hasPoints]).
  points('Points');

  const GuestSort(this.words);

  final String words;
}

/// [guests] in the order [sort] asks: by what they spent, by how often they came, by who was here last, or
/// by the points they have, the other figures telling equals apart and then the name.
List<Guest> sortedGuests(Iterable<Guest> guests, GuestSort sort) {
  int compare(Guest a, Guest b) {
    final spent = b.money.compareTo(a.money), visits = b.visits.compareTo(a.visits), last = b.last.compareTo(a.last);
    final order = switch (sort) {
      GuestSort.spent => [spent, visits, last],
      GuestSort.visits => [visits, spent, last],
      GuestSort.latest => [last, spent, visits],
      GuestSort.points => [b.points.compareTo(a.points), spent, visits, last],
    };
    for (final one in order) {
      if (one != 0) return one;
    }
    final named = a.called.toLowerCase().compareTo(b.called.toLowerCase());
    return named != 0 ? named : a.phone.compareTo(b.phone);
  }

  return guests.toList()..sort(compare);
}

/// The guests [words] find: every word in their name, whatever the case and the order, or, for words that
/// are a number, those digits anywhere in theirs ("555 0101", "0101").
List<Guest> guestsNamed(Iterable<Guest> guests, String words) {
  final wanted = words.toLowerCase().split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();
  if (wanted.isEmpty) return guests.toList();
  final digits = RegExp(r'^[\d\s().+-]+$').hasMatch(words.trim()) ? phoneDigits(words) : '';
  return [
    for (final guest in guests)
      if (digits.isNotEmpty ? guest.phone.contains(digits) : wanted.every(guest.name.toLowerCase().contains)) guest,
  ];
}
