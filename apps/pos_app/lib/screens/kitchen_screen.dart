import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../kitchen_bell.dart';
import '../kitchen_screen.dart';
import '../live.dart';
import '../outbox.dart';
import '../printers.dart';
import '../why_not.dart';
import 'bar_note.dart';
import 'expressive.dart';
import 'fold_away.dart';
import 'grow_in.dart';
import 'kitchen_stations.dart';
import 'landed.dart';
import 'moment.dart';
import 'theme.dart';
import 'unbroken_text.dart';

/// How much larger a kitchen screen draws its tickets where its device was told "Larger text".
const kitchenLargeScale = 1.35;

/// The ground a kitchen screen's tickets lie on: tinted, so that the tickets are the brightest things on it.
/// In the dark the ground is the darkest tone and the tickets are lighter than it.
Color kitchenGround(ThemeData theme) =>
    theme.brightness == Brightness.dark ? theme.colorScheme.surface : theme.colorScheme.surfaceContainer;

/// The paper of a ticket, and of a row of the all-day counts, on [kitchenGround].
Color kitchenPaper(ThemeData theme) => theme.brightness == Brightness.dark
    ? theme.colorScheme.surfaceContainerHigh
    : theme.colorScheme.surfaceContainerLowest;

/// The edge of a ticket whose minutes ask for nothing: none, or the line every card has on a device set to
/// high contrast.
Color _plainEdge(ThemeData theme) => switch (theme.cardTheme.shape) {
  RoundedRectangleBorder(:final side) when side.style != BorderStyle.none => side.color,
  _ => Colors.transparent,
};

/// A station's screen (docs/kitchen-screens.md): the tickets the station still has to make, the longest in
/// the kitchen first, each in the words its paper ticket uses and coloured by how long it has waited. A
/// cook taps a dish when it is made, or Done for the whole ticket; a finished ticket leaves, and Recall
/// brings one of the last ones back. All day counts how many of each dish its tickets still wait for.
///
/// With [pass] it is the pass, the screen of whoever calls the orders: every station's dishes of a ticket
/// together, each with where it is cooked and whether that station has made it. A tap there says a dish
/// went out, Sent out the whole ticket.
///
/// It sounds a chime when a ticket comes in ([bell]), unless the device was told to keep quiet ([sound]).
///
/// Nobody is signed in on it. A mark is the kitchen's own word on the order: it goes through the outbox like
/// every other change, so a tap is never lost, and it changes no dish, price or payment.
///
/// It reads its tickets when the hub says an order changed, and now and then while the hub cannot say. With
/// the hub away it keeps its last picture and says it may be behind. It stands where the sign-in pad does,
/// over a locked screen too, so it opens nothing of the app's over itself: no dialog, no sheet, no tooltip.
///
/// Its name at the top is a button where the device keeps what is picked ([onStations]): a tap opens a
/// window under it with the location's stations, to change which ones this screen shows. The window is
/// the screen's own, drawn by it, so it opens over a locked screen as well ([KitchenStationsWindow]).
class KitchenScreen extends StatefulWidget {
  const KitchenScreen({
    super.key,
    required this.api,
    required this.outbox,
    required this.stations,
    this.pass = false,
    this.bell,
    this.sound = true,
    this.large = false,
    this.onStaff,
    this.onStations,
    this.now,
  });

  final PosApi api;
  final Outbox outbox;

  /// The stations this screen stands at, by their codes; for the pass, the ones it watches (none: all).
  final List<String> stations;

  /// The pass: every ticket whole, with what each station has made.
  final bool pass;

  /// Sounds when a ticket comes in. It is the app's, not this screen's: the screen goes away whenever
  /// somebody signs in on the device, and what came in meanwhile is heard when it stands again.
  final KitchenBell? bell;

  /// Whether this device is to be heard. With it off the bell only keeps up with what stands here.
  final bool sound;

  /// The device was told "Larger text" (docs/kitchen-screens.md): a screen read from across the kitchen.
  /// Everything under the bar is drawn [kitchenLargeScale] times larger, and as many tickets stand side by
  /// side as still fit at that size.
  final bool large;

  /// One of the staff wants the sign-in pad.
  final VoidCallback? onStaff;

  /// Other stations were picked for this screen in the window under its name: the device is to keep them,
  /// and the screen is built again with them as [stations]. Without it the name is no button.
  final Future<void> Function(List<String> stations)? onStations;

  /// The time now, for a test: a ticket's minutes are counted to it.
  final DateTime Function()? now;

  /// The time now. By the hub's clock ([PosTransport.nowMs]): a ticket's minutes count from the moment the
  /// hub has for its send, so a device whose own clock is off would say every ticket older or younger than
  /// it is, by as much as it is off.
  DateTime get _now => now?.call() ?? DateTime.fromMillisecondsSinceEpoch(api.nowMs());

  @override
  State<KitchenScreen> createState() => _KitchenScreenState();
}

