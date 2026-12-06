import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../call_screen.dart';
import '../camera.dart';
import '../enrolled_screens.dart';
import '../faces.dart';
import '../frames.dart';
import '../hub_finder.dart';
import '../hub_keys.dart' show keyDay;
import '../kitchen_bell.dart';
import '../local_network.dart';
import '../phone.dart';
import '../print_relay.dart';
import '../printers.dart';
import '../push.dart';
import '../setting_search.dart';
import '../settings.dart';
import 'expressive.dart';
import 'hubs_found.dart';
import 'kitchen_stations.dart';
import 'location_search.dart';
import 'menu_editor.dart' show ManagerPinDialog;
import 'save_bar.dart';
import 'settings_pane.dart';
import 'setup_defaults.dart';
import 'smoothness_card.dart';
import 'spotlight.dart';

/// Device name, backend addresses and the phone. Shown on first start, and from the orders screen afterwards.
/// With an [api] it also says how face sign-in stands, so a terminal that is not looking for faces says why.
/// Nothing is kept as it is changed: a bar with Save comes up at the bottom of the screen with the first
/// change ([SaveBarScaffold]), and on first start it is there from the beginning.
///
/// With a [finder] the screen looks for hubs on the network while it is open and offers what it finds over
/// the box of the addresses ([HubsFoundRow]); a terminal that is being set up starts with the device's own
/// name ([ownName]) and the hubs that are found in its two boxes ([SetupDefaults], docs/finding-hubs.md).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.settings,
    this.firstRun = false,
    this.api,
    this.relay,
    this.phone,
    this.push,
    this.screen,
    this.camera,
    this.frames,
    this.bell,
    this.spot,
    this.onOpenDisplay,
    this.onOpenLocation,
    this.finder,
    this.ownName = '',
    this.namesAt,
  });

  final Settings settings;
  final bool firstRun;
  final PosApi? api;
  final PrintRelay? relay;
  final PhoneClient? phone;
  final EventCamera? camera;

  /// How smoothly this device draws; the app's own count when not given.
  final FrameWatch? frames;

  /// A kitchen screen's chime, for the button that plays it; no button without one.
  final KitchenBell? bell;

  /// The hub's push registry for this screen (iOS): a line on whether a locked screen is woken.
  final PushRegistrar? push;

  /// The device's own part in calls: what it still needs allowed (Android), and the way to ask.
  final CallScreen? screen;

  /// Optional setting spot to scroll to and highlight on entry (from cross-settings search).
  final Spot? spot;

  /// Opens the signed-in person's Display preferences dialog when picked from cross-settings search.
  final Future<void> Function(Spot? spot)? onOpenDisplay;

  /// Opens Location settings when picked from cross-settings search.
  final Future<void> Function(SettingEntry entry)? onOpenLocation;

  /// Looks for hubs on the network while the screen is open; no line of found hubs without one.
  final HubFinder? finder;

  /// The device's own name as a terminal keeps one (device_name.dart), for a terminal that has none yet.
  final String ownName;

  /// Asks a found hub which screens it hears from; the hub itself when not given.
  final Future<List<String>?> Function(String base)? namesAt;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _networkAnchor = GlobalKey();
  final _printingAnchor = GlobalKey();
  final _roleAnchor = GlobalKey();
  final _securityAnchor = GlobalKey();
  final _phoneAnchor = GlobalKey();
  final _perfAnchor = GlobalKey();
  final _spotlight = GlobalKey<SpotlightState>();
  String? _selectedCategory;

  final TextEditingController _find = TextEditingController();
  final FocusNode _findFocus = FocusNode();
  bool _searching = false;

  late final TextEditingController _device = TextEditingController(text: widget.settings.device);
  late final TextEditingController _endpoints = TextEditingController(text: widget.settings.endpoints.join('\n'));
  final _deviceFocus = FocusNode();
  final _endpointsFocus = FocusNode();
  // What the two boxes start with on a terminal that is being set up, and the search for hubs behind it.
  late final SetupDefaults _defaults = SetupDefaults(
    name: _device,
    addresses: _endpoints,
    nameFocus: _deviceFocus,
    addressesFocus: _endpointsFocus,
    ownName: widget.ownName,
    fillsAddresses: widget.settings.endpoints.isEmpty,
    namesAt: widget.namesAt,
  );
  HubSearch? _hubs;
  late bool _relay = widget.settings.printRelay;
  late String _billPrinter = widget.settings.billPrinter;
  BillSettings? _billSettings;
  late int _lockMinutes = widget.settings.lockMinutes;
  late bool _signOutAfterSend = widget.settings.signOutAfterSend;
  late String _opensOn = widget.settings.opensOn;
  late bool _pickupBoard = widget.settings.pickupBoard;
  late final List<String> _kitchen = [...widget.settings.kitchenStations];
  late bool _pass = widget.settings.kitchenPass;
  late bool _sound = widget.settings.kitchenSound;
  late bool _large = widget.settings.kitchenLarge;
  StationList? _stations; // the location's stations, to pick a kitchen screen's from; null until the hub says
  bool _noStations = false; // the hub did not say
  late String _guestOf = widget.settings.guestDisplayOf; // the screen this one faces the guest of; '' for none
  List<String>? _screens; // the screens the hub hears from, to pick that one from; null until the hub says
  bool _noScreens = false; // the hub did not say
  late final TextEditingController _pbx = TextEditingController(text: widget.settings.phone.server);
  late final TextEditingController _extension = TextEditingController(text: widget.settings.phone.extension);
  late final TextEditingController _secret = TextEditingController(text: widget.settings.phone.secret);
  late bool _phoneOn = widget.settings.phone.enabled;
  String? _printMessage;
  FaceStatus? _faceStatus;
  String? _faceError;
  ScreenStanding? _standing; // what the hub makes of this screen's key; null until it answers
  bool _enrolling = false;
  Map<String, bool> _readiness = const {};
  bool _saving = false;
  bool _waits = false; // what the Save bar was last built for: something differs from what the device keeps
  late String _unused = _unusedNow; // the addresses in the box that the app will send nothing to, as it says them

  /// The fields that are typed: the Save bar follows them as they are.
  List<TextEditingController> get _typedFields => [_device, _endpoints, _pbx, _extension, _secret];

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_searchKey);
    _defaults; // (the device's own name goes into its box before anything listens to the box)
    for (final field in _typedFields) {
      field.addListener(_typed);
    }
    _hubs = widget.finder?.look();
    _hubs?.addListener(_hubsHeard);
    _hubsHeard();
    widget.camera?.addListener(_changed);
    unawaited(_askFaces());
    unawaited(_askStations());
    unawaited(_askScreens());
    unawaited(_askStanding());
    unawaited(_askBillSettings());
    unawaited(_checkReadiness());
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// The search found a hub, or lost one.
  void _hubsHeard() {
    final found = _hubs?.value;
    if (found != null) _defaults.found(found);
  }

  bool _searchKey(KeyEvent event) {
    if (widget.firstRun) return false;
    if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.keyF) return false;
    final kb = HardwareKeyboard.instance;
    if (!(kb.isMetaPressed || kb.isControlPressed) || kb.isAltPressed) return false;
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    _openSearch();
    return true;
  }

  void _openSearch() {
    if (_searching) {
      _findFocus.requestFocus();
      return;
    }
    setState(() => _searching = true);
  }

  void _closeSearch() {
    if (!_searching) return;
    setState(() {
      _searching = false;
      _find.clear();
    });
  }

  /// A letter was typed: the bar comes up, or goes once the field reads as it is kept. (Not a rebuild a
  /// letter.)
  void _typed() {
    if (!mounted) return;
    final unused = _unusedNow;
    if (_differs != _waits || unused != _unused) setState(() => _unused = unused);
  }

  /// The addresses typed that are plain http to somewhere off the local network (local_network.dart).
  String get _unusedNow => notLocal(_endpoints.text.split('\n')).join(', ');

  /// Something on the screen is not what the device keeps.
  bool get _differs {
    final kept = widget.settings;
    return _device.text.trim() != kept.device ||
        _endpoints.text.trim() != kept.endpoints.join('\n') ||
        _relay != kept.printRelay ||
        _billPrinter != kept.billPrinter ||
        _lockMinutes != kept.lockMinutes ||
        _signOutAfterSend != kept.signOutAfterSend ||
        _opensOn != kept.opensOn ||
        _pickupBoard != kept.pickupBoard ||
        _guestOf != kept.guestDisplayOf ||
        !setEquals(_kitchen.toSet(), kept.kitchenStations.toSet()) ||
        _pass != kept.kitchenPass ||
        _sound != kept.kitchenSound ||
        _large != kept.kitchenLarge ||
        _phoneOn != kept.phone.enabled ||
        _pbx.text.trim() != kept.phone.server ||
        _extension.text.trim() != kept.phone.extension ||
        _secret.text != kept.phone.secret;
  }

  Future<void> _checkReadiness() async {
    final screen = widget.screen;
    if (screen == null) return;
    final found = await screen.readiness();
    if (mounted) setState(() => _readiness = found);
  }

  Future<void> _prepare() async {
    await widget.screen?.prepare();
    await _checkReadiness();
  }

  /// What Android still needs allowed for calls with the screen off, in words; null when all is allowed.
  String? get _missing {
    final missing = [
      if (_readiness['notifications'] == false) 'notifications',
      if (_readiness['fullScreen'] == false) 'full-screen alerts',
      if (_readiness['battery'] == false) 'running without battery limits',
    ];
    return missing.isEmpty ? null : missing.join(', ');
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_searchKey);
    widget.camera?.removeListener(_changed);
    _hubs?.removeListener(_hubsHeard);
    _hubs?.stop();
    _defaults.dispose();
    _find.dispose();
    _findFocus.dispose();
    _device.dispose();
    _endpoints.dispose();
    _deviceFocus.dispose();
    _endpointsFocus.dispose();
    _pbx.dispose();
    _extension.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    await widget.settings.save(
      device: _defaults.nameToKeep,
      endpoints: _endpoints.text.split('\n'),
      printRelay: _relay,
    );
    await widget.settings.saveBillPrinter(_billPrinter);
    await widget.settings.saveLockMinutes(_lockMinutes);
    await widget.settings.saveSignOutAfterSend(_signOutAfterSend);
    await widget.settings.saveOpensOn(_opensOn);
    await widget.settings.savePickupBoard(_pickupBoard);
    await widget.settings.saveKitchenStations(_kitchen, pass: _pass, sound: _sound, large: _large);
    await widget.settings.saveGuestDisplayOf(_guestOf);
    await widget.settings.savePhone(
      PhoneSettings.clean(
        enabled: _phoneOn,
        server: _pbx.text,
        extension: _extension.text,
        secret: _secret.text,
        port: widget.settings.phone.port,
      ),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (widget.firstRun) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved')));
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _askBillSettings() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final bill = await api.billSettings();
      if (mounted && bill != null) setState(() => _billSettings = bill);
    } catch (_) {
      // older hub or unmocked endpoint: keep local setting as-is
    }
  }

  Future<void> _askStations() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final stations = await api.printStations();
      if (mounted) setState(() => _stations = stations);
    } on ApiException {
      if (mounted) setState(() => _noStations = true);
    }
  }

  Future<void> _askScreens() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final screens = await api.devicesSeen();
      if (mounted) setState(() => _screens = screens);
    } on ApiException {
      if (mounted) setState(() => _noScreens = true);
    }
  }

  Future<void> _askStanding() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final standing = await api.screenStanding();
      if (mounted) setState(() => _standing = standing);
    } on ApiException {
      // the card says the hub has not answered
    }
  }

  /// Forgets the location's authority (docs/tls.md): for a hub set up afresh, whose certificate this screen no
  /// longer trusts. The screen reaches the hub in plain http again, and takes its authority again at once.
  Future<void> _forgetAuthority() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Forget the hub's authority?"),
        content: const Text(
          'This screen then reaches the hub in plain http, and takes the authority the hub tells it next. Do this '
          "when the hub was set up afresh, and compare what Settings shows afterwards with sudo hubctl tls.",
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep')),
          FilledButton(
            key: const ValueKey('forget-authority-sure'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Forget'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await widget.settings.forgetHubAuthority();
    widget.api?.notTrusted.value = null;
    if (mounted) setState(() {});
    unawaited(_askStanding());
  }

  /// A manager's PIN, typed here, enrolls this screen (docs/screens.md): the hub hands it a key of its own,
  /// kept on the device and sent with every call from now on. The device name is what the screen is enrolled
  /// under, so it has to be saved first.
  Future<void> _enroll() async {
    final api = widget.api;
    if (api == null || _enrolling) return;
    final device = widget.settings.device;
    final token = await showDialog<String>(
      context: context,
      builder: (_) => ManagerPinDialog(
        api: api,
        device: device,
        action: widget.settings.enrolled ? 'Enroll again' : 'Enroll this screen',
        what: 'enroll a screen',
        power: null,
      ),
    );
    if (token == null || !mounted) return;
    setState(() => _enrolling = true);
    try {
      final made = await api.enrollScreen(token, device: device);
      await widget.settings.saveScreenKey(
        key: made['token'] as String,
        screenId: made['screen_id'] as String? ?? '',
        name: made['name'] as String? ?? device,
        by: made['enrolled_by'] as String? ?? '',
        atMs: (made['enrolled_ms'] as num?)?.toInt(),
      );
      api.enrollment.value = null;
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Enrolled: the hub knows this screen by its own key now')));
      unawaited(_askStanding());
    } on ApiException catch (err) {
      if (!mounted) return;
      final words = err.detail?['message'] as String?;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(switch (err.status) {
            403 => 'Only a manager or an owner enrolls a screen.',
            404 || 405 => 'This hub is older than screen keys. Update it first (sudo hubctl update).',
            503 => 'This hub is the standby: it enrolls nothing. Point the screen at the other one first.',
            _ => words ?? err.message,
          }),
        ),
      );
    } finally {
      if (mounted) setState(() => _enrolling = false);
    }
  }

  /// The line under "Encrypted" (docs/tls.md): whether this screen reaches the hub over https, under which
  /// authority, and what is wrong when it cannot.
  String _tlsLine(String? notTrusted) {
    final authority = widget.settings.hubAuthority;
    final standing = _standing;
    if (authority != null && notTrusted != null) {
      return 'The certificate at $notTrusted is not the hub\'s as this screen knows the location, so nothing is '
          'sent there. If the hub was set up afresh (a new secret), forget the authority here: the screen takes '
          'the hub\'s again.';
    }
    if (authority != null) {
      final rule = standing?.encryptedOnly ?? false ? ' The hub takes calls over https only.' : '';
      return 'This screen reaches the hub over https (port ${authority.port}), trusting the location\'s authority '
          'alone: ${authority.shortFingerprint}. sudo hubctl tls on the hub shows the same.$rule';
    }
    if (standing != null && !standing.older && !standing.servesTls) {
      return 'Plain http: this hub serves no https (a hub with no secret of its own). sudo hubctl tls says why.';
    }
    return 'Plain http, for now: the screen takes the hub\'s authority the next time it asks the hub.';
  }

  /// The line under "This screen": enrolled, by whom and when, and the hub's rule; or why not.
  String _screenLine() {
    final settings = widget.settings;
    final standing = _standing;
    if (settings.device.isEmpty) return 'Give this screen a name and save it first; it is enrolled under that name.';
    if (standing?.older ?? false) return 'This hub is older than screen keys: update it (sudo hubctl update).';
    if (!settings.enrolled) {
      final rule = standing == null ? '' : ' ${standing.ruleLine}.';
      return 'Not enrolled: the hub knows this screen by its name alone.$rule';
    }
    final by = settings.screenBy.isEmpty ? '' : ' by ${settings.screenBy}';
    final at = settings.screenMs;
    final when = at == null ? '' : ' ${keyDay(DateTime.fromMillisecondsSinceEpoch(at), DateTime.now())}';
    final key = standing?.key;
    final trouble = switch (key) {
      'unknown' => ' The hub does not know this key: enroll again.',
      'revoked' => ' A manager took this key back: enroll again.',
      'expired' => ' This key ran out, and this hub has no list to make it again from: enroll again.',
      _ => '',
    };
    final expires = settings.screenExpires;
    final good = key != 'ok' || expires == null
        ? ''
        : ' Key good until ${keyDay(expires, DateTime.now())}, '
              '${standing!.listed ? 'made again as the screen is used' : 'and this hub has no list to make it again from'}.';
    final rule = standing == null || key != 'ok' ? '' : ' ${standing.ruleLine}.';
    return 'Enrolled as ${settings.screenName}$by$when.$trouble$good$rule';
  }

  /// The screens a guest display can be linked to: the ones the hub hears from, without this one, and the
  /// one this device is already linked to (it may be switched off right now).
  List<String> get _linkable {
    final own = widget.settings.device.toLowerCase();
    final found = [
      for (final screen in _screens ?? const <String>[])
        if (screen.toLowerCase() != own) screen,
    ];
    final kept = widget.settings.guestDisplayOf;
    return [...found, if (kept.isNotEmpty && !found.any((screen) => screen.toLowerCase() == kept.toLowerCase())) kept];
  }

  /// The stations a kitchen screen can stand at: the location's, and any this device was already set to.
  List<({String code, String name})> get _offered => [
    for (final station in _stations?.stations ?? const <StationInfo>[]) (code: station.code, name: station.name),
    for (final code in _kitchen)
      if (_stations?.byCode(code) == null) (code: code, name: code),
  ];

  /// "Wok", "Wok and Fryer", "Wok, Fryer and Sushi bar": the stations picked, by name.
  String get _kitchenNames {
    final names = [
      for (final station in _offered)
        if (_kitchen.contains(station.code)) station.name,
    ];
    if (names.length < 2) return names.join();
    return '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
  }

  Future<void> _askFaces() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final status = await api.faceStatus();
      if (mounted) setState(() => _faceStatus = status);
    } on ApiException catch (err) {
      if (mounted) setState(() => _faceError = 'The hub has not answered about face sign-in: ${err.message}');
    }
  }

  /// How face sign-in stands here: what the hub says, then this terminal's own camera.
  String _faceLine() {
    final hub = _faceError ?? _faceStatus?.line ?? 'Asking the hub…';
    final camera = widget.camera;
    if (camera == null) return hub;
    final here = camera is NoCamera
        ? 'This terminal has no camera: PIN only.'
        : camera.ready
        ? 'This terminal\'s camera is up.'
        : 'This terminal\'s camera: ${camera.error ?? 'starting'}.';
    return '$hub. $here';
  }

  Future<void> _testPrint() async {
    final api = widget.api!;
    try {
      final printers = await api.printers();
      if (!mounted) return; // Settings was left while the hub was asked: nothing more is printed or said
      if (printers.isEmpty) {
        setState(() => _printMessage = 'No printers set yet: a manager adds them under Location settings › Printers');
        return;
      }
      for (final p in printers) {
        await api.testPrint(p['name'] as String);
        if (!mounted) return;
      }
      setState(() => _printMessage = 'Demo ticket queued for ${printers.map((p) => p['name']).join(', ')}');
    } catch (err) {
      if (!mounted) return;
      setState(() => _printMessage = 'Test print failed: $err');
    }
  }

  /// Active standby mode when nobody is signed in on this terminal.
  String get _standbyMode {
    if (_pickupBoard) return 'pickup';
    if (_guestOf.isNotEmpty) return 'guest';
    if (_kitchen.isNotEmpty || _pass) return 'kitchen';
    return 'pos';
  }

  void _selectStandbyMode(String mode) {
    setState(() {
      switch (mode) {
        case 'pos':
          _pickupBoard = false;
          _guestOf = '';
          _kitchen.clear();
          _pass = false;
        case 'pickup':
          _pickupBoard = true;
          _guestOf = '';
          _kitchen.clear();
          _pass = false;
        case 'guest':
          _pickupBoard = false;
          _kitchen.clear();
          _pass = false;
          if (_guestOf.isEmpty && _linkable.isNotEmpty) _guestOf = _linkable.first;
        case 'kitchen':
          _pickupBoard = false;
          _guestOf = '';
          if (_kitchen.isEmpty && !_pass) {
            if (_offered.isNotEmpty) {
              _kitchen.add(_offered.first.code);
            } else {
              _pass = true;
            }
          }
      }
    });
  }

  List<SettingEntry> get _searchable => [
    for (final entry in terminalSettings)
      if ((entry.row != 'terminal:face-status' || widget.api != null) &&
          (entry.row != 'terminal:this-screen' || widget.api != null) &&
          (entry.row != 'terminal:smoothness' || !widget.firstRun) &&
          (entry.row != 'terminal:bill-printer' || (_billSettings?.printers.isNotEmpty ?? false)))
        entry,
    if (widget.onOpenDisplay != null) ...displaySettings,
    if (widget.onOpenLocation != null)
      for (final entry in locationSettings)
        if (entry.isRow && entry.row != 'time-clock-none') entry,
  ];

  Map<String, RowSeen> get _searchRows => {
    for (final entry in terminalSettings) entry.row: (icon: Icons.devices_outlined, opens: false),
    for (final entry in displaySettings) entry.row: (icon: Icons.text_fields, opens: true),
    if (widget.onOpenLocation != null)
      for (final entry in locationSettings)
        if (entry.isRow) entry.row: (icon: Icons.storefront_outlined, opens: true),
  };

  Future<void> _pickSearchResult(SettingEntry entry) async {
    if (entry.row.startsWith('display:')) {
      final spot = switch (entry.row) {
        'display:high-contrast' => const Spot.key('high-contrast'),
        'display:my-tables' => const Spot.key('my-tables'),
        _ => Spot.key(entry.row),
      };
      await widget.onOpenDisplay?.call(spot);
      return;
    }
    if (!entry.row.startsWith('terminal:')) {
      await widget.onOpenLocation?.call(entry);
      return;
    }
    final hadCategory = _selectedCategory != null;
    if (hadCategory) setState(() => _selectedCategory = null);
    _closeSearch();
    if (hadCategory) await WidgetsBinding.instance.endOfFrame;
    await _spotlight.currentState?.show(Spot.key(entry.row), focus: true);
  }

  Widget _billPrinterSection(ThemeData theme, ColorScheme scheme) {
    final bill = _billSettings;
    if (bill == null || bill.printers.isEmpty) return const SizedBox.shrink();
    final own = bill.nameOf(_billPrinter) == null ? '' : _billPrinter;
    final usual = bill.nameOf(bill.printsAt);
    return Padding(
      key: const ValueKey('terminal:bill-printer'),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.receipt_long_outlined, size: 20, color: scheme.primary),
              const SizedBox(width: 12),
              Expanded(child: Text('Bills printed from this terminal', style: theme.textTheme.titleSmall)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            own.isEmpty
                ? "Follows the location's bill printer${usual == null ? '' : ' ($usual)'}."
                : "This terminal sends its guest bills to ${bill.nameOf(own) ?? own}.",
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                key: const ValueKey('settings-bill-at:'),
                label: Text(usual == null ? "Location's printer" : "Location's: $usual"),
                selected: own.isEmpty,
                onSelected: (_) => setState(() => _billPrinter = ''),
              ),
              for (final p in bill.printers)
                ChoiceChip(
                  key: ValueKey('settings-bill-at:${p.id}'),
                  label: Text(p.name),
                  selected: own == p.id,
                  onSelected: (_) => setState(() => _billPrinter = p.id),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    _waits = _differs;
    final categories = <SettingsCategory>[
      SettingsCategory(
        id: 'network',
        label: 'Terminal & network',
        icon: Icons.devices_outlined,
        anchor: _networkAnchor,
      ),
      SettingsCategory(id: 'printing', label: 'Printing & bills', icon: Icons.print_outlined, anchor: _printingAnchor),
      SettingsCategory(id: 'role', label: 'Screen role', icon: Icons.tv_outlined, anchor: _roleAnchor),
      SettingsCategory(
        id: 'security',
        label: 'Security & sign-in',
        icon: Icons.lock_clock_outlined,
        anchor: _securityAnchor,
      ),
      SettingsCategory(id: 'phone', label: 'Phone & calls', icon: Icons.phone_in_talk_outlined, anchor: _phoneAnchor),
      if (!widget.firstRun)
        SettingsCategory(id: 'perf', label: 'Performance', icon: Icons.speed_outlined, anchor: _perfAnchor),
    ];

    final finding = _searching && _find.text.trim().isNotEmpty;
    final found = finding ? findSettings(_find.text, _searchable) : const <SettingEntry>[];
    final hasBillPrinters = _billSettings?.printers.isNotEmpty ?? false;

    final listContent = SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsCategorySection(
            id: 'network',
            selectedId: _selectedCategory,
            children: [
              SettingsSectionHeader(
                key: _networkAnchor,
                title: 'Terminal & network',
                icon: Icons.devices_outlined,
                first: true,
              ),
              ExpressiveCardGroup(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // (the line under the box is one line whatever it says: its usual words, or why the
                        // name got a number)
                        ValueListenableBuilder(
                          valueListenable: _defaults.note,
                          builder: (context, note, _) => TextField(
                            key: const ValueKey('terminal:device'),
                            controller: _device,
                            focusNode: _deviceFocus,
                            decoration: InputDecoration(
                              labelText: 'Device name',
                              helperText: note ?? 'Letters and digits, unique per terminal, e.g. bar1 or ipad3',
                              prefixIcon: const Icon(Icons.devices_outlined),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        if (_hubs case final hubs?) ...[
                          HubsFoundRow(key: const ValueKey('terminal:hubs-found'), search: hubs, addresses: _endpoints),
                          const SizedBox(height: 14),
                        ],
                        TextField(
                          key: const ValueKey('terminal:endpoints'),
                          controller: _endpoints,
                          focusNode: _endpointsFocus,
                          minLines: 3,
                          // (a box that hubs are written into by themselves is three lines tall whatever is
                          // in it, and moves inside itself: a hub found a moment later pushes nothing down)
                          maxLines: _hubs != null && _defaults.fillsAddresses ? 3 : 6,
                          decoration: InputDecoration(
                            labelText: 'Backend addresses, one per line, in failover order',
                            helperText:
                                'Hub first, then the standby hub, then the cloud. e.g. http://172.19.1.179:8000',
                            errorText: _unused.isEmpty
                                ? null
                                : "Not used: $_unused. Plain http is for the restaurant's own network; "
                                      'an address outside it starts with https://',
                            errorMaxLines: 4,
                            alignLabelWithHint: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          SettingsCategorySection(
            id: 'printing',
            selectedId: _selectedCategory,
            children: [
              SettingsSectionHeader(
                key: _printingAnchor,
                title: 'Printing & bills',
                icon: Icons.print_outlined,
                first: _selectedCategory != null,
              ),
              ExpressiveCardGroup(
                key: const ValueKey('terminal:print-relay'),
                children: [
                  Column(
                    children: [
                      SwitchListTile(
                        value: _relay,
                        onChanged: (v) => setState(() => _relay = v),
                        secondary: const Icon(Icons.print_outlined),
                        title: const Text('Print relay'),
                        subtitle: Text(
                          widget.relay == null
                              ? 'This terminal prints queued tickets when the hub cannot reach the printers'
                              : 'Printed ${widget.relay!.printed}, failed ${widget.relay!.failed}'
                                    '${widget.relay!.lastError == null ? '' : ' · ${widget.relay!.lastError}'}',
                        ),
                      ),
                      if (widget.api != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(18, 2, 18, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _testPrint,
                                icon: const Icon(Icons.print_outlined),
                                label: const Text('Test print on every printer'),
                              ),
                              if (_printMessage != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Text(
                                    _printMessage!,
                                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  if (hasBillPrinters) _billPrinterSection(theme, scheme),
                ],
              ),
            ],
          ),
          SettingsCategorySection(
            id: 'role',
            selectedId: _selectedCategory,
            children: [
              SettingsSectionHeader(
                key: _roleAnchor,
                title: 'Screen role & opening',
                icon: Icons.tv_outlined,
                first: _selectedCategory != null,
              ),
              ExpressiveCardGroup(
                children: [
                  // What this screen shows first when somebody signs in, as buttons; kept with Save.
                  Padding(
                    key: const ValueKey('terminal:opens-on'),
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.start_rounded, color: scheme.primary),
                            const SizedBox(width: 12),
                            Expanded(child: Text('This screen opens on', style: theme.textTheme.titleMedium)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _opensOn == Settings.listOfChecks
                              ? 'Whoever signs in here starts on the list of checks, where the to-go orders are by '
                                    'stage. The floor map is one tap away.'
                              : 'Whoever signs in here starts on the floor map. The list of checks, with the to-go '
                                    'orders, is one tap away.',
                          key: const ValueKey('opens-on-line'),
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final MapEntry(key: value, value: label) in Settings.opensOnChoices.entries)
                              ChoiceChip(
                                key: ValueKey('opens-on:$value'),
                                label: Text(label),
                                selected: _opensOn == value,
                                onSelected: (_) => setState(() => _opensOn = value),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  // Unified M3 Expressive standby mode selector: makes mutually exclusive signed-out roles obvious.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('While nobody is signed in', style: theme.textTheme.titleSmall),
                        const SizedBox(height: 4),
                        Text(
                          'A terminal plays one standby role at a time: sign-in pad, pickup shelf board, guest display, '
                          'or kitchen station.',
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 12),
                        ExpressiveButtonGroup<String>(
                          key: const ValueKey('standby-role-selector'),
                          expand: true,
                          compactPadding: true,
                          segments: const [
                            ExpressiveSegment(value: 'pos', icon: Icons.dialpad, label: 'POS pad'),
                            ExpressiveSegment(value: 'pickup', icon: Icons.view_module_outlined, label: 'Pickup'),
                            ExpressiveSegment(value: 'guest', icon: Icons.tv_outlined, label: 'Guest'),
                            ExpressiveSegment(value: 'kitchen', icon: Icons.soup_kitchen_outlined, label: 'Kitchen'),
                          ],
                          selected: _standbyMode,
                          onSelected: _selectStandbyMode,
                        ),
                      ],
                    ),
                  ),
                  // The pickup board: what this screen shows while nobody is signed in; kept with Save.
                  KeyedSubtree(
                    key: const ValueKey('terminal:pickup-board'),
                    child: SwitchListTile(
                      key: const ValueKey('pickup-board-switch'),
                      contentPadding: const EdgeInsets.fromLTRB(20, 8, 12, 10),
                      secondary: Icon(Icons.view_module_outlined, color: scheme.primary),
                      title: Text('Pickup board', style: theme.textTheme.titleMedium),
                      subtitle: Text(
                        _pickupBoard
                            ? 'While nobody is signed in, this screen lists the to-go orders being made and the ones '
                                  'ready, by number and first name. Staff, in its corner, brings up the sign-in pad.'
                            : 'For a screen facing the pickup shelf: while nobody is signed in it lists the to-go '
                                  'orders being made and the ones ready, by number and first name.',
                        key: const ValueKey('pickup-board-line'),
                      ),
                      value: _pickupBoard,
                      // (one thing only: a board for the customers shows no kitchen tickets, and no guest's order)
                      onChanged: (on) => setState(() {
                        _pickupBoard = on;
                        if (on) {
                          _kitchen.clear();
                          _pass = false;
                          _guestOf = '';
                        }
                      }),
                    ),
                  ),
                  // A guest display: what this screen shows while nobody is signed in, turned to the customer;
                  // the screen it is linked to is picked from the ones the hub hears from; kept with Save.
                  Padding(
                    key: const ValueKey('terminal:guest-display'),
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.tv_outlined, color: scheme.primary),
                            const SizedBox(width: 12),
                            Expanded(child: Text('Guest display', style: theme.textTheme.titleMedium)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _guestOf.isNotEmpty
                              ? 'While nobody is signed in, this screen faces the guest: it shows the order open on '
                                    '$_guestOf as it is rung up, dish by dish, with the total. Staff, in its corner, '
                                    'brings up the sign-in pad.'
                              : _linkable.isNotEmpty
                              ? 'For a screen turned to the guest at a register: while nobody is signed in it shows '
                                    'the order being rung up on the screen it is linked to, dish by dish, with the '
                                    'total. Pick that screen.'
                              : _screens != null
                              ? 'For a screen turned to the guest at a register. No other screen is up right now: '
                                    'start the app on the register\'s screen, then come back here.'
                              : _noScreens || widget.api == null
                              ? 'For a screen turned to the guest at a register. The screens could not be read from '
                                    'the hub: come back here once it answers.'
                              : 'For a screen turned to the guest at a register. Asking the hub for the screens…',
                          key: const ValueKey('guest-display-line'),
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        if (_linkable.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final screen in _linkable)
                                ChoiceChip(
                                  key: ValueKey('guest-display-of:$screen'),
                                  label: Text(screen),
                                  selected: _guestOf.toLowerCase() == screen.toLowerCase(),
                                  // (tapped again, it is a guest display no longer; and it is one thing only:
                                  // no pickup board, no kitchen screen)
                                  onSelected: (on) => setState(() {
                                    _guestOf = on ? screen : '';
                                    if (on) {
                                      _pickupBoard = false;
                                      _kitchen.clear();
                                      _pass = false;
                                    }
                                  }),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  // A kitchen screen: what this screen shows while nobody is signed in, at a station; kept with Save.
                  Padding(
                    key: const ValueKey('terminal:kitchen-screen'),
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.soup_kitchen_outlined, color: scheme.primary),
                            const SizedBox(width: 12),
                            Expanded(child: Text('Kitchen screen', style: theme.textTheme.titleMedium)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _pass
                              ? 'While nobody is signed in, this screen is the pass: it lists every dish of each '
                                    'ticket with what each station has made, and a tap says a dish went out. It '
                                    'watches ${_kitchen.isEmpty ? 'every station' : _kitchenNames}. Staff, in its '
                                    'corner, brings up the sign-in pad.'
                              : _kitchen.isNotEmpty
                              ? 'While nobody is signed in, this screen lists what $_kitchenNames '
                                    '${_kitchen.length == 1 ? 'has' : 'have'} to make, and a tap marks a dish made. '
                                    'Staff, in its corner, brings up the sign-in pad.'
                              : _offered.isNotEmpty
                              ? 'For a screen at a station in the kitchen: while nobody is signed in it lists what '
                                    'the station has to make, and a tap marks a dish made. Pick the station it '
                                    'stands at.'
                              : _stations != null
                              ? 'For a screen at a station in the kitchen. The menu names no station yet.'
                              : _noStations || widget.api == null
                              ? 'For a screen at a station in the kitchen. The stations could not be read from '
                                    'the hub: come back here once it answers.'
                              : 'For a screen at a station in the kitchen. Asking the hub for the stations…',
                          key: const ValueKey('kitchen-screen-line'),
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        if (_offered.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          // (the same buttons a kitchen screen offers under its own name)
                          KitchenStationChips(
                            offered: _offered,
                            picked: _kitchen,
                            most: _pass ? Settings.kitchenPassMax : Settings.kitchenStationsMax,
                            onChanged: (code, on) => setState(() {
                              if (on) {
                                _kitchen.add(code);
                                _pickupBoard = false;
                                _guestOf = '';
                              } else {
                                _kitchen.remove(code);
                              }
                            }),
                          ),
                        ],
                        // The pass: the screen of whoever calls the orders, in place of a station's.
                        SwitchListTile(
                          key: const ValueKey('kitchen-pass-switch'),
                          contentPadding: EdgeInsets.zero,
                          title: const Text('This screen is the pass'),
                          subtitle: Text(
                            _pass
                                ? (_kitchen.isEmpty
                                      ? 'Pick stations to watch those alone.'
                                      : 'It leaves out the stations not picked.')
                                : 'For whoever calls the orders: each ticket whole, with what every station has made.',
                          ),
                          value: _pass,
                          onChanged: (on) => setState(() {
                            _pass = on;
                            if (on) {
                              _pickupBoard = false;
                              _guestOf = '';
                            }
                          }),
                        ),
                        // Larger tickets, for a screen that is read from across the kitchen: off, unless
                        // this device is told so. (Over the sound, whose button to play it comes and goes
                        // under its own switch: this one is never moved by it.)
                        if (_kitchen.isNotEmpty || _pass)
                          SwitchListTile(
                            key: const ValueKey('kitchen-large-switch'),
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Larger text'),
                            subtitle: const Text(
                              'For a screen that is read from across the kitchen. The tickets are a third '
                              'larger, so fewer fit side by side.',
                            ),
                            value: _large,
                            onChanged: (on) => setState(() => _large = on),
                          ),
                        // The chime when a ticket comes in: on, unless this device is told to keep quiet.
                        if (_kitchen.isNotEmpty || _pass)
                          SwitchListTile(
                            key: const ValueKey('kitchen-sound-switch'),
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Sound when a ticket comes in'),
                            subtitle: const Text(
                              'A chime for a new ticket, and for a dish voided or changed after it was sent. '
                              'The device\'s own volume sets how loud.',
                            ),
                            value: _sound,
                            onChanged: (on) => setState(() => _sound = on),
                          ),
                        if ((_kitchen.isNotEmpty || _pass) && _sound && widget.bell != null)
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TextButton.icon(
                              key: const ValueKey('kitchen-sound-try'),
                              icon: const Icon(Icons.volume_up_outlined),
                              label: const Text('Play it'),
                              onPressed: () => unawaited(widget.bell!.play()),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          SettingsCategorySection(
            id: 'security',
            selectedId: _selectedCategory,
            children: [
              SettingsSectionHeader(
                key: _securityAnchor,
                title: 'Security & sign-in',
                icon: Icons.lock_clock_outlined,
                first: _selectedCategory != null,
              ),
              ExpressiveCardGroup(
                children: [
                  // The idle lock: the minutes this screen may go untouched, as buttons; kept with Save.
                  Padding(
                    key: const ValueKey('terminal:idle-lock'),
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.lock_clock_outlined, color: scheme.primary),
                            const SizedBox(width: 12),
                            Expanded(child: Text('Lock this screen when idle', style: theme.textTheme.titleMedium)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _lockMinutes == 0
                              ? 'This screen never locks itself. Pick the minutes it may go untouched before it '
                                    'asks who is there.'
                              : 'After ${_lockMinutes == 1 ? '1 minute' : '$_lockMinutes minutes'} without a touch '
                                    'this screen asks who is there (PIN, face or tag). Nothing is closed: an open '
                                    'order is still there after signing in.',
                          key: const ValueKey('lock-line'),
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final minutes in {0, ...Settings.lockChoices, _lockMinutes}.toList()..sort())
                              ChoiceChip(
                                key: ValueKey('lock:$minutes'),
                                label: Text(minutes == 0 ? 'Never' : '$minutes min'),
                                selected: _lockMinutes == minutes,
                                onSelected: (_) => setState(() => _lockMinutes = minutes),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  // A screen several people share: after a send, leaving the check signs out.
                  KeyedSubtree(
                    key: const ValueKey('terminal:sign-out-after-send'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: SwitchListTile(
                        key: const ValueKey('sign-out-after-send'),
                        value: _signOutAfterSend,
                        onChanged: (v) => setState(() => _signOutAfterSend = v),
                        secondary: const Icon(Icons.logout),
                        title: const Text('Back to sign-in after sending'),
                        subtitle: Text(
                          _signOutAfterSend
                              ? 'Once dishes are sent from a check, leaving that check signs out, so the next person '
                                    'signs in. For a screen several people share.'
                              : 'Leaving a check goes back to the tables, still signed in. Turn on for a screen '
                                    'several people share.',
                        ),
                      ),
                    ),
                  ),
                  // This screen's own key (docs/screens.md): enrolled with a manager PIN, typed here.
                  if (widget.api != null)
                    ListTile(
                      key: const ValueKey('terminal:this-screen'),
                      leading: Icon(
                        widget.settings.enrolled ? Icons.verified_user_outlined : Icons.shield_outlined,
                        color: widget.settings.enrolled ? scheme.primary : null,
                      ),
                      title: Text(widget.settings.enrolled ? 'This screen is enrolled' : 'This screen is not enrolled'),
                      subtitle: Text(_screenLine(), key: const ValueKey('screen-line')),
                      isThreeLine: true,
                      trailing: FilledButton.tonal(
                        key: const ValueKey('enroll'),
                        onPressed: _enrolling || widget.settings.device.isEmpty || (_standing?.older ?? false)
                            ? null
                            : _enroll,
                        child: Text(widget.settings.enrolled ? 'Enroll again' : 'Enroll'),
                      ),
                    ),
                  // How this screen reaches the hub: over https under the location's authority (docs/tls.md).
                  if (widget.api != null)
                    ValueListenableBuilder<String?>(
                      valueListenable: widget.api!.notTrusted,
                      builder: (context, notTrusted, _) {
                        final held = widget.settings.hubAuthority != null;
                        return ListTile(
                          key: const ValueKey('terminal:encrypted'),
                          leading: Icon(
                            held && notTrusted == null ? Icons.lock_outline : Icons.lock_open_outlined,
                            color: held && notTrusted == null
                                ? scheme.primary
                                : notTrusted != null
                                ? scheme.error
                                : null,
                          ),
                          title: Text(held && notTrusted == null ? 'Encrypted' : 'Not encrypted'),
                          subtitle: Text(_tlsLine(notTrusted), key: const ValueKey('tls-line')),
                          isThreeLine: true,
                          trailing: held
                              ? TextButton(
                                  key: const ValueKey('forget-authority'),
                                  onPressed: _forgetAuthority,
                                  child: const Text('Forget'),
                                )
                              : null,
                        );
                      },
                    ),
                  if (widget.api != null)
                    ListTile(
                      key: const ValueKey('terminal:face-status'),
                      leading: const Icon(Icons.face_outlined),
                      title: const Text('Face sign-in'),
                      subtitle: Text(_faceLine(), key: const ValueKey('face-line')),
                    ),
                ],
              ),
            ],
          ),
          SettingsCategorySection(
            id: 'phone',
            selectedId: _selectedCategory,
            children: [
              SettingsSectionHeader(
                key: _phoneAnchor,
                title: 'Phone & calls',
                icon: Icons.phone_in_talk_outlined,
                first: _selectedCategory != null,
              ),
              ExpressiveCardGroup(
                key: const ValueKey('terminal:phone'),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _phoneOn,
                          onChanged: (v) => setState(() => _phoneOn = v),
                          title: const Text('Phone'),
                          subtitle: widget.phone == null
                              ? const Text('Take the restaurant\'s calls in this app: ring, answer, mute, hang up')
                              : ListenableBuilder(
                                  listenable: widget.phone!,
                                  builder: (context, _) => Text(phoneStatusLine(widget.phone!)),
                                ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _pbx,
                          decoration: const InputDecoration(
                            labelText: 'PBX address',
                            helperText:
                                'The FreePBX host, e.g. freepbx.chinasky.org (port 8089 unless written as host:port)',
                            prefixIcon: Icon(Icons.dns_outlined),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _extension,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Extension',
                                  helperText: 'This terminal\'s own, e.g. 301',
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: TextField(
                                controller: _secret,
                                obscureText: true,
                                decoration: const InputDecoration(
                                  labelText: 'Secret',
                                  helperText: 'From the extension',
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (widget.push != null)
                          ListenableBuilder(
                            listenable: widget.push!,
                            builder: (context, _) {
                              final line = widget.push!.line;
                              if (line == null) return const SizedBox.shrink();
                              return Padding(
                                padding: const EdgeInsets.only(top: 14),
                                child: Text(
                                  line,
                                  key: const ValueKey('push-line'),
                                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                ),
                              );
                            },
                          ),
                        if (_missing != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'For calls and desk-phone pick-ups with the screen off, this device must allow: '
                                  '$_missing.',
                                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                ),
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  onPressed: _prepare,
                                  icon: const Icon(Icons.notifications_active_outlined),
                                  label: const Text('Allow'),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (!widget.firstRun)
            SettingsCategorySection(
              id: 'perf',
              selectedId: _selectedCategory,
              children: [
                SettingsSectionHeader(
                  key: _perfAnchor,
                  title: 'Performance',
                  icon: Icons.speed_outlined,
                  first: _selectedCategory != null,
                ),
                KeyedSubtree(
                  key: const ValueKey('terminal:smoothness'),
                  child: SmoothnessCard(frames: widget.frames ?? FrameWatch.shared),
                ),
              ],
            ),
        ],
      ),
    );

    return SaveBarScaffold(
      appBar: AppBar(
        titleSpacing: _searching ? 0 : null,
        title: _searching
            ? SettingSearchBox(
                controller: _find,
                focusNode: _findFocus,
                hint: 'Search settings',
                onChanged: (_) => setState(() {}),
                onSubmitted: () {
                  if (found.isNotEmpty) unawaited(_pickSearchResult(found.first));
                },
                onClose: _closeSearch,
              )
            : Text(widget.firstRun ? 'Set up this terminal' : 'Settings'),
        actions: [
          if (!widget.firstRun)
            if (_searching)
              IconButton(
                key: const ValueKey('settings-search-close'),
                tooltip: 'Close search',
                icon: const Icon(Icons.close),
                onPressed: _closeSearch,
              )
            else
              IconButton(
                key: const ValueKey('settings-search'),
                tooltip: 'Search settings',
                icon: const Icon(Icons.search),
                onPressed: _openSearch,
              ),
          if (!widget.firstRun) const SizedBox(width: 4),
        ],
      ),
      // On first start nothing is kept yet and there is no screen to go back to: Save is there from the
      // beginning, and nothing asks about leaving.
      changed: _waits && !widget.firstRun,
      always: widget.firstRun,
      onSave: _saving ? null : _save,
      onBack: _searching ? _closeSearch : null,
      saveKey: const ValueKey('settings-save'),
      waiting: widget.firstRun ? 'Not saved yet' : 'Changes not saved',
      unsaved: 'Your changes to this terminal\'s settings are not saved.',
      child: SettingsTwoPane(
        categories: categories,
        hideRail: finding,
        selectedCategory: _selectedCategory,
        onSelectCategory: (id) => setState(() => _selectedCategory = id),
        child: Stack(
          // the list is as tall as the page, however few of its rows show: it scrolls wherever on the page
          // the mouse is
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: finding,
              child: ExcludeFocus(
                excluding: finding,
                child: Spotlight(key: _spotlight, spot: widget.spot, child: listContent),
              ),
            ),
            if (finding)
              NotificationListener<ScrollMetricsNotification>(
                onNotification: (_) => true,
                child: NotificationListener<ScrollNotification>(
                  onNotification: (_) => true,
                  child: SettingResults(
                    typed: _find.text,
                    found: found,
                    rows: _searchRows,
                    onPick: (entry) => unawaited(_pickSearchResult(entry)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
