/// The hours a menu is on the order screen, as the menu editor reads and writes them (docs/menus.md, "A
/// menu's hours"), and the price a menu has of its own for a dish ("A price of its own on a menu"). The hub
/// keeps both and goes by them (`Menu.schedule`, `Entry.price_overrides`); here is only what a person is
/// shown of them and what is written back. Nothing here is saved: the editor's Save does that.
library;

import 'clock.dart';
import 'menu_admin.dart';

/// The days of the week as the hub counts them in a menu's hours, 1 (Monday) to 7 (Sunday).
const menuDays = {1: 'Mon', 2: 'Tue', 3: 'Wed', 4: 'Thu', 5: 'Fri', 6: 'Sat', 7: 'Sun'};

/// The end of the day, in minutes: a menu that closes at midnight.
const midnight = 24 * 60;

/// The end of the day as the hub is told it. It holds a menu's hours against the time of day alone, so
/// "00:00" is the day's start: "00:00 to 00:00" would open nothing where all day is meant.
const _endOfDay = '23:59:59.999999';

/// The menus the page says the hours of, in the order of the tabs. One that is turned off on the hub is no tab
/// at any hour, so there is nothing to say of it.
List<Map<String, dynamic>> tabs(MenuCatalog catalog) => [
  for (final menu in catalog.menus())
    if (menu['active'] != false) menu,
];

/// The opening times of [menu], as the hub has them; none for a menu that is always open.
List<Map<String, dynamic>> openings(Map<String, dynamic> menu) => [
  for (final opening in (menu['schedule'] as Map?)?['weekly'] as List? ?? const [])
    (opening as Map).cast<String, dynamic>(),
];

bool hasHours(Map<String, dynamic> menu) => openings(menu).isNotEmpty;

/// The days [opening] holds on: all seven where it names none at all, as the hub reads it.
Set<int> daysOf(Map<String, dynamic> opening) => switch (opening['days']) {
  final List days => {
    for (final day in days)
      if (day is int && menuDays.containsKey(day)) day,
  },
  _ => menuDays.keys.toSet(),
};

