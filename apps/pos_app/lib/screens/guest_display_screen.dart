import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../guest_display.dart';
import '../live.dart';
import '../money.dart' show dollars;
import '../why_not.dart';
import 'expressive.dart';
import 'moment.dart';
import 'theme.dart';

/// The guest display (docs/guest-display.md): a screen turned to the customer. It shows the order open on
/// the screen it is linked to ([of], that screen's device name) as it is rung up: each dish with its choices
/// and what it comes to, the sums, the total, what was paid and the change. It is the bill, live, worked out
/// on the hub; nothing is added up here. Nobody is signed in on it and nothing on it can be changed: the
/// only button is the staff's way to the sign-in pad.
///
/// With no order open on that screen it greets, with the restaurant's name. An order paid in full says so,
/// and when the screen it is linked to leaves an order that is paid, this one says thank you for
/// [thanksFor] before it greets the next guest.
///
/// The guest is greeted by name wherever the hub says what to call them: over their order ("Welcome back,
/// Linda"), which also tells them it is theirs; from the moment the order is opened, before its first
/// dish; and in the thank you. Where the location turned it on, tips are suggested under the total, worked
/// out on the hub: amounts to read, or, where the rules of this display say the guest taps, buttons. A tap
/// asks the hub to put that tip on the check ([PosApi.guestTip]); "No tip" puts the suggestions away; either
/// can be changed until the check is paid.
///
/// It reads when the hub says the linked screen opened or left an order, or that the order it shows
/// changed, and now and then while the hub cannot say. A hub that stops answering leaves the last picture up
/// for [staleAfter] and no longer: a guest is never shown a total that may be behind.
class GuestDisplayScreen extends StatefulWidget {
  const GuestDisplayScreen({
    super.key,
    required this.api,
    required this.of,
    this.onStaff,
    this.thanksFor = const Duration(seconds: 8),
    this.staleAfter = const Duration(seconds: 10),
    this.lateFor = const Duration(seconds: 5),
  });

  final PosApi api;

  /// The screen this one faces the guest of, by its device name.
  final String of;

  /// One of the staff wants the sign-in pad.
  final VoidCallback? onStaff;
  final Duration thanksFor;
  final Duration staleAfter;

  /// How long after an order was left its payment still gets a thank you: paying and leaving are one tap,
  /// and the payment can reach the hub a moment after the word that the order was left.
  final Duration lateFor;

  @override
  State<GuestDisplayScreen> createState() => _GuestDisplayScreenState();
}

