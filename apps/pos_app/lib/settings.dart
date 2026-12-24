import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'device_keys.dart';
import 'hub_tls.dart';
import 'local_network.dart';
import 'phone.dart';

/// What this device remembers: its name, where the backend is and, when it is a phone, its PBX extension.
/// Nothing else lives on a terminal. Its two secrets, the screen's key and the phone's, are kept apart from
/// the rest on an iPhone or iPad: in the keychain ([DeviceKeys]), not in the file a backup carries.
class Settings extends ChangeNotifier {
  Settings({
    required this.device,
    required List<String> endpoints,
    this.printRelay = false,
    this.billPrinter = '',
    int lockMinutes = 0,
    this.signOutAfterSend = false,
    this.keepScreenOn = false,
    this.adjustToRoom = false,
    String opensOn = floorMap,
    this.pickupBoard = false,
    List<String> kitchenStations = const [],
    this.kitchenPass = false,
    this.kitchenSound = true,
    this.kitchenLarge = false,
    String guestDisplayOf = '',
    String themePalette = defaultPalette,
    this.screenKey,
    this.screenId = '',
    this.screenName = '',
    this.screenBy = '',
    this.screenMs,
    this.hubAuthority,
    this._phone = const PhoneSettings(),
    this._prefs,
    this._keys,
    Set<String> stillFiled = const {},
  }) : _endpoints = endpoints.where(isAddress).toList(),
       _stillFiled = {...stillFiled},
       guestDisplayOf = cleanScreen(guestDisplayOf),
       lockMinutes = cleanLockMinutes(lockMinutes),
       opensOn = cleanOpensOn(opensOn),
       themePalette = cleanPalette(themePalette),
       _kitchenStations = cleanStations(kitchenStations, pass: kitchenPass);

  /// What the device kept. [keys] is the device's safe for the two secrets, its own unless one is given.
  static Future<Settings> load({DeviceKeys? keys}) async {
    final prefs = await SharedPreferences.getInstance();
    final safe = keys ?? DeviceKeys.forPlatform();
    final stillFiled = <String>{};
    final screenKey = await _secret(prefs, safe, 'screen_key', beside: 'screen_id', stillFiled: stillFiled);
    final phoneSecret = await _secret(prefs, safe, 'phone_secret', beside: 'phone_extension', stillFiled: stillFiled);
    final device = prefs.getString('device') ?? '';
    final endpoints = prefs.getStringList('endpoints') ?? const [];
    final relay = prefs.getBool('print_relay') ?? false;
    final phone = PhoneSettings(
      enabled: prefs.getBool('phone_enabled') ?? false,
      server: prefs.getString('phone_server') ?? '',
      port: prefs.getInt('phone_port') ?? 8089,
      extension: prefs.getString('phone_extension') ?? '',
      secret: phoneSecret ?? '',
    );
    return Settings(
      device: device,
      endpoints: endpoints,
      printRelay: relay,
      billPrinter: prefs.getString('bill_printer') ?? '',
      lockMinutes: prefs.getInt('lock_minutes') ?? 0,
      signOutAfterSend: prefs.getBool('sign_out_after_send') ?? false,
      keepScreenOn: prefs.getBool('keep_screen_on') ?? false,
      adjustToRoom: prefs.getBool('adjust_to_room') ?? false,
      opensOn: prefs.getString('opens_on') ?? floorMap,
      pickupBoard: prefs.getBool('pickup_board') ?? false,
      kitchenStations: prefs.getStringList('kitchen_stations') ?? const [],
      kitchenPass: prefs.getBool('kitchen_pass') ?? false,
      kitchenSound: prefs.getBool('kitchen_sound') ?? true,
      kitchenLarge: prefs.getBool('kitchen_large') ?? false,
      guestDisplayOf: prefs.getString('guest_display_of') ?? '',
      themePalette: prefs.getString('theme_palette') ?? defaultPalette,
      screenKey: screenKey,
      screenId: prefs.getString('screen_id') ?? '',
      screenName: prefs.getString('screen_name') ?? '',
      screenBy: prefs.getString('screen_by') ?? '',
      screenMs: prefs.getInt('screen_ms'),
      hubAuthority: _authorityFrom(prefs),
      phone: phone,
      prefs: prefs,
      keys: safe,
      stillFiled: stillFiled,
    );
  }

