import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../points.dart';
import 'compact.dart';

/// Spending a guest's points on the check (docs/points.md, "Spending points"): the points of the guest
/// whose number is on the check take money off it, as a discount. The box says whose points, how many they
/// have, what they are worth and the most this check takes, as the hub said it ([offer]); whoever has the
/// check open says how many to spend, the most to start with. It pops that count: the screen then asks for
/// a manager's PIN where the owner wants one, and the hub says what the points take off.
///
/// Where nothing can be spent (no number on the check, no points, a check of drinks alone, points on it
/// already) the box says why, and has nothing to tap but Close.
///
/// A free dish (docs/points.md, "A free dish for points"): where the owner listed dishes to be had for
/// points, the box lists the ones on this check above the rest, each with what it costs and a button that
/// trades the guest's points for it. It pops that dish ([RewardLine]): the screen asks for the manager's
/// PIN the same way, and the hub puts the discount on the dish. A dish the guest is short of says by how
/// many; where the check has none of the list on it, the box says what is to be had.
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

  /// An amount as the hub writes it ("3.25"), with its dollar sign.
  static String _money(String amount) => '\$$amount';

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
    final dishes = offer.rewards;
    final has = offer.points ?? dishes.points;
    // where points are worth no money and a dish can be had for them, "cannot be spent yet" says too much
    final why = offer.why == 'off' && dishes.on ? null : offer.whyWords;
    final noDish = dishes.whyWords;
    // one reason for both is said once
    final sameWhy = noDish != null && why != null && dishes.why == offer.why;
    final typed = _typed ?? 0;
    final problem = _problem;
    return AlertDialog(
      title: const Text('Spend points'),
      insetPadding: boxInset(context), // a phone keeps its width
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (has != null && offer.guest)
                Text(
                  ['$who has ${pointsWords(has)}.', if (offer.spend.on) '${worthWords(offer.spend.worth)}.'].join(' '),
                  key: const ValueKey('spend-has'),
                  style: theme.textTheme.bodyMedium,
                ),
              if (dishes.on) ...[
                SizedBox(height: has != null && offer.guest ? 12 : 0),
                Text(
                  'A free dish',
                  key: const ValueKey('spend-dishes'),
                  style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary),
                ),
                for (final dish in dishes.lines)
                  Padding(
                    key: ValueKey('spend-dish:${dish.lineId}'),
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(dish.name, style: theme.textTheme.bodyMedium),
                              Text(
                                dish.can
                                    ? '${pointsWords(dish.points)} · ${_money(dish.amount)} off'
                                    : '${pointsWords(dish.points)} · ${pointsWords(dish.short)} short',
                                style: quiet,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          key: ValueKey('spend-dish-go:${dish.lineId}'),
                          onPressed: dish.can ? () => Navigator.of(context).pop(dish) : null,
                          child: const Text('Trade'),
                        ),
                      ],
                    ),
                  ),
                for (final dish in dishes.had)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '${dish.name}: had for ${pointsWords(dish.points)}. To take it back, tap its Points row '
                      'on the check.',
                      key: ValueKey('spend-dish-had:${dish.lineId}'),
                      style: quiet,
                    ),
                  ),
                if (noDish != null && !sameWhy)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(noDish, key: const ValueKey('spend-dish-why'), style: theme.textTheme.bodyMedium),
                  ),
                if (dishes.lines.isEmpty && dishes.listed.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'To be had: ${dishes.listedWords()}.',
                      key: const ValueKey('spend-dish-listed'),
                      style: quiet,
                    ),
                  ),
                if (dishes.lines.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      [
                        'One trade is one of the dish. It goes on the check as a discount called Points on that '
                            'dish.',
                        if (dishes.pin) 'A manager puts in their PIN next.',
                      ].join(' '),
                      key: const ValueKey('spend-dish-says'),
                      style: quiet,
                    ),
                  ),
                if (offer.spend.on) ...[
                  const SizedBox(height: 14),
                  Text(
                    'Money off the check',
                    key: const ValueKey('spend-money'),
                    style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary),
                  ),
                  const SizedBox(height: 4),
                ],
              ],
              if (why != null)
                Padding(
                  padding: EdgeInsets.only(top: has != null && offer.guest && !dishes.on ? 10 : 0),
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
                  // with a dish to trade above it, the keyboard waits for a tap: it would cover the dishes
                  autofocus: dishes.lines.isEmpty,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'Points to spend',
                    border: const OutlineInputBorder(),
                    errorText: _points.text.trim().isEmpty ? null : problem,
                    // (an empty line while the box is empty: the first digit brings words into it, and the
                    // buttons under the box stay where they are; docs/nothing-shifts.md, "Under a box")
                    helperText: problem == null ? 'Takes ${offer.takesWords(typed)} off the check' : ' ',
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
          child: Text(offer.can || dishes.lines.any((dish) => dish.can) ? 'Cancel' : 'Close'),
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
