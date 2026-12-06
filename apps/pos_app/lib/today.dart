/// Today so far, as the hub reckons it for one screen (`GET /reports/today`, docs/today.md): the day's
/// report as it stands, the whole of the same weekday a week earlier, and how far each had come by this time
/// of day. The hub does every sum; this is its answer read into names, and the words the screen says them
/// with.
library;

import 'day_report.dart';
import 'dishes_report.dart' show percentBeside, together;
import 'sales_report.dart';

/// One hour of the night on both days: what the dishes rung in it sell for.
typedef HourBeside = ({int? hour, String now, String before});

String _s(Object? value, [String or = '']) => value is String ? value : or;
int _i(Object? value) => value is num ? value.toInt() : 0;
Map<String, dynamic> _map(Object? value) => value is Map ? value.cast<String, dynamic>() : const {};

class TodayReport {
  const TodayReport({
    required this.day,
    required this.before,
    this.nowMs = 0,
    this.paceNow = '0.00',
    this.paceBefore = '0.00',
    this.perCheck,
    this.hours = const [],
    this.openCount = 0,
    this.openTotal = '0.00',
    this.openDue = '0.00',
    this.foodCost,
  });

  factory TodayReport.fromJson(Map<String, dynamic> json) {
    final pace = _map(json['pace']), open = _map(json['open']);
    return TodayReport(
      day: DayReport.fromJson(_map(json['day'])),
      before: SalesSpan.fromJson(_map(json['before'])),
      nowMs: _i(json['now_ms']),
      paceNow: _s(pace['now'], '0.00'),
      paceBefore: _s(pace['before'], '0.00'),
      perCheck: json['per_check'] is String ? json['per_check'] as String : null,
      hours: [
        if (json['hours'] is List)
          for (final row in json['hours'] as List)
            if (row is Map)
              (
                hour: row['hour'] is num ? (row['hour'] as num).toInt() : null,
                now: _s(row['now'], '0.00'),
                before: _s(row['before'], '0.00'),
              ),
      ],
      openCount: _i(open['count']),
      openTotal: _s(open['total'], '0.00'),
      openDue: _s(open['due'], '0.00'),
      foodCost: WeekFoodCost.of(json['food_cost']),
    );
  }

  /// The day that is running, exactly as The day reads it.
  final DayReport day;

  /// The same weekday a week earlier, the whole of it.
  final SalesSpan before;

  /// The hub's clock when it reckoned this.
  final int nowMs;

  /// The dishes rung in by this time of day, before comps and tax: today, and on [before]'s day.
  final String paceNow;
  final String paceBefore;

  /// Today's net sales for each check; null before the first.
  final String? perCheck;

  /// The hours either day sold anything in, in the order a night runs, dishes with no time kept last.
  final List<HourBeside> hours;

  /// The checks open at this moment, tonight's and any left open from an earlier day: how many, what they
  /// come to, and what is not paid on them.
  final int openCount;
  final String openTotal;
  final String openDue;

  /// The food cost of the whole days before today against the number aimed for; null where the hub says
  /// nothing of it: nobody typed a number, nothing sold in those days has a cost, or the hub is older.
  final WeekFoodCost? foodCost;

  /// The open checks, the oldest first: the ones left from an earlier day, then tonight's.
  List<DayCheck> get openChecks => [...day.earlier, ...day.open];
}

/// A category that is over the number its dishes together are held to, as Today names it: what the menu
/// calls it, and by how much money it is over ("142.55"). And, from a hub that says which way it is going
/// (docs/today.md, "Better or worse"): the number it is held to ([aimPercent]), its food cost in those days
/// ([percent], "40.2") and in the days before them ([before]), each as the list by food cost reads it on
/// the category's row. Null where the hub does not say it: a hub from before that, or, for [before], nothing
/// with a cost sold of it in the days before.
typedef OverCategory = ({String name, String overBy, int? aimPercent, String? percent, String? before});

/// The food cost of the whole days before today (`food_cost` of `GET /reports/today`, docs/today.md): the
/// days "7 days" reads in Dishes sold, against the food cost the location and its categories aim for
/// (docs/food-cost-aim.md). Every figure is the hub's, the same the list by food cost reads for those days.
class WeekFoodCost {
  const WeekFoodCost({
    required this.first,
    required this.last,
    this.percent,
    this.before,
    this.aimPercent,
    this.held = 0,
    this.overCount = 0,
    this.over = const [],
  });

  /// What the hub said, read into names. Null unless it names the days and held a category to a number:
  /// there is then nothing to say, and Today has no card for it.
  static WeekFoodCost? of(Object? json) {
    if (json is! Map) return null;
    final first = DateTime.tryParse(_s(json['first'])), last = DateTime.tryParse(_s(json['last']));
    final held = _i(json['held']);
    if (first == null || last == null || last.isBefore(first) || held <= 0) return null;
    final over = [
      if (json['over'] is List)
        for (final one in json['over'] as List)
          if (one case {'name': final String name, 'over_by': final String by} when name.isNotEmpty)
            (
              name: name,
              overBy: by,
              aimPercent: one['aim_percent'] is num ? (one['aim_percent'] as num).toInt() : null,
              percent: _figure(one['cost_percent']),
              before: _figure(one['before_cost_percent']),
            ),
    ];
    final aim = json['aim_percent'];
    return WeekFoodCost(
      first: first,
      last: last,
      percent: json['cost_percent'] is String ? json['cost_percent'] as String : null,
      before: _figure(json['before_cost_percent']),
      aimPercent: aim is num ? aim.toInt() : null,
      held: held,
      // never fewer than it names
      overCount: _i(json['over_count']) < over.length ? over.length : _i(json['over_count']),
      over: over,
    );
  }

