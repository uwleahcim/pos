import 'day_report.dart' show dollars;
import 'prices_ahead.dart' show PriceToKeep, dayOf;

/// The prices that saves of the menu changed, as the hub lists them (`GET /admin/menu/price-changes`,
/// docs/price-changes.md): each save that changed what a size sells for or what an option adds, newest
/// first, with every such price before and after. It is for whoever has to say the same on the website's
/// menu and on a printed one: the POS changes neither, and nothing of this is sent anywhere.
///
/// The hub reads its own log of the menu and decides everything here: which saves there are, their order,
/// the order of the prices in one (the menu's), and how each thing is named. This is its answer read into
/// names. An amount stays the hub's own words ("9.95"), and [dollars] writes one for a person.

String _s(Object? value) => value is String ? value : '';
String? _named(Object? value) => value is String && value.isNotEmpty ? value : null;
int _i(Object? value) => value is int ? value : 0;
List<Map<String, dynamic>> _rows(Object? value) => [
  if (value is List)
    for (final row in value)
      if (row is Map) row.cast<String, dynamic>(),
];

/// "$9.95 to $10.95": a price before a save and after it, as the paper says it ("9.95 to 10.95").
String wasToNow(String was, String now) => '${dollars(was)} to ${dollars(now)}';

/// What a size of a dish sold for before a save, and what it sells for since. A price a menu has of its own for
/// a size (docs/menus.md, "A price of its own on a menu") is one too, listed after the sizes under that menu's
/// name: "On Lunch" ([menu]).
class PriceOfSize {
  const PriceOfSize({
    this.id = '',
    this.category,
    this.menu,
    this.dish,
    this.size,
    required this.was,
    required this.now,
    this.has,
    this.back,
  });

  factory PriceOfSize.fromJson(Map<String, dynamic> json) => PriceOfSize(
    id: _s(json['id']),
    category: _named(json['category']),
    menu: _named(json['menu']),
    dish: _named(json['dish']),
    size: _named(json['size']),
    was: _s(json['was']),
    now: _s(json['now']),
    has: _named(json['has']),
    back: _named(json['back']),
  );

  /// What the hub is asked for the size by where its price is to be changed while it waits for a day
  /// (docs/prices-ahead.md), and where a save's old price of it is put back (docs/price-changes.md): the
  /// size as the menu engine names it, "WINGS:6pc". Empty for a size that is gone from the menu, and from
  /// a hub older than changing what waits (in a save's list: older than putting prices back).
  final String id;

  /// The dish's category as the menu names it now; none for a dish that is gone from the menu since. Of a
  /// price a menu has of its own, that menu, "On Lunch": such prices stand together, by menu.
  final String? category;

  /// The menu whose own price it is, "Lunch"; none for what a size sells for as usual, and from a hub older
  /// than listing the prices menus have of their own.
  final String? menu;

  /// The dish as the menu names it now; none for one that is gone from the menu since.
  final String? dish;

  /// The size, where the dish has more than one: the price of a dish with one size is the dish's. Of a dish
  /// that is gone it is the name the log has of the size.
  final String? size;

  final String was;
  final String now;

  /// In a save's list, the price the menu has for the size as the list was read ("10.95"). None for a size
  /// that is gone from the menu, in a set that waits, and from a hub older than putting prices back.
  final String? has;

  /// In a save's list, the price the size would have if the save's old prices were put back
  /// (docs/price-changes.md, "Put the old prices back"): [was], where the menu still has what the save left
  /// ([now]). None where it would stay as it is: a later save priced it again, it is back already, or it
  /// is gone from the menu. The hub decides it; nothing here does.
  final String? back;

  /// What the price is the price of: "Chicken Wings, 6 pieces", "Egg Roll" for a dish with one size, and
  /// of a dish that is gone from the menu what the log has of its size ("Large"), as the paper says it.
  String get what => switch ((dish, size)) {
    (final dish?, final size?) => '$dish, $size',
    (final dish?, null) => dish,
    (null, final size?) => size,
    (null, null) => 'A dish',
  };

