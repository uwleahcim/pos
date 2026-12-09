part of '../printers_screen.dart';

/// What a printer printed and a paper to see it print: the print log, and a demo ticket.
mixin _PrintersPapers on _PrintersCore, _PrintersNames {
  /// The print log: every printer's, or the prints of one printer (by the id the hub keeps it under).
  Future<void> _log([_PrinterRow? row]) => Navigator.of(context).push(
    PosPageRoute<void>(
      builder: (_) => PrintLogScreen(api: widget.api, token: widget.token, printer: row?.id),
    ),
  );

  Future<void> _test(_PrinterRow row) async {
    setState(() => _message = null);
    try {
      final queued = await widget.api.testPrint(row.id);
      if (!mounted) return;
      // a printer that prints a ticket for each station prints the demo once for each, headed as they will be
      final count = (queued['tickets'] as num?)?.toInt() ?? 1;
      final what = count > 1 ? '$count demo tickets' : 'Demo ticket';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$what queued for the ${_title(row)}')));
    } on ApiException catch (err) {
      if (!mounted) return;
      final unknown = err.status == 404;
      setState(() => _message = unknown ? 'Save the printers first, then test.' : err.message);
    }
  }
}
