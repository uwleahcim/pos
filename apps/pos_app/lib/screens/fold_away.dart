import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'expressive.dart';

/// A sheet that lies over the screen under the line it belongs to, and folds away into that line.
///
/// It comes out of the line from the top down and goes back the way it came, so the eye is told where it came
/// from, and where what was typed on it went (Mike, 2026-12-04: "Animations should be used to help guide
/// function"). Somebody asks for the move each time: the arrow that opens the sheet, a tap elsewhere that
/// puts it away. Nothing else on the screen moves with it, since the sheet lies over what is under it
/// (docs/nothing-shifts.md, "Motion").
///
/// While it folds away it is what it was when it was put away: it takes no tap and holds no cursor (a box on
/// it that had the keyboard gives it up), and when it is folded it is gone. Where the device asks for less
/// motion it is there and gone at once.
class FoldAway extends StatefulWidget {
  const FoldAway({super.key, required this.sheet});

  /// What lies on the sheet; null folds it away.
  final Widget? sheet;

  @override
  State<FoldAway> createState() => _FoldAwayState();
}

class _FoldAwayState extends State<FoldAway> with SingleTickerProviderStateMixin {
  late final AnimationController _fold;
  late final Animation<double> _height;
  Widget? _last; // the sheet as it was last out: what folds away

  @override
  void initState() {
    super.initState();
    _fold = AnimationController(
      vsync: this,
      duration: PosMotion.defaultDuration,
      reverseDuration: const Duration(milliseconds: 200),
      value: widget.sheet == null ? 0 : 1,
    )..addStatusListener(_moved);
    // Its edge runs a touch past its place and comes back, as the screens do when they open; it goes away
    // slowly first and then fast, as something that is let go. Only its edge moves: what is on it neither
    // fades nor slides, so a word on it is where it will be from the frame it is first seen.
    _height = CurvedAnimation(parent: _fold, curve: PosMotion.defaultSpatial, reverseCurve: Curves.easeOutCubic);
  }

  void _moved(AnimationStatus status) {
    if (status.isDismissed && mounted && _last != null) setState(() => _last = null);
  }

  @override
  void didUpdateWidget(FoldAway old) {
    super.didUpdateWidget(old);
    final out = widget.sheet != null;
    if (out == (old.sheet != null)) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      if (!out) _last = null;
      _fold.value = out ? 1 : 0;
    } else if (out) {
      _fold.forward();
    } else {
      _fold.reverse();
    }
  }

  @override
  void dispose() {
    _fold.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final away = widget.sheet == null;
    if (!away) _last = widget.sheet;
    final sheet = _last;
    if (sheet == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return IgnorePointer(
      ignoring: away,
      child: ExcludeFocus(
        excluding: away,
        child: ExcludeSemantics(
          excluding: away,
          child: Material(
            color: scheme.surfaceContainerLowest,
            elevation: 6,
            shape: RoundedRectangleBorder(
              side: BorderSide(color: scheme.outlineVariant),
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
            ),
            clipBehavior: Clip.antiAlias,
            child: AnimatedBuilder(
              animation: _height,
              builder: (context, child) =>
                  Align(alignment: Alignment.topCenter, heightFactor: math.max(0, _height.value), child: child),
              child: sheet,
            ),
          ),
        ),
      ),
    );
  }
}