  /// The same where no heading says which menu's own price it is: "Chicken Wings, 6 pieces, on Lunch".
  String get whole => menu == null ? what : '$what, on $menu';

  /// What its line in a list says, under the heading of its [category]: [what]. One that stands under no
  /// category, as it is gone from the menu, says the menu it was on itself.
  String get listed => category == null ? whole : what;

  /// It at [price], as the hub is asked to keep it for a day or to put it back.
  PriceToKeep at(String price) => menu == null ? PriceToKeep.size(id, price) : PriceToKeep.menu(id, price, menu: menu!);

  String get prices => wasToNow(was, now);
}

/// What an option added before a save, and what it adds since.
class PriceOfOption {
  const PriceOfOption({
    this.id = '',
    this.group,
    required this.option,
    required this.was,
    required this.now,
    this.has,
    this.back,
  });

  factory PriceOfOption.fromJson(Map<String, dynamic> json) => PriceOfOption(
    id: _s(json['id']),
    group: _named(json['group']),
    option: _s(json['option']),
    was: _s(json['was']),
    now: _s(json['now']),
    has: _named(json['has']),
    back: _named(json['back']),
  );

  /// What the hub is asked for the option by where its price is to be changed while it waits for a day:
  /// the option as the menu engine names it, "addons:shrimp". Empty as [PriceOfSize.id] is.
  final String id;

  /// The option's group as the menu names it now; none for one that is gone from the menu since.
  final String? group;
  final String option;
  final String was;
  final String now;

  /// What the menu has for the option as the list was read, and what it would go back to, as
  /// [PriceOfSize.has] and [PriceOfSize.back] are. None as well for an option nobody is charged for any
  /// more, and for one that is priced another way than in that save.
  final String? has;
  final String? back;

  String get prices => wasToNow(was, now);
}

/// One save of the menu that changed a price: when and by whom, and every price it changed.
class PriceSave {
  const PriceSave({
    required this.save,
    this.at,
    this.ahead,
    this.aheadChanged,
    this.aheadChangedBy = '',
    this.aheadBackFrom,
    this.aheadEarly = false,
    this.aheadName = '',
    this.ends,
    this.by = '',
    this.up = 0,
    this.down = 0,
    this.sizes = const [],
    this.options = const [],
  });

  factory PriceSave.fromJson(Map<String, dynamic> json) => PriceSave(
    save: _i(json['save']),
    at: DateTime.tryParse(_s(json['at']))?.toLocal(),
    ahead: DateTime.tryParse(_s(json['ahead']))?.toLocal(),
    aheadChanged: DateTime.tryParse(_s(json['ahead_changed']))?.toLocal(),
    aheadChangedBy: _s(json['ahead_changed_by']),
    aheadBackFrom: dayOf(json['ahead_back_from']),
    aheadEarly: json['ahead_early'] == true,
    aheadName: _s(json['ahead_name']),
    ends: dayOf(json['ends']),
    by: _s(json['by']),
    up: _i(json['up']),
    down: _i(json['down']),
    sizes: [for (final row in _rows(json['sizes'])) PriceOfSize.fromJson(row)],
    options: [for (final row in _rows(json['options'])) PriceOfOption.fromJson(row)],
  );

  /// The hub's number for the save: what it is asked for by when one is to be printed.
  final int save;

  /// When it was saved, by this device's clock; none where the hub's word for it reads as no time.
  final DateTime? at;

  /// When its prices were kept, where the save was the start of prices kept for a day
  /// (docs/prices-ahead.md): the hub made it by itself on that day, in the name of whoever kept them. None
  /// for a save somebody pressed Save for, and from a hub older than prices kept for a day.
  final DateTime? ahead;

