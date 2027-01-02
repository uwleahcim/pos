part of '../settings_screen.dart';

/// Printing from the Settings screen: the bill printers the hub names, and the demo ticket sent to every
/// printer with what came of it.
mixin _SettingsPrinting on _SettingsCore {
  String? _printMessage;

  bool _billSaid = false; // the hub answered about bills, if only that it has no such setting
  Unread? _noBill; // it did not, and why

  Future<void> _askBillSettings() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final bill = await api.billSettings();
      if (!mounted) return;
      setState(() {
        _billSettings = bill;
        _billSaid = true;
      });
    } on ApiException catch (err) {
      if (mounted) setState(() => _noBill = unread(err, 'The bill printers'));
    }
  }

  Future<void> _testPrint() async {
    final api = widget.api!;
    final queued = <String>[];
    String at() => 'Demo ticket queued for ${queued.join(', ')}';
    String said;
    try {
      final printers = await api.printers();
      if (!mounted) return; // Settings was left while the hub was asked: nothing more is printed or said
      for (final p in printers) {
        await api.testPrint(p.name);
        if (!mounted) return;
        queued.add(p.name);
      }
      said = queued.isEmpty ? 'No printers set yet: a manager adds them under Location settings › Printers' : at();
    } on ApiException catch (err) {
      if (!mounted) return;
      final why =
          tookTooLong(err, may: 'A demo ticket may still have printed', again: 'printing') ??
          notDone(err, queued.isEmpty ? 'nothing was printed' : 'nothing more was printed');
      said = queued.isEmpty ? why : '${at()}. $why';
    }
    setState(() => _printMessage = said);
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
            padding: const EdgeInsets.fromLTRB(ExpressiveCardGroup.side, 2, ExpressiveCardGroup.side, 14),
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
    final printers = bill?.printers ?? const [];
    final own = bill?.nameOf(_billPrinter) == null ? '' : _billPrinter;
    final usual = bill?.nameOf(bill.printsAt);
    return Padding(
      key: const ValueKey('terminal:bill-printer'),
      padding: const EdgeInsets.fromLTRB(ExpressiveCardGroup.side, 16, ExpressiveCardGroup.side, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SettingName(icon: Icons.receipt_long_outlined, name: 'Bills printed from this terminal'),
          const SizedBox(height: 6),
          AsksAgain(
            onAgain: !_billSaid && _noBill != null ? _askBillSettings : null,
            lost: _noBill?.lost ?? false,
            child: Text(
              !_billSaid
                  ? _noBill?.words ?? _until('The bill printers', asked: 'Asking the hub for the bill printers…')
                  : bill == null
                  ? 'This hub is older than the bill printers: update it (sudo hubctl update)'
                  : printers.isEmpty
                  ? 'No printer is named for bills yet.'
                  : own.isEmpty
                  ? "Follows the location's bill printer${usual == null ? '' : ' ($usual)'}."
                  : 'This terminal sends its guest bills to ${bill.nameOf(own)}.',
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          if (printers.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  key: const ValueKey('settings-bill-at:'),
                  label: OnAChip(usual == null ? "Location's printer" : "Location's: $usual"),
                  selected: own.isEmpty,
                  onSelected: (_) => setState(() => _billPrinter = ''),
                ),
                for (final p in printers)
                  ChoiceChip(
                    key: ValueKey('settings-bill-at:${p.id}'),
                    label: OnAChip(p.name),
                    selected: own == p.id,
                    onSelected: (_) => setState(() => _billPrinter = p.id),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
