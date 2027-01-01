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
      final count = await widget.api.testPrint(row.id);
      if (!mounted) return;
      final what = count > 1 ? '$count demo tickets' : 'Demo ticket';
      ScaffoldMessenger.of(context).say(SnackBar(content: Text('$what queued for the ${_title(row)}')));
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(
        () => _message = err.status == 404
            ? 'Save the printers first, then test.'
            : tookTooLong(err, may: 'The demo ticket may still have printed', again: 'printing') ??
                  notDone(err, 'nothing was printed'),
      );
    }
  }
}