  /// A secret as the app starts, on a device that has a safe for it ([DeviceKeys]; without one it is whatever
  /// the settings file holds). What the file holds is the newer: an older build's, or one the keychain did
  /// not take. It is moved, and taken out of the file only once the keychain gave it back; until then it is
  /// counted in [stillFiled]. What the keychain holds counts only with its enrollment [beside] it in the
  /// file: iOS keeps the keychain items of an app that was deleted, and the app put on again starts as a new
  /// one. Nothing is taken out of the keychain here, and a keychain that does not answer changes nothing.
  static Future<String?> _secret(
    SharedPreferences prefs,
    DeviceKeys? keys,
    String name, {
    required String beside,
    required Set<String> stillFiled,
  }) async {
    final filed = prefs.getString(name);
    if (keys == null) return filed;
    if (filed == null) return prefs.containsKey(beside) ? keys.read(name) : null;
    if (filed.isEmpty) return filed; // a phone with no secret: nothing to move, and still the newer
    if (await keys.keep(name, filed)) {
      await prefs.remove(name);
    } else {
      stillFiled.add(name);
    }
    return filed;
  }

  /// Keeps a secret where this device keeps its secrets, or takes it out (null): in the keychain where there
  /// is one ([DeviceKeys]), and then not in the settings file; in the file where there is none, or where the
  /// keychain did not take it, so the screen goes on working and the next start tries the keychain again.
  Future<void> _keepSecret(String name, String? value) async {
    final keys = _keys;
    final secret = value != null && value.isNotEmpty;
    final inKeychain = keys != null && (secret ? await keys.keep(name, value) : await keys.forget(name));
    // said before the write is waited for, so that of two writes that cross the later one is the one believed
    if (keys != null && secret && !inKeychain) {
      _stillFiled.add(name);
    } else {
      _stillFiled.remove(name);
    }
    if (inKeychain || value == null) {
      await _prefs?.remove(name);
    } else {
      await _prefs?.setString(name, value);
    }
  }

  final SharedPreferences? _prefs;
  final DeviceKeys? _keys;

  /// The secrets that are in the settings file on a device with a keychain for them: the ones it did not take.
  final Set<String> _stillFiled;

  /// Node id for clock stamps and op ids: letters and digits only, no dashes (the stamp uses them).
  String device;
  List<String> _endpoints;

  /// Print relay: this terminal writes queued print jobs to the printers when the hub cannot.
  bool printRelay;

  /// The printer this screen's bills come out of, by its id on the hub: the one beside it (the bar's own, the
  /// host stand's). Empty for wherever the location's bills print.
  String billPrinter;

  /// The minutes this screen may go untouched before it locks itself and asks who is there (a PIN, a face,
  /// a tag); 0 for never, which is how a device starts. What was open stays as it was, under the lock.
  int lockMinutes;

  /// The minutes offered, from the shortest; a screen can also never lock (0).
  static const lockChoices = [1, 2, 3, 5, 10, 15, 30];

  /// A number of minutes as the device keeps it: none below zero, none past a working day.
  static int cleanLockMinutes(int minutes) => minutes.clamp(0, 720);

  /// Back to sign-in after sending: on a screen several people share, leaving a check that dishes were
  /// just sent from signs the person out, so the next one signs in. Off is how a device starts: leaving a
  /// check goes back to the tables, still signed in.
  bool signOutAfterSend;

  /// Keep the screen on (docs/screen-light.md): while the app is in front, the device's own timer never dims
  /// this screen or turns it off. Off is how a device starts: the device's own timer is left as it is set.
  /// Nothing about how bright the screen is changes, so [adjustToRoom] goes on working.
  bool keepScreenOn;

