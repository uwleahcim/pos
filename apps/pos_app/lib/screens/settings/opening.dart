part of '../settings_screen.dart';

/// How the page opens (docs/nothing-shifts.md, "How a screen opens"): the hub and the device are asked for all it
/// says at once, and it is drawn when the last of them has answered, so that nothing on it moves under a finger.
/// [_patience] after it was opened it stands there whatever is still on its way; and at once where no hub answers,
/// since this is the page where the hub's address is put right.
mixin _SettingsOpening
    on
        _SettingsCore,
        _SettingsRole,
        _SettingsSecurity,
        _SettingsFaces,
        _SettingsCalls,
        _SettingsPrinting,
        _SettingsLight {
  static const _patience = Duration(seconds: 1);

  late bool _open = !(widget.api?.connection.value.isOnline ?? false);
  Timer? _holding;

  Future<void> _askAll() async {
    if (_open) {
      _billWaits = widget.api != null;
    } else {
      _holding = Timer(_patience, _stand);
    }
    await Future.wait([
      _askFaces(),
      _askStations(),
      _askScreens(),
      _askStanding(),
      _askBillSettings(),
      _checkReadiness(),
      _askRoom(),
    ]);
    _stand();
  }

  /// The page is there, and stays.
  void _stand() {
    _holding?.cancel();
    if (!mounted || _open) return;
    setState(() {
      _open = true;
      _billWaits = !_billSaid;
    });
  }
}
