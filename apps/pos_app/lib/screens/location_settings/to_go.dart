part of '../location_settings_screen.dart';

/// What a to-go order is promised and asked, and how a delivery is priced and sent: the quote times, the
/// to-go question, the delivery fee, live traffic, the list of addresses, and Shipday. Each row opens a
/// dialog that saves by itself and says in one line how it stands; Shipday's two switches wait for the
/// screen's Save.
mixin _LocationToGo on _LocationSettingsCore, _LocationSearch {
  Quotes? _quotes;
  ShipdaySetting? _shipdayPickup; // the restaurant as Shipday is told it; null from a hub that sends it nothing
  BagQuestion? _bag; // the to-go question as the hub has it; null until it answers (an older hub)
  DeliveryFees? _fees; // what a delivery costs, as the hub has it; null until it answers (an older hub)
  LiveDrive? _live; // live traffic for deliveries, as the hub has it; null until it answers (an older hub)
  DriveLookups? _lookups; // which map service is asked first for a delivery's drive; null from an older hub
  AddressListSetting? _addressList; // the list of addresses while typing; null until the hub answers

  Future<void> _quoteTimes() async {
    final lit = _lit;
    final saved = await showDialog<Quotes>(
      context: context,
      builder: (_) => lit(QuotesDialog(api: widget.api, token: widget.token, quotes: _quotes ?? const Quotes())),
    );
    if (saved == null || !mounted) return;
    setState(() => _quotes = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Quote times saved')));
  }

  Future<void> _bagQuestion() async {
    final lit = _lit;
    final saved = await showDialog<BagQuestion>(
      context: context,
      builder: (_) => lit(BagQuestionDialog(api: widget.api, token: widget.token, question: _bag!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _bag = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('To-go question saved')));
  }

  Future<void> _deliveryFee() async {
    final lit = _lit;
    final saved = await showDialog<DeliveryFees>(
      context: context,
      builder: (_) =>
          lit(DeliveryFeeDialog(api: widget.api, token: widget.token, fees: _fees!, lookups: _lookups?.distance)),
    );
    // the order of the map services was saved before the prices: read as it stands whatever came of those
    unawaited(_readLookups());
    if (saved == null || !mounted) return;
    setState(() => _fees = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Delivery fee saved')));
    unawaited(_readLive()); // the restaurant's address is live traffic's too
  }

  /// Which map services are asked about a delivery's drive, in which order, and how each stands today.
  Future<void> _readLookups() async {
    try {
      final lookups = await widget.api.driveLookups();
      if (mounted) setState(() => _lookups = lookups);
    } on ApiException {
      // nothing answered about the order: the dialogs show none
    }
  }

  /// Live traffic as the hub has it, with what the hub says it still takes.
  Future<void> _readLive() async {
    try {
      final live = await widget.api.liveDrive();
      if (mounted) setState(() => _live = live);
    } on ApiException {
      // nothing answered about live traffic: the row says so
    }
  }

  Future<void> _liveTraffic() async {
    final lit = _lit;
    final saved = await showDialog<LiveDrive>(
      context: context,
      builder: (_) => lit(
        LiveDriveDialog(
          api: widget.api,
          token: widget.token,
          setting: _live!,
          priced: _fees?.asks ?? false,
          delivery: (_quotes ?? const Quotes()).baseFor('delivery'),
          lookups: _lookups?.traffic,
        ),
      ),
    );
    unawaited(_readLookups());
    if (saved == null || !mounted) return;
    setState(() => _live = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Live traffic saved')));
  }

  /// The list of addresses as the hub has it, with whether the hub has a map service for it.
  Future<void> _readAddressList() async {
    try {
      final setting = await widget.api.addressList();
      if (mounted) setState(() => _addressList = setting);
    } on ApiException {
      // nothing answered about the list of addresses: the row says so
    }
  }

  Future<void> _addressListSetting() async {
    final lit = _lit;
    final saved = await showDialog<AddressListSetting>(
      context: context,
      builder: (_) => lit(AddressListDialog(api: widget.api, token: widget.token, setting: _addressList!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _addressList = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Address list saved')));
  }

  /// What Shipday is told of the restaurant with a delivery the POS sends it: its name and the address a
  /// driver picks up at. Saved in its dialog, like the delivery fee; the two switches beside it wait for Save.
  Future<void> _shipdayPickupSetting() async {
    final lit = _lit;
    final saved = await showDialog<ShipdaySetting>(
      context: context,
      builder: (_) => lit(ShipdayPickupDialog(api: widget.api, token: widget.token, setting: _shipdayPickup!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _shipdayPickup = saved.sends ? saved : _shipdayPickup);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Shipday pickup saved')));
  }

  /// One line on the to-go question: what it offers, or that nothing is asked.
  String get _bagSummary {
    final bag = _bag;
    if (bag == null) return 'The hub has not answered about the to-go question (an older hub: update it)';
    if (!bag.asks) return 'Off: a to-go order is sent with nothing asked';
    return 'Asked before a to-go order is sent: ${[for (final choice in bag.choices) choice.name].join(', ')}';
  }

  /// One line on what a delivery costs: the prices, or that nothing is charged.
  String get _feesSummary {
    final fees = _fees;
    if (fees == null) return 'The hub has not answered about the delivery fee (an older hub: update it)';
    if (!fees.asks) return 'Off: nothing is added to a delivery for the trip';
    final prices = [for (final band in fees.bands) '${feeWords(band.fee)} up to ${band.upTo} ${feeUnit(fees.by)}'];
    return '${prices.join(', ')}${fees.offersCustom ? ', custom fee further out' : ''}'
        '${fees.taxed ? ' · taxed' : ''}${fees.lookup ? ' · distance looked up' : ''}';
  }

  /// One line on live traffic: off, what a delivery for now is promised, or what is still missing for it.
  String get _liveSummary {
    final live = _live;
    if (live == null) return 'The hub has not answered about live traffic (an older hub: update it)';
    if (!live.enabled) return 'Off: a delivery is promised the minutes set for Delivery';
    final missing = LiveDriveDialog.missing(live, priced: _fees?.asks ?? false, lookups: _lookups?.traffic);
    if (missing != null) return 'On, but not used yet. $missing';
    return 'On: a delivery for now is promised ${live.before} min and the drive as the roads are';
  }

  String get _quotesSummary {
    final quotes = _quotes;
    if (quotes == null) return 'Loading…';
    final channels = [
      for (final c in const ['counter', 'phone', 'online', 'delivery', 'catering'])
        '${channelLabel(c)} ${quotes.baseFor(c)}',
    ].join(' · ');
    final big = quotes.extraFor(quotes.bigDishes) > 0
        ? ' · ${quotes.bigDishes} dishes or more +${quotes.bigMinutes}'
        : '';
    return '$channels min$big';
  }

  /// Whether what Shipday says of a delivery moves its check (docs/shipday.md, "Shipday moves the check"),
  /// with the rest of what the location says of its deliveries. On to start, as the owner chose; off for a
  /// house that wants Out and Delivered tapped on the POS. It waits for Save. A hub older than it follows
  /// nothing and shows no switch; one without a key for Shipday has nothing to follow, whatever this says.
  Widget _shipdaySwitch() {
    final moves = _shipdayMovesDraft ?? _shipdayMoves ?? true;
    return SwitchListTile(
      key: const ValueKey('shipday-moves'),
      secondary: const Icon(Icons.local_shipping_outlined),
      value: moves,
      onChanged: _saving ? null : (on) => setState(() => _shipdayMovesDraft = on),
      title: const Text('Shipday moves the check'),
      subtitle: Text(
        moves
            ? 'Picked up in Shipday takes a check Out, delivered closes it unless money is due. The POS sends '
                  'no text for it'
            : 'A check stays where it is whatever Shipday says: Out and Delivered are tapped on the POS',
      ),
    );
  }

  /// Whether a delivery's check marked Ready on the POS tells Shipday it is ready for pickup (docs/shipday.md,
  /// "Saying it is ready for pickup"), under the other thing the location says of Shipday. On to start, as
  /// the owner chose; off for a house that tells Shipday by the button alone. It waits for Save. A hub older
  /// than it shows no switch; one without a key for Shipday has nobody to tell, whatever this says.
  Widget _shipdayReadySwitch() {
    final tells = _shipdayTellsDraft ?? _shipdayTells ?? true;
    return SwitchListTile(
      key: const ValueKey('shipday-ready'),
      secondary: const Icon(Icons.shopping_bag_outlined),
      value: tells,
      onChanged: _saving ? null : (on) => setState(() => _shipdayTellsDraft = on),
      title: const Text('Ready tells Shipday'),
      subtitle: Text(
        tells
            ? "A delivery's check marked Ready tells Shipday it is ready for pickup, once. The button on the "
                  "delivery's card under Deliveries stays for the odd one"
            : "Shipday is told a delivery is ready only by Ready for pickup on its card under Deliveries",
      ),
    );
  }

  /// Where Shipday's drivers pick up a delivery the POS sent it (docs/shipday.md, "Sending a POS delivery to
  /// Shipday"): the restaurant's name and address as Shipday is told them, which a tap sets. It says so
  /// where Shipday would be told neither: nothing can be sent then. A hub older than sending shows no row.
  Widget _shipdayPickupRow() {
    final told = _shipdayPickup?.pickup ?? const ShipdayPickup();
    final lacks = told.lacks;
    return ListTile(
      key: const ValueKey('shipday-pickup'),
      leading: const Icon(Icons.storefront_outlined),
      title: const Text('Shipday pickup'),
      subtitle: Text(
        lacks == null
            ? 'A delivery sent to Shipday from the POS is picked up at ${told.words}'
            : 'Shipday needs $lacks before a delivery can be sent to it from the POS',
        style: lacks == null ? null : TextStyle(color: Theme.of(context).colorScheme.error),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: _shipdayPickupSetting,
    );
  }
}
