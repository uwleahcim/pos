import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'expressive.dart';

/// A paper coming out of a printer: the slot it comes out of, drawn across its top edge, and the paper
/// under it. As it is first shown, and whenever [feed] is another one (another paper was asked for), the
/// paper comes down out of the slot once, its cut edge first, and stands (docs/motion.md, "A paper comes
/// out of its printer").
///
/// It is drawn coming, not laid out coming: its box is the whole paper's from the first frame, so nothing
/// around it moves, and what is on the paper may change as often as it likes without a feed. On a device
/// set to reduce motion the paper stands from the start.
class PaperFeed extends StatefulWidget {
  const PaperFeed({super.key, required this.feed, required this.child});

  /// Which paper was asked for: the paper feeds again when this is another one.
  final Object feed;

  /// The paper.
  final Widget child;

  /// How far the paper comes down. A paper shorter than this (a bag label) comes its whole height.
  static const travel = 150.0;

  /// How thick the slot is, and how far it reaches past the paper on each side.
  static const slot = 10.0;
  static const past = 12.0;

  @override
  State<PaperFeed> createState() => _PaperFeedState();
}

class _PaperFeedState extends State<PaperFeed> with SingleTickerProviderStateMixin {
  late final AnimationController _out = AnimationController(vsync: this, duration: PosMotion.slowDuration);
  late final Animation<double> _down = CurvedAnimation(parent: _out, curve: PosMotion.effects);
  bool _begun = false;

  void _feed() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _out.value = 1;
    } else {
      _out.forward(from: 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_begun) return;
    _begun = true;
    _feed();
  }

  @override
  void didUpdateWidget(PaperFeed old) {
    super.didUpdateWidget(old);
    if (widget.feed != old.feed) _feed();
  }

  @override
  void dispose() {
    _out.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Padding(
          // (the paper's top edge is inside the slot)
          padding: const EdgeInsets.only(top: PaperFeed.slot / 2),
          child: AnimatedBuilder(
            animation: _down,
            builder: (context, child) => _Fed(out: _down.value, travel: PaperFeed.travel, child: child),
            child: widget.child,
          ),
        ),
        Positioned(
          top: 0,
          left: -PaperFeed.past,
          right: -PaperFeed.past,
          height: PaperFeed.slot,
          child: IgnorePointer(
            child: DecoratedBox(
              key: const ValueKey('paper-slot'),
              decoration: BoxDecoration(
                // a printer's mouth: dark in a light room, and told from the ground in a dark one
                color: dark ? const Color(0xFF4A4A52) : const Color(0xFF2A2A30),
                borderRadius: BorderRadius.circular(PaperFeed.slot / 2),
                boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2))],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The paper drawn [travel] higher than it stands while [out] is 0, and where it stands once [out] is 1,
/// cut off at its own top edge, which is where the slot is. Laid out and touched where it stands.
class _Fed extends SingleChildRenderObjectWidget {
  const _Fed({required this.out, required this.travel, super.child});

  final double out;
  final double travel;

  @override
  RenderObject createRenderObject(BuildContext context) => RenderPaperFed(out, travel);

  @override
  void updateRenderObject(BuildContext context, RenderPaperFed renderObject) => renderObject
    ..out = out
    ..travel = travel;
}

class RenderPaperFed extends RenderProxyBox {
  RenderPaperFed(this._out, this._travel);

  double _out;
  set out(double value) {
    if (value == _out) return;
    _out = value;
    markNeedsPaint();
  }

  double _travel;
  set travel(double value) {
    if (value == _travel) return;
    _travel = value;
    markNeedsPaint();
  }

  static const _shadow = 40.0;

  /// How far above its place the paper is drawn now.
  double get raised => math.min(size.height, _travel) * (1 - _out.clamp(0.0, 1.0));

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null || size.isEmpty) return;
    final up = raised;
    if (up <= 0) {
      layer = null;
      context.paintChild(child, offset);
      return;
    }
    layer = context.pushClipRect(
      needsCompositing,
      offset,
      // (cut at the slot only: the paper's shadow at its sides and under it is not cut with it)
      Rect.fromLTRB(-_shadow, 0, size.width + _shadow, size.height + _shadow),
      (context, offset) => context.paintChild(child, offset.translate(0, -up)),
      oldLayer: layer as ClipRectLayer?,
    );
  }
}
