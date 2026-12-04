import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'expressive.dart';

/// What is shown as a length (a bar of a chart, the tint that fills a row of counts) grows to it once, as
/// the screen or the list it is on opens: the open was asked for, and lengths that grow from nothing
/// together are read as measures of one thing (docs/motion.md, "A length grows in once").
///
/// It is the open's, not the figure's: a length that is another one later, because the hub said so, is
/// simply that one. Nothing is laid out by it: a length is drawn, in room it has from the start. On a device
/// set to reduce motion every length is whole from the first frame.
///
/// Put one around a list of lengths; each of them asks [GrowIn.of] how far they have grown.
class GrowIn extends StatefulWidget {
  const GrowIn({super.key, required this.child});

  final Widget child;

  static const lasts = PosMotion.slowDuration;

  /// How far the lengths under the nearest [GrowIn] have grown, from 0 to 1; where there is none, 1.
  static Animation<double> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Growing>()?.grown ?? kAlwaysCompleteAnimation;

  @override
  State<GrowIn> createState() => _GrowInState();
}

class _GrowInState extends State<GrowIn> with SingleTickerProviderStateMixin {
  late final AnimationController _grow = AnimationController(vsync: this, duration: GrowIn.lasts, value: 1);
  // (it never runs past its place: a bar that overshoots says a figure that is not so)
  late final Animation<double> _grown = CurvedAnimation(parent: _grow, curve: Curves.easeOutCubic);
  var _looked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_looked) return;
    _looked = true;
    if (!MediaQuery.disableAnimationsOf(context)) _grow.forward(from: 0);
  }

  @override
  void dispose() {
    _grow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Growing(grown: _grown, child: widget.child);
}

class _Growing extends InheritedWidget {
  const _Growing({required this.grown, required super.child});

  final Animation<double> grown;

  @override
  bool updateShouldNotify(_Growing old) => grown != old.grown;
}

/// A tint that fills its box from the front by [share] of its width, with [child] on it: how much of the
/// most a figure is, said by the row the figure stands on. It takes no room of its own, so a list of counts
/// with it is as tall as one without. Under a [GrowIn] it grows to its length once.
class MeterFill extends StatelessWidget {
  const MeterFill({super.key, required this.share, required this.color, this.radius = 10, required this.child});

  /// From 0 (no tint) to 1 (the whole box).
  final double share;
  final Color color;

  /// How round the tint's end is.
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final grown = GrowIn.of(context);
    return CustomPaint(
      painter: _FillPainter(
        share: share.clamp(0.0, 1.0),
        grown: grown,
        color: color,
        radius: radius,
        rtl: Directionality.of(context) == TextDirection.rtl,
      ),
      child: child,
    );
  }
}

class _FillPainter extends CustomPainter {
  _FillPainter({required this.share, required this.grown, required this.color, required this.radius, required this.rtl})
    : super(repaint: grown);

  final double share;
  final Animation<double> grown;
  final Color color;
  final double radius;
  final bool rtl;

  /// How wide the tint is in a box [width] wide when it has grown by [grown].
  static double widthOf(double width, double share, double grown) => width * share * grown;

  @override
  void paint(Canvas canvas, Size size) {
    final width = widthOf(size.width, share, grown.value);
    if (width <= 0) return;
    final end = Radius.circular(math.min(radius, width / 2));
    final rect = rtl
        ? Rect.fromLTWH(size.width - width, 0, width, size.height)
        : Rect.fromLTWH(0, 0, width, size.height);
    canvas.drawRRect(
      rtl
          ? RRect.fromRectAndCorners(rect, topLeft: end, bottomLeft: end)
          : RRect.fromRectAndCorners(rect, topRight: end, bottomRight: end),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_FillPainter old) =>
      share != old.share || color != old.color || radius != old.radius || rtl != old.rtl || grown != old.grown;
}

/// A bar as long as [share] of the room it has: thick, round at both ends, from the front. A chart's bars are
/// this one, whichever report they are on. Under a [GrowIn] it grows to its length once; it is drawn, not
/// laid out, so it is as wide and as tall a box before as after.
class MeterBar extends StatelessWidget {
  const MeterBar({super.key, required this.share, required this.color, this.height = 12});

  /// From 0 (no bar) to 1 (the whole room).
  final double share;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: height,
    child: CustomPaint(
      painter: _BarPainter(
        share: share.isNaN ? 0 : share.clamp(0.0, 1.0),
        grown: GrowIn.of(context),
        color: color,
        rtl: Directionality.of(context) == TextDirection.rtl,
      ),
    ),
  );
}

class _BarPainter extends CustomPainter {
  _BarPainter({required this.share, required this.grown, required this.color, required this.rtl})
    : super(repaint: grown);

  final double share;
  final Animation<double> grown;
  final Color color;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final width = _FillPainter.widthOf(size.width, share, grown.value);
    if (width <= 0) return;
    final rect = Rect.fromLTWH(rtl ? size.width - width : 0, 0, width, size.height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(math.min(size.height, width) / 2)),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      share != old.share || color != old.color || rtl != old.rtl || grown != old.grown;
}
