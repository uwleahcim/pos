part of '../order_screen.dart';

/// The lines on the check with their prices, and the totals the backend computed. The line added last
/// scrolls into view, so the operator sees what the last tap did.
class _TicketPanel extends StatefulWidget {
  const _TicketPanel({
    required this.order,
    required this.check,
    this.notRead,
    this.onAgain,
    required this.open,
    required this.coursing,
    required this.ofTable,
    this.seats = true,
    this.bags = 0,
    this.bagNames = const {},
    this.bag,
    this.onPickBag,
    this.onNameBag,
    this.course,
    this.onPickCourse,
    required this.lastAdded,
    required this.now,
    required this.zhNameOf,
    this.allergenNames = const {},
    required this.onEdit,
    required this.onQty,
    required this.onTypeQty,
    required this.onComp,
    required this.onRemoveDiscount,
    required this.onRemoveCharge,
    required this.onCounted,
    required this.onRemoveExempt,
    required this.onBag,
    required this.onMove,
    required this.onLot,
    required this.onBill,
    required this.onBillPlace,
    required this.onLabels,
    required this.onSplit,
    this.onPay,
  });

  final Order? order;
  final Check? check;
  final bool open;
  final Coursing coursing;

  /// Whether the check is a table's, as the screen knows it: the one kind that is coursed and has seats
  /// (`Order.isCoursed`, `Order.hasSeats`). Any other lists its dishes under one heading, whatever course a
  /// dish of it still carries, and no dish of it says a seat.
  final bool ofTable;

  /// Whether the check's dishes are on seats: a table's check, where the location's tables have seats. Each
  /// dish then says its seat, or "table". Off, only a dish of a table's check that is on a seat all the same
  /// says so (rung in before the location's switch), and a to-go dish the bag it is in.
  final bool seats;

  /// How many bags a to-go order leaves in (docs/bags.md), and what the named ones are called: the check
  /// then lists its dishes under a heading for each bag in place of the courses, and a dish dragged under
  /// another heading changes bags. 0 for an order in no bags and for a table's check.
  final int bags;
  final Map<int, String> bagNames;

  /// With no [order] to show: why not, where no backend answers and this device has nothing of the check
  /// (docs/one-look.md, "A place the hub could not fill"). Null while it is being read. [onAgain] asks again.
  final Unread? notRead;
  final VoidCallback? onAgain;

  /// The bag the next dish goes in: its heading is filled in. Null for an order in no bags and on a closed
  /// check.
  final int? bag;

  /// A bag's heading tapped: the next dish goes in that bag. Null on a closed check.
  final ValueChanged<int>? onPickBag;

  /// The pencil on a bag's heading tapped: asks what the bag is called. Null on a closed check.
  final ValueChanged<int>? onNameBag;

  /// The course the next dish goes to, where the bar over the menu offers the courses (a table's check,
  /// with coursing on): its heading is filled in. Null elsewhere, and on a closed check.
  final String? course;

  /// A course's heading tapped: the next dish goes to that course. Null where the bar offers no courses.
  final ValueChanged<String>? onPickCourse;
  final String? lastAdded;

  /// Takes money on the order: the Pay button on what is due. Null where there is none.
  final VoidCallback? onPay;

  /// What time it is, in milliseconds: an open check says how long ago its dishes were sent.
  final int Function() now;

  /// A line's dish in Chinese, where the menu names it so: what the check calls it for a person who reads
  /// dish names in Chinese (docs/dish-names.md). From the hub's own record of the line, or, until the hub
  /// has answered, from what the menu showed when the dish was rung.
  final String? Function(Line line) zhNameOf;

  /// The menu's allergens by code, to name what a marked dish contains.
  final Map<String, String> allergenNames;
  final ValueChanged<Line> onEdit;

  /// Makes a line hold [qty]; done once the change is on its way (after the operator's word, for a void).
  final Future<void> Function(Line line, int qty) onQty;
  final ValueChanged<Line> onTypeQty;

  /// The price of a line held: the comp menu opens at [anchor], the price's own context.
  final void Function(Line line, BuildContext anchor) onComp;
  final ValueChanged<CheckDiscount> onRemoveDiscount;
  final ValueChanged<CheckCharge> onRemoveCharge;

