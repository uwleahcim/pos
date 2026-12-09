part of '../printers_screen.dart';

/// What a list of stations or of printers found offers besides them: a station or an address to type
/// ([_other]) and another look at the network ([_again]). No station's code and no address is either.
const _other = '\u0000other';

const _again = '\u0000again';

/// What the printers screen holds that more than one of its parts reads: the printers and the stations as the
/// hub last gave them, a row for each printer as it stands on the screen, the takeout station and the stations
/// that print a ticket for each bag, what a look at the network found, and the printers as the hub keeps them
/// ([_kept]), which says against what the screen holds whether anything waits to be saved.
abstract class _PrintersCore extends State<PrintersScreen> {
  PrinterSettings? _settings;
  StationList? _stations;
  String? _loadError;
  List<_PrinterRow> _rows = [];
  String? _takeout;
  List<String>? _bagStations; // the stations that print a ticket for each bag; null on a hub that cannot
  bool _busy = false;
  String? _message;
  bool _scanning = false;
  List<FoundPrinter>? _found; // the printers the hub last found, for the list and for every row's pick
  int _scans = 0;
  String? _scanMessage;
  String _kept = ''; // the printers as the hub keeps them, written as [_edited] writes the screen's
}
