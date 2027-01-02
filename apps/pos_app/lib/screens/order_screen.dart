import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../allergies.dart';
import '../api.dart';
import '../bag.dart';
import '../bags.dart';
import '../call_player.dart';
import '../calls.dart';
import '../check_order.dart';
import '../clock.dart';
import '../coursing.dart';
import '../customers.dart';
import '../delivery_fee.dart';
import '../dish_names.dart';
import '../kitchen_word.dart';
import '../line_ops.dart';
import '../order_fields.dart';
import '../order_ops.dart';
import '../live.dart';
import '../local_order.dart';
import '../menu.dart';
import '../outbox.dart';
import '../phone.dart';
import '../roster.dart' show shortName;
import '../texts.dart';
import '../points.dart';
import '../photos.dart';
import '../pricing.dart';
import '../printers.dart';
import '../seated.dart';
import '../session.dart';
import '../shipday.dart';
import '../floor.dart';
import '../moves.dart';
import '../not_added.dart';
import '../online_orders.dart';
import '../split.dart';
import '../reservations.dart' show Booking;
import '../rounds.dart';
import '../takeout.dart';
import '../to_go_stages.dart';
import '../voids.dart';
import 'allergy_dialog.dart';
import 'bag_labels_dialog.dart';
import 'bag_sheet.dart';
import 'bar_note.dart';
import 'bonus_due.dart';
import 'calls_sheet.dart';
import 'change_box.dart';
import 'check_history_screen.dart';
import 'check_list.dart';
import 'close_box.dart';
import 'comp_menu.dart';
import 'compact.dart';
import 'contact_strip.dart';
import 'discount_sheet.dart';
import 'expressive.dart';
import 'guest_number_dialog.dart';
import 'guest_tag_mark.dart';
import 'landed.dart';
import 'lot_comp_dialog.dart';
import 'menu_editor.dart' show ManagerPinDialog;
import 'menu_panel.dart';
import 'not_read.dart';
import 'one_line.dart';
import 'one_tap.dart';
import 'online_strip.dart';
import 'order_details.dart';
import 'pay_dialog.dart';
import 'ready_mark.dart';
import 'room_to_type.dart';
import 'round_sheet.dart';
import 'say.dart';
import 'seat_sheet.dart';
import 'sheet.dart';
import 'spend_points_dialog.dart';
import 'split_screen.dart';
import 'status_bar.dart';
import 'table_moves.dart';
import 'tax_exempt_dialog.dart';
import 'texts_screen.dart';
import 'theme.dart';
import 'unbroken_text.dart';
import 'void_dialog.dart';

part 'order/state.dart';
part 'order/sending.dart';
part 'order/quote.dart';
part 'order/customer.dart';
part 'order/allergies.dart';
part 'order/bags.dart';
part 'order/adjustments.dart';
part 'order/kitchen.dart';
part 'order/lines.dart';
part 'order/lot.dart';
part 'order/rounds.dart';
part 'order/papers.dart';
part 'order/check.dart';
part 'order/to_go.dart';
part 'order/closing.dart';
part 'order/details.dart';
part 'order/exit.dart';
part 'order/opening.dart';
part 'order/reading.dart';
part 'order/view.dart';
part 'order/bar.dart';
part 'order/seat_course_bar.dart';
part 'order/strips.dart';
part 'order/customer_strip.dart';
part 'order/ticket_panel.dart';
part 'order/ticket_lines.dart';
part 'order/ticket_foot.dart';
part 'order/dialogs.dart';

/// What the order screen closes with when "Seat at a table" was tapped on a bar tab: the tab as this screen
/// had it. The list of checks takes it from there: the floor map comes up, and the next table tapped is
/// where the party sits down. [thenSignOut] says this device goes back to sign-in after sending and drinks
/// were sent from here, so the person is signed out once the tab is seated rather than on the way there.
class SeatTab {
  const SeatTab(this.order, {this.thenSignOut = false});

  final Order order;
  final bool thenSignOut;
}

/// What the order screen is left with when the hub did not open its new check because the table has one
/// already (another screen opened it since this one read its map): the id of the check the table has. The
/// home screen shows that one in its place (docs/one-tap-one-check.md).
class TableTaken {
  const TableTaken(this.orderId);

  final String orderId;
}

/// One order: its check as the backend prices it, and the menu whose taps append to it.
class OrderScreen extends StatefulWidget {
  const OrderScreen({
    super.key,
    required this.api,
    required this.outbox,
    required this.photos,
    required this.orderId,
    this.coursing = Coursing.defaults,
    this.known,
    this.seats = true,
    this.staffName,
    this.session,
    this.phone,
    this.now,
    this.callPlayer,
    this.opening,
    this.quotes,
    this.onStarted,
  });

  final PosApi api;
  final Outbox outbox;
  final PhotoQueue photos;
  final String orderId;

  /// A to-go order or a bar tab that opens with nothing asked first (docs/order-details.md): the fields it
  /// is opened with once something is put on it. Until then no hub and no outbox has it: an order that is
  /// left with nothing rung in and nothing said of its customer never was one, and took no number. Null
  /// for an order that exists.
  final Changed? opening;

  /// The quote times as whoever opened the order read them, so a new order is quoted from its first
  /// moment; the screen reads them itself otherwise.
  final Quotes? quotes;

  /// The order was opened: its `create` is on its way ([opening]).
  final VoidCallback? onStarted;

  /// What plays a recorded call (docs/call-recordings.md): the device's speaker, unless a test stands in.
  final CallPlayer Function()? callPlayer;

