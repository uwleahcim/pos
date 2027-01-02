import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import 'bar_note.dart' show wordsWide;

/// Material 3 Expressive motion physics (`m3.material.io/styles/motion/overview`).
///
/// Spatial springs move geometry (position, scale, shape corners) and are allowed to overshoot slightly so
/// interactions feel alive and tactile. Effects transitions change color and opacity and never overshoot.
abstract final class PosMotion {
  static const Duration fastDuration = Duration(milliseconds: 300);
  static const Duration defaultDuration = Duration(milliseconds: 380);
  static const Duration slowDuration = Duration(milliseconds: 480);
  static const Duration effectsDuration = Duration(milliseconds: 180);

  /// M3E Fast Spatial (`dampingRatio: 0.6, stiffness: 800`): bouncy tactile response for presses, toggles,
  /// chips, and shape morphs.
  static const Curve fastSpatial = PosSpringCurve(stiffness: 800, dampingRatio: 0.62, settleSeconds: 0.32);

  /// M3E Default Spatial (`dampingRatio: 0.8, stiffness: 380`): fluid overshoot for pane switches, sheets,
  /// dialogs, and route transitions.
  static const Curve defaultSpatial = PosSpringCurve(stiffness: 380, dampingRatio: 0.80, settleSeconds: 0.40);

  /// M3E Slow Spatial (`dampingRatio: 0.8, stiffness: 200`): hero entrances and larger container shifts.
  static const Curve slowSpatial = PosSpringCurve(stiffness: 200, dampingRatio: 0.82, settleSeconds: 0.50);

  /// M3E Effects (`dampingRatio: 1.0`): smooth, non-bouncing curve for color, tint, and opacity changes.
  static const Curve effects = Curves.easeOutCubic;
}

/// Spring-backed [Curve] that satisfies Flutter's `f(0) == 0` and `f(1) == 1` endpoints while following a
/// real damped [SpringSimulation] in between.
class PosSpringCurve extends Curve {
  const PosSpringCurve({required this.stiffness, required this.dampingRatio, this.settleSeconds = 0.36});

  final double stiffness;
  final double dampingRatio;
  final double settleSeconds;

  @override
  double transformInternal(double t) {
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    final spring = SpringDescription.withDampingRatio(mass: 1.0, stiffness: stiffness, ratio: dampingRatio);
    final sim = SpringSimulation(spring, 0.0, 1.0, 0.0);
    final raw = sim.x(t * settleSeconds);
    // Smoothly pin the tail to 1.0 at t == 1.0 so the curve never snaps on its final frame.
    final tail = t * t * t * t * t * t;
    return ui.lerpDouble(raw, 1.0, tail)!;
  }
}

/// Decorative and interactive shapes from the Material 3 Expressive shape set, parameterized in smooth polar
/// coordinates so any shape can morph seamlessly into any other shape via [MorphPolygonBorder].
enum ExpressiveShape { circle, squircle, softDiamond, pentagon, clover4, cookie8, softBurst }

/// An [OutlinedBorder] that renders an [ExpressiveShape] (or a morphed blend between shapes) and supports
/// smooth `ShapeBorder.lerp` transitions with other [MorphPolygonBorder]s, [CircleBorder]s, and
/// [RoundedRectangleBorder]s.
class MorphPolygonBorder extends OutlinedBorder {
  const MorphPolygonBorder(this.shape, {super.side, this.rotation = 0.0}) : _radii = null;

  const MorphPolygonBorder._lerped(this._radii, {required this.shape, super.side, this.rotation = 0.0});

  final ExpressiveShape shape;
  final double rotation;
  final List<double>? _radii;

  static const int _samples = 96;

  static double _radiusFor(ExpressiveShape shape, double theta) => switch (shape) {
    ExpressiveShape.circle => 1.0,
    ExpressiveShape.squircle =>
      (1.0 / math.pow(math.pow(math.cos(theta).abs(), 3.6) + math.pow(math.sin(theta).abs(), 3.6), 1 / 3.6)).clamp(
        0.0,
        1.0,
      ),
    ExpressiveShape.softDiamond => 0.82 + 0.18 * math.cos(4 * theta),
    ExpressiveShape.pentagon => 0.87 + 0.13 * math.cos(5 * (theta + math.pi / 2)),
    ExpressiveShape.clover4 => 0.81 + 0.19 * math.cos(4 * (theta - math.pi / 4)),
    ExpressiveShape.cookie8 => 0.86 + 0.14 * math.cos(8 * theta),
    ExpressiveShape.softBurst => 0.84 + 0.16 * math.cos(10 * theta),
  };