  /// The first and the last of the days read.
  final DateTime first;
  final DateTime last;

  /// The food cost of all the dishes sold in them that have a cost ("32.6"); null where they sold for nothing.
  final String? percent;

  /// What that was in the days before them, as many days (the days "7 days" is held beside in Dishes sold);
  /// null where nothing with a cost sold then, and from a hub that does not say it.
  final String? before;

  /// The one number every dish goes by; null where a category or a dish has one of its own, or only
  /// categories have.
  final int? aimPercent;

  /// How many categories were held to a number, and how many of those are over theirs.
  final int held;
  final int overCount;

  /// The first of the categories over, the furthest over its number first, as the list by food cost has them.
  final List<OverCategory> over;

  /// How many days were read.
  int get days => last.difference(first).inDays + 1;

  /// How many categories are over beside the ones named.
  int get more => overCount - over.length;

  /// Which way the food cost of all the dishes went against the days before ([percentBeside]: "up from
  /// 31.9%"); null where either is not known.
  Change? get moved => percentBeside(percent, before);

  /// Whether each category named has a row of its own: the hub said the food cost and the number of every
  /// one of them. A hub from before that names them in a sentence ([overCategoriesWords]), as it always did.
  bool get rows => over.isNotEmpty && over.every((one) => one.percent != null && one.aimPercent != null);

  /// Whether anything here is said against the days before: the food cost of all the dishes, or a row's.
  bool get beside => moved != null || (rows && over.any((one) => overMoved(one) != null));
}

/// Which way a category Today names went against the days before, in the words the list by food cost has
/// for it ([percentBeside]): "up from 37.5%", "down from 41.0%", "the same as before". Null where the hub
/// said no food cost of the days before for it.
Change? overMoved(OverCategory category) => percentBeside(category.percent, category.before);

/// A food cost as the hub said it ("31.9"), or null: only a figure can be held beside another.
String? _figure(Object? value) => value is String && double.tryParse(value) != null ? value : null;

/// What stands under the food cost on Today: the days it is of, the days they are held beside where
/// anything is said against those, and the one number aimed for where there is one. "The 7 days up to
/// yesterday, beside the 7 days before · you aim for 30%".
String weekFoodCostWords(WeekFoodCost week) => [
  'The ${week.days} days up to yesterday${week.beside ? ', beside the ${week.days} days before' : ''}',
  if (week.aimPercent != null) together('you aim for ${week.aimPercent}%'),
].join(' · ');

/// How many categories are over their number, for the line that stands over their rows: "2 categories are
/// over their number:".
String overCountWords(WeekFoodCost week) =>
    week.overCount == 1 ? '1 category is over its number:' : '${week.overCount} categories are over their number:';

/// What a row of Today says of a category over its number, in the words the list by food cost says it with
/// ([overWholeWords]): "over your 30% by $142.55". The money holds together with its "by" ([together]), so
/// a figure never stands alone on the next line.
String overRowWords(OverCategory category) =>
    'over your ${category.aimPercent}% ${together('by ${dollars(category.overBy)}')}';

/// How many more categories are over than have a row, under the rows: "and 2 more".
String overMoreWords(WeekFoodCost week) => week.more > 0 ? together('and ${week.more} more') : '';

/// What Today says of the categories against their numbers: "2 categories are over their number:
/// Appetizers by $142.55 · Beer by $26.40 · and 1 more", or that none is. The money of a category holds
/// together with its "by" ([together]) and with the dot after it, so a figure never stands alone on the
/// next line and no line begins with a dot.
String overCategoriesWords(WeekFoodCost week) {
  if (week.overCount == 0) return 'No category is over its number.';
  final count = week.overCount == 1
      ? '1 category is over its number'
      : '${week.overCount} categories are over their number';
  if (week.over.isEmpty) return '$count.';
  return [
    for (final (n, category) in week.over.indexed)
      '${n == 0 ? '$count: ' : ''}${category.name} ${together('by ${dollars(category.overBy)}')}',
    if (week.more > 0) together('and ${week.more} more'),
  ].join('\u00A0· ');
}

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/// The day held beside today, as a person names it: "last Monday".
String lastWeekday(DateTime day) => 'last ${_weekdays[day.weekday - 1]}';

/// Where tonight stands against the same time a week ago: [words] ("13.6% ahead of last Monday at this
/// time"), and [up] true when ahead, false when behind, null when neither can be said. Empty words when
/// nothing was rung in on either day.
Change paceWords(String now, String before, DateTime beforeDay) {
  final a = double.tryParse(now) ?? 0, b = double.tryParse(before) ?? 0;
  final then = lastWeekday(beforeDay);
  if (a == 0 && b == 0) return (words: '', up: null);
  if (b == 0) return (words: 'Nothing had been rung in by this time $then', up: null);
  if (a == b) return (words: 'Level with $then at this time', up: null);
  final moved = changeWords(a, b);
  final percent = moved.words.replaceFirst(RegExp(r'^(up|down) '), '');
  return (words: '$percent ${moved.up! ? 'ahead of' : 'behind'} $then at this time', up: moved.up);
}

/// How long ago [sinceMs] was at [nowMs], as a person says it: "5 min", "1 h 20 min", "2 days".
String sinceWords(int nowMs, int sinceMs) {
  final minutes = ((nowMs - sinceMs) / 60000).floor().clamp(0, 1 << 31);
  if (minutes >= 48 * 60) return '${minutes ~/ (24 * 60)} days';
  return minutesWords(minutes);
}

/// Time worked as a person says it: "31 h 30 min", "45 min".
String workedWords(int ms) => minutesWords((ms / 60000).round());
