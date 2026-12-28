part of '../order_screen.dart';

/// "Paid cash (tendered 20.00)", "Paid elsewhere · sending"; "Paid online" for what the website took. One for
/// one of a split table's checks names it: "Paid cash · check 2", "Paid cash · bag 2".
String _paymentLabel(Payment p, Order order) => [
  paidOnline(p) ? paidOnlineNote : 'Paid ${p.method}${p.tendered != null ? ' (tendered ${p.tendered})' : ''}',
  if (p.check case final number?) '${_checkWord(order, number)} $number',
  if (p.pending) 'sending',
].join(' · ');

/// "check", or "part" and "bag" where check [number] is one: the first word of what it is called.
String _checkWord(Order order, int number) => partName(order, number).split(' ').first.toLowerCase();

/// "Manager comp · on Peking Duck · Mike approved"; for a guest's points, "Points · 50 points · Mike approved".
String _discountLabel(CheckDiscount d, Check check) {
  final on = d.lineId == null ? null : check.line(d.lineId!)?.name;
  return [
    d.name,
    if (on != null) 'on $on',
    if (d.spendsPoints && d.points != null) pointsWords(d.points!),
    if (d.approvedBy != null) '${d.approvedBy} approved',
  ].join(' · ');
}

/// 7.00 -> 7, 6.25 -> 6.25.
String _rate(String pct) {
  final value = double.tryParse(pct);
  if (value == null) return pct;
  return value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toString();
}

/// The Bill button beside the total: a tap prints the guest's bill, a hold picks the printer this screen's
/// bills come out of. Greyed while a bill is on its way.
class _BillButton extends StatelessWidget {
  const _BillButton({required this.onTap, required this.onHold, this.bills = 1, this.tight = false});

  final VoidCallback? onTap;
  final VoidCallback onHold;

  /// How many bills a tap prints: one for each check of a table that pays on several.
  final int bills;

  /// On a narrow check: the word alone, no icon.
  final bool tight;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: bills > 1
          ? 'Print the $bills bills. Hold to pick the printer for this screen'
          : 'Print the bill. Hold to pick the printer for this screen',
      child: OutlinedButton.icon(
        key: const ValueKey('bill'),
        onPressed: onTap,
        onLongPress: onTap == null ? null : onHold,
        icon: tight ? null : const Icon(Icons.receipt_long_outlined, size: 18),
        label: const Text('Bill'),
        style: OutlinedButton.styleFrom(
          // as tall as a finger needs and no taller: the foot of the check is always on the screen
          visualDensity: VisualDensity.standard,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
      ),
    );
  }
}

/// The Labels button beside the total of a to-go order (docs/bag-labels.md): a tap asks how many bags the
/// order went into and prints a label for each. Greyed while they are on their way.
class _LabelsButton extends StatelessWidget {
  const _LabelsButton({required this.onTap, this.tight = false});

  final VoidCallback? onTap;

  /// On a narrow check: the word alone, no icon.
  final bool tight;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Print a label for each bag',
      child: OutlinedButton.icon(
        key: const ValueKey('bag-labels'),
        onPressed: onTap,
        icon: tight ? null : const Icon(Icons.label_outline, size: 18),
        label: const Text('Labels'),
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.standard,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
      ),
    );
  }
}

/// The Pay button beside what is due on a to-go order: takes money and nothing else.
class _PayButton extends StatelessWidget {
  const _PayButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FilledButton.tonal(
      key: const ValueKey('pay'),
      onPressed: onTap,
      style: FilledButton.styleFrom(
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
      child: const Text('Pay'),
    );
  }
}

/// The Split button beside the total: how the table pays. It says how many checks once there are several.
class _SplitButton extends StatelessWidget {
  const _SplitButton({required this.checks, required this.onTap, this.tight = false});

  final int checks;
  final VoidCallback onTap;

  /// On a narrow check: the word alone, no icon.
  final bool tight;

  /// What the button says: how many checks, once there are several.
  static String words(int checks) => checks > 1 ? 'Split $checks' : 'Split';

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: checks > 1 ? 'This table pays on $checks checks' : 'Split the check',
      child: OutlinedButton.icon(
        key: const ValueKey('split'),
        onPressed: onTap,
        icon: tight ? null : const Icon(Icons.call_split, size: 18),
        label: Text(words(checks)),
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.standard,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
      ),
    );
  }
}

