import 'package:material_ui/material_ui.dart';

import '../local_order.dart';
import '../takeout.dart';
import '../voids.dart' show VoidReason;
import 'compact.dart';
import 'menu_panel.dart' show ChoiceGrid, ChoiceTile;
import 'theme.dart';

/// Counter mode pays before the kitchen sees the order (architecture section 12, "Fast tender"): exact
/// cash or the next bill up with the change worked out, paid elsewhere with a note, or pay at pickup where
/// the location allows it for the channel (a phone order). Cards come with the payments phase.
///
/// With [partial], less than the whole may be taken (docs/catering.md): a deposit on an order for a later
/// day, with the rest still due. The same dialog takes money alone on an order ([sends] false), and asks
/// for what is still due as an order is handed over ([handover]), and how a check was paid that somebody
/// closes ([unpaid]; docs/voids.md, "Closing a check with money owed").
///
/// A table that pays on several checks says first which of them pays ([checks]; docs/split.md, "Paying").
class PayDialog extends StatefulWidget {
  const PayDialog({
    super.key,
    required this.due,
    required this.channel,
    this.payAtPickup = false,
    this.partial = false,
    this.sends = true,
    this.handover = false,
    this.delivery = false,
    this.unpaid,
    this.checks = const [],
    this.check,
    this.whole = 'table',
  });

  /// What is still owed in all: by the table, where it pays on several checks.
  final String due;
  final String channel;

  /// Whether nothing may be taken now: the third way, beside cash and paid elsewhere.
  final bool payAtPickup;

  /// Whether a part of what is due may be taken: the amount can be typed.
  final bool partial;

  /// Whether the order goes to the kitchen with this ("Pay & send"); false takes the money and no more.
  final bool sends;

  /// Asked as the order is handed over: the third way closes the check with the money still due.
  final bool handover;

  /// The order is brought to the customer (docs/delivery.md): the third way is paid at the door, and no
  /// ready text says so.
  final bool delivery;

  /// Asked as a check is closed with money owed: the third way is that nobody paid, with one of these
  /// reasons, and a manager's PIN after it. Empty while no hub answers that could check the PIN. No way is
  /// picked to start with: a table mostly pays at the card machine, and a box that began at Cash would write
  /// cash into the day's money for every hasty tap. Null everywhere else.
  final List<VoidReason>? unpaid;

  /// The checks of a split table that still owe: each is paid by itself, or all of them at once. Empty where
  /// there is one check.
  final List<ToPay> checks;

  /// Which of [checks] to begin with; the first of them where it is not there.
  final int? check;

  /// What the checks are checks of, in a sentence: "table", "tab" or "order".
  final String whole;

  @override
  State<PayDialog> createState() => _PayDialogState();
}

class _PayDialogState extends State<PayDialog> {
  /// How it is paid; null while a check is closed and nobody has said how yet.
  late String? _method = widget.unpaid == null ? 'cash' : null;
  VoidReason? _why; // why nobody paid

  /// The check that pays, of [PayDialog.checks]; null is all that is owed.
  late int? _check = _of(widget.check)?.check ?? widget.checks.firstOrNull?.check;
  ToPay? _of(int? check) => widget.checks.where((c) => c.check == check).firstOrNull;

