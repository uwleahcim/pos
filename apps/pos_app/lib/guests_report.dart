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
/// And the customers the restaurant had before this POS are guests of this list, the same list, where their
/// list was loaded into the hub (docs/customer-list.md): one who ordered here in the year has their row as
/// ever, which counts the orders from before too ([Guest.ordersBefore]); one who did not is listed with how
/// often they ordered before and when last ([GuestsReport.before]), in none of the hub's sums either.
/// A guest's name, their e-mail address and their address are read off their orders, and a manager puts each
/// right from the list (docs/guest-list.md, "A guest's name, e-mail and address"): what was typed stands
/// ([GuestReached] says what the hub has of each and who typed it), and a number typed in by hand with a name
/// is a guest of the list from then on ([Guest.typed]), among the [GuestsReport.tagged].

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

/// One guest: a phone number that ordered in the year the list reads, or one that did not and carries a
/// tag or is a customer from before this POS ([ordered] tells them apart, and [before]).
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
    this.before = false,
    this.ordersBefore = 0,
    this.lastBefore,
    this.sinceKnown = true,
    this.typed = false,
  });

  /// A row of the hub's. [before] says the row came in the list of the customers from before this POS,
  /// whose rows leave out what says nothing; any other row says so itself, by counting the orders from
  /// before (`orders_before`, 0 too).
  factory Guest.fromJson(Map<String, dynamic> json, {bool before = false}) => Guest(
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
    before: before || json['orders_before'] is num,
    ordersBefore: _i(json['orders_before']),
    lastBefore: DateTime.tryParse(_s(json['last_before'])),
    sinceKnown: json['since_known'] != false,
    typed: json['typed'] == true,
  );

  /// The number's digits: what tells one guest from another.
  final String phone;

  /// The name a manager typed for them, where one did; else the name on their latest order that has one,
  /// empty when none has. For a guest with no order in the year, the name they were tagged by (the one on
  /// their reservation or their party).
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
  /// the year, and are what the to-go form says of a caller. 0 and 0 for a number that never ordered. For
  /// a customer from before this POS both count the orders they placed before ([ordersBefore]).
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

  /// Whether they are on the list of the customers the restaurant had before this POS, loaded into the
  /// hub (docs/customer-list.md). Such a guest is in the guest list with no order here and no tag too.
  final bool before;

  /// Of [ordersEver], the orders they placed before this POS (in the POS before it, or on the website), and
  /// the day of the latest of those; null where the list does not say.
  final int ordersBefore;
  final DateTime? lastBefore;

  /// Whether anybody knows since when they are a guest. False for a customer from before whose first
  /// order nobody dated (the website says when somebody ordered last, not when first): [sinceMs] is then
  /// only the earliest day known of them, and no screen says "since".
  final bool sinceKnown;

  /// Whether something a manager typed about them stands: a name, an e-mail address or an address
  /// (docs/guest-list.md, "A guest's name, e-mail and address"). A number nobody ordered from, that carries
  /// no tag and is on no list from before, is a guest of the list for as long as this is so.
  final bool typed;

  /// The day the list has them last on: their latest visit of the year, or, with none, their latest order
  /// before this POS. A guest with neither is last by "Latest" ([last] is then a day long before any list).
  DateTime get lastSeen => ordered ? last : lastBefore ?? last;

  /// "123 orders in all, 118 of them before this POS": how many orders they ever placed, and how many of
  /// those before this POS where some were.
  String get ordersWords {
    final all = '$ordersEver ${ordersEver == 1 ? 'order' : 'orders'} in all';
    if (ordersBefore <= 0) return all;
    if (ordersBefore >= ordersEver) return ordersEver == 1 ? '$all, before this POS' : '$all, all before this POS';
    return '$all, $ordersBefore of them before this POS';
  }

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
  /// they carry, as a customer from before this POS, or for what a manager typed about them.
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
    before: before,
    ordersBefore: ordersBefore,
    lastBefore: lastBefore,
    sinceKnown: sinceKnown,
    typed: typed,
  );
}

