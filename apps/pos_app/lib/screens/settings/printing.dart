part of '../settings_screen.dart';

/// Printing from the Settings screen: the bill printers the hub names, and the demo ticket sent to every
/// printer with what came of it.
mixin _SettingsPrinting on _SettingsCore {
  String? _printMessage;

  Future<void> _askBillSettings() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final bill = await api.billSettings();
      if (mounted && bill != null) setState(() => _billSettings = bill);
    } catch (_) {
      // older hub or unmocked endpoint: keep local setting as-is
    }
  }

  Future<void> _testPrint() async {
    final api = widget.api!;
    try {
      final printers = await api.printers();
      if (!mounted) return; // Settings was left while the hub was asked: nothing more is printed or said
      if (printers.isEmpty) {
        setState(() => _printMessage = 'No printers set yet: a manager adds them under Location settings › Printers');
        return;
      }
      for (final p in printers) {
        await api.testPrint(p['name'] as String);
        if (!mounted) return;
      }
      setState(() => _printMessage = 'Demo ticket queued for ${printers.map((p) => p['name']).join(', ')}');
    } catch (err) {
      if (!mounted) return;
      setState(() => _printMessage = 'Test print failed: $err');
    }
  }

  /// The print relay's switch, with the button that prints a test page on every printer.
  Widget _relayRows(ThemeData theme, ColorScheme scheme) {
    return Column(
      children: [
        SwitchListTile(
          value: _relay,
          onChanged: (v) => setState(() => _relay = v),
          secondary: const Icon(Icons.print_outlined),
          title: const Text('Print relay'),
          subtitle: Text(
            widget.relay == null
                ? 'This terminal prints queued tickets when the hub cannot reach the printers'
                : 'Printed ${widget.relay!.printed}, failed ${widget.relay!.failed}'
                      '${widget.relay!.lastError == null ? '' : ' · ${widget.relay!.lastError}'}',
          ),
        ),
        if (widget.api != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 2, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OutlinedButton.icon(
                  onPressed: _testPrint,
                  icon: const Icon(Icons.print_outlined),
                  label: const Text('Test print on every printer'),
                ),
                if (_printMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      _printMessage!,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _billPrinterSection(ThemeData theme, ColorScheme scheme) {
    final bill = _billSettings;
    if (bill == null || bill.printers.isEmpty) return const SizedBox.shrink();
    final own = bill.nameOf(_billPrinter) == null ? '' : _billPrinter;
    final usual = bill.nameOf(bill.printsAt);
    return Padding(
      key: const ValueKey('terminal:bill-printer'),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.receipt_long_outlined, size: 20, color: scheme.primary),
              const SizedBox(width: 12),
              Expanded(child: Text('Bills printed from this terminal', style: theme.textTheme.titleSmall)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            own.isEmpty
                ? "Follows the location's bill printer${usual == null ? '' : ' ($usual)'}."
                : "This terminal sends its guest bills to ${bill.nameOf(own) ?? own}.",
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                key: const ValueKey('settings-bill-at:'),
                label: Text(usual == null ? "Location's printer" : "Location's: $usual"),
                selected: own.isEmpty,
                onSelected: (_) => setState(() => _billPrinter = ''),
              ),
              for (final p in bill.printers)
                ChoiceChip(
                  key: ValueKey('settings-bill-at:${p.id}'),
                  label: Text(p.name),
                  selected: own == p.id,
                  onSelected: (_) => setState(() => _billPrinter = p.id),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
