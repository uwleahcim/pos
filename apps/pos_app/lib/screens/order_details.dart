import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../address_list.dart';
import '../api.dart';
import '../customers.dart';
import '../delivery_fee.dart';
import '../order_fields.dart';
import '../phone_list.dart';
import '../points.dart';
import '../reservations.dart';
import '../takeout.dart';
import 'compact.dart';
import 'event_fields.dart';
import 'fee_lookup.dart';
import 'fold_away.dart';
import 'guest_tag_mark.dart';
import 'phone_box.dart';
import 'say.dart';
import 'theme.dart';
import 'under_a_box.dart';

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
/// **When the order is for** is on that line too, as buttons (Mike, 2026-11-29: "instead of a for later
/// toggle, provide ASAP, 15 minutes, 30 minutes, 1 hours, and later. The preset times can edited in
/// settings", and "make that information visible in the order screen instead of hiding in the drop down
/// menu"): **ASAP**, the location's times from now ([Quotes.presets]) and **Later**, whose day and time come
/// out under them. A phone's slim row says it in a word ("ASAP", "18:45"), and a tap there lays the buttons
/// over the top of the screen until one is picked.
///
/// The arrow at the end of the line opens the rest of a to-go order's details under it, over the menu and
/// without closing it off: the customer's **email address** where the hub keeps one (Mike, 2026-11-29:
/// "for additional field allow email"; nothing is sent to it yet, and it prints nowhere), the channel and
/// the language for texts, **Pickup** or **Delivery** with the
/// address in its parts, the note for the driver and the fee (docs/delivery.md), and on a catering order
/// its day and time and what its event needs (docs/catering.md). Each is kept as it is said.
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
  final void Function(Changed fields, {Set<Field<Object>> auto}) onFields;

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

  /// The line, the sheet that comes out from under it, and what else on the order screen opens that sheet
  /// are one place (a [TapRegion.groupId]): a tap in any of them is not a tap elsewhere, which puts the
  /// sheet away.
  static final Object taps = Object();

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
  ScaffoldMessengerState? _left; // the order was left: where a note that could not be kept is said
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
  bool _later = false; // the customer named the time: a time button, or Later
  bool _timing = false; // on a phone: the time on the slim line was tapped, and its buttons are under it
  bool _picking = false; // Later was tapped, or the time it shows: its day and time are under the buttons
  int? _preset; // the time button tapped on this screen, in minutes
  DateTime? _presetAt; // and the time it named: the button stays lit while the order is for then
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

  /// Shows where what a refused send still misses is said: the day and the time on the line when the time
  /// is what it misses (a catering order's are under the arrow, with the rest of its event), anything else
  /// under the arrow.
  void showMissing() {
    if (_tab) return;
    if (!_isCatering && _later && (_time == null || _past)) {
      setState(() {
        _timing = true;
        _picking = true;
      });
    } else {
      open();
    }
  }

  /// The strip that says when the order is for was tapped: its buttons are on the line (on a phone they
  /// come out from under it). A delivery's address and a catering order's event are under the arrow.
  void editWhen() {
    if (_tab) return;
    if (_isCatering || _order.isDelivery) {
      open();
    } else {
      setState(() {
        _timing = true;
        _picking = _later;
      });
    }
  }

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
    final changed = <Said>[];
    final name = _clean(_name.text);
    final auto = <Field<Object>>{};
    if (_nameDirty && name != _clean(order.customerName) && name != _nameSent) {
      changed.add(Fields.customerName(name));
      _nameSent = name;
      if (_nameAuto) auto.add(Fields.customerName);
    }
    _nameDirty = false;
    final phone = _phone.text.trim();
    if (!_tab && _phoneDirty && phone != order.phone.trim() && phone != _phoneSent) {
      changed.add(Fields.phone(phone));
      _phoneSent = phone;
    }
    _phoneDirty = false;
    final email = _mail(_email.text);
    if (!_tab && _emailDirty && email != _mail(order.email) && email != _emailSent) {
      changed.add(Fields.email(email));
      _emailSent = email;
      if (_emailAuto) auto.add(Fields.email);
    }
    _emailDirty = false;
    if (changed.isNotEmpty) widget.onFields(Changed(changed), auto: auto);
  }

  /// Asks once the typing pauses, not at every digit.
  void _phoneChanged(String _) {
    _phoneDirty = true;
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 400), () => unawaited(_lookUp()));
  }

  /// A line of the list under the phone box was tapped (docs/customers.md, "A list of numbers while
  /// typing"): its number is in the box, whole. The name the line said goes into the name box as a number
  /// typed to its end would put it there, so never over a name somebody typed; then the hub is asked about
  /// the customer at once, and the name and the number are kept.
  void _pickedNumber(PhoneMatch picked) {
    _typing?.cancel();
    final name = picked.name;
    if (name.isNotEmpty && _name.text.trim() == _filled && _name.text.trim() != name) {
      setState(() {
        _name.text = name;
        _filled = name;
        _nameDirty = true;
        _nameAuto = true;
      });
    }
    _commitTexts();
    unawaited(_lookUp());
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
    // the order may be left while the note is still on its way (the tap that leaves it puts the sheet away
    // first, and that keeps the note): what becomes of it is then said where it can still be read
    _left = leaving ?? _left;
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
      _left?.say(const SnackBar(content: Text('The note about the customer was not saved.')));
    } finally {
      if (mounted) setState(() => _keeping = false);
    }
  }

  // ---- the channel, and when it is for

  /// The channel as the details show it: Catering from the tap, though the order becomes one with its time.
  String get _channel => _catering ? 'catering' : _order.channel;

  bool get _isCatering => _channel == 'catering';

  /// The customer names the time: a time button or Later says so, and a catering order always does.
  bool get _named => _later || _isCatering;

  /// Which of the buttons that say when it is for is lit: `asap`, the minutes of a time button tapped on
  /// this screen while the order is still for the time it named, or `later` for any other named time.
  String get _lit {
    if (!_later) return 'asap';
    final preset = _preset;
    // (a button the location took away meanwhile cannot be lit: Later says the time then)
    return preset != null && _promised == _presetAt && widget.quotes.presets.contains(preset) ? '$preset' : 'later';
  }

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
      if (channel != _order.channel) widget.onFields(Changed([Fields.channel(channel)]));
    }
    unawaited(_askDistance()); // a delivery that is now for now is told the drive
  }

  /// **ASAP**: the order is for now, and is promised by the quote.
  void _pickAsap() {
    setState(() {
      _later = false;
      _picking = false;
      _timing = false;
      _preset = null;
    });
    if (_order.forLater) widget.onFields(Changed([Fields.forLater(false)]));
    unawaited(_askDistance()); // one that is for now after all is told the drive
  }

  /// A time button: the order is for [minutes] from this minute, as if that time had been picked by hand.
  void _pickPreset(int minutes) {
    final now = DateTime.now();
    final at = DateTime(now.year, now.month, now.day, now.hour, now.minute).add(Duration(minutes: minutes));
    setState(() {
      _later = true;
      _picking = false;
      _timing = false;
      _preset = minutes;
      _presetAt = at;
      _day = WhenPicker.dateOf(at);
      _time = TimeOfDay.fromDateTime(at);
    });
    _commitWhen();
    unawaited(_askDistance());
  }

  /// **Later**: the day and the time are picked under the buttons. Lit already (it then says the time), a
  /// tap shows them, or puts them away again.
  void _pickLater() {
    if (_lit == 'later') {
      setState(() => _picking = !_picking || _time == null);
      return;
    }
    final now = DateTime.now();
    final time = _time;
    setState(() {
      _later = true;
      _picking = true;
      _preset = null;
      // a time left over from before the order was for now, and gone by since, is nobody's word
      if (time != null && WhenPicker.at(_day, time).isBefore(now)) {
        _day = WhenPicker.dateOf(now);
        _time = null;
      }
    });
    _commitWhen(); // the time a button named stays its time, to move from there
    unawaited(_askDistance());
  }

  /// The day and the time, once both are said: the order is the customer's from then on.
  void _commitWhen() {
    final at = _promised;
    if (at == null || _past) return;
    final order = widget.order;
    final ms = at.millisecondsSinceEpoch;
    final changed = Changed([
      if (_catering && order.channel != 'catering') Fields.channel('catering'),
      if (!order.forLater) Fields.forLater(true),
      if (!order.forLater || order.promisedAt != ms) Fields.promisedAt(ms),
    ]);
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
    if (_open) return _close();
    setState(() => _open = true);
    unawaited(_lookUp());
  }

  /// Puts the rest of the details away; what was typed in it is kept.
  void _close() {
    setState(() {
      _open = false;
      _timing = false; // on a phone the buttons of when it is for close with the rest
    });
    flush();
  }

  /// Something else on the screen was touched: the rest of the details folds away, a phone's buttons of
  /// when it is for go back under the line, and a box of the line gives up the keyboard (Mike, 2026-12-04:
  /// "address fields should collapse if clicked outside"). What was typed is kept, and the touch still does
  /// what it does where it landed.
  void _tapAway(PointerDownEvent event) {
    // a box that came up over the screen (the day's, the time's, a list's) is not something else
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final typing = _nameFocus.hasFocus || _phoneFocus.hasFocus;
    if (!_open && !_timing && !typing) return;
    if (_floatsOverBox(event)) return;
    if (typing) FocusManager.instance.primaryFocus?.unfocus();
    if (_open) {
      _close();
    } else if (_timing && compact(context)) {
      setState(() => _timing = false);
    }
  }

  /// Whether the touch landed on what floats over the screen for a text box: the list under an address
  /// being typed, the handles of a selection, Paste. They belong to the box, and the box is on the sheet.
  /// (A text box of the screen underneath, the menu's search, is something else.)
  bool _floatsOverBox(PointerDownEvent event) {
    final hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hit, event.position, event.viewId);
    final under = _under.currentContext?.findRenderObject();
    var box = false;
    for (final entry in hit.path) {
      final target = entry.target;
      if (target == under) return false;
      if (target is RenderTapRegion && target.groupId == EditableText) box = true;
    }
    return box;
  }

  /// The line on a phone while nobody types in it: one slim row of small type, so the menu keeps the room.
  /// It says the name and the number as they stand, or faintly what goes there. A tap on either opens the
  /// boxes with the cursor in that one; the arrow opens the rest.
  Widget _slim(ThemeData theme) {
    final scheme = theme.colorScheme;
    final tab = _tab;
    // a small phone, or one with large type, has no room for the signs: the words say which is which
    final media = MediaQuery.of(context);
    final signs = tab || media.size.width / media.textScaler.scale(1) >= 340;
    Widget part(String key, String text, String empty, IconData icon, FocusNode box, int flex) => Expanded(
      flex: flex,
      child: InkWell(
        key: ValueKey(key),
        onTap: () => _edit(box),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 4, 7),
          child: Row(
            children: [
              if (signs) ...[Icon(icon, size: 15, color: scheme.onSurfaceVariant), const SizedBox(width: 6)],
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
          // when it is for, in a word: a tap brings its buttons out under the line (a catering order's
          // day and time are with the rest of its event, under the arrow)
          InkWell(
            key: const ValueKey('takeout-when-line'),
            onTap: _isCatering ? _toggle : () => setState(() => _timing = !_timing),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 7, 4, 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (signs) ...[
                    Icon(Icons.schedule, size: 15, color: _timing ? scheme.primary : scheme.onSurfaceVariant),
                    const SizedBox(width: 4),
                  ],
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 104),
                    child: Text(
                      _whenWord(DateTime.now()),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: _named && _time == null
                            ? scheme.error
                            : _timing
                            ? scheme.primary
                            : scheme.onSurface,
                        fontFeatures: PosTheme.tabular,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // The app's one arrow for what opens under its line (docs/one-look.md). It is 44 across here, and
          // the line is slimmer than a finger: the rest of its 44 down is the strip under it ([_reach]).
          Tooltip(
            message: 'Channel, delivery, the customer',
            child: InkWell(
              key: const ValueKey('details-more'),
              onTap: _toggle,
              child: Padding(
                // as high as the line, also where large type makes the line taller than the arrow
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: (_slimTall(theme) - 20) / 2),
                child: FoldArrow(out: _open, size: 20),
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// When the order is for, in a word for the slim line: "ASAP", or the time the customer named ("18:05",
  /// "Sat 18:05" on another day: the strip over the line says the whole of it).
  String _whenWord(DateTime now) {
    if (!_named) return 'ASAP';
    final promised = _promised;
    return promised == null ? 'Time?' : whenShort(promised.millisecondsSinceEpoch, now);
  }

  /// What the order is promised, in words beside the buttons.
  String _quoteWords(DateTime now) {
    final order = widget.order;
    final drive = _drive;
    final promised = _promised;
    // a new order is quoted by what its details say now; one the hub has says the time it was promised
    final minutes = widget.fresh
        ? widget.quotes.minutesFor(_channel, at: now, promised: promised, delivery: _delivery, drive: drive)
        : order.quotedMinutes;
    if (_later) {
      // the kitchen gets its ticket ahead of the time by the quote; a time sooner than that is one the
      // kitchen was not asked about, and its ticket prints as the order is sent
      if (promised == null) return minutes > 0 ? 'The ticket prints $minutes min before its time' : '';
      final words = 'For ${whenFor(promised.millisecondsSinceEpoch, now)}';
      if (minutes <= 0) return words;
      return promised.difference(now).inMinutes < minutes
          ? '$words: sooner than the $minutes min quote'
          : '$words: the ticket prints $minutes min before';
    }
    final rush = widget.fresh ? widget.quotes.rushAt(now) : 0;
    final readyAt = widget.readyAt;
    if (widget.fresh || readyAt == null) {
      return '${_delivery ? 'There' : 'Ready'} in about $minutes min'
          '${drive != null ? ', with traffic' : ''}'
          '${rush > 0 ? ' (busy kitchen: +$rush)' : ''}';
    }
    return '${_delivery ? 'There' : 'Ready'} about ${clockTime(readyAt)}';
  }

  /// When the order is for, as buttons, always on the order (Mike, 2026-11-29: "instead of a for later
  /// toggle, provide ASAP, 15 minutes, 30 minutes, 1 hours, and later. The preset times can edited in
  /// settings", and "make that information visible in the order screen instead of hiding in the drop down
  /// menu"): **ASAP**, the location's times from now, and **Later** for a day and a time, with what that
  /// promises in words after them. A catering order always names its day and time, among what its event
  /// needs under the arrow: it has one button that says them and opens that.
  Widget _when(ThemeData theme) {
    final scheme = theme.colorScheme;
    final now = DateTime.now();
    final promised = _promised;
    final lit = _lit;
    // the kitchen has it: an order for now stays one, and an order for later keeps its time to move
    final moves = !_sent || _later;
    Widget button(String id, String label, VoidCallback? onTap) => ChoiceChip(
      key: ValueKey('when:$id'),
      label: Text(label),
      selected: lit == id,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      labelStyle: theme.textTheme.labelLarge?.copyWith(fontFeatures: PosTheme.tabular),
      onSelected: onTap == null ? null : (_) => onTap(),
    );
    if (_isCatering) {
      return Align(
        alignment: Alignment.centerLeft,
        child: ActionChip(
          key: const ValueKey('when:catering'),
          avatar: const Icon(Icons.event_outlined, size: 18),
          label: Text(promised == null ? 'Pick its day and time' : whenFor(promised.millisecondsSinceEpoch, now)),
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onPressed: open,
        ),
      );
    }
    final words = _quoteWords(now);
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        button('asap', 'ASAP', _sent ? null : _pickAsap),
        for (final minutes in widget.quotes.presets)
          button('$minutes', presetLabel(minutes), moves ? () => _pickPreset(minutes) : null),
        button(
          'later',
          lit == 'later' && promised != null ? whenFor(promised.millisecondsSinceEpoch, now) : 'Later',
          moves ? _pickLater : null,
        ),
        if (words.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 2),
            child: Text(
              words,
              key: const ValueKey('takeout-quote'),
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }

  /// The day and the time of an order for **Later**, under its buttons.
  Widget _whenPicker(ThemeData theme) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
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
          // That was the pick: the day and the time fold away, and the Later button says them (a tap on it
          // brings them back). On a phone the buttons go back under the line too, which now says the time.
          if (!_past) {
            setState(() {
              _picking = false;
              if (!_open) _timing = false;
            });
          }
        },
      ),
      if (_time == null) _hint(theme, 'when-needed', 'Pick the time it is for.'),
      if (_past) _hint(theme, 'when-past', 'That time has passed.', wrong: true),
    ],
  );

  Widget _box({
    required String key,
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    required ValueChanged<String> onChanged,
    FocusNode? focus,
    int? maxLength,
    bool words = false,
  }) {
    final theme = Theme.of(context);
    return TextField(
      key: ValueKey(key),
      controller: controller,
      focusNode: focus,
      maxLength: maxLength,
      textCapitalization: words ? TextCapitalization.words : TextCapitalization.none,
      textInputAction: TextInputAction.done,
      style: theme.textTheme.bodyLarge,
      decoration: _boxLook(hint, icon),
      onChanged: onChanged,
      onSubmitted: (_) => _commitTexts(),
    );
  }

  /// How a box of the line looks: the name's and the number's are one.
  InputDecoration _boxLook(String hint, IconData icon) {
    // a phone has no room for the signs: the words in the empty boxes say which is which
    final narrow = MediaQuery.sizeOf(context).width < 400;
    return InputDecoration(
      hintText: hint,
      isDense: true,
      counterText: '',
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      prefixIcon: narrow ? null : Icon(icon, size: 18),
      prefixIconConstraints: const BoxConstraints(minWidth: 34),
    );
  }

  /// The check and the menu, which the sheet lies over: a touch that lands in them is a touch elsewhere.
  final _under = GlobalKey();

  /// What a finger needs, across and down (docs/how-much-fits.md, "What a finger needs").
  static const _finger = 44.0;

  /// The room over and under a box of the line.
  static const _boxRoom = EdgeInsets.symmetric(vertical: 5);

  /// How far under a phone's slim line its arrow still takes a finger. The line is one row of small type,
  /// some 30 high, so that the menu keeps the room; the arrow at its end is 44 across and gets the rest of
  /// its 44 down from the strip just under the line, where nothing is drawn for it. 0 where the line is the
  /// boxes, whose arrow is 44 by 44 itself, on a bar tab, which has no arrow, and with type so large that
  /// the line is 44 high.
  double _reach(ThemeData theme) {
    if (_tab || !compact(context) || _open || _editing) return 0;
    final line = _slimTall(theme) + 1; // with the rule under it
    return line >= _finger ? 0 : _finger - line;
  }

  /// How high a phone's slim line is, as [_slim] lays it out: 7 over and under its words, and never less
  /// than its arrow of 20 with 5 around it.
  double _slimTall(ThemeData theme) {
    // (measured with a letter in it: a line of no letters comes out a point lower with large type)
    final line = TextPainter(
      text: TextSpan(text: 'A', style: theme.textTheme.bodySmall),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final words = 14 + line.height;
    line.dispose();
    return words > 30 ? words : 30;
  }

  /// Whether the buttons of when it is for are out: always where there is the room, on a phone while
  /// somebody is at them or at the rest of the details.
  bool get _whenOut => !_tab && (!compact(context) || _timing || _open);

  /// Whether the day and the time of an order for Later are out under the buttons.
  bool get _pickerOut => _whenOut && !_isCatering && _later && (_picking || _time == null || _past);

  /// The line that is always there: the name, the number, when it is for, and the arrow to the rest.
  Widget _line(ThemeData theme) {
    final scheme = theme.colorScheme;
    final tab = _tab;
    final phone = compact(context);
    // a phone shows the boxes only while somebody is at them, or at the rest of the details
    final slim = phone && !_open && !_editing;
    // When it is for is always in view where there is the room. A phone says it in a word on its slim
    // line; its buttons lie over the top of the screen while somebody is at them (see [build]), so the
    // check and the menu keep their room.
    final when = _whenOut && !phone;
    final picker = _pickerOut && !phone;
    return TapRegion(
      groupId: OrderDetails.taps,
      onTapOutside: _tapAway,
      child: Container(
        key: const ValueKey('order-details'),
        width: double.infinity,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLowest,
          border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
        ),
        child: LayoutBuilder(
          builder: (context, room) {
            // beside the boxes on a screen as wide as a tablet lying down, under them on a narrower one
            final beside = when && !phone && room.maxWidth >= 900;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (slim)
                  _slim(theme)
                else
                  Padding(
                    // (the boxes keep 5 over and under them, and the arrow has the row's whole height: it
                    // takes a finger on 44 by 44 and the row is no taller for it)
                    padding: EdgeInsets.only(left: 12, right: tab ? 12 : 4),
                    // what is typed is kept when the boxes are left for something else on the screen
                    child: Focus(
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
                            child: Container(
                              padding: _boxRoom,
                              constraints: BoxConstraints(maxWidth: beside ? 260 : 320),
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
                              child: Container(
                                padding: _boxRoom,
                                constraints: BoxConstraints(maxWidth: beside ? 200 : 240),
                                // the numbers the restaurant knows drop down under it as it is typed
                                child: PhoneBox(
                                  fieldKey: const ValueKey('takeout-phone'),
                                  controller: _phone,
                                  focusNode: _phoneFocus,
                                  source: widget.api.matchNumbers,
                                  textInputAction: TextInputAction.done,
                                  style: theme.textTheme.bodyLarge,
                                  decoration: _boxLook('Phone', Icons.phone_outlined),
                                  onChanged: _phoneChanged,
                                  onSubmitted: (_) => _commitTexts(),
                                  onPicked: _pickedNumber,
                                ),
                              ),
                            ),
                            if (beside) ...[
                              const SizedBox(width: 12),
                              Expanded(
                                flex: 10,
                                child: Padding(padding: _boxRoom, child: _when(theme)),
                              ),
                            ],
                            IconButton(
                              key: const ValueKey('details-more'),
                              tooltip: _open ? 'Close the details' : 'Channel, delivery, the customer',
                              // 44 by 44 for a finger, whatever is drawn in it (docs/how-much-fits.md)
                              style: IconButton.styleFrom(
                                minimumSize: const Size.square(_finger),
                                fixedSize: const Size.square(_finger),
                                padding: EdgeInsets.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              isSelected: _open,
                              icon: FoldArrow(out: _open),
                              onPressed: _toggle,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                if (when && !beside) Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 6), child: _when(theme)),
                if (picker) Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8), child: _whenPicker(theme)),
              ],
            );
          },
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
        // and the bonus that is due them for coming back, for whoever takes the call to say
        if (customer.backSaid case final back?)
          Text(
            back,
            key: const ValueKey('customer-back-due'),
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurface, fontWeight: FontWeight.w600),
          ),
        // or, for a number that is new, the bonus for a first visit
        if (customer.firstSaid case final first?)
          Text(
            first,
            key: const ValueKey('customer-first-due'),
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurface, fontWeight: FontWeight.w600),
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
            // A note the hub did not keep is said on the box's own edge, in place of what the box is for,
            // and stays there until the note is kept (the tick in the box tries again) or is put back as
            // the hub has it. A line under the box came with the failure and went with the next letter,
            // and moved the orders and the buttons under it both times (docs/nothing-shifts.md, "Under a
            // box").
            decoration: InputDecoration(
              labelText: 'Note about this customer',
              prefixIcon: const Icon(Icons.sticky_note_2_outlined),
              counterText: '',
              suffixIcon: _noteChanged
                  ? IconButton(
                      key: const ValueKey('customer-note-save'),
                      tooltip: _noteProblem == null ? 'Save the note now' : 'Try again',
                      icon: const Icon(Icons.check),
                      onPressed: _keeping ? null : _keepNote,
                    )
                  : null,
            ).saying(_noteProblem),
            onChanged: (_) => setState(() {
              if (!_noteChanged) _noteProblem = null; // as the hub has it: nothing is left to keep
            }),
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
    // a new catering order is quoted by what its details say now; one the hub has says its own lead
    final minutes = widget.fresh
        ? widget.quotes.minutesFor(_channel, at: now, promised: _promised, delivery: _delivery)
        : order.quotedMinutes;
    final onBook = widget.onBook;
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
              decoration: InputDecoration(
                hintText: 'Email',
                // An address that does not look like one is said on the box's own edge, and kept as it was
                // typed all the same: whoever reads it back to the customer sees it is off. A line under
                // the box came with the first letter of every address and went with its last, and moved
                // the cards under it both times (docs/nothing-shifts.md, "Under a box").
                label: email.isNotEmpty && !_mailShape.hasMatch(email)
                    ? const Text(
                        'That does not look like an email address',
                        key: ValueKey('email-odd'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    : null,
                floatingLabelBehavior: FloatingLabelBehavior.always,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                prefixIcon: const Icon(Icons.mail_outline, size: 18),
                prefixIconConstraints: const BoxConstraints(minWidth: 34),
              ),
              onChanged: (_) => setState(() {
                _emailDirty = true;
                _emailAuto = false;
              }),
              onSubmitted: (_) => _commitTexts(),
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (tables != null && tables.booked.isNotEmpty) _tablesCard(theme, tables),
        if (customer != null) ...[_customerCard(theme, customer), const SizedBox(height: 10)],
        // Three things are asked here, each by its own buttons: how the order came in, the language of its
        // papers, and (by phone) a table and no food. Each stays whole: a row too narrow for two of them
        // puts the second under the first, never half of it.
        Wrap(
          spacing: 20,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            // an order that came in by itself (the website's) keeps the channel it came on
            if (byHand)
              Wrap(
                key: const ValueKey('details-channel'),
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final c in handChannels)
                    ChoiceChip(
                      key: ValueKey('channel:$c'),
                      label: Text(channelLabel(c)),
                      selected: _channel == c,
                      onSelected: _sent ? null : (_) => _pickChannel(c),
                    ),
                ],
              ),
            Wrap(
              key: const ValueKey('details-language'),
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final (code, label) in const [('en', 'English'), ('zh', '中文')])
                  ChoiceChip(
                    key: ValueKey('locale:$code'),
                    label: Text(label),
                    selected: (order.fields['locale'] ?? 'en') == code,
                    onSelected: (_) {
                      if ((order.fields['locale'] ?? 'en') != code) widget.onFields(Changed([Fields.locale(code)]));
                    },
                  ),
              ],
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
        // When any other order is for is said on the line itself, by its buttons. A catering order is always
        // for a day and a time the customer names: they are here, with what its event needs.
        if (catering) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              key: const ValueKey('takeout-quote'),
              'The kitchen gets its ticket $minutes min before its time.',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          _whenPicker(theme),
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
    // a phone's buttons of when it is for: over the screen like the rest, and above it when both are out
    final over = compact(context) && _whenOut;
    final more = _open && !_tab;
    final reach = _reach(theme);
    return Column(
      children: [
        _line(theme),
        Expanded(
          child: LayoutBuilder(
            builder: (context, room) => Stack(
              children: [
                Positioned.fill(
                  child: KeyedSubtree(key: _under, child: widget.child),
                ),
                // the rest of the 44 down that the arrow of a phone's slim line takes a finger on
                if (reach > 0)
                  Positioned(
                    top: 0,
                    right: 0,
                    width: _finger,
                    height: reach,
                    child: TapRegion(
                      groupId: OrderDetails.taps,
                      child: ExcludeSemantics(
                        child: GestureDetector(
                          key: const ValueKey('details-more-reach'),
                          behavior: HitTestBehavior.opaque,
                          onTap: _toggle,
                        ),
                      ),
                    ),
                  ),
                // The rest of the details lies over the top of the check and the menu, as high as it needs
                // and never past the screen; they stay as they are underneath, and in reach beside it on a
                // screen wide enough. It comes out from under the line and folds back into it ([FoldAway]).
                Positioned(
                  top: 0,
                  left: 0,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: room.maxHeight,
                      maxWidth: room.maxWidth < 560 ? room.maxWidth : 520,
                      minWidth: room.maxWidth < 560 ? room.maxWidth : 520,
                    ),
                    child: TapRegion(
                      groupId: OrderDetails.taps,
                      child: FoldAway(
                        sheet: more || over
                            ? SingleChildScrollView(
                                key: ValueKey(more ? 'order-details-more' : 'order-details-when'),
                                padding: _open
                                    ? const EdgeInsets.fromLTRB(12, 10, 12, 12)
                                    : const EdgeInsets.fromLTRB(12, 6, 12, 10),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    if (over) _when(theme),
                                    if (over && _pickerOut)
                                      Padding(padding: const EdgeInsets.only(top: 6), child: _whenPicker(theme)),
                                    if (over && _open) const SizedBox(height: 10),
                                    if (more) _more(theme),
                                  ],
                                ),
                              )
                            : null,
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
