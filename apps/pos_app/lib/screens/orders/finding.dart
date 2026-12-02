part of '../orders_screen.dart';

/// The checks the list shows, and finding one: the search box in the chips' row, and the day a manager
/// looks through.
mixin _OrdersFinding on _OrdersCore, _OrdersReads {
  // The chip the list of checks is narrowed to (Later, Cooking, Ready, Unpaid); null lists every check.
  ToGoChip? _chip;
  // The list of checks is narrowed to the bar's open tabs, by the name on each (the Tabs chip).
  bool _tabsOnly = false;
  final _find = TextEditingController();
  final _findFocus = FocusNode(debugLabel: 'find a check');

  /// The checks to list: the backend's, and before them the ones opened on this screen that no backend has
  /// heard of yet (their create is still queued), so a check taken offline can be reopened. Another day's
  /// checks are the backend's alone: what is queued here is today's.
  List<(Order, bool)> get _listed {
    if (_finding && _findDay != null) {
      // A hub from before days answers with the last day's checks whatever day was asked: those say no
      // opening time, and are not that day's.
      return [
        for (final o in _orders)
          if (o.openedMs != null) (o, false),
      ];
    }
    final queued = queuedOrders(widget.outbox).where((q) => !_orders.any((o) => o.orderId == q.orderId));
    return [for (final q in queued) (q, true), for (final o in _orders) (o, false)];
  }

  /// Opens the search box in the chips' row: the list takes in the closed checks of the last day.
  void _startFinding() {
    setState(() {
      _finding = true;
      _chip = null;
      _tabsOnly = false;
    });
    unawaited(_refresh());
  }

  /// Closes the search: the list is the open checks again (and the closed ones, if they were shown).
  void _stopFinding() {
    if (!_finding) return;
    setState(() {
      _finding = false;
      _findDay = null;
      _find.clear();
    });
    unawaited(_refresh());
  }

  /// A manager looks through another day's checks: the calendar goes back a year and never forward.
  Future<void> _pickFindDay() async {
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _findDay ?? today,
      firstDate: today.subtract(const Duration(days: 366)),
      lastDate: today,
      helpText: 'Checks opened on',
    );
    if (picked == null || !mounted) return;
    setState(() => _findDay = DateTime(picked.year, picked.month, picked.day));
    unawaited(_refresh());
  }

  void _clearFindDay() {
    setState(() => _findDay = null);
    unawaited(_refresh());
  }
}
