import 'package:flutter/widgets.dart';

/// Keeps the line that is typed in in sight while the room around it gets smaller.
///
/// The toolkit scrolls a line into sight as a phone's keyboard rises, at each step the phone tells it of. A box
/// over the screen follows the keyboard a tenth of a second behind, so the last of its way came after the
/// last step: the line ended with its lower part under the box's buttons, and on a phone that tells of the
/// whole keyboard in one step, all of it did (docs/how-much-fits.md, "Above a phone's keyboard").
///
/// It goes by what scrolls around the line: made less tall, that scrolls on until the line is in sight again.
/// A line that was scrolled out of sight by hand stays where it is.
class TypedInSight extends StatefulWidget {
  const TypedInSight({super.key, required this.child});

  final Widget child;

  @override
  State<TypedInSight> createState() => _TypedInSightState();
}

class _TypedInSightState extends State<TypedInSight> {
  /// What is kept in sight around the cursor: the line's frame.
  static const _around = 18.0;

  ScrollableState? _scrolls; // what scrolls around the line that is typed in
  double _tall = 0; // how tall it was when it last said

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_look);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_look);
    super.dispose();
  }

  EditableTextState? get _line {
    final at = FocusManager.instance.primaryFocus?.context;
    return at != null && at.mounted ? at.findAncestorStateOfType<EditableTextState>() : null;
  }

  void _look() {
    final scrolls = _line?.context.findAncestorStateOfType<ScrollableState>();
    if (scrolls == _scrolls) return;
    _scrolls = scrolls;
    if (scrolls != null && scrolls.position.hasViewportDimension) _tall = scrolls.position.viewportDimension;
  }

  bool _changed(ScrollMetricsNotification said) {
    final scrolls = _scrolls, line = _line;
    if (scrolls == null || line == null || said.metrics.axis != Axis.vertical) return false;
    if (said.context.findAncestorStateOfType<ScrollableState>() != scrolls) return false;
    final was = _tall, now = said.metrics.viewportDimension;
    _tall = now;
    final typed = line.renderEditable, at = line.textEditingValue.selection;
    if (now >= was || !at.isValid) return false;
    final cursor = typed.getLocalRectForCaret(at.extent);
    final room = scrolls.context.findRenderObject()! as RenderBox;
    final low = typed.localToGlobal(cursor.bottomLeft, ancestor: room).dy;
    if (low <= was && low + _around > now) typed.showOnScreen(rect: cursor.inflate(_around));
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(onNotification: _changed, child: widget.child);
}
