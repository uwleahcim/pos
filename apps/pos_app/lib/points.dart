/// Points (docs/points.md): where the owner set a rate, the guest who pays a check earns points on it, so
/// many a dollar of what it came to before tax, charges and tips, less comps and discounts. The hub does
/// every sum and reads a guest's points off their checks; this is its rules read into names
/// ([PointsRules]), what a manager sends to change them ([PointsChange]), and the words the screens say a
/// count and a reason in. Nobody earns until somebody sets a rate.
///
/// Spending: where the owner set what points are worth ([PointsSpend]), the points of the guest whose
/// number is on a check take money off it, as a discount the hub reckons. [SpendOffer] is what the hub
/// says can be spent on a check; nobody spends until the owner sets a worth.
///
/// A dish for points: the owner lists dishes and what one of each costs in points ([PointsReward]), and a
/// guest trades that many for one of the dish on their check, as a discount on that dish the hub reckons.
/// [RewardOffers] is what the hub says can be traded on a check; nobody trades until the owner lists a dish.
///
/// By hand: a manager gives a guest points or takes some away, with a reason and their PIN ([HandChange],
/// what the hub keeps of each; [HandRules], what one change is held to). They are the one thing about
/// points the hub keeps: every change, for good.
library;

import 'clock.dart';
import 'money.dart';

String _s(Object? value, [String or = '']) => value is String ? value : or;
int _i(Object? value, [int or = 0]) => value is num ? value.toInt() : or;
DateTime? _day(Object? value) => value is String ? DateTime.tryParse(value) : null;

/// A count as people read it: "1,240".
String manyWords(int n) {
  final digits = '${n.abs()}';
  final grouped = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) grouped.write(',');
    grouped.write(digits[i]);
  }
  return grouped.toString();
}

/// "1 point", "1,240 points".
String pointsWords(int points) => '${manyWords(points)} ${points == 1 ? 'point' : 'points'}';

/// The short form for where room is scarce, beside a name on a check: "1,240 pts".
String pointsShort(int points) => '${manyWords(points)} ${points == 1 ? 'pt' : 'pts'}';

/// The bonus that is due a party before it sits, in full, as the host's book and the waitlist say it on
/// the party opened (docs/points.md, "The bonus in the host's book"): "50 points for coming back, on the
/// next check they pay", or "50 points for a first visit, on the first check they pay" for a number that
/// is new. Null where neither is due. A guest who is back is not new: [back] comes first.
String? bonusDueWords({int back = 0, int first = 0}) => back > 0
    ? '${pointsWords(back)} for coming back, on the next check they pay'
    : first > 0
    ? '${pointsWords(first)} for a first visit, on the first check they pay'
    : null;

/// A rate as the hub writes it ("1", "1.5", "0.25") read as a number; 0 for one that is none.
double rateOf(String rate) => double.tryParse(rate) ?? 0;

/// "1 point a dollar", "1.5 points a dollar".
String rateWords(String rate) => '$rate ${rateOf(rate) == 1 ? 'point' : 'points'} a dollar';

/// How long points last, as people say it: "a year", "90 days".
String lastWords(int days) => days == 365 ? 'a year' : '$days days';

/// Why a visit earned no points, in a few words; null where there is nothing to add: the visit earned
/// some, or the line already says why (another guest paid the check, or nobody said who did).
String? whyNoPoints(String why) => switch (why) {
  'off' => 'no points were given that day',
  'open' => 'no points until the check is closed',
  'kind' => 'this kind of order earns no points',
  'catering' => 'catering earns no points',
  'nothing' => 'nothing on it earns points',
  'gone' => 'its points ran out',
  _ => null,
};

/// Dollars as the hub writes them ("5", "0.5", "12.40") read as cents; 0 for what is no amount.
int _cents(String dollars) => cents(dollars);

/// Cents as people read them: "\$5.00".
String _dollars(int cents) => dollars(money(cents));

/// What so many points take off where 100 of them are worth [worth] dollars, in cents: rounded down, as
/// the hub does it (`money_of` in pos.orders.points), on the worth exactly as it is written.
int pointsCents(int points, String worth) {
  final each = Dec.tryParse(worth);
  if (points <= 0 || each == null || each.sign <= 0) return 0;
  return each.times(points).percent.centsDown;
}

/// "\$5.00" for what so many points take off.
String pointsMoney(int points, String worth) => _dollars(pointsCents(points, worth));

/// "100 points take \$5.00 off".
String worthWords(String worth) => '100 points take ${_dollars(_cents(worth))} off';

/// What a check of [dollars] of food earns where a dollar earns [perDollar] points, at [times] the points (a
/// slow time or a date that earns more): a sample for the settings, before anything is saved. Worked out on
/// the rates as they are written and a part of a point dropped, as the hub earns them (`made` in
/// pos.orders.points): 1.15 a dollar is 115 on $100.00, where a `double` holds 1.1499... and said 114.
int pointsEarned(int dollars, String perDollar, [String times = '1']) {
  final rate = Dec.tryParse(perDollar), by = Dec.tryParse(times);
  if (dollars <= 0 || rate == null || by == null || rate.sign <= 0 || by.sign <= 0) return 0;
  return (rate * by).times(dollars).floor;
}

/// What a guest gets back of what they spend, in percent, where a dollar earns [perDollar] points and 100
/// points are worth [worth] dollars: "5", "2.5". To two places, a half going up, on the rates as written.
String backPercent(String perDollar, String worth) {
  final rate = Dec.tryParse(perDollar), each = Dec.tryParse(worth);
  if (rate == null || each == null) return '0';
  final hundredths = (rate * each).cents; // a percentage to two places is so many hundredths
  return hundredths % 100 == 0 ? '${hundredths ~/ 100}' : money(hundredths).replaceFirst(RegExp(r'0+$'), '');
}

/// What points are worth when they are spent, and how (the `spend` of the hub's rules).
class PointsSpend {
  const PointsSpend({this.on = false, this.worth = '0', this.alcohol = false, this.pin = true});

  /// A hub older than spending says nothing of it: off.
  factory PointsSpend.fromJson(Object? json) {
    if (json is! Map) return const PointsSpend();
    return PointsSpend(
      on: json['on'] == true,
      worth: _s(json['worth'], '0'),
      alcohol: json['alcohol'] == true,
      pin: json['pin'] != false,
    );
  }

  /// Points can be spent: the owner set what they are worth.
  final bool on;

  /// The dollars 100 points take off a check, in the hub's own words ("5"); "0" is off.
  final String worth;

  /// Whether points take money off alcoholic drinks. Off unless the owner turned it on.
  final bool alcohol;

  /// Whether spending asks for a manager's PIN. On unless the owner turned it off.
  final bool pin;
}

/// A dish a guest can trade points for, as the owner listed it (the `rewards` of the hub's rules): the
/// dish, the one size of it that is meant or any size, and what one of it costs in points.
class PointsReward {
  const PointsReward({
    required this.item,
    required this.points,
    this.variant = '',
    this.name = '',
    this.size = '',
    this.gone = false,
    this.barred = false,
  });

