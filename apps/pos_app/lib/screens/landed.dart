import 'package:flutter/rendering.dart';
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
  Arrival() : _made = _now() {
    // (for a tap nobody asks about in its first frame: it is old a second after that frame all the same)
    SchedulerBinding.instance.addPostFrameCallback((_) => _at ??= _now());
  }

  /// The frame the tap fell in. A screen that stands still draws no frames, so on a kitchen screen between
  /// two tickets, or at a menu nobody has touched for a while, this frame may be minutes old, and a quick
  /// tap is over before the next one is drawn.
  final Duration _made;

  /// The first frame drawn after the tap, the one that shows what it did: the tap's own time.
  Duration? _at;
  final _seenBy = <Object>{};

  static Duration _now() => SchedulerBinding.instance.currentSystemFrameTimeStamp;

  /// A count shown this long after the tap is not the tap's answer any more (a tile scrolled to later, a
  /// search that lists the dish again): it does not jump.
  static const _fresh = Duration(seconds: 1);

  /// Whether what is called [id] is to move for this tap: once each, and only while the tap is fresh. What
  /// asks is what moves (a count that jumps, a list that closes up, a mark that springs in); asking is the
  /// taking, so it asks once, when it is first shown the tap.
  bool takes(Object id) {
    final now = _now();
    if (now != _made) _at ??= now; // asked in the first frame after the tap: this is that frame
    return now - (_at ?? _made) < _fresh && _seenBy.add(id);
  }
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
    if (landing == null || !landing.takes(widget.id)) return;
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

/// Cards in columns, read across and then down: the first card of each column is the first of its row, and
/// each column packs its own, so a short card leaves no gap under it. Every card is as wide as its column.
///
/// When a tap at this screen took a card away ([answers], the [Arrival] made for that tap), the cards that
/// are left glide to the places they now have, in about a third of a second. The eye follows each one to
/// where it went, where a list that is simply another one has to be read again from its top
/// (docs/motion.md, "The tickets close up").
///
/// Only the picture glides. Every card is laid out in its new place from the first frame, so a tap during
/// the glide reaches what stands at that place, as it did when there was no glide, and nothing is measured
/// twice.
///
/// Cards that take other places with no [answers] (the hub said a ticket left; another one came) are in
/// them at once, as everything is that nobody at this screen asked for (docs/nothing-shifts.md). So are all
/// of them on a device set to reduce motion.
class ClosingUp extends StatefulWidget {
  const ClosingUp({
    super.key,
    required this.columns,
    required this.gap,
    required this.ids,
    required this.children,
    this.answers,
  }) : assert(ids.length == children.length);

  final int columns;

  /// Between two columns, and under every card.
  final double gap;

  /// What each of [children] is, the same from one build to the next: a card is followed by it.
  final List<Object> ids;
  final List<Widget> children;

  /// The tap this build answers, when it answers one.
  final Arrival? answers;

  @override
  State<ClosingUp> createState() => _ClosingUpState();
}

class _ClosingUpState extends State<ClosingUp> with SingleTickerProviderStateMixin {
  late final AnimationController _glide = AnimationController(
    vsync: this,
    duration: PosMotion.defaultDuration,
    value: 1,
  );
  late final Animation<double> _move = CurvedAnimation(parent: _glide, curve: PosMotion.defaultSpatial);

  @override
  void dispose() {
    _glide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final answers = widget.answers;
    // (once for each tap, and only while the tap is fresh: a card that leaves later left by itself)
    final armed = answers != null && !MediaQuery.disableAnimationsOf(context) && answers.takes(this);
    return _Columns(
      columns: widget.columns,
      gap: widget.gap,
      ids: widget.ids,
      move: _move,
      armed: armed,
      onGlide: () => _glide.forward(from: 0),
      children: widget.children,
    );
  }
}

class _Columns extends MultiChildRenderObjectWidget {
  const _Columns({
    required this.columns,
    required this.gap,
    required this.ids,
    required this.move,
    required this.armed,
    required this.onGlide,
    required super.children,
  });

  final int columns;
  final double gap;
  final List<Object> ids;
  final Animation<double> move;
  final bool armed;
  final VoidCallback onGlide;

  @override
  RenderClosingUp createRenderObject(BuildContext context) =>
      RenderClosingUp(columns: columns, gap: gap, ids: ids, move: move, onGlide: onGlide);