class _GuestDisplayScreenState extends State<GuestDisplayScreen> {
  GuestDisplay? _read; // what the hub last answered: the same answer again is nothing to draw
  GuestOrder? _order; // the order on the screen now
  String _name = ''; // the restaurant's, as last read: it stays up while the hub is away
  String? _watching; // the order the linked screen has open, shown or not yet
  String? _gone; // the order it left a moment ago, unpaid as far as the hub knew then
  ({String name, bool back})? _guest; // how to greet the guest of the order it has open
  String _thanked = ''; // what to call the guest who is being thanked; empty for nobody by name
  bool _known = true; // the hub hears from the linked screen
  bool _thanks = false; // a paid order was just left: thank you, for a moment
  ApiException? _failed; // why the last read came to nothing
  bool _old = false; // the hub is older than guest displays
  bool _tapping = false; // the guest tapped a tip and the hub has not answered yet
  int _freshFrom = 0; // the dishes from this one on were rung since the read before: they are new to the guest
  bool _watched = false; // the order shown was on the screen at the read before: what is new on it just happened
  late final _poll = SafetyPoll(widget.api.live);
  late final _reader = Paced(const Duration(milliseconds: 250), _fetch);
  final _scroll = ScrollController();
  StreamSubscription<LiveChange>? _live;
  Timer? _timer;
  Timer? _thanksOver;
  Timer? _goneOver;
  Timer? _stale;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_poll.due()) unawaited(_reader.now(must: false));
    });
    _live = widget.api.live.changes.listen((change) {
      final watching = _watching, gone = _gone;
      // the linked screen opened an order or left one, the order it has open (or left a moment ago) changed,
      // or the restaurant's own lines were written again
      if (change.everything ||
          change.showing ||
          change.settings ||
          (watching != null && change.touches(watching)) ||
          (gone != null && change.touches(gone))) {
        _reader();
      }
    });
    unawaited(_reader.now());
  }

  @override
  void didUpdateWidget(GuestDisplayScreen old) {
    super.didUpdateWidget(old);
    if (old.of != widget.of) unawaited(_reader.now()); // linked to another screen, in Settings behind the pad
  }

  @override
  void dispose() {
    _timer?.cancel();
    _thanksOver?.cancel();
    _goneOver?.cancel();
    _stale?.cancel();
    unawaited(_live?.cancel());
    _reader.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    _poll.asked();
    final GuestDisplay? view;
    try {
      view = await widget.api.guestDisplay(widget.of);
    } on ApiException catch (err) {
      _poll.missed();
      if (mounted) _lost(err);
      return;
    }
    if (!mounted) return;
    _stale?.cancel();
    _stale = null;
    if (view == null) {
      // a hub from before guest displays: nothing to show a guest, and a word for the staff
      _watching = null;
      _forget();
      if (!_old || _order != null || _failed != null || _thanks || _guest != null) {
        _thanksOver?.cancel();
        setState(() {
          _old = true;
          _failed = null;
          _order = null;
          _guest = null;
          _thanks = false;
        });
      }
      return;
    }
    if (identical(view, _read) && _failed == null && !_old) return;
    _read = view;
    final before = _watching;
    _watching = view.showing;
    final was = _order;
    final next = view.order;
    final left = view.left;
    // the order the screen it is linked to left: with this read, or a moment ago
    final moved = before != null && view.showing != before;
    final gone = moved ? before : _gone;
    var thanks = _thanks, thanked = _thanked;
    if (next != null) {
      thanks = false;
      _thanksOver?.cancel();
      _forget();
    } else if (gone != null && left?.orderId == gone && left!.paidInFull) {
      // it left the order this one was on, and that order is paid: thank you, before the next guest. The
      // hub says whether it is paid: paying and leaving are often one tap, and then no read ever saw the
      // order paid.
      thanks = true;
      thanked = left.name;
      _forget();
      _thanksOver?.cancel();
      _thanksOver = Timer(widget.thanksFor, () {
        if (mounted) setState(() => _thanks = false);
      });
    } else if (moved) {
      // left unpaid, as far as the hub knows. The payment may still be on its way to the hub (it and the
      // word that the order was left are two calls): for a moment this screen still listens for it.
      _gone = before;
      _goneOver?.cancel();
      _goneOver = Timer(widget.lateFor, () => _gone = null);
    }
    final grew = next != null && (was == null || was.orderId != next.orderId || next.lines.length != was.lines.length);
    // the dishes an order comes up with are not news; the ones rung while the guest reads along are
    final watched = next != null && was != null && was.orderId == next.orderId;
    final freshFrom = next == null ? 0 : (watched ? was.lines.length : next.lines.length);
    final (name, known, guest) = (view.name, view.known, view.guest);
    setState(() {
      _order = next;
      _freshFrom = freshFrom;
      _watched = watched;
      _guest = guest;
      _thanks = thanks;
      _thanked = thanked;
      _name = name;
      _known = known;
      _failed = null;
      _old = false;
    });
    if (grew) _toLastDish(jump: was == null || was.orderId != next.orderId);
  }

  void _forget() {
    _goneOver?.cancel();
    _gone = null;
  }

  /// The guest tapped a suggested tip, "No tip", or Change. The hub decides what comes of it; whatever it
  /// said, the screen then shows the check as it stands.
  Future<void> _tip({int? percent, String? amount, int? roundUp, bool none = false, bool change = false}) async {
    final order = _order;
    if (order == null || _tapping) return;
    setState(() => _tapping = true);
    await widget.api.guestTip(
      widget.of,
      order.orderId,
      percent: percent,
      amount: amount,
      roundUp: roundUp,
      none: none,
      change: change,
    );
    if (!mounted) return;
    await _reader.now();
    if (mounted) setState(() => _tapping = false);
  }

  /// The hub did not give the picture, for [err]. The one that is up stays for a moment (a hub that restarts is
  /// back within seconds), then goes: a guest is not shown an order that may have changed since.
  void _lost(ApiException err) {
    if (!sameWhy(_failed, err)) setState(() => _failed = err);
    // a greeting by name goes with the order: whose order is open there now is no longer known
    if (_stale != null || (_order == null && !_thanks && _guest == null)) return;
    _stale = Timer(widget.staleAfter, () {
      _stale = null;
      if (!mounted) return;
      _thanksOver?.cancel();
      _read = null;
      setState(() {
        _order = null;
        _guest = null;
        _thanks = false;
      });
    });
  }

  /// The dish just rung in is the one the guest looks for: the list goes to its end.
  void _toLastDish({required bool jump}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (jump) {
        _scroll.jumpTo(end);
      } else {
        unawaited(_scroll.animateTo(end, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic));
      }
    });
  }

  /// A word in the corner for the staff: what this screen is linked to, and what is wrong when something is.
  String get _note {
    if (_old) return 'The hub is older than guest displays: update the hub.';
    if (_failed case final failed?) return because(failed);
    if (!_known) return 'Linked to ${widget.of}, which is not on.';
    return 'Linked to ${widget.of}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final order = _order;
    final trouble = _old || _failed != null || !_known;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            // the dishes beside the total where the screen is wide and lying down; the total under the
            // dishes on a phone or a tablet standing up
            final wide = box.maxWidth >= 720 && box.maxWidth > box.maxHeight;
            // the size of everything follows the screen: a tablet on the counter, a phone in a stand, a
            // monitor turned to the guest
            final unit = ((wide ? box.maxWidth * 0.58 : box.maxWidth) / 24).clamp(15.0, 40.0);
            final still = MediaQuery.disableAnimationsOf(context);
            final Widget body;
            if (order != null) {
              body = _OrderView(
                key: const ValueKey('guest-order'),
                order: order,
                guest: _guest,
                freshFrom: _freshFrom,
                watched: _watched,
                unit: unit,
                wide: wide,
                scroll: _scroll,
                most: box.maxHeight,
                onTip: _tip,
                busy: _tapping,
              );
            } else if (_thanks) {
              body = _Greeting(
                key: const ValueKey('guest-thanks'),
                art: _Seal.thanks(unit: unit),
                big: _thanked.isEmpty ? 'Thank you!' : 'Thank you, $_thanked!',
                small: 'We hope to see you again soon.',
                foot: _name,
                unit: unit,
              );
            } else if (guestGreeting(_guest).isNotEmpty) {
              // their order is open on the linked screen and has no dish yet: greeted by name already
              body = _Greeting(
                key: const ValueKey('guest-welcome'),
                art: _Seal.hello(unit: unit),
                big: guestGreeting(_guest),
                small: _name,
                unit: unit,
              );
            } else {
              body = _Greeting(
                key: const ValueKey('guest-welcome'),
                art: _Seal.house(_name, unit: unit),
                big: _name.isEmpty ? 'Welcome' : _name,
                small: _name.isEmpty ? '' : 'Welcome',
                unit: unit,
              );
            }
            return Column(
              children: [
                Expanded(
                  // one picture makes way for the next: the old one fades as the new one comes up a little
                  // larger from behind it (the welcome, an order, the thank you)
                  child: AnimatedSwitcher(
                    duration: still ? Duration.zero : const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, coming) => FadeTransition(
                      opacity: coming,
                      child: ScaleTransition(scale: Tween<double>(begin: 0.97, end: 1).animate(coming), child: child),
                    ),
                    child: body,
                  ),
                ),
                Divider(height: 1, color: scheme.outlineVariant),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 4, 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _note,
                          key: const ValueKey('guest-note'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: trouble ? scheme.error : scheme.onSurfaceVariant.withValues(alpha: 0.7),
                          ),
                        ),
                      ),
                      if (widget.onStaff != null)
                        TextButton(
                          key: const ValueKey('guest-staff'),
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

/// The mark over a greeting: one large shape with the restaurant's letters, a wave or a heart on it, and two
/// small shapes that look out from behind it. It is drawn from the restaurant's name and the theme's
/// colours: a restaurant's own logo is not here yet (docs/guest-display.md, "Not built").
class _Seal extends StatelessWidget {
  /// The restaurant's own: the letters of its [name], or a wave where it has none.
  const _Seal.house(this.name, {required this.unit}) : sign = null, thanks = false;

  /// For a guest greeted by name before their first dish.
  const _Seal.hello({required this.unit}) : name = '', sign = Icons.waving_hand_rounded, thanks = false;

  /// For the thank you after a paid order: a heart on the green of what is paid, and it springs in.
  const _Seal.thanks({required this.unit}) : name = '', sign = Icons.favorite_rounded, thanks = true;

  final String name;
  final IconData? sign;
  final bool thanks;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = PosColors.of(context);
    final size = unit * 5.6;
    final letters = sign == null ? monogram(name) : '';
    final ink = thanks ? colors.firedText : scheme.onPrimaryContainer;
    return ExcludeSemantics(
      child: SizedBox(
        width: size * 1.5,
        height: size * 1.1,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              right: size * 0.03,
              top: 0,
              child: ShapeBadge(
                shape: ExpressiveShape.softBurst,
                size: size * 0.44,
                color: scheme.tertiaryContainer,
                child: const SizedBox.shrink(),
              ),
            ),
            Positioned(
              left: size * 0.07,
              bottom: 0,
              child: ShapeBadge(
                shape: ExpressiveShape.pentagon,
                size: size * 0.34,
                color: scheme.secondaryContainer,
                child: const SizedBox.shrink(),
              ),
            ),
            ShapeBadge(
              key: const ValueKey('guest-seal'),
              shape: thanks ? ExpressiveShape.clover4 : ExpressiveShape.cookie8,
              size: size,
              color: thanks ? colors.fired : scheme.primaryContainer,
              arrives: thanks,
              child: letters.isEmpty
                  ? Icon(sign ?? Icons.waving_hand_rounded, size: size * 0.42, color: ink)
                  // (a mark, as large as its shape whatever the size of the type)
                  : Text(
                      letters,
                      key: const ValueKey('guest-seal-letters'),
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontSize: size * (letters.length > 1 ? 0.36 : 0.46),
                        fontWeight: FontWeight.w800,
                        height: 1,
                        color: ink,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What the screen says with no order to show: the restaurant's name and a welcome, the guest's name, or a
/// thank you, each under its mark.
class _Greeting extends StatelessWidget {
  const _Greeting({
    super.key,
    required this.art,
    required this.big,
    required this.small,
    this.foot = '',
    required this.unit,
  });

  /// The mark over the words.
  final Widget art;
  final String big;
  final String small;

  /// Under the two, smaller still: the restaurant's name under a thank you.
  final String foot;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(unit),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            art,
            SizedBox(height: unit * 0.9),
            Text(
              big,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: unit * 2.6, fontWeight: FontWeight.w800, height: 1.1),
            ),
            if (small.isNotEmpty) ...[
              SizedBox(height: unit * 0.5),
              Text(
                small,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: unit * 1.25, color: scheme.onSurfaceVariant),
              ),
            ],
            if (foot.isNotEmpty) ...[
              SizedBox(height: unit * 0.9),
              Text(
                foot,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: unit * 0.9, color: scheme.onSurfaceVariant.withValues(alpha: 0.8)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// An order as the guest reads it: the dishes, and the sums with the total on a card of their own.
class _OrderView extends StatelessWidget {
  const _OrderView({
    super.key,
    required this.order,
    required this.guest,
    required this.freshFrom,
    required this.watched,
    required this.unit,
    required this.wide,
    required this.scroll,
    required this.most,
    required this.onTip,
    this.busy = false,
  });

  final GuestOrder order;

  /// The guest tapped a tip, "No tip" or Change; [busy] while the hub has not answered the last tap.
  final _Tapped onTip;
  final bool busy;

  /// How to greet whose order it is; null for nobody by name.
  final ({String name, bool back})? guest;

  /// The dishes from this one on were rung since the read before: each rises a little and is lit as it comes.
  final int freshFrom;

  /// The order was on this screen at the read before: what it shows for the first time now has just happened.
  final bool watched;
  final double unit;
  final bool wide;
  final ScrollController scroll;

  /// The height there is for the whole of it: on a narrow screen the sums take little more than half.
  final double most;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // the guest's name first and large: it tells them the order is theirs, and that they are known here
    final hello = guestGreeting(guest);
    final named = guest != null && guest!.name.isNotEmpty;
    final dishes = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(unit, unit * 0.7, unit, unit * 0.3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hello.isNotEmpty)
                Text(
                  hello,
                  key: const ValueKey('guest-hello'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: unit * 1.35,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                    color: scheme.primary,
                  ),
                ),
              Text(
                // the name stands in the greeting: it is not said twice
                [order.where, if (!named) order.detail].where((part) => part.isNotEmpty).join(' · '),
                key: const ValueKey('guest-where'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: unit * (hello.isEmpty ? 0.95 : 0.85),
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: scroll,
            padding: EdgeInsets.fromLTRB(unit * 0.5, 0, unit * 0.5, unit * 0.6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, line) in order.lines.indexed)
                  KeyedSubtree(
                    key: ValueKey('guest-line:$i'),
                    // by its name: a row that stands for another dish because one above it went is not a
                    // dish that changed, and is not lit
                    child: Fresh(
                      key: ValueKey(line.name),
                      fresh: i >= freshFrom,
                      mark: (line.qty, line.amount),
                      radius: unit * 0.6,
                      child: _DishRow(line: line, unit: unit),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
    final sums = _Sums(
      order: order,
      name: named ? guest!.name : '',
      unit: unit,
      watched: watched,
      onTip: onTip,
      busy: busy,
    );
    // a little more of a narrow screen where a tip is suggested, so the amounts are read without scrolling,
    // and more again where there are two rows of them or a "No tip" button under them
    final tips = order.tips;
    final share = tips == null ? (order.tip == null ? 0.55 : 0.6) : (tips.rows.length > 4 || tips.noTip ? 0.72 : 0.65);
    // but never so much that the greeting over the dishes and one dish under it have no room, whatever the
    // size of the type
    final type = MediaQuery.textScalerOf(context).scale(unit) / unit;
    final least = unit * (1.6 + (hello.isEmpty ? 2.6 : 5.8) * type);
    if (wide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 58, child: dishes),
          Expanded(
            flex: 42,
            child: Padding(
              padding: EdgeInsets.fromLTRB(0, unit * 0.6, unit * 0.6, unit * 0.6),
              child: _SumsCard(
                paid: order.paidInFull,
                corners: BorderRadius.circular(unit * 1.2),
                child: Center(child: SingleChildScrollView(child: sums)),
              ),
            ),
          ),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, room) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: dishes),
          _SumsCard(
            paid: order.paidInFull,
            corners: BorderRadius.vertical(top: Radius.circular(unit * 1.3)),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: math.max(math.min(most * share, room.maxHeight - least), 120)),
              child: SingleChildScrollView(child: sums),
            ),
          ),
        ],
      ),
    );
  }
}

/// One dish: how many, on a badge; its name and what it comes to; its choices and a comp on it in words under
/// the name.
class _DishRow extends StatelessWidget {
  const _DishRow({required this.line, required this.unit});

  final GuestLine line;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final big = TextStyle(fontSize: unit, fontWeight: FontWeight.w600, height: 1.25);
    final lead = EdgeInsets.only(top: unit * 0.06); // the name and the amount stand level with the number
    return Padding(
      padding: EdgeInsets.symmetric(vertical: unit * 0.22, horizontal: unit * 0.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            constraints: BoxConstraints(minWidth: unit * 1.5),
            padding: EdgeInsets.symmetric(vertical: unit * 0.06, horizontal: unit * 0.3),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(unit * 0.45),
            ),
            child: Text(
              '${line.qty}',
              textAlign: TextAlign.center,
              style: big.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.onSecondaryContainer,
                fontFeatures: PosTheme.tabular,
              ),
            ),
          ),
          SizedBox(width: unit * 0.45),
          Expanded(
            child: Padding(
              padding: lead,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(line.name, style: big),
                  for (final note in line.notes)
                    Padding(
                      padding: EdgeInsets.only(left: unit * 0.8 * note.depth, top: unit * 0.08),
                      child: Text(
                        note.text,
                        style: TextStyle(fontSize: unit * 0.78, color: scheme.onSurfaceVariant, height: 1.25),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(width: unit * 0.6),
          Padding(
            padding: lead,
            child: Text(line.amount, style: big.copyWith(fontFeatures: PosTheme.tabular)),
          ),
        ],
      ),
    );
  }
}

