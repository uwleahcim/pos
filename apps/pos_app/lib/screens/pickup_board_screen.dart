import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../live.dart';
import '../pickup_board.dart';
import '../why_not.dart';
import 'expressive.dart';
import 'moment.dart';
import 'theme.dart';

/// The pickup board (docs/pickup-board.md): a screen facing the pickup shelf. It lists the to-go orders the
/// kitchen is making and the ones that are ready, each by its number and a first name, and nothing else of
/// them. Nobody is signed in on it and nothing on it can be changed: the only button is the staff's way to
/// the sign-in pad.
///
/// It reads the open orders when the hub says one changed, and now and then while the hub cannot say. With
/// the hub away it keeps its last picture and says it may be behind. It opens with the orders as this device
/// last read them; before any hub gave them it claims nothing: no list says that it is empty.
class PickupBoardScreen extends StatefulWidget {
  const PickupBoardScreen({super.key, required this.api, this.onStaff, this.now});

  final PosApi api;

  /// One of the staff wants the sign-in pad.
  final VoidCallback? onStaff;

  /// The time now, for a test.
  final DateTime Function()? now;

  /// The time now. By the hub's clock ([PosTransport.nowMs]): an order sent ahead comes on when the hub
  /// prints its ticket, and the hub prints by its own clock, not by this device's.
  DateTime get _now => now?.call() ?? DateTime.fromMillisecondsSinceEpoch(api.nowMs());

  @override
  State<PickupBoardScreen> createState() => _PickupBoardScreenState();
}

class _PickupBoardScreenState extends State<PickupBoardScreen> {
  List<Order> _orders = const [];
  ({List<BoardOrder> made, List<BoardOrder> ready}) _board = (made: const [], ready: const []);
  String _drawn = ''; // what the board says now, to tell whether it has to be drawn again; '' before the first read
  Set<String> _came = const {}; // the orders that came to a list with the last draw: each rises as it does
  ApiException? _failed; // why the last read came to nothing: the board may be behind
  late final _poll = SafetyPoll(widget.api.live);
  late final _reader = Paced(const Duration(seconds: 1), _read);
  StreamSubscription<LiveChange>? _live;
  Timer? _timer;
  Timer? _clock; // the next moment the clock alone changes the board

  /// The open orders were read once, by this board or by the list of checks before it.
  bool get _known => _drawn.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (widget.api.ordersHeld(status: 'open') case final held?) {
      _orders = held;
      _draw();
    }
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_poll.due()) unawaited(_reader.now(must: false));
    });
    _live = widget.api.live.changes.listen((change) {
      if (change.anyOrder) _reader();
    });
    unawaited(_reader.now());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _clock?.cancel();
    _live?.cancel();
    _reader.cancel();
    super.dispose();
  }

  Future<void> _read() async {
    _poll.asked();
    try {
      final orders = await widget.api.listOrders(status: 'open');
      if (!mounted) return;
      _orders = orders;
      if (_failed != null) setState(() => _failed = null);
      _draw();
    } on ApiException catch (err) {
      _poll.missed();
      if (mounted && !sameWhy(_failed, err)) setState(() => _failed = err);
    }
  }

  static String _said(List<BoardOrder> orders) =>
      [for (final order in orders) '${order.orderId}\x1f${order.number}\x1f${order.name}'].join('\x1e');

  /// Works out what the board lists now, and draws it again only when that reads differently: a table's
  /// check changing, or a to-go order's dishes, is nothing to the board.
  void _draw() {
    final now = widget._now;
    final board = boardOf(_orders, now);
    final says = '${_said(board.made)}\x1d${_said(board.ready)}';
    if (says != _drawn) {
      final was = _board;
      final first = !_known; // the board's first picture is not news: nothing on it rises
      setState(() {
        _came = first
            ? const {}
            : {
                for (final order in board.made)
                  if (!was.made.any((before) => before.orderId == order.orderId)) order.orderId,
                for (final order in board.ready)
                  if (!was.ready.any((before) => before.orderId == order.orderId)) order.orderId,
              };
        _board = board;
        _drawn = says;
      });
    }
    // An order sent ahead for a later time starts cooking when its ticket prints, with no change for the
    // hub to tell: the board looks again at that moment, not by the second.
    _clock?.cancel();
    final at = boardChanges(_orders, now);
    if (at == null) return;
    _clock = Timer(at.difference(now) + const Duration(seconds: 1), () {
      if (mounted) _draw();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final board = _board;
    final failed = _failed;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            // side by side where there is the width for two lists of tiles; one under the other on a phone
            final wide = box.maxWidth >= 640;
            // the size of everything follows the screen: a television across the room, a tablet on the shelf
            final unit = ((wide ? box.maxWidth / 2 : box.maxWidth) / 16).clamp(18.0, 44.0);
            _BoardList list({required bool ready}) => _BoardList(
              key: ValueKey(ready ? 'board-ready' : 'board-made'),
              title: ready ? 'Ready' : 'Being made',
              none: !_known
                  ? ''
                  : ready
                  ? 'Nothing is ready yet.'
                  : 'Nothing is being made right now.',
              orders: ready ? board.ready : board.made,
              came: _came,
              unit: unit,
              ready: ready,
              fills: wide,
            );
            return Column(
              children: [
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.all(unit * 0.15),
                    child: wide
                        // each list a card as tall as the screen, with its own tiles to scroll
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: list(ready: false)),
                              Expanded(child: list(ready: true)),
                            ],
                          )
                        // what a customer looks for first is whether theirs is ready. (The list under it comes
                        // with the orders: until then nobody knows how far down it stands.)
                        : SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [list(ready: true), if (_known) list(ready: false)],
                            ),
                          ),
                  ),
                ),
                Divider(height: 1, color: scheme.outlineVariant),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 4, 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: failed == null
                            ? const SizedBox.shrink()
                            : Text(
                                _known ? 'This board may be behind. ${because(failed)}' : notRead(failed, 'The orders'),
                                key: const ValueKey('board-away'),
                                style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
                              ),
                      ),
                      if (widget.onStaff != null)
                        TextButton(
                          key: const ValueKey('board-staff'),
                          style: TextButton.styleFrom(foregroundColor: scheme.onSurfaceVariant),
                          onPressed: widget.onStaff,
                          child: const Text('Staff'),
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
}

