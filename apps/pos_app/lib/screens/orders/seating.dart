part of '../orders_screen.dart';

/// Sitting somebody down from the home screen: a party off the waitlist or out of the book, a bar tab, and
/// what a free table asks first (how many, whose table).
mixin _OrdersSeating on _OrdersCore, _OrdersRoster, _OrdersReads, _OrdersChecks {
  /// Seating the tab is over: it sat down, or the person thought better of it. On a device that goes back
  /// to sign-in after sending, whoever sent drinks from the tab and left it to seat it is signed out now.
  void _endSeating() {
    if (_seatingParty != null) setState(() => _seatingParty = null);
    final seating = _seating;
    if (seating == null) return;
    setState(() => _seating = null);
    if (seating.thenSignOut) unawaited(Future.microtask(widget.session.signOut));
  }

  /// The party being seated was given a place: [to]. A free table takes it like a party walking in, with
  /// its size as its guests: whoever takes tables has its check open at once, and a host says whose table
  /// it is ([_askSeating]; [give] has a manager say so too). A table that is seated asks whether the party
  /// joins it: its guests are added to that table's check, and no new check is opened ([_joins]). Either way
  /// the list is told where the party sat.
  ///
  /// A table that somebody was seated at since this screen read its map asks the same ([_seatedMeanwhile]):
  /// the hub opens no second check for it (docs/one-tap-one-check.md, "A party from the list").
  ///
  /// A free table that is booked for somebody else asks first ([_bookedOk]); with [warned], it has asked
  /// already.
  Future<void> _seatPartyAt(FloorPlan plan, TableSpot to, {bool warned = false, bool give = false}) async {
    final party = _seatingParty;
    if (party == null) return;
    final there = plan.checksAt(to.id);
    if (there.isEmpty) {
      if (!warned) {
        final go = await _bookedOk(plan, to, go: 'Seat ${party.name} here', but: party is Booking ? party.id : null);
        if (go != true || !mounted) return; // still seating: another table can be tapped
      }
      final asked = await _askSeating(
        plan,
        to,
        title: 'Seat ${party.name} at ${to.label}',
        guests: party.size,
        give: give,
      );
      if (asked == null || !mounted) return; // still seating: another table can be tapped
      final orderId = widget.outbox.newId();
      setState(() => _seatingParty = null);
      await _create(
        Changed([
          Fields.table(to.id),
          if (asked.guests case final guests?) Fields.guests(guests),
          Fields.orderType('dine_in'),
        ]),
        for_: asked.server,
        label: to.label,
        orderId: orderId,
        free: true,
        taken: (theirs) => _seatedMeanwhile(party, to, theirs, guests: asked.guests),
        queued: () => unawaited(_tellOnceOpen(party, to, orderId)),
      );
      return;
    }
    final first = there.first;
    await _joins(party, to, first.orderId, title: '${to.label} is seated', theirs: (first.guests ?? 0, first.guessed));
  }

  /// Tells the list where [party] sat once the hub has taken their check [orderId], or nothing answers. Not
  /// before: the hub may say that somebody was seated there meanwhile, and then they sit nowhere yet.
  Future<void> _tellOnceOpen(ArrivingParty party, TableSpot to, String orderId) async {
    await widget.outbox.flush();
    if (mounted && widget.outbox.tableHas(orderId) == null) await _partySeated(party, to, orderId);
  }

  /// Another screen seated somebody at [to] since this one read its map, on the check [theirs]: [party] is
  /// still being seated, and whoever seats them is asked what a seated table asks. [guests] is how many they
  /// turned out to be at the door.
  Future<void> _seatedMeanwhile(ArrivingParty party, TableSpot to, String theirs, {int? guests}) async {
    setState(() => _seatingParty = party);
    unawaited(_floorKey.currentState?.refresh());
    Order? there;
    try {
      there = await widget.api.order(theirs);
    } on ApiException {
      // asked all the same, without how many guests its check would count
    }
    if (!mounted) return;
    final sitting = switch (there?.fields) {
      final fields? => (fields['guests'] is int ? fields['guests'] as int : 0, guessedGuests(fields)),
      null => null,
    };
    await _joins(party, to, theirs, title: '${to.label} was just seated', theirs: sitting, guests: guests);
  }

  /// Asks whether [party] joins whoever sits at [to], on the check [orderId]. Then its guests ([guests], or
  /// as many as the list says) are added to that check's, [theirs]: how many it counts, and how many of
  /// those nobody counted (`Fields.guestsGuessed`), null when nobody knows. Otherwise the party is still
  /// being seated, and another table can be tapped.
  Future<void> _joins(
    ArrivingParty party,
    TableSpot to,
    String orderId, {
    required String title,
    required (int, int)? theirs,
    int? guests,
  }) async {
    final staff = widget.session.staff;
    // Where the location counts no guests the check counts none, and the question says nothing of them.
    final counted = await _seatsNow() && theirs != null;
    if (!mounted) return;
    final size = guests ?? party.size;
    final together = (theirs?.$1 ?? 0) + size;
    final join = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content: Text(
          counted
              ? 'Does ${party.label}, join the table? Its check then counts ${guestWords(together)}. '
                    'For a table of their own, tap a free one.'
              : 'Does ${party.name} join the table? For a table of their own, tap a free one.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('party-join'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Join ${to.label}'),
          ),
        ],
      ),
    );
    if (join != true || !mounted) return; // still seating: another table can be tapped
    if (counted) {
      await widget.outbox.addAll(orderId, [
        guestsOp(together, guessed: theirs.$2, by: staff?.name, byId: staff?.staffId),
      ]);
      if (!mounted) return;
    }
    setState(() => _seatingParty = null);
    unawaited(_floorKey.currentState?.refresh());
    await _partySeated(party, to, orderId, done: '${party.name} joined ${to.label}');
  }

  /// A free table that is booked asks before somebody sits down there or a check is moved to it
  /// (docs/reservations.md): who it is kept for and for when. It warns, and refuses nothing. [go] is what
  /// going on is called; [but] is the reservation of the party being seated, whose own table needs no
  /// question. Answers `true` to go on, which a table nobody is waiting for answers without asking; a
  /// [TableHold] to seat that reservation's party instead (offered with [seats]); null to leave the table
  /// alone.
  Future<Object?> _bookedOk(
    FloorPlan plan,
    TableSpot table, {
    required String go,
    bool seats = false,
    String? but,
  }) async {
    final now = widget.api.nowMs();
    final holds = [
      for (final hold in plan.keptAt(table.id, now))
        if (hold.id != but) hold,
    ];
    if (holds.isEmpty) return true;
    return showDialog<Object>(
      context: context,
      builder: (_) => BookedTableDialog(table: table, holds: holds, nowMs: now, go: go, seats: seats),
    );
  }

  /// Tells the list that [party] sat down at [at], on the check [orderId]. The check is opened whatever the
  /// list answers: the guests are at the table. A list that cannot be told keeps the party, and says so.
  /// [done] is what to say when all went well; nothing when the screen shows it anyway (the check opens, or
  /// the table is said to be its server's).
  Future<void> _partySeated(ArrivingParty party, TableSpot at, String orderId, {String? done}) async {
    final staff = widget.session.staff;
    if (staff == null) return;
    final messenger = ScaffoldMessenger.of(context);
    String? words;
    try {
      if (party is Booking) {
        final book = await widget.api.seatBooking(staff.staffId, party.id, table: at.id, orderId: orderId);
        unawaited(_floorKey.currentState?.refresh()); // the table is no longer kept for them
        _bookChanged(); // and they are no longer to come
        final sat = book.booking;
        // another screen sat them first: the book keeps where that screen put them
        words = sat != null && sat.seatedTable.isNotEmpty && sat.seatedTable != at.id
            ? '${party.name} was already seated at ${sat.seatedLabel}. The book keeps that table.'
            : done;
      } else {
        final list = await widget.api.seatParty(staff.staffId, party.id, table: at.id, orderId: orderId);
        if (mounted) setState(() => _wait = list);
        final sat = list.party;
        // another screen sat them first: the list keeps where that screen put them
        words = sat != null && sat.table.isNotEmpty && sat.table != at.id
            ? '${party.name} was already seated at ${sat.tableLabel}. The list keeps that table.'
            : done;
      }
    } on ApiException {
      words = party is Booking
          ? '${party.name} is at ${at.label}, but the reservation book could not be told. '
                'Take the reservation out of the book when the hub is back.'
          : '${party.name} is at ${at.label}, but the waitlist could not be told. '
                'Take them off the list when the hub is back.';
    }
    if (mounted) _armClock();
    if (words == null) return;
    // Trouble is read to its end (say.dart): the same tap says whose table it is, before this or after it,
    // and that line would cover what the host has to do later.
    messenger.say(
      SnackBar(key: const ValueKey('party-seated'), content: Text(words)),
      warning: words != done,
    );
  }

  /// The tab being seated was given a place: [to]. A free table takes it like a party walking in: whoever
  /// takes tables takes the check, as with a table they open, and a host says whose table it is
  /// ([_askSeating]; [give] has a manager say so too). Every dish keeps saying who rang it in. A seated
  /// table asks whether the tab joins that table's check or stays a check of its own there; either way it
  /// is that table's server's.
  Future<void> _seatAt(FloorPlan plan, TableSpot to, {bool give = false}) async {
    final seating = _seating;
    if (seating == null) return;
    final tab = seating.order;
    final staff = widget.session.staff;
    final there = plan.checksAt(to.id);
    List<OrderOps> queue;
    var merged = false;
    var joining = const <Line>[]; // the dishes that go onto the table's check
    if (there.isEmpty) {
      final go = await _bookedOk(plan, to, go: 'Seat ${tab.tabLabel} here');
      if (go != true || !mounted) return; // still seating: another table can be tapped
      final asked = await _askSeating(plan, to, title: 'Seat ${tab.tabLabel} at ${to.label}', give: give);
      if (asked == null || !mounted) return; // still seating: another table can be tapped
      final server = asked.server;
      queue = [
        (
          tab.orderId,
          [
            seatOp(
              table: to.id,
              guests: asked.guests,
              guessed: asked.guessed,
              server: server?.name ?? staff?.name,
              serverId: server?.staffId ?? staff?.staffId,
              by: staff?.name,
              byId: staff?.staffId,
            ),
          ],
        ),
      ];
    } else {
      // both as they stand, with what this screen has yet to send: one check means every dish goes over
      Future<Order> read(String id) async => withLocalOps(await widget.api.order(id), widget.outbox.localOps(id));
      Order? moving, onto;
      ApiException? failed;
      try {
        moving = await read(tab.orderId);
        onto = await read(there.first.orderId);
      } on ApiException catch (err) {
        failed = err; // the tab can still sit at that table as a check of its own
      }
      if (!mounted) return;
      final why = moving == null ? null : cannotMerge(moving);
      final blocked = failed != null
          ? notDone(failed, 'the two checks cannot be put together')
          : !plan.moves
          ? 'This hub is older than putting two checks together. Update the hub for that.'
          : why == null
          ? null
          : '${tab.tabLabel} $why.';
      final landing = await showDialog<Landing>(
        context: context,
        builder: (_) => LandingDialog.tab(
          tab.tabLabel,
          to: to,
          blocked: blocked,
          note: moving == null ? null : staysBehind([moving], whose: 'the whole tab', to: to.label),
        ),
      );
      if (landing == null || !mounted) return; // still seating: another table can be tapped
      if (landing == Landing.merge && blocked == null && moving != null && onto != null) {
        merged = true;
        joining = moving.activeLines;
        queue = mergeOps(from: moving, onto: onto, newId: widget.outbox.newId, by: staff);
      } else {
        // a check of its own at that table: the table is its server's, so this check is too
        final first = there.first;
        queue = [
          (
            tab.orderId,
            [
              seatOp(
                table: to.id,
                server: first.server,
                serverId: first.serverId,
                by: staff?.name,
                byId: staff?.staffId,
              ),
            ],
          ),
        ];
      }
    }
    for (final (orderId, ops) in queue) {
      await widget.outbox.addAll(orderId, ops, known: knownAlong(ops, joining));
    }
    if (!mounted) return;
    _endSeating();
    unawaited(_floorKey.currentState?.refresh());
    unawaited(_refresh());
    final what = merged ? '${tab.tabLabel} is on ${to.label}\'s check now' : '${tab.tabLabel} sat down at ${to.label}';
    ScaffoldMessenger.of(context).say(SnackBar(key: const ValueKey('tab-seated'), content: Text(what)));
  }

  /// How a party sits down at the free [table] (docs/order-details.md): nothing is asked of somebody who
  /// takes tables (a server, a bartender, a manager). The table is theirs at once, and its check opens
  /// counting as many guests as the table has seats (one at a counter seat; nobody counted them, and the
  /// check says so), or as the party is when [guests] says so (a party off the waitlist); the count is
  /// changed on the check. Where the location turned **Guests and seats** off (docs/location-settings.md)
  /// the check counts none.
  ///
  /// One box is left, for whoever has to say whose table it is: a host, who gives tables out and takes
  /// none, and a manager who held the table down to give it to somebody else ([give]). It asks the server,
  /// and how many guests where they are counted. Null when whoever was asked thought better of it.
  Future<Seating?> _askSeating(FloorPlan plan, TableSpot table, {String? title, int? guests, bool give = false}) async {
    final (roster, counted) = await (_rosterNow(), _seatsNow()).wait;
    if (!mounted) return null;
    final me = roster.byId(widget.session.staff?.staffId);
    final gives = me?.assignsTables ?? false;
    if (!gives || (!give && me!.takesTables)) {
      if (!counted || guests != null) return Seating(counted ? guests : null);
      return Seating.unasked(table.kind == 'counter' ? 1 : table.seats);
    }
    return showDialog<Seating>(
      context: context,
      builder: (_) => _GuestsDialog(
        table: table,
        plan: plan,
        servers: roster.servers,
        me: me,
        onSayTurn: _sayTurn(roster),
        title: title,
        guests: guests,
        counted: counted,
      ),
    );
  }
}
