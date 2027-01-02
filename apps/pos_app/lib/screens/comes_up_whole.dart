import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'expressive.dart';

/// A box that reads something first comes up whole (docs/nothing-shifts.md, "What a tap opens"): the screen behind it
/// darkens at the tap, and the box is seen once it has what it asked for. It came up small, around a reading mark, and
/// a moment later its buttons went down by a third of the screen under the finger that was on its way to them.
///
/// Nobody waits longer than until the reading mark would be seen ([OnceItLasts.unseen]): then the box stands there as
/// it is.
class ComesUpWhole extends StatefulWidget {
  const ComesUpWhole({super.key, required this.ready, required this.child});

  /// Whether what the box asked for is there, or why it is not. A box that is up stays up, whatever it reads again.
  final bool ready;

  final Widget child;

  @override
  State<ComesUpWhole> createState() => _ComesUpWholeState();
}

class _ComesUpWholeState extends State<ComesUpWhole> with SingleTickerProviderStateMixin {
  late final _coming = AnimationController(
    vsync: this,
    duration: PosMotion.effectsDuration,
    value: widget.ready ? 1 : 0,
  );
  late final _seen = CurvedAnimation(parent: _coming, curve: PosMotion.effects);
  Timer? _patience;

  @override
  void initState() {
    super.initState();
    if (!widget.ready) _patience = Timer(OnceItLasts.unseen, () => setState(_comeUp));
  }

  @override
  void didUpdateWidget(ComesUpWhole old) {
    super.didUpdateWidget(old);
    if (widget.ready && _coming.isDismissed) _comeUp();
  }

  void _comeUp() {
    _patience?.cancel();
    _coming.forward();
  }

  @override
  void dispose() {
    _patience?.cancel();
    _seen.dispose();
    _coming.dispose();
    super.dispose();
  }

  // (until it is seen a tap reaches neither its buttons nor what is behind it, which would close it)
  @override
  Widget build(BuildContext context) => AbsorbPointer(
    absorbing: _coming.isDismissed,
    child: FadeTransition(opacity: _seen, child: widget.child),
  );
}
