/// The discount reasons and service charges a location allows (`GET /pricing/rules`). The hub owns them and
/// enforces them again when an operation arrives; the discount sheet shows them so an operator is not
/// offered what the hub would refuse.
library;

import 'menu.dart';
import 'money.dart';

/// A reason a price may come down, and its limits.
class DiscountRule {
  const DiscountRule({
    required this.code,
    required this.name,
    this.kinds = const ['percent', 'amount'],
    this.scopes = const ['line', 'check'],
    this.maxPercent,
    this.maxAmount,
    this.fixedPercent,
    this.approval = 'manager',
    this.stacks = false,
  });

  factory DiscountRule.fromJson(Map<String, dynamic> json) => DiscountRule(
    code: json['code'] as String,
    name: json['name'] as String? ?? json['code'] as String,
    kinds: List<String>.from(json['kinds'] as List? ?? const ['percent', 'amount']),
    scopes: List<String>.from(json['scopes'] as List? ?? const ['line', 'check']),
    maxPercent: json['max_percent'] as String?,
    maxAmount: json['max_amount'] as String?,
    fixedPercent: json['fixed_percent'] as String?,
    approval: json['approval'] as String? ?? 'manager',
    stacks: json['stacks'] as bool? ?? false,
  );

  final String code;
  final String name;
  final List<String> kinds; // percent | amount | comp
  final List<String> scopes; // line | check
  final String? maxPercent;
  final String? maxAmount;
  final String? fixedPercent; // a staff meal is always its percentage
  final String approval; // none | manager
  final bool stacks;

  bool get needsManager => approval == 'manager';
  bool get onLines => scopes.contains('line');
  bool get onCheck => scopes.contains('check');

  /// Why this value is not allowed for `kind`, or null when it is: the hub's own checks, made here first
  /// (`_discount_problems` in pos.orders.adjustments) on the number exactly as it is typed, so the sheet
  /// takes what the hub takes and nothing it refuses. A percentage or an amount is a number above nothing
  /// with no more than two places: words, "NaN" and a third place are none. A limit of the rule that cannot
  /// be read limits nothing here; the hub still holds the discount to it.
  String? problem(String kind, String value) {
    if (!kinds.contains(kind)) return '$name cannot be a $kind discount';
    if (kind == 'comp') return null;
    final typed = typedCents(value);
    if (typed == null || typed <= 0) return kind == 'percent' ? 'Enter a percentage' : 'Enter an amount';
    final number = Dec.cents(typed);
    if (kind == 'percent') {
      if (typed > 10000) return 'At most 100%';
      final fixed = Dec.tryParse(fixedPercent);
      if (fixed != null && number != fixed) return '$name is always $fixedPercent%';
      final max = Dec.tryParse(maxPercent);
      if (max != null && number > max) return 'At most $maxPercent%';
    } else {
      final max = Dec.tryParse(maxAmount);
      if (max != null && number > max) return 'At most \$$maxAmount';
    }
    return null;
  }
}

/// A service charge: automatic when its conditions hold (a party's gratuity, a delivery fee), or put on by staff.
class ChargeRule {
  const ChargeRule({
    required this.code,
    required this.name,
    required this.kind,
    required this.value,
    this.gratuity = false,
    this.automatic = false,
    this.removal = 'manager',
  });

  factory ChargeRule.fromJson(Map<String, dynamic> json) => ChargeRule(
    code: json['code'] as String,
    name: json['name'] as String? ?? json['code'] as String,
    kind: json['kind'] as String? ?? 'percent',
    value: json['value']?.toString() ?? '0',
    gratuity: json['gratuity'] as bool? ?? false,
    automatic: json['automatic'] as bool? ?? false,
    removal: json['removal'] as String? ?? 'manager',
  );

  final String code;
  final String name;
  final String kind; // percent | amount
  final String value;
  final bool gratuity;
  final bool automatic;
  final String removal; // none | manager: who may take an automatic one off

  bool get needsManagerToRemove => automatic && removal == 'manager';
  String get label => kind == 'percent' ? '$name · $value%' : '$name · \$$value';
}

class PricingRules {
  const PricingRules({this.discounts = const [], this.charges = const []});