  /// Null for a row that names no dish.
  static PointsReward? of(Object? json) {
    if (json is! Map || json['item'] is! String || (json['item'] as String).isEmpty) return null;
    return PointsReward(
      item: json['item'] as String,
      points: _i(json['points']),
      variant: _s(json['variant']),
      name: _s(json['name']),
      size: _s(json['size']),
      gone: json['gone'] == true,
      barred: json['barred'] == true,
    );
  }

  /// The menu's code for the dish, and the id of the one size meant (empty: any size).
  final String item;
  final String variant;

  /// What one of it costs.
  final int points;

  /// What the menu calls the dish and the size.
  final String name;
  final String size;

  /// The dish left the menu since it was listed: nobody can ring it in, so nobody trades for it.
  final bool gone;

  /// An alcoholic drink while points pay for none: on the list, and not to be had.
  final bool barred;

  /// What a check and the hub call this reward: its size's id, or its dish's code for any size.
  String get id => variant.isEmpty ? item : variant;

  /// "Spring roll", "General Tso's Chicken (Quart)".
  String get words => size.isEmpty ? name : '$name ($size)';

  PointsReward costing(int points) =>
      PointsReward(item: item, points: points, variant: variant, name: name, size: size, gone: gone, barred: barred);

  /// As a save sends it: the hub says the names.
  Map<String, dynamic> toJson() => {'item': item, if (variant.isNotEmpty) 'variant': variant, 'points': points};
}

/// A dish on a check that can be had for points now: which reward and which line, what the dish was rung
/// as, what it costs in points, what one of it takes off, and how many points the guest is short of it.
class RewardLine {
  const RewardLine({
    required this.reward,
    required this.lineId,
    this.name = '',
    this.points = 0,
    this.amount = '0.00',
    this.short = 0,
  });

  static RewardLine? of(Object? json) {
    if (json is! Map || json['reward'] is! String || json['line_id'] is! String) return null;
    return RewardLine(
      reward: json['reward'] as String,
      lineId: json['line_id'] as String,
      name: _s(json['name']),
      points: _i(json['points']),
      amount: _s(json['amount'], '0.00'),
      short: _i(json['short']),
    );
  }

  final String reward;
  final String lineId;
  final String name;
  final int points;
  final String amount;
  final int short;

  /// The guest has the points for it.
  bool get can => short <= 0;
}

/// What the hub says of dishes for points on a check (the `rewards` of `GET /orders/{id}/points`): whether
/// the owner listed any, the dishes of this check that can be traded now, the ones had for points already,
/// what the list offers, and why none can be traded where none can for the whole check.
class RewardOffers {
  const RewardOffers({
    this.on = false,
    this.pin = true,
    this.listed = const [],
    this.points,
    this.lines = const [],
    this.had = const [],
    this.why = 'no_rewards',
  });

  /// A hub older than dishes for points says nothing of them: off.
  factory RewardOffers.fromJson(Object? json) {
    if (json is! Map) return const RewardOffers();
    return RewardOffers(
      on: json['on'] == true,
      pin: json['pin'] != false,
      listed: [
        if (json['listed'] case final List rows)
          for (final row in rows)
            if (row is Map)
              PointsReward(
                item: _s(row['id']),
                points: _i(row['points']),
                name: _s(row['name']),
                size: _s(row['size']),
              ),
      ],
      points: json['points'] is num ? (json['points'] as num).toInt() : null,
      lines: [
        if (json['lines'] case final List rows)
          for (final row in rows) ?RewardLine.of(row),
      ],
      had: [
        if (json['had'] case final List rows)
          for (final row in rows) ?RewardLine.of(row),
      ],
      why: _s(json['why'], 'no_rewards'),
    );
  }

  /// The owner listed a dish: until then no screen says anything of dishes for points.
  final bool on;

  /// Whether a trade asks for a manager's PIN: the same switch as spending.
  final bool pin;

  /// The dishes to be had here, in the owner's order.
  final List<PointsReward> listed;

  /// How many points the guest whose number is on the check has; null with no number on it.
  final int? points;

  /// The dishes on this check that can be traded now, and the ones had for points already.
  final List<RewardLine> lines;
  final List<RewardLine> had;

  /// Why none can be traded for the whole check ("no_rewards", "closed", "no_guest"); empty otherwise.
  final String why;

  /// Why no dish can be traded, in words; null where the check has one to trade, or the list is empty.
  String? get whyWords => switch (why) {
    _ when !on => null,
    'closed' => 'This check is closed. Reopen it to trade points for a dish.',
    'no_guest' => "No guest's number is on this check. Type it first, then trade their points.",
    _ when lines.isEmpty => 'No dish on this check can be had for points${had.isEmpty ? '' : ' any more'}.',
    _ => null,
  };

  /// "Spring roll 60 points · General Tso's Chicken (Quart) 90 points", the first few and how many more.
  String listedWords({int most = 4}) {
    final shown = [for (final one in listed.take(most)) '${one.words} ${pointsWords(one.points)}'];
    final more = listed.length - shown.length;
    return [...shown, if (more > 0) 'and $more more'].join(' · ');
  }
}

/// What the hub says can be spent on a check (`GET /orders/{id}/points`): the rules, the points of the
/// guest whose number is on the check, the most that fits the check now, what is spent on it already, and
/// why nothing can be where nothing can; and the same for the dishes that can be had for points
/// ([rewards]).
class SpendOffer {
  const SpendOffer({
    this.spend = const PointsSpend(),
    this.guest = false,
    this.points,
    this.mostPoints = 0,
    this.mostAmount = '0.00',
    this.spentId,
    this.spentPoints = 0,
    this.spentAmount = '0.00',
    this.why = 'off',
    this.rewards = const RewardOffers(),
  });

  factory SpendOffer.fromJson(Map<String, dynamic> json) {
    final most = json['most'] is Map ? (json['most'] as Map).cast<String, dynamic>() : const <String, dynamic>{};
    final spent = json['spent'] is Map ? (json['spent'] as Map).cast<String, dynamic>() : null;
    return SpendOffer(
      spend: PointsSpend.fromJson(json),
      guest: json['guest'] == true,
      points: json['points'] is num ? (json['points'] as num).toInt() : null,
      mostPoints: _i(most['points']),
      mostAmount: _s(most['amount'], '0.00'),
      spentId: spent == null ? null : _s(spent['discount_id']),
      spentPoints: _i(spent?['points']),
      spentAmount: _s(spent?['amount'], '0.00'),
      why: _s(json['why'], 'off'),
      rewards: RewardOffers.fromJson(json['rewards']),
    );
  }

  final PointsSpend spend;

  /// The dishes that can be had for points on this check.
  final RewardOffers rewards;

  /// Points can be used on a check here at all, as money or for a dish: until then nothing on a check
  /// says they can.
  bool get any => spend.on || rewards.on;

  /// A phone number is on the check: there is a guest whose points could be spent.
  final bool guest;

  /// How many points that guest has now; null where there is no guest, or spending is off.
  final int? points;

  /// The most that can be spent on this check now, and what that takes off: after every other discount,
  /// and nothing of the alcoholic drinks unless they count.
  final int mostPoints;
  final String mostAmount;

