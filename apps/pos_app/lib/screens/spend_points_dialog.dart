import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../points.dart';

/// Spending a guest's points on the check (docs/points.md, "Spending points"): the points of the guest
/// whose number is on the check take money off it, as a discount. The box says whose points, how many they
/// have, what they are worth and the most this check takes, as the hub said it ([offer]); whoever has the
/// check open says how many to spend, the most to start with. It pops that count: the screen then asks for
/// a manager's PIN where the owner wants one, and the hub says what the points take off.
///
/// Where nothing can be spent (no number on the check, no points, a check of drinks alone, points on it
/// already) the box says why, and has nothing to tap but Close.
class SpendPointsDialog extends StatefulWidget {
  const SpendPointsDialog({super.key, required this.offer, this.guest = ''});

  final SpendOffer offer;

  /// What the guest is called, where the screen knows; empty says "This guest".
  final String guest;

  @override
  State<SpendPointsDialog> createState() => _SpendPointsDialogState();
}

class _SpendPointsDialogState extends State<SpendPointsDialog> {
  late final _points = TextEditingController(text: widget.offer.can ? '${widget.offer.mostPoints}' : '');

  @override
  void dispose() {
    _points.dispose();
    super.dispose();
  }

  int? get _typed => int.tryParse(_points.text.trim());

  /// Why Spend is off, or null where the count typed can be spent.
  String? get _problem {
    final typed = _typed;
    if (typed == null || typed <= 0) return 'Say how many points';
    if (typed > widget.offer.mostPoints) return 'At most ${pointsWords(widget.offer.mostPoints)} on this check';
    if (pointsCents(typed, widget.offer.spend.worth) <= 0) return 'Too few to take a cent off';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final offer = widget.offer;
    final who = widget.guest.trim().isEmpty ? 'This guest' : widget.guest.trim();
    final has = offer.points;
    final why = offer.whyWords;
    final typed = _typed ?? 0;
    final problem = _problem;
    return AlertDialog(
      title: const Text('Spend points'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24), // a phone keeps its width
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (has != null && offer.guest)
                Text(
                  '$who has ${pointsWords(has)}. ${worthWords(offer.spend.worth)}.',
                  key: const ValueKey('spend-has'),
                  style: theme.textTheme.bodyMedium,
                ),
              if (why != null)
                Padding(
                  padding: EdgeInsets.only(top: has != null && offer.guest ? 10 : 0),
                  child: Text(why, key: const ValueKey('spend-why'), style: theme.textTheme.bodyMedium),
                ),
              if (offer.can) ...[
                const SizedBox(height: 6),
                Text(
                  [
                    'This check takes up to ${pointsWords(offer.mostPoints)}: \$${offer.mostAmount} off.',
                    if (!offer.spend.alcohol) 'Nothing comes off alcoholic drinks.',
                  ].join(' '),
                  key: const ValueKey('spend-most'),
                  style: quiet,
                ),
                const SizedBox(height: 16), // clear of the box's own label, which stands on its upper edge
                TextField(
                  key: const ValueKey('spend-points'),
                  controller: _points,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'Points to spend',
                    border: const OutlineInputBorder(),
                    errorText: _points.text.trim().isEmpty ? null : problem,
                    helperText: problem == null ? 'Takes ${offer.takesWords(typed)} off the check' : null,
                    helperMaxLines: 2,
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) {
                    if (_problem == null) Navigator.of(context).pop(_typed);
                  },
                ),
                const SizedBox(height: 8),
                Text(
                  [
                    'It goes on the check as a discount called Points. Take it off again and the points are '
                        'the guest\'s again.',
                    if (offer.spend.pin) 'A manager puts in their PIN next.',
                  ].join(' '),
                  key: const ValueKey('spend-says'),
                  style: quiet,
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('spend-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(offer.can ? 'Cancel' : 'Close'),
        ),
        if (offer.can)
          FilledButton(
            key: const ValueKey('spend-go'),
            onPressed: problem == null ? () => Navigator.of(context).pop(_typed) : null,
            child: Text(offer.spend.pin ? 'Manager PIN' : 'Spend'),
          ),
      ],
    );
  }
}