  /// Brightness follows the room (docs/screen-light.md): the app turns on the device's own automatic
  /// brightness and keeps it on, where the device lets an app do so (Android, once allowed). Off is how a
  /// device starts: the app leaves the brightness to the device. On an iPhone, an iPad and a Mac the system
  /// lets no app switch it, and the setting only says where to.
  bool adjustToRoom;

  /// What this screen shows first when somebody signs in: [floorMap], how a device starts (a host stand, a
  /// server station), or [listOfChecks], where the to-go orders are by stage (the counter).
  String opensOn;

  static const floorMap = 'floor';
  static const listOfChecks = 'checks';

  /// The screens a device can open on, with the words its Settings say for each.
  static const opensOnChoices = {floorMap: 'Floor map', listOfChecks: 'List of checks'};

  /// A choice as the device keeps it: one of [opensOnChoices], the floor map for anything else.
  static String cleanOpensOn(String? value) => opensOnChoices.containsKey(value) ? value! : floorMap;

  /// Whether this screen opens on the floor map (not on the list of checks).
  bool get opensOnFloor => opensOn == floorMap;

  /// The pickup board (docs/pickup-board.md): while nobody is signed in, this screen lists the to-go orders
  /// being made and the ones ready, by number and first name, for the customers at the shelf. The sign-in
  /// pad is one tap away. Off is how a device starts.
  bool pickupBoard;

  /// A kitchen screen (docs/kitchen-screens.md): while nobody is signed in, this screen lists what these
  /// stations have to make, by their codes, and a cook marks each dish made. Empty is how a device starts:
  /// it is no kitchen screen. A screen is one thing only, never this and a pickup board or a guest display.
  List<String> get kitchenStations => List.unmodifiable(_kitchenStations);
  List<String> _kitchenStations;

  /// The pass (docs/kitchen-screens.md): this kitchen screen is the one of whoever calls the orders. It lists
  /// every dish of each ticket with what each station has made, and a tap says a dish went out.
  /// [kitchenStations] is then the stations it watches; with none it watches them all.
  bool kitchenPass;

  /// A kitchen screen sounds a chime when a ticket comes in (docs/kitchen-screens.md), unless this device
  /// was told to keep quiet. It means nothing on a device that is no kitchen screen.
  bool kitchenSound;

  /// A kitchen screen that is read from across the kitchen draws its tickets a third larger, where this
  /// device was told to (docs/kitchen-screens.md, "Larger text"). Off to start: a screen shows as many
  /// tickets as fit. It means nothing on a device that is no kitchen screen.
  bool kitchenLarge;

  /// The most stations one screen stands for, and the most a pass can be told to watch, as the hub has them.
  static const kitchenStationsMax = 8;
  static const kitchenPassMax = 32;

  /// Station codes as the device keeps them: each once, none empty, no more than the hub answers for.
  static List<String> cleanStations(Iterable<String> codes, {bool pass = false}) => [
    ...{
      for (final code in codes)
        if (code.trim().isNotEmpty) code.trim(),
    },
  ].take(pass ? kitchenPassMax : kitchenStationsMax).toList();

  /// Whether this screen is a kitchen screen: a station's, or the pass.
  bool get kitchen => _kitchenStations.isNotEmpty || kitchenPass;

  /// A guest display (docs/guest-display.md): while nobody is signed in, this screen faces the customer and
  /// shows the order being rung up on the screen named here, by its device name, with its total. Empty is
  /// how a device starts: it is no guest display. A screen is one thing only: this, a pickup board or a
  /// kitchen screen.
  String guestDisplayOf;

  /// Whether this screen is a guest display.
  bool get guestDisplay => guestDisplayOf.isNotEmpty;

  /// The name of a screen as the device keeps it: as device names are, letters and digits only.
  static String cleanScreen(String? name) => (name ?? '').replaceAll(RegExp(r'[^A-Za-z0-9]'), '');

  /// Whether this screen stands as something while nobody is signed in: a kitchen screen, the pickup board
  /// or a guest display.
  bool get stands => kitchen || pickupBoard || guestDisplay;

