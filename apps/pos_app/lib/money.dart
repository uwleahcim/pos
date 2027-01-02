/// Money and rates as a screen reads them: exactly, and one way everywhere.
///
/// The hub keeps every amount as a decimal number and rounds to the cent by the rule its location picked
/// ([CentRule], docs/rounding.md), which starts as a half going up and away from nothing (`pos.money`).
/// A screen that reads "1.15" into a `double` holds 1.149999999999999911 and comes a cent short every so
/// often; one that reads a rate into hundredths holds 6.87 for 6.875%. So nothing here goes through a
/// `double`: an amount is whole cents (an `int`), and whatever is written with more places (a tax rate, what
/// a word on a choice charges, what points are worth) is a [Dec] until the one place where it is rounded,
/// which is the place the hub rounds it. The examples both sides are held to are in
/// backend/tests/contract/golden.json (test/golden_contract_test.dart reads them here).
library;

/// How an amount that falls between two cents is rounded: the hub's seven rules, by the names it knows them
/// by (`pos.money.ROUNDINGS`, docs/rounding.md), in the order it lists them.
///
/// The five that begin with "half" go to the nearest cent and differ only where an amount is exactly half
/// way between two. The other two never look for the nearest: [ceiling] is the next cent up and [floor] the
/// next cent down, for anything that is not a whole cent already.
enum CentRule {
  /// Half way goes to the higher cent: 2.345 is 2.35, and -2.345 is -2.34.
  halfUp('half_up'),

  /// Half way goes to the lower cent: 2.345 is 2.34, and -2.345 is -2.35.
  halfDown('half_down'),

  /// Half way goes to the cent further from nothing: 2.345 is 2.35, and -2.345 is -2.35.
  halfAwayFromZero('half_away_from_zero'),

  /// Half way goes to the cent nearer to nothing: 2.345 is 2.34, and -2.345 is -2.34.
  halfTowardZero('half_toward_zero'),

  /// Half way goes to the cent whose last digit is even: 2.345 is 2.34, and 2.355 is 2.36.
  halfEven('half_even'),

  /// The next cent up, whatever is past the cent: 2.341 is 2.35.
  ceiling('ceiling'),

  /// The next cent down, whatever is past the cent: 2.349 is 2.34.
  floor('floor');

  const CentRule(this.id);

  /// The hub's name for it.
  final String id;

  /// The rule every check was rounded by before a location could pick one, and the one a location starts
  /// with (the hub's `STANDARD`).
  static const standard = CentRule.halfAwayFromZero;

  /// The rule [said] names, and [standard] for anything that names none: nothing at all (a hub from before
  /// there was a choice, a check opened before it) or a word this app does not know.
  static CentRule of(Object? said) => values.where((rule) => rule.id == said).firstOrNull ?? standard;

  /// [n] over [by] (above nothing) as a whole number, by this rule.
  BigInt whole(BigInt n, BigInt by) {
    final rest = n.remainder(by);
    if (rest == BigInt.zero) return n ~/ by;
    final below = n.isNegative ? n ~/ by - BigInt.one : n ~/ by; // the whole below it, whatever its sign
    final above = below + BigInt.one;
    final half = ((n - below * by) * BigInt.two).compareTo(by); // short of half way, on it, past it
    return switch (this) {
      CentRule.floor => below,
      CentRule.ceiling => above,
      _ when half != 0 => half < 0 ? below : above,
      CentRule.halfUp => above,
      CentRule.halfDown => below,
      CentRule.halfAwayFromZero => n.isNegative ? below : above,
      CentRule.halfTowardZero => n.isNegative ? above : below,
      CentRule.halfEven => below.isEven ? below : above,
    };
  }
}

/// A decimal number exactly as it is written: "6.875" is 6875 thousandths. It does what the arithmetic of a
/// check needs and no more: read, compare, add, multiply, and round to cents.
class Dec implements Comparable<Dec> {
  Dec._(this._units, this._scale);

  /// So many cents: `Dec.cents(1795)` is 17.95.
  Dec.cents(int cents) : this._(BigInt.from(cents), 2);

  Dec.whole(int n) : this._(BigInt.from(n), 0);

  static final zero = Dec.whole(0);
  static final one = Dec.whole(1);

  /// The longest a number is written and the furthest an exponent moves its point. Nothing a hub writes or
  /// a person types comes near; past it there is no number, and nothing is worked out on digits without end.
  static const _longest = 64;

  /// The widest a number may be either way, as on the hub (`WIDEST`): a million million.
  static final _widest = Dec._(BigInt.from(10).pow(12), 0);

  static final _written = RegExp(r'^([+-]?)(\d*)(?:\.(\d*))?(?:[eE]([+-]?\d+))?$');

