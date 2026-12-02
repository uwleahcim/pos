part of '../location_settings_screen.dart';

/// What a manager comes to look at, at the top of the screen: what is sold out, how the online orders are
/// doing, the contests, and the report of what came off the checks. (The other reports are a row each in
/// `view.dart`: they keep nothing here.)
mixin _LocationReports on _LocationSettingsCore {
  ContestList? _contests; // the contests the location keeps (docs/contests.md); null from an older hub
  List<BoardRow>? _board; // what is sold out and what has a number left; null until the hub answers
  OnlineStatus? _online; // how the online orders are doing; null until the hub answers (an older hub)

  Future<void> _readContests() async {
    try {
      final contests = await widget.api.contestList();
      if (mounted) setState(() => _contests = contests);
    } on ApiException {
      // nothing answered about contests: the row says so
    }
  }

  /// The contests for the staff (docs/contests.md): every one the location keeps with its whole board, and,
  /// for a manager or an owner, setting one up.
  Future<void> _openContests() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ContestsScreen(
          api: widget.api,
          device: widget.device ?? '',
          token: widget.token,
          edits: _may(settingsPower),
        ),
      ),
    );
    if (mounted) await _readContests();
  }

  /// One line on the contests: the ones on the staff's screens by name, or that there is none.
  String get _contestsSummary {
    final contests = _contests;
    if (contests == null) return 'The hub has not answered about contests (an older hub: update it)';
    final running = [
      for (final c in contests.contests)
        if (c.state == 'running') c.name,
    ];
    final coming = [
      for (final c in contests.contests)
        if (c.isComing) c.name,
    ];
    if (running.isNotEmpty) return 'Running: ${running.join(', ')}';
    if (coming.isNotEmpty) return 'Coming: ${coming.join(', ')}';
    return contests.contests.isEmpty
        ? 'None set up: a board of who rings in the most sales, or the most of a dish'
        : 'None running';
  }

  Future<void> _readOnline() async {
    try {
      final online = await widget.api.onlineStatus();
      if (mounted) setState(() => _online = online);
    } on ApiException {
      // nothing answered about the online orders: the row says so
    }
  }

  /// How the online orders are doing, on a screen of its own; the row says how they stand once it is left.
  Future<void> _openOnline() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OnlineOrdersScreen(api: widget.api, by: widget.by ?? '', status: _online),
      ),
    );
    await _readOnline();
  }

  /// The 86 board: what is sold out and what is running low, read again each time it is opened.
  Future<void> _openBoard() async {
    final rows = await showDialog<List<BoardRow>>(
      context: context,
      builder: (_) => EightySixBoard(api: widget.api),
    );
    if (rows != null && mounted) setState(() => _board = rows);
  }

  /// What came off the checks, with the reports: in the voids' card for a manager, and with the other
  /// reports for someone who reads the reports and does not see the settings.
  Widget _adjustmentsRow(BuildContext context) => ListTile(
    key: const ValueKey('adjustments-report'),
    leading: const Icon(Icons.receipt_long_outlined),
    title: const Text('Voids and comps report'),
    subtitle: const Text('What came off the checks: by reason, by person and by manager'),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AdjustmentsScreen(api: widget.api, token: widget.token),
      ),
    ),
  );
}
