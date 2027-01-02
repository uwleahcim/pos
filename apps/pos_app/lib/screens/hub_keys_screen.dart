import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../address_list.dart' show counted;
import '../api.dart';
import '../hub_keys.dart';
import '../why_not.dart';
import '../words.dart' show sentence;
import 'close_box.dart';
import 'compact.dart';
import 'one_line.dart';
import 'one_tap.dart';
import 'pick_row.dart';
import 'second_touch.dart' show Turns;
import 'unbroken_text.dart';

part 'hub_keys/state.dart';
part 'hub_keys/saying.dart';
part 'hub_keys/tunnel.dart';
part 'hub_keys/changing.dart';
part 'hub_keys/accounts.dart';
part 'hub_keys/texts_way.dart';
part 'hub_keys/trying.dart';
part 'hub_keys/card.dart';
part 'hub_keys/view.dart';
part 'hub_keys/key_dialog.dart';
part 'hub_keys/account_dialog.dart';
part 'hub_keys/way_in_dialog.dart';
part 'hub_keys/texts_way_help.dart';
part 'hub_keys/number_dialog.dart';
part 'hub_keys/address_dialog.dart';

/// A key for GloriaFood's pushes, made on this screen: forty letters and digits nobody could guess. It is
/// shown while the dialog is open, for copying into GloriaFood's admin, and goes to the hub with Save.
String makePushKey() {
  const letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  final dice = Random.secure();
  return [for (var n = 0; n < 40; n++) letters[dice.nextInt(letters.length)]].join();
}

/// Keys and connections (docs/hub-keys.md): the hub's keys for the services outside the restaurant, each
/// with how it stands, and for a manager the buttons to type one, replace it, try it and remove it. What
/// used to be typed in the hub's terminal, and the Twilio account the texts to customers go out with
/// (docs/texts.md). The hub keeps a typed key sealed and uses it at once; this page
/// never has a key to show, only its last characters.
class HubKeysScreen extends StatefulWidget {
  const HubKeysScreen({
    super.key,
    required this.api,
    required this.token,
    required this.keys,
    this.onChanged,
    this.clock = DateTime.now,
    this.lookEvery = const Duration(seconds: 2),
    this.makeKey = makePushKey,
  });

  final PosApi api;
  final String token;

  /// The keys as the hub has them.
  final HubKeys keys;

  /// Told how the keys stand after each change, for the row that opened this page.
  final ValueChanged<HubKeys>? onChanged;
  final DateTime Function() clock;

  /// How often the page looks again while the tunnel is on its way to Cloudflare.
  final Duration lookEvery;

  /// Makes a key for GloriaFood's pushes when the manager asks for one.
  final String Function() makeKey;

  @override
  State<HubKeysScreen> createState() => _HubKeysScreenState();
}

/// The start and the end of the page of the hub's keys: it watches a tunnel that is on its way when it opens,
/// and stops looking when it closes. The rest of it is in `hub_keys/`, a file for each thing the page does
/// (saying what came of a change or a try, watching the tunnel, typing and removing a key, GloriaFood's
/// accounts, Twilio's way in, trying a key, a key's card), each a mixin on [_HubKeysCore]
/// (`hub_keys/state.dart`), which holds what more than one of them reads; `hub_keys/view.dart` is `build`.
/// Each dialog the page opens is a file there too. A new method goes into the file of its part, never here
/// (test/screens_shape_test.dart).
class _HubKeysScreenState extends _HubKeysCore
    with
        _HubKeysSaying,
        _HubKeysTunnel,
        _HubKeysChanging,
        _HubKeysAccounts,
        _HubKeysTextsWay,
        _HubKeysTrying,
        _HubKeysCard,
        _HubKeysView {
  @override
  void initState() {
    super.initState();
    _watchTunnel();
  }

  @override
  void dispose() {
    _look?.cancel();
    super.dispose();
  }
}
