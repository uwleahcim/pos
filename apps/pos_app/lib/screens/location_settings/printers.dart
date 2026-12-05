part of '../location_settings_screen.dart';

/// The printers' card: the kitchen printers (on a screen of their own), what the restaurant says of itself
/// on its papers, the guest's bill, the stations a screen prints no ticket at, and the switches for what the
/// tickets of one send say about each other, which wait for the screen's Save.
mixin _LocationPrinters on _LocationSettingsCore, _LocationSearch {
  PrinterSettings? _printers; // the kitchen printers as the hub has them; null until it answers (an older hub)
  StationList? _stations; // the stations the menu prints at, with the ones missing a printer
  BillSettings? _bill; // the guest's bill as the hub has it; null from an older hub, which prints none
  RestaurantDetails? _restaurant; // what the restaurant says of itself; null from an older hub
  PrintLayoutsSettings? _printLayouts; // customizable ticket and bill profiles; null from an older hub
  TicketSkips? _ticketSkips; // the stations each screen prints no ticket at; null from an older hub

  Future<void> _loadPrinters() async {
    try {
      final printers = await widget.api.printerSettings();
      final stations = await widget.api.printStations();
      if (!mounted) return;
      setState(() {
        _printers = printers;
        _stations = stations;
      });
    } on ApiException {
      // an older hub without printer settings: the card says so
    }
    try {
      final words = await widget.api.ticketWords();
      if (mounted) setState(() => _ticketWords = words);
    } on ApiException {
      // an older hub prints none of the lines: the card shows no switch for them
    }
    try {
      final bill = await widget.api.billSettings();
      if (mounted) setState(() => _bill = bill);
    } on ApiException {
      // nothing answered about the bill: the card shows no row for it
    }
    try {
      final restaurant = await widget.api.restaurantDetails();
      if (mounted) setState(() => _restaurant = restaurant);
    } on ApiException {
      // nothing answered about the restaurant's details: the card shows no row for them
    }
    try {
      final layouts = await widget.api.printLayouts();
      if (mounted) setState(() => _printLayouts = layouts);
    } on ApiException {
      // nothing answered about paper layouts: the card shows no row for them
    }
    try {
      final skips = await widget.api.ticketSkips();
      if (mounted) setState(() => _ticketSkips = skips);
    } on ApiException {
      // nothing answered about the screens that skip a station: the card shows no row for them
    }
  }

  String get _printLayoutsLine {
    final layouts = _printLayouts!;
    final total = layouts.profiles.length;
    final edited = layouts.customizedCount;
    final base = '$total ${total == 1 ? 'profile' : 'profiles'} for tickets, bills, receipts and labels';
    return edited == 0 ? base : '$base · $edited customized';
  }

  Future<void> _openPrintLayouts() async {
    final lit = _lit;
    await Navigator.of(context).push(
      PosPageRoute(
        builder: (_) => lit(PrintLayoutsScreen(api: widget.api, token: widget.token)),
      ),
    );
    if (mounted) await _loadPrinters();
  }

  /// The restaurant's own details, on a page of their own: what heads a bill, and what a layout can print
  /// besides.
  Future<void> _openRestaurant() async {
    final lit = _lit;
    final saved = await Navigator.of(context).push<RestaurantDetails>(
      PosPageRoute(
        builder: (_) => lit(RestaurantDetailsScreen(api: widget.api, token: widget.token, details: _restaurant)),
      ),
    );
    if (saved == null || !mounted) return;
    setState(() => _restaurant = saved);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Restaurant details saved')));
    // (the layouts' samples speak of the restaurant: they are read again with what was saved)
    await _loadPrinters();
  }

  /// One line on the bill: where it prints and what heads it. What heads it is the restaurant's details,
  /// which have a row of their own; a hub older than them heads it with the lines typed under The bill.
  String get _billLine {
    final bill = _bill!;
    final at = bill.nameOf(bill.printsAt);
    final printsAt = at == null ? 'No printer to print it at' : 'Prints at $at';
    if (_restaurant != null) {
      final foot = bill.footer.where((line) => line.isNotEmpty).firstOrNull;
      return [printsAt, foot == null ? 'nothing at its foot' : 'closes with "$foot"'].join(' · ');
    }
    final head = bill.header.where((line) => line.isNotEmpty).firstOrNull;
    return [printsAt, head == null ? 'no heading yet' : 'headed "$head"'].join(' · ');
  }

  Future<void> _openBill() async {
    final lit = _lit;
    final saved = await showDialog<BillSettings>(
      context: context,
      builder: (_) => lit(BillDialog(api: widget.api, token: widget.token, bill: _bill!, ownTop: _restaurant == null)),
    );
    if (saved == null || !mounted) return;
    setState(() => _bill = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The bill is saved')));
  }

  Future<void> _openTicketSkips() async {
    final lit = _lit;
    final saved = await showDialog<TicketSkips>(
      context: context,
      builder: (_) => lit(
        TicketSkipsDialog(
          api: widget.api,
          token: widget.token,
          skips: _ticketSkips!,
          stations: _stations?.stations ?? const [],
          devices: _devices,
          device: widget.device,
        ),
      ),
    );
    if (saved == null || !mounted) return;
    setState(() => _ticketSkips = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved: the next send prints by it')));
  }

  Future<void> _openPrinters() async {
    final lit = _lit;
    await Navigator.of(context).push(
      PosPageRoute(
        builder: (_) => lit(PrintersScreen(api: widget.api, token: widget.token)),
      ),
    );
    if (mounted) await _loadPrinters();
  }

  /// One line on the printers: how many, and the stations the menu prints at that have none.
  String get _printersLine {
    final printers = _printers;
    if (printers == null) return 'The hub has not answered about printers (an older hub: update it)';
    final count = printers.printers.length;
    final head = count == 0
        ? 'No printer yet'
        : '$count ${count == 1 ? 'printer' : 'printers'}'
              '${printers.source == 'env' ? ' from the hub\'s POS_PRINTERS' : ''}';
    final missing = _stations?.missing ?? const [];
    if (missing.isEmpty) return count == 0 ? '$head: add the kitchen\'s printers' : head;
    final names = missing.map((code) => _stations!.nameOf(code)).join(', ');
    return '$head · no printer for $names';
  }

  /// The printers (on their own screen) and, under them, what the tickets say beyond their dishes: two switches
  /// for what the tickets of one send say about each other, and one for PAID or NOT PAID on a to-go order's
  /// takeout ticket. Each waits for Save. A hub older than a switch does not show it.
  Widget _printersCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final missing = _stations?.missing.isNotEmpty ?? false;
    final words = _ticketWordsDraft ?? _ticketWords;
    void set(TicketWords next) => setState(() => _ticketWordsDraft = next);
    return ExpressiveCardGroup(
      children: [
        ListTile(
          key: const ValueKey('printers'),
          leading: Icon(
            missing ? Icons.print_disabled_outlined : Icons.print_outlined,
            color: missing ? scheme.error : null,
          ),
          title: const Text('Printers'),
          subtitle: Text(_printersLine),
          trailing: const Icon(Icons.chevron_right),
          onTap: _openPrinters,
        ),
        if (_restaurant case final restaurant?)
          ListTile(
            key: const ValueKey('restaurant-details'),
            leading: const Icon(Icons.storefront_outlined),
            title: const Text('Restaurant details'),
            subtitle: Text(restaurant.line),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openRestaurant,
          ),
        if (_printLayouts != null)
          ListTile(
            key: const ValueKey('print-layouts'),
            leading: const Icon(Icons.dashboard_customize_outlined),
            title: const Text('Ticket and bill layouts'),
            subtitle: Text(_printLayoutsLine),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openPrintLayouts,
          ),
        if (_bill != null)
          ListTile(
            key: const ValueKey('bill'),
            leading: const Icon(Icons.receipt_long_outlined),
            title: const Text('The bill'),
            subtitle: Text(_billLine),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openBill,
          ),
        if (_ticketSkips case final skips?)
          ListTile(
            key: const ValueKey('ticket-skips'),
            leading: const Icon(Icons.speaker_notes_off_outlined),
            title: const Text('Screens that skip a station'),
            subtitle: Text(ticketSkipsLine(skips, _stations)),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openTicketSkips,
          ),
        if (words != null) ...[
          SwitchListTile(
            key: const ValueKey('tickets-numbered'),
            value: words.numbered,
            onChanged: _saving ? null : (on) => set(words.copyWith(numbered: on)),
            title: const Text('Number the tickets of one send'),
            subtitle: const Text('"Ticket 2 of 3", when more than one station is cooking'),
          ),
          SwitchListTile(
            key: const ValueKey('tickets-also-at'),
            value: words.alsoAt,
            onChanged: _saving ? null : (on) => set(words.copyWith(alsoAt: on)),
            title: const Text('Name the other stations on each ticket'),
            subtitle: const Text('"Also at: Wok 2, Sushi Bar", so a cook can time a dish against them'),
          ),
          if (words.paid case final paid?)
            SwitchListTile(
              key: const ValueKey('tickets-paid'),
              value: paid,
              onChanged: _saving ? null : (on) => set(words.copyWith(paid: on)),
              title: const Text('Print PAID or NOT PAID on to-go orders'),
              subtitle: const Text("On the takeout station's ticket, with what is still to collect"),
            ),
          if (words.moved case final moved?)
            SwitchListTile(
              key: const ValueKey('tickets-moved'),
              value: moved,
              onChanged: _saving ? null : (on) => set(words.copyWith(moved: on)),
              title: const Text('Tell the kitchen when a table moves'),
              subtitle: const Text('A MOVED slip at each station still cooking for it, with the new table'),
            ),
          if (words.pack case final pack?)
            SwitchListTile(
              key: const ValueKey('tickets-pack'),
              value: pack,
              onChanged: _saving ? null : (on) => set(words.copyWith(pack: on)),
              title: const Text('Print a pack sheet with a catering order'),
              subtitle: const Text(
                'With its first tickets, where to-go orders are packed: every dish with a box to tick',
              ),
            ),
        ],
      ],
    );
  }
}
