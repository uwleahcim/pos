part of '../printers_screen.dart';

/// Finding a printer: the hub is asked what stands at an address, has a look at the network for printers, and
/// a row's address is picked from the ones it found.
mixin _PrintersFinding on _PrintersCore, _PrintersNames, _PrintersRows {
  /// Asks the hub what the printer at the row's address is; Auto prints in the language it answers with.
  Future<void> _identify(_PrinterRow row) async {
    final address = row.where;
    if (address.isEmpty) return;
    setState(() => row.identifying = true);
    try {
      final found = await widget.api.identifyPrinter(widget.token, address);
      if (!mounted || !_rows.contains(row)) return;
      setState(() {
        row.identifying = false;
        if (row.where != address) return; // the address changed while the hub was asking
        row.identity = found;
        if (found.dialect != null) row.detected = found.dialect;
      });
    } on ApiException catch (err) {
      if (!mounted || !_rows.contains(row)) return;
      setState(() {
        row.identifying = false;
        _message = err.message;
      });
    }
  }

  /// This terminal's addresses and the hub's, which name the subnets to look on.
  Future<List<String>> _scanHints() async {
    final hints = <String>[
      ...?widget.addresses,
      for (final endpoint in widget.api.settings.endpoints)
        if (Uri.tryParse(endpoint)?.host case final host? when host.isNotEmpty) host,
    ];
    if (widget.addresses == null) {
      try {
        for (final interface in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
          hints.addAll(interface.addresses.map((a) => a.address));
        }
      } on Object {
        // a platform without interface listing: the hub's own addresses still name a subnet
      }
    }
    return hints;
  }

  /// Has the hub look for printers. What it finds serves the list at the foot of the screen and every
  /// row's pick, and tells the rows already at one of those addresses what their printer is. Returns what
  /// went wrong, or null.
  Future<String?> _scan() async {
    setState(() {
      _scanning = true;
      _scanMessage = null;
    });
    try {
      final found = await widget.api.discoverPrinters(widget.token, addresses: await _scanHints());
      if (!mounted) return null;
      setState(() {
        _scanning = false;
        _found = found;
        _scans++;
        _scanMessage = found.isEmpty ? 'No printer answered on port 9100 on the networks the hub looked at.' : null;
        for (final row in _rows) {
          final one = found.where((f) => f.address == row.where).firstOrNull;
          if (one == null) continue;
          row.identity = one;
          if (one.dialect != null) row.detected = one.dialect;
        }
      });
      return null;
    } on ApiException catch (err) {
      if (!mounted) return err.message;
      setState(() {
        _scanning = false;
        _scanMessage = err.message;
      });
      return err.message;
    }
  }

  /// The magnifier: the address turns into a list of the printers on the network to pick from. The hub
  /// looks for them the first time, and again when "Look again" is picked.
  Future<void> _pick(_PrinterRow row, {bool again = false}) async {
    if (_found == null || again) {
      setState(() => row.looking = true);
      final failed = await _scan();
      if (!mounted || !_rows.contains(row)) return;
      setState(() => row.looking = false);
      if (failed != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failed)));
        if (_found == null) return;
      }
    }
    setState(() => row.picking = true);
  }

  /// A choice from the list of printers found: an address, "Look again", or "Other" (back to typing).
  void _picked(_PrinterRow row, String? value) {
    if (value == null) return;
    if (value == _other) {
      setState(() => row.picking = false);
      WidgetsBinding.instance.addPostFrameCallback((_) => row.addressFocus.requestFocus());
      return;
    }
    if (value == _again) {
      _pick(row, again: true);
      return;
    }
    final found = _found?.where((f) => f.address == value).firstOrNull;
    final same = _rows.where((r) => r != row && r.where == value).firstOrNull;
    if (same != null) {
      // That printer has a card already: this one's stations go on it.
      final moved = [
        for (final code in row.stations)
          if (!same.stations.contains(code)) _nameOf(code),
      ];
      final was = _stationsOf(same);
      setState(() => _absorb(row, same));
      final what = was.isEmpty ? value : '$value already prints for $was';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            moved.isEmpty
                ? '$what: add the station on its card.'
                : '$what: ${moved.join(' and ')} ${moved.length == 1 ? 'was' : 'were'} added to it.',
          ),
        ),
      );
      return;
    }
    if (value == row.where) return;
    setState(() {
      row.address.text = value;
      row.identity = found;
      row.detected = found?.dialect;
    });
    if (found?.dialect == null && row.dialect == autoDialect) _identify(row);
  }
}
