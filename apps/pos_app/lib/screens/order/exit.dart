part of '../order_screen.dart';

/// Leaving the check, by whatever way: what happens to a new order nothing was rung in on, whether the
/// device goes back to sign-in, and a bar tab that is seated at a table.
mixin _OrderExit on _OrderCore, _OrderSending {
  /// Whether leaving this check signs the person out: the device goes back to sign-in after sending
  /// ([Settings.signOutAfterSend], for a screen several people share) and dishes were sent from here.
  bool get _signsOutOnLeaving =>
      _sentHere && widget.api.settings.signOutAfterSend && (widget.session?.signedIn ?? false);

  /// The check was left, by whatever way (the back arrow, a send that leaves, closing it). After a send on a
  /// device that goes back to sign-in, the person is signed out: once the screen is on its way out, since
  /// signing out closes whatever is open and the navigator is busy with this very leaving.
  void _left(bool didPop, [Object? result]) {
    if (!didPop) return;
    // What was typed in the details and not kept yet is written. An order nothing was put on is opened
    // all the same once something was said of its customer; one that was only looked at never was an
    // order, and neither was a call that turned out to be about a table. A tab on its way to a table is
    // one, whatever is on it: the table takes its check.
    _details.currentState?.flush(leaving: true);
    final opening = _opening;
    if (opening != null &&
        (result is SeatTab || (result is! BookForCaller && result is! Booking && _worthKeeping(opening)))) {
      unawaited(_appendAll(const []));
    }
    // left to seat a tab: the person is still at it, and is signed out once it sat down ([SeatTab])
    if (result is SeatTab || !_signsOutOnLeaving) return;
    final session = widget.session;
    unawaited(Future.microtask(() => session?.signOut()));
  }

  /// "Seat at a table" on a bar tab: this screen closes, and the floor map comes up for the table.
  void _seatTab(Order order) => Navigator.of(context).pop(SeatTab(order, thenSignOut: _signsOutOnLeaving));
}