/// One thing a manager typed about a guest by hand: what they typed (nothing, for a box they emptied), who
/// and when.
class GuestTyped {
  const GuestTyped({this.said = '', this.by = '', this.atMs = 0});

  factory GuestTyped.fromJson(Map<String, dynamic> json) =>
      GuestTyped(said: _s(json['said']), by: _s(json['by']), atMs: _i(json['at_ms']));

  final String said;
  final String by;
  final int atMs;
}

/// How a guest is reached, as whoever takes their order is told it: their e-mail address and their address.
/// Each is what a manager typed where one did, else what their latest order says, else what the list of
/// the customers from before this POS says (docs/guest-list.md, "A guest's name, e-mail and address").
/// [typed] says which of their name ("name"), their e-mail address ("email") and their address ("address")
/// a manager typed, with who and when.
class GuestReached {
  const GuestReached({this.email = '', this.address = '', this.typed = const {}});

  /// What the hub's answer says of it; null from a hub that keeps nothing typed about a guest.
  static GuestReached? of(Map<String, dynamic> json) {
    final typed = json['typed'];
    if (typed is! Map) return null;
    return GuestReached(
      email: _s(json['email']),
      address: _s(json['address']),
      typed: {
        for (final MapEntry(:key, :value) in typed.entries)
          if (key is String && value is Map) key: GuestTyped.fromJson(value.cast<String, dynamic>()),
      },
    );
  }

  final String email;
  final String address;
  final Map<String, GuestTyped> typed;

  /// "typed by Mike", where a manager typed [what] and it still says something; null where the hub read
  /// it off an order or the old list.
  GuestTyped? by(String what) => (typed[what]?.said ?? '').isEmpty ? null : typed[what];
}

/// A tag there is to offer, with how many guests of the list carry it.
class GuestTag {
  const GuestTag(this.tag, [this.guests = 0]);

  factory GuestTag.fromJson(Map<String, dynamic> json) => GuestTag(_s(json['tag']), _i(json['guests']));

  final String tag;
  final int guests;
}

/// What the hub keeps about a guest after a manager wrote it from the list (`PUT /reports/guests/<digits>`):
/// the note and the tags, each with who wrote it last and when. Where the manager wrote the guest's name,
/// e-mail address or address too, the hub says how the guest is reached now ([reached]) and what the list
/// says of them ([guest]).
class GuestKept {
  const GuestKept({
    required this.phone,
    this.note = '',
    this.noteBy = '',
    this.noteMs,
    this.tags = const [],
    this.tagsBy = '',
    this.tagsMs,
    this.reached,
    this.guest,
    this.saysGuest = false,
  });

  factory GuestKept.fromJson(Map<String, dynamic> json) => GuestKept(
    phone: _s(json['phone']),
    note: _s(json['note']),
    noteBy: _s(json['note_by']),
    noteMs: json['note_ms'] is num ? _i(json['note_ms']) : null,
    tags: _words(json['tags']),
    tagsBy: _s(json['tags_by']),
    tagsMs: json['tags_ms'] is num ? _i(json['tags_ms']) : null,
    reached: GuestReached.of(json),
    guest: json['guest'] is Map ? Guest.fromJson((json['guest'] as Map).cast<String, dynamic>()) : null,
    saysGuest: json.containsKey('guest'),
  );

  final String phone;
  final String note;
  final String noteBy;
  final int? noteMs;
  final List<String> tags;
  final String tagsBy;
  final int? tagsMs;

  /// How the guest is reached now, and what of it a manager typed; null where nothing of that was written.
  final GuestReached? reached;