  List<double> _sampleRadii() {
    if (_radii != null) return _radii;
    return List<double>.generate(_samples, (i) {
      final theta = (i / _samples) * math.pi * 2 - rotation;
      return _radiusFor(shape, theta);
    }, growable: false);
  }

  @override
  MorphPolygonBorder copyWith({BorderSide? side, ExpressiveShape? shape, double? rotation}) =>
      MorphPolygonBorder(shape ?? this.shape, side: side ?? this.side, rotation: rotation ?? this.rotation);

  @override
  ShapeBorder scale(double t) =>
      MorphPolygonBorder._lerped(_radii, shape: shape, side: side.scale(t), rotation: rotation);

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) {
    if (a is MorphPolygonBorder) {
      final from = a._sampleRadii();
      final to = _sampleRadii();
      final blended = List<double>.generate(_samples, (i) => ui.lerpDouble(from[i], to[i], t)!, growable: false);
      return MorphPolygonBorder._lerped(
        blended,
        shape: t < 0.5 ? a.shape : shape,
        side: BorderSide.lerp(a.side, side, t),
        rotation: ui.lerpDouble(a.rotation, rotation, t)!,
      );
    }
    if (a is CircleBorder) {
      final from = MorphPolygonBorder(ExpressiveShape.circle, side: a.side);
      return lerpFrom(from, t);
    }
    return super.lerpFrom(a, t);
  }

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) {
    if (b is MorphPolygonBorder) return b.lerpFrom(this, t);
    if (b is CircleBorder) {
      final to = MorphPolygonBorder(ExpressiveShape.circle, side: b.side);
      return to.lerpFrom(this, t);
    }
    return super.lerpTo(b, t);
  }

  Path _buildPath(Rect rect) {
    final path = Path();
    if (rect.isEmpty) return path;
    final cx = rect.center.dx;
    final cy = rect.center.dy;
    final rx = rect.width / 2;
    final ry = rect.height / 2;
    final radii = _sampleRadii();
    for (var i = 0; i < _samples; i++) {
      final theta = (i / _samples) * math.pi * 2;
      final r = radii[i];
      final x = cx + rx * r * math.cos(theta);
      final y = cy + ry * r * math.sin(theta);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    return path;
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _buildPath(rect);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _buildPath(rect.deflate(side.strokeInset));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none || side.width <= 0) return;
    final paint = side.toPaint();
    canvas.drawPath(_buildPath(rect.deflate(side.strokeOffset / 2)), paint);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MorphPolygonBorder &&
          other.shape == shape &&
          other.side == side &&
          other.rotation == rotation &&
          other._radii == _radii);

  @override
  int get hashCode => Object.hash(shape, side, rotation, _radii);
}

/// What says that something is being read, once the wait is long enough to be seen: nothing for the first [unseen],
/// then it fades in. A page is there before that on the restaurant's own network, and what stood until then was a
/// blink at every page that was opened (docs/nothing-shifts.md, "How a screen opens"). [child] has its room from the
/// start.
class OnceItLasts extends StatefulWidget {
  const OnceItLasts({super.key, required this.child});

  static const unseen = Duration(milliseconds: 200);

  final Widget child;

  @override
  State<OnceItLasts> createState() => _OnceItLastsState();
}

class _OnceItLastsState extends State<OnceItLasts> with SingleTickerProviderStateMixin {
  static final _whole = OnceItLasts.unseen + PosMotion.effectsDuration;

  late final AnimationController _wait = AnimationController(
    vsync: this,
    duration: _whole,
    // (it is a wait and a fade, and no motion: a device set to reduce motion has it too)
    animationBehavior: AnimationBehavior.preserve,
  );
  late final CurvedAnimation _seen = CurvedAnimation(
    parent: _wait,
    curve: Interval(OnceItLasts.unseen.inMilliseconds / _whole.inMilliseconds, 1),
  );

