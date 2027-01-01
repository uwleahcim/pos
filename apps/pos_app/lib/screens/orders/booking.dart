part of '../orders_screen.dart';

/// The waitlist and the reservation book from the home screen: each opens on a screen of its own, and
/// **Seat** there comes back here with the party the next table tapped is for.
mixin _OrdersBooking on _OrdersCore, _OrdersReads {
  /// The waitlist: who is waiting for a table. **Seat** on a party there brings the floor map up, and the
  /// next table tapped is theirs ([_seatPartyAt]).
  Future<void> _waitlist() async {
    final staff = widget.session.staff;
    if (staff == null) return;
    final left = await Navigator.of(context).push<Object?>(
      PosPageRoute(
        builder: (_) => WaitlistScreen(
          api: widget.api,
          staffId: staff.staffId,
          list: _wait,
          book: _book,
          device: widget.settings.device,
          texts: widget.api.powers.value.holds(staff.role, 'texts'),
        ),
      ),
    );
    if (!mounted) return;
    if (left is SeatParty) {
      setState(() {
        _seatingParty = left.party;
        _seating = null;
        _moving = null;
        _floor = true;
      });
    }
    _waitStale.mark();
    unawaited(_readWait());
    _bookChanged(); // a booked party may have been marked from there, by another screen
    if (left is OpenReservations) unawaited(_reservations());
  }

  /// The reservation book (docs/reservations.md): the tables booked for today and the days ahead. **Seat**
  /// on a reservation of today brings the floor map up, and the next table tapped is theirs
  /// ([_seatPartyAt]), as for a party off the waitlist.
  ///
  /// With [day] the book opens at that day, and with [open] at that reservation of it: the one somebody is
  /// calling about.
  Future<void> _reservations({String? day, String? open}) async {
    final staff = widget.session.staff;
    if (staff == null) return;
    final left = await Navigator.of(context).push<Object?>(
      PosPageRoute(
        builder: (_) => ReservationsScreen(
          api: widget.api,
          staffId: staff.staffId,
          waitlist: _wait != null,
          day: day,
          open: open,
          device: widget.settings.device,
        ),
      ),
    );
    if (!mounted) return;
    _bookChanged(); // what was booked, changed or called off there is on the waitlist's button at once
    if (left is SeatBooking) {
      setState(() {
        _seatingParty = left.booking;
        _seating = null;
        _moving = null;
        _floor = true;
      });
    }
    if (left is OpenWaitlist) unawaited(_waitlist());
  }

  /// **Book a table** in a to-go order's details (docs/reservations.md): the reservation form comes up with
  /// the name and the number the order had, so somebody who calls for a table is booked without a word
  /// typed twice. The book says the day it is and what it takes; with no hub answering it is said so, since
  /// the book is kept there.
  Future<void> _bookForCaller(BookForCaller who) async {
    final staff = widget.session.staff;
    if (staff == null) return;
    final messenger = ScaffoldMessenger.of(context);
    // A button does not keep it up: Flutter would, until it is tapped, and it was written to go.
    void say(String words, {SnackBarAction? action}) => messenger.say(
      SnackBar(key: const ValueKey('call-booking'), content: Text(words), action: action, persist: false),
    );
    final Book? book;
    try {
      book = await widget.api.reservations();
    } on ApiException {
      return say('The hub cannot be reached, and the reservation book is kept there. Try again in a moment.');
    }
    if (book == null) return say('This hub is older than reservations. Update the hub for them.');
    if (!mounted) return;
    final after = await showDialog<Book>(
      context: context,
      builder: (_) => BookingDialog(
        api: widget.api,
        staffId: staff.staffId,
        book: book!,
        name: who.name,
        phone: who.phone,
        underCall: widget.phone?.onCall ?? false,
      ),
    );
    final made = after?.booking;
    if (after == null || made == null || !mounted) return;
    _bookChanged(); // a table booked for today is one more to come
    final day = bookDayWords(made.day, after.today);
    final on = day == 'Today' || day == 'Tomorrow' ? day.toLowerCase() : day;
    say(
      '${made.name} is booked for $on at ${made.time}',
      action: SnackBarAction(
        label: 'The book',
        onPressed: () => unawaited(_reservations(day: made.day)),
      ),
    );
  }
}
