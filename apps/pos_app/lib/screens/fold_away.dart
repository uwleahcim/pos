import 'dart:math' as math;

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

/// The arrow of something that folds away: it points down while that is away, and turns to point up as it
/// comes out.
class FoldArrow extends StatelessWidget {
  const FoldArrow({super.key, required this.out, this.size});

  /// Whether what the arrow opens is out.
  final bool out;
  final double? size;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      // an arrow that comes on the screen with its sheet already asked for turns as the sheet comes out
      tween: Tween(begin: 0, end: out ? 0.5 : 0),
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : PosMotion.fastDuration,
      curve: PosMotion.fastSpatial,
      builder: (context, turns, child) => Transform.rotate(angle: turns * 2 * math.pi, child: child),
      child: Icon(Icons.expand_more, size: size),
    );
  }
}
