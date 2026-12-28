import 'day_report.dart' show dollars;
import 'menu_hours.dart' show listed;
import 'own_prices.dart' show menusCounted, ownPricesCounted;
import 'price_changes.dart';

/// New prices that start on a day (docs/prices-ahead.md), as the hub lists them
/// (`GET /admin/menu/prices-ahead`): each set of prices a manager saved for a day that has not come, the
/// soonest day first, with every price as the menu has it now and as it will be from that day.
///
/// The hub keeps the sets, starts each on its day by itself and decides everything here: which sets wait,
/// their order, which of a set's prices would still change the menu, and how each thing is named. This is
/// its answer read into names. An amount stays the hub's own words ("9.95").

String _s(Object? value) => value is String ? value : '';
int _i(Object? value) => value is int ? value : 0;
List<Map<String, dynamic>> _rows(Object? value) => [
  if (value is List)
    for (final row in value)
      if (row is Map) row.cast<String, dynamic>(),
];

/// A day as the hub writes one, "2027-01-01", read as that day on this device's calendar; null for what
/// is no day.
DateTime? dayOf(Object? value) {
  final found = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(_s(value));
  if (found == null) return null;
  final day = DateTime(int.parse(found[1]!), int.parse(found[2]!), int.parse(found[3]!));
  // (a month of 13 or a day of 40 reads as another day than was written: no day)
  return dayText(day) == value ? day : null;
}

