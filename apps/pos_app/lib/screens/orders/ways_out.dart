part of '../orders_screen.dart';

/// The ways out of the home screen that the menu behind More lists (docs/home-screen.md), but for the
/// waitlist and the book (`booking.dart`): each opens its screen or its dialog, and reads again what may
/// have changed there on the way back.
mixin _OrdersWaysOut on _OrdersCore, _OrdersRoster, _OrdersReads, _OrdersBooking, _OrdersChecks {
  /// The Texts screen (docs/text-inbox.md). A customer who texts for food or for a table gets it from
  /// there: **Start order** opens a to-go order with their number and name, **Book a table** the
  /// reservation form.
  Future<void> _openTexts() async {
    final staff = widget.session.staff;
    if (staff == null) return;
    final left = await Navigator.of(context).push<Object?>(
      PosPageRoute(
        builder: (_) => TextsScreen(api: widget.api, staffId: staff.staffId, device: widget.settings.device),
      ),
    );
    if (!mounted) return;
    _textsStale.mark();
    unawaited(_readTexts());
    switch (left) {
      case StartOrderFor wanted:
        await _newOrder(
          caller: Caller(number: wanted.phone, name: wanted.name.isEmpty ? null : wanted.name),
        );
      case BookTableFor wanted:
        await _bookForCaller(BookForCaller(wanted.name, wanted.phone));
    }
  }

  /// How the online orders are doing, on a screen of its own: opening it is the looking, so the alert is over
  /// on every screen. A row there that is a check on the POS opens that check.
  Future<void> _onlineOrders() async {
    final orderId = await Navigator.of(context).push<Object?>(
      PosPageRoute(
        builder: (_) => OnlineOrdersScreen(
          api: widget.api,
          by: widget.session.staff?.name ?? '',
          status: _online,
          opensChecks: true,
        ),
      ),
    );
    if (!mounted) return;
    _onlineStale.mark();
    unawaited(_readOnline());
    if (orderId is String && orderId.isNotEmpty) await _open(orderId);
  }

  /// The contests for the staff: each with where the person signed in stands, and who is in front.
  Future<void> _contests() => Navigator.of(context).push(
    PosPageRoute<void>(
      builder: (_) => ContestsScreen(api: widget.api, device: widget.settings.device, staff: widget.session.staff),
    ),
  );

  /// The notes that are up, to read again. A manager writes and changes them from there, with their PIN.
  Future<void> _notes() {
    _notesStale.mark(); // read again on the way back: a manager may have changed them
    return Navigator.of(context).push(
      PosPageRoute<void>(
        builder: (_) => ShiftNotesScreen(api: widget.api, device: widget.settings.device, staff: widget.session.staff),
      ),
    );
  }

  /// The time clock for whoever is at the screen: it asks for their own PIN, signed in or not.
  Future<void> _timeClock() => showDialog<void>(
    context: context,
    builder: (_) => TimeClockDialog(api: widget.api, device: widget.settings.device),
  );

  /// The waste log (docs/waste-log.md): anybody signed in writes down what was made and not sold.
  Future<void> _waste() => Navigator.of(context).push(
    PosPageRoute<void>(
      builder: (_) =>
          WasteScreen(api: widget.api, staffId: widget.session.staff?.staffId ?? '', device: widget.settings.device),
    ),
  );

  /// A manager says the kitchen is behind, or that it has caught up: minutes on every new quote, on every
  /// screen, until the night is over. The hub takes it from the PIN of a manager, or of someone the
  /// location handed the rush to.
  Future<void> _rush() async {
    final token = await showDialog<String>(
      context: context,
      builder: (_) => ManagerPinDialog(
        api: widget.api,
        device: widget.settings.device,
        action: 'Set the rush',
        what: 'add minutes to the quotes',
        power: 'rush',
      ),
    );
    if (token == null || !mounted) return;
    final current = _quotes?.rushAt(DateTime.fromMillisecondsSinceEpoch(widget.api.nowMs())) ?? 0;
    final minutes = await showSheet<int>(context, builder: (_) => RushSheet(current: current));
    if (minutes == null || minutes == current || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final saved = await widget.api.saveRush(token, minutes);
      if (!mounted) return;
      setState(() => _quotes = saved);
      _armClock();
      messenger.say(
        SnackBar(
          key: const ValueKey('rush-said'),
          content: Text(
            minutes == 0
                ? 'The rush is off. New orders get the usual quote.'
                : 'New to-go orders are quoted $minutes minutes longer on every screen, until closing.',
          ),
        ),
      );
    } on ApiException catch (err) {
      messenger.say(SnackBar(content: Text(notDone(err, 'the rush is as it was'))));
    }
  }

  /// The deliveries on a screen of their own: what waits to leave, and what each driver has out.
  Future<void> _deliveries() async {
    await Navigator.of(context).push(
      PosPageRoute(
        builder: (_) => DeliveriesScreen(
          api: widget.api,
          outbox: widget.outbox,
          session: widget.session,
          roster: _roster,
          onOpen: _open,
          shipday: _shipday,
        ),
      ),
    );
    if (!mounted) return;
    unawaited(_refresh());
    _shipdayStale.mark();
    unawaited(_readShipday());
  }

  /// The orders ahead (docs/catering.md): what was promised for a later time, by the day it is for, with
  /// the money on each. A tap on one opens it.
  Future<void> _ahead() async {
    await Navigator.of(context).push(
      PosPageRoute(
        builder: (_) => OrdersAheadScreen(api: widget.api, onOpen: _open, onOlder: _olderChecks),
      ),
    );
    if (mounted) unawaited(_refresh());
  }

  /// The checks nobody closed for days (docs/left-open.md), which the lists only count: to look through, to
  /// open, and for a manager to close in one go. The list is read again on the way back.
  Future<void> _olderChecks() async {
    await Navigator.of(context).push(
      PosPageRoute<void>(
        builder: (_) => LeftOpenScreen(api: widget.api, device: widget.settings.device, onOpen: _open),
      ),
    );
    if (mounted) unawaited(_refresh());
  }

  /// The night as it stands on one screen (docs/today.md), behind the PIN of whoever may see the reports.
  Future<void> _today() async {
    Set<String>? holds;
    final token = await showDialog<String>(
      context: context,
      builder: (_) => ManagerPinDialog(
        api: widget.api,
        device: widget.settings.device,
        action: 'Open Today',
        what: "see today's figures",
        power: 'reports',
        onPowers: (powers) => holds = powers,
      ),
    );
    if (token == null || !mounted) return;
    await Navigator.of(context).push(
      PosPageRoute(
        builder: (_) => TodayScreen(
          api: widget.api,
          token: token,
          holds: holds,
          by: widget.session.staff?.name,
          device: widget.settings.device,
        ),
      ),
    );
  }

  /// The guest list (docs/guest-list.md), behind the PIN of whoever may read it: every customer by their
  /// number, to find, to open and to put right. The same list as the row in Location, one tap from here.
  Future<void> _guests() async {
    final token = await showDialog<String>(
      context: context,
      builder: (_) => ManagerPinDialog(
        api: widget.api,
        device: widget.settings.device,
        action: 'Open the guest list',
        what: 'see the guest list',
        power: 'guests',
      ),
    );
    if (token == null || !mounted) return;
    await Navigator.of(context).push(
      PosPageRoute(
        builder: (_) => GuestsScreen(api: widget.api, token: token, device: widget.settings.device),
      ),
    );
  }

  /// Dedicated Reports & operations hub, behind the PIN of whoever may read the reports.
  Future<void> _reportsHub() async {
    Set<String>? holds;
    final token = await showDialog<String>(
      context: context,
      builder: (_) => ManagerPinDialog(
        api: widget.api,
        device: widget.settings.device,
        action: 'Open Reports',
        what: 'see the reports',
        power: 'reports',
        onPowers: (powers) => holds = powers,
      ),
    );
    if (token == null || !mounted) return;
    await Navigator.of(context).push(
      PosPageRoute(
        builder: (_) => ReportsHubScreen(
          api: widget.api,
          token: token,
          holds: holds,
          staffId: widget.session.staff?.staffId,
          by: widget.session.staff?.name,
          device: widget.settings.device,
        ),
      ),
    );
  }

  Future<void> _openDisplay([Spot? spot]) => showDialog<void>(
    context: context,
    builder: (_) => DisplayDialog(session: widget.session, settings: widget.settings, spot: spot),
  );

  Future<void> _openSettings([Spot? spot]) {
    final powers = widget.api.powers.value;
    final role = widget.session.staff?.role;
    return Navigator.of(context).push(
      PosPageRoute(
        builder: (_) => SettingsScreen(
          settings: widget.settings,
          api: widget.api,
          relay: widget.relay,
          phone: widget.phone,
          push: widget.push,
          screen: widget.callScreen,
          camera: widget.camera,
          bell: widget.bell,
          finder: widget.finder,
          spot: spot,
          onOpenDisplay: _openDisplay,
          onOpenLocation: powers.opensLocation(role) ? (entry) => _location(Spot.key(entry.row)) : null,
        ),
      ),
    );
  }

  /// What a manager sets for the whole location (coursing, quote times) and reads of it (the day, the
  /// sales), behind a PIN. The screen shows what the PIN's owner may open (docs/roles.md): everything to a
  /// manager, and to anyone else what the location handed their role.
  Future<void> _location([Spot? initialSpot]) async {
    Set<String>? holds;
    final token = await showDialog<String>(
      context: context,
      builder: (_) => ManagerPinDialog(
        api: widget.api,
        device: widget.settings.device,
        action: 'Open location settings',
        what: 'change location settings',
        power: null,
        onPowers: (powers) => holds = powers,
      ),
    );
    if (token == null || !mounted) return;
    await Navigator.of(context).push(
      PosPageRoute(
        builder: (_) => LocationSettingsScreen(
          api: widget.api,
          token: token,
          holds: holds,
          staffId: widget.session.staff?.staffId,
          by: widget.session.staff?.name,
          device: widget.settings.device,
          camera: widget.camera,
          tags: widget.tags,
          initialSpot: initialSpot,
          onOpenTerminalSettings: _openSettings,
          onOpenDisplay: _openDisplay,
        ),
      ),
    );
  }
}
