/// Points (docs/points.md): where the owner set a rate, the guest who pays a check earns points on it, so
/// many a dollar of what it came to before tax, charges and tips, less comps and discounts. The hub does
/// every sum and reads a guest's points off their checks; this is its rules read into names
/// ([PointsRules]), what a manager sends to change them ([PointsChange]), and the words the screens say a
/// count and a reason in. Nobody earns until somebody sets a rate.
///
/// Spending: where the owner set what points are worth ([PointsSpend]), the points of the guest whose
/// number is on a check take money off it, as a discount the hub reckons. [SpendOffer] is what the hub
/// says can be spent on a check; nobody spends until the owner sets a worth.
library;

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
int _cents(String dollars) => ((double.tryParse(dollars) ?? 0) * 100).round();

/// Cents as people read them: "\$5.00".
String _dollars(int cents) => '\$${(cents / 100).toStringAsFixed(2)}';

/// What so many points take off where 100 of them are worth [worth] dollars, in cents: rounded down, as
/// the hub does it.
int pointsCents(int points, String worth) => points <= 0 ? 0 : points * _cents(worth) ~/ 100;

/// "\$5.00" for what so many points take off.
String pointsMoney(int points, String worth) => _dollars(pointsCents(points, worth));

/// "100 points take \$5.00 off".
String worthWords(String worth) => '100 points take ${_dollars(_cents(worth))} off';

/// What a guest gets back of what they spend, in percent, where a dollar earns [perDollar] points and 100
/// points are worth [worth] dollars: "5", "2.5".
String backPercent(String perDollar, String worth) {
  final back = rateOf(perDollar) * rateOf(worth);
  return back == back.roundToDouble()
      ? back.toStringAsFixed(0)
      : back.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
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

/// What the hub says can be spent on a check (`GET /orders/{id}/points`): the rules, the points of the
/// guest whose number is on the check, the most that fits the check now, what is spent on it already, and
/// why nothing can be where nothing can.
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
    );
  }

  final PointsSpend spend;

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
      '${pointsWords(spentPoints)} are spent on this check already: \$$spentAmount off. '
          'To spend another amount, take them off first: tap the Points row on the check.',
    _ => 'Points cannot be spent on this check now.',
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
  });

  factory PointsEarning.fromJson(Map<String, dynamic> json) => PointsEarning(
    perDollar: _s(json['per_dollar'], '0'),
    dineIn: json['dine_in'] != false,
    takeout: json['takeout'] != false,
    delivery: json['delivery'] != false,
    catering: json['catering'] != false,
    alcohol: json['alcohol'] == true,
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

  bool get earns => rateOf(perDollar) > 0;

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
        if (ever && onBill) 'on the bill',
      ].join(' · ');
    }
    final except = earning.exceptWords;
    return [
      'The guest who pays earns ${rateWords(earning.perDollar)}',
      if (except.isNotEmpty) except,
      'points last ${lastWords(days)}',
      ?spending,
      if (onBill) 'on the bill',
    ].join(' · ');
  }
}

/// What a manager saves (`PUT /settings/points`): the rate, what earns, and how long points last; and,
/// for a hub that knows of spending, what points are worth when spent ([worth]; null leaves all three as
/// they are), whether they take money off alcoholic drinks, and whether spending asks for a manager's PIN.
/// For a hub that can say points on the bill, whether it does ([onBill]; null leaves it as it is).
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
  };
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
