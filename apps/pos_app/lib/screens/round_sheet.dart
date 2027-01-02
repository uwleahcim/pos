import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../check_order.dart' show sentWords;
import '../rounds.dart';
import 'bar_note.dart' show wordsWide;
import 'theme.dart';
import 'unbroken_text.dart';

/// What was picked to be had again, how many of each, and whether it goes to the bar at once ([fire]) or waits on
/// the check like any dish just rung in.
class RoundAgain {
  const RoundAgain(this.drinks, {required this.fire});

  final List<(RoundDrink, int)> drinks;
  final bool fire;
}

/// The most of one drink that is had again at a time.
const roundMost = 99;

/// The drinks of a check as they went to the bar (docs/round-again.md), the last round first and picked as it was
/// sent. A tap on a drink is one more of it, the minus is one fewer, and a round further down is picked whole with
/// its own button. Its foot puts what is picked on the check, with or without sending it. Pops the [RoundAgain], or
/// null when nobody picks.
class RoundSheet extends StatefulWidget {
  const RoundSheet({
    super.key,
    required this.rounds,
    required this.nameOf,
    required this.wordsOf,
    required this.alongside,
    required this.nowMs,
    this.soldOut = const {},
  });

  final List<Round> rounds;
  final String Function(Line line) nameOf;

  /// What else there is to a drink, in words: whose seat it is for, its choices and its note.
  final List<String> Function(Line line) wordsOf;

  /// How many more dishes of the check go to the kitchen when these are fired.
  final int Function(List<(RoundDrink, int)> picked) alongside;

  /// What time it is, for how long ago a round was sent.
  final int nowMs;

  /// The sizes and choices that are sold out, by the id each is rung in with ([soldOutOf]): a drink of one is shown,
  /// and not had again.
  final Set<String> soldOut;

  @override
  State<RoundSheet> createState() => _RoundSheetState();
}

class _RoundSheetState extends State<RoundSheet> {
  /// How many of each drink, by [RoundDrink.id]; none of one that is not picked.
  late final _qty = <String, int>{
    for (final round in widget.rounds.take(1))
      for (final drink in _offered(round)) drink.id: drink.qty,
  };

  /// The longest the button that fires may come to say here. Its room is kept for that, and whether the two of the
  /// foot stand side by side is settled by it: they do not change places while the count grows.
  late final _longest = switch (widget.alongside([
    for (final round in widget.rounds)
      for (final drink in round.drinks) (drink, drink.qty),
  ])) {
    0 => 'Add 00 and fire',
    _ => 'Add 00 and fire all 00',
  };

  bool _isOut(RoundDrink drink) => switch (drink.line.request) {
    null => false,
    final request => needsOf(request).any(widget.soldOut.contains),
  };

  Iterable<RoundDrink> _offered(Round round) => round.drinks.where((drink) => !_isOut(drink));

  void _more(RoundDrink drink) => setState(() {
    final now = _qty[drink.id];
    _qty[drink.id] = (now == null ? drink.qty : now + 1).clamp(1, roundMost);
  });

  void _fewer(RoundDrink drink) => setState(() {
    final now = (_qty[drink.id] ?? 0) - 1;
    now > 0 ? _qty[drink.id] = now : _qty.remove(drink.id);
  });

  List<(RoundDrink, int)> get _picked => [
    for (final round in widget.rounds)
      for (final drink in round.drinks)
        if (_qty[drink.id] case final qty?) (drink, qty),
  ];

