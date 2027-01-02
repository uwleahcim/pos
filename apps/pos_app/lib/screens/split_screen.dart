import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../bags.dart';
import '../dish_names.dart';
import '../local_order.dart';
import '../menu.dart';
import '../split.dart';
import 'close_box.dart';
import 'expressive.dart';
import 'one_line.dart';
import 'sheet.dart';
import 'theme.dart';
import 'words_room.dart';

/// The order and its check as the order screen has them at this moment, and whether a bill is on its way.
class SplitView {
  const SplitView({required this.order, required this.check, this.billing = false});

  final Order order;
  final Check? check;
  final bool billing;

  /// [check] where it says what the table comes to; one whose prices did not come does not (docs/through-an-outage.md,
  /// "A sum that is not known").
  Check? get sums => check?.withSums;
}

/// Splitting a check: how the table pays. Three ways stand at the top as buttons: **By seat** (a check for
/// each seat in one tap, the table's dishes shared), **Evenly** (the total in equal parts) and **One check**.
/// Below, each check with its dishes and what it comes to. A tap picks a dish (any number of them); the foot
/// of the screen then offers where they go: a check there is, a new one, or shared between several.
///
/// The dishes stay on the one order: a dish that changes checks keeps its seat and the kitchen hears nothing.
/// Which dish is on which check shows at once, worked out here the hub's way; what a check comes to is the
/// hub's to say, and reads "…" until it has.
///
/// Where the location's tables have no seats ([bySeat] false) there are two ways at the top, Evenly and One
/// check: By seat is left out, unless dishes are on seats all the same (rung in before the switch).
///
/// A to-go order has no seats; one whose dishes were rung into bags (docs/bags.md) has **By bag** in By
/// seat's place: a check for each bag, for the customer who wants each bag paid apart.
///
/// Each check that owes something has a **Pay** beside its total ([onPay]): the money for that one alone. Once
/// the last of a table's checks is paid the table is closed, and so is this screen.
class SplitScreen extends StatefulWidget {
  const SplitScreen({
    super.key,
    required this.changes,
    required this.read,
    required this.onOps,
    required this.onBill,
    this.onPay,
    this.bySeat = true,
  });

  /// Whether a table has seats here (the location's setting): By seat is offered.
  final bool bySeat;

  /// Tells when [read] has something new.
  final Listenable changes;
  final SplitView? Function() read;

  /// Appends these operations to the order.
  final Future<void> Function(List<SplitOp> ops) onOps;

  /// Prints the bill of one check (by number), or of every check of the table (null).
  final Future<void> Function(int? check) onBill;

  /// Takes the money for one of the checks, by number, in a box over this screen ([from]). Null where none is taken here.
  final Future<void> Function(BuildContext from, int check)? onPay;

  @override
  State<SplitScreen> createState() => _SplitScreenState();
}

class _SplitScreenState extends State<SplitScreen> {
  final _picked = <String>{}; // the dishes in hand, by line id

  Future<void> _send(List<SplitOp> ops) async {
    setState(_picked.clear);
    if (ops.isNotEmpty) await widget.onOps(ops);
  }

  /// The money for check [number]. The last one closed the table: there is nothing more to split.
  Future<void> _pay(int number) async {
    await widget.onPay!(context, number);
    if (mounted && !(widget.read()?.order.isOpen ?? true)) closeBox(context);
  }

  List<Line> _inHand(Order order) => [
    for (final line in order.activeLines)
      if (_picked.contains(line.lineId)) line,
  ];

