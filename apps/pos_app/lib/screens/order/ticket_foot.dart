part of '../order_screen.dart';

/// "Paid cash (tendered 20.00)", "Paid elsewhere · sending"; "Paid online" for what the website took. One for
/// one of a split table's checks names it: "Paid cash · check 2", "Paid cash · bag 2".
String _paymentLabel(Payment p, Order order) => [
  paidOnline(p) ? paidOnlineNote : 'Paid ${p.method}${p.tendered != null ? ' (tendered ${grouped(p.tendered!)})' : ''}',
  if (p.check case final number?) '${_checkWord(order, number)} $number',
  if (p.pending) 'sending',
].join(' · ');

/// "check", or "part" and "bag" where check [number] is one: the first word of what it is called.
String _checkWord(Order order, int number) => partName(order, number).split(' ').first.toLowerCase();

/// "Manager comp · on Peking Duck · Mike approved"; for a guest's points, "Points · 50 points · Mike approved". Then the
/// same with less of it, for a narrow check: without who approved it, and its name alone.
List<String> _discountForms(CheckDiscount d, Check check) {
  final on = d.lineId == null ? null : check.line(d.lineId!)?.name;
  final what = [
    d.name,
    if (on != null) 'on $on',
    if (d.spendsPoints && d.points != null) pointsWords(d.points!),
  ].join(' · ');
  return [if (d.approvedBy case final by?) '$what · $by approved', what, d.name];
}

/// 7.00 -> 7, 6.25 -> 6.25.
String _rate(String pct) {
  final value = double.tryParse(pct);
  if (value == null) return pct;
  return value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toString();
}

/// The dishes of a check, and under them what it comes to, from the top: what came off it and what went on, with the
/// tax ([sums]), the [total] with its buttons, what was [paid], and what is [due].
///
/// Where all of that would leave the dishes too little room (a phone on its side, a small phone with large type, a
/// check that many paid a part of), [sums] and [paid] stand at the end of the dishes and scroll with them. The total,
/// its buttons and what is due stay in view everywhere (docs/how-much-fits.md, "Under the dishes of a check").
class _DishesAndFoot extends StatelessWidget {
  const _DishesAndFoot({required this.dishes, this.sums = const [], this.total, this.paid = const [], this.due});

  /// The list of the dishes, with what stands at its end (null for nothing).
  final Widget Function(Widget? end) dishes;
  final List<_FootRow> sums;

  /// Null for a check that nothing has priced yet: its dishes stand alone.
  final _FootRow? total;
  final List<_FootRow> paid;
  final _FootRow? due;

  /// How much of the pane the dishes keep: three of them with nothing said under them.
  static const _least = 150.0;

  static const _border = 1.5;
  static const _side = 14.0; // where the headings and the counts of the dishes begin, and their bins end
  static const _inside = EdgeInsets.fromLTRB(_side, 10, _side, 14);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final looks = BoxDecoration(
      color: PosColors.of(context).checkFooter,
      border: Border(
        top: BorderSide(color: scheme.outlineVariant, width: _border),
      ),
    );
    Widget pane({Widget? end, List<Widget>? foot, EdgeInsets inside = _inside}) => CustomMultiChildLayout(
      delegate: _OverItsFoot(),
      children: [
        LayoutId(id: _Pane.dishes, child: dishes(end)),
        if (foot != null)
          LayoutId(
            id: _Pane.foot,
            // (of a foot taller than the pane, as a keyboard leaves one, the last of it is what is seen)
            child: UnconstrainedBox(
              constrainedAxis: Axis.horizontal,
              alignment: Alignment.bottomCenter,
              clipBehavior: Clip.hardEdge,
              child: Container(
                key: const ValueKey('check-foot'),
                decoration: looks,
                padding: inside,
                child: Column(children: foot),
              ),
            ),
          ),
      ],
    );
    final total = this.total;
    if (total == null) return LayoutBuilder(builder: (_, _) => pane());
    final all = [...sums, const _FootGap.line(), total, ...paid, ?due];
    // Each is made once for all the frames in which a keyboard rises, and so is what the rows take.
    double? wide;
    var tall = 0.0;
    Widget? whole, low;
    return LayoutBuilder(
      builder: (_, room) {
        if (wide != room.maxWidth) {
          wide = room.maxWidth;
          tall = _border + _inside.vertical;
          for (final row in all) {
            tall += row.tall(context, room.maxWidth - _inside.horizontal);
          }
        }
        if (room.maxHeight - tall >= _least) return whole ??= pane(foot: all);
        const slim = EdgeInsets.fromLTRB(_side, 8, _side, 8);
        return low ??= pane(
          end: Container(
            key: const ValueKey('check-end'),
            decoration: looks,
            padding: slim,
            child: Column(children: [...sums, if (paid.isNotEmpty) const _FootGap.line(), ...paid]),
          ),
          foot: [total, ?due],
          inside: slim,
        );
      },
    );
  }
}

