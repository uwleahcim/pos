import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../clock.dart';
import '../deliveries.dart';
import '../delivery_board.dart';
import '../live.dart';
import '../local_order.dart';
import '../order_ops.dart';
import '../outbox.dart';
import '../roster.dart';
import '../session.dart';
import '../shipday.dart';
import '../to_go_stages.dart';
import 'bar_note.dart';
import 'compact.dart';
import 'driver_picker.dart';
import 'expressive.dart';
import 'fold_away.dart';
import 'hand_over.dart';
import 'not_read.dart';
import 'one_line.dart';
import 'runs_screen.dart';
import 'say.dart';
import 'shipday_pickers.dart';
import 'theme.dart';
import 'unbroken_text.dart';

part 'deliveries/cards.dart';

/// The deliveries (docs/delivery.md): the orders that are brought to the customer, on one screen, the
/// POS's own and the ones Shipday has (docs/shipday.md), every delivery once ([DeliveryBoard]).
///
/// At the top, where the hub reads Shipday, Shipday's drivers who are on shift. Then the deliveries that
/// wait for somebody to take them, the ones one of Shipday's drivers was given and has not picked up, and
/// for each driver what they have out, each with where it goes and the number to call. Under a fold, what
/// finished in Shipday today.
///
/// A delivery is handed over in one of two ways. To the POS's own staff: tap the bags that are leaving
/// together and hand them to a driver; one that is out was delivered (the check closes, and money still
/// due is asked for first, as "Picked up" asks), or it came back. To one of Shipday's drivers: a delivery
/// taken at the POS is sent to Shipday first, by a tap that asks ([ShipdayUnsent]); one that is there is
/// given to a driver, taken back, marked as it goes, and said to be ready for pickup, each by a tap that
/// says so, on a hub that does it. The hub reads Shipday's list before it sends anything and again after,
/// and the screen says what came of it.
///
/// **Delivered** on a check that is a delivery in Shipday does both: it closes the check and ends the
/// delivery in Shipday as delivered, after a question that says so. That is for a delivery somebody
/// brought without Shipday's app.
///
/// A driver who is signed in sees their own bags first. "Runs" in the bar opens what each driver took out
/// over the day ([RunsScreen]).
///
/// It reads the open orders and the hub's picture of Shipday when the hub says one changed, and now and
/// then while the hub cannot say. Every read of Shipday's picture tells the hub that somebody is looking,
/// which makes it ask Shipday oftener. With the hub away it keeps its last picture and says it may be
/// behind; what is tapped on a check here is queued like any change to a check. It opens with the orders as
/// the list of checks last read them; a device that has read none says that they could not be read, never
/// that nothing waits (docs/one-look.md, "A place the hub could not fill").
class DeliveriesScreen extends StatefulWidget {
  const DeliveriesScreen({
    super.key,
    required this.api,
    required this.outbox,
    required this.session,
    required this.roster,
    required this.onOpen,
    this.shipday,
    this.now,
  });

  final PosApi api;
  final Outbox outbox;
  final Session session;

  /// The staff as the list of checks last read them: who a delivery can be handed to. Read again here.
  final Roster roster;

  /// Opens the order tapped; the deliveries are read again when it comes back.
  final Future<void> Function(String orderId) onOpen;

  /// Shipday's picture as the list of checks last read it, to start from.
  final ShipdayBoard? shipday;

  /// The time now, for a test.
  final DateTime Function()? now;

  /// The time now. By the hub's clock ([PosTransport.nowMs]): an order sent ahead is with the kitchen when the
  /// hub prints its ticket, by its own clock, and when a bag left is read on every screen.
  DateTime get _now => now?.call() ?? DateTime.fromMillisecondsSinceEpoch(api.nowMs());

  @override
  State<DeliveriesScreen> createState() => _DeliveriesScreenState();
}

