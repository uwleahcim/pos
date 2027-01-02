part of '../orders_screen.dart';

/// What is done when the hub says that the table of a new check has one already, by that check's id.
typedef TableIsTaken = Future<void> Function(String theirs);

/// Opening a check from the home screen: one that is there, a new to-go order, a new bar tab, a new table's
/// check; and the steps of a to-go order that the list offers on its row.
mixin _OrdersChecks on _OrdersCore, _OrdersRoster, _OrdersReads, _OrdersBooking {
  bool _ordering = false; // a new to-go order is open with nothing on it yet: a call brings up no second one
  bool _allergensAsked = false; // the menu's allergens were asked for, before the first check opened

  /// Sees to one tap that opens a check ([does]), and to no other until its check is on the screen or
  /// nothing came of it (docs/one-tap-one-check.md). A check on its way up asks the hub a few things
  /// first, and a hub that is slow to answer leaves the map and the list as they were for a second or two:
  /// the same table tapped again meanwhile opened a second check for it, and another screen over the
  /// first. A tap that comes meanwhile does nothing; the map outlines the [table] that was tapped, so the
  /// person sees theirs was taken.
  ///
  /// Only taps wait their turn. A call that is picked up opens its order whatever else is opening
  /// (`calls.dart`).
  Future<void> _oneTap(Future<void> Function() does, {String? table}) async {
    if (_tap != null) return;
    final tap = _tap = Object();
    if (table != null) setState(() => _openingAt = table);
    try {
      await does();
    } finally {
      if (identical(_tap, tap)) _tapSeenTo();
    }
  }

  /// The tap was seen to: its check is going up on the screen, or nothing came of it. The next one counts.
  void _tapSeenTo() {
    _tap = null;
    if (_openingAt == null) return;
    if (mounted) {
      setState(() => _openingAt = null);
    } else {
      _openingAt = null;
    }
  }

  /// **To go**, tapped or brought up by a call: the order's screen opens at once, and nothing is asked
  /// first (docs/order-details.md). The name, the number, the channel, when it is for and how it leaves are
  /// said on the order, at any time; the name may stay empty. The order is for now and for the counter
  /// until somebody says otherwise; with a caller on the phone, or just off it, or [caller] from a desk
  /// phone or a text, it is a phone order that starts with the number and the caller-ID name.
  ///
  /// No hub and no outbox has the order until something is put on it: one that is left with nothing rung
  /// in and nothing said of its customer never was an order, and took no number. The hub numbers it when
  /// its create arrives; the quote comes from the hub's settings per channel.
  Future<void> _newOrder({Caller? caller}) async {
    if (_ordering) return;
    _ordering = true;
    try {
      final who = caller ?? widget.phone?.callerForOrder;
      final staff = widget.session.staff;
      final name = who?.displayName ?? '';
      final phone = who?.formatted ?? '';
      await _open(
        widget.outbox.newId(),
        opening: Changed([
          Fields.orderType('takeout'),
          Fields.channel(who == null ? 'counter' : 'phone'),
          if (name.isNotEmpty) Fields.customerName(name),
          if (phone.isNotEmpty) Fields.phone(phone),
          Fields.locale('en'),
          Fields.stage('new'),
          if (staff != null) ...[Fields.server(staff.name), Fields.serverId(staff.staffId)],
        ]),
        quotes: _quotesNow(),
        // once it is an order, the next call gets one of its own
        onStarted: () => _ordering = false,
      );
    } finally {
      _ordering = false;
    }
  }

  /// A bar tab: a check with no table, rung in and sent like a table's. It opens at once, with nothing
  /// asked: its name is typed on the tab, at any time, and may stay empty (docs/order-details.md). It is
  /// found again in the list of checks (the Tabs chip, or its name in the search) and is on no floor map
  /// until the party sits down and it is given a table ([_seatAt]). One that is left with nothing rung in
  /// and no name never was a tab.
  Future<void> _newTab() => _oneTap(() async {
    final staff = widget.session.staff;
    await _open(
      widget.outbox.newId(),
      opening: Changed([
        Fields.orderType('dine_in'),
        Fields.tab(true),
        if (staff != null) ...[Fields.server(staff.name), Fields.serverId(staff.staffId)],
      ]),
    );
  });

  /// Ready sends the customer their text (the hub does, once); picked up closes the check. An order a
  /// deposit was taken on is asked for the rest as it is handed over (docs/catering.md): cash or paid
  /// elsewhere, or not now, which closes the check with the rest still due, as an order nothing was paid on
  /// always closed.
  Future<void> _setStage(Order order, String stage) =>
      setToGoStage(context, outbox: widget.outbox, order: order, stage: stage, by: widget.session.staff?.name);

  /// A delivery leaves (docs/delivery.md): asks which driver takes it, and says so on the order. Nothing
  /// is written when nobody is picked.
  Future<void> _sendOut(Order order) async {
    final driver = await DriverPicker.ask(
      context,
      drivers: _roster.drivers,
      deliveries: deliveriesOf(_orders, DateTime.now()),
    );
    if (driver == null || !mounted) return;
    await widget.outbox.addAll(order.orderId, [
      fieldsOp(
        outFields(driver, widget.api.nowMs()), // by the hub's clock: every screen reads when it left
        by: widget.session.staff?.name,
        byId: widget.session.staff?.staffId,
      ),
    ]);
  }

  /// Opens a new check with these fields, stamped with its server, and shows it. The server is whoever is
  /// signed in, unless a host or manager sat the party [for_] someone else: then the check is that person's,
  /// the log keeps who sat it, and the screen stays on the floor for the next party. [free] says the check
  /// is opened by a tap on a table this screen's map showed free (docs/one-tap-one-check.md): should the
  /// hub say that the table has a check already, that one is shown, or, for a party off a list, [taken] is
  /// told which one it is and asks. [queued] is called once the check is on its way to the hub.
  Future<void> _create(
    Changed fields, {
    StaffMember? for_,
    String? label,
    String? orderId,
    bool free = false,
    TableIsTaken? taken,
    VoidCallback? queued,
  }) async {
    final staff = widget.session.staff;
    final given = for_ != null && for_.staffId != staff?.staffId;
    orderId ??= widget.outbox.newId();
    // Whoever stays on the floor hears whose table it is once the hub has taken the check, where there is a
    // question to ask if it does not. With no hub in reach nothing is waited for.
    final asks = given && taken != null && !widget.api.connection.value.capturing;
    // opened by a tap on a table the map showed free, and shown next: should the hub say the table has a
    // check already, that one is shown ([_open]) and nothing is said of a refusal
    if (free && (!given || asks)) widget.outbox.willOpen(orderId);
    final [opId] = await widget.outbox.addAll(orderId, [
      given
          ? createOp(
              fields,
              server: for_.name,
              serverId: for_.staffId,
              by: staff?.name,
              byId: staff?.staffId,
              free: free,
            )
          : createOp(fields, server: staff?.name, serverId: staff?.staffId, free: free),
    ]);
    unawaited(widget.photos.capture('create', opId: opId));
    queued?.call();
    if (!mounted) return;
    if (!given) return _open(orderId, taken: taken);
    if (asks) {
      await widget.outbox.flush();
      if (!mounted) return;
      if (widget.outbox.tableHas(orderId) case final theirs?) return taken(theirs);
      widget.outbox.wontOpen(orderId); // (nothing answered: what a hub says of it later is said in words)
    }
    unawaited(_floorKey.currentState?.refresh());
    ScaffoldMessenger.of(context)
        .say(SnackBar(content: Text('${label ?? fields.of(Fields.table) ?? 'The table'} is ${for_.name}\'s')));
  }

  /// The location's coursing as the hub has it now, or as last read; with nothing read yet, the standard
  /// courses.
  Future<Coursing> _coursingNow() async {
    final held = widget.api.coursingHeld;
    if (held != null) {
      // What was read last opens the check at once; the hub is asked meanwhile, for the next one.
      unawaited(widget.api.coursing().then((_) {}, onError: (Object _) {}));
      return held;
    }
    try {
      return await widget.api.coursing();
    } on ApiException {
      return Coursing.defaults;
    }
  }

  /// The quote times for a new to-go order, as the hub has them now or as last read; with nothing read yet
  /// and nothing answering, the hub's own defaults. The home screen reads them for the rush on its button
  /// and is told when a setting changes, so what it holds opens the order at the tap; the hub used to be
  /// asked again first, and with none answering that was two seconds an address before the order opened.
  /// The order asks the hub itself as it opens (for what a big order adds), so nothing is asked here.
  Future<Quotes> _quotesNow() async {
    final held = widget.api.quotesHeld ?? _quotes;
    if (held != null) return held;
    try {
      return await widget.api.quotes();
    } on ApiException {
      return const Quotes();
    }
  }

  /// Whether a table's guests are counted and it has seats here (the location's **Guests and seats**), as
  /// the hub has it now or as last read; with nothing read yet it is on, as it was for every table before a
  /// location could say.
  Future<bool> _seatsNow() async {
    final held = widget.api.seatsHeld;
    if (held != null) {
      unawaited(widget.api.seats().then((_) {}, onError: (Object _) {}));
      return held;
    }
    try {
      return await widget.api.seats();
    } on ApiException {
      return true;
    }
  }

  /// The allergens the menu names, read before the first check of the day opens and held from then on: a check
  /// has its Allergy button from its first frame. The check itself asks for them again, for the next one. Asked
  /// once here: a hub that names none, or is older than allergies, has none to wait for.
  Future<void> _allergensNow() async {
    if (_allergensAsked || widget.api.allergensHeld != null) return;
    _allergensAsked = true;
    try {
      await widget.api.allergens();
    } on ApiException {
      // no hub answers and none was saved: the check opens without its button
    }
  }

  /// Shows a check. With [opening] it is a new to-go order or bar tab that nothing is written of yet: the
  /// fields it opens with once something is put on it ([OrderScreen.opening]), quoted by [quotes];
  /// [onStarted] says when that happened. A new check whose table turns out to have one gives way to that
  /// one, or to what [taken] asks about it.
  Future<void> _open(
    String orderId, {
    Changed? opening,
    Future<Quotes>? quotes,
    VoidCallback? onStarted,
    TableIsTaken? taken,
  }) async {
    // How the location takes a table's order (its courses, and whether it has seats), asked together: a
    // manager's change reaches every terminal on the next order it opens. And the allergens, for the bar over
    // the menu, which offers "Allergy" in front of the seats.
    final (coursing, seats, _) = await (_coursingNow(), _seatsNow(), _allergensNow()).wait;
    final quoted = await quotes; // asked before the two above: it has been on its way meanwhile
    if (!mounted) return;
    // The hub answered meanwhile that the table of this new check has one already, opened by another
    // screen since the map was read: that check is the one to show (docs/one-tap-one-check.md).
    if (widget.outbox.tableHas(orderId) case final theirs?) {
      if (taken != null) return taken(theirs);
      orderId = theirs;
      opening = null;
      onStarted = null;
    }
    // what the list has of the check: its screen opens with it, and reads the rest
    final known = _orders.where((order) => order.orderId == orderId).firstOrNull;
    _tapSeenTo(); // the check is on the screen from here on: nothing behind it can be tapped
    final left = await Navigator.of(context).push<Object?>(
      PosPageRoute(
        settings: const RouteSettings(name: SessionWatcher.orderRoute),
        builder: (_) => OrderScreen(
          api: widget.api,
          outbox: widget.outbox,
          photos: widget.photos,
          orderId: orderId,
          coursing: coursing,
          known: known,
          seats: seats,
          session: widget.session,
          phone: widget.phone,
          opening: opening,
          quotes: quoted,
          onStarted: onStarted,
        ),
      ),
    );
    // "Seat at a table" on a bar tab: the floor map comes up, and the next table tapped is the party's.
    if (left is SeatTab && mounted) {
      setState(() {
        _seating = left;
        _moving = null;
        _floor = true;
      });
    }
    unawaited(_refresh());
    unawaited(_floorKey.currentState?.refresh());
    if (!mounted) return;
    // The call was about a table and not about food: the reservation form, or the reservation they have.
    switch (left) {
      case TableTaken(orderId: final theirs):
        // told once the new check was on the screen: the table's own check takes its place, as one tap
        await _oneTap(() => taken == null ? _open(theirs) : taken(theirs));
      case BookForCaller wanted:
        await _bookForCaller(wanted);
      case Booking theirs:
        // the book is a screen of its own: a call picked up while it is open still gets its order
        unawaited(_reservations(day: theirs.day, open: theirs.id));
    }
  }
}