  @override
  void initState() {
    super.initState();
    _wait.forward();
  }

  @override
  void dispose() {
    _seen.dispose();
    _wait.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _seen, child: widget.child);
}

/// Material 3 Expressive Contained Loading Indicator (`m3.material.io/components/loading-indicator`):
/// morphs smoothly through [ExpressiveShape] polygons inside a tonal container circle. It comes up once the wait
/// lasts ([OnceItLasts]).
class ExpressiveLoadingIndicator extends StatefulWidget {
  const ExpressiveLoadingIndicator({super.key, this.size = 44, this.contained = true});

  final double size;
  final bool contained;

  @override
  State<ExpressiveLoadingIndicator> createState() => _ExpressiveLoadingIndicatorState();
}

class _ExpressiveLoadingIndicatorState extends State<ExpressiveLoadingIndicator> with SingleTickerProviderStateMixin {
  static const _sequence = [
    ExpressiveShape.softBurst,
    ExpressiveShape.cookie8,
    ExpressiveShape.clover4,
    ExpressiveShape.pentagon,
    ExpressiveShape.softDiamond,
  ];

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animate = TickerMode.valuesOf(context).enabled && !MediaQuery.disableAnimationsOf(context);
    if (animate && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!animate && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final innerSize = widget.contained ? widget.size * 0.58 : widget.size;
    final glyph = AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final scaled = _controller.value * _sequence.length;
        final index = scaled.floor() % _sequence.length;
        final next = (index + 1) % _sequence.length;
        final localT = Curves.easeInOutCubic.transform(scaled - scaled.floor());
        final border = MorphPolygonBorder(
          _sequence[next],
          rotation: _controller.value * math.pi * 2,
        ).lerpFrom(MorphPolygonBorder(_sequence[index], rotation: _controller.value * math.pi * 2), localT)!;
        return Container(
          width: innerSize,
          height: innerSize,
          decoration: ShapeDecoration(
            color: widget.contained ? scheme.onPrimaryContainer : scheme.primary,
            shape: border,
          ),
        );
      },
    );
    return OnceItLasts(
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: widget.contained ? BoxDecoration(color: scheme.primaryContainer, shape: BoxShape.circle) : null,
        alignment: Alignment.center,
        child: glyph,
      ),
    );
  }
}

/// One option in an [ExpressiveButtonGroup].
@immutable
class ExpressiveSegment<T> {
  const ExpressiveSegment({required this.value, required this.label, this.icon, this.tooltip, this.segmentKey});

  final T value;
  final String label;
  final IconData? icon;
  final String? tooltip;
  final Key? segmentKey;
}

/// Material 3 Expressive Connected Button Group (`m3.material.io/components/button-groups/overview`).
///
/// Adjacent buttons share `3dp` seams with `24dp` outer corners and `6dp` inner corners at rest. Pressing
/// a button morphs its corners, and the selected button morphs into a full stadium pill (`999dp`) with
/// vibrant container ink and spatial spring physics.
///
/// Buttons that share a whole line ([expand]) say their words whole: where the line is too narrow for that they
/// leave their icons out, and where it is too narrow still they stand on two lines. Which of it goes by the
/// width and the size of type alone, so none moves as another is picked.
class ExpressiveButtonGroup<T> extends StatefulWidget {
  const ExpressiveButtonGroup({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelected,
    this.expand = false,
    this.height = 42,
    this.compactPadding = false,
  });

  final List<ExpressiveSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onSelected;
  final bool expand;
  final double height;
  final bool compactPadding;

  static const _seam = 3.0;
  static double _sides({required bool compact}) => compact ? 12 : 16;

  /// How wide buttons with these words on them stand beside each other, each as wide as its words, whichever is
  /// picked: what has to be known by whoever shares a line with them.
  static double wide(BuildContext context, Iterable<String> labels, {bool compactPadding = false}) {
    final picked = Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700); // (the widest)
    final words = [for (final label in labels) wordsWide(context, label, picked).ceilToDouble()];
    return words.fold(_seam * (words.length - 1), (all, one) => all + one + 2 * _sides(compact: compactPadding));
  }

  @override
  State<ExpressiveButtonGroup<T>> createState() => _ExpressiveButtonGroupState<T>();
}

