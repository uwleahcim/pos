part of '../order_screen.dart';

/// Who the order is for: what the restaurant keeps about the customer at its number, the recorded calls and
/// the texts with that number, the guest's number on a table's check or a bar tab, and who the host seated.
mixin _OrderCustomer on _OrderCore, _OrderSending {
  String _customerNote = ''; // the line kept about the customer at this order's number
  List<String> _customerTags = const []; // and the tags a manager put on them in the guest list
  String? _noteFor; // the number's digits it was read for; null: not asked, or not given
  String _noteOf = ''; // and the digits of whom what stands here is said
  int? _customerPoints; // and the points they have, where the owner set a rate (docs/points.md)
  int _customerBackDue = 0; // and the bonus for coming back a check of today would earn them; 0 for none
  int _customerFirstDue = 0; // or, for a number that is new, the bonus for a first visit; 0 for none
  String _customerName = ''; // and the name the hub knows them by: who a bar tab's number is of
  OrderCalls _calls = OrderCalls.none; // the recorded calls with this order's number (docs/call-recordings.md)
  String? _callsFor; // the number's digits they were read for
  bool _callsLost = false; // they were asked for, and nobody could say them
  final _callsAccess = CallsAccess(); // the session somebody opened here to listen to them
  TextThread? _texting; // the conversation by text with a to-go order's customer; null shows no Text button
  ReadyText? _readyText; // what became of an old DOS POS order's ready text; null for any other order
  String? _textsFor; // who was signed in and the number it was read for
  TableGuests _table = TableGuests.none; // the parties the host seated on this check, and their tags
  bool _tableAsked = false; // they were asked for and given, once it was known that this is a table's check

  // What hangs on a check is four reads of their own, beside the check's. Each says whether it was given: false is
  // a call that was lost on its way, or an outage, and the screen asks again soon (`_readLines`). It was asked for
  // once, and a note that was lost ("no MSG") never came up for as long as the check was open.

  /// The line kept about the customer at this order's number ("no MSG, side door") and the tags a manager
  /// put on them ("VIP"), read once for the number: whoever rings the dishes in sees them, on a new order
  /// and on the one a caller comes back to. One that is not given leaves what stands here of the same customer,
  /// and takes down what was said of another.
  Future<bool> _readCustomer(Order order) async {
    final digits = phoneDigits(order.fields['phone']?.toString());
    if (digits == _noteFor) return true;
    _noteFor = digits;
    final customer = await widget.api.customer(digits);
    if (!mounted || _noteFor != digits) return true;
    final lost = widget.api.customerLost;
    if (lost) _noteFor = null;
    if (lost && digits == _noteOf) return false;
    _noteOf = digits;
    final note = customer?.note ?? '';
    final tags = customer?.tags ?? const <String>[];
    final points = customer?.points;
    final backDue = customer?.backDue ?? 0;
    final firstDue = customer?.firstDue ?? 0;
    final name = customer?.name.trim() ?? '';
    if (note == _customerNote &&
        listEquals(tags, _customerTags) &&
        points == _customerPoints &&
        backDue == _customerBackDue &&
        firstDue == _customerFirstDue &&
        name == _customerName) {
      return !lost;
    }
    setState(() {
      _customerNote = note;
      _customerTags = tags;
      _customerPoints = points;
      _customerBackDue = backDue;
      _customerFirstDue = firstDue;
      _customerName = name;
    });
    return !lost;
  }

  /// The recorded calls with this order's number (docs/call-recordings.md), read once for the number and
  /// [again] when the hub says the phone server has a new recording. An order without a number has none,
  /// and nobody is asked.
  Future<bool> _readCalls(Order order, {bool again = false}) async {
    final digits = phoneDigits(order.fields['phone']?.toString());
    if (digits == _callsFor && !again) return true;
    if (digits.length < customerDigits) {
      _callsFor = digits;
      if (!_calls.isEmpty) setState(() => _calls = OrderCalls.none);
      return true;
    }
    final OrderCalls? calls;
    try {
      calls = await widget.api.orderCalls(widget.orderId);
    } on ApiException catch (err) {
      // what was read of this number before stands; of another number it says nothing
      if (mounted && digits != _callsFor) {
        setState(() {
          _calls = OrderCalls.none;
          _callsLost = true;
        });
      }
      return !err.away; // (an answer that cannot be read is the same two seconds later)
    }
    if (!mounted) return true;
    if (calls == null) return false; // no hub has the order yet
    if (calls == _calls && digits == _callsFor) return true; // nothing new, and nothing to draw again
    setState(() {
      _callsFor = digits;
      _calls = calls!;
      _callsLost = false;
    });
    return true;
  }

  /// What the line of the calls says while it has none to show. That there is none is for the hub to say: it is
  /// empty while the hub is asked, and says so where nobody could tell. Of the number an order was opened with
  /// here it goes on saying so while the hub that just got the order is asked.
  String _noCalls(Order order) {
    if (_callsLost) return 'The recorded calls could not be read';
    final digits = phoneDigits(order.fields['phone']?.toString());
    return _opening != null || digits == _openedFor || digits == _callsFor ? 'No recorded calls yet' : '';
  }

  /// The conversation by text with a to-go order's customer (docs/text-inbox.md), for the Text button under
  /// the title: read once for the number and whoever is signed in, and [again] when the hub says a text
  /// came or was read. No button on a table's check, for a number no text can go to, for somebody who may
  /// not read the texts, or where the hub has no Twilio account.
  ///
  /// On an order from the old DOS POS the line says what became of its ready text instead ([ReadyText]), and
  /// why there is none where it has no number to go to.
  Future<bool> _readTexts(Order order, {bool again = false}) async {
    final staff = widget.session?.staff;
    final phone = order.isTakeout ? textNumber(order.phone) : null;
    final key = '${staff?.staffId}/${phone ?? order.phone}/${order.status}';
    if (key == _textsFor && !again) return true;
    if (staff == null || phone == null || !widget.api.powers.value.holds(staff.role, 'texts')) {
      _textsFor = key;
      final dos = order.isTakeout && phone == null && fromOldPos(order.fields);
      final none = dos && staff != null && widget.api.powers.value.holds(staff.role, 'texts')
          ? readyWithoutNumber(order.phone)
          : null;
      if (_texting != null || _readyText?.words != none?.words) {
        setState(() {
          _texting = null;
          _readyText = none;
        });
      }
      return true;
    }
    try {
      final dos = oldPosOrigin(order.fields);
      final page = await widget.api.textsWith(staff.staffId, phone, limit: dos == null ? 1 : null);
      if (!mounted) return true;
      _textsFor = key;
      setState(() {
        _texting = page.on ? page.thread : null;
        _readyText = page.on && dos != null
            ? readyTextOf(page, number: dos.number, day: dos.day, orderId: order.orderId, open: order.status == 'open')
            : null;
      });
      return true;
    } on ApiException catch (err) {
      // a hub older than the texts says so once; one that does not answer is asked again
      if (err.status != null) _textsFor = key;
      return err.status != null;
    }
  }

  Future<void> _showTexts(Order order) async {
    final staff = widget.session?.staff;
    if (staff == null) return;
    await showTextsWith(
      context,
      api: widget.api,
      staffId: staff.staffId,
      phone: order.phone,
      name: order.customerName.trim(),
      device: widget.api.settings.device,
    );
    if (mounted) unawaited(_readTexts(order, again: true));
  }

  /// Whether a call with this order's number may be recorded while it is open: a to-go order with a number,
  /// on a hub that reads a phone server's recordings. Its line keeps a place for the calls from the start.
  bool _listens(Order order) =>
      (_calls.linked || widget.api.recordsCalls) &&
      order.isTakeout &&
      phoneDigits(order.fields['phone']?.toString()).length >= customerDigits;

  Future<void> _showCalls() => showCalls(
    context,
    api: widget.api,
    orderId: widget.orderId,
    calls: _calls,
    access: _callsAccess,
    player: widget.callPlayer,
  );

  /// Whether this check carries the number of a guest at a table or at the bar: a walk-in who left one
  /// (docs/guest-list.md, "A walk-in's number"). A to-go order's number is its customer's, in its title.
  bool _hasGuestNumber(Order order) =>
      !order.isTakeout && phoneDigits(order.fields['phone']?.toString()).length >= customerDigits;

  /// The number of the guest who pays, typed on a table's check or a bar tab: a guest with no reservation
  /// is then a guest of the guest list, this check is their visit, and where the owner set a rate they earn
  /// points on it. It goes on the check as a to-go order's number does, so it is kept with no hub in reach;
  /// it prints on no bill and no ticket. The check's history keeps who typed it. A bar tab keeps the name
  /// it is called by: its number alone is typed.
  Future<void> _guestNumber(Order order) async {
    final tab = order.isTab;
    final typed = await showDialog<GuestNumber>(
      context: context,
      builder: (_) => GuestNumberDialog(
        phone: order.phone.trim(),
        name: tab ? '' : order.customerName.trim(),
        named: !tab,
        where: tab ? 'this tab' : 'Table ${order.table}',
        lookup: widget.api.customer,
        numbers: widget.api.matchNumbers,
      ),
    );
    if (typed == null || !mounted) return;
    final changed = Changed([
      if (typed.phone != order.phone.trim()) Fields.phone.orOff(typed.phone.isEmpty ? null : typed.phone),
      if (!tab && typed.name != order.customerName.trim())
        Fields.customerName.orOff(typed.name.isEmpty ? null : typed.name),
    ]);
    if (changed.isEmpty) return;
    await _append(fieldsOp(changed, by: _staffName, byId: _staffId));
    final now = _order;
    if (mounted && now != null) unawaited(_readCustomer(now)); // their note, tags and points, without the wait
  }

  /// Who the host seated on this check, for a table's check: the party of a reservation or of the waitlist,
  /// by its name, with the note written on it ("Window table, birthday") and the tags its number carries
  /// ("VIP"). None of it is on the check: the hub reads it from the book and the list (docs/guest-list.md,
  /// "At the table"). Asked when the check is opened or first read, when the hub says the book or the
  /// waitlist changed (a party sat down or joined the table, a tag was put on or taken off), and now and
  /// then. A to-go order and a bar tab have nobody seated: they do not ask.
  Future<bool> _readTable({Order? of}) async {
    if (!((of ?? _order)?.hasTable ?? false)) return true;
    _tableAsked = true;
    final table = await widget.api.tableGuests(widget.orderId);
    if (table == null) _tableAsked = false;
    if (!mounted) return true;
    if (table != null && table != _table) setState(() => _table = table);
    return table != null;
  }

  /// Whether who pays this check can be said here: the hub takes the word, two or more of the check's
  /// guests could be the one, and somebody is signed in to say it.
  bool get _asksPayer => _table.asksPayer && _staffId != null;

  /// Says which guest of this check pays it, or takes the word back: the check's money counts for that
  /// guest in the guest list and for no other (docs/guest-list.md, "Who pays"). It is a word about the
  /// guest list alone: no money is taken, and nothing is written on the check, the bill or a ticket. The
  /// hub keeps it, so it needs one that answers.
  Future<void> _sayPayer(SeatedParty party, bool pays) async {
    final staffId = _staffId;
    if (staffId == null) return;
    try {
      final table = await widget.api.sayPayer(staffId, widget.orderId, party.key, pays: pays);
      if (!mounted) return;
      setState(() => _table = table);
    } on ApiException catch (err) {
      if (!mounted) return;
      _say(notDone(err, 'who pays stays as it is'));
    }
  }

  /// The tags this check shows by themselves: the ones of the customer at its number, and from a hub that
  /// says the table's tags without saying whose, those after them, each once whatever its capitals. The
  /// tags of a party the hub names stand beside its name.
  List<String> get _guestTags {
    if (_table.parties.isNotEmpty || _table.tags.isEmpty) return _customerTags;
    final said = {for (final tag in _customerTags) tag.toLowerCase()};
    return [
      ..._customerTags,
      for (final tag in _table.tags)
        if (said.add(tag.toLowerCase())) tag,
    ];
  }
}
