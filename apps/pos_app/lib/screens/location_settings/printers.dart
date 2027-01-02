part of '../location_settings_screen.dart';

/// The printers' card: the kitchen printers (on a screen of their own), what the restaurant says of itself
/// on its papers, the guest's bill, the stations a screen prints no ticket at, and the switches for what the
/// tickets of one send say about each other, which wait for the screen's Save.
mixin _LocationPrinters on _LocationSettingsCore, _LocationAsking, _LocationSearch {
  PrinterSettings? _printers; // the kitchen printers as the hub has them; null until it answers (an older hub)
  StationList? _stations; // the stations the menu prints at, with the ones missing a printer
  BillSettings? _bill; // the guest's bill as the hub has it; null from an older hub, which prints none
  RestaurantDetails? _restaurant; // what the restaurant says of itself; null from an older hub
  PrintLayoutsSettings? _printLayouts; // customizable ticket and bill profiles; null from an older hub
  TicketSkips? _ticketSkips; // the stations each screen prints no ticket at; null from an older hub

  /// Everything on the card, asked for again once a page that changes some of it was left.
  Future<void> _readPrinters() =>
      _askAll(const [_Ask.printers, _Ask.restaurant, _Ask.layouts, _Ask.bill, _Ask.skips, _Ask.tickets]);

  String _printLayoutsLine(PrintLayoutsSettings layouts) {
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
    if (mounted) await _readPrinters();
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
    ScaffoldMessenger.of(context).say(const SnackBar(content: Text('Restaurant details saved')));
    // (the layouts' samples speak of the restaurant: they are read again with what was saved)
    await _readPrinters();
  }

  /// One line on the bill: where it prints and what heads it. What heads it is the restaurant's details, which have a
  /// row of their own, whether they could be read or not; a hub older than them heads it with the lines typed under
  /// The bill.
  String _billLine(BillSettings bill) {
    final at = bill.nameOf(bill.printsAt);
    final printsAt = at == null ? 'No printer to print it at' : 'Prints at $at';
    if (!_lacks(_Ask.restaurant)) {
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
      builder: (_) =>
          lit(BillDialog(api: widget.api, token: widget.token, bill: _bill!, ownTop: _lacks(_Ask.restaurant))),
    );
    if (saved == null || !mounted) return;
    setState(() => _bill = saved);
    ScaffoldMessenger.of(context).say(const SnackBar(content: Text('The bill is saved')));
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
    ScaffoldMessenger.of(context).say(const SnackBar(content: Text('Saved: the next send prints by it')));
  }

  Future<void> _openPrinters() async {
    final lit = _lit;
    await Navigator.of(context).push(
      PosPageRoute(
        builder: (_) => lit(PrintersScreen(api: widget.api, token: widget.token)),
      ),
    );
    if (mounted) await _readPrinters();
  }

  /// One line on the printers: how many, and the stations the menu prints at that have none.
  String _printersLine(PrinterSettings printers) {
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
  /// takeout ticket. Each waits for Save. A hub older than a switch, or than a row, does not show it; one that did
  /// not give it for another reason has a row that says why.
  Widget _printersCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final printers = _printers;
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
          subtitle: Text(printers == null ? _notHere(_Ask.printers) : _printersLine(printers)),
          trailing: const Icon(Icons.chevron_right),
          onTap: _openPrinters,
        ),
        if (!_lacks(_Ask.restaurant))
          _row(
            _Ask.restaurant,
            _restaurant,
            key: 'restaurant-details',
            icon: Icons.storefront_outlined,
            title: 'Restaurant details',
            says: (restaurant) => restaurant.line,
            open: _openRestaurant,
          ),
        if (!_lacks(_Ask.layouts))
          _row(
            _Ask.layouts,
            _printLayouts,
            key: 'print-layouts',
            icon: Icons.dashboard_customize_outlined,
            title: 'Ticket and bill layouts',
            says: _printLayoutsLine,
            open: _openPrintLayouts,
          ),
        if (!_lacks(_Ask.bill))
          _row(
            _Ask.bill,
            _bill,
            key: 'bill',
            icon: Icons.receipt_long_outlined,
            title: 'The bill',
            says: _billLine,
            open: _openBill,
          ),
        if (!_lacks(_Ask.skips))
          _row(
            _Ask.skips,
            _ticketSkips,
            key: 'ticket-skips',
            icon: Icons.speaker_notes_off_outlined,
            title: 'Screens that skip a station',
            says: (skips) => ticketSkipsLine(skips, _stations),
            open: _openTicketSkips,
          ),
        if (words == null && !_lacks(_Ask.tickets))
          _without(_Ask.tickets, key: 'tickets', icon: Icons.receipt_outlined, title: 'What tickets say'),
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