  @override
  void updateRenderObject(BuildContext context, RenderClosingUp renderObject) {
    renderObject
      ..columns = columns
      ..gap = gap
      ..ids = ids
      ..onGlide = onGlide;
    if (armed) renderObject.arm();
  }
}

class _Place extends ContainerBoxParentData<RenderBox> {}

/// The columns of [ClosingUp]. Where a card stands is [BoxParentData.offset], as everywhere; where it is
/// drawn while it glides is [drawnAt].
class RenderClosingUp extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _Place>, RenderBoxContainerDefaultsMixin<RenderBox, _Place> {
  RenderClosingUp({
    required this._columns,
    required this._gap,
    required this._ids,
    required this._move,
    required this.onGlide,
  });

  int _columns;
  set columns(int value) {
    if (value == _columns) return;
    _columns = value;
    markNeedsLayout();
  }

  double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  List<Object> _ids;
  set ids(List<Object> value) {
    _ids = value; // (a card that came or went is a child that came or went: that asks for the layout)
  }

  final Animation<double> _move;
  VoidCallback onGlide;

  var _armed = false;
  var _stood = <Object, Offset>{}; // where each card stood at the last layout
  var _from = <Object, Offset>{}; // how far from its place each gliding card set out

  /// The next layout answers a tap: cards that stand elsewhere after it glide there.
  void arm() {
    _armed = true;
    markNeedsLayout();
  }

  /// How far from its place the card [id] is drawn right now: nothing, unless it glides.
  Offset awayOf(Object id) {
    final from = _from[id];
    return from == null ? Offset.zero : from * (1 - _move.value);
  }

  /// Where the card [id] is drawn right now, in this box; null for a card that is not here.
  Offset? drawnAt(Object id) {
    final stands = _stood[id];
    return stands == null ? null : stands + awayOf(id);
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _Place) child.parentData = _Place();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _move.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _move.removeListener(markNeedsPaint);
    super.detach();
  }

  double _columnWidth(double width) => ((width - _gap * (_columns - 1)) / _columns).floorToDouble();

  /// Lays the cards out with [layoutChild] and says how tall the columns are; [place] is told where each
  /// card stands.
  double _pack(
    BoxConstraints constraints,
    Size Function(RenderBox child, BoxConstraints constraints) layoutChild, [
    void Function(RenderBox child, int index, Offset at)? place,
  ]) {
    final width = _columnWidth(constraints.maxWidth);
    final each = BoxConstraints.tightFor(width: width);
    final tops = List<double>.filled(_columns, 0);
    var index = 0;
    for (var child = firstChild; child != null; child = childAfter(child), index++) {
      final column = index % _columns;
      final size = layoutChild(child, each);
      place?.call(child, index, Offset(column * (width + _gap), tops[column]));
      tops[column] += size.height + _gap;
    }
    return tops.fold(0.0, (tallest, top) => top > tallest ? top : tallest);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(Size(constraints.maxWidth, _pack(constraints, ChildLayoutHelper.dryLayoutChild)));

  @override
  void performLayout() {
    final stands = <Object, Offset>{};
    final height = _pack(constraints, ChildLayoutHelper.layoutChild, (child, index, at) {
      (child.parentData! as _Place).offset = at;
      if (index < _ids.length) stands[_ids[index]] = at;
    });
    size = constraints.constrain(Size(constraints.maxWidth, height));
    // A card that was here and stands elsewhere now, after a tap: every card sets out again, from where it
    // is drawn at this moment (a second tap during a glide takes each one on from mid-way).
    final glides = _armed && stands.entries.any((card) => _stood[card.key] != null && _stood[card.key] != card.value);
    final from = <Object, Offset>{};
    for (final MapEntry(key: id, value: at) in stands.entries) {
      final stood = _stood[id];
      if (stood == null) continue; // a card that was not here is simply here
      if (glides) {
        final away = stood + awayOf(id) - at;
        if (away != Offset.zero) from[id] = away;
      } else if (stood == at && _from.containsKey(id)) {
        from[id] = _from[id]!; // still on its way from the tap before
      }
    }
    _stood = stands;
    _from = from;
    _armed = false;
    if (glides) onGlide();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    var index = 0;
    for (var child = firstChild; child != null; child = childAfter(child), index++) {
      final away = index < _ids.length ? awayOf(_ids[index]) : Offset.zero;
      context.paintChild(child, offset + (child.parentData! as _Place).offset + away);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      defaultComputeDistanceToFirstActualBaseline(baseline);
}