/// A tap on the tip suggestions: one of a percentage, a dollar amount, a round-up, "No tip", or Change.
typedef _Tapped = Future<void> Function({int? percent, String? amount, int? roundUp, bool none, bool change});

/// The ground the sums stand on and the ink on it: the theme's own tint, and the green of what is paid once
/// the order is paid in full.
({Color ground, Color ink}) _sumsColors(BuildContext context, {required bool paid}) {
  final scheme = Theme.of(context).colorScheme;
  final colors = PosColors.of(context);
  return paid
      ? (ground: colors.fired, ink: colors.firedText)
      : (ground: scheme.primaryContainer, ink: scheme.onPrimaryContainer);
}

/// The card the sums stand on. It turns to the green of what is paid as the order is paid in full: the
/// guest sees it from across the counter, before they read a word.
class _SumsCard extends StatelessWidget {
  const _SumsCard({required this.paid, required this.corners, required this.child});

  final bool paid;
  final BorderRadius corners;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      key: const ValueKey('guest-sums'),
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : PosMotion.defaultDuration,
      curve: PosMotion.effects,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _sumsColors(context, paid: paid).ground,
        borderRadius: corners,
      ),
      child: child,
    );
  }
}

/// On the card: the subtotal, each discount and charge, the tax; the total, large; what was paid and what is
/// still due; and the tips the location suggests, or what the guest chose of them.
class _Sums extends StatelessWidget {
  const _Sums({
    required this.order,
    required this.name,
    required this.unit,
    required this.watched,
    required this.onTip,
    this.busy = false,
  });

