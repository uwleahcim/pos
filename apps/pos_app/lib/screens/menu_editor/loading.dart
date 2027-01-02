part of '../menu_editor.dart';

/// Signing in and reading the menu: the manager's PIN where no token was handed over (and again when the
/// hub wants one), the whole menu as the editor changes it, the food cost aimed for, the prices that wait
/// for a day, the location's courses, and the stations.
mixin _MenuEditorLoading on _MenuEditorCore {
  Unread? _error;

  Future<void> _start() async {
    if (_token == null && !await _signIn()) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    await _load();
  }

  Future<bool> _signIn() async {
    final token = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ManagerPinDialog(api: widget.api, device: widget.settings.device, power: 'menu'),
    );
    if (token == null) return false;
    _token = token;
    return true;
  }

  Future<void> _load() async {
    // (what is read with the menu and not missed where it is not there is asked for once more when its answer was
    // lost: [PosTransport.orOnceMore])
    // Asked for after the PIN box (at the start, or when the hub wanted a sign-in again): the screen behind
    // that box may be gone by the time the PIN is right.
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null; // the words of the last try go, and the reading mark shows (docs/one-look.md)
    });
    try {
      final catalog = await widget.api.adminMenu(_token!);
      // Read before the menu is shown, and shown with it: a costs page that learned of the aim a moment
      // after it was drawn would make room for its marks under the hand (docs/nothing-shifts.md).
      final aim = await _readAim();
      // And so are the prices that wait for a day: the page of every price says each beside its box, in a
      // line that is there when the page is drawn or not at all.
      final ahead = await _readAhead();
      // And the location's courses: a category's page and a dish's have a box for its course, which is in
      // its line of boxes when the page is drawn or not at all.
      final coursing = await _readCoursing();
      if (!mounted) return;
      setState(() {
        _catalog = catalog;
        _aim = aim;
        _ahead = ahead;
        _coursing = coursing;
        _error = null;
        final picked = _selected;
        if (picked != null && !picked.isPage && catalog.get(picked.kind, picked.key) == null) {
          _selected = null;
        }
      });
    } on ApiException catch (err) {
      if (err.status == 401 && mounted && await _signIn()) return _load();
      if (mounted) setState(() => _error = unread(err, 'The menu', hour: 'the menu editor'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    try {
      final stations = await widget.api.orOnceMore(widget.api.printStations);
      if (mounted) setState(() => _stations = stations);
    } on ApiException {
      // an older hub: the dish says its station, not whether a printer serves it
    }
  }

  /// The food cost the location aims for with the categories' own, or null: none is set anywhere, the hub is
  /// from before there was one, or it did not answer. The editor then holds no cost against anything, which
  /// is how it was before.
  Future<FoodCostAim?> _readAim() async {
    try {
      final aim = await widget.api.orOnceMore(() => widget.api.foodCostAim(_token!));
      return aim == null || aim.none ? null : aim;
    } on ApiException {
      return null;
    }
  }

  /// The location's courses (docs/own-course.md), or null: it serves in no courses, the hub is from before
  /// there were any, or it did not answer. A category and a dish then offer no course to name, which is how
  /// it was before.
  Future<Coursing?> _readCoursing() async {
    try {
      final coursing = await widget.api.coursing();
      return coursing.enabled && coursing.courses.isNotEmpty ? coursing : null;
    } on ApiException {
      return null;
    }
  }

  /// The sets of prices that wait for their day, or null: the hub is from before prices were kept for a day,
  /// or it did not answer. The page of every price then says of no price that one waits, which is how it was
  /// before; "Start on a day" says what is wrong when it is opened.
  Future<PricesAhead?> _readAhead() async {
    try {
      return await widget.api.orOnceMore(() => widget.api.pricesAhead(_token!));
    } on ApiException {
      return null;
    }
  }
}