  /// Where somebody changed those prices while they waited (a price, or the day): when they last did, and
  /// who. None and empty for prices nobody changed, for a save that was no start, and from an older hub.
  final DateTime? aheadChanged;
  final String aheadChangedBy;

  /// Where the save put prices back after a stretch of days (docs/prices-ahead.md, "Prices that end by
  /// themselves"): the day that stretch began. None for every other save, and from an older hub.
  final DateTime? aheadBackFrom;

  /// Where the save was somebody's press before the day: the end of a stretch before its last day
  /// (docs/prices-ahead.md, "End holiday prices early"; [aheadBackFrom] says which), or prices started
  /// before their first day ("Start prices early"). The save is theirs ([by]), not the hub's own doing on
  /// a day. False for every other save, and from an older hub.
  final bool aheadEarly;

  /// What the prices that started were called, where whoever kept them gave them a name
  /// (docs/prices-ahead.md, "A name for a holiday's prices"): on the start of a stretch and on the save that
  /// ended it. Empty for every other save, and from an older hub.
  final String aheadName;

  /// Where the save began a stretch of days whose end still waits (docs/prices-ahead.md, "Prices that end
  /// by themselves"): the day the prices from before come back by themselves. Such a save's old prices
  /// are not put back from this list; the stretch is ended where it is listed. None for every other save,
  /// once the stretch is over, and from an older hub.
  final DateTime? ends;

  /// Who saved: a name, or the hub's words for a save that was nobody's ("an import of the menu"). Of
  /// prices kept for a day, whoever kept them; of prices started or ended at a press ([aheadEarly]),
  /// whoever pressed.
  final String by;

  /// How many prices the save took up, and how many down.
  final int up;
  final int down;

  /// The sizes whose price it changed, in the order of the menu; those of dishes gone since come last.
  final List<PriceOfSize> sizes;

  /// The options whose price it changed, by group in the order of the menu; those gone since come last.
  final List<PriceOfOption> options;

  /// How many prices it changed.
  int get count => sizes.length + options.length;

  /// What putting its old prices back would put on the menu, as the hub is told it: every size and every
  /// option of the save that the hub says would go back ([PriceOfSize.back]), at that price. The hub puts
  /// exactly these on the menu, or nothing.
  List<PriceToKeep> get backs => [
    for (final size in sizes)
      if (size.back case final back? when size.id.isNotEmpty) size.at(back),
    for (final option in options)
      if (option.back case final back? when option.id.isNotEmpty) PriceToKeep.option(option.id, back),
  ];

  /// The sizes by category, in the hub's order: a category, then its sizes. The dishes that are gone from
  /// the menu since stand under no category (null).
  List<(String?, List<PriceOfSize>)> get byCategory => gathered(sizes, (size) => size.category);

  /// The options by group, in the hub's order; those of a group that is gone since under none (null).
  List<(String?, List<PriceOfOption>)> get byGroup => gathered(options, (option) => option.group);
}

/// [lines] as the hub listed them, cut where the name [of] a line changes: the hub sorts, and what follows
/// one name is that name's until another comes.
List<(String?, List<T>)> gathered<T>(List<T> lines, String? Function(T line) of) {
  final cut = <(String?, List<T>)>[];
  for (final line in lines) {
    if (cut.isEmpty || cut.last.$1 != of(line)) cut.add((of(line), <T>[]));
    cut.last.$2.add(line);
  }
  return cut;
}

/// The hub's list of the saves that changed a price, newest first.
class PriceChanges {
  const PriceChanges([this.saves = const [], this.revision]);

  factory PriceChanges.fromJson(Map<String, dynamic> json) => PriceChanges([
    for (final row in _rows(json['saves'])) PriceSave.fromJson(row),
  ], json['revision'] is int ? json['revision'] as int : null);

  final List<PriceSave> saves;

  /// The menu's revision as the list was read: what the hub is told with a press that puts old prices
  /// back, so that it puts back nothing where the menu was saved since. None from a hub older than putting
  /// prices back, which is how this app knows one.
  final int? revision;
}