  /// What the check that pays owes, or all of it.
  String get _due => _of(_check)?.due ?? widget.due;
  final _tendered = TextEditingController();
  final _note = TextEditingController();
  final _amount = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tendered.text = _due;
    _amount.text = _due;
  }

  @override
  void dispose() {
    _tendered.dispose();
    _note.dispose();
    _amount.dispose();
    super.dispose();
  }

  /// What is taken now, in cents: the whole of what is due, or the part typed. Null while what is typed is
  /// no amount (read as the hub reads one: dollars and cents, nothing finer), nothing, or more than is due.
  int? get _taking {
    final whole = cents(_due);
    if (!widget.partial) return whole;
    final taking = typedCents(_amount.text);
    return taking != null && taking > 0 && taking <= whole ? taking : null;
  }

  /// Exact, then the next bill up for each note in the drawer: 10.71 due offers 10.71, 15, 20, 50, 100.
  List<int> get _bills {
    final due = _taking ?? cents(_due);
    final out = <int>[due];
    for (final bill in [500, 1000, 2000, 5000, 10000]) {
      final up = (due + bill - 1) ~/ bill * bill;
      if (up > due && !out.contains(up)) out.add(up);
    }
    return out;
  }

  int? get _change {
    final taking = _taking;
    if (_method != 'cash' || taking == null) return null;
    final tendered = typedCents(_tendered.text);
    if (tendered == null) return null;
    final change = tendered - taking;
    return change < 0 ? null : change;
  }

  bool get _ready => switch (_method) {
    'cash' => _change != null,
    'elsewhere' => _taking != null,
    'unpaid' => _why != null,
    'later' => true,
    _ => false,
  };

  /// Which check pays, or all of them (null): the amounts start again at what that owes. A check picked after
  /// "Not paid" is one that pays, so how is asked again.
  void _pays(int? check) => setState(() {
    _check = check;
    _amount.text = _tendered.text = _due;
    if (check != null && _method == 'unpaid') _method = null;
  });

  /// How it is paid. That nobody paid is said of all that is owed: it closes the table.
  void _paidBy(String method) {
    if (method == 'unpaid' && _check != null) _pays(null);
    setState(() => _method = method);
  }

  void _done() {
    final amount = money(_taking ?? cents(_due));
    Navigator.of(context).pop(switch (_method) {
      'cash' => PayChoice(
        method: 'cash',
        amount: amount,
        tendered: money(typedCents(_tendered.text) ?? 0),
        check: _check,
      ),
      'elsewhere' => PayChoice(method: 'elsewhere', amount: amount, note: _note.text.trim(), check: _check),
      'unpaid' => PayChoice(unpaid: _why),
      _ => const PayChoice(),
    });
  }

  /// The amount typed: the cash handed over starts as exactly that.
  void _amountChanged(String _) => setState(() {
    final taking = _taking;
    if (taking != null) _tendered.text = money(taking);
  });

  /// The third way, where there is one: nothing is taken now.
  String get _laterLabel {
    if (widget.handover) return 'Not now';
    if (widget.channel == 'catering') return 'Later';
    return widget.delivery ? 'At the door' : 'At pickup';
  }

  String get _laterWords {
    if (widget.handover) return 'Nothing taken: the check closes with what is due still to pay.';
    if (widget.channel == 'catering') return 'Nothing taken now: it is paid when the order is handed over.';
    return widget.delivery
        ? 'Nothing taken now: it is paid at the door.'
        : 'Nothing taken now; the ready text says to pay at pickup.';
  }

  /// What the amount typed leaves, under its box; a blank line where there is nothing to say, so what is
  /// under the box stays where it is as the amount is typed.
  String _leaves(int? taking, int whole) {
    if (taking == null) return ' ';
    final left = money(whole - taking);
    final closes = widget.unpaid != null; // asked as somebody closes it
    if (widget.checks.isEmpty) {
      if (!closes) return taking < whole ? 'A deposit: \$$left stays due' : ' ';
      return taking < whole ? '\$$left due: the check stays open' : 'Paid in full: the check closes';
    }
    final open = closes ? ': the ${widget.whole} stays open' : '';
    if (taking < whole) return _check == null ? '\$$left due$open' : '\$$left of it stays due$open';
    final others = cents(widget.due) - whole;
    if (others > 0) return '\$${money(others)} due on the others$open';
    return closes ? 'Paid in full: the ${widget.whole} closes' : 'Paid in full';
  }

  /// Which of the table's checks pays: each that still owes, with what it owes, and all of it.
  List<Widget> _whichCheck(ThemeData theme) => [
    Text('Which check?', style: theme.textTheme.titleSmall),
    const SizedBox(height: 8),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (:check, :name, :due) in [
          ...widget.checks,
          if (widget.checks.length > 1) (check: null, name: 'The whole ${widget.whole}', due: widget.due),
        ])
          ChoiceChip(
            key: ValueKey('pay-check:${check ?? 'all'}'),
            label: Text('$name  \$$due', style: const TextStyle(fontFeatures: PosTheme.tabular)),
            selected: _check == check,
            showCheckmark: false,
            onSelected: (_) => _pays(check),
          ),
      ],
    ),
    const SizedBox(height: 14),
  ];

  /// Nobody paid: why, as the location's own reasons, laid out like those of a void.
  List<Widget> _whyUnpaid(ThemeData theme, List<VoidReason> reasons) => [
    Text(
      reasons.isEmpty
          ? "Closing a check nobody paid takes a manager's PIN, and no hub or cloud answers to check it."
          : "Nothing taken: closing it takes a reason and a manager's PIN.",
      style: theme.textTheme.bodyMedium,
    ),
    if (reasons.isNotEmpty) ...[
      const SizedBox(height: 12),
      Text('Why?', style: theme.textTheme.titleSmall),
      const SizedBox(height: 8),
      ChoiceGrid(
        children: [
          for (final reason in reasons)
            ChoiceTile(
              key: ValueKey('unpaid-reason:${reason.id}'),
              groupLabel: 'Not paid',
              name: reason.name,
              available: true,
              selected: _why?.id == reason.id,
              onTap: () => setState(() => _why = reason),
            ),
        ],
      ),
    ],
  ];

  String get _doLabel {
    if (_method == 'unpaid') return 'Ask a manager';
    if (_method == 'later') return widget.handover ? 'Hand over' : 'Send';
    if (widget.sends) return 'Pay & send';
    return widget.handover ? 'Pay & hand over' : 'Pay';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final change = _change;
    final taking = _taking;
    final whole = cents(_due);
    return AlertDialog(
      insetPadding: boxInset(context, vertical: 20),
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context),
      title: Text('Due \$$_due', style: theme.dialogTheme.titleTextStyle?.copyWith(fontFeatures: PosTheme.tabular)),
      content: SizedBox(
        // (a phone held sideways is wide and low: the reasons of "Not paid" stand side by side there)
        width: onItsSide(context)
            ? 600
            : adaptiveDialogWidth(context, compactWidth: 380, mediumWidth: 440, expandedWidth: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.checks.isNotEmpty) ..._whichCheck(theme),
              if (widget.unpaid != null) ...[
                Text('How was it paid?', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
              ],
              // chips that wrap: three ways side by side do not fit a phone as one bar
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (method, label) in [
                    ('cash', 'Cash'),
                    ('elsewhere', 'Paid elsewhere'),
                    if (widget.payAtPickup) ('later', _laterLabel),
                    if (widget.unpaid != null) ('unpaid', 'Not paid'),
                  ])
                    ChoiceChip(
                      label: Text(label, key: ValueKey('pay:$method')),
                      selected: _method == method,
                      showCheckmark: false,
                      onSelected: (_) => _paidBy(method),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              // A deposit: the part taken now, with what stays due said under it.
              if (widget.partial && (_method == 'cash' || _method == 'elsewhere')) ...[
                TextField(
                  key: const ValueKey('pay-amount'),
                  controller: _amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(fontFeatures: PosTheme.tabular),
                  decoration: InputDecoration(
                    labelText: 'Amount taken now',
                    prefixText: '\$ ',
                    helperMaxLines: 2,
                    errorMaxLines: 2,
                    errorText: taking == null ? 'From 0.01 to $_due' : null,
                    helperText: _leaves(taking, whole),
                  ),
                  onChanged: _amountChanged,
                ),
                const SizedBox(height: 12),
              ],
              if (_method == 'cash') ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final bill in _bills)
                      ChoiceChip(
                        key: ValueKey('tender:${money(bill)}'),
                        label: Text(
                          bill == (taking ?? whole) ? 'Exact' : '\$${bill ~/ 100}',
                          style: const TextStyle(fontFeatures: PosTheme.tabular),
                        ),
                        selected: _tendered.text == money(bill),
                        onSelected: (_) => setState(() => _tendered.text = money(bill)),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('tendered'),
                  controller: _tendered,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(fontFeatures: PosTheme.tabular),
                  decoration: const InputDecoration(labelText: 'Cash tendered', prefixText: '\$ '),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                // (the box keeps its room while the amount over it is half typed and is no amount yet: the
                // buttons under it stay where they are)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: taking == null
                        ? scheme.surfaceContainer
                        : change == null
                        ? scheme.errorContainer
                        : scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    taking == null
                        ? ' '
                        : change == null
                        ? 'Not enough'
                        : 'Change \$${money(change)}',
                    key: const ValueKey('change'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: taking == null
                          ? null
                          : change == null
                          ? scheme.onErrorContainer
                          : scheme.onSecondaryContainer,
                      fontWeight: FontWeight.w700,
                      fontFeatures: PosTheme.tabular,
                    ),
                  ),
                ),
              ],
              if (_method == 'elsewhere')
                TextField(
                  key: const ValueKey('pay-note'),
                  controller: _note,
                  decoration: InputDecoration(
                    labelText: 'Paid how? (optional)',
                    hintText: widget.unpaid == null ? 'e.g. by phone' : 'e.g. card machine',
                  ),
                ),
              if (_method == 'later') Text(_laterWords, style: theme.textTheme.bodyMedium),
              if (_method == 'unpaid') ..._whyUnpaid(theme, widget.unpaid!),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const ValueKey('pay-send'), onPressed: _ready ? _done : null, child: Text(_doLabel)),
      ],
    );
  }
}
