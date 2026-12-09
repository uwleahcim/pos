import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../cent_rounding.dart';
import '../money.dart';
import 'compact.dart';

/// How the location rounds an amount that falls between two cents (docs/rounding.md): a manager picks one
/// of the hub's rules. Each rule stands with what it makes of the same few amounts, and of an amount
/// somebody types to try them, so that the choice is made on numbers and not on a name.
///
/// Saved on the hub. Every order opened afterwards rounds by the rule; a check that is already open keeps
/// the one it was opened under.
class CentRoundingDialog extends StatefulWidget {
  const CentRoundingDialog({super.key, required this.api, required this.token, required this.rounding});

  final PosApi api;
  final String token;
  final CentRounding rounding;

  /// One line on the rule, for the row that opens this: its name and what it makes of half a cent.
  static String summary(CentRounding? rounding) {
    if (rounding == null) return 'The hub has not answered about rounding (an older hub: update it)';
    final rule = rounding.rule;
    final half = [for (final amount in centExamples.take(2)) '$amount is ${triedAmount(amount)!.by(rule)}'];
    return '${centRuleName(rule)}: ${half.join(', ')}';
  }

  @override
  State<CentRoundingDialog> createState() => _CentRoundingDialogState();
}

class _CentRoundingDialogState extends State<CentRoundingDialog> {
  late CentRule _rule = widget.rounding.rule;
  final _try = TextEditingController();
  String? _message;
  bool _busy = false;

  @override
  void dispose() {
    _try.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final saved = await widget.api.saveCentRounding(widget.token, _rule);
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (err) {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = err.detail?['message'] as String? ?? err.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final typed = _try.text.trim();
    final tried = triedAmount(typed);
    return AlertDialog(
      title: const Text('Rounding to the cent'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24), // a phone keeps its width
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      content: SizedBox(
        width: adaptiveDialogWidth(context, compactWidth: 360, mediumWidth: 520, expandedWidth: 600),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Which cent an amount becomes when it falls between two: a percentage off, a percentage '
                'charged, the sales tax, the tips a bill suggests. Orders opened from now on go by the rule '
                'picked here. A check that is already open keeps the rule it was opened under.',
                style: small,
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('cent-try'),
                controller: _try,
                keyboardType: TextInputType.text,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  isDense: true,
                  labelText: 'Try an amount of your own',
                  hintText: '12.345, or 6.25% of 10.00',
                  helperText: tried == null ? 'An amount, or a percentage of one' : null,
                  errorText: typed.isNotEmpty && tried == null ? 'That is no amount' : null,
                  suffixIcon: typed.isEmpty
                      ? null
                      : IconButton(
                          key: const ValueKey('cent-try-clear'),
                          tooltip: 'Clear',
                          icon: const Icon(Icons.clear),
                          onPressed: () => setState(_try.clear),
                        ),
                ),
              ),
              if (tried != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '${tried.words}. Each rule below says which cent that is.',
                    key: const ValueKey('cent-tried'),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              const SizedBox(height: 4),
              for (final rule in widget.rounding.known)
                _RuleRow(
                  rule: rule,
                  picked: rule == _rule,
                  standard: rule == widget.rounding.standard,
                  tried: tried,
                  onTap: _busy ? null : () => setState(() => _rule = rule),
                ),
              const SizedBox(height: 8),
              Text(
                'Above zero, Half up and Half away from zero come to the same cent, and so do Half down and '
                'Half toward zero. They part only below zero, and nothing worked out on a check is below zero.',
                style: small,
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1, right: 6),
                    child: Icon(Icons.info_outline, size: 16, color: scheme.onSurfaceVariant),
                  ),
                  Expanded(
                    child: Text(
                      'The sales tax is rounded by this rule too. A state may say how its tax is rounded: ask '
                      'your accountant before you change this.',
                      key: const ValueKey('cent-tax-caution'),
                      style: small,
                    ),
                  ),
                ],
              ),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(_message!, style: TextStyle(color: scheme.error)),
                ),
              const SizedBox(height: 4),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('cent-save'),
          onPressed: _busy || _rule == widget.rounding.rule ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// One rule to pick: its name, what it does in a line, what it makes of the amounts every rule is shown
/// on, and, where somebody typed an amount to try, what it makes of that.
class _RuleRow extends StatelessWidget {
  const _RuleRow({
    required this.rule,
    required this.picked,
    required this.standard,
    required this.tried,
    required this.onTap,
  });

  final CentRule rule;
  final bool picked;
  final bool standard;
  final TriedAmount? tried;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final made = tried?.by(rule);
    return ListTile(
      key: ValueKey('cent-rule:${rule.id}'),
      contentPadding: EdgeInsets.zero,
      selected: picked,
      leading: Icon(picked ? Icons.radio_button_checked : Icons.radio_button_unchecked),
      title: Text(standard ? '${centRuleName(rule)} (as it has been until now)' : centRuleName(rule)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(centRuleAbout(rule)),
          const SizedBox(height: 2),
          Wrap(
            key: ValueKey('cent-examples:${rule.id}'),
            spacing: 12,
            children: [
              for (final amount in centExamples) _Example(amount: amount, made: triedAmount(amount)!.by(rule)),
            ],
          ),
        ],
      ),
      trailing: made == null
          ? null
          : Text(
              made,
              key: ValueKey('cent-made:${rule.id}'),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
      onTap: onTap,
    );
  }
}

/// One amount and the cent a rule makes of it, with an arrow between: "2.345 → 2.35". The arrow is an icon
/// and no letter, so it shows whatever letters the device's font has; read aloud it is "2.345 is 2.35".
class _Example extends StatelessWidget {
  const _Example({required this.amount, required this.made});

  final String amount;
  final String made;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: amount),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Icon(
                Icons.arrow_right_alt,
                size: MediaQuery.textScalerOf(context).scale(14),
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          TextSpan(
            text: made,
            style: TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w600),
          ),
        ],
      ),
      semanticsLabel: '$amount is $made',
      style: theme.textTheme.bodySmall?.copyWith(
        color: scheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}