  PhoneSettings _phone;

  /// The phone: FreePBX address, extension and secret, with this device's name as the name the PBX shows.
  PhoneSettings get phone => _phone.copyWith(displayName: device);

  /// Backend addresses in failover order: hub, standby hub, cloud.
  List<String> get endpoints => List.unmodifiable(_endpoints);

  bool get isConfigured => device.isNotEmpty && _endpoints.isNotEmpty;

  /// This screen's own key (docs/screens.md): what a manager enrolled it with, sent with every call
  /// (`x-pos-screen`). Null while the screen is not enrolled. Kept with the device's other settings, as the
  /// phone's secret is; it is good for this hub and nothing else, and a manager takes it back from the hub.
  /// It runs two weeks, and the hub makes it again as the screen is used ([renewScreenKey]).
  String? screenKey;

  /// When this screen's key runs out, as the key itself says (its body names `expires`, in seconds). Null
  /// without a key, and with one whose body is not of that shape (a hub older than keys that run out).
  DateTime? get screenExpires {
    final key = screenKey;
    if (key == null) return null;
    try {
      final said = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(key.split('.').first))));
      final expires = said is Map ? said['expires'] : null;
      return expires is num ? DateTime.fromMillisecondsSinceEpoch((expires * 1000).round()) : null;
    } on FormatException {
      return null;
    }
  }

  /// The id the key names, the name the screen was enrolled under, who enrolled it and when (ms). Said on
  /// the Settings screen; nothing is decided by them.
  String screenId;
  String screenName;
  String screenBy;
  int? screenMs;

  bool get enrolled => screenKey != null;

  /// Where this screen's key is kept, on a device with a keychain for it: true in the keychain, for this
  /// device alone; false in the settings file, which a backup of the device carries, because the keychain
  /// did not take it. Null with no key, and on a device with no such keychain (docs/security.md).
  bool? get keyInKeychain => _keys == null || screenKey == null ? null : !_stillFiled.contains('screen_key');

  /// A manager enrolled this screen: the key, and what the hub said of it.
  Future<void> saveScreenKey({
    required String key,
    required String screenId,
    required String name,
    String by = '',
    int? atMs,
  }) async {
    screenKey = key;
    this.screenId = screenId;
    screenName = name;
    screenBy = by;
    screenMs = atMs;
    await _keepSecret('screen_key', key);
    await _prefs?.setString('screen_id', screenId);
    await _prefs?.setString('screen_name', name);
    await _prefs?.setString('screen_by', by);
    if (atMs == null) {
      await _prefs?.remove('screen_ms');
    } else {
      await _prefs?.setInt('screen_ms', atMs);
    }
    notifyListeners();
  }

  /// The location's authority (docs/tls.md): what this screen trusts the hub's certificate by. Null until a
  /// hub that serves https told it ([saveHubAuthority]); from then on every call to an address of the
  /// restaurant's own network goes over https, trusting this and nothing else.
  HubAuthority? hubAuthority;

  static HubAuthority? _authorityFrom(SharedPreferences prefs) {
    final ca = prefs.getString('hub_ca');
    final port = prefs.getInt('hub_ca_port');
    if (ca == null || port == null) return null;
    return HubAuthority(ca: ca, port: port, fingerprint: prefs.getString('hub_ca_fingerprint') ?? '');
  }

  /// A hub told this screen the location's authority: kept, and in force from the next call on.
  Future<void> saveHubAuthority(HubAuthority authority) async {
    final held = hubAuthority;
    if (held != null && held.ca == authority.ca && held.port == authority.port) return;
    hubAuthority = authority;
    await _prefs?.setString('hub_ca', authority.ca);
    await _prefs?.setInt('hub_ca_port', authority.port);
    await _prefs?.setString('hub_ca_fingerprint', authority.fingerprint);
    notifyListeners();
  }

  /// The authority is forgotten: this screen reaches the hub in plain http again, and takes the authority
  /// afresh from the next hub that tells it one (the location's secret changed, or the one kept was wrong).
  Future<void> forgetHubAuthority() async {
    if (hubAuthority == null) return;
    hubAuthority = null;
    for (final name in const ['hub_ca', 'hub_ca_port', 'hub_ca_fingerprint']) {
      await _prefs?.remove(name);
    }
    notifyListeners();
  }

  /// The hub made this screen's key again (docs/screens.md, `x-pos-screen-renewed`): the same screen, under
  /// the same name, with two more weeks. Nothing else of the enrollment changes.
  Future<void> renewScreenKey(String key) async {
    if (key == screenKey) return;
    screenKey = key;
    await _keepSecret('screen_key', key);
    notifyListeners();
  }

  /// The key is gone: a manager took it back, or this screen is being set up afresh.
  Future<void> forgetScreenKey() async {
    if (screenKey == null && screenId.isEmpty) return;
    screenKey = null;
    screenId = '';
    screenName = '';
    screenBy = '';
    screenMs = null;
    await _keepSecret('screen_key', null);
    for (final name in const ['screen_id', 'screen_name', 'screen_by', 'screen_ms']) {
      await _prefs?.remove(name);
    }
    notifyListeners();
  }

  Future<void> save({required String device, required List<String> endpoints, bool? printRelay}) async {
    this.device = normalizeDevice(device);
    _endpoints = endpoints.map((e) => e.trim()).where(isAddress).map(_normalizeUrl).toList();
    this.printRelay = printRelay ?? this.printRelay;
    await _prefs?.setString('device', this.device);
    await _prefs?.setStringList('endpoints', _endpoints);
    await _prefs?.setBool('print_relay', this.printRelay);
    notifyListeners();
  }

  Future<void> saveBillPrinter(String? id) async {
    billPrinter = id ?? '';
    if (billPrinter.isEmpty) {
      await _prefs?.remove('bill_printer');
    } else {
      await _prefs?.setString('bill_printer', billPrinter);
    }
    notifyListeners();
  }

  Future<void> saveLockMinutes(int minutes) async {
    lockMinutes = cleanLockMinutes(minutes);
    if (lockMinutes == 0) {
      await _prefs?.remove('lock_minutes');
    } else {
      await _prefs?.setInt('lock_minutes', lockMinutes);
    }
    notifyListeners();
  }

  Future<void> saveKeepScreenOn(bool on) async {
    keepScreenOn = on;
    if (on) {
      await _prefs?.setBool('keep_screen_on', true);
    } else {
      await _prefs?.remove('keep_screen_on');
    }
    notifyListeners();
  }

  Future<void> saveAdjustToRoom(bool on) async {
    adjustToRoom = on;
    if (on) {
      await _prefs?.setBool('adjust_to_room', true);
    } else {
      await _prefs?.remove('adjust_to_room');
    }
    notifyListeners();
  }

  Future<void> saveSignOutAfterSend(bool on) async {
    signOutAfterSend = on;
    if (on) {
      await _prefs?.setBool('sign_out_after_send', true);
    } else {
      await _prefs?.remove('sign_out_after_send');
    }
    notifyListeners();
  }

  /// Material 3 Expressive color seed for this terminal (`indigo`, `terracotta`, `emerald`, `ocean`, `rose`).
  String themePalette;

  static const defaultPalette = 'indigo';
  static const paletteChoices = {
    'indigo': 'Indigo',
    'terracotta': 'Terracotta',
    'emerald': 'Emerald',
    'ocean': 'Ocean',
    'rose': 'Berry',
  };

  static String cleanPalette(String? value) => paletteChoices.containsKey(value) ? value! : defaultPalette;

  Future<void> saveThemePalette(String value) async {
    themePalette = cleanPalette(value);
    if (themePalette == defaultPalette) {
      await _prefs?.remove('theme_palette');
    } else {
      await _prefs?.setString('theme_palette', themePalette);
    }
    notifyListeners();
  }

  Future<void> saveOpensOn(String value) async {
    opensOn = cleanOpensOn(value);
    if (opensOn == floorMap) {
      await _prefs?.remove('opens_on');
    } else {
      await _prefs?.setString('opens_on', opensOn);
    }
    notifyListeners();
  }

  Future<void> savePickupBoard(bool on) async {
    pickupBoard = on;
    if (on) {
      await _prefs?.setBool('pickup_board', true);
      // (one thing only: a board for the customers shows no kitchen tickets, and no guest's order)
      _kitchenStations = [];
      kitchenPass = false;
      guestDisplayOf = '';
      await _prefs?.remove('kitchen_stations');
      await _prefs?.remove('kitchen_pass');
      await _prefs?.remove('guest_display_of');
    } else {
      await _prefs?.remove('pickup_board');
    }
    notifyListeners();
  }

  /// Makes this screen the kitchen screen of these stations; of none, it is a kitchen screen no longer.
  /// With [pass] it is the pass, watching these stations, or every station when none is named.
  /// [sound] is whether it chimes when a ticket comes in, [large] whether its tickets are drawn larger;
  /// each is left as it was when not said.
  Future<void> saveKitchenStations(Iterable<String> codes, {bool pass = false, bool? sound, bool? large}) async {
    _kitchenStations = cleanStations(codes, pass: pass);
    kitchenPass = pass;
    if (large != null) {
      kitchenLarge = large;
      // (kept only when it is on: a device that was never asked shows as many tickets as fit)
      if (large) {
        await _prefs?.setBool('kitchen_large', true);
      } else {
        await _prefs?.remove('kitchen_large');
      }
    }
    if (sound != null) {
      kitchenSound = sound;
      // (kept only when it is off: a device that was never asked sounds)
      if (sound) {
        await _prefs?.remove('kitchen_sound');
      } else {
        await _prefs?.setBool('kitchen_sound', false);
      }
    }
    if (_kitchenStations.isEmpty) {
      await _prefs?.remove('kitchen_stations');
    } else {
      await _prefs?.setStringList('kitchen_stations', _kitchenStations);
    }
    if (pass) {
      await _prefs?.setBool('kitchen_pass', true);
    } else {
      await _prefs?.remove('kitchen_pass');
    }
    if (kitchen) {
      pickupBoard = false;
      guestDisplayOf = '';
      await _prefs?.remove('pickup_board');
      await _prefs?.remove('guest_display_of');
    }
    notifyListeners();
  }

  /// Makes this screen the guest display of the screen named [screen]; of none, it is a guest display no
  /// longer. A screen cannot face its own guest: its own name is no screen to link to.
  Future<void> saveGuestDisplayOf(String screen) async {
    final cleaned = cleanScreen(screen);
    guestDisplayOf = cleaned.toLowerCase() == device.toLowerCase() ? '' : cleaned;
    if (guestDisplayOf.isEmpty) {
      await _prefs?.remove('guest_display_of');
    } else {
      await _prefs?.setString('guest_display_of', guestDisplayOf);
      // (one thing only: a screen facing the guest is no pickup board and no kitchen screen)
      pickupBoard = false;
      _kitchenStations = [];
      kitchenPass = false;
      await _prefs?.remove('pickup_board');
      await _prefs?.remove('kitchen_stations');
      await _prefs?.remove('kitchen_pass');
    }
    notifyListeners();
  }

  Future<void> savePhone(PhoneSettings phone) async {
    _phone = phone;
    await _prefs?.setBool('phone_enabled', phone.enabled);
    await _prefs?.setString('phone_server', phone.server);
    await _prefs?.setInt('phone_port', phone.port);
    await _prefs?.setString('phone_extension', phone.extension);
    await _keepSecret('phone_secret', phone.secret);
    notifyListeners();
  }

  static String normalizeDevice(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    return cleaned.isEmpty ? 'dev${Random().nextInt(9000) + 1000}' : cleaned;
  }

  static String _normalizeUrl(String raw) {
    var url = withScheme(raw);
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }
}