  /// The discount that already spends points on this check: its id, how many, and what they take off.
  final String? spentId;
  final int spentPoints;
  final String spentAmount;

  /// Why nothing can be spent ("off", "closed", "no_guest", "no_points", "nothing", "spent"); empty where
  /// something can.
  final String why;

  bool get can => why.isEmpty && mostPoints > 0;

  /// What so many points take off this check, in cents: what they are worth, and never more than the most
  /// the check takes.
  int takes(int points) {
    final worth = pointsCents(points, spend.worth), most = _cents(mostAmount);
    return worth < most ? worth : most;
  }

  /// "\$5.00" for what so many points take off this check.
  String takesWords(int points) => _dollars(takes(points));

  /// Why nothing can be spent, in words; null where something can.
  String? get whyWords => switch (why) {
    '' => null,
    'off' => 'Points cannot be spent yet. The owner sets what they are worth under Location › Points.',
    'closed' => 'This check is closed. Reopen it to spend points.',
    'no_guest' => "No guest's number is on this check. Type it first, then spend their points.",
    'no_points' => 'This guest has no points.',
    'nothing' =>
      spend.alcohol
          ? 'Nothing on this check can be paid with points.'
          : 'Nothing on this check can be paid with points. Points take nothing off alcoholic drinks.',
    'spent' =>
      '${pointsWords(spentPoints)} are spent on this check already: ${dollars(spentAmount)} off. '
          'To spend another amount, take them off first: tap the Points row on the check.',
    _ => 'Points cannot be spent on this check now.',
  };
}

/// The days of the week as a slow time names them, Monday 0 to Sunday 6: on a button, and in a sentence.
const slowDayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const slowDayLong = ['Mondays', 'Tuesdays', 'Wednesdays', 'Thursdays', 'Fridays', 'Saturdays', 'Sundays'];

/// The days of a slow time in words: "Mondays", "Mondays and Tuesdays", "Mondays to Thursdays" for three or
/// more in a row, "every day" for all seven.
String slowDaysWords(List<int> days) {
  final sorted = {...days}.toList()..sort();
  if (sorted.isEmpty) return 'no day';
  if (sorted.length == 7) return 'every day';
  final names = [for (final day in sorted) slowDayLong[day]];
  if (sorted.length >= 3 && sorted.last - sorted.first == sorted.length - 1) return '${names.first} to ${names.last}';
  if (names.length == 1) return names.single;
  return '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
}

/// An hour of the rules in a line: "2 PM", "2:30 PM"; the end of the day is "midnight". As the hub's bill
/// says it ([paper]) it has AM and PM whatever this device is set to.
String clockWords(int minutes, {bool paper = false}) =>
    minutes >= 24 * 60 ? 'midnight' : hourShort(minutes, to24: paper ? false : null);

/// ", 2 PM to 5 PM" behind the days of a rule that has hours; nothing for one that holds all day.
String _hours(int? from, int? until, {bool paper = false}) =>
    from == null || until == null ? '' : ', ${clockWords(from, paper: paper)} to ${clockWords(until, paper: paper)}';

/// "14:00", as the hub is told an hour; the end of the day is "24:00".
String clockSent(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

/// The minutes after midnight of an hour as the hub says it ("14:00", "24:00"); null for what is none.
int? _clock(Object? value) {
  if (value is! String) return null;
  final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value);
  if (match == null) return null;
  final hour = int.parse(match.group(1)!), minute = int.parse(match.group(2)!);
  final minutes = hour * 60 + minute;
  return minute < 60 && minutes <= 24 * 60 ? minutes : null;
}

/// How a rate of so many times the points is called, as the hub's bill calls it: "double", "triple",
/// "1.5 times the".
String timesWords(String times) => switch (rateOf(times)) {
  2 => 'double',
  3 => 'triple',
  _ => '$times times the',
};

/// One slow time of the earning rules (docs/points.md, "Double points on slow days"): the days of the week
/// it holds on (Monday 0 to Sunday 6, of the day of service), its hours by the wall clock where it has any
/// ([from] and [until], minutes after midnight; both null is all day), and how many times the points a
/// dollar a check opened then earns ([times], in the hub's words: "2", "1.5"). It can carry a [name] the
/// owner typed, "Early bird", which the bill says with its days (docs/points.md, "A name for a slow time");
/// empty for none, as it is until one is typed.
class SlowTime {
  const SlowTime({required this.days, this.times = '2', this.from, this.until, this.name = ''});

  /// Null for what is no slow time: no day, or a rate that is not above 1.
  static SlowTime? of(Object? json) {
    if (json is! Map) return null;
    final days = <int>{
      if (json['days'] case final List all)
        for (final day in all)
          if (day is int && day >= 0 && day <= 6) day,
    }.toList()..sort();
    final times = _s(json['times']);
    if (days.isEmpty || rateOf(times) <= 1) return null;
    final from = _clock(json['from']), until = _clock(json['until']);
    final hours = from != null && until != null && from < until;
    return SlowTime(
      days: days,
      times: times,
      from: hours ? from : null,
      until: hours ? until : null,
      name: dateName(json['name']),
    );
  }

  final List<int> days;
  final String times;
  final int? from;
  final int? until;
  final String name;

  bool get allDay => from == null || until == null;

  /// "Mondays", "Mondays and Tuesdays, 2 PM to 5 PM".
  String get when => '${slowDaysWords(days)}${_hours(from, until)}';

  /// "double points on Mondays", "1.5 times the points every day, 2 PM to 5 PM".
  String get words => _words(when);

  String _words(String when) => '${timesWords(times)} points ${days.length == 7 ? '' : 'on '}$when';

  /// As the hub's bill names it where the bills name the slow days: "Double points on Mondays"; with its
  /// name first where it carries one, "Early bird: double points on Mondays to Thursdays, 4 PM to 6 PM" (the
  /// hub puts the days on the next line where that is too long for the paper).
  String get billWords {
    final words = _words('${slowDaysWords(days)}${_hours(from, until, paper: true)}');
    return name.isEmpty ? '${words[0].toUpperCase()}${words.substring(1)}' : '$name: $words';
  }

  /// This slow time with no name: what it earns by, which a name is no part of.
  SlowTime get bare => name.isEmpty ? this : SlowTime(days: days, times: times, from: from, until: until);

  /// One line that is the same for two slow times that are the same.
  String get said => '${days.join(',')}|$times|${allDay ? '' : '$from-$until'}${name.isEmpty ? '' : '|$name'}';

  /// As a save sends it: its name where it carries one, and no word of one otherwise.
  Map<String, dynamic> toJson() => {
    'days': days,
    'times': times,
    if (!allDay) ...{'from': clockSent(from!), 'until': clockSent(until!)},
    if (name.isNotEmpty) 'name': name,
  };
}

/// A day of the calendar as the hub's bill names it: "Thu, Dec 24". No year: a date that earns more is
/// within a year of the day it is set.
String dateWords(DateTime day) => weekdayDay(day);