/// One of the board's two lists, on a card of its own: its title under its mark, and a tile for each order.
/// The ready ones stand on the green of what is done, their tiles dark on it: the side of the board a
/// customer looks at is the one that is seen from across the room.
class _BoardList extends StatelessWidget {
  const _BoardList({
    super.key,
    required this.title,
    required this.none,
    required this.orders,
    required this.came,
    required this.unit,
    required this.ready,
    required this.fills,
  });

  final String title;
  final String none;
  final List<BoardOrder> orders;

  /// The orders that have just come to a list: the tile of one rises as it is first drawn, and one that
  /// turned ready has a ring of light for a moment.
  final Set<String> came;
  final double unit;
  final bool ready;

  /// The card is as tall as the room it is given and its tiles scroll in it (side by side on a wide
  /// screen); otherwise it is as tall as what is on it.
  final bool fills;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = PosColors.of(context);
    // (three tiles and what is around them are as wide as a phone, or as half of a wide screen)
    final gap = unit * 0.45;
    final ink = ready ? colors.firedText : scheme.onSurface;
    final ground = ready ? colors.fired : scheme.surfaceContainerLow;
    final Widget tiles = orders.isEmpty
        ? Text(
            none,
            style: TextStyle(fontSize: unit * 0.6, color: ready ? ink.withValues(alpha: 0.8) : scheme.onSurfaceVariant),
          )
        : Wrap(
            spacing: unit * 0.3,
            runSpacing: unit * 0.3,
            children: [
              for (final order in orders)
                Fresh(
                  key: ValueKey('board-came:${order.orderId}'),
                  fresh: came.contains(order.orderId),
                  radius: unit * 0.7,
                  ring: ready ? unit * 0.14 : 0,
                  color: ready ? colors.firedBorder : Colors.transparent,
                  child: _BoardTile(order: order, unit: unit, ready: ready),
                ),
            ],
          );
    return Padding(
      padding: EdgeInsets.all(unit * 0.15),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: ground, borderRadius: BorderRadius.circular(unit * 0.9)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: fills ? MainAxisSize.max : MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(gap, gap, gap, gap * 0.6),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: ShapeBadge(
                      shape: ready ? ExpressiveShape.softBurst : ExpressiveShape.cookie8,
                      size: unit * 1.5,
                      color: ready ? ink : scheme.secondaryContainer,
                      child: Icon(
                        ready ? Icons.shopping_bag_rounded : Icons.soup_kitchen_rounded,
                        size: unit * 0.85,
                        color: ready ? ground : scheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                  SizedBox(width: gap * 0.6),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: unit * 1.1, fontWeight: FontWeight.w800, color: ink),
                    ),
                  ),
                ],
              ),
            ),
            if (fills)
              Expanded(
                child: SingleChildScrollView(padding: EdgeInsets.fromLTRB(gap, gap * 0.3, gap, gap), child: tiles),
              )
            else
              Padding(padding: EdgeInsets.fromLTRB(gap, gap * 0.3, gap, gap), child: tiles),
          ],
        ),
      ),
    );
  }
}

/// One order on the board: its number large, the first name under it.
class _BoardTile extends StatelessWidget {
  const _BoardTile({required this.order, required this.unit, required this.ready});

  final BoardOrder order;
  final double unit;
  final bool ready;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = PosColors.of(context);
    final text = ready ? colors.fired : scheme.onSurface;
    final number = order.number;
    return Container(
      key: ValueKey('board-order:${order.orderId}'),
      // every tile as wide as the next, so the numbers stand in columns a customer can run an eye down
      width: unit * 4.6,
      padding: EdgeInsets.symmetric(horizontal: unit * 0.3, vertical: unit * 0.3),
      decoration: BoxDecoration(
        color: ready ? colors.firedText : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(unit * 0.7),
      ),
      child: Column(
        children: [
          // the large line is the number; an order with no number is called by its name there
          Text(
            number != null ? '$number' : order.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: number != null ? unit * 1.5 : unit * 1.1,
              height: number != null ? 1.1 : 1.5, // as tall a line either way
              fontWeight: number != null ? FontWeight.w800 : FontWeight.w700,
              color: text,
              fontFeatures: PosTheme.tabular,
            ),
          ),
          // (the line stays when there is no name to say, so every tile is as tall as the next)
          Text(
            number != null ? order.name : '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: unit * 0.7, fontWeight: FontWeight.w600, color: text),
          ),
        ],
      ),
    );
  }
}
