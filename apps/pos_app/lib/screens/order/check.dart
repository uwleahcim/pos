part of '../order_screen.dart';

/// The check as a whole: how the table pays (the split screen), its history for a manager, and opening a
/// closed check again.
mixin _OrderCheck on _OrderCore, _OrderSending, _OrderPapers {
  /// The check's whole history, for a manager (docs/check-history.md): every step, who did it, at which
  /// screen and when. Anyone may ask; the hub tells it to the PIN of a manager, or of someone the location
  /// handed the history to (docs/roles.md).
  Future<void> _history() async {
    final token = await showDialog<String>(
      context: context,
      builder: (_) => ManagerPinDialog(
        api: widget.api,
        device: widget.api.settings.device,
        action: 'Show the history',
        what: "read a check's history",
        power: 'history',
      ),
    );
    if (token == null || !mounted) return;
    await Navigator.of(context).push(
      PosPageRoute<void>(
        builder: (_) => CheckHistoryScreen(api: widget.api, token: token, orderId: widget.orderId),
      ),
    );
  }

  /// The order and its check as this screen shows them, for the split screen standing over it.
  SplitView? _view() {
    final order = _order;
    if (order == null) return null;
    return SplitView(order: order, check: _checkOf(order), billing: _billing);
  }

  /// The Split button beside the total: how the table pays. The screen that opens works on this order
  /// through this one, so what it changes goes out and is photographed like anything else done here.
  Future<void> _openSplit() => Navigator.of(context).push(
    PosPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => SplitScreen(
        changes: Listenable.merge([widget.outbox, _changes]),
        read: _view,
        onOps: _appendAll,
        onBill: (check) => _printBill(check: check),
        bySeat: _bySeat,
      ),
    ),
  );

  /// Opens a closed check again. Money was counted on it, so where a void takes a manager's PIN this does
  /// too: the hub checks the PIN and refuses a reopen without one (docs/voids.md, "What counts as a void").
  /// Where servers may void, and on a hub older than the rules, it opens as it always did.
  Future<void> _reopen() => _oneTap('reopen', () async {
    final VoidRules? rules;
    try {
      rules = await widget.api.voidRules(soon: true);
    } on ApiException catch (err) {
      _say(
        err.away
            ? 'Opening a closed check again needs a hub or the cloud, and none answers now.'
            : notDone(err, 'the check stays closed'),
      );
      return;
    }
    if (!mounted) return;
    String? approval;
    if (rules != null && rules.needsManager) {
      if (!widget.api.connection.value.isOnline) {
        _say("Opening a closed check again needs a manager's PIN, and no hub or cloud answers to check it.");
        return;
      }
      approval = await _approve('Opening this check again', purpose: 'void');
      if (approval == null) return;
    }
    await _append(reopenOp(by: _staffName, byId: _staffId, approval: approval));
  });
}
