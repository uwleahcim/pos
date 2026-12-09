part of '../printers_screen.dart';

/// One printer as the screen edits it. Every row has an id, the hub's or one made here, since the other
/// printers' fallbacks name it.
class _PrinterRow {
  _PrinterRow({
    required this.id,
    List<String>? stations,
    required String address,
    required this.dialect,
    this.detected,
    List<String>? fallbacks,
    this.tickets,
    List<List<String>>? groups,
  }) : stations = List.of(stations ?? const []),
       address = TextEditingController(text: address),
       fallbacks = List.of(fallbacks ?? const []),
       groups = [for (final group in groups ?? const <List<String>>[]) List.of(group)];

  final String id;
  final List<String> stations;
  String? tickets; // one ticket for all its stations, or one for each; null with a hub that knows one way
  List<List<String>> groups; // the stations that share a ticket when each prints its own
  bool stationTyped = false; // a station the menu does not list yet is being typed
  final TextEditingController address;
  final TextEditingController stationCode = TextEditingController();
  final FocusNode addressFocus = FocusNode();
  bool picking = false; // the address is picked from the printers found, not typed
  bool looking = false; // the hub is looking for printers because this row asked
  String dialect; // auto, escpos or star
  String? detected; // the language the printer answered with, which Auto prints in
  final List<String> fallbacks;
  FoundPrinter? identity; // what the hub last said about the address
  bool identifying = false;

  String get where => address.text.trim();

  PrinterConfig get config => PrinterConfig(
    id: id,
    stations: List.of(stations),
    address: where,
    dialect: dialect,
    detected: detected,
    fallbacks: List.of(fallbacks),
    tickets: tickets,
    groups: keptGroups(stations, groups),
  );

  /// The stations of each ticket it prints for one send.
  List<List<String>> get sets => ticketSets(stations, tickets, groups);

  void dispose() {
    address.dispose();
    stationCode.dispose();
    addressFocus.dispose();
  }
}