  final GuestOrder order;
  final _Tapped onTip;
  final bool busy;

  /// What to call the guest in the thank you; empty for nobody by name.
  final String name;
  final double unit;

  /// The order was on the screen before this read: a tick or a heart first shown now springs in.
  final bool watched;

  @override
  Widget build(BuildContext context) {
    final (:ground, :ink) = _sumsColors(context, paid: order.paidInFull);
    final quiet = ink.withValues(alpha: 0.8);
    final small = TextStyle(fontSize: unit * 0.85, color: quiet, height: 1.3);
    final word = TextStyle(fontSize: unit * 1.3, fontWeight: FontWeight.w700, height: 1.15, color: ink);
    final large = TextStyle(fontSize: unit * 2.1, fontWeight: FontWeight.w800, height: 1.15, color: ink);
    Widget row(GuestRow sum, {Key? key}) => Padding(
      key: key,
      padding: EdgeInsets.symmetric(vertical: unit * 0.1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(sum.label, style: small)),
          if (sum.amount.isNotEmpty) ...[
            SizedBox(width: unit * 0.6),
            Text(sum.amount, style: small.copyWith(fontFeatures: PosTheme.tabular)),
          ],
        ],
      ),
    );
    Widget figure(String label, String amount, {required Key key}) => Padding(
      padding: EdgeInsets.symmetric(vertical: unit * 0.15),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(label, style: word),
          SizedBox(width: unit * 0.6),
          // a figure too long for the row (large type on a phone) is drawn smaller, never cut; and one that
          // changes rolls to what it is now
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Rolling(
                dollars(amount),
                textKey: key,
                style: large.copyWith(fontFeatures: PosTheme.tabular),
              ),
            ),
          ),
        ],
      ),
    );
    final due = order.due;
    final tips = order.tips;
    final tip = order.tip;
    final paidWords = TextStyle(fontSize: unit * 1.15, fontWeight: FontWeight.w700, color: ink);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: unit, vertical: unit * 0.7),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, sum) in order.sums.indexed) row(sum, key: ValueKey('guest-sum:$i')),
          SizedBox(height: unit * 0.2),
          figure('Total', order.total, key: const ValueKey('guest-total')),
          for (final (i, paid) in order.paid.indexed) row(paid, key: ValueKey('guest-paid:$i')),
          if (due != null && !order.paidInFull) figure('Due', due, key: const ValueKey('guest-due')),
          if (tips != null) _Tips(tips: tips, unit: unit, ink: ink, onTip: onTip, busy: busy),
          if (tips == null && tip != null)
            _TipChosen(amount: tip.amount, unit: unit, ink: ink, arrives: watched, onTip: onTip, busy: busy),
          if (order.paidInFull)
            Padding(
              padding: EdgeInsets.only(top: unit * 0.45),
              child: Row(
                key: const ValueKey('guest-paid-in-full'),
                children: [
                  ShapeBadge(
                    key: const ValueKey('guest-paid-tick'),
                    shape: ExpressiveShape.cookie8,
                    size: unit * 2.1,
                    color: ink,
                    arrives: watched,
                    child: Icon(Icons.check_rounded, size: unit * 1.3, color: ground),
                  ),
                  SizedBox(width: unit * 0.5),
                  // two sentences, and a line that is too short breaks between them: the thank you, with
                  // the name in it, goes under "Paid in full." whole
                  Expanded(
                    child: Wrap(
                      spacing: unit * 0.3,
                      children: [
                        Text('Paid in full.', style: paidWords),
                        Text(
                          name.isEmpty ? 'Thank you!' : 'Thank you, $name!',
                          key: const ValueKey('guest-paid-thanks'),
                          style: paidWords,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The tips suggested, side by side: each percentage with what it comes to, and under them what they are
/// percentages of; on a small check, dollar amounts; after them, any round-up of the total ("To $45" over
/// "$0.70"). Up to four stand in one row, five or six in rows of
/// three. Where the guest taps ([GuestTips.tap]) each is a button, with "No tip" under them where the rules
/// have one; otherwise nothing here can be tapped, and the guest reads them and tips as they always did.
///
/// A button is the white of the page on the card's tint; an amount that is only read is the card's own, in
/// a thin line.
class _Tips extends StatelessWidget {
  const _Tips({required this.tips, required this.unit, required this.ink, required this.onTip, this.busy = false});

  final GuestTips tips;
  final double unit;

  /// The ink of the card they stand on.
  final Color ink;
  final _Tapped onTip;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = ink.withValues(alpha: 0.8);
    final label = Theme.of(context).textTheme.labelLarge; // a button's own type, at the size of this screen
    final tap = tips.tap;
    final across = tips.rows.length <= 4 ? tips.rows.length : 3;
    final on = tap ? scheme.onSurface : ink;
    final corners = BorderRadius.circular(unit * 0.8);
    final shape = RoundedRectangleBorder(
      side: BorderSide(color: tap ? Colors.transparent : ink.withValues(alpha: 0.35)),
      borderRadius: corners,
    );
    Widget box(GuestTipRow row) {
      final percent = row.percent;
      final step = row.roundUp;
      // what stands over the amount: the percentage, or the total a round-up comes to
      final over = percent != null ? '$percent%' : (step != null ? 'To ${GuestTips.dollar(row.to ?? '')}' : null);
      final words = Padding(
        padding: EdgeInsets.symmetric(vertical: unit * 0.4, horizontal: unit * 0.3),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (over != null)
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  over,
                  maxLines: 1,
                  style: TextStyle(fontSize: unit, fontWeight: FontWeight.w800, height: 1.2, color: on),
                ),
              ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                over == null ? GuestTips.dollar(row.amount) : '\$${row.amount}',
                maxLines: 1,
                style: over == null
                    ? TextStyle(fontSize: unit * 1.05, fontWeight: FontWeight.w800, height: 1.25, color: on)
                    : TextStyle(
                        fontSize: unit * 0.9,
                        height: 1.25,
                        color: tap ? scheme.onSurfaceVariant : quiet,
                        fontFeatures: PosTheme.tabular,
                      ),
              ),
            ),
          ],
        ),
      );
      return Material(
        key: ValueKey(
          step != null
              ? 'guest-tip:up:$step'
              : percent == null
              ? 'guest-tip:\$${row.amount}'
              : 'guest-tip:$percent',
        ),
        color: tap ? scheme.surface : Colors.transparent,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: tap
            ? InkWell(
                onTap: busy
                    ? null
                    : () => step != null
                          ? onTip(roundUp: step)
                          : onTip(percent: percent, amount: percent == null ? row.amount : null),
                child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: words),
              )
            : words,
      );
    }

    return Padding(
      key: const ValueKey('guest-tips'),
      padding: EdgeInsets.only(top: unit * 0.5),
      child: Opacity(
        opacity: busy ? 0.6 : 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tap ? 'Add a tip?' : 'Suggested tip',
              style: TextStyle(fontSize: unit * 0.85, fontWeight: FontWeight.w700, color: quiet),
            ),
            SizedBox(height: unit * 0.3),
            for (var first = 0; first < tips.rows.length; first += across) ...[
              if (first > 0) SizedBox(height: unit * 0.4),
              // one height for all of a row: a long amount is drawn smaller, and its box must not be shorter
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = first; i < first + across; i++) ...[
                      if (i > first) SizedBox(width: unit * 0.4),
                      // a last row that is short keeps the width of the boxes above it
                      Expanded(child: i < tips.rows.length ? box(tips.rows[i]) : const SizedBox.shrink()),
                    ],
                  ],
                ),
              ),
            ],
            if (tips.noTip) ...[
              SizedBox(height: unit * 0.4),
              OutlinedButton(
                key: const ValueKey('guest-no-tip'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  foregroundColor: ink,
                  side: BorderSide(color: ink.withValues(alpha: 0.45)),
                  textStyle: label?.copyWith(fontSize: unit * 0.9, fontWeight: FontWeight.w600),
                  shape: RoundedRectangleBorder(borderRadius: corners),
                ),
                onPressed: busy ? null : () => onTip(none: true),
                child: const Text('No tip'),
              ),
            ],
            if (tips.basis.isNotEmpty) ...[
              SizedBox(height: unit * 0.25),
              Text(
                tips.basis,
                style: TextStyle(fontSize: unit * 0.72, color: quiet, height: 1.3),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// What the guest chose where they tap: the tip they added, with a heart and a thank you, or nothing said
/// after "No tip"; and beside it the way back to the suggestions, for a tap that was a slip.
class _TipChosen extends StatelessWidget {
  const _TipChosen({
    required this.amount,
    required this.unit,
    required this.ink,
    required this.arrives,
    required this.onTip,
    this.busy = false,
  });

  /// The tip on the check, or null: they tapped "No tip".
  final String? amount;
  final double unit;

  /// The ink of the card it stands on.
  final Color ink;

  /// It is first shown on an order the guest was already looking at: the heart springs in.
  final bool arrives;
  final _Tapped onTip;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final amount = this.amount;
    final change = TextButton(
      key: const ValueKey('guest-tip-change'),
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: ink,
        textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: unit * 0.85, fontWeight: FontWeight.w700),
      ),
      onPressed: busy ? null : () => onTip(change: true),
      child: Text(amount == null ? 'Add a tip' : 'Change'),
    );
    return Padding(
      key: const ValueKey('guest-tip-chosen'),
      padding: EdgeInsets.only(top: unit * 0.3),
      child: amount == null
          ? Align(alignment: Alignment.centerRight, child: change)
          : Row(
              children: [
                ShapeBadge(
                  shape: ExpressiveShape.clover4,
                  size: unit * 1.8,
                  color: scheme.surface,
                  arrives: arrives,
                  child: Icon(Icons.favorite_rounded, size: unit, color: scheme.primary),
                ),
                SizedBox(width: unit * 0.45),
                Expanded(
                  child: Text(
                    'Tip of \$$amount added. Thank you!',
                    key: const ValueKey('guest-tip-added'),
                    style: TextStyle(fontSize: unit * 0.9, fontWeight: FontWeight.w600, height: 1.25, color: ink),
                  ),
                ),
                change,
              ],
            ),
    );
  }
}