  /// The dishes in hand, shared between checks picked on a sheet: the checks there are, and as many new
  /// ones as are asked for.
  Future<void> _share(Order order, List<int> numbers) async {
    final lines = _inHand(order);
    if (lines.isEmpty) return;
    final placed = placedOn(order);
    final now = placed.on[lines.first.lineId] ?? numbers;
    final between = await showSheet<List<int>>(
      context,
      builder: (_) => _ShareSheet(
        numbers: numbers,
        selected: now.length > 1 ? now : numbers,
        // the checks there are by what the screen calls them (a bag's check by its bag); a new one by number
        called: {for (final number in numbers) number: partName(order, number)},
      ),
    );
    if (between == null || !mounted) return;
    await _send(putOps(order, lines, between));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.changes,
      builder: (context, _) {
        final view = widget.read();
        if (view == null) {
          return Scaffold(
            appBar: AppBar(title: const OneLine('Split the check')),
            body: const Center(child: ExpressiveLoadingIndicator()),
          );
        }
        final order = view.order;
        final open = order.isOpen;
        final mode = splitOf(order);
        final placed = placedOn(order);
        final live = {for (final line in order.activeLines) line.lineId};
        _picked.removeWhere((id) => !live.contains(id)); // a dish another screen took off is in no hand
        // the checks to show: the split's, or the one check every dish is on
        final numbers = placed.isSplit ? placed.numbers : [placed.numbers.firstOrNull ?? 1];
        // (only a table's check has seats, `Order.hasSeats`: a to-go order has bags and a bar tab neither)
        final seated = order.hasSeats && order.activeLines.any((l) => l.seat != null);
        // a to-go order whose dishes were rung into bags (docs/bags.md): a check for each bag, in one tap
        final bagged = bagsOn(order) > 0 && order.activeLines.any((l) => bagOf(l) != null);
        final count = checksOf(order);
        return Scaffold(
          // nothing is typed on this screen itself: it stands still behind the box that takes the money
          resizeToAvoidBottomInset: false,
          appBar: AppBar(
            title: OneLine(
              order.isTakeout
                  ? 'Split the check'
                  : order.isTab
                  ? 'Split · ${order.tabLabel}'
                  : 'Split · Table ${order.table}',
            ),
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                child: Row(
                  children: [
                    if (order.hasSeats && (widget.bySeat || seated)) ...[
                      Expanded(
                        child: _Way(
                          key: const ValueKey('split-by-seat'),
                          label: 'By seat',
                          icon: Icons.event_seat_outlined,
                          chosen: mode.by == 'seat' && placed.isSplit,
                          onTap: open && seated ? () => _send(bySeatOps(order)) : null,
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (bagged) ...[
                      Expanded(
                        child: _Way(
                          key: const ValueKey('split-by-bag'),
                          label: 'By bag',
                          icon: Icons.local_mall_outlined,
                          chosen: mode.by == 'seat' && placed.isSplit,
                          // a bag is a to-go dish's seat: the hub places the dishes the same way
                          onTap: open ? () => _send(bySeatOps(order)) : null,
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: _Way(
                        key: const ValueKey('split-evenly'),
                        label: 'Evenly',
                        icon: Icons.drag_handle,
                        chosen: mode.isEven,
                        onTap: open && !mode.isEven ? () => _send(evenOps(order, _guests(order))) : null,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _Way(
                        key: const ValueKey('split-one'),
                        label: 'One check',
                        icon: Icons.receipt_outlined,
                        chosen: count == 1,
                        onTap: open && count > 1 ? () => _send(oneCheckOps(order)) : null,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: mode.isEven
                    ? _EvenParts(
                        ways: mode.ways,
                        parts: partsNow(view.sums, order),
                        onWays: open ? (ways) => _send(evenOps(order, ways)) : null,
                        onPay: open && widget.onPay != null ? _pay : null,
                        onBill: view.billing ? null : widget.onBill,
                      )
                    : _checks(context, view, placed, numbers, seated),
              ),
              _foot(context, view, numbers, count),
            ],
          ),
        );
      },
    );
  }

  /// How many parts an even split starts with: the party, or two.
  int _guests(Order order) {
    final guests = order.fields['guests'];
    return guests is int && guests >= 2 ? guests.clamp(2, maxChecks) : 2;
  }

  /// The checks side by side on a wide screen, one under the other on a phone.
  Widget _checks(BuildContext context, SplitView view, Placed placed, List<int> numbers, bool seated) {
    final order = view.order;
    final theme = Theme.of(context);
    final hint = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    // the names begin at the same place on every check, after the widest "25×" there is and clear of it
    final counts = columnWide(context, order.activeLines.map(_count), _countStyle(theme), least: 24) + 6;
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 10.0;
        final across = (constraints.maxWidth / 340).floor().clamp(1, numbers.length.clamp(1, 4));
        final width = (constraints.maxWidth - 24 - gap * (across - 1)) / across;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (order.isOpen && !placed.isSplit)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    !order.hasSeats || seated || !widget.bySeat
                        ? 'Tap dishes to pick them, then put them on a new check or share them.'
                        : 'Tap dishes to pick them, then put them on a new check or share them. '
                              'By seat needs dishes rung in on seats.',
                    style: hint,
                  ),
                ),
              Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final number in numbers)
                    SizedBox(width: width, child: _card(context, view, placed, number, counts)),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  /// How many of a dish: "2×".
  static String _count(Line line) => '${line.qty}×';

  static TextStyle? _countStyle(ThemeData theme) =>
      theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700, fontFeatures: PosTheme.tabular);

  /// One check: its number and what it comes to, a button for its own bill, and its dishes. A shared dish
  /// shows with this check's part of it. How many there are of each stands in a column [counts] wide.
  Widget _card(BuildContext context, SplitView view, Placed placed, int number, double counts) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final order = view.order;
    final split = placed.isSplit;
    final lines = [
      for (final line in order.activeLines)
        if (!split || (placed.on[line.lineId] ?? const []).contains(number)) line,
    ];
    final now = split ? partsNow(view.sums, order).where((part) => part.number == number).firstOrNull : null;
    final total = split ? now?.total ?? reckoned(view.sums, placed, number)?.total : view.sums?.total;
    final pays = split && order.isOpen && widget.onPay != null;
    final owes = now != null && cents(now.paid) > 0 ? now.due : null;
    return Material(
      key: ValueKey('split-check:$number'),
      color: PosColors.of(context).checkPaper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(14, 6, split ? 4 : 14, 6),
            child: _Sides(
              left: Text(
                split ? partName(order, number) : 'One check',
                key: ValueKey('split-name:$number'),
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
              right: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      total == null ? '…' : dollars(total),
                      key: ValueKey('split-total:$number'),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        fontFeatures: PosTheme.tabular,
                      ),
                    ),
                    // (one that is paid says so on its button, where it has one)
                    if (owes != null && (cents(owes) > 0 || !pays))
                      Text(cents(owes) > 0 ? 'due ${grouped(owes)}' : 'paid', style: _dueStyle(theme)),
                  ],
                ),
                if (split)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (pays) _PayOne(number: number, part: now, onPay: _pay),
                      IconButton(
                        key: ValueKey('split-bill:$number'),
                        tooltip: paidByBag(order) ? 'Print the bill of bag $number' : 'Print the bill of check $number',
                        icon: const Icon(Icons.receipt_long_outlined),
                        onPressed: view.billing ? null : () => widget.onBill(number),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          for (final line in lines) _dish(context, view, placed, number, line, counts),
          if (lines.isEmpty) const Padding(padding: EdgeInsets.all(14), child: Text('Nothing on this check.')),
        ],
      ),
    );
  }