/// The minutes after midnight of a time of day as the hub writes one ("11:00", "11:00:00"); 0 for what is
/// none, which the hub never keeps.
int _minutes(Object? time) {
  final parts = '$time'.split(':');
  if (parts.length < 2) return 0;
  return (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
}

int opensAt(Map<String, dynamic> opening) => _minutes(opening['from']);

/// When [opening] ends. The end of the day is its last second, or "00:00" after hours that began later than
/// that (typed on the hub): the hub reads both as open until midnight.
int closesAt(Map<String, dynamic> opening) {
  final to = '${opening['to']}', at = _minutes(to);
  return to.startsWith('23:59:59') || (at == 0 && opensAt(opening) > 0) ? midnight : at;
}

/// "11:00", as the hub is told a time.
String timeSent(int minutes) => minutes >= midnight
    ? _endOfDay
    : '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

/// "11 AM", "2:30 PM", "midnight": a time in a sentence, as this device writes its own.
String menuHour(int minutes) => minutes % midnight == 0 ? 'midnight' : hourShort(minutes);

/// "Mon to Sat", "Mon, Wed and Fri", "every day", "no day": three days or more in a row are said by their
/// first and last.
String daysWords(Set<int> days) {
  final sorted = days.toList()..sort();
  if (sorted.isEmpty) return 'no day';
  if (sorted.length == 7) return 'every day';
  final names = [for (final day in sorted) menuDays[day]!];
  if (sorted.length >= 3 && sorted.last - sorted.first == sorted.length - 1) return '${names.first} to ${names.last}';
  return listed(names);
}

/// "Mon, Wed and Fri": words in a sentence, one after the other.
String listed(List<String> words) =>
    words.length < 2 ? words.join() : '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}';

/// "Mon to Sat, 11 AM to 3 PM"; "Sun, all day". Hours that end before they begin are said as the hub holds
/// them ([aroundMidnight]): "Fri, midnight to 2 AM and 10 PM to midnight".
String openingWords(Map<String, dynamic> opening) => '${daysWords(daysOf(opening))}, ${_hoursOf(opening)}';

String _hoursOf(Map<String, dynamic> opening) {
  final from = opensAt(opening), to = closesAt(opening);
  if (aroundMidnight(opening)) return 'midnight to ${menuHour(to)} and ${menuHour(from)} to midnight';
  return from == 0 && to == midnight ? 'all day' : '${menuHour(from)} to ${menuHour(to)}';
}

/// Why the hub would never open a menu at [opening], in a sentence; null where it does.
String? neverOpens(Map<String, dynamic> opening) => daysOf(opening).isEmpty
    ? 'Pick a day: with none, these hours open nothing.'
    : opensAt(opening) == closesAt(opening)
    ? 'Starts and ends at the same time, so these hours open nothing.'
    : null;

/// Whether [opening] ends before it begins. The hub holds the time of day against the days picked and nothing
/// else, so such hours are the start of each of those days and its end, not an evening and the night after
/// it: Friday from 10 PM to 2 AM is not open at 1 AM on Saturday.
bool aroundMidnight(Map<String, dynamic> opening) => closesAt(opening) < opensAt(opening);

/// What the page of the menus says under one opening time: when the menu is on the order screen by it, or
/// what is wrong with it.
String openingSays(Map<String, dynamic> opening) =>
    neverOpens(opening) ??
    (aroundMidnight(opening)
        ? 'Ends before it starts, so open twice: ${_hoursOf(opening)}.'
        : 'On the order screen ${openingWords(opening)}.');

/// The longest of what [openingSays] can say: the room its line has from the start, so that a day picked or
/// another hour moves nothing under it.
const longestOpeningSays = [
  'On the order screen Mon, Tue, Wed, Thu, Fri and Sun, 10:30 AM to 12:30 PM.',
  'Ends before it starts, so open twice: midnight to 10:30 AM and 12:30 PM to midnight.',
];

/// The hours of [menu] in one line: "always", "Mon to Sat, 11 AM to 3 PM", several with a semicolon between
/// them, and "never" where none of them opens anything.
String hoursWords(Map<String, dynamic> menu) {
  final all = openings(menu);
  final opens = [
    for (final opening in all)
      if (neverOpens(opening) == null) openingWords(opening),
  ];
  return all.isEmpty
      ? 'always'
      : opens.isEmpty
      ? 'never'
      : opens.join('; ');
}

/// What the row of the menus says under its name: the menus with hours first, each with them, then those
/// that are always open. "Lunch: Mon to Sat, 11 AM to 3 PM. Food and Drinks: always."
String menusLine(MenuCatalog catalog) {
  final menus = tabs(catalog);
  final always = [
    for (final menu in menus)
      if (!hasHours(menu)) nameOf(menu),
  ];
  return [
    for (final menu in menus)
      if (hasHours(menu)) '${nameOf(menu)}: ${hoursWords(menu)}.',
    if (always.isNotEmpty) '${listed(always)}: always.',
  ].join(' ');
}

/// The first and the last day [menu] is there at all, which only the hub's own files and calls can give it: the
/// page says them, as they hold beside its hours, and leaves them; null for a menu that has none.
String? datesWords(Map<String, dynamic> menu) {
  final schedule = menu['schedule'] as Map? ?? const {};
  final from = _dateOf(schedule['from']), to = _dateOf(schedule['to']);
  if (from.isEmpty && to.isEmpty) return null;
  final days = [if (from.isNotEmpty) 'from $from', if (to.isNotEmpty) 'until $to'].join(' ');
  return 'Only $days: that is set on the hub.';
}

/// A day as the hub keeps one ("2026-12-31"), as people write it, with its year; what is no day as it came.
String _dateOf(Object? value) => switch (DateTime.tryParse('${value ?? ''}')) {
  final day? => '${monthDay(day)}, ${day.year}',
  null => '${value ?? ''}',
};

/// What a new opening time starts as beside those a menu has ([others]): lunch, on the days that have no hours
/// yet, or on every day where each has some.
Map<String, dynamic> newOpening([List<Map<String, dynamic>> others = const []]) {
  final taken = {for (final other in others) ...daysOf(other)};
  final left = [
    for (final day in menuDays.keys)
      if (!taken.contains(day)) day,
  ];
  return {
    'days': left.isEmpty ? [...menuDays.keys] : left,
    'from': timeSent(11 * 60),
    'to': timeSent(15 * 60),
  };
}

/// Gives [menu] the opening times [all], or none, which is always open. What else its schedule says (the
/// days it starts and ends on) stays.
void setOpenings(Map<String, dynamic> menu, List<Map<String, dynamic>> all) {
  final schedule = Map<String, dynamic>.from(menu['schedule'] as Map? ?? const {});
  if (all.isEmpty) {
    schedule.remove('weekly');
  } else {
    schedule['weekly'] = all;
  }
  menu['schedule'] = schedule;
}

/// Changes the opening time [at] of [menu] and leaves its others.
void changeOpening(Map<String, dynamic> menu, int at, Map<String, dynamic> change) => setOpenings(menu, [
  for (final (i, opening) in openings(menu).indexed) i == at ? {...opening, ...change} : opening,
]);

// --- a price of its own on a menu ----------------------------------------------------------------------------

/// The price [entry]'s menu has of its own for [size], as the menu keeps it ("10.95"); null where it rings
/// the size at the size's price.
String? ownPrice(Map<String, dynamic>? entry, String size) => (entry?['price_overrides'] as Map?)?[size]?.toString();

/// Gives [entry]'s menu the price [price] of its own for [size], or with null none: the size's price again.
void setOwnPrice(Map<String, dynamic> entry, String size, String? price) {
  final own = Map<String, dynamic>.from(entry['price_overrides'] as Map? ?? const {});
  if (price == null) {
    own.remove(size);
  } else {
    own[size] = price;
  }
  entry['price_overrides'] = own;
}

/// The menu a dish is sold from at its sizes' own prices: the first of its menus, in the order of the tabs,
/// that is always open, else the first. A box for another price there would be a second box for one price.
String? usualMenu(MenuCatalog catalog, String dish) {
  final on = {for (final entry in catalog.entriesOf(dish)) entry['menu']};
  final menus = [
    for (final menu in tabs(catalog))
      if (on.contains(menu['code'])) menu,
  ];
  return (menus.where((menu) => !hasHours(menu)).firstOrNull ?? menus.firstOrNull)?['code'] as String?;
}

/// The sizes of a dish that [entry]'s menu can ring at a price of its own: those it offers, on any menu but
/// the dish's usual one. On that one, only a size that has such a price already (from the spreadsheet).
List<Map<String, dynamic>> ownPriceSizes(MenuCatalog catalog, Map<String, dynamic> entry) {
  final dish = entry['item'] as String;
  final offered = entry['variants'] as List?;
  final usual = usualMenu(catalog, dish) == entry['menu'];
  return [
    for (final size in catalog.variantsOf(dish))
      if (offered == null || offered.contains(size['id']))
        if (!usual || ownPrice(catalog.saved('entry', entry['id'] as String), size['id'] as String) != null) size,
  ];
}
