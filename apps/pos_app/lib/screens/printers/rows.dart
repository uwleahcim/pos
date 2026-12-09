part of '../printers_screen.dart';

/// The rows of the printers screen, one for each printer: made from what the hub keeps, added, removed, two
/// at one address made one, and a typed station taken onto its row.
mixin _PrintersRows on _PrintersCore {
  bool _apart = true; // the hub can print a ticket for each station of a printer (one older than that cannot)

  void _apply(PrinterSettings settings) {
    for (final row in _rows) {
      row.dispose();
    }
    _rows = [];
    // A hub that can says so on every printer; one with no printer yet is taken at its word once it has one.
    _apart = settings.printers.every((p) => p.tickets != null);
    for (final p in settings.printers) {
      final row = _PrinterRow(
        id: p.id ?? _freshId(),
        stations: p.stations,
        address: p.address,
        dialect: p.dialect,
        detected: p.detected,
        fallbacks: p.fallbacks,
        tickets: _apart ? p.tickets : null,
        groups: p.groups,
      );
      // Two printers saved with one address (an older app let that be) are one printer with both stations.
      final same = row.where.isEmpty ? null : _rows.where((r) => r.where == row.where).firstOrNull;
      _rows.add(row);
      if (same != null) _absorb(row, same);
    }
    _takeout = settings.takeoutStation;
    _bagStations = settings.bagStations == null ? null : [...settings.bagStations!];
  }

  /// An id no printer here has: p1, p2, ... (the hub keeps whatever it is given).
  String _freshId() {
    final taken = {for (final r in _rows) r.id};
    var n = 1;
    while (taken.contains('p$n')) {
      n++;
    }
    return 'p$n';
  }

  _PrinterRow _add({String? station, String address = '', FoundPrinter? identity}) {
    final row = _PrinterRow(
      id: _freshId(),
      stations: [?station],
      address: address,
      dialect: autoDialect,
      detected: identity?.dialect,
      tickets: _apart ? oneTicket : null,
    )..identity = identity;
    setState(() {
      _rows.add(row);
      _message = null;
    });
    if (address.isEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => row.addressFocus.requestFocus());
    return row;
  }

  void _remove(_PrinterRow row) => setState(() {
    _rows.remove(row);
    for (final other in _rows) {
      other.fallbacks.remove(row.id);
    }
    row.dispose();
  });

  /// [row] turns out to be the printer [into] already is: its stations and fallbacks move there, whoever
  /// fell back to it falls back to [into], and the row goes.
  void _absorb(_PrinterRow row, _PrinterRow into) {
    _rows.remove(row);
    for (final code in row.stations) {
      if (!into.stations.contains(code)) into.stations.add(code);
    }
    for (final other in _rows) {
      final at = other.fallbacks.indexOf(row.id);
      if (at >= 0) other.fallbacks[at] = into.id;
    }
    into.fallbacks.addAll(row.fallbacks);
    for (final other in _rows) {
      final kept = <String>{};
      other.fallbacks.retainWhere((id) => id != other.id && kept.add(id));
    }
    row.dispose();
  }

  /// Takes a station code typed for a station the menu does not list yet.
  void _commitStation(_PrinterRow row) {
    final code = row.stationCode.text.trim().toLowerCase();
    if (code.isNotEmpty && !row.stations.contains(code)) row.stations.add(code);
    row.stationCode.clear();
    row.stationTyped = false;
  }
}
