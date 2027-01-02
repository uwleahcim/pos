import 'package:material_ui/material_ui.dart';

/// What is kept as it stands while something else is shown in its place: a phone's list behind the page that came
/// up over it (`ComesOver`), a whole list behind what was found in it (`FromTheTop`).
///
/// It is neither drawn nor moved, and what is done to the page in its place does not reach it: no letter and no
/// key goes to it, and a tap at the top of an iPad's screen, which brings a page back to its top, leaves it where
/// it was scrolled to (docs/nothing-shifts.md, "Something else looked for").
class KeptBehind extends StatefulWidget {
  const KeptBehind({super.key, required this.behind, this.seen = false, required this.child});

  /// Whether something else is in its place.
  final bool behind;

  /// Whether it is seen all the same: what comes up over it has not covered it yet.
  final bool seen;

  final Widget child;

  @override
  State<KeptBehind> createState() => _KeptBehindState();
}

class _KeptBehindState extends State<KeptBehind> {
  /// Moves nothing. The lists of a page that have no controller of their own answer to the page's: to its keys, and
  /// to a tap at the top of the screen. One that is kept behind answers to this one.
  final _nobody = ScrollController();

  @override
  void dispose() {
    _nobody.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final page = context.dependOnInheritedWidgetOfExactType<PrimaryScrollController>();
    final controller = page?.controller;
    final away = widget.behind && !widget.seen;
    return Offstage(
      offstage: away,
      child: TickerMode(
        enabled: !away,
        child: ExcludeFocus(
          excluding: widget.behind,
          child: controller == null
              ? widget.child
              : PrimaryScrollController(
                  controller: widget.behind ? _nobody : controller,
                  scrollDirection: page!.scrollDirection,
                  automaticallyInheritForPlatforms: page.automaticallyInheritForPlatforms,
                  child: widget.child,
                ),
        ),
      ),
    );
  }
}