  /// Somebody says that as many guests are there as the check counts: a charge that waited for that goes on.
  final VoidCallback onCounted;

  /// Puts the tax back on a check a manager marked tax exempt.
  final VoidCallback onRemoveExempt;

  /// Asks again what goes in the bag of a to-go order: the answer's row tapped.
  final VoidCallback? onBag;

  /// Lines let go at another place or course on the check.
  final Future<void> Function(Drop drop) onMove;

  /// The dishes in hand were let go over a place at the foot of the check: `comp` or `void`.
  final Future<void> Function(String target, List<Line> lines) onLot;

  /// Prints the guest's bill; null while one is on its way. A hold picks the printer this screen's bills
  /// come out of ([onBillPlace]).
  final VoidCallback? onBill;
  final VoidCallback onBillPlace;

  /// Asks how many bags a to-go order went into and prints a label for each; null while they are on their
  /// way. A table's check has no such button.
  final VoidCallback? onLabels;

  /// Opens the split screen: how the table pays.
  final VoidCallback onSplit;

  @override
  State<_TicketPanel> createState() => _TicketPanelState();
}

class _TicketPanelState extends State<_TicketPanel> {
  final _keys = <String, GlobalKey>{};
  final _focus = <String, FocusNode>{}; // each line's own: which line a key was pressed on, and where to next
  List<CheckRow>? _rows; // where lines let go show until their move lands
  List<CheckRow> _built = const []; // the rows as last laid out
  Placed _placed = Placed.none; // which check each dish is on, while the table pays on several

  // The minute it is now, for "23 min ago" beside a sent time. Only the words that say it listen, and they
  // hear of it once a minute: the check itself is not rebuilt as time passes.
  late final ValueNotifier<int> _minute = ValueNotifier(_minuteNow());
  Timer? _minuteTimer;

  int _minuteNow() => widget.now() ~/ Duration.millisecondsPerMinute * Duration.millisecondsPerMinute;

  @override
  void dispose() {
    _minuteTimer?.cancel();
    _minute.dispose();
    for (final node in _focus.values) {
      node.dispose();
    }
    super.dispose();
  }

