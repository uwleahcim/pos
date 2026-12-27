import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../call_screen.dart';
import '../camera.dart';
import '../coursing.dart';
import '../customers.dart';
import '../deliveries.dart';
import '../desk_phone_watcher.dart';
import '../floor.dart';
import '../hub_finder.dart';
import '../kitchen_bell.dart';
import '../live.dart';
import '../local_order.dart';
import '../moves.dart';
import '../order_fields.dart';
import '../order_ops.dart';
import '../online_orders.dart';
import '../outbox.dart';
import '../phone.dart';
import '../photos.dart';
import '../powers.dart';
import '../print_relay.dart';
import '../push.dart';
import '../roster.dart';
import '../session.dart';
import '../setting_search.dart';
import '../shift_notes.dart';
import '../shipday.dart';
import '../staff_list.dart' show roleName;
import '../stale_read.dart';
import '../switching.dart';
import '../tags.dart';
import '../settings.dart';
import '../check_search.dart';
import '../takeout.dart';
import '../texts.dart';
import '../to_go_stages.dart';
import '../reservations.dart';
import '../waitlist.dart';
import 'bar_note.dart';
import 'booked_mark.dart';
import 'booked_table_dialog.dart';
import 'booking_dialog.dart';
import 'check_search_bar.dart';
import 'compact.dart';
import 'contests_screen.dart';
import 'deliveries_screen.dart';
import 'display_dialog.dart';
import 'driver_picker.dart';
import 'expressive.dart';
import 'floor_view.dart';
import 'guests_screen.dart';
import 'hand_over.dart';
import 'home_bar.dart';
import 'location_settings_screen.dart';
import 'menu_editor.dart';
import 'middle_words.dart';
import 'not_read.dart';
import 'one_of_each.dart';
import 'online_orders_screen.dart';
import 'order_details.dart' show BookForCaller;
import 'order_screen.dart';
import 'orders_ahead_screen.dart';
import 'reports_hub_screen.dart';
import 'room_to_type.dart';
import 'row_card.dart';
import 'rush.dart';
import 'say.dart';
import 'server_picker.dart';
import 'shift_notes_dialog.dart';
import 'shift_notes_screen.dart';
import 'settings_screen.dart';
import 'status_bar.dart';
import 'texts_screen.dart';
import 'table_moves.dart';
import 'theme.dart';
import 'time_clock_card.dart';
import 'today_screen.dart';
import 'turn_dialog.dart';
import 'waste_screen.dart';
import 'to_go_chips.dart';
import 'reservations_screen.dart';
import 'waitlist_screen.dart';

part 'orders/state.dart';
part 'orders/roster.dart';
part 'orders/reads.dart';
part 'orders/booking.dart';
part 'orders/checks.dart';
part 'orders/calls.dart';
part 'orders/finding.dart';
part 'orders/seating.dart';
part 'orders/tables.dart';
part 'orders/ways_out.dart';
part 'orders/check_row.dart';
part 'orders/view.dart';
part 'orders/guests_dialog.dart';

/// The home screen: the floor map (tap a table to seat it or open its check), or the list of open checks.
/// Both refresh every two seconds; a later slice replaces polling with a push.
class OrdersScreen extends StatefulWidget {
  const OrdersScreen({
    super.key,
    required this.api,
    required this.outbox,
    required this.settings,
    required this.session,
    required this.camera,
    required this.photos,
    this.relay,
    this.phone,
    this.deskPhones,
    this.push,
    this.callScreen,
    this.tags,
    this.bell,
    this.finder,
  });

  final PosApi api;
  final Outbox outbox;
  final Settings settings;
  final Session session;
  final EventCamera camera;
  final PhotoQueue photos;
  final PrintRelay? relay;
  final PushRegistrar? push;
  final CallScreen? callScreen;

  /// A kitchen screen's chime, for the device's Settings to play.
  final KitchenBell? bell;

  /// Looks for hubs on the network, for the device's Settings to offer (docs/finding-hubs.md).
  final HubFinder? finder;

  /// This terminal's tag reader, which a manager enrolls tags with in Location settings.
  final TagReader? tags;

  /// The terminal's phone, when it is one: a caller on the line, or just off it, goes into a to-go order.
  final PhoneClient? phone;

