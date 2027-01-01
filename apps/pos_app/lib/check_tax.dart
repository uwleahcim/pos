/// The sales tax on a check: its lines, the hub's table of rates that a screen works its own estimate from, and who a
/// check is exempt for. It comes in with `menu.dart`, beside the check itself.
library;

import 'money.dart';

/// One line of the tax on a check: a rate, and what it comes to.
class TaxLine {
  const TaxLine({required this.name, required this.ratePct, required this.amount, this.component = ''});

  factory TaxLine.fromJson(Map<String, dynamic> json) => TaxLine(
    component: json['component'] as String? ?? '',
    name: json['name'] as String? ?? '',
    ratePct: json['rate_pct'] as String? ?? '',
    amount: json['amount'] as String? ?? '0.00',
  );

  /// The rate's code in the location's tax profile ("ma_meals"): what the hub's table of rates names it by.
  final String component;
  final String name;
  final String ratePct;
  final String amount;

  TaxLine withAmount(String amount) => TaxLine(component: component, name: name, ratePct: ratePct, amount: amount);
}

/// A check a manager marked exempt from sales tax: who it is for, under which certificate, who approved,
/// and the tax that was not charged. Only the hub writes one, after the manager's PIN.
class TaxExempt {
  const TaxExempt({
    required this.organisation,
    required this.certificate,
    this.approvedBy = '',
    this.by = '',
    this.tax = '0.00',
  });

  /// The longest name and certificate number the hub takes.
  static const organisationMax = 60;
  static const certificateMax = 40;

  /// What the hub says of a check's exemption, or null for a check that pays its tax.
  static TaxExempt? of(Object? json) {
    if (json is! Map) return null;
    final organisation = json['organisation']?.toString() ?? '';
    if (organisation.isEmpty) return null;
    return TaxExempt(
      organisation: organisation,
      certificate: json['certificate']?.toString() ?? '',
      approvedBy: json['approved_by']?.toString() ?? '',
      by: json['by']?.toString() ?? '',
      tax: json['tax']?.toString() ?? '0.00',
    );
  }

  final String organisation;
  final String certificate;
  final String approvedBy;
  final String by;

  /// The tax the check would have paid.
  final String tax;

  /// The same exemption with what the check would have paid worked out again.
  TaxExempt withTax(String tax) =>
      TaxExempt(organisation: organisation, certificate: certificate, approvedBy: approvedBy, by: by, tax: tax);
}

/// Which of a location's tax rates fall on which class of thing sold on a check, and how the cents are
/// rounded (the check's `tax_table`, written by the hub's `TaxProfile.table`): what a screen works its own
/// estimate from while no hub answers, the way the hub's `TaxProfile.compute` works the real one.
class TaxTable {
  const TaxTable({required this.rates, required this.classes, this.byLine = false});

  /// What a check says of its rates, or null from a hub that does not say.
  static TaxTable? of(Object? json) {
    if (json is! Map) return null;
    final rates = json['rates'], classes = json['classes'];
    if (rates is! List || classes is! Map) return null;
    return TaxTable(
      byLine: json['rounding'] == 'line',
      rates: [
        for (final rate in rates)
          if (rate is Map) TaxLine.fromJson(rate.cast<String, dynamic>()),
      ],
      classes: {
        for (final MapEntry(:key, :value) in classes.entries)
          if (value is List)
            '$key': [
              for (final code in value)
                if (code is String) code,
            ],
      },
    );
  }

  /// The rates in force on the check's day, in the order the tax lines come in (each at 0.00).
  final List<TaxLine> rates;

  /// For each class the location names: the rates ([TaxLine.component]) that tax it, none for an exempt one.
  final Map<String, List<String>> classes;

  /// Each dish's tax is rounded by itself and then added; otherwise each rate's tax is added exactly over
  /// the check and rounded once.
  final bool byLine;

  /// The rates that tax a dish or a charge of [taxClass]: its own; where the location does not name it,
  /// those of `default`; and none where there is no `default` either.
  List<String> ratesOn(String taxClass) => classes[taxClass] ?? classes['default'] ?? const [];

  /// The tax on [taxable], the class and the cents of each dish and of each charge that is taxed: a line
  /// for every rate that falls on any of it, in the order of [rates] (the hub's `TaxProfile.compute`).
  /// With nothing to tax it is the rates of `default` at 0.00, so an empty check still names its rates.
  /// Each tax is to the cent by [rule], the rule of the check it is worked out for.
  List<TaxLine> taxOn(List<(String, int)> taxable, [CentRule rule = CentRule.standard]) {
    final whole = <String, int>{}; // for each rate: the cents it falls on
    final each = <String, int>{}; // and its tax on each of them, rounded by itself and added up
    for (final (taxClass, amount) in taxable.isEmpty ? const [('default', 0)] : taxable) {
      for (final code in ratesOn(taxClass)) {
        final rate = rates.where((r) => r.component == code).firstOrNull;
        if (rate == null) continue;
        whole[code] = (whole[code] ?? 0) + amount;
        each[code] = (each[code] ?? 0) + percentOf(amount, rate.ratePct, rule);
      }
    }
    return [
      for (final rate in rates)
        if (whole.containsKey(rate.component))
          rate.withAmount(
            money(byLine ? each[rate.component]! : percentOf(whole[rate.component]!, rate.ratePct, rule)),
          ),
    ];
  }
}
