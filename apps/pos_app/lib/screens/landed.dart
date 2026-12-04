import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'expressive.dart';

/// A tap that put something somewhere: a dish rung onto the check. One is made for each such tap, and the
/// counts that went up for it ([Landed]) give one small jump, which says where the dish went: on a phone the
/// check is on another tab, and the count on that tab is all there is to see of it (docs/motion.md).
///
/// It is the tap's, not the count's: a count that goes up because somebody else rang the same dish at another
/// terminal has no [Arrival] and stands still, as everything does that nobody at this screen asked for
/// (docs/nothing-shifts.md).
class Arrival {
  Arrival() : _at = _now();

  final Duration _at;
  final _seenBy = <Object>{};

  static Duration _now() => SchedulerBinding.instance.currentSystemFrameTimeStamp;

  /// A count shown this long after the tap is not the tap's answer any more (a tile scrolled to later, a
  /// search that lists the dish again): it does not jump.
  static const _fresh = Duration(seconds: 1);

  /// Whether the count called [id] is to jump for this tap: once each, and only while the tap is fresh.
  bool _takes(Object id) => _now() - _at < _fresh && _seenBy.add(id);
}

/// A count that gives one small jump when a tap just added to it ([landing]): it grows a third and springs
/// back, in less than a third of a second, and takes no room doing it (it is drawn larger, not laid out
/// larger). With no [landing], or one it has answered already, it stands still. On a device set to reduce
/// motion it never moves.
class Landed extends StatefulWidget {
  const Landed({super.key, required this.landing, required this.id, required this.child});

  final Arrival? landing;

  /// Which count this is, among those that show the same landing: each jumps once.
  final Object id;
  final Widget child;

  @override
  State<Landed> createState() => _LandedState();
}

class _LandedState extends State<Landed> with SingleTickerProviderStateMixin {
  late final AnimationController _jump = AnimationController(vsync: this, duration: PosMotion.fastDuration, value: 1);
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.34).chain(CurveTween(curve: Curves.easeOutCubic)), weight: 28),
    TweenSequenceItem(tween: Tween(begin: 1.34, end: 1.0).chain(CurveTween(curve: PosMotion.fastSpatial)), weight: 72),
  ]).animate(_jump);
  var _looked = false;

  void _look() {
    final landing = widget.landing;
    if (landing == null || !landing._takes(widget.id)) return;
    if (MediaQuery.disableAnimationsOf(context)) return;
    _jump.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_looked) return;
    _looked = true;
    _look(); // a count that is first on the screen because of the tap
  }

  @override
  void didUpdateWidget(Landed old) {
    super.didUpdateWidget(old);
    if (!identical(widget.landing, old.landing)) _look();
  }

  @override
  void dispose() {
    _jump.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(scale: _scale, child: widget.child);
}