  /// The number [text] writes, or null when it writes none (the hub's `pos.money.number`). Digits with at
  /// most one point, a sign in front and an exponent behind ("1e2") are a number, with spaces around them.
  /// Words, nothing at all, "NaN", "Infinity", "1,000" and "0x10" are not, nor is anything wider than a
  /// million million.
  static Dec? tryParse(String? text) {
    final said = text?.trim() ?? '';
    if (said.isEmpty || said.length > _longest) return null;
    final match = _written.firstMatch(said);
    if (match == null) return null;
    final whole = match.group(2)!, part = match.group(3) ?? '';
    if (whole.isEmpty && part.isEmpty) return null; // a point or a sign with no digit
    final exponent = match.group(4) == null ? 0 : int.tryParse(match.group(4)!);
    if (exponent == null || exponent.abs() > _longest) return null;
    var units = BigInt.parse('$whole$part');
    if (match.group(1) == '-') units = -units;
    var scale = part.length - exponent;
    if (scale < 0) {
      units *= BigInt.from(10).pow(-scale);
      scale = 0;
    }
    final got = Dec._(units, scale);
    return got.abs() > _widest ? null : got;
  }

  final BigInt _units;
  final int _scale; // the digits after the point: never below 0

  bool get isZero => _units == BigInt.zero;

  /// -1 below nothing, 0 at it, 1 above.
  int get sign => _units.sign;

  Dec abs() => Dec._(_units.abs(), _scale);

  /// A hundredth of it: the rate "6.25" as the 0.0625 it multiplies by.
  Dec get percent => Dec._(_units, _scale + 2);

  /// Whether it is dollars and cents and nothing finer: 18.5 and 18.500 are, 18.505 is not.
  bool get isCents => _scale <= 2 || _units.remainder(BigInt.from(10).pow(_scale - 2)) == BigInt.zero;

  /// To the cent, a half going up (and away from nothing below it): the hub's `cents` where no rule is
  /// named, as every check was rounded before a location could pick ([CentRule.standard]).
  int get cents => centsBy(CentRule.standard);

  /// To the cent by [rule]: the hub's `cents(value, rule)`.
  int centsBy(CentRule rule) {
    if (_scale <= 2) return (_units * BigInt.from(10).pow(2 - _scale)).toInt();
    return rule.whole(_units, BigInt.from(10).pow(_scale - 2)).toInt();
  }

  /// To the cent, what is past it dropped (`ROUND_FLOOR`): how the hub reckons what points take off.
  int get centsDown {
    if (_scale <= 2) return cents;
    final by = BigInt.from(10).pow(_scale - 2);
    final down = _units ~/ by; // towards nothing
    return (_units.isNegative && _units.remainder(by) != BigInt.zero ? down - BigInt.one : down).toInt();
  }

  /// The whole of it, what is past the point dropped (towards less): 34.5 points earned are 34.
  int get floor {
    final by = BigInt.from(10).pow(_scale);
    final down = _units ~/ by; // towards nothing
    return (_units.isNegative && _units.remainder(by) != BigInt.zero ? down - BigInt.one : down).toInt();
  }

  Dec operator +(Dec other) {
    final scale = _scale > other._scale ? _scale : other._scale;
    return Dec._(_at(scale) + other._at(scale), scale);
  }

  Dec operator *(Dec other) => Dec._(_units * other._units, _scale + other._scale);

  /// So many of it.
  Dec times(int n) => Dec._(_units * BigInt.from(n), _scale);

  bool operator <(Dec other) => compareTo(other) < 0;
  bool operator <=(Dec other) => compareTo(other) <= 0;
  bool operator >(Dec other) => compareTo(other) > 0;
  bool operator >=(Dec other) => compareTo(other) >= 0;

  @override
  int compareTo(Dec other) {
    final scale = _scale > other._scale ? _scale : other._scale;
    return _at(scale).compareTo(other._at(scale));
  }

  /// 50, 50.0 and 5e1 are one number.
  @override
  bool operator ==(Object other) => other is Dec && compareTo(other) == 0;

  @override
  int get hashCode {
    var units = _units, scale = _scale;
    final ten = BigInt.from(10);
    while (scale > 0 && units.remainder(ten) == BigInt.zero) {
      units ~/= ten;
      scale--;
    }
    return Object.hash(units, scale);
  }

  /// As the hub writes a number: every place it was written with, "7.00" for 6.25 and 0.75 added up.
  @override
  String toString() {
    final digits = _units.abs().toString().padLeft(_scale + 1, '0');
    final at = digits.length - _scale;
    return '${_units.isNegative ? '-' : ''}${digits.substring(0, at)}${_scale > 0 ? '.${digits.substring(at)}' : ''}';
  }

  BigInt _at(int scale) => _units * BigInt.from(10).pow(scale - _scale);
}

/// The most one amount may be, in cents, as on the hub (`MOST`): a million dollars.
const mostCents = 100000000;

/// An amount as the hub writes it, in cents: "17.95" is 1795. Rounded to the cent where it is written finer,
/// by [rule] (a half going up where none is named), and nothing for what is no number (the hub's `read`,
/// which never fails either).
int cents(String? amount, [CentRule rule = CentRule.standard]) => Dec.tryParse(amount)?.centsBy(rule) ?? 0;