/// What the hub answers once it put the old prices of a save back
/// (`POST /admin/menu/price-changes/{save}/back`): the list as it reads from then on, the new save first,
/// and how many prices went back.
class PutBack {
  const PutBack(this.list, {this.prices = 0});

  factory PutBack.fromJson(Map<String, dynamic> json) =>
      PutBack(PriceChanges.fromJson(json), prices: _i(json['prices']));

  final PriceChanges list;
  final int prices;
}

/// How many prices a save took up and how many down, as its paper says it: "12 prices went up, 1 went
/// down", "1 price went up", "3 prices went down".
String wentWords(int up, int down) {
  String many(int count) => '$count ${count == 1 ? 'price' : 'prices'}';
  if (up > 0 && down > 0) return '${many(up)} went up, $down went down';
  return up > 0 ? '${many(up)} went up' : '${many(down)} went down';
}

/// What the line of a save says of who made it: "Saved by Mike"; and of a save that was the start of prices
/// kept for a day (docs/prices-ahead.md), which the hub made by itself on that day, who kept them and
/// when: "Kept for this day by Mike on Dec 11", "... by Mike yesterday". Where somebody changed them while
/// they waited, who did last and when: "..., changed by Holly on Dec 20". And of a save that put prices back
/// after a stretch of days, which the hub made by itself as well: "Back after the prices that started on
/// Dec 31: kept by Mike on Dec 11". One that somebody ended at a press, before the stretch's last day, is
/// that person's save: "Ended early by Holly: back after the prices that started on Dec 31". So is one of
/// prices that somebody started at a press, before their first day: "Started early by Holly: kept on Dec
/// 11 for a later day". Prices that were given a name say it first: "New Year's Eve · Kept for this day by
/// Mike on Dec 11".
String savedByWords(PriceSave save, DateTime now) {
  final kept = save.ahead;
  if (kept == null) return 'Saved by ${save.by}';
  final name = save.aheadName.isEmpty ? '' : '${save.aheadName} · ';
  String on(DateTime at) {
    final day = shortDayWords(at, now);
    return day == 'today' || day == 'yesterday' ? day : 'on $day';
  }

  if (save.aheadEarly) {
    return switch (save.aheadBackFrom) {
      final began? => '${name}Ended early by ${save.by}: back after the prices that started ${on(began)}',
      null => '${name}Started early by ${save.by}: kept ${on(kept)} for a later day',
    };
  }
  final changed = save.aheadChanged;
  final who = save.aheadChangedBy.isEmpty ? '' : ' by ${save.aheadChangedBy}';
  final after = '${save.by} ${on(kept)}${changed == null ? '' : ', changed$who ${on(changed)}'}';
  return switch (save.aheadBackFrom) {
    final began? => '${name}Back after the prices that started ${on(began)}: kept by $after',
    null => '${name}Kept for this day by $after',
  };
}

/// A day gone by beside [now], in the middle of a sentence: "today", "yesterday", "Dec 8", and "Dec 8,
/// 2025" for one of another year.
String shortDayWords(DateTime at, DateTime now) {
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(at.year, at.month, at.day)).inDays;
  if (days == 0) return 'today';
  if (days == 1) return 'yesterday';
  final date = '${_months[at.month - 1]} ${at.day}';
  return at.year == now.year ? date : '$date, ${at.year}';
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// The day of a save beside [now]: "Today", "Yesterday", "Tue Dec 8", and "Dec 8, 2025" for one of another
/// year.
String saveDayWords(DateTime at, DateTime now) {
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(at.year, at.month, at.day)).inDays;
  if (days == 0) return 'Today';
  if (days == 1) return 'Yesterday';
  final date = '${_months[at.month - 1]} ${at.day}';
  return at.year == now.year ? '${_weekdays[at.weekday - 1]} $date' : '$date, ${at.year}';
}
