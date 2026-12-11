import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../hub_finder.dart';

/// The hubs found from this device (the ones that say they are on its network, and the ones the network
/// knows by name: lib/hub_finder.dart, lib/hub_by_name.dart), in one line over the box the backend addresses
/// are typed in (docs/finding-hubs.md). Each hub is a button with the name it goes by: a tap puts its address
/// into the box, where a first hub, its standby and the cloud stand in the order a terminal tries them; a hub
/// whose address is in the box is lit, and a tap takes it out again. Typing an address by hand works as
/// before, and what was typed is what the buttons follow.
///
/// The buttons are the app's own for a pick of several things (`theme.dart`'s chips: lit, no tick).
///
/// Nothing here moves by itself (docs/nothing-shifts.md). The line is there from the first frame and is one
/// button tall whatever stands in it, so a hub that is found a second later moves nothing under it; while
/// nothing is found, a button that cannot be tapped says so in the same place. And a button keeps its place
/// once it is shown: a hub found later goes to the END of the line whatever its name, and a hub that leaves
/// the network keeps its button until the screen is closed (it may only be restarting), so no button slides
/// away under a finger. Hubs that do not fit the width are reached by moving the line sideways.
class HubsFoundRow extends StatefulWidget {
  const HubsFoundRow({super.key, required this.search, required this.addresses});

  /// The search that runs while the screen is open.
  final ValueListenable<HubsFound> search;

  /// The box the addresses are typed in, one a line.
  final TextEditingController addresses;

  /// The key of a hub's button.
  static ValueKey<String> keyOf(FoundHub hub) => ValueKey('hub-found:${hub.address}');

  /// What stands in the line while no hub is found.
  static const none = ValueKey('hubs-found-none');

  @override
  State<HubsFoundRow> createState() => _HubsFoundRowState();
}

class _HubsFoundRowState extends State<HubsFoundRow> {
  final _shown = <FoundHub>[]; // every hub found while the screen is open, in the order they came

  @override
  void initState() {
    super.initState();
    widget.search.addListener(_heard);
    _shown.addAll(widget.search.value.hubs);
  }

  @override
  void didUpdateWidget(HubsFoundRow old) {
    super.didUpdateWidget(old);
    if (old.search == widget.search) return;
    old.search.removeListener(_heard);
    widget.search.addListener(_heard);
    _heard();
  }

  @override
  void dispose() {
    widget.search.removeListener(_heard);
    super.dispose();
  }

  void _heard() {
    if (!mounted) return;
    setState(() {
      for (final hub in widget.search.value.hubs) {
        if (!_shown.contains(hub)) _shown.add(hub);
      }
    });
  }

  void _tapped(FoundHub hub, bool on) {
    final typed = widget.addresses.text;
    final next = on ? withHub(typed, hub, among: _shown) : withoutHub(typed, hub);
    if (next == typed) return;
    widget.addresses.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final found = widget.search.value;
    // Two hubs that go by one name are told apart by where they are.
    final names = <String, int>{};
    for (final hub in _shown) {
      names[hub.name] = (names[hub.name] ?? 0) + 1;
    }
    String said(FoundHub hub) => names[hub.name] == 1 ? hub.name : '${hub.name} · ${Uri.parse(hub.address).host}';
    return Row(
      children: [
        Tooltip(
          message: 'Hubs found from this device',
          child: Icon(Icons.wifi_find_outlined, size: 20, color: scheme.onSurfaceVariant),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            // (a letter typed in the box may be a hub's address coming or going: the buttons follow the box)
            child: ListenableBuilder(
              listenable: widget.addresses,
              builder: (context, _) => Row(
                children: [
                  if (_shown.isEmpty)
                    FilterChip(
                      key: HubsFoundRow.none,
                      tooltip:
                          found.trouble ??
                          (found.looking
                              ? 'Looking for a hub on this network, and for one the network knows by name'
                              : 'No hub has said it is on this network, and the network knows none by name '
                                    '(pos-hub1). Its address can be typed below.'),
                      label: Text(
                        found.trouble != null
                            ? 'Cannot look for hubs here'
                            : found.looking
                            ? 'Looking for hubs…'
                            : 'No hub found',
                      ),
                      onSelected: null,
                    ),
                  for (final (index, hub) in _shown.indexed) ...[
                    if (index > 0) const SizedBox(width: 8),
                    FilterChip(
                      key: HubsFoundRow.keyOf(hub),
                      tooltip: holds(widget.addresses.text, hub)
                          ? '${hub.address} is among the addresses. Tap to take it out.'
                          : 'Found at ${hub.address}. Tap to add it.',
                      label: Text(said(hub)),
                      selected: holds(widget.addresses.text, hub),
                      onSelected: (on) => _tapped(hub, on),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
