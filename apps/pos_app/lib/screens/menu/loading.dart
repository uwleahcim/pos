part of '../menu_panel.dart';

/// Reading the menu: at the start, when the hub says it changed, and now and then while it cannot say; with
/// every dish's sizes and choices kept for when no hub answers, and the kitchen's one-tap notes read ahead.
mixin _MenuLoading on _MenuPanelCore, _MenuMenus, _MenuMotion, _MenuGoesWith {
  String? _error;
  final _itemCache = <String, ItemDetail>{};
  int? _revision;
  DateTime _loadedAt = DateTime(0);

  // The hub tells the panel when the menu was saved or a dish 86'd; the timer only asks for the revision
  // while it cannot, and once a minute.
  late final _poll = SafetyPoll(widget.api.live, every: 12);

  /// The location's one-tap notes to the kitchen, read ahead once so a dish's sheet has its buttons at once
  /// (each sheet reads them again as it opens, so a change of the list needs no word from the hub's feed).
  /// With nothing answering the last list read stands.
  Future<void> _readKitchenNotes() async {
    try {
      await widget.api.kitchenNotes();
    } on ApiException {
      // the note is typed, as before
    }
  }

  /// How the location rounds to the cent, read ahead once: a check opened while no hub answers is estimated
  /// by the rule last read (docs/rounding.md). With nothing answering that rule stands.
  Future<void> _readCentRounding() async {
    try {
      await widget.api.centRounding();
    } on ApiException {
      // the rule last read stands, and the standard one where none was
    }
  }

  /// The hub says the menu changed: a save moves the revision, an 86 does not, so the menu is read either
  /// way (the hub answers "the one you have" when it is). A feed that just connected says nothing about
  /// the menu, so the revision is asked for once.
  void _onLive(LiveChange change) {
    if (change.menu) {
      unawaited(_load());
    } else if (change.everything) {
      unawaited(_check(told: true));
    }
  }

  Future<void> _load() async {
    try {
      final (revision, menus) = await widget.api.menus();
      if (mounted) {
        setState(() {
          // a dish being asked its choices is asked them as they stand now
          if (!identical(menus, _menus)) _pending?.stand(menus.onSale);
          _menus = menus;
          _revision = revision;
          _loadedAt = DateTime.now();
          _error = null;
          _itemCache.clear();
        });
        final shown = _offer;
        if (shown != null) {
          // the tray moves only if it now holds more or fewer dishes: a menu read again moves nothing else
          final now = _offerOn(shown);
          if (now?.entries.length != shown.entries.length) _startTransition(resetScroll: false);
          setState(() {
            _offer = now;
            if (now != null) _lastOffer = now;
          });
        }
      }
      unawaited(_prefetch(revision));
    } on ApiException catch (err) {
      if (mounted) setState(() => _error = notRead(err, 'The menu'));
    }
  }

  /// Saves every dish's sizes and choices with the menu, so the screen can still configure a dish when no
  /// backend answers (ADR 6). The device keeps them per menu revision, so this downloads nothing while the
  /// dishes of this revision are already saved: a panel opened for every order must not read ten megabytes
  /// and write 559 dishes each time (it did, and the screen froze for seconds). Quietly skipped when nothing
  /// answers or the hub is older than this call.
  Future<void> _prefetch(int revision) async {
    try {
      await widget.api.prefetchItems(revision: revision);
    } on ApiException {
      // next load tries again
    }
  }

  /// A manager saved the menu (or the hour changed the menus open): read it again, keeping the open category.
  Future<void> _check({bool told = false}) async {
    if (_menus == null) return _load();
    if (DateTime.now().difference(_loadedAt) >= MenuPanelCheck.reload) return _load();
    if (!told && !_poll.due()) return; // the hub would have said
    _poll.asked();
    try {
      if (await widget.api.menuRevision() != _revision) await _load();
    } on ApiException {
      // offline: keep showing the menu already here; the status icon says why
    }
  }
}
