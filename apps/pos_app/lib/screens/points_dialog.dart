import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../points.dart';

/// The rules of the points, as a manager sets them for the location (docs/points.md): how many points a
/// dollar earns, what earns, and how long points last. Saved on the hub. Nobody earns until a rate is set
/// here, and a rate of 0 turns earning off again.
///
/// What earns counts from the day it is saved: a check of an earlier day keeps what it earned, so the
/// dialog says since when the rules it shows have counted.
///
/// Under them, for a hub that knows of spending: what points are worth when a guest spends them (the
/// dollars 100 points take off a check; empty or 0 is off, as it is until somebody sets it), whether they
/// take money off alcoholic drinks (off), and whether spending asks for a manager's PIN (on).
///
/// And last, for a hub that can say points on the bill: whether the guest's bill says them (off until
/// somebody turns it on).
class PointsDialog extends StatefulWidget {
  const PointsDialog({super.key, required this.api, required this.token, required this.rules});

  final PosApi api;
  final String token;
  final PointsRules rules;

  /// One line on the points for the Location screen.
  static String summary(PointsRules? rules) =>
      rules == null ? 'The hub has not answered about points (an older hub: update it)' : rules.summary;

  @override
  State<PointsDialog> createState() => _PointsDialogState();
}

class _PointsDialogState extends State<PointsDialog> {
  late final _rate = TextEditingController(text: widget.rules.on ? widget.rules.earning.perDollar : '');
  late final _days = TextEditingController(text: '${widget.rules.days}');
  late bool _dineIn = widget.rules.earning.dineIn;
  late bool _takeout = widget.rules.earning.takeout;
  late bool _delivery = widget.rules.earning.delivery;
  late bool _catering = widget.rules.earning.catering;
  late bool _alcohol = widget.rules.earning.alcohol;
  late final _worth = TextEditingController(text: widget.rules.spend.on ? widget.rules.spend.worth : '');
  late bool _spendAlcohol = widget.rules.spend.alcohol;
  late bool _spendPin = widget.rules.spend.pin;
  late bool _onBill = widget.rules.onBill;
  late bool _askNumber = widget.rules.askNumber;
  String? _message;
  bool _busy = false;

  @override
  void dispose() {
    _rate.dispose();
    _days.dispose();
    _worth.dispose();
    super.dispose();
  }

  /// The rate as typed: an empty box is 0, which is off.
  String? get _typedRate => _rate.text.trim().isEmpty ? '0' : rateTyped(_rate.text, most: widget.rules.perDollarMost);

  int? get _typedDays {
    final days = int.tryParse(_days.text.trim());
    return days != null && days >= widget.rules.daysLeast && days <= widget.rules.daysMost ? days : null;
  }

  String? get _rateProblem =>
      _typedRate == null ? 'A number from 0 to ${widget.rules.perDollarMost}, like 1 or 1.5' : null;

  String? get _daysProblem =>
      _typedDays == null ? 'From ${widget.rules.daysLeast} to ${widget.rules.daysMost} days' : null;

  /// What 100 points take off, as typed: an empty box is 0, which is off.
  String? get _typedWorth => _worth.text.trim().isEmpty ? '0' : rateTyped(_worth.text, most: widget.rules.worthMost);

  String? get _worthProblem =>
      _typedWorth == null ? 'An amount from 0 to ${widget.rules.worthMost} dollars, like 5 or 2.50' : null;

  /// A rate with no kind of order to earn it is no rule: the hub says so too.
  bool get _nothingEarns => rateOf(_typedRate ?? '0') > 0 && !_dineIn && !_takeout && !_delivery;