class _DeliveriesScreenState extends State<DeliveriesScreen> {
  List<Order> _orders = const [];
  Deliveries _deliveries = const Deliveries();
  DeliveryBoard _board = const DeliveryBoard();
  late Roster _roster = widget.roster;
  late ShipdayBoard? _shipday = widget.shipday; // as the hub last said it: off, unread, or a picture
  ShipdayBoard? _shipdayDrawn;
  final _leaving = <String>{}; // the waiting orders tapped to leave together
  String _drawn = ''; // what the screen says now, to tell whether it has to be drawn again
  bool _read = false; // the open orders are known: read here, or by the list of checks before
  String? _failed; // why the last read gave nothing
  bool _away = false; // because no hub answered it
  Unread? _notRead; // the same for the middle of the screen, where nothing is known yet
  bool _busy = false; // a tap on a check is being written
  bool _asking = false; // "Ask Shipday now" is under way
  bool _showDone = false;
  final _changing = <int>{}; // the deliveries a change in Shipday is under way for
  final _sending = <String>{}; // the checks that are being sent to Shipday
  late final _poll = SafetyPoll(widget.api.live);
  late final _reader = Paced(const Duration(seconds: 1), _load);
  late final _shipdayReader = Paced(const Duration(seconds: 2), _loadShipday);
  StreamSubscription<LiveChange>? _live;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.api.ordersHeld(status: 'open') case final held?) {
      _orders = held;
      _read = true;
      _draw();
    }
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!_poll.due()) return;
      unawaited(_reader.now(must: false));
      unawaited(_shipdayReader.now(must: false));
    });
    _live = widget.api.live.changes.listen((change) {
      if (change.anyOrder) _reader();
      // a check that changed may be the one a delivery is: the hub puts the two together when it is asked
      if (change.shipday || change.anyOrder) _shipdayReader();
      // somebody who drives was added or left, or this device had the list from its own copy while no hub answered
      if (change.settings || change.everything) unawaited(_readRoster());
    });
    unawaited(_reader.now());
    unawaited(_shipdayReader.now());
    unawaited(_readRoster());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _live?.cancel();
    _reader.cancel();
    _shipdayReader.cancel();
    super.dispose();
  }

  Future<void> _readRoster() async {
    try {
      final roster = await widget.api.staff();
      if (mounted && !identical(roster, _roster)) setState(() => _roster = roster);
    } on ApiException {
      // keeps what the list of checks read
    }
  }

  Future<void> _load() async {
    _poll.asked();
    try {
      // what this device wrote before the read began is in it: only what came after is laid on top
      final mark = widget.outbox.readMark;
      final orders = await widget.api.listOrders(status: 'open');
      if (!mounted) return;
      for (final order in orders) {
        widget.outbox.seen(order.orderId, mark);
      }
      _orders = orders;
      _read = true;
      _failed = null;
    } on ApiException catch (err) {
      _poll.missed();
      if (!mounted) return;
      _failed = whyNot(err);
      _away = err.away;
      _notRead = unread(err, 'The deliveries', said: true);
    }
    _draw();
  }

  /// The hub's picture of Shipday: the very same object as last time while nothing changed there, and null
  /// from a hub older than reading Shipday. With the hub away the last picture stays: the line about the
  /// hub at the top says the rest.
  Future<void> _loadShipday() async {
    try {
      final board = await widget.api.shipday(looking: true);
      if (!mounted) return;
      _shipday = board;
      _draw();
    } on ApiException {
      // the orders' own read says that the hub is away. Shipday's change is told once: what was lost is asked for again
      _poll.missed();
    }
  }

  /// The picture the hub answered a change in Shipday with.
  void _takeShipday(ShipdayBoard? board) {
    if (board == null) return;
    _shipday = board;
    _draw();
  }

  /// Works out the deliveries, with what was tapped on this device and is not on the hub yet, and draws
  /// them again only when they read differently: a table's check changing is nothing to this screen.
  void _draw() {
    final now = widget._now;
    final deliveries = deliveriesOf([
      for (final order in _orders) withLocalOps(order, widget.outbox.localOps(order.orderId)),
    ], now);
    final board = deliveryBoardOf(deliveries, _shipday);
    _leaving.removeWhere((id) => !board.waiting.any((row) => row.order?.orderId == id && canLeave(row.order!, now)));
    final says = [
      _read,
      _failed,
      _notRead?.words,
      _leaving.join(','),
      for (final o in deliveries.waiting)
        [
          o.orderId,
          o.orderNo,
          o.customerName,
          o.event.words,
          waitingWords(o, now),
          o.promisedAt,
          moneyWords(o),
          o.shipdaySays,
        ],
      for (final load in deliveries.out)
        for (final o in load.orders)
          [
            o.orderId,
            load.driverId,
            load.name,
            o.orderNo,
            o.customerName,
            o.event.words,
            o.outAt,
            moneyWords(o),
            o.shipdaySays,
          ],
    ].join('\x1e');
    if (says == _drawn && identical(_shipday, _shipdayDrawn)) return;
    setState(() {
      _deliveries = deliveries;
      _board = board;
      _drawn = says;
      _shipdayDrawn = _shipday;
    });
  }

  String? get _by => widget.session.staff?.name;

  String? get _staffId => widget.session.staff?.staffId;

  Future<void> _write(Future<void> Function() change) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await change();
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _draw();
        unawaited(_reader.now());
      }
    }
  }

  /// The bags tapped leave together with whoever is picked: one run, so they carry the same moment.
  Future<void> _sendOut() async {
    final going = [
      for (final row in _board.waiting)
        if (row.order case final order? when _leaving.contains(order.orderId)) order,
    ];
    if (going.isEmpty) return;
    final driver = await DriverPicker.ask(
      context,
      drivers: _roster.drivers,
      deliveries: _deliveries,
      bags: going.length,
    );
    if (driver == null || !mounted) return;
    final at = widget._now.millisecondsSinceEpoch;
    await _write(() async {
      for (final order in going) {
        await widget.outbox.addAll(order.orderId, [fieldsOp(outFields(driver, at), by: _by, byId: _staffId)]);
      }
      _leaving.clear();
    });
    if (!mounted) return;
    final bags = going.length == 1 ? '#${going.single.orderNo ?? '…'}' : '${going.length} orders';
    ScaffoldMessenger.of(context).say(
      SnackBar(
        key: const ValueKey('deliveries-said'),
        content: Text('$bags out with ${driver.name}.', key: const ValueKey('deliveries-said-words')),
      ),
    );
  }

  /// It was delivered: the check closes, and money still due is asked for first. Where the check is a
  /// delivery in Shipday that can be marked delivered from where it stands, Shipday is told too, after a
  /// question that says so: that ends the delivery there, and cannot be taken back from the POS.
  Future<void> _delivered(DeliveryRow row) async {
    final order = row.order;
    if (order == null) return;
    final theirs = row.shipday;
    final staffId = _staffId;
    final tells =
        theirs != null &&
        staffId != null &&
        (_board.shipday?.marks ?? false) &&
        theirs.steps.contains('ALREADY_DELIVERED') &&
        !_changing.contains(theirs.id);
    if (tells) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          key: const ValueKey('deliveries-delivered'),
          title: const Text('Delivered?'),
          scrollable: true,
          content: Text(
            "${_title(order)} is closed as delivered, and its delivery leaves Shipday's active deliveries as "
            'Delivered. That cannot be taken back from the POS.',
            key: const ValueKey('deliveries-delivered-words'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
            FilledButton(
              key: const ValueKey('deliveries-delivered-yes'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Delivered'),
            ),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    var closed = false;
    await _write(() async {
      closed = await setToGoStage(context, outbox: widget.outbox, order: order, stage: 'picked_up', by: _by);
    });
    // whoever was asked for the money backed out: nothing was written, and Shipday is told nothing
    if (!closed || !tells || !mounted) return;
    await _change(
      theirs,
      (staffId) => widget.api.shipdayMark(theirs.id, 'ALREADY_DELIVERED', was: theirs.state, staffId: staffId),
      'Delivered. Shipday has it as delivered too.',
      otherwise: (words, {required maybe}) =>
          'The check is closed as delivered. The delivery in Shipday ${maybe ? 'may not be' : 'is not'}: $words',
    );
  }

  Future<void> _cameBack(Order order) =>
      _write(() => widget.outbox.addAll(order.orderId, [fieldsOp(backFields, by: _by, byId: _staffId)]));

  Future<void> _open(String orderId) async {
    await widget.onOpen(orderId);
    if (!mounted) return;
    unawaited(_reader.now());
    unawaited(_shipdayReader.now());
  }

  /// Shipday is asked now, out of the hub's own turn, and the screen says what came of it.
  Future<void> _askNow() async {
    if (_asking) return;
    setState(() => _asking = true);
    String words;
    try {
      final asked = await widget.api.shipdayAsk();
      if (!mounted) return;
      words = asked.words;
      _takeShipday(asked.board);
    } on ApiException catch (err) {
      if (!mounted) return;
      words = switch (err.status) {
        409 => 'This hub has no key for Shipday.',
        404 || 405 => 'This hub is older than reading Shipday. Update it first.',
        _ => notDone(err, 'Shipday was not asked'),
      };
    } finally {
      if (mounted) setState(() => _asking = false);
    }
    if (!mounted) return;
    _say(words, bad: false);
    unawaited(_shipdayReader.now());
  }

  /// A delivery taken at the POS is sent to Shipday, after a question that says what that does and what
  /// Shipday is sent: it makes a real delivery there. The hub reads Shipday's list first, so that a check
  /// is never there twice, and the screen says what came of it.
  Future<void> _send(ShipdayUnsent delivery) async {
    final staffId = _staffId;
    if (staffId == null || _sending.contains(delivery.orderId)) return;
    final pickup = _board.shipday?.pickup;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('shipday-send'),
        title: const Text('Send to Shipday?'),
        content: SingleChildScrollView(
          child: Text(
            [
              'This makes a real delivery in Shipday for ${delivery.title}'
                  '${delivery.orderNo == null || delivery.name.trim().isEmpty ? '' : ' (check #${delivery.orderNo})'}. '
                  'A driver can be given it there.',
              "Shipday gets the customer's name, address and phone number, the dishes and the total, and "
                  '${delivery.moneyTold}.'
                  '${pickup == null || !pickup.known ? '' : ' The driver picks it up at ${pickup.words}.'}',
              'Shipday may text the customer, as your Shipday account is set. One sent by mistake is ended '
                  'in Shipday.',
            ].join('\n\n'),
            key: const ValueKey('shipday-send-words'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('shipday-send-yes'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Send to Shipday'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted || _sending.contains(delivery.orderId)) return;
    setState(() => _sending.add(delivery.orderId));
    String words;
    var bad = false;
    try {
      final sent = await widget.api.shipdaySend(delivery.orderId, staffId: staffId);
      if (!mounted) return;
      _takeShipday(sent.board);
      words = sent.words;
      bad = sent.bad;
    } on ApiException catch (err) {
      if (!mounted) return;
      bad = true;
      words = switch ((err.status, err.word)) {
        (409, _) => 'This hub has no key for Shipday. Nothing was sent.',
        (404, Refusal.unknownStaff) => 'The hub does not know who is signed in. Nothing was sent.',
        (404, Refusal.unknownOrder) => 'The hub does not know that check. Nothing was sent.',
        (404 || 405, _) => 'This hub is older than sending to Shipday. Update it first (sudo hubctl update).',
        // (the hub asks Shipday first and writes down after: one that failed on it may have sent it as well)
        _ when err.unsure || err.faulted => '${whyNot(err)}. It may have been sent: look before sending again.',
        _ => notDone(err, 'nothing was sent'),
      };
    } finally {
      if (mounted) setState(() => _sending.remove(delivery.orderId));
    }
    if (!mounted) return;
    _say(words, bad: bad);
    unawaited(_shipdayReader.now());
  }

  /// What came of a tap that asked Shipday for something, at the foot of the screen: longer, and in the
  /// colour of trouble, where it went wrong.
  void _say(String words, {required bool bad}) {
    final scheme = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context).say(
      SnackBar(
        key: const ValueKey('shipday-said'),
        backgroundColor: bad ? scheme.errorContainer : null,
        duration: Duration(seconds: bad ? 8 : 4),
        content: Text(
          words,
          key: const ValueKey('shipday-said-words'),
          style: bad ? TextStyle(color: scheme.onErrorContainer) : null,
        ),
      ),
    );
  }

  /// Who takes it: one of Shipday's drivers is picked, and the delivery is given to them in Shipday.
  Future<void> _give(ShipdayOrder order) async {
    final board = _board.shipday;
    if (board == null) return;
    final driver = await ShipdayDriverPicker.ask(context, order: order, board: board);
    if (driver == null || !mounted) return;
    await _change(
      order,
      (staffId) => widget.api.shipdayGive(order.id, driver.id, staffId: staffId),
      'Given to ${driver.called}.',
    );
  }

  /// Taken back from the driver who has it, after a tap that says so: nobody has it then.
  Future<void> _takeBack(ShipdayOrder order) async {
    final driver = order.driver;
    if (driver == null) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('shipday-back'),
        title: Text('Take it back from ${driver.called}?'),
        scrollable: true,
        content: Text(
          "${order.title}'s delivery goes back to waiting for a driver. Shipday tells ${driver.called}.",
          key: const ValueKey('shipday-back-words'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('shipday-back-yes'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Take it back'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _change(
      order,
      (staffId) => widget.api.shipdayTakeBack(order.id, driver.id, staffId: staffId),
      'Taken back from ${driver.called}. Nobody has it now.',
    );
  }

  /// Marked as it goes: one of the steps the hub lists for it is picked, and Shipday is told. A mark that
  /// ends the delivery (delivered, failed, incomplete) asks first: it cannot be taken back from here.
  Future<void> _mark(ShipdayOrder order) async {
    final step = await ShipdayStepPicker.ask(context, order: order);
    if (step == null || !mounted) return;
    if (shipdayEnds.contains(step)) {
      final as = shipdayStateWords(step).toLowerCase();
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          key: const ValueKey('shipday-end'),
          title: Text('Mark it $as?'),
          scrollable: true,
          content: Text(
            [
              "${order.title}'s delivery leaves Shipday's active deliveries as ${shipdayStateWords(step)}. "
                  'That cannot be taken back from the POS.',
              // where Shipday moves the checks, its check follows a delivery that was made
              if (step == 'ALREADY_DELIVERED' &&
                  (_board.shipday?.movesChecks ?? false) &&
                  order.check?.status == 'open')
                '${order.check!.named} follows: it is closed as delivered, unless money is still due on it.',
            ].join(' '),
            key: const ValueKey('shipday-end-words'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
            FilledButton(
              key: const ValueKey('shipday-end-yes'),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text('Mark $as'),
            ),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    await _change(
      order,
      (staffId) => widget.api.shipdayMark(order.id, step, was: order.state, staffId: staffId),
      shipdayMarkedWords(step),
    );
  }

  /// Said to be ready for pickup: the food is made and waits for its driver. Sent on the tap, like a
  /// driver's own steps. Shipday's list never shows it, so its own answer is what the screen goes by.
  /// Where the hub marked the delivery's check Ready with it, the screen says so: the tap was on Shipday's
  /// button, and the check moved.
  Future<void> _ready(ShipdayOrder order) {
    final number = order.check?.orderNo;
    final check = number == null ? 'its check' : 'check #$number';
    return _change(
      order,
      (staffId) => widget.api.shipdayReady(order.id, staffId: staffId),
      'Shipday was told it is ready for pickup.',
      listed: false,
      didMore: (changed) =>
          changed.markedReady ? 'Shipday was told it is ready for pickup, and $check is marked Ready.' : null,
    );
  }

  /// One change in Shipday that a tap asked for: the hub is asked, the screen takes the picture it answers
  /// with, and says what came of it. [listed] is false for a change Shipday's list has no place for.
  /// [otherwise] words what went wrong where the tap did more than this one change: `maybe`, where it may have
  /// been done in Shipday all the same. [didMore] words what
  /// was done where the hub's answer says more came of it than [did]; null from it leaves [did].
  Future<void> _change(
    ShipdayOrder order,
    Future<ShipdayChanged> Function(String staffId) ask,
    String did, {
    bool listed = true,
    String Function(String words, {required bool maybe})? otherwise,
    String? Function(ShipdayChanged changed)? didMore,
  }) async {
    final staffId = _staffId;
    if (staffId == null || _changing.contains(order.id)) return;
    setState(() => _changing.add(order.id));
    String words;
    var bad = false, maybe = false;
    try {
      final changed = await ask(staffId);
      if (!mounted) return;
      final board = changed.board;
      _takeShipday(board);
      final now = board?.orders.where((each) => each.id == order.id).firstOrNull;
      words = changed.words(didMore?.call(changed) ?? did, order: now, listed: listed);
      bad = changed.bad;
    } on ApiException catch (err) {
      if (!mounted) return;
      bad = true;
      // (the hub asks Shipday first and writes down after: one that failed on it may have done it as well)
      maybe = err.unsure || err.faulted;
      words = switch ((err.status, err.word)) {
        (409, _) => 'This hub has no key for Shipday. Nothing was changed.',
        (404, Refusal.unknownStaff) => 'The hub does not know who is signed in. Nothing was changed.',
        (404 || 405, _) => 'This hub only reads Shipday. Update it first (sudo hubctl update).',
        _ when maybe => '${whyNot(err)}. It may have been done: look before trying again.',
        _ => notDone(err, 'nothing was changed'),
      };
    } finally {
      if (mounted) setState(() => _changing.remove(order.id));
    }
    if (!mounted) return;
    _say(bad && otherwise != null ? otherwise(words, maybe: maybe) : words, bad: bad);
    unawaited(_shipdayReader.now());
  }

  /// What can be done in Shipday with [order] from where it stands, by whoever is signed in, on this hub.
  /// One whose check [left] with somebody is not handed to a driver or said to be ready any more: the bag
  /// is gone.
  _ShipdayTaps _tapsFor(ShipdayOrder order, {bool left = false}) {
    final board = _board.shipday;
    final signedIn = _staffId != null;
    final gives = signedIn && (board?.givesToDrivers ?? false);
    return _ShipdayTaps(
      onGive: gives && !left && order.canBeGiven ? () => _give(order) : null,
      onTakeBack: gives && order.canBeTakenBack ? () => _takeBack(order) : null,
      onMark: signedIn && (board?.marks ?? false) && order.canBeMarked ? () => _mark(order) : null,
      onReady: signedIn && !left && (board?.saysReady ?? false) && order.canBeSaidReady ? () => _ready(order) : null,
      busy: _changing.contains(order.id),
    );
  }

  /// One delivery as a card: its check where it has one, with what Shipday says of it; else Shipday's own.
  Widget _card(DeliveryRow row, DateTime now, {bool selects = false, bool out = false}) {
    final theirs = row.shipday;
    final order = row.order;
    if (order == null) {
      return _ShipdayCard(
        key: ValueKey('shipday-order-${theirs!.id}'),
        order: theirs,
        taps: _tapsFor(theirs),
        onOpen: (check) => _open(check.orderId),
      );
    }
    final unsent = row.unsent;
    final leaving = _leaving.contains(order.orderId);
    return _CheckCard(
      key: ValueKey('${out ? 'out' : 'waiting'}-${order.orderId}'),
      row: row,
      now: now,
      out: out,
      selects: selects,
      leaving: leaving,
      busy: _busy,
      shipdayOn: _board.shipday != null,
      taps: theirs == null ? null : _tapsFor(theirs, left: order.isOut),
      sending: _sending.contains(order.orderId),
      onSend: unsent != null && unsent.canBeSent && _staffId != null ? () => _send(unsent) : null,
      onTap: !selects || !canLeave(order, now) || _busy
          ? null
          : () {
              setState(() => leaving ? _leaving.remove(order.orderId) : _leaving.add(order.orderId));
              _draw();
            },
      onDelivered: () => _delivered(row),
      onBack: () => _cameBack(order),
      onOpen: () => _open(order.orderId),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final now = widget._now;
    final board = _board;
    final shipday = board.shipday; // Shipday's picture, once it has answered
    final hub = _shipday; // what the hub says of Shipday at all: no key, not answered yet, or the picture
    final me = _staffId;
    final working = shipday?.onShift ?? const <ShipdayDriver>[];
    final off = shipday?.offShift ?? const <ShipdayDriver>[];
    final drivers = <Widget>[
      if (shipday != null) ...[
        _Heading(
          key: const ValueKey('shipday-drivers'),
          title: 'Shipday drivers on shift',
          count: working.length,
          under: shipday.drivers.isEmpty
              ? 'Shipday lists no driver.'
              : working.isEmpty
              ? 'No driver is on shift in Shipday.'
              : null,
        ),
        if (working.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final driver in working) _DriverChip(key: ValueKey('shipday-driver-${driver.id}'), driver),
              ],
            ),
          ),
        if (off.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 4),
            child: Text(
              'Off shift: ${[for (final driver in off.take(8)) driver.called].join(', ')}'
              '${off.length > 8 ? ' and ${off.length - 8} more' : ''}',
              key: const ValueKey('shipday-off-shift'),
              style: quiet,
            ),
          ),
      ] else if (hub != null && hub.on)
        // a key that Shipday has not answered with yet: the line at the top says why, where it has said
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
          child: Text(
            hub.trouble == null ? 'Asking Shipday…' : 'Shipday has not answered yet.',
            key: const ValueKey('shipday-unread'),
            style: quiet,
          ),
        ),
    ];
    final lacksPickup = board.waiting.any((row) => row.unsent?.why == 'no_pickup');
    final waiting = <Widget>[
      _Heading(
        key: const ValueKey('deliveries-waiting'),
        title: 'Waiting',
        count: board.waiting.length,
        // (it stays while bags are picked: gone at the first tap, every card moved up from under the finger)
        under: board.waiting.isEmpty
            ? 'Nothing is waiting to leave.'
            : shipday == null
            ? 'Tap the bags that are leaving, then hand them to a driver.'
            : 'Tap the bags your own staff take, then hand them over. Give to a driver hands one to a Shipday '
                  'driver.',
      ),
      if (lacksPickup)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
          child: Text(
            "Shipday needs ${shipday?.pickup?.lacks ?? "the restaurant's name and address"} before a delivery "
            'can be sent to it. A manager types it under Location, Shipday pickup.',
            key: const ValueKey('shipday-pickup-lacks'),
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
          ),
        ),
      for (final row in board.waiting) _card(row, now, selects: true),
    ];
    final given = <Widget>[
      if (shipday != null) ...[
        _Heading(
          key: const ValueKey('deliveries-given'),
          title: 'With a Shipday driver',
          count: board.given.length,
          under: board.given.isEmpty ? 'Nothing is waiting to be picked up.' : 'Given to a driver, not picked up yet.',
        ),
        for (final row in board.given) _card(row, now),
      ],
    ];
    final out = <Widget>[
      _Heading(
        key: const ValueKey('deliveries-out'),
        title: 'Out',
        count: board.outCount,
        under: board.out.isEmpty ? 'No driver has anything out.' : null,
      ),
      for (final load in board.mineFirst(me)) ...[
        Padding(
          key: ValueKey('driver-load:${load.driverId}'),
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
          child: UnbrokenText(
            [
              load.driverId == me && me != null
                  ? 'You'
                  : load.name.isEmpty
                  ? (isShipdayDriver(load.driverId) ? 'A Shipday driver' : 'No driver named')
                  : driverCalled(load.name, load.driverId),
              '${load.rows.length} out',
              if (load.since != null) 'since ${clockTime(load.since!)}',
            ].join(' · '),
            style: theme.textTheme.titleSmall,
          ),
        ),
        for (final row in load.rows) _card(row, now, out: true),
      ],
      if (board.other.isNotEmpty) ...[
        _Heading(key: const ValueKey('shipday-others'), title: 'Other, in Shipday', count: board.other.length),
        for (final row in board.other) _card(row, now),
      ],
    ];
    final done = <Widget>[
      if (shipday != null) ...[
        InkWell(
          key: const ValueKey('shipday-done'),
          onTap: shipday.done.isEmpty ? null : () => setState(() => _showDone = !_showDone),
          borderRadius: BorderRadius.circular(8),
          child: Row(
            children: [
              Expanded(
                child: _Heading(
                  title: 'Finished in Shipday today',
                  count: shipday.done.length,
                  under: shipday.done.isEmpty ? 'Nothing has finished yet.' : null,
                ),
              ),
              if (shipday.done.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FoldArrow(out: _showDone, color: scheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
        Unfold(
          open: _showDone,
          builder: (context) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final order in shipday.done)
                _ShipdayCard(
                  key: ValueKey('shipday-order-${order.id}'),
                  order: order,
                  taps: _tapsFor(order),
                  onOpen: (check) => _open(check.orderId),
                ),
            ],
          ),
        ),
      ],
    ];
    final foot = <Widget>[
      if (shipday != null) ...[
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(_shipdayFoot(shipday), key: const ValueKey('shipday-foot'), style: quiet),
        ),
      ],
    ];
    void openRuns() => Navigator.of(context).push(
      PosPageRoute<void>(
        builder: (_) => RunsScreen(api: widget.api, session: widget.session),
      ),
    );
    // With nothing read the middle says so, with what a hub said that would not give it: all the bar adds is that
    // no hub answers, and there is nothing that may be behind.
    final failed = _read || _away ? _failed : null;
    return Scaffold(
      // While the hub is not answering the bar says so, in its colour and under its title: the lists under
      // it stay where they are (bar_note.dart).
      appBar: AppBar(
        backgroundColor: awayBarColor(context, away: failed != null),
        title: _read
            ? failedTitle('Deliveries', failed, noteKey: const ValueKey('deliveries-away'))
            : BarTitle(
                title: const OneLine('Deliveries'),
                note: failed,
                briefer: failed == null ? const [] : brieferOf(failed),
                noteKey: const ValueKey('deliveries-away'),
              ),
        actions: [
          if (hub != null && hub.on)
            _asking
                ? const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14),
                    child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : IconButton(
                    key: const ValueKey('shipday-ask'),
                    tooltip: 'Ask Shipday now',
                    onPressed: _askNow,
                    icon: const Icon(Icons.refresh),
                  ),
          // what each driver took out over the day, bag by bag: its word where the bar has room, and on a
          // phone a sign with that name, as every bar there (the word cost the title the line under it
          // that says the hub is away)
          if (compact(context))
            IconButton(
              key: const ValueKey('deliveries-runs'),
              tooltip: 'Runs',
              onPressed: openRuns,
              icon: const Icon(Icons.route_outlined),
            )
          else
            TextButton(key: const ValueKey('deliveries-runs'), onPressed: openRuns, child: const Text('Runs')),
          const SizedBox(width: 4),
        ],
      ),
      body: !_read
          ? (_notRead != null
                ? NotRead.because(
                    _notRead!,
                    key: const ValueKey('deliveries-not-read'),
                    onAgain: () {
                      _notRead = null; // reading again, and it shows
                      _draw();
                      unawaited(_reader.now());
                    },
                  )
                : const Center(child: ExpressiveLoadingIndicator()))
          : Column(
              children: [
                if (hub != null && hub.on && hub.trouble != null)
                  _Banner(
                    key: const ValueKey('shipday-trouble'),
                    words: [
                      hub.trouble!.words,
                      if (hub.read)
                        hub.trouble!.sinceMs == null
                            ? 'What is listed of Shipday here is what it last said.'
                            : 'What is listed of Shipday here is what it said before '
                                  '${clockTime(hub.trouble!.sinceMs!)}.',
                    ].join(' '),
                    color: scheme.errorContainer,
                    on: scheme.onErrorContainer,
                  ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      // side by side where there is the width for two lists: what waits beside what somebody
                      // has; one under the other on a phone
                      if (box.maxWidth >= 760) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: ListView(
                                key: const ValueKey('deliveries-left'),
                                padding: const EdgeInsets.fromLTRB(16, 8, 8, 96),
                                children: [...drivers, ...waiting, ...foot],
                              ),
                            ),
                            Expanded(
                              child: ListView(
                                key: const ValueKey('deliveries-right'),
                                padding: const EdgeInsets.fromLTRB(8, 8, 16, 96),
                                children: [...given, ...out, ...done],
                              ),
                            ),
                          ],
                        );
                      }
                      return ListView(
                        key: const ValueKey('deliveries-list'),
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                        children: [
                          ...drivers,
                          ...waiting,
                          ...given,
                          if (given.isEmpty) const SizedBox(height: 8),
                          ...out,
                          ...done,
                          ...foot,
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
      // the one thing to do with the bags tapped, where a thumb reaches it
      floatingActionButton: _leaving.isEmpty
          ? null
          : FloatingActionButton.extended(
              key: const ValueKey('deliveries-send'),
              onPressed: _busy ? null : _sendOut,
              icon: const Icon(Icons.delivery_dining_outlined),
              label: Text(_leaving.length == 1 ? 'Out with…' : '${_leaving.length} out with…'),
            ),
    );
  }
}

/// What the screen says at its foot of what this hub does with Shipday, and what it leaves to Shipday's
/// own app.
String _shipdayFoot(ShipdayBoard board) => [
  if (board.givesToDrivers && board.marks)
    "A delivery in Shipday is given to a driver and marked as it goes (picked up, delivered) here or in Shipday's "
        'own app. A mark made by mistake is put right in Shipday.'
  else if (board.marks)
    "A delivery in Shipday is marked as it goes (picked up, delivered) here or in Shipday's own app, and given to "
        "a driver in Shipday's app."
  else if (board.givesToDrivers)
    "A delivery in Shipday is given to a driver here or in Shipday's own app. It is marked as it goes (picked up, "
        "delivered) in Shipday's app for now."
  else
    "This screen only reads Shipday. A delivery is given to a Shipday driver, and marked as it goes, in Shipday's "
        'own app for now.',
  if (board.marks)
    'Delivered on a check that is in Shipday closes the check and ends the delivery there, for one somebody '
        "brought without Shipday's app.",
  if (board.saysReady && board.tellsReady)
    board.readyMarks
        ? 'Ready goes both ways: a delivery whose check is marked Ready on the POS is told to Shipday as '
              'ready for pickup by itself, and Ready for pickup on a card marks its check Ready.'
        : 'A delivery whose check is marked Ready on the POS is told to Shipday as ready for pickup by itself. '
              'The Ready for pickup button stays for the odd one.'
  else if (board.saysReady)
    board.readyMarks
        ? 'Ready for pickup tells Shipday the food is made and waits for its driver, and marks its check Ready.'
        : 'Ready for pickup tells Shipday the food is made and waits for its driver.',
  if (board.movesChecks)
    'What Shipday says moves the check: picked up takes it Out, and delivered closes it unless money '
        'is still due.',
  if (board.sends)
    'A delivery taken at the POS goes to Shipday only when somebody taps Send to Shipday. What changes '
        'on its check afterwards is not told to Shipday.',
  if (board.eta == 'plan')
    "Shipday does not tell this account how far away a delivery is: that is part of Shipday's higher plans.",
].join(' ');

/// A line across the top of the screen: something is wrong, and what is shown may be behind.
class _Banner extends StatelessWidget {
  const _Banner({super.key, required this.words, required this.color, required this.on});

  final String words;
  final Color color;
  final Color on;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    color: color,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    child: UnbrokenText(words, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: on)),
  );
}

/// The title of one of the lists with how many are in it, and a line under it when there is one to say.
class _Heading extends StatelessWidget {
  const _Heading({super.key, required this.title, required this.count, this.under});

  final String title;
  final int count;
  final String? under;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$title · $count', style: theme.textTheme.titleMedium?.copyWith(color: scheme.primary)),
          if (under != null) Text(under!, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

/// One of Shipday's drivers who is on shift, with how many deliveries they have that are not finished.
class _DriverChip extends StatelessWidget {
  const _DriverChip(this.driver, {super.key});

  final ShipdayDriver driver;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final free = driver.orders == 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 5, 6, 5),
      decoration: BoxDecoration(
        color: free ? scheme.surface : scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: free ? scheme.outlineVariant : scheme.secondaryContainer),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(driver.called, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelLarge),
          ),
          const SizedBox(width: 8),
          Container(
            constraints: const BoxConstraints(minWidth: 24),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: free ? scheme.surfaceContainerHighest : scheme.secondary,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              free ? 'free' : '${driver.orders}',
              textAlign: TextAlign.center,
              semanticsLabel: free ? 'free' : '${driver.orders} out',
              style: theme.textTheme.labelMedium?.copyWith(
                color: free ? scheme.onSurfaceVariant : scheme.onSecondary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// What every card of a check says of it: where it goes, and the note for the driver.
List<Widget> _whereTo(ThemeData theme, Order order) {
  final event = order.event;
  final soft = theme.colorScheme.onSurfaceVariant;
  return [
    Text(
      event.address.isEmpty ? 'No address was given' : event.address,
      style: theme.textTheme.bodyMedium?.copyWith(color: event.address.isEmpty ? theme.colorScheme.error : null),
    ),
    if (event.note.isNotEmpty) Text(event.note, style: theme.textTheme.bodySmall?.copyWith(color: soft)),
  ];
}

String _title(Order order) =>
    ['#${order.orderNo ?? '…'}', if (order.customerName.trim().isNotEmpty) order.customerName.trim()].join(' ');

/// What Shipday said of a delivery that its check does not say itself (docs/shipday.md, "Shipday moves the
/// check"): delivered while the check stays open for its money, failed, or picked up while the POS never sent
/// it out. Somebody has to do something about each, so it stands out from the grey of the line above.
List<Widget> _shipdaySays(ThemeData theme, Order order) => [
  if (order.shipdaySays case final said?)
    Text(
      said,
      key: ValueKey('shipday-says-${order.orderId}'),
      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w600),
    ),
];

/// What can be done in Shipday with one delivery from where it stands: each null where it cannot be, or
/// the hub does not do it, or nobody is signed in.
class _ShipdayTaps {
  const _ShipdayTaps({this.onGive, this.onTakeBack, this.onMark, this.onReady, this.busy = false});

  /// Opens the list of Shipday's drivers to give it to one.
  final VoidCallback? onGive;

  /// Asks whether to take it back from its driver.
  final VoidCallback? onTakeBack;

  /// Opens what it can be marked as from where it stands.
  final VoidCallback? onMark;

  /// Tells Shipday it is ready for pickup; null once that was said.
  final VoidCallback? onReady;

  /// A change is under way for it: the hub is asking Shipday.
  final bool busy;
}

ButtonStyle _strong() =>
    FilledButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 12));

ButtonStyle _plain() =>
    TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8));

/// The buttons that change a delivery in Shipday, for the foot of its card: Give to a driver, Ready for
/// pickup, Mark… and Take it back, each only where it can be done; or that the hub is asking Shipday. The
/// one thing left to say of a delivery stands out, and the rest are quiet beside it; all of them are
/// [quiet] on a card whose own button stands out already.
List<Widget> _shipdayButtons(BuildContext context, ShipdayOrder order, _ShipdayTaps taps, {bool quiet = false}) {
  final theme = Theme.of(context);
  final soft = theme.colorScheme.onSurfaceVariant;
  if (taps.busy) {
    return [
      Padding(
        key: ValueKey('shipday-busy-${order.id}'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 8),
            Flexible(
              child: Text('Asking Shipday…', style: theme.textTheme.labelLarge?.copyWith(color: soft)),
            ),
          ],
        ),
      ),
    ];
  }
  final onGive = taps.onGive, onReady = taps.onReady, onMark = taps.onMark, onTakeBack = taps.onTakeBack;
  return [
    if (onGive != null)
      quiet
          ? TextButton.icon(
              key: ValueKey('shipday-give-${order.id}'),
              style: _plain(),
              onPressed: onGive,
              icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
              label: const Text('Give to a driver'),
            )
          : FilledButton.tonalIcon(
              key: ValueKey('shipday-give-${order.id}'),
              style: _strong(),
              onPressed: onGive,
              icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
              label: const Text('Give to a driver'),
            ),
    if (onReady != null)
      // what the restaurant itself has to say of a delivery: it stands out once the delivery has its
      // driver, and is quiet on one that waits for a driver first
      onGive == null && !quiet
          ? FilledButton.tonalIcon(
              key: ValueKey('shipday-ready-${order.id}'),
              style: _strong(),
              onPressed: onReady,
              icon: const Icon(Icons.shopping_bag_outlined, size: 18),
              label: const Text('Ready for pickup'),
            )
          : TextButton.icon(
              key: ValueKey('shipday-ready-${order.id}'),
              style: _plain(),
              onPressed: onReady,
              icon: const Icon(Icons.shopping_bag_outlined, size: 18),
              label: const Text('Ready for pickup'),
            ),
    if (onMark != null)
      // a driver's own steps: the button stands out where it is the one thing left to say of the delivery
      onGive == null && onReady == null && !quiet
          ? FilledButton.tonalIcon(
              key: ValueKey('shipday-mark-${order.id}'),
              style: _strong(),
              onPressed: onMark,
              icon: const Icon(Icons.flag_outlined, size: 18),
              label: const Text('Mark…'),
            )
          : TextButton.icon(
              key: ValueKey('shipday-mark-${order.id}'),
              style: _plain(),
              onPressed: onMark,
              icon: const Icon(Icons.flag_outlined, size: 18),
              label: const Text('Mark…'),
            ),
    if (onTakeBack != null)
      TextButton.icon(
        key: ValueKey('shipday-take-${order.id}'),
        style: _plain(),
        onPressed: onTakeBack,
        icon: const Icon(Icons.undo, size: 18),
        label: const Text('Take it back'),
      ),
  ];
}

/// Who has a delivery in Shipday and the last thing that happened to it, with when it is expected where
/// Shipday says: "Tom Reyes · picked up 6:20 PM · there about 6:38 PM". [lead] goes before it ("Shipday: "
/// on a check's card, where the rest of the card is the POS's own word).
Widget _shipdayProgress(ThemeData theme, ShipdayOrder order, {String lead = ''}) {
  final progress = order.progress;
  final expected = order.expected;
  return UnbrokenText.rich(
    TextSpan(
      children: [
        if (lead.isNotEmpty) TextSpan(text: lead),
        if (progress.isNotEmpty) TextSpan(text: progress),
        if (progress.isNotEmpty && expected != null) const TextSpan(text: ' · '),
        if (expected != null)
          TextSpan(
            text: expected,
            style: TextStyle(color: theme.colorScheme.primary, fontWeight: FontWeight.w700),
          ),
      ],
    ),
    key: ValueKey('shipday-progress-${order.id}'),
    style: theme.textTheme.bodyMedium,
  );
}