enum _Pane { dishes, foot }

/// The foot takes what it needs, and never more than there is; the dishes have the rest.
class _OverItsFoot extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    var foot = 0.0;
    if (hasChild(_Pane.foot)) {
      final most = BoxConstraints(minWidth: size.width, maxWidth: size.width, maxHeight: size.height);
      foot = layoutChild(_Pane.foot, most).height;
      positionChild(_Pane.foot, Offset(0, size.height - foot));
    }
    layoutChild(_Pane.dishes, BoxConstraints.tight(Size(size.width, size.height - foot)));
    positionChild(_Pane.dishes, Offset.zero);
  }

  @override
  bool shouldRelayout(_OverItsFoot old) => false;
}

/// A row under the dishes of a check. It says how tall it will be before it is placed: what has no room there stands
/// at the end of the dishes ([_DishesAndFoot]).
abstract class _FootRow extends StatelessWidget {
  const _FootRow({super.key});

  /// How tall the row is where it is [wide].
  double tall(BuildContext context, double wide);
}

/// A little room between two rows, or ([_FootGap.line]) a line between what comes together and what it comes to.
class _FootGap extends _FootRow {
  const _FootGap(this._high) : _line = false;
  const _FootGap.line() : _high = 13, _line = true;

  final double _high;
  final bool _line;

  @override
  double tall(BuildContext context, double wide) => _high;

  @override
  Widget build(BuildContext context) => SizedBox(height: _high, child: _line ? const Divider(height: 1) : null);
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
          minimumSize: const Size(0, _TotalFoot.buttonTall),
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
          minimumSize: const Size(0, _TotalFoot.buttonTall),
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

  static const tall = 38.0;

  @override
  Widget build(BuildContext context) {
    return FilledButton.tonal(
      key: const ValueKey('pay'),
      onPressed: onTap,
      style: FilledButton.styleFrom(
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: const Size(0, tall),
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
          minimumSize: const Size(0, _TotalFoot.buttonTall),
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
class _TotalFoot extends _FootRow {
  const _TotalFoot({
    required this.updating,
    required this.amount,
    required this.checks,
    required this.onSplit,
    required this.onBill,
    required this.onBillPlace,
    required this.buttons,
    this.labels = false,
    this.onLabels,
    this.followed = false,
  });

  /// The total is this device's own, until a hub has priced the check.
  final bool updating;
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

  /// Something stands under it (what was paid, what is due), and stays clear of it.
  final bool followed;

  static const _updating = 'updating';
  static const buttonTall = 42.0;
  static const _gap = 6.0;
  static const _around = 10.0; // on either side of the buttons, between the label and the amount

  _TotalRow get _line => _TotalRow(updating ? 'Total (updating)' : 'Total', amount, strong: true);

  /// How the buttons stand where the row is [wide]: beside the total or over it, with their icons or as words alone,
  /// and on how many rows.
  ({bool beside, bool tight, int rows}) _stand(BuildContext context, double wide) {
    final theme = Theme.of(context);
    final words = [if (onSplit != null) _SplitButton.words(checks), if (labels) 'Labels', 'Bill'];
    final written = words.fold(0.0, (sum, word) => sum + wordsWide(context, word, theme.textTheme.labelLarge));
    // each button: its word, its padding and, with an icon, the icon and the space after it
    final plain = written + words.length * 2 * 12 + (words.length - 1) * _gap;
    final iconed = plain + words.length * (18 + 8);
    final strong = _strong(theme);
    final label = _TotalRow.labelWide(context, 'Total', strong, _updating);
    final room = wide - wordsWide(context, grouped(amount), strong) - label - 2 * _around;
    if (plain <= room) return (beside: true, tight: iconed > room, rows: 1);
    return (beside: false, tight: iconed > wide, rows: plain > wide ? 2 : 1);
  }

  /// What stays free under it: a little, and what the small word hangs out under the buttons with large type.
  double _under(BuildContext context, {bool beside = false}) => !followed
      ? 0
      : 4 + (beside ? _TotalRow.hangsOut(context, _updating, _strong(Theme.of(context)), from: buttonTall) : 0);

  static TextStyle? _strong(ThemeData theme) => theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800);

  @override
  double tall(BuildContext context, double wide) {
    final line = _line.tall(context, wide);
    if (!buttons) return line + _under(context);
    final stand = _stand(context, wide);
    final under = _under(context, beside: stand.beside);
    return under + (stand.beside ? math.max(buttonTall, line) : stand.rows * (buttonTall + _gap) + line);
  }

  @override
  Widget build(BuildContext context) {
    if (!buttons) {
      return Padding(
        padding: EdgeInsets.only(bottom: _under(context)),
        child: _line,
      );
    }
    final split = onSplit;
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
        final stand = _stand(context, constraints.maxWidth);
        return Padding(
          padding: EdgeInsets.only(bottom: _under(context, beside: stand.beside)),
          child: stand.beside
              ? _TotalRow(
                  'Total',
                  amount,
                  strong: true,
                  under: _updating,
                  hangs: updating,
                  action: row(tight: stand.tight),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    row(tight: stand.tight),
                    const SizedBox(height: _gap),
                    _line,
                  ],
                ),
        );
      },
    );
  }
}

