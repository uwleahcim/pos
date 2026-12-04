import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'expressive.dart';
import 'theme.dart';

/// One of the Expressive shapes with something on it: a monogram, a tick, a heart. It is the mark the app
/// makes for what was just done (an order paid, a ticket sent out) and for who is speaking (the restaurant,
/// on the guest display), drawn the same wherever it stands (docs/one-look.md, "A moment for what was done").
///
/// Where it [arrives] it springs in once as it is first seen: it grows from small and turns a little, in
/// under half a second. On a device set to reduce motion it is simply there.
class ShapeBadge extends StatefulWidget {
  const ShapeBadge({
    super.key,
    required this.shape,
    required this.size,
    required this.color,
    required this.child,
    this.arrives = false,
  });

  final ExpressiveShape shape;

  /// How wide and tall it stands.
  final double size;
  final Color color;

  /// What is on it, in its middle.
  final Widget child;
  final bool arrives;

  @override
  State<ShapeBadge> createState() => _ShapeBadgeState();
}

class _ShapeBadgeState extends State<ShapeBadge> with SingleTickerProviderStateMixin {
  late final AnimationController _in = AnimationController(vsync: this, duration: PosMotion.slowDuration, value: 1);
  late final Animation<double> _grow = CurvedAnimation(parent: _in, curve: PosMotion.defaultSpatial);
  var _looked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_looked) return;
    _looked = true;
    if (widget.arrives && !MediaQuery.disableAnimationsOf(context)) _in.forward(from: 0);
  }

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final badge = SizedBox.square(
      dimension: widget.size,
      child: DecoratedBox(
        decoration: ShapeDecoration(color: widget.color, shape: MorphPolygonBorder(widget.shape)),
        child: Center(child: widget.child),
      ),
    );
    // at rest every part of this is the plain badge: one tree, moving or not
    return AnimatedBuilder(
      animation: _grow,
      child: badge,
      builder: (context, child) {
        final t = _grow.value;
        return Opacity(
          opacity: (_in.value * 4).clamp(0.0, 1.0),
          child: Transform.rotate(
            angle: (1 - t) * -math.pi / 5,
            child: Transform.scale(scale: 0.4 + 0.6 * t, child: child),
          ),
        );
      },
    );
  }
}

/// Something that has just come to a screen nobody at it asked for: a dish on the guest display as the
/// cashier rings it, an order that turned ready on the pickup board. It rises a little as it fades in and
/// stands lit for a moment, so the eye finds what is new (docs/motion.md, "What comes to a screen that is
/// watched").
///
/// It is for screens that are watched, not worked: it takes no room, it pushes nothing, and nothing a finger
/// could be on its way to is moved by it. What is there when the screen is first drawn is not [fresh] and
/// stands still. When [mark] changes later (the count of a dish went up) it is lit again without rising. On
/// a device set to reduce motion it does neither.
///
/// The light is the one a dish just rung has on the check ([PosColors.highlightFlash]), behind it. Something
/// with a ground of its own, which a light behind it would not show through, has it as a [ring] around it.
class Fresh extends StatefulWidget {
  const Fresh({
    super.key,
    required this.fresh,
    this.mark,
    this.radius = 12,
    this.ring = 0,
    this.color,
    required this.child,
  });

  /// It has just come: as this is first built it rises and is lit.
  final bool fresh;

  /// What it says that can change while it stands: a change lights it again.
  final Object? mark;

  /// The corners of the light.
  final double radius;

  /// How far the light stands out around it; none, and the light is behind it.
  final double ring;

  /// The light; the theme's own for a row that has just landed where none is named.
  final Color? color;
  final Widget child;

  /// How long the whole of it takes: the rise is the first quarter, the light stays and then fades.
  static const lasts = Duration(milliseconds: 1400);

  @override
  State<Fresh> createState() => _FreshState();
}

class _FreshState extends State<Fresh> with SingleTickerProviderStateMixin {
  static const _risen = 0.24; // the share of [Fresh.lasts] the rise takes

