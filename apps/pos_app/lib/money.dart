/// Money and rates as a screen reads them: exactly, and one way everywhere.
///
/// The hub keeps every amount as a decimal number and rounds to the cent with a half going up (`pos.money`).
/// A screen that reads "1.15" into a `double` holds 1.149999999999999911 and comes a cent short every so
/// often; one that reads a rate into hundredths holds 6.87 for 6.875%. So nothing here goes through a
/// `double`: an amount is whole cents (an `int`), and whatever is written with more places (a tax rate, what
/// a word on a choice charges, what points are worth) is a [Dec] until the one place where it is rounded,
/// which is the place the hub rounds it. The examples both sides are held to are in
/// backend/tests/contract/golden.json (test/golden_contract_test.dart reads them here).
library;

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

  /// To the cent, a half going up (and away from nothing below it): the hub's `cents`, `ROUND_HALF_UP`.
  int get cents {
    if (_scale <= 2) return (_units * BigInt.from(10).pow(2 - _scale)).toInt();
    final by = BigInt.from(10).pow(_scale - 2);
    final rounded = (_units.abs() * BigInt.two + by) ~/ (by * BigInt.two);
    return (_units.isNegative ? -rounded : rounded).toInt();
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
/// a half going up, and nothing for what is no number (the hub's `read`, which never fails either).
int cents(String? amount) => Dec.tryParse(amount)?.cents ?? 0;

/// Cents as the hub writes an amount: 1795 is "17.95".
String money(int cents) {
  final sign = cents < 0 ? '-' : '';
  final abs = cents.abs();
  return '$sign${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
}

/// An amount somebody typed, in cents, or null when the hub would not take it (its `money`): no number,
/// finer than cents, more than [most], or below nothing where [signed] does not allow it.
int? typedCents(String? text, {int most = mostCents, bool signed = false}) {
  final got = Dec.tryParse(text);
  if (got == null || !got.isCents || got.abs() > Dec.cents(most) || (got.sign < 0 && !signed)) return null;
  return got.cents;
}

/// [rate] percent of [amount] cents, to the cent, a half going up: 6.25% of 17.95 is 1.12, and 6.875% of
/// 100.00 is 6.88 because the rate is read whole, however many places it is written to. Nothing for a rate
/// that is no number.
int percentOf(int amount, String? rate) {
  final of = Dec.tryParse(rate);
  return of == null ? 0 : (Dec.cents(amount) * of.percent).cents;
}

/// [a] divided by [b] (above nothing), to the nearest whole, a half going away from nothing: the cents of
/// an amount shared out in proportion, as the hub rounds them. With [times], [a] times that many first: what
/// one dish bears of a discount is the discount times what the dish is worth, over what the check is worth.
/// The product is not kept in an `int`, which a check of tens of millions would run past.
int divided(int a, int b, {int times = 1}) {
  final n = BigInt.from(a) * BigInt.from(times), by = BigInt.from(b);
  final rounded = ((n.abs() * BigInt.two + by) ~/ (by * BigInt.two)).toInt();
  return n.isNegative ? -rounded : rounded;
}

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
