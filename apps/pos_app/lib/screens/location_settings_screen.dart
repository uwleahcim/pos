import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';

import '../address_list.dart';
import '../api.dart';
import '../contests.dart';
import '../bag.dart';
import '../camera.dart';
import '../coursing.dart';
import '../delivery_fee.dart';
import '../desk_phone.dart';
import '../drive_lookups.dart';
import '../faces.dart';
import '../food_cost_aim.dart';
import '../guest_display.dart';
import '../kitchen_notes.dart';
import '../menu.dart';
import '../online_orders.dart';
import '../points.dart';
import '../hub_keys.dart';
import '../powers.dart';
import '../printers.dart';
import '../setting_search.dart';
import '../shipday.dart';
import '../staff_list.dart';
import '../kitchen_screen.dart';
import '../table_timers.dart';
import '../tags.dart';
import '../takeout.dart';
import '../text_files.dart';
import '../timeclock.dart';
import '../voids.dart';
import '../waste.dart';
import 'adjustments_screen.dart';
import 'address_list_dialog.dart';
import 'bag_question_dialog.dart';
import 'bill_dialog.dart';
import 'contests_screen.dart';
import 'day_report_screen.dart';
import 'delivery_fee_dialog.dart';
import 'dishes_screen.dart';
import 'eighty_six_board.dart';
import 'face_enroll_dialog.dart';
import 'floor_editor.dart';
import 'food_cost_aim_dialog.dart';
import 'food_cost_categories_screen.dart';
import 'guest_display_dialog.dart';
import 'guests_screen.dart';
import 'kitchen_minutes_dialog.dart';
import 'kitchen_notes_dialog.dart';
import 'kitchen_times_screen.dart';
import 'live_drive_dialog.dart';
import 'location_search.dart';
import 'logbook_screen.dart';
import 'online_orders_screen.dart';
import 'points_dialog.dart';
import 'hub_keys_screen.dart';
import 'powers_screen.dart';
import 'printers_screen.dart';
import 'quotes_dialog.dart';
import 'sales_screen.dart';
import 'save_bar.dart';
import 'shipday_pickup_dialog.dart';
import 'shift_notes_screen.dart';
import 'spotlight.dart';
import 'staff_screen.dart';
import 'suggestions_screen.dart';
import 'table_timers_dialog.dart';
import 'tag_enroll_dialog.dart';
import 'theme.dart';
import 'ticket_skips_dialog.dart';
import 'time_clock_screen.dart';
import 'today_screen.dart';
import 'void_rules_dialog.dart';
import 'waste_reasons_dialog.dart';
import 'waste_screen.dart';

/// What a manager sets for the whole location, for every terminal: whether dishes are coursed, the courses
/// by name in kitchen order (as many as the kitchen serves) and where a new dish goes, the quote times,
/// the countdown on each table of the floor map, what voiding a sent dish takes (a manager's PIN or not, and
/// the reasons to pick from), the kitchen printers (on their own screen) and what their tickets say about
/// each other ("Ticket 2 of 3", "Also at: Wok 2"), which screen each desk phone is
/// linked to, face sign-in with each staff member's enrollment and tag, the hands-free switching between
/// people, and the time clock: whether the location uses it and how it counts the hours. The hub keeps them;
/// a terminal reads them when it opens an order. The report of voids and comps and the hours of the time
/// clock open from here too. Behind the manager PIN.
///
/// Every setting is saved the same way. What is set on this screen itself (the courses, the time clock,
/// what the tickets say, the desk phones, face sign-in, the hands-free switching) waits as it is changed:
/// a bar with Save comes up at the bottom of the screen ([SaveBarScaffold]), says which of them wait, and one
/// Save keeps them all. A row with an arrow opens a dialog or a screen that saves the same way, with its
/// own Save.
///
/// The magnifier at the top searches all of it (docs/location-settings.md, "Finding a setting"): the rows
/// of this screen and the settings inside the pages and dialogs they open, by name ([locationSettings]).
/// A result is tapped to go to the setting: the screen scrolls to a row of its own, a page or a dialog
/// opens at the setting, and either way the setting is lit for a moment ([Spotlight]).
class LocationSettingsScreen extends StatefulWidget {
  const LocationSettingsScreen({
    super.key,
    required this.api,
    required this.token,
    this.holds,
    this.staffId,
    this.by,
    this.device,
    this.camera,
    this.tags,
  });

  final PosApi api;
  final String token;

  /// What the owner of the PIN that opened this screen may do (docs/roles.md), as the hub answered with the
  /// token: the screen shows the rows for those powers and no others. Null from a hub older than the table,
  /// where only a manager gets a token: everything.
  final Set<String>? holds;

  /// Who is signed in at this terminal: who an entry of the waste log written from here is by.
  final String? staffId;

  /// That person by name: who looked at the online orders that need looking at.
  final String? by;

  /// This terminal's device name: first in the list of screens a desk phone can be linked to.
  final String? device;

  /// This terminal's camera, which a face enrollment looks through; without one, enroll from another screen.
  final EventCamera? camera;

  /// This terminal's tag reader, which a tag enrollment listens to; without one, the tag's id is typed.
  final TagReader? tags;

  @override
  State<LocationSettingsScreen> createState() => _LocationSettingsScreenState();
}

/// One course as the screen edits it: its id once the hub has it, a key for the row either way.
class _Row {
  _Row(this.key, {this.id, required String name}) : controller = TextEditingController(text: name);
  final String key;
  final String? id;
  final TextEditingController controller;
  String get name => controller.text.trim();
}

/// One desk phone as the screen edits it: its extension and the device it is linked to, each picked from a
/// list or, after "Other", typed.
class _PhoneRow {
  _PhoneRow(this.key, {required String extension, required String device})
    : extension = TextEditingController(text: extension),
      device = TextEditingController(text: device);
  final String key;
  final TextEditingController extension;
  final TextEditingController device;
  bool extensionTyped = false;
  bool deviceTyped = false;
  final FocusNode extensionFocus = FocusNode();
  final FocusNode deviceFocus = FocusNode();

  DeskPhoneLink get link => DeskPhoneLink(extension: extension.text.trim(), device: device.text.trim());

  void dispose() {
    extension.dispose();
    device.dispose();
    extensionFocus.dispose();
    deviceFocus.dispose();
  }
}

class _LocationSettingsScreenState extends State<LocationSettingsScreen> {
  Coursing? _coursing;
  Quotes? _quotes;
  String? _loadError;
  bool _enabled = true;
  List<_Row> _rows = [];
  String? _defaultKey;
  int _added = 0;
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
  ShipdaySetting? _shipdayPickup; // the restaurant as Shipday is told it; null from a hub that sends it nothing
  List<_PhoneRow> _phones = [];
  int _phonesAdded = 0;
  DeskPhoneLinks _phonesKept = const DeskPhoneLinks(); // the desk phones as the hub has them
  bool _saving = false; // Save was tapped and the hub has not answered for every part yet
  List<SaveProblem> _problems = const []; // why the last Save did not keep a part
  String _shown = ''; // the parts the Save bar was last built for, to tell a letter that changes them
  Map<String, dynamic>? _pbx; // how the hub stands with the PBX; null until it answers
  List<PbxExtension> _extensions = []; // the PBX's extensions, as the hub lists them
  List<String> _devices = []; // the screens the hub has heard from
  FaceStatus? _faceStatus; // how the hub stands with face sign-in; null until it answers
  bool _faceEnabled = false;
  bool? _faceDraft; // the switch as it stands on the screen while it waits to be saved
  bool _faceKnown = false; // the hub answered about faces at all (an older hub does not)
  List<StaffEntry> _staff = [];
  String? _faceMessage;
  HandsFree? _handsFree; // the hands-free switching as the hub has it; null until it answers (an older hub)
  HandsFree? _handsFreeDraft; // as it stands on the screen while it waits to be saved
  PrinterSettings? _printers; // the kitchen printers as the hub has them; null until it answers (an older hub)
  TableTimers? _timers; // the table timers as the hub has them; null until it answers (an older hub)
  KitchenMinutes? _kitchenMinutes; // when a station's screen turns a ticket amber and red; null likewise
  GuestDisplayRules? _guestDisplay; // what the guest displays show besides the order; null likewise
  VoidRules? _voids; // the void rules as the hub has them; null until it answers (an older hub)
  BagQuestion? _bag; // the to-go question as the hub has it; null until it answers (an older hub)
  DeliveryFees? _fees; // what a delivery costs, as the hub has it; null until it answers (an older hub)
  LiveDrive? _live; // live traffic for deliveries, as the hub has it; null until it answers (an older hub)
  DriveLookups? _lookups; // which map service is asked first for a delivery's drive; null from an older hub
  AddressListSetting? _addressList; // the list of addresses while typing; null until the hub answers
  PointsRules? _points; // the rules of the points (docs/points.md); null until the hub answers (an older hub)
  FoodCostAim? _aim; // the food cost aimed for (docs/food-cost-aim.md); null until the hub answers (an older hub)
  KitchenNotes? _kitchenNotes; // the one-tap notes as the hub has them; null until it answers (an older hub)
  WasteReasons? _wasteReasons; // the waste log's reasons; null until the hub answers (an older hub)
  ContestList? _contests; // the contests the location keeps (docs/contests.md); null from an older hub
  List<BoardRow>? _board; // what is sold out and what has a number left; null until the hub answers
  OnlineStatus? _online; // how the online orders are doing; null until the hub answers (an older hub)
  StationList? _stations; // the stations the menu prints at, with the ones missing a printer
  TicketWords? _ticketWords; // what the tickets of one send say about each other; null from an older hub
  TicketWords? _ticketWordsDraft; // as the switches stand on the screen while they wait to be saved
  BillSettings? _bill; // the guest's bill as the hub has it; null from an older hub, which prints none
  TicketSkips? _ticketSkips; // the stations each screen prints no ticket at; null from an older hub
  ClockSetting? _clock; // the time clock as the hub has it; null from an older hub, which has none
  ClockSetting? _clockDraft; // as it stands on the screen while it waits to be saved
  Powers? _powers; // who may do what as the hub has it; null until it answers (an older hub has no table)
  HubKeys? _hubKeys; // the hub's keys as a manager may see them; null until it answers, and from an older hub
  bool _hubKeysOlder = false; // the hub answered that it knows no keys typed in the app
  StaffList? _staffList; // the staff as a manager may change them; null until the hub answers, and from an older hub
  bool _staffOlder = false; // the hub answered that it keeps no staff a manager can change in the app

  // The search of the settings (the magnifier at the top).
  bool _searching = false; // the search box stands in the place of the title
  final TextEditingController _find = TextEditingController();
  final FocusNode _findFocus = FocusNode();
  final GlobalKey _list = GlobalKey(); // the list of this screen's rows: the search reads what it shows
  final GlobalKey<SpotlightState> _page = GlobalKey(); // scrolls this screen to a row and lights it
  Map<String, RowSeen> _there = const {}; // the rows the screen shows now, by their key
  Spot? _lookFor; // what the search is headed for on the page a row is just opening

  /// Whether the PIN that opened this screen may do [power]: its rows show, the others do not.
  bool _may(String power) => widget.holds?.contains(power) ?? true;

