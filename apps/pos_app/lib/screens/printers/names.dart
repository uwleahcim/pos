part of '../printers_screen.dart';

/// What the printers screen calls a station and a printer, and the stations there are: the ones the menu
/// knows, the ones typed here, and the ones the menu prints at that no printer serves yet.
mixin _PrintersNames on _PrintersCore {
  String _nameOf(String code) => _stations?.nameOf(code) ?? code;

  /// "Wok 1 + Wok 2": every station the printer prints for.
  String _stationsOf(_PrinterRow row) => row.stations.map(_nameOf).join(' + ');

  /// "Wok 1 + Wok 2 printer", or "new printer" before it has a station.
  String _title(_PrinterRow row) => row.stations.isEmpty ? 'new printer' : '${_stationsOf(row)} printer';

  /// The stations the menu knows, the printers' own among them even when the menu does not (typed).
  List<StationInfo> get _stationChoices {
    final known = _stations?.stations ?? const <StationInfo>[];
    final extra = <StationInfo>[
      for (final code in {for (final r in _rows) ...r.stations, ?_takeout, ...?_bagStations})
        if (code.isNotEmpty && !known.any((s) => s.code == code)) StationInfo(code: code, name: code, known: false),
    ];
    return [...known, ...extra];
  }

  /// Stations the menu prints at that no printer here serves, as the hub lists them, less the rows added
  /// since (unsaved), for the suggestions.
  List<StationInfo> get _missing {
    final stations = _stations;
    if (stations == null) return const [];
    final served = {for (final r in _rows) ...r.stations};
    return [
      for (final code in stations.missing)
        if (!served.contains(code)) ?stations.byCode(code),
    ];
  }

  String _fallbackName(_PrinterRow row) => row.stations.isEmpty ? 'New printer' : _stationsOf(row);
}
