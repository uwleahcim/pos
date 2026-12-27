part of '../location_settings_screen.dart';

/// The first read of the screen, and "Try again": every setting asked of the hub, each by itself, so that a
/// hub that does not answer for one (an older hub) leaves that row saying so and the others as they are.
mixin _LocationLoading
    on
        _LocationSettingsCore,
        _LocationCourses,
        _LocationDeskPhones,
        _LocationPrinters,
        _LocationFaces,
        _LocationToGo,
        _LocationRules,
        _LocationReports,
        _LocationStaff {
  /// How long the page waits for its rows. They come up with it in one step, so that none of them grows
  /// once it is there and moves the ones below it (docs/nothing-shifts.md). A hub that takes longer is not
  /// waited for: the page comes up, and a row without its answer says that the hub is asked.
  static const _rowsWait = Duration(seconds: 1);

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      // without these there is no page, and nothing else is asked for
      final [coursing as Coursing, quotes as Quotes, phones as DeskPhoneLinks] = await Future.wait<Object>([
        widget.api.coursing(),
        widget.api.quotes(),
        widget.api.deskPhones(),
      ]);
      if (!mounted) return;
      setState(() {
        _quotes = quotes;
        _apply(coursing);
        _applyPhones(phones);
      });
    } on ApiException catch (err) {
      if (mounted) setState(() => _loadError = err.message);
      return;
    }
    final rows = sideBySide([
      () => _ask('what is sold out', widget.api.board, (board) => _board = board),
      _readOnline,
      if (_may('reports')) _readContests,
      if (_may(settingsPower)) ..._settingReads,
    ]);
    try {
      await rows.timeout(_rowsWait, onTimeout: () {});
    } finally {
      if (mounted) setState(() => _drawn = true);
    }
    await rows;
  }

  /// What the settings' own rows show, from the top of the page down.
  List<Future<void> Function()> get _settingReads {
    final (api, token) = (widget.api, widget.token);
    return [
      () => _ask('its staff', () => api.staffList(token), (staff) {
        _staffList = staff;
        _staffOlder = staff == null;
      }),
      () => _ask('auto-confirm', api.pinAutoSetting, (auto) => _pinAuto = auto),
      () => _ask('its screens', () => api.enrolledScreens(token), (screens) {
        _screens = screens;
        _screensOlder = screens == null;
      }),
      () => _ask('who may do what', api.powersTable, (powers) => _powers = powers),
      () => _ask('the guests and seats', api.seatsSetting, (seats) => _seats = seats),
      () => _ask('table timers', api.tableTimers, (timers) => _timers = timers),
      () => _ask('the to-go question', api.bagQuestion, (bag) => _bag = bag),
      () => _ask('the delivery fee', api.deliveryFees, (fees) => _fees = fees),
      _readLive,
      _readLookups,
      _readAddressList,
      // (no answer about Shipday: there is no switch to show)
      () => _ask('Shipday', api.shipdaySetting, (shipday) {
        _shipdayMoves = shipday?.movesChecks;
        _shipdayTells = shipday?.tellsReady;
        _shipdayPickup = shipday != null && shipday.sends ? shipday : null;
      }),
      () => _ask('kitchen screens', api.kitchenMinutes, (minutes) => _kitchenMinutes = minutes),
      () => _ask('the kitchen notes', api.kitchenNotes, (notes) => _kitchenNotes = notes),
      () => _ask('voids', api.voidRules, (voids) => _voids = voids),
      () => _ask('rounding', api.centRounding, (rounding) => _centRounding = rounding),
      () => _ask('the waste log', api.wasteReasons, (reasons) => _wasteReasons = reasons),
      () => _ask('a food cost to aim for', () => api.foodCostAim(token), (aim) => _aim = aim),
      ..._printerReads,
      () => _ask('points', api.pointsRules, (points) => _points = points),
      () => _ask('guest displays', api.guestDisplayRules, (rules) => _guestDisplay = rules),
      () => _ask('the time clock', api.clockSetting, (clock) => _clock = clock),
      () => _ask('the PBX', api.pbxStatus, (pbx) => _pbx = pbx),
      // (none from an older hub, or without a PBX: the extension is typed)
      () => _ask('the extensions', api.extensions, (extensions) => _extensions = extensions),
      // (none from an older hub: the list holds this device and Other)
      () => _ask('the devices', api.devicesSeen, (devices) => _devices = devices),
      ..._faceReads,
      () => _ask('its keys', () => api.hubKeys(token), (keys) {
        _hubKeys = keys;
        _hubKeysOlder = keys == null;
      }),
      // (no answer about the links in texts: the switches are not shown)
      () => _ask('links in texts', api.textPreviewsSetting, (previews) => _previews = previews),
    ];
  }
}
