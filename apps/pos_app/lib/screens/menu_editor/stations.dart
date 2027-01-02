part of '../menu_editor.dart';

/// The value of "A new station…" in a station list; no station code can be it.
const _newStation = '\u0000new';

/// What the route dialog returns for "nowhere else"; no station code can be it.
const _nowhere = '\u0000nowhere';

String _stationName(MenuCatalog catalog, String? code) => code == null ? 'none' : nameOf(catalog.get('station', code));

/// One line under the station: whether a printer serves it, as the hub says; nothing when it did not.
String _printsAtLine(MenuCatalog catalog, String? station, StationList? stations) {
  if (station == null) return 'No station: it prints on the first printer in the list.';
  final name = _stationName(catalog, station);
  final info = stations?.byCode(station);
  if (stations == null) return 'Prints at $name.';
  if (info?.printer != null) return 'Prints on the $name printer.';
  return 'No printer for $name yet: it prints on the first printer in the list. '
      'Add one under Location settings › Printers.';
}

/// Whether the hub keeps, per option group, the stations whose tickets leave the group off: every group it
/// sent then carries `hidden_at`. An older hub refuses the field, so the editor does not offer it there.
bool hubHidesGroups(MenuCatalog catalog) => catalog.all('group').any((g) => g.containsKey('hidden_at'));

/// The stations whose tickets leave a group's picks off (`hidden_at`; none while nobody has said).
Set<String> hiddenAt(Map<String, dynamic>? group) => {
  for (final code in group?['hidden_at'] as List? ?? const []) code as String,
};

/// Puts a group's picks on a station's tickets, or takes them off. The list is kept in the stations' own
/// order; an empty one is a manager saying every station reads the group, which the hub's menu import then
/// leaves alone.
void showOnTickets(MenuCatalog catalog, String groupKey, String station, bool shown) {
  final group = catalog.get('group', groupKey)!;
  final hidden = hiddenAt(group);
  shown ? hidden.remove(station) : hidden.add(station);
  group['hidden_at'] = [
    for (final s in catalog.stations())
      if (hidden.contains(s['code'])) s['code'] as String,
  ];
}

/// One line under the stations: which tickets list what is picked in the group, and what the others print.
String ticketsLine(MenuCatalog catalog, String groupKey) {
  final hidden = hiddenAt(catalog.get('group', groupKey));
  final stations = catalog.stations();
  final off = [
    for (final s in stations)
      if (hidden.contains(s['code'])) nameOf(s),
  ];
  final on = [
    for (final s in stations)
      if (!hidden.contains(s['code'])) nameOf(s),
  ];
  if (off.isEmpty) return 'Every station\'s ticket lists what is picked here, under the dish.';
  // a soup picked with a dish is a dish of its own: the soup station still gets it
  final dish = catalog.optionsOf(groupKey).any((o) => o['linked_variant'] != null)
      ? ' A pick that is a dish still prints at its own station.'
      : '';
  if (on.isEmpty) {
    return 'No station\'s ticket lists what is picked here: the dish prints without it. '
        'The check still shows it.$dish';
  }
  if (off.length <= on.length) {
    return 'Left off the tickets at ${_listed(off)}: the dish prints there without what is picked here. '
        'The check and the other stations still show it.$dish';
  }
  return 'Only the tickets at ${_listed(on)} list what is picked here: the dish prints at the other stations '
      'without it. The check still shows it.$dish';
}

/// "Wok 1", "Wok 1 and Wok 2", "Wok 1, Wok 2 and Fryer".
String _listed(List<String> names) =>
    names.length < 2 ? names.join() : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';

/// Asks for a new station's name and adds it to the menu; its code, or null when nothing was typed.
Future<String?> newStation(BuildContext context, MenuCatalog catalog) async {
  final name = await showDialog<String>(
    context: context,
    builder: (_) => const _TextDialog(title: 'New station', label: 'Name, e.g. "Dessert"'),
  );
  if (name == null || name.trim().isEmpty) return null;
  final code = _uniqueCode(catalog, 'station', _slug(name.trim()));
  catalog.put('station', {
    'code': code,
    'names': {'en': name.trim()},
    'printers': <String>[],
    'cross_contact': <String>[],
  });
  return code;
}

/// Where a choice sends the dish as well: "nowhere else", or one of the stations, each saying whether a
/// printer serves it.
class _RouteDialog extends StatelessWidget {
  const _RouteDialog({required this.option, required this.current, required this.stations, this.served});

  final String option;
  final String? current;
  final List<Map<String, dynamic>> stations;
  final StationList? served;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), side = boxSide(context);
    return SimpleDialog(
      title: Text('"$option" also prints the dish at'),
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(side, 0, side, 8),
          child: Text(
            'The dish, with its choices, prints at that station as well as its own: "Take out" sends it to the '
            'takeout counter to be bagged.',
            style: theme.textTheme.bodySmall,
          ),
        ),
        ListTile(
          key: const ValueKey('route:nowhere'),
          contentPadding: EdgeInsets.symmetric(horizontal: side),
          leading: Icon(current == null ? Icons.radio_button_checked : Icons.radio_button_off),
          title: const Text('Nowhere else'),
          onTap: () => Navigator.of(context).pop(_nowhere),
        ),
        for (final s in stations)
          ListTile(
            key: ValueKey('route:${s['code']}'),
            contentPadding: EdgeInsets.symmetric(horizontal: side),
            leading: Icon(current == s['code'] ? Icons.radio_button_checked : Icons.radio_button_off),
            title: Text(nameOf(s)),
            subtitle: switch (served?.byCode(s['code'] as String)) {
              null => null,
              final info => Text(info.printer == null ? 'no printer yet' : 'has a printer'),
            },
            onTap: () => Navigator.of(context).pop(s['code'] as String),
          ),
      ],
    );
  }
}
