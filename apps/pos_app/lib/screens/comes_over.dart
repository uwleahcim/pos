import 'package:material_ui/material_ui.dart';

import 'expressive.dart';

/// What comes up over a screen as another screen would, and goes back down to it: a phone's conversation
/// over its list. It moves as the app's screens do when they open (`PosPageRoute`), and what is under it is
/// kept as it was, scrolled where it was, for when it shows again. Where the device asks for less motion it
/// is there and gone at once.
class ComesOver extends StatefulWidget {
  const ComesOver({super.key, required this.over, required this.under, required this.child});

  /// Whether [child] is over [under].
  final bool over;
  final Widget under;

  /// What is over; null while nothing is.
  final Widget? child;

  @override
  State<ComesOver> createState() => _ComesOverState();
}

class _ComesOverState extends State<ComesOver> with SingleTickerProviderStateMixin {
  late final AnimationController _up;
  late final Animation<double> _seen;
  late final Animation<Offset> _at;
  Widget? _last; // what was over last: it is what goes back down

  @override
  void initState() {
    super.initState();
    _up = AnimationController(
      vsync: this,
      duration: PosMotion.defaultDuration,
      reverseDuration: const Duration(milliseconds: 240),
      value: widget.over ? 1 : 0,
    )..addStatusListener(_moved);
    _seen = CurvedAnimation(parent: _up, curve: PosMotion.effects);
    _at = Tween<Offset>(
      begin: const Offset(0, 0.045),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _up, curve: PosMotion.defaultSpatial, reverseCurve: Curves.easeInCubic));
  }

  void _moved(AnimationStatus status) {
    if (!mounted) return;
    if (status.isDismissed) _last = null;
    if (status.isDismissed || status.isCompleted) setState(() {}); // what is under shows again, or stops showing
  }

  @override
  void didUpdateWidget(ComesOver old) {
    super.didUpdateWidget(old);
    if (widget.over == old.over) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      if (!widget.over) _last = null;
      _up.value = widget.over ? 1 : 0;
    } else if (widget.over) {
      _up.forward();
    } else {
      _up.reverse();
    }
  }

  @override
  void dispose() {
    _up.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.child != null) _last = widget.child;
    final over = widget.over ? widget.child : _last;
    // wholly covered: what is under is neither drawn nor moved, and keeps its place
    final covered = widget.over && _up.isCompleted;
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: covered,
          child: TickerMode(enabled: !covered, child: widget.under),
        ),
        if (over != null)
          IgnorePointer(
            ignoring: !widget.over, // on its way down it takes no touch
            child: FadeTransition(
              opacity: _seen,
              child: SlideTransition(
                position: _at,
                child: ColoredBox(color: Theme.of(context).scaffoldBackgroundColor, child: over),
              ),
            ),
          ),
      ],
    );
  }
}
