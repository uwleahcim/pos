/// How the location rounds to the cent (docs/rounding.md): the rule a manager picks among the hub's seven
/// ([CentRule] in money.dart), each rule in the words a screen says it in, and what each makes of an amount
/// somebody types to try them.
///
/// The arithmetic is the hub's own, held to its worked examples (test/golden_contract_test.dart), so what
/// the settings show for an amount is what a check will come to.
library;

import 'money.dart';

/// The location's rule as the hub keeps it (`GET /settings/cent_rounding`).
class CentRounding {
  const CentRounding({this.rule = CentRule.standard, this.standard = CentRule.standard, this.known = CentRule.values});

  factory CentRounding.fromJson(Map<String, dynamic> json) {
    final listed = json['rules'];
    return CentRounding(
      rule: CentRule.of(json['rule']),
      standard: CentRule.of(json['standard']),
      // the rules this hub takes, of the ones this app knows: a hub that lists none takes them all
      known: listed is List && listed.isNotEmpty
          ? [
              for (final rule in CentRule.values)
                if (listed.contains(rule.id)) rule,
            ]
          : CentRule.values,
    );
  }

  /// The rule a new order's check rounds by.
  final CentRule rule;

  /// The rule every check went by before there was a choice, and the one the setting starts as.
  final CentRule standard;

  /// The rules to pick from.
  final List<CentRule> known;
}

/// A rule's name, as the settings say it.
String centRuleName(CentRule rule) => switch (rule) {
  CentRule.halfUp => 'Half up',
  CentRule.halfDown => 'Half down',
  CentRule.halfAwayFromZero => 'Half away from zero',
  CentRule.halfTowardZero => 'Half toward zero',
  CentRule.halfEven => 'Half even',
  CentRule.ceiling => 'Ceiling',
  CentRule.floor => 'Floor',
};

/// One line on what a rule does.
String centRuleAbout(CentRule rule) => switch (rule) {
  CentRule.halfUp => 'To the nearest cent. Exactly half a cent goes to the higher cent.',
  CentRule.halfDown => 'To the nearest cent. Exactly half a cent goes to the lower cent.',
  CentRule.halfAwayFromZero => 'To the nearest cent. Exactly half a cent goes to the cent further from zero.',
  CentRule.halfTowardZero => 'To the nearest cent. Exactly half a cent goes to the cent nearer to zero.',
  CentRule.halfEven => 'To the nearest cent. Exactly half a cent goes to the cent that ends in an even digit.',
  CentRule.ceiling => 'Always to the next cent up, however little is past the cent.',
  CentRule.floor => 'Always to the next cent down, however much is past the cent.',
};

/// The amounts every rule is shown on: half way between two cents (twice, so the even cent shows), short of
/// half way and past it, and half way below zero, where up and away from zero part.
const centExamples = ['2.345', '2.355', '2.341', '2.349', '-2.345'];

/// An amount somebody typed to try the rules on, with the words that say what it is.
class TriedAmount {
  const TriedAmount(this.amount, this.words);

  /// The amount exactly, with every place it has.
  final Dec amount;

  /// What was asked for, read back: "6.25% of 10.00 is 0.625", or the amount itself.
  final String words;

  /// What [rule] makes of it, as an amount of money: "0.63".
  String by(CentRule rule) => money(amount.centsBy(rule));
}

final _percentOf = RegExp(r'^(.+?)%(?:\s*of)?\s*(.+)$', caseSensitive: false);

/// What [text] asks to try: an amount with as many places as were typed ("12.345", "-0.125"), or a
/// percentage of an amount ("6.25% of 10.00", "18 % 12.25"), which is where a part of a cent comes from on a
/// check. A dollar sign and the commas of thousands are passed over. Null when it is neither.
TriedAmount? triedAmount(String text) {
  final said = text.replaceAll(RegExp(r'[$,]'), '').trim();
  if (said.isEmpty) return null;
  final match = _percentOf.firstMatch(said);
  if (match != null) {
    final rate = Dec.tryParse(match.group(1)), of = Dec.tryParse(match.group(2));
    if (rate == null || of == null) return null;
    final amount = of * rate.percent;
    return TriedAmount(amount, '${_plain(rate)}% of ${_plain(of)} is ${_plain(amount)}');
  }
  final amount = Dec.tryParse(said);
  return amount == null ? null : TriedAmount(amount, _plain(amount));
}

/// A number as a person writes it: no zeros trailing past the cents, and none at all past a whole cent's two.
String _plain(Dec number) {
  var words = number.toString();
  if (!words.contains('.')) return words;
  while (words.endsWith('0') && words.length - words.indexOf('.') > 3) {
    words = words.substring(0, words.length - 1);
  }
  return words;
}