/// "2026-12-24", as the hub is told a day.
String daySent(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

/// The name a date or a slow time carries as the hub keeps one: what was typed, its spaces put right. None
/// for what is no text.
String dateName(Object? value) => value is String ? value.trim().split(RegExp(r'\s+')).join(' ') : '';

/// One date that earns more (docs/points.md, "More points on one date"): a single day of the calendar, of
/// the day of service, that counts like a slow time on that day alone: its hours by the wall clock where it
/// has any ([from] and [until], minutes after midnight; both null is all day), and how many times the
/// points a dollar a check opened then earns ([times], in the hub's words: "2", "1.5"). It can carry a
/// [name] the owner typed, "Our birthday", which the bill says beside its day (docs/points.md, "A name for
/// a date"); empty for none, as it is until one is typed.
class SlowDate {
  const SlowDate({required this.date, this.times = '2', this.from, this.until, this.name = ''});

  /// Null for what is no date that earns more: no day of the calendar, or a rate that is not above 1.
  static SlowDate? of(Object? json) {
    if (json is! Map) return null;
    final day = switch (json['date']) {
      final String text when RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text) => DateTime.tryParse(text),
      _ => null,
    };
    final times = _s(json['times']);
    if (day == null || rateOf(times) <= 1) return null;
    final from = _clock(json['from']), until = _clock(json['until']);
    final hours = from != null && until != null && from < until;
    return SlowDate(
      date: day,
      times: times,
      from: hours ? from : null,
      until: hours ? until : null,
      name: dateName(json['name']),
    );
  }

  /// The day, at its midnight by the wall clock.
  final DateTime date;
  final String times;
  final int? from;
  final int? until;
  final String name;

  bool get allDay => from == null || until == null;

  /// "Thu, Dec 24", "Thu, Dec 24, 2 PM to 5 PM".
  String get when => '${dateWords(date)}${_hours(from, until)}';

  /// "double points on Thu, Dec 24", "1.5 times the points on Fri, Jan 1, 2 PM to 5 PM".
  String get words => '${timesWords(times)} points on $when';

  /// As the hub's bill names it where the bills name the slow days: "Double points on Thu, Dec 24"; with
  /// its name beside the day where it carries one, "Double points on Snow day, Thu, Dec 24" (the hub puts
  /// the day on the next line where that is too long for the paper).
  String get billWords {
    final rate = timesWords(times), when = '${dateWords(date)}${_hours(from, until, paper: true)}';
    return '${rate[0].toUpperCase()}${rate.substring(1)} points on ${name.isEmpty ? '' : '$name, '}$when';
  }

  /// The order the hub keeps them in and a bill names them in: the soonest first, then by their hours.
  static int soonest(SlowDate a, SlowDate b) {
    final days = a.date.compareTo(b.date);
    if (days != 0) return days;
    final starts = (a.from ?? 0).compareTo(b.from ?? 0);
    if (starts != 0) return starts;
    final ends = (a.until ?? 0).compareTo(b.until ?? 0);
    return ends != 0 ? ends : rateOf(a.times).compareTo(rateOf(b.times));
  }

  /// This date with no name: what it earns by, which a name is no part of.
  SlowDate get bare => name.isEmpty ? this : SlowDate(date: date, times: times, from: from, until: until);

  /// One line that is the same for two dates that are the same.
  String get said => '${daySent(date)}|$times|${allDay ? '' : '$from-$until'}${name.isEmpty ? '' : '|$name'}';

  /// As a save sends it: its name where it carries one, and no word of one otherwise.
  Map<String, dynamic> toJson() => {
    'date': daySent(date),
    'times': times,
    if (!allDay) ...{'from': clockSent(from!), 'until': clockSent(until!)},
    if (name.isNotEmpty) 'name': name,
  };
}

/// One date that comes back every year (docs/points.md, "A date that comes back every year"): a [month]
/// and a [day] of it, the day the restaurant opened or Christmas Eve, that count like a date that earns
/// more on that day of every year. Its hours, its rate and its name are a date's ([from], [until], [times],
/// [name]).
class YearlyDate {
  const YearlyDate({required this.month, required this.day, this.times = '2', this.from, this.until, this.name = ''});

  /// Null for what is no such date: no month and day of the calendar, or a rate that is not above 1.
  static YearlyDate? of(Object? json) {
    if (json is! Map) return null;
    final month = json['month'], day = json['day'];
    final times = _s(json['times']);
    if (month is! int || day is! int || month < 1 || month > 12 || rateOf(times) <= 1) return null;
    // a leap year's February: the 29th can be picked
    if (day < 1 || day > DateTime(2024, month + 1, 0).day) return null;
    final from = _clock(json['from']), until = _clock(json['until']);
    final hours = from != null && until != null && from < until;
    return YearlyDate(
      month: month,
      day: day,
      times: times,
      from: hours ? from : null,
      until: hours ? until : null,
      name: dateName(json['name']),
    );
  }

  /// A single date made one of every year: its month and its day, with its rate, its hours and its name.
  factory YearlyDate.from(SlowDate one) => YearlyDate(
    month: one.date.month,
    day: one.date.day,
    times: one.times,
    from: one.from,
    until: one.until,
    name: one.name,
  );

  final int month;
  final int day;
  final String times;
  final int? from;
  final int? until;
  final String name;

  bool get allDay => from == null || until == null;

  /// The day of [year] it falls on, as the hub counts it: February 29 is the 28th in a year that has none.
  DateTime fallsIn(int year) {
    final last = DateTime(year, month + 1, 0).day;
    return DateTime(year, month, day > last ? last : day);
  }

  /// The day it next falls on, [today] or after.
  DateTime next(DateTime today) {
    final from = DateTime(today.year, today.month, today.day);
    final here = fallsIn(from.year);
    return here.isBefore(from) ? fallsIn(from.year + 1) : here;
  }

  /// This date as the single day it next falls on, [today] or after: how a bill names it.
  SlowDate dated(DateTime today) => SlowDate(date: next(today), times: times, from: from, until: until, name: name);

  /// "Dec 24".
  String get dayWords => monthDay(DateTime(2024, month, day)); // (a year that has a February 29)

  /// "every Dec 24", "every Dec 24, 2 PM to 5 PM".
  String get when => 'every $dayWords${_hours(from, until)}';

  /// "double points every Dec 24", "1.5 times the points every Mar 17, 2 PM to 5 PM".
  String get words => '${timesWords(times)} points $when';

  /// The order the hub keeps them in: by the calendar, January first, then by their hours.
  static int byCalendar(YearlyDate a, YearlyDate b) {
    final days = (a.month * 100 + a.day).compareTo(b.month * 100 + b.day);
    if (days != 0) return days;
    final starts = (a.from ?? 0).compareTo(b.from ?? 0);
    if (starts != 0) return starts;
    final ends = (a.until ?? 0).compareTo(b.until ?? 0);
    return ends != 0 ? ends : rateOf(a.times).compareTo(rateOf(b.times));
  }

  /// This date with no name: what it earns by, which a name is no part of.
  YearlyDate get bare =>
      name.isEmpty ? this : YearlyDate(month: month, day: day, times: times, from: from, until: until);

  /// One line that is the same for two dates that are the same.
  String get said => '$month-$day|$times|${allDay ? '' : '$from-$until'}${name.isEmpty ? '' : '|$name'}';

