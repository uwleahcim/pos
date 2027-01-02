part of '../order_screen.dart';

/// How the check opens (docs/nothing-shifts.md, "How a screen opens"). Its name, its buttons and the bar over the
/// menu stand from the first frame as the list of checks has them ([_known]). What is under the bar comes with
/// them, except on a check that something hangs on which only the hub can say: a customer's note and tags stand in
/// a line over the menu, and pushed it down as they came. There it comes in one step, with those lines.
mixin _OrderOpening on _OrderCore, _OrderCustomer {
  /// How long what is under the bar waits for its lines: a hub slower than this is not waited for.
  static const _patience = Duration(milliseconds: 400);

  Timer? _waiting; // while what is under the bar waits; null from then on

  /// Whether what is under the bar is drawn: the check was read, or could not be, or nothing is waited for.
  bool get _comeUp => _waiting == null || _read != null || _notRead != null;

  /// As the screen opens: whether anything is to be waited for. With no hub in reach nothing is.
  void _waitForLines() {
    if (!widget.api.connection.value.isOnline) return;
    final known = _known;
    if (known == null || _linesHangOn(known)) _waiting = Timer(_patience, _linesSaid);
  }

  /// The lines were said, or were waited for long enough.
  void _linesSaid() {
    if (_waiting == null || !mounted) return;
    _waiting?.cancel();
    setState(() => _waiting = null);
  }

  /// Whether a line over the check waits for the hub: what is kept about the customer at its number, with their
  /// texts and their calls, and the party the host seated on it.
  static bool _linesHangOn(Order order) => phoneDigits(order.phone).length >= customerDigits || order.seated.isNotEmpty;
}
