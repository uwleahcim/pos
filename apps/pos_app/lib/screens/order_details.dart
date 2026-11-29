import 'dart:async';

import 'package:flutter/material.dart';

import '../address_list.dart';
import '../api.dart';
import '../customers.dart';
import '../delivery_fee.dart';
import '../points.dart';
import '../reservations.dart';
import '../takeout.dart';
import 'compact.dart';
import 'event_fields.dart';
import 'fee_lookup.dart';
import 'guest_tag_mark.dart';
import 'theme.dart';

/// How a to-go order leaves as its details were changed on the order: what its event needs (on any other
/// order, whether it is picked up or delivered, where to and the note for the driver), and the delivery fee
/// picked ([FeePick]) when that changed: null leaves the order's fee as it is. With a fee comes what the map
/// said of the address ([Measured]), when the hub was asked; and the drive as the roads are right now
/// ([DriveNow]), where the details asked for it.
typedef Leaving = ({EventDetails event, String? fee, Measured? measured, DriveNow? drive});

/// "Book a table" on a to-go order by phone (docs/reservations.md): what the order screen closes with when
/// the caller wants a table and not food, the name and the number the order had, for the reservation form.
class BookForCaller {
  const BookForCaller(this.name, this.phone);

  final String name;
  final String phone;
}

/// The details of a to-go order or a bar tab, on the order itself (docs/order-details.md): nothing is asked
/// before the order opens, and everything that was once asked first can be said here at any time while the
/// check is open, at the end of the call, when the customer comes for the food, or the next day.
///
/// One line over the check and the menu holds the **name** and, on a to-go order, the **phone number**; the
/// name may stay empty. What is typed is kept when the box is left, when Enter is pressed, and before
/// anything else is written on the order ([OrderDetailsState.flush]).
///
/// A phone has no room to give two boxes that are mostly left alone (Mike, 2026-11-29: "for mobile
/// displays that don't have a lot of room, have relevant fields be hidden or just barely readable/visible
/// and expand and editable when clicked on"). There the line is one slim row of small type that says the
/// name and the number as they stand, or faintly what goes there; a tap on either opens the boxes with the
/// cursor in that one, and they fold away again when they are left.
///
/// The arrow at the end of the line opens the rest of a to-go order's details under it, over the menu and
/// without closing it off: the customer's **email address** where the hub keeps one (Mike, 2026-11-29:
/// "for additional field allow email"; nothing is sent to it yet, and it prints nowhere), the channel and
/// the language for texts, **Pickup** or **Delivery** with the
/// address in its parts, the note for the driver and the fee (docs/delivery.md), **For later** with its day
/// and time, and on a catering order what its event needs (docs/catering.md). Each is kept as it is said.
///
/// The number in the box is looked up as a customer: the name from their orders fills an empty name box, a
/// line says how often they ordered, the note kept about them can be read and changed, and each of their
/// latest orders has **Same again**, which puts those dishes on this order. A number that has tables
/// booked lists them, and while the order is by phone and nothing is rung in **Book a table** leaves the
/// order for the reservation form.
///
/// A bar tab has its name alone.
class OrderDetails extends StatefulWidget {
  const OrderDetails({
    super.key,
    required this.order,
    required this.api,
    required this.onFields,
    required this.child,
    this.onLeaving,
    this.quotes = const Quotes(),
    this.fees,
    this.fresh = false,
    this.live = false,
    this.readyAt,
    this.by,
    this.onAgain,
    this.onBook,
    this.onBooking,
    this.onCustomer,
  });

  /// The order as it stands on the screen.
  final Order order;
  final PosApi api;

  /// The check and the menu: the details stand over them, and what opens under the arrow lies over their top.
  final Widget child;

  /// Writes fields on the order: the name, the number, the channel, the language, and whether the customer
  /// named its time (`for_later`, `promised_at`). [auto] names the ones nobody said: the name the hub knows
  /// the number by went into a box nobody typed in.
  final void Function(Map<String, dynamic> fields, {Set<String> auto}) onFields;

  /// Writes how the order leaves; null on a bar tab.
  final void Function(Leaving leaving)? onLeaving;

  final Quotes quotes;

  /// What a delivery costs here; null where no fee is charged, or the hub has not said.
  final DeliveryFees? fees;

  /// No hub has the order yet: it is quoted as a new order is, by what its details say now.
  final bool fresh;

  /// An order the hub has that would be promised by the roads as they are if it became a delivery
  /// (docs/delivery.md, "Live traffic").
  final bool live;

  /// When the order will be ready as the screen works it out; null while it has no time.
  final int? readyAt;

  /// Who is at the screen: kept with a note they write about the customer.
  final String? by;

  /// "Same again" on a past order: its dishes go on this one.
  final void Function(String orderId)? onAgain;

  /// "Book a table"; null hides it.
  final void Function(BookForCaller who)? onBook;

  /// A table the number has booked was tapped.
  final void Function(Booking booking)? onBooking;

  /// The note about the customer was kept: whoever shows it reads it again.
  final VoidCallback? onCustomer;

  /// The longest name a bar tab takes: a line of a ticket in big letters.
  static const tabNameMax = 24;

  @override
  State<OrderDetails> createState() => OrderDetailsState();
}