  /// What time it is, for how long ago a dish was sent; the device's own clock unless a test names one.
  /// It is the clock that stamps what this screen sends and the one in the corner of the device, so "sent
  /// 6:42 PM, 23 min ago" adds up with what the server sees.
  final int Function()? now;

  /// The terminal's phone, when it is one, for the status icon.
  final PhoneClient? phone;

  /// The location's coursing: whether dishes are coursed, the courses by name, where a new dish goes. It
  /// is for a table's check alone: a to-go order and a bar tab are never coursed (`Order.isCoursed`).
  final Coursing coursing;

  /// What whoever opens the check already has of it: the check as the list of checks last gave it, which says
  /// everything but what its dishes cost and how they were chosen. The screen opens with it while the check is
  /// read, so that its name, its buttons and the bar over the menu stand from the first frame where they will stay
  /// (docs/nothing-shifts.md, "How a screen opens"). Null for a check that is on no list here.
  final Order? known;

  /// Whether a table's guests are counted and it has seats here (the location's **Guests and seats**,
  /// docs/location-settings.md). Off, the bar offers no seats and shows no count of the guests, and every
  /// dish is rung in for the table. A dish that is on a seat all the same (rung in before the switch) keeps
  /// saying so.
  final bool seats;

  /// Who is signed in, named on each dish they add and each discount they apply. [session] says who it is now:
  /// a hands-free switch changes the person under an open order, and every dish added from then on is theirs;
  /// [staffName] stands in for a screen without a session.
  final String? staffName;
  final Session? session;

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

/// The order screen's start and end: what it listens to and what it reads first. The rest of it is in
/// `order/`, a file for each thing the screen does, each a mixin on [_OrderCore] (`order/state.dart`), which
/// holds what more than one of them reads; the widgets it is drawn with are in files of their own there too.
/// Nothing but the start and the end is written here (test/screens_shape_test.dart).
class _OrderScreenState extends _OrderCore
    with
        _OrderSending,
        _OrderQuote,
        _OrderCustomer,
        _OrderAllergies,
        _OrderBags,
        _OrderAdjustments,
        _OrderKitchen,
        _OrderLines,
        _OrderLot,
        _OrderRounds,
        _OrderPapers,
        _OrderCheck,
        _OrderToGo,
        _OrderOpening,
        _OrderReading,
        _OrderClosing,
        _OrderDetails,
        _OrderExit,
        _OrderView {
  Timer? _timer;
  StreamSubscription<LiveChange>? _live;
  int _ticks = 0; // of the timer: the table's guests are asked for again every fifteenth

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_poll.due()) _refresh();
      // a party sat down on this check, or a guest's tags changed, where the hub cannot tell: asked now and then
      if (++_ticks % 15 == 0) unawaited(_readTable());
      // a dish that has waited too long to still be at the pass leaves the bar's "Ready" by itself
      if (_readyShown != _readyLines(_order).length) setState(() {});
      // an order nothing is written of yet is quoted from this minute: the time in its title moves with it
      if (_opening != null && DateTime.now().minute != _quotedAt) setState(() => _quotedAt = DateTime.now().minute);
    });
    _live = widget.api.live.changes.listen((change) {
      if (change.touches(widget.orderId)) _reader();
      // a party sat down or was put back, or a guest's tags changed: this check may say other tags now
      if (change.everything || change.reservations || change.waitlist) unawaited(_readTable());
      // the phone server has a new recording: the call that just ended may be this order's
      final order = _order;
      if (order != null && (change.calls || change.everything)) unawaited(_readCalls(order, again: true));
      // the customer wrote, or somebody read what they wrote: the Text button says so
      if (order != null && (change.texts || change.everything)) unawaited(_readTexts(order, again: true));
    });
    widget.outbox.addListener(_onOutbox);
    // the hub's word that this check's table has one already came before this screen was listening
    if (widget.outbox.tableHas(widget.orderId) != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onOutbox());
    }
    // a guest display linked to this screen shows this order from now on (docs/guest-display.md)
    widget.api.showing.open(widget.orderId);
    // An outage that is known already is not waited out before a check read earlier shows: this device's
    // copy stands from the first frame, and the hub is asked behind it (docs/through-an-outage.md).
    final link = widget.api.connection.value;
    if (link.endpoint == null && link.error != null) {
      _takeCopy(link.error!);
      unawaited(_readMenus()); // (from this device's own copy too)
    }
    _allergens = widget.api.allergensHeld;
    _waitForLines();
    _refresh();
    unawaited(_allOf([_readAllergens()]));
    final fresh = _order; // a to-go order opened here a moment ago: no hub has it yet
    if (fresh != null) unawaited(_readTerms(fresh));
    // a party seated a moment ago: its check is open at once
    if (fresh != null && !_tableAsked) unawaited(_readTable());
    // (an order nothing is written of yet is never read from a hub, which would ask for it)
    if (fresh != null && _opening != null && fresh.isTakeout) unawaited(_bagQuestion());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _waiting?.cancel();
    unawaited(_live?.cancel());
    _reader.cancel();
    widget.outbox.removeListener(_onOutbox);
    // taken off the screen without being left (nobody tapped back): what was said of a new order is kept
    if (_opening case final opening? when _worthKeeping(opening)) {
      unawaited(widget.outbox.addAll(widget.orderId, [createOp(_opened(opening))]));
    }
    widget.api.showing.close(widget.orderId);
    _changes.dispose();
    super.dispose();
  }
}
