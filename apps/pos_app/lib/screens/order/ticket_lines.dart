part of '../order_screen.dart';

/// The width of the check's price column: the dish's price, and under it what each choice changes and what
/// a comp took off, all lined up.
const _amountWidth = 60.0;

/// A line's price: what it costs with its choices, or, with a comp or discount on it, that struck through
/// over what it costs now.
class _Price extends StatelessWidget {
  const _Price({required this.total, required this.discount});

  final String? total;
  final String? discount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600, fontFeatures: PosTheme.tabular);
    final total = this.total;
    final off = discount == null ? 0 : cents(discount!);
    if (total == null || off == 0) {
      return Text(total ?? '', textAlign: TextAlign.end, maxLines: 1, style: style);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          total,
          maxLines: 1,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            decoration: TextDecoration.lineThrough,
            fontFeatures: PosTheme.tabular,
          ),
        ),
        Text(money(cents(total) - off), maxLines: 1, style: style),
      ],
    );
  }
}

/// A line under a dish on the check: one of its choices and what it changes ("+0.50"), a comp or discount
/// on it and what it took off ("(30.00)"), or its state ("not sent yet", a kitchen note). A choice on a
/// choice that is a dish (the sauce on a roll of the maki combination) sits one step further in.
class _SubLine extends StatelessWidget {
  const _SubLine(this.label, {super.key, this.amount, this.depth = 0, this.alert = false, this.good = false});

  final String label;
  final String? amount;
  final int depth;

  /// A warning (a dish that contains what the guest is allergic to): red and bold.
  final bool alert;

  /// Good news that asks for a hand (the kitchen has the dish ready): green and bold.
  final bool good;

  /// How far each level of choices moves in.
  static const indent = 12.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = alert
        ? theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error, fontWeight: FontWeight.w700)
        : good
        ? theme.textTheme.bodySmall?.copyWith(color: PosColors.of(context).firedText, fontWeight: FontWeight.w700)
        : theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final amount = this.amount;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(left: depth * indent),
            child: Text(label, style: style),
          ),
        ),
        if (amount != null && amount.isNotEmpty)
          SizedBox(
            width: _amountWidth,
            child: Text(
              amount,
              textAlign: TextAlign.end,
              maxLines: 1,
              style: style?.copyWith(fontFeatures: PosTheme.tabular),
            ),
          ),
      ],
    );
  }
}

/// A tap target that also answers holding it down, which an [IconButton] does not.
class _Hold extends StatelessWidget {
  const _Hold({super.key, required this.tooltip, required this.onTap, required this.onLongPress, required this.child});

  final String tooltip;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (onTap == null && onLongPress == null) return child;
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(seconds: 1),
      child: InkResponse(onTap: onTap, onLongPress: onLongPress, radius: 24, child: child),
    );
  }
}

/// A course on the check: its name and state, or the name alone, dimmed, while nothing is under it (a
/// line can be dragged there). Once the kitchen has dishes of it, it says when the first of them went,
/// before the state: "sent 18:42", and on an open check ([minute], the time it is now) how long ago.
///
/// A heading the next dish can go under is tapped to pick it ([onPick]): a course of a table's check, a bag
/// of a to-go order (docs/bags.md). It does what the course's or the bag's chip over the menu does, and the
/// one that is picked ([picked]) is filled in the way that chip is, so the check says where the next dish
/// lands, on a phone too, where the chips are on the other tab.
class _CourseHeader extends StatelessWidget {
  const _CourseHeader({
    super.key,
    this.id = '',
    required this.name,
    required this.state,
    this.sentMs,
    this.minute,
    this.picked = false,
    this.onPick,
    this.pickTip,
    this.onName,
    this.named = false,
    this.finger = false,
  });
  final String id;
  final String name;
  final String state;
  final int? sentMs;
  final ValueListenable<int>? minute;

  /// The next dish goes under this heading: it is filled in, with a bar down its left edge.
  final bool picked;

  /// The heading tapped: the next dish goes under it. Null for a heading that cannot be picked (a course
  /// the location no longer serves, the dishes in no bag, a closed check, a dish in hand).
  final VoidCallback? onPick;

  /// What a tap does, for a pointer that rests on the heading.
  final String? pickTip;

  /// For a bag's heading on a to-go order (docs/bags.md): the pencil at its end asks what the bag is
  /// called; [named] is whether it has a name already. The rest of the heading picks the bag.
  final VoidCallback? onName;
  final bool named;

  /// A bag's heading is as tall as a finger needs ([fingerSize]), with its pencil or without it (the dishes
  /// in no bag, a closed order, a dish in hand), so the pencil is a whole thing to touch and no heading is
  /// shorter than another (docs/how-much-fits.md, "What a finger needs").
  final bool finger;