/// What a tap opens under its own line in a list: the rest of a guest, a server's other figures, the parties
/// seated earlier. It comes out from under the line from the top down and goes back the way it came, and the
/// lines below go down and come up with its edge: the tap asked for that room, so it is seen being made
/// instead of the list jumping (docs/motion.md). Only the edge moves. What is on it neither fades nor slides,
/// and its edge does not run past its place, so nothing under it is pushed further than it will stand.
///
/// [builder] is asked only while it is open or on its way: closed, it costs nothing. While it folds away it
/// takes no tap and holds no cursor. One that is open when it is first on the screen (a list scrolled back to
/// a row left open) is simply there. Where the device asks for less motion it is there and gone at once.
///
/// What was tapped stays under the finger. Where a tap on a row folds what is out above it (another row's
/// settings, as this one's come out), the rows between would go up with that edge and take the tapped row
/// from under the finger, off the screen if what folds is tall. So the list is scrolled back by what is
/// lost above the tap, in the same frames: the tapped row stands still and the rows above it come down
/// (docs/motion.md, "What was tapped stays under the finger"). At the top of a list there is nothing to
/// scroll back, and the row goes up as far as that is short. A row that is put elsewhere in its list as it
/// folds (a field moved out of its box) has no place yet to go by: it folds, and the list is left alone.
///
/// One that is asked to fold while what it is in folds too (a field's settings in a row's settings) goes
/// away with that, whole: one edge moves, not two.
class Unfold extends StatefulWidget {
  const Unfold({super.key, required this.open, required this.builder});

  final bool open;
  final WidgetBuilder builder;

  @override
  State<Unfold> createState() => _UnfoldState();
}

class _UnfoldState extends State<Unfold> with SingleTickerProviderStateMixin {
  late final AnimationController _fold;
  late final Animation<double> _height;

  /// The list that is scrolled back as this folds above the tap, so the tapped row stands still.
  ScrollableState? _held;
  double _whole = 0; // how tall it stood, whole, as it began to fold
  double _from = 0; // how far out it was then
  double _given = 0; // what it has lost since

  /// It was asked to fold while what it is in was folding: it goes with that, as it stood.
  bool _goesWithIt = false;

  @override
  void initState() {
    super.initState();
    _LastTap.listen();
    _fold = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      reverseDuration: const Duration(milliseconds: 200),
      value: widget.open ? 1 : 0,
    )..addStatusListener(_moved);
    _height = CurvedAnimation(parent: _fold, curve: Curves.easeOutCubic, reverseCurve: Curves.easeOutCubic)
      ..addListener(_lost);
  }

  void _moved(AnimationStatus status) {
    if (!status.isAnimating) _letGo();
    if (status.isDismissed && mounted) setState(() {}); // folded: it is gone
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // what it is in came out again before it was gone: this one is as it was asked to be
    if (_goesWithIt && !_Folding.of(context)) {
      _goesWithIt = false;
      _fold.value = widget.open ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(Unfold old) {
    super.didUpdateWidget(old);
    if (widget.open == old.open) return;
    _letGo();
    if (widget.open) {
      _goesWithIt = false;
    } else if (_Folding.of(context)) {
      _goesWithIt = true;
      return;
    } else {
      _hold();
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _fold.value = widget.open ? 1 : 0;
    } else if (widget.open) {
      _fold.forward();
    } else {
      _fold.reverse();
    }
  }

  /// As it begins to fold: whether it stands above what was just tapped, in a list that can be scrolled
  /// back. If so that list is [_held] until it is folded.
  void _hold() {
    final tapped = _LastTap.at;
    final box = context.findRenderObject();
    if (tapped == null || box is! RenderBox || !box.attached || !box.hasSize || box.size.height <= 0) return;
    final shown = _height.value.clamp(0.0, 1.0);
    if (shown <= 0 || !_hasItsPlace(box)) return;
    if (box.localToGlobal(Offset(0, box.size.height)).dy > tapped.dy) return; // it is the tapped row's own
    ScrollableState? list;
    context.visitAncestorElements((element) {
      if (element case StatefulElement(state: final ScrollableState state)) {
        final position = state.position;
        if (position.axis == Axis.vertical &&
            position.hasPixels &&
            position.hasContentDimensions &&
            position.pixels > position.minScrollExtent) {
          list = state;
          return false;
        }
      }
      return true;
    });
    if (list == null) return;
    _held = list;
    _whole = box.size.height / shown;
    _from = shown;
    _given = 0;
  }

  /// Whether it can be said where [box] stands. This is asked while the rows are built anew: one that stands
  /// elsewhere in its list from now on gets its place there as the list is laid out, and until then Flutter
  /// throws when it is asked for it. One that is only kept while it is out of sight has none at all.
  static bool _hasItsPlace(RenderObject box) {
    for (var at = box; at.parent != null; at = at.parent!) {
      if (!at.parent!.paintsChild(at)) return false;
      if (at.parentData case final SliverMultiBoxAdaptorParentData row when row.layoutOffset == null) return false;
    }
    return true;
  }

  /// Its edge moved: the list it is held in goes back by what it lost. It is done here, as the edge is
  /// told to move and before the frame is laid out, so the list and the edge move in one frame.
  void _lost() {
    final list = _held;
    if (list == null) return;
    final lost = _whole * (_from - _height.value.clamp(0.0, 1.0)) - _given;
    if (lost <= 0) return;
    _given += lost;
    if (!list.mounted) return;
    final position = list.position;
    if (!position.hasPixels || !position.hasContentDimensions) return;
    final room = position.pixels - position.minScrollExtent;
    if (room > 0) position.correctBy(-math.min(lost, room));
  }

  /// It is folded, or asked for again: the list is no longer held. What listens to the list (the bar at the
  /// top, which is tinted while something is scrolled under it) is told where it stands now.
  void _letGo() {
    final list = _held;
    if (list == null) return;
    _held = null;
    final given = _given;
    if (given <= 0) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!list.mounted) return;
      final position = list.position;
      if (position.hasPixels && position.hasContentDimensions) position.didUpdateScrollPositionBy(-given);
    });
  }

  @override
  void dispose() {
    _held = null;
    _fold.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final away = !widget.open;
    if (away && _fold.isDismissed) return const SizedBox.shrink();
    return IgnorePointer(
      ignoring: away,
      child: ExcludeFocus(
        excluding: away,
        child: ExcludeSemantics(
          excluding: away,
          child: _Folding(
            folding: away,
            child: AnimatedBuilder(
              animation: _height,
              builder: (context, child) => _Edge(shown: _height.value.clamp(0.0, 1.0), child: child),
              child: widget.builder(context),
            ),
          ),
        ),
      ),
    );
  }
}

