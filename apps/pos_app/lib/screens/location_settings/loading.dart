part of '../location_settings_screen.dart';

/// How the page opens: the courses, the quote times and the desk phones first, which say whether a hub is there at
/// all, and then everything else at once, each by itself ([_Ask]). The page stands there when all of it has come to
/// an end, so that nothing on it moves under a finger; and [_patience] after the first of it at the latest, so that
/// one lost answer does not keep a manager from the forty that came.
mixin _LocationLoading
    on
        _LocationSettingsCore,
        _LocationAsking,
        _LocationCourses,
        _LocationDeskPhones,
        _LocationPrinters,
        _LocationFaces,
        _LocationToGo,
        _LocationRules,
        _LocationReports,
        _LocationStaff {
  /// How long the page waits for the slowest of its answers. A hub in the house has given all of them in a tenth of
  /// that; what the Wi-Fi lost once and sent again is in within it, and what it lost for good never comes.
  static const _patience = Duration(seconds: 1);

  Timer? _holding;

  Future<void> _load() async {
    setState(() => _loadError = null);
    final api = widget.api;
    try {
      final (coursing, quotes, phones) = (api.coursing(), api.quotes(), api.deskPhones());
      await Future.wait<Object>([coursing, quotes, phones]);
      if (!mounted) return;
      _quotes = await quotes;
      _apply(await coursing);
      _applyPhones(await phones);
    } on ApiException catch (err) {
      if (mounted) setState(() => _loadError = unread(err, "The location's settings"));
      return;
    }
    _holding = Timer(_patience, _stand);
    await _askAll([
      for (final what in _Ask.values)
        if (_shows(what)) what,
    ]);
    _stand();
  }

  /// The page is there, and stays.
  void _stand() {
    _holding?.cancel();
    if (mounted && !_open) setState(() => _open = true);
  }

  /// Whether the page has a place for [what], for whoever opened it.
  bool _shows(_Ask what) => switch (what) {
    _Ask.board || _Ask.online => true,
    _Ask.contests => _may('reports'),
    _ => _may(settingsPower),
  };

  /// What each is read with, and what its answer is kept as.
  @override
  Future<void> _ask(_Ask what) {
    final api = widget.api, token = widget.token;
    return switch (what) {
      _Ask.board => _keep(what, api.board, (rows) => _board = rows),
      _Ask.online => _keep(what, api.onlineStatus, (online) => _online = online),
      _Ask.contests => _keep(what, api.contestList, (contests) => _contests = contests),
      _Ask.staff => _keep(what, () => api.staffList(token), (staff) => _staffList = staff),
      _Ask.pinAuto => _keep(what, api.pinAutoSetting, (auto) => _pinAuto = auto),
      _Ask.screens => _keep(what, () => api.enrolledScreens(token), (screens) => _screens = screens),
      _Ask.powers => _keep(what, api.powersTable, (powers) => _powers = powers),
      _Ask.seats => _keep(what, api.seatsSetting, (seats) => _seats = seats),
      _Ask.timers => _keep(what, api.tableTimers, (timers) => _timers = timers),
      _Ask.bag => _keep(what, api.bagQuestion, (bag) => _bag = bag),
      _Ask.fees => _keep(what, api.deliveryFees, (fees) => _fees = fees),
      _Ask.live => _keep(what, api.liveDrive, (live) => _live = live),
      _Ask.lookups => _keep(what, api.driveLookups, (lookups) => _lookups = lookups),
      _Ask.addresses => _keep(what, api.addressList, (setting) => _addressList = setting),
      _Ask.shipday => _keep(what, api.shipdaySetting, (shipday) {
        _shipdayMoves = shipday?.movesChecks;
        _shipdayTells = shipday?.tellsReady;
        _shipdayPickup = shipday != null && shipday.sends ? shipday : null;
      }),
      _Ask.kitchen => _keep(what, api.kitchenMinutes, (minutes) => _kitchenMinutes = minutes),
      _Ask.kitchenNotes => _keep(what, api.kitchenNotes, (notes) => _kitchenNotes = notes),
      _Ask.voids => _keep(what, api.voidRules, (voids) => _voids = voids),
      _Ask.rounding => _keep(what, api.centRounding, (rounding) => _centRounding = rounding),
      _Ask.waste => _keep(what, api.wasteReasons, (reasons) => _wasteReasons = reasons),
      _Ask.aim => _keep(what, () => api.foodCostAim(token), (aim) => _aim = aim),
      _Ask.printers => _keep(what, () async => (await api.printerSettings(), await api.printStations()), (read) {
        _printers = read.$1;
        _stations = read.$2;
      }),
      _Ask.restaurant => _keep(what, api.restaurantDetails, (restaurant) => _restaurant = restaurant),
      _Ask.layouts => _keep(what, api.printLayouts, (layouts) => _printLayouts = layouts),
      _Ask.bill => _keep(what, api.billSettings, (bill) => _bill = bill),
      _Ask.skips => _keep(what, api.ticketSkips, (skips) => _ticketSkips = skips),
      _Ask.tickets => _keep(what, api.ticketWords, (words) => _ticketWords = words),
      _Ask.points => _keep(what, api.pointsRules, (points) => _points = points),
      _Ask.guestDisplay => _keep(what, api.guestDisplayRules, (rules) => _guestDisplay = rules),
      _Ask.clock => _keep(what, api.clockSetting, (clock) => _clock = clock),
      _Ask.pbx => _keep(what, api.pbxStatus, (pbx) => _pbx = pbx),
      _Ask.extensions => _keep(what, api.extensions, (extensions) => _extensions = extensions),
      _Ask.devices => _keep(what, api.devicesSeen, (devices) => _devices = devices),
      _Ask.faces => _keep(
        what,
        () async => (await api.faceStatus(), await api.faceSetting(), await api.adminStaff(token)),
        (read) {
          _faceStatus = read.$1;
          _faceEnabled = read.$2;
          _staff = read.$3;
        },
      ),
      _Ask.handsFree => _keep(what, api.handsFree, (handsFree) => _handsFree = handsFree),
      _Ask.keys => _keep(what, () => api.hubKeys(token), (keys) => _hubKeys = keys),
      _Ask.texts => _keep(what, api.textPreviewsSetting, (previews) => _previews = previews),
    };
  }

  /// Reads one of them. What was there before stands where it cannot be read again: only a hub that says that it has
  /// no such thing takes it away.
  Future<void> _keep<T>(_Ask what, Future<T> Function() read, void Function(T value) keep) async {
    late final VoidCallback came;
    try {
      final value = await read();
      came = () {
        keep(value);
        value == null ? _missing[what] = null : _missing.remove(what);
      };
    } on ApiException catch (err) {
      came = () => _missing[what] = unread(err, what.words, older: what.older).older ? null : err;
    }
    if (!mounted) return;
    // (nothing is drawn for an answer while the reading mark turns)
    _open ? setState(came) : came();
  }
}