  /// As a save sends it: its name where it carries one, and no word of one otherwise.
  Map<String, dynamic> toJson() => {
    'month': month,
    'day': day,
    'times': times,
    if (!allDay) ...{'from': clockSent(from!), 'until': clockSent(until!)},
    if (name.isNotEmpty) 'name': name,
  };
}

/// What earns, as a rule set says it: the kinds of order, and whether alcoholic drinks do.
class PointsEarning {
  const PointsEarning({
    this.perDollar = '0',
    this.dineIn = true,
    this.takeout = true,
    this.delivery = true,
    this.catering = true,
    this.alcohol = false,
    this.firstVisit = 0,
    this.slow = const [],
    this.back = 0,
    this.backDays = 60,
    this.dates = const [],
    this.yearly = const [],
  });

  factory PointsEarning.fromJson(Map<String, dynamic> json) => PointsEarning(
    perDollar: _s(json['per_dollar'], '0'),
    dineIn: json['dine_in'] != false,
    takeout: json['takeout'] != false,
    delivery: json['delivery'] != false,
    catering: json['catering'] != false,
    alcohol: json['alcohol'] == true,
    firstVisit: _i(json['first_visit']),
    slow: [
      if (json['slow'] case final List rows)
        for (final row in rows) ?SlowTime.of(row),
    ],
    back: _i(json['back']),
    backDays: _i(json['back_days'], 60),
    dates: [
      if (json['dates'] case final List rows)
        for (final row in rows) ?SlowDate.of(row),
    ],
    yearly: [
      if (json['yearly'] case final List rows)
        for (final row in rows) ?YearlyDate.of(row),
    ],
  );

  /// How many points a dollar earns, in the hub's own words ("1.5"); "0" is off.
  final String perDollar;

  /// Tables (a bar tab counts with them), to-go orders, deliveries and catering orders: each earns or not.
  final bool dineIn;
  final bool takeout;
  final bool delivery;
  final bool catering;

  /// Whether alcoholic drinks earn. Off unless the owner turned it on.
  final bool alcohol;

  /// The points a number that is new earns beside what its first check earns, once (docs/points.md,
  /// "Points for a first visit"). 0, as it is until the owner sets one, is none.
  final int firstVisit;

  bool get earns => rateOf(perDollar) > 0;

  /// "50 points for a first visit"; null where no bonus is set, or nobody earns so none is given.
  String? get firstVisitWords => earns && firstVisit > 0 ? '${pointsWords(firstVisit)} for a first visit' : null;

  /// The points a guest earns for coming back, beside what the check earns, after [backDays] days on no
  /// check (docs/points.md, "Points for coming back"). 0, as it is until the owner sets one, is none.
  final int back;

  /// How many days on no check make a guest one who comes back: 60 until the owner says another.
  final int backDays;

  /// "50 points for coming back after 60 days"; null where no bonus is set, or nobody earns so none is
  /// given.
  String? get backWords =>
      earns && back > 0 ? '${pointsWords(back)} for coming back after ${daysAwayWords(backDays)}' : null;

  /// The slow times: the days and hours a check earns so many times the points a dollar (docs/points.md,
  /// "Double points on slow days"). None, as it is until the owner adds one, and every day earns alike.
  final List<SlowTime> slow;

  /// The dates that earn more: single days of the calendar that count like a slow time on that day alone
  /// (docs/points.md, "More points on one date"). None, as it is until the owner adds one. The rules of
  /// today hold today's and the ones to come; an earlier set of rules holds the ones it had.
  final List<SlowDate> dates;

  /// The dates that come back every year: a month and a day that count like a date that earns more, in
  /// every year (docs/points.md, "A date that comes back every year"). None, as it is until the owner
  /// ticks one. They are never past.
  final List<YearlyDate> yearly;

  /// Whether any day earns at another rate: a slow time or a date is set.
  bool get multiplies => slow.isNotEmpty || dates.isNotEmpty || yearly.isNotEmpty;

  /// The dates of every year that a bill of [today] names, each as the day it next falls on: the ones that
  /// fall after today within [days] days, as the hub counts them.
  List<SlowDate> yearlyNamed(DateTime today, int days) {
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    final last = DateTime(today.year, today.month, today.day + days);
    return [
      for (final one in yearly)
        if (!one.next(tomorrow).isAfter(last)) one.dated(tomorrow),
    ];
  }

  /// "double points on Mondays" for the one slow time, "more points at 3 slow times" for several; "double
  /// points on Thu, Dec 24" for the one date, "double points every Dec 24" for the one that comes back
  /// every year, "more points on 3 dates" for several of either, and "more points at 2 slow times and on 1
  /// date" for both; null where there is none, or nobody earns so nothing is multiplied.
  String? get slowWords {
    if (!earns || !multiplies) return null;
    final days = dates.length + yearly.length;
    if (slow.length + days == 1) {
      return slow.isNotEmpty
          ? slow.single.words
          : dates.isNotEmpty
          ? dates.single.words
          : yearly.single.words;
    }
    return [
      'more points',
      if (slow.isNotEmpty) 'at ${slow.length} slow ${slow.length == 1 ? 'time' : 'times'}',
      if (slow.isNotEmpty && days > 0) 'and',
      if (days > 0) 'on $days ${days == 1 ? 'date' : 'dates'}',
    ].join(' ');
  }

  /// What does not earn, for one line: "no points on to-go orders, catering or alcoholic drinks". Empty
  /// when everything earns.
  String get exceptWords {
    final not = [
      if (!dineIn) 'tables',
      if (!takeout) 'to-go orders',
      if (!delivery) 'deliveries',
      if (!catering) 'catering',
      if (!alcohol) 'alcoholic drinks',
    ];
    if (not.isEmpty) return '';
    final last = not.removeLast();
    return 'no points on ${not.isEmpty ? last : '${not.join(', ')} or $last'}';
  }
}

/// A rule set that was in force before the one of today, with its days.
class PointsEarlier {
  const PointsEarlier({required this.earning, required this.from, required this.until, this.by = ''});

  /// Null for a row with no days in it.
  static PointsEarlier? of(Object? json) {
    if (json is! Map) return null;
    final row = json.cast<String, dynamic>();
    final from = _day(row['from']), until = _day(row['until']);
    if (from == null || until == null) return null;
    return PointsEarlier(earning: PointsEarning.fromJson(row), from: from, until: until, by: _s(row['by']));
  }

  final PointsEarning earning;
  final DateTime from;
  final DateTime until;
  final String by;
}

