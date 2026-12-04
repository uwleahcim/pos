import 'dart:math' as math;

import 'package:flutter/rendering.dart';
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

  @override
  void initState() {
    super.initState();
    _fold = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      reverseDuration: const Duration(milliseconds: 200),
      value: widget.open ? 1 : 0,
    )..addStatusListener(_moved);
    _height = CurvedAnimation(parent: _fold, curve: Curves.easeOutCubic, reverseCurve: Curves.easeOutCubic);
  }

  void _moved(AnimationStatus status) {
    if (status.isDismissed && mounted) setState(() {}); // folded: it is gone
  }

  @override
  void didUpdateWidget(Unfold old) {
    super.didUpdateWidget(old);
    if (widget.open == old.open) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _fold.value = widget.open ? 1 : 0;
    } else if (widget.open) {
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
    final away = !widget.open;
    if (away && _fold.isDismissed) return const SizedBox.shrink();
    return IgnorePointer(
      ignoring: away,
      child: ExcludeFocus(
        excluding: away,
        child: ExcludeSemantics(
          excluding: away,
          child: AnimatedBuilder(
            animation: _height,
            builder: (context, child) => _Edge(shown: _height.value.clamp(0.0, 1.0), child: child),
            child: widget.builder(context),
          ),
        ),
      ),
    );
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
/// unfold, whose arrow turns all the same).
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
    return TweenAnimationBuilder<double>(
      // It turns when what it opens is asked for or put away. An arrow first seen with that already out (a
      // list scrolled back to a row left open) points up from the start: nobody asked it to move.
      tween: Tween(begin: turned, end: turned),
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : PosMotion.fastDuration,
      curve: PosMotion.fastSpatial,
      builder: (context, turns, child) => Transform.rotate(angle: turns * 2 * math.pi, child: child),
      child: Icon(icon, size: size, color: color, semanticLabel: semanticLabel),
    );
  }
}