  /// Delete or Backspace with the keyboard's focus on a line (the line itself, or its quantity, price or
  /// bin): the line comes off the check, all of it, as a hold on its bin takes it off. A line the kitchen
  /// has is voided, after the operator's word.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (key != LogicalKeyboardKey.backspace && key != LogicalKeyboardKey.delete) return KeyEventResult.ignored;
    final focused = _focus.entries.where((e) => e.value.hasFocus).firstOrNull?.key;
    final line = widget.order?.lines.where((l) => l.lineId == focused && l.isActive).firstOrNull;
    if (line == null || !widget.open) return KeyEventResult.ignored;
    // one press, one line: a key held down does not empty the check
    if (event is KeyDownEvent) unawaited(_removeWithKey(line));
    return KeyEventResult.handled;
  }

  /// Whether a line's row is built: one that scrolled away keeps its old context, so only a mounted one counts.
  static bool _onScreen(FocusNode node) => node.context?.mounted ?? false;

  /// Takes [line] off, then hands the focus to the line after it (the one before it, for the last line), so
  /// the next press takes the next line. A line that stayed (the operator kept it) keeps the focus.
  Future<void> _removeWithKey(Line line) async {
    final ids = [
      for (final row in _built)
        if (row is LineRow && row.line.isActive) row.line.lineId,
    ];
    final at = ids.indexOf(line.lineId);
    await widget.onQty(line, 0);
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // still there and still a line that takes keys: it was kept. (Whether it has the focus says nothing
      // yet: a line that just turned void gives the focus up only after this frame.)
      final own = _focus[line.lineId];
      if (own != null && _onScreen(own) && own.canRequestFocus) return;
      for (final id in [...ids.skip(at + 1), ...ids.take(math.max(0, at)).toList().reversed]) {
        final next = _focus[id];
        if (next != null && _onScreen(next) && next.canRequestFocus) {
          next.requestFocus();
          return;
        }
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Whether a dish can be rung into the course with this id: one of the courses the location serves, with
  /// coursing on. Those are the ones with a chip on the bar over the menu.
  bool _offered(String id) => widget.coursing.active.any((course) => course.id == id);

  @override
  void initState() {
    super.initState();
    _minuteTimer = Timer.periodic(const Duration(seconds: 5), (_) => _minute.value = _minuteNow());
    _showLastAdded(); // the phone's Check tab opens on it too
  }

  @override
  void didUpdateWidget(_TicketPanel old) {
    super.didUpdateWidget(old);
    if (widget.lastAdded != old.lastAdded) _showLastAdded();
  }

  void _showLastAdded() {
    final id = widget.lastAdded;
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final line = _keys[id]?.currentContext;
      if (!mounted || line == null) return;
      Scrollable.ensureVisible(
        line,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final open = widget.open;
    final scheme = Theme.of(context).colorScheme;
    final posColors = PosColors.of(context);
    if (order == null) {
      final failed = widget.notRead;
      if (failed == null) return const Center(child: ExpressiveLoadingIndicator());
      return NotRead.because(failed, key: const ValueKey('check-away'), onAgain: widget.onAgain);
    }
    if (order.shownLines.isEmpty) {
      return Material(
        color: posColors.checkPaper,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.receipt_outlined, size: 34, color: scheme.outline),
              const SizedBox(height: 10),
              const Text('Nothing ordered yet.'),
            ],
          ),
        ),
      );
    }
    _TotalRow charge(CheckCharge c) => _TotalRow(
      c.name,
      c.amount,
      key: ValueKey('charge-${c.chargeId}'),
      onTap: open ? () => widget.onRemoveCharge(c) : null,
    );
    final shown = {for (final l in order.shownLines) l.lineId};
    _keys.removeWhere((id, _) => !shown.contains(id));
    final gone = [
      for (final id in _focus.keys)
        if (!shown.contains(id)) id,
    ];
    if (gone.isNotEmpty) {
      // once their rows have left the screen
      final nodes = [for (final id in gone) _focus.remove(id)!];
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final node in nodes) {
          node.dispose();
        }
      });
    }
    final check = widget.check;
    final rows = _built =
        _rows ??
        (widget.bags > 0
            ? bagRows(order, bags: widget.bags, names: widget.bagNames)
            : checkRows(order, widget.coursing, coursed: widget.ofTable));
    _placed = placedOn(order);
    final checks = checksOf(order);
    final owed = order.payments.isNotEmpty || widget.onPay != null; // what is due is said
    // Each discount and charge is its own row; a tap takes it off (a manager's PIN when the rules ask for one). The
    // receipt shows them the same way.
    final sums = [
      if (check != null) ...[
        // a to-go order's answer to what goes in the bag, under its dishes; a tap asks again
        if (order.bag case final bag? when order.isTakeout)
          _BagRow(key: const ValueKey('bag-row'), items: bag, onTap: open ? widget.onBag : null),
        _TotalRow('Subtotal', check.subtotal),
        for (final d in check.discounts)
          if (_discountForms(d, check) case [final whole, ...final shorter])
            _TotalRow(
              whole,
              inParens(d.amount),
              shorter: shorter,
              key: ValueKey('discount-${d.discountId}'),
              onTap: open ? () => widget.onRemoveDiscount(d) : null,
            ),
        for (final c in check.charges.where((c) => c.automatic)) charge(c),
        // a charge by the size of the party, at a table nobody counted: offered where it would stand
        if (open)
          for (final c in check.waiting)
            _TotalRow(
              c.name,
              'Add',
              key: ValueKey('charge-waits-${c.chargeId}'),
              offered: true,
              onTap: widget.onCounted,
            ),
        for (final c in check.charges.where((c) => !c.automatic)) charge(c),
        const _FootGap(2),
        // a check a manager marked tax exempt says for whom where its tax was; a tap charges it again
        if (check.exempt case final exempt?)
          _TotalRow(
            'Tax exempt · ${exempt.organisation}',
            check.tax,
            key: const ValueKey('tax-exempt-row'),
            onTap: open ? widget.onRemoveExempt : null,
          )
        else
          _TotalRow(check.taxRatePct.isEmpty ? 'Sales tax' : 'Sales tax ${_rate(check.taxRatePct)}%', check.tax),
      ],
    ];
    return Material(
      color: posColors.checkPaper,
      child: _DishesAndFoot(
        // Every row is built (a check is short), so the line added last exists to scroll to. A line is
        // held by its dish and carried to another place, or under another course's header; other lines
        // tapped while it is held stack under it and go along.
        dishes: (end) => Focus(
          canRequestFocus: false,
          skipTraversal: true,
          includeSemantics: false,
          onKeyEvent: _onKey,
          child: CheckList(
            key: const ValueKey('check-rows'),
            rows: rows,
            paper: posColors.checkPaper,
            end: end,
            onDrop: _dropped,
            targets: open
                ? (inHand) => _lotTargets(
                    inHand,
                    moves: check?.does.moves ?? false,
                    seats: widget.seats,
                    // a to-go order is sent whole, for its bag: nothing of it is kept back
                    holds: (check?.does.holds ?? false) && !order.isTakeout,
                  )
                : null,
            onTarget: (target, lines) => unawaited(widget.onLot(target, lines)),
            rowBuilder: (context, i, row, drag) => switch (row) {
              // a bag's heading: tapped, the next dish goes in that bag, and its pencil asks what the
              // bag is called (not the one over the dishes in no bag, which is no bag to ring into,
              // and not while a dish is in hand: it is being carried here)
              CourseRow(:final name, :final state, :final sentMs, :final int bag) => _CourseHeader(
                key: ValueKey('bag-row:$bag'),
                id: 'bag:$bag',
                name: name,
                state: state,
                sentMs: sentMs,
                minute: open ? _minute : null,
                picked: bag != 0 && bag == widget.bag,
                onPick: bag == 0 || drag != null || widget.onPickBag == null ? null : () => widget.onPickBag!(bag),
                pickTip: bag == widget.bag ? 'Dishes go in this bag' : 'Ring the next dishes into bag $bag',
                onName: bag == 0 || drag != null || widget.onNameBag == null ? null : () => widget.onNameBag!(bag),
                named: widget.bagNames.containsKey(bag),
              ),
              // a course's heading: tapped, the next dish goes to that course (one the location serves
              // now: a course no longer on its list, and the dishes with none, have no chip either)
              CourseRow(:final id, :final name, :final state, :final sentMs) => _CourseHeader(
                key: ValueKey('course-row:$id'),
                id: id,
                name: name,
                state: state,
                sentMs: sentMs,
                minute: open ? _minute : null,
                picked: _offered(id) && id == widget.course,
                onPick: drag != null || widget.onPickCourse == null || !_offered(id)
                    ? null
                    : () => widget.onPickCourse!(id),
                pickTip: id == widget.course ? 'Dishes go to this course' : 'Ring the next dishes into $name',
              ),
              final LineRow row => _lineTile(context, i, row, drag),
            },
          ),
        ),
        sums: sums,
        total: check == null
            ? null
            : _TotalFoot(
                updating: check.estimated,
                amount: check.total,
                // how the table pays, once the hub knows of splitting; then the bill
                checks: checks,
                onSplit: check.does.splits && (open || checks > 1) ? widget.onSplit : null,
                onBill: widget.onBill,
                onBillPlace: widget.onBillPlace,
                // a to-go order leaves in bags, and each bag gets a label
                labels: order.isTakeout,
                onLabels: widget.onLabels,
                buttons: order.activeLines.isNotEmpty,
                followed: owed,
              ),
        paid: [
          for (final p in order.payments)
            _TotalRow(_paymentLabel(p, order), '−${p.amount}', key: ValueKey('paid-${p.paymentId}')),
        ],
        due: check == null || !owed
            ? null
            // (money to give back is said where the money to take is)
            : _TotalRow(
                check.over == null ? 'Due' : 'Paid over',
                check.over ?? check.due,
                strong: true,
                warn: check.over != null,
                key: const ValueKey('due'),
                action: widget.onPay == null ? null : _PayButton(onTap: widget.onPay!),
              ),
      ),
    );
  }

  /// A line: its quantity and seat, the dish with its price (choices included; with a comp or discount on
  /// it, the old price struck through over the new one), and the bin. Under the dish, a line for each of its
  /// choices with what it changes ("+0.50"), then each comp or discount with what it took off, "(30.00)",
  /// then the line's state. Held by the dish, it lifts into the hand and can be carried to another place or
  /// course (the quantity, the price and the bin keep their own tap and hold: the price held opens the comp
  /// menu). While a dish is in hand, a tap on a line picks it up to go along, and a tap on a line in the
  /// stack puts it back.
  Widget _lineTile(BuildContext context, int index, LineRow row, CheckDrag? drag) {
    final line = row.line;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final posColors = PosColors.of(context);
    final priced = widget.check?.line(line.lineId);
    // the dish in the language of whoever is at the screen; the record, the bill and the reports keep one name
    final zhName = DishLanguage.chineseOf(context) ? widget.zhNameOf(line) : null;
    final comps = [
      for (final d in widget.check?.discounts ?? const <CheckDiscount>[])
        if (d.lineId == line.lineId) d,
    ];
    final changeable = widget.open && line.isActive;
    final toGo = widget.order != null && takesBags(widget.order!); // its dish is in a bag, not on a seat
    final held = drag != null; // a dish is in hand
    final isLatest = line.lineId == widget.lastAdded;
    Widget holdable(Widget child) => changeable && !held
        ? HoldToDrag(
            index: index,
            child: SizedBox(width: double.infinity, child: child),
          )
        : child;
    final on = _placed.isSplit && line.isActive ? _placed.on[line.lineId] : null;
    // kept back from the next fire (docs/hold.md): the count's box says so, in the room it always has
    final onHold = line.isActive && line.onHold && !line.fired;
    final sentAt = row.sentMs; // a dish that went later than its course's header says: it says its own time
    // what the kitchen has said of it: ready, gone out, or one of its stations still cooking
    final said = line.isActive ? line.kitchen : null;
    final saidWords = said?.words;
    // how long ago it was sent counts while the table waits for it: not once it is ready or went out
    final waited = said?.readyMs != null || (said?.isOut ?? false);
    List<String> wordsAt(int? now) => [
      // on a split table: the check the dish is on, or the checks it is shared between
      if (on != null) on.length == 1 ? 'check ${on.single}' : 'shared by checks ${on.join(', ')}',
      if (line.isVoid) line.voidReason.isEmpty ? 'void' : 'void · ${line.voidReason}',
      // in the same words' place, so a hold that a fire ends moves nothing (docs/nothing-shifts.md)
      if (line.isActive && !line.fired && row.courseState != 'held') onHold ? 'on hold' : 'not sent yet',
      if (sentAt != null) sentWords(sentAt, nowMs: waited ? null : now),
      if (line.isActive && line.modifiedAfterFire) 'added after fire',
      if (line.note.isNotEmpty) line.note,
      // a dish someone other than the order's server added, with hands-free switching
      if (line.by.isNotEmpty && line.byId != widget.order?.fields['server_id']) 'by ${line.by}',
    ];
    final words = wordsAt(null);
    final below = <Widget>[
      // first, in red: the menu says the dish has in it what its seat (or the table) cannot have
      if (line.isActive && line.allergy.isNotEmpty)
        _SubLine(
          'ALLERGY: ${containsWords(line.allergy, widget.allergenNames)}',
          key: ValueKey('allergy-mark:${line.lineId}'),
          alert: true,
        ),
      // each choice on its own line, with what it changes when it changes anything
      for (final m in priced?.modifiers ?? const <CheckModifier>[])
        _SubLine(m.label, amount: m.charged ? priceChange(m.amount) : null, depth: m.depth),
      // then each comp or discount on the line (they come off after every choice), with what it took off
      for (final d in comps) _SubLine(compLabel(d), amount: inParens(d.amount)),
      if (sentAt != null && widget.open)
        // how long ago moves on with the minute: these words alone are built again
        ValueListenableBuilder<int>(
          valueListenable: _minute,
          builder: (context, now, _) => _SubLine(wordsAt(now).join(' · '), key: ValueKey('sent:${line.lineId}')),
        )
      else if (words.isNotEmpty)
        _SubLine(words.join(' · '), key: sentAt == null ? null : ValueKey('sent:${line.lineId}')),
      // last, the kitchen's word: green while the dish waits to be carried, plain once it went out, and on a
      // check that is closed (nobody is coming for that food)
      if (saidWords != null)
        _SubLine(saidWords, key: ValueKey('kitchen:${line.lineId}'), good: said!.isReady && widget.open),
    ];
    final pad = _linePad(context, words: below.isNotEmpty);
    final tall = _countTall + 2 * pad; // what a finger has at the count, the price and the bin
    final tile = ListTile(
      key: _keys.putIfAbsent(line.lineId, GlobalKey.new),
      focusNode: _focus.putIfAbsent(line.lineId, () => FocusNode(debugLabel: 'line ${line.lineId}')),
      dense: true,
      contentPadding: EdgeInsets.zero,
      minVerticalPadding: 0,
      minTileHeight: tall,
      onTap: !changeable
          ? null
          : held
          ? () => drag.toggle(line.lineId)
          : () => widget.onEdit(line),
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Hold(
            key: ValueKey('qty-${line.lineId}'),
            tooltip: onHold
                ? 'On hold: the next fire leaves it. Tap for one more, hold to type how many'
                : 'Tap for one more, hold to type how many',
            onTap: changeable && !held ? () => widget.onQty(line, line.qty + 1) : null,
            onLongPress: changeable && !held ? () => widget.onTypeQty(line) : null,
            // the sync mark has its own fixed slot on the far left, so nothing moves when it shows; the box begins
            // under the first letter of the course's heading
            child: SizedBox(
              height: tall,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 14,
                    child: line.pending
                        ? Icon(
                            Icons.cloud_upload_outlined,
                            key: ValueKey('sending-${line.lineId}'),
                            size: 12,
                            color: scheme.primary,
                          )
                        : null,
                  ),
                  SizedBox(
                    width: 40,
                    height: _countTall,
                    child: Stack(
                      clipBehavior: Clip.none,
                      fit: StackFit.expand,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: line.isVoid
                                ? scheme.surfaceContainerHighest
                                : (onHold ? posColors.waiting : scheme.surfaceContainer),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: onHold ? posColors.waitingBorder : scheme.outlineVariant,
                              width: onHold ? 1.5 : 1,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    '${line.qty}×',
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: PosTheme.tabular,
                                      color: onHold ? posColors.waitingText : null,
                                    ),
                                  ),
                                  // (under a bag's heading a dish says no seat: its bag is over it; a dish taken off
                                  // a to-go order that is in no bags any more says the bag it was in)
                                  // (a bar tab's dish says none at all: a tab has no seats, and no table yet)
                                  if (widget.bags == 0 &&
                                      (widget.seats || (line.seat != null && (toGo || widget.ofTable))))
                                    Text(
                                      line.seat == null ? 'table' : '${toGo ? 'bag' : 'seat'} ${line.seat}',
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: onHold ? posColors.waitingText : scheme.onSurfaceVariant,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        // on hold: a mark over the box's own corner, which takes no room whenever it comes or goes
                        if (onHold)
                          Positioned(
                            top: -6,
                            right: -6,
                            child: Semantics(
                              key: ValueKey('hold-mark:${line.lineId}'),
                              label: 'On hold: the next fire leaves it',
                              child: Container(
                                width: 17,
                                height: 17,
                                decoration: BoxDecoration(
                                  color: posColors.waitingBorder,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: posColors.checkPaper, width: 1.5),
                                ),
                                child: Icon(Icons.pause, size: 11, color: posColors.checkPaper),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _LineWords(
              pad: pad,
              holdable: holdable,
              name: Text(
                zhName ?? priced?.name ?? line.item,
                style: line.isVoid
                    ? theme.textTheme.bodyMedium?.copyWith(
                        decoration: TextDecoration.lineThrough,
                        color: scheme.onSurfaceVariant,
                      )
                    : theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              // the dish's price with its choices (what each changes lines up under it), in a fixed width so a
              // longer price does not push the name onto another line; held, the price opens the comp menu
              // (tapped, it opens the dish like the rest of the line)
              price: Builder(
                builder: (anchor) => _Hold(
                  key: ValueKey('price-${line.lineId}'),
                  tooltip: 'Hold to comp',
                  onTap: changeable && !held ? () => widget.onEdit(line) : null,
                  onLongPress: changeable && !held ? () => widget.onComp(line, anchor) : null,
                  child: _Price(total: priced?.total, discount: priced?.discount),
                ),
              ),
              below: below,
            ),
          ),
          if (changeable)
            _Hold(
              key: ValueKey('bin-${line.lineId}'),
              tooltip: line.qty > 1
                  ? 'Tap for one fewer, hold to take them all off'
                  : (line.fired ? 'Void (sent to the kitchen)' : 'Remove'),
              onTap: held ? null : () => widget.onQty(line, line.qty - 1),
              onLongPress: held ? null : () => widget.onQty(line, 0),
              child: SizedBox(
                width: _binAcross,
                height: tall,
                child: Icon(
                  line.fired ? Icons.block : Icons.delete_outline,
                  size: 20,
                  color: line.fired ? scheme.error : scheme.onSurfaceVariant,
                ),
              ),
            )
          else
            // a voided dish keeps the room of its bin, so its price stays under the others and its name does not
            // break anew; on a check that is closed the prices stand over the totals'
            SizedBox(width: widget.open ? _binAcross : _DishesAndFoot._side),
        ],
      ),
    );
    if (!isLatest) return tile;
    return TweenAnimationBuilder<Color?>(
      key: ValueKey('flash-${line.lineId}'),
      tween: ColorTween(begin: posColors.highlightFlash, end: posColors.checkPaper),
      duration: const Duration(milliseconds: 650),
      curve: Curves.easeOutCubic,
      builder: (context, color, child) => Material(color: color ?? posColors.checkPaper, child: child),
      child: tile,
    );
  }

  /// Where the dishes in hand can be let go instead of put back down: over Move (to another table's check,
  /// on a hub that [moves] dishes), over Seat (to another seat of this table, on a check that has [seats]),
  /// over Hold (on a hub that [holds] dishes back from a fire, while the kitchen was not sent one of them at
  /// least: docs/hold.md), over Comp, or over Void ("Take off" while the kitchen has seen none of them). With
  /// several in hand each but Seat says how many it takes. Hold reads Unhold once every dish it would take is
  /// on hold already: let go there, they go with the next fire again.
  static List<LotTarget> _lotTargets(List<Line> inHand, {bool moves = false, bool seats = false, bool holds = false}) {
    final count = inHand.length == 1 ? '' : ' ${inHand.length}';
    final sent = inHand.any((line) => line.fired);
    final unsent = [
      for (final line in inHand)
        if (line.isActive && !line.fired) line,
    ];
    final kept = unsent.every((line) => line.onHold);
    return [
      if (moves) LotTarget(id: 'move', label: 'Move$count', icon: Icons.open_with_rounded, plain: true),
      // (with no number: "Seat 2" would read as the seat they go to)
      if (seats) const LotTarget(id: 'seat', label: 'Seat', icon: Icons.event_seat_outlined, plain: true),
      if (holds && unsent.isNotEmpty)
        LotTarget(
          id: 'hold',
          label: '${kept ? 'Unhold' : 'Hold'}${inHand.length == 1 ? '' : ' ${unsent.length}'}',
          icon: kept ? Icons.play_circle_outline : Icons.pause_circle_outline,
          waits: true,
        ),
      LotTarget(id: 'comp', label: 'Comp$count', icon: Icons.card_giftcard_outlined),
      LotTarget(
        id: 'void',
        label: '${sent ? 'Void' : 'Take off'}$count',
        icon: sent ? Icons.block : Icons.delete_outline,
        danger: true,
      ),
    ];
  }

  /// The stack has come down: the check shows its lines there while their move is sent.
  Future<void> _dropped(Drop drop) async {
    final rows = _built;
    final moving = {for (final line in drop.lines) line.lineId};
    final byId = {
      for (final row in rows)
        if (row is LineRow) row.line.lineId: row,
    };
    final shown = [
      for (final row in rows)
        if (row is! LineRow || !moving.contains(row.line.lineId)) row,
    ];
    shown.insertAll(drop.at.clamp(0, shown.length), [for (final line in drop.lines) ?byId[line.lineId]]);
    setState(() => _rows = shown);
    try {
      await widget.onMove(drop);
    } finally {
      if (mounted) setState(() => _rows = null);
    }
  }
}
