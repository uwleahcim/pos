import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'tap_focus.dart';

/// Keeps what was touched last, so that the screen it opens can come out of it and go back into it
/// (`PosPageRoute`; docs/motion.md): the row of a check, a table on the map, a button of the home screen.
/// It sits once around the whole app (see `main.dart`) and only looks: every touch and every key goes on to
/// what it was meant for.
///
/// What it keeps is the thing under the finger that the arrows could also have reached (as
/// [TapTakesFocus.elementAt] finds it), or, for the keyboard, the thing that had the focus when Enter or the
/// space bar went down. A touch on nothing forgets it, and so do a few seconds ([lasts]). The screen that
/// opens next takes it ([take]), so a second screen opened with no touch between does not come out of the
/// same place.
class OpenedFrom extends StatefulWidget {
  const OpenedFrom({super.key, required this.child});

  final Widget child;

  static RenderBox? _last;
  static DateTime _at = DateTime.fromMillisecondsSinceEpoch(0);

  /// How long a touch stands for what opens after it: long enough for the hub to answer a tap, short enough
  /// that a screen the app opens by itself later (an order for a call picked up on the desk phone) does not
  /// come out of a button somebody happened to touch before.
  static const lasts = Duration(seconds: 3);

  /// The time, as this reads it: a test may put its own clock here.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  static void _keep(RenderBox? box) {
    _last = box;
    _at = clock();
  }

  /// What the screen opening now was opened from, while that is still on the screen; null where nothing was
  /// touched for it, the touch is too long ago, or what was touched is gone. Whoever asks takes it away
  /// with them.
  static RenderBox? take() {
    final box = _last;
    _last = null;
    if (box == null || !box.attached || !box.hasSize) return null;
    return clock().difference(_at) < lasts ? box : null;
  }

  @override
  State<OpenedFrom> createState() => _OpenedFromState();
}

class _OpenedFromState extends State<OpenedFrom> {
  static final _presses = {
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.select,
  };

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    OpenedFrom._last = null;
    super.dispose();
  }

  static RenderBox? _drawn(FocusNode? node) {
    if (node is FocusScopeNode) return null; // the focus is on nothing: the whole screen is no place to come from
    final context = node?.context;
    if (context == null || !context.mounted) return null;
    final drawn = context.findRenderObject();
    return drawn is RenderBox ? drawn : null;
  }

  void _onDown(PointerDownEvent event) {
    // the mouse's main button only: a right click opens nothing
    if (event.kind == PointerDeviceKind.mouse && event.buttons != kPrimaryButton) return;
    OpenedFrom._keep(_drawn(TapTakesFocus.elementAt(event.position, event.viewId)));
  }

  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent && _presses.contains(event.logicalKey)) {
      OpenedFrom._keep(_drawn(FocusManager.instance.primaryFocus));
    }
    return false; // the key is still everybody else's
  }

  @override
  Widget build(BuildContext context) {
    return Listener(behavior: HitTestBehavior.translucent, onPointerDown: _onDown, child: widget.child);
  }
}