/// Whether what is under it is in an [Unfold] that is folding away.
class _Folding extends InheritedWidget {
  const _Folding({required this.folding, required super.child});

  final bool folding;

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_Folding>()?.folding ?? false;

  @override
  bool updateShouldNotify(_Folding old) => folding != old.folding;
}

/// Where the finger that was just lifted is: known for the one frame that follows the tap, which is the
/// frame an [Unfold] the tap asked to fold begins in. Later (the hub said something, a timer ran) nothing
/// was tapped, and nothing is held for it.
abstract final class _LastTap {
  static Offset? at;
  static bool _listening = false;

  static void listen() {
    if (_listening) return;
    _listening = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_seen);
  }

  static void _seen(PointerEvent event) {
    if (event is! PointerUpEvent) return;
    final here = event.position;
    at = here;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (identical(at, here)) at = null;
    });
  }
}

/// An [Unfold] of what may be gone when it folds: the settings of whichever thing is picked in the row above
/// them. It is out while there is a [child], and folds away with the child it had last, as that was: once
/// nothing is picked there is nothing left to build its settings of. One child after another (another thing
/// picked while the first is out) is the same room with other words in it: nothing folds for that.
class UnfoldLast extends StatefulWidget {
  const UnfoldLast({super.key, required this.child});

  /// What is out; null folds it away.
  final Widget? child;

  @override
  State<UnfoldLast> createState() => _UnfoldLastState();
}

class _UnfoldLastState extends State<UnfoldLast> {
  Widget? _last; // what was out last: it is what folds away

  @override
  Widget build(BuildContext context) {
    if (widget.child != null) _last = widget.child;
    final last = _last;
    return Unfold(open: widget.child != null, builder: (context) => last ?? const SizedBox.shrink());
  }
}

