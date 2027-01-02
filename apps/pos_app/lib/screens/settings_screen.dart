import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../call_screen.dart';
import '../camera.dart';
import '../clock.dart';
import '../enrolled_screens.dart';
import '../faces.dart';
import '../frames.dart';
import '../hub_finder.dart';
import '../kitchen_bell.dart';
import '../local_network.dart';
import '../mishaps.dart';
import '../phone.dart';
import '../print_relay.dart';
import '../printers.dart';
import '../push.dart';
import '../screen_light.dart';
import '../setting_search.dart';
import '../settings.dart';
import '../words.dart' show inParts, sentence;
import 'close_box.dart';
import 'expressive.dart';
import 'hubs_found.dart';
import 'kitchen_stations.dart';
import 'kept_behind.dart';
import 'location_search.dart';
import 'mishaps_card.dart';
import 'menu_editor.dart' show ManagerPinDialog;
import 'not_read.dart';
import 'one_line.dart';
import 'row_with_button.dart';
import 'save_bar.dart';
import 'say.dart';
import 'settings_pane.dart';
import 'setup_defaults.dart';
import 'smoothness_card.dart';
import 'spotlight.dart';
import 'unbroken_text.dart';
import 'under_a_box.dart';

part 'settings/state.dart';
part 'settings/listening.dart';
part 'settings/search.dart';
part 'settings/waiting.dart';
part 'settings/role.dart';
part 'settings/security.dart';
part 'settings/faces.dart';
part 'settings/calls.dart';
part 'settings/printing.dart';
part 'settings/light.dart';
part 'settings/opening.dart';
part 'settings/view.dart';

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
    this.mishaps,
    this.bell,
    this.spot,
    this.onOpenDisplay,
    this.onOpenLocation,
    this.finder,
    this.ownName = '',
    this.namesAt,
    this.light,
  });

  final Settings settings;
  final bool firstRun;
  final PosApi? api;
  final PrintRelay? relay;
  final PhoneClient? phone;
  final EventCamera? camera;

  /// How smoothly this device draws; the app's own count when not given.
  final FrameWatch? frames;

  /// What went wrong on this device that nobody wrote for; the app's own list when not given.
  final Mishaps? mishaps;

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

  /// The device's screen: kept on, and its brightness left to follow the room (docs/screen-light.md); the
  /// app's own when not given.
  final ScreenLight? light;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

/// The Settings screen's start and end: what it listens to and asks the hub when it opens, and what it lets go
/// of. The rest of it is in `settings/`, a file for each thing the screen does (the search, what waits for
/// Save, the role of the screen, its key, face sign-in, calls, printing), each a mixin on [_SettingsCore]
/// (`settings/state.dart`), which holds what more than one of them reads; `settings/view.dart` is `build`.
/// A new method goes into the file of its part, never here (test/screens_shape_test.dart).
class _SettingsScreenState extends _SettingsCore
    with
        _SettingsListening,
        _SettingsSearch,
        _SettingsWaiting,
        _SettingsRole,
        _SettingsSecurity,
        _SettingsFaces,
        _SettingsCalls,
        _SettingsPrinting,
        _SettingsLight,
        _SettingsOpening,
        _SettingsView {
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
    _watchRoom();
    unawaited(_askAll());
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_searchKey);
    _holding?.cancel();
    _stopWatchingRoom();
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
}