  late final AnimationController _lit = AnimationController(vsync: this, duration: Fresh.lasts, value: 1);
  late final Animation<double> _rise = CurvedAnimation(
    parent: _lit,
    curve: const Interval(0, _risen, curve: Curves.easeOutCubic),
  );
  late final Animation<double> _glow = CurvedAnimation(
    parent: _lit,
    curve: const Interval(0.5, 1, curve: Curves.easeInOutCubic),
  );
  var _looked = false;

  bool get _still => MediaQuery.disableAnimationsOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_looked) return;
    _looked = true;
    if (widget.fresh && !_still) _lit.forward(from: 0);
  }

  @override
  void didUpdateWidget(Fresh old) {
    super.didUpdateWidget(old);
    // lit again where it stands: it has risen already (one still rising is on its way to being lit)
    if (widget.mark != old.mark && !_still && _lit.value >= _risen) _lit.forward(from: _risen);
  }

  @override
  void dispose() {
    _lit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final light = widget.color ?? PosColors.of(context).highlightFlash;
    final corners = BorderRadius.circular(widget.radius);
    final ring = widget.ring;
    // at rest the light is clear and the child stands where it is laid out: one tree, moving or not
    return AnimatedBuilder(
      animation: _lit,
      child: widget.child,
      builder: (context, child) {
        final rise = _rise.value;
        final lit = light.withValues(alpha: light.a * rise * (1 - _glow.value));
        return DecoratedBox(
          decoration: ring > 0
              ? BoxDecoration(
                  borderRadius: corners,
                  boxShadow: [BoxShadow(color: lit, spreadRadius: ring)],
                )
              : BoxDecoration(color: lit, borderRadius: corners),
          child: Opacity(
            opacity: rise,
            child: Transform.translate(offset: Offset(0, (1 - rise) * 14), child: child),
          ),
        );
      },
    );
  }
}

/// A figure that rolls to its new value when it changes: the old one goes up and out as the new one comes up
/// from under it, in a quarter of a second. It says that the figure changed, which a figure that is simply
/// another one the next time the eye passes does not (a total on the guest display as a dish is added).
///
/// It is as wide as the figure it shows now, and never moves what is beside it by more than the new figure
/// does. On a device set to reduce motion the figure is simply the new one.
class Rolling extends StatefulWidget {
  const Rolling(this.text, {super.key, this.textKey, this.style, this.alignment = AlignmentDirectional.centerEnd});

  final String text;

  /// The key of the figure as it stands now (the one going out has none).
  final Key? textKey;
  final TextStyle? style;

  /// Where the figure going out stands in the room of the new one.
  final AlignmentGeometry alignment;

  @override
  State<Rolling> createState() => _RollingState();
}

class _RollingState extends State<Rolling> with SingleTickerProviderStateMixin {
  late final AnimationController _roll = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: 1,
  );
  late final Animation<double> _move = CurvedAnimation(parent: _roll, curve: Curves.easeOutCubic);
  String _was = '';

  @override
  void didUpdateWidget(Rolling old) {
    super.didUpdateWidget(old);
    if (widget.text == old.text || MediaQuery.disableAnimationsOf(context)) return;
    _was = old.text;
    _roll.forward(from: 0);
  }

  @override
  void dispose() {
    _roll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = Text(widget.text, key: widget.textKey, maxLines: 1, style: widget.style);
    return AnimatedBuilder(
      animation: _move,
      builder: (context, _) {
        if (!_roll.isAnimating) return now;
        final t = _move.value;
        return ClipRect(
          child: Stack(
            alignment: widget.alignment,
            clipBehavior: Clip.none,
            children: [
              // (the one going out is laid over the new one's room and takes none of its own)
              Positioned.fill(
                child: OverflowBox(
                  alignment: widget.alignment.resolve(Directionality.of(context)),
                  maxWidth: double.infinity,
                  child: Opacity(
                    opacity: 1 - t,
                    child: FractionalTranslation(
                      translation: Offset(0, -0.7 * t),
                      child: ExcludeSemantics(child: Text(_was, maxLines: 1, style: widget.style)),
                    ),
                  ),
                ),
              ),
              Opacity(
                opacity: t,
                child: FractionalTranslation(translation: Offset(0, 0.7 * (1 - t)), child: now),
              ),
            ],
          ),
        );
      },
    );
  }
}
