part of '../location_settings_screen.dart';

/// What the Location screen holds that more than one of its parts reads: what it sets itself (the courses,
/// the desk phones and each switch, as the hub has it and as it stands on the screen while it waits to be
/// saved), whether a Save is on its way, why the first read failed, the screens the hub has heard from,
/// and whether the PIN that opened the screen may do a thing ([_may]). What one card keeps is in that
/// card's file, though the first read fills it (`loading.dart`) and the screen draws it (`view.dart`).
abstract class _LocationSettingsCore extends State<LocationSettingsScreen> {
  Coursing? _coursing;
  Unread? _loadError;
  bool _open = false; // the page stands there: what it was opened with has been asked for (`loading.dart`)
  bool _enabled = true;
  List<_Row> _rows = [];
  String? _defaultKey;
  bool? _pinAuto; // whether a PIN is sent on its last digit, as the hub has it; null as for the seats below
  bool? _pinAutoDraft; // as the switch stands on the screen while it waits to be saved
  TextPreviews? _previews; // whether the hub looks at links in texts and draws maps; null from an older hub
  TextPreviews? _previewsDraft; // as the two switches stand on the screen while they wait to be saved
  bool? _seats; // whether a table has seats, as the hub has it; null until it answers, and from an older hub
  bool? _seatsDraft; // as the switch stands on the screen while it waits to be saved
  bool? _shipdayMoves; // whether Shipday moves the checks, as the hub has it; null from a hub older than that
  bool? _shipdayMovesDraft; // as the switch stands on the screen while it waits to be saved
  bool? _shipdayTells; // whether a check marked Ready tells Shipday; null from a hub older than that
  bool? _shipdayTellsDraft;
  List<_PhoneRow> _phones = [];
  DeskPhoneLinks _phonesKept = const DeskPhoneLinks(); // the desk phones as the hub has them
  bool _saving = false; // Save was tapped and the hub has not answered for every part yet
  List<String> _devices = []; // the screens the hub has heard from
  bool _faceEnabled = false;
  bool? _faceDraft; // the switch as it stands on the screen while it waits to be saved
  HandsFree? _handsFree; // the hands-free switching as the hub has it; null until it answers (an older hub)
  HandsFree? _handsFreeDraft; // as it stands on the screen while it waits to be saved
  TicketWords? _ticketWords; // what the tickets of one send say about each other; null from an older hub
  TicketWords? _ticketWordsDraft; // as the switches stand on the screen while they wait to be saved
  ClockSetting? _clock; // the time clock as the hub has it; null from an older hub, which has none
  ClockSetting? _clockDraft; // as it stands on the screen while it waits to be saved

  final _opsAnchor = GlobalKey();
  final _teamAnchor = GlobalKey();
  final _diningAnchor = GlobalKey();
  final _takeoutAnchor = GlobalKey();
  final _kitchenAnchor = GlobalKey();
  final _printersAnchor = GlobalKey();
  final _loyaltyAnchor = GlobalKey();
  final _biometricsAnchor = GlobalKey();
  final _keysAnchor = GlobalKey();
  String? _selectedCategory;

  /// Whether the PIN that opened this screen may do [power]: its rows show, the others do not.
  bool _may(String power) => widget.holds?.contains(power) ?? true;
}