/// A day as the hub is told one: "2027-01-01".
String dayText(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

/// One set of new prices that waits for its day.
class PricesAheadSet {
  const PricesAheadSet({
    required this.id,
    this.day,
    this.savedAt,
    this.by = '',
    this.changedAt,
    this.changedBy = '',
    this.last,
    this.backFrom,
    this.name = '',
    this.up = 0,
    this.down = 0,
    this.sizes = const [],
    this.options = const [],
  });

  factory PricesAheadSet.fromJson(Map<String, dynamic> json) => PricesAheadSet(
    id: _i(json['id']),
    day: dayOf(json['day']),
    savedAt: DateTime.tryParse(_s(json['saved_at']))?.toLocal(),
    by: _s(json['by']),
    changedAt: DateTime.tryParse(_s(json['changed_at']))?.toLocal(),
    changedBy: _s(json['changed_by']),
    last: dayOf(json['last']),
    backFrom: dayOf(json['back_from']),
    name: _s(json['name']),
    up: _i(json['up']),
    down: _i(json['down']),
    sizes: [for (final row in _rows(json['sizes'])) PriceOfSize.fromJson(row)],
    options: [for (final row in _rows(json['options'])) PriceOfOption.fromJson(row)],
  );

  /// The hub's number for the set: what it is asked for by when one is changed, printed or taken back.
  final int id;

  /// The day its prices start, as that day's service begins; none where the hub's word reads as no day.
  final DateTime? day;

  /// When the prices were kept, by this device's clock; none where the hub's word reads as no time.
  final DateTime? savedAt;

  /// Who kept them.
  final String by;

  /// When the set was last changed while it waited (one of its prices, a price taken out, or its day), by
  /// this device's clock, and who did; none and empty for a set nobody changed, and from an older hub.
  final DateTime? changedAt;
  final String changedBy;

  /// The last day its prices are to ring, where it was kept with one (docs/prices-ahead.md, "Prices that
  /// end by themselves"): as the service of the day after it begins, the prices from before come back by
  /// themselves. None for a set whose prices stay, and from a hub older than a last day.
  final DateTime? last;

  /// For a set of prices that come back after a stretch of days, which the hub kept by itself as that
  /// stretch started: the day the stretch began. Its [day] is the day they come back, and its prices are
  /// what the menu had before. None for every other set.
  final DateTime? backFrom;

  /// Its prices are ones that come back after a stretch of days ([backFrom]).
  bool get comesBack => backFrom != null;

  /// What whoever kept it called it, "New Year's Eve" (docs/prices-ahead.md, "A name for a holiday's
  /// prices"): said beside its days wherever it is listed. A label and no more: no price and no day hangs
  /// on it. The prices that come back after a stretch of days say the name of that stretch. Empty for a
  /// set nobody named, and from a hub older than names.
  final String name;

  /// How many prices the day takes up, and how many down, of the menu as it stands.
  final int up;
  final int down;

  /// The sizes whose price changes on the day, in the order of the menu: [PriceOfSize.was] is what the menu
  /// has now, [PriceOfSize.now] what it has from the day.
  final List<PriceOfSize> sizes;

  /// The options whose price changes on the day, by group in the order of the menu.
  final List<PriceOfOption> options;

  /// How many prices the day changes.
  int get count => sizes.length + options.length;

  /// Its lines as the hub is told them: every size and every option listed, at the price it will have.
  /// What is sent to keep a set that ran again, and to say what this screen showed of prices that come back
  /// before they are ended now (docs/prices-ahead.md, "End holiday prices early"). A line the hub did not
  /// name is none of them.
  List<PriceToKeep> get shown => [
    for (final size in sizes)
      if (size.id.isNotEmpty) size.at(size.now),
    for (final option in options)
      if (option.id.isNotEmpty) PriceToKeep.option(option.id, option.now),
  ];

  /// The sizes by category, in the hub's order.
  List<(String?, List<PriceOfSize>)> get byCategory => gathered(sizes, (size) => size.category);

  /// The options by group, in the hub's order.
  List<(String?, List<PriceOfOption>)> get byGroup => gathered(options, (option) => option.group);
}

/// Prices that were kept for a stretch of days and whose days are over (docs/prices-ahead.md, "Use holiday
/// prices again"), as the hub lists one to be kept again for new days: the set as it was kept, with its
/// prices said against the menu as it stands.
class PricesThatRan {
  const PricesThatRan(this.set, {this.of = 0});

  factory PricesThatRan.fromJson(Map<String, dynamic> json) =>
      PricesThatRan(PricesAheadSet.fromJson(json), of: _i(json['of']));

  /// The set: [PricesAheadSet.day] and [PricesAheadSet.last] are the days it ran, and of each price
  /// [PriceOfSize.was] is what the menu has now and [PriceOfSize.now] the price of those days. A size or
  /// an option that is gone from the menu since is not in it, nor one the menu has at that price already:
  /// what is listed is what keeping it again would change.
  final PricesAheadSet set;

  /// How many prices it had on those days.
  final int of;

  /// How many of them are not listed any more.
  int get gone => of > set.count ? of - set.count : 0;

  /// How many days it ran, its first and its last among them; none where the hub's word for either reads
  /// as no day.
  int? get days {
    final first = set.day, last = set.last;
    if (first == null || last == null || last.isBefore(first)) return null;
    return daysBetween(first, last) + 1;
  }

  /// Its prices as the hub is asked to keep them again: every line listed, at the price of those days. A
  /// line the hub did not name is none of them.
  List<PriceToKeep> get prices => set.shown;
}

/// How many days [last] is after [first], on a calendar: no hour that a clock was moved forward or back
/// between the two makes it one more or one less.
int daysBetween(DateTime first, DateTime last) =>
    DateTime.utc(last.year, last.month, last.day).difference(DateTime.utc(first.year, first.month, first.day)).inDays;

/// The hub's list of the sets that wait, the soonest day first, and with it the sets that ran for a
/// stretch of days that is over, the latest first.
class PricesAhead {
  const PricesAhead([this.waiting = const [], this.ran, this.revision, this.kinds = const {}]);

  factory PricesAhead.fromJson(Map<String, dynamic> json) {
    // What ran is listed with the revision of the menu it was reckoned against, or not at all: without
    // one, nothing of it could be kept again as it was shown.
    final revision = json['revision'];
    final said = json['ran'] is List && revision is int;
    return PricesAhead(
      [for (final row in _rows(json['waiting'])) PricesAheadSet.fromJson(row)],
      said ? [for (final row in _rows(json['ran'])) PricesThatRan.fromJson(row)] : null,
      said ? revision : null,
      {if (json['kinds'] case final List kinds) ...kinds.whereType<String>()},
    );
  }

  final List<PricesAheadSet> waiting;

  /// The sets that were kept for a stretch of days and whose days are over, the latest first, each as what
  /// keeping it again would do to the menu now. None (null) where the hub did not say: one from before
  /// they were listed, and the answer to keeping, changing or taking back a set, which names what waits.
  final List<PricesThatRan>? ran;

  /// The menu's revision as [ran] was reckoned against it: what the hub is told with one of them that is
  /// kept again, so that prices shown against a menu that was saved since are not kept. None with no [ran].
  final int? revision;

  /// What the hub can keep a price of, as it says with what ran ([PriceToKeep.kind]). None from a hub that
  /// says no word of it, which is from before it kept the prices menus have of their own.
  final Set<String> kinds;

  /// Whether the hub can keep a price a menu has of its own for a day.
  bool get keepsMenus => kinds.contains(PriceToKeep.ofMenu);

  /// This answer to keeping, changing or taking back a set, with what [read] (the list as it was read
  /// before) says ran: none of the three changes the menu, so what ran reads the same after it. (An end at
  /// a press does change it, and the hub answers that with what ran, as it reads then.)
  PricesAhead after(PricesAhead? read) =>
      ran != null || read == null ? this : PricesAhead(waiting, read.ran, read.revision, read.kinds);
}

/// The most letters a name for prices may have, as the hub keeps one (`MOST_NAME`).
const pricesNameMost = 40;

/// A name as it was typed, the way the hub keeps one: on one line, with a single blank between its words
/// and none at either end. Empty for no name.
String nameTyped(String text) => text.trim().replaceAll(RegExp(r'\s+'), ' ');

/// [words] of a set, said with its name: "New Year's Eve · Starts Thursday, December 31". Of a set with
/// no name, the words as they are.
String namedWords(String name, String words) => name.isEmpty ? words : '$name · $words';

/// A new price as the hub is asked to keep it for a day: of a size ("size", "WINGS:6pc"), of a menu's own for
/// a size ("menu", "lunch:WINGS@WINGS:6pc", as [ownPriceId] names it), or of an option ("option",
/// "addons:shrimp"), and what it sells for, or adds, from that day.
class PriceToKeep {
  const PriceToKeep.size(this.id, this.price) : kind = 'size', menu = '';
  const PriceToKeep.menu(this.id, this.price, {required this.menu}) : kind = ofMenu;
  const PriceToKeep.option(this.id, this.price) : kind = 'option', menu = '';

  /// The kind of a menu's own price for a size.
  static const ofMenu = 'menu';

  final String kind;
  final String id;
  final String price;

  /// The name of the menu whose own price it is, for the words that count it; empty for any other.
  final String menu;

  Map<String, String> toJson() => {'kind': kind, 'id': id, 'price': price};
}

/// A price of a set that waits as the hub is asked to change it: the size ("size", "WINGS:6pc"), the menu's
/// own price for one ("menu", "lunch:WINGS@WINGS:6pc") or the option ("option", "addons:shrimp") as the list
/// names it ([PriceOfSize.id]), and the price that is to wait for it from now on; with no price it is taken
/// out of the set, and stays as the menu has it.
class WaitingPrice {
  const WaitingPrice.size(this.id, this.price) : kind = 'size';
  const WaitingPrice.option(this.id, this.price) : kind = 'option';

  /// Another price for [line], one that waits ([PricesAheadSet.shown]).
  WaitingPrice.of(PriceToKeep line, this.price) : kind = line.kind, id = line.id;

  final String kind;
  final String id;
  final String? price;

  Map<String, String?> toJson() => {'kind': kind, 'id': id, 'price': price};
}

/// A price that waits for its day, as the page of every price says it beside the box of what it is the
/// price of: the amount as the hub wrote it ("10.95"), and the day its set starts.
class WaitingFor {
  const WaitingFor(this.price, this.day, {this.last, this.back = false});

  /// The price of [set] that waits: the amount, with the set's day, its last day and whether it comes back.
  WaitingFor.of(PricesAheadSet set, this.price) : day = set.day, last = set.last, back = set.comesBack;

  final String price;

  /// None where the hub's word for the set's day reads as no day.
  final DateTime? day;

  /// The last day of its set, where that was kept with one ([PricesAheadSet.last]).
  final DateTime? last;

  /// It is a price from before that comes back on [day], after a stretch of days ([PricesAheadSet.backFrom]).
  final bool back;
}

/// The prices that wait, by what each is the price of: the sizes, the menus' own prices for them
/// ([PriceOfSize.menu]), and the options.
typedef WaitingByName = ({
  Map<String, WaitingFor> sizes,
  Map<String, WaitingFor> menus,
  Map<String, WaitingFor> options,
});

/// What waits for each size, each price a menu has of its own and each option of [list], by the name the hub
/// has for it, which is the menu's own ("WINGS:6pc", "lunch:WINGS@WINGS:6pc", "addons:shrimp"). The hub lets
/// one price wait for a size at a time; where a list names one twice all the same, the first is said, which
/// is the soonest. A price the hub did not name (a hub from before a set could be changed) is in none of
/// them, and no list (a hub that said nothing) has none.
WaitingByName waitingByName(PricesAhead? list) {
  final sizes = <String, WaitingFor>{}, menus = <String, WaitingFor>{}, options = <String, WaitingFor>{};
  for (final set in list?.waiting ?? const <PricesAheadSet>[]) {
    for (final size in set.sizes) {
      final of = size.menu == null ? sizes : menus;
      if (size.id.isNotEmpty) of.putIfAbsent(size.id, () => WaitingFor.of(set, size.now));
    }
    for (final option in set.options) {
      if (option.id.isNotEmpty) options.putIfAbsent(option.id, () => WaitingFor.of(set, option.now));
    }
  }
  return (sizes: sizes, menus: menus, options: options);
}

/// "$10.95 waits for Fri, Jan 1, 2027": what the line beside a box says of the price that waits for it,
/// beside [now] (the year is said of a day of another year). Of a price kept with a last day, that day as
/// well: "$20.00 waits for Thu, Dec 31, until Fri, Jan 1, 2027". And of a price from before that comes back
/// after such days: "$15.00 comes back Sat, Jan 2, 2027".
String waitsWords(WaitingFor waits, DateTime now) {
  final day = waits.day == null ? null : startDayShort(waits.day!, now);
  if (waits.back) return '${dollars(waits.price)} comes back ${day ?? 'on its day'}';
  final until = waits.last == null ? '' : ', until ${startDayShort(waits.last!, now)}';
  return '${dollars(waits.price)} waits for ${day ?? 'its day'}$until';
}

/// The day after [day]: the day the prices from before come back, of a last day.
DateTime dayAfter(DateTime day) => DateTime(day.year, day.month, day.day + 1);

/// What the hub is told in place of a last day to drop the one a set has, so that its prices stay.
const noLastDay = 'none';

/// How many sizes of the dish called [dish] on the menu (its code, "WINGS") the list says a price waits for:
/// a size is named by its dish, "WINGS:6pc". What the price box of Dishes sold keeps the room of before it
/// has read the menu's sizes; what it then says goes by each size's own name ([waitingByName]). A price that
/// waits for a menu's own is not one of them: that box does not hold it.
List<WaitingFor> waitingOfDish(PricesAhead? list, String dish) => [
  for (final MapEntry(key: size, value: waits) in waitingByName(list).sizes.entries)
    if (size.startsWith('$dish:')) waits,
];

/// "Kept today by Mike", "Kept yesterday by Mike", "Kept Dec 11 by Mike", and "Kept Dec 11, 2025 by Mike"
/// for another year: who kept a set and when, beside [now].
String keptWords(String by, DateTime? at, DateTime now) {
  final who = by.isEmpty ? '' : ' by $by';
  return at == null ? 'Kept$who' : 'Kept ${shortDayWords(at, now)}$who';
}

/// "3 wait for a day", "1 waits for a day": what a heading of the page of every price says under its count
/// of how many of its prices wait; nothing of a heading under which none does.
String waitCountWords(int count) => count == 0 ? '' : '$count ${count == 1 ? 'waits' : 'wait'} for a day';

/// How many prices a set takes up and how many down on its day, as its paper says it: "12 prices go up,
/// 1 goes down", "1 price goes up", "3 prices go down"; and of a set of which nothing is left to change,
/// that the menu has its prices already.
String willWords(int up, int down) {
  String many(int count, {required String one, required String more}) =>
      '$count ${count == 1 ? 'price $one' : 'prices $more'}';
  if (up > 0 && down > 0) return '${many(up, one: 'goes', more: 'go')} up, $down ${down == 1 ? 'goes' : 'go'} down';
  if (up > 0) return '${many(up, one: 'goes', more: 'go')} up';
  if (down > 0) return '${many(down, one: 'goes', more: 'go')} down';
  return 'No price changes: the menu has these prices already';
}

/// "New price for 3 sizes and 2 options", "New price for 1 size", "New price for 1 option": what the new
/// prices of a list are of, as they stand in the boxes of the page of every price, to be kept for a day. With
/// prices of a menu's own among them, "New price for 3 sizes, 2 Lunch prices and 1 option", and with no size
/// beside those, "New price for 2 sizes on Lunch".
String newPricesWords(Iterable<PriceToKeep> prices) {
  final sizes = prices.where((price) => price.kind == 'size').length;
  final options = prices.where((price) => price.kind == 'option').length;
  final own = [
    for (final price in prices)
      if (price.kind == PriceToKeep.ofMenu) price.menu,
  ];
  String many(int count, String one) => '$count ${count == 1 ? one : '${one}s'}';
  return 'New price for ${listed([if (sizes > 0) many(sizes, 'size'), if (own.isNotEmpty) sizes > 0 ? ownPricesCounted(own) : '${many(own.length, 'size')} on ${menusCounted(own)}', if (options > 0) many(options, 'option')])}';
}

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// A day prices start on, beside [now]: "Friday, January 1", and "Friday, January 1, 2027" for one of
/// another year.
String startDayWords(DateTime day, DateTime now) {
  final words = '${_weekdays[day.weekday - 1]}, ${_months[day.month - 1]} ${day.day}';
  return day.year == now.year ? words : '$words, ${day.year}';
}

/// The same day short, for a button: "Tue, Dec 15", and "Fri, Jan 1, 2027" for one of another year.
String startDayShort(DateTime day, DateTime now) {
  final words = '${_weekdays[day.weekday - 1].substring(0, 3)}, ${_months[day.month - 1].substring(0, 3)} ${day.day}';
  return day.year == now.year ? words : '$words, ${day.year}';
}

/// The first day prices can be kept for: the day after the one whose service is running. A day begins when
/// its service does, at four in the morning, as the hub counts it: at one at night it is still yesterday.
DateTime firstStartDay(DateTime now) {
  final service = now.subtract(const Duration(hours: 4));
  return DateTime(service.year, service.month, service.day + 1);
}

/// The last day prices can be kept for: a year from the day whose service is running (the hub takes one of
/// up to 366 days on).
DateTime lastStartDay(DateTime now) {
  final first = firstStartDay(now);
  return DateTime(first.year, first.month, first.day + 364);
}
