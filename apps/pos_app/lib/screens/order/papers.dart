part of '../order_screen.dart';

/// What the order screen prints: the guest's bill (and the printer it comes out of), a catering order's
/// pack sheet, and the labels for a to-go order's bags.
mixin _OrderPapers on _OrderCore {
  bool _billing = false; // a bill is on its way to the printer: the button waits
  bool _packing = false; // so is a pack sheet
  bool _labelling = false; // and so are the labels of a to-go order's bags

  /// Prints the guest's bill: the check as the hub has it, so whatever was just rung in goes there first. It
  /// comes out of the printer this screen keeps for its bills, or where the location's bills print. [kept]
  /// is what to add when the screen's printer was just picked. A table that pays on several checks gets a
  /// bill for each, or the one of [check] alone.
  Future<void> _printBill({String kept = '', int? check}) async {
    if (_billing) return;
    setState(() => _billing = true);
    _changes.tell();
    try {
      await widget.outbox.flush();
      if (widget.outbox.pendingOps.any((op) => op['order_id'] == widget.orderId)) {
        if (mounted) _say('The bill prints once this check has reached the hub');
        return;
      }
      final own = widget.api.settings.billPrinter;
      final (:at, :bills) = await widget.api.printBill(widget.orderId, printer: own.isEmpty ? null : own, check: check);
      if (!mounted) return;
      final order = _order;
      final what = check != null
          ? "${order != null && splitOf(order).isEven ? 'Part' : 'Check'} $check's bill is"
          : bills > 1
          ? '$bills bills are'
          : 'The bill is';
      _say('$what printing${at.isEmpty ? '' : ' at $at'}$kept');
    } on ApiException catch (err) {
      if (!mounted) return;
      final told = err.detail?['message'] as String?;
      _say(
        told ??
            tookTooLong(err, may: 'The bill may still have printed', again: 'printing') ??
            (err.status == 404 || err.status == 405
                ? 'This hub does not print bills yet: update it'
                : 'The bill did not print: nothing answered'),
      );
    } finally {
      if (mounted) {
        setState(() => _billing = false);
        _changes.tell();
      }
    }
  }

  /// Prints the order's pack sheet (docs/catering.md): the order as the hub has it, so whatever was just
  /// rung in goes there first. It comes out where to-go orders are packed.
  Future<void> _printPack() async {
    if (_packing) return;
    setState(() => _packing = true);
    try {
      await widget.outbox.flush();
      if (widget.outbox.pendingOps.any((op) => op['order_id'] == widget.orderId)) {
        if (mounted) _say('The pack sheet prints once this order has reached the hub');
        return;
      }
      final at = await widget.api.printPackSheet(widget.orderId);
      if (mounted) _say('The pack sheet is printing${at.isEmpty ? '' : ' at $at'}');
    } on ApiException catch (err) {
      if (!mounted) return;
      final told = err.detail?['message'] as String?;
      _say(
        told ??
            tookTooLong(err, may: 'The pack sheet may still have printed', again: 'printing') ??
            (err.status == 404 || err.status == 405
                ? 'This hub does not print pack sheets yet: update it'
                : 'The pack sheet did not print: nothing answered'),
      );
    } finally {
      if (mounted) setState(() => _packing = false);
    }
  }

  /// The Labels button of a to-go order (docs/bag-labels.md): asks how many bags the order went into and
  /// prints a label for each, where to-go orders are packed. Whatever was just rung in goes to the hub
  /// first, since the hub heads the labels with the order as it has it. Nothing is written on the order.
  Future<void> _printLabels() async {
    final order = _order;
    if (_labelling || order == null) return;
    final number = order.orderNo;
    final whose = '${number == null ? '' : '#$number'} ${oneLine(order.customerName)}'.trim();
    final bags = await showDialog<int>(
      context: context,
      builder: (_) => BagLabelsDialog(whose: whose, inBags: bagsPacked(order)),
    );
    if (bags == null || !mounted) return;
    setState(() => _labelling = true);
    try {
      await widget.outbox.flush();
      if (widget.outbox.pendingOps.any((op) => op['order_id'] == widget.orderId)) {
        if (mounted) _say('The labels print once this order has reached the hub');
        return;
      }
      final at = await widget.api.printBagLabels(widget.orderId, bags);
      if (!mounted) return;
      _say('${BagLabelsDialog.labelWords(bags)} ${bags == 1 ? 'is' : 'are'} printing${at.isEmpty ? '' : ' at $at'}');
    } on ApiException catch (err) {
      if (!mounted) return;
      final told = err.detail?['message'] as String?;
      _say(
        told ??
            tookTooLong(err, may: 'The labels may still have printed', again: 'printing') ??
            (err.status == 404 || err.status == 405
                ? 'This hub does not print bag labels yet: update it'
                : 'The labels did not print: nothing answered'),
      );
    } finally {
      if (mounted) setState(() => _labelling = false);
    }
  }

  /// The Bill button held: this bill at another printer, which the screen then keeps for its bills (on the
  /// device). The bar's screen prints at the bar, the host stand's at the front, whatever the location's
  /// own choice is.
  Future<void> _billPlace() async {
    final BillSettings? bill;
    try {
      bill = await widget.api.billSettings();
    } on ApiException {
      if (mounted) _say('The printers could not be read: nothing answered');
      return;
    }
    if (!mounted) return;
    if (bill == null || bill.printers.isEmpty) {
      _say(bill == null ? 'This hub does not print bills yet: update it' : 'No printer is set up yet');
      return;
    }
    final settings = widget.api.settings;
    final own = bill.nameOf(settings.billPrinter) == null ? '' : settings.billPrinter;
    final usual = bill.nameOf(bill.printsAt);
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Print this bill at', style: Theme.of(context).textTheme.titleMedium),
              Text(
                'This screen keeps the printer you pick for its next bills.',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    key: const ValueKey('bill-at:'),
                    label: Text(usual == null ? "The location's printer" : "The location's: $usual"),
                    selected: own.isEmpty,
                    onSelected: (_) => Navigator.of(context).pop(''),
                  ),
                  for (final p in bill!.printers)
                    ChoiceChip(
                      key: ValueKey('bill-at:${p.id}'),
                      label: Text(p.name),
                      selected: own == p.id,
                      onSelected: (_) => Navigator.of(context).pop(p.id),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    await settings.saveBillPrinter(picked);
    if (!mounted) return;
    await _printBill(
      kept: picked.isEmpty
          ? ". This screen's bills print where the location's do again"
          : ". This screen's bills print there from now on",
    );
  }
}