class _ExpressiveButtonGroupState<T> extends State<ExpressiveButtonGroup<T>> {
  T? _pressed;

  BorderRadius _radiusFor(int index, int count, {required bool active, required bool pressed}) {
    if (pressed) return BorderRadius.circular(12);
    if (active) return BorderRadius.circular(999);
    const outer = Radius.circular(22);
    const inner = Radius.circular(6);
    if (count <= 1) return const BorderRadius.all(outer);
    if (index == 0) return const BorderRadius.horizontal(left: outer, right: inner);
    if (index == count - 1) return const BorderRadius.horizontal(left: inner, right: outer);
    return const BorderRadius.all(inner);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = theme.textTheme.labelLarge;
    final wide = ExpressiveButtonGroup._sides(compact: widget.compactPadding);

    Widget buildOne(int i, int count, ExpressiveSegment<T> seg, {bool icons = true}) {
      final active = seg.value == widget.selected;
      final pressed = _pressed == seg.value;
      final radius = _radiusFor(i, count, active: active, pressed: pressed);
      final bg = active ? scheme.primary : scheme.surfaceContainerHigh;
      final fg = active ? scheme.onPrimary : scheme.onSurfaceVariant;

      final pill = Listener(
        onPointerDown: (_) => setState(() => _pressed = seg.value),
        onPointerUp: (_) {
          if (_pressed == seg.value) setState(() => _pressed = null);
        },
        onPointerCancel: (_) {
          if (_pressed == seg.value) setState(() => _pressed = null);
        },
        child: AnimatedContainer(
          duration: PosMotion.fastDuration,
          curve: PosMotion.fastSpatial,
          height: widget.height,
          decoration: BoxDecoration(color: bg, borderRadius: radius),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: seg.segmentKey,
              borderRadius: radius,
              onTap: () => widget.onSelected(seg.value),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: icons ? wide : _narrow),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icons && seg.icon != null) ...[
                      Icon(seg.icon, size: _icon, color: fg),
                      const SizedBox(width: _beside),
                    ],
                    Flexible(
                      child: Text(
                        seg.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style?.copyWith(color: fg, fontWeight: active ? FontWeight.w700 : FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      final wrapped = seg.tooltip == null ? pill : Tooltip(message: seg.tooltip!, child: pill);
      if (!widget.expand) return wrapped;
      // M3E ButtonGroup flex boost: active/pressed segment expands slightly relative to neighbors.
      final flex = active ? _picked : (pressed ? 108 : 100);
      return Expanded(flex: flex, child: wrapped);
    }

    Widget rowOf(List<ExpressiveSegment<T>> segments, {bool icons = true}) => Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      children: [
        for (final (i, seg) in segments.indexed) ...[
          if (i > 0) const SizedBox(width: _seam),
          buildOne(i, segments.length, seg, icons: icons),
        ],
      ],
    );
    final segments = widget.segments;
    return Semantics(
      container: true,
      child: widget.expand
          ? LayoutBuilder(
              builder: (context, box) {
                final (:across, :icons) = _stand(context, box.maxWidth, style?.copyWith(fontWeight: FontWeight.w700));
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var from = 0; from < segments.length; from += across) ...[
                      if (from > 0) const SizedBox(height: _seam),
                      rowOf(segments.skip(from).take(across).toList(), icons: icons),
                    ],
                  ],
                );
              },
            )
          // as wide as its words; a little smaller where a small phone with large type has no room for them
          : FittedBox(fit: BoxFit.scaleDown, child: rowOf(segments)),
    );
  }

  static const _icon = 18.0, _beside = 7.0, _seam = ExpressiveButtonGroup._seam;

  /// What stands on each side of the words where the icons were left out for them.
  static const _narrow = 8.0;

  /// How wide the picked button is, where every other is 100.
  static const _picked = 115;

  /// How many buttons share a line where [room] is all there is, and whether with their icons: the first of these
  /// that has every word whole, whichever is picked (in [style], the picked one's, which is the widest).
  ({int across, bool icons}) _stand(BuildContext context, double room, TextStyle? style) {
    final count = widget.segments.length, half = count > 2 ? (count / 2).ceil() : count;
    final words = [for (final seg in widget.segments) wordsWide(context, seg.label, style)];
    final wide = 2 * ExpressiveButtonGroup._sides(compact: widget.compactPadding);
    bool fits(int across, {required bool icons}) {
      // (what a button has while another of its line is picked)
      final least = (room - _seam * (across - 1)) * 100 / (100 * (across - 1) + _picked);
      return widget.segments.indexed.every(
        (one) => words[one.$1] + (icons ? wide + (one.$2.icon == null ? 0 : _icon + _beside) : 2 * _narrow) <= least,
      );
    }

    for (final across in {count, half}) {
      for (final icons in const [true, false]) {
        if (fits(across, icons: icons)) return (across: across, icons: icons);
      }
    }
    return (across: half, icons: false);
  }
}