  /// What a finger needs of a button, each way.
  static const fingerSize = 44.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final posColors = PosColors.of(context);
    final fired = state == 'fired';
    final empty = state.isEmpty;
    final badgeBg = fired ? posColors.fired : posColors.waiting;
    final badgeFg = fired ? posColors.firedText : posColors.waitingText;
    final badgeBorder = fired ? posColors.firedBorder : posColors.waitingBorder;
    final sentMs = this.sentMs;
    final minute = this.minute;
    // the colours of a picked chip on the bar over the menu, which says the same thing
    final ink = picked ? scheme.onPrimaryContainer : null;
    final quiet = picked ? scheme.onPrimaryContainer : scheme.onSurfaceVariant;
    // in the type of the words under a dish ("not sent yet"), which it reads along with
    Widget sentText(String words) => Text(
      words,
      key: ValueKey('course-sent:$id'),
      style: theme.textTheme.bodySmall?.copyWith(color: quiet, fontFeatures: PosTheme.tabular),
    );
    final header = Material(
      color: picked ? scheme.primaryContainer : posColors.checkHeader,
      child: InkWell(
        onTap: onPick,
        child: Stack(
          children: [
            Container(
              decoration: BoxDecoration(
                border: Border.symmetric(horizontal: BorderSide(color: scheme.outlineVariant, width: 0.7)),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  // The name, and beside it when the course went. Where the check is too narrow for both on
                  // one line (a phone, a long name, large type) the time goes under the name, whole and no
                  // smaller.
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: empty && !picked ? scheme.onSurfaceVariant : ink,
                            ),
                          ),
                          if (sentMs != null && !empty)
                            if (minute != null)
                              ValueListenableBuilder<int>(
                                valueListenable: minute,
                                builder: (context, now, _) => sentText(sentWords(sentMs, nowMs: now)),
                              )
                            else
                              sentText(sentWords(sentMs)),
                        ],
                      ),
                    ),
                  ),
                  // a bag's heading takes a name: the pencil asks for it, a button of its own as tall as the
                  // heading and as large as a finger needs, at its end, out of the way of a finger that picks
                  // the bag by its name
                  if (onName != null)
                    Semantics(
                      container: true,
                      button: true,
                      child: Tooltip(
                        message: named ? 'Change what this bag is called' : 'Give this bag a name',
                        waitDuration: const Duration(seconds: 1),
                        child: InkResponse(
                          key: ValueKey('name-$id'),
                          onTap: onName,
                          radius: fingerSize / 2,
                          child: SizedBox(
                            width: fingerSize,
                            height: fingerSize,
                            child: Icon(
                              Icons.edit_outlined,
                              size: 16,
                              color: quiet,
                              semanticLabel: named ? 'rename the bag' : 'name the bag',
                            ),
                          ),
                        ),
                      ),
                    ),
                  // (a bag's heading is as tall without its pencil)
                  SizedBox(width: 8, height: finger ? fingerSize : 0),
                  if (empty)
                    const SizedBox(height: 20) // the row keeps the height of the state it will show
                  else
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: badgeBorder.withValues(alpha: 0.5)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            fired ? Icons.local_fire_department : Icons.pause_circle_outline,
                            size: 14,
                            color: badgeFg,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            state,
                            style: theme.textTheme.labelSmall?.copyWith(color: badgeFg, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            // told by more than its colour: a bar down the left edge of the heading that is picked
            if (picked)
              Positioned(
                key: ValueKey('picked-$id'),
                left: 0,
                top: 0,
                bottom: 0,
                width: 4,
                child: ColoredBox(color: scheme.primary),
              ),
          ],
        ),
      ),
    );
    final tip = pickTip;
    // a button that says whether it is the one picked, to a screen reader too
    return Semantics(
      container: true,
      button: onPick != null,
      selected: onPick != null || picked ? picked : null,
      child: onPick == null || tip == null
          ? header
          : Tooltip(message: tip, waitDuration: const Duration(seconds: 1), child: header),
    );
  }
}

/// What goes in the bag of a to-go order besides the food, over the totals: the answer to the question
/// asked before sending. A tap asks it again.
class _BagRow extends StatelessWidget {
  const _BagRow({super.key, required this.items, this.onTap});

  final List<BagItem> items;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final grey = theme.colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2, right: 6),
              child: Icon(Icons.shopping_bag_outlined, size: 16, color: grey),
            ),
            Expanded(
              child: Text(
                'In the bag: ${bagWords(items)}',
                style: theme.textTheme.bodyMedium?.copyWith(color: grey),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (onTap != null)
              Padding(
                padding: const EdgeInsets.only(left: 6, top: 2),
                child: Icon(Icons.edit_outlined, size: 14, color: grey),
              ),
          ],
        ),
      ),
    );
  }
}
