part of '../settings_screen.dart';

/// What waits for Save on the Settings screen, and the Save: whether anything on the screen differs from what
/// the device keeps (the Save bar follows it, a typed letter at a time without a rebuild a letter), the
/// addresses the app will send nothing to, and the one Save that keeps it all on the device.
mixin _SettingsWaiting on _SettingsCore {
  bool _saving = false;
  bool _waits = false; // what the Save bar was last built for: something differs from what the device keeps
  late String _unused = _unusedNow; // the addresses in the box that the app will send nothing to, as it says them
  late int _wrongLine = _wrongLineNow; // the first line in the box that is no address at all, as it says it

  /// The fields that are typed: the Save bar follows them as they are.
  List<TextEditingController> get _typedFields => [_device, _endpoints, _pbx, _extension, _secret];

  /// A letter was typed: the bar comes up, or goes once the field reads as it is kept. (Not a rebuild a
  /// letter.)
  void _typed() {
    if (!mounted) return;
    final unused = _unusedNow, wrongLine = _wrongLineNow;
    if (_differs != _waits || unused != _unused || wrongLine != _wrongLine) {
      setState(() {
        _unused = unused;
        _wrongLine = wrongLine;
      });
    }
  }

  /// The addresses typed that are plain http to somewhere off the local network (local_network.dart).
  String get _unusedNow => notLocal(_endpoints.text.split('\n')).join(', ');

  /// The first line typed that is no address at all (local_network.dart, [isAddress]: two on one line, a
  /// note after the port), counted from 1 as the box shows its lines; 0 when every line is one. Nothing is
  /// kept while there is one ([_save]).
  int get _wrongLineNow =>
      _endpoints.text.split('\n').indexWhere((line) => line.trim().isNotEmpty && !isAddress(line)) + 1;

  /// What stands under the box of addresses in place of its hint. A line that is no address first, since
  /// nothing is saved while there is one: in few words, which take the one line the hint has, so nothing
  /// under the box moves as they come while somebody types (docs/nothing-shifts.md, "Under a box"; said in
  /// the box's label instead, the hint's line would go and everything under the box would move up). Then
  /// the addresses the app will send nothing to.
  String? get _addressTrouble {
    if (_wrongLine > 0) return 'Line $_wrongLine is not an address';
    if (_unused.isEmpty) return null;
    return "Not used: $_unused. Plain http is for the restaurant's own network; "
        'an address outside it starts with https://';
  }

  /// Something on the screen is not what the device keeps.
  bool get _differs {
    final kept = widget.settings;
    return _device.text.trim() != kept.device ||
        _endpoints.text.trim() != kept.endpoints.join('\n') ||
        _relay != kept.printRelay ||
        _billPrinter != kept.billPrinter ||
        _lockMinutes != kept.lockMinutes ||
        _signOutAfterSend != kept.signOutAfterSend ||
        _keepScreenOn != kept.keepScreenOn ||
        _adjustToRoom != kept.adjustToRoom ||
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

  Future<void> _save() async {
    if (_saving) return;
    final wrongLine = _wrongLineNow;
    if (wrongLine > 0) {
      // Nothing is kept while a line is no address: kept without it, the device would run on the lines that
      // are left and nobody would know the second hub was never on its list. The box says which line too.
      _endpointsFocus.requestFocus();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Not saved: line $wrongLine of the backend addresses is not an address')),
        );
      return;
    }
    setState(() => _saving = true);
    await widget.settings.save(
      device: _defaults.nameToKeep,
      endpoints: _endpoints.text.split('\n'),
      printRelay: _relay,
    );
    await widget.settings.saveBillPrinter(_billPrinter);
    await widget.settings.saveLockMinutes(_lockMinutes);
    await widget.settings.saveSignOutAfterSend(_signOutAfterSend);
    await widget.settings.saveKeepScreenOn(_keepScreenOn);
    await widget.settings.saveAdjustToRoom(_adjustToRoom);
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
}