/// The rules of the points as the hub has them today (`GET /settings/points`, and the `points` of the
/// guest list). The guest list is told the first part only: whether anybody earns, what earns, and how
/// long points last.
class PointsRules {
  const PointsRules({
    this.on = false,
    this.ever = false,
    this.earning = const PointsEarning(),
    this.days = 365,
    this.from,
    this.by = '',
    this.since,
    this.earlier = const [],
    this.perDollarMost = '100',
    this.daysLeast = 30,
    this.daysMost = 365,
    this.spend = const PointsSpend(),
    this.spends = false,
    this.spendBy = '',
    this.spendSince,
    this.worthMost = '100',
    this.onBill = false,
    this.bills = false,
    this.askNumber = false,
    this.asks = false,
    this.rewards = const [],
    this.trades = false,
    this.rewardsMost = 30,
    this.rewardPointsMost = 100000,
    this.rewardsOnBill = false,
    this.namesDishes = false,
    this.welcomes = false,
    this.firstVisitMost = 10000,
    this.slows = false,
    this.slowMost = 4,
    this.slowOnBill = false,
    this.namesSlow = false,
    this.returns = false,
    this.backMost = 10000,
    this.backDaysLeast = 7,
    this.backDaysMost = 365,
    this.dated = false,
    this.datesMost = 12,
    this.datesAhead = 365,
    this.yearly = false,
    this.yearlyMost = 12,
    this.yearlyBillDays = 30,
    this.named = false,
    this.dateNameMost = 30,
    this.slowNamed = false,
    this.slowNameMost = 30,
    this.today,
    this.byHand,
  });

  factory PointsRules.fromJson(Map<String, dynamic> json) => PointsRules(
    on: json['on'] == true,
    ever: json['ever'] == true,
    earning: PointsEarning.fromJson(json),
    days: _i(json['days'], 365),
    from: _day(json['from']),
    by: _s(json['by']),
    since: _day(json['since']),
    earlier: [
      if (json['earlier'] case final List rows)
        for (final row in rows) ?PointsEarlier.of(row),
    ],
    perDollarMost: _s(json['per_dollar_most'], '100'),
    daysLeast: _i(json['days_least'], 30),
    daysMost: _i(json['days_most'], 365),
    spend: PointsSpend.fromJson(json['spend']),
    spends: json['spend'] is Map,
    spendBy: _s(json['spend_by']),
    spendSince: _day(json['spend_since']),
    worthMost: _s(json['worth_most'], '100'),
    onBill: json['on_bill'] == true,
    bills: json['on_bill'] is bool,
    askNumber: json['ask_number'] == true,
    asks: json['ask_number'] is bool,
    rewards: [
      if (json['rewards'] case final List rows)
        for (final row in rows) ?PointsReward.of(row),
    ],
    trades: json['rewards'] is List,
    rewardsMost: _i(json['rewards_most'], 30),
    rewardPointsMost: _i(json['reward_points_most'], 100000),
    rewardsOnBill: json['rewards_on_bill'] == true,
    namesDishes: json['rewards_on_bill'] is bool,
    welcomes: json['first_visit'] is int,
    firstVisitMost: _i(json['first_visit_most'], 10000),
    slows: json['slow'] is List,
    slowMost: _i(json['slow_most'], 4),
    slowOnBill: json['slow_on_bill'] == true,
    namesSlow: json['slow_on_bill'] is bool,
    returns: json['back'] is int,
    backMost: _i(json['back_most'], 10000),
    backDaysLeast: _i(json['back_days_least'], 7),
    backDaysMost: _i(json['back_days_most'], 365),
    dated: json['dates'] is List,
    datesMost: _i(json['dates_most'], 12),
    datesAhead: _i(json['dates_ahead'], 365),
    yearly: json['yearly'] is List,
    yearlyMost: _i(json['yearly_most'], 12),
    yearlyBillDays: _i(json['yearly_bill_days'], 30),
    named: json['date_name_most'] is int,
    dateNameMost: _i(json['date_name_most'], 30),
    slowNamed: json['slow_name_most'] is int,
    slowNameMost: _i(json['slow_name_most'], 30),
    today: _day(json['today']),
    byHand: HandRules.of(json['by_hand']),
  );

  /// Somebody earns today: a rate is set.
  final bool on;

  /// There can be points at all: a rate was set at some time, whether or not one is now. Where it is
  /// false no screen says anything about points.
  final bool ever;

  /// What earns today.
  final PointsEarning earning;

  /// How many days a check's points count for.
  final int days;

  /// Since when today's rules count and who set them; null and empty where none was ever set.
  final DateTime? from;
  final String by;

  /// The first day anything earned.
  final DateTime? since;

  /// The rule sets before today's, the newest first.
  final List<PointsEarlier> earlier;

  /// What a save is held to.
  final String perDollarMost;
  final int daysLeast;
  final int daysMost;

  /// What points are worth when spent, and how. Off until the owner sets a worth.
  final PointsSpend spend;

  /// The hub knows of spending at all (one older than it says nothing, and is not asked to save it).
  final bool spends;

  /// Who last set what points are worth, and when; empty and null where nobody did.
  final String spendBy;
  final DateTime? spendSince;

  /// The most 100 points can be worth, in dollars.
  final String worthMost;

  /// The guest's bill says their points: how many the guest who pays has, what they are worth where points
  /// can be spent, and what the check earns. Off until the owner turns it on.
  final bool onBill;

  /// The hub can say points on the bill at all (one older than that says nothing, and is not asked to).
  final bool bills;

  /// The bill of a check with no guest on it, no number typed and nobody seated who left one, says what the
  /// check would earn somebody who gave a number, and asks for it. Off until the owner turns it on.
  final bool askNumber;

  /// The hub can ask for a number on the bill at all (one older than that says nothing, and is not asked to).
  final bool asks;

  /// The dishes a guest can trade points for, in the owner's order. None until the owner lists one.
  final List<PointsReward> rewards;

  /// The hub knows of dishes for points at all (one older than that says nothing, and is not asked to).
  final bool trades;

  /// What a list of them is held to: how many dishes, and the most points one costs.
  final int rewardsMost;
  final int rewardPointsMost;

  /// The guest's bill names the dishes of the list their points already get, or says how many more the
  /// nearest one takes. Off until the owner turns it on, and nothing is named until a dish is listed.
  final bool rewardsOnBill;

  /// The hub can name dishes on the bill at all (one older than that says nothing, and is not asked to).
  final bool namesDishes;

  /// The hub knows of a bonus for a first visit at all (one older than that says nothing, and is not asked
  /// to save one). The bonus itself is part of what earns: `earning.firstVisit`.
  final bool welcomes;

  /// The most points a first visit can earn.
  final int firstVisitMost;

  /// The hub knows of slow times at all (one older than that says nothing, and is not asked to save any).
  /// The slow times themselves are part of what earns: `earning.slow`.
  final bool slows;

  /// How many slow times a set of rules holds at the most.
  final int slowMost;

  /// A bill that says what its check earns also names the slow times ("Double points on Mondays"), so a
  /// guest hears of them on any day. Off until the owner turns it on; nothing is named until one is set.
  final bool slowOnBill;

  /// The hub can name the slow times on the bill at all (one older than that says nothing, and is not
  /// asked to).
  final bool namesSlow;

  /// The hub knows of a bonus for coming back at all (one older than that says nothing, and is not asked
  /// to save one). The bonus and its days are part of what earns: `earning.back`, `earning.backDays`.
  final bool returns;

  /// The most points coming back can earn, and the fewest and the most days away it can ask for.
  final int backMost;
  final int backDaysLeast;
  final int backDaysMost;

  /// The hub knows of dates that earn more at all (one older than that says nothing, and is not asked to
  /// save any). The dates themselves are part of what earns: `earning.dates`.
  final bool dated;