/// Cents as the hub writes an amount: 1795 is "17.95".
String money(int cents) {
  final sign = cents < 0 ? '-' : '';
  final abs = cents.abs();
  return '$sign${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
}

/// What stands in the place of a sum that nobody here knows: the dash a report writes for a figure there is none of.
const notKnown = '–';

/// [amount] as a person reads a sum, a comma after its thousands: "1250.35" is "1,250.35". What stands around
/// it stays ("(1200.00)" for what came off, "−1250.35" for what was paid), and so does a sum that has its commas.
/// The hub writes every paper, the guest's display and a printed report this way.
String grouped(String amount) => amount.replaceFirstMapped(
  RegExp(r'\d+'),
  (whole) => whole[0]!.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ','),
);

/// [grouped] with the dollar's sign and both places of the cents: "58.60" is "$58.60", "12345.5" is "$12,345.50",
/// "-2.00" is "-$2.00", and nothing at all is "$0.00". Every sum on a screen that has a sign is written with it, and
/// one that is not known is [notKnown] alone.
String dollars(String amount) {
  if (amount == notKnown) return amount;
  final negative = amount.startsWith('-');
  final parts = (negative ? amount.substring(1) : amount).split('.');
  final whole = parts[0].isEmpty ? '0' : parts[0];
  final cents = (parts.length > 1 ? parts[1] : '').padRight(2, '0').substring(0, 2);
  return '${negative ? '-' : ''}\$${grouped(whole)}.$cents';
}

/// An amount somebody typed, in cents, or null when the hub would not take it (its `money`): no number,
/// finer than cents, more than [most], or below nothing where [signed] does not allow it.
int? typedCents(String? text, {int most = mostCents, bool signed = false}) {
  final got = Dec.tryParse(text);
  if (got == null || !got.isCents || got.abs() > Dec.cents(most) || (got.sign < 0 && !signed)) return null;
  return got.cents;
}

/// [rate] percent of [amount] cents, to the cent by [rule] (a half going up where none is named): 6.25% of
/// 17.95 is 1.12, and 6.875% of 100.00 is 6.88 because the rate is read whole, however many places it is
/// written to. Nothing for a rate that is no number.
int percentOf(int amount, String? rate, [CentRule rule = CentRule.standard]) {
  final of = Dec.tryParse(rate);
  return of == null ? 0 : (Dec.cents(amount) * of.percent).centsBy(rule);
}

/// [a] divided by [b] (above nothing), to a whole by [rule]; where none is named to the nearest, a half going
/// away from nothing: the cents of an amount shared out in proportion, as the hub rounds them. With [times],
/// [a] times that many first: what one dish bears of a discount is the discount times what the dish is
/// worth, over what the check is worth. The product is not kept in an `int`, which a check of tens of
/// millions would run past.
int divided(int a, int b, {int times = 1, CentRule rule = CentRule.standard}) =>
    rule.whole(BigInt.from(a) * BigInt.from(times), BigInt.from(b)).toInt();

/// [amount] cents (not below nothing) to the nearest [step] cents, a half going up: 25.70 to the nearest 25
/// cents is 25.75, and 10.50 to the nearest dollar is 11.00.
int nearest(int amount, int step) => divided(amount, step) * step;

/// The food cost of what costs [cost] cents to make and sells for [price]: the cost in tenths of a percent
/// of the price, a half going up, as the hub says it (`pos.orders.sales.percent`): 347 is 34.7%. Null where
/// it sells for nothing: there is no food cost to say.
int? foodCostTenths(int cost, int price) => price > 0 ? divided(cost, price, times: 1000) : null;

/// Whether that food cost is over the one the location aims for, [aim] whole percent of the price
/// (docs/food-cost-aim.md; the hub's `over_aim`). Held to the tenth that is shown, so that nothing reading
/// "food cost 30.0%" is said to be over 30. Never where nothing is charged.
bool overAim(int cost, int price, int aim) {
  final tenths = foodCostTenths(cost, price);
  return tenths != null && tenths > aim * 10;
}

/// The price that would meet the aim, in cents: the lowest of which [cost] is [aim] percent or less (the
/// hub's `aim_price`). Rounded up, so that the price it says does meet it.
int aimPrice(int cost, int aim) =>
    ((BigInt.from(cost) * BigInt.from(100) + BigInt.from(aim - 1)) ~/ BigInt.from(aim)).toInt();

/// The tips that round [total] (in cents) up to the next multiple of each of [steps] (whole dollars), as
/// (the total it comes to, the tip), both in cents, as the hub works them out (`pos.money.round_ups`): a
/// total that is a multiple already goes to the next one, and a step that comes to the same total as a
/// smaller one is left out.
List<(int, int)> roundUps(int total, List<int> steps) {
  final rows = <(int, int)>[];
  if (total <= 0) return rows;
  for (final step in {
    ...steps.where(const [1, 5, 10].contains),
  }.toList()..sort()) {
    final to = (total ~/ (step * 100) + 1) * step * 100;
    if (rows.isNotEmpty && rows.last.$1 == to) continue;
    rows.add((to, to - total));
  }
  return rows;
}
