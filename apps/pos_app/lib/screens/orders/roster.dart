part of '../orders_screen.dart';

/// The staff as the hub lists them: who a table can be given to, who gives tables out, and whose "Mine" is.
mixin _OrdersRoster on _OrdersCore {
  // The staff as the hub last listed them: who a table can be given to, and who gives tables out.
  Roster _roster = Roster.none;
  bool _rosterAsked = false; // the staff list was asked for, whatever came of it
  late Future<bool> _rosterRead; // the last time it was asked for, with the quote times (`reads.dart`) or by a seating

  /// The staff as the hub lists them now, or as this device last read them. A hub older than the list has
  /// none: everyone seats their own tables there. False when the answer was lost on its way.
  Future<bool> _readRoster() async {
    var answered = true;
    try {
      final roster = await widget.api.staff();
      // (the list already held, unless somebody was changed: whether there is anybody to take a delivery out decides
      // whether its button is there)
      if (mounted && !identical(roster, _roster)) setState(() => _roster = roster);
    } on ApiException catch (err) {
      answered = !err.away; // (it keeps what it has)
    }
    // The floor map offers "Mine" by what the list says of the person signed in.
    if (mounted && !_rosterAsked) setState(() => _rosterAsked = true);
    return answered;
  }

  /// Who "Mine" on the floor map is offered to: the person signed in, when a table can be theirs. The hub's
  /// staff list says so; a hub with no list leaves it to everyone. Nobody until the list was asked for, so the
  /// chip does not show and go for a host; someone who has it on keeps it from the first frame.
  StaffMember? get _me {
    final staff = widget.session.staff;
    if (staff == null) return null;
    final listed = _roster.byId(staff.staffId);
    if (!widget.session.prefs.myTables && !(_rosterAsked && (listed?.takesTables ?? true))) return null;
    return listed ?? StaffMember(staffId: staff.staffId, name: staff.name, role: staff.role, takesTables: true);
  }

  /// "Mine" was tapped: kept with the person's own settings, so it is on at the next device they sign in on.
  /// A hub that cannot keep it leaves it on here until they sign out.
  void _setMine(bool on) {
    unawaited(widget.session.savePrefs(widget.session.prefs.copyWith(myTables: on)));
    if (mounted) setState(() {});
  }

  /// The staff list for seating a party: read at start; asked for again when that came to nothing and a hub
  /// answers now, and each time the person signed in gives tables out (the list may have changed).
  Future<Roster> _rosterNow() async {
    await _rosterRead;
    final asks = _roster.assigns(widget.session.staff?.staffId);
    if (asks || (_roster.staff.isEmpty && widget.api.connection.value.isOnline)) {
      _rosterRead = _readRoster();
      await _rosterRead;
    }
    return _roster;
  }

  /// How whoever is signed in says who is in tonight's turn for a table (docs/table-servers.md); null for
  /// somebody who gives no tables out.
  SayTurn? _sayTurn(Roster roster) {
    final me = widget.session.staff;
    if (me == null || !roster.assigns(me.staffId)) return null;
    return (server, on) => widget.api.sayTurn(me.staffId, server.staffId, on: on);
  }
}