  /// How many dates a set of rules holds at the most, and how many days after today one can be.
  final int datesMost;
  final int datesAhead;

  /// The hub knows of dates that come back every year at all (one older than that says nothing, and is not
  /// asked to save any). The dates themselves are part of what earns: `earning.yearly`.
  final bool yearly;

  /// How many of them a set of rules holds at the most, and how many days before one falls a bill starts
  /// to name it.
  final int yearlyMost;
  final int yearlyBillDays;

  /// The hub keeps a name with a date (one older than that says nothing of names, shows no box for one and
  /// is told none), and how many characters one is at the most. The names themselves are with the dates:
  /// `earning.dates` and `earning.yearly`.
  final bool named;
  final int dateNameMost;

  /// The hub keeps a name with a slow time of the week too (one older than that shows no box for one and is
  /// told none), and how many characters one is at the most. The names themselves are with the slow times:
  /// [SlowTime.name].
  final bool slowNamed;
  final int slowNameMost;

  /// The hub's day of service as it answered: what a date that earns more is counted from. Null from a hub
  /// that did not say.
  final DateTime? today;

  /// "1 dish for points", "3 dishes for points"; null where none is listed.
  String? get rewardsWords =>
      rewards.isEmpty ? null : '${rewards.length} ${rewards.length == 1 ? 'dish' : 'dishes'} for points';

  /// What one change by hand to a guest's points is held to; null from a hub that takes none.
  final HandRules? byHand;

  /// What the bills say of points, as one part of [summary]: "on the bill with free dishes and slow days"; null where
  /// they say nothing. [slow]: whether they name the slow days.
  String? _billWords({bool slow = false}) {
    final named = [
      // only where a dish is listed: with none there is nothing for a bill to name
      if (rewardsOnBill && rewards.isNotEmpty) 'free dishes',
      if (slow) 'slow days',
    ].join(' and ');
    if (onBill) return named.isEmpty ? 'on the bill' : 'on the bill with $named';
    return named.isEmpty ? null : '$named on the bill';
  }

  /// One line on the rules for the Location screen and the head of the guest list.
  String get summary {
    final spending = !spends
        ? null
        : spend.on
        ? worthWords(spend.worth)
        : 'points cannot be spent yet';
    if (!on) {
      return [
        ever
            ? 'Off: nobody earns now. Points earned before still count for ${lastWords(days)} from their day'
            : 'Off: nobody earns points until you set how many a dollar earns',
        if (ever && spend.on) ?spending,
        if (ever) ?rewardsWords,
        if (ever) ?_billWords(),
      ].join(' · ');
    }
    final except = earning.exceptWords;
    return [
      'The guest who pays earns ${rateWords(earning.perDollar)}',
      if (except.isNotEmpty) except,
      ?earning.firstVisitWords,
      ?earning.backWords,
      ?earning.slowWords,
      'points last ${lastWords(days)}',
      ?spending,
      ?rewardsWords,
      // (slow days only where a slow time or a date is set, and a bill says what its check earns: else nothing names one)
      ?_billWords(slow: slowOnBill && earning.multiplies && (onBill || askNumber)),
      // only where somebody earns: a check that would earn nothing is asked for nothing
      if (askNumber) 'bills ask for a number',
    ].join(' · ');
  }
}

/// What a manager saves (`PUT /settings/points`): the rate, what earns, and how long points last; and,
/// for a hub that knows of spending, what points are worth when spent ([worth]; null leaves all three as
/// they are), whether they take money off alcoholic drinks, and whether spending asks for a manager's PIN.
/// For a hub that can say points on the bill, whether it does ([onBill]; null leaves it as it is), and
/// for one that can ask for a number there, whether it does ([askNumber]; null leaves it as it is). For
/// one that knows of dishes for points, the whole list of them where it changed ([rewards]; null leaves
/// it as it is). For one that can name those dishes on the bill, whether it does ([rewardsOnBill]; null
/// leaves it as it is). For one that knows of a bonus for a first visit, how many points it is
/// ([firstVisit], 0 for none; null leaves it as it is). For one that knows of slow times, the whole list of
/// them ([slow], empty for none; null leaves it as it is). For one that can name them on the bill, whether
/// it does ([slowOnBill]; null leaves it as it is). For one that knows of a bonus for coming back, how
/// many points it is ([back], 0 for none) and after how many days away ([backDays]); null leaves each as
/// it is. For one that knows of dates that earn more, the whole list of them ([dates], empty for none; null
/// leaves it as it is). For one that knows of dates that come back every year, the whole list of those
/// ([yearly], empty for none; null leaves it as it is). For one that keeps a name with a date, that these
/// dates say their names ([names] true: a date sent with no name has none; null, as from a screen older
/// than names, lets every date keep the name its day has). For one that keeps a name with a slow time, that
/// these slow times say theirs ([slowNames] true: one sent with no name has none; null lets each keep the
/// name it has).
class PointsChange {
  const PointsChange({
    required this.perDollar,
    required this.dineIn,
    required this.takeout,
    required this.delivery,
    required this.catering,
    required this.alcohol,
    required this.days,
    this.worth,
    this.spendAlcohol = false,
    this.spendPin = true,
    this.onBill,
    this.askNumber,
    this.rewards,
    this.rewardsOnBill,
    this.firstVisit,
    this.slow,
    this.slowOnBill,
    this.back,
    this.backDays,
    this.dates,
    this.yearly,
    this.names,
    this.slowNames,
  });

  final String perDollar;
  final bool dineIn;
  final bool takeout;
  final bool delivery;
  final bool catering;
  final bool alcohol;
  final int days;
  final String? worth;
  final bool spendAlcohol;
  final bool spendPin;
  final bool? onBill;
  final bool? askNumber;
  final List<PointsReward>? rewards;
  final bool? rewardsOnBill;
  final int? firstVisit;
  final List<SlowTime>? slow;
  final bool? slowOnBill;
  final int? back;
  final int? backDays;
  final List<SlowDate>? dates;
  final List<YearlyDate>? yearly;
  final bool? names;
  final bool? slowNames;

  Map<String, dynamic> toJson() => {
    'per_dollar': perDollar,
    'dine_in': dineIn,
    'takeout': takeout,
    'delivery': delivery,
    'catering': catering,
    'alcohol': alcohol,
    'days': days,
    if (worth != null) ...{'worth': worth, 'spend_alcohol': spendAlcohol, 'spend_pin': spendPin},
    'on_bill': ?onBill,
    'ask_number': ?askNumber,
    if (rewards != null) 'rewards': [for (final reward in rewards!) reward.toJson()],
    'rewards_on_bill': ?rewardsOnBill,
    'first_visit': ?firstVisit,
    if (slow != null) 'slow': [for (final one in slow!) one.toJson()],
    'slow_on_bill': ?slowOnBill,
    'back': ?back,
    'back_days': ?backDays,
    if (dates != null) 'dates': [for (final one in dates!) one.toJson()],
    if (yearly != null) 'yearly': [for (final one in yearly!) one.toJson()],
    'names': ?names,
    'slow_names': ?slowNames,
  };
}