  /// The rows of one card with a line between each two.
  static List<Widget> _divided(List<Widget> rows) => [
    for (final (index, row) in rows.indexed) ...[if (index > 0) const Divider(height: 1), row],
  ];

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_searchKey);
    _load();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_searchKey);
    _find.dispose();
    _findFocus.dispose();
    for (final row in _rows) {
      row.controller.dispose();
    }
    for (final phone in _phones) {
      phone.dispose();
    }
    super.dispose();
  }

  // The search. It reads the screen as it is built: a row counts when it is on the screen for whoever
  // opened it (their powers, what this hub has answered), and a result opens a page the way a tap on its
  // row does, so nothing about the rows is written down a second time for the search.

  /// What stands on the screen now: every row by its key, with its icon and whether a tap opens something.
  /// The list builds all of its rows, so a row that is not found here is not on the screen at all.
  Map<String, RowSeen> _readRows() {
    final there = <String, RowSeen>{};
    void visit(Element element) {
      final widget = element.widget;
      if (widget.key case ValueKey<String>(value: final key)) {
        final leading = switch (widget) {
          ListTile(:final leading) => leading,
          SwitchListTile(:final secondary) => secondary,
          _ => null,
        };
        there[key] = (
          icon: leading is Icon ? leading.icon : null,
          opens: widget is ListTile && widget.enabled && widget.onTap != null,
        );
      }
      element.visitChildren(visit);
    }

    _list.currentContext?.visitChildElements(visit);
    return there;
  }

  /// Takes the rows as they stand after a frame: the hub answers one row at a time, and the results follow.
  void _followRows() {
    if (!mounted || !_searching) return;
    final there = _readRows();
    if (!mapEquals(there, _there)) setState(() => _there = there);
  }

  /// Command-F on a Mac, Control-F elsewhere: the search, wherever on this screen the keyboard is. Not
  /// while a page or a dialog is open over the screen.
  bool _searchKey(KeyEvent event) {
    if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.keyF) return false;
    final keyboard = HardwareKeyboard.instance;
    if (!(keyboard.isMetaPressed || keyboard.isControlPressed) || keyboard.isAltPressed) return false;
    if (!mounted || _loadError != null || _coursing == null) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    _openSearch();
    return true;
  }

  void _openSearch() {
    if (_searching) return _findFocus.requestFocus();
    setState(() {
      _searching = true;
      _there = _readRows();
    });
  }

  void _closeSearch() {
    if (!_searching) return;
    setState(() {
      _searching = false;
      _find.clear();
    });
  }

  /// What the search finds for what is typed, among the settings whose row is on the screen.
  List<SettingEntry> get _found => findSettings(_find.text, [
    for (final entry in locationSettings)
      if (_there.containsKey(entry.row) || (entry.under != null && _there.containsKey(entry.under))) entry,
  ]);

  /// Goes to a setting the search found. One that is set on this screen: the search closes, the screen
  /// scrolls to its row and the row is lit. One on a page or in a dialog: that opens over the results, at
  /// the setting, which is lit there; closed again, the results are still here. A row that cannot open
  /// yet (the hub has not answered for it) is shown where it stands, where it says why.
  Future<void> _goTo(SettingEntry entry) async {
    final there = _readRows();
    final key = there.containsKey(entry.row) ? entry.row : entry.under;
    if (key == null || !there.containsKey(key)) return;
    final row = Spotlight.find(_list.currentContext! as Element, Spot.key(key))?.widget;
    if (key == entry.row && row is ListTile && row.enabled && row.onTap != null) {
      _lookFor = entry.spot;
      try {
        row.onTap!();
      } finally {
        _lookFor = null;
      }
      return;
    }
    _closeSearch();
    await _page.currentState?.show(Spot.key(key), focus: true);
  }

  /// Wraps a page a row opens so that what the search is headed for on it is lit. Taken at the top of
  /// whatever opens the page (the row's own tap opens it with nothing to look for).
  Widget Function(Widget page) get _lit {
    final spot = _lookFor;
    return (page) => spot == null ? page : Spotlight(spot: spot, child: page);
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final coursing = await widget.api.coursing();
      final quotes = await widget.api.quotes();
      final phones = await widget.api.deskPhones();
      if (!mounted) return;
      setState(() {
        _quotes = quotes;
        _apply(coursing);
        _applyPhones(phones);
      });
    } on ApiException catch (err) {
      if (mounted) setState(() => _loadError = err.message);
    }
    try {
      final seats = await widget.api.seatsSetting();
      if (mounted) setState(() => _seats = seats);
    } on ApiException {
      // nothing answered about the seats: the switch says so
    }
    try {
      final auto = await widget.api.pinAutoSetting();
      if (mounted) setState(() => _pinAuto = auto);
    } on ApiException {
      // nothing answered about auto-confirm: the switch says so
    }
    try {
      final previews = await widget.api.textPreviewsSetting();
      if (mounted) setState(() => _previews = previews);
    } on ApiException {
      // nothing answered about the links in texts: the switches are not shown
    }
    try {
      final shipday = await widget.api.shipdaySetting();
      if (mounted) {
        setState(() {
          _shipdayMoves = shipday?.movesChecks;
          _shipdayTells = shipday?.tellsReady;
          _shipdayPickup = shipday != null && shipday.sends ? shipday : null;
        });
      }
    } on ApiException {
      // nothing answered about Shipday: there is no switch to show
    }
    try {
      final pbx = await widget.api.pbxStatus();
      if (mounted) setState(() => _pbx = pbx);
    } on ApiException {
      // the card then says the hub did not answer about the PBX
    }
    try {
      final extensions = await widget.api.extensions();
      if (mounted) setState(() => _extensions = extensions);
    } on ApiException {
      // an older hub, or no PBX: the extension is typed
    }
    try {
      final devices = await widget.api.devicesSeen();
      if (mounted) setState(() => _devices = devices);
    } on ApiException {
      // an older hub: the list holds this device and Other
    }
    try {
      final timers = await widget.api.tableTimers();
      if (mounted) setState(() => _timers = timers);
    } on ApiException {
      // an older hub without table timers: the card says so
    }
    try {
      final minutes = await widget.api.kitchenMinutes();
      if (mounted) setState(() => _kitchenMinutes = minutes);
    } on ApiException {
      // no answer: the row says so
    }
    try {
      final rules = await widget.api.guestDisplayRules();
      if (mounted) setState(() => _guestDisplay = rules);
    } on ApiException {
      // no answer: the row says so
    }
    try {
      final voids = await widget.api.voidRules();
      if (mounted) setState(() => _voids = voids);
    } on ApiException {
      // nothing answered about voids: the card says so
    }
    try {
      final bag = await widget.api.bagQuestion();
      if (mounted) setState(() => _bag = bag);
    } on ApiException {
      // nothing answered about the to-go question: the row says so
    }
    try {
      final fees = await widget.api.deliveryFees();
      if (mounted) setState(() => _fees = fees);
    } on ApiException {
      // nothing answered about the delivery fee: the row says so
    }
    await _readLive();
    await _readLookups();
    await _readAddressList();
    try {
      final points = await widget.api.pointsRules();
      if (mounted) setState(() => _points = points);
    } on ApiException {
      // nothing answered about points: the row says so
    }
    try {
      final aim = await widget.api.foodCostAim(widget.token);
      if (mounted) setState(() => _aim = aim);
    } on ApiException {
      // nothing answered about the food cost to aim for: the row says so
    }
    try {
      final notes = await widget.api.kitchenNotes();
      if (mounted) setState(() => _kitchenNotes = notes);
    } on ApiException {
      // nothing answered about the kitchen notes: the row says so
    }
    try {
      final reasons = await widget.api.wasteReasons();
      if (mounted) setState(() => _wasteReasons = reasons);
    } on ApiException {
      // nothing answered about the waste log: the row says so
    }
    try {
      final board = await widget.api.board();
      if (mounted) setState(() => _board = board);
    } on ApiException {
      // nothing answered about the 86 board: the card says so
    }
    await _readContests();
    await _readOnline();
    try {
      final clock = await widget.api.clockSetting();
      if (mounted) setState(() => _clock = clock);
    } on ApiException {
      // nothing answered about the time clock: the card says so
    }
    if (_may(settingsPower)) {
      try {
        final powers = await widget.api.powersTable();
        if (mounted) setState(() => _powers = powers);
      } on ApiException {
        // nothing answered about who may do what: the row says so
      }
      try {
        final keys = await widget.api.hubKeys(widget.token);
        if (mounted) {
          setState(() {
            _hubKeys = keys;
            _hubKeysOlder = keys == null;
          });
        }
      } on ApiException {
        // nothing answered about the hub's keys: the row says so
      }
      try {
        final staff = await widget.api.staffList(widget.token);
        if (mounted) {
          setState(() {
            _staffList = staff;
            _staffOlder = staff == null;
          });
        }
      } on ApiException {
        // nothing answered about the staff: the row says so
      }
    }
    await _loadFaces();
    await _loadPrinters();
  }

  Future<void> _loadPrinters() async {
    try {
      final printers = await widget.api.printerSettings();
      final stations = await widget.api.printStations();
      if (!mounted) return;
      setState(() {
        _printers = printers;
        _stations = stations;
      });
    } on ApiException {
      // an older hub without printer settings: the card says so
    }
    try {
      final words = await widget.api.ticketWords();
      if (mounted) setState(() => _ticketWords = words);
    } on ApiException {
      // an older hub prints none of the lines: the card shows no switch for them
    }
    try {
      final bill = await widget.api.billSettings();
      if (mounted) setState(() => _bill = bill);
    } on ApiException {
      // nothing answered about the bill: the card shows no row for it
    }
    try {
      final skips = await widget.api.ticketSkips();
      if (mounted) setState(() => _ticketSkips = skips);
    } on ApiException {
      // nothing answered about the screens that skip a station: the card shows no row for them
    }
  }

  /// One line on the bill: where it prints and what heads it.
  String get _billLine {
    final bill = _bill!;
    final at = bill.nameOf(bill.printsAt);
    final head = bill.header.where((line) => line.isNotEmpty).firstOrNull;
    return [
      at == null ? 'No printer to print it at' : 'Prints at $at',
      head == null ? 'no heading yet' : 'headed "$head"',
    ].join(' · ');
  }

  Future<void> _openBill() async {
    final lit = _lit;
    final saved = await showDialog<BillSettings>(
      context: context,
      builder: (_) => lit(BillDialog(api: widget.api, token: widget.token, bill: _bill!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _bill = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The bill is saved')));
  }

  Future<void> _openTicketSkips() async {
    final lit = _lit;
    final saved = await showDialog<TicketSkips>(
      context: context,
      builder: (_) => lit(
        TicketSkipsDialog(
          api: widget.api,
          token: widget.token,
          skips: _ticketSkips!,
          stations: _stations?.stations ?? const [],
          devices: _devices,
          device: widget.device,
        ),
      ),
    );
    if (saved == null || !mounted) return;
    setState(() => _ticketSkips = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved: the next send prints by it')));
  }

  Future<void> _openPrinters() async {
    final lit = _lit;
    await Navigator.of(context).push(
      PosPageRoute(
        builder: (_) => lit(PrintersScreen(api: widget.api, token: widget.token)),
      ),
    );
    if (mounted) await _loadPrinters();
  }

  /// One line on the printers: how many, and the stations the menu prints at that have none.
  String get _printersLine {
    final printers = _printers;
    if (printers == null) return 'The hub has not answered about printers (an older hub: update it)';
    final count = printers.printers.length;
    final head = count == 0
        ? 'No printer yet'
        : '$count ${count == 1 ? 'printer' : 'printers'}'
              '${printers.source == 'env' ? ' from the hub\'s POS_PRINTERS' : ''}';
    final missing = _stations?.missing ?? const [];
    if (missing.isEmpty) return count == 0 ? '$head: add the kitchen\'s printers' : head;
    final names = missing.map((code) => _stations!.nameOf(code)).join(', ');
    return '$head · no printer for $names';
  }

  Future<void> _loadFaces() async {
    try {
      final status = await widget.api.faceStatus();
      final enabled = await widget.api.faceSetting();
      final staff = await widget.api.adminStaff(widget.token);
      if (!mounted) return;
      setState(() {
        _faceStatus = status;
        _faceEnabled = enabled;
        _staff = staff;
        _faceKnown = true;
      });
    } on ApiException {
      // an older hub without face sign-in: the card says so
    }
    try {
      final handsFree = await widget.api.handsFree();
      if (mounted) setState(() => _handsFree = handsFree);
    } on ApiException {
      // an older hub without hands-free switching: the card says so
    }
  }

  Future<void> _giveTag(StaffEntry staff) async {
    final ends = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => TagEnrollDialog(
        api: widget.api,
        token: widget.token,
        staff: staff,
        device: widget.device ?? '',
        reader: widget.tags,
      ),
    );
    if (!mounted) return;
    await _loadFaces();
    if (!mounted || ends == null) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${staff.name}: tag …$ends kept')));
  }

  Future<void> _forgetTag(StaffEntry staff) async {
    setState(() => _faceMessage = null);
    try {
      await widget.api.forgetTag(widget.token, staff.staffId);
      if (!mounted) return;
      await _loadFaces();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${staff.name}\'s tag forgotten')));
    } on ApiException catch (err) {
      if (mounted) setState(() => _faceMessage = err.detail?['message'] as String? ?? err.message);
    }
  }

  Future<void> _enroll(StaffEntry staff) async {
    final camera = widget.camera;
    if (camera == null) return;
    final views = await showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (_) => FaceEnrollDialog(
        api: widget.api,
        token: widget.token,
        staff: staff,
        camera: camera,
        device: widget.device ?? '',
      ),
    );
    if (!mounted) return;
    await _loadFaces();
    if (!mounted || views == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(views > 0 ? '${staff.name}: $views views enrolled' : 'Nothing enrolled for ${staff.name}'),
      ),
    );
  }

  Future<void> _forget(StaffEntry staff) async {
    setState(() => _faceMessage = null);
    try {
      await widget.api.forgetFace(widget.token, staff.staffId);
      if (!mounted) return;
      await _loadFaces();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${staff.name} signs in by PIN now')));
    } on ApiException catch (err) {
      if (mounted) setState(() => _faceMessage = err.detail?['message'] as String? ?? err.message);
    }
  }

  /// One line under a staff member's name: their role and how their face stands.
  String _staffLine(StaffEntry staff) {
    final role = staff.role.isEmpty ? '' : '${staff.role[0].toUpperCase()}${staff.role.substring(1)} · ';
    final tag = staff.hasTag ? ' · tag …${staff.tagEnds}' : '';
    if (staff.enrolled) {
      final at = staff.updatedAt;
      final when = at == null ? '' : ' on ${at.month}/${at.day}';
      return '${role}Enrolled, ${staff.samples} views$when$tag';
    }
    if (staff.stale > 0) return '${role}Enrolled with an older model: enroll again$tag';
    return '${role}Not enrolled: signs in by ${staff.hasTag ? 'tag or PIN' : 'PIN'}$tag';
  }

  void _applyPhones(DeskPhoneLinks links) {
    for (final phone in _phones) {
      phone.dispose();
    }
    _phonesKept = links;
    _phones = [for (final link in links.links) _phone(link.extension, extension: link.extension, device: link.device)];
  }

  /// A desk phone's row, whose typing the Save bar follows.
  _PhoneRow _phone(String key, {required String extension, required String device}) {
    final row = _PhoneRow(key, extension: extension, device: device);
    row.extension.addListener(_typed);
    row.device.addListener(_typed);
    return row;
  }

  void _addPhone() => setState(() => _phones.add(_phone('new-${++_phonesAdded}', extension: '', device: '')));

  void _removePhone(_PhoneRow phone) => setState(() {
    _phones.remove(phone);
    phone.dispose();
  });

  /// One line on the hub's link to the PBX, which the desk phones depend on.
  String get _pbxLine {
    final pbx = _pbx;
    if (pbx == null) return 'The hub has not said how it stands with the PBX';
    if (pbx['configured'] != true) return 'The hub is not linked to the PBX yet: see the hub guide (hubctl pbx)';
    final host = pbx['host'] ?? 'the PBX';
    if (pbx['connected'] == true) {
      return 'Hub watching $host · ${pbx['answers'] ?? 0} calls answered, ${pbx['pops'] ?? 0} opened on a screen';
    }
    return 'Hub cannot reach $host: ${pbx['last_error'] ?? 'not connected'}';
  }

  /// The screen as the hub has it; rows get the ids the hub gave them.
  void _apply(Coursing coursing) {
    for (final row in _rows) {
      row.controller.dispose();
    }
    _coursing = coursing;
    _enabled = coursing.enabled;
    _rows = [for (final c in coursing.courses) _course(c.id, id: c.id, name: c.name)];
    _defaultKey = coursing.defaultCourse;
  }

  /// A course's row, whose typing the Save bar follows.
  _Row _course(String key, {String? id, required String name}) {
    final row = _Row(key, id: id, name: name);
    row.controller.addListener(_typed);
    return row;
  }

  void _add() => setState(() {
    final row = _course('new-${++_added}', name: '');
    _rows.add(row);
    _defaultKey ??= row.key;
  });

  void _remove(_Row row) => setState(() {
    _rows.remove(row);
    row.controller.dispose();
    if (_defaultKey == row.key) _defaultKey = _rows.firstOrNull?.key;
  });

  void _reorder(int from, int to) => setState(() => _rows.insert(to, _rows.removeAt(from)));

  // What this screen sets itself, by the names the Save bar calls it. Each waits once it stands differently
  // on the screen than the hub has it, and stops waiting when it is put back as it was.

  static const _pinAutoPart = 'Auto-confirm';
  static const _previewsPart = 'Links in texts';
  static const _coursesPart = 'Courses';
  static const _seatsPart = 'Guests';
  static const _shipdayPart = 'Shipday';
  static const _clockPart = 'Time clock';
  static const _ticketsPart = 'Tickets';
  static const _phonesPart = 'Desk phones';
  static const _facePart = 'Face sign-in';
  static const _handsFreePart = 'Hands-free switching';

  bool get _coursesWait {
    final kept = _coursing;
    if (kept == null) return false;
    if (_enabled != kept.enabled || _rows.length != kept.courses.length) return true;
    for (final (i, row) in _rows.indexed) {
      if (row.id != kept.courses[i].id || row.name != kept.courses[i].name) return true;
    }
    return _defaultKey != kept.defaultCourse;
  }

  bool get _phonesWait {
    final kept = _phonesKept.links;
    if (_phones.length != kept.length) return true;
    for (final (i, phone) in _phones.indexed) {
      final link = phone.link;
      if (link.extension != kept[i].extension || link.device != kept[i].device) return true;
    }
    return false;
  }

  bool get _pinAutoWaits => _pinAutoDraft != null && _pinAuto != null && _pinAutoDraft != _pinAuto;
  bool get _previewsWait => _previewsDraft != null && _previews != null && _previewsDraft != _previews;
  bool get _seatsWait => _seatsDraft != null && _seats != null && _seatsDraft != _seats;
  bool get _shipdayMovesWaits =>
      _shipdayMovesDraft != null && _shipdayMoves != null && _shipdayMovesDraft != _shipdayMoves;
  bool get _shipdayTellsWaits =>
      _shipdayTellsDraft != null && _shipdayTells != null && _shipdayTellsDraft != _shipdayTells;
  bool get _shipdayWaits => _shipdayMovesWaits || _shipdayTellsWaits;
  bool get _clockWaits => _clockDraft != null && _clock != null && _clockDraft != _clock;
  bool get _ticketsWait => _ticketWordsDraft != null && _ticketWords != null && _ticketWordsDraft != _ticketWords;
  bool get _faceWaits => _faceDraft != null && _faceDraft != _faceEnabled;
  bool get _handsFreeWaits => _handsFreeDraft != null && _handsFree != null && _handsFreeDraft != _handsFree;

  /// The parts that wait to be saved, in the order they stand on the screen.
  List<String> get _waiting => [
    if (_pinAutoWaits) _pinAutoPart,
    if (_previewsWait) _previewsPart,
    if (_coursesWait) _coursesPart,
    if (_seatsWait) _seatsPart,
    if (_shipdayWaits) _shipdayPart,
    if (_clockWaits) _clockPart,
    if (_ticketsWait) _ticketsPart,
    if (_phonesWait) _phonesPart,
    if (_faceWaits) _facePart,
    if (_handsFreeWaits) _handsFreePart,
  ];

  /// "Courses, desk phones and face sign-in": parts by name in a sentence, the first as it is written.
  static String _named(List<String> parts) =>
      inSentence([...parts.take(1), for (final part in parts.skip(1)) _small(part)]);

  /// A part's name inside a sentence: in small letters, but for a name that is somebody's own.
  static String _small(String words) => words.toLowerCase().replaceAll('shipday', 'Shipday');

  /// A letter was typed in a course's name or a desk phone's row: the Save bar follows when that makes a
  /// part wait, or stop waiting. (Not a rebuild a letter.)
  void _typed() {
    if (mounted && _waiting.join('|') != _shown) setState(() {});
  }

  /// The courses as Save sends them: a course from the hub keeps its id; a new one gets one from its name,
  /// unique among the rest.
  Coursing get _coursingEdited {
    final taken = {for (final r in _rows) ?r.id};
    final courses = <Course>[];
    String? defaultId;
    for (final row in _rows) {
      final id = row.id ?? newCourseId(row.name, taken);
      taken.add(id);
      courses.add(Course(id, row.name));
      if (row.key == _defaultKey) defaultId = id;
    }
    return Coursing(enabled: _enabled, defaultCourse: defaultId ?? courses.firstOrNull?.id, courses: courses);
  }

  /// The one Save of the screen: every part that waits is sent to the hub, each by itself. What cannot be
  /// sent as it stands is said first and nothing is sent; what the hub refuses is said with the part's
  /// name, and that part keeps waiting while the others are kept.
  Future<void> _save() async {
    if (_saving) return;
    final waiting = _waiting;
    final unfit = <SaveProblem>[
      if (waiting.contains(_coursesPart) && _rows.any((r) => r.name.isEmpty))
        (about: _coursesPart, text: 'Every course needs a name.')
      else if (waiting.contains(_coursesPart) && _enabled && _rows.isEmpty)
        (about: _coursesPart, text: 'Coursing needs at least one course, or turn it off.'),
      if (waiting.contains(_phonesPart) && _phones.any((p) => p.link.extension.isEmpty || p.link.device.isEmpty))
        (about: _phonesPart, text: 'Every phone needs its extension and the name of its screen.'),
    ];
    if (unfit.isNotEmpty || waiting.isEmpty) {
      setState(() => _problems = unfit);
      return;
    }
    setState(() {
      _saving = true;
      _problems = const [];
    });
    final kept = <String>[];
    final refused = <SaveProblem>[];
    // One part: sent, and the screen made to stand as the hub answered. False once the screen is gone.
    Future<bool> send<T>(String part, Future<T> Function() ask, void Function(T answer) stand) async {
      if (!waiting.contains(part)) return true;
      try {
        final answer = await ask();
        if (!mounted) return false;
        setState(() => stand(answer));
        kept.add(part);
      } on ApiException catch (err) {
        if (!mounted) return false;
        refused.add((about: part, text: err.detail?['message'] as String? ?? err.message));
      }
      return true;
    }

    final api = widget.api;
    final token = widget.token;
    final all =
        await send(_pinAutoPart, () => api.savePinAuto(token, on: _pinAutoDraft!), (saved) {
          _pinAuto = saved;
          _pinAutoDraft = null;
        }) &&
        await send(_previewsPart, () => api.saveTextPreviews(token, _previewsDraft!), (saved) {
          _previews = saved;
          _previewsDraft = null;
        }) &&
        await send(_coursesPart, () => api.saveCoursing(token, _coursingEdited), _apply) &&
        await send(_seatsPart, () => api.saveSeats(token, enabled: _seatsDraft!), (saved) {
          _seats = saved;
          _seatsDraft = null;
        }) &&
        await send(
          _shipdayPart,
          // only the switch that was turned is sent: the hub keeps the other as it stands
          () => api.saveShipdaySetting(
            token,
            movesChecks: _shipdayMovesWaits ? _shipdayMovesDraft : null,
            tellsReady: _shipdayTellsWaits ? _shipdayTellsDraft : null,
          ),
          (saved) {
            _shipdayMoves = saved.movesChecks;
            _shipdayTells = saved.tellsReady ?? _shipdayTells;
            _shipdayMovesDraft = _shipdayTellsDraft = null;
            if (saved.sends) _shipdayPickup = saved;
          },
        ) &&
        await send(_clockPart, () => api.saveClockSetting(token, _clockDraft!), (saved) {
          _clock = saved;
          _clockDraft = null;
        }) &&
        await send(_ticketsPart, () => api.saveTicketWords(token, _ticketWordsDraft!), (saved) {
          _ticketWords = saved;
          _ticketWordsDraft = null;
        }) &&
        await send(
          _phonesPart,
          () => api.saveDeskPhones(token, DeskPhoneLinks([for (final phone in _phones) phone.link])),
          _applyPhones,
        ) &&
        await send(
          _facePart,
          () async {
            final on = await api.saveFaceSetting(token, enabled: _faceDraft!);
            return (on, await api.faceStatus());
          },
          (answer) {
            _faceEnabled = answer.$1;
            _faceStatus = answer.$2;
            _faceDraft = null;
          },
        ) &&
        await send(_handsFreePart, () => api.saveHandsFree(token, _handsFreeDraft!), (saved) {
          _handsFree = saved;
          _handsFreeDraft = null;
        });
    if (!all || !mounted) return;
    setState(() {
      _saving = false;
      _problems = refused;
    });
    if (kept.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${_named(kept)} saved')));
    }
  }

  Future<void> _quoteTimes() async {
    final lit = _lit;
    final saved = await showDialog<Quotes>(
      context: context,
      builder: (_) => lit(QuotesDialog(api: widget.api, token: widget.token, quotes: _quotes ?? const Quotes())),
    );
    if (saved == null || !mounted) return;
    setState(() => _quotes = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Quote times saved')));
  }

  Future<void> _bagQuestion() async {
    final lit = _lit;
    final saved = await showDialog<BagQuestion>(
      context: context,
      builder: (_) => lit(BagQuestionDialog(api: widget.api, token: widget.token, question: _bag!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _bag = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('To-go question saved')));
  }

  Future<void> _deliveryFee() async {
    final lit = _lit;
    final saved = await showDialog<DeliveryFees>(
      context: context,
      builder: (_) =>
          lit(DeliveryFeeDialog(api: widget.api, token: widget.token, fees: _fees!, lookups: _lookups?.distance)),
    );
    // the order of the map services was saved before the prices: read as it stands whatever came of those
    unawaited(_readLookups());
    if (saved == null || !mounted) return;
    setState(() => _fees = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Delivery fee saved')));
    unawaited(_readLive()); // the restaurant's address is live traffic's too
  }

  /// Which map services are asked about a delivery's drive, in which order, and how each stands today.
  Future<void> _readLookups() async {
    try {
      final lookups = await widget.api.driveLookups();
      if (mounted) setState(() => _lookups = lookups);
    } on ApiException {
      // nothing answered about the order: the dialogs show none
    }
  }

  /// Live traffic as the hub has it, with what the hub says it still takes.
  Future<void> _readLive() async {
    try {
      final live = await widget.api.liveDrive();
      if (mounted) setState(() => _live = live);
    } on ApiException {
      // nothing answered about live traffic: the row says so
    }
  }

  Future<void> _liveTraffic() async {
    final lit = _lit;
    final saved = await showDialog<LiveDrive>(
      context: context,
      builder: (_) => lit(
        LiveDriveDialog(
          api: widget.api,
          token: widget.token,
          setting: _live!,
          priced: _fees?.asks ?? false,
          delivery: (_quotes ?? const Quotes()).baseFor('delivery'),
          lookups: _lookups?.traffic,
        ),
      ),
    );
    unawaited(_readLookups());
    if (saved == null || !mounted) return;
    setState(() => _live = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Live traffic saved')));
  }

  /// The list of addresses as the hub has it, with whether the hub has a map service for it.
  Future<void> _readAddressList() async {
    try {
      final setting = await widget.api.addressList();
      if (mounted) setState(() => _addressList = setting);
    } on ApiException {
      // nothing answered about the list of addresses: the row says so
    }
  }

  Future<void> _addressListSetting() async {
    final lit = _lit;
    final saved = await showDialog<AddressListSetting>(
      context: context,
      builder: (_) => lit(AddressListDialog(api: widget.api, token: widget.token, setting: _addressList!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _addressList = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Address list saved')));
  }

  /// What Shipday is told of the restaurant with a delivery the POS sends it: its name and the address a
  /// driver picks up at. Saved in its dialog, like the delivery fee; the two switches beside it wait for Save.
  Future<void> _shipdayPickupSetting() async {
    final lit = _lit;
    final saved = await showDialog<ShipdaySetting>(
      context: context,
      builder: (_) => lit(ShipdayPickupDialog(api: widget.api, token: widget.token, setting: _shipdayPickup!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _shipdayPickup = saved.sends ? saved : _shipdayPickup);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Shipday pickup saved')));
  }

  /// The rules of the points: how many a dollar earns, what earns, and how long they last.
  Future<void> _pointsRules() async {
    final lit = _lit;
    final was = _points!;
    final saved = await showDialog<PointsRules>(
      context: context,
      builder: (_) => lit(PointsDialog(api: widget.api, token: widget.token, rules: was)),
    );
    if (saved == null || !mounted) return;
    setState(() => _points = saved);
    // a save that turned what the bill says on or off says that; any other says who earns
    final bill = saved.onBill != was.onBill;
    final ask = saved.askNumber != was.askNumber;
    String listed(PointsRules rules) => rules.rewards.map((one) => '${one.id}:${one.points}').join(',');
    final dishes = listed(saved) != listed(was);
    final named = saved.rewardsOnBill != was.rewardsOnBill;
    // the slow times and the dates that earn more, the ones of every year among them, where they are the one
    // thing about earning that changed
    String slowly(PointsRules rules) => [
      ...rules.earning.slow.map((one) => one.bare.said),
      ...rules.earning.dates.map((one) => one.bare.said),
      ...rules.earning.yearly.map((one) => 'every ${one.bare.said}'),
    ].join(';');
    // the names the dates carry, which are no part of what earns; and the ones the slow times carry
    List<String> names(PointsRules rules) => [
      ...rules.earning.dates.map((one) => one.said),
      ...rules.earning.yearly.map((one) => 'every ${one.said}'),
    ];
    List<String> slowNames(PointsRules rules) => [...rules.earning.slow.map((one) => one.said)];
    final sameRate = saved.earning.perDollar == was.earning.perDollar && saved.on;
    final sameBonus = saved.earning.firstVisit == was.earning.firstVisit;
    final sameBack = saved.earning.back == was.earning.back && saved.earning.backDays == was.earning.backDays;
    final slowed = slowly(saved) != slowly(was) && sameRate && sameBonus && sameBack;
    // the bonus for a first visit, where it is the one thing about earning that changed
    final welcome = !sameBonus && sameRate && slowly(saved) == slowly(was) && sameBack;
    // and the bonus for coming back, or its days, likewise
    final returned = !sameBack && sameRate && sameBonus && slowly(saved) == slowly(was);
    // whether the bills name the slow days, where it is the one thing that changed
    final told = saved.slowOnBill != was.slowOnBill;
    final toldAlone = told && !bill && !ask && !named && !dishes && !slowed && !welcome && !returned;
    // a name typed, changed or taken off, of a date or of a slow time, where it is the one thing that
    // changed: nobody earns otherwise for it
    final datesRenamed = names(saved).join(';') != names(was).join(';');
    final slowRenamed = slowNames(saved).join(';') != slowNames(was).join(';');
    final renamed =
        (datesRenamed || slowRenamed) &&
        slowly(saved) == slowly(was) &&
        sameRate &&
        sameBonus &&
        sameBack &&
        !told &&
        !bill &&
        !ask &&
        !named &&
        !dishes;
    final anyName =
        saved.earning.dates.any((one) => one.name.isNotEmpty) || saved.earning.yearly.any((one) => one.name.isNotEmpty);
    final anySlowName = saved.earning.slow.any((one) => one.name.isNotEmpty);
    // where all there is to name is a date of every year that is still too far off for any bill
    final farOff =
        saved.earning.slow.isEmpty &&
        saved.earning.dates.isEmpty &&
        saved.earning.yearlyNamed(saved.today ?? DateTime.now(), saved.yearlyBillDays).isEmpty;
    final words = toldAlone && saved.earning.perDollar == was.earning.perDollar
        ? (!saved.slowOnBill
              ? 'Points saved: bills name no slow day'
              : !saved.earning.multiplies
              ? 'Points saved: bills name the slow days once one is set'
              : farOff
              ? 'Points saved: bills name a date that comes back every year in the ${saved.yearlyBillDays} days '
                    'before it'
              : 'Points saved: the next bill printed names the slow days')
        : renamed && !slowRenamed
        ? (anyName ? 'Points saved: a bill that names a date says its name' : 'Points saved: no date has a name')
        : renamed && !datesRenamed
        ? (anySlowName
              ? 'Points saved: a bill that names a slow time says its name'
              : 'Points saved: no slow time has a name')
        : renamed
        ? (anyName || anySlowName
              ? 'Points saved: a bill says the names you typed'
              : 'Points saved: no slow time or date has a name')
        : slowed && !bill && !ask && !named && !dishes
        ? (!saved.earning.multiplies
              ? 'Points saved: every day earns alike again'
              : 'Points saved: ${saved.earning.slowWords}, from today')
        : welcome && !bill && !ask && !named && !dishes
        ? (saved.earning.firstVisit > 0
              ? 'Points saved: a new number earns ${pointsWords(saved.earning.firstVisit)} with its first paid check, '
                    'from today'
              : 'Points saved: no bonus for a first visit')
        : returned && !bill && !ask && !named && !dishes
        ? (saved.earning.back > 0
              ? 'Points saved: a guest who was away ${daysAwayWords(saved.earning.backDays)} earns '
                    '${pointsWords(saved.earning.back)} the day they come back, from today'
              : 'Points saved: no bonus for coming back')
        : named && !bill && !ask
        ? (!saved.rewardsOnBill
              ? 'Points saved: bills name no dish to be had for points'
              : saved.rewards.isEmpty
              ? 'Points saved: bills name the dishes to be had for points once one is listed'
              : 'Points saved: the next bill printed names the dishes to be had for points')
        : dishes && !bill && !ask
        ? (saved.rewards.isEmpty
              ? 'Points saved: no dish can be had for points'
              : 'Points saved: ${saved.rewardsWords}')
        : bill && ask || named || told && (bill || ask)
        ? 'Points saved: the next bill printed goes by them'
        : bill
        ? (saved.onBill
              ? 'Points saved: the next bill printed says them'
              : saved.askNumber
              ? "Points saved: bills say nothing of a guest's points"
              : 'Points saved: bills say nothing of points')
        : ask
        ? (saved.askNumber
              ? 'Points saved: a bill with no guest on it asks for a number'
              : 'Points saved: bills ask for no number')
        : (saved.on ? 'Points saved: they are earned from today' : 'Points saved: nobody earns');
    // the word of the save before, if it still stands, gives way to this one
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(words)));
  }

  Future<void> _kitchenNotesList() async {
    final lit = _lit;
    final saved = await showDialog<KitchenNotes>(
      context: context,
      builder: (_) => lit(KitchenNotesDialog(api: widget.api, token: widget.token, notes: _kitchenNotes!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _kitchenNotes = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kitchen notes saved')));
  }

  Future<void> _wasteReasonsList() async {
    final lit = _lit;
    final saved = await showDialog<WasteReasons>(
      context: context,
      builder: (_) => lit(WasteReasonsDialog(api: widget.api, token: widget.token, reasons: _wasteReasons!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _wasteReasons = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Waste reasons saved')));
  }

  Future<void> _readContests() async {
    try {
      final contests = await widget.api.contestList();
      if (mounted) setState(() => _contests = contests);
    } on ApiException {
      // nothing answered about contests: the row says so
    }
  }

  /// The contests for the staff (docs/contests.md): every one the location keeps with its whole board, and,
  /// for a manager or an owner, setting one up.
  Future<void> _openContests() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ContestsScreen(
          api: widget.api,
          device: widget.device ?? '',
          token: widget.token,
          edits: _may(settingsPower),
        ),
      ),
    );
    if (mounted) await _readContests();
  }

  /// One line on the contests: the ones on the staff's screens by name, or that there is none.
  String get _contestsSummary {
    final contests = _contests;
    if (contests == null) return 'The hub has not answered about contests (an older hub: update it)';
    final running = [
      for (final c in contests.contests)
        if (c.state == 'running') c.name,
    ];
    final coming = [
      for (final c in contests.contests)
        if (c.isComing) c.name,
    ];
    if (running.isNotEmpty) return 'Running: ${running.join(', ')}';
    if (coming.isNotEmpty) return 'Coming: ${coming.join(', ')}';
    return contests.contests.isEmpty
        ? 'None set up: a board of who rings in the most sales, or the most of a dish'
        : 'None running';
  }

  Future<void> _tableTimers() async {
    final lit = _lit;
    final saved = await showDialog<TableTimers>(
      context: context,
      builder: (_) => lit(TableTimersDialog(api: widget.api, token: widget.token, timers: _timers!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _timers = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Table timers saved')));
  }

  /// A food cost for each category: the ones that aim for a percent of their own.
  Future<void> _foodCostCategories() async {
    final lit = _lit;
    final saved = await Navigator.of(context).push<FoodCostAim>(
      PosPageRoute(
        builder: (_) => lit(FoodCostCategoriesScreen(api: widget.api, token: widget.token, aim: _aim!)),
      ),
    );
    if (saved == null || !mounted) return;
    setState(() => _aim = saved);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Food cost for each category saved')));
  }

  /// The food cost to aim for: the percent of its price a dish may cost to make, or none.
  Future<void> _foodCostAim() async {
    final lit = _lit;
    final saved = await showDialog<FoodCostAim>(
      context: context,
      builder: (_) => lit(FoodCostAimDialog(api: widget.api, token: widget.token, aim: _aim!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _aim = saved);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            saved.percent == null ? 'No food cost to aim for now' : 'Food cost to aim for: ${saved.percent}%',
          ),
        ),
      );
  }

  Future<void> _kitchenScreens() async {
    final lit = _lit;
    final saved = await showDialog<KitchenMinutes>(
      context: context,
      builder: (_) => lit(KitchenMinutesDialog(api: widget.api, token: widget.token, minutes: _kitchenMinutes!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _kitchenMinutes = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kitchen screens saved')));
  }

  Future<void> _guestDisplays() async {
    final lit = _lit;
    final saved = await showDialog<GuestDisplayRules>(
      context: context,
      builder: (_) => lit(GuestDisplayDialog(api: widget.api, token: widget.token, rules: _guestDisplay!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _guestDisplay = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Guest display saved')));
  }

  Future<void> _voidRules() async {
    final lit = _lit;
    final saved = await showDialog<VoidRules>(
      context: context,
      builder: (_) => lit(VoidRulesDialog(api: widget.api, token: widget.token, rules: _voids!)),
    );
    if (saved == null || !mounted) return;
    setState(() => _voids = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Void rules saved')));
  }

  /// One line on who may do what: what the table hands out beyond how it started.
  String get _powersLine =>
      _powers?.summary ?? 'The hub has not answered about who may do what (an older hub: update it)';

  /// The table of who may do what, on its own screen; back here the row says what it hands out now.
  Future<void> _whoMayDoWhat() async {
    final lit = _lit;
    final saved = await Navigator.of(context).push(
      MaterialPageRoute<Powers>(
        builder: (_) => lit(PowersScreen(api: widget.api, token: widget.token, powers: _powers!)),
      ),
    );
    if (saved == null || !mounted) return;
    setState(() => _powers = saved);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Who may do what saved')));
  }

  /// One line on the hub's keys: which are set and which are not.
  String get _hubKeysLine =>
      _hubKeys?.summary ??
      (_hubKeysOlder
          ? 'This hub is older than keys typed in the app: update it (sudo hubctl update)'
          : 'The hub has not answered about its keys');

  /// The hub's keys on their own page; the row here follows every change made there.
  Future<void> _keysAndConnections() async {
    final lit = _lit;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => lit(
          HubKeysScreen(
            api: widget.api,
            token: widget.token,
            keys: _hubKeys!,
            onChanged: (keys) {
              if (mounted) setState(() => _hubKeys = keys);
            },
          ),
        ),
      ),
    );
    // a key changes what the hub can do: the cards that say so (online orders, live traffic) read again
    if (!mounted) return;
    unawaited(_readOnline());
    unawaited(_readLive());
    unawaited(_readAddressList());
  }

  /// One line on the staff: how many, and whether anybody still signs in with a PIN from the guide.
  String get _staffListLine =>
      _staffList?.summary ??
      (_staffOlder
          ? 'This hub is older than the staff kept in the app: update it (sudo hubctl update)'
          : 'The hub has not answered about its staff');

  /// The staff and their PINs on their own page; the row here follows every change made there, and so does
  /// the list of faces and tags below.
  Future<void> _staffAndPins() async {
    final lit = _lit;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => lit(
          StaffScreen(
            api: widget.api,
            token: widget.token,
            staff: _staffList!,
            onChanged: (staff) {
              if (mounted) setState(() => _staffList = staff);
            },
          ),
        ),
      ),
    );
    if (mounted) unawaited(_loadFaces());
  }

  Future<void> _readOnline() async {
    try {
      final online = await widget.api.onlineStatus();
      if (mounted) setState(() => _online = online);
    } on ApiException {
      // nothing answered about the online orders: the row says so
    }
  }

  /// How the online orders are doing, on a screen of its own; the row says how they stand once it is left.
  Future<void> _openOnline() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OnlineOrdersScreen(api: widget.api, by: widget.by ?? '', status: _online),
      ),
    );
    await _readOnline();
  }

  /// The 86 board: what is sold out and what is running low, read again each time it is opened.
  Future<void> _openBoard() async {
    final rows = await showDialog<List<BoardRow>>(
      context: context,
      builder: (_) => EightySixBoard(api: widget.api),
    );
    if (rows != null && mounted) setState(() => _board = rows);
  }

  /// One line on the void rules: who stands behind a void, and how many reasons there are to pick from.
  String get _voidsSummary {
    final voids = _voids;
    if (voids == null) return 'The hub has not answered about voids (an older hub: update it)';
    final reasons = '${voids.reasons.length} ${voids.reasons.length == 1 ? 'reason' : 'reasons'}';
    return voids.needsManager
        ? "A sent dish is voided with a reason and a manager's PIN · $reasons"
        : 'A sent dish is voided with a reason alone · $reasons';
  }

  /// One line on the to-go question: what it offers, or that nothing is asked.
  String get _bagSummary {
    final bag = _bag;
    if (bag == null) return 'The hub has not answered about the to-go question (an older hub: update it)';
    if (!bag.asks) return 'Off: a to-go order is sent with nothing asked';
    return 'Asked before a to-go order is sent: ${[for (final choice in bag.choices) choice.name].join(', ')}';
  }

  /// One line on what a delivery costs: the prices, or that nothing is charged.
  String get _feesSummary {
    final fees = _fees;
    if (fees == null) return 'The hub has not answered about the delivery fee (an older hub: update it)';
    if (!fees.asks) return 'Off: nothing is added to a delivery for the trip';
    final prices = [for (final band in fees.bands) '${feeWords(band.fee)} up to ${band.upTo} ${feeUnit(fees.by)}'];
    return '${prices.join(', ')}${fees.offersCustom ? ', custom fee further out' : ''}'
        '${fees.taxed ? ' · taxed' : ''}${fees.lookup ? ' · distance looked up' : ''}';
  }

  /// One line on live traffic: off, what a delivery for now is promised, or what is still missing for it.
  String get _liveSummary {
    final live = _live;
    if (live == null) return 'The hub has not answered about live traffic (an older hub: update it)';
    if (!live.enabled) return 'Off: a delivery is promised the minutes set for Delivery';
    final missing = LiveDriveDialog.missing(live, priced: _fees?.asks ?? false, lookups: _lookups?.traffic);
    if (missing != null) return 'On, but not used yet. $missing';
    return 'On: a delivery for now is promised ${live.before} min and the drive as the roads are';
  }

  /// One line on the one-tap notes: what a dish's sheet offers, or that a note is typed.
  String get _kitchenNotesSummary {
    final notes = _kitchenNotes;
    if (notes == null) return 'The hub has not answered about the kitchen notes (an older hub: update it)';
    if (notes.notes.isEmpty) return 'None listed: a note to the kitchen is typed';
    return 'One tap on a dish: ${notes.notes.join(', ')}';
  }

  /// One line on the waste log's reasons.
  String get _wasteReasonsSummary {
    final reasons = _wasteReasons;
    if (reasons == null) return 'The hub has not answered about the waste log (an older hub: update it)';
    return 'Why food is written into the waste log: ${reasons.reasons.join(', ')}';
  }

  /// One line on the timers: each stage's minutes to amber and to red, a dash for never.
  String get _timersSummary {
    final timers = _timers;
    if (timers == null) return 'The hub has not answered about table timers (an older hub: update it)';
    if (!timers.enabled) return 'Off: the tables show no countdown';
    String minutes(int n) => n == 0 ? '–' : '$n';
    const short = {'sat': 'Seated', 'unsent': 'Not sent', 'held': 'Held', 'fired': 'All sent'};
    return '${[for (final stage in timerStages) '${short[stage]} ${minutes(timers.timesFor(stage).warn)}/${minutes(timers.timesFor(stage).late)}'].join(' · ')} min';
  }

  String get _quotesSummary {
    final quotes = _quotes;
    if (quotes == null) return 'Loading…';
    final channels = [
      for (final c in const ['counter', 'phone', 'online', 'delivery', 'catering'])
        '${channelLabel(c)} ${quotes.baseFor(c)}',
    ].join(' · ');
    final big = quotes.extraFor(quotes.bigDishes) > 0
        ? ' · ${quotes.bigDishes} dishes or more +${quotes.bigMinutes}'
        : '';
    return '$channels min$big';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final waiting = _waiting;
    _shown = waiting.join('|');
    final Widget body;
    if (_loadError != null) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_loadError!, style: TextStyle(color: scheme.error)),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _load, child: const Text('Try again')),
          ],
        ),
      );
    } else if (_coursing == null) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = ListView(
        key: _list,
        padding: const EdgeInsets.all(16),
        // every row is built, not only the ones near the screen: the search reads which rows are here and
        // scrolls to any of them
        scrollCacheExtent: _wholeList,
        children: [
          // first, above the settings: it is what a manager comes to look at in the middle of service
          Card(
            child: Column(
              children: _divided([
                ListTile(
                  key: const ValueKey('board'),
                  leading: const Icon(Icons.inventory_2_outlined),
                  title: const Text('Sold out and running low'),
                  subtitle: Text(
                    _board == null
                        ? 'The hub has not answered about what is sold out'
                        : EightySixBoard.summary(_board!),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _openBoard,
                ),
                // the orders from the website (docs/online-orders.md): how they arrive and the ones to look at
                ListTile(
                  key: const ValueKey('online-orders'),
                  leading: const Icon(Icons.language),
                  title: const Text('Online orders'),
                  subtitle: Text(
                    _online?.summary ?? 'The hub has not answered about online orders (an older hub: update it)',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _online == null ? null : _openOnline,
                ),
                // the night as it stands, on one screen (docs/today.md)
                if (_may('reports'))
                  ListTile(
                    key: const ValueKey('today'),
                    leading: const Icon(Icons.today_outlined),
                    title: const Text('Today'),
                    subtitle: const Text('The night as it stands, beside the same day last week'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => TodayScreen(
                          api: widget.api,
                          token: widget.token,
                          holds: widget.holds,
                          device: widget.device ?? '',
                        ),
                      ),
                    ),
                  ),
                // and what a manager comes to look at when service is over
                if (_may('reports'))
                  ListTile(
                    key: const ValueKey('day-report'),
                    leading: const Icon(Icons.summarize_outlined),
                    title: const Text('The day'),
                    subtitle: const Text('Sales, the money taken, what came off and what is still open'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => DayReportScreen(api: widget.api, token: widget.token, device: widget.device),
                      ),
                    ),
                  ),
                if (_may('reports'))
                  ListTile(
                    key: const ValueKey('sales-report'),
                    leading: const Icon(Icons.insights_outlined),
                    title: const Text('Sales'),
                    subtitle: const Text('Any days, beside the same days the weeks before'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SalesScreen(api: widget.api, token: widget.token),
                      ),
                    ),
                  ),
                if (_may('reports'))
                  ListTile(
                    key: const ValueKey('dishes-report'),
                    leading: const Icon(Icons.format_list_numbered),
                    title: const Text('Dishes sold'),
                    subtitle: const Text('Best to worst, with their sizes and options'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => DishesScreen(api: widget.api, token: widget.token),
                      ),
                    ),
                  ),
                // what the tray "Goes with" brought (docs/goes-with.md)
                if (_may('reports'))
                  ListTile(
                    key: const ValueKey('suggestions-report'),
                    leading: const Icon(Icons.add_task_outlined),
                    title: const Text('Suggestions taken'),
                    subtitle: const Text('What was added from "Goes with", by person and by dish'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SuggestionsScreen(api: widget.api, token: widget.token),
                      ),
                    ),
                  ),
                if (_may('reports'))
                  ListTile(
                    key: const ValueKey('kitchen-times-report'),
                    leading: const Icon(Icons.timer_outlined),
                    title: const Text('Kitchen times'),
                    subtitle: const Text('How long tickets take, by station, hour and dish'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => KitchenTimesScreen(api: widget.api, token: widget.token),
                      ),
                    ),
                  ),
                if (_may('guests'))
                  ListTile(
                    key: const ValueKey('guests-report'),
                    leading: const Icon(Icons.people_outline),
                    title: const Text('Guests'),
                    subtitle: const Text('Phone customers: visits, what they spent, favourites'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => GuestsScreen(api: widget.api, token: widget.token, device: widget.device ?? ''),
                      ),
                    ),
                  ),
                // not a sale: what the kitchen made or bought and did not sell
                if (_may('waste'))
                  ListTile(
                    key: const ValueKey('waste-report'),
                    leading: const Icon(Icons.delete_sweep_outlined),
                    title: const Text('Waste'),
                    subtitle: const Text('What was made and not sold, by reason, by dish and by day'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => WasteScreen(
                          api: widget.api,
                          staffId: widget.staffId ?? '',
                          device: widget.device,
                          token: widget.token,
                        ),
                      ),
                    ),
                  ),
                if (_may('reports') && !_may(settingsPower)) _adjustmentsRow(context),
              ]),
            ),
          ),
          // what the managers tell the staff, and each other
          if (_may('notes') || _may('logbook') || _may('reports')) ...[
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: _divided([
                  // a board for the staff: reading every number of it is a report
                  if (_may('reports'))
                    ListTile(
                      key: const ValueKey('contests'),
                      leading: const Icon(Icons.emoji_events_outlined),
                      title: const Text('Contests'),
                      subtitle: Text(_contestsSummary),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _contests == null ? null : _openContests,
                    ),
                  if (_may('notes'))
                    ListTile(
                      key: const ValueKey('shift-notes'),
                      leading: const Icon(Icons.sticky_note_2_outlined),
                      title: const Text('Notes for the shift'),
                      subtitle: const Text('What everybody sees once after signing in: the specials, what is out'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              ShiftNotesScreen(api: widget.api, device: widget.device ?? '', token: widget.token),
                        ),
                      ),
                    ),
                  if (_may('logbook'))
                    ListTile(
                      key: const ValueKey('logbook'),
                      leading: const Icon(Icons.menu_book_outlined),
                      title: const Text("Manager's log"),
                      subtitle: const Text('What happened in a shift, by subject, for the next manager'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              LogbookScreen(api: widget.api, token: widget.token, device: widget.device ?? ''),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ],
          if (_may('time_clock') && !_may(settingsPower)) ...[
            const SizedBox(height: 12),
            Card(child: _hoursRow(context)),
          ],
          if (_may(settingsPower)) ...[
            const SizedBox(height: 12),
            // the staff, who may do what and the hub's keys: what only a manager or an owner ever opens here
            Card(
              child: Column(
                children: _divided([
                  ListTile(
                    key: const ValueKey('staff-list'),
                    leading: const Icon(Icons.badge_outlined),
                    title: const Text('Staff and PINs'),
                    subtitle: Text(_staffListLine, maxLines: 3, overflow: TextOverflow.ellipsis),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _staffList == null ? null : _staffAndPins,
                  ),
                  _pinAutoSwitch(),
                  ListTile(
                    key: const ValueKey('powers'),
                    leading: const Icon(Icons.admin_panel_settings_outlined),
                    title: const Text('Who may do what'),
                    subtitle: Text(_powersLine, maxLines: 3, overflow: TextOverflow.ellipsis),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _powers == null ? null : _whoMayDoWhat,
                  ),
                  ListTile(
                    key: const ValueKey('hub-keys'),
                    leading: const Icon(Icons.key_outlined),
                    title: const Text('Keys and connections'),
                    subtitle: Text(_hubKeysLine, maxLines: 3, overflow: TextOverflow.ellipsis),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _hubKeys == null ? null : _keysAndConnections,
                  ),
                  // what the hub fetches from outside for the Texts screen: nothing shows from an older hub
                  if (_previews != null) ...[_textLinksSwitch(), _textMapsSwitch()],
                ]),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SwitchListTile(
                      key: const ValueKey('coursing-enabled'),
                      value: _enabled,
                      onChanged: (on) => setState(() => _enabled = on),
                      title: const Text('Course the dishes'),
                      subtitle: Text(
                        _enabled
                            ? 'Each dish goes to a course that is held and fired on its own'
                            : 'Every dish is sent together; the order screen shows no courses',
                      ),
                    ),
                    if (_enabled) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                        child: Text(
                          'In the order the kitchen serves them. The star marks where a new dish goes.',
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                      ReorderableListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        itemCount: _rows.length,
                        onReorderItem: _reorder,
                        itemBuilder: (context, i) => _courseRow(context, i),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            key: const ValueKey('course-add'),
                            onPressed: _add,
                            icon: const Icon(Icons.add),
                            label: const Text('Add course'),
                          ),
                        ),
                      ),
                    ],
                    const Divider(height: 13),
                    _seatsSwitch(),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            // what a to-go order is promised, and what it is asked before it is sent
            Card(
              child: Column(
                children: [
                  ListTile(
                    key: const ValueKey('quote-times'),
                    leading: const Icon(Icons.timer_outlined),
                    title: const Text('Quote times'),
                    subtitle: Text(_quotesSummary),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _quoteTimes,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    key: const ValueKey('to-go-question'),
                    leading: const Icon(Icons.shopping_bag_outlined),
                    title: const Text('To-go question'),
                    subtitle: Text(_bagSummary),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _bag == null ? null : _bagQuestion,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    key: const ValueKey('delivery-fee'),
                    leading: const Icon(Icons.delivery_dining_outlined),
                    title: const Text('Delivery fee'),
                    subtitle: Text(_feesSummary),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _fees == null ? null : _deliveryFee,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    key: const ValueKey('live-traffic'),
                    leading: const Icon(Icons.traffic_outlined),
                    title: const Text('Live traffic'),
                    subtitle: Text(_liveSummary),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _live == null ? null : _liveTraffic,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    key: const ValueKey('address-list'),
                    leading: const Icon(Icons.format_list_bulleted),
                    title: const Text('Address list'),
                    subtitle: Text(AddressListDialog.summary(_addressList)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _addressList == null ? null : _addressListSetting,
                  ),
                  if (_shipdayMoves != null) ...[const Divider(height: 1), _shipdaySwitch()],
                  if (_shipdayTells != null) ...[const Divider(height: 1), _shipdayReadySwitch()],
                  if (_shipdayPickup != null) ...[const Divider(height: 1), _shipdayPickupRow()],
                  const Divider(height: 1),
                  ListTile(
                    key: const ValueKey('kitchen-notes'),
                    leading: const Icon(Icons.edit_note_outlined),
                    title: const Text('Kitchen notes'),
                    subtitle: Text(_kitchenNotesSummary),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _kitchenNotes == null ? null : _kitchenNotesList,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    key: const ValueKey('waste-reasons'),
                    leading: const Icon(Icons.delete_sweep_outlined),
                    title: const Text('Waste reasons'),
                    subtitle: Text(_wasteReasonsSummary),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _wasteReasons == null ? null : _wasteReasonsList,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            // what the guest who pays a check earns on it: off until somebody sets a rate
            Card(
              child: ListTile(
                key: const ValueKey('points'),
                leading: const Icon(Icons.stars_outlined),
                title: const Text('Points'),
                subtitle: Text(PointsDialog.summary(_points)),
                trailing: const Icon(Icons.chevron_right),
                onTap: _points == null ? null : _pointsRules,
              ),
            ),
            const SizedBox(height: 12),
            // what a dish may cost to make, as a percent of its price: none until somebody types one
            Card(
              child: ListTile(
                key: const ValueKey('food-cost-aim'),
                leading: const Icon(Icons.percent),
                title: const Text('Food cost to aim for'),
                subtitle: Text(
                  _aim?.summary ?? 'The hub has not answered about a food cost to aim for (an older hub: update it)',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _aim == null ? null : _foodCostAim,
              ),
            ),
            const SizedBox(height: 12),
            // a category may aim for a food cost of its own: the bar, the sushi
            Card(
              child: ListTile(
                key: const ValueKey('food-cost-categories'),
                leading: const Icon(Icons.category_outlined),
                title: const Text('Food cost for each category'),
                subtitle: Text(
                  _aim?.keepsCategories == true
                      ? _aim!.categoriesSummary
                      : 'The hub keeps no food cost for a category (an older hub: update it)',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _aim?.keepsCategories == true ? _foodCostCategories : null,
              ),
            ),
            const SizedBox(height: 12),
            // the floor the map shows: tables and rooms moved, added and taken off (docs/floor-editor.md)
            Card(
              child: ListTile(
                key: const ValueKey('floor-plan'),
                leading: const Icon(Icons.dashboard_customize_outlined),
                title: const Text('Floor plan'),
                subtitle: const Text('Move, size and turn the tables, add and take off tables and rooms'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => FloorEditorScreen(api: widget.api, token: widget.token),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                key: const ValueKey('table-timers'),
                leading: const Icon(Icons.timelapse_outlined),
                title: const Text('Table timers'),
                subtitle: Text(_timersSummary),
                trailing: const Icon(Icons.chevron_right),
                onTap: _timers == null ? null : _tableTimers,
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                key: const ValueKey('kitchen-screens'),
                leading: const Icon(Icons.soup_kitchen_outlined),
                title: const Text('Kitchen screens'),
                subtitle: Text(
                  _kitchenMinutes == null
                      ? 'The hub has not answered about kitchen screens (an older hub: update it)'
                      : '${_kitchenMinutes!.summary}. A device becomes a station\'s screen in its own Settings.',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _kitchenMinutes == null ? null : _kitchenScreens,
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                key: const ValueKey('guest-display'),
                leading: const Icon(Icons.tv_outlined),
                title: const Text('Guest display'),
                subtitle: Text(GuestDisplayDialog.summary(_guestDisplay)),
                trailing: const Icon(Icons.chevron_right),
                onTap: _guestDisplay == null ? null : _guestDisplays,
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: [
                  ListTile(
                    key: const ValueKey('voids'),
                    leading: const Icon(Icons.block_outlined),
                    title: const Text('Voids'),
                    subtitle: Text(_voidsSummary),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _voids == null ? null : _voidRules,
                  ),
                  const Divider(height: 1),
                  _adjustmentsRow(context),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _clockCard(context),
            const SizedBox(height: 12),
            _printersCard(context),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      key: const ValueKey('desk-phones'),
                      leading: const Icon(Icons.phone_in_talk_outlined),
                      title: const Text('Desk phones'),
                      subtitle: Text(_pbxLine),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                      child: Text(
                        'A call taken on a linked phone opens the caller\'s order on that screen, as if the screen had '
                        'taken the call. The device is the name that screen shows under Settings.',
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                    if (_phones.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                        child: Text('No desk phone is linked yet.', style: theme.textTheme.bodyMedium),
                      ),
                    for (var i = 0; i < _phones.length; i++) _phoneRow(context, i),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          key: const ValueKey('desk-add'),
                          onPressed: _addPhone,
                          icon: const Icon(Icons.add),
                          label: const Text('Add phone'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            _facesCard(context),
            const SizedBox(height: 12),
            _handsFreeCard(context),
          ],
        ],
      );
    }
    final ready = _loadError == null && _coursing != null;
    // what was typed is looked for: the results stand where the list was, and the list waits behind them
    final finding = _searching && ready && _find.text.trim().isNotEmpty;
    if (_searching) WidgetsBinding.instance.addPostFrameCallback((_) => _followRows());
    return SaveBarScaffold(
      appBar: AppBar(
        titleSpacing: _searching ? 0 : null,
        title: _searching
            ? SettingSearchBox(
                controller: _find,
                focusNode: _findFocus,
                hint: _may(settingsPower) ? 'Search the settings' : 'Search',
                onChanged: (_) => setState(() {}),
                onSubmitted: () {
                  final found = _found;
                  if (found.isNotEmpty) unawaited(_goTo(found.first));
                },
                onClose: _closeSearch,
              )
            : Text(_may(settingsPower) ? 'Location settings' : 'Location'),
        actions: [
          if (_searching)
            IconButton(
              key: const ValueKey('location-search-close'),
              tooltip: 'Close search',
              icon: const Icon(Icons.close),
              onPressed: _closeSearch,
            )
          else if (ready)
            IconButton(
              key: const ValueKey('location-search'),
              tooltip: _may(settingsPower) ? 'Search the settings' : 'Search',
              icon: const Icon(Icons.search),
              onPressed: _openSearch,
            ),
          const SizedBox(width: 4),
        ],
      ),
      changed: waiting.isNotEmpty,
      onSave: _saving ? null : _save,
      // Back closes the search before it leaves the screen
      onBack: _searching ? _closeSearch : null,
      saveKey: const ValueKey('location-save'),
      waiting: 'Not saved: ${_small(waiting.join(', '))}',
      // (a part put back as it was waits no longer, and what was said about it goes with it)
      problems: [
        for (final problem in _problems)
          if (waiting.contains(problem.about)) problem,
      ],
      unsaved: 'Not saved yet: ${_small(_named(waiting))}.',
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Stack(
            children: [
              // the list stays as it is behind the results: where it was scrolled to, what waits on it
              Offstage(
                offstage: finding,
                child: ExcludeFocus(
                  excluding: finding,
                  child: Spotlight(key: _page, child: body),
                ),
              ),
              if (finding)
                // the results' own scrolling is not the page's: the Save bar goes on following the list
                NotificationListener<ScrollMetricsNotification>(
                  onNotification: (_) => true,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (_) => true,
                    child: SettingResults(
                      typed: _find.text,
                      found: _found,
                      rows: _there,
                      onPick: (entry) => unawaited(_goTo(entry)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// A length no list of settings reaches: with it as what the list keeps built beyond the screen, every
  /// row of the list is built.
  static const _wholeList = ScrollCacheExtent.pixels(1000000);

  /// What came off the checks, with the reports: in the voids' card for a manager, and with the other
  /// reports for someone who reads the reports and does not see the settings.
  Widget _adjustmentsRow(BuildContext context) => ListTile(
    key: const ValueKey('adjustments-report'),
    leading: const Icon(Icons.receipt_long_outlined),
    title: const Text('Voids and comps report'),
    subtitle: const Text('What came off the checks: by reason, by person and by manager'),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AdjustmentsScreen(api: widget.api, token: widget.token),
      ),
    ),
  );

  /// The way to the hours: under the time clock's switches for a manager, by itself for someone who was
  /// handed the hours and not the settings.
  Widget _hoursRow(BuildContext context) => ListTile(
    key: const ValueKey('time-clock-hours'),
    leading: const Icon(Icons.schedule),
    title: const Text('Hours'),
    subtitle: const Text('Who is on the clock, what each person worked, and corrections'),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TimeClockScreen(api: widget.api, token: widget.token, device: widget.device),
      ),
    ),
  );

  /// Auto-confirm, under the staff and their PINs: whether the sign-in pad and every box that asks for a PIN
  /// send it the moment its fourth digit is typed, as an iPhone takes a passcode (on, as the pad always
  /// did), or wait for OK. It waits for Save, and every screen follows once it is saved. A hub older than
  /// the setting keeps none: the screens there send a PIN on its last digit.
  Widget _pinAutoSwitch() {
    final auto = _pinAutoDraft ?? _pinAuto;
    return SwitchListTile(
      key: const ValueKey('pin-auto'),
      value: auto ?? true,
      onChanged: auto == null || _saving ? null : (on) => setState(() => _pinAutoDraft = on),
      secondary: const Icon(Icons.pin_outlined),
      title: const Text('Auto-confirm PINs'),
      subtitle: Text(
        auto == null
            ? 'The hub has not answered about auto-confirm (an older hub: update it)'
            : auto
            ? 'A PIN is taken the moment its fourth digit is typed, with nothing more to tap'
            : 'A PIN waits for OK after its fourth digit',
      ),
    );
  }

  /// Link previews, under the hub's keys (docs/text-inbox.md, "Links in a text"): whether the hub looks at a
  /// link a customer texts and the Texts screen shows what it leads to. To look, the hub fetches the page
  /// the link names, so the site it is on sees the hub's address: a manager who would not have that turns
  /// it off, and a link is then its words only. It waits for Save.
  Widget _textLinksSwitch() {
    final previews = _previewsDraft ?? _previews ?? const TextPreviews();
    return SwitchListTile(
      key: const ValueKey('text-links'),
      value: previews.links,
      onChanged: _saving ? null : (on) => setState(() => _previewsDraft = TextPreviews(links: on, maps: previews.maps)),
      secondary: const Icon(Icons.link),
      title: const Text('Preview links in texts'),
      subtitle: Text(
        previews.links
            ? 'A link a customer texts shows what it leads to: a video, a place, a page. The hub looks it up'
            : 'A link in a text shows as its words only, and the hub looks nothing up',
      ),
    );
  }

  /// Small maps, under the link previews: whether a place a customer shares (a pin from their phone, a maps
  /// link) is drawn as a small map. The map's pieces come from OpenStreetMap, which is told where the place
  /// is and nothing else. Off, a place shows by its name and address. It waits for Save.
  Widget _textMapsSwitch() {
    final previews = _previewsDraft ?? _previews ?? const TextPreviews();
    return SwitchListTile(
      key: const ValueKey('text-maps'),
      value: previews.maps,
      onChanged: _saving
          ? null
          : (on) => setState(() => _previewsDraft = TextPreviews(links: previews.links, maps: on)),
      secondary: const Icon(Icons.map_outlined),
      title: const Text('Maps in texts'),
      subtitle: Text(
        previews.maps
            ? 'A place a customer shares shows on a small map, drawn from OpenStreetMap'
            : 'A place a customer shares shows by its name and address, with no map',
      ),
    );
  }

  /// Whether a table's guests are counted and its dishes rung in on seats, under the courses: the other half
  /// of how a table's order is taken. On as it always was; off for a house that opens a table with no
  /// question and rings every dish in for the table (the owner's words: nothing about the number of guests
  /// or the seats is then asked or shown). It waits for Save. A hub older than the setting counts and has
  /// seats, and no way to turn them off.
  Widget _seatsSwitch() {
    final seats = _seatsDraft ?? _seats;
    return SwitchListTile(
      key: const ValueKey('seats-enabled'),
      value: seats ?? true,
      onChanged: seats == null || _saving ? null : (on) => setState(() => _seatsDraft = on),
      title: const Text('Guests and seats'),
      subtitle: Text(
        seats == null
            ? 'The hub has not answered about the guests and seats (an older hub: update it)'
            : seats
            ? 'Opening a table asks how many guests; each dish is rung in for a seat, or for the whole table'
            : 'A table opens without asking how many guests; its order shows no guest count and no seats',
      ),
    );
  }

  /// Whether what Shipday says of a delivery moves its check (docs/shipday.md, "Shipday moves the check"),
  /// with the rest of what the location says of its deliveries. On to start, as the owner chose; off for a
  /// house that wants Out and Delivered tapped on the POS. It waits for Save. A hub older than it follows
  /// nothing and shows no switch; one without a key for Shipday has nothing to follow, whatever this says.
  Widget _shipdaySwitch() {
    final moves = _shipdayMovesDraft ?? _shipdayMoves ?? true;
    return SwitchListTile(
      key: const ValueKey('shipday-moves'),
      secondary: const Icon(Icons.local_shipping_outlined),
      value: moves,
      onChanged: _saving ? null : (on) => setState(() => _shipdayMovesDraft = on),
      title: const Text('Shipday moves the check'),
      subtitle: Text(
        moves
            ? 'Picked up in Shipday takes a check Out, delivered closes it unless money is due. The POS sends '
                  'no text for it'
            : 'A check stays where it is whatever Shipday says: Out and Delivered are tapped on the POS',
      ),
    );
  }

  /// Whether a delivery's check marked Ready on the POS tells Shipday it is ready for pickup (docs/shipday.md,
  /// "Saying it is ready for pickup"), under the other thing the location says of Shipday. On to start, as
  /// the owner chose; off for a house that tells Shipday by the button alone. It waits for Save. A hub older
  /// than it shows no switch; one without a key for Shipday has nobody to tell, whatever this says.
  Widget _shipdayReadySwitch() {
    final tells = _shipdayTellsDraft ?? _shipdayTells ?? true;
    return SwitchListTile(
      key: const ValueKey('shipday-ready'),
      secondary: const Icon(Icons.shopping_bag_outlined),
      value: tells,
      onChanged: _saving ? null : (on) => setState(() => _shipdayTellsDraft = on),
      title: const Text('Ready tells Shipday'),
      subtitle: Text(
        tells
            ? "A delivery's check marked Ready tells Shipday it is ready for pickup, once. The button on the "
                  "delivery's card under Deliveries stays for the odd one"
            : "Shipday is told a delivery is ready only by Ready for pickup on its card under Deliveries",
      ),
    );
  }

  /// Where Shipday's drivers pick up a delivery the POS sent it (docs/shipday.md, "Sending a POS delivery to
  /// Shipday"): the restaurant's name and address as Shipday is told them, which a tap sets. It says so
  /// where Shipday would be told neither: nothing can be sent then. A hub older than sending shows no row.
  Widget _shipdayPickupRow() {
    final told = _shipdayPickup?.pickup ?? const ShipdayPickup();
    final lacks = told.lacks;
    return ListTile(
      key: const ValueKey('shipday-pickup'),
      leading: const Icon(Icons.storefront_outlined),
      title: const Text('Shipday pickup'),
      subtitle: Text(
        lacks == null
            ? 'A delivery sent to Shipday from the POS is picked up at ${told.words}'
            : 'Shipday needs $lacks before a delivery can be sent to it from the POS',
        style: lacks == null ? null : TextStyle(color: Theme.of(context).colorScheme.error),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: _shipdayPickupSetting,
    );
  }

  /// The time clock: whether the location uses it (off until a manager turns it on), whether a break counts
  /// as time worked, the day the pay week starts on, and the way to the hours. Each waits for Save. A
  /// hub older than the clock has none of it.
  Widget _clockCard(BuildContext context) {
    final clock = _clockDraft ?? _clock;
    void set(ClockSetting next) => setState(() => _clockDraft = next);
    if (clock == null) {
      return const Card(
        child: ListTile(
          key: ValueKey('time-clock-none'),
          leading: Icon(Icons.punch_clock_outlined),
          title: Text('Time clock'),
          subtitle: Text('The hub has not answered about the time clock (an older hub: update it)'),
        ),
      );
    }
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            key: const ValueKey('time-clock-enabled'),
            secondary: const Icon(Icons.punch_clock_outlined),
            value: clock.enabled,
            onChanged: _saving ? null : (on) => set(clock.copyWith(enabled: on)),
            title: const Text('Time clock'),
            subtitle: Text(
              clock.enabled
                  ? 'Staff clock in and out and take breaks with their own PIN: Time clock on the sign-in '
                        'screen, or in the menu once signed in'
                  : 'Off: nobody is asked to clock in',
            ),
          ),
          if (clock.enabled) ...[
            SwitchListTile(
              key: const ValueKey('time-clock-breaks-paid'),
              value: clock.breaksPaid,
              onChanged: _saving ? null : (on) => set(clock.copyWith(breaksPaid: on)),
              title: const Text('Breaks count as time worked'),
              subtitle: Text(
                clock.breaksPaid ? 'A break stays in the hours' : 'Off: a break is taken out of the hours',
              ),
            ),
            // the words and the two days side by side where they fit, the days under the words where they
            // do not (a narrow phone, large type)
            Padding(
              key: const ValueKey('time-clock-week-row'),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    Text('The pay week starts on', style: Theme.of(context).textTheme.bodyLarge),
                    SegmentedButton<String>(
                      key: const ValueKey('time-clock-week'),
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 'mon', label: Text('Monday')),
                        ButtonSegment(value: 'sun', label: Text('Sunday')),
                      ],
                      selected: {clock.weekStarts},
                      onSelectionChanged: _saving ? null : (picked) => set(clock.copyWith(weekStarts: picked.first)),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const Divider(height: 1),
          _hoursRow(context),
        ],
      ),
    );
  }

  /// The printers (on their own screen) and, under them, what the tickets say beyond their dishes: two switches
  /// for what the tickets of one send say about each other, and one for PAID or NOT PAID on a to-go order's
  /// takeout ticket. Each waits for Save. A hub older than a switch does not show it.
  Widget _printersCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final missing = _stations?.missing.isNotEmpty ?? false;
    final words = _ticketWordsDraft ?? _ticketWords;
    void set(TicketWords next) => setState(() => _ticketWordsDraft = next);
    return Card(
      child: Column(
        children: [
          ListTile(
            key: const ValueKey('printers'),
            leading: Icon(
              missing ? Icons.print_disabled_outlined : Icons.print_outlined,
              color: missing ? scheme.error : null,
            ),
            title: const Text('Printers'),
            subtitle: Text(_printersLine),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openPrinters,
          ),
          if (_bill != null) ...[
            const Divider(height: 1),
            ListTile(
              key: const ValueKey('bill'),
              leading: const Icon(Icons.receipt_long_outlined),
              title: const Text('The bill'),
              subtitle: Text(_billLine),
              trailing: const Icon(Icons.chevron_right),
              onTap: _openBill,
            ),
          ],
          if (_ticketSkips case final skips?) ...[
            const Divider(height: 1),
            ListTile(
              key: const ValueKey('ticket-skips'),
              leading: const Icon(Icons.speaker_notes_off_outlined),
              title: const Text('Screens that skip a station'),
              subtitle: Text(ticketSkipsLine(skips, _stations)),
              trailing: const Icon(Icons.chevron_right),
              onTap: _openTicketSkips,
            ),
          ],
          if (words != null) ...[
            const Divider(height: 1),
            SwitchListTile(
              key: const ValueKey('tickets-numbered'),
              value: words.numbered,
              onChanged: _saving ? null : (on) => set(words.copyWith(numbered: on)),
              title: const Text('Number the tickets of one send'),
              subtitle: const Text('"Ticket 2 of 3", when more than one station is cooking'),
            ),
            SwitchListTile(
              key: const ValueKey('tickets-also-at'),
              value: words.alsoAt,
              onChanged: _saving ? null : (on) => set(words.copyWith(alsoAt: on)),
              title: const Text('Name the other stations on each ticket'),
              subtitle: const Text('"Also at: Wok 2, Sushi Bar", so a cook can time a dish against them'),
            ),
            if (words.paid case final paid?)
              SwitchListTile(
                key: const ValueKey('tickets-paid'),
                value: paid,
                onChanged: _saving ? null : (on) => set(words.copyWith(paid: on)),
                title: const Text('Print PAID or NOT PAID on to-go orders'),
                subtitle: const Text("On the takeout station's ticket, with what is still to collect"),
              ),
            if (words.moved case final moved?)
              SwitchListTile(
                key: const ValueKey('tickets-moved'),
                value: moved,
                onChanged: _saving ? null : (on) => set(words.copyWith(moved: on)),
                title: const Text('Tell the kitchen when a table moves'),
                subtitle: const Text('A MOVED slip at each station still cooking for it, with the new table'),
              ),
            if (words.pack case final pack?)
              SwitchListTile(
                key: const ValueKey('tickets-pack'),
                value: pack,
                onChanged: _saving ? null : (on) => set(words.copyWith(pack: on)),
                title: const Text('Print a pack sheet with a catering order'),
                subtitle: const Text(
                  'With its first tickets, where to-go orders are packed: every dish with a box to tick',
                ),
              ),
          ],
        ],
      ),
    );
  }

  /// Face sign-in: the location's switch, how the hub stands, and each staff member's enrollment.
  Widget _facesCard(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canEnroll = widget.camera != null && widget.camera is! NoCamera;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              key: const ValueKey('faces-enabled'),
              value: _faceDraft ?? _faceEnabled,
              onChanged: _faceKnown && !_saving ? (on) => setState(() => _faceDraft = on) : null,
              secondary: const Icon(Icons.face_outlined),
              title: const Text('Sign in by face'),
              subtitle: Text(
                !_faceKnown
                    ? 'The hub has not answered about face sign-in (an older hub: update it)'
                    : _faceStatus?.line ?? 'Loading…',
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(
                'Enroll each person here: they look at this screen\'s camera and turn their head a little, and the hub '
                'keeps five views as templates (numbers, never pictures). The sign-in screen then recognises them; '
                'the PIN always works too. Get each person\'s consent first.'
                '${canEnroll ? '' : ' This screen has no camera: enroll from one that has.'}',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            for (final staff in _staff)
              ListTile(
                key: ValueKey('staff:${staff.staffId}'),
                dense: true,
                leading: CircleAvatar(
                  radius: 16,
                  backgroundColor: staff.enrolled ? scheme.primaryContainer : scheme.surfaceContainerHighest,
                  child: Text(staff.name.isEmpty ? '?' : staff.name[0].toUpperCase()),
                ),
                title: Text(staff.name),
                subtitle: Text(_staffLine(staff)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton.icon(
                      key: ValueKey('enroll:${staff.staffId}'),
                      onPressed: canEnroll && (_faceStatus?.ready ?? false) ? () => _enroll(staff) : null,
                      icon: const Icon(Icons.camera_alt_outlined, size: 18),
                      label: Text(staff.enrolled || staff.stale > 0 ? 'Enroll again' : 'Enroll'),
                    ),
                    if (staff.enrolled || staff.stale > 0)
                      IconButton(
                        key: ValueKey('forget:${staff.staffId}'),
                        tooltip: 'Forget the face',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _forget(staff),
                      ),
                    IconButton(
                      key: ValueKey('tag:${staff.staffId}'),
                      tooltip: staff.hasTag ? 'Another tag' : 'Give a tag',
                      icon: Icon(Icons.nfc, color: staff.hasTag ? scheme.primary : null),
                      onPressed: () => _giveTag(staff),
                    ),
                    if (staff.hasTag)
                      IconButton(
                        key: ValueKey('forget-tag:${staff.staffId}'),
                        tooltip: 'Forget the tag',
                        icon: const Icon(Icons.nfc_outlined),
                        onPressed: () => _forgetTag(staff),
                      ),
                  ],
                ),
              ),
            if (_faceMessage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                child: Text(_faceMessage!, style: TextStyle(color: scheme.error)),
              ),
          ],
        ),
      ),
    );
  }

  /// Hands-free switching: whether a face or tag seen while someone is signed in makes the screen theirs,
  /// and how long the camera may miss the signed-in person before the screen signs them out.
  Widget _handsFreeCard(BuildContext context) {
    final setting = _handsFreeDraft ?? _handsFree;
    void set(HandsFree next) => setState(() => _handsFreeDraft = next);
    const aways = [
      (0, 'Never'),
      (30, '30 seconds'),
      (60, '1 minute'),
      (120, '2 minutes'),
      (300, '5 minutes'),
      (600, '10 minutes'),
    ];
    final away = setting?.awaySeconds ?? 60;
    final choices = aways.any((a) => a.$1 == away) ? aways : [...aways, (away, '$away seconds')];
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              key: const ValueKey('hands-free-switch'),
              value: setting?.switching ?? true,
              onChanged: setting == null || _saving ? null : (on) => set(setting.copyWith(switching: on)),
              secondary: const Icon(Icons.swap_horiz),
              title: const Text('Switch to whoever steps up'),
              subtitle: Text(
                setting == null
                    ? 'The hub has not answered about hands-free switching (an older hub: update it)'
                    : 'A face the camera knows, or a tag held to the reader, makes the screen that person\'s at once; '
                          'an open order stays open and each dish they add is theirs. Off: only the sign-in screen '
                          'signs people in.',
              ),
            ),
            ListTile(
              key: const ValueKey('hands-free-away-row'),
              leading: const Icon(Icons.timer_outlined),
              title: const Text('Sign out when the camera has not seen the person for'),
              subtitle: const Text(
                'Once the camera has recognised the person at the screen; someone it does not know (not enrolled, '
                'or the switch off) stays until they sign out.',
              ),
              trailing: DropdownButton<int>(
                key: const ValueKey('hands-free-away'),
                value: away,
                onChanged: setting == null || _saving
                    ? null
                    : (seconds) {
                        if (seconds != null) set(setting.copyWith(awaySeconds: seconds));
                      },
                items: [for (final (seconds, label) in choices) DropdownMenuItem(value: seconds, child: Text(label))],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A course: the handle to move it, its name, the star for the default, and the bin.
  Widget _courseRow(BuildContext context, int i) {
    final row = _rows[i];
    final scheme = Theme.of(context).colorScheme;
    final isDefault = row.key == _defaultKey;
    return Padding(
      key: ValueKey('course:${row.key}'),
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 2),
      child: Row(
        children: [
          ReorderableDragStartListener(
            index: i,
            child: Padding(
              key: ValueKey('course-handle:${row.key}'),
              padding: const EdgeInsets.all(10),
              child: Icon(Icons.drag_handle, color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: TextField(
              key: ValueKey('course-name:${row.key}'),
              controller: row.controller,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(isDense: true, hintText: 'Course name'),
            ),
          ),
          IconButton(
            key: ValueKey('course-default:${row.key}'),
            tooltip: 'Where a new dish goes',
            icon: Icon(isDefault ? Icons.star : Icons.star_border, color: isDefault ? scheme.primary : null),
            onPressed: () => setState(() => _defaultKey = row.key),
          ),
          IconButton(
            key: ValueKey('course-delete:${row.key}'),
            tooltip: 'Remove',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _remove(row),
          ),
        ],
      ),
    );
  }

  /// A desk phone: its extension, picked from the PBX's (typed when the hub lists none, or after "Other"),
  /// the screen it is linked to, picked from the ones the hub knows with this one first (or typed after
  /// "Other"), and the bin.
  Widget _phoneRow(BuildContext context, int i) {
    final phone = _phones[i];
    return Padding(
      key: ValueKey('desk-phone:${phone.key}'),
      padding: const EdgeInsets.fromLTRB(16, 2, 8, 2),
      child: Row(
        children: [
          SizedBox(
            width: 136,
            child: _extensions.isEmpty || phone.extensionTyped
                ? TextField(
                    key: ValueKey('desk-ext:$i'),
                    controller: phone.extension,
                    focusNode: phone.extensionFocus,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: 'Extension',
                      hintText: '200',
                      suffixIcon: _extensions.isEmpty
                          ? null
                          : _backToList(ValueKey('desk-ext-list:$i'), () => phone.extensionTyped = false),
                    ),
                  )
                : _pullDown(
                    key: ValueKey('desk-ext-pick:$i'),
                    label: 'Extension',
                    controller: phone.extension,
                    items: _extensionItems(phone.extension.text.trim()),
                    onOther: () => phone.extensionTyped = true,
                    typing: phone.extensionFocus,
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: phone.deviceTyped
                ? TextField(
                    key: ValueKey('desk-dev:$i'),
                    controller: phone.device,
                    focusNode: phone.deviceFocus,
                    autocorrect: false,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: 'Device',
                      hintText: 'tab1',
                      suffixIcon: _backToList(ValueKey('desk-dev-list:$i'), () => phone.deviceTyped = false),
                    ),
                  )
                : _pullDown(
                    key: ValueKey('desk-dev-pick:$i'),
                    label: 'Device',
                    controller: phone.device,
                    items: _deviceItems(phone.device.text.trim()),
                    onOther: () => phone.deviceTyped = true,
                    typing: phone.deviceFocus,
                  ),
          ),
          IconButton(
            key: ValueKey('desk-delete:$i'),
            tooltip: 'Remove',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _removePhone(phone),
          ),
        ],
      ),
    );
  }

  /// The value of the "Other…" entry at the end of each list; nothing a manager types can be it.
  static const _other = '\u0000other';

  /// A list to pick from, in the frame of a field: the pick goes to [controller] (whose text is the current
  /// pick, or nothing yet), and "Other…" at the end calls [onOther] with the text cleared, for typing: the
  /// field that takes the list's place gets the focus ([typing]) as soon as it is there, so one just types,
  /// and a touch screen brings up its keyboard.
  Widget _pullDown({
    required Key key,
    required String label,
    required TextEditingController controller,
    required List<(String, String)> items,
    required VoidCallback onOther,
    required FocusNode typing,
  }) {
    final current = controller.text.trim();
    return InputDecorator(
      decoration: InputDecoration(isDense: true, labelText: label),
      isEmpty: current.isEmpty,
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          key: key,
          value: current.isEmpty ? null : current,
          isExpanded: true,
          isDense: true,
          items: [
            for (final (value, shown) in items)
              DropdownMenuItem(
                value: value,
                child: Text(shown, overflow: TextOverflow.ellipsis),
              ),
            const DropdownMenuItem(value: _other, child: Text('Other…')),
          ],
          onChanged: (picked) => setState(() {
            if (picked == _other) {
              controller.clear();
              onOther();
              WidgetsBinding.instance.addPostFrameCallback((_) => typing.requestFocus());
            } else if (picked != null) {
              controller.text = picked;
            }
          }),
        ),
      ),
    );
  }

  /// Back from typing to the list (the typed text stays as the pick).
  Widget _backToList(Key key, VoidCallback back) => IconButton(
    key: key,
    tooltip: 'Pick from the list',
    icon: const Icon(Icons.arrow_drop_down),
    onPressed: () => setState(back),
  );

  /// The PBX's extensions, lowest first, an offline one marked, with [current] among them even when the PBX
  /// does not list it (it was typed, or the PBX has changed).
  List<(String, String)> _extensionItems(String current) {
    final known = {for (final ext in _extensions) ext.extension: ext.online};
    final numbers = [...known.keys, if (current.isNotEmpty && !known.containsKey(current)) current]
      ..sort((a, b) => (int.tryParse(a) ?? 1 << 30).compareTo(int.tryParse(b) ?? 1 << 30));
    return [for (final number in numbers) (number, known[number] == false ? '$number (offline)' : number)];
  }

  /// The screens: this one first, marked, then the ones the hub has heard from by name, with [current] among
  /// them even when the hub has not heard from it.
  List<(String, String)> _deviceItems(String current) {
    final here = widget.device?.trim() ?? '';
    final others = <String>{
      for (final device in _devices)
        if (device.toLowerCase() != here.toLowerCase()) device,
      if (current.isNotEmpty && current != here) current,
    }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return [if (here.isNotEmpty) (here, '$here (this device)'), for (final device in others) (device, device)];
  }
}
