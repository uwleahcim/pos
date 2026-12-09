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
}