  /// The desk phones linked to this device: a call taken on one opens the caller's order here, as if this
  /// terminal had picked up.
  final DeskPhoneWatcher? deskPhones;

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

/// The home screen's start and end: what it listens to and when it reads. The rest of it is in
/// `orders/`, a file for each thing the screen does, each a mixin on [_OrdersCore] (`orders/state.dart`),
/// which holds what more than one of them reads. A new way out of this screen goes into
/// `orders/ways_out.dart` and gets its line in `build` (`orders/view.dart`); nothing but the start and the
/// end is written here (test/screens_shape_test.dart).
class _OrdersScreenState extends _OrdersCore
    with
        _OrdersRoster,
        _OrdersReads,
        _OrdersBooking,
        _OrdersChecks,
        _OrdersCalls,
        _OrdersFinding,
        _OrdersSeating,
        _OrdersTables,
        _OrdersWaysOut,
        _OrdersCheckRow,
        _OrdersView {
  String _opensOn = Settings.floorMap;
  String? _staffId; // who was last signed in on this screen
  Timer? _timer;
  StreamSubscription<LiveChange>? _live;
  int _onlineTicks = 0; // of this screen's two-second timer since it was last due by itself

  @override
  void initState() {
    super.initState();
    _opensOn = widget.settings.opensOn;
    _floor = widget.settings.opensOnFloor;
    _staffId = widget.session.staff?.staffId;
    _notesFor = _staffId;
    // The bar's buttons and their marks follow from what the hub says (is there a waitlist, who drives, is
    // the kitchen busy). Somebody who has just signed in is reaching for one of them: they stand from the
    // first frame as the last person at this screen had them, and every one is read again at once, so
    // nothing pops in beside the button a finger is on its way to (docs/nothing-shifts.md).
    _quotes = widget.api.quotesHeld;
    // The list of checks too: it used to stand empty, saying that no checks are open, until the hub
    // answered, and the rows then took the place of those words at every sign-in.
    if (widget.api.ordersHeld(status: 'open') case final held?) {
      _orders = held;
      _ordersRead = true;
    }
    _wait = widget.api.waitlistHeld;
    _book = widget.api.reservationsHeld;
    _shipday = widget.api.shipdayHeld;
    if (alwaysRoles.contains(widget.session.staff?.role)) _online = widget.api.onlineStatusHeld;
    final staff = widget.api.staffHeld;
    if (staff != null) {
      _roster = staff;
      _rosterAsked = true;
    }
    _rosterRead = _readRoster();
    _orderRequests = widget.phone?.orderRequests ?? 0;
    _answers = widget.phone?.answers ?? 0;
    _deskCalls = widget.deskPhones?.calls ?? 0;
    // Under an open check nobody sees the list: it stops asking, and reads again the moment it is back.
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      // the online orders are read again every half minute, told or not
      if (++_onlineTicks >= 15) {
        _onlineTicks = 0;
        _onlineStale.mark();
        if (_inFront) unawaited(_readOnline());
      }
      if (_inFront && _poll.due()) unawaited(_reader.now(must: false));
    });
    _live = widget.api.live.changes.listen((change) {
      if (change.settings || change.everything) _quotesStale.mark();
      if (change.notes || change.everything) _notesStale.mark();
      if (change.waitlist || change.everything) _waitStale.mark();
      if (change.reservations || change.everything) _bookStale.mark();
      if (change.online || change.everything) _onlineStale.mark();
      if (change.texts || change.everything) _textsStale.mark();
      if (change.shipday || change.everything) _shipdayStale.mark();
      // a party seated from the book or the waitlist, or put back: its check says whose it is
      if (_inFront && (change.anyOrder || change.reservations || change.waitlist)) _reader();
      if (_inFront && change.notes) unawaited(_readNotes());
      if (_inFront && change.waitlist) unawaited(_readWait());
      if (_inFront && change.reservations) unawaited(_readBook());
      if (_inFront && change.online) unawaited(_readOnline());
      if (_inFront && change.texts) unawaited(_readTexts());
      if (_inFront && change.shipday) unawaited(_readShipday());
    });
    widget.outbox.addListener(_onOutbox);
    widget.settings.addListener(_onOpensOn);
    widget.session.addListener(_onOpensOn);
    widget.session.addListener(_onNotesSession);
    widget.phone?.addListener(_onPhone);
    widget.deskPhones?.addListener(_onDeskPhone);
    // A desk phone picked up just before someone signed in: its call is still waiting, if it is fresh.
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeDeskCall());
    _refresh();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final inFront = ModalRoute.isCurrentOf(context) ?? true;
    if (inFront && !_inFront) _refresh();
    _inFront = inFront;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _clock?.cancel();
    _find.dispose();
    _findFocus.dispose();
    unawaited(_live?.cancel());
    _reader.cancel();
    widget.outbox.removeListener(_onOutbox);
    widget.settings.removeListener(_onOpensOn);
    widget.session.removeListener(_onOpensOn);
    widget.session.removeListener(_onNotesSession);
    widget.phone?.removeListener(_onPhone);
    widget.deskPhones?.removeListener(_onDeskPhone);
    super.dispose();
  }

  /// What waits to be sent changed. Under an open check nobody sees this screen, and every dish rung in
  /// there used to build it again; it is built when it comes back to the front ([didChangeDependencies]).
  void _onOutbox() {
    if (mounted && _inFront) setState(() {});
  }

  /// The device was given another screen to open on, or another person took this screen over (a hands-free
  /// switch, or signing in on a locked screen): it shows what the device opens on. The same person coming
  /// back to a locked screen finds it as they left it, and a lock by itself changes nothing.
  void _onOpensOn() {
    if (!mounted) return;
    final opensOn = widget.settings.opensOn;
    final staffId = widget.session.staff?.staffId;
    final another = staffId != null && staffId != _staffId;
    if (staffId != null) _staffId = staffId;
    if (opensOn == _opensOn && !another) return;
    _opensOn = opensOn;
    final floor = widget.settings.opensOnFloor;
    if (floor == _floor) return;
    setState(() {
      _floor = floor;
      _moving = null; // a table is moved on the map: leaving it leaves the move
      _seating = null; // and so is a tab seated there
      _seatingParty = null; // and a party off the waitlist or out of the reservation book
    });
  }
}