  factory PricingRules.fromJson(Map<String, dynamic> json) => PricingRules(
    discounts: (json['discounts'] as List? ?? const [])
        .map((d) => DiscountRule.fromJson(d as Map<String, dynamic>))
        .toList(),
    charges: (json['charges'] as List? ?? const []).map((c) => ChargeRule.fromJson(c as Map<String, dynamic>)).toList(),
  );

  final List<DiscountRule> discounts;
  final List<ChargeRule> charges;

  /// Charges staff put on themselves; the automatic ones the hub applies by itself.
  List<ChargeRule> get manualCharges => charges.where((c) => !c.automatic).toList();

  ChargeRule? charge(String code) => charges.where((c) => c.code == code).firstOrNull;

  DiscountRule? discount(String code) => discounts.where((d) => d.code == code).firstOrNull;

  /// Why [rule] cannot go on the dish [lineId] (null: on the whole check) with the discounts [existing] on
  /// the check, or null when it can: the hub's own judgement (`_discount_problems`), made here first.
  ///
  /// Two discounts on two different dishes take from different things, and are fine. One on a dish meets
  /// those on that dish and those on the whole check; one on the check meets every one. Where it meets any,
  /// it must be a reason that stacks and so must each of them. A guest's points neither stack nor are
  /// stacked on (pos.orders.spend): they hold nothing back. Nor does a reason the location no longer
  /// lists, by itself.
  String? stackingProblem(DiscountRule rule, String? lineId, Iterable<CheckDiscount> existing) {
    final met = [
      for (final d in existing)
        if (!d.spendsPoints && (lineId == null || d.lineId == null || d.lineId == lineId)) d,
    ];
    if (met.isEmpty) return null;
    if (!rule.stacks) return '${rule.name} cannot go on top of ${met.first.name}';
    for (final d in met) {
      if (discount(d.reason)?.stacks == false) return 'Nothing goes on top of ${d.name}';
    }
    return null;
  }
}

/// What a discount chosen at a screen says of itself: the rule it is by ([reason], the rule's code), its
/// [kind] (`comp`, `percent` or `amount`) and, for a kind that takes one, how much ([value]); the dish it is
/// on, where it is on one ([lineId]); and a [note]. The id it goes by and who put it on are the screen's to
/// add (`discountOp` of order_ops.dart).
class DiscountSaid {
  const DiscountSaid({required this.reason, required this.kind, this.value, this.lineId, this.note});

  final String reason;
  final String kind;
  final String? value;
  final String? lineId;
  final String? note;

  /// What it puts on a `discount`. A comp says no value; any other kind says the one it was given.
  Map<String, dynamic> toOp() => {
    'reason': reason,
    'kind': kind,
    if (kind != 'comp') 'value': value,
    'line_id': ?lineId,
    'note': ?note,
  };
}

/// What the discount sheet and the comp menu hand back: what was chosen, for the screen to send or to ask
/// more about, with whether a manager has to put in a PIN first ([needsManager]) and what it is called to the
/// manager ([label]).
sealed class Adjustment {
  const Adjustment({required this.needsManager, required this.label});

  final bool needsManager;
  final String label;
}

/// A discount by one of the location's rules, on the check or on a dish.
final class DiscountChosen extends Adjustment {
  const DiscountChosen(this.said, {required super.needsManager, required super.label});

  final DiscountSaid said;
}

/// A charge of the location's list, by its code.
final class ChargeChosen extends Adjustment {
  const ChargeChosen(this.code, {required super.label}) : super(needsManager: false);

  final String code;
}

/// A discount that is on the check comes off.
final class DiscountTakenOff extends Adjustment {
  const DiscountTakenOff(this.discountId, {required super.label}) : super(needsManager: false);

  final String discountId;
}

/// "Tax exempt": the screen asks who the check is for, and for the manager's PIN.
final class TaxExemptChosen extends Adjustment {
  const TaxExemptChosen() : super(needsManager: true, label: 'Tax exempt');
}

/// "Spend points": the screen asks how many of the guest's points.
final class PointsChosen extends Adjustment {
  const PointsChosen({required super.needsManager}) : super(label: 'Spending points');
}