  /// A dish on a check: a tap picks it up or puts it back. Its amount is this check's part of it.
  Widget _dish(BuildContext context, SplitView view, Placed placed, int number, Line line, double counts) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final priced = view.check?.line(line.lineId);
    final on = placed.isSplit ? placed.on[line.lineId] ?? [number] : [number];
    final others = [
      for (final n in on)
        if (n != number) n,
    ];
    final picked = _picked.contains(line.lineId);
    final byBag = paidByBag(view.order); // each check is a bag's, and says so over its dishes
    final words = [
      if (line.seat != null && !byBag && (view.order.isTakeout || view.order.hasSeats))
        view.order.isTakeout ? 'bag ${line.seat}' : 'seat ${line.seat}',
      if (others.isNotEmpty)
        '1/${on.length}${priced == null ? '' : ' of ${grouped(priced.total)}'}, shared with '
            '${byBag ? 'bag' : 'check'}${others.length == 1 ? '' : 's'} ${others.join(', ')}',
    ];
    return Semantics(
      button: true,
      selected: picked,
      child: InkWell(
        key: ValueKey('split-line:$number:${line.lineId}'),
        onTap: view.order.isOpen
            ? () => setState(() => picked ? _picked.remove(line.lineId) : _picked.add(line.lineId))
            : null,
        child: Container(
          color: picked ? scheme.secondaryContainer : null,
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: counts,
                child: Text(_count(line), style: _countStyle(theme)),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (DishLanguage.chineseOf(context) ? line.zhName : null) ?? priced?.name ?? line.item,
                      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    if (words.isNotEmpty)
                      Text(
                        words.join(' · '),
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                priced == null ? '' : grouped(partOf(priced.total, on, number)),
                style: theme.textTheme.bodyMedium?.copyWith(fontFeatures: PosTheme.tabular),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The foot of the screen. With dishes in hand: where they go. Otherwise the table's total and its bills.
  Widget _foot(BuildContext context, SplitView view, List<int> numbers, int count) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final order = view.order;
    final sums = view.sums;
    final inHand = _inHand(order);
    final placed = placedOn(order);
    final Widget child;
    if (inHand.isEmpty || splitOf(order).isEven) {
      child = _Sides(
        left: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              // (a to-go order has no table, and neither has a bar tab)
              '${order.isTakeout
                  ? 'The order'
                  : order.isTab
                  ? 'The tab'
                  : 'The table'}${count > 1 ? ', on $count checks' : ''}',
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            // what is left of it stands beside it once some of it is paid: the foot keeps its height
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  sums == null ? '…' : dollars(sums.total),
                  key: const ValueKey('split-table-total'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontFeatures: PosTheme.tabular,
                  ),
                ),
                if (sums != null && cents(sums.paid) > 0)
                  Text(cents(sums.due) > 0 ? 'due ${grouped(sums.due)}' : 'paid', style: _dueStyle(theme)),
              ],
            ),
          ],
        ),
        right: [
          FilledButton.icon(
            key: const ValueKey('split-bill-all'),
            onPressed: view.billing || order.activeLines.isEmpty ? null : () => widget.onBill(null),
            icon: const Icon(Icons.receipt_long_outlined),
            label: Text(count > 1 ? 'Print $count bills' : 'Print the bill'),
          ),
        ],
      );
    } else {
      final style = OutlinedButton.styleFrom(
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 14),
      );
      child = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${inHand.length == 1 ? '1 dish' : '${inHand.length} dishes'} picked. Put ${inHand.length == 1 ? 'it' : 'them'} on:',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              TextButton(
                key: const ValueKey('split-clear'),
                onPressed: () => setState(_picked.clear),
                child: const Text('Put back'),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              // a table still on one check has nowhere else to go yet: a new check, or shared
              for (final number in placed.isSplit ? numbers : const <int>[])
                OutlinedButton(
                  key: ValueKey('split-to:$number'),
                  style: style,
                  onPressed: () => _send(putOps(order, inHand, [number])),
                  child: Text(partName(order, number)),
                ),
              FilledButton.tonalIcon(
                key: const ValueKey('split-to:new'),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: () => _send(putOps(order, inHand, [placed.isSplit ? placed.next : numbers.last + 1])),
                icon: const Icon(Icons.add),
                label: const Text('New check'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('split-share'),
                style: style,
                onPressed: () => _share(order, numbers),
                icon: const Icon(Icons.call_split),
                label: const Text('Share'),
              ),
            ],
          ),
        ],
      );
    }
    return Material(
      color: PosColors.of(context).checkFooter,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: scheme.outlineVariant, width: 1.5)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(padding: const EdgeInsets.fromLTRB(14, 10, 14, 12), child: child),
        ),
      ),
    );
  }
}