/// The total at the foot of the check, with its buttons: Split (how the table pays), Labels on a to-go
/// order (a label for each of its bags) and Bill. The bill is the total on paper, so the buttons stand
/// beside the total and cost no row. They never run off a narrow check: where they do not fit with their
/// icons they are words alone (a small tablet shows the check on a third of its width), and where the words
/// do not fit either they take the row above the total.
class _TotalFoot extends StatelessWidget {
  const _TotalFoot({
    required this.label,
    required this.amount,
    required this.checks,
    required this.onSplit,
    required this.onBill,
    required this.onBillPlace,
    required this.buttons,
    this.labels = false,
    this.onLabels,
  });

  final String label;
  final String amount;
  final int checks;

  /// Null where there is no Split button: a hub older than splitting, a closed check that was never split.
  final VoidCallback? onSplit;
  final VoidCallback? onBill;
  final VoidCallback onBillPlace;

  /// A to-go order: it has the Labels button, which [onLabels] answers (null while labels are printing).
  final bool labels;
  final VoidCallback? onLabels;

  /// False for a check with no dish: nothing to bill, split or label.
  final bool buttons;

  static const _gap = 6.0;
  static const _around = 10.0; // on either side of the buttons, between the label and the amount
  static const _labelRoom = 44.0; // what "Total" needs to stay a word

  @override
  Widget build(BuildContext context) {
    if (!buttons) return _TotalRow(label, amount, strong: true);
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    double wide(String text, TextStyle? style) => (TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout()).width;
    final split = onSplit;
    final words = [if (split != null) _SplitButton.words(checks), if (labels) 'Labels', 'Bill'];
    final written = words.fold(0.0, (sum, word) => sum + wide(word, theme.textTheme.labelLarge));
    // each button: its word, its padding and, with an icon, the icon and the space after it
    final plain = written + words.length * 2 * 12 + (words.length - 1) * _gap;
    final iconed = plain + words.length * (18 + 8);
    final total = wide(amount, theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800));
    // a Wrap, so that three buttons too wide for the check in large type take two rows and never run off it
    Widget row({required bool tight}) => Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: _gap,
      runSpacing: _gap,
      children: [
        if (split != null) _SplitButton(checks: checks, onTap: split, tight: tight),
        if (labels) _LabelsButton(onTap: onLabels, tight: tight),
        _BillButton(onTap: onBill, onHold: onBillPlace, bills: checks, tight: tight),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.maxWidth - total - _labelRoom - 2 * _around;
        if (plain <= room) return _TotalRow(label, amount, strong: true, action: row(tight: iconed > room));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            row(tight: iconed > constraints.maxWidth),
            const SizedBox(height: 6),
            _TotalRow(label, amount, strong: true),
          ],
        );
      },
    );
  }
}

class _TotalRow extends StatelessWidget {
  const _TotalRow(
    this.label,
    this.amount, {
    super.key,
    this.strong = false,
    this.onTap,
    this.action,
    this.offered = false,
    this.warn = false,
  });

  final String label;
  final String amount;
  final bool strong;

  /// Somebody has to see to it: the row in the colour of trouble.
  final bool warn;

  /// A button between the label and the amount (the Bill button on the total).
  final Widget? action;

  /// Set on a discount or charge row: a tap takes it off, or puts on the one that is [offered].
  final VoidCallback? onTap;

  /// The row is not on the check yet, and [amount] is what a tap on it does, in the colour of a button.
  final bool offered;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseStyle = strong
        ? theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
            color: warn ? theme.colorScheme.error : null,
          )
        : theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final row = Row(
      children: [
        if (action == null)
          Expanded(
            child: Text(label, style: baseStyle, maxLines: 1, overflow: TextOverflow.ellipsis),
          )
        else
          // the button right after the label, the amount still at the edge; a narrow check shortens the label
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(label, style: baseStyle, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: action),
              ],
            ),
          ),
        Text(
          amount,
          style: offered
              ? baseStyle?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w700)
              : baseStyle?.copyWith(fontFeatures: PosTheme.tabular),
        ),
        if (onTap != null)
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Icon(
              offered ? Icons.add : Icons.close,
              size: 14,
              color: offered ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
    if (onTap == null) return row;
    return InkWell(
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: row),
    );
  }
}