class _KitchenScreenState extends State<KitchenScreen> {
  KitchenBoard? _hub; // the board as the hub last said it
  KitchenBoard _board = const KitchenBoard(); // the same with this screen's own marks laid over it
  bool _asked = false; // the hub answered once
  bool _old = false; // the hub is older than the screens
  ApiException? _failed; // why the last read came to nothing: the screen may be behind
  bool _recall = false; // looking at the last ones finished
  bool _counts = false; // looking at the all-day counts
  String _ages = ''; // every ticket's colour and minutes as drawn
  final _marked = <String>{}; // the orders this screen marked and the hub has not shown yet
  String _laid = ''; // its own marks as they were laid over the last picture
  // What moves on this screen answers a tap at it (docs/motion.md, "A kitchen screen answers the tap"):
  Arrival? _tap; // a dish or a ticket was just marked here, and the picture that shows it is still to come
  Arrival? _answers; // the tap the picture on the screen answered: its tickets closed up for it
  Arrival? _went; // the tap that finished a ticket: Recall, where it went, says so
  (String, String)? _ticked; // the ticket and the dish that were tapped made
  Arrival? _emptied; // the tap that finished the last ticket: the mark of everything made springs in for it
  StationList? _stations; // the location's stations, for the window under the name; null until the hub says
  bool _asking = false; // the hub is being asked for them
  // The window under the name, while it is open: what it offers, as the screen knew it when the name was
  // tapped, and whether the hub had said the location's stations by then.
  ({List<({String code, String name})> offered, bool known})? _picking;
  final _nameFocus = FocusNode(debugLabel: 'kitchen name');
  late final _poll = SafetyPoll(widget.api.live);
  late final _reader = Paced(const Duration(seconds: 1), _read);
  StreamSubscription<LiveChange>? _live;
  Timer? _timer;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_poll.due()) unawaited(_reader.now(must: false));
    });
    // the minutes: looked at now and then, drawn again only when one of them reads differently
    _clock = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted && _said(_board) != _ages) setState(() => _ages = _said(_board));
    });
    _live = widget.api.live.changes.listen((change) {
      if (change.anyOrder) _reader();
      // (the stations are the menu's, and the printers' settings name some more)
      if (change.everything || change.menu || change.settings) unawaited(_askStations());
    });
    widget.outbox.addListener(_onOutbox);
    unawaited(_reader.now());
    unawaited(_askStations());
  }

  /// The location's stations, for the window under the name: asked when the screen comes up and whenever
  /// the hub says the menu or a setting changed, so the window has them the moment the name is tapped. A
  /// screen with no button on its name asks for nothing.
  Future<void> _askStations() async {
    if (widget.onStations == null || _asking) return;
    _asking = true;
    try {
      final stations = await widget.api.printStations();
      if (!mounted) return;
      final before = _names;
      _stations = stations;
      // (drawn again only where it reads differently: the name, while no ticket has come to say it)
      if (_names != before) setState(() {});
    } on ApiException {
      // the window says so, and the next ticket read that is answered asks again
    } finally {
      _asking = false;
    }
  }

  /// The screen's name: its stations by their names, as the hub's tickets say them; until those are in, as
  /// the location's stations name them; a station nobody has named, by its code. Nothing at all until the hub
  /// was heard, or is known not to answer: the codes stood there for a moment each time the screen came up.
  String get _names {
    if (_board.title.isNotEmpty) return _board.title;
    if (!_asked && _failed == null && _stations == null) return '';
    return [
      if (widget.pass) 'The pass',
      for (final code in widget.stations) _stations?.nameOf(code) ?? code,
    ].join(' · ');
  }

  /// The stations the window offers: the location's, and any this screen stands at that the location no
  /// longer names (so it can be tapped off).
  List<({String code, String name})> get _offered => [
    for (final station in _stations?.stations ?? const <StationInfo>[]) (code: station.code, name: station.name),
    for (final code in widget.stations)
      if (_stations?.byCode(code) == null)
        (code: code, name: _board.stations.where((station) => station.code == code).firstOrNull?.name ?? code),
  ];

  /// The name was tapped: the window opens under it, or closes when it is open.
  void _pick() {
    if (_picking != null) return _unpick();
    setState(() => _picking = (offered: _offered, known: _stations != null));
    // (asked again for the next tap: the window keeps what it opened with, and a hub with no change feed
    // tells this screen of no new station)
    unawaited(_askStations());
  }

  /// The window goes, and the keyboard is back on the name that opened it.
  void _unpick() {
    if (_picking == null) return;
    setState(() => _picking = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _nameFocus.context?.mounted == true) _nameFocus.requestFocus();
    });
  }

  /// Save in the window: the device keeps the stations, and this screen is built again with them.
  Future<void> _picked(List<String> stations) async {
    if (_picking == null) return; // (Save, tapped as the window was already going)
    await widget.onStations?.call(stations);
    if (mounted) _unpick();
  }

  /// This screen's marks the hub may not show yet, by name: what is laid over the picture.
  String get _own => [
    for (final orderId in _marked)
      for (final op in widget.outbox.localOps(orderId)) op['op_id'],
  ].join(' ');

  // A mark the hub refused is no longer this screen's to show: the dish is to make again.
  void _onOutbox() {
    if (mounted && _own != _laid) _draw();
  }

  @override
  void didUpdateWidget(KitchenScreen old) {
    super.didUpdateWidget(old);
    if (old.pass != widget.pass || old.stations.join(',') != widget.stations.join(',')) {
      // another screen altogether: nothing of the old one is its picture. (Other stations too: a ticket
      // of the wok left standing under the name of the sushi bar would be made, and marked, by the wrong
      // cook.)
      _hub = null;
      _board = const KitchenBoard();
      _asked = _old = _recall = _counts = false;
      unawaited(_reader.now());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _clock?.cancel();
    _live?.cancel();
    _reader.cancel();
    widget.outbox.removeListener(_onOutbox);
    _nameFocus.dispose();
    super.dispose();
  }

  /// Each ticket's minutes, as the screen says them: what the clock alone can change.
  String _said(KitchenBoard board) {
    final now = widget._now;
    return [for (final ticket in board.tickets) '${ticket.id}:${ticket.minutes(now)}'].join(' ');
  }

  Future<void> _read() async {
    _poll.asked();
    final mark = widget.outbox.readMark;
    final (stations, pass) = (widget.stations, widget.pass);
    try {
      final board = await widget.api.kitchenScreen(stations, pass: pass);
      if (!mounted) return;
      // The screen was given other stations while the hub was answering: this is the old screen's picture,
      // not this one's. The read that follows it asks for the right one.
      if (pass != widget.pass || stations.join(',') != widget.stations.join(',')) return;
      // a ticket that came in, or a dish of one voided or changed, is heard; the hub's word, not this
      // screen's own marks laid over it
      if (board != null && !identical(board, _hub)) {
        final screen = '${widget.pass ? 'pass' : 'stations'} ${widget.stations.join(',')}';
        widget.bell?.heard(screen, board, on: widget.sound);
      }
      // what this screen marked before the read began is in it: no longer its own to lay over
      var settled = false;
      for (final orderId in _marked.toList()) {
        if (widget.outbox.seen(orderId, mark)) settled = true;
        if (widget.outbox.localOps(orderId).isEmpty) _marked.remove(orderId);
      }
      final news = !identical(board, _hub) || settled || !_asked || _failed != null || _old != (board == null);
      _hub = board;
      _asked = true;
      _old = board == null;
      _failed = null;
      if (news) _draw();
      if (_stations == null) unawaited(_askStations()); // the hub is back, or was never asked
    } on ApiException catch (err) {
      _poll.missed();
      if (mounted && !sameWhy(_failed, err)) setState(() => _failed = err);
    }
  }

  void _draw() {
    final now = widget._now;
    final board = (_hub ?? const KitchenBoard()).withLocal(widget.outbox.localOps, nowMs: now.millisecondsSinceEpoch);
    // The picture that lays a new mark of this screen's over the tickets is the one that answers the tap; a
    // read of the hub that happens to land between the tap and its mark answers nothing.
    final own = _own;
    final tap = own != _laid ? _tap : null;
    if (tap != null) _tap = null;
    _laid = own;
    setState(() {
      if (tap != null) {
        _answers = tap;
        // a ticket that this tap finished went to Recall
        if (board.recent.isNotEmpty && board.recent.first.id != _board.recent.firstOrNull?.id) _went = tap;
      }
      if (tap != null && board.tickets.isEmpty && _board.tickets.isNotEmpty) _emptied = tap;
      _board = board;
      _ages = _said(board);
      if (board.recent.isEmpty) _recall = false;
      if (board.tickets.isEmpty) _counts = false;
    });
  }

  /// Says these dishes of a ticket are made, or takes that back. Drawn at once; the hub hears as soon as it
  /// can. [ticked] is the one dish that was tapped made, when it was one: its tick springs in.
  Future<void> _mark(KitchenTicket ticket, Iterable<KitchenLine> lines, {required bool made, String? ticked}) async {
    final ops = markOps(lines, made: made);
    if (ops.isEmpty) return;
    _marked.add(ticket.orderId);
    _tap = Arrival();
    _ticked = ticked == null ? null : (ticket.id, ticked);
    await widget.outbox.addAll(ticket.orderId, ops);
    if (mounted) _draw();
  }

  /// A tap on a dish: made, or not after all. A dish of several parts is one dish: all of them go together.
  void _tapped(KitchenTicket ticket, KitchenLine line) {
    final whole = [
      for (final other in ticket.lines)
        if (other.lineId == line.lineId) other,
    ];
    unawaited(_mark(ticket, whole, made: !line.done, ticked: line.done ? null : line.lineId));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final board = _board;
    final now = widget._now;
    final names = _names;
    final picking = _picking;
    final shown = _recall ? board.recent : board.tickets;
    final counts = _counts ? board.counts : const <({String label, int qty})>[];
    final aside = _recall || _counts; // off the tickets, with Back to them
    // What the bar says while the tickets cannot be read: that one may be missing, and why. Of tickets that never
    // were read, why alone.
    final failed = _failed;
    final behind = failed == null ? null : '${_asked ? 'May be behind. ' : ''}${whyNot(failed)}';
    final colors = PosColors.of(context);
    return Scaffold(
      // The tickets are paper on a counter: bright cards on a tinted ground, each told from the next by its
      // own edge, with no rule drawn between them and none under the bar.
      backgroundColor: kitchenGround(theme),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final narrow = box.maxWidth < 520;
            final scale = widget.large ? kitchenLargeScale : 1.0;
            // as many columns as fit tickets a cook can read from where the food is: one on a phone
            final columns = (box.maxWidth / (300 * scale)).floor().clamp(1, 6);
            const gap = 10.0;
            // (whole pixels, so the last ticket of a row is never a hair too wide for it)
            final width = ((box.maxWidth - gap * (columns + 1)) / columns).floorToDouble();
            final count = board.tickets.length;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // While the hub is not answering the bar at the top says so, in its colour and beside the
                // station's name, where the count of tickets stands otherwise: the tickets under it stay
                // where they are, for a cook who is reading one (bar_note.dart).
                ColoredBox(
                  color: awayBarColor(context, away: failed != null) ?? Colors.transparent,
                  child: Padding(
                    // (the name's own edge is 6 inside this one: the words stand 14 from the screen's)
                    padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                // The name is a button where the device keeps what is picked: a tap opens
                                // the window to change this screen's stations, under it. Off the tickets
                                // (Recall, All day) the words are a heading and nothing else.
                                child: _NameButton(
                                  focusNode: _nameFocus,
                                  open: picking != null,
                                  onTap: aside || widget.onStations == null ? null : _pick,
                                  child: Text(
                                    _recall
                                        ? (widget.pass ? 'Sent out from ${_lower(names)}' : 'Finished at $names')
                                        : _counts
                                        ? 'All day · $names'
                                        : names,
                                    key: const ValueKey('kitchen-title'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ),
                              ),
                              if (behind != null) ...[
                                const SizedBox(width: 10),
                                if (narrow)
                                  // (no room for the words beside large text: the cloud, and what it means
                                  // for whoever has it read to them)
                                  Icon(
                                    Icons.cloud_off_outlined,
                                    key: const ValueKey('kitchen-away'),
                                    size: 20,
                                    color: awayInk(context),
                                    semanticLabel: behind,
                                  )
                                else
                                  Flexible(
                                    child: Text(
                                      behind,
                                      key: const ValueKey('kitchen-away'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodyMedium?.copyWith(
                                        color: awayInk(context),
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                              ] else if (!aside && _asked && !_old) ...[
                                const SizedBox(width: 10),
                                if (narrow)
                                  // (no room for the words beside large text: the number, in a pill)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: scheme.surfaceContainerHighest,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      '$count',
                                      key: const ValueKey('kitchen-count'),
                                      semanticsLabel: count == 1 ? '1 ticket' : '$count tickets',
                                      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                                    ),
                                  )
                                else
                                  Text(
                                    count == 1 ? '1 ticket' : '$count tickets',
                                    key: const ValueKey('kitchen-count'),
                                    maxLines: 1,
                                    style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                                  ),
                              ],
                            ],
                          ),
                        ),
                        if (aside)
                          TextButton.icon(
                            key: const ValueKey('kitchen-back'),
                            icon: const Icon(Icons.arrow_back),
                            label: const Text('Back'),
                            onPressed: () => setState(() => _recall = _counts = false),
                          )
                        else if (board.tickets.isNotEmpty && narrow)
                          IconButton(
                            key: const ValueKey('kitchen-all-day'),
                            icon: const Icon(Icons.functions, semanticLabel: 'All day'),
                            onPressed: () => setState(() {
                              _counts = true;
                              _picking = null;
                            }),
                          )
                        else if (board.tickets.isNotEmpty)
                          TextButton.icon(
                            key: const ValueKey('kitchen-all-day'),
                            icon: const Icon(Icons.functions),
                            label: const Text('All day'),
                            onPressed: () => setState(() {
                              _counts = true;
                              _picking = null;
                            }),
                          ),
                        if (aside)
                          const SizedBox.shrink()
                        // A ticket finished by a tap here went to Recall: the button gives one small jump
                        // for it, which says where to find the ticket again ([Landed]).
                        else if (board.recent.isNotEmpty && narrow)
                          Landed(
                            landing: _went,
                            id: 'recall',
                            child: IconButton(
                              key: const ValueKey('kitchen-recall'),
                              icon: const Icon(Icons.history, semanticLabel: 'Recall'),
                              onPressed: () => setState(() {
                                _recall = true;
                                _picking = null;
                              }),
                            ),
                          )
                        else if (board.recent.isNotEmpty)
                          Landed(
                            landing: _went,
                            id: 'recall',
                            child: TextButton.icon(
                              key: const ValueKey('kitchen-recall'),
                              icon: const Icon(Icons.history),
                              label: const Text('Recall'),
                              onPressed: () => setState(() {
                                _recall = true;
                                _picking = null;
                              }),
                            ),
                          ),
                        if (widget.onStaff != null)
                          TextButton(
                            key: const ValueKey('kitchen-staff'),
                            style: TextButton.styleFrom(foregroundColor: scheme.onSurfaceVariant),
                            onPressed: widget.onStaff,
                            child: const Text('Staff'),
                          ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // (under the open window the tickets take no key and are read out to nobody)
                      ExcludeFocus(
                        excluding: picking != null,
                        child: ExcludeSemantics(
                          excluding: picking != null,
                          child: _Larger(
                            by: scale,
                            child: _counts
                                ? SingleChildScrollView(
                                    padding: const EdgeInsets.fromLTRB(gap, gap, gap, gap),
                                    // The most wanted first, read across and then down, as wide as a ticket each.
                                    // Each row is tinted by how much of the most wanted it is, and the tints
                                    // grow in once as the list opens ([GrowIn]).
                                    child: GrowIn(
                                      child: Wrap(
                                        spacing: gap,
                                        runSpacing: 6,
                                        children: [
                                          for (final count in counts)
                                            SizedBox(
                                              width: width,
                                              child: _CountRow(
                                                key: ValueKey('kitchen-count-of:${count.label}'),
                                                label: count.label,
                                                qty: count.qty,
                                                most: counts.first.qty,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  )
                                : shown.isEmpty
                                ? Center(
                                    child: SingleChildScrollView(
                                      padding: const EdgeInsets.all(24),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          // Everything is made: the one good news of an empty screen, in the
                                          // green of what is done. It springs in when a tap here finished
                                          // the last ticket, and is simply there otherwise (one-look.md, "A
                                          // moment for what was done").
                                          if (_asked && !_old)
                                            Padding(
                                              padding: const EdgeInsets.only(bottom: 14),
                                              child: ExcludeSemantics(
                                                child: ShapeBadge(
                                                  key: const ValueKey('kitchen-all-made'),
                                                  shape: ExpressiveShape.cookie8,
                                                  size: 88 * scale,
                                                  color: colors.fired,
                                                  arrives: _emptied?.takes('all-made') ?? false,
                                                  child: Icon(
                                                    Icons.done_all_rounded,
                                                    size: 42 * scale,
                                                    color: colors.firedText,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          Text(
                                            _old
                                                ? (widget.pass
                                                      ? 'This hub is older than the pass screen. Update the hub and the '
                                                            'tickets show here.'
                                                      : 'This hub is older than the kitchen screens. Update the hub and '
                                                            'the tickets show here.')
                                                : !_asked
                                                ? (failed == null ? '' : notRead(failed, 'The tickets', said: !narrow))
                                                : widget.pass
                                                ? 'Nothing at the pass right now.'
                                                : 'Nothing to make right now.',
                                            key: const ValueKey('kitchen-none'),
                                            textAlign: TextAlign.center,
                                            style: theme.textTheme.titleMedium?.copyWith(
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                : SingleChildScrollView(
                                    padding: const EdgeInsets.fromLTRB(gap, gap, gap, 0),
                                    // Across, then down: the first ticket of each column is the oldest of its row.
                                    // Each column packs its own, so a short ticket leaves no gap under it.
                                    // When a tap here finished one, the others glide to the places they now
                                    // have ([ClosingUp]); a ticket the hub takes away or adds moves nothing
                                    // but itself, at once.
                                    child: ClosingUp(
                                      columns: columns,
                                      gap: gap,
                                      answers: _answers,
                                      ids: [for (final ticket in shown) ticket.id],
                                      children: [
                                        for (final ticket in shown)
                                          KeyedSubtree(
                                            key: ValueKey('kitchen-ticket:${ticket.id}'),
                                            child: _TicketCard(
                                              ticket: ticket,
                                              pass: widget.pass,
                                              // one screen for two stations: each dish says whose it is
                                              stations: board.stations.length > 1 && !widget.pass
                                                  ? {for (final station in board.stations) station.code: station.name}
                                                  : const {},
                                              age: _recall ? TicketAge.fresh : board.age(ticket, now),
                                              minutes: ticket.minutes(now),
                                              finished: _recall,
                                              ticked: _ticked?.$1 == ticket.id ? (_ticked!.$2, _answers) : null,
                                              onLine: _recall ? null : (line) => _tapped(ticket, line),
                                              onAll: () => unawaited(_mark(ticket, ticket.lines, made: !_recall)),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                          ),
                        ),
                      ),
                      // The window under the name, over the tickets: the screen's own, so it is there over
                      // a locked screen too, where nothing of the app's could open.
                      AnimatedSwitcher(
                        duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 260),
                        reverseDuration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 200),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        // (the window takes its own move from here: its edge comes down, what it dims fades)
                        transitionBuilder: (child, move) => Coming(move: move, child: child),
                        layoutBuilder: (current, previous) =>
                            Stack(fit: StackFit.expand, children: [...previous, ?current]),
                        child: picking == null
                            ? const SizedBox.shrink(key: ValueKey('kitchen-stations-shut'))
                            : KitchenStationsWindow(
                                key: const ValueKey('kitchen-stations-window'),
                                offered: picking.offered,
                                picked: widget.stations,
                                pass: widget.pass,
                                known: picking.known,
                                onSave: _picked,
                                onClose: _unpick,
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// "the pass · Wok": a title in the middle of a sentence.
  static String _lower(String title) => title.isEmpty ? title : '${title[0].toLowerCase()}${title.substring(1)}';
}

/// What is under it is drawn [by] times larger: its words through the size of text the device asks for,
/// and what has a size of its own (a tick, a mark) by asking [_Larger.of]. With [by] 1 it changes nothing.
class _Larger extends StatelessWidget {
  const _Larger({required this.by, required this.child});

  final double by;
  final Widget child;

  static double of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_Scale>()?.by ?? 1;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: by == 1
          ? media
          // (the device's own size of text, taken as one factor: larger than whatever that is)
          : media.copyWith(textScaler: TextScaler.linear(media.textScaler.scale(16) / 16 * by)),
      child: _Scale(by: by, child: child),
    );
  }
}

class _Scale extends InheritedWidget {
  const _Scale({required this.by, required super.child});

  final double by;

  @override
  bool updateShouldNotify(_Scale old) => by != old.by;
}

/// The screen's name at the top, and the button it is where a tap opens the window to change the screen's
/// stations ([onTap]): the words with a small arrow after them, as tall as the bar's other buttons. Without
/// [onTap] it is the words alone, standing where the button's stand.
class _NameButton extends StatelessWidget {
  const _NameButton({required this.focusNode, required this.open, required this.onTap, required this.child});

  final FocusNode focusNode;

  /// The window is open: the arrow points back up.
  final bool open;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final onTap = this.onTap;
    if (onTap == null) return Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: child);
    return Semantics(
      button: true,
      expanded: open,
      hint: 'Change the stations this screen shows',
      child: InkWell(
        key: const ValueKey('kitchen-name'),
        focusNode: focusNode,
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: child),
                FoldArrow(out: open, icon: Icons.arrow_drop_down, color: scheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One dish of the all-day counts: how many of it the tickets still wait for. The row is tinted from its
/// front by how much of the most wanted dish that is ([most]), so the dishes that fill the kitchen are seen
/// before a figure is read; the tint takes no room, and a list of counts is as tall as it was.
class _CountRow extends StatelessWidget {
  const _CountRow({super.key, required this.label, required this.qty, required this.most});

  final String label;
  final int qty;

  /// The largest count of the list.
  final int most;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final larger = _Larger.of(context);
    return Container(
      clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints(minHeight: 44),
      decoration: BoxDecoration(color: kitchenPaper(theme), borderRadius: BorderRadius.circular(14)),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _plainEdge(theme)),
      ),
      child: MeterFill(
        key: ValueKey('kitchen-count-fill:$label'),
        share: most <= 0 ? 0 : qty / most,
        // (the theme's colour thinned over the paper: told from the paper and from the ground alike)
        color: Color.alphaBlend(scheme.primary.withValues(alpha: 0.22), kitchenPaper(theme)),
        radius: 14,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(minWidth: 44 * larger),
                child: Text(
                  '$qty',
                  textAlign: TextAlign.end,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontFeatures: PosTheme.tabular,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One ticket: whose it is and for how long, what the cook must know first (an allergy), and its dishes.
class _TicketCard extends StatelessWidget {
  const _TicketCard({
    required this.ticket,
    required this.pass,
    required this.stations,
    required this.age,
    required this.minutes,
    required this.finished,
    this.ticked,
    required this.onLine,
    required this.onAll,
  });

  final KitchenTicket ticket;

  /// At the pass: each dish says where it is cooked and whether it is made, and the button sends out.
  final bool pass;

  /// The screen's stations by name, when it stands for more than one; empty on a screen for one.
  final Map<String, String> stations;
  final TicketAge age;
  final int minutes;

  /// Among the last ones finished: the button brings it back.
  final bool finished;

  /// The dish of this ticket that a tap here just marked made, and that tap: its tick springs in.
  final (String, Arrival?)? ticked;
  final void Function(KitchenLine line)? onLine;
  final VoidCallback onAll;

  static const radius = 18.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = PosColors.of(context);
    final (fill, ink) = switch (age) {
      TicketAge.late => (colors.timerLate, colors.timerLateText),
      TicketAge.warn => (colors.timerWarn, colors.timerWarnText),
      TicketAge.fresh => (scheme.secondaryContainer, scheme.onSecondaryContainer),
    };
    final detail = ticket.detail;
    final larger = _Larger.of(context);
    // What it is, before a word of it is read: a table's plates, a bag to pack, a drink for the bar. Each
    // has a shape of its own, which is told from across the kitchen when the sign on it is not.
    final (shape, sign) = ticket.toGo
        ? (ExpressiveShape.cookie8, Icons.shopping_bag_rounded)
        : ticket.tab.isNotEmpty
        ? (ExpressiveShape.circle, Icons.local_bar_rounded)
        : (ExpressiveShape.squircle, Icons.table_restaurant_rounded);
    // A ticket in its first minute is the one that just came in: its minutes stand on the theme's own
    // colour. That is its news, a mark and no move: nothing on a kitchen screen comes in by itself
    // (docs/nothing-shifts.md). The mark goes as the minutes turn to 1, in the same place.
    final isNew = !finished && age == TicketAge.fresh && minutes == 0;
    final minutesStyle = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w800,
      fontFeatures: PosTheme.tabular,
    );
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: kitchenPaper(theme), borderRadius: BorderRadius.circular(radius)),
      // The edge is drawn over the ticket, not laid out around it: a ticket that turns amber is not a hair
      // larger than it was.
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: age == TicketAge.fresh ? _plainEdge(theme) : fill, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            key: ValueKey('kitchen-head:${ticket.id}:${age.name}'),
            color: fill,
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2, right: 6),
                  child: ExcludeSemantics(
                    child: ShapeBadge(
                      key: ValueKey('kitchen-kind:${ticket.id}'),
                      shape: shape,
                      size: 28 * larger,
                      color: ink.withValues(alpha: 0.14),
                      child: Icon(sign, size: 17 * larger, color: ink),
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ticket.title,
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: ink),
                      ),
                      if (detail.isNotEmpty)
                        UnbrokenText(detail, style: theme.textTheme.bodySmall?.copyWith(color: ink)),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                if (!finished)
                  Container(
                    key: ValueKey('kitchen-age-pill:${ticket.id}:${isNew ? 'new' : 'old'}'),
                    margin: const EdgeInsets.only(top: 2),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      // the wash under the minutes is dark, also where they are written in white (a late
                      // ticket in the light look): a white wash under white words left them 4.1 to 1
                      color: isNew
                          ? scheme.primary
                          : (ink.computeLuminance() > 0.5 ? Colors.black : ink).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        // The room of three figures, kept from the first minute: the words beside the pill
                        // are not a line longer when 9 min turns to 10, and no ticket is a line taller for
                        // it (docs/nothing-shifts.md). Not a Text: it says nothing.
                        ExcludeSemantics(
                          child: Opacity(
                            opacity: 0,
                            child: RichText(
                              textScaler: MediaQuery.textScalerOf(context),
                              text: TextSpan(text: '000 min', style: minutesStyle),
                            ),
                          ),
                        ),
                        Text(
                          '$minutes min',
                          key: ValueKey('kitchen-age:${ticket.id}'),
                          style: minutesStyle?.copyWith(color: isNew ? scheme.onPrimary : ink),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          // an order from the account for testing: said first and loudest, as the paper prints it
          if (ticket.test)
            Container(
              key: ValueKey('kitchen-test:${ticket.id}'),
              color: scheme.inverseSurface,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Text(
                'TEST ORDER · DO NOT MAKE',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: scheme.onInverseSurface,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          // every station has made its part: what the pass waits to see
          if (pass && !finished && ticket.allMade)
            Container(
              key: ValueKey('kitchen-ready:${ticket.id}'),
              color: colors.fired,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Row(
                children: [
                  Icon(Icons.done_all, size: 18 * larger, color: colors.firedText),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'All made',
                      style: theme.textTheme.bodyMedium?.copyWith(color: colors.firedText, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          for (final told in ticket.allergies)
            Container(
              color: scheme.errorContainer,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Row(
                children: [
                  Icon(Icons.warning_amber_rounded, size: 18 * larger, color: scheme.onErrorContainer),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Allergy · $told',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onErrorContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          // what the customer wrote for the whole order, under a bar of its own as on the paper: read before
          // the dishes, whole however long it is, and not the allergy block, which a person filled in
          if (ticket.note.isNotEmpty)
            Container(
              key: ValueKey('kitchen-note:${ticket.id}'),
              color: scheme.inverseSurface,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.sticky_note_2_outlined, size: 18 * larger, color: scheme.onInverseSurface),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Customer\'s note · ${ticket.note}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onInverseSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (ticket.alsoAt.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
              child: Text(
                'Also at: ${ticket.alsoAt.join(', ')}',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          const SizedBox(height: 2),
          for (final (index, line) in ticket.lines.indexed)
            _LineRow(
              key: ValueKey('kitchen-line:${ticket.id}:${line.lineId}:$index'),
              line: line,
              pass: pass,
              where: [for (final code in line.stations) stations[code] ?? code].join(', '),
              named: stations.isNotEmpty,
              landing: ticked != null && ticked!.$1 == line.lineId ? ticked!.$2 : null,
              onTap: onLine == null ? null : () => onLine!(line),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
            child: finished
                ? OutlinedButton.icon(
                    key: ValueKey('kitchen-bring-back:${ticket.id}'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    icon: Icon(Icons.undo_rounded, size: 18 * larger),
                    label: const Text('Bring back'),
                    onPressed: onAll,
                  )
                // green, as a dish that went to the kitchen is on the check: the one colour here that is good
                // news. The ticket's one large button: as tall as a thumb in a glove needs.
                : FilledButton.icon(
                    key: ValueKey('kitchen-done:${ticket.id}'),
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.fired,
                      foregroundColor: colors.firedText,
                      side: BorderSide(color: colors.firedBorder),
                      minimumSize: const Size.fromHeight(48),
                      textStyle: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    icon: Icon(Icons.done_all_rounded, size: 18 * larger),
                    // where the tap marks the order Ready, and so texts the customer, the button says so
                    // (docs/kitchen-screens.md, "Ready by itself"): on its one line, in the room the button
                    // has, and drawn smaller before a word of it is cut on a narrow ticket with large text
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${pass ? 'Sent out' : 'Done'}${ticket.readies ? ' · Ready' : ''}',
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                    onPressed: onAll,
                  ),
          ),
        ],
      ),
    );
  }
}

/// A dish of a ticket, as the paper words it; a tap says it is made (at the pass: that it went out).
class _LineRow extends StatelessWidget {
  const _LineRow({
    super.key,
    required this.line,
    required this.pass,
    required this.where,
    required this.named,
    this.landing,
    required this.onTap,
  });

  final KitchenLine line;

  /// At the pass: the dish says where it is cooked, with a tick once that station has made it.
  final bool pass;

  /// The stations of this screen that make it, by name; said when [named] (a screen for several stations).
  final String where;
  final bool named;

  /// The tap that just marked this dish made, when one did: the tick springs in under the finger.
  final Arrival? landing;
  final VoidCallback? onTap;

  static const indent = 12.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final made = line.done;
    final larger = _Larger.of(context);
    final faint = scheme.onSurfaceVariant;
    final ink = made ? faint : scheme.onSurface;
    final struck = line.isVoid ? TextDecoration.lineThrough : null;
    Widget tag(String text, Color fill, Color on) => Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(4)),
      child: Text(
        text,
        style: theme.textTheme.labelSmall?.copyWith(color: on, fontWeight: FontWeight.w800),
      ),
    );
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 5, 10, 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                // The tick of a dish tapped made gives one small jump: the tap was taken. A tick the hub
                // brings (the pass sent the dish out, another screen of the station marked it) is simply
                // there, as everything is that nobody at this screen asked for.
                child: Landed(
                  landing: made ? landing : null,
                  id: ('tick', key), // (a dish of several parts has several rows: each jumps)
                  child: Semantics(
                    checked: made, // (which also keeps a double tap from taking the tick off again: [SecondTouch])
                    child: Icon(
                      made ? Icons.check_circle : Icons.radio_button_unchecked,
                      size: 26 * larger,
                      color: made ? PosColors.of(context).firedBorder : scheme.outline,
                      semanticLabel: pass ? (made ? 'Went out' : 'To go out') : (made ? 'Made' : 'To make'),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (line.isVoid || line.changed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Row(
                          children: [
                            // as the paper prints a void: white on black
                            if (line.isVoid) tag('VOID', scheme.inverseSurface, scheme.onInverseSurface),
                            if (line.changed) tag('CHANGED', scheme.tertiaryContainer, scheme.onTertiaryContainer),
                          ],
                        ),
                      ),
                    Text(
                      '${line.qty} × ${line.label}',
                      // (larger than a list's line: read from where the food is, not at arm's length)
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: ink,
                        decoration: struck,
                      ),
                    ),
                    if (line.header.isNotEmpty)
                      Text('with ${line.header}', style: theme.textTheme.bodySmall?.copyWith(color: faint)),
                    for (final (index, modifier) in line.modifiers.indexed)
                      Padding(
                        padding: EdgeInsets.only(left: (index < line.depths.length ? line.depths[index] : 0) * indent),
                        child: Text(
                          modifier,
                          style: theme.textTheme.bodyLarge?.copyWith(color: ink, decoration: struck),
                        ),
                      ),
                    if (line.note.isNotEmpty)
                      Text(
                        line.note,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: ink,
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    if (line.allergy.isNotEmpty)
                      Text(
                        'Allergy: ${line.allergy}',
                        style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error, fontWeight: FontWeight.w700),
                      ),
                  ],
                ),
              ),
              if (line.seat != null || line.bag != null || named || (pass && line.cooks.isNotEmpty))
                Padding(
                  padding: const EdgeInsets.only(left: 6, top: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (pass)
                        for (final cook in line.cooks)
                          // On a pill: green with a tick once that station has made it, plain with three
                          // dots while it cooks. The dots keep the tick's room, so the pill is as wide
                          // before as after, and the dish beside it is not a line longer when a station
                          // says made (docs/nothing-shifts.md).
                          Container(
                            key: ValueKey('kitchen-cook:${cook.code}:${cook.made ? 'made' : 'cooking'}'),
                            margin: const EdgeInsets.only(bottom: 3),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: cook.made ? PosColors.of(context).fired : scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(right: 3),
                                  child: Icon(
                                    cook.made ? Icons.check_rounded : Icons.more_horiz_rounded,
                                    size: 15 * larger,
                                    color: cook.made ? PosColors.of(context).firedText : scheme.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  cook.name,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cook.made ? PosColors.of(context).firedText : scheme.onSurface,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      if (named)
                        Text(
                          where,
                          style: theme.textTheme.bodySmall?.copyWith(color: faint, fontWeight: FontWeight.w700),
                        ),
                      if (line.seat != null)
                        Text('Seat ${line.seat}', style: theme.textTheme.bodySmall?.copyWith(color: faint)),
                      // a to-go dish says the bag it goes in, where a table's says its seat
                      if (line.bagWords case final words?)
                        Text(
                          words,
                          key: ValueKey('kitchen-bag:${line.lineId}'),
                          style: theme.textTheme.bodySmall?.copyWith(color: faint, fontWeight: FontWeight.w700),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