/// "60 days", "1 day": how long a guest was away, as a line says it.
String daysAwayWords(int days) => '$days ${days == 1 ? 'day' : 'days'}';

/// How many dates that earn more a bill names at the most, as the hub does: the soonest ones.
const billDates = 3;

/// What stands under the switch that names the slow days on the bill (Location › Points › On the bill):
/// what a bill will say, by the slow times as they stand in the dialog ([slow]), the dates after today as
/// they stand there ([dates], the soonest first; a hub that knows of none is not [dated]), and whether any
/// bill says what its check earns ([earnsSaid]: points on the bill, or asking for a number there). A date
/// that comes back every year is one of [dates] as the day it next falls on, once that day is near; the
/// ones still too far off for any bill are [yearlyFar] of them, named from [yearlyBillDays] days before.
String slowOnBillWords({
  required bool on,
  required List<SlowTime> slow,
  required bool earnsSaid,
  List<SlowDate> dates = const [],
  bool dated = false,
  int yearlyFar = 0,
  int yearlyBillDays = 30,
}) {
  if (!on) return 'Off: no bill names the days that earn more';
  if (slow.isEmpty && dates.isEmpty) {
    if (yearlyFar > 0) {
      return 'No bill names a date yet: one that comes back every year is named in the $yearlyBillDays days '
          'before it';
    }
    return dated
        ? 'No slow time or later date is set above: the bill names none until one is'
        : 'No slow time is set above: the bill names none until one is';
  }
  if (!earnsSaid) {
    return 'No bill says what a check earns yet: turn on Points on the bill, or Ask for a number on the bill';
  }
  final cut = dates.length > billDates; // more dates than a bill names
  final named = cut ? billDates : dates.length;
  final first = slow.isNotEmpty ? slow.first.billWords : dates.first.billWords;
  // what else is named: the slow times after the first, then the dates
  final times = slow.isEmpty ? 0 : slow.length - 1;
  final days = slow.isEmpty ? named - 1 : named;
  final others = [
    if (times > 0) times == 1 ? 'the other slow time' : 'the $times other slow times',
    if (days > 0)
      slow.isEmpty
          ? '${days == 1 ? 'the date after it' : 'the $days dates after it'}${cut ? ', $billDates at the most' : ''}'
          : cut
          ? 'the $billDates soonest dates'
          : (days == 1 ? 'the date to come' : 'the $days dates to come'),
  ];
  return [
    'Under what a check earns, the bill says "$first"',
    if (others.isNotEmpty) ', and ${others.join(' and ')}',
    '. Not on a bill of alcoholic drinks alone or of a catering order',
  ].join();
}

/// A rate as somebody typed it, in the hub's own words: "1.50" is "1.5", "2." is "2", ".5" is "0.5". Null
/// for what is no rate: not a number, below 0, above [most], or with more than two decimals.
String? rateTyped(String typed, {String most = '100'}) {
  final text = typed.trim();
  if (!RegExp(r'^(\d+\.?\d{0,2}|\.\d{1,2})$').hasMatch(text)) return null;
  final value = double.tryParse(text.startsWith('.') ? '0$text' : text);
  if (value == null || value < 0 || value > rateOf(most)) return null;
  var words = value.toStringAsFixed(2);
  if (words.contains('.')) words = words.replaceFirst(RegExp(r'\.?0+$'), '');
  return words.isEmpty ? '0' : words;
}

/// Of a guest's points, the ones that stop counting first: how many, and the last day they count.
class PointsNext {
  const PointsNext({required this.points, required this.until});

  /// Null where nothing is said, or nothing runs out.
  static PointsNext? of(Object? json) {
    if (json is! Map) return null;
    final points = _i(json['points']), until = _day(json['until']);
    return points > 0 && until != null ? PointsNext(points: points, until: until) : null;
  }

  final int points;
  final DateTime until;
}

/// What one change by hand to a guest's points is held to, as the hub says it (`by_hand` of the rules).
class HandRules {
  const HandRules({this.most = 10000, this.reasonMax = 120});

  static HandRules? of(Object? json) =>
      json is Map ? HandRules(most: _i(json['most'], 10000), reasonMax: _i(json['reason_max'], 120)) : null;

  /// The most points one change gives or takes.
  final int most;

  /// The most letters of its reason.
  final int reasonMax;
}

/// Points as a change says them: "+50", "−20" (a true minus, so it reads as one beside the plus).
String signedPoints(int points) => '${points < 0 ? '\u2212' : '+'}${manyWords(points.abs())}';

/// One change a manager made by hand to a guest's points, as the hub keeps it: how many (less than nothing
/// taken), why, who made it and when. Never changed and never taken out.
class HandChange {
  const HandChange({
    required this.id,
    required this.phone,
    required this.points,
    this.reason = '',
    this.by = '',
    this.atMs = 0,
    this.until,
    this.gone = false,
  });

  factory HandChange.fromJson(Map<String, dynamic> json) => HandChange(
    id: _s(json['id']),
    phone: _s(json['phone']),
    points: _i(json['points']),
    reason: _s(json['reason']),
    by: _s(json['by']),
    atMs: _i(json['at_ms']),
    until: _day(json['until']),
    gone: json['gone'] == true,
  );

  final String id;

  /// Whose points: the digits of their number.
  final String phone;
  final int points;
  final String reason;

  /// The manager whose PIN made it.
  final String by;
  final int atMs;

  /// For points given, the last day they count (as a check's of that day); null for points taken, and
  /// from the list of every change, which does not say it.
  final DateTime? until;

  /// Points given whose last day is past: the change is still said, and counts no more.
  final bool gone;

  bool get given => points > 0;

  /// "Gave 50 points", "Took 1 point".
  String get words => '${given ? 'Gave' : 'Took'} ${pointsWords(points.abs())}';
}

/// What the managers gave and took by hand in the year the guest list reads (`points_by_hand` of the
/// list): how many changes, and the points of each kind.
class HandTotals {
  const HandTotals({this.changes = 0, this.given = 0, this.taken = 0});

  static HandTotals? of(Object? json) =>
      json is Map ? HandTotals(changes: _i(json['changes']), given: _i(json['given']), taken: _i(json['taken'])) : null;

  final int changes;
  final int given;
  final int taken;

  /// "3 changes · 60 given · 20 taken", saying only what there was.
  String get words => [
    '${manyWords(changes)} ${changes == 1 ? 'change' : 'changes'}',
    if (given > 0) '${manyWords(given)} given',
    if (taken > 0) '${manyWords(taken)} taken',
  ].join(' · ');
}

/// Every change by hand of the year (`GET /reports/guests/points`), the newest first.
class HandChanges {
  const HandChanges({this.changes = const [], this.given = 0, this.taken = 0, this.more = false});

  factory HandChanges.fromJson(Map<String, dynamic> json) => HandChanges(
    changes: [
      for (final row in json['changes'] as List)
        if (row is Map) HandChange.fromJson(row.cast<String, dynamic>()),
    ],
    given: _i(json['given']),
    taken: _i(json['taken']),
    more: json['more'] == true,
  );

  final List<HandChange> changes;
  final int given;
  final int taken;

  /// The hub cut the list at its newest: there are older changes it did not send.
  final bool more;
}