/// The move of a window that comes over the screen and goes again, handed down to what is in the window: 0
/// while it is away, 1 once it is out. The window's ground comes out from under the line it belongs to with
/// [ComingEdge], and what it dims fades with [of]. Where nothing hands a move down, the window is simply out.
class Coming extends InheritedWidget {
  const Coming({super.key, required this.move, required super.child});

  final Animation<double> move;

  static Animation<double> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Coming>()?.move ?? kAlwaysCompleteAnimation;

  @override
  bool updateShouldNotify(Coming old) => move != old.move;
}

/// What is on a window that comes out from under its line ([Coming]): shown from its top down as far as the
/// window is out, laid out at its whole size from the first frame, so that a button on it is where it will
/// be as soon as it is seen.
class ComingEdge extends StatelessWidget {
  const ComingEdge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final move = Coming.of(context);
    return AnimatedBuilder(
      animation: move,
      builder: (context, child) => _Edge(shown: move.value.clamp(0.0, 1.0), child: child),
      child: child,
    );
  }
}

/// What is in it, laid out as if nothing were around it (the same room across, the same height asked), and
/// shown from its top down as far as [shown] of its height: the rest is cut off, and takes no room.
class _Edge extends SingleChildRenderObjectWidget {
  const _Edge({required this.shown, super.child});

  final double shown;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderEdge(shown);

  @override
  void updateRenderObject(BuildContext context, _RenderEdge renderObject) => renderObject.shown = shown;
}

class _RenderEdge extends RenderProxyBox {
  _RenderEdge(this._shown);

  double _shown;
  set shown(double value) {
    if (value == _shown) return;
    _shown = value;
    markNeedsLayout();
  }

  Size _sized(Size whole) => constraints.constrain(Size(whole.width, whole.height * _shown));

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(constraints, parentUsesSize: true);
    size = _sized(child.size);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    final whole = child.getDryLayout(constraints);
    return constraints.constrain(Size(whole.width, whole.height * _shown));
  }

  @override
  double computeMinIntrinsicHeight(double width) => super.computeMinIntrinsicHeight(width) * _shown;

  @override
  double computeMaxIntrinsicHeight(double width) => super.computeMaxIntrinsicHeight(width) * _shown;

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null || size.isEmpty) return;
    if (size.height >= child.size.height) {
      layer = null;
      context.paintChild(child, offset);
      return;
    }
    layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      (context, offset) => context.paintChild(child, offset),
      oldLayer: layer as ClipRectLayer?,
    );
  }
}

/// The arrow of something that opens under its line: it points down while that is away, and turns to point
/// up as it comes out. The one arrow for it across the app ([FoldAway], [Unfold], and a list too long to
/// unfold, whose arrow turns all the same). It says of the line it stands in that it opens and shuts, and which it
/// is now: to a screen reader, and to what keeps the second tap of a double tap from shutting it again
/// (`SecondTouch`).
class FoldArrow extends StatelessWidget {
  const FoldArrow({
    super.key,
    required this.out,
    this.size,
    this.color,
    this.semanticLabel,
    this.icon = Icons.expand_more,
  });

  /// Whether what the arrow opens is out.
  final bool out;
  final double? size;
  final Color? color;
  final String? semanticLabel;

  /// The arrow as it points while what it opens is away: down.
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final turned = out ? 0.5 : 0.0;
    return Semantics(
      expanded: out,
      child: TweenAnimationBuilder<double>(
        // It turns when what it opens is asked for or put away. An arrow first seen with that already out (a
        // list scrolled back to a row left open) points up from the start: nobody asked it to move.
        tween: Tween(begin: turned, end: turned),
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : PosMotion.fastDuration,
        curve: PosMotion.fastSpatial,
        builder: (context, turns, child) => Transform.rotate(angle: turns * 2 * math.pi, child: child),
        child: Icon(icon, size: size, color: color, semanticLabel: semanticLabel),
      ),
    );
  }
}