/// Material 3 Expressive Segmented List Container (`m3.material.io`: SegmentedListItem).
///
/// Renders a logical group of settings or report rows inside an outer transparent [Card] (preserving
/// `find.byType(Card)` semantics) while giving each row its own tactile rounded block (`24dp` outer corners,
/// `6dp` inner seam corners, `3dp` surface gaps, morphing to `16dp` on touch).
class ExpressiveCardGroup extends StatefulWidget {
  const ExpressiveCardGroup({super.key, required this.children, this.gap = 3.0, this.color});

  /// How far what stands in a row keeps from the group's sides. A row that is no [ListTile] keeps the same, so that
  /// the signs and the names of all of them stand under each other (docs/one-look.md, "The cards of the settings").
  static const side = 18.0;

  final List<Widget> children;
  final double gap;
  final Color? color;

  @override
  State<ExpressiveCardGroup> createState() => _ExpressiveCardGroupState();
}

class _ExpressiveCardGroupState extends State<ExpressiveCardGroup> {
  int? _pressedIndex;

  static BorderRadius _segmentRadius(int index, int total, {required bool pressed}) {
    if (pressed) return BorderRadius.circular(16);
    const outer = Radius.circular(24);
    const seam = Radius.circular(6);
    if (total <= 1) return const BorderRadius.all(outer);
    if (index == 0) return const BorderRadius.vertical(top: outer, bottom: seam);
    if (index == total - 1) return const BorderRadius.vertical(top: seam, bottom: outer);
    return const BorderRadius.all(seam);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = widget.children;
    if (items.isEmpty) return const SizedBox.shrink();
    final fill = widget.color ?? scheme.surfaceContainerLow;
    return Card(
      color: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(24))),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) SizedBox(height: widget.gap),
            Builder(
              builder: (context) {
                final radius = _segmentRadius(i, items.length, pressed: _pressedIndex == i);
                return Listener(
                  onPointerDown: (_) => setState(() => _pressedIndex = i),
                  onPointerUp: (_) {
                    if (_pressedIndex == i) setState(() => _pressedIndex = null);
                  },
                  onPointerCancel: (_) {
                    if (_pressedIndex == i) setState(() => _pressedIndex = null);
                  },
                  child: AnimatedContainer(
                    duration: PosMotion.fastDuration,
                    curve: PosMotion.fastSpatial,
                    decoration: BoxDecoration(color: fill, borderRadius: radius),
                    clipBehavior: Clip.antiAlias,
                    child: Material(
                      type: MaterialType.transparency,
                      child: ListTileTheme.merge(
                        shape: RoundedRectangleBorder(borderRadius: radius),
                        contentPadding: const EdgeInsets.symmetric(horizontal: ExpressiveCardGroup.side, vertical: 3),
                        iconColor: scheme.primary,
                        child: items[i],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// Soft M3 Expressive tonal badge container (`squircle` or `cookie8`) for section icons and avatars.
class ExpressiveIconBadge extends StatelessWidget {
  const ExpressiveIconBadge({
    super.key,
    required this.icon,
    this.size = 38,
    this.iconSize = 20,
    this.shape = ExpressiveShape.squircle,
    this.backgroundColor,
    this.foregroundColor,
  });

  final IconData icon;
  final double size;
  final double iconSize;
  final ExpressiveShape shape;
  final Color? backgroundColor;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(
        color: backgroundColor ?? scheme.secondaryContainer,
        shape: MorphPolygonBorder(shape),
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: iconSize, color: foregroundColor ?? scheme.onSecondaryContainer),
    );
  }
}
