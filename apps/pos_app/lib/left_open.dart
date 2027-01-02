/// The checks nobody ever closed (docs/left-open.md): open, with nobody near them for three days of service,
/// and promised for none of those. The website's orders come in by themselves and each stays open until
/// somebody taps Picked up, so a restaurant that hands the food over and taps nothing has hundreds.
///
/// The hub leaves them out of the lists of checks and counts them there (`OrderList.leftOpen`). Here they are
/// as it lists them by themselves (`GET /orders/left-open`), by the day each counts on. Nothing is worked out
/// on the terminal but the words.
library;

import 'dart:collection' show UnmodifiableListView;

import 'address_list.dart' show counted;
import 'api.dart' show Order;
import 'day_report.dart' show DayCheck, dollars;
import 'takeout.dart' show dayName;

/// What a manager's PIN is asked for to close them (`PosApi.approve`): these checks, and no other one.
const leftOpenId = 'left-open';

/// "1,881 older checks are still open": what a list of checks ends with, and what a tap on it opens.
String leftOpenWords(int count) =>
    count == 1 ? '1 older check is still open' : '${counted(count)} older checks are still open';

/// The orders of a list as the hub answered it (`GET /orders`), and how many open checks it left out.
class OrderList extends UnmodifiableListView<Order> {
  OrderList(super.orders, {this.leftOpen});

  factory OrderList.fromJson(Map<String, dynamic> json) => OrderList([
    for (final order in json['orders'] as List) Order.fromJson(order as Map<String, dynamic>),
  ], leftOpen: (json['left_open'] as num?)?.toInt());

  /// How many open checks are older than the list goes back: nobody touched them for three days, and they are
  /// for none of those (docs/left-open.md). Null where the list holds them all: it was asked to, or the hub is
  /// older than leaving any out.
  final int? leftOpen;
}

/// How many checks a day has, or all the days together, how many of them owe money, and how much.
class LeftOpenSum {
  const LeftOpenSum({this.count = 0, this.unpaid = 0, this.due = '0.00'});

  factory LeftOpenSum.fromJson(Map<String, dynamic> json) => LeftOpenSum(
    count: (json['count'] as num? ?? 0).toInt(),
    unpaid: (json['unpaid'] as num? ?? 0).toInt(),
    due: json['due'] as String? ?? '0.00',
  );

  final int count;
  final int unpaid;
  final String due;

  String get checks => count == 1 ? '1 check' : '${counted(count)} checks';

  /// "Close all 62": what the button that closes them says.
  String get closeAll => count == 1 ? 'Close 1 check' : 'Close all ${counted(count)}';

  /// "62 checks · 28 owe $1,723.10", for a day's heading.
  String get words =>
      [checks, if (unpaid > 0) '${counted(unpaid)} ${unpaid == 1 ? 'owes' : 'owe'} ${dollars(due)}'].join(' · ');

  /// "Closing 62 checks of Thu, Dec 24, of which 28 owe $1,723.10,": what a manager gives their word on, for a
  /// sentence that goes on "needs a manager". [of] names the day whose checks they are, and no number comes right
  /// after it: "Dec 24, 28 of them" reads as two days.
  String closing({String? of}) {
    final these = 'Closing $checks${of == null ? '' : ' of $of'}';
    if (unpaid == 0) return these;
    if (count == 1) return '$these with ${dollars(due)} owed';
    return '$these, of which ${counted(unpaid)} ${unpaid == 1 ? 'owes' : 'owe'} ${dollars(due)},';
  }
}

/// One day of service with its checks that are still open, the oldest first.
class LeftOpenDay {
  const LeftOpenDay({required this.day, this.sum = const LeftOpenSum(), this.orders = const []});

  factory LeftOpenDay.fromJson(Map<String, dynamic> json) => LeftOpenDay(
    day: json['day'] as String,
    sum: LeftOpenSum.fromJson(json),
    orders: [for (final order in json['orders'] as List) DayCheck.fromJson(order as Map<String, dynamic>)],
  );

  /// The day as the hub names it: "2026-12-20".
  final String day;
  final LeftOpenSum sum;
  final List<DayCheck> orders;

  /// The day as a person names it: "Sun, Dec 20".
  String get heading => switch (DateTime.tryParse(day)) {
    null => day,
    final at => dayName(at),
  };
}

/// Every check that was left open, the newest day first.
class LeftOpen {
  const LeftOpen({this.since, this.sum = const LeftOpenSum(), this.days = const []});

  factory LeftOpen.fromJson(Map<String, dynamic> json) => LeftOpen(
    since: DateTime.tryParse(json['since'] as String? ?? ''),
    sum: LeftOpenSum.fromJson(json),
    days: [for (final day in json['days'] as List) LeftOpenDay.fromJson(day as Map<String, dynamic>)],
  );

  /// The first day the lists of checks hold: these are older.
  final DateTime? since;
  final LeftOpenSum sum;
  final List<LeftOpenDay> days;

  /// "62 checks from before Sat, Dec 26 are still open. 28 of them owe $1,723.10."
  String get words {
    final before = since == null ? '' : ' from before ${dayName(since!)}';
    final owed = sum.unpaid == 0
        ? 'Nothing is owed on ${sum.count == 1 ? 'it' : 'them'}.'
        : sum.count == 1
        ? 'It owes ${dollars(sum.due)}.'
        : '${counted(sum.unpaid)} of them ${sum.unpaid == 1 ? 'owes' : 'owe'} ${dollars(sum.due)}.';
    return '${sum.checks}$before ${sum.count == 1 ? 'is' : 'are'} still open. $owed';
  }
}

/// What one call closed (`POST /orders/left-open/close`), and how many of those asked for are [left] to close.
class LeftOpenClosed {
  const LeftOpenClosed({required this.closed, required this.left});

  factory LeftOpenClosed.fromJson(Map<String, dynamic> json) =>
      LeftOpenClosed(closed: (json['closed'] as num).toInt(), left: (json['left'] as num).toInt());

  final int closed;
  final int left;
}
