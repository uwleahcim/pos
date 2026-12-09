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
  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final coursing = await widget.api.coursing();
      final quotes = await widget.api.quotes();
      final phones = await widget.api.deskPhones();
      if (!mounted) return;
      setState(() {
        _quotes = quotes;
        _apply(coursing);
        _applyPhones(phones);
      });
    } on ApiException catch (err) {
      if (mounted) setState(() => _loadError = err.message);
    }
    try {
      final seats = await widget.api.seatsSetting();
      if (mounted) setState(() => _seats = seats);
    } on ApiException {
      // nothing answered about the seats: the switch says so
    }
    try {
      final auto = await widget.api.pinAutoSetting();
      if (mounted) setState(() => _pinAuto = auto);
    } on ApiException {
      // nothing answered about auto-confirm: the switch says so
    }
    try {
      final previews = await widget.api.textPreviewsSetting();
      if (mounted) setState(() => _previews = previews);
    } on ApiException {
      // nothing answered about the links in texts: the switches are not shown
    }
    try {
      final shipday = await widget.api.shipdaySetting();
      if (mounted) {
        setState(() {
          _shipdayMoves = shipday?.movesChecks;
          _shipdayTells = shipday?.tellsReady;
          _shipdayPickup = shipday != null && shipday.sends ? shipday : null;
        });
      }
    } on ApiException {
      // nothing answered about Shipday: there is no switch to show
    }
    try {
      final pbx = await widget.api.pbxStatus();
      if (mounted) setState(() => _pbx = pbx);
    } on ApiException {
      // the card then says the hub did not answer about the PBX
    }
    try {
      final extensions = await widget.api.extensions();
      if (mounted) setState(() => _extensions = extensions);
    } on ApiException {
      // an older hub, or no PBX: the extension is typed
    }
    try {
      final devices = await widget.api.devicesSeen();
      if (mounted) setState(() => _devices = devices);
    } on ApiException {
      // an older hub: the list holds this device and Other
    }
    try {
      final timers = await widget.api.tableTimers();
      if (mounted) setState(() => _timers = timers);
    } on ApiException {
      // an older hub without table timers: the card says so
    }
    try {
      final minutes = await widget.api.kitchenMinutes();
      if (mounted) setState(() => _kitchenMinutes = minutes);
    } on ApiException {
      // no answer: the row says so
    }
    try {
      final rules = await widget.api.guestDisplayRules();
      if (mounted) setState(() => _guestDisplay = rules);
    } on ApiException {
      // no answer: the row says so
    }
    try {
      final voids = await widget.api.voidRules();
      if (mounted) setState(() => _voids = voids);
    } on ApiException {
      // nothing answered about voids: the card says so
    }
    try {
      final bag = await widget.api.bagQuestion();
      if (mounted) setState(() => _bag = bag);
    } on ApiException {
      // nothing answered about the to-go question: the row says so
    }
    try {
      final fees = await widget.api.deliveryFees();
      if (mounted) setState(() => _fees = fees);
    } on ApiException {
      // nothing answered about the delivery fee: the row says so
    }
    await _readLive();
    await _readLookups();
    await _readAddressList();
    try {
      final points = await widget.api.pointsRules();
      if (mounted) setState(() => _points = points);
    } on ApiException {
      // nothing answered about points: the row says so
    }
    try {
      final aim = await widget.api.foodCostAim(widget.token);
      if (mounted) setState(() => _aim = aim);
    } on ApiException {
      // nothing answered about the food cost to aim for: the row says so
    }
    try {
      final notes = await widget.api.kitchenNotes();
      if (mounted) setState(() => _kitchenNotes = notes);
    } on ApiException {
      // nothing answered about the kitchen notes: the row says so
    }
    try {
      final rounding = await widget.api.centRounding();
      if (mounted) setState(() => _centRounding = rounding);
    } on ApiException {
      // nothing answered about rounding: the row says so
    }
    try {
      final reasons = await widget.api.wasteReasons();
      if (mounted) setState(() => _wasteReasons = reasons);
    } on ApiException {
      // nothing answered about the waste log: the row says so
    }
    try {
      final board = await widget.api.board();
      if (mounted) setState(() => _board = board);
    } on ApiException {
      // nothing answered about the 86 board: the card says so
    }
    await _readContests();
    await _readOnline();
    try {
      final clock = await widget.api.clockSetting();
      if (mounted) setState(() => _clock = clock);
    } on ApiException {
      // nothing answered about the time clock: the card says so
    }
    if (_may(settingsPower)) {
      try {
        final powers = await widget.api.powersTable();
        if (mounted) setState(() => _powers = powers);
      } on ApiException {
        // nothing answered about who may do what: the row says so
      }
      try {
        final keys = await widget.api.hubKeys(widget.token);
        if (mounted) {
          setState(() {
            _hubKeys = keys;
            _hubKeysOlder = keys == null;
          });
        }
      } on ApiException {
        // nothing answered about the hub's keys: the row says so
      }
      try {
        final staff = await widget.api.staffList(widget.token);
        if (mounted) {
          setState(() {
            _staffList = staff;
            _staffOlder = staff == null;
          });
        }
      } on ApiException {
        // nothing answered about the staff: the row says so
      }
      try {
        final screens = await widget.api.enrolledScreens(widget.token);
        if (mounted) {
          setState(() {
            _screens = screens;
            _screensOlder = screens == null;
          });
        }
      } on ApiException {
        // nothing answered about the screens: the row says so
      }
    }
    await _loadFaces();
    await _loadPrinters();
  }
}
