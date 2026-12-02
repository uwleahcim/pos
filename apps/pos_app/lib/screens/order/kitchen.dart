part of '../order_screen.dart';

/// The check and the kitchen: firing a held course or everything, a dish held back or let go, and the word
/// that the dishes the kitchen made went out.
mixin _OrderKitchen on _OrderCore, _OrderSending {
  /// The dishes of the check that the kitchen marked made and nobody said went out, while they are still
  /// pointed at ([readyShownMs]): what the top bar names as ready.
  List<Line> _readyLines(Order? order) {
    if (order == null || !order.isOpen) return const [];
    final now = (widget.now ?? _deviceNow)();
    return [
      for (final line in order.activeLines)
        if (line.kitchen?.waitsAt(now) ?? false) line,
    ];
  }

  /// The server carried these dishes to the table: they went out. It is the word the pass says at its own
  /// screen (a `done` named for the pass), so the dishes leave that screen too, and it changes nothing of
  /// the check. Undo takes it back.
  Future<void> _wentOut(List<Line> lines) async {
    final ids = [for (final line in lines) line.lineId];
    if (ids.isEmpty) return;
    final who = {'by': ?_staffName, 'by_id': ?_staffId};
    await _append('done', {'station': passStation, 'line_ids': ids, ...who});
    if (!mounted) return;
    final count = lines.fold(0, (n, line) => n + line.qty);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const ValueKey('went-out-said'),
          content: Text(count == 1 ? '1 dish went out.' : '$count dishes went out.'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () =>
                unawaited(_append('done', {'station': passStation, 'line_ids': ids, 'done': false, ...who})),
          ),
        ),
      );
  }

  /// Sends a held course (or everything) to the kitchen. Sending has two forms: stay on the check for the
  /// next round, or leave it for the next table. A dish kept back on hold is left by the hub, whichever
  /// course is fired (docs/hold.md); [onHold] is "Fire the 2 on hold", offered once nothing else is left to
  /// send: the holds are taken off by hand and the dishes go.
  Future<void> _fire(String course, {bool leave = false, bool onHold = false}) async {
    _sentHere = true;
    await _appendAll([
      if (onHold)
        for (final line in _order?.activeLines ?? const <Line>[])
          if (line.onHold && !line.fired) _holdOp(line, false),
      ('fire', {'course': course}),
    ]);
    if (leave && mounted) Navigator.of(context).pop();
  }

  /// A dish put on hold, or let go again, by whoever is at the screen.
  (String, Map<String, dynamic>) _holdOp(Line line, bool on) =>
      ('set_line', {'line_id': line.lineId, 'on_hold': on, 'by': ?_staffName, 'by_id': ?_staffId});

  /// The dishes in hand were let go over Hold: the ones the kitchen was not sent are kept back from the
  /// next fire, whichever course it is for. Over Unhold (every one of them is on hold already) they are let
  /// go again. A dish the kitchen has is left as it is: there is nothing to keep back.
  Future<void> _holdLot(List<Line> lines) async {
    final unsent = [
      for (final line in lines)
        if (!line.fired) line,
    ];
    if (unsent.isEmpty) return;
    final on = unsent.any((line) => !line.onHold);
    await _appendAll([
      for (final line in unsent)
        if (line.onHold != on) _holdOp(line, on),
    ]);
  }
}