/// The small words under or beside a total: what is still due of it, or that it is paid.
TextStyle? _dueStyle(ThemeData theme) =>
    theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontFeatures: PosTheme.tabular);

/// One of the ways a table pays, as a button at the top: filled while it is the way in force.
class _Way extends StatelessWidget {
  const _Way({super.key, required this.label, required this.icon, required this.chosen, required this.onTap});

  final String label;
  final IconData icon;
  final bool chosen;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final child = Column(
      mainAxisSize: MainAxisSize.min,
      children: [Icon(icon, size: 20), const SizedBox(height: 2), OneLine(label)],
    );
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    const padding = EdgeInsets.symmetric(horizontal: 6, vertical: 8);
    if (chosen) {
      // the way in force stays lit whether or not a tap on it does anything more
      return FilledButton.tonal(
        onPressed: onTap ?? () {},
        style: FilledButton.styleFrom(
          shape: shape,
          padding: padding,
          backgroundColor: scheme.secondaryContainer,
          foregroundColor: scheme.onSecondaryContainer,
        ),
        child: child,
      );
    }
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(shape: shape, padding: padding),
      child: child,
    );
  }
}

/// What a check is called at the [left], what it comes to and its buttons at the [right]. In letters too large
/// for one row the right takes the row under the left, and what does not fit beside it there the next.
class _Sides extends StatelessWidget {
  const _Sides({required this.left, required this.right});

  final Widget left;
  final List<Widget> right;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final right = Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      children: this.right,
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth / scale < 230
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [left, right])
          : Row(
              children: [
                Expanded(child: left),
                right,
              ],
            ),
    );
  }
}

/// Pay beside what one of the checks comes to; "Paid", with nothing to tap, once it owes nothing. It waits
/// while the hub reckons the check ([part] is null), and it keeps its room whatever it says.
class _PayOne extends StatelessWidget {
  const _PayOne({required this.number, required this.part, required this.onPay});

