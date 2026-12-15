import 'day_report.dart' show dollars;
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

  /// The sizes by category, in the hub's order.
  List<(String?, List<PriceOfSize>)> get byCategory => gathered(sizes, (size) => size.category);

  /// The options by group, in the hub's order.
  List<(String?, List<PriceOfOption>)> get byGroup => gathered(options, (option) => option.group);
}

/// The hub's list of the sets that wait, the soonest day first.
class PricesAhead {
  const PricesAhead([this.waiting = const []]);

  factory PricesAhead.fromJson(Map<String, dynamic> json) =>
      PricesAhead([for (final row in _rows(json['waiting'])) PricesAheadSet.fromJson(row)]);

  final List<PricesAheadSet> waiting;
}

/// A new price as the hub is asked to keep it for a day: of a size ("size", "WINGS:6pc") or of an option
/// ("option", "addons:shrimp"), and what it sells for, or adds, from that day.
class PriceToKeep {
  const PriceToKeep.size(this.id, this.price) : kind = 'size';
  const PriceToKeep.option(this.id, this.price) : kind = 'option';

  final String kind;
  final String id;
  final String price;

  Map<String, String> toJson() => {'kind': kind, 'id': id, 'price': price};
}

/// A price of a set that waits as the hub is asked to change it: the size ("size", "WINGS:6pc") or the
/// option ("option", "addons:shrimp") as the list names it ([PriceOfSize.id]), and the price that is to wait
/// for it from now on; with no price it is taken out of the set, and stays as the menu has it.
class WaitingPrice {
  const WaitingPrice.size(this.id, this.price) : kind = 'size';
  const WaitingPrice.option(this.id, this.price) : kind = 'option';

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

/// The prices that wait, by what each is the price of.
typedef WaitingByName = ({Map<String, WaitingFor> sizes, Map<String, WaitingFor> options});

/// What waits for each size and for each option of [list], by the name the hub has for it, which is the
/// menu's own ("WINGS:6pc", "addons:shrimp"). The hub lets one price wait for a size at a time; where a list
/// names one twice all the same, the first is said, which is the soonest. A price the hub did not name (a
/// hub from before a set could be changed) is in neither, and no list (a hub that said nothing) has none.
WaitingByName waitingByName(PricesAhead? list) {
  final sizes = <String, WaitingFor>{}, options = <String, WaitingFor>{};
  for (final set in list?.waiting ?? const <PricesAheadSet>[]) {
    for (final size in set.sizes) {
      if (size.id.isNotEmpty) sizes.putIfAbsent(size.id, () => WaitingFor.of(set, size.now));
    }
    for (final option in set.options) {
      if (option.id.isNotEmpty) options.putIfAbsent(option.id, () => WaitingFor.of(set, option.now));
    }
  }
  return (sizes: sizes, options: options);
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
/// has read the menu's sizes; what it then says goes by each size's own name ([waitingByName]).
List<WaitingFor> waitingOfDish(PricesAhead? list, String dish) => [
  for (final MapEntry(key: size, value: waits) in waitingByName(list).sizes.entries)
    if (size.startsWith('$dish:')) waits,
];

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

/// "New price for 3 sizes and 2 options", "New price for 1 size", "New price for 1 option": how many new
/// prices stand in the boxes of the page of every price, to be kept for a day.
String newPricesWords(int sizes, int options) {
  final parts = [
    if (sizes > 0) '$sizes ${sizes == 1 ? 'size' : 'sizes'}',
    if (options > 0) '$options ${options == 1 ? 'option' : 'options'}',
  ];
  return 'New price for ${parts.join(' and ')}';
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
