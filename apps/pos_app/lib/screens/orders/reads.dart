part of '../orders_screen.dart';

/// What the home screen reads from the hub, and when: the checks ([_read], through [_reader], never two
/// reads at a time), and the eight things it keeps beside them, each read when the hub's feed says it
/// changed and now and then while it cannot say ([Stale], [StaleRead]: lib/stale_read.dart), and once more at the
/// next tick when its answer was lost ([_lost]). The start of the screen marks them from the feed and calls them
/// (`initState` in orders_screen.dart).
mixin _OrdersReads on _OrdersCore, _OrdersRoster {
  bool _showClosed = false;

  // The hub tells this screen when an order changed; the timer only asks while it cannot, and now and then.
  late final _poll = SafetyPoll(widget.api.live);
  late final _reader = Paced(const Duration(seconds: 1), _read);

  // While a hub that is there does not give the checks: since when they are old, and why, for the cloud to say.
  final _behind = ValueNotifier<Behind?>(null);
  int _notGiven = 0; // how often in a row it did not

  // The quote times as the hub last gave them: a rush shows on the To go button, for everyone taking orders.
  Quotes? _quotes;
  // Whether the location uses the time clock: read with the quotes, for the Time clock entry of the menu.
  bool _clockOn = false;
  // Notes for the shift (docs/shift-notes.md): what the person at the screen has not seen yet comes up once,
  // over the floor or the list, never over an open check. They are read at each sign-in, when the hub says
  // the notes changed, and now and then while it cannot say (every two minutes).
  final _notesStale = Stale(every: const Duration(minutes: 2));
  String? _notesFor; // who is signed in, as the notes last heard; null while nobody is
  bool _notesBusy = false; // a reading is out, or the notes are on the screen
  int _notesUp = 0; // how many are up: the menu then offers them to read again
  // How many contests are on the staff's screens (docs/contests.md): the menu then offers their boards. Read
  // with the quotes: when the hub says a setting changed, and now and then, which is also how a contest
  // comes off the menu a week after it ended.
  int _contestsShown = 0;
  // What "Got it" was tapped on here, until the hub has kept it: shown once even when the hub was slow to hear.
  final _notesGot = <String>{};
  // The waitlist (docs/waitlist.md) as the hub last gave it: how many parties wait shows on its button, red
  // when one is past the time it was told. Null until it was read, and from a hub older than the list. Read
  // when the hub says the list changed, and now and then while it cannot say.
  Waitlist? _wait;
  // Today's reservation book (docs/reservations.md) as the hub last gave it: the booked tables still to sit
  // down are counted on the waitlist's button, amber when one is near its time and red when one is past
  // it. Null until it was read, and from a hub older than the book. Read like the waitlist.
  Book? _book;
  // The conversations by text with customers (docs/text-inbox.md): how many hold something nobody has
  // opened shows on the Texts button. Null until it was read, for somebody who may not read them, and from
  // a hub older than them. Read when the hub says a text came or was read, and now and then.
  TextsUnread? _texts;
  final _textsStale = Stale();
  // How the online orders are doing (docs/online-orders.md), for a manager's alert: read only while a
  // manager or an owner is signed in, when the hub says there is something to look at, and now and then (that
  // the website stopped answering is nothing the hub announces). Null until it was read, and from an older hub.
  OnlineStatus? _online;
  final _machineStale = Stale(every: const Duration(minutes: 5)); // how the hub's machine is ([_readMachine])
  // Shipday's deliveries and drivers as the hub last heard of them (docs/shipday.md), for the few words on
  // the button that opens the deliveries, and for that screen to start from. Null until it was read, and from
  // an older hub. Read when the hub says the picture changed, and now and then while it cannot say.
  ShipdayBoard? _shipday;

  // Rings once, at the next moment the clock alone changes what this screen shows: an order for later
  // nears its start, or the rush runs out. Nothing here redraws by the second.
  Timer? _clock;

  /// How far back the closed checks are listed: a day of checks, not every check the restaurant ever took.
  static const _closedWithin = Duration(hours: 24);

  Future<void> _refresh() => _reader.now();

  /// The answer to one of the things kept beside the checks was lost on its way, with the hub there. It is asked for
  /// again as the checks are, at the next tick of this screen's timer. (In an outage nothing is asked for over and
  /// over: the feed marks them all once a hub answers.)
  void _lost(Stale it) {
    if (!widget.api.connection.value.isOnline) return;
    it.mark();
    _poll.missed();
  }

  Future<void> _read() async {
    _poll.asked();
    unawaited(_readQuotes());
    unawaited(_readNotes());
    unawaited(_readWait());
    unawaited(_readBook());
    unawaited(_readOnline());
    unawaited(_readMachine());
    unawaited(_readTexts());
    unawaited(_readShipday());
    // Finding a check looks through the closed ones too: the last day's, or the day a manager picked.
    final finding = _finding;
    final day = finding ? _findDay : null;
    final closedToo = finding || _showClosed;
    final status = closedToo ? null : 'open', within = closedToo ? _closedWithin : null;
    try {
      final orders = await widget.api.listOrders(
        status: status,
        within: within,
        day: day,
        everything: finding, // the ones left open for days too, which the list otherwise only counts
      );
      _notGiven = 0;
      _behind.value = null;
      // An answer to what the screen no longer asks (the search was closed, another day picked) is dropped.
      if (finding != _finding || day != (_finding ? _findDay : null)) return;
      // A backend with nothing new hands back the list it gave last time: nothing to redraw then.
      if (mounted && (!identical(orders, _orders) || !_ordersRead)) {
        setState(() {
          _orders = orders;
          if (!finding) _leftOpen = orders.leftOpen ?? 0; // (a search has them on it, and counts none)
          _ordersRead = true;
          _ordersNotRead = null;
        });
        _armClock();
      }
    } on ApiException catch (err) {
      _poll.missed();
      // The status bar already shows the outage; the list keeps its last picture. One that has no picture
      // yet says in its middle that it could not be read, where "No checks are open" would be a guess.
      // A hub that is there and does not give it is no outage, and the picture looks like tonight's: once it
      // did not twice running, the cloud says so.
      if (widget.api.connection.value.isOnline && ++_notGiven > 1) {
        _behind.value = Behind(widget.api.ordersHeldAt(status: status, within: within, day: day), err);
      }
      final why = unread(err, 'The checks');
      if (mounted && !_ordersRead && _ordersNotRead != why) setState(() => _ordersNotRead = why);
    }
  }

  /// The quote times, for the rush's tag on To go: read when the hub says a setting changed, and now and
  /// then while it cannot say (twice a minute at most). The answer is the one already held unless something
  /// changed.
  late final StaleRead<Quotes?> _quotesStale = StaleRead(
    () => widget.api.quotes(),
    first: () {
      // The staff are a manager's to change in the app (docs/staff.md): somebody added takes tables at once.
      _rosterRead = _readRoster();
      for (final read in [_readClockSetting(), _readContests(), _readPowers(), _rosterRead]) {
        unawaited(read.then((answered) => answered ? null : _lost(_quotesStale)));
      }
    },
    lost: _lost,
    held: () => _quotes,
    // (when nothing answers, or a hub has no quotes, the tag keeps what it showed)
    keep: (quotes) {
      setState(() => _quotes = quotes);
      _armClock();
    },
    alive: () => mounted,
  );

  Future<void> _readQuotes() => _quotesStale.read();

  /// Who may do what (docs/roles.md), for the entries of the menu: read with the quote times, when the hub
  /// says a setting changed and now and then. When the table changed, so may have who takes tables and who
  /// gives them out, and the staff list is read again.
  Future<bool> _readPowers() async {
    final before = widget.api.powers.value;
    final answered = await widget.api.readPowers();
    if (!mounted || widget.api.powers.value == before) return answered;
    setState(() {});
    unawaited(_readRoster());
    _textsStale.mark(); // who reads the texts may have changed with the table
    unawaited(_readTexts());
    return answered;
  }

  /// The waitlist, for the count on its button: read when the hub says the list changed, and now and then
  /// while it cannot say (twice a minute at most). The answer is the one already held unless it changed.
  late final _waitStale = StaleRead<Waitlist?>(
    () => widget.api.waitlist(),
    held: () => _wait,
    // (when nothing answers and nothing was read before, the button keeps what it showed)
    keep: (list) {
      setState(() => _wait = list);
      _armClock();
    },
    lost: _lost,
    alive: () => mounted,
  );

  Future<void> _readWait() => _waitStale.read();

  /// How many conversations by text hold something nobody has opened, for the count on the Texts button
  /// (docs/text-inbox.md): read when the hub says a text came or a conversation was read, and now and then
  /// while it cannot say (twice a minute at most). Nobody is asked for somebody who may not read the texts.
  Future<void> _readTexts() async {
    final staff = widget.session.staff;
    if (staff == null || !widget.api.powers.value.holds(staff.role, 'texts')) {
      if (_texts != null && mounted) setState(() => _texts = null);
      return;
    }
    if (!_textsStale.due()) return;
    try {
      final texts = await widget.api.textsUnread(staff.staffId);
      if (mounted && texts != _texts) setState(() => _texts = texts);
    } on ApiException catch (err) {
      // nothing answers, or the hub fails on it: the button keeps what it showed
      if (err.away) _lost(_textsStale);
    }
  }

  /// Today's reservation book, for the count of booked tables on the waitlist's button: read when the hub
  /// says the book changed, and now and then while it cannot say (twice a minute at most), which is also
  /// how the count starts over when the night ends. The answer is the one already held unless it changed.
  late final _bookStale = StaleRead<Book?>(
    () => widget.api.reservations(),
    held: () => _book,
    // (when nothing answers, the button keeps what it showed)
    keep: (book) {
      setState(() => _book = book);
      _armClock();
    },
    lost: _lost,
    alive: () => mounted,
  );

  Future<void> _readBook() => _bookStale.read();

  /// How the online orders are doing, for the mark on their button: read for a manager or an owner only,
  /// when the hub says there is something new to look at, and every half minute by this screen's own timer
  /// (that the website stopped answering, or answers again, is nothing the hub announces). The answer is the
  /// one already held unless something changed.
  late final _onlineStale = StaleRead<OnlineStatus?>(
    () => widget.api.onlineStatus(),
    every: null, // the timer of this screen marks it, not the time since it was read
    when: () => alwaysRoles.contains(widget.session.staff?.role),
    held: () => _online,
    // (when nothing answers, the alert keeps what it said, and the status bar shows the outage)
    keep: (online) => setState(() => _online = online),
    lost: _lost,
    alive: () => mounted,
  );

  Future<void> _readOnline() => _onlineStale.read();

  /// How the hub's machine is, for the mark on the cloud (docs/hub-operations.md): read for a manager or an
  /// owner only, as they sign in and every five minutes (nothing in it is news of the minute, and the hub
  /// announces none of it). The api keeps it, since the cloud over an open check says it too.
  Future<void> _readMachine() async {
    if (!alwaysRoles.contains(widget.session.staff?.role) || !_machineStale.due()) return;
    if (!await widget.api.readHubMachine()) _lost(_machineStale);
  }

  /// Shipday's deliveries and drivers, for the few words on the button that opens the deliveries: read when
  /// the hub says they changed, and now and then while it cannot say (twice a minute at most). Nothing here
  /// makes the hub ask Shipday oftener: only the Deliveries screen does. The answer is the one already held
  /// unless something changed.
  late final _shipdayStale = StaleRead<ShipdayBoard?>(
    () => widget.api.shipday(),
    held: () => _shipday,
    // (when nothing answers, the button keeps what it showed)
    keep: (board) => setState(() => _shipday = board),
    lost: _lost,
    alive: () => mounted,
  );

  Future<void> _readShipday() => _shipdayStale.read();

  /// The book was changed from here, or may have been on a screen that was just left: it is read again now.
  void _bookChanged() {
    _bookStale.mark();
    unawaited(_readBook());
  }

  // (both of them false when the answer was lost on its way, and either way the menu keeps the entry it had)
  Future<bool> _readClockSetting() async {
    try {
      final on = (await widget.api.clockSetting())?.enabled ?? false;
      if (mounted && on != _clockOn) setState(() => _clockOn = on);
      return true;
    } on ApiException catch (err) {
      return !err.away;
    }
  }

  Future<bool> _readContests() async {
    try {
      final shown = (await widget.api.contestList())?.shown ?? 0;
      if (mounted && shown != _contestsShown) setState(() => _contestsShown = shown);
      return true;
    } on ApiException catch (err) {
      return !err.away;
    }
  }

  /// Somebody else took the screen (a sign-in on a locked screen, a hands-free switch), or the same person
  /// came back to it: their notes are read at the next chance.
  void _onNotesSession() {
    final id = widget.session.staff?.staffId;
    if (id == _notesFor) return;
    _notesFor = id;
    if (id == null) return;
    _notesStale.mark();
    // a manager who has just signed in is alerted now, not within the half minute, and finds the button of the
    // online orders where the last manager at this device had it
    if (mounted && alwaysRoles.contains(widget.session.staff?.role)) {
      setState(() => _online ??= widget.api.onlineStatusHeld);
    }
    _onlineStale.mark();
    _machineStale.mark();
    _textsStale.mark(); // and whether this person reads the texts is theirs, not the last person's
    if (mounted && _inFront) {
      unawaited(_readNotes());
      unawaited(_readOnline());
      unawaited(_readMachine());
      unawaited(_readTexts());
    }
  }

  static String _noteKey(String staffId, ShiftNote note) => '$staffId/${note.id}/${note.editedMs ?? note.atMs}';

  /// The notes for the shift, for whoever is signed in: the ones they have not seen come up once, with one
  /// button, and the hub is told they have seen them. Only while the floor or the list is in front: an open
  /// check or a form is not interrupted, and the notes wait until this screen is back. A hub older than the
  /// notes, or one that does not answer, shows nothing.
  Future<void> _readNotes() async {
    final staff = widget.session.staff;
    if (staff == null || _notesBusy) return;
    if (!_notesStale.due()) return;
    _notesBusy = true;
    try {
      final mine = await widget.api.shiftNotes(staff.staffId);
      if (!mounted) return;
      final up = mine?.notes.length ?? 0;
      if (up != _notesUp) setState(() => _notesUp = up);
      final unseen = mine?.unseen ?? const <ShiftNote>[];
      final fresh = [
        for (final note in unseen)
          if (!_notesGot.contains(_noteKey(staff.staffId, note))) note,
      ];
      if (fresh.isNotEmpty) {
        // whoever took the screen meanwhile gets their own notes at the next reading
        if (!_inFront || widget.session.staff?.staffId != staff.staffId) {
          _notesStale.mark();
          return;
        }
        final got = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => ShiftNotesDialog(notes: fresh),
        );
        if (!mounted) return;
        // the screen locked under the notes and somebody else tapped the button: this person has not seen them
        if (got != true || widget.session.staff?.staffId != staff.staffId) {
          _notesStale.mark();
          return;
        }
        _notesGot.addAll([for (final note in fresh) _noteKey(staff.staffId, note)]);
      }
      final tell = [
        for (final note in unseen)
          if (_notesGot.contains(_noteKey(staff.staffId, note))) note.id,
      ];
      if (tell.isEmpty) return;
      await widget.api.notesSeen(staff.staffId, tell);
      _notesGot.removeWhere((key) => key.startsWith('${staff.staffId}/'));
    } on ApiException catch (err) {
      // nothing answers, or the hub could not keep it: asked again in a while, not at once
      if (err.away) _lost(_notesStale);
    } finally {
      _notesBusy = false;
    }
  }

  /// Sets [_clock] for the next moment the clock alone changes this screen: the rush running out, or an
  /// order for later nearing or reaching its time to start.
  void _armClock() {
    _clock?.cancel();
    final now = DateTime.fromMillisecondsSinceEpoch(widget.api.nowMs()); // the hub's clock, as the list is drawn by
    DateTime? next;
    void consider(DateTime? at) {
      if (at != null && at.isAfter(now) && (next == null || at.isBefore(next!))) next = at;
    }

    final rush = _quotes?.rush;
    if (rush != null) consider(DateTime.fromMillisecondsSinceEpoch(rush.until));
    for (final order in _orders) {
      final promised = order.promisedAt;
      if (order.isTakeout && order.isOpen && order.forLater && promised != null) {
        consider(laterStageChanges(promisedAt: promised, quotedMinutes: order.quotedMinutes, now: now));
      }
    }
    // the count of parties waiting turns amber, then red, with the one that has waited longest for its time
    final hubNow = widget.api.nowMs();
    final turns = _wait?.nextLevelChange(hubNow);
    if (turns != null) consider(now.add(Duration(milliseconds: turns - hubNow)));
    // and the count of booked tables with the reservation that is next near its time, or past it
    final due = _book?.nextChange(hubNow);
    if (due != null) consider(now.add(Duration(milliseconds: due - hubNow)));
    final at = next;
    if (at == null) return;
    _clock = Timer(at.difference(now) + const Duration(seconds: 1), () {
      if (!mounted) return;
      setState(() {});
      _armClock();
    });
  }
}
