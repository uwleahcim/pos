/// The numbers the hub knows that what is typed in a phone box could become, each with the name the
/// restaurant knows that guest by (`POST /customers/match` on the hub; docs/customers.md, "A list of
/// numbers while typing"). The hub finds them, puts them in order and cuts the list short: the app never
/// holds the guest list.
library;

import 'package:flutter/foundation.dart';

import 'customers.dart';
import 'phone.dart' show formatPhoneNumber;

/// One line of the list: a number the hub knows, and what it calls the guest.
@immutable
class PhoneMatch {
  const PhoneMatch({required this.phone, this.name = ''});

  /// A line as the hub says it; null for what is no line (no number in it).
  static PhoneMatch? of(Object? json) {
    if (json is! Map) return null;
    final phone = phoneDigits('${json['phone'] ?? ''}');
    if (phone.isEmpty) return null;
    final name = json['name'];
    return PhoneMatch(phone: phone, name: name is String ? name.trim().replaceAll(RegExp(r'\s+'), ' ') : '');
  }

  /// The number's digits, as the hub matches a customer by them.
  final String phone;

  /// The name the restaurant knows them by: what the customer's card says. Empty where it knows none.
  final String name;

  /// The number as it is read and as a tap puts it in the box: `781 555 0142`.
  String get number => formatPhoneNumber(phone);

  @override
  bool operator ==(Object other) => other is PhoneMatch && other.phone == phone && other.name == name;

  @override
  int get hashCode => Object.hash(phone, name);

  @override
  String toString() => 'PhoneMatch($phone, $name)';
}

/// The hub's list for what was typed: at most a handful of lines, the likeliest first.
@immutable
class PhoneMatches {
  const PhoneMatches({this.typed = '', this.matches = const []});

  factory PhoneMatches.fromJson(Map<String, dynamic> json) => PhoneMatches(
    typed: '${json['typed'] ?? ''}',
    matches: [
      if (json['matches'] case final List lines)
        for (final line in lines) ?PhoneMatch.of(line),
    ],
  );

  /// Digits typed before a list is asked for: fewer could be anybody's.
  static const from = 3;

  /// The digits of what is typed in a box, as the hub counts them: every digit, the 1 in front too.
  static String digitsOf(String typed) => typed.replaceAll(RegExp(r'\D'), '');

  /// The digits the hub was asked about.
  final String typed;

  final List<PhoneMatch> matches;

  /// The guest whose number is what is typed in [box], when the list holds them: the number is whole.
  PhoneMatch? whole(String box) {
    final digits = phoneDigits(box);
    for (final one in matches) {
      if (one.phone == digits) return one;
    }
    return null;
  }

  /// The lines worth showing under [box]: none when all the list says is the number as it already stands
  /// there, since there is nothing left to complete or to pick.
  List<PhoneMatch> under(String box) => matches.length == 1 && whole(box) != null ? const [] : matches;
}

/// How a box asks for its list: what is typed so far. Null when there is nothing to list from (an older
/// hub, no hub answering).
typedef PhoneSource = Future<PhoneMatches?> Function(String typed);