  /// The guest as the list has them now: their name may be another, and a number that was no guest may be
  /// one. Null where the hub did not say ([saysGuest] false: only the note and the tags were written, or
  /// it could not read the guest again), and where it says the list has nobody at this number any more
  /// ([saysGuest] true: nothing typed about them stands, and they are in the list for nothing else).
  final Guest? guest;
  final bool saysGuest;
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
    this.before = const [],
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
    this.types = false,
    this.nameMax = 60,
    this.emailMax = 254,
    this.addressMax = 200,
  });

  factory GuestsReport.fromJson(Map<String, dynamic> json) {
    final waits = json['waiting'];
    // a row with a visit belongs to the guests who ordered, whatever list it came in; one with none is in
    // this list for its tags, or for what a manager typed about it
    final tagged = [
      for (final row in _rows(json['tagged']))
        if (_i(row['visits']) == 0 && (_words(row['tags']).isNotEmpty || row['typed'] == true)) Guest.fromJson(row),
    ];
    // and one in the list of the customers from before, as that list has it: with no visit and no tag
    final before = [
      for (final row in _rows(json['before']))
        if (_i(row['visits']) == 0 && _words(row['tags']).isEmpty) Guest.fromJson(row, before: true),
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
      before: before,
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
      types: json['name_max'] is num,
      nameMax: json['name_max'] is num ? _i(json['name_max']) : 60,
      emailMax: json['email_max'] is num ? _i(json['email_max']) : 254,
      addressMax: json['address_max'] is num ? _i(json['address_max']) : 200,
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

  /// The numbers that have no order in the year and are in the list all the same, by name: one that
  /// carries a tag (a guest tagged from their reservation or their line of the waitlist before their first
  /// order, or one of long ago), and one a manager typed in by hand ([Guest.typed]). Empty from a hub older
  /// than listing them.
  final List<Guest> tagged;

  /// The customers from before this POS who have no order here in the year and carry no tag, the one who
  /// ordered last before this POS first (docs/customer-list.md). Thousands, where the list was loaded;
  /// empty where it was not, and from a hub older than listing them.
  final List<Guest> before;

  /// What the guests who ordered come to. The [tagged] ones and the ones from [before] are in none of
  /// these sums.
  final GuestTotals totals;

  /// How many guests the list shows: [everyone], counted.
  int get shown => totals.guests + tagged.length + before.length;

  /// Every tag there is to offer: the ones some guest carries and the standard ones, the one most guests
  /// of the list carry first. A tag's count is of everybody the list shows: [guests] and [tagged].
  final List<GuestTag> tags;

  /// Everybody the list shows: the guests who ordered, then the tagged ones who did not, then the
  /// customers from before this POS who did neither.
  List<Guest> get everyone => tagged.isEmpty && before.isEmpty ? guests : [...guests, ...tagged, ...before];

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

  /// Whether this hub keeps what a manager types about a guest (their name, their e-mail address, their
  /// address), and takes a guest typed in by hand. One older than that says none of the three lengths.
  final bool types;

  /// What the hub holds each of the three to: the letters of a name, of an e-mail address, of an address.
  final int nameMax;
  final int emailMax;
  final int addressMax;

  /// The guest of the list at this number; null where the list has none.
  Guest? at(String phone) {
    for (final list in [guests, tagged, before]) {
      for (final guest in list) {
        if (guest.phone == phone) return guest;
      }
    }
    return null;
  }

  /// The tags some guest of the list carries: each is a list of its own.
  List<GuestTag> get carried => [
    for (final tag in tags)
      if (tag.guests > 0) tag,
  ];

  /// The list after the hub kept [now] about one of its guests: that guest with the note and the tags as
  /// they are kept (and with their name as the hub says it now, where it says: [GuestKept.guest]), and
  /// every tag counted again. A tag nobody of the list carries any more is still one to offer until the
  /// list is read again. A guest with no order is in the list for something: among the [tagged] for a tag
  /// they carry or for what a manager typed about them, and among those from [before] as a customer from
  /// before this POS who carries no tag. One who is in it for nothing any more is out of it. And a number
  /// that was not in the list is put in it, where the hub says it is a guest now (a guest typed in by hand).
  GuestsReport withKept(GuestKept now) {
    final said = now.guest;
    Guest keeping(Guest guest) => said ?? guest.kept(note: now.note, tags: now.tags);
    final changed = [for (final guest in guests) guest.phone == now.phone ? keeping(guest) : guest];
    final ordered = guests.any((guest) => guest.phone == now.phone);
    final was = [...tagged, ...before].where((guest) => guest.phone == now.phone).firstOrNull;
    // the guest with no order, as they are now: nobody where the hub says the list has them no more
    final mine = ordered || (now.saysGuest && said == null) ? null : (was == null ? said : keeping(was));
    final asTagged = mine != null && (mine.tags.isNotEmpty || (mine.typed && !mine.before)) ? mine : null;
    final asBefore = mine != null && mine.before && mine.tags.isEmpty ? mine : null;
    final others = was == null && asTagged == null
        ? tagged // not one of them: the list stays the list it is
        : [
            for (final guest in tagged)
              if (guest.phone != now.phone) guest else ?asTagged,
            // a customer from before who was given their first tag, or a guest just typed in: after the others
            if (asTagged != null && tagged.every((guest) => guest.phone != now.phone)) asTagged,
          ];
    final old = was == null && asBefore == null
        ? before // not one of them: the thousands stay the list they are
        : [
            // one whose last tag came off, first: they are who was just looked at
            if (asBefore != null && before.every((guest) => guest.phone != now.phone)) asBefore,
            for (final guest in before)
              if (guest.phone != now.phone) guest else ?asBefore,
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
      before: old,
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
      types: types,
      nameMax: nameMax,
      emailMax: emailMax,
      addressMax: addressMax,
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
    this.reached,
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
    reached: GuestReached.of(json),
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

  /// Their e-mail address and their address, and which of those and of their name a manager typed; null
  /// from a hub that keeps nothing typed about a guest.
  final GuestReached? reached;

  /// The same reading with the note and the tags as the hub keeps them now, and with the guest's name and
  /// how they are reached where the hub said those too.
  GuestDetail withKept(GuestKept now) => GuestDetail(
    guest: now.guest ?? guest.kept(note: now.note, tags: now.tags),
    noteBy: now.noteBy,
    noteMs: now.noteMs,
    tagsBy: now.tagsBy,
    tagsMs: now.tagsMs,
    latest: latest,
    pointsNext: pointsNext,
    pointsChanges: pointsChanges,
    reached: now.reached ?? reached,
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
  points('Points'),

  /// By their name, A to Z: how a list of thousands is leafed through. The numbers with no name come after
  /// the names, by their digits.
  name('Name');

  const GuestSort(this.words);

  final String words;
}

/// [guests] in the order [sort] asks: by what they spent, by how often they came, by who was here last, by
/// the points they have, the other figures telling equals apart and then the name; or by the name alone.
/// "Who was here last" is [Guest.lastSeen]: a customer from before this POS with no visit of the year stands
/// by their latest order before it, after every guest with nothing spent and no visit apart.
List<Guest> sortedGuests(Iterable<Guest> guests, GuestSort sort) {
  // What each is compared by, read once: the list can be thousands, and a sort compares each many times.
  final keyed = [
    for (final guest in guests)
      (guest: guest, money: guest.money, last: guest.lastSeen, called: guest.called.toLowerCase()),
  ];
  keyed.sort((a, b) {
    if (sort == GuestSort.name) {
      // the names first, then the numbers nobody named
      final unnamed = (a.guest.name.isEmpty ? 1 : 0).compareTo(b.guest.name.isEmpty ? 1 : 0);
      final named = unnamed != 0 ? unnamed : a.called.compareTo(b.called);
      return named != 0 ? named : a.guest.phone.compareTo(b.guest.phone);
    }
    final spent = b.money.compareTo(a.money);
    final visits = b.guest.visits.compareTo(a.guest.visits);
    final last = b.last.compareTo(a.last);
    final points = sort == GuestSort.points ? b.guest.points.compareTo(a.guest.points) : 0;
    final order = switch (sort) {
      GuestSort.spent => spent != 0 ? spent : (visits != 0 ? visits : last),
      GuestSort.visits => visits != 0 ? visits : (spent != 0 ? spent : last),
      GuestSort.latest => last != 0 ? last : (spent != 0 ? spent : visits),
      GuestSort.points => points != 0 ? points : (spent != 0 ? spent : (visits != 0 ? visits : last)),
      GuestSort.name => 0, // (answered above)
    };
    if (order != 0) return order;
    final named = a.called.compareTo(b.called);
    return named != 0 ? named : a.guest.phone.compareTo(b.guest.phone);
  });
  return [for (final one in keyed) one.guest];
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
