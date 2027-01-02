part of '../api.dart';

/// The floor: the map, its tables and its plan, the table timers, the waitlist and the reservation book.
mixin _FloorApi on PosTransport {
  /// The tags of the guests who were seated on this check, and nothing else about them: what the check of
  /// a table shows whoever serves it (docs/guest-list.md, "At the table"). The hub finds them through the
  /// reservation or the waitlist party the host sat down on the check; nothing of the guest is put on the
  /// check. None for a check nobody was seated on and from a hub older than this; null when nothing
  /// answers, so a screen keeps the ones it has.
  Future<List<String>?> tableTags(String orderId) async {
    try {
      return await _get('/orders/$orderId/tags').read(_tags);
    } on ApiException catch (err) {
      final status = err.status;
      return status == null || status >= 500 ? null : const [];
    }
  }

  /// Who was seated on this check, for whoever serves the table: each party the host sat down on it from
  /// its reservation or the waitlist, with its name, its note and the tags its number carries
  /// (docs/guest-list.md, "At the table"). From a hub that says the tags and not yet who, the tags alone.
  /// Nobody from a hub older than both and for a check nobody was seated on; null when nothing answers, so
  /// a screen keeps what it has.
  Future<TableGuests?> tableGuests(String orderId) async {
    try {
      return await _get('/orders/$orderId/seated').read(TableGuests.fromJson);
    } on ApiException catch (err) {
      final status = err.status;
      if (status == null || status >= 500) return null;
    }
    final tags = await tableTags(orderId);
    return tags == null ? null : TableGuests(tags: tags);
  }

  /// The floor plan with every table's open checks; the last one read when nothing answers. [soon] for a box that
  /// a tap opens ([_repeated]).
  Future<FloorPlan> floor({bool soon = false}) =>
      _repeated('/floor', FloorPlan.fromJson, remember: 'floor', soon: soon);

  /// [floor] as last answered ([_held]): what the map shows from its first frame as somebody signs in, while
  /// the hub is asked whether it still stands.
  FloorPlan? get floorHeld => _held('/floor');

  /// A host's word on tonight's turn for a table (docs/table-servers.md): [serverId] is in it ([on]) or out
  /// of it, says [staffId]. Answers with the turn as it stands: the staff ids of the people in it, whose
  /// turn it is first. The hub keeps the turn, so with no backend answering nothing is changed.
  Future<List<String>> sayTurn(String staffId, String serverId, {required bool on}) => _post('/floor/turn', {
    'staff_id': staffId,
    'server_id': serverId,
    'on': on,
  }).read((json) => [for (final id in json['turn'] as List? ?? const []) '$id']);

  /// The location's table timers: whether the floor map draws a countdown ring on each table, and the
  /// minutes each stage is given.
  Future<TableTimers> tableTimers() => _get('/settings/table_timers').read(TableTimers.fromJson);

  /// A manager (token from [adminSession]) sets the table timers for every floor map.
  Future<TableTimers> saveTableTimers(String token, TableTimers timers) => _withFailover(
    (base) => _client.put(
      Uri.parse('$base/settings/table_timers'),
      headers: {'content-type': 'application/json', ..._bearer(token)},
      body: jsonEncode(timers.toJson()),
    ),
  ).read(TableTimers.fromJson);

  /// The floor plan as the floor editor reads it: the rooms and tables, whether a manager drew it, and the
  /// tables in use just now.
  Future<FloorPlanEdit> floorPlan() => _get('/settings/floor_plan').read(FloorPlanEdit.fromJson);

  /// A manager (token from [adminSession]) saves the floor as the floor editor drew it ([FloorEditor.toJson]).
  /// Every floor map redraws at once. Refused with the reason for a plan that cannot be (422), and while a
  /// table that is in use would go (409).
  Future<FloorPlanEdit> saveFloorPlan(String token, Map<String, dynamic> plan) => _withFailover(
    (base) => _client.put(
      Uri.parse('$base/settings/floor_plan'),
      headers: {'content-type': 'application/json', ..._bearer(token)},
      body: jsonEncode(plan),
    ),
  ).read(FloorPlanEdit.fromJson);

  /// A manager puts the floor back to the plan the hub came with.
  Future<FloorPlanEdit> resetFloorPlan(String token) =>
      _withFailover((base) => _client.delete(Uri.parse('$base/settings/floor_plan'), headers: _bearer(token)))
          .read(FloorPlanEdit.fromJson);

  // The waitlist (docs/waitlist.md). ------------------------------------------------------------------------

  /// What a read of the host's book or the waitlist adds to its address to be told the bonus that is due
  /// each party (docs/points.md, "The bonus in the host's book"); [_bonus] is the same on a change, whose
  /// answer is the book or the list the host's screen then shows. A hub from before it takes no notice.
  static const _withBonus = {'bonus': 'true'};
  static const _bonus = '?bonus=true';

  /// Tonight's waitlist: who is waiting, in the order they came, and who went off the list earlier. The very
  /// same object as last time while nobody changed it. With no backend answering it is the list as it was
  /// last read. Null from a hub older than the waitlist.
  ///
  /// With [bonus], the hub also says the bonus that is due each party still waiting
  /// ([WaitParty.backDue], [WaitParty.firstDue]; docs/points.md, "The bonus in the host's book"). It
  /// looks each number up for that, so only the screen that shows it asks: the waitlist itself, and not
  /// the button that counts who waits.
  Future<Waitlist?> waitlist({bool bonus = false}) async {
    try {
      return await _repeated('/waitlist', Waitlist.fromJson, query: bonus ? _withBonus : null, remember: 'waitlist');
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// The waitlist as last read ([waitlist]).
  Waitlist? get waitlistHeld => _held('/waitlist');

  /// The wait the hub suggests telling a party that comes now, by how many they are, from how tonight's
  /// parties waited (docs/waitlist.md, "A suggested wait"). It is a help and never in the way: nothing from
  /// a hub older than it, and nothing where no hub answers soon.
  Future<WaitSuggestions> waitSuggestions() async {
    try {
      return await _get('/waitlist/suggest').read(WaitSuggestions.fromJson);
    } on ApiException {
      return WaitSuggestions.none;
    }
  }

  static Map<String, dynamic> _party(String staffId, String name, int size, String phone, int? quoted, String note) => {
    'staff_id': staffId,
    'name': name,
    'size': size,
    'phone': phone,
    'quoted_minutes': quoted,
    'note': note,
  };

  /// [staffId] puts a party on the list, behind the ones already waiting. [quotedMinutes] is the wait they
  /// were told; null when no time was given. Answers the list as it stands, with the new [Waitlist.party].
  /// 422 with the hub's reason for what it does not take; 409 `too_many` with the list full. [id] is what
  /// the screen calls the party (`MadeOnce`): sent twice, it is put on the list once.
  Future<Waitlist> addParty(
    String staffId, {
    required String name,
    required int size,
    String phone = '',
    int? quotedMinutes,
    String note = '',
    String? id,
  }) => _post('/waitlist$_bonus', {
    ..._party(staffId, name, size, phone, quotedMinutes, note),
    'id': ?id,
  }).read(Waitlist.fromJson);

  /// Puts right what a waiting party told the host. Its place on the list stays. 409 `not_waiting` for a
  /// party that went off the list meanwhile.
  Future<Waitlist> changeParty(
    String staffId,
    String partyId, {
    required String name,
    required int size,
    String phone = '',
    int? quotedMinutes,
    String note = '',
  }) => _put(
    '/waitlist/$partyId$_bonus',
    _party(staffId, name, size, phone, quotedMinutes, note),
  ).read(Waitlist.fromJson);

  /// The party was told its table is ready; with [on] false, it was not after all.
  Future<Waitlist> partyCalled(String staffId, String partyId, {bool on = true}) =>
      _post('/waitlist/$partyId/called$_bonus', {'staff_id': staffId, 'on': on}).read(Waitlist.fromJson);

  /// Texts the party that its table is ready (docs/waitlist.md, "A text when the table is ready"). Answers
  /// the list as it stands, and the text while it can still be taken back ([PartyTexted.held]). One that was
  /// texted already is texted no second time without [again], unless the text before did not go. [id] is what
  /// the screen calls the text (`MadeOnce`): sent twice, it is one text. 403 for somebody who may not text
  /// with guests; 409 and 422 with the hub's reason where no text can go to this one.
  Future<PartyTexted> textParty(String staffId, String partyId, {required String id, bool again = false}) => _post(
    '/waitlist/$partyId/text$_bonus',
    {'staff_id': staffId, 'again': again, 'id': id},
  ).read(PartyTexted.fromJson);

  /// Takes the text [id] to the party back before it goes, as if nobody had sent it. 409 `already_sent` once
  /// it went.
  Future<Waitlist> takePartyTextBack(String staffId, String partyId, {required String id}) =>
      _post('/waitlist/$partyId/text$_bonus', {'staff_id': staffId, 'on': false, 'id': id}).read(Waitlist.fromJson);

  /// The party sat down at [table]; [orderId] is the check opened for it. A party another screen sat first
  /// stays where that screen put it: [Waitlist.party] says where.
  Future<Waitlist> seatParty(String staffId, String partyId, {required String table, String orderId = ''}) => _post(
    '/waitlist/$partyId/seat$_bonus',
    {'staff_id': staffId, 'table': table, 'order_id': orderId},
  ).read(Waitlist.fromJson);

  /// The party went off the list without a table: [why] is `left` or `no_show`.
  Future<Waitlist> partyLeft(String staffId, String partyId, {String why = 'left'}) =>
      _post('/waitlist/$partyId/left$_bonus', {'staff_id': staffId, 'why': why}).read(Waitlist.fromJson);

  /// A party that went off the list tonight is put back where it stood.
  Future<Waitlist> partyBack(String staffId, String partyId) =>
      _post('/waitlist/$partyId/back$_bonus', {'staff_id': staffId}).read(Waitlist.fromJson);

  // The reservation book (docs/reservations.md). -------------------------------------------------------------

  /// A day's reservations ([day] as `2026-11-21`; the hub's today when null): the tables still booked, in
  /// the order of their times, the reservations that ended, and the days ahead that have any. The very same
  /// object as last time while nobody changed it. With no backend answering, today's book is the one last
  /// read. Null from a hub older than the book.
  ///
  /// With [bonus], the hub also says the bonus that is due each standing reservation of today
  /// ([Booking.backDue], [Booking.firstDue]; docs/points.md, "The bonus in the host's book"). It looks
  /// each number up for that, so only the book itself asks, and not the screens that count what is booked.
  ///
  /// [soon] for a box that a tap opens ([_repeated]).
  Future<Book?> reservations({String? day, bool bonus = false, bool soon = false}) async {
    try {
      return await _repeated(
        '/reservations',
        Book.fromJson,
        query: day == null && !bonus ? null : {'day': ?day, if (bonus) ..._withBonus},
        remember: day == null ? 'reservations' : null,
        soon: soon,
      );
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// Today's reservation book as last read ([reservations]).
  Book? get reservationsHeld => _held('/reservations');

  /// The tables the customer at [phone] has booked, today and ahead, the soonest first: for a call about
  /// a reservation. None when the number is too short to be a customer's, and from a hub older than this: a
  /// screen then works as it did before. Null when nothing answers, so whoever asked may ask again.
  Future<CallerTables?> callerTables(String? phone) async {
    const none = (today: '', booked: <Booking>[]);
    final digits = phoneDigits(phone);
    if (digits.length < customerDigits) return none;
    try {
      return await _get('/reservations/caller', query: {'phone': digits}).read((json) {
        final booked = json['booked'];
        if (booked is! List) return none;
        return (
          today: json['today'] as String? ?? '',
          booked: [
            for (final row in booked)
              if (row is Map) Booking.fromJson(row.cast<String, dynamic>()),
          ],
        );
      });
    } on ApiException catch (err) {
      return err.status == null ? null : none;
    }
  }

  static Map<String, dynamic> _booking(
    String staffId,
    String name,
    int size,
    String day,
    String time,
    String phone,
    String note,
    String table,
  ) => {
    'staff_id': staffId,
    'name': name,
    'size': size,
    'day': day,
    'time': time,
    'phone': phone,
    'note': note,
    'table': table,
  };

  /// [staffId] books a table for [day] (`2026-11-21`, a day of service) at [time] (`18:30` on the
  /// restaurant's clock), holding [table] when one is named. Answers that day's book as it stands, with the
  /// new [Book.booking]. 422 with the hub's reason for what it does not take. [id] is what the screen calls
  /// the reservation (`MadeOnce`): sent twice, it is booked once.
  Future<Book> addBooking(
    String staffId, {
    required String name,
    required int size,
    required String day,
    required String time,
    String phone = '',
    String note = '',
    String table = '',
    String? id,
  }) => _post('/reservations$_bonus', {
    ..._booking(staffId, name, size, day, time, phone, note, table),
    'id': ?id,
  }).read(Book.fromJson);

  /// Puts a standing reservation right. Answers the book of the day it is for now. 409 `not_booked` for
  /// one that sat down or was taken out of the book meanwhile.
  Future<Book> changeBooking(
    String staffId,
    String bookingId, {
    required String name,
    required int size,
    required String day,
    required String time,
    String phone = '',
    String note = '',
    String table = '',
  }) => _put(
    '/reservations/$bookingId$_bonus',
    _booking(staffId, name, size, day, time, phone, note, table),
  ).read(Book.fromJson);

  /// The party of a reservation of today is here and waits for its table; with [on] false, it is not.
  Future<Book> bookingArrived(String staffId, String bookingId, {bool on = true}) =>
      _post('/reservations/$bookingId/arrived$_bonus', {'staff_id': staffId, 'on': on}).read(Book.fromJson);

  /// The party sat down at [table]; [orderId] is the check opened for it. A party another screen sat first
  /// stays where that screen put it: [Book.booking] says where.
  Future<Book> seatBooking(String staffId, String bookingId, {required String table, String orderId = ''}) => _post(
    '/reservations/$bookingId/seat$_bonus',
    {'staff_id': staffId, 'table': table, 'order_id': orderId},
  ).read(Book.fromJson);

  /// The reservation ended without a table: [why] is `cancelled` or `no_show`.
  Future<Book> cancelBooking(String staffId, String bookingId, {String why = 'cancelled'}) =>
      _post('/reservations/$bookingId/cancel$_bonus', {'staff_id': staffId, 'why': why}).read(Book.fromJson);

  /// A reservation that ended stands in the book again, for the time it had.
  Future<Book> bookingBack(String staffId, String bookingId) =>
      _post('/reservations/$bookingId/back$_bonus', {'staff_id': staffId}).read(Book.fromJson);
}
