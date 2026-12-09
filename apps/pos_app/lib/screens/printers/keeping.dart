part of '../printers_screen.dart';

/// What the hub keeps of the printers: read when the screen opens, written as Save would send it (so the
/// screen knows whether anything waits), and saved.
mixin _PrintersKeeping on _PrintersCore, _PrintersNames, _PrintersRows, _PrintersFinding, _PrintersFallbacks {
  /// What Save would send, with a station still being typed: against [_kept] it says whether anything waits
  /// to be saved. The language a printer said it speaks counts only on a printer set to Auto, which prints
  /// in it; on one set by hand it changes nothing.
  String get _edited => jsonEncode({
    'printers': [
      for (final row in _rows)
        {
          ...row.config.toJson()..remove('detected'),
          if (row.dialect == autoDialect) 'detected': row.detected,
          'typing': row.stationCode.text.trim(),
        },
    ],
    'takeout': _takeout,
    'bags': _bagsKept,
  });

  /// The stations that print a ticket for each bag as Save sends them: in the order the stations stand, and
  /// never the takeout station, which prints one for each bag anyway.
  List<String>? get _bagsKept {
    final ticked = _bagStations;
    if (ticked == null) return null;
    return [
      for (final s in _stationChoices)
        if (ticked.contains(s.code) && s.code != _takeout) s.code,
    ];
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final settings = await widget.api.printerSettings();
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _apply(settings);
        _kept = _edited;
      });
    } on ApiException catch (err) {
      if (mounted) setState(() => _loadError = err.message);
      return;
    }
    await _loadStations();
  }

  Future<void> _loadStations() async {
    try {
      final stations = await widget.api.printStations();
      if (mounted) setState(() => _stations = stations);
    } on ApiException {
      // an older hub lists no stations: the station is typed
    }
  }

  Future<void> _save() async {
    setState(() {
      for (final row in _rows) {
        _commitStation(row);
      }
    });
    for (final row in _rows) {
      if (row.stations.isEmpty) {
        setState(() => _message = 'Every printer needs a station it prints for.');
        return;
      }
      if (row.where.isEmpty) {
        setState(() => _message = 'The ${_title(row)} needs its address.');
        return;
      }
      final same = _rows.where((r) => r != row && r.where == row.where).firstOrNull;
      if (same != null) {
        setState(
          () => _message =
              'The ${_title(same)} and the ${_title(row)} have the same address, ${row.where}. One printer can '
              'print for several stations: put them on one card.',
        );
        return;
      }
    }
    final loop = _loop;
    if (loop != null) {
      setState(() => _message = loop);
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    // A printer left on Auto that has not been asked yet is asked now, so its language is saved with it.
    await Future.wait([
      for (final row in _rows)
        if (row.dialect == autoDialect && row.detected == null && row.identity == null) _identify(row),
    ]);
    if (!mounted) return;
    try {
      final saved = await widget.api.savePrinterSettings(
        widget.token,
        PrinterSettings(
          printers: [for (final row in _rows) row.config],
          takeoutStation: _takeout,
          bagStations: _bagsKept,
        ),
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = null;
        _settings = saved;
        final known = {for (final row in _rows) row.id: row.identity};
        _apply(saved);
        for (final row in _rows) {
          row.identity = known[row.id];
        }
        _kept = _edited;
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Printers saved')));
      await _loadStations();
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = err.detail?['message'] as String? ?? err.message;
      });
    }
  }
}