  Future<void> _save() async {
    final rate = _typedRate, days = _typedDays, worth = _typedWorth;
    if (rate == null || days == null || worth == null || _nothingEarns) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final saved = await widget.api.savePoints(
        widget.token,
        PointsChange(
          perDollar: rate,
          dineIn: _dineIn,
          takeout: _takeout,
          delivery: _delivery,
          catering: _catering,
          alcohol: _alcohol,
          days: days,
          // a hub older than spending is not told of it
          worth: widget.rules.spends ? worth : null,
          spendAlcohol: _spendAlcohol,
          spendPin: _spendPin,
          // nor is one older than points on the bill
          onBill: widget.rules.bills ? _onBill : null,
          // nor one older than asking for a number there
          askNumber: widget.rules.asks ? _askNumber : null,
        ),
      );
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = err.status == null
            ? 'The hub is not answering: nothing was saved.'
            : err.detail?['message'] as String? ?? err.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final local = MaterialLocalizations.of(context);
    final rules = widget.rules;
    final rate = _typedRate;
    final earns = rate != null && rateOf(rate) > 0;
    // $20.00 of food at this rate, so the figure means something before it is saved
    final sample = earns ? (rateOf(rate) * 20).floor() : 0;
    final worth = _typedWorth;
    final spends = worth != null && rateOf(worth) > 0;

    Widget earnsOn(String key, String title, bool value, ValueChanged<bool> onChanged, {String? subtitle}) =>
        SwitchListTile(
          key: ValueKey('points-$key'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: value,
          onChanged: (on) => setState(() => onChanged(on)),
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle),
        );

    return AlertDialog(
      title: const Text('Points'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24), // a phone keeps its width
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  'The guest who pays a check earns points on it, once the check is closed: so many a dollar of '
                      'what it came to before tax, charges and tips, less comps and discounts.',
                  rules.spends
                      ? 'Further down: what points are worth when a guest spends them.'
                      : 'Points are counted and shown; this hub cannot spend them yet (update it).',
                ].join(' '),
                key: const ValueKey('points-says'),
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 16), // clear of the box's own label, which stands on its upper edge
              TextField(
                key: const ValueKey('points-rate'),
                controller: _rate,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
                decoration: InputDecoration(
                  labelText: 'Points a dollar',
                  hintText: '0',
                  border: const OutlineInputBorder(),
                  errorText: _rateProblem,
                  helperText: earns
                      ? 'A \$20.00 check earns ${pointsWords(sample)}'
                      : 'Off: nobody earns. Set 1 for one point a dollar',
                  helperMaxLines: 2, // whole on a small phone with large type
                ),
                onChanged: (_) => setState(() => _message = null),
              ),
              const SizedBox(height: 10),
              Text('What earns', style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary)),
              earnsOn('dine-in', 'Tables and bar tabs', _dineIn, (on) => _dineIn = on),
              earnsOn('takeout', 'To-go orders', _takeout, (on) => _takeout = on),
              earnsOn('delivery', 'Deliveries', _delivery, (on) => _delivery = on),
              earnsOn('catering', 'Catering orders', _catering, (on) => _catering = on),
              earnsOn(
                'alcohol',
                'Alcoholic drinks',
                _alcohol,
                (on) => _alcohol = on,
                subtitle: _alcohol
                    ? 'Drinks earn like food'
                    : 'Off: the drinks on a check earn nothing, the food on it does',
              ),
              if (_nothingEarns)
                Text(
                  'Pick at least one kind of order that earns, or set the points a dollar to 0.',
                  key: const ValueKey('points-nothing-earns'),
                  style: TextStyle(color: scheme.error),
                ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('points-days'),
                controller: _days,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'Points last (days)',
                  border: const OutlineInputBorder(),
                  errorText: _daysProblem,
                  helperText: 'From the day of the check. ${rules.daysMost} at most: the guest list reads a year',
                  helperMaxLines: 2,
                ),
                onChanged: (_) => setState(() => _message = null),
              ),
              const SizedBox(height: 10),
              Text(
                [
                  if (rules.from != null)
                    'These rules have counted since ${local.formatShortDate(rules.from!)}'
                        '${rules.by.isEmpty ? '' : ' (${rules.by})'}.',
                  'What you change about earning counts from today: a check of an earlier day keeps what it '
                      'earned. How long points last is one figure for all of them.',
                  if (rules.ever) 'Setting the points a dollar to 0 stops earning; points earned before still count.',
                ].join(' '),
                key: const ValueKey('points-since'),
                style: quiet,
              ),
              for (final was in rules.earlier)
                Text(
                  '${local.formatShortDate(was.from)} to ${local.formatShortDate(was.until)}: '
                  '${was.earning.earns ? rateWords(was.earning.perDollar) : 'off'}',
                  key: ValueKey('points-earlier:${was.from.toIso8601String().substring(0, 10)}'),
                  style: quiet,
                ),
              if (rules.spends) ...[
                const SizedBox(height: 14),
                Text(
                  'Spending points',
                  key: const ValueKey('points-spending'),
                  style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary),
                ),
                const SizedBox(height: 4),
                Text(
                  "The points of the guest whose number is on a check take money off it, as a discount called "
                  'Points: it is on the bill, in the check\'s history and in every report, and no sale is hidden. '
                  'Nobody spends until you set what points are worth.',
                  key: const ValueKey('points-spend-says'),
                  style: quiet,
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const ValueKey('points-worth'),
                  controller: _worth,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
                  decoration: InputDecoration(
                    labelText: 'What 100 points take off',
                    prefixText: '\$ ',
                    hintText: '0',
                    border: const OutlineInputBorder(),
                    errorText: _worthProblem,
                    helperText: !spends
                        ? 'Off: points cannot be spent. Set 5 and 100 points take \$5.00 off'
                        : earns
                        ? 'A guest who spends \$100.00 earns ${pointsWords((rateOf(rate) * 100).floor())}, '
                              'worth ${pointsMoney((rateOf(rate) * 100).floor(), worth)}: '
                              '${backPercent(rate, worth)}% back'
                        : worthWords(worth),
                    helperMaxLines: 3,
                  ),
                  onChanged: (_) => setState(() => _message = null),
                ),
                earnsOn(
                  'spend-alcohol',
                  'Points pay for alcoholic drinks',
                  _spendAlcohol,
                  (on) => _spendAlcohol = on,
                  subtitle: _spendAlcohol
                      ? 'Points take money off drinks like food'
                      : 'Off: points take nothing off the drinks on a check',
                ),
                earnsOn(
                  'spend-pin',
                  "A manager's PIN to spend points",
                  _spendPin,
                  (on) => _spendPin = on,
                  subtitle: _spendPin
                      ? 'Whoever may approve a discount puts in their PIN each time'
                      : "Off: anybody with the check open can spend a guest's points",
                ),
                Text(
                  [
                    'What points are worth counts for the points spent from now: a check that already spends '
                        'points keeps what they took off.',
                    if (rules.spendSince != null)
                      'Last set ${local.formatShortDate(rules.spendSince!)}'
                          '${rules.spendBy.isEmpty ? '' : ' (${rules.spendBy})'}.',
                  ].join(' '),
                  key: const ValueKey('points-spend-since'),
                  style: quiet,
                ),
              ],
              if (rules.bills) ...[
                const SizedBox(height: 14),
                Text(
                  'On the bill',
                  key: const ValueKey('points-bill'),
                  style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary),
                ),
                earnsOn(
                  'on-bill',
                  'Points on the bill',
                  _onBill,
                  (on) => _onBill = on,
                  subtitle: _onBill
                      ? 'The bill says how many points the guest who pays has, what they are worth and what '
                            'the check earns. A count, and no phone number'
                      : "Off: the bill says nothing of a guest's points",
                ),
                if (rules.asks)
                  earnsOn(
                    'ask-number',
                    'Ask for a number on the bill',
                    _askNumber,
                    (on) => _askNumber = on,
                    subtitle: _askNumber
                        ? 'The bill of a check with no guest on it says what the check would earn and asks for a '
                              'phone number. Nothing is earned until a number is on the check'
                        : 'Off: a bill with no guest on it says nothing of points',
                  ),
              ],
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _message!,
                    key: const ValueKey('points-problem'),
                    style: TextStyle(color: scheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('points-save'),
          onPressed: _busy || _typedRate == null || _typedDays == null || _typedWorth == null || _nothingEarns
              ? null
              : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
