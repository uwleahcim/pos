part of '../orders_screen.dart';

/// How the home screen opens (docs/nothing-shifts.md, "How a screen opens"). Somebody who has just signed in is
/// reaching for one of the bar's buttons, and which of them there are and what is marked on them follows from what
/// the hub says: is there a waitlist, who drives, how are the online orders doing.
///
/// They stand from the first frame as the last person at this screen had them, and all of it is read again at once.
/// The first person after the app was started had nobody before them, and nor had the first manager for what only a
/// manager is told: for these two the screen is drawn with the last of its answers, [_patience] after it was opened
/// whatever is still on its way, and at once where no hub answers.
mixin _OrdersOpening on _OrdersCore, _OrdersRoster, _OrdersReads {
  static const _patience = Duration(milliseconds: 400);

  bool _whole = false;
  Timer? _holding;

  /// What this terminal holds of the screen, and the first reading of it all.
  void _openUp() {
    final api = widget.api;
    final manages = alwaysRoles.contains(widget.session.staff?.role);
    _quotes = api.quotesHeld;
    // The list of checks too: it used to stand empty, saying that no checks are open, until the hub
    // answered, and the rows then took the place of those words at every sign-in.
    if (api.ordersHeld(status: 'open') case final held?) {
      _orders = held;
      _leftOpen = held.leftOpen ?? 0;
      _ordersRead = true;
    }
    _wait = api.waitlistHeld;
    _book = api.reservationsHeld;
    _shipday = api.shipdayHeld;
    _online = api.onlineStatusHeld; // (shown to a manager alone)
    if (api.staffHeld case final staff?) {
      _roster = staff;
      _rosterAsked = true;
    }
    _whole = !api.connection.value.isOnline || (_ordersRead && (!manages || api.onlineSaid));
    if (!_whole) _holding = Timer(_patience, _stand);
    // (the staff are asked for with the quote times)
    unawaited(
      Future.wait([
        _readQuotes(),
        _rosterRead,
        _readWait(),
        _readBook(),
        _readOnline(),
        _readTexts(),
        _readShipday(),
        _refresh(),
      ]).whenComplete(_stand),
    );
  }

  /// The screen is there, and stays.
  void _stand() {
    _holding?.cancel();
    if (mounted && !_whole) setState(() => _whole = true);
  }
}
