import 'package:material_ui/material_ui.dart';

import 'kept_behind.dart';

/// A list that shows only what is looked for. It starts at its top each time that is something else, and gives
/// the whole list back where it was (docs/nothing-shifts.md, "Something else looked for").
///
/// Flutter keeps a list where it was scrolled to, whatever stands in it by then. Somebody who had scrolled down
/// what one word found and typed on looked at the end of what the next one did, with the best of it out of sight
/// above. And every row between the top and that place was built first, which held each letter back.
///
/// So something else looked for is a list of its own. The whole list is kept as it stood while there is
/// something looked for ([KeptBehind]): it is neither drawn nor built until it is the one to show.
class FromTheTop extends StatefulWidget {
  const FromTheTop({super.key, required this.of, required this.child});

  /// What is looked for: the words typed, the chip picked. Null where nothing is, and [child] is the whole list.
  final Object? of;

  /// The list, or the words that nothing was found.
  final Widget child;

  @override
  State<FromTheTop> createState() => _FromTheTopState();
}

class _FromTheTopState extends State<FromTheTop> {
  /// The whole list as it was last shown.
  Widget? _whole;

  /// Which of the lists of what was looked for this is, and whether it was scrolled down.
  int _list = 0;
  bool _down = false;

  @override
  void didUpdateWidget(FromTheTop old) {
    super.didUpdateWidget(old);
    if (widget.of == old.of) return;
    // (one that stands at its top goes on: the rows it has are not built again)
    if (_down) _list++;
    _down = false;
  }

  bool _scrolled(ScrollNotification to) {
    if (to.depth == 0) _down = to.metrics.pixels > to.metrics.minScrollExtent;
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final looked = widget.of != null;
    if (!looked) _whole = widget.child;
    final whole = _whole;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        if (whole != null) KeptBehind(behind: looked, child: whole),
        if (looked)
          NotificationListener<ScrollNotification>(
            onNotification: _scrolled,
            child: KeyedSubtree(key: ValueKey(_list), child: widget.child),
          ),
      ],
    );
  }
}
