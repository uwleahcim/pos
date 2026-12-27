part of '../orders_screen.dart';

/// A table on the floor map tapped or held: a free one seats a party, a busy one opens its check, and a
/// seated one that was held can be moved to another.
mixin _OrdersTables on _OrdersCore, _OrdersRoster, _OrdersChecks, _OrdersSeating {
  /// A seated table was held down. Whoever it is can move it to another table; a host or manager can also
  /// hand it to another server, alone or with every other table its server has (a shift change). Every
  /// check on the table goes, since the table is the server's; the log keeps who handed it over.
  ///
  /// A free table held down by a host or manager seats a party there for a server they pick ([_tapped]
  /// with the box that asks whose table it is).
  ///
  /// One at a time, like a tap ([_onTable]): the hub is asked who gives tables out before anything shows.
  Future<void> _onTableHeld(FloorPlan plan, TableSpot table) => _oneTap(() => _held(plan, table), table: table.id);

  Future<void> _held(FloorPlan plan, TableSpot table) async {
    final staff = widget.session.staff;
    final checks = plan.checksAt(table.id);
    final roster = await _rosterNow();
    if (!mounted) return;
    if (checks.isEmpty) {
      // A free table held down by somebody who gives tables out: the party is seated for another server
      // (a tap would make the table their own). Anyone else has nothing to do with a free table held.
      if (roster.assigns(staff?.staffId)) await _tapped(plan, table, give: true);
      return;
    }
    if (!roster.assigns(staff?.staffId)) {
      // a server has one thing to do with a table held down: move it
      if (plan.moves) setState(() => _moving = table);
      return;
    }
    final current = roster.servers.where(checks.first.isServedBy).firstOrNull;
    final held = await showModalBottomSheet<Held>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) =>
          HeldSheet(table: table, plan: plan, servers: roster.servers, current: current, moves: plan.moves),
    );
    if (held == null || !mounted) return;
    final picked = held.server;
    if (picked == null) return setState(() => _moving = table);
    if (picked.staffId == current?.staffId) return;
    // every table of the server who has this one, when asked: their checks wherever they are on the floor
    final going = held.all && current != null
        ? [for (final here in plan.status.values) ...here.where((check) => check.isServedBy(current))]
        : checks;
    for (final check in going) {
      await widget.outbox.addAll(check.orderId, [
        serverOp(server: picked.name, serverId: picked.staffId, by: staff?.name, byId: staff?.staffId),
      ]);
    }
    if (!mounted) return;
    unawaited(_floorKey.currentState?.refresh());
    final tables = {for (final check in going) plan.tableOf[check.orderId]}.length;
    final what = held.all && current != null && tables > 1
        ? '${current.name}\'s $tables tables are ${picked.name}\'s now'
        : '${table.label} is ${picked.name}\'s now';
    ScaffoldMessenger.of(context).say(SnackBar(content: Text(what)));
  }

  /// The table being moved was given a place: [to]. A free table takes its checks as they are. A seated one
  /// asks whether the two become one check or stay two checks at one table.
  Future<void> _moveTo(FloorPlan plan, TableSpot to) async {
    final from = _moving;
    if (from == null) return;
    final checks = plan.checksAt(from.id);
    if (to.id == from.id || checks.isEmpty) return setState(() => _moving = null);
    final staff = widget.session.staff;
    final there = plan.checksAt(to.id);
    var queue = moveTableOps(checks.map((check) => check.orderId), to.id, by: staff);
    var merged = false;
    if (there.isEmpty) {
      final go = await _bookedOk(plan, to, go: 'Move ${from.label} here');
      if (go != true || !mounted) return; // still moving: another table can be tapped
    }
    if (there.isNotEmpty) {
      // both sides as they stand, with what this screen has yet to send: one check means every dish moves
      Future<Order> read(String id) async => withLocalOps(await widget.api.order(id), widget.outbox.localOps(id));
      List<Order>? moving;
      Order? onto;
      try {
        moving = [for (final check in checks) await read(check.orderId)];
        onto = await read(there.first.orderId);
      } on ApiException {
        // nothing to read them from: they can still sit at one table as two checks
      }
      if (!mounted) return;
      final blocked = moving == null
          ? 'The hub cannot be reached right now, so the two checks cannot be put together.'
          : moving.map(cannotMerge).nonNulls.map((why) => '${from.label}\'s check $why.').firstOrNull;
      final landing = await showDialog<Landing>(
        context: context,
        builder: (_) => LandingDialog(
          from: from,
          to: to,
          blocked: blocked,
          note: moving == null ? null : staysBehind(moving, whose: '${from.label}\'s whole check', to: to.label),
        ),
      );
      if (landing == null || !mounted) return; // still moving: another table can be tapped
      if (landing == Landing.merge && moving != null && onto != null) {
        merged = true;
        queue = [];
        for (final check in moving) {
          final ops = mergeOps(from: check, onto: onto!, newId: widget.outbox.newId, by: staff);
          queue.addAll(ops);
          // the next check that joins sits after the guests this one brought
          final taken = ops.where((entry) => entry.$1 == onto!.orderId).expand((entry) => entry.$2);
          onto = withLocalOps(onto, [
            for (final (kind, data) in taken) {'kind': kind, 'data': data},
          ]);
        }
      }
    }
    for (final (orderId, ops) in queue) {
      await widget.outbox.addAll(orderId, ops);
    }
    if (!mounted) return;
    setState(() => _moving = null);
    unawaited(_floorKey.currentState?.refresh());
    final what = merged ? '${from.label} is on ${to.label}\'s check now' : '${from.label} moved to ${to.label}';
    ScaffoldMessenger.of(context).say(SnackBar(content: Text(what)));
  }

  /// A table on the map was tapped. One tap is seen to at a time ([_oneTap]): until this one's check is on
  /// the screen, the table tapped again, or another, does nothing, and the map outlines this one.
  Future<void> _onTable(FloorPlan plan, TableSpot table) => _oneTap(() => _tapped(plan, table), table: table.id);

  /// A free table seats a party; a busy one opens its check, or asks which one when it has several. [give]
  /// is a free table held down by a host or manager: the party is seated for a server they pick.
  Future<void> _tapped(FloorPlan plan, TableSpot table, {bool give = false}) async {
    if (_seatingParty != null) return _seatPartyAt(plan, table, give: give);
    if (_seating != null) return _seatAt(plan, table, give: give);
    if (_moving != null) return _moveTo(plan, table);
    final checks = plan.checksAt(table.id);
    if (checks.length == 1) return _open(checks.single.orderId);
    if (checks.length > 1) {
      final picked = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true, // as tall as its rows, on a phone held sideways too
        useSafeArea: true,
        builder: (context) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final c in checks)
                  ListTile(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    leading: CircleAvatar(child: Text(table.label)),
                    // a check that counts no guests says none
                    title: Text(
                      [table.label, if (c.guests case final guests?) guestWords(guests), ?c.server].join(' · '),
                    ),
                    subtitle: Text('${c.items} items · ${c.total ?? ''}'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).pop(c.orderId),
                  ),
                const Divider(height: 12),
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  leading: const Icon(Icons.add_circle_outline),
                  title: const Text('New check at this table'),
                  onTap: () => Navigator.of(context).pop(''),
                ),
              ],
            ),
          ),
        ),
      );
      if (picked == null || !mounted) return;
      if (picked.isNotEmpty) return _open(picked);
    }
    if (checks.isEmpty) {
      // A table kept for a reservation asks first; the party walking in may be the one it is booked for.
      final go = await _bookedOk(plan, table, go: 'Seat a walk-in', seats: true);
      if (go == null || !mounted) return;
      if (go is TableHold) {
        setState(() => _seatingParty = Booking.ofHold(go, table));
        return _seatPartyAt(plan, table, warned: true, give: give);
      }
    }
    // Whoever takes tables takes this one by opening it. A host says whose it is as they seat the party.
    final seating = await _askSeating(plan, table, give: give);
    if (seating == null || !mounted) return;
    // A table this map shows free says so: the hub opens no second check for one that another screen has
    // opened since the map was read, and says which check it has (docs/one-tap-one-check.md). "New check
    // at this table" says nothing of the kind, and is opened.
    await _create(
      Changed([
        Fields.table(table.id),
        if (seating.guests case final guests?) Fields.guests(guests),
        if (seating.guessed > 0) Fields.guestsGuessed(seating.guessed),
        Fields.orderType('dine_in'),
      ]),
      for_: seating.server,
      label: table.label,
      free: checks.isEmpty,
    );
  }
}