class _TotalRow extends _FootRow {
  const _TotalRow(
    this.label,
    this.amount, {
    super.key,
    this.shorter = const [],
    this.strong = false,
    this.onTap,
    this.action,
    this.under,
    this.hangs = false,
    this.offered = false,
    this.warn = false,
  });

  final String label;

  /// The same with less of it, for a check on which [label] takes more than two lines: the longest that does not.
  final List<String> shorter;

  /// A small word that hangs from the label while it [hangs]. Its room is kept all the time, so that nothing moves as
  /// it comes and goes. Only beside an [action], which is taller than the label.
  final String? under;
  final bool hangs;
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

  static const _apart = 8.0; // a long label stays clear of the amount
  static const _cross = 6.0 + 14.0; // what the cross takes (or the plus), with the room before it

  /// The most lines a label takes: a church's whole name on a small phone in large type.
  static const _lines = 3;

  TextStyle? _style(ThemeData theme) => strong
      ? theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: warn ? theme.colorScheme.error : null)
      : theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);

  static TextStyle? _small(ThemeData theme) =>
      theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.1);

  /// How far under the top of the label the small word begins.
  static double _down(BuildContext context) => MediaQuery.textScalerOf(context).scale(21);

  /// How wide a label is that the small word [under] may hang from: as wide as the wider of the two.
  static double labelWide(BuildContext context, String label, TextStyle? style, String under) =>
      columnWide(context, [under], _small(Theme.of(context)), least: columnWide(context, [label], style));

  /// How far the small word hangs out under a row [from] high, the label in its middle.
  static double hangsOut(BuildContext context, String under, TextStyle? style, {required double from}) {
    final label = wordsSize(context, under, style).height;
    final word = wordsSize(context, under, _small(Theme.of(context))).height;
    return math.max(0, (from - label) / 2 + _down(context) + word - from);
  }

  TextStyle? _sumStyle(ThemeData theme, TextStyle? style) => offered
      ? style?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w700)
      : style?.copyWith(fontFeatures: PosTheme.tabular);

  /// What the label says where the row is [wide], and how wide it may be.
  (String, double) _said(BuildContext context, TextStyle? style, double wide) {
    final sum = wordsWide(context, grouped(amount), _sumStyle(Theme.of(context), style));
    final room = math.max(0.0, wide - _apart - sum.ceil() - (onTap == null ? 0 : _cross));
    final said = [label, ...shorter].firstWhere(
      (words) => wordsStand(context, words, style, room: room, lines: 2),
      orElse: () => shorter.lastOrNull ?? label,
    );
    return (said, room);
  }

  @override
  double tall(BuildContext context, double wide) {
    final style = _style(Theme.of(context));
    if (action != null) return math.max(_PayButton.tall, wordsSize(context, label, style).height);
    final (said, room) = _said(context, style, wide);
    return tallestOf(context, [said], style, room, lines: _lines) + (onTap == null ? 0 : 2 * 2);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = _style(theme);
    final sum = Text(grouped(amount), style: _sumStyle(theme, style));
    if (action != null) {
      final under = this.under;
      // the button right after the label, the amount still at the edge; a narrow check shortens the label
      return Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: under == null ? 0 : labelWide(context, label, style, under)),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Text(label, style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
                        // it comes and goes with every dish, and the label stays where it is: it hangs from it
                        if (under != null && hangs)
                          PositionedDirectional(
                            start: 0,
                            top: _down(context),
                            child: Text(under, style: _small(theme), maxLines: 1),
                          ),
                      ],
                    ),
                  ),
                ),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: action),
              ],
            ),
          ),
          sum,
        ],
      );
    }
    Widget row(String said) => Row(
      // the amount beside the first line of a label that takes more of them
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(said, style: style, maxLines: _lines, overflow: TextOverflow.ellipsis),
        ),
        const SizedBox(width: _apart),
        sum,
        if (onTap != null)
          Padding(
            // (in the middle of the first line)
            padding: EdgeInsets.only(left: 6, top: (wordsSize(context, amount, style).height - 14) / 2),
            child: Icon(
              offered ? Icons.add : Icons.close,
              size: 14,
              color: offered ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
    final whole = shorter.isEmpty
        ? row(label)
        : LayoutBuilder(builder: (context, room) => row(_said(context, style, room.maxWidth).$1));
    if (onTap == null) return whole;
    return InkWell(
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: whole),
    );
  }
}
