part of '../settings_screen.dart';

/// What this terminal's Settings screen holds that more than one of its parts reads: where each section starts
/// and the row a search lights, every setting as it stands on the screen while it waits to be saved (the
/// device's keeping is `widget.settings`), the hubs found on the network, and the bill printers the hub
/// names. What one part alone keeps is in that part's file.
abstract class _SettingsCore extends State<SettingsScreen> {
  final _networkAnchor = GlobalKey();
  final _printingAnchor = GlobalKey();
  final _roleAnchor = GlobalKey();
  final _securityAnchor = GlobalKey();
  final _screenAnchor = GlobalKey();
  final _phoneAnchor = GlobalKey();
  final _perfAnchor = GlobalKey();
  final _spotlight = GlobalKey<SpotlightState>();
  String? _selectedCategory;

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
  bool _billWaits = false; // the page was drawn before the hub had said

  /// Whether the bills printed from this terminal have their row: where the hub names printers for them, and where it
  /// had not said. One that stood there while the hub was asked stays, so that nothing moves as the answer comes.
  bool get _billRow => (_billSettings?.printers.isNotEmpty ?? false) || _billWaits;

  /// What a row says until the hub has answered for [what]: that it is [asked]; and where no hub is in reach, at once
  /// what comes of that, so that no row grows under a finger when the call has failed.
  String _until(String what, {required String asked}) =>
      widget.api?.connection.value.isOnline ?? true ? asked : notRead(ApiException(hubAway), what);

  late int _lockMinutes = widget.settings.lockMinutes;
  late bool _signOutAfterSend = widget.settings.signOutAfterSend;
  late bool _keepScreenOn = widget.settings.keepScreenOn;
  late bool _adjustToRoom = widget.settings.adjustToRoom;
  late String _opensOn = widget.settings.opensOn;
  late bool _pickupBoard = widget.settings.pickupBoard;
  late final List<String> _kitchen = [...widget.settings.kitchenStations];
  late bool _pass = widget.settings.kitchenPass;
  late bool _sound = widget.settings.kitchenSound;
  late bool _large = widget.settings.kitchenLarge;
  late String _guestOf = widget.settings.guestDisplayOf; // the screen this one faces the guest of; '' for none
  late final TextEditingController _pbx = TextEditingController(text: widget.settings.phone.server);
  late final TextEditingController _extension = TextEditingController(text: widget.settings.phone.extension);
  late final TextEditingController _secret = TextEditingController(text: widget.settings.phone.secret);
  late bool _phoneOn = widget.settings.phone.enabled;
}
