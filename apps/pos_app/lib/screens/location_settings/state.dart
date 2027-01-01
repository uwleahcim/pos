part of '../location_settings_screen.dart';

/// What the Location screen holds that more than one of its parts reads: what it sets itself (the courses,
/// the desk phones and each switch, as the hub has it and as it stands on the screen while it waits to be
/// saved), whether a Save is on its way, why the first read failed, the screens the hub has heard from,
/// and whether the PIN that opened the screen may do a thing ([_may]). What one card keeps is in that
/// card's file, though the first read fills it (`loading.dart`) and the screen draws it (`view.dart`).
abstract class _LocationSettingsCore extends State<LocationSettingsScreen> {
  Coursing? _coursing;
  String? _loadError;
  bool _drawn = false; // the page is up: what it shows is in, or is not waited for any longer (`loading.dart`)
  // What the hub was asked about, by the rows' own words for it, once that is over: whether it answered (if
  // only that it knows no such thing: an older hub), or gave no answer in time.
  final _asked = <String, bool>{};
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

  /// The hub asked [about] one thing this screen shows: [put] takes the answer. A hub that gives none leaves
  /// what the screen has: the row says so ([_noWord], by the same words for it), or is not there.
  Future<void> _ask<T>(String about, Future<T> Function() read, void Function(T answer) put) async {
    var answered = true;
    try {
      final answer = await read();
      if (mounted) setState(() => put(answer));
    } on ApiException catch (err) {
      answered = err.status == 404;
    } finally {
      if (mounted) setState(() => _asked[about] = answered);
    }
  }

  /// What a row says that has no word from the hub [about] what it is for: that the hub is asked, as long as
  /// it is, and once it was, that there is no answer. Most often that is a hub from before the setting;
  /// [older] is false where even the first hubs knew it, or where the row knows an older hub itself.
  String _noWord(String about, {bool older = true}) => switch (_asked[about]) {
    null => 'Asking the hub…',
    false => 'The hub did not answer. Go back and open this screen again.',
    true => 'The hub has not answered about $about${older ? ' (an older hub: update it)' : ''}',
  };
}