  final int number;
  final CheckPart? part;
  final Future<void> Function(int check) onPay;

  @override
  Widget build(BuildContext context) {
    final owes = part != null && cents(part!.due) > 0;
    final paid = part != null && !owes && cents(part!.paid) > 0;
    return FilledButton.tonal(
      key: ValueKey('split-pay:$number'),
      onPressed: owes ? () => onPay(number) : null,
      style: FilledButton.styleFrom(
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (final (word, said) in [('Pay', !paid), ('Paid', paid)])
            Visibility(
              visible: said,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: Text(word),
            ),
        ],
      ),
    );
  }
}

/// An even split: how many ways (− and +), and what each part comes to with a button for its bill, and for its
/// money.
class _EvenParts extends StatelessWidget {
  const _EvenParts({
    required this.ways,
    required this.parts,
    required this.onWays,
    required this.onPay,
    required this.onBill,
  });

  final int ways;
  final List<CheckPart> parts; // none until the check was read
  final ValueChanged<int>? onWays;
  final Future<void> Function(int check)? onPay;
  final Future<void> Function(int? check)? onBill;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            children: [
              Text(
                'The dishes stay on one check. The total is cut in equal parts.',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton.filledTonal(
                    key: const ValueKey('even-less'),
                    tooltip: 'One part fewer',
                    onPressed: onWays == null || ways <= 2 ? null : () => onWays!(ways - 1),
                    icon: const Icon(Icons.remove),
                  ),
                  SizedBox(
                    width: 120,
                    child: Text(
                      '$ways ways',
                      key: const ValueKey('even-ways'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton.filledTonal(
                    key: const ValueKey('even-more'),
                    tooltip: 'One part more',
                    onPressed: onWays == null || ways >= maxChecks ? null : () => onWays!(ways + 1),
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Material(
                color: PosColors.of(context).checkPaper,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: scheme.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var n = 1; n <= ways; n++) ...[
                      if (n > 1) const Divider(height: 1),
                      Padding(
                        key: ValueKey('even-part:$n'),
                        padding: const EdgeInsets.fromLTRB(14, 2, 4, 2),
                        child: _Sides(
                          left: Text('Part $n of $ways', style: theme.textTheme.bodyMedium),
                          right: [
                            Text(
                              parts.isEmpty ? '…' : dollars(parts[n - 1].total),
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                fontFeatures: PosTheme.tabular,
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (onPay case final onPay?)
                                  _PayOne(number: n, part: parts.isEmpty ? null : parts[n - 1], onPay: onPay),
                                IconButton(
                                  key: ValueKey('split-bill:$n'),
                                  tooltip: 'Print the bill of part $n',
                                  icon: const Icon(Icons.receipt_long_outlined),
                                  onPressed: onBill == null ? null : () => onBill!(n),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Which checks share the dishes in hand: a chip for each check there is, and "Another check" for one more.
class _ShareSheet extends StatefulWidget {
  const _ShareSheet({required this.numbers, required this.selected, this.called = const {}});

  final List<int> numbers;
  final List<int> selected;

  /// What the checks there are are called, by number; one without a word here is "Check N".
  final Map<int, String> called;

  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  late final _numbers = [...widget.numbers];
  late final _between = {...widget.selected};

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ordered = _between.toList()..sort();
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Share between', style: theme.textTheme.titleMedium),
            Text(
              'Each check pays an equal part of the dish.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final number in _numbers)
                  FilterChip(
                    key: ValueKey('share:$number'),
                    label: Text(widget.called[number] ?? 'Check $number'),
                    selected: _between.contains(number),
                    onSelected: (on) => setState(() => on ? _between.add(number) : _between.remove(number)),
                  ),
                if (_numbers.length < maxChecks)
                  ActionChip(
                    key: const ValueKey('share-more'),
                    avatar: const Icon(Icons.add, size: 18),
                    label: const Text('Another check'),
                    onPressed: () => setState(() {
                      final next = Placed(_numbers, const {}).next;
                      _numbers
                        ..add(next)
                        ..sort();
                      _between.add(next);
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                key: const ValueKey('share-done'),
                onPressed: ordered.length < 2 ? null : () => Navigator.of(context).pop(ordered),
                child: Text(ordered.length < 2 ? 'Pick two checks or more' : 'Share between ${ordered.length}'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