  void _done({required bool fire}) => Navigator.of(context).pop(RoundAgain(_picked, fire: fire));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          key: const ValueKey('round-sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Same round again', style: theme.textTheme.titleMedium),
            const SizedBox(height: 2),
            Text(
              'Tap again for one more.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [for (final (n, round) in widget.rounds.indexed) _round(context, n, round)],
                ),
              ),
            ),
            const SizedBox(height: 14),
            _foot(context),
          ],
        ),
      ),
    );
  }

  /// One round on a card of its own: when it went, a button that picks all of it or puts it back, and its drinks.
  Widget _round(BuildContext context, int n, Round round) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final offered = _offered(round).toList();
    final whole = offered.every((drink) => _qty.containsKey(drink.id));
    final sent = round.sentMs == null ? 'sent' : sentWords(round.sentMs!, nowMs: widget.nowMs);
    return Material(
      key: ValueKey('round:$n'),
      color: PosColors.of(context).checkPaper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: UnbrokenText(
                      '${sent[0].toUpperCase()}${sent.substring(1)}',
                      style: theme.textTheme.titleSmall?.copyWith(fontFeatures: PosTheme.tabular),
                    ),
                  ),
                ),
                if (offered.length > 1)
                  TextButton(
                    key: ValueKey('round-all:$n'),
                    onPressed: () => setState(() {
                      for (final drink in offered) {
                        whole ? _qty.remove(drink.id) : _qty.putIfAbsent(drink.id, () => drink.qty);
                      }
                    }),
                    child: _Steady(
                      whole ? 'Put back' : 'Pick all',
                      most: 'Put back',
                      alignment: AlignmentDirectional.centerEnd,
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          for (final drink in round.drinks) _drink(context, drink),
        ],
      ),
    );
  }

  /// A drink: lit with how many of it are picked, or with how many were sent while it is not. The room of its minus
  /// is kept from the start, so its name does not step aside when it is picked.
  Widget _drink(BuildContext context, RoundDrink drink) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final picked = _qty[drink.id], out = _isOut(drink);
    final words = widget.wordsOf(drink.line);
    final ink = out ? scheme.onSurfaceVariant : (picked == null ? scheme.onSurface : scheme.onSecondaryContainer);
    final counts = theme.textTheme.bodyMedium?.copyWith(
      color: ink,
      fontWeight: FontWeight.w700,
      fontFeatures: PosTheme.tabular,
    );
    return Semantics(
      button: true,
      enabled: !out,
      // (told how many, and not that it is `selected`: what is, the next tap puts back, and here it is one more)
      value: out ? 'sold out' : (picked == null ? 'not picked' : '$picked picked'),
      child: Ink(
        key: ValueKey('round-drink:${drink.id}'),
        color: picked == null ? null : scheme.secondaryContainer,
        child: InkWell(
          onTap: out ? null : () => _more(drink),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                const SizedBox(width: 14),
                SizedBox(
                  width: wordsWide(context, '00× ', counts),
                  child: Text('${picked ?? drink.qty}×', style: counts),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.nameOf(drink.line),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: ink,
                            fontWeight: FontWeight.w600,
                            decoration: out ? TextDecoration.lineThrough : null,
                          ),
                        ),
                        if (words.isNotEmpty)
                          Text(
                            words.join(' · '),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: picked == null ? scheme.onSurfaceVariant : ink,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  width: 52,
                  child: Center(
                    child: out
                        ? const _SoldOut()
                        : picked == null
                        ? null
                        : IconButton(
                            key: ValueKey('round-fewer:${drink.id}'),
                            tooltip: 'One fewer',
                            icon: const Icon(Icons.remove_circle_outline, size: 22),
                            color: ink,
                            onPressed: () => _fewer(drink),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// What is done with the drinks picked. Firing them sends whatever else waits in their course too, and the button
  /// says so before it is tapped. Side by side, and one under the other where the letters are too large for it.
  Widget _foot(BuildContext context) {
    final picked = _picked;
    final count = picked.fold(0, (n, one) => n + one.$2);
    final others = count == 0 ? 0 : widget.alongside(picked);
    final add = count == 0 ? 'Add' : 'Add $count';
    final fire = others == 0 ? '$add and fire' : '$add and fire all ${count + others}';
    final adds = OutlinedButton(
      key: const ValueKey('round-add'),
      onPressed: count == 0 ? null : () => _done(fire: false),
      child: _Steady(add, most: 'Add 00'),
    );
    final fires = FilledButton(
      key: const ValueKey('round-fire'),
      onPressed: count == 0 ? null : () => _done(fire: true),
      child: _Steady(fire, most: _longest),
    );
    const gap = 12.0;
    final words = Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700);
    final add00 = wordsWide(context, 'Add 00', words) + 2 * 20 + 1; // (with the button's own edges, and a hair)
    final fire00 = wordsWide(context, _longest, words) + 2 * 22 + 1;
    return LayoutBuilder(
      builder: (context, box) {
        final room = box.maxWidth - gap;
        return add00 + fire00 <= room
            ? Row(
                children: [
                  Expanded(child: adds),
                  const SizedBox(width: gap),
                  SizedBox(width: math.max(fire00, room * 3 / 5), child: fires),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [adds, fires],
              );
      },
    );
  }
}

/// The words of a button that change as drinks are picked, in the room of [most], the longest they come to: nothing
/// beside them and nothing under them moves when they do. That room is neither seen nor read out.
class _Steady extends StatelessWidget {
  const _Steady(this.words, {required this.most, this.alignment = Alignment.center});

  final String words;
  final String most;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: alignment,
    children: [
      Visibility(
        visible: false,
        maintainSize: true,
        maintainAnimation: true,
        maintainState: true,
        child: Text(most, textAlign: TextAlign.center),
      ),
      Text(words, textAlign: TextAlign.center),
    ],
  );
}

/// The mark of a size that is sold out, as a choice of the menu has it.
class _SoldOut extends StatelessWidget {
  const _SoldOut();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
      decoration: BoxDecoration(color: theme.colorScheme.errorContainer, borderRadius: BorderRadius.circular(999)),
      child: Text(
        '86',
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onErrorContainer,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