class OrderDetailsState extends State<OrderDetails> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _nameFocus = FocusNode();
  final _phoneFocus = FocusNode();
  bool _editing = false; // on a phone: the slim line was tapped, and is the boxes until they are left
  bool _nameDirty = false, _phoneDirty = false;
  bool _nameAuto = false; // the name in the box is the hub's, and nobody typed over it
  final _email = TextEditingController();
  bool _emailDirty = false, _emailAuto = false;
  String? _emailSent;
  String _emailFilled = ''; // the address the details themselves put in the box: the customer's from before
  String? _nameSent, _phoneSent; // what was written and the order does not say yet
  bool _open = false; // the rest of the details, under the arrow

  // the customer at the number
  final _note = TextEditingController();
  CustomerCard? _customer; // who the hub says is at the number in the box; null: not asked, or no answer
  CallerTables? _tables; // the tables that number has booked, today and ahead; null: not asked, or no answer
  String _filled = ''; // the name the box started with: a customer's replaces it, a typed one stays
  String _noteWas = ''; // the note as the hub keeps it
  String? _noteProblem;
  bool _keeping = false;
  Timer? _typing;
  int _asked = 0;
  String? _lookedUp; // the digits the hub was last asked about

  // how it leaves, and where to; what a catering order's event needs, and any other delivery's note for
  // the driver
  late EventDetails _event; // as the boxes were last filled from the order
  final _guests = TextEditingController();
  final _address = TextEditingController();
  final _eventNote = TextEditingController();
  final _driverNote = TextEditingController();
  late String _handover;
  String? _fee;
  final _asker = DistanceAsker(); // how far the address is, where the hub looks that up
  // Somebody tapped a price: from then on the map says how far and picks nothing. Nor does it move a fee
  // the website charged, which the customer was told and may have paid: only a tap does.
  bool _feeByHand = false;
  String _addressFilled = ''; // the address the details themselves put in the box: the customer's last delivery
  String _driverNoteFilled = ''; // and what was said for the driver then
  bool _eventDirty = false;
  EventDetails? _eventSent;
  ({String fee, Measured? measured})? _feeSent;
  int _looking = 0; // the lookups of an address the hub has not answered yet

  // when it is for
  bool _later = false;
  DateTime _day = WhenPicker.dateOf(DateTime.now()); // its date alone counts
  TimeOfDay? _time;
  bool _catering = false; // Catering was tapped on an order with no time yet: it becomes one when it has its time

  Order get _order => widget.order;
  bool get _tab => _order.isTab;

  /// The time the customer named, on an order that has one.
  DateTime? get _orderTime {
    final promised = widget.order.promisedAt;
    return widget.order.forLater && promised != null ? DateTime.fromMillisecondsSinceEpoch(promised) : null;
  }

  static String _clean(String text) => text.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// An email address as it is kept: as typed, with no spaces in it.
  static String _mail(String text) => text.replaceAll(RegExp(r'\s+'), '');

  /// Whether what is in the box could be an email address: something, an @, a name with a dot in it.
  static final _mailShape = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void initState() {
    super.initState();
    // Everything starts from the order as it is now, and not as it is when a box is first looked at.
    final order = widget.order;
    _name.text = _clean(order.customerName);
    _phone.text = order.phone.trim();
    _email.text = _mail(order.email);
    _filled = widget.fresh ? _name.text : '';
    _event = order.event;
    _handover = _event.handover;
    _guests.text = _event.guests?.toString() ?? '';
    _address.text = _event.address;
    (order.isCatering ? _eventNote : _driverNote).text = _event.note;
    _fee = order.deliveryFee == null ? null : FeePick.kept;
    _feeByHand = order.deliveryFee?.onWebsite ?? false;
    final time = _orderTime;
    _later = time != null;
    if (time != null) {
      _day = WhenPicker.dateOf(time);
      _time = TimeOfDay.fromDateTime(time);
    }
    _setSource();
    // An order that opens for a caller is looked up at once: the name their orders carry is better than
    // the caller ID's. Any other is asked about when its details are opened, or its number typed.
    if (widget.fresh && !_tab) unawaited(_lookUp());
  }

  @override
  void didUpdateWidget(OrderDetails oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget;
    final order = widget.order;
    // The name and the number as the order says them now: another screen's word, or this one's own come
    // back. A box somebody is typing in is left alone.
    final name = _clean(order.customerName);
    if (name == _nameSent) _nameSent = null;
    if (name != _clean(old.order.customerName) && !_nameDirty && _name.text != name) _name.text = name;
    final phone = order.phone.trim();
    if (phone == _phoneSent) _phoneSent = null;
    if (phone != old.order.phone.trim() && !_phoneDirty && _phone.text != phone) {
      _phone.text = phone;
      if (_open) unawaited(_lookUp());
    }
    final email = _mail(order.email);
    if (email == _emailSent) _emailSent = null;
    if (email != _mail(old.order.email) && !_emailDirty && _email.text != email) _email.text = email;
    if (order.event == _eventSent) _eventSent = null;
    if (order.event != _event && !_eventDirty) _fill(order);
    if (order.isCatering) _catering = false;
    final time = _orderTime;
    final was = old.order.forLater && old.order.promisedAt != null ? old.order.promisedAt : null;
    if (time?.millisecondsSinceEpoch != was) {
      _later = time != null;
      if (time != null) {
        _day = WhenPicker.dateOf(time);
        _time = TimeOfDay.fromDateTime(time);
      }
    }
    if (!identical(old.fees, widget.fees)) {
      _setSource();
      // an address that was there before the prices were
      if (widget.fresh) unawaited(_askDistance());
    }
  }

  @override
  void dispose() {
    _typing?.cancel();
    _name.dispose();
    _phone.dispose();
    _nameFocus.dispose();
    _phoneFocus.dispose();
    _email.dispose();
    _note.dispose();
    _guests.dispose();
    _address.dispose();
    _eventNote.dispose();
    _driverNote.dispose();
    _asker.dispose();
    super.dispose();
  }

  /// The boxes of how it leaves, as [order] says them.
  void _fill(Order order) {
    _event = order.event;
    _handover = _event.handover;
    _guests.text = _event.guests?.toString() ?? '';
    _address.text = _event.address;
    (order.isCatering ? _eventNote : _driverNote).text = _event.note;
    if (order.deliveryFee != null && !FeePick.isCustom(_fee)) _fee = FeePick.kept;
    _asker.typed(_address.text);
  }

  /// With the number in the box, so the hub can read the distance off the customer's own earlier order.
  void _setSource() {
    _asker.source = (widget.fees?.looksUp ?? false)
        ? (address, {fresh = false, now = false}) =>
              widget.api.deliveryDistance(address, phone: _phone.text, fresh: fresh, now: now)
        : null;
  }

  // ---- what the order screen asks of the details

  /// Whether the rest of the details is open under the arrow.
  bool get isOpen => _open;

  /// Opens the rest of the details: the chip that says how the order leaves does, and a send that is
  /// refused for something they still miss.
  void open() {
    if (_tab || _open) return;
    setState(() => _open = true);
    unawaited(_lookUp());
  }

  /// The cursor goes to the name: a bar tab's title was tapped.
  void editName() => _edit(_nameFocus);

  /// The cursor goes to a box of the line; on a phone the slim line becomes the boxes first.
  void _edit(FocusNode box) {
    setState(() => _editing = true);
    box.requestFocus(); // a box that is not on the screen yet takes the cursor as it comes
  }

  /// Writes what was typed and not kept yet. The order screen asks before it writes anything else on the
  /// order, and as it is left, so nothing typed is lost and a dish never goes to the kitchen ahead of the
  /// name that was typed before it.
  ///
  /// With [leaving], the order is going off the screen: a note about the customer that cannot be kept is
  /// said under the screen that follows, since its box is on its way out.
  void flush({bool leaving = false}) {
    _commitTexts();
    _commitEvent(done: true);
    if (_noteChanged) unawaited(_keepNote(leaving: leaving ? ScaffoldMessenger.maybeOf(context) : null));
  }

  /// What the order still misses before the kitchen can have it, in words for whoever sends it; null when
  /// nothing. A name is never missed.
  String? get unfinished {
    if (_tab) return null;
    if (_named && _time == null) return 'Pick the time it is for.';
    if (_past) return 'That time has passed.';
    if (_untyped) return 'Type the delivery fee.';
    // an order that came in by itself (the website's) is sent as it came
    if (!widget.fresh && !handChannels.contains(_order.channel)) return null;
    if (_nowhere) return 'Type the address it goes to.';
    if (_unpriced) return 'Pick the delivery fee.';
    return null;
  }

  // ---- the name and the number

  void _commitTexts() {
    final order = widget.order;
    final changed = <String, dynamic>{};
    final name = _clean(_name.text);
    final auto = <String>{};
    if (_nameDirty && name != _clean(order.customerName) && name != _nameSent) {
      changed['customer_name'] = name;
      _nameSent = name;
      if (_nameAuto) auto.add('customer_name');
    }
    _nameDirty = false;
    final phone = _phone.text.trim();
    if (!_tab && _phoneDirty && phone != order.phone.trim() && phone != _phoneSent) {
      changed['phone'] = phone;
      _phoneSent = phone;
    }
    _phoneDirty = false;
    final email = _mail(_email.text);
    if (!_tab && _emailDirty && email != _mail(order.email) && email != _emailSent) {
      changed['email'] = email;
      _emailSent = email;
      if (_emailAuto) auto.add('email');
    }
    _emailDirty = false;
    if (changed.isNotEmpty) widget.onFields(changed, auto: auto);
  }

  /// Asks once the typing pauses, not at every digit.
  void _phoneChanged(String _) {
    _phoneDirty = true;
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 400), () => unawaited(_lookUp()));
  }

  Future<void> _lookUp() async {
    if (_tab) return;
    final digits = phoneDigits(_phone.text);
    if (digits == _lookedUp) return;
    _lookedUp = digits;
    final asked = ++_asked;
    // the tables the number has booked are asked for beside the customer: neither waits for the other
    unawaited(
      widget.api.callerTables(digits).then((tables) {
        if (mounted && asked == _asked) setState(() => _tables = tables);
      }),
    );
    final found = await widget.api.customer(digits);
    if (!mounted || asked != _asked) return; // the number changed while the hub was asked
    var named = false, moved = false;
    setState(() {
      final untouched = _noteText == _noteWas;
      _customer = found;
      final name = found?.name ?? '';
      // an empty box takes the name their orders carry, and so does one that still holds the caller ID's;
      // a name somebody typed stays
      if (name.isNotEmpty && _name.text.trim() == _filled && _name.text.trim() != name) {
        _name.text = name;
        _filled = name;
        _nameDirty = true;
        _nameAuto = true;
        named = true;
      }
      _noteWas = found?.note ?? '';
      _noteProblem = null;
      if (untouched) _note.text = _noteWas;
      // The email address they gave before, where the hub keeps one. A box nobody typed in takes it, and
      // loses it again when the number becomes somebody else's.
      final email = widget.quotes.emails ? _mail(found?.email ?? '') : '';
      if (_mail(_email.text) == _emailFilled && email != _emailFilled) {
        _email.text = email;
        _emailFilled = email;
        _emailDirty = true;
        _emailAuto = true;
        named = true;
      }
      // Where their last delivery went, and what was said for the driver. A box nobody typed in takes
      // them, and loses them again when the number becomes somebody else's: one customer's address never
      // goes on another's order. An address the order came with, or somebody typed, stays.
      final address = found?.address ?? '';
      if (oneLine(_address.text) == _addressFilled && address != _addressFilled) {
        _address.text = address;
        _addressFilled = address;
        moved = true;
        if (_handover == 'delivery') _eventDirty = true;
      }
      final driverNote = found?.addressNote ?? '';
      if (oneLine(_driverNote.text) == _driverNoteFilled && driverNote != _driverNoteFilled) {
        _driverNote.text = driverNote;
        _driverNoteFilled = driverNote;
        moved = true;
        if (_handover == 'delivery' && !_isCatering) _eventDirty = true;
      }
      _asker.typed(_address.text);
    });
    // the name (or the email address) is theirs, so the number is whole: they are kept
    if (named) _commitTexts();
    // the address of their last delivery, when this one is a delivery too (the address an order already
    // has is not asked about again)
    if (moved && _handover == 'delivery') unawaited(_settle());
  }

  /// The note as the hub would keep it: on one line.
  String get _noteText => _note.text.trim().replaceAll(RegExp(r'\s+'), ' ');

  bool get _noteChanged => _customer != null && _noteText != _noteWas;

  /// The tick in the note box, and leaving the order: keeps the note about the customer.
  ///
  /// [leaving] is the screen's way to say something once the order is no longer on it: a note that could
  /// not be kept as the order was left is said there, since its box is gone.
  Future<void> _keepNote({ScaffoldMessengerState? leaving}) async {
    final customer = _customer;
    if (customer == null || _keeping) return;
    final text = _noteText;
    if (mounted) setState(() => _keeping = true);
    try {
      final kept = await widget.api.saveCustomerNote(customer.phone, text, by: widget.by);
      widget.onCustomer?.call();
      if (!mounted) return;
      setState(() {
        _noteWas = kept;
        if (_noteText == text) _note.text = kept;
        _noteProblem = null;
      });
    } on ApiException {
      if (mounted) setState(() => _noteProblem = 'Not saved. Try again.');
      leaving?.showSnackBar(const SnackBar(content: Text('The note about the customer was not saved.')));
    } finally {
      if (mounted) setState(() => _keeping = false);
    }
  }

  // ---- the channel, and when it is for

  /// The channel as the details show it: Catering from the tap, though the order becomes one with its time.
  String get _channel => _catering ? 'catering' : _order.channel;

  bool get _isCatering => _channel == 'catering';

  /// The customer names the time: the switch says so, and a catering order always does.
  bool get _named => _later || _isCatering;

  /// The kitchen has the order: its channel stays, and an order for now stays one for now.
  bool get _sent => _order.isFired;

  DateTime? get _promised {
    final time = _time;
    if (!_named || time == null) return null;
    return WhenPicker.at(_day, time);
  }

  /// The time of an order the hub already keeps for later was moved into the past: that is not kept. (A
  /// new order may be for a minute ago: it is then cooked at once.)
  bool get _past {
    final at = _promised, was = _orderTime;
    return at != null && !widget.fresh && was != null && at != was && at.isBefore(DateTime.now());
  }

  void _pickChannel(String channel) {
    if (channel == _channel) return;
    if (channel == 'catering' && _orderTime == null) {
      // a catering order always names its day and time: it becomes one once that is picked. And it
      // always says how it leaves, among what its event needs: a pickup unless somebody says otherwise.
      setState(() {
        _catering = true;
        _eventDirty = true;
      });
      _commitWhen();
    } else {
      setState(() => _catering = false);
      if (channel != _order.channel) widget.onFields({'channel': channel});
    }
    unawaited(_askDistance()); // a delivery that is now for now is told the drive
  }

  void _setLater(bool on) {
    setState(() => _later = on);
    if (on) {
      _commitWhen();
    } else if (_order.forLater) {
      widget.onFields({'for_later': false});
    }
    unawaited(_askDistance()); // one that is for now after all is told the drive
  }

  /// The day and the time, once both are said: the order is the customer's from then on.
  void _commitWhen() {
    final at = _promised;
    if (at == null || _past) return;
    final order = widget.order;
    final ms = at.millisecondsSinceEpoch;
    final changed = <String, dynamic>{
      if (_catering && order.channel != 'catering') 'channel': 'catering',
      if (!order.forLater) 'for_later': true,
      if (!order.forLater || order.promisedAt != ms) 'promised_at': ms,
    };
    if (changed.isEmpty) return;
    widget.onFields(changed);
    // what was said of its event while its time was still to pick
    _commitEvent();
  }

  // ---- how it leaves

  bool get _asksLeaving => !_tab && (_isCatering || _order.isDelivery || widget.quotes.delivers);

  /// Brought to the customer, and no catering order: it needs its address, and is quoted as a delivery.
  bool get _delivery => !_isCatering && _asksLeaving && _handover == 'delivery';

  /// A delivery with nowhere to go yet. (A catering order may be given its address later: it is days away.)
  bool get _nowhere => _delivery && oneLine(_address.text).isEmpty;

  /// A delivery on the custom fee with no amount typed yet (a catering order's too: what would it be sent as).
  bool get _untyped => _asksLeaving && _handover == 'delivery' && FeePick.unfinished(_fee);

  /// A delivery nobody said the fee of, where the location charges one: "No fee" is a pick, and a custom
  /// fee is one once its amount is typed.
  bool get _unpriced => (_delivery && (widget.fees?.asks ?? false) && _fee == null) || _untyped;

  /// Whether the hub is also asked how long the drive is at this minute ("Live traffic"): of a delivery for
  /// now. An order the hub has is asked only when its time would move by the answer.
  bool get _liveNow =>
      widget.fresh ? (widget.fees?.live ?? false) && _delivery && !_named : widget.live && !_named && !_isCatering;

  /// The drive as the roads are right now to the address in the boxes, where a delivery for now is
  /// promised by it; null where it is not, and while nobody said.
  DriveNow? get _drive => _delivery && !_named ? _asker.driveFor(_address.text) : null;

  /// Asks the hub how far the address is, where it looks that up (docs/delivery.md, "Looking the distance
  /// up"), and picks the band it falls in unless somebody picked by hand. Once per address, unless [again];
  /// [fresh] has the hub ask its map service whatever the customer's earlier order says. An address
  /// [chosen] off the list is another place to go (Mike, 2026-11-26: when an address is selected, the fee
  /// for its distance is selected): a price tapped for the address before it does not stand for it.
  Future<void> _askDistance({bool again = false, bool fresh = false, bool chosen = false}) async {
    if (!mounted || !_asksLeaving || _handover != 'delivery' || !_asker.can) return;
    // (never a fee the website charged: the customer was told it, and may have paid it)
    if (chosen && !(widget.order.deliveryFee?.onWebsite ?? false)) _feeByHand = false;
    _looking++;
    final FeeLookup? found;
    try {
      found = await _asker.ask(_address.text, again: again, fresh: fresh, now: _liveNow);
    } finally {
      _looking--;
    }
    if (!mounted) return;
    // the time promised may go by the answer too
    setState(() {
      // an address further than every price asks for the custom fee, where the location has one
      final pick = _feeByHand ? null : FeePick.found(found, widget.fees, _fee);
      if (pick != null && pick != _fee) _fee = pick;
      _eventDirty = true;
    });
    _commitEvent();
  }

  /// How it leaves was said, or the address is done: where the hub looks the distance up it is asked first,
  /// so the address, its fee and the drive are written as one; where it does not, they are written now.
  Future<void> _settle({bool chosen = false}) async {
    if (_handover == 'delivery' && _asksLeaving && _asker.can && oneLine(_address.text).isNotEmpty) {
      await _askDistance(chosen: chosen);
    } else {
      _commitEvent();
    }
  }

  /// Something was typed in the boxes: what the map said of another address is gone.
  void _eventTyped() => setState(() {
    _eventDirty = true;
    _asker.typed(_address.text);
  });

  void _leaves(String way) {
    setState(() {
      _handover = way;
      _eventDirty = true;
    });
    unawaited(_settle());
  }

  void _pickFee(String pick) {
    setState(() {
      if (FeePick.byHand(_fee, pick)) _feeByHand = true;
      _fee = pick;
      _eventDirty = true;
    });
    // a custom fee is kept once its box is left, and not at every figure typed
    if (!FeePick.isCustom(pick)) _commitEvent();
  }

  /// Whether the order carries a fee no button writes again: the one the website charged, or a price the
  /// list no longer has. A tap on another price is then kept when the details close and not at once, so
  /// that until then a tap on what the order had takes it back.
  bool get _feeHeld {
    final taken = widget.order.deliveryFee;
    return taken != null && !FeePick.listed(taken, widget.fees);
  }

  /// How the order leaves as the boxes say it, written when it changed. A catering order that waits for
  /// its time is not written yet: it is no catering order until it has one.
  ///
  /// While the hub is asked how far the address is, nothing is written: the address, its fee and the drive
  /// go on the order as one once it answers. With [done] nothing waits: the details close, or the order
  /// is left or sent.
  void _commitEvent({bool done = false}) {
    final onLeaving = widget.onLeaving;
    if (!mounted || onLeaving == null || !_eventDirty || !_asksLeaving) return;
    if (_catering && widget.order.channel != 'catering' && _promised == null) return;
    if (_looking > 0 && !done) return;
    final order = widget.order;
    final event = EventFields.read(
      guests: _isCatering ? _guests : null,
      address: _address,
      note: _isCatering ? _eventNote : _driverNote,
      handover: _handover,
    );
    // a fee is a delivery's alone: one that becomes a pickup keeps what it carried and is charged nothing
    final picked = event.delivered ? FeePick.changed(_fee, order.deliveryFee, widget.fees) : null;
    final waits = picked != null && !done && _feeHeld; // a tap that can still be taken back
    var fee = waits ? null : picked;
    final measured = event.delivered ? _asker.measuredFor(_address.text) : null;
    // A fee somebody picked stays when the order goes somewhere else, or when the map is asked after it
    // was picked, and what the map said goes under it all the same: the figures kept with a fee are those
    // of where the order goes now, since the hub reads them off this order the next time the customer has
    // one brought there. (A fee the order came with, asked about where it stands, is left as it is.)
    final taken = order.deliveryFee, pick = _fee;
    if (fee == null && taken != null && pick != null && pick != FeePick.kept && !FeePick.unfinished(pick)) {
      final sent = _feeSent;
      final had = sent != null ? sent.measured : taken.measured;
      final moved = event.address != (_eventSent ?? order.event).address;
      if (event.delivered && measured != had && (moved || (sent != null && measured != null))) fee = pick;
    }
    final charged = fee == null ? null : (fee: fee, measured: measured);
    // (a catering order says how it leaves even when that is the pickup every order starts as)
    final unsaid = _isCatering && order.fields['handover'] == null && _eventSent == null;
    final said = !unsaid && (event == order.event || event == _eventSent);
    if (said && (charged == null || charged == _feeSent)) {
      _eventDirty = waits;
      return;
    }
    _eventDirty = waits;
    _event = event;
    _eventSent = event;
    if (charged != null) _feeSent = charged;
    onLeaving((
      event: event,
      fee: fee,
      measured: measured,
      drive: event.delivered ? _asker.driveFor(_address.text) : null,
    ));
  }

  /// What the letters typed in the address could become, asked of the hub with the number in the box: the
  /// customer's own earlier deliveries lead the list (docs/delivery.md, "A list of addresses while typing").
  Future<AddressSuggestions?> _addresses(String typed) => widget.api.suggestAddresses(typed, phone: _phone.text);

  // ---- what it shows

  void _toggle() {
    setState(() => _open = !_open);
    if (_open) {
      unawaited(_lookUp());
    } else {
      flush(); // closed: what was typed in it is kept
    }
  }

  /// The line on a phone while nobody types in it: one slim row of small type, so the menu keeps the room.
  /// It says the name and the number as they stand, or faintly what goes there. A tap on either opens the
  /// boxes with the cursor in that one; the arrow opens the rest.
  Widget _slim(ThemeData theme) {
    final scheme = theme.colorScheme;
    final tab = _tab;
    Widget part(String key, String text, String empty, IconData icon, FocusNode box, int flex) => Expanded(
      flex: flex,
      child: InkWell(
        key: ValueKey(key),
        onTap: () => _edit(box),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 4, 7),
          child: Row(
            children: [
              Icon(icon, size: 15, color: scheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  text.isEmpty ? empty : text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: text.isEmpty ? scheme.outline : scheme.onSurface,
                    fontFeatures: PosTheme.tabular,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Row(
      children: [
        part(
          tab ? 'tab-name-line' : 'takeout-name-line',
          _clean(_name.text),
          tab ? 'Name on the tab' : 'Name',
          tab ? Icons.local_bar_outlined : Icons.person_outline,
          _nameFocus,
          5,
        ),
        if (!tab) ...[
          part('takeout-phone-line', _phone.text.trim(), 'Phone', Icons.phone_outlined, _phoneFocus, 4),
          Tooltip(
            message: 'Channel, delivery, a later time, the customer',
            child: InkWell(
              key: const ValueKey('details-more'),
              onTap: _toggle,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                child: Icon(Icons.expand_more, size: 20),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _box({
    required String key,
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    required ValueChanged<String> onChanged,
    FocusNode? focus,
    TextInputType? keyboard,
    int? maxLength,
    bool words = false,
  }) {
    final theme = Theme.of(context);
    // a phone has no room for the signs: the words in the empty boxes say which is which
    final narrow = MediaQuery.sizeOf(context).width < 400;
    return TextField(
      key: ValueKey(key),
      controller: controller,
      focusNode: focus,
      keyboardType: keyboard,
      maxLength: maxLength,
      textCapitalization: words ? TextCapitalization.words : TextCapitalization.none,
      textInputAction: TextInputAction.done,
      style: theme.textTheme.bodyLarge,
      decoration: InputDecoration(
        hintText: hint,
        isDense: true,
        counterText: '',
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        prefixIcon: narrow ? null : Icon(icon, size: 18),
        prefixIconConstraints: const BoxConstraints(minWidth: 34),
      ),
      onChanged: onChanged,
      onSubmitted: (_) => _commitTexts(),
    );
  }

  /// The line that is always there: the name, the number, and the arrow to the rest.
  Widget _line(ThemeData theme) {
    final scheme = theme.colorScheme;
    final tab = _tab;
    // a phone shows the boxes only while somebody is at them, or at the rest of the details
    final slim = compact(context) && !_open && !_editing;
    return Container(
      key: const ValueKey('order-details'),
      width: double.infinity,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      padding: slim ? EdgeInsets.zero : EdgeInsets.fromLTRB(12, 5, tab ? 12 : 4, 5),
      // what is typed is kept when the boxes are left for something else on the screen
      child: slim
          ? _slim(theme)
          : Focus(
              skipTraversal: true,
              canRequestFocus: false,
              onFocusChange: (has) {
                if (has || !mounted) return;
                _commitTexts();
                if (_editing) setState(() => _editing = false); // on a phone they fold away again
              },
              child: Row(
                children: [
                  Flexible(
                    flex: 5,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 320),
                      child: _box(
                        key: tab ? 'tab-name' : 'takeout-name',
                        controller: _name,
                        focus: _nameFocus,
                        hint: tab ? 'Name on the tab' : 'Name',
                        icon: tab ? Icons.local_bar_outlined : Icons.person_outline,
                        maxLength: tab ? OrderDetails.tabNameMax : null,
                        words: true,
                        onChanged: (_) {
                          _nameDirty = true;
                          _nameAuto = false;
                        },
                      ),
                    ),
                  ),
                  if (!tab) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      flex: 4,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 240),
                        child: _box(
                          key: 'takeout-phone',
                          controller: _phone,
                          focus: _phoneFocus,
                          hint: 'Phone',
                          icon: Icons.phone_outlined,
                          keyboard: TextInputType.phone,
                          onChanged: _phoneChanged,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('details-more'),
                      tooltip: _open ? 'Close the details' : 'Channel, delivery, a later time, the customer',
                      visualDensity: VisualDensity.compact,
                      isSelected: _open,
                      icon: const Icon(Icons.expand_more),
                      selectedIcon: const Icon(Icons.expand_less),
                      onPressed: _toggle,
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  /// What is known of the customer at the number: how often they ordered, the tags a manager put on them
  /// in the guest list, the note, their latest orders.
  Widget _customerCard(ThemeData theme, CustomerCard customer) {
    final scheme = theme.colorScheme;
    final now = DateTime.now();
    final faint = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final onAgain = widget.onAgain;
    return Column(
      key: const ValueKey('customer-card'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(customer.summary(now), key: const ValueKey('customer-summary'), style: faint),
        // what they have earned (docs/points.md): said only where the owner set a rate
        if (customer.points case final points?)
          Text(
            points > 0 ? 'They have ${pointsWords(points)}' : 'No points yet',
            key: const ValueKey('customer-points'),
            style: faint,
          ),
        // read here, written in the guest list: who they are to the house, before the first word is said
        if (customer.tags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4), // clear of the note's label below
            child: Wrap(
              key: const ValueKey('customer-tags'),
              spacing: 6,
              runSpacing: 4,
              children: [for (final tag in customer.tags) GuestTagMark(tag)],
            ),
          ),
        const SizedBox(height: 6),
        Focus(
          skipTraversal: true,
          canRequestFocus: false,
          onFocusChange: (has) {
            if (!has && mounted && _noteChanged) unawaited(_keepNote());
          },
          child: TextField(
            key: const ValueKey('customer-note'),
            controller: _note,
            maxLength: customerNoteMax,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Note about this customer',
              prefixIcon: const Icon(Icons.sticky_note_2_outlined),
              counterText: '',
              errorText: _noteProblem,
              suffixIcon: _noteChanged
                  ? IconButton(
                      key: const ValueKey('customer-note-save'),
                      tooltip: 'Save the note now',
                      icon: const Icon(Icons.check),
                      onPressed: _keeping ? null : _keepNote,
                    )
                  : null,
            ),
            onChanged: (_) => setState(() => _noteProblem = null),
            onSubmitted: (_) {
              if (_noteChanged) unawaited(_keepNote());
            },
          ),
        ),
        // when and what it came to beside the button, the dishes under them across the whole width: on a
        // phone the details are narrow, and the dishes are what the customer is asked about
        for (final past in customer.recent)
          if (past.orderId != widget.order.orderId)
            Padding(
              key: ValueKey('past:${past.orderId}'),
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          [
                            if (past.openedMs != null) _capital(dayLabel(past.openedMs!, now)),
                            if (past.total.isNotEmpty) '\$${past.total}',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(fontFeatures: PosTheme.tabular),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        key: ValueKey('again:${past.orderId}'),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: onAgain == null
                            ? null
                            : () {
                                setState(() => _open = false); // the dishes that go on are to be seen
                                onAgain(past.orderId);
                              },
                        child: const Text('Same again'),
                      ),
                    ],
                  ),
                  Text(past.dishes, maxLines: 2, overflow: TextOverflow.ellipsis, style: faint),
                ],
              ),
            ),
      ],
    );
  }

  /// The tables the number has booked, each a way to it in the book: the call may be about one. When it is
  /// for, over what it is; whose it is too, when that is not the name in the box above.
  Widget _tablesCard(ThemeData theme, CallerTables tables) {
    final scheme = theme.colorScheme;
    final ink = scheme.onSecondaryContainer;
    final onBooking = widget.onBooking;
    return Column(
      key: const ValueKey('caller-tables'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final booking in tables.booked)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Material(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(10),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('caller-table-open:${booking.id}'),
                onTap: onBooking == null ? null : () => onBooking(booking),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                  child: Row(
                    children: [
                      Icon(Icons.event_rounded, size: 20, color: ink),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              callerTableWhen(booking, tables.today),
                              key: ValueKey('caller-table:${booking.id}'),
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: ink,
                                fontWeight: FontWeight.w700,
                                fontFeatures: PosTheme.tabular,
                              ),
                            ),
                            // whose it is follows the name as it is typed
                            ListenableBuilder(
                              listenable: _name,
                              builder: (context, _) => Text(
                                callerTableWhat(booking, asName: _name.text),
                                key: ValueKey('caller-table-what:${booking.id}'),
                                style: theme.textTheme.bodySmall?.copyWith(color: ink),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Tooltip(
                        message: 'Open in the reservation book',
                        child: Icon(Icons.chevron_right, color: ink),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  static String _capital(String word) => word.isEmpty ? word : word[0].toUpperCase() + word.substring(1);

  Widget _hint(ThemeData theme, String key, String words, {bool wrong = false}) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      words,
      key: ValueKey(key),
      style: theme.textTheme.bodySmall?.copyWith(color: wrong ? theme.colorScheme.error : null),
    ),
  );

  Widget _eventFields({required bool catering}) => Focus(
    skipTraversal: true,
    canRequestFocus: false,
    // what was typed of the address, the note or the fee is kept when the boxes are left
    onFocusChange: (has) {
      if (!has && mounted) _commitEvent();
    },
    child: EventFields(
      guests: catering ? _guests : null,
      address: _address,
      note: catering ? _eventNote : _driverNote,
      handover: _handover,
      onHandover: _leaves,
      onChanged: _eventTyped,
      fees: widget.fees,
      fee: _fee,
      feeTaken: widget.order.deliveryFee,
      onFee: _pickFee,
      asker: _asker,
      onAddressDone: () => unawaited(_settle()),
      onAddressChosen: () => unawaited(_settle(chosen: true)),
      onLookUp: ({fresh = false}) => unawaited(_askDistance(again: true, fresh: fresh)),
      addresses: _addresses,
      wholeAddress: widget.api.wholeAddress,
    ),
  );

  /// What opens under the arrow.
  Widget _more(ThemeData theme) {
    final order = widget.order;
    final now = DateTime.now();
    final customer = _customer;
    final tables = _tables;
    final catering = _isCatering;
    final drive = _drive;
    final promised = _promised;
    // a new order is quoted by what its details say now; one the hub has says the time it was promised
    final minutes = widget.fresh
        ? widget.quotes.minutesFor(_channel, at: now, promised: promised, delivery: _delivery, drive: drive)
        : order.quotedMinutes;
    final rush = widget.fresh ? widget.quotes.rushAt(now, promised: promised) : 0;
    final readyAt = widget.readyAt;
    final onBook = widget.onBook;
    final String quote;
    if (_later) {
      quote = 'Prints ahead of its time by the quote${rush > 0 ? ' ($minutes min tonight)' : ''}';
    } else if (widget.fresh || readyAt == null) {
      quote =
          '${_delivery ? 'There' : 'Ready'} in about $minutes min'
          '${drive != null ? ', with traffic' : ''}'
          '${rush > 0 ? ' (busy kitchen: +$rush)' : ''}';
    } else {
      quote = '${_delivery ? 'There' : 'Ready'} about ${clockTime(readyAt)}';
    }
    final byHand = handChannels.contains(order.channel) || order.channel.isEmpty;
    final email = _mail(_email.text);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // the customer's email address, where the hub keeps one: with the name and the number over it
        if (widget.quotes.emails) ...[
          Focus(
            skipTraversal: true,
            canRequestFocus: false,
            onFocusChange: (has) {
              if (!has && mounted) _commitTexts();
            },
            child: TextField(
              key: const ValueKey('takeout-email'),
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.none,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                hintText: 'Email',
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                prefixIcon: Icon(Icons.mail_outline, size: 18),
                prefixIconConstraints: BoxConstraints(minWidth: 34),
              ),
              onChanged: (_) => setState(() {
                _emailDirty = true;
                _emailAuto = false;
              }),
              onSubmitted: (_) => _commitTexts(),
            ),
          ),
          // kept as it was typed all the same: whoever reads it back to the customer sees it is off
          if (email.isNotEmpty && !_mailShape.hasMatch(email))
            _hint(theme, 'email-odd', 'That does not look like an email address.'),
          const SizedBox(height: 10),
        ],
        if (tables != null && tables.booked.isNotEmpty) _tablesCard(theme, tables),
        if (customer != null) ...[_customerCard(theme, customer), const SizedBox(height: 10)],
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            // an order that came in by itself (the website's) keeps the channel it came on
            if (byHand)
              for (final c in handChannels)
                ChoiceChip(
                  key: ValueKey('channel:$c'),
                  label: Text(channelLabel(c)),
                  selected: _channel == c,
                  onSelected: _sent ? null : (_) => _pickChannel(c),
                ),
            if (byHand) const SizedBox(width: 8),
            for (final (code, label) in const [('en', 'English'), ('zh', '中文')])
              ChoiceChip(
                key: ValueKey('locale:$code'),
                label: Text(label),
                selected: (order.fields['locale'] ?? 'en') == code,
                onSelected: (_) {
                  if ((order.fields['locale'] ?? 'en') != code) widget.onFields({'locale': code});
                },
              ),
            // somebody on the phone may want a table and not food
            // (its calendar alone on a phone, where the chips need the row)
            if (onBook != null && _channel == 'phone')
              if (compact(context))
                IconButton(
                  key: const ValueKey('takeout-book'),
                  tooltip: 'Book a table',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => onBook(BookForCaller(_clean(_name.text), _phone.text.trim())),
                  icon: const Icon(Icons.event_available_outlined),
                )
              else
                TextButton.icon(
                  key: const ValueKey('takeout-book'),
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  onPressed: () => onBook(BookForCaller(_clean(_name.text), _phone.text.trim())),
                  icon: const Icon(Icons.event_available_outlined, size: 18),
                  label: const Text('Book a table'),
                ),
          ],
        ),
        // How it leaves, asked before the time: a delivery is quoted longer. (A catering order says it
        // among what its event needs, under its time.)
        if (!catering && _asksLeaving) ...[
          const SizedBox(height: 8),
          _eventFields(catering: false),
          if (_nowhere)
            _hint(theme, 'address-needed', 'Type the address it goes to.')
          else if (_unpriced)
            _hint(theme, 'fee-needed', _untyped ? 'Type the delivery fee.' : 'Pick the delivery fee.'),
        ],
        const SizedBox(height: 8),
        // A catering order is always for a time the customer names: the switch has nothing to ask.
        if (catering)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              key: const ValueKey('takeout-quote'),
              'The kitchen gets its ticket $minutes min before its time.',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          )
        else
          SwitchListTile(
            key: const ValueKey('takeout-later'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('For later'),
            subtitle: Text(key: const ValueKey('takeout-quote'), quote),
            value: _later,
            // the kitchen has it: an order for now stays one, and an order for later keeps its time to move
            onChanged: _sent ? null : _setLater,
          ),
        if (_named)
          WhenPicker(
            day: _day,
            time: _time,
            onDay: (day) {
              setState(() => _day = day);
              _commitWhen();
            },
            onTime: (time) {
              setState(() => _time = time);
              _commitWhen();
            },
          ),
        if (_named && _time == null) _hint(theme, 'when-needed', 'Pick the time it is for.'),
        if (_past) _hint(theme, 'when-past', 'That time has passed.', wrong: true),
        if (catering) ...[
          const SizedBox(height: 12),
          _eventFields(catering: true),
          // its fee may be said later, but not half said
          if (_untyped) _hint(theme, 'fee-needed', 'Type the delivery fee.'),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      children: [
        _line(theme),
        Expanded(
          child: LayoutBuilder(
            builder: (context, room) => Stack(
              children: [
                Positioned.fill(child: widget.child),
                // The rest of the details lies over the top of the check and the menu, as high as it needs
                // and never past the screen; they stay as they are underneath, and in reach beside it on a
                // screen wide enough.
                if (_open && !_tab)
                  Positioned(
                    top: 0,
                    left: 0,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: room.maxHeight,
                        maxWidth: room.maxWidth < 560 ? room.maxWidth : 520,
                        minWidth: room.maxWidth < 560 ? room.maxWidth : 520,
                      ),
                      child: Material(
                        key: const ValueKey('order-details-more'),
                        color: scheme.surfaceContainerLowest,
                        elevation: 6,
                        shape: RoundedRectangleBorder(
                          side: BorderSide(color: scheme.outlineVariant),
                          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(14)),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                          child: _more(theme),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
